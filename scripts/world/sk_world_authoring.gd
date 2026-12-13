class_name SKWorldAuthoring
extends RefCounted
## Pure, editor-independent world authoring helpers behind the World Editor
## panel: finding worlds on disk, listing what a world scene places, checking
## it for authoring mistakes and syncing placed entities back into their
## entity scenes. Everything takes explicit inputs, so tests and CI drive the
## same code as the editor.
##
## Issues are dictionaries: [code]{type, severity, detail, node}[/code] where
## severity is [code]"error"[/code] or [code]"warning"[/code] and node is the
## offending node's path relative to the world root ("" for the world itself).


## Positions closer than this count as in sync.
const SYNC_TOLERANCE := 0.01
## A door's instance is where travellers arrive, usually a step in front of
## the door, so it only counts as stale beyond this distance.
const DOOR_ARRIVAL_TOLERANCE := 10.0

const _WORLD_FILE := "([^\\/\\n\\r]+)\\.t?scn$"


## Map every world scene under [param path] (recursively) to its id, the file
## name without extension: the same ids [WorldLoader] uses at runtime.
## Exported builds' [code].tscn.remap[/code] files are handled.
static func scan_worlds(path: String) -> Dictionary:
	var out := {}
	var regex := RegEx.new()
	regex.compile(_WORLD_FILE)
	_scan(path, regex, out)
	return out


static func _scan(path: String, regex: RegEx, out: Dictionary) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if dir.current_is_dir():
			if not file_name.begins_with("."):
				_scan(path.path_join(file_name), regex, out)
		else:
			var name := file_name.trim_suffix(".remap")
			var result := regex.search(name)
			if result and not out.has(result.get_string(1)):
				out[result.get_string(1)] = path.path_join(name)
		file_name = dir.get_next()
	dir.list_dir_end()


## The world id a scene root stands for. Doors and world entities record the
## edited scene root's name, so this is what they must match.
static func world_id_of(root: Node) -> String:
	return String(root.name) if root else ""


## What a world scene places: [code]{world_entities, doors, entities}[/code]
## (arrays of nodes). [code]entities[/code] are [SKEntity] nodes dropped into
## the world directly instead of through an [SKWorldEntity] marker.
static func collect(root: Node) -> Dictionary:
	var result := {"world_entities": [], "doors": [], "entities": []}
	if root == null:
		return result
	_collect(root, root, result)
	return result


static func _collect(node: Node, root: Node, result: Dictionary) -> void:
	for child in node.get_children():
		if child is SKWorldEntity:
			result.world_entities.append(child)
			continue # its children are editor previews
		if child is Door:
			result.doors.append(child)
		elif child is SKEntity:
			result.entities.append(child)
			continue
		_collect(child, root, result)


## Counts for a summary line.
static func summarize(root: Node) -> Dictionary:
	var c := collect(root)
	return {
		"world_entities": c.world_entities.size(),
		"doors": c.doors.size(),
		"entities": c.entities.size(),
	}


## The reference id an [SKWorldEntity] places: the entity scene's file name,
## which is how [SKEntityManager] indexes entities on disk.
static func entity_ref_of(marker: SKWorldEntity) -> StringName:
	if marker == null or marker.entity == null:
		return &""
	if not marker.entity.resource_path.is_empty():
		return StringName(marker.entity.resource_path.get_file().get_basename())
	var state := marker.entity.get_state()
	return state.get_node_name(0) if state and state.get_node_count() > 0 else &""


## Problems with the [SKWorldEntity] markers under [param root].
static func validate_world_entities(root: Node, world_id: String = "") -> Array:
	var issues: Array = []
	if root == null:
		return issues
	if world_id.is_empty():
		world_id = world_id_of(root)
	var seen := {}
	for marker: SKWorldEntity in collect(root).world_entities:
		var path := _rel(root, marker)
		if marker.entity == null:
			issues.append(_issue("world_entity_without_scene", "error", path, "World entity '%s' has no entity scene." % marker.name))
			continue
		var ref := entity_ref_of(marker)
		var e := _instantiate_entity(marker.entity)
		if e == null:
			issues.append(_issue("world_entity_not_entity", "error", path, "'%s' is not an SKEntity scene." % marker.entity.resource_path))
			continue
		if seen.has(ref) and e.unique:
			issues.append(_issue("duplicate_world_entity", "error", path, "Unique entity '%s' is placed more than once (also at %s)." % [ref, seen[ref]]))
		elif not seen.has(ref):
			seen[ref] = path
		if String(e.world) != world_id:
			issues.append(_issue("world_entity_wrong_world", "warning", path, "Entity '%s' is saved in world '%s', not '%s'. Sync it." % [ref, e.world, world_id]))
		elif not _near(e.position, marker.global_position) or not e.rotation.is_equal_approx(marker.global_basis.get_rotation_quaternion()):
			issues.append(_issue("world_entity_unsynced", "warning", path, "Entity '%s' is saved at %s; the marker is at %s. Sync it." % [ref, e.position, marker.global_position]))
		e.free()
	return issues


## Problems with the doors under [param root]: missing data, doors whose own
## instance is stale, destinations in unknown worlds and (with
## [param deep]) destinations with no door to come back through.
static func validate_doors(root: Node, worlds: Dictionary, world_id: String = "", deep: bool = false) -> Array:
	var issues: Array = []
	if root == null:
		return issues
	if world_id.is_empty():
		world_id = world_id_of(root)
	var dest_doors := {} # world id -> Array of DoorInstance, loaded lazily
	for door: Door in collect(root).doors:
		var path := _rel(root, door)
		if door.instance == null:
			issues.append(_issue("door_without_instance", "warning", path, "Door '%s' has no instance data, so no door can lead here." % door.name))
		else:
			if String(door.instance.world) != world_id:
				issues.append(_issue("door_instance_wrong_world", "warning", path, "Door '%s' says it is in world '%s', not '%s'. Use \"Set position data\"." % [door.name, door.instance.world, world_id]))
			elif not _near(door.instance.position, door.global_position, DOOR_ARRIVAL_TOLERANCE):
				issues.append(_issue("door_instance_unsynced", "warning", path, "Door '%s' arrival point %s is %.1f m from the door. Use \"Set position data\" if the door moved." % [door.name, door.instance.position, door.instance.position.distance_to(door.global_position)]))
		var dest := door.destination_instance
		if dest == null:
			issues.append(_issue("door_without_destination", "error", path, "Door '%s' has no destination." % door.name))
			continue
		var dest_world := String(dest.world)
		if dest_world.is_empty():
			issues.append(_issue("door_without_world", "error", path, "Door '%s' destination names no world." % door.name))
			continue
		if dest_world != world_id and not worlds.has(dest_world):
			issues.append(_issue("door_unknown_world", "error", path, "Door '%s' leads to unknown world '%s'." % [door.name, dest_world]))
			continue
		if not deep:
			continue
		if not dest_doors.has(dest_world):
			dest_doors[dest_world] = _door_instances_in(root if dest_world == world_id else null, worlds.get(dest_world, ""))
		var has_return := false
		for other: DoorInstance in dest_doors[dest_world]:
			if _near(other.position, dest.position, 4.0):
				has_return = true
				break
		if not has_return:
			issues.append(_issue("one_way_door", "warning", path, "No door in '%s' stands at %s to come back through." % [dest_world, dest.position]))
	return issues


## Everything at once: world entities, doors, loose entities, and the world's
## file name matching its root name.
static func validate(root: Node, worlds: Dictionary, deep: bool = false) -> Array:
	var issues: Array = []
	if root == null:
		return [_issue("no_world", "error", "", "No world scene is open.")]
	var world_id := world_id_of(root)
	var placed := collect(root)
	var has_content: bool = not (placed.world_entities.is_empty() and placed.doors.is_empty() and placed.entities.is_empty())
	var file := root.scene_file_path
	var file_id := file.get_file().get_basename() if not file.is_empty() else ""
	if not worlds.is_empty() and not worlds.has(world_id):
		if worlds.has(file_id) and worlds[file_id] == file:
			issues.append(_issue("world_root_misnamed", "error", ".", "World file '%s' has root node '%s'. Rename the root to '%s' so doors and entities record the right world." % [file.get_file(), world_id, file_id]))
		elif has_content:
			# Only scenes that place world content are expected to be worlds;
			# menus and UI scenes are left alone.
			issues.append(_issue("world_not_found", "warning", "", "World '%s' is not under the worlds path, so doors cannot lead here." % world_id))
	issues.append_array(validate_world_entities(root, world_id))
	issues.append_array(validate_doors(root, worlds, world_id, deep))
	for e: SKEntity in placed.entities:
		issues.append(_issue("loose_entity", "warning", _rel(root, e), "Entity '%s' is placed directly. Use an SKWorldEntity marker so it streams and saves." % e.name))
	return issues


## Errors only.
static func errors_in(issues: Array) -> Array:
	return issues.filter(func(i: Dictionary) -> bool: return i.get("severity") == "error")


## Write the marker's position, rotation and [param world_id] into its entity
## scene. With [param save] the scene file is written to disk. Returns OK, or
## the error that stopped it.
static func sync_world_entity(marker: SKWorldEntity, world_id: String, save: bool = true) -> Error:
	if marker == null or marker.entity == null:
		return ERR_INVALID_PARAMETER
	var e := _instantiate_entity(marker.entity)
	if e == null:
		return ERR_INVALID_DATA
	e.position = marker.global_position
	e.rotation = marker.global_basis.get_rotation_quaternion()
	e.world = world_id
	var err := marker.entity.pack(e)
	e.free()
	if err != OK:
		return err
	if save and not marker.entity.resource_path.is_empty():
		return ResourceSaver.save(marker.entity, marker.entity.resource_path)
	return OK


## Sync every marker under [param root]. Returns {synced, failed: [paths]}.
static func sync_all(root: Node, world_id: String = "", save: bool = true) -> Dictionary:
	if world_id.is_empty():
		world_id = world_id_of(root)
	var synced := 0
	var failed: Array = []
	for marker: SKWorldEntity in collect(root).world_entities:
		if marker.entity == null:
			continue
		if sync_world_entity(marker, world_id, save) == OK:
			synced += 1
		else:
			failed.append(_rel(root, marker))
	return {"synced": synced, "failed": failed}


## Record a door's own location in its instance data (what "Set position data"
## in the door inspector does).
static func sync_door(door: Door, world_id: String) -> bool:
	if door == null:
		return false
	if door.instance == null:
		door.instance = DoorInstance.new()
	door.instance.world = StringName(world_id)
	door.instance.position = door.global_position
	door.instance.rotation = door.global_rotation
	return true


# ── internals ────────────────────────────────────────────────────────────


static func _issue(type: String, severity: String, node: String, detail: String) -> Dictionary:
	return {"type": type, "severity": severity, "node": node, "detail": detail}


static func _rel(root: Node, node: Node) -> String:
	if node == root:
		return "."
	return str(root.get_path_to(node)) if root.is_ancestor_of(node) else str(node.get_path())


static func _near(a: Vector3, b: Vector3, tolerance: float = SYNC_TOLERANCE) -> bool:
	return a.distance_to(b) <= tolerance


static func _instantiate_entity(scene: PackedScene) -> SKEntity:
	if scene == null or not scene.can_instantiate():
		return null
	var n := scene.instantiate()
	if n is SKEntity:
		return n
	if n:
		n.free()
	return null


## Door instances in a world: taken from [param live_root] when given (the
## open scene), otherwise loaded from [param scene_path].
static func _door_instances_in(live_root: Node, scene_path: String) -> Array:
	var out: Array = []
	var root := live_root
	var temp: Node = null
	if root == null:
		if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
			return out
		var packed := load(scene_path) as PackedScene
		if packed == null or not packed.can_instantiate():
			return out
		temp = packed.instantiate()
		root = temp
	for door: Door in collect(root).doors:
		if door.instance:
			out.append(door.instance)
	if temp:
		temp.free()
	return out
