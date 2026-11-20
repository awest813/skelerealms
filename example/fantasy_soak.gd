extends SceneTree
## Real-time lifecycle/streaming soak. Run in its own prepared host/user directory.
## -- --duration=1800 --report=res://soak-report.json

var failures:Array[String] = []
var samples:Array[Dictionary] = []
var duration:float = 1800.0
var report_path:String = "res://soak-report.json"
var cycles:int = 0
var started:int

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--duration="):
			duration = maxf(float(arg.get_slice("=", 1)), 1.0)
		if arg.begins_with("--report="):
			report_path = arg.trim_prefix("--report=")
	_run.call_deferred()

func _run() -> void:
	var game = (load("res://fantasy.tscn") as PackedScene).instantiate()
	game.ai_enabled = false
	game.save_slot = "fantasy_soak_test"
	root.add_child(game)
	while not game.ready_to_play:
		await process_frame
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game.body.position = game.enemies[0].position + Vector3(0, 0, 1)
	game.player.position = game.body.position
	if not game.loot(): failures.append("Initial loot failed")
	game.streamer._manager.max_cached_chunks = 1
	# Exercise the current effect persistence contract alongside scene churn.
	# Main-loop scripts compile before autoload globals are registered. Resolve
	# addon scripts after startup instead of pulling their singleton dependencies
	# into the command-line main-loop's compile step.
	var globals := root.get_node("SkeleRealmsGlobal")
	var clock = load("res://addons/skelerealms/scripts/misc/timed_status_effect.gd").new()
	clock.duration = 120
	globals.status_effects[&"soak_clock"] = clock
	var effects = load("res://addons/skelerealms/scripts/components/effects_component.gd").new()
	game.player.add_component(effects)
	effects.add_effect(&"soak_clock")
	started = Time.get_ticks_msec()
	_sample(game)
	while (Time.get_ticks_msec() - started) / 1000.0 < duration:
		await game.travel(1 - game.room)
		cycles += 1
		if cycles % 30 == 0:
			var effect_remaining:float = effects.host.effects[&"soak_clock"].remaining if effects.host.has_effect(&"soak_clock") else 0.0
			game.save_run()
			if not game.load_run(): failures.append("Save restore failed at cycle %d" % cycles)
			while game.transitioning: await process_frame
			if effect_remaining > 0:
				var restored:Variant = effects.host.effects.get(&"soak_clock")
				if restored == null or absf(restored.remaining - effect_remaining) > 1.0:
					failures.append("Timed effect state changed during save/restore")
		if cycles % 90 == 0 and not effects.host.has_effect(&"soak_clock"):
			effects.add_effect(&"soak_clock")
		if game.manager.entities.size() != 3: failures.append("Actor count changed")
		if game.player.get_node("InventoryComponent").currencies.get(&"gold", 0) != 25:
			failures.append("Loot changed at cycle %d" % cycles)
		if game.enemies[0].get_node("VitalsComponent").vitals.health != 0:
			failures.append("Dead actor resurrected")
		if game.streamer.loaded_cells() != [StringName("ruins_%d" % game.room)]:
			failures.append("Wrong room mounted")
		if cycles % 30 == 0: _sample(game)
		await create_timer(1.0).timeout
	_sample(game)
	# Exclude first-minute cache warm-up; flag meaningful monotonic growth.
	if samples.size() > 3:
		var growth:float = samples[-1].static_bytes - samples[2].static_bytes
		if growth > 32 * 1024 * 1024: failures.append("Static memory grew by more than 32 MiB after warm-up")
		if samples[-1].nodes > samples[2].nodes + 8: failures.append("Live node count grew after warm-up")
	await game.streamer.stop_and_wait()
	game.free()
	await process_frame
	globals.status_effects.erase(&"soak_clock")
	_write(true)
	print("FANTASY SOAK: %d cycles, %.1f seconds, %d failures" % [cycles, (Time.get_ticks_msec() - started) / 1000.0, failures.size()])
	quit(0 if failures.is_empty() else 1)

func _sample(game:Node) -> void:
	samples.append({"seconds": (Time.get_ticks_msec() - started) / 1000.0,
		"cycles": cycles, "nodes": get_node_count(), "static_bytes": OS.get_static_memory_usage(),
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"actors": game.manager.entities.size()})
	_write(false)

func _write(complete:bool) -> void:
	var file := FileAccess.open(report_path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"complete": complete, "requested_seconds": duration,
			"elapsed_seconds": (Time.get_ticks_msec() - started) / 1000.0,
			"cycles": cycles, "failures": failures, "samples": samples,
			"engine": Engine.get_version_info(), "platform": OS.get_name(),
			"physics_engine": ProjectSettings.get_setting("physics/3d/physics_engine", ""),
			"source_manifest_sha256": FileAccess.get_sha256("res://validation-source-hashes.txt") if FileAccess.file_exists("res://validation-source-hashes.txt") else ""}, "\t"))
