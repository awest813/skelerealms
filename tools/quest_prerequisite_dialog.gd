@tool
extends ConfirmationDialog
## Edits the activation requirements for one objective.

signal requirements_applied(quest:QuestDefinition, node:QuestNodeDefinition,
	prerequisites:Array[StringName], mode:QuestNodeDefinition.JoinMode)

var _quest:QuestDefinition
var _target:QuestNodeDefinition
var _required:Array[StringName] = []
var _mode:OptionButton
var _objectives:Tree
var _hint:Label


func _ready() -> void:
	ok_button_text = "Apply Prerequisites"
	var body := VBoxContainer.new()
	add_child(body)
	_mode = OptionButton.new()
	_mode.add_item("Require all checked objectives", QuestNodeDefinition.JoinMode.ALL)
	_mode.add_item("Require any checked objective", QuestNodeDefinition.JoinMode.ANY)
	_mode.item_selected.connect(_update_status.unbind(1))
	body.add_child(_mode)
	_objectives = Tree.new()
	_objectives.hide_root = true
	_objectives.custom_minimum_size = Vector2(400, 210)
	_objectives.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_objectives.item_edited.connect(_toggle_requirement)
	body.add_child(_objectives)
	_hint = Label.new()
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(_hint)
	confirmed.connect(_apply)


func open_for(quest:QuestDefinition, target:QuestNodeDefinition) -> void:
	_quest = quest
	_target = target
	_required = target.prerequisites.duplicate()
	title = "Prerequisites — %s" % (String(target.id) if target.id else "Unnamed Objective")
	_mode.select(_mode.get_item_index(target.join_mode))
	_build_rows()
	_update_status()
	reset_size()
	popup_centered_clamped(Vector2i(620, 390), 0.85)


func _build_rows() -> void:
	var counts:Dictionary[StringName, int] = {}
	for node in _quest.nodes:
		counts[node.id] = counts.get(node.id, 0) + 1
	_objectives.clear()
	var root := _objectives.create_item()
	var listed := {}
	for node in _quest.nodes:
		var id := node.id
		if listed.has(id) or (node == _target and not _required.has(id)):
			continue
		listed[id] = true
		var label := String(id) if id else "(unnamed objective)"
		if id == _target.id:
			label += " (this objective)"
		elif counts[id] > 1:
			label += " (duplicate ID)"
		elif not node.description.is_empty():
			label += " · " + node.description
		_add_row(root, id, label, id != _target.id and not id.is_empty() and counts[id] == 1)
	for id in _required:
		if not listed.has(id):
			listed[id] = true
			_add_row(root, id, "%s (missing objective)" % (String(id) if id else "(empty ID)"), false)


func _add_row(root:TreeItem, id:StringName, label:String, assignable:bool) -> void:
	var checked := _required.has(id)
	var row := _objectives.create_item(root)
	row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
	row.set_text(0, label)
	row.set_tooltip_text(0, label)
	row.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
	row.set_metadata(0, {id = id, assignable = assignable})
	row.set_checked(0, checked)
	row.set_editable(0, assignable or checked)


func _toggle_requirement() -> void:
	var row := _objectives.get_edited()
	var requirement:Dictionary = row.get_metadata(0)
	if row.is_checked(0):
		if not _required.has(requirement.id):
			_required.append(requirement.id)
	else:
		while _required.has(requirement.id):
			_required.erase(requirement.id)
		row.set_editable(0, requirement.assignable)
	_update_status()


func _update_status() -> void:
	var hint := "No prerequisites selected."
	if _quest.start_node_ids.has(_target.id):
		hint = "This objective is an explicit quest start and activates immediately."
	elif not _required.is_empty():
		hint = "Prerequisites control when this objective becomes active."
	elif _quest.start_node_ids.is_empty():
		hint = "With no prerequisites, this objective starts automatically."
	_hint.text = hint
	_hint.tooltip_text = hint
	get_ok_button().disabled = _required == _target.prerequisites and _mode.get_selected_id() == _target.join_mode


func _apply() -> void:
	if not get_ok_button().disabled:
		requirements_applied.emit(_quest, _target, _required.duplicate(), _mode.get_selected_id())
