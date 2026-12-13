@tool
extends AcceptDialog
## Looks up saved resource references and engine-defined ID links.

signal resource_open_requested(resource:Resource)

const IdReferences := preload("res://addons/skelerealms/tools/content_id_references.gd")

var _source_paths:PackedStringArray
var _target_path:String
var _target_uid:String
var _ambiguous_id:bool
var _has_id:bool
var _id_references := IdReferences.new()
var _rules_by_source:Dictionary[String, Array] = {}
var _cursor:int
var _summary:Label
var _results:ItemList
var _details:TextEdit
var _open_file:Button
var _inspect:Button
var _rule_picker:OptionButton


func _ready() -> void:
	title = "Where Used"
	ok_button_text = "Close"
	var layout := VBoxContainer.new()
	layout.custom_minimum_size = Vector2(510, 270)
	add_child(layout)
	_summary = Label.new()
	layout.add_child(_summary)
	_results = ItemList.new()
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.item_selected.connect(_show_details)
	_results.item_activated.connect(_open_source)
	layout.add_child(_results)
	_details = TextEdit.new()
	_details.custom_minimum_size.y = 112
	_details.editable = false
	_details.placeholder_text = "Select a file to see its references."
	_details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	layout.add_child(_details)
	_rule_picker = OptionButton.new()
	_rule_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_rule_picker.fit_to_longest_item = false
	_rule_picker.tooltip_text = "Choose the matching rule to inspect."
	_rule_picker.hide()
	layout.add_child(_rule_picker)
	_open_file = add_button("Open File", false, &"open_file")
	_inspect = add_button("Inspect Rule", false, &"inspect_rule")
	_inspect.disabled = true
	custom_action.connect(_open_selected)
	set_process(false)
	visibility_changed.connect(func(): set_process(visible and _cursor < _source_paths.size()))


func browse(path:String, candidates:PackedStringArray, duplicate_id:bool = false) -> void:
	_target_path = path
	var uid := ResourceLoader.get_resource_uid(path)
	_target_uid = "" if uid == ResourceUID.INVALID_ID else ResourceUID.id_to_text(uid)
	_has_id = _id_references.choose_target(path)
	_ambiguous_id = _has_id and duplicate_id
	_source_paths = candidates.duplicate()
	_cursor = 0
	title = "Where Used — " + path.get_file()
	_summary.text = "Looking for references in saved project files…"
	_results.clear()
	_rules_by_source.clear()
	_rule_picker.clear()
	_rule_picker.hide()
	_details.text = ""
	_open_file.disabled = true
	_inspect.disabled = true
	popup_centered_clamped(Vector2i(640, 390), 0.85)
	set_process(true)


func _process(_delta:float) -> void:
	var deadline := Time.get_ticks_usec() + 3000
	while _cursor < _source_paths.size():
		var path := _source_paths[_cursor]
		_cursor += 1
		if path != _target_path and FileAccess.file_exists(path):
			_check_source(path)
		if Time.get_ticks_usec() >= deadline:
			return
	set_process(false)
	var count := _results.item_count
	match count:
		0: _summary.text = "No references found in saved scenes or resources."
		1: _summary.text = "1 saved file references this record."
		_: _summary.text = "%d saved files reference this record." % count
	if _ambiguous_id:
		_summary.text += "\nMultiple records share this ID. ID matches can refer to any of them."
	if count > 0 and _results.get_selected_items().is_empty():
		_results.select(0)
		_show_details(0)


func _check_source(path:String) -> void:
	var dependencies := ResourceLoader.get_dependencies(path)
	var direct := _has_dependency(dependencies)
	var links:Array[Dictionary] = _id_references.links_in(path, dependencies) if _has_id else []
	if not direct and links.is_empty():
		return
	var label := path.trim_prefix("res://")
	var details := PackedStringArray([path])
	if direct:
		details.append("Resource reference")
	if not links.is_empty():
		label += "  ·  %d ID %s" % [links.size(), "link" if links.size() == 1 else "links"]
		details.append("Matching ID fields")
		var rules:Array[Dictionary] = []
		for link:Dictionary in links:
			details.append(link.field)
			if link.has("route"):
				rules.append(link)
		_rules_by_source[path] = rules
	var index := _results.add_item(label)
	_results.set_item_metadata(index, path)
	_results.set_item_tooltip(index, "\n".join(details))


func _has_dependency(dependencies:PackedStringArray) -> bool:
	for dependency in dependencies:
		var last := dependency.get_slice("::", dependency.get_slice_count("::") - 1)
		if last == _target_path or (not _target_uid.is_empty() and dependency.get_slice("::", 0) == _target_uid):
			return true
	return false


func _show_details(index:int) -> void:
	_details.text = _results.get_item_tooltip(index)
	_open_file.disabled = false
	_rule_picker.clear()
	var path:String = _results.get_item_metadata(index)
	for rule:Dictionary in _rules_by_source.get(path, []):
		_rule_picker.add_item(rule.field)
		_rule_picker.set_item_metadata(_rule_picker.item_count - 1, rule)
	_rule_picker.visible = _rule_picker.item_count > 0
	_inspect.disabled = not _rule_picker.visible


func _open_selected(action:StringName) -> void:
	var selection := _results.get_selected_items()
	if selection.is_empty():
		return
	if action == &"inspect_rule":
		_inspect_rule(selection[0])
	else:
		_open_source(selection[0])


func _inspect_rule(index:int) -> void:
	if _rule_picker.selected < 0:
		return
	var path:String = _results.get_item_metadata(index)
	var link:Dictionary = _rule_picker.get_item_metadata(_rule_picker.selected)
	var source := ResourceLoader.load(path) if FileAccess.file_exists(path) else null
	var rule := IdReferences.resolve_rule(source, link) if source else null
	if not rule:
		_details.text = "The rule changed or moved. Open File to review it, then save and run Where Used again.\n\n" + _results.get_item_tooltip(index)
		_details.scroll_vertical = 0
		return
	hide()
	IdReferences.inspect_rule(source, rule, link.property)


func _open_source(index:int) -> void:
	var path:String = _results.get_item_metadata(index)
	if path.get_extension().to_lower() in ["tscn", "scn"] and ResourceLoader.exists(path):
		hide()
		EditorInterface.open_scene_from_path(path)
		return
	if ResourceLoader.exists(path):
		var resource := ResourceLoader.load(path)
		if resource:
			hide()
			resource_open_requested.emit(resource)
