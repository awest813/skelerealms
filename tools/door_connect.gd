extends EditorInspectorPlugin

const Preview := preload("res://addons/skelerealms/tools/world_preview.gd")

var _plugin:EditorPlugin
var world_editor:Control
var _captured:DoorInstance
var _captured_label:String
var _host_layout:WorldspaceDefinition


func _init(plugin:EditorPlugin) -> void:
	_plugin = plugin


func _can_handle(object:Object) -> bool:
	return object is Door or object is CellStreamer


func _parse_begin(object:Object) -> void:
	if object is CellStreamer:
		_add_host_control(object)
		return
	var door := object as Door
	var controls := VBoxContainer.new()
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var capture := _button(controls, "Capture Arrival", func():
		status.text = _capture_arrival(door)
	)
	capture.tooltip_text = "Capture this door or its Arrival marker for use as another door's destination."
	var use := _button(controls, "Use Captured Arrival", func():
		status.text = _use_captured_arrival(door)
	)
	use.tooltip_text = "Assign the captured arrival to this door. The change is undoable."
	_button(controls, "Open Destination World", func():
		status.text = _jump_to_door_location(door)
	)
	_button(controls, "Preview Arrival", func():
		status.text = _preview_arrival(door)
	)
	var sync := _button(controls, "Sync Arrival Data", func():
		status.text = _set_position(door)
	)
	sync.tooltip_text = "Update the existing instance resource for doors that share it."
	status.text = "Captured %s" % _captured_label if _captured else ""
	controls.add_child(status)
	add_custom_control(controls)


func _add_host_control(streamer:CellStreamer) -> void:
	var controls := VBoxContainer.new()
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var host := _button(controls, "Use as Door Arrival Host", func():
		status.text = _capture_host(streamer)
	)
	host.tooltip_text = "Use this streamer's transform for door arrivals in the layout open in World Editor."
	controls.add_child(status)
	add_custom_control(controls)


func _button(parent:Control, title:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _jump_to_door_location(door:Door) -> String:
	var destination := door.destination_instance
	if destination == null or destination.world.is_empty():
		return "Choose a destination world for this door."
	var path := _find_world(_worlds_path(), destination.world)
	if path.is_empty():
		return "No unique scene matches world ID '%s' under %s." % [destination.world, _worlds_path()]
	EditorInterface.open_scene_from_path.call_deferred(path)
	EditorInterface.set_main_screen_editor.call_deferred("3D")
	return "Opening %s." % path.get_file()


func _preview_arrival(door:Door) -> String:
	if EditorInterface.is_playing_scene():
		return "Stop the running game before starting a preview."
	var request := ConfigFile.new()
	var problem := _build_arrival_preview(door.destination_instance, request)
	if not problem.is_empty():
		return problem
	var result := request.save(Preview.REQUEST)
	if result != OK:
		return "Could not write the preview request (%s)." % error_string(result)
	EditorInterface.play_custom_scene("res://addons/skelerealms/tools/world_preview.tscn")
	return "Previewing the saved destination scene from this door's arrival pose."


func _build_arrival_preview(destination:DoorInstance, request:ConfigFile) -> String:
	if not destination or destination.world.is_empty():
		return "Set this door's destination first."
	if not destination.position.is_finite() or not destination.rotation.is_finite():
		return "Set a valid arrival pose before previewing."
	var path := _find_world(_worlds_path(), destination.world)
	if path.is_empty():
		return "No unique scene matches world ID '%s'." % destination.world
	var layout := _preview_layout_for(path)
	if layout:
		var layout_path := layout.resource_path
		if layout_path.is_empty() or layout_path.contains("::") or not ResourceLoader.exists(layout_path):
			return "Save the exterior layout as a standalone resource before previewing."
		if is_instance_valid(world_editor) and world_editor.world == layout and world_editor._has_unsaved_layout():
			return "Save the exterior layout before previewing."
		var saved := ResourceLoader.load(layout_path, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
		if not saved or not _matches_host_scene(saved, path):
			return "Save the exterior layout with its arrival host before previewing."
		request.set_value("preview", "world", layout_path)
		request.set_value("preview", "streamer_transform", saved.door_arrival_host.transform)
	else:
		var issue := WorldspaceDefinition.check_cell_scene(path)
		if not issue.is_empty():
			return issue.detail
		request.set_value("preview", "interior_scene", path)
		request.set_value("preview", "interior_id", destination.world)
	request.set_value("preview", "arrival", Transform3D(Basis.from_euler(destination.rotation), destination.position))
	return ""


func _preview_layout_for(scene_path:String) -> WorldspaceDefinition:
	var current:WorldspaceDefinition = world_editor.world if is_instance_valid(world_editor) else null
	if _matches_host_scene(current, scene_path):
		return current
	return _host_layout if _matches_host_scene(_host_layout, scene_path) else null


static func _matches_host_scene(layout:WorldspaceDefinition, path:String) -> bool:
	return layout != null and layout.door_arrival_host != null and layout.door_arrival_host.scene_path == path


func _capture_arrival(door:Door) -> String:
	var root := _edited_root(door)
	if not root:
		return "Open the scene that contains this door."
	var world_id := _world_id(root)
	var cell := _selected_cell(root)
	if cell and not cell.interior:
		var result := _streamed_arrival(door, root, cell)
		if result.has("error"):
			return result.error
		_captured = result.arrival
		_captured_label = result.label
	elif world_id.is_empty():
		return "Open a registered world scene, or select and open its exterior cell from World Editor."
	else:
		_captured = _arrival_data(door, world_id)
		_captured_label = "%s · %s" % [world_id, door.name]
	return "Captured %s" % _captured_label


func _capture_host(streamer:CellStreamer) -> String:
	if not is_instance_valid(world_editor) or not world_editor.world:
		return "Open the exterior layout in World Editor before choosing its host."
	var root := _edited_root(streamer)
	var id := _world_id(root) if root else &""
	if id.is_empty():
		return "Choose a CellStreamer in a uniquely named world scene under %s." % _worlds_path()
	var pose := streamer.global_transform
	if not pose.is_finite() or is_zero_approx(pose.basis.determinant()):
		return "The arrival host needs a valid transform and nonzero scale."
	var layout:WorldspaceDefinition = world_editor.world
	var host := DoorArrivalHost.new()
	host.scene_path = root.scene_file_path
	host.streamer_path = root.get_path_to(streamer)
	host.transform = pose
	if not world_editor.set_door_arrival_host(layout, host):
		return "Apply the cell edits before changing the arrival host."
	_host_layout = layout
	return "Using %s for arrivals in %s. Save World to keep the binding." % [id, layout.id]


func _selected_cell(root:Node3D) -> CellDefinition:
	return world_editor.get_selected_cell_for_scene(root.scene_file_path) if is_instance_valid(world_editor) else null


func _streamed_arrival(door:Door, root:Node3D, cell:CellDefinition) -> Dictionary:
	var layout:WorldspaceDefinition = world_editor.world
	var coords := cell.grid_position
	var binding := layout.door_arrival_host
	var world_id := binding.scene_path.get_file().get_basename() if binding else ""
	if not binding or _find_world(_worlds_path(), world_id) != binding.scene_path:
		return {"error": "Choose Use as Door Arrival Host on this layout's CellStreamer first."}
	if not is_finite(layout.cell_size) or layout.cell_size <= 0.0:
		return {"error": "Set a positive cell size before capturing the arrival."}
	var point := _arrival_node(door)
	var ancestor := point
	while ancestor != root:
		if ancestor == null or ancestor.top_level:
			return {"error": "The Arrival marker must inherit the cell transform."}
		ancestor = ancestor.get_parent() as Node3D
	if is_zero_approx(root.global_basis.determinant()):
		return {"error": "The cell root needs a nonzero scale."}
	var mount := root.transform
	mount.origin = layout.cell_center(coords)
	var host := Transform3D.IDENTITY if root.top_level else binding.transform
	var pose := host * mount * root.global_transform.affine_inverse() * point.global_transform
	var arrival := DoorInstance.new()
	arrival.world = StringName(world_id)
	arrival.position = pose.origin
	arrival.rotation = pose.basis.orthonormalized().get_euler()
	return {"arrival": arrival, "label": "%s · cell (%d, %d) · %s" % [world_id, coords.x, coords.y, door.name]}


func _use_captured_arrival(door:Door) -> String:
	var root := _edited_root(door)
	if not root:
		return "Open the scene that contains this door."
	if not _captured:
		return "Capture an arrival on the other door first."
	if _find_world(_worlds_path(), _captured.world).is_empty():
		return "The captured world cannot be resolved. Capture the arrival again."
	var undo := _plugin.get_undo_redo()
	undo.create_action("Set Door Destination", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_property(door, &"destination_instance", _captured.duplicate())
	undo.add_undo_property(door, &"destination_instance", door.destination_instance)
	undo.commit_action()
	return "Destination set to %s. Save this scene to keep the link." % _captured_label


func _set_position(door:Door) -> String:
	var root := _edited_root(door)
	if not root:
		return "Open the scene that contains this door."
	var world_id := _world_id(root)
	var arrival:DoorInstance
	var cell := _selected_cell(root)
	if cell and not cell.interior:
		var result := _streamed_arrival(door, root, cell)
		if result.has("error"):
			return result.error
		arrival = result.arrival
		world_id = arrival.world
	elif world_id.is_empty():
		world_id = door.instance.world if door.instance and not door.instance.world.is_empty() else root.name
	if not arrival:
		arrival = _arrival_data(door, world_id)
	var undo := _plugin.get_undo_redo()
	undo.create_action("Sync Door Arrival", UndoRedo.MERGE_DISABLE, root)
	if door.instance:
		undo.add_do_property(door.instance, &"position", arrival.position)
		undo.add_undo_property(door.instance, &"position", door.instance.position)
		undo.add_do_property(door.instance, &"rotation", arrival.rotation)
		undo.add_undo_property(door.instance, &"rotation", door.instance.rotation)
		undo.add_do_property(door.instance, &"world", arrival.world)
		undo.add_undo_property(door.instance, &"world", door.instance.world)
	else:
		undo.add_do_property(door, &"instance", arrival)
		undo.add_undo_property(door, &"instance", null)
	undo.commit_action()
	if door.instance and not door.instance.resource_path.is_empty() and not door.instance.resource_path.contains("::"):
		return "Synced %s. Save the external arrival resource to keep the changes." % world_id
	return "Synced %s. Save this scene to keep the changes." % world_id


static func _edited_root(node:Node3D) -> Node3D:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	return root if root and is_instance_valid(node) and (node == root or root.is_ancestor_of(node)) else null


static func _arrival_node(door:Door) -> Node3D:
	var marker := door.get_node_or_null("Arrival") as Marker3D
	return marker if marker else door


static func _arrival_data(door:Door, world_id:StringName) -> DoorInstance:
	var point := _arrival_node(door)
	var result := DoorInstance.new()
	result.world = world_id
	result.position = point.global_position
	result.rotation = point.global_rotation
	return result


static func _worlds_path() -> String:
	return ProjectSettings.get_setting("skelerealms/worlds_path", "res://worlds")


static func _world_id(root:Node) -> StringName:
	var path := root.scene_file_path
	if path.is_empty():
		return &""
	var id := path.get_file().get_basename()
	return StringName(id) if _find_world(_worlds_path(), id) == path else &""


## A duplicate filename represents an ambiguous runtime world ID.
static func _find_world(path:String, target:String) -> String:
	if target.is_empty():
		return ""
	var matches:PackedStringArray = world_scene_index(path).get(target, PackedStringArray())
	return matches[0] if matches.size() == 1 else ""


static func world_scene_index(path:String) -> Dictionary[String, PackedStringArray]:
	var index:Dictionary[String, PackedStringArray] = {}
	_collect_world_paths(path, index)
	return index


static func _collect_world_paths(path:String, index:Dictionary[String, PackedStringArray]) -> void:
	for file_name in DirAccess.get_files_at(path):
		if file_name.get_extension() in ["tscn", "scn"]:
			var id := file_name.get_basename()
			var matches:PackedStringArray = index.get(id, PackedStringArray())
			matches.append(path.path_join(file_name))
			index[id] = matches
	for directory in DirAccess.get_directories_at(path):
		_collect_world_paths(path.path_join(directory), index)
