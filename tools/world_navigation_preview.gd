extends Node3D
## Tests routes on the preview's live navigation map.

const PICK_TOLERANCE := 0.02
const START_COLOR := Color(0.30, 0.80, 1.0)
const ROUTE_COLOR := Color(0.33, 0.95, 0.61)
const BLOCKED_COLOR := Color(1.0, 0.66, 0.32)

var _camera:Camera3D
var _streamer:CellStreamer
var _map:RID
var _toggle:Button
var _layers:OptionButton
var _status:Label
var _start:Variant = null
var _destination:Variant = null
var _route := PackedVector3Array()
var _mesh := ImmediateMesh.new()


func configure(camera:Camera3D, streamer:CellStreamer, toolbar:HBoxContainer) -> void:
	_camera = camera
	_streamer = streamer
	_map = get_world_3d().navigation_map
	_toggle = Button.new()
	_toggle.text = "Test Route"
	_toggle.toggle_mode = true
	_toggle.toggled.connect(_toggle_route)
	toolbar.add_child(_toggle)
	_layers = OptionButton.new()
	_layers.tooltip_text = "Navigation layer used for the route test."
	for layer in 32:
		_layers.add_item("Layer %d" % (layer + 1))
	_layers.item_selected.connect(func(_layer:int): _toggle_route(true))
	toolbar.add_child(_layers)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toolbar.add_child(_status)
	var display := MeshInstance3D.new()
	display.mesh = _mesh
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	display.material_override = material
	add_child(display)
	_toggle_route(false)
	NavigationServer3D.map_changed.connect(_map_changed)


func _toggle_route(active:bool) -> void:
	_layers.visible = active
	_status.visible = active
	_clear_route()
	_status.text = "Click a walkable surface to set the start."


func _clear_route() -> void:
	_start = null
	_destination = null
	_route.clear()
	_mesh.clear_surfaces()


func _unhandled_input(event:InputEvent) -> void:
	if not _toggle or not _toggle.button_pressed:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_pick(event.position)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		_toggle.button_pressed = false
		get_viewport().set_input_as_handled()


func _pick(screen_position:Vector2) -> void:
	if NavigationServer3D.map_get_iteration_id(_map) == 0:
		_status.text = "Navigation is still synchronizing. Try again once the cells are loaded."
		return
	var from := _camera.project_ray_origin(screen_position)
	var to := from + _camera.project_ray_normal(screen_position) * _camera.far
	var closest:Variant = null
	var closest_distance := INF
	var layer := 1 << _layers.selected
	var pending_sync := false
	for region in NavigationServer3D.map_get_regions(_map):
		if not NavigationServer3D.region_get_enabled(region) or not (NavigationServer3D.region_get_navigation_layers(region) & layer):
			continue
		if NavigationServer3D.region_get_iteration_id(region) == 0:
			pending_sync = true
			continue
		var hit := NavigationServer3D.region_get_closest_point_to_segment(region, from, to, true)
		if hit.distance_to(Geometry3D.get_closest_point_to_segment(hit, from, to)) > PICK_TOLERANCE:
			continue
		# The server also returns zero on a miss. Accept a zero hit only on a mesh at the origin.
		if hit == Vector3.ZERO and not NavigationServer3D.region_get_closest_point(region, hit).is_zero_approx():
			continue
		var distance := from.distance_squared_to(hit)
		if distance < closest_distance:
			closest = hit
			closest_distance = distance
	if closest == null:
		_status.text = "Navigation is still synchronizing. Try again once the cells are loaded." if pending_sync else "No walkable surface here on this layer. Click another spot."
		return
	if _destination != null:
		_clear_route()
	if _start == null:
		_start = closest
		_status.text = "Click the destination on a walkable surface."
		_draw_route(false)
	else:
		_destination = closest
		_query_route()


func _query_route() -> void:
	_route = NavigationServer3D.map_get_path(_map, _start, _destination, true, 1 << _layers.selected)
	var reached := not _route.is_empty() and _route[0].distance_to(_start) <= PICK_TOLERANCE and _route[-1].distance_to(_destination) <= PICK_TOLERANCE
	var from_cell := _streamer.get_cell_coordinates(_start)
	var to_cell := _streamer.get_cell_coordinates(_destination)
	var result := "Route reaches the destination" if reached else "Route stops short of the destination"
	if _route.is_empty():
		result = "No route between these points"
	_status.text = "%s  ·  %s → %s" % [result, str(from_cell), str(to_cell)]
	_draw_route(reached)


func _map_changed(changed_map:RID) -> void:
	if changed_map != _map or not _toggle.button_pressed or _start == null:
		return
	_clear_route()
	_status.text = "Navigation changed as cells streamed. Pick a new start."


func _draw_route(reached:bool) -> void:
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var width := clampf(_camera.size * 0.003, 0.08, 3.0)
	var color := ROUTE_COLOR if reached else BLOCKED_COLOR
	for index in range(1, _route.size()):
		var a := _route[index - 1]
		var b := _route[index]
		var tangent := (b - a).normalized().cross(Vector3.UP)
		var side := tangent.normalized() * width if not tangent.is_zero_approx() else Vector3.RIGHT * width
		_triangle(a - side, a + side, b + side, color)
		_triangle(a - side, b + side, b - side, color)
	_draw_pin(_start, width * 3.5, START_COLOR)
	if _destination != null:
		_draw_pin(_destination, width * 3.5, color)
	_mesh.surface_end()


func _draw_pin(point:Vector3, radius:float, color:Color) -> void:
	_triangle(point + Vector3.LEFT * radius, point + Vector3.FORWARD * radius, point + Vector3.RIGHT * radius, color)
	_triangle(point + Vector3.LEFT * radius, point + Vector3.RIGHT * radius, point + Vector3.BACK * radius, color)


func _triangle(a:Vector3, b:Vector3, c:Vector3, color:Color) -> void:
	_mesh.surface_set_color(color)
	_mesh.surface_add_vertex(a)
	_mesh.surface_add_vertex(b)
	_mesh.surface_add_vertex(c)
