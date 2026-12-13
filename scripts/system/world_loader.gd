class_name WorldLoader
extends Node
const SceneLoadTask := preload("scene_load_task.gd")
## Owns exactly one active world and commits only validated destinations.

var world_paths: Dictionary[String, String] = {}
## Unused since world discovery moved to [method SKWorldAuthoring.scan_worlds].
var regex: RegEx
var loading_path: String
var last_load_progress: float = 0.0
var _previous_world_id: String = ""
var _destination_id: String = ""
var _request_active := false
var _committing := false
var _was_paused := false
var active_world_id: String = ""
var _scene_task:RefCounted
## Most worlds kept warm by [method preload_world]; the oldest is released first.
@export var max_preloaded_worlds: int = 2
## World id -> finished or running preload task (holds the scene in memory).
var _preloads: Dictionary = {}
var _last_emitted_progress: float = -1.0

signal begin_world_loading
signal world_loading_ready
## Legacy misspelt name; [signal load_progress_updated] carries the same value.
signal load_scene_progess_updated(percent: float)
## Load progress in [0, 1] while a world loads.
signal load_progress_updated(percent: float)
signal world_loading_failed(error_message: String)
## Emitted just before the current world is freed (it is still in the tree).
signal world_unloading(world_id: String)
## Emitted after a new world is in the tree.
signal world_changed(previous_world_id: String, world_id: String)

func _enter_tree() -> void:
	if get_child_count() > 0:
		GameInfo.world = get_child(0).name
		active_world_id = str(GameInfo.world)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	regex = RegEx.new()
	regex.compile("([^\\/\n\\r]+)\\.t?scn")
	_cache_worlds(ProjectSettings.get_setting("skelerealms/worlds_path", "res://worlds"))

func _exit_tree() -> void:
	if _scene_task:
		_scene_task.wait()
		_scene_task = null
	# Never leave the global loading/pause flags stuck if the host swaps or frees
	# the loader while a threaded request is still in flight.
	if _request_active or GameInfo.is_loading:
		_end_request()


func _process(_delta: float) -> void:
	if not _request_active or _committing:
		return
	if _scene_task == null:
		return
	var done:bool = _scene_task.poll()
	# Instantiation still follows, so the load phase reports up to 90 %.
	_report_progress(0.9 * _scene_task.progress())
	if not done: return
	var scene:PackedScene = _scene_task.get_scene()
	_scene_task = null
	if scene == null or not scene.can_instantiate():
		_abort("Destination is not an instantiable scene: %s" % loading_path)
		return
	_committing = true
	_finish_load.call_deferred(scene)

## Returns false if the request cannot begin. Completion is signalled separately.
func load_world(wid: String) -> bool:
	if _request_active or GameInfo.is_loading:
		return false
	if not world_paths.has(wid):
		world_loading_failed.emit("World not found: %s" % wid)
		return false
	_request_active = true
	_previous_world_id = active_world_id if not active_world_id.is_empty() else str(GameInfo.world)
	_destination_id = wid
	loading_path = world_paths[wid]
	last_load_progress = 0.0
	_last_emitted_progress = -1.0
	_was_paused = get_tree().paused
	GameInfo.is_loading = true
	GameInfo.pause_game(true)
	begin_world_loading.emit()
	GameInfo.game_loading.emit(wid)
	_scene_task = SceneLoadTask.request(loading_path)
	_report_progress(0.0)
	return true


## Start loading [param wid] in the background so a later [method load_world]
## (a door the player is walking toward, the next fast-travel target)
## commits almost instantly. Keeps at most [member max_preloaded_worlds].
## Returns false for unknown worlds.
func preload_world(wid: String) -> bool:
	if not world_paths.has(wid):
		return false
	if _preloads.has(wid):
		return true
	_preloads[wid] = SceneLoadTask.request(world_paths[wid])
	while _preloads.size() > maxi(max_preloaded_worlds, 0):
		_preloads.erase(_preloads.keys()[0])
	return _preloads.has(wid)


## Whether [param wid] has finished preloading and is ready to commit.
func is_world_preloaded(wid: String) -> bool:
	return _preloads.has(wid) and _preloads[wid].poll() and _preloads[wid].get_scene() != null


## Drop every preloaded world (e.g. on low memory or after fast travel).
func release_preloads() -> void:
	_preloads.clear()


## The root node of the current world, or null.
func get_active_world() -> Node:
	for child in get_children():
		if not child.is_queued_for_deletion():
			return child
	return null


## Whether [param wid] is the world currently in the tree.
func is_world_active(wid: String) -> bool:
	return not wid.is_empty() and wid == active_world_id and get_active_world() != null


func _report_progress(value: float) -> void:
	value = clampf(value, last_load_progress, 1.0)
	last_load_progress = value
	if is_equal_approx(value, _last_emitted_progress):
		return
	_last_emitted_progress = value
	load_scene_progess_updated.emit(value)
	load_progress_updated.emit(value)

func _finish_load(scene: PackedScene) -> void:
	var next_world := scene.instantiate()
	if next_world == null:
		_abort("Could not instantiate destination.")
		return
	var previous := active_world_id
	_unload_world()
	GameInfo.world = StringName(_destination_id)
	active_world_id = _destination_id
	add_child(next_world)
	# The destination is live; no need to keep a warm copy of it.
	_preloads.erase(_destination_id)
	_end_request()
	_report_progress(1.0)
	world_changed.emit(previous, active_world_id)
	world_loading_ready.emit()
	GameInfo.game_loaded.emit()

func _unload_world() -> void:
	if get_child_count() > 0:
		world_unloading.emit(active_world_id)
	for old_world in get_children():
		remove_child(old_world)
		old_world.queue_free()

func _end_request() -> void:
	_request_active = false
	_committing = false
	GameInfo.is_loading = false
	loading_path = ""
	if not _was_paused:
		GameInfo.unpause_game()

func _abort(error_message: String = "Unknown world loading error.") -> void:
	# The original world stays attached throughout preparation, so rollback
	# requires no instantiation and cannot duplicate the world.
	GameInfo.world = StringName(_previous_world_id)
	_end_request()
	world_loading_failed.emit(error_message)


## Searches the worlds directory and caches filepaths, matching them to their name
func _cache_worlds(path:String) -> void:
	if DirAccess.open(path) == null:
		push_warning("WorldLoader: Could not open directory '%s'." % path)
		return
	# Shared with the editor tools so the editor and runtime agree on world ids.
	var found := SKWorldAuthoring.scan_worlds(path)
	for id in found:
		world_paths[String(id)] = String(found[id])
