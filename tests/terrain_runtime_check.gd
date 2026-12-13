extends SceneTree
## Reopens the files produced by editor_terrain_check.gd in a game process.


func _initialize() -> void:
	_check_terrain.call_deferred()


func _check_terrain() -> void:
	var world := ResourceLoader.load("res://terrain_fixture_world.tres") as WorldspaceDefinition
	if world == null or not world.validate_content().is_empty():
		push_error("Terrain fixture world could not reload.")
		quit(1)
		return
	var cell := world.get_cell(Vector2i(-2, 1))
	var mount := Node3D.new()
	root.add_child(mount)
	var adapter := CellChunkAdapter.new(mount, world.cell_size)
	var chunk := SKChunk.new(cell.grid_position)
	chunk.data = {"scene": load(cell.scene_path)}
	adapter.mount(chunk)
	await physics_frame
	await physics_frame
	var terrain := mount.get_child(0).get_node("Terrain") as Node3D
	var center := world.cell_center(cell.grid_position)
	var height := _ray_height(mount, center)
	var edge := _ray_height(mount, center + Vector3(world.cell_size * 0.5 - 1.0, 0, 0))
	var outside := _ray_height(mount, center + Vector3(world.cell_size * 0.5 + 1.0, 0, 0))
	# The fixture stores a 3 m height sample at cell center and a flat border.
	var passed := is_equal_approx(height, 3.0) and is_zero_approx(edge) and is_nan(outside)
	passed = passed and is_equal_approx(terrain.global_position.x, center.x)
	if passed:
		print("TERRAIN RUNTIME: height persisted, collision matches streamed cell")
	else:
		push_error("Terrain collision mismatch: center %s, edge %s, outside %s" % [height, edge, outside])
	adapter.unmount(chunk)
	await process_frame
	mount.queue_free()
	if passed:
		passed = await _check_preview(world, cell)
	if passed:
		passed = await _check_interior_preview()
	if passed:
		passed = await _check_streamed_arrival(world, cell)
	if passed:
		passed = _check_private_terrain()
	quit(0 if passed else 1)


func _ray_height(mount:Node3D, point:Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 20, point + Vector3.DOWN * 20)
	var hit := mount.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position.y if not hit.is_empty() else NAN


func _check_preview(world:WorldspaceDefinition, cell:CellDefinition) -> bool:
	var request := ConfigFile.new()
	request.set_value("preview", "world", world.resource_path)
	request.set_value("preview", "cell", cell.grid_position)
	if request.save("user://skelerealms_world_preview.cfg") != OK:
		push_error("Could not save preview test request.")
		return false
	var preview := (load("res://addons/skelerealms/tools/world_preview.tscn") as PackedScene).instantiate()
	root.add_child(preview)
	var streamer := preview.get_node("CellStreamer")
	await streamer.origin_updated
	var passed := streamer.get_mounted_cell(cell.id) != null
	if passed:
		print("WORLD PREVIEW: selected cell streamed into the preview")
	else:
		push_error("World preview failed to mount the selected cell.")
	if passed:
		passed = _check_preview_controls(preview, world.cell_center(cell.grid_position), cell.id)
	await streamer.stop_and_wait()
	preview.queue_free()
	await process_frame
	return passed


func _check_preview_controls(preview:Node3D, center:Vector3, cell_id:StringName) -> bool:
	var camera := preview.get_node("Camera3D") as Camera3D
	var streamer := preview.get_node("CellStreamer")
	var focus:Node3D = streamer.origin_node
	var toggle := InputEventKey.new()
	toggle.physical_keycode = KEY_O
	toggle.pressed = true
	root.push_input(toggle)
	var orbit_position := camera.position
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(70, 20)
	root.push_input(drag)
	var camera_offset := camera.position - center
	var orbit_works := not is_equal_approx(orbit_position.x, center.x) and not camera.position.is_equal_approx(orbit_position)
	orbit_works = orbit_works and camera.basis.z.is_equal_approx(camera_offset.normalized())
	orbit_works = orbit_works and focus.position.is_equal_approx(center) and streamer.get_mounted_cell(cell_id) != null

	var zoom := InputEventMouseButton.new()
	zoom.button_index = MOUSE_BUTTON_WHEEL_UP
	zoom.pressed = true
	var initial_size := camera.size
	root.push_input(zoom)
	var zoom_works := camera.size < initial_size
	drag.relative = Vector2(0, -1000)
	root.push_input(drag)
	zoom.button_index = MOUSE_BUTTON_WHEEL_DOWN
	for step in 18:
		root.push_input(zoom)
	# The widest orbit view still sees ground at both edges of the frame.
	for edge:float in [-0.49, 0.49]:
		var origin := camera.position + camera.basis.y * camera.size * edge
		var hit:Variant = Plane(Vector3.UP, center.y).intersects_ray(origin, -camera.basis.z)
		zoom_works = zoom_works and hit is Vector3 and origin.distance_to(hit) < camera.far
	focus.position += Vector3(20, 0, 20)
	var recenter := InputEventKey.new()
	recenter.physical_keycode = KEY_HOME
	recenter.pressed = true
	root.push_input(recenter)
	root.push_input(toggle)
	var reset_works := focus.position.is_equal_approx(center) and is_equal_approx(camera.size, initial_size)
	reset_works = reset_works and camera.basis.z.is_equal_approx(Vector3.UP)
	if orbit_works and zoom_works and reset_works:
		print("WORLD PREVIEW: orbit preserves streaming focus and controls restore the starting view")
		return true
	push_error("World preview controls failed: orbit=%s zoom=%s recenter=%s" % [orbit_works, zoom_works, reset_works])
	return false


func _check_interior_preview() -> bool:
	var room := Node3D.new()
	room.name = "PreviewTestRoom"
	room.position = Vector3(21, 4, -13)
	var marker := Marker3D.new()
	marker.name = "PreviewStart"
	marker.position = Vector3(-3, 2, 1)
	marker.rotation.y = PI / 3.0
	room.add_child(marker)
	marker.owner = room
	var authored_camera := Camera3D.new()
	authored_camera.name = "AuthoredCamera"
	authored_camera.current = true
	room.add_child(authored_camera)
	authored_camera.owner = room
	var packed := PackedScene.new()
	var path := "user://interior_preview_fixture.tscn"
	var saved := packed.pack(room) == OK and ResourceSaver.save(packed, path) == OK
	var expected_position := room.position + marker.position
	var expected_rotation := marker.rotation
	room.free()
	var request := ConfigFile.new()
	request.set_value("preview", "interior_scene", path)
	request.set_value("preview", "interior_id", &"test_room")
	if not saved or request.save("user://skelerealms_world_preview.cfg") != OK:
		push_error("Could not save the interior preview fixture.")
		return false
	var preview := (load("res://addons/skelerealms/tools/world_preview.tscn") as PackedScene).instantiate()
	root.add_child(preview)
	await process_frame
	var streamer := preview.get_node("CellStreamer")
	var camera := preview.get_node("Camera3D") as Camera3D
	var room_opened := preview.has_node("PreviewTestRoom") and streamer.worldspace == null and streamer.origin_node == null
	var starts_at_marker := camera.current and camera.projection == Camera3D.PROJECTION_PERSPECTIVE
	starts_at_marker = starts_at_marker and camera.position.is_equal_approx(expected_position) and camera.rotation.is_equal_approx(expected_rotation)
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(80, -25)
	root.push_input(drag)
	var turns := not camera.rotation.is_equal_approx(expected_rotation)
	var lift := InputEventKey.new()
	lift.physical_keycode = KEY_PAGEUP
	lift.pressed = true
	Input.parse_input_event(lift)
	for frame in 4:
		await process_frame
	var raised := camera.position.y > expected_position.y
	lift.pressed = false
	Input.parse_input_event(lift)
	await process_frame
	var recenter := InputEventKey.new()
	recenter.physical_keycode = KEY_HOME
	recenter.pressed = true
	root.push_input(recenter)
	var resets := camera.position.is_equal_approx(expected_position) and camera.rotation.is_equal_approx(expected_rotation)
	preview.queue_free()
	await process_frame
	if room_opened and starts_at_marker and turns and raised and resets:
		print("INTERIOR PREVIEW: isolated scene opens at its marker and fly controls recenter")
		return await _check_standalone_arrival(request, expected_position + Vector3(2, 1, 4))
	push_error("Interior preview failed: scene=%s start=%s look=%s fly=%s reset=%s" % [room_opened, starts_at_marker, turns, raised, resets])
	return false


func _check_standalone_arrival(request:ConfigFile, position:Vector3) -> bool:
	var rotation := Vector3(-0.25, 0.62, 0.1)
	var arrival := Transform3D(Basis.from_euler(rotation), position)
	request.set_value("preview", "arrival", arrival)
	if request.save("user://skelerealms_world_preview.cfg") != OK:
		return false
	var preview := (load("res://addons/skelerealms/tools/world_preview.tscn") as PackedScene).instantiate()
	root.add_child(preview)
	await process_frame
	var camera := preview.get_node("Camera3D") as Camera3D
	var passed := camera.current and camera.transform.is_equal_approx(arrival)
	preview.queue_free()
	await process_frame
	if passed:
		print("DOOR ARRIVAL PREVIEW: standalone scene starts at the destination pose")
	return passed


func _check_streamed_arrival(world:WorldspaceDefinition, cell:CellDefinition) -> bool:
	var request := ConfigFile.new()
	var mount := Transform3D(Basis.from_euler(Vector3(0, 0.7, 0)), Vector3(1200, 8, -1600))
	var center := world.cell_center(cell.grid_position)
	var arrival := Transform3D(Basis.from_euler(Vector3(0.15, 0.4, 0)), mount * (center + Vector3(4, 5, -2)))
	request.set_value("preview", "world", world.resource_path)
	request.set_value("preview", "streamer_transform", mount)
	request.set_value("preview", "arrival", arrival)
	if request.save("user://skelerealms_world_preview.cfg") != OK:
		return false
	var preview := (load("res://addons/skelerealms/tools/world_preview.tscn") as PackedScene).instantiate()
	root.add_child(preview)
	var streamer = preview.get_node("CellStreamer")
	await streamer.origin_updated
	var camera := preview.get_node("Camera3D") as Camera3D
	var mounted:Node3D = streamer.get_mounted_cell(cell.id)
	var passed := camera.current and camera.projection == Camera3D.PROJECTION_PERSPECTIVE
	passed = passed and camera.transform.is_equal_approx(arrival) and streamer.get_cell_coordinates(arrival.origin) == cell.grid_position
	passed = passed and mounted != null and mounted.global_position.is_equal_approx(mount * center)
	camera.position += Vector3(0, 3, 0)
	var recenter := InputEventKey.new()
	recenter.physical_keycode = KEY_HOME
	recenter.pressed = true
	root.push_input(recenter)
	passed = passed and camera.transform.is_equal_approx(arrival) and streamer.origin_node.position.is_equal_approx(arrival.origin)
	await streamer.stop_and_wait()
	preview.queue_free()
	await process_frame
	if passed:
		print("DOOR ARRIVAL PREVIEW: transformed streamer mounts the arrival cell and Home resets the pose")
	return passed


func _check_private_terrain() -> bool:
	var scene := load("res://terrain_fixture_copy.tscn") as PackedScene
	var instance := scene.instantiate()
	var data:Resource = instance.get_node("Terrain").call("get_data")
	var heightmap:Image = data.call("get_image", 0)
	var persisted := is_equal_approx(heightmap.get_pixel(64, 64).r, 7.0)
	instance.free()
	if persisted:
		print("PRIVATE TERRAIN: copied scene reloads its independently edited heightmap")
	else:
		push_error("The copied scene did not reload the private heightmap edit.")
	return persisted
