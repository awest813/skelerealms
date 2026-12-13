extends Node
## Real-time production profile: combat, ammunition, needs, rewards, saves,
## restart and sector churn. Run in a dedicated host via verify_post_apoc_soak.ps1.

var duration:float = 1800
var report_path:String = "res://post-apoc-soak-report.json"
var game:Node3D
var started:int
var cycles:int = 0
var saves:int = 0
var restarts:int = 0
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
	_check(false, "Encounter did not settle")

func _run() -> void:
	game = load("res://post_apoc.tscn").instantiate()
	game.save_slot = "post_apoc_production_soak"
	add_child(game)
	await _settle()
	game.streamer._manager.max_cached_chunks = 1
	started = Time.get_ticks_msec()
	_sample()
	while (Time.get_ticks_msec() - started) / 1000.0 < duration and failures.is_empty():
		if cycles > 0 and cycles % 12 == 0:
			game.restart()
			await _settle()
			restarts += 1
			_check(game.supplies.food == 2 and game.supplies.medkit == 2, "Restart failed to reset supplies")
		game._vitals().set_health(100)
		await game.travel(1 - game.sector)
		game._needs().set_need(&"hunger", 0.6)
		game._needs().set_need(&"thirst", 0.65)
		var before:Array[int] = []
		for enemy in game.enemies: before.append(enemy.get_node("WeaponComponent").get_total_ammo())
		# Let real AI/weapon/physics ticks execute between transitions. The
		# harness heals only at cycle boundaries; game AI remains enabled.
		await get_tree().create_timer(2).timeout
		for i in 4:
			_check(game.enemies[i].get_node("WeaponComponent").get_total_ammo() <= before[i], "AI created ammunition")
		if cycles % 4 == 0:
			var target:SKEntity = game.enemies[game.sector * 2]
			target.get_node("VitalsComponent").set_health(0)
			game._refresh_dead()
			game.body.position = target.position
			game.interact()
			_check(target.get_node("InventoryComponent").currencies.get(&"scrap", 0) == 0, "Corpse scavenging left its reward behind")
		if cycles % 3 == 0:
			var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
			var target:SKEntity = game.enemies[game.sector * 2 + 1]
			game.camera.look_at(target.position + Vector3(0, 0.9, 0), Vector3.UP)
			game.controller.release_trigger()
			game.attack()
			game.controller.release_trigger()
			if weapon.get_ready_ammo() == 0: weapon.start_reload()
		if cycles % 5 == 0:
			var supplies:Dictionary = game.supplies.duplicate()
			var gold:int = game._inventory().currencies.get(&"scrap", 0)
			var hunger:float = game._needs().get_need(&"hunger")
			var reputation:int = game.warden_reputation()
			var dead:Array[bool] = []
			for enemy in game.enemies: dead.append(enemy.get_node("VitalsComponent").is_dead)
			_check(game.save_run(), "Disk save failed")
			game.supplies.medkit += 50
			game._needs().set_need(&"hunger", 1)
			_check(game.load_run(), "Disk restore failed")
			await _settle()
			saves += 1
			_check(game.supplies == supplies, "Consumables changed on restore")
			_check(game._inventory().currencies.get(&"scrap", 0) == gold, "Currency changed on restore")
			_check(absf(game._needs().get_need(&"hunger") - hunger) < 0.01, "Needs changed on restore")
			_check(game.warden_reputation() == reputation, "Warden reputation changed on restore")
			for i in 4: _check(game.enemies[i].get_node("VitalsComponent").is_dead == dead[i], "Death state changed on restore")
		_check(game.manager.entities.size() == 6, "Actor count changed")
		_check(absi(game.warden_reputation()) <= CovenSystem.OPINION_MAX, "Reputation left its bounds")
		_check(game.streamer.loaded_cells() == [StringName("waste_%d" % game.sector)], "Wrong sector mounted")
		cycles += 1
		if cycles % 15 == 0: _sample()
	_sample()
	var warmup:int = 0
	for i in samples.size():
		if samples[i].seconds >= 60:
			warmup = i
			break
	if samples[-1].static_bytes - samples[warmup].static_bytes > 32 * 1024 * 1024: failures.append("Memory growth exceeded 32 MiB after warm-up")
	if samples[-1].nodes > samples[warmup].nodes + 24: failures.append("Live node growth exceeded encounter variation budget")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/post_apoc_production_soak" + suffix)
	_write(true)
	print("POST APOC PRODUCTION SOAK: %d cycles, %.1f seconds, %d saves, %d restarts, %d failures" % [cycles, _elapsed(), saves, restarts, failures.size()])
	for failure in failures: push_error(failure)
	get_tree().quit(0 if failures.is_empty() else 1)

func _elapsed() -> float:
	return (Time.get_ticks_msec() - started) / 1000.0

func _sample() -> void:
	samples.append({"seconds": _elapsed(), "cycles": cycles, "nodes": get_tree().get_node_count(), "objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"static_bytes": OS.get_static_memory_usage(), "actors": game.manager.entities.size()})
	_write(false)

func _write(complete:bool) -> void:
	var report := FileAccess.open(report_path, FileAccess.WRITE)
	if report:
		report.store_string(JSON.stringify({"complete": complete, "requested_seconds": duration, "elapsed_seconds": _elapsed(), "cycles": cycles,
			"saves": saves, "restarts": restarts, "failures": failures, "samples": samples, "engine": Engine.get_version_info(), "platform": OS.get_name(),
			"runtime_manifest_sha256": FileAccess.get_sha256("res://validation-runtime.json") if FileAccess.file_exists("res://validation-runtime.json") else ""}, "\t"))
