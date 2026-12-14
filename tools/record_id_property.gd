@tool
extends EditorProperty
## A typed record picker for Inspector properties stored as StringName IDs.

const Browser := preload("res://addons/skelerealms/tools/content_browser.gd")

var browser:Browser
var domain:StringName
var _field:LineEdit
var _browse:Button
var _popup:ConfirmationDialog
var _filter:LineEdit
var _results:Tree
var _summary:Label
var _choices:Array[Dictionary]
var _read_only := false


func _init() -> void:
	name = "SkelerealmsRecordIdProperty"
	var row := HBoxContainer.new()
	add_child(row)
	_field = LineEdit.new()
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_submitted.connect(func(_text:String): _commit_text())
	_field.focus_exited.connect(_commit_text)
	row.add_child(_field)
	add_focusable(_field)
	_browse = Button.new()
	_browse.text = "…"
	_browse.tooltip_text = "Choose a record by name or ID"
	_browse.pressed.connect(_open_picker)
	row.add_child(_browse)
	add_focusable(_browse)


func _update_property() -> void:
	var object := get_edited_object()
	if is_instance_valid(object):
		_field.text = str(object.get(get_edited_property()))


func _set_read_only(read_only:bool) -> void:
	_read_only = read_only
	_field.editable = not read_only
	_browse.disabled = read_only
	if read_only and is_instance_valid(_popup):
		_popup.hide()


func _commit_text() -> void:
	_commit_id(StringName(_field.text))


func _commit_id(value:StringName) -> void:
	var object := get_edited_object()
	var property := get_edited_property()
	if not _read_only and is_instance_valid(object) and object.get(property) != value:
		_field.text = String(value)
		emit_changed(property, value)


func _open_picker() -> void:
	if _read_only or not is_instance_valid(browser):
		return
	if not is_instance_valid(_popup):
		_build_picker()
	_filter.clear()
	browser.request_index()
	_popup.popup_centered_clamped(Vector2i(640, 420), 0.85)
	_refresh_choices()
	_filter.grab_focus()


func _build_picker() -> void:
	_popup = ConfirmationDialog.new()
	_popup.title = "Choose %s" % String(domain).capitalize()
	_popup.ok_button_text = "Use ID"
	_popup.dialog_hide_on_ok = false
	_popup.confirmed.connect(_use_selection)
	add_child(_popup)
	var layout := VBoxContainer.new()
	layout.custom_minimum_size = Vector2(470, 255)
	_popup.add_child(layout)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Search by name, ID, or file…"
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(func(_text:String): _show_choices())
	_filter.text_submitted.connect(func(_text:String): _use_selection())
	layout.add_child(_filter)
	_results = Tree.new()
	_results.columns = 3
	_results.hide_root = true
	_results.select_mode = Tree.SELECT_ROW
	_results.column_titles_visible = true
	for column in _results.columns:
		_results.set_column_title(column, ["Name", "ID", "Project File"][column])
	_results.set_column_expand_ratio(0, 2)
	_results.set_column_expand_ratio(1, 2)
	_results.set_column_expand_ratio(2, 3)
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.item_selected.connect(_selection_changed)
	_results.item_activated.connect(_use_selection)
	layout.add_child(_results)
	_summary = Label.new()
	_summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(_summary)
	browser.records_changed.connect(_refresh_choices)


func _refresh_choices() -> void:
	if not _popup.visible:
		return
	_choices = browser.choices_for(domain)
	_show_choices()


func _show_choices() -> void:
	var query := _filter.text.strip_edges().to_lower()
	var selected := _results.get_selected()
	var selected_path:String = selected.get_metadata(0).path if selected else ""
	_results.clear()
	var root := _results.create_item()
	var current:TreeItem
	var previous:TreeItem
	for choice in _choices:
		if not query.is_empty() and not choice.query.contains(query):
			continue
		var item := _results.create_item(root)
		item.set_text(0, choice.title)
		item.set_text(1, choice.id)
		item.set_text(2, choice.path.trim_prefix("res://"))
		item.set_tooltip_text(0, choice.title)
		item.set_tooltip_text(1, choice.id)
		item.set_tooltip_text(2, choice.path)
		item.set_metadata(0, choice)
		if choice.ambiguous:
			item.set_icon(1, get_theme_icon(&"StatusWarning", &"EditorIcons"))
		if choice.id == _field.text and current == null:
			current = item
		if choice.path == selected_path:
			previous = item
	if previous:
		previous.select(0)
	elif current:
		current.select(0)
	elif root.get_child_count() == 1:
		root.get_first_child().select(0)
	_selection_changed()


func _selection_changed() -> void:
	var selected := _results.get_selected()
	_popup.get_ok_button().disabled = selected == null
	if selected and selected.get_metadata(0).ambiguous:
		_summary.text = "Multiple records share this ID."
	elif browser.is_indexing():
		_summary.text = "Indexing project records…"
	elif _results.get_root().get_child_count() == 0:
		_summary.text = "No matching %s records." % String(domain)
	else:
		_summary.text = ""


func _use_selection() -> void:
	var item := _results.get_selected()
	if item:
		_commit_id(StringName(item.get_metadata(0).id))
		_popup.hide()
