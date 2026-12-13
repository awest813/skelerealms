@tool
extends ConfirmationDialog

var _button := Button.new()
var _id_field := LineEdit.new()
var _error := Label.new()
var _graph:GraphEdit
var _key:StringName
var _target:Resource
var _apply:Callable


func _ready() -> void:
	title = "Rename Node"
	ok_button_text = "Rename"
	dialog_hide_on_ok = false
	var fields := VBoxContainer.new()
	add_child(fields)
	var label := Label.new()
	label.text = "Node ID"
	fields.add_child(label)
	fields.add_child(_id_field)
	fields.add_child(_error)
	register_text_enter(_id_field)
	_id_field.text_changed.connect(_validate)
	confirmed.connect(_rename)


func install(toolbar:Container, graph:GraphEdit, key:StringName, apply:Callable) -> void:
	_graph = graph
	_key = key
	_apply = apply
	_button.text = "Rename Node…"
	_button.tooltip_text = "Select one node to rename its ID and update links in this graph."
	_button.disabled = true
	_button.pressed.connect(_open)
	toolbar.add_child(_button)
	graph.node_selected.connect(_selection_changed)
	graph.node_deselected.connect(_selection_changed)


func reset() -> void:
	hide()
	_target = null
	_button.disabled = true


func _selection_changed(_view:Node) -> void:
	_update_button.call_deferred()


func _selected_node() -> Resource:
	var selected:Resource
	for view in _graph.get_children():
		if view is GraphNode and view.selected and view.has_meta(_key):
			if selected:
				return null
			selected = view.get_meta(_key)
	return selected


func _update_button() -> void:
	_button.disabled = _selected_node() == null


func _open() -> void:
	_target = _selected_node()
	if not _target:
		return
	_id_field.text = String(_target.get(&"id"))
	_validate(_id_field.text)
	popup_centered_clamped(Vector2i(420, 135), 0.85)
	_id_field.grab_focus()
	_id_field.select_all()


func _validate(value:String) -> void:
	if not _target:
		return
	var id := StringName(value.strip_edges())
	_error.text = ""
	if id.is_empty():
		_error.text = "Enter a node ID."
	elif id != _target.get(&"id") and _count_id(id) > 0:
		_error.text = "This graph already contains that ID."
	get_ok_button().disabled = not _error.text.is_empty() or id == _target.get(&"id")


func _count_id(id:StringName) -> int:
	var count := 0
	for view in _graph.get_children():
		if view is GraphNode and view.has_meta(_key) and view.get_meta(_key).get(&"id") == id:
			count += 1
	return count


func _rename() -> void:
	if not visible or not _target:
		return
	_validate(_id_field.text)
	if get_ok_button().disabled:
		return
	var old_id:StringName = _target.get(&"id")
	var update_links := not old_id.is_empty() and _count_id(old_id) == 1
	var target := _target
	hide()
	_apply.call(target, StringName(_id_field.text.strip_edges()), update_links)
