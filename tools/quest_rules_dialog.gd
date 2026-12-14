@tool
extends ConfirmationDialog
## Configure the objective requirements for a quest without editing raw IDs.

signal rules_applied(quest:QuestDefinition, starts:Array[StringName], completion:Array[StringName])

var _quest:QuestDefinition
var _starts:Array[StringName] = []
var _completion:Array[StringName] = []
var _objectives:Tree
var _summary:Label


func _ready() -> void:
	title = "Quest Start and Completion"
	ok_button_text = "Apply Rules"
	var body := VBoxContainer.new()
	add_child(body)
	_summary = Label.new()
	_summary.custom_minimum_size.x = 420
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_summary)
	_objectives = Tree.new()
	_objectives.columns = 3
	_objectives.column_titles_visible = true
	_objectives.set_column_title(0, "Objective")
	_objectives.set_column_title(1, "Start")
	_objectives.set_column_title(2, "Required")
	_objectives.set_column_expand(1, false)
	_objectives.set_column_expand(2, false)
	_objectives.set_column_custom_minimum_width(1, 72)
	_objectives.set_column_custom_minimum_width(2, 85)
	_objectives.hide_root = true
	_objectives.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_objectives.custom_minimum_size = Vector2(420, 240)
	_objectives.item_edited.connect(_change_rule)
	body.add_child(_objectives)
	var defaults := HBoxContainer.new()
	body.add_child(defaults)
	var reset_start := Button.new()
	reset_start.text = "Use Automatic Starts"
	reset_start.pressed.connect(_reset_rule.bind(1))
	defaults.add_child(reset_start)
	var reset_completion := Button.new()
	reset_completion.text = "Require All Objectives"
	reset_completion.pressed.connect(_reset_rule.bind(2))
	defaults.add_child(reset_completion)
	confirmed.connect(_apply)


func open_for(quest:QuestDefinition) -> void:
	_quest = quest
	_starts = quest.start_node_ids.duplicate()
	_completion = quest.completion_node_ids.duplicate()
	_build_rows()
	_refresh_summary()
	reset_size()
	popup_centered_clamped(Vector2i(660, 455), 0.85)


func _build_rows() -> void:
	_objectives.clear()
	var root := _objectives.create_item()
	var counts:Dictionary[StringName, int] = {}
	for node in _quest.nodes:
		counts[node.id] = counts.get(node.id, 0) + 1
	var added := {}
	for node in _quest.nodes:
		var id := node.id
		if added.has(id):
			continue
		added[id] = true
		var label := String(id)
		if id.is_empty():
			label = "(unnamed objective)"
		elif counts[id] > 1:
			label += " (duplicate ID)"
		elif not node.description.is_empty():
			label += " · " + node.description
		_add_row(root, id, label, not id.is_empty() and counts[id] == 1)
	for id:StringName in _starts + _completion:
		if not added.has(id):
			added[id] = true
			_add_row(root, id, "%s (missing objective)" % (String(id) if id else "(empty ID)"), false)


func _add_row(root:TreeItem, id:StringName, label:String, assignable:bool) -> void:
	var row := _objectives.create_item(root)
	row.set_text(0, label)
	row.set_tooltip_text(0, label)
	row.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
	row.set_metadata(0, id)
	row.set_metadata(1, assignable)
	_set_rule_cell(row, 1, _starts.has(id), assignable)
	_set_rule_cell(row, 2, _completion.has(id), assignable)


func _set_rule_cell(row:TreeItem, column:int, checked:bool, assignable:bool) -> void:
	row.set_cell_mode(column, TreeItem.CELL_MODE_CHECK)
	row.set_checked(column, checked)
	row.set_editable(column, assignable or checked)


func _change_rule() -> void:
	var row := _objectives.get_edited()
	var column := _objectives.get_edited_column()
	var id:StringName = row.get_metadata(0)
	var ids := _starts if column == 1 else _completion
	if row.is_checked(column):
		if not ids.has(id):
			ids.append(id)
	else:
		while ids.has(id):
			ids.erase(id)
		row.set_editable(column, row.get_metadata(1))
	_refresh_summary()


func _reset_rule(column:int) -> void:
	if column == 1:
		_starts.clear()
	else:
		_completion.clear()
	var row := _objectives.get_root().get_first_child()
	while row:
		_set_rule_cell(row, column, false, row.get_metadata(1))
		row = row.get_next()
	_refresh_summary()


func _refresh_summary() -> void:
	var start_text := "Starts automatically at objectives with no prerequisites." if _starts.is_empty() \
		else "Starts at the checked objectives."
	var completion_text := "Completion requires every objective." if _completion.is_empty() \
		else "Completion requires finishing every checked objective."
	_summary.text = "%s\n%s" % [start_text, completion_text]
	get_ok_button().disabled = _starts == _quest.start_node_ids and _completion == _quest.completion_node_ids


func _apply() -> void:
	if not get_ok_button().disabled:
		rules_applied.emit(_quest, _starts.duplicate(), _completion.duplicate())
