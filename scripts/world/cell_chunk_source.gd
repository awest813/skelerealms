class_name CellChunkSource
extends SKChunkSource
const SceneLoadTask := preload("../system/scene_load_task.gd")
## SKChunkSource over a [WorldspaceDefinition]: grid coordinates resolve to
## cell scenes, loaded hitch-free on worker threads.
##
## Payload contract (the manager treats null as load ERROR, with retries):
## - {"scene": PackedScene, "cell_id": StringName, "coords": Vector2i} — a cell.
## - {} (empty dict) — nothing here: wilderness gaps and interior cells,
##   which doors load instead. Loads cleanly, mounts nothing.
## - null — real failure (bad path, corrupt scene). Retried, then reported.


var worldspace: WorldspaceDefinition


func _init(worldspace_definition: WorldspaceDefinition = null) -> void:
	worldspace = worldspace_definition


func load_chunk(coords: Vector2i, cancelled: SKCancelToken = null) -> Variant:
	if worldspace == null:
		return null
	var cell := worldspace.get_cell(coords)
	if cell == null or cell.interior or cell.scene_path.is_empty():
		return {}
	if cancelled and cancelled.is_cancelled:
		return null
	# Requests sharing a scene path share one worker, including across loaders.
	var task := SceneLoadTask.request(cell.scene_path)
	while not task.poll():
		await Engine.get_main_loop().process_frame
	if cancelled and cancelled.is_cancelled:
		return null
	var scene := task.get_scene()
	if scene == null or not scene.can_instantiate():
		return null
	return {"scene": scene, "cell_id": cell.id, "coords": coords}
