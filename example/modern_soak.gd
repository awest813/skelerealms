extends Node
## Live modern profile. Heals the operator at phase boundaries and protects the
## civilian during uncontrolled AI combat; deliberate death/rewind is a phase.

var duration:float = 1800
var game:Node3D
var started:int
var cycles:int = 0
var saves:int = 0
var restarts:int = 0
var extractions:int = 0
var failures:Array[String] = []
var samples:Array[Dictionary] = []

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--duration="): duration = maxf(1, float(arg.get_slice("=", 1)))
	_run.call_deferred()

func _check(condition:bool, message:String) -> void:
	if not condition and failures.size() < 100: failures.append(message)

func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	_check(false, "Modern encounter did not settle")

func _restart() -> void:
	game.restart()
	await _settle()
	restarts += 1
	_check(game._weapon().get_ready_ammo() == 31 and not game.mission_failed and not game.intel and not game.rescued, "Restart failed to reset loadout/mission")

func _clear_sector() -> void:
	for i in range(game.sector * 2, game.sector * 2 + 2): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()

func _aim_at_guard() -> void:
	var target:SKEntity = game.enemies[game.sector * 2 + 1]
	game.camera.look_at(target.position + Vector3(0, 0.9, 0), Vector3.UP)

func _snapshot_cycle() -> void:
	var selected:int = game.selected
	var rounds:int = game._weapon().get_ready_ammo()
	var reserve:int = game._weapon().get_reserve_ammo()
	var condition:float = game._weapon().condition
	var armor:float = game.player.get_node("ModernProtection").armor
	var supplies:Dictionary = game.supplies.duplicate()
	var intel:bool = game.intel
	var rescued:bool = game.rescued
	var completed:bool = game.extracted
	_check(game.save_run(), "Modern save failed")
	game.supplies.medkit += 20
	game.select_weapon(1 - selected)
	_check(game.load_run(), "Modern restore failed")
	await _settle()
	saves += 1
	_check(game.selected == selected and game._weapon().get_ready_ammo() == rounds and game._weapon().get_reserve_ammo() == reserve, "Gun/ammo changed across restore")
	_check(absf(game._weapon().condition - condition) < 0.001, "Gun condition changed across restore")
	_check(absf(game.player.get_node("ModernProtection").armor - armor) < 0.01, "Armor changed across restore")
	_check(game.supplies == supplies and game.intel == intel and game.rescued == rescued and game.extracted == completed, "Supplies/objectives changed across restore")
	_check(not game.controller.trigger_held and not game.controller.aiming, "Transient input survived restore")

func _run() -> void:
	seed(13813)
	game = load("res://modern.tscn").instantiate()
	game.save_slot = "modern_production_soak"
	add_child(game)
	await _settle()
	game.streamer._manager.max_cached_chunks = 1
	started = Time.get_ticks_msec()
	_sample()
	while _elapsed() < duration and failures.is_empty():
		if cycles > 0 and cycles % 12 == 0: await _restart()
		game._vitals().set_health(100)
		game.civilian.get_node("CombatantComponent").invincible = true
		match cycles % 12:
			0:
				await game.travel(1)
				game.select_weapon(0)
				_aim_at_guard()
				var total:int = game._weapon().get_total_ammo()
				game.attack()
				await get_tree().create_timer(3.2).timeout
				game.controller.release_trigger()
				_check(game._weapon().get_total_ammo() < total, "Automatic fire spent no ammunition")
				game._weapon().start_reload()
			1:
				game.select_weapon(1)
				_aim_at_guard()
				var total:int = game._weapon().get_total_ammo()
				game.attack()
				game.controller.release_trigger()
				_check(game._weapon().get_total_ammo() == total - 1, "Sidearm did not spend exactly one round")
			2:
				_clear_sector()
				game.body.position = game.civilian.position
				_check(game.interact(), "Civilian rescue failed")
				game.body.position = game.CENTERS[1] + Vector3(0, 0.1, -12)
				_check(game.interact(), "Intel collection failed")
			3: await _snapshot_cycle()
			4:
				await game.travel(0)
				_clear_sector()
				game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
			5:
				_check(game.interact() and game.extracted, "Escorted civilian could not extract")
				if game.extracted: extractions += 1
			6: await _snapshot_cycle()
			7:
				await _restart()
				game.toggle_fire_mode()
				_aim_at_guard()
				var total:int = game._weapon().get_total_ammo()
				game.attack()
				await get_tree().create_timer(0.6).timeout
				game.controller.release_trigger()
				_check(game._weapon().get_total_ammo() == total - 3, "Burst did not release three shots")
			8:
				game.civilian.get_node("VitalsComponent").set_health(0)
				_check(game.mission_failed, "Civilian death did not fail mission")
				_check(game.load_run(), "Rewinding civilian death failed")
				await _settle()
				saves += 1
				_check(not game.mission_failed and game.extracted and not game.civilian.get_node("VitalsComponent").is_dead, "Living completed save did not replace failed mission")
			9:
				await _restart()
				game.player.get_node("ModernProtection").armor = 25
				game._vitals().set_health(40)
				_check(game.use_supply("plate") and game.use_supply("medkit"), "Modern supplies failed")
				await _snapshot_cycle()
			10: await game.travel(1)
			11:
				game.select_weapon(1)
				await _snapshot_cycle()
		_check(game.manager.entities.size() == 8, "Persistent actor/item count changed")
		_check(game.streamer.loaded_cells() == [StringName("modern_%d" % game.sector)], "Wrong modern sector mounted")
		cycles += 1
		if cycles % 12 == 0: _sample()
		await get_tree().create_timer(2).timeout
	_sample()
	var warmup:int = 0
	for i in samples.size():
		if samples[i].seconds >= 60: warmup = i; break
	if samples[-1].static_bytes - samples[warmup].static_bytes > 32 * 1024 * 1024: failures.append("Memory growth exceeded 32 MiB after warm-up")
	if samples[-1].nodes > samples[warmup].nodes + 40: failures.append("Node growth exceeded living/dead/escort variation budget")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/modern_production_soak" + suffix)
	_write(true)
	print("MODERN PRODUCTION SOAK: %d cycles, %.1f seconds, %d saves/restores, %d restarts, %d extractions, %d failures" % [cycles, _elapsed(), saves, restarts, extractions, failures.size()])
	for failure in failures: push_error(failure)
	get_tree().quit(0 if failures.is_empty() else 1)

func _elapsed() -> float: return (Time.get_ticks_msec() - started) / 1000.0

func _sample() -> void:
	samples.append({"seconds": _elapsed(), "cycles": cycles, "nodes": get_tree().get_node_count(), "objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"static_bytes": OS.get_static_memory_usage(), "entities": game.manager.entities.size()})
	_write(false)

func _write(complete:bool) -> void:
	var report := FileAccess.open("res://modern-soak-report.json", FileAccess.WRITE)
	if report:
		report.store_string(JSON.stringify({"complete": complete, "requested_seconds": duration, "elapsed_seconds": _elapsed(), "cycles": cycles,
			"saves": saves, "restarts": restarts, "extractions": extractions, "failures": failures, "samples": samples, "engine": Engine.get_version_info(), "platform": OS.get_name(),
			"runtime_manifest_sha256": FileAccess.get_sha256("res://validation-runtime.json") if FileAccess.file_exists("res://validation-runtime.json") else ""}, "\t"))
