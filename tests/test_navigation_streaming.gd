extends GutTest
## Real NavigationServer3D regions and an agent crossing streamed cell seams.

var streamer:CellStreamer
var origin:Node3D
var cell_path:String = "user://production_nav_cell.tscn"
var agents:Array[Node] = []
var viewport:SubViewport

func before_each() -> void:
	# Navigation maps belong to World3D. Keep this fixture independent of other
	# suites' camera/world lifetimes and background navigation synchronization.
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child_autofree(viewport)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = NavigationMesh.new()
	region.navigation_mesh.set_vertices(PackedVector3Array([
		Vector3(-16, 0, -16), Vector3(16, 0, -16), Vector3(16, 0, 16), Vector3(-16, 0, 16)]))
	region.navigation_mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	var scene := PackedScene.new()
	assert_eq(scene.pack(region), OK)
	assert_eq(ResourceSaver.save(scene, cell_path), OK)
	region.free()
	origin = Node3D.new()
	origin.position = Vector3(16, 0, 16)
	viewport.add_child(origin)
	streamer = CellStreamer.new()
	viewport.add_child(streamer)
	NavigationServer3D.map_set_active(streamer.get_world_3d().navigation_map, true)
	streamer.set_process(false)
	var space := WorldspaceDefinition.new()
	space.id = &"navigation_test"
	space.cell_size = 32
	space.active_radius = 1
	space.preload_radius = 1
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("nav_%d" % i)
		cell.scene_path = cell_path
		cell.grid_position = Vector2i(i, 0)
		space.cells.append(cell)
	assert_true(streamer.start(space))

func after_each() -> void:
	# Agents retain navigation query objects until the server observes their
	# removal. Dispose them before draining region/map synchronization.
	for actor in agents:
		if is_instance_valid(actor): actor.free()
	agents.clear()
	await streamer.stop_and_wait()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationServer3D.map_force_update(streamer.get_world_3d().navigation_map)
	DirAccess.remove_absolute(cell_path)

func _sync_navigation() -> void:
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationServer3D.map_force_update(streamer.get_world_3d().navigation_map)
	# Newer servers publish navigation iterations asynchronously. Wait for the
	# actual requested topology instead of assuming two frames always suffice.
	for frame in 120:
		var route := _path()
		if streamer.loaded_cells().is_empty():
			if route.is_empty(): return
		elif route.size() >= 2 and absf(route[-1].x - 56.0) < 0.1:
			return
		await get_tree().physics_frame

func _path() -> PackedVector3Array:
	return NavigationServer3D.map_get_path(streamer.get_world_3d().navigation_map, Vector3(8, 0, 16), Vector3(56, 0, 16), true)

func test_adjacent_streamed_regions_form_traversable_path() -> void:
	await streamer.update_origin(origin.position)
	await _sync_navigation()
	var route := _path()
	assert_true(route.size() >= 2)
	if not route.is_empty():
		assert_almost_eq(route[-1].x, 56.0, 0.1, "The route must reach the other cell, not stop at the seam.")

func test_navigation_agent_crosses_cell_boundary() -> void:
	await streamer.update_origin(origin.position)
	await _sync_navigation()
	var actor := Node3D.new()
	actor.position = Vector3(8, 0, 16)
	var agent := NavigationAgent3D.new()
	agent.path_desired_distance = 0.3
	agent.target_desired_distance = 0.4
	actor.add_child(agent)
	viewport.add_child(actor)
	agents.append(actor)
	agent.target_position = Vector3(56, 0, 16)
	for frame in 240:
		await get_tree().physics_frame
		if agent.is_navigation_finished(): break
		actor.position = actor.position.move_toward(agent.get_next_path_position(), 0.4)
	assert_true(actor.position.x > 55.0, "The agent must cross the cell seam and reach its destination.")

func test_regions_unregister_on_unload_and_reconnect_after_return() -> void:
	await streamer.update_origin(origin.position)
	await _sync_navigation()
	assert_false(_path().is_empty())
	await streamer.update_origin(Vector3(512, 0, 512))
	await _sync_navigation()
	assert_true(_path().is_empty(), "Unloaded regions must not leave ghost navigation.")
	await streamer.update_origin(origin.position)
	await _sync_navigation()
	var route := _path()
	assert_false(route.is_empty())
	if not route.is_empty(): assert_almost_eq(route[-1].x, 56.0, 0.1)

func test_automatic_origin_tracking_refreshes_only_after_movement() -> void:
	streamer.origin_node = origin
	streamer.origin_poll_interval = 0
	streamer.origin_update_distance = 4
	streamer._process(0.1)
	for frame in 300:
		await get_tree().process_frame
		if streamer._has_origin and not streamer._automatic_pending: break
	assert_true(streamer._has_origin)
	assert_has(streamer.loaded_cells(), &"nav_0")
	watch_signals(streamer)
	streamer._process(0.1)
	assert_signal_not_emitted(streamer, "origin_updated")
	origin.position = Vector3(512, 0, 512)
	streamer._process(0.1)
	for frame in 300:
		await get_tree().process_frame
		if not streamer._automatic_pending: break
	assert_true(streamer.loaded_cells().is_empty())
	assert_eq(streamer.get_diagnostics().loading, 0)

func test_invalid_start_keeps_current_stream_and_stop_resets_tracking() -> void:
	var current := streamer.worldspace
	assert_false(streamer.start(null))
	assert_eq(streamer.worldspace, current)
	streamer.stop()
	assert_false(streamer._has_origin)
	assert_false(streamer._automatic_pending)
	assert_eq(streamer.get_diagnostics().worldspace, "")


func test_cover_requires_occlusion_a_clear_peek_and_active_navigation() -> void:
	await streamer.update_origin(origin.position)
	await _sync_navigation()
	var wall := StaticBody3D.new()
	wall.position = Vector3(30, 0.7, 16)
	var shape := BoxShape3D.new()
	shape.size = Vector3(1, 1.4, 2)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	wall.add_child(collision)
	viewport.add_child(wall)
	var exposed := SKCoverPoint.new()
	exposed.position = Vector3(13, 0, 24)
	viewport.add_child(exposed)
	var cover := SKCoverPoint.new()
	cover.position = Vector3(25, 0, 16)
	cover.peek_offset = Vector3(0, 0, 5)
	viewport.add_child(cover)
	var candidates:Array[SKCoverPoint] = [exposed, cover]
	var world := cover.get_world_3d()
	var start := Vector3(8, 0, 16)
	var threat := Vector3(56, 1.1, 16)
	await get_tree().physics_frame
	assert_eq(SKCoverSelector.find_cover(world, start, threat, candidates, 50), cover)
	cover.aim_height = 0.9
	shape.size.z = 24
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_null(SKCoverSelector.find_cover(world, start, threat, [cover], 50),
		"Reject cover whose firing position is blocked.")
	shape.size.z = 2
	await streamer.update_origin(Vector3(512, 0, 512))
	await _sync_navigation()
	assert_null(SKCoverSelector.find_cover(world, start, threat, candidates, 50),
		"Unload invalidates the tactical route.")
