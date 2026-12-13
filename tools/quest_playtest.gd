@tool
extends AcceptDialog
## Runs the quest graph and journal in a private QuestGraphEngine instance.

signal node_requested(id:StringName)

var _definition:QuestDefinition
var _engine:QuestGraphEngine
var _params:Dictionary = {}
var _alias_refs:Dictionary = {}
var _alias_cursor := 0
var _selected:StringName
var _trace:PackedStringArray = []
var _tabs:TabContainer
var _objectives:Tree
var _journal:RichTextLabel
var _events:RichTextLabel
var _status:Label
var _stage:OptionButton
var _stage_button:Button
var _locate:Button
var _trigger:LineEdit
var _target:LineEdit
var _amount:SpinBox
var _fire:Button
var _inputs:Tree


func _ready() -> void:
	ok_button_text = "Close"
	var body := VBoxContainer.new()
	add_child(body)
	var toolbar := HBoxContainer.new()
	body.add_child(toolbar)
	_add_button(toolbar, "Restart", _restart)
	_locate = _add_button(toolbar, "Show Objective in Graph", _locate_objective)
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toolbar.add_child(_status)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_tabs)
	_build_run_tab()
	_build_inputs_tab()


func _build_run_tab() -> void:
	var run := VBoxContainer.new()
	run.name = "Quest Run"
	_tabs.add_child(run)
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	run.add_child(split)
	_objectives = _tree(["Objective", "State", "Progress"])
	_objectives.set_column_expand(1, false)
	_objectives.set_column_expand(2, false)
	_objectives.set_column_custom_minimum_width(1, 68)
	_objectives.set_column_custom_minimum_width(2, 68)
	_objectives.custom_minimum_size = Vector2(360, 220)
	_objectives.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_objectives.item_selected.connect(_select_objective)
	split.add_child(_objectives)
	var history := VBoxContainer.new()
	history.custom_minimum_size.x = 285
	split.add_child(history)
	_add_label(history, "Journal")
	_journal = _readout(history)
	_add_label(history, "Event Log")
	_events = _readout(history)
	_events.scroll_following = true

	var event_bar := HBoxContainer.new()
	run.add_child(event_bar)
	_trigger = LineEdit.new()
	_trigger.placeholder_text = "Trigger type"
	_trigger.custom_minimum_size.x = 130
	_trigger.text_changed.connect(func(_value:String): _refresh_actions())
	event_bar.add_child(_trigger)
	_target = LineEdit.new()
	_target.placeholder_text = "Target ID"
	_target.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	event_bar.add_child(_target)
	_amount = SpinBox.new()
	_amount.min_value = 1
	_amount.max_value = 999999
	_amount.tooltip_text = "Event amount"
	event_bar.add_child(_amount)
	_fire = _add_button(event_bar, "Fire Event", _fire_event)

	var stage_bar := HBoxContainer.new()
	run.add_child(stage_bar)
	_stage = OptionButton.new()
	_stage.item_selected.connect(func(_index:int): _refresh_actions())
	stage_bar.add_child(_stage)
	_stage_button = _add_button(stage_bar, "Run Stage", _run_stage)
	_stage_button.tooltip_text = "Simulate a script advancing the quest to this stage."


func _build_inputs_tab() -> void:
	var panel := VBoxContainer.new()
	panel.name = "Test Inputs"
	_tabs.add_child(panel)
	_add_label(panel, "Edit inputs, then click Restart to apply them to a fresh quest run.")
	_inputs = _tree(["Type", "ID", "Test Value"])
	_inputs.custom_minimum_size.y = 225
	_inputs.item_edited.connect(_edit_input)
	panel.add_child(_inputs)


func open_for(definition:QuestDefinition) -> void:
	_definition = definition
	title = "Playtest Quest — %s" % definition.id
	_tabs.current_tab = 0
	_params.clear()
	_alias_refs.clear()
	_build_input_rows()
	_stage.clear()
	for stage in definition.stages:
		if stage:
			var index := _stage.item_count
			_stage.add_item("Stage %d" % stage.index)
			_stage.set_item_metadata(index, stage.index)
	_restart()
	reset_size()
	popup_centered_clamped(Vector2i(900, 610), 0.9)


func _restart() -> void:
	_engine = null
	_selected = &""
	_trigger.text = ""
	_target.text = ""
	_amount.value = 1
	_trace.clear()
	var issue := _draft_issue()
	if not issue.is_empty():
		_render(issue)
		return
	_engine = QuestGraphEngine.new()
	_alias_cursor = 0
	_engine.entity_finder = _find_simulated_alias
	_engine.register_quest(_definition)
	if not _engine.activate_quest_with_params(_definition.id, _params):
		_trace.append(_engine.last_alias_error)
		_render("Quest did not start. Check Test Inputs.")
		return
	_render()


func _draft_issue() -> String:
	var known := {}
	for node in _definition.nodes:
		if not node or node.id.is_empty() or known.has(node.id):
			return "Give each objective a unique ID before playtesting."
		known[node.id] = true
	if known.is_empty():
		return "Add an objective before playtesting."
	for node in _definition.nodes:
		for id in node.prerequisites + node.next_node_ids:
			if not known.has(id):
				return "Use Validate to repair missing objective references before playtesting."
	for id in _definition.start_node_ids + _definition.completion_node_ids:
		if not known.has(id):
			return "Use Quest Rules to repair missing start or completion objectives."
	var stages := {}
	for stage in _definition.stages:
		if not stage or stage.index < 0 or stages.has(stage.index):
			return "Give each journal stage a unique, nonnegative number before playtesting."
		stages[stage.index] = true
	for alias in _definition.aliases:
		if not alias:
			return "Remove empty alias entries before playtesting."
	return ""


func _find_simulated_alias(_query:Dictionary) -> Array:
	var alias := _definition.aliases[_alias_cursor]
	_alias_cursor += 1
	var ref := StringName(_alias_refs.get(String(alias.id), ""))
	return [] if ref.is_empty() else [{ref = ref, position = Vector3.ZERO, world = &""}]


func _render(message:String = "") -> void:
	_objectives.clear()
	var root := _objectives.create_item()
	_journal.text = ""
	_events.text = "\n".join(_trace)
	var state := _engine.get_quest_state(_definition.id) if _engine else null
	if state:
		var first_active:TreeItem
		for node in _definition.nodes:
			var progress:QuestGraphEngine.QuestNodeState = state.nodes[node.id]
			var row := _objectives.create_item(root)
			row.set_text(0, String(node.id))
			row.set_tooltip_text(0, node.description)
			row.set_text(1, "Done" if progress.completed else ("Active" if progress.active and state.status == "active" else "Locked"))
			row.set_text(2, "%d / %d" % [progress.progress, node.required_count])
			row.set_metadata(0, node.id)
			if node.id == _selected:
				row.select(0)
			if not first_active and progress.active and state.status == "active":
				first_active = row
		if _selected.is_empty() and first_active:
			first_active.select(0)
			_select_objective()
		var journal := _engine.get_journal(_definition.id)
		var lines := PackedStringArray()
		for entry:Dictionary in journal.get("log", []):
			lines.append("Stage %d · %s" % [entry.stage, entry.text])
		_journal.text = "\n".join(lines)
		var objective := _engine.get_current_objective(_definition.id)
		if not objective.is_empty():
			_journal.text += "\n\n" + objective
		if message.is_empty():
			message = "Quest %s" % state.status
			if state.current_stage >= 0:
				message += " · Stage %d" % state.current_stage
	_status.text = message
	_status.tooltip_text = message
	_refresh_actions()


func _select_objective() -> void:
	var row := _objectives.get_selected()
	if row and _engine:
		_selected = row.get_metadata(0)
		var event := _engine.get_objective_event(_definition.id, _selected)
		_trigger.text = event.type
		_target.text = String(event.target_id)
	_refresh_actions()


func _refresh_actions() -> void:
	var active := _engine != null and _engine.get_quest_status(_definition.id) == "active"
	_fire.disabled = not active or _trigger.text.strip_edges().is_empty()
	_stage_button.disabled = not active or _stage.selected < 0
	_locate.disabled = _selected.is_empty()


func _fire_event() -> void:
	if _fire.disabled:
		return
	var type := _trigger.text.strip_edges()
	var target := StringName(_target.text)
	var event := QuestEvent.new(type, target, int(_amount.value))
	_trace.append("%s · %s × %d" % [type, target, event.amount])
	var results := _engine.apply_event(event)
	if results.is_empty():
		_trace.append("No active objective matched.")
	for result in results:
		for id in result.completed_node_ids:
			_trace.append("Completed %s" % id)
		for id in result.activated_node_ids:
			_trace.append("Activated %s" % id)
		for stage in result.stages_advanced:
			_trace.append("Reached stage %d" % stage)
	_render()


func _run_stage() -> void:
	if _stage_button.disabled:
		return
	var stage:int = _stage.get_selected_metadata()
	var result := _engine.set_stage(_definition.id, stage)
	_trace.append("Stage %d · %s" % [stage, result if not result.is_empty() else "Already current"])
	_render()


func _locate_objective() -> void:
	if not _selected.is_empty():
		hide()
		node_requested.emit(_selected)


func _build_input_rows() -> void:
	_inputs.clear()
	var root := _inputs.create_item()
	for key:Variant in _definition.parameters:
		var id := str(key)
		_add_input(root, "Parameter", id, str(_definition.parameters[key]))
	for alias in _definition.aliases:
		if alias:
			var id := String(alias.id)
			var ref := "preview_" + id
			_alias_refs[id] = ref
			_add_input(root, "Alias Target", id, ref)


func _add_input(root:TreeItem, kind:String, id:String, value:String) -> void:
	var row := _inputs.create_item(root)
	row.set_text(0, kind)
	row.set_text(1, id)
	row.set_text(2, value)
	row.set_editable(2, true)


func _edit_input() -> void:
	var row := _inputs.get_edited()
	var values := _params if row.get_text(0) == "Parameter" else _alias_refs
	values[row.get_text(1)] = row.get_text(2)


func _tree(titles:PackedStringArray) -> Tree:
	var tree := Tree.new()
	tree.columns = titles.size()
	tree.column_titles_visible = true
	tree.hide_root = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for index in range(titles.size()):
		tree.set_column_title(index, titles[index])
	return tree


func _readout(parent:Container) -> RichTextLabel:
	var result := RichTextLabel.new()
	result.selection_enabled = true
	result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(result)
	return result


func _add_button(parent:Container, caption:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _add_label(parent:Container, caption:String) -> void:
	var label := Label.new()
	label.text = caption
	parent.add_child(label)
