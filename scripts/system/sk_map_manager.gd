class_name SKMapManager
extends Node
## Autoload-compatible manager for named world-space map markers.
##
## Tracks points of interest (doors, quest objectives, custom pins) and
## emits signals when they change so compass widgets and map UIs can refresh.
##
## Register as an autoload in your project or instantiate manually.
##
## ## Marker Categories
## - **door** — added automatically when a [Door] node calls [method register_door]
## - **quest** — managed by your quest integration code via [method add_marker]
## - **poi** — hand-placed points of interest
## - **custom** — anything else
##
## ## Basic usage
## ```gdscript
## SKMapManager.add_marker(&"cave_entrance", Vector3(10, 0, -50), &"poi",
##     "Dark Cave", GameInfo.world)
## SKMapManager.remove_marker(&"cave_entrance")
## ```


## Data for a single map marker.
class MapMarker:
	## Unique identifier.
	var id: StringName
	## World-space position of the marker.
	var position: Vector3
	## Category tag (e.g. &"door", &"quest", &"poi").
	var category: StringName
	## Human-readable label shown in the UI.
	var label: String
	## The world this marker belongs to.
	var world: StringName
	## Optional icon identifier for the UI layer.
	var icon: StringName

	func _init(
		p_id: StringName,
		p_position: Vector3,
		p_category: StringName,
		p_label: String,
		p_world: StringName,
		p_icon: StringName = &"",
	) -> void:
		id = p_id
		position = p_position
		category = p_category
		label = p_label
		world = p_world
		icon = p_icon


## All registered markers (id → MapMarker).
var _markers: Dictionary[StringName, MapMarker] = {}
@export var persist_exploration := false
var _discovered:Dictionary[StringName, Dictionary] = {}
var _waypoints:Dictionary[StringName, Vector3] = {}
var _regions:Dictionary[StringName, Dictionary] = {}
signal exploration_changed(world:StringName)


func _ready() -> void:
	if persist_exploration:
		add_to_group("savegame_other")


## Returns true the first time this location is discovered in this world.
func discover(world:StringName, location:StringName) -> bool:
	if world.is_empty() or location.is_empty():
		return false
	if not _discovered.has(world):
		_discovered[world] = {}
	if _discovered[world].has(location):
		return false
	_discovered[world][location] = true
	exploration_changed.emit(world)
	return true


func is_discovered(world:StringName, location:StringName) -> bool:
	return _discovered.get(world, {}).has(location)


func discovered_count(world:StringName) -> int:
	return _discovered.get(world, {}).size()


## Register an X/Z rectangle revealed by a discovery ID in this world.
## Authored regions are configured before restoring exploration saves.
func register_discovery_region(world:StringName, location:StringName, bounds:Rect2) -> bool:
	if world.is_empty() or location.is_empty() or not bounds.is_finite() or not bounds.has_area():
		return false
	if not _regions.has(world):
		_regions[world] = {}
	_regions[world][location] = bounds
	exploration_changed.emit(world)
	return true


func has_discovery_regions(world:StringName) -> bool:
	return _regions.has(world)


## Reveal all authored regions containing this position. Returns the number
## of first-time discoveries. Height is ignored.
func discover_at_position(world:StringName, position:Vector3) -> int:
	if not position.is_finite():
		return 0
	var found := 0
	var point := Vector2(position.x, position.z)
	var regions:Dictionary = _regions.get(world, {})
	for id in regions.keys():
		if regions[id].has_point(point) and discover(world, id):
			found += 1
	return found


func get_revealed_regions(world:StringName) -> Array[Rect2]:
	var visible:Array[Rect2] = []
	var regions:Dictionary = _regions.get(world, {})
	var known:Dictionary = _discovered.get(world, {})
	for id in known:
		if regions.has(id):
			visible.append(regions[id])
	return visible


## Worlds without discovery regions retain unrestricted map behavior.
func is_position_revealed(world:StringName, position:Vector3) -> bool:
	if not position.is_finite():
		return false
	if not has_discovery_regions(world):
		return true
	var point := Vector2(position.x, position.z)
	var known:Dictionary = _discovered.get(world, {})
	var regions:Dictionary = _regions[world]
	for id in known:
		if regions.has(id) and regions[id].has_point(point):
			return true
	return false


func set_waypoint(world:StringName, position:Vector3) -> bool:
	if world.is_empty() or not is_position_revealed(world, position):
		return false
	_waypoints[world] = position
	exploration_changed.emit(world)
	return true


func clear_waypoint(world:StringName) -> void:
	if _waypoints.erase(world):
		exploration_changed.emit(world)


## Returns null when the player has not set a waypoint in this world.
func get_waypoint(world:StringName) -> Variant:
	var point:Variant = _waypoints.get(world)
	return point if point is Vector3 and is_position_revealed(world, point) else null


func save() -> Dictionary:
	var discovered := {}
	for world in _discovered:
		discovered[str(world)] = _discovered[world].keys().map(func(id:Variant): return str(id))
	var waypoints := {}
	for world in _waypoints:
		var position:Variant = get_waypoint(world)
		if position is Vector3:
			waypoints[str(world)] = [position.x, position.y, position.z]
	return {"discovered": discovered, "waypoints": waypoints}


func load_data(data:Dictionary) -> void:
	var affected := {GameInfo.world: true}
	for world in _discovered:
		affected[world] = true
	for world in _waypoints:
		affected[world] = true
	_discovered.clear()
	_waypoints.clear()
	var discovered:Variant = data.get("discovered")
	if discovered is Dictionary:
		for world in discovered:
			if str(world).is_empty() or not discovered[world] is Array:
				continue
			var locations := {}
			for location in discovered[world]:
				if location is String and not location.is_empty():
					locations[StringName(location)] = true
			_discovered[StringName(world)] = locations
			affected[StringName(world)] = true
	var waypoints:Variant = data.get("waypoints")
	if waypoints is Dictionary:
		for world in waypoints:
			var raw:Variant = waypoints[world]
			if str(world).is_empty() or not raw is Array or raw.size() != 3:
				continue
			if not raw.all(func(value:Variant): return typeof(value) in [TYPE_INT, TYPE_FLOAT]):
				continue
			var position := Vector3(raw[0], raw[1], raw[2])
			if is_position_revealed(StringName(world), position):
				_waypoints[StringName(world)] = position
				affected[StringName(world)] = true
	for world in affected:
		exploration_changed.emit(world)


func reset_data() -> void:
	load_data({})

## Emitted when a marker is added or updated.
signal marker_added(marker: MapMarker)
## Emitted when a marker is removed.
signal marker_removed(id: StringName)
## Emitted when all markers have been cleared.
signal markers_cleared


## Add or update a marker.
func add_marker(
	id: StringName,
	position: Vector3,
	category: StringName,
	label: String,
	world: StringName,
	icon: StringName = &"",
) -> void:
	var m := MapMarker.new(id, position, category, label, world, icon)
	_markers[id] = m
	marker_added.emit(m)


## Remove a marker by id. Does nothing if not found.
func remove_marker(id: StringName) -> void:
	if not _markers.has(id):
		return
	_markers.erase(id)
	marker_removed.emit(id)


## Remove all markers matching a category.
func remove_markers_by_category(category: StringName) -> void:
	var to_remove: Array[StringName] = []
	for id: StringName in _markers:
		if _markers[id].category == category:
			to_remove.append(id)
	for id in to_remove:
		remove_marker(id)


## Remove all markers for a specific world.
func remove_markers_for_world(world: StringName) -> void:
	var to_remove: Array[StringName] = []
	for id: StringName in _markers:
		if _markers[id].world == world:
			to_remove.append(id)
	for id in to_remove:
		remove_marker(id)


## Clear all markers.
func clear_markers() -> void:
	_markers.clear()
	markers_cleared.emit()


## Return all markers for the current world.
func get_markers_for_current_world() -> Array[MapMarker]:
	return get_markers_for_world(GameInfo.world)


## Return all markers for a given world.
func get_markers_for_world(world: StringName) -> Array[MapMarker]:
	var out: Array[MapMarker] = []
	for m: MapMarker in _markers.values():
		if m.world == world:
			out.append(m)
	return out


## Return all markers of a given category (across all worlds).
func get_markers_by_category(category: StringName) -> Array[MapMarker]:
	var out: Array[MapMarker] = []
	for m: MapMarker in _markers.values():
		if m.category == category:
			out.append(m)
	return out


## Return a single marker by id, or null if not found.
func get_marker(id: StringName) -> MapMarker:
	return _markers.get(id, null)


## Update the position of an existing marker (e.g. a moving objective).
func update_position(id: StringName, position: Vector3) -> void:
	if not _markers.has(id):
		return
	_markers[id].position = position
	marker_added.emit(_markers[id])


## Convenience: register a Door node as a marker.
## Called automatically by [Door] nodes in [method Door._ready] if the manager is present.
func register_door(door_id: StringName, position: Vector3, label: String, world: StringName) -> void:
	add_marker(door_id, position, &"door", label, world, &"door")
