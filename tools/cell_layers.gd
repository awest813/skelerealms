@tool
extends VBoxContainer
## Authoring groups on a cell's owned branches. View overrides are editor-only.

const LAYERS := &"_sk_cell_layers"
const MEMBERSHIP := &"_sk_cell_layer"
const GODOT_LOCK := &"_edit_lock_"
const LAYER_LOCK := &"_sk_cell_layer_lock"

var undo:EditorUndoRedoManager
var _root:Node3D
var _list:ItemList
var _name_field:LineEdit
var _assign:Button
var _remove:Button
var _hide_layer:Button
var _isolate:Button
var _lock:Button
var _status:Label
var _selected := ""
var _hidden:Dictionary[String, bool] = {}
var _isolated := ""
var _masked:Dictionary[int, VisualInstance3D] = {}
var _queued := false


func _ready() -> void:
	name = "Layers"
	_list = ItemList.new()
	_list.custom_minimum_size.y = 84
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(index:int):
		_selected = _list.get_item_metadata(index)
		_update_actions())
	add_child(_list)
	var create_row := HBoxContainer.new()
	add_child(create_row)
	_name_field = LineEdit.new()
	_name_field.placeholder_text = "Layer name"
	_name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_field.text_submitted.connect(func(_name:String): _add_layer())
	create_row.add_child(_name_field)
	_button(create_row, "Add", _add_layer)
	var membership_row := HBoxContainer.new()
	add_child(membership_row)
	_assign = _button(membership_row, "Assign Selection", _assign_selection)
	_remove = _button(membership_row, "Remove Empty", _remove_layer)
	var view_row := HBoxContainer.new()
	add_child(view_row)
	_hide_layer = _button(view_row, "Hide", _toggle_hidden)
	_isolate = _button(view_row, "Isolate", _toggle_isolated)
	_lock = _button(view_row, "Lock", _toggle_locked)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	undo.version_changed.connect(_queue_refresh)
	undo.history_changed.connect(_queue_refresh)
	EditorInterface.get_selection().selection_changed.connect(_update_actions)
	get_tree().node_added.connect(_scene_tree_changed)
	get_tree().node_removed.connect(_scene_tree_changed)
	_refresh()


func _button(parent:Control, label:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = label
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func set_cell(root:Node3D) -> void:
	if is_instance_valid(_root) and _root == root:
		return
	_restore_view()
	_root = root
	_selected = ""
	_hidden.clear()
	_isolated = ""
	_refresh()


func _layer_data() -> Dictionary:
	return _root.get_meta(LAYERS, {}) if is_instance_valid(_root) else {}


func _branches() -> Array[Node3D]:
	var branches:Array[Node3D] = []
	if is_instance_valid(_root):
		for child in _root.get_children():
			if child is Node3D and child.owner == _root:
				branches.append(child)
	return branches


func _layer_of(branch:Node3D) -> String:
	var layer := String(branch.get_meta(MEMBERSHIP, ""))
	return layer if _layer_data().has(layer) else ""


func _branch_of(node:Node) -> Node3D:
	while node and node != _root:
		if node.get_parent() == _root:
			return node as Node3D if node.owner == _root else null
		node = node.get_parent()
	return null


func allows_edit(node:Node) -> bool:
	if not is_instance_valid(_root):
		return true
	var branch := _branch_of(node)
	if not branch:
		return true
	var layer := _layer_of(branch)
	return not _is_masked(layer) and not _layer_data().get(layer, false)


func _is_masked(layer:String) -> bool:
	return _hidden.has(layer) or (not _isolated.is_empty() and layer != _isolated)


func _selection() -> Array[Node3D]:
	var branches:Array[Node3D] = []
	if not is_instance_valid(_root):
		return branches
	for node in EditorInterface.get_selection().get_selected_nodes():
		var branch := _branch_of(node)
		if branch and allows_edit(branch) and not branches.has(branch):
			branches.append(branch)
	return branches


func _update_actions() -> void:
	if not _list:
		return
	var active := is_instance_valid(_root)
	var layers := _layer_data()
	var named := layers.has(_selected)
	_name_field.editable = active
	_assign.disabled = not active or _selection().is_empty() or _is_masked(_selected) or layers.get(_selected, false)
	_remove.disabled = not named or _branches().any(func(branch:Node3D): return _layer_of(branch) == _selected)
	_hide_layer.disabled = not active
	_isolate.disabled = not named and _isolated.is_empty()
	_lock.disabled = not named
	_hide_layer.text = "Show" if _hidden.has(_selected) else "Hide"
	_isolate.text = "Clear Isolation" if not _isolated.is_empty() else "Isolate"
	_lock.text = "Unlock" if layers.get(_selected, false) else "Lock"


func _refresh() -> void:
	_queued = false
	if not _list:
		return
	var layers := _layer_data()
	if not layers.has(_selected):
		_selected = ""
	if not layers.has(_isolated):
		_isolated = ""
	var counts := {"": 0}
	for layer:String in layers:
		counts[layer] = 0
	for branch in _branches():
		var layer := _layer_of(branch)
		counts[layer] += 1
	var names := PackedStringArray(layers.keys())
	names.sort()
	names.insert(0, "")
	_list.clear()
	for layer in names:
		var suffix := " · locked" if layers.get(layer, false) else ""
		if _is_masked(layer):
			suffix += " · hidden"
		var index := _list.add_item("%s (%d)%s" % ["Unassigned" if layer.is_empty() else layer, counts[layer], suffix])
		_list.set_item_metadata(index, layer)
		if layer == _selected:
			_list.select(index)
	_refresh_view()
	_update_actions()


func _queue_refresh() -> void:
	if is_instance_valid(_root) and not _queued:
		_queued = true
		_refresh.call_deferred()


func _scene_tree_changed(node:Node) -> void:
	if is_instance_valid(_root) and (_root.is_ancestor_of(node) or _masked.has(node.get_instance_id())):
		_queue_refresh()


func _add_layer() -> void:
	if not is_instance_valid(_root):
		return
	var layer := _name_field.text.strip_edges()
	var layers := _layer_data()
	if layer.is_empty() or layer.nocasecmp_to("Unassigned") == 0 or layers.keys().any(func(key:String): return key.nocasecmp_to(layer) == 0):
		_status.text = "Enter a unique layer name."
		return
	var updated := layers.duplicate()
	updated[layer] = false
	_selected = layer
	_undo_layers("Add Cell Layer", updated)
	_name_field.clear()
	_status.text = "Select objects and choose Assign Selection."
	_refresh()


func _remove_layer() -> void:
	if _remove.disabled:
		return
	var updated := _layer_data().duplicate()
	updated.erase(_selected)
	_hidden.erase(_selected)
	_undo_layers("Remove Empty Cell Layer", updated)


func _undo_layers(action:String, updated:Dictionary) -> void:
	undo.create_action(action, UndoRedo.MERGE_DISABLE, _root)
	_record_meta(_root, LAYERS, updated)
	undo.commit_action()


func _assign_selection() -> void:
	if _assign.disabled:
		return
	undo.create_action("Assign Objects to Cell Layer", UndoRedo.MERGE_DISABLE, _root)
	for branch in _selection():
		_record_meta(branch, MEMBERSHIP, _selected if not _selected.is_empty() else null)
	undo.commit_action()


func _record_meta(node:Node, key:StringName, value:Variant) -> void:
	undo.add_do_method(node, &"set_meta", key, value)
	undo.add_undo_method(node, &"set_meta", key, node.get_meta(key) if node.has_meta(key) else null)


func _toggle_hidden() -> void:
	if _hidden.has(_selected):
		_hidden.erase(_selected)
	else:
		_hidden[_selected] = true
	_refresh()


func _toggle_isolated() -> void:
	_isolated = _selected if _isolated.is_empty() else ""
	_refresh()


func _toggle_locked() -> void:
	var layers := _layer_data().duplicate()
	if not layers.has(_selected):
		return
	var locking:bool = not layers[_selected]
	layers[_selected] = locking
	undo.create_action("Lock Cell Layer" if locking else "Unlock Cell Layer", UndoRedo.MERGE_DISABLE, _root)
	_record_meta(_root, LAYERS, layers)
	for branch in _branches():
		if _layer_of(branch) == _selected:
			_record_branch_lock(branch, locking)
	undo.commit_action()
	_refresh()


func _record_branch_lock(node:Node, locking:bool) -> void:
	if node is Node3D and node.owner == _root:
		if locking and not node.get_meta(GODOT_LOCK, false):
			_record_meta(node, GODOT_LOCK, true)
			_record_meta(node, LAYER_LOCK, true)
		elif not locking and node.has_meta(LAYER_LOCK):
			_record_meta(node, GODOT_LOCK, null)
			_record_meta(node, LAYER_LOCK, null)
	for child in node.get_children():
		if child.owner == _root:
			_record_branch_lock(child, locking)


func _refresh_view() -> void:
	var wanted:Dictionary[int, VisualInstance3D] = {}
	for branch in _branches():
		if _is_masked(_layer_of(branch)):
			_collect_visuals(branch, wanted)
	for id in _masked:
		if not wanted.has(id):
			_restore_visual(_masked[id])
	for id in wanted:
		var visual := wanted[id]
		if not _masked.has(id):
			visual.visibility_changed.connect(_hide_visual.bind(visual), CONNECT_DEFERRED)
		_hide_visual(visual)
	_masked = wanted
	var selection := EditorInterface.get_selection()
	for node in selection.get_selected_nodes():
		if not allows_edit(node):
			selection.remove_node(node)


func _collect_visuals(node:Node, result:Dictionary[int, VisualInstance3D]) -> void:
	if node is VisualInstance3D:
		result[node.get_instance_id()] = node
	for child in node.get_children():
		_collect_visuals(child, result)


func _hide_visual(visual:VisualInstance3D) -> void:
	if is_instance_valid(visual) and visual.is_inside_tree() and is_instance_valid(_root):
		var branch := _branch_of(visual)
		if branch and _is_masked(_layer_of(branch)):
			RenderingServer.instance_set_visible(visual.get_instance(), false)


func _restore_visual(visual:VisualInstance3D) -> void:
	if is_instance_valid(visual):
		visual.visibility_changed.disconnect(_hide_visual.bind(visual))
		if visual.is_inside_tree():
			RenderingServer.instance_set_visible(visual.get_instance(), visual.is_visible_in_tree())


func _restore_view() -> void:
	for visual in _masked.values():
		_restore_visual(visual)
	_masked.clear()


func _exit_tree() -> void:
	_restore_view()
