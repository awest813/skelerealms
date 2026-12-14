@tool
extends EditorInspectorPlugin
## Author loot nodes through their existing scene structure.

const LootPreview := preload("res://addons/skelerealms/tools/loot_preview_dialog.gd")

var _entry_types := [
	["Item", SKLTItem],
	["Chance Item", SKLTItemChance],
	["Currency", SKLTCurrency],
	["Weighted Pool", SKLTWeightedPool],
	["Unique Entity", SKLTItemEntity],
	["Quantity List", SKLTXOfItem],
	["Conditional List", SKLTOnCondition],
	["Leveled List", SKLTLeveledPool],
]

var _undo:EditorUndoRedoManager


func _init(undo:EditorUndoRedoManager) -> void:
	_undo = undo


func _can_handle(object:Object) -> bool:
	return (object is SKLootTable or object is SKLTWeightedPool or object is SKLTXOfItem
		or object is SKLTOnCondition or object is LootDropComponent or object is InventoryComponent)


func _parse_begin(object:Object) -> void:
	var target := object as Node
	var controls := VBoxContainer.new()
	controls.name = "SkelerealmsLootAuthoring"
	var editable := _editable_root(target) != null
	if target is SKLootTable:
		_build_table(controls, target, editable)
	elif target is SKLTLeveledPool:
		_build_leveled(controls, target, editable)
	elif target is SKLTWeightedPool:
		_build_pool(controls, target, editable)
	elif target is LootDropComponent:
		_build_drop_table(controls, target, editable)
	elif target is InventoryComponent:
		_build_first_child_table(controls, target, editable, "Starting loot table", "Add Starting Loot Table")
	else:
		_build_first_child_table(controls, target, editable, "Nested table", "Add Nested Loot Table")
	if not editable:
		_label(controls, "Open the source scene to add loot entries.")
	add_custom_control(controls)


func _build_table(controls:VBoxContainer, table:SKLootTable, editable:bool) -> void:
	var add := MenuButton.new()
	add.text = "Add Loot Entry"
	add.flat = false
	add.disabled = not editable
	var menu := add.get_popup()
	for index in _entry_types.size():
		menu.add_item(_entry_types[index][0], index)
	menu.id_pressed.connect(func(id:int): _add_entry(table, _entry_types[id][1], _entry_types[id][0]))
	controls.add_child(add)
	var preview := LootPreview.new()
	preview.name = "LootRollPreview"
	controls.add_child(preview)
	var show_preview := Button.new()
	show_preview.text = "Preview Loot"
	show_preview.pressed.connect(preview.open_table.bind(table))
	controls.add_child(show_preview)
	var count := 0
	for child in table.get_children():
		if child is SKLootTableItem:
			count += 1
			_entry_button(controls, child, _entry_details(child))
	if count == 0:
		_label(controls, "This loot table has no entries.")


func _build_pool(controls:VBoxContainer, pool:SKLTWeightedPool, editable:bool) -> void:
	_add_button(controls, "Add Weighted Item", pool, SKLTWeightedItem, "Weighted Item", editable)
	var total := 0.0
	var has_nonfinite_weight := false
	for child in pool.get_children():
		if child is SKLTWeightedItem:
			if not is_finite(child.weight):
				has_nonfinite_weight = true
			elif child.weight > 0.0:
				total += child.weight
	var show_odds := not has_nonfinite_weight and is_finite(total) and total > 0.0
	if has_nonfinite_weight:
		_label(controls, "Fix invalid weights to show the odds.")
	elif total <= 0.0:
		_label(controls, "No items have a positive weight.")
	elif not is_finite(total):
		_label(controls, "Combined weights overflow. Lower the weights.")
	else:
		_label(controls, "Odds for the first pick")
	for child in pool.get_children():
		var details := "Ignored by pool"
		if child is SKLTWeightedItem:
			if not is_finite(child.weight) or child.weight < 0.0:
				details = "Invalid weight"
			elif show_odds:
				details = _percent(child.weight / total)
			else:
				details = "Weight %s" % _number(child.weight)
			details += " · " + _scene_label(child.data)
		_entry_button(controls, child, details)


func _build_leveled(controls:VBoxContainer, pool:SKLTLeveledPool, editable:bool) -> void:
	_add_button(controls, "Add Leveled Item", pool, SKLTLeveledItem, "Leveled Item", editable)
	var level_label := Label.new()
	level_label.text = "Test Level"
	var row := HBoxContainer.new()
	row.add_child(level_label)
	var level := SpinBox.new()
	level.name = &"LeveledTestLevel"
	level.min_value = 1
	level.max_value = 1000
	level.allow_greater = true
	level.value = maxi(1, pool.authored_level)
	level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(level)
	controls.add_child(row)
	var summary := Label.new()
	controls.add_child(summary)
	var buttons:Dictionary[Node, Button] = {}
	for child in pool.get_children():
		buttons[child] = _entry_button(controls, child, "")
	level.value_changed.connect(_update_leveled_odds.bind(pool, summary, buttons))
	_update_leveled_odds(level.value, pool, summary, buttons)


func _update_leveled_odds(level:float, pool:SKLTLeveledPool, summary:Label, buttons:Dictionary[Node, Button]) -> void:
	if not is_instance_valid(pool):
		return
	var entries := SKLTLeveledPool.eligible_entries_at_level(pool.get_children(), int(level), pool.highest_tier_only)
	var total := 0.0
	for entry in entries:
		total += entry.weight
	summary.text = "Odds for the first pick"
	if entries.is_empty():
		summary.text = "No eligible items at this level."
	elif not is_finite(total):
		summary.text = "Combined weights overflow. Lower the weights."
	for child in buttons:
		if not is_instance_valid(child):
			continue
		var item := child as SKLTLeveledItem
		var detail := "Ignored by leveled list"
		if item:
			var odds := "Outside this pick"
			if entries.has(item) and is_finite(total):
				odds = _percent(item.weight / total)
			detail = "Level %d+ · %s · %s" % [item.minimum_level, odds, _scene_label(item.data)]
		var button := buttons[child]
		button.text = "%s · %s" % [child.name, detail]
		button.tooltip_text = button.text


func _build_first_child_table(controls:VBoxContainer, wrapper:Node, editable:bool, details:String, action:String) -> void:
	var first := wrapper.get_child(0) if wrapper.get_child_count() > 0 else null
	if first is SKLootTable:
		_entry_button(controls, first, details)
	elif first:
		_label(controls, "The first child must be a Loot Table.")
	else:
		_add_button(controls, action, wrapper, SKLootTable, "Loot Table", editable)


func _build_drop_table(controls:VBoxContainer, drop:LootDropComponent, editable:bool) -> void:
	var table := _drop_table(drop)
	if table:
		_entry_button(controls, table, "Death loot table")
	else:
		_add_button(controls, "Add Loot Table", drop, SKLootTable, "Loot Table", editable)


static func _drop_table(drop:LootDropComponent) -> SKLootTable:
	if not drop.loot_table_path.is_empty():
		var table := drop.get_node_or_null(drop.loot_table_path) as SKLootTable
		if table:
			return table
	for child in drop.get_children():
		if child is SKLootTable:
			return child
	return null


func _add_button(controls:VBoxContainer, title:String, parent:Node, entry_type:Script, entry_name:String, editable:bool) -> void:
	var button := Button.new()
	button.text = title
	button.disabled = not editable
	button.pressed.connect(_add_entry.bind(parent, entry_type, entry_name))
	controls.add_child(button)


func _entry_button(controls:VBoxContainer, node:Node, details:String) -> Button:
	var button := Button.new()
	button.text = "%s · %s" % [node.name, details]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = button.text
	button.pressed.connect(_inspect_node.bind(node), CONNECT_DEFERRED)
	controls.add_child(button)
	return button


func _label(controls:VBoxContainer, message:String) -> void:
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(label)


static func _entry_details(entry:SKLootTableItem) -> String:
	if entry is SKLTItemChance:
		return "%s chance · %s" % [_percent(entry.chance), _scene_label(entry.item)]
	if entry is SKLTItem or entry is SKLTWeightedItem:
		return _scene_label(entry.data)
	if entry is SKLTItemEntry or entry is SKLTItemEntity:
		return _scene_label(entry.item)
	if entry is SKLTCurrency:
		return "Missing currency" if entry.currency.is_empty() else "%s · %d–%d" % [
			entry.currency, entry.amount_min, maxi(entry.amount_min, entry.amount_max)]
	if entry is SKLTLeveledPool:
		return "Leveled list"
	if entry is SKLTWeightedPool:
		return "Weighted pool"
	if entry is SKLTXOfItem or entry is SKLTOnCondition:
		return "Nested table" if entry.get_child_count() > 0 and entry.get_child(0) is SKLootTable else "Missing nested table"
	return "Custom loot entry"


static func _scene_label(scene:PackedScene) -> String:
	if scene == null:
		return "Missing item"
	return scene.resource_path.get_file() if not scene.resource_path.is_empty() else "Embedded item"


static func _number(value:float) -> String:
	return String.num(value, 2).trim_suffix(".0")


static func _percent(fraction:float) -> String:
	var percent := fraction * 100.0
	return "<0.01%" if percent > 0.0 and percent < 0.01 else "%s%%" % _number(percent)


static func _editable_root(target:Node) -> Node:
	var root := EditorInterface.get_edited_scene_root()
	if not root or not is_instance_valid(target):
		return null
	return root if target == root or (target.owner == root and target.scene_file_path.is_empty()) else null


func _add_entry(parent:Node, entry_type:Script, entry_name:String) -> void:
	var root := _editable_root(parent)
	if not root:
		return
	if entry_type == SKLootTable:
		if parent is LootDropComponent:
			if _drop_table(parent):
				return
		elif parent.get_child_count() > 0:
			return
	var entry := entry_type.new() as Node
	entry.name = entry_name.replace(" ", "")
	var nested:SKLootTable
	if entry is SKLTXOfItem or entry is SKLTOnCondition:
		nested = SKLootTable.new()
		nested.name = &"LootTable"
		entry.add_child(nested)
	_undo.create_action("Add " + entry_name, UndoRedo.MERGE_DISABLE, root)
	_undo.add_do_method(parent, &"add_child", entry, true)
	_undo.add_do_property(entry, &"owner", root)
	if nested:
		_undo.add_do_property(nested, &"owner", root)
	_undo.add_do_reference(entry)
	_undo.add_undo_method(parent, &"remove_child", entry)
	_undo.commit_action()
	_inspect_node.call_deferred(entry)


func _inspect_node(node:Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(node)
	EditorInterface.edit_node(node)
