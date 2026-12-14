@tool
extends ConfirmationDialog
## Selects a target token from the current quest's template.

signal target_chosen(quest:QuestDefinition, node:QuestNodeDefinition, value:StringName)
signal template_requested(quest:QuestDefinition)

var _quest:QuestDefinition
var _node:QuestNodeDefinition
var _choices:Array[Dictionary] = []
var _search:LineEdit
var _table:Tree
var _details:Label


func _ready() -> void:
	ok_button_text = "Use Target"
	dialog_hide_on_ok = false
	add_button("Edit Template…", true, &"template")
	custom_action.connect(_open_template)
	confirmed.connect(_choose)
	var body := VBoxContainer.new()
	body.custom_minimum_size = Vector2(380, 230)
	add_child(body)
	_search = LineEdit.new()
	_search.placeholder_text = "Search aliases or parameters…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_text:String): _show_choices())
	_search.text_submitted.connect(func(_text:String): _choose())
	body.add_child(_search)
	_table = Tree.new()
	_table.columns = 2
	_table.column_titles_visible = true
	_table.set_column_title(0, "Target")
	_table.set_column_title(1, "Resolves From")
	_table.hide_root = true
	_table.select_mode = Tree.SELECT_ROW
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table.item_selected.connect(_show_details)
	_table.item_activated.connect(_choose)
	body.add_child(_table)
	_details = Label.new()
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.custom_minimum_size.y = 46
	body.add_child(_details)
	visibility_changed.connect(func():
		if not visible:
			_quest = null
			_node = null
			_choices.clear())


func open_for(quest:QuestDefinition, node:QuestNodeDefinition) -> void:
	_quest = quest
	_node = node
	title = "Choose Target · " + String(node.id)
	_choices = _collect_choices(quest)
	_search.clear()
	_show_choices()
	popup_centered_clamped(Vector2i(540, 350), 0.85)
	_search.grab_focus()


static func _collect_choices(quest:QuestDefinition) -> Array[Dictionary]:
	var choices:Array[Dictionary] = [{value = &"", name = "Empty Target", source = "Event without a target ID",
		detail = "This objective matches events with the same trigger and an empty target ID.", available = true}]
	var by_name := {}
	for alias in quest.aliases:
		if not alias or not _is_template_name(String(alias.id)):
			continue
		var name := String(alias.id)
		if by_name.has(name):
			by_name[name].available = false
			by_name[name].detail = "Multiple aliases use this name. Give each alias a unique name in Edit Template."
			continue
		var option := {value = StringName("{%s}" % name), name = name, source = "Quest alias",
			detail = _describe_alias(alias), available = true}
		by_name[name] = option
		choices.append(option)
	var defaults := {}
	for key in quest.parameters:
		if (key is String or key is StringName) and _is_template_name(String(key)):
			defaults[String(key)] = quest.parameters[key]
	var names := PackedStringArray(defaults.keys())
	names.sort()
	for name in names:
		var value := str(defaults[name])
		var detail := "Default target is %s. The quest can supply a different value when it starts." % ("empty" if value.is_empty() else value)
		if by_name.has(name):
			var option:Dictionary = by_name[name]
			option.source = "Parameter with matching alias"
			if option.available:
				option.detail = detail + " This parameter takes precedence over the alias."
		else:
			choices.append({value = StringName("{%s}" % name), name = name, source = "Template parameter",
				detail = detail, available = true})
	return choices


static func _is_template_name(value:String) -> bool:
	return not value.strip_edges().is_empty() and not value.contains("{") and not value.contains("}")


static func _describe_alias(alias:QuestAlias) -> String:
	var rules := PackedStringArray(["Optional" if alias.optional else "Required", "NPCs only" if alias.must_be_npc else "Any entity"])
	if not alias.required_coven.is_empty():
		rules.append("Faction %s" % alias.required_coven)
	if not alias.required_form.is_empty():
		rules.append("Form %s" % alias.required_form)
	if not alias.nearest_to.is_empty():
		rules.append("Closest to %s" % alias.nearest_to)
	return " · ".join(rules)


func _show_choices() -> void:
	if not _node:
		return
	var search := _search.text.strip_edges().to_lower()
	var query := Array(search.split(" ", false))
	_table.clear()
	var root := _table.create_item()
	var current:TreeItem
	var exact:TreeItem
	for choice in _choices:
		var searchable := ("%s %s %s %s" % [choice.name, choice.value, choice.source, choice.detail]).to_lower()
		if not query.all(func(term:String): return searchable.contains(term)):
			continue
		var item := _table.create_item(root)
		item.set_text(0, choice.name if choice.value == &"" else String(choice.value))
		item.set_text(1, choice.source)
		item.set_metadata(0, choice)
		if choice.value == _node.target_id:
			current = item
		if not search.is_empty() and (choice.name.to_lower() == search or String(choice.value).to_lower() == search):
			exact = item
	if exact:
		exact.select(0)
	elif current:
		current.select(0)
	elif root.get_first_child() and root.get_child_count() == 1:
		root.get_first_child().select(0)
	_show_details()


func _show_details() -> void:
	var item := _table.get_selected()
	get_ok_button().disabled = true
	if item:
		var choice:Dictionary = item.get_metadata(0)
		_details.text = choice.detail
		get_ok_button().disabled = not choice.available
	elif _table.get_root().get_child_count() == 0:
		_details.text = "No matching targets."
	else:
		_details.text = "Choose a target or enter a literal ID directly on the objective."


func _choose() -> void:
	var item := _table.get_selected()
	if not _quest or not item or get_ok_button().disabled:
		return
	var choice:Dictionary = item.get_metadata(0)
	target_chosen.emit(_quest, _node, choice.value)
	hide()


func _open_template(action:StringName) -> void:
	if action != &"template" or not _quest:
		return
	var quest := _quest
	hide()
	template_requested.emit(quest)
