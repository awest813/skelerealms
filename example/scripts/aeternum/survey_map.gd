extends RefCounted
## Authored Cedar Ridge survey regions and terminal colors.

const Terminal := preload("res://scripts/aeternum/terminal_theme.gd")
const Ridge := preload("res://scripts/aeternum/cedar_ridge.gd")


static func register(manager:SKMapManager, world:StringName) -> void:
	_landmark(manager, world, &"bunker", Ridge.QUARRY, "Bunker 615")
	_landmark(manager, world, &"farm", Ridge.FARM, "Stones River Farm")
	_landmark(manager, world, &"rec", Ridge.OLIVIA, "Cedar Ridge Rec Center")
	for z in range(-20, 10, 6):
		manager.register_discovery_region(world, StringName("ridge_road_%d" % z), Rect2(-2.5, z, 5, 6))
	for x in range(-1, 25, 5):
		manager.register_discovery_region(world, StringName("east_road_%d" % x), Rect2(x, -19.5, 5, 5))


static func _landmark(manager:SKMapManager, world:StringName, id:StringName, point:Vector3, label:String) -> void:
	var bounds := Rect2(Vector2(point.x, point.z) - Vector2(8, 8), Vector2(16, 16))
	manager.register_discovery_region(world, id, bounds)
	manager.add_marker(id, point, &"landmark", label, world)


static func configure(view:SKMapView, manager:SKMapManager, player:Node3D, world:StringName) -> void:
	view.manager = manager
	view.player = player
	view.world_id = world
	view.world_bounds = Ridge.MAP_BOUNDS
	view.background_color = Color("#171611")
	view.revealed_color = Color("#51432a")
	view.border_color = Terminal.LINE
	view.marker_color = Terminal.INK
	view.waypoint_color = Terminal.ACCENT
	view.player_color = Terminal.ACCENT
