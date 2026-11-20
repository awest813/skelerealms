extends Node
## Real-time combat/stream/save/evacuation loops. Heals only at phase boundaries.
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
	_check(false, "Zombie scene did not settle")
func _snapshot() -> void:
	var state:Dictionary = game.save().duplicate(true)
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	var rounds:int = weapon.get_total_ammo()
	var condition:float = weapon.condition
	var dead:Array[bool] = []
	for enemy in game.enemies: dead.append(enemy.get_node("VitalsComponent").is_dead)
	_check(game.save_run(), "Zombie save failed")
	game.supplies.lure += 50
	game.infection = 90
	_check(game.load_run(), "Zombie restore failed")
	await _settle()
	saves += 1
	_check(game.supplies == state.supplies and game.samples_collected == state.samples_collected and game.extracted == state.extracted, "Objectives or supplies changed on restore")
	_check(absf(game.infection - state.infection) < 0.1, "Infection changed on restore")
	_check(weapon.get_total_ammo() == rounds and absf(weapon.condition - condition) < 0.001, "Weapon state changed on restore")
	_check(not game.controller.trigger_held and not game.controller.aiming, "Input survived restore")
	for i in 12: _check(game.enemies[i].get_node("VitalsComponent").is_dead == dead[i], "Zombie death changed on restore")
func _clear_and_collect() -> void:
	for sector in 2:
		await game.travel(sector)
		for i in range(sector * 6, sector * 6 + 6): game.enemies[i].get_node("VitalsComponent").set_health(0)
		game._refresh_dead()
		game.body.position = game.CENTERS[sector] + Vector3(0, 0.1, -12)
		_check(game.interact(), "Medical sample recovery failed")
func _run() -> void:
	seed(14813)
	game = load("res://zombie.tscn").instantiate()
	game.save_slot = "zombie_production_soak"
	add_child(game)
	await _settle()
	game.streamer._manager.max_cached_chunks = 1
	started = Time.get_ticks_msec()
	_sample()
	while _elapsed() < duration and failures.is_empty():
		game._vitals().set_health(100)
		match cycles % 8:
			0:
				game.restart()
				await _settle()
				restarts += 1
				_check(game.infection == 0 and game.supplies.lure == 3 and not game.extracted, "Restart failed")
				await game.travel(1)
				game.camera.look_at(game.enemies[8].position + Vector3(0, 0.9, 0), Vector3.UP)
				game.attack()
				game.controller.release_trigger()
				_check(not game.alerts.is_empty(), "Gunshot did not attract infected")
			1:
				_check(game.throw_lure(), "Noisemaker failed")
				game.infection = 42
				_check(game.use_supply("antidote") and game.infection == 0, "Antidote failed")
			2: await _snapshot()
			3: await _clear_and_collect()
			4:
				await game.travel(0)
				game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
				_check(game.interact(), "Evacuation call failed")
				# Keep the unattended operator alive through the reinforcement hold.
				# Real bite/infection/cover behavior is exercised by integration tests.
				game.player.get_node("CombatantComponent").invincible = true
				await get_tree().create_timer(3).timeout
				await _snapshot()
			5:
				game.body.position.x += 5
				await get_tree().create_timer(0.2).timeout
				_check(not game.evac_called and game.evac_seconds == 0, "Leaving beacon did not cancel evacuation")
				game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
				game.interact()
				await get_tree().create_timer(10.3).timeout
				_check(game.extracted, "Timed evacuation failed")
				game.player.get_node("CombatantComponent").invincible = false
				if game.extracted: extractions += 1
			6: await _snapshot()
			7:
				game._vitals().set_health(0)
				_check(game.load_run(), "Rewind failed")
				await _settle()
				saves += 1
				_check(not game._vitals().is_dead and game.extracted, "Completed living save did not replace death")
		_check(game.manager.entities.size() == 13, "Persistent population grew")
		_check(game.enemy_bodies.size() <= 6, "Active horde grew")
		_check(game.streamer.loaded_cells() == [StringName("zombie_%d" % game.sector)], "Wrong zombie cell mounted")
		cycles += 1
		if cycles % 8 == 0: _sample()
		await get_tree().create_timer(2).timeout
	_sample()
	var warmup:int = 0
	for i in samples.size():
		if samples[i].seconds >= 60: warmup = i; break
	if samples[-1].static_bytes - samples[warmup].static_bytes > 32 * 1024 * 1024: failures.append("Memory growth exceeded 32 MiB")
	if samples[-1].nodes > samples[warmup].nodes + 80: failures.append("Node growth exceeded six-zombie variation budget")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/zombie_production_soak" + suffix)
	_write(true)
	print("ZOMBIE PRODUCTION SOAK: %d cycles, %.1f seconds, %d saves, %d restarts, %d extractions, %d failures" % [cycles, _elapsed(), saves, restarts, extractions, failures.size()])
	for failure in failures: push_error(failure)
	get_tree().quit(0 if failures.is_empty() else 1)
func _elapsed() -> float: return (Time.get_ticks_msec() - started) / 1000.0
func _sample() -> void:
	samples.append({"seconds": _elapsed(), "cycles": cycles, "nodes": get_tree().get_node_count(), "objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)), "static_bytes": OS.get_static_memory_usage(), "entities": game.manager.entities.size()})
	_write(false)
func _write(complete:bool) -> void:
	var report := FileAccess.open("res://zombie-soak-report.json", FileAccess.WRITE)
	if report:
		report.store_string(JSON.stringify({"complete": complete, "requested_seconds": duration, "elapsed_seconds": _elapsed(), "cycles": cycles, "saves": saves, "restarts": restarts, "extractions": extractions, "failures": failures, "samples": samples, "engine": Engine.get_version_info(), "platform": OS.get_name(), "runtime_manifest_sha256": FileAccess.get_sha256("res://validation-runtime.json") if FileAccess.file_exists("res://validation-runtime.json") else ""}, "\t"))
