class_name SKSceneLoadTask
extends RefCounted
## Internal background scene load through Godot's threaded ResourceLoader.
## Scene instantiation and all gameplay state remain on the main thread.
## A strong registry ensures abandoned callers cannot abandon an engine task.

static var active_tasks:Array[RefCounted] = []
static var _by_path:Dictionary[String, SKSceneLoadTask] = {}
var _path:String
var _joined:bool = false
var _resource:Resource

static func request(path:String) -> SKSceneLoadTask:
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if ResourceUID.has_id(id): path = ResourceUID.get_id_path(id)
	path = path.simplify_path()
	if _by_path.has(path): return _by_path[path]
	var task := SKSceneLoadTask.new()
	task._path = path
	if not ResourceLoader.exists(path, "PackedScene"):
		task._joined = true
		return task
	if ResourceLoader.has_cached(path):
		task._resource = ResourceLoader.load(path, "PackedScene")
		task._joined = true
		return task
	# One request per scene path. Each successful request is collected in wait().
	if ResourceLoader.load_threaded_request(path, "PackedScene") != OK:
		task._joined = true
		return task
	_by_path[path] = task
	active_tasks.append(task)
	return task

func poll() -> bool:
	if not _joined and ResourceLoader.load_threaded_get_status(_path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		wait()
	return _joined

func wait() -> void:
	if _joined: return
	_resource = ResourceLoader.load_threaded_get(_path)
	_joined = true
	active_tasks.erase(self)
	if _by_path.get(_path) == self: _by_path.erase(_path)

func get_scene() -> PackedScene:
	return _resource as PackedScene if poll() else null

static func poll_completed() -> void:
	for task in active_tasks.duplicate(): task.poll()

static func drain_all() -> void:
	for task in active_tasks.duplicate(): task.wait()
