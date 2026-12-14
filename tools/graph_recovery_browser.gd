@tool
extends AcceptDialog
## Finds local checkpoints, including graphs whose source no longer exists.

signal open_requested(record:Resource)

const Draft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")
const SaveConflict := preload("res://addons/skelerealms/tools/graph_save_conflict.gd")

var _entries:Array[Dictionary] = []
var _selected := ""
var _copy_source := ""
var _copy_revision := ""
var _tree:Tree
var _search:LineEdit
var _recover_button:Button
var _copy_button:Button
var _status:Label
var _copy_dialog:SaveConflict


func _ready() -> void:
	title = "Graph Recovery Drafts"
	ok_button_text = "Close"
	var body := VBoxContainer.new()
	add_child(body)
	var bar := HBoxContainer.new()
	body.add_child(bar)
	_search = LineEdit.new()
	_search.placeholder_text = "Search drafts by name, type, or original file…"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_value:String): _show_entries())
	_search.text_submitted.connect(func(_value:String): _recover_selected())
	bar.add_child(_search)
	_button(bar, "Refresh", _reload)

	_tree = Tree.new()
	_tree.columns = 4
	_tree.hide_root = true
	_tree.column_titles_visible = true
	var columns := ["Record", "Type", "Status", "Original File"]
	for index in range(columns.size()):
		_tree.set_column_title(index, columns[index])
	_tree.set_column_expand(1, false)
	_tree.set_column_expand(2, false)
	_tree.set_column_custom_minimum_width(1, 80)
	_tree.set_column_custom_minimum_width(2, 130)
	_tree.set_column_expand_ratio(3, 2)
	_tree.custom_minimum_size = Vector2(530, 230)
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.item_selected.connect(_selection_changed)
	_tree.nothing_selected.connect(_selection_changed)
	_tree.item_activated.connect(_recover_selected)
	body.add_child(_tree)

	var actions := HBoxContainer.new()
	body.add_child(actions)
	_recover_button = _button(actions, "Recover Draft…", _recover_selected)
	_copy_button = _button(actions, "Save as Copy…", _copy_selected)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	actions.add_child(_status)
	_copy_dialog = SaveConflict.new()
	_copy_dialog.copy_saved.connect(_copy_saved)
	add_child(_copy_dialog)


func open() -> void:
	_search.clear()
	_reload()
	reset_size()
	popup_centered_clamped(Vector2i(900, 490), 0.9)
	_search.grab_focus()


func _reload() -> void:
	_entries = Draft.list_checkpoints()
	_show_entries()


func _show_entries() -> void:
	_tree.clear()
	var root := _tree.create_item()
	var query := _search.text.strip_edges().to_lower()
	var count := 0
	for entry in _entries:
		var text := "%s %s %s" % [entry.id, entry.kind, entry.source]
		if not query.is_empty() and not text.to_lower().contains(query):
			continue
		var row := _tree.create_item(root)
		row.set_text(0, String(entry.id) if entry.id else "Untitled Graph")
		row.set_text(1, entry.kind)
		row.set_text(2, entry.status)
		row.set_text(3, entry.source)
		row.set_tooltip_text(3, entry.source)
		row.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
		row.set_text_overrun_behavior(3, TextServer.OVERRUN_TRIM_ELLIPSIS)
		row.set_metadata(0, entry.source)
		if entry.source == _selected:
			row.select(0)
		count += 1
	_status.text = "No local graph drafts." if _entries.is_empty() else "%d of %d drafts" % [count, _entries.size()]
	_selection_changed()


func _selection_changed() -> void:
	var selected := _tree.get_selected()
	_selected = selected.get_metadata(0) if selected else ""
	_recover_button.disabled = _selected.is_empty()
	_copy_button.disabled = _selected.is_empty()


func _recover_selected() -> void:
	if _selected.is_empty():
		return
	var draft := _read_selected()
	if draft.is_empty():
		return
	if not draft.base_hash.is_empty() and FileAccess.file_exists(_selected) \
			and FileAccess.get_sha256(_selected) == draft.base_hash:
		var original := ResourceLoader.load(_selected)
		if original and original.get_script() == draft.graph.get_script():
			hide()
			open_requested.emit(original)
			return
	_open_copy(draft)


func _copy_selected() -> void:
	if not _selected.is_empty():
		var draft := _read_selected()
		if not draft.is_empty():
			_open_copy(draft)


func _read_selected() -> Dictionary:
	var draft := Draft.read(_selected)
	if draft.is_empty():
		_reload()
		_status.text = "That draft is no longer available. The list has been refreshed."
	return draft


func _open_copy(draft:Dictionary) -> void:
	_copy_source = _selected
	_copy_revision = draft.revision
	_copy_dialog.open_for(draft.graph, _copy_source, true)


func _copy_saved(record:Resource) -> void:
	Draft.remove_if_current(_copy_source, _copy_revision)
	_copy_source = ""
	_copy_revision = ""
	hide()
	open_requested.emit(record)


func _button(parent:Container, text:String, callback:Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
