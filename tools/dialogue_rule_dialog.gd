@tool
extends ConfirmationDialog
## Stages a choice's conditions and both effect lists as a single edit.

signal rules_applied(owner:DialogueDefinition, node:DialogueNode, choice:DialogueChoice,
	conditions:Array[DialogueChoiceCondition], effects:Array[DialogueChoiceEffect], failures:Array[DialogueChoiceEffect])

const CONDITIONS := {
	"flag": ["Flag Matches", {"flag": "Flag Name", "flag_equals": "Expected Value"}],
	"faction_min": ["Minimum Reputation", {"faction_id": "Faction ID", "min_value": "Minimum Reputation"}],
	"quest_status": ["Quest Status", {"quest_id": "Quest ID", "quest_status": "Expected Status"}],
	"has_item": ["Has Item", {"item_id": "Item ID", "min_quantity": "Minimum Quantity"}],
	"skill_min": ["Minimum Skill", {"skill_id": "Skill ID", "min_value": "Minimum Level"}],
	"companion_recruited": ["Companion Recruited", {"companion_id": "Companion ID"}],
	"companion_affinity_min": ["Minimum Companion Affinity", {"companion_id": "Companion ID", "min_value": "Minimum Affinity"}],
}
const EFFECTS := {
	"set_flag": ["Set Flag", {"flag": "Flag Name", "flag_value": "Value"}],
	"faction_delta": ["Change Reputation", {"faction_id": "Faction ID", "amount": "Change"}],
	"emit_event": ["Emit Event", {"event_id": "Event ID"}],
	"activate_quest": ["Start Quest", {"quest_id": "Quest ID"}],
	"consume_item": ["Consume Item", {"item_id": "Item ID", "quantity": "Quantity"}],
	"give_item": ["Give Item", {"item_id": "Item ID", "quantity": "Quantity"}],
	"recruit_companion": ["Recruit Companion", {"companion_id": "Companion ID"}],
	"dismiss_companion": ["Dismiss Companion", {"companion_id": "Companion ID"}],
}

var _owner:DialogueDefinition
var _node:DialogueNode
var _choice:DialogueChoice
var _groups:Array[Array] = []
var _positions:Array[int] = [-1, -1, -1]
var _group := 0
var _index := -1
var _tabs:TabBar
var _items:ItemList
var _add:Button
var _remove:Button
var _up:Button
var _down:Button
var _type:OptionButton
var _fields:VBoxContainer
var _controls:Dictionary[String, Control] = {}
var _status:Label


func _ready() -> void:
	ok_button_text = "Apply Rules"
	var body := VBoxContainer.new()
	add_child(body)
	_tabs = TabBar.new()
	_tabs.add_tab("Conditions")
	_tabs.add_tab("Success Effects")
	_tabs.add_tab("Failure Effects")
	_tabs.tab_changed.connect(_show_group)
	body.add_child(_tabs)
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(split)

	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 280
	split.add_child(sidebar)
	_items = ItemList.new()
	_items.custom_minimum_size.y = 175
	_items.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_items.item_selected.connect(_select_row)
	sidebar.add_child(_items)
	var actions := HBoxContainer.new()
	sidebar.add_child(actions)
	_add = _button(actions, "Add Condition", _add_rule)
	_remove = _button(actions, "Remove", _remove_rule)
	var order := HBoxContainer.new()
	sidebar.add_child(order)
	_up = _button(order, "Move Up", _move_rule.bind(-1))
	_down = _button(order, "Move Down", _move_rule.bind(1))

	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.custom_minimum_size.x = 280
	split.add_child(detail)
	_label(detail, "Rule Type")
	_type = OptionButton.new()
	_type.fit_to_longest_item = false
	_type.item_selected.connect(_change_type)
	detail.add_child(_type)
	_fields = VBoxContainer.new()
	detail.add_child(_fields)

	_status = _label(body, "")
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	confirmed.connect(_apply)


func open_for(owner:DialogueDefinition, node:DialogueNode, choice:DialogueChoice) -> void:
	_owner = owner
	_node = node
	_choice = choice
	title = "Conditions and Effects — %s" % (String(choice.id) if choice.id else "Choice")
	_groups = [_draft_list(choice.conditions), _draft_list(choice.effects), _draft_list(choice.fail_effects)]
	_positions = [0, 0, 0]
	_tabs.current_tab = 0
	_show_group(0)
	reset_size()
	popup_centered_clamped(Vector2i(800, 460), 0.9)


func _draft_list(resources:Array) -> Array:
	var entries := []
	for resource:Resource in resources:
		entries.append({source = resource, values = {}, invalid = {}})
	return entries


func _show_group(index:int) -> void:
	_group = index
	_add.text = "Add Condition" if index == 0 else "Add Effect"
	_rebuild_list(_positions[index])


func _rebuild_list(selected:int) -> void:
	_items.clear()
	for entry:Dictionary in _groups[_group]:
		_items.add_item(_caption(entry))
	if selected >= 0 and selected < _items.item_count:
		_items.select(selected)
		_items.ensure_current_is_visible()
	else:
		selected = -1
	_select_row(selected)


func _select_row(index:int) -> void:
	_index = index
	_positions[_group] = index
	_remove.disabled = index < 0
	_up.disabled = index <= 0
	_down.disabled = index < 0 or index >= _items.item_count - 1
	_type.clear()
	_type.disabled = index < 0
	if index >= 0:
		var rule_type:String = _value(_entry(), "type")
		var selected := -1
		var schema := _schema(_group)
		for key in schema:
			_type.add_item(schema[key][0])
			var row := _type.item_count - 1
			_type.set_item_metadata(row, key)
			if key == rule_type:
				selected = row
		if selected < 0:
			selected = _type.item_count
			_type.add_item(rule_type if not rule_type.is_empty() else "Empty Rule")
			_type.set_item_metadata(selected, rule_type)
			_type.set_item_disabled(selected, true)
		_type.select(selected)
	_build_fields()
	_refresh_status()


func _entry() -> Dictionary:
	return _groups[_group][_index]


func _schema(group:int) -> Dictionary:
	return CONDITIONS if group == 0 else EFFECTS


func _value(entry:Dictionary, field:String) -> Variant:
	if entry.values.has(field):
		return entry.values[field]
	if entry.source:
		return entry.source.get(field)
	return "" if field == "type" else null


func _caption(entry:Dictionary) -> String:
	var key:String = _value(entry, "type")
	var schema := _schema(_group)
	if not schema.has(key):
		return key if not key.is_empty() else "(Empty rule)"
	var spec:Array = schema[key]
	var fields:Dictionary = spec[1]
	var subject := str(_value(entry, fields.keys()[0]))
	return "%s · %s" % [spec[0], subject] if not subject.is_empty() else spec[0]


func _change_type(index:int) -> void:
	var entry := _entry()
	if not entry.source:
		entry.source = DialogueChoiceCondition.new() if _group == 0 else DialogueChoiceEffect.new()
	entry.invalid.clear()
	_set_value("type", _type.get_item_metadata(index))
	_build_fields()


func _build_fields() -> void:
	for child in _fields.get_children():
		_fields.remove_child(child)
		child.queue_free()
	_controls.clear()
	if _index < 0:
		return
	var entry := _entry()
	var key:String = _value(entry, "type")
	var schema := _schema(_group)
	if not schema.has(key):
		_label(_fields, "Choose a built-in type to edit this rule here.")
		return
	var fields:Dictionary = schema[key][1]
	for field in fields:
		_label(_fields, fields[field])
		var value:Variant = _value(entry, field)
		var control := _make_field(field, value, entry.invalid.get(field, str(value)))
		_controls[field] = control
		_fields.add_child(control)


func _make_field(field:String, value:Variant, text:String) -> Control:
	if value is bool:
		var toggle := CheckBox.new()
		toggle.text = "True"
		toggle.button_pressed = value
		toggle.toggled.connect(func(on:bool): _set_value(field, on))
		return toggle
	if field == "quest_status":
		var picker := OptionButton.new()
		var statuses := ["inactive", "active", "completed", "failed"]
		if value not in statuses:
			statuses.append(value)
		for status in statuses:
			picker.add_item(status.capitalize())
			picker.set_item_metadata(picker.item_count - 1, status)
		picker.select(statuses.find(value))
		picker.item_selected.connect(func(index:int): _set_value(field, picker.get_item_metadata(index)))
		return picker
	var input := LineEdit.new()
	input.text = text
	input.text_changed.connect(_edit_text.bind(field, typeof(value)))
	return input


func _edit_text(text:String, field:String, value_type:Variant.Type) -> void:
	var value := text.strip_edges()
	if value_type == TYPE_INT:
		var digits := value.trim_prefix("-").trim_prefix("+").lstrip("0")
		var canonical := ("-" if value.begins_with("-") else "") + digits
		if not value.is_valid_int() or (not digits.is_empty() and canonical != str(value.to_int())):
			_entry().invalid[field] = text
			_refresh_status()
			return
		_set_value(field, value.to_int())
	elif value_type == TYPE_STRING_NAME:
		_set_value(field, StringName(value))
	else:
		_set_value(field, value)


func _set_value(field:String, value:Variant) -> void:
	var entry := _entry()
	entry.invalid.erase(field)
	if entry.source and is_same(entry.source.get(field), value):
		entry.values.erase(field)
	else:
		entry.values[field] = value
	_items.set_item_text(_index, _caption(entry))
	_refresh_status()


func _add_rule() -> void:
	var resource:Resource = DialogueChoiceCondition.new() if _group == 0 else DialogueChoiceEffect.new()
	_groups[_group].append({source = resource, values = {}, invalid = {}, added = true})
	_rebuild_list(_groups[_group].size() - 1)
	_type.grab_focus()


func _remove_rule() -> void:
	if _index >= 0:
		_groups[_group].remove_at(_index)
		_rebuild_list(mini(_index, _groups[_group].size() - 1))


func _move_rule(offset:int) -> void:
	var destination := _index + offset
	var rules := _groups[_group]
	if _index >= 0 and destination >= 0 and destination < rules.size():
		var entry:Dictionary = rules.pop_at(_index)
		rules.insert(destination, entry)
		_rebuild_list(destination)


func _refresh_status() -> void:
	var issue := _issue()
	_status.text = issue
	if issue.is_empty():
		match _group:
			0:
				_status.text = "Every condition must pass for the choice to be available."
			1:
				_status.text = "Effects run in list order when this choice succeeds."
			2:
				_status.text = "Set a persuasion skill to run these effects." if _choice.attempt_skill.is_empty() \
					else "Effects run in list order when the persuasion check fails."
	_status.tooltip_text = _status.text
	get_ok_button().disabled = not issue.is_empty() or not _changed()


func _issue() -> String:
	for group in range(_groups.size()):
		for entry:Dictionary in _groups[group]:
			var key:String = _value(entry, "type")
			var schema := _schema(group)
			if key.is_empty():
				return "%s · Choose a rule type or remove the empty rule." % _tabs.get_tab_title(group)
			if not schema.has(key) or (entry.values.is_empty() and entry.invalid.is_empty() and not entry.get("added", false)):
				continue
			var fields:Dictionary = schema[key][1]
			for field in fields:
				var value:Variant = _value(entry, field)
				if entry.invalid.has(field):
					return "%s · Enter a whole number for %s." % [_tabs.get_tab_title(group), fields[field]]
				if (value is String or value is StringName) and str(value).is_empty():
					return "%s · Enter %s for %s." % [_tabs.get_tab_title(group), fields[field], schema[key][0]]
	return ""


func _changed() -> bool:
	var originals := [_choice.conditions, _choice.effects, _choice.fail_effects]
	for group in range(_groups.size()):
		var draft := _groups[group]
		var original:Array = originals[group]
		if draft.size() != original.size():
			return true
		for index in range(draft.size()):
			if draft[index].source != original[index] or not draft[index].values.is_empty():
				return true
	return false


func _finalize(group:int) -> Array:
	var resources := []
	for entry:Dictionary in _groups[group]:
		var source:Resource = entry.source
		if not entry.values.is_empty():
			source = source.duplicate()
			for field in entry.values:
				source.set(field, entry.values[field])
		resources.append(source)
	return resources


func _apply() -> void:
	if get_ok_button().disabled:
		return
	var conditions:Array[DialogueChoiceCondition] = []
	var effects:Array[DialogueChoiceEffect] = []
	var failures:Array[DialogueChoiceEffect] = []
	conditions.assign(_finalize(0))
	effects.assign(_finalize(1))
	failures.assign(_finalize(2))
	rules_applied.emit(_owner, _node, _choice, conditions, effects, failures)


func _label(parent:Container, caption:String) -> Label:
	var label := Label.new()
	label.text = caption
	parent.add_child(label)
	return label


func _button(parent:Container, caption:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button
