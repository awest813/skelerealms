@tool
extends RefCounted
## Stores a kept graph in Godot's project-local editor cache.

const DIRECTORY := "res://.godot/skelerealms/graph_drafts"
const METADATA := &"skelerealms_graph_recovery"
const VERSION := 1


static func path_for(source:String) -> String:
	return DIRECTORY.path_join(source.sha256_text() + ".res")


static func supports(source:String) -> bool:
	return source.begins_with("res://") and not source.contains("::") \
		and source.get_extension().to_lower() in ["tres", "res"]


static func revision(source:String) -> String:
	var path := path_for(source)
	return FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""


static func write(record:Resource, base_hash:String, expected_revision:String) -> Error:
	var source := record.resource_path
	var error := DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if error != OK:
		return error
	var graph := record.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	if not graph:
		return ERR_CANT_CREATE
	graph.set_meta(METADATA, {version = VERSION, source = source, base_hash = base_hash})
	var target := path_for(source)
	var pending := "%s.%d.tmp.res" % [target, OS.get_process_id()]
	error = ResourceSaver.save(graph, pending)
	if error == OK:
		error = DirAccess.rename_absolute(pending, target) if revision(source) == expected_revision else ERR_ALREADY_EXISTS
	if FileAccess.file_exists(pending):
		DirAccess.remove_absolute(pending)
	return error


static func read(source:String) -> Dictionary:
	if not supports(source) or not FileAccess.file_exists(path_for(source)):
		return {}
	var before := revision(source)
	var draft := _load_checkpoint(path_for(source))
	if draft.is_empty() or revision(source) != before:
		return {}
	var saved:Resource = draft.graph
	saved.remove_meta(METADATA)
	var graph := saved.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	return {graph = graph, base_hash = draft.base_hash, revision = before} if graph else {}


static func list_checkpoints() -> Array[Dictionary]:
	var checkpoints:Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(DIRECTORY):
		return checkpoints
	for filename in DirAccess.get_files_at(DIRECTORY):
		if not filename.ends_with(".res") or filename.length() != 68:
			continue
		var path := DIRECTORY.path_join(filename)
		var draft := _load_checkpoint(path)
		if draft.is_empty():
			continue
		var graph:Resource = draft.graph
		var source:String = draft.source
		var exists := FileAccess.file_exists(source)
		var status := "Source missing"
		if exists:
			var unchanged:bool = not draft.base_hash.is_empty() and FileAccess.get_sha256(source) == draft.base_hash
			status = "Ready to restore" if unchanged else "Source changed"
		checkpoints.append({source = source, id = graph.get(&"id"), status = status, time = FileAccess.get_modified_time(path),
			kind = "Quest" if graph is QuestDefinition else "Dialogue"})
	checkpoints.sort_custom(func(a:Dictionary, b:Dictionary): return a.time > b.time if a.time != b.time else a.source < b.source)
	return checkpoints


static func _load_checkpoint(path:String) -> Dictionary:
	var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if not saved or not saved.has_meta(METADATA):
		return {}
	var info:Variant = saved.get_meta(METADATA)
	if not info is Dictionary or info.get("version") != VERSION or not info.get("source") is String \
			or not supports(info.source) or path_for(info.source) != path or not info.get("base_hash") is String:
		return {}
	if not saved is QuestDefinition and not saved is DialogueDefinition:
		return {}
	return {graph = saved, base_hash = info.base_hash, source = info.source}


static func remove_if_current(source:String, expected_revision:String) -> Error:
	if expected_revision.is_empty() or revision(source) != expected_revision:
		return ERR_BUSY
	return remove(source)


static func remove(source:String) -> Error:
	var path := path_for(source)
	return DirAccess.remove_absolute(path) if FileAccess.file_exists(path) else OK
