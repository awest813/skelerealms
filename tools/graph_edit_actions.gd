@tool
extends RefCounted
## Keeps graph edits in a separate undo history for each authoring record.

const HISTORY_LIMIT := 24
const STEPS_PER_RECORD := 128
const GraphRecoveryDraft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")

var _histories:Dictionary[Resource, UndoRedo] = {}
var _saved_states:Dictionary[Resource, Variant] = {}
var _saved_files:Dictionary[String, String] = {}
var _drafts:Dictionary[Resource, bool] = {}
var _owned_recovery:Dictionary[String, Dictionary] = {}
var _clipboard:Array[Resource] = []
var _clipboard_id_counts:Dictionary[StringName, int] = {}
var _clipboard_owner_id := 0


func history_for(record:Resource) -> UndoRedo:
	if not record:
		return null
	var history:UndoRedo = _histories.get(record)
	if history:
		_histories.erase(record)
	else:
		history = UndoRedo.new()
		history.max_steps = STEPS_PER_RECORD
		_trim_histories()
	_histories[record] = history
	return history


func _trim_histories() -> void:
	var cached := _histories.size() - _drafts.size()
	for record in _histories.keys():
		if cached < HISTORY_LIMIT:
			break
		if _drafts.has(record):
			continue
		_histories[record].free()
		_histories.erase(record)
		_saved_states.erase(record)
		cached -= 1


func keep_draft(record:Resource, session_only:bool = false) -> Error:
	if not session_only and GraphRecoveryDraft.supports(record.resource_path):
		var result := checkpoint(record)
		if result != OK:
			return result
	_drafts[record] = true
	return OK


func checkpoint(record:Resource) -> Error:
	var source := record.resource_path
	if not GraphRecoveryDraft.supports(source):
		return ERR_INVALID_PARAMETER
	var expected := GraphRecoveryDraft.revision(source)
	if not expected.is_empty() and expected != _owned_revision(record):
		return ERR_ALREADY_EXISTS
	var result := GraphRecoveryDraft.write(record, _saved_files.get(source, ""), expected)
	if result == OK:
		claim_recovery(record)
	return result


func _owned_revision(record:Resource) -> String:
	var owner:Dictionary = _owned_recovery.get(record.resource_path, {})
	return owner.get("revision", "") if owner.get("id") == record.get_instance_id() else ""


func clear_checkpoint(record:Resource) -> void:
	if not record:
		return
	var source := record.resource_path
	var expected := _owned_revision(record)
	if not expected.is_empty():
		discard_recovery(source, expected)


func saved_draft(record:Resource) -> Dictionary:
	if not record or is_dirty(record):
		return {}
	var source := record.resource_path
	var draft := GraphRecoveryDraft.read(source)
	if draft.is_empty() or draft.graph.get_script() != record.get_script():
		return {}
	draft["stale"] = draft.base_hash.is_empty() or _file_hash(source) != draft.base_hash
	return draft


func claim_recovery(record:Resource, revision:String = "") -> void:
	var source := record.resource_path
	var current := GraphRecoveryDraft.revision(source) if revision.is_empty() else revision
	_owned_recovery[source] = {id = record.get_instance_id(), revision = current}


func discard_recovery(source:String, revision:String) -> Error:
	var result := GraphRecoveryDraft.remove_if_current(source, revision)
	if result == OK:
		_owned_recovery.erase(source)
	return result


func kept_drafts() -> Array[Resource]:
	return _drafts.keys()


func forget_draft(record:Resource) -> void:
	_drafts.erase(record)
	clear_checkpoint(record)


func draft_for(record:Resource) -> Resource:
	if not record or _drafts.has(record) or record.resource_path.is_empty():
		return record
	for draft in _drafts:
		if draft.resource_path == record.resource_path:
			return draft
	return record


func remember_saved(record:Resource) -> void:
	forget_draft(record)
	_saved_states[record] = _snapshot(record, {}, 0)
	var path := record.resource_path
	if not path.is_empty():
		_saved_files[path] = _file_hash(path)


func begin_tracking(record:Resource) -> void:
	if not record:
		return
	if not _saved_states.has(record):
		_saved_states[record] = _snapshot(record, {}, 0)
	var path := record.resource_path
	if not path.is_empty() and not path.contains("::") and not _saved_files.has(path):
		_saved_files[path] = _file_hash(path)


func has_save_conflict(record:Resource) -> bool:
	var path := record.resource_path
	return _saved_files.get(path, "") != _file_hash(path)


static func _file_hash(path:String) -> String:
	return FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""


func is_dirty(record:Resource) -> bool:
	return record != null and _saved_states.has(record) and _saved_states[record] != _snapshot(record, {}, 0)


static func _snapshot(value:Variant, visited:Dictionary, depth:int) -> Variant:
	if depth >= 32:
		return typeof(value)
	if value is Resource:
		var script:Script = value.get_script()
		if not script:
			return value.resource_path
		if visited.has(value):
			return visited[value]
		visited[value] = visited.size()
		var state:Array = [script.resource_path]
		for property in value.get_property_list():
			if _is_graph_property(property):
				state.append(_snapshot(value.get(property.name), visited, depth + 1))
		return state
	if value is Array:
		var elements:Array = []
		for item in value:
			elements.append(_snapshot(item, visited, depth + 1))
		return elements
	if value is Dictionary:
		var entries := {}
		for key in value:
			entries[key] = _snapshot(value[key], visited, depth + 1)
		return entries
	return value


func _notification(what:int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for history in _histories.values():
			history.free()


static func selected_resources(graph:GraphEdit, names:Array, key:StringName) -> Dictionary:
	var selected := {}
	for name in names:
		var view := graph.get_node_or_null(NodePath(str(name))) as GraphNode
		if view and view.has_meta(key):
			selected[view.get_meta(key)] = true
	return selected


static func clear_outgoing(graph:GraphEdit, node_name:StringName) -> void:
	for connection in graph.get_connection_list():
		if connection.from_node == node_name:
			graph.disconnect_node(connection.from_node, connection.from_port, connection.to_node, connection.to_port)


static func duplicate_selection(views:Array[GraphNode], key:StringName) -> Dictionary:
	var id_counts := _count_ids(views, key)
	return _plan_copies(selected_nodes(views, key), id_counts, id_counts.duplicate(), Vector2(64, 64))


func copy_selection(record:Resource, views:Array[GraphNode], key:StringName) -> void:
	var snapshots:Array[Resource] = []
	for source in selected_nodes(views, key):
		var snapshot := _clone_node(source)
		if not snapshot:
			return
		snapshots.append(snapshot)
	if snapshots.is_empty():
		return
	_clipboard = snapshots
	_clipboard_id_counts = _count_ids(views, key)
	_clipboard_owner_id = record.get_instance_id()


func paste_selection(record:Resource, views:Array[GraphNode], key:StringName, origin:Vector2) -> Dictionary:
	if _clipboard.is_empty():
		return {}
	var minimum:Vector2 = _clipboard[0].get(&"editor_position")
	for node in _clipboard:
		minimum = minimum.min(node.get(&"editor_position"))
	var plan := _plan_copies(_clipboard, _clipboard_id_counts, _count_ids(views, key), origin - minimum)
	plan.keep_outside = _clipboard_owner_id == record.get_instance_id()
	return plan


static func selected_nodes(views:Array[GraphNode], key:StringName) -> Array[Resource]:
	var selected:Array[Resource] = []
	for view in views:
		if view.selected:
			selected.append(view.get_meta(key))
	return selected


static func _count_ids(views:Array[GraphNode], key:StringName) -> Dictionary[StringName, int]:
	var id_counts:Dictionary[StringName, int] = {}
	for view in views:
		var id:StringName = view.get_meta(key).get(&"id")
		id_counts[id] = id_counts.get(id, 0) + 1
	return id_counts


static func _plan_copies(sources:Array[Resource], source_ids:Dictionary[StringName, int],
		used_ids:Dictionary[StringName, int], offset:Vector2) -> Dictionary:
	var copies:Dictionary[Resource, Resource] = {}
	var targets:Dictionary[StringName, StringName] = {}
	for source in sources:
		var source_id:StringName = source.get(&"id")
		var base := "node_copy" if source_id.is_empty() else "%s_copy" % source_id
		var id := StringName(base)
		var suffix := 2
		while used_ids.has(id):
			id = StringName("%s_%d" % [base, suffix])
			suffix += 1
		var copy := _clone_node(source)
		if not copy:
			return {copies = {}, targets = {}}
		copy.set(&"id", id)
		var position:Vector2 = source.get(&"editor_position")
		copy.set(&"editor_position", position + offset)
		used_ids[id] = 1
		copies[source] = copy
		if not source_id.is_empty() and source_ids[source_id] == 1:
			targets[source_id] = id
	return {copies = copies, targets = targets}


static func _clone_node(source:Resource) -> Resource:
	var copy := source.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	if copy is DialogueNode and source is DialogueNode:
		for index in copy.choices.size():
			var choice:DialogueChoice = copy.choices[index]
			if choice and choice == source.choices[index]:
				var cloned := choice.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as DialogueChoice
				if not cloned:
					return null
				copy.choices[index] = cloned
	return copy


static func remap_ids(ids:Array[StringName], targets:Dictionary, keep_outside:bool = true) -> Array[StringName]:
	var mapped:Array[StringName] = []
	for id in ids:
		if keep_outside or targets.has(id):
			mapped.append(targets.get(id, id))
	return mapped


static func select_resources(views:Array[GraphNode], key:StringName, records:Array) -> void:
	for view in views:
		view.selected = records.has(view.get_meta(key))


static func change(undo:UndoRedo, object:Object, field:StringName, value:Variant) -> void:
	var previous:Variant = object.get(field)
	if previous == value:
		return
	undo.add_do_property(object, field, value)
	undo.add_undo_property(object, field, previous)


static func recover_properties(undo:UndoRedo, record:Resource, draft:Resource) -> void:
	for property in draft.get_property_list():
		if _is_graph_property(property):
			change(undo, record, property.name, draft.get(property.name))


static func _is_graph_property(property:Dictionary) -> bool:
	var name:String = property.name
	# Loaded script placeholders expose exported fields as storage without the script-variable flag.
	return bool(property.usage & PROPERTY_USAGE_STORAGE) and not name.begins_with("metadata/") \
		and name not in ["script", "resource_name", "resource_path", "resource_local_to_scene", "resource_scene_unique_id"]


static func without_ids(ids:Array[StringName], removed:Dictionary) -> Array[StringName]:
	var remaining:Array[StringName] = []
	for id in ids:
		if not removed.has(id):
			remaining.append(id)
	return remaining


static func record_positions(undo:UndoRedo, record:Resource, editor:Control,
		views:Array[GraphNode], key:StringName) -> void:
	if not undo or not record:
		return
	var moved:Dictionary[Resource, Vector2] = {}
	for view in views:
		var node:Resource = view.get_meta(key)
		if node.get(&"editor_position") != view.position_offset:
			moved[node] = view.position_offset
	if moved.is_empty():
		return
	undo.create_action("Move Graph Nodes")
	change(undo, record, &"editor_layout_authored", true)
	for node in moved:
		change(undo, node, &"editor_position", moved[node])
	var refresh := Callable(editor, &"_sync_graph_positions").bind(record)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


static func sync_positions(views:Array[GraphNode], key:StringName) -> void:
	for view in views:
		var node:Resource = view.get_meta(key)
		view.position_offset = node.get(&"editor_position")


static func handle_history_shortcut(event:InputEvent, undo:UndoRedo) -> bool:
	if not event is InputEventKey or not event.pressed or event.echo:
		return false
	if not event.ctrl_pressed or event.alt_pressed or event.meta_pressed:
		return false
	if event.keycode != KEY_Z and event.keycode != KEY_Y:
		return false
	if undo:
		if event.keycode == KEY_Y or event.shift_pressed:
			undo.redo()
		else:
			undo.undo()
	return true
