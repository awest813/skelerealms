@tool
extends ConfirmationDialog
## Authors the quest journal as a draft and applies the whole draft together.

signal stages_applied(quest:QuestDefinition, stages:Array[QuestStage])

var _quest:QuestDefinition
var _draft:Array[QuestStage] = []
var _originals:Dictionary[QuestStage, QuestStage] = {}
var _numbers:Dictionary[QuestStage, String] = {}
var _current := -1
var _loading := false
var _stages:ItemList
var _fields:VBoxContainer
var _number:LineEdit
var _objective:LineEdit
var _journal:TextEdit
var _outcome:OptionButton
var _triggers:Tree
var _status:Label
var _remove:Button
var _earlier:Button
var _later:Button


func _ready() -> void:
	title = "Quest Journal Stages"
	ok_button_text = "Apply Stages"
	var body := VBoxContainer.new()
	add_child(body)
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(split)

	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 238
	split.add_child(sidebar)
	_add_label(sidebar, "Stages")
	_stages = ItemList.new()
	_stages.custom_minimum_size.y = 160
	_stages.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stages.item_selected.connect(_show_stage)
	sidebar.add_child(_stages)
	var actions := HBoxContainer.new()
	sidebar.add_child(actions)
	_add_button(actions, "Add Stage", _add_stage)
	_remove = _add_button(actions, "Remove", _remove_stage)
	var order := HBoxContainer.new()
	sidebar.add_child(order)
	_earlier = _add_button(order, "Move Up", _move_stage.bind(-1))
	_later = _add_button(order, "Move Down", _move_stage.bind(1))
	_earlier.tooltip_text = "When multiple stage triggers are met together, stages are evaluated in list order."
	_later.tooltip_text = _earlier.tooltip_text

	_fields = VBoxContainer.new()
	_fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(_fields)
	var header := HBoxContainer.new()
	_fields.add_child(header)
	_add_label(header, "Stage Number")
	_number = LineEdit.new()
	_number.custom_minimum_size.x = 82
	_number.text_changed.connect(_number_changed)
	header.add_child(_number)
	_add_label(header, "Outcome")
	_outcome = OptionButton.new()
	_outcome.add_item("Continue Quest")
	_outcome.add_item("Complete Quest")
	_outcome.add_item("Fail Quest")
	_outcome.add_item("Choose an Outcome")
	_outcome.set_item_disabled(3, true)
	_outcome.item_selected.connect(_outcome_changed)
	header.add_child(_outcome)
	_add_label(_fields, "Current Objective")
	_objective = LineEdit.new()
	_objective.text_changed.connect(_objective_changed)
	_fields.add_child(_objective)
	_add_label(_fields, "Journal Entry")
	_journal = TextEdit.new()
	_journal.custom_minimum_size = Vector2(310, 90)
	_journal.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_journal.text_changed.connect(_journal_changed)
	_fields.add_child(_journal)
	_add_label(_fields, "Advance When All Checked Objectives Finish")
	_triggers = Tree.new()
	_triggers.hide_root = true
	_triggers.custom_minimum_size = Vector2(310, 120)
	_triggers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_triggers.item_edited.connect(_trigger_changed)
	_fields.add_child(_triggers)
	_status = _add_label(body, "")
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	confirmed.connect(_apply)


func open_for(quest:QuestDefinition) -> void:
	_quest = quest
	_draft.clear()
	_originals.clear()
	_numbers.clear()
	for stage in quest.stages:
		var copy := stage.duplicate() as QuestStage
		copy.trigger_nodes = stage.trigger_nodes.duplicate()
		_draft.append(copy)
		_originals[copy] = stage
		_numbers[copy] = str(copy.index)
	_rebuild_list(0)
	reset_size()
	popup_centered_clamped(Vector2i(810, 565), 0.9)


func _rebuild_list(index:int) -> void:
	_stages.clear()
	for stage in _draft:
		_stages.add_item(_stage_label(stage))
	if index >= 0 and index < _draft.size():
		_stages.select(index)
		_stages.ensure_current_is_visible()
		_show_stage(index)
	else:
		_show_stage(-1)


func _stage_label(stage:QuestStage) -> String:
	var number:String = _numbers[stage].strip_edges()
	var objective := stage.objective if not stage.objective.is_empty() else "Stage"
	return "%s · %s" % [number if not number.is_empty() else "?", objective]


func _show_stage(index:int) -> void:
	_current = index
	_fields.visible = index >= 0
	_remove.disabled = index < 0
	_earlier.disabled = index <= 0
	_later.disabled = index < 0 or index >= _draft.size() - 1
	if index >= 0:
		var stage := _draft[index]
		_loading = true
		_number.text = _numbers[stage]
		_objective.text = stage.objective
		_journal.text = stage.log_entry
		var outcome := int(stage.completes_quest) + 2 * int(stage.fails_quest)
		_outcome.select(outcome)
		_build_triggers(stage)
		_loading = false
	_refresh_status()


func _add_stage() -> void:
	var stage := QuestStage.new()
	var used := {}
	for other in _draft:
		used[other.index] = true
	while used.has(stage.index):
		stage.index += 10
	_numbers[stage] = str(stage.index)
	_draft.append(stage)
	_rebuild_list(_draft.size() - 1)
	_number.grab_focus()
	_number.select_all()


func _remove_stage() -> void:
	if _current < 0:
		return
	var stage := _draft[_current]
	_numbers.erase(stage)
	_originals.erase(stage)
	_draft.remove_at(_current)
	_rebuild_list(mini(_current, _draft.size() - 1))


func _move_stage(offset:int) -> void:
	var destination := _current + offset
	if _current < 0 or destination < 0 or destination >= _draft.size():
		return
	var stage := _draft.pop_at(_current) as QuestStage
	_draft.insert(destination, stage)
	_rebuild_list(destination)


func _number_changed(value:String) -> void:
	var stage := _draft[_current]
	_numbers[stage] = value
	var number := _parse_number(value)
	if number >= 0:
		stage.index = number
	_stages.set_item_text(_current, _stage_label(stage))
	_refresh_status()


func _parse_number(value:String) -> int:
	var text := value.strip_edges()
	if not text.is_valid_int() or text.begins_with("-"):
		return -1
	var digits := text.trim_prefix("+").lstrip("0")
	var number := text.to_int()
	return number if digits.is_empty() or str(number) == digits else -1


func _objective_changed(value:String) -> void:
	var stage := _draft[_current]
	stage.objective = value
	_stages.set_item_text(_current, _stage_label(stage))
	_refresh_status()


func _journal_changed() -> void:
	if not _loading and _current >= 0:
		_draft[_current].log_entry = _journal.text
		_refresh_status()


func _outcome_changed(value:int) -> void:
	_draft[_current].completes_quest = value == 1
	_draft[_current].fails_quest = value == 2
	_refresh_status()


func _build_triggers(stage:QuestStage) -> void:
	_triggers.clear()
	var root := _triggers.create_item()
	var counts:Dictionary[StringName, int] = {}
	for node in _quest.nodes:
		counts[node.id] = counts.get(node.id, 0) + 1
	for id in counts:
		var valid := not id.is_empty() and counts[id] == 1
		var label := String(id) if not id.is_empty() else "(unnamed objective)"
		if counts[id] > 1:
			label += " (duplicate ID)"
		_trigger_row(root, id, label, valid, stage.trigger_nodes.has(id))
	for id in stage.trigger_nodes:
		if not counts.has(id):
			counts[id] = 0
			_trigger_row(root, id, "%s (missing objective)" % String(id), false, true)


func _trigger_row(root:TreeItem, id:StringName, label:String, valid:bool, checked:bool) -> void:
	var row := _triggers.create_item(root)
	row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
	row.set_text(0, label)
	row.set_metadata(0, {id = id, valid = valid})
	row.set_checked(0, checked)
	row.set_editable(0, checked or valid)


func _trigger_changed() -> void:
	var row := _triggers.get_edited()
	var target:Dictionary = row.get_metadata(0)
	var id:StringName = target.id
	var ids := _draft[_current].trigger_nodes
	if row.is_checked(0):
		if not ids.has(id):
			ids.append(id)
	else:
		while ids.has(id):
			ids.erase(id)
		row.set_editable(0, target.valid)
	_refresh_status()


func _refresh_status() -> void:
	var hint := "Add a stage to author the quest journal."
	if _current >= 0:
		var stage := _draft[_current]
		if not stage.trigger_nodes.is_empty():
			hint = "This stage advances once every checked objective finishes."
		else:
			hint = "With no triggers, this stage opens only through a script or as the starting stage."
		var opening := true
		for other in _draft:
			if other.index < stage.index:
				opening = false
				break
		if opening:
			hint = "The lowest-numbered stage opens when the quest starts."
	var issue := _draft_issue()
	_status.text = issue if not issue.is_empty() else hint
	get_ok_button().disabled = not issue.is_empty() or _applied_stages() == _quest.stages


func _draft_issue() -> String:
	var numbers := {}
	for stage in _draft:
		if _parse_number(_numbers[stage]) < 0:
			return "Enter a nonnegative whole number for each stage."
		if numbers.has(stage.index):
			return "Stage number %d is used more than once." % stage.index
		numbers[stage.index] = true
		if stage.completes_quest and stage.fails_quest:
			return "Choose a single outcome for stage %d." % stage.index
	return ""


func _applied_stages() -> Array[QuestStage]:
	var stages:Array[QuestStage] = []
	for stage in _draft:
		var original:QuestStage = _originals.get(stage)
		if original and original.index == stage.index and original.objective == stage.objective \
				and original.log_entry == stage.log_entry and original.trigger_nodes == stage.trigger_nodes \
				and original.completes_quest == stage.completes_quest and original.fails_quest == stage.fails_quest:
			stages.append(original)
		else:
			stages.append(stage)
	return stages


func _apply() -> void:
	if not get_ok_button().disabled:
		stages_applied.emit(_quest, _applied_stages())


func _add_label(parent:Container, caption:String) -> Label:
	var label := Label.new()
	label.text = caption
	parent.add_child(label)
	return label


func _add_button(parent:Container, caption:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button
