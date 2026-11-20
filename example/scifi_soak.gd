extends Node
## Live ship loop. Operator health is reset only at phase boundaries.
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
	_check(false, "Ship did not settle")
func _clear() -> void:
	for i in range(game.sector * 2, game.sector * 2 + 2): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()
func _snapshot() -> void:
	# Verify the saved instant, not a later simulation tick. An asynchronous
	# restore may resume several physics ticks before this coroutine continues.
	var was_simulating:bool = game.is_physics_processing()
	game.set_physics_process(false)
	var state:Dictionary = game.save().duplicate(true)
	var rounds:int = game._weapon().get_total_ammo()
	var condition:float = game._weapon().condition
	_check(game.save_run(), "Ship save failed")
	game.supplies.coolant += 50
	game.oxygen = 1
	_check(game.load_run(), "Ship restore failed")
	await _settle()
	saves += 1
	_check(game.supplies == state.supplies and game.intel == state.intel and game.reactor_online == state.reactor and game.extracted == state.extracted, "Ship objectives/supplies changed on restore")
	_check(absf(game.oxygen - state.oxygen) < 1, "Oxygen changed on restore")
	for i in 2: _check(absf(game.heat[i] - state.heat[i]) < 2 and game.overheated[i] == state.overheated[i], "Heat or lock changed on restore")
	_check(game._weapon().get_total_ammo() == rounds and absf(game._weapon().condition - condition) < 0.001, "Item-backed gun state changed")
	_check(not game.controller.trigger_held and not game.controller.aiming, "Input survived restore")
	game.set_physics_process(was_simulating)
func _run() -> void:
	seed(15813)
	game = load("res://scifi.tscn").instantiate()
	game.save_slot = "scifi_production_soak"
	add_child(game)
	await _settle()
	game.streamer._manager.max_cached_chunks = 1
	started = Time.get_ticks_msec()
	_sample()
	while _elapsed() < duration and failures.is_empty():
		game._vitals().set_health(100)
		match cycles % 10:
			0:
				game.restart()
				await _settle()
				restarts += 1
				_check(game.heat == [0.0,0.0] and game.oxygen == 100 and not game.reactor_online, "Ship restart failed")
				game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
				game.attack()
				await get_tree().create_timer(0.9).timeout
				_check(game.overheated[0] and game._weapon().get_ready_ammo() == 13, "Automatic heat lock failed")
			1:
				_check(game.use_supply("coolant"), "Coolant failed")
				game.select_weapon(1)
				game.attack()
				game.controller.release_trigger()
				_check(game._weapon().get_ready_ammo() == 6, "Ion shot failed")
			2:
				var shield = game.player.get_node("StarwardShield")
				shield.shield = 100
				var action := CombatAction.new()
				action.crit_chance = 0
				action.base_damage.assign({&"energy":130.0})
				var packet := action.build_damage_packet("scifi_guard_0", &"soak_energy")
				shield._on_damage(packet)
				_check(game._vitals().vitals.health == 70 and shield.shield == 0, "Shield overflow failed")
				await _snapshot()
			3:
				await game.travel(1)
				game.body.position = game.CENTERS[1] + Vector3(8, 0.1, -2)
				game.oxygen = 10
				await get_tree().create_timer(1.3).timeout
				_check(game.oxygen == 0 and game._vitals().vitals.health < 100, "Breach did not drain oxygen/health")
				_check(game.use_supply("oxygen"), "Oxygen canister failed")
				await _snapshot()
			4:
				_clear()
				game.body.position = game.CENTERS[1] + Vector3(8, 0.1, -2)
				_check(game.interact() and game.reactor_online, "Reactor repair failed")
			5:
				await game.travel(0)
				_clear()
				game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -12)
				_check(game.interact() and game.intel, "Navigation chart recovery failed")
				game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
				_check(game.interact() and game.extracted, "Jump completion failed")
				if game.extracted: extractions += 1
			6: await _snapshot()
			7:
				game._vitals().set_health(0)
				_check(game.load_run(), "Completed-save rewind failed")
				await _settle()
				saves += 1
				_check(game.extracted and not game._vitals().is_dead, "Living completed save did not replace death")
			8:
				game.restart()
				await _settle()
				restarts += 1
				game.select_weapon(1)
				await _snapshot()
			9: await game.travel(1)
		_check(game.manager.entities.size() == 7 and game.enemy_bodies.size() <= 2, "Ship registry or puppet count grew")
		_check(game.streamer.loaded_cells() == [StringName("scifi_%d" % game.sector)] and game.navigation_ready, "Wrong ship sector or navigation")
		cycles += 1
		if cycles % 10 == 0: _sample()
		await get_tree().create_timer(2).timeout
	_sample()
	var warmup:int = 0
	for i in samples.size():
		if samples[i].seconds >= 60: warmup = i; break
	if samples[-1].static_bytes - samples[warmup].static_bytes > 32 * 1024 * 1024: failures.append("Memory growth exceeded 32 MiB")
	if samples[-1].nodes > samples[warmup].nodes + 40: failures.append("Node growth exceeded ship encounter variation")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/scifi_production_soak" + suffix)
	_write(true)
	print("SCIFI PRODUCTION SOAK: %d cycles, %.1f seconds, %d saves, %d restarts, %d jumps, %d failures" % [cycles, _elapsed(), saves, restarts, extractions, failures.size()])
	for failure in failures: push_error(failure)
	get_tree().quit(0 if failures.is_empty() else 1)
func _elapsed() -> float: return (Time.get_ticks_msec() - started) / 1000.0
func _sample() -> void:
	samples.append({"seconds":_elapsed(), "cycles":cycles, "nodes":get_tree().get_node_count(), "objects":int(Performance.get_monitor(Performance.OBJECT_COUNT)), "static_bytes":OS.get_static_memory_usage(), "entities":game.manager.entities.size()})
	_write(false)
func _write(complete:bool) -> void:
	var report := FileAccess.open("res://scifi-soak-report.json", FileAccess.WRITE)
	if report: report.store_string(JSON.stringify({"complete":complete, "requested_seconds":duration, "elapsed_seconds":_elapsed(), "cycles":cycles, "saves":saves, "restarts":restarts, "extractions":extractions, "failures":failures, "samples":samples, "engine":Engine.get_version_info(), "platform":OS.get_name(), "runtime_manifest_sha256":FileAccess.get_sha256("res://validation-runtime.json") if FileAccess.file_exists("res://validation-runtime.json") else ""}, "\t"))
