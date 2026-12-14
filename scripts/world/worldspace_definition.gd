@tool
class_name WorldspaceDefinition
extends Resource
## An exterior worldspace: a grid of streaming [CellDefinition] cells plus
## the tuning that governs its streaming radius and actor distances.
## Interiors are separate worlds reached through doors, not cells here.


## Unique ID, e.g. &"tundra_exterior".
@export var id: StringName
## Cell edge length in metres. All cells in a worldspace share it.
@export var cell_size: float = 256.0
## The cells that make up this worldspace.
@export var cells: Array[CellDefinition] = []
## Cell the player arrives in (spawn, fast travel, debugging).
@export var entry_cell: StringName
## Radius in cells kept mounted around the player.
@export var active_radius: int = 1
## Radius in cells preloaded around the player (>= active_radius).
@export var preload_radius: int = 2
## Actor fade distance applied while this worldspace is current.
@export var actor_fade_distance: float = 100.0
## The editor uses this host to capture and preview streamed door arrivals.
@export_storage var door_arrival_host:DoorArrivalHost


## Cell at grid coordinates, or null (wilderness or unmapped).
func get_cell(coords: Vector2i) -> CellDefinition:
	for cell: CellDefinition in cells:
		if cell != null and cell.grid_position == coords:
			return cell
	return null


## World-space center of a grid cell (content authoring origin).
func cell_center(coords: Vector2i) -> Vector3:
	return Vector3((coords.x + 0.5) * cell_size, 0.0, (coords.y + 0.5) * cell_size)


## Structural sanity. Returns issue dicts {type, detail}. Empty means sound.
func validate() -> Array:
	return Validation.new(self, false).finish()


## Explicit authoring check. Loading scene dependencies here keeps background
## streaming lazy and lets the editor or CI report errors before gameplay.
func validate_content() -> Array:
	return begin_content_validation().finish()


## Incremental authoring check. Keep this worldspace stable until validation finishes.
func begin_content_validation() -> Validation:
	return Validation.new(self, true)


## Read the scene root type without instantiating authored nodes or scripts.
static func check_cell_scene(path:String) -> Dictionary:
	if not ResourceLoader.exists(path):
		return {"type": "scene_not_found", "detail": "Scene '%s' could not be found." % path}
	var scene := ResourceLoader.load(path) as PackedScene
	if scene and scene.can_instantiate():
		var state := scene.get_state()
		while state and state.get_node_count() > 0:
			var root_type := state.get_node_type(0)
			if not root_type.is_empty():
				if root_type == &"Node3D" or ClassDB.is_parent_class(root_type, &"Node3D"):
					return {}
				return {"type": "scene_root_not_3d", "detail": "Scene '%s' has a %s root. Use a Node3D root so the cell can be positioned and previewed." % [path, root_type]}
			state = state.get_base_scene_state()
	return {"type": "invalid_scene", "detail": "Scene '%s' cannot be loaded as a packed scene." % path}


static func cell_scene_key(path:String) -> String:
	var key := path.strip_edges()
	if key.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(key)
		if ResourceUID.has_id(uid):
			key = ResourceUID.get_id_path(uid)
	return key.simplify_path() if not key.is_empty() else ""


class Validation extends RefCounted:
	enum Phase { LAYOUT, SCENES, DONE }

	var issues:Array[Dictionary] = []
	var phase:Phase = Phase.LAYOUT
	var cursor := 0
	var _world:WorldspaceDefinition
	var _check_scenes:bool
	var _by_id:Dictionary[StringName, bool] = {}
	var _by_grid:Dictionary[Vector2i, bool] = {}
	var _checked:Dictionary[String, Dictionary] = {}

	func _init(world:WorldspaceDefinition, check_scenes:bool) -> void:
		_world = world
		_check_scenes = check_scenes
		if not is_finite(world.cell_size) or world.cell_size <= 0.0:
			issues.append({"type": "bad_cell_size", "detail": "Worldspace '%s' needs cell_size above zero." % world.id})

	## Process one cell or finish the current pass.
	func step() -> void:
		match phase:
			Phase.LAYOUT:
				if cursor < _world.cells.size():
					_check_layout(_world.cells[cursor])
					cursor += 1
				else:
					_finish_layout()
			Phase.SCENES:
				if cursor < _world.cells.size():
					_check_content(_world.cells[cursor])
					cursor += 1
				else:
					phase = Phase.DONE

	func finish() -> Array:
		while phase != Phase.DONE:
			step()
		# Keep the public validation methods' untyped-array contract.
		var results:Array = []
		results.assign(issues)
		return results

	func _finish_layout() -> void:
		if not _world.entry_cell.is_empty() and not _by_id.has(_world.entry_cell):
			issues.append({"type": "bad_entry_cell", "detail": "Entry cell '%s' does not exist." % _world.entry_cell})
		if _world.active_radius < 0 or _world.preload_radius < _world.active_radius:
			issues.append({"type": "bad_radii", "detail": "Need 0 <= active_radius <= preload_radius."})
		_by_id.clear()
		_by_grid.clear()
		cursor = 0
		phase = Phase.SCENES if _check_scenes else Phase.DONE

	func _check_layout(cell:CellDefinition) -> void:
		if cell == null:
			issues.append({"type": "null_cell", "detail": "Worldspace '%s' has an empty cell entry." % _world.id})
			return
		if cell.id.is_empty():
			issues.append({"type": "empty_cell_id", "detail": "Cell at %s needs an ID." % cell.grid_position, "coords": cell.grid_position})
		if _by_id.has(cell.id):
			issues.append({"type": "duplicate_cell", "detail": "Duplicate cell id '%s'." % cell.id, "coords": cell.grid_position})
		_by_id[cell.id] = true
		if _by_grid.has(cell.grid_position):
			var key := "%d,%d" % [cell.grid_position.x, cell.grid_position.y]
			issues.append({"type": "overlapping_cells", "detail": "Cells share grid position %s." % key})
		_by_grid[cell.grid_position] = true
		if cell.scene_path.is_empty():
			issues.append({"type": "missing_scene", "detail": "Cell '%s' names no scene." % cell.id, "coords": cell.grid_position})

	func _check_content(cell:CellDefinition) -> void:
		if cell == null:
			return
		if cell.interior and not _world.entry_cell.is_empty() and cell.id == _world.entry_cell:
			issues.append({"type": "interior_entry", "detail": "Entry cell '%s' is an interior. Choose an exterior arrival cell." % cell.id, "coords": cell.grid_position})
		if cell.scene_path.is_empty():
			return
		if not _checked.has(cell.scene_path):
			_checked[cell.scene_path] = WorldspaceDefinition.check_cell_scene(cell.scene_path)
		var problem := _checked[cell.scene_path]
		if not problem.is_empty():
			issues.append({"type": problem.type, "detail": "Cell '%s' · %s" % [cell.id, problem.detail], "coords": cell.grid_position})
