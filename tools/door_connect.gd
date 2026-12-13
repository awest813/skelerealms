extends EditorInspectorPlugin


const NODE_3D_VIEWPORT_CLASS_NAME = "Node3DEditorViewport"

var p:EditorPlugin
var _viewports:Array[Node] = []
var _cams:Array[Camera3D] = []


func _can_handle(object:Object) -> bool:
	return object is Door


func _parse_begin(obj:Object) -> void:
	var go_to_button:Button = Button.new()
	go_to_button.text = "Jump to door location"
	go_to_button.pressed.connect(func(): _jump_to_door_location(obj as Door))
	add_custom_control(go_to_button)
	var set_position_button:Button = Button.new()
	set_position_button.text = "Set position data"
	set_position_button.pressed.connect(func(): _set_position(obj as Door))
	add_custom_control(set_position_button)


func _jump_to_door_location(obj:Door) -> void:
	if obj.destination_instance == null:
		push_warning("DoorConnect: door '%s' has no destination." % obj.name)
		return
	var path = ProjectSettings.get_setting("skelerealms/worlds_path", "res://worlds")
	var res = _find_world(path, obj.destination_instance.world)
	if res == "":
		push_warning("DoorConnect: destination world '%s' not found under '%s'." % [obj.destination_instance.world, path])
		return
	# Workaround from https://github.com/godotengine/godot/issues/75669#issuecomment-1621230016
	p.get_editor_interface().open_scene_from_path.call_deferred(res)
	p.get_editor_interface().edit_resource.call_deferred(load(res)) # switch tab
	p.get_editor_interface().set_main_screen_editor.call_deferred("3D")


func _set_position(obj:Door) -> void:
	# obj.owner is null when the Door itself is the edited scene root.
	var scene_root := p.get_editor_interface().get_edited_scene_root()
	var world_id := ""
	if scene_root:
		world_id = scene_root.name
	elif obj.owner:
		world_id = obj.owner.name
	# Creates the instance when missing (previously a null crash) and records
	# rotation too, so arrivals face the right way.
	SKWorldAuthoring.sync_door(obj, world_id)


## Static: pure directory search, no editor state needed (unit-testable).
## Matches the world id exactly, like [WorldLoader] (previously "town" could
## open "town_hall.tscn" or even a ".import" file).
static func _find_world(path:String, target:String) -> String:
	return SKWorldAuthoring.scan_worlds(path).get(String(target), "")


func _init(plug:EditorPlugin) -> void:
	p = plug
	_populate_data()


func _populate_data() -> void:
	_find_viewports(p.get_editor_interface().get_base_control())
	for v in _viewports:
		_find_cameras(v)


func _find_viewports(n:Node) -> void:
	if n.get_class() == NODE_3D_VIEWPORT_CLASS_NAME:
		_viewports.append(n)
		return
	
	for c in n.get_children():
		_find_viewports(c)


func _find_cameras(n:Node) -> void:
	if n is Camera3D:
		_cams.append(n)
		return
	
	for c in n.get_children():
		_find_cameras(c)
