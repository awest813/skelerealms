@tool
extends ConfirmationDialog
## Edits alias fill order and template defaults without mutating the open quest.

signal template_applied(quest:QuestDefinition, aliases:Array[QuestAlias], parameters:Dictionary, renames:Dictionary)

var _quest:QuestDefinition
var _aliases:Array[QuestAlias] = []
var _originals:Dictionary[QuestAlias, QuestAlias] = {}
var _anchors:Dictionary[QuestAlias, Variant] = {}
var _parameters:Array[Dictionary] = []
var _alias_index := -1
var _loading := false
var _alias_list:ItemList
var _alias_fields:VBoxContainer
var _alias_id:LineEdit
var _optional:CheckBox
var _npc:CheckBox
var _faction:LineEdit
var _form:LineEdit
var _exclude:TextEdit
var _nearest:OptionButton
var _remove_alias:Button
var _earlier:Button
var _later:Button
var _parameter_list:Tree
var _remove_parameter:Button
var _tabs:TabContainer
var _status:Label


func _ready() -> void:
	title = "Quest Aliases and Parameters"
	ok_button_text = "Apply Template"
	var body := VBoxContainer.new()
	add_child(body)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(_tabs)
	_build_alias_tab()
	_build_parameter_tab()
	_status = Label.new()
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(_status)
	confirmed.connect(_apply)


func _build_alias_tab() -> void:
	var panel := HBoxContainer.new()
	panel.name = "Aliases"
	_tabs.add_child(panel)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 230
	panel.add_child(sidebar)
	_label(sidebar, "Alias Fill Order")
	_alias_list = ItemList.new()
	_alias_list.custom_minimum_size.y = 210
	_alias_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_alias_list.item_selected.connect(_show_alias)
	sidebar.add_child(_alias_list)
	var actions := HBoxContainer.new()
	sidebar.add_child(actions)
	_button(actions, "Add Alias", _add_alias)
	_remove_alias = _button(actions, "Remove", _delete_alias)
	var order := HBoxContainer.new()
	sidebar.add_child(order)
	_earlier = _button(order, "Move Up", _move_alias.bind(-1))
	_later = _button(order, "Move Down", _move_alias.bind(1))

	_alias_fields = VBoxContainer.new()
	_alias_fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(_alias_fields)
	_alias_id = _field("Alias ID", "Use {AliasID} in the quest to refer to the filled entity.")
	_alias_id.text_changed.connect(_edit_alias_id)
	_optional = CheckBox.new()
	_optional.text = "Optional if no candidate matches"
	_optional.toggled.connect(func(value:bool): _set_alias(&"optional", value))
	_alias_fields.add_child(_optional)
	_npc = CheckBox.new()
	_npc.text = "NPCs only"
	_npc.toggled.connect(func(value:bool): _set_alias(&"must_be_npc", value))
	_alias_fields.add_child(_npc)
	_faction = _field("Required Faction ID", "Blank accepts any faction.")
	_faction.text_changed.connect(func(value:String): _set_alias(&"required_coven", StringName(value.strip_edges())))
	_form = _field("Required Form ID", "Blank accepts any entity form.")
	_form.text_changed.connect(func(value:String): _set_alias(&"required_form", StringName(value.strip_edges())))
	_label(_alias_fields, "Choose Closest To")
	_nearest = OptionButton.new()
	_nearest.fit_to_longest_item = false
	_nearest.item_selected.connect(_select_anchor)
	_alias_fields.add_child(_nearest)
	_label(_alias_fields, "Excluded Reference IDs")
	_exclude = TextEdit.new()
	_exclude.placeholder_text = "Enter one reference ID per line"
	_exclude.custom_minimum_size = Vector2(310, 88)
	_exclude.text_changed.connect(_edit_exclusions)
	_alias_fields.add_child(_exclude)


func _build_parameter_tab() -> void:
	var panel := VBoxContainer.new()
	panel.name = "Parameters"
	_tabs.add_child(panel)
	_label(panel, "Use {Name} in quest text or targets. These defaults can be overridden when starting the quest.")
	_parameter_list = Tree.new()
	_parameter_list.columns = 2
	_parameter_list.hide_root = true
	_parameter_list.column_titles_visible = true
	_parameter_list.set_column_title(0, "Name")
	_parameter_list.set_column_title(1, "Default Value")
	_parameter_list.set_column_expand_ratio(1, 2)
	_parameter_list.custom_minimum_size.y = 240
	_parameter_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_parameter_list.item_edited.connect(_edit_parameter)
	_parameter_list.item_selected.connect(func(): _remove_parameter.disabled = false)
	panel.add_child(_parameter_list)
	var actions := HBoxContainer.new()
	panel.add_child(actions)
	_button(actions, "Add Parameter", _add_parameter)
	_remove_parameter = _button(actions, "Remove", _delete_parameter)


func open_for(quest:QuestDefinition) -> void:
	_quest = quest
	_aliases.clear()
	_originals.clear()
	_anchors.clear()
	var ids := {}
	for alias in quest.aliases:
		var draft := alias.duplicate() as QuestAlias if alias else QuestAlias.new()
		if not alias:
			draft.id = &""
		_aliases.append(draft)
		_originals[draft] = alias
		ids.get_or_add(draft.id, draft)
	for alias in _aliases:
		_anchors[alias] = alias.nearest_to
		if not alias.nearest_to.is_empty() and alias.nearest_to != &"player" and ids.has(alias.nearest_to):
			_anchors[alias] = ids[alias.nearest_to]
	_parameters.clear()
	for key in quest.parameters:
		_parameters.append({name = str(key), original = key, value = quest.parameters[key]})
	_tabs.current_tab = 0
	_refresh_parameter_list()
	_refresh_alias_list(0)
	reset_size()
	popup_centered_clamped(Vector2i(860, 560), 0.9)


func _refresh_alias_list(index:int) -> void:
	_alias_list.clear()
	for alias in _aliases:
		_alias_list.add_item(String(alias.id) if not alias.id.is_empty() else "(Unnamed alias)")
	if index >= 0 and index < _aliases.size():
		_alias_list.select(index)
		_alias_list.ensure_current_is_visible()
	else:
		index = -1
	_show_alias(index)


func _show_alias(index:int) -> void:
	_alias_index = index
	_alias_fields.visible = index >= 0
	_remove_alias.disabled = index < 0
	_earlier.disabled = index <= 0
	_later.disabled = index < 0 or index >= _aliases.size() - 1
	if index >= 0:
		var alias := _aliases[index]
		_loading = true
		_alias_id.text = String(alias.id)
		_optional.set_pressed_no_signal(alias.optional)
		_npc.set_pressed_no_signal(alias.must_be_npc)
		_faction.text = String(alias.required_coven)
		_form.text = String(alias.required_form)
		_exclude.text = "\n".join(PackedStringArray(alias.exclude_ids))
		_refresh_anchors(alias)
		_loading = false
	_refresh_status()


func _refresh_anchors(alias:QuestAlias) -> void:
	_nearest.clear()
	_add_anchor("First Matching Entity", &"")
	_add_anchor("Player", &"player")
	for index in range(_alias_index):
		var earlier := _aliases[index]
		_add_anchor(String(earlier.id) if earlier.id else "(Unnamed alias)", earlier)
	var anchor:Variant = _anchors[alias]
	for index in range(_nearest.item_count):
		if is_same(_nearest.get_item_metadata(index), anchor):
			_nearest.select(index)
			return
	var label := String(anchor.id) if anchor is QuestAlias else String(anchor)
	_add_anchor("%s (unavailable)" % label, anchor)
	_nearest.select(_nearest.item_count - 1)


func _add_anchor(caption:String, anchor:Variant) -> void:
	var index := _nearest.item_count
	_nearest.add_item(caption)
	_nearest.set_item_metadata(index, anchor)


func _select_anchor(index:int) -> void:
	_anchors[_aliases[_alias_index]] = _nearest.get_item_metadata(index)
	_refresh_status()


func _add_alias() -> void:
	var alias := QuestAlias.new()
	var suffix := 1
	var used := {}
	for existing in _aliases:
		used[existing.id] = true
	alias.id = &"Alias"
	while used.has(alias.id):
		suffix += 1
		alias.id = StringName("Alias%d" % suffix)
	_aliases.append(alias)
	_anchors[alias] = &""
	_refresh_alias_list(_aliases.size() - 1)
	_alias_id.grab_focus()
	_alias_id.select_all()


func _delete_alias() -> void:
	if _alias_index < 0:
		return
	var alias := _aliases[_alias_index]
	for other in _anchors:
		if is_same(_anchors[other], alias):
			_anchors[other] = alias.id
	_anchors.erase(alias)
	_originals.erase(alias)
	_aliases.remove_at(_alias_index)
	_refresh_alias_list(mini(_alias_index, _aliases.size() - 1))


func _move_alias(offset:int) -> void:
	var index := _alias_index + offset
	if _alias_index < 0 or index < 0 or index >= _aliases.size():
		return
	var alias := _aliases.pop_at(_alias_index) as QuestAlias
	_aliases.insert(index, alias)
	_refresh_alias_list(index)


func _edit_alias_id(value:String) -> void:
	var id := value.strip_edges()
	_alias_list.set_item_text(_alias_index, id if not id.is_empty() else "(Unnamed alias)")
	_set_alias(&"id", StringName(id))


func _set_alias(field:StringName, value:Variant) -> void:
	if not _loading and _alias_index >= 0:
		_aliases[_alias_index].set(field, value)
		_refresh_status()


func _edit_exclusions() -> void:
	var ids:Array[StringName] = []
	for line in _exclude.text.split("\n"):
		var id := StringName(line.strip_edges())
		if not id.is_empty() and not ids.has(id):
			ids.append(id)
	_set_alias(&"exclude_ids", ids)


func _refresh_parameter_list() -> void:
	_parameter_list.clear()
	var root := _parameter_list.create_item()
	for index in range(_parameters.size()):
		var parameter := _parameters[index]
		var row := _parameter_list.create_item(root)
		row.set_text(0, parameter.name)
		row.set_text(1, str(parameter.value))
		row.set_editable(0, true)
		row.set_editable(1, true)
		row.set_metadata(0, index)
	_remove_parameter.disabled = true


func _edit_parameter() -> void:
	var row := _parameter_list.get_edited()
	var parameter:Dictionary = _parameters[row.get_metadata(0)]
	if _parameter_list.get_edited_column() == 0:
		parameter.name = row.get_text(0).strip_edges()
		row.set_text(0, parameter.name)
	else:
		parameter.value = row.get_text(1)
	_refresh_status()


func _add_parameter() -> void:
	var used := {}
	for parameter in _parameters:
		used[parameter.name] = true
	var id := "Parameter"
	var suffix := 1
	while used.has(id):
		suffix += 1
		id = "Parameter%d" % suffix
	_parameters.append({name = id, original = null, value = ""})
	_refresh_parameter_list()
	var row := _parameter_list.get_root().get_child(_parameters.size() - 1)
	row.select(0)
	_remove_parameter.disabled = false
	_parameter_list.scroll_to_item(row)
	_parameter_list.edit_selected()
	_refresh_status()


func _delete_parameter() -> void:
	var row := _parameter_list.get_selected()
	if row:
		_parameters.remove_at(row.get_metadata(0))
		_refresh_parameter_list()
		_refresh_status()


func _refresh_status() -> void:
	var error := _issue()
	_status.text = error if not error.is_empty() else "Aliases fill from top to bottom. Parameter defaults apply when the quest starts."
	_status.tooltip_text = _status.text
	get_ok_button().disabled = not error.is_empty() or (not _aliases_changed() and _final_parameters() == _quest.parameters)


func _issue() -> String:
	var aliases := {}
	for index in range(_aliases.size()):
		var alias := _aliases[index]
		if not _valid_name(String(alias.id)):
			return "Enter an alias name without braces."
		if aliases.has(alias.id):
			return "Alias %s appears more than once." % alias.id
		var anchor:Variant = _anchors[alias]
		var anchor_index := _aliases.find(anchor) if anchor is QuestAlias else -1
		var valid_anchor:bool = (anchor_index >= 0 and anchor_index < index) if anchor is QuestAlias \
			else (anchor == &"" or anchor == &"player")
		if not valid_anchor:
			return "Choose an earlier alias or the player as the anchor for %s." % alias.id
		aliases[alias.id] = true
	var parameters := {}
	for parameter in _parameters:
		if not _valid_name(parameter.name):
			return "Enter a parameter name without braces."
		if parameters.has(parameter.name):
			return "Parameter %s appears more than once." % parameter.name
		parameters[parameter.name] = true
	return ""


func _valid_name(value:String) -> bool:
	return not value.strip_edges().is_empty() and not value.contains("{") and not value.contains("}")


func _aliases_changed() -> bool:
	if _aliases.size() != _quest.aliases.size():
		return true
	for index in range(_aliases.size()):
		var alias := _aliases[index]
		var original:QuestAlias = _originals.get(alias)
		if original != _quest.aliases[index] or not _alias_matches(alias, original, _anchor_id(alias)):
			return true
	return false


func _anchor_id(alias:QuestAlias) -> StringName:
	var anchor:Variant = _anchors[alias]
	return anchor.id if anchor is QuestAlias else anchor


func _alias_matches(alias:QuestAlias, original:QuestAlias, nearest:StringName) -> bool:
	return original != null and original.id == alias.id and original.nearest_to == nearest \
		and original.optional == alias.optional and original.must_be_npc == alias.must_be_npc \
		and original.required_form == alias.required_form and original.required_coven == alias.required_coven \
		and original.exclude_ids == alias.exclude_ids


func _final_aliases() -> Array[QuestAlias]:
	var records:Array[QuestAlias] = []
	for alias in _aliases:
		var nearest := _anchor_id(alias)
		var original:QuestAlias = _originals.get(alias)
		if _alias_matches(alias, original, nearest):
			records.append(original)
		else:
			var draft := alias.duplicate() as QuestAlias
			draft.nearest_to = nearest
			records.append(draft)
	return records


func _final_parameters() -> Dictionary:
	var values := {}
	for parameter in _parameters:
		var key:Variant = parameter.name
		if parameter.original != null and str(parameter.original) == parameter.name:
			key = parameter.original
		values[key] = parameter.value
	return values


func _renamed_placeholders() -> Dictionary:
	var counts := {}
	for alias in _quest.aliases:
		if alias:
			var key := String(alias.id)
			counts[key] = counts.get(key, 0) + 1
	for key in _quest.parameters:
		var name := str(key)
		counts[name] = counts.get(name, 0) + 1
	var renames := {}
	for alias in _aliases:
		var original:QuestAlias = _originals.get(alias)
		if original and original.id != alias.id and counts.get(String(original.id), 0) == 1:
			renames[String(original.id)] = String(alias.id)
	for parameter in _parameters:
		var key := str(parameter.original)
		if parameter.original != null and key != parameter.name and counts.get(key, 0) == 1:
			renames[key] = parameter.name
	return renames


func _apply() -> void:
	if not get_ok_button().disabled:
		template_applied.emit(_quest, _final_aliases(), _final_parameters(), _renamed_placeholders())


func _field(caption:String, hint:String) -> LineEdit:
	_label(_alias_fields, caption)
	var field := LineEdit.new()
	field.tooltip_text = hint
	_alias_fields.add_child(field)
	return field


func _label(parent:Container, caption:String) -> void:
	var label := Label.new()
	label.text = caption
	parent.add_child(label)


func _button(parent:Container, caption:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button
