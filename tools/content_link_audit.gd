@tool
extends AcceptDialog
## Compares saved Skelerealms ID links with the project's saved records.

signal source_open_requested(path:String)

const References := preload("res://addons/skelerealms/tools/content_id_references.gd")
const SCAN_BUDGET_USEC := 3000

var waiting_for_catalog := false
var _reader := References.new()
var _targets:PackedStringArray
var _sources:PackedStringArray
var _target_cursor:int
var _source_cursor:int
var _definitions:Dictionary = {}
var _issues:Array[Dictionary] = []
var _results:Tree
var _summary:Label
var _details:TextEdit
var _open:Button
var _inspect:Button


func _ready() -> void:
	title = "Audit Record Links"
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(570, 290)
	add_child(content)
	_summary = Label.new()
	content.add_child(_summary)
	_results = Tree.new()
	_results.columns = 4
	_results.column_titles_visible = true
	_results.select_mode = Tree.SELECT_ROW
	_results.hide_root = true
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for index in _results.columns:
		_results.set_column_title(index, ["Issue", "Target ID", "Field", "Source File"][index])
	_results.set_column_expand_ratio(2, 2)
	_results.set_column_expand_ratio(3, 2)
	_results.item_selected.connect(_show_details)
	_results.nothing_selected.connect(_show_details)
	_results.item_activated.connect(_open_selected)
	content.add_child(_results)
	_details = TextEdit.new()
	_details.custom_minimum_size.y = 90
	_details.editable = false
	_details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_details.placeholder_text = "Select a result to see its full ID and source field."
	content.add_child(_details)
	_open = add_button("Open Source", false, &"open_source")
	_inspect = add_button("Inspect Rule", false, &"inspect_rule")
	_inspect.tooltip_text = "Open the flagged resource and focus its ID field in the Inspector."
	custom_action.connect(func(action:StringName):
		match action:
			&"open_source": _open_selected()
			&"inspect_rule": _inspect_selected()
	)
	set_process(false)
	visibility_changed.connect(func():
		if not visible:
			waiting_for_catalog = false
			set_process(false)
	)


func open_audit() -> void:
	waiting_for_catalog = true
	set_process(false)
	_results.clear()
	_results.create_item()
	_issues.clear()
	_details.text = ""
	_open.disabled = true
	_inspect.disabled = true
	_summary.text = "Waiting for the project catalog…"
	popup_centered_clamped(Vector2i(860, 415), 0.9)


func start(targets:PackedStringArray, sources:PackedStringArray) -> void:
	if not waiting_for_catalog or not visible:
		return
	waiting_for_catalog = false
	_targets = targets
	_sources = sources.duplicate()
	_target_cursor = 0
	_source_cursor = 0
	_definitions = {&"quest": {}, &"dialogue": {}, &"faction": {}}
	_reader = References.new()
	_summary.text = "Reading saved record IDs…"
	set_process(true)


func _process(_delta:float) -> void:
	var deadline := Time.get_ticks_usec() + SCAN_BUDGET_USEC
	while _target_cursor < _targets.size():
		var path := _targets[_target_cursor]
		_target_cursor += 1
		if FileAccess.file_exists(path):
			var identity := References.record_identity(path)
			if not identity.is_empty() and not identity.id.is_empty():
				var counts:Dictionary = _definitions[identity.domain]
				counts[identity.id] = counts.get(identity.id, 0) + 1
		if Time.get_ticks_usec() >= deadline:
			return
	while _source_cursor < _sources.size():
		var path := _sources[_source_cursor]
		_source_cursor += 1
		if FileAccess.file_exists(path):
			_check_source(path)
		if Time.get_ticks_usec() >= deadline:
			_summary.text = "Checking saved links · %d of %d files" % [_source_cursor, _sources.size()]
			return
	set_process(false)
	match _issues.size():
		0: _summary.text = "All supported saved ID links resolve within the project."
		1: _summary.text = "1 link issue in saved project files"
		_: _summary.text = "%d link issues in saved project files" % _issues.size()
	if not _issues.is_empty() and not _results.get_selected():
		_results.get_root().get_first_child().select(0)
		_show_details()


func _check_source(path:String) -> void:
	for link in _reader.links_in(path, ResourceLoader.get_dependencies(path)):
		var count:int = _definitions[link.domain].get(link.id, 0)
		if count == 1:
			continue
		var issue := "Ambiguous ID" if count > 1 else ("Empty ID" if link.id.is_empty() else "Unresolved in project")
		var result := _results.create_item(_results.get_root())
		result.set_text(0, "Unresolved" if issue == "Unresolved in project" else issue)
		result.set_text(1, "%s · %s" % [String(link.domain).capitalize(), "—" if link.id.is_empty() else link.id])
		result.set_text(2, link.field)
		result.set_text(3, path.trim_prefix("res://"))
		for column in _results.columns:
			result.set_tooltip_text(column, result.get_text(column))
		result.set_metadata(0, path)
		var entry := link.duplicate()
		entry.merge({path = path, issue = issue})
		result.set_metadata(1, entry)
		_issues.append(entry)


func _show_details() -> void:
	var result := _results.get_selected()
	_open.disabled = result == null
	_inspect.disabled = true
	_details.text = ""
	if result:
		var issue:Dictionary = result.get_metadata(1)
		_inspect.disabled = not issue.has("route")
		_details.text = "%s · %s\n%s\n%s" % [issue.issue, result.get_text(1), issue.path, issue.field]


func _open_selected() -> void:
	var result := _results.get_selected()
	if result:
		var path:String = result.get_metadata(0)
		hide()
		source_open_requested.emit(path)


func _inspect_selected() -> void:
	var result := _results.get_selected()
	if not result or _inspect.disabled:
		return
	var issue:Dictionary = result.get_metadata(1)
	var source := ResourceLoader.load(issue.path) if FileAccess.file_exists(issue.path) else null
	var rule := References.resolve_rule(source, issue) if source else null
	if not rule:
		_show_details()
		_details.text += "\nThe rule changed or moved. Open Source to review it, then save and run Audit Links again."
		return
	hide()
	References.inspect_rule(source, rule, issue.property)
