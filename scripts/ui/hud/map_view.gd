class_name SKMapView
extends Control
## North-up X/Z map. Set world_bounds to the rectangle covered by map_texture.
## In follow mode local_range is the visible horizontal distance in metres.

@export var manager:SKMapManager
@export var player:Node3D
@export var world_id:StringName
@export var world_bounds := Rect2(-100, -100, 200, 200)
@export var map_texture:Texture2D
@export var follow_player := false
@export_range(1, 10000) var local_range := 60.0
@export var allow_waypoints := true:
	set(value):
		allow_waypoints = value
		mouse_filter = Control.MOUSE_FILTER_STOP if value else Control.MOUSE_FILTER_IGNORE
@export var show_labels := true
@export var show_player_position := true
@export var show_waypoint := true

@export_group("Appearance")
@export var background_color := Color("#172734")
@export var revealed_color := Color("#284052")
@export var border_color := Color("#657f8f")
@export var marker_color := Color("#dce6d9")
@export var waypoint_color := Color("#ffc664")
@export var player_color := Color("#89e0ff")


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP if allow_waypoints else Control.MOUSE_FILTER_IGNORE


func display_world() -> StringName:
	return world_id if not world_id.is_empty() else GameInfo.world


func is_player_position_visible() -> bool:
	return show_player_position and is_instance_valid(player) and (
		not is_instance_valid(manager) or manager.is_position_revealed(display_world(), player.global_position))


func get_visible_markers() -> Array[SKMapManager.MapMarker]:
	var visible:Array[SKMapManager.MapMarker] = []
	if is_instance_valid(manager):
		var world := display_world()
		for marker in manager.get_markers_for_world(world):
			if manager.is_position_revealed(world, marker.position):
				visible.append(marker)
	return visible


func get_visible_waypoint() -> Variant:
	return manager.get_waypoint(display_world()) if show_waypoint and is_instance_valid(manager) else null


func visible_bounds() -> Rect2:
	if follow_player and is_player_position_visible() and size.x > 0 and size.y > 0:
		var position := player.global_position
		var extent := Vector2(maxf(1, local_range), maxf(1, local_range) * size.y / size.x)
		return Rect2(Vector2(position.x, position.z) - extent * 0.5, extent)
	return Rect2(world_bounds.position, Vector2(maxf(1, world_bounds.size.x), maxf(1, world_bounds.size.y)))


func world_to_map(position:Vector3) -> Vector2:
	var bounds := visible_bounds()
	return (Vector2(position.x, position.z) - bounds.position) / bounds.size * size


func map_to_world(point:Vector2) -> Vector3:
	var bounds := visible_bounds()
	var projected := bounds.position + (point / size.max(Vector2.ONE)).clamp(Vector2.ZERO, Vector2.ONE) * bounds.size
	return Vector3(projected.x, 0, projected.y)


func _process(_delta:float) -> void:
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), background_color)
	_draw_terrain()
	draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), border_color, false, 2)
	for marker in get_visible_markers():
		_draw_marker(marker.position, marker.label, marker_color)
	var waypoint:Variant = get_visible_waypoint()
	if waypoint is Vector3:
		_draw_marker(waypoint, "Waypoint", waypoint_color, Vector2(8, -8))
	if is_player_position_visible():
		var point := world_to_map(player.global_position)
		var forward := -player.global_basis.z
		var heading := Vector2(forward.x, forward.z)
		var direction := Vector2.UP if heading.is_zero_approx() else heading.normalized()
		draw_colored_polygon(PackedVector2Array([
			point + direction * 8,
			point + direction.rotated(2.5) * 6,
			point + direction.rotated(-2.5) * 6,
		]), player_color)


func _draw_terrain() -> void:
	var world := display_world()
	var window := visible_bounds()
	if not is_instance_valid(manager) or not manager.has_discovery_regions(world):
		if map_texture:
			draw_texture_rect(map_texture, _project_region(world_bounds, window), false)
		return
	for region in manager.get_revealed_regions(world):
		var section := region.intersection(window)
		if not section.has_area():
			continue
		draw_rect(_project_region(section, window), revealed_color)
		if map_texture and world_bounds.has_area():
			var textured := section.intersection(world_bounds)
			if textured.has_area():
				var pixels := map_texture.get_size() / world_bounds.size
				var source := Rect2((textured.position - world_bounds.position) * pixels, textured.size * pixels)
				draw_texture_rect_region(map_texture, _project_region(textured, window), source)


func _project_region(region:Rect2, window:Rect2) -> Rect2:
	var scale_to_pixels := size / window.size
	return Rect2((region.position - window.position) * scale_to_pixels, region.size * scale_to_pixels)


func _draw_marker(position:Vector3, label:String, color:Color, label_offset:Vector2 = Vector2(8, 4)) -> void:
	if not position.is_finite():
		return
	var point := world_to_map(position)
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return
	draw_circle(point, 4, color)
	if show_labels:
		var font := get_theme_default_font()
		var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var text_position := point + label_offset
		if text_position.x + width > size.x:
			text_position.x = maxf(2.0, point.x - width - 7.0)
		if text_position.y < 14.0:
			text_position.y = minf(size.y - 2.0, point.y + 16.0)
		draw_string(font, text_position, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)


func _gui_input(event:InputEvent) -> void:
	if not allow_waypoints or not is_instance_valid(manager) or not event is InputEventMouseButton or not event.pressed:
		return
	match event.button_index:
		MOUSE_BUTTON_LEFT:
			if Rect2(Vector2.ZERO, size).has_point(event.position):
				manager.set_waypoint(display_world(), map_to_world(event.position))
		MOUSE_BUTTON_RIGHT: manager.clear_waypoint(display_world())
		_: return
	accept_event()
