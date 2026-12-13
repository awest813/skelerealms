class_name CellStreamer
extends Node3D
## Owns streaming for one exterior worldspace: a chunk manager fed by cell
## scenes, radius updates around the player, and the worldspace's actor
## fade-distance policy (applied on start, restored on stop).
##
## Add one as a child of the worldspace root scene. Interiors stay
## door-loaded through WorldLoader — the source skips interior cells and
## wilderness gaps mount as no-ops.


## Currently streamed worldspace, if any.
var worldspace: WorldspaceDefinition
## Optional automatic player/vehicle origin. Leave null for explicit updates.
@export var origin_node:Node3D
## Seconds between automatic movement checks (clamped to at least 0.05).
@export var origin_poll_interval:float = 0.1
## Minimum movement before another automatic refresh; cell changes always refresh.
@export var origin_update_distance:float = 4.0
signal origin_updated(position:Vector3)
var _origin_elapsed:float = 0.0
var _last_origin:Vector3
var _last_cell:Vector2i
var _has_origin:bool = false
var _automatic_pending:bool = false
var _stream_generation:int = 0
## Previous fade distance, restored by stop().
var _previous_fade_distance: float = -1.0

var _manager: SKChunkManager


func _init() -> void:
	_manager = SKChunkManager.new()
	add_child(_manager)


## Begin streaming a worldspace: configure radii, install the cell
## source/adapter, and apply its fade policy.
func start(space: WorldspaceDefinition) -> bool:
	if space == null or not space.validate().is_empty():
		return false
	stop()
	worldspace = space
	_manager.chunk_size = space.cell_size
	_manager.active_radius = space.active_radius
	_manager.preload_radius = space.preload_radius
	_manager.source = CellChunkSource.new(space)
	_manager.adapter = CellChunkAdapter.new(self, space.cell_size, space.id)
	_previous_fade_distance = float(ProjectSettings.get_setting("skelerealms/actor_fade_distance", 100.0))
	ProjectSettings.set_setting("skelerealms/actor_fade_distance", space.actor_fade_distance)
	if SKEntityManager.instance:
		SKEntityManager.instance.invalidate_fade_cache()
	return true


func _process(delta:float) -> void:
	if worldspace == null or not is_instance_valid(origin_node) or not origin_node.is_inside_tree():
		return
	_origin_elapsed += maxf(delta, 0.0)
	if _origin_elapsed < maxf(origin_poll_interval, 0.05) or _automatic_pending:
		return
	_origin_elapsed = 0.0
	var position := origin_node.global_position
	var coords := get_cell_coordinates(position)
	var cell_changed := not _has_origin or coords != _last_cell
	if cell_changed or position.distance_to(_last_origin) >= maxf(origin_update_distance, 0.01):
		_automatic_refresh(position, coords)


func _automatic_refresh(position:Vector3, coords:Vector2i) -> void:
	var generation := _stream_generation
	_automatic_pending = true
	await update_origin(position)
	if generation != _stream_generation:
		return
	_last_origin = position
	_last_cell = coords
	_has_origin = true
	_automatic_pending = false
	origin_updated.emit(position)


## Lightweight loading diagnostics for a game's loading indicator/telemetry.
func get_diagnostics() -> Dictionary:
	var failed:Array = []
	for chunk:SKChunk in _manager.get_all_chunks():
		if chunk.error != null: failed.append({"key": chunk.key, "error": str(chunk.error)})
	return {"worldspace": str(worldspace.id) if worldspace else "",
		"loaded": _manager.get_loaded_chunks().size(), "mounted": loaded_cells(),
		"loading": _manager._loading_keys.size(), "failed": failed, "automatic_update_pending": _automatic_pending}


## Clear exhausted load failures so an explicit or automatic refresh retries.
func retry_failed_cells() -> int:
	var count:int = 0
	for chunk:SKChunk in _manager.get_all_chunks():
		if _manager.retry_chunk(chunk.key): count += 1
	if count > 0: _has_origin = false
	return count


## Refresh the streaming grid around a world position. Awaits loads.
func update_origin(world_position: Vector3) -> void:
	if worldspace == null or _manager == null:
		return
	await _manager.update(to_local(world_position))


## Convert a world-space position to this streamer's grid.
func get_cell_coordinates(world_position:Vector3) -> Vector2i:
	return SKChunkUtils.world_to_chunk_coords(to_local(world_position), worldspace.cell_size) if worldspace else Vector2i.ZERO


## Cell ids currently mounted (streamed-in exteriors).
func loaded_cells() -> Array:
	var ids: Array = []
	for chunk in _manager.get_mounted_chunks():
		var cell_id: StringName = (chunk.data as Dictionary).get("cell_id", &"") if chunk.data is Dictionary else &""
		if cell_id != &"":
			ids.append(cell_id)
	return ids


## Borrow the currently mounted scene root. The streamer retains ownership and
## may free it on its next update. Returns null for unloaded cells or gaps.
func get_mounted_cell(cell_id:StringName) -> Node3D:
	if cell_id.is_empty() or not _manager.adapter is CellChunkAdapter:
		return null
	var adapter := _manager.adapter as CellChunkAdapter
	for chunk in _manager.get_mounted_chunks():
		if chunk.data is Dictionary and chunk.data.get("cell_id") == cell_id:
			return adapter.mounted.get(chunk.key) as Node3D
	return null


## Stop streaming: dispose the grid and restore the previous fade policy.
func stop() -> void:
	_stream_generation += 1
	_automatic_pending = false
	_has_origin = false
	_origin_elapsed = 0.0
	if _manager:
		_manager.dispose()
	if _previous_fade_distance >= 0.0:
		ProjectSettings.set_setting("skelerealms/actor_fade_distance", _previous_fade_distance)
		_previous_fade_distance = -1.0
		if SKEntityManager.instance:
			SKEntityManager.instance.invalidate_fade_cache()
	worldspace = null


## Preferred explicit world-unload/shutdown path: cancel, then join loading
## coroutines before the game frees this node or quits the application.
func stop_and_wait() -> void:
	stop()
	await _manager.wait_for_idle()


func _exit_tree() -> void:
	stop()
