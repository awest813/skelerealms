extends Node3D
## Standalone layout preview for streamed exteriors and individual interiors.

const REQUEST := "user://skelerealms_world_preview.cfg"
const ORBIT_SENSITIVITY := 0.005
const NavigationPreview := preload("res://addons/skelerealms/tools/world_navigation_preview.gd")

@onready var _streamer:CellStreamer = $CellStreamer
@onready var _focus:Node3D = $PreviewFocus
@onready var _camera:Camera3D = $Camera3D
@onready var _status:Label = $Overlay/Status

var _world:WorldspaceDefinition
var _start_cell:Vector2i
var _interior:Node3D
var _fly_start:Vector3
var _fly_rotation:Vector3
var _arrival_view := false
var _fly_speed := 6.0
var _orbit_view := false
var _orbit_yaw := PI / 4.0
var _orbit_pitch := deg_to_rad(-50.0)


func _ready() -> void:
	var request := ConfigFile.new()
	if request.load(REQUEST) != OK:
		_status.text = "Start the preview from the World Editor."
		return
	var interior_path:String = request.get_value("preview", "interior_scene", "")
	var arrival:Variant = request.get_value("preview", "arrival") if request.has_section_key("preview", "arrival") else null
	if not interior_path.is_empty():
		_open_interior(interior_path, request.get_value("preview", "interior_id", &""), arrival)
		return
	var path:String = request.get_value("preview", "world", "")
	if not ResourceLoader.exists(path):
		_status.text = "The selected world could not be loaded."
		return
	_world = ResourceLoader.load(path) as WorldspaceDefinition
	_start_cell = request.get_value("preview", "cell", Vector2i.ZERO)
	_streamer.transform = request.get_value("preview", "streamer_transform", Transform3D.IDENTITY)
	if not _streamer.start(_world):
		_world = null
		_status.text = "The selected world has layout issues. Run Validate in the World Editor."
		return
	if arrival is Transform3D:
		_arrival_view = true
		_fly_speed = clampf(_world.cell_size * 0.1, 4.0, 40.0)
		_configure_fly(arrival.origin, arrival.basis.get_euler(), _world.cell_size)
	else:
		_reset_view()
		var navigation := NavigationPreview.new()
		navigation.name = &"NavigationPreview"
		add_child(navigation)
		$Overlay/RoutePanel.show()
		navigation.configure(_camera, _streamer, $Overlay/RoutePanel/Controls)
	_streamer.origin_updated.connect(_show_diagnostics)
	_streamer.origin_node = _focus
	_show_diagnostics(_focus.position)


func _process(delta:float) -> void:
	if not _world and not _interior:
		return
	var direction := Vector2.ZERO
	direction.x = float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT))
	direction.y = float(Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_UP))
	if _is_fly_preview():
		var elevation := float(Input.is_physical_key_pressed(KEY_PAGEUP)) - float(Input.is_physical_key_pressed(KEY_PAGEDOWN))
		var movement := Vector3(direction.x, elevation, direction.y).limit_length()
		if not movement.is_zero_approx():
			_camera.position += movement.rotated(Vector3.UP, _camera.rotation.y) * _fly_speed * delta
			if _world:
				_focus.position = _camera.position
		return
	if not direction.is_zero_approx():
		var movement := Vector3(direction.x, 0, direction.y).limit_length()
		_focus.position += movement.rotated(Vector3.UP, _camera.rotation.y) * _camera.size * delta
		_update_camera()


func _unhandled_input(event:InputEvent) -> void:
	if not _world and not _interior:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_O:
				if _is_fly_preview():
					return
				_orbit_view = not _orbit_view
				_update_camera()
				_show_diagnostics(_focus.position)
			KEY_HOME:
				if _is_fly_preview():
					_reset_fly_view()
				else:
					_reset_view()
					_show_diagnostics(_focus.position)
			_: return
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		if _is_fly_preview():
			_camera.rotation.y = wrapf(_camera.rotation.y - event.relative.x * ORBIT_SENSITIVITY, -PI, PI)
			_camera.rotation.x = clampf(_camera.rotation.x - event.relative.y * ORBIT_SENSITIVITY, deg_to_rad(-85.0), deg_to_rad(85.0))
		elif _orbit_view:
			_orbit_yaw = wrapf(_orbit_yaw - event.relative.x * ORBIT_SENSITIVITY, -PI, PI)
			_orbit_pitch = clampf(_orbit_pitch - event.relative.y * ORBIT_SENSITIVITY, deg_to_rad(-85.0), deg_to_rad(-20.0))
			_update_camera()
		else:
			return
	elif event is InputEventMouseButton and event.pressed and _world and not _arrival_view:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: _zoom(0.85)
			MOUSE_BUTTON_WHEEL_DOWN: _zoom(1.0 / 0.85)
			_: return
	else:
		return
	get_viewport().set_input_as_handled()


func _open_interior(path:String, id:StringName, arrival:Variant = null) -> void:
	var scene := ResourceLoader.load(path, "PackedScene") as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
	var instance := scene.instantiate() if scene and scene.can_instantiate() else null
	if instance is not Node3D:
		if instance:
			instance.free()
		_status.text = "The interior scene could not be opened. Assign a scene with a 3D root."
		return
	_interior = instance
	for environment:WorldEnvironment in instance.find_children("*", "WorldEnvironment", true, false):
		if environment.environment:
			$WorldEnvironment.environment = null
			break
	if not instance.find_children("*", "Light3D", true, false).is_empty():
		$Sun.hide()
	add_child(_interior)
	var marker := _interior.find_child("PreviewStart", true, false) as Marker3D
	var bounds := _interior_bounds(_interior)
	var start := _interior.global_position + Vector3.UP * 1.65
	var orientation := Vector3.ZERO
	_arrival_view = arrival is Transform3D
	if _arrival_view:
		start = arrival.origin
		orientation = arrival.basis.get_euler()
	elif marker:
		start = marker.global_position
		orientation = marker.global_rotation
		orientation.x = clampf(orientation.x, deg_to_rad(-85.0), deg_to_rad(85.0))
		orientation.z = 0.0
	elif bounds.has_surface():
		start = bounds.get_center()
	var extent := bounds.size.length()
	_fly_speed = clampf(extent * 0.15, 3.0, 24.0) if extent > 0.0 else 6.0
	_configure_fly(start, orientation, extent)
	var title := "Door arrival" if _arrival_view else "Interior preview"
	_status.text = "%s   ·   %s\n%s" % [id, title, _fly_controls_text()]


func _configure_fly(start:Vector3, orientation:Vector3, extent:float) -> void:
	_fly_start = start
	_fly_rotation = orientation
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	_camera.far = maxf(1000.0, extent * 4.0)
	_camera.make_current()
	_reset_fly_view()


func _is_fly_preview() -> bool:
	return _arrival_view or _interior != null


func _fly_controls_text() -> String:
	return "Arrows: Fly  ·  PgUp / PgDn: Elevation  ·  Right-drag: Look  ·  Home: Recenter"


func _interior_bounds(interior:Node3D) -> AABB:
	var geometry := interior.find_children("*", "GeometryInstance3D", true, false)
	if interior is GeometryInstance3D:
		geometry.push_front(interior)
	var bounds := AABB()
	for item:GeometryInstance3D in geometry:
		var local_bounds := item.get_aabb()
		if item.is_visible_in_tree() and local_bounds.has_surface():
			var item_bounds := item.global_transform * local_bounds
			bounds = bounds.merge(item_bounds) if bounds.has_surface() else item_bounds
	return bounds


func _reset_fly_view() -> void:
	_camera.position = _fly_start
	_camera.rotation = _fly_rotation
	if _world:
		_focus.position = _fly_start


func _zoom(factor:float) -> void:
	_camera.size = clampf(_camera.size * factor, _world.cell_size * 0.2, _world.cell_size * 6)
	_update_camera()


func _reset_view() -> void:
	_focus.position = _streamer.to_global(_world.cell_center(_start_cell))
	_camera.size = _world.cell_size * 1.5
	_orbit_yaw = PI / 4.0
	_orbit_pitch = deg_to_rad(-50.0)
	_update_camera()


func _update_camera() -> void:
	_camera.rotation = Vector3(_orbit_pitch, _orbit_yaw, 0.0) if _orbit_view else Vector3(-PI / 2.0, 0.0, 0.0)
	# At a shallow pitch the ground spans more depth across the orthographic frame.
	var ground_depth := _camera.size * 0.5 / tan(-_orbit_pitch) if _orbit_view else 0.0
	var distance := maxf(_world.cell_size * 2.0, ground_depth + _world.cell_size)
	_camera.position = _focus.position + _camera.basis.z * distance
	_camera.far = maxf(1000.0, distance + ground_depth + _world.cell_size * 6.0)


func _show_diagnostics(position:Vector3) -> void:
	var coords := _streamer.get_cell_coordinates(position)
	var mounted := _streamer.loaded_cells()
	var cell := _world.get_cell(coords)
	var name_at_cursor := String(cell.id) if cell else "Unmapped"
	if cell and cell.interior:
		name_at_cursor += " (interior)"
	var mounted_text := "%d cell%s mounted" % [mounted.size(), "" if mounted.size() == 1 else "s"]
	if _arrival_view:
		_status.text = "%s   ·   Door arrival   ·   %s [%d, %d]   ·   %s\n%s" % [
			_world.id, name_at_cursor, coords.x, coords.y, mounted_text, _fly_controls_text()]
		return
	var view := "O: Top-down  ·  Right-drag: Orbit" if _orbit_view else "O: Orbit view"
	_status.text = "%s   ·   %s [%d, %d]   ·   %s\nArrows: Pan  ·  Wheel: Zoom  ·  Home: Recenter  ·  %s" % [
		_world.id, name_at_cursor, coords.x, coords.y, mounted_text, view]
