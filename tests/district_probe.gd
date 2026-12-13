extends SceneTree
## Executed as a standalone script in the prepared host, twice for cold restore.

var district:Node3D
var failures:Array[String] = []
var frame_ms:Array[float] = []
var max_static_bytes := 0
var max_video_bytes := 0
var max_nodes := 0
var max_draw_calls := 0
var max_mounted := 0
var max_loaded := 0
var visited:Dictionary = {}
var declared_cells := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(condition:bool, detail:String) -> void:
	if not condition and not failures.has(detail):
		failures.append(detail)

func _run() -> void:
	var mode := "record"
	if not OS.get_cmdline_user_args().is_empty():
		mode = OS.get_cmdline_user_args()[0]
	var save_system := root.get_node("SaveSystem")
	var quests := root.get_node("QuestSystem")
	district = load("res://district.tscn").instantiate()
	district.automated = true
	district.save_slot = "district_probe"
	if mode == "scale":
		district.columns = 16
		district.rows = 12
	declared_cells = district.columns * district.rows
	root.add_child(district)
	for frame in 600:
		await process_frame
		if district.ready_to_play:
			break
	_check(district.ready_to_play, "District did not finish mounting")
	if district.ready_to_play:
		_check(district._sentry_vitals().vitals.health == 100.0 and not district.dispatch_recovered,
			"A fresh district read camp state from an earlier slot before explicit load")
		if mode == "record" or mode == "scale":
			_check(district.streamer.worldspace.validate_content().is_empty(), "District has invalid authored cell references")
		if mode == "scale":
			await _traverse(1000, true, 740)
			await _traverse(32, true)
			_check(visited.size() >= 20, "Scale route crossed too few distinct cells")
			_check(max_mounted <= 9 and max_loaded <= 30, "Scale route exceeded the streaming budget")
			_check(district.streamer.get_diagnostics().failed.is_empty(), "Scale route had failed cell loads")
		elif mode == "restore":
			_check(save_system.load_slot(district.save_slot), "Fresh process could not load the slot")
			for frame in 600:
				await process_frame
				if not district.restoring:
					break
			_check(not district.restoring and district.walker.position.x > 350, "Saved location did not remount")
			_check(district.streamer.get_mounted_cell(&"burnside_5") != null, "Saved destination collision cell missing")
			if "--require-exploration" in OS.get_cmdline_user_args():
				_check(district.map.discovered_count(&"burnside_district") == 6, "Exploration did not survive a cold load")
				var pin:Variant = district.map.get_waypoint(&"burnside_district")
				_check(pin is Vector3 and absf(pin.x - 32) < 3, "Waypoint did not survive a cold load")
			await _traverse(32, true)
			_confirm_camp(quests)
		else:
			await _traverse(32, false)
			district.map.set_waypoint(&"burnside_district", district.walker.position)
			_check(district.interact(), "First pulse was rejected")
			_check(district._sentry_vitals().vitals.health == 50.0, "Pulse did not hit the sentry hurtbox")
			_check(district.interact() and district.interact(), "Camp combat and pickup did not complete")
			_confirm_camp(quests)
			await _walk_navigation_seam()
			await _traverse(360, true)
			_check(not district.streamer.loaded_cells().has(&"burnside_0"), "Camp remained mounted")
			_check(district.streamer.get_mounted_cell(&"burnside_0") == null and not is_instance_valid(district._camp), "Camp view survived unload")
			_check(district.streamer._manager.get_chunk_at_world(Vector3(32, 0, 32)) == null, "Camp chunk was not evicted")
			await _check_unloaded_collision()
			if mode == "record":
				_check(save_system.save(district.save_slot), "Could not commit district save")
			await _traverse(32, true)
			_confirm_camp(quests)
		await district.streamer.stop_and_wait()
	district.free()
	await process_frame
	await physics_frame
	var report := FileAccess.open("res://district-%s.json" % mode, FileAccess.WRITE)
	if report:
		report.store_string(JSON.stringify(_summary(), "\t"))
		report.close()
	else:
		_check(false, "Could not write district report")
	for error in failures:
		push_error(error)
	print("DISTRICT %s: %s" % [mode, "PASS" if failures.is_empty() else "FAIL"])
	quit(0 if failures.is_empty() else 1)

func _confirm_camp(quests:Node) -> void:
	_check(district.sentry_disabled and district.dispatch_recovered, "Camp flags were lost")
	_check(district._sentry_vitals().vitals.health == 0.0, "Saved sentry health was lost")
	_check(district.manager.get_entity(&"burnside_packet") == null, "Consumed dispatch entity was restored")
	_check(quests.get_quest_status(&"burnside_dispatch") == "completed", "Quest completion was lost")
	var camp:Node3D = district._camp
	_check(is_instance_valid(camp) and camp.get_node_or_null("Sentry") == null and camp.get_node_or_null("Dispatch") == null,
		"Camp remount respawned the sentry or dispatch")
	_check(not district.interact(), "Camp interaction was repeatable after completion")

func _walk_navigation_seam() -> void:
	var map:RID = district.walker.get_world_3d().navigation_map
	var end := Vector3(68, 0, 32)
	var route := PackedVector3Array()
	for frame in 120:
		await physics_frame
		route = NavigationServer3D.map_get_path(map, district.walker.position, end, true)
		if not route.is_empty() and absf(route[-1].x - end.x) < 0.2:
			break
	_check(not route.is_empty() and absf(route[-1].x - end.x) < 0.2, "Navigation terminated before the adjacent cell")
	district.scout.target_position = end
	for frame in 600:
		await physics_frame
		if district.walker.position.x > 66:
			break
		var next:Vector3 = district.scout.get_next_path_position() - district.walker.position
		district.drive = Vector2(next.x, next.z).normalized()
		_check(district.walker.position.y > -3, "Walker fell through a cell seam")
	district.drive = Vector2.ZERO
	_check(district.walker.position.x > 66, "Navigation agent did not cross the seam")

func _traverse(target:float, fast:bool, z:float = 32) -> void:
	district.fast = fast
	var destination := Vector2(target, z)
	var start := Vector2(district.walker.position.x, district.walker.position.z)
	var heading := (destination - start).normalized()
	district.drive = heading
	var before := Time.get_ticks_usec()
	var seconds := 15.0 + start.distance_to(destination) / (28.0 if fast else 5.0)
	var deadline := before + int(seconds * 1_000_000)
	while Time.get_ticks_usec() < deadline:
		await process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append((now - before) / 1000.0)
		before = now
		_sample_peaks()
		var position:Vector3 = district.walker.position
		_check(position.y > -3, "Walker fell through streamed terrain")
		var coords := Vector2i(floori(position.x / 64), floori(position.z / 64))
		var cell_id:StringName = district.cell_id(coords)
		visited[cell_id] = true
		_check(district.streamer.get_mounted_cell(cell_id) != null, "Walker reached a cell before its scene mounted")
		if heading.dot(destination - Vector2(position.x, position.z)) <= 0 or not failures.is_empty():
			break
	district.drive = Vector2.ZERO
	# The camp/destination signal is asynchronous when the route ends between polls.
	for frame in 12:
		await physics_frame
	_check(Vector2(district.walker.position.x, district.walker.position.z).distance_to(destination) < 3,
		"Traversal did not reach its destination")

func _check_unloaded_collision() -> void:
	await physics_frame
	var world:World3D = district.walker.get_world_3d()
	var query := PhysicsRayQueryParameters3D.create(Vector3(32, 10, 32), Vector3(32, -10, 32))
	_check(world.direct_space_state.intersect_ray(query).is_empty(), "Unloaded camp left ghost terrain collision")
	var on_road := NavigationServer3D.map_get_closest_point(world.navigation_map, Vector3(32, 0, 32))
	_check(on_road.x > 192, "Unloaded camp left ghost road navigation")

func _sample_peaks() -> void:
	max_static_bytes = maxi(max_static_bytes, OS.get_static_memory_usage())
	max_video_bytes = maxi(max_video_bytes, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	max_nodes = maxi(max_nodes, get_node_count())
	max_draw_calls = maxi(max_draw_calls, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var streaming:Dictionary = district.streamer.get_diagnostics()
	max_mounted = maxi(max_mounted, streaming.mounted.size())
	max_loaded = maxi(max_loaded, streaming.loaded)

func _summary() -> Dictionary:
	frame_ms.sort()
	return {"engine": Engine.get_version_info().string, "display": DisplayServer.get_name(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"resolution": [root.size.x, root.size.y], "frames": frame_ms.size(),
		"p95_frame_ms": _percentile(0.95), "p99_frame_ms": _percentile(0.99),
		"max_frame_ms": frame_ms[-1] if not frame_ms.is_empty() else 0.0,
		"peak_godot_static_bytes": max_static_bytes, "peak_renderer_video_bytes": max_video_bytes,
		"peak_draw_calls": max_draw_calls, "peak_nodes": max_nodes, "declared_cells": declared_cells,
		"visited_cells": visited.size(), "peak_mounted": max_mounted, "peak_loaded": max_loaded, "failures": failures}

func _percentile(fraction:float) -> float:
	return frame_ms[ceili(frame_ms.size() * fraction) - 1] if not frame_ms.is_empty() else 0.0
