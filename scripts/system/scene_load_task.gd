class_name SKSceneLoadTask
extends RefCounted
## Background scene load with progress. The engine's threaded resource loader
## does the work; scene instantiation and all gameplay state stay on the main
## thread. Requests for the same path (or a uid:// alias of it) share one
## task, and a strong registry keeps abandoned tasks alive until joined, so a
## caller dropping its reference never strands an engine load.

static var active_tasks:Array[RefCounted] = []
static var _by_path:Dictionary[String, SKSceneLoadTask] = {}
var _path:String
var _joined:bool = false
var _resource:Resource
var _progress:float = 0.0
## Whether an engine threaded request was issued and must be collected.
var _threaded:bool = false

static func request(path:String) -> SKSceneLoadTask:
	path = resolve_path(path)
	if _by_path.has(path): return _by_path[path]
	var task := SKSceneLoadTask.new()
	task._path = path
	if not ResourceLoader.exists(path, "PackedScene"):
		task._finish(null)
		return task
	if ResourceLoader.has_cached(path):
		task._finish(ResourceLoader.load(path, "PackedScene"))
		return task
	# One request per scene path, without extra sub-threads; each request is
	# collected exactly once in _collect().
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
		task._finish(null)
		return task
	task._threaded = true
	_by_path[path] = task
	active_tasks.append(task)
	return task

## The canonical path for [param path]: uid:// aliases resolved, simplified.
static func resolve_path(path:String) -> String:
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if ResourceUID.has_id(id): path = ResourceUID.get_id_path(id)
	return path.simplify_path()

## The path this task loads.
func get_path() -> String:
	return _path

## Advance the task; returns true once it has finished (loaded or failed).
func poll() -> bool:
	if _joined: return true
	var progress := []
	var status := ResourceLoader.load_threaded_get_status(_path, progress)
	if not progress.is_empty() and is_finite(float(progress[0])):
		_progress = clampf(float(progress[0]), _progress, 1.0)
	if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_collect()
	return _joined

## Load fraction in [0, 1]. Never goes backwards; 1 once finished.
func progress() -> float:
	return 1.0 if _joined else _progress

## Block until the load finishes.
func wait() -> void:
	if _joined: return
	_collect()


## Take the engine's result (blocking if still loading). Every issued request
## is collected exactly once, failed ones included, or the engine keeps its
## load token alive until exit.
func _collect() -> void:
	if _joined: return
	var resource:Resource = null
	if _threaded:
		_threaded = false
		if ResourceLoader.load_threaded_get_status(_path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			resource = ResourceLoader.load_threaded_get(_path)
	_finish(resource)

## Whether the load finished without a usable scene.
func failed() -> bool:
	return _joined and get_scene() == null

func get_scene() -> PackedScene:
	return _resource as PackedScene if poll() else null

func _finish(resource:Resource) -> void:
	_resource = resource
	_joined = true
	_progress = 1.0
	active_tasks.erase(self)
	if _by_path.get(_path) == self: _by_path.erase(_path)

static func poll_completed() -> void:
	for task in active_tasks.duplicate(): task.poll()

static func drain_all() -> void:
	for task in active_tasks.duplicate(): task.wait()
