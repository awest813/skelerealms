@tool
extends AcceptDialog
## Runs the current dialogue with a private context and a fresh session on restart.

signal node_requested(id:StringName)

const PreviewContext := preload("res://addons/skelerealms/tools/dialogue_preview_context.gd")

var _definition:DialogueDefinition
var _context := PreviewContext.new()
var _session:DialogueSession
var _starting_values:Dictionary = {}
var _trace:PackedStringArray = []
var _effects_read := 0
var _visible_node:StringName
var _tabs:TabContainer
var _outcome:OptionButton
var _speaker:Label
var _line:RichTextLabel
var _choices:VBoxContainer
var _log:RichTextLabel
var _status:Label
var _locate:Button
var _state:Tree
var _state_message:Label


func _ready() -> void:
	ok_button_text = "Close"
	var body := VBoxContainer.new()
	add_child(body)
	var bar := HBoxContainer.new()
	body.add_child(bar)
	var restart := Button.new()
	restart.text = "Restart"
	restart.pressed.connect(_restart)
	bar.add_child(restart)
	_locate = Button.new()
	_locate.text = "Show Node in Graph"
	_locate.pressed.connect(_locate_node)
	bar.add_child(_locate)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	_outcome = OptionButton.new()
	_outcome.add_item("Persuasion Rolls Normally")
	_outcome.add_item("Force Persuasion Success")
	_outcome.add_item("Force Persuasion Failure")
	_outcome.item_selected.connect(func(index:int): _context.persuasion_mode = index)
	bar.add_child(_outcome)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_tabs)
	_build_conversation()
	_build_test_state()
	_status = Label.new()
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(_status)


func _build_conversation() -> void:
	var split := HBoxContainer.new()
	split.name = "Conversation"
	_tabs.add_child(split)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(main)
	_speaker = Label.new()
	_speaker.add_theme_font_size_override(&"font_size", 18)
	_speaker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	main.add_child(_speaker)
	_line = RichTextLabel.new()
	_line.custom_minimum_size = Vector2(315, 125)
	_line.selection_enabled = true
	main.add_child(_line)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)
	_choices = VBoxContainer.new()
	_choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_choices)
	var history := VBoxContainer.new()
	history.custom_minimum_size.x = 265
	split.add_child(history)
	var heading := Label.new()
	heading.text = "Playtest Log"
	history.add_child(heading)
	_log = RichTextLabel.new()
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.selection_enabled = true
	_log.scroll_following = true
	history.add_child(_log)


func _build_test_state() -> void:
	var panel := VBoxContainer.new()
	panel.name = "Test State"
	_tabs.add_child(panel)
	_state_message = Label.new()
	_state_message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.add_child(_state_message)
	_state = Tree.new()
	_state.columns = 3
	_state.column_titles_visible = true
	_state.set_column_title(0, "Type")
	_state.set_column_title(1, "ID")
	_state.set_column_title(2, "Test Value")
	_state.set_column_expand_ratio(1, 2)
	_state.hide_root = true
	_state.custom_minimum_size.y = 225
	_state.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_state.item_edited.connect(_edit_state)
	panel.add_child(_state)


func open_for(definition:DialogueDefinition) -> void:
	_definition = definition
	title = "Playtest Dialogue — %s" % definition.id
	_outcome.select(0)
	_tabs.current_tab = 0
	_starting_values.clear()
	_build_state_rows()
	_restart()
	reset_size()
	popup_centered_clamped(Vector2i(850, 590), 0.9)


func _restart() -> void:
	_context = PreviewContext.new()
	_context.values = _starting_values.duplicate(true)
	_context.persuasion_mode = _outcome.selected
	_effects_read = 0
	_trace.clear()
	_session = null
	_visible_node = &""
	var nodes := {}
	for node in _definition.nodes:
		if not node or node.id.is_empty() or nodes.has(node.id):
			_render(null, "Give each node a unique ID before playtesting.")
			return
		nodes[node.id] = node
	if not nodes.has(_definition.start_node_id):
		_render(null, "Set a conversation start node before playtesting.")
		return
	_session = DialogueSession.new(_definition, _context, nodes)
	var view := _session.get_current_node()
	_trace.append(String(view.id))
	_render(view)


func _render(view:DialogueEngine.DialogueNodeView, message:String = "") -> void:
	_log.text = "\n".join(_trace)
	_status.text = message
	_status.tooltip_text = message
	_speaker.text = ""
	_line.text = ""
	_locate.disabled = _visible_node.is_empty()
	for child in _choices.get_children():
		_choices.remove_child(child)
		child.queue_free()
	if not view:
		return
	_visible_node = view.id
	_locate.disabled = false
	_speaker.text = view.speaker if not view.speaker.is_empty() else String(view.id)
	_speaker.tooltip_text = String(view.id)
	_line.text = view.text
	if view.terminal or view.choices.is_empty():
		_status.text = "Conversation ends here." if view.terminal else "This line has no choices."
		return
	var choice_ids := {}
	for choice in view.choices:
		var button := Button.new()
		var caption := choice.text if not choice.text.is_empty() else String(choice.id)
		button.text = caption if choice.attempt_skill.is_empty() else "%s [%s]" % [caption, choice.attempt_skill]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.disabled = not choice.is_available or choice_ids.has(choice.id)
		button.tooltip_text = button.text
		if choice_ids.has(choice.id):
			button.tooltip_text += "\nDuplicate choice ID."
		elif not choice.is_available:
			button.tooltip_text += "\n" + choice.blocked_by
			button.text += " · " + choice.blocked_by
		button.pressed.connect(_choose.bind(choice.id, caption))
		_choices.add_child(button)
		choice_ids[choice.id] = true


func _choose(id:StringName, caption:String) -> void:
	if not _session or _session.is_complete:
		return
	var result := _session.choose(id)
	_trace.append("› " + caption)
	if result.attempted:
		_trace.append("Persuasion succeeded." if result.attempt_succeeded else "Persuasion failed.")
	for index in range(_effects_read, _context.effects.size()):
		_trace.append(_context.effects[index])
	_effects_read = _context.effects.size()
	if result.current_node:
		_trace.append(String(result.current_node.id))
	_render(result.current_node, result.message)


func _locate_node() -> void:
	if not _visible_node.is_empty():
		hide()
		node_requested.emit(_visible_node)


func _build_state_rows() -> void:
	var references := {}
	for node in _definition.nodes:
		if not node:
			continue
		for choice in node.choices:
			if not choice:
				continue
			if not choice.attempt_skill.is_empty():
				_add_reference(references, "Skill", choice.attempt_skill)
				_add_reference(references, "Disposition", node.speaker)
			for condition in choice.conditions:
				if condition:
					_add_condition_reference(references, condition)
	_state.clear()
	var root := _state.create_item()
	for kind:String in references:
		for id:String in references[kind]:
			var row := _state.create_item(root)
			row.set_text(0, kind)
			row.set_text(1, id)
			row.set_text_overrun_behavior(1, TextServer.OVERRUN_TRIM_ELLIPSIS)
			row.set_tooltip_text(1, id)
			row.set_editable(2, true)
			match kind:
				"Flag", "Recruited":
					row.set_cell_mode(2, TreeItem.CELL_MODE_CHECK)
				"Quest":
					row.set_text(2, "inactive")
					row.set_tooltip_text(2, "inactive, active, completed, or failed")
				_:
					row.set_text(2, "0")
	_state_message.text = ("Edit starting values for this preview. Restart clears effects." if not references.is_empty()
		else "This dialogue has no conditions or persuasion inputs.")


func _add_reference(references:Dictionary, kind:String, key:Variant) -> void:
	var id := String(key)
	if not id.is_empty():
		var category:Dictionary = references.get_or_add(kind, {})
		category[id] = true


func _add_condition_reference(references:Dictionary, condition:DialogueChoiceCondition) -> void:
	match condition.type:
		"flag":
			_add_reference(references, "Flag", condition.flag)
		"faction_min":
			_add_reference(references, "Reputation", condition.faction_id)
		"quest_status":
			_add_reference(references, "Quest", condition.quest_id)
		"has_item":
			_add_reference(references, "Inventory", condition.item_id)
		"skill_min":
			_add_reference(references, "Skill", condition.skill_id)
		"companion_recruited":
			_add_reference(references, "Recruited", condition.companion_id)
		"companion_affinity_min":
			_add_reference(references, "Affinity", condition.companion_id)


func _edit_state() -> void:
	var row := _state.get_edited()
	var kind := row.get_text(0)
	var id := row.get_text(1)
	var text := row.get_text(2).strip_edges()
	var value:Variant
	match kind:
		"Flag", "Recruited":
			value = row.is_checked(2)
		"Quest":
			if text not in ["inactive", "active", "completed", "failed"]:
				row.set_text(2, _starting_values.get(kind, {}).get(id, "inactive"))
				_state_message.text = "Enter inactive, active, completed, or failed."
				return
			value = text
		_:
			if not text.is_valid_int():
				row.set_text(2, str(_starting_values.get(kind, {}).get(id, 0)))
				_state_message.text = "Enter a whole number."
				return
			value = text.to_int()
	var category:Dictionary = _starting_values.get_or_add(kind, {})
	category[id] = value
	_context.set_test_value(kind, id, value)
	_state_message.text = "Test value updated. Restart clears effects and keeps your test values."
	if _session and not _session.is_complete:
		_render(_session.get_current_node())
