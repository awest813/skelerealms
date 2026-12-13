class_name SKInventoryBrowser
extends SKInventoryMenu
## Ready-to-use inventory UI. Bind actors' InventoryComponents to enable
## equipment actions and an optional second container for transfers.

var _inventory:InventoryComponent
var _destination:InventoryComponent
var _transfer_item:Callable
var _search:LineEdit
var _list:ItemList
var _balance:Label
var _slots:OptionButton
var _equip:Button
var _drop:Button
var _transfer:Button
var _status:Label


func _ready() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	panel.add_child(column)
	_search = LineEdit.new()
	_search.placeholder_text = "Search items"
	_search.text_changed.connect(func(_value:String): refresh())
	column.add_child(_search)
	_balance = Label.new()
	column.add_child(_balance)
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(320, 180)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(_index:int): _update_actions())
	column.add_child(_list)
	var actions := HBoxContainer.new()
	column.add_child(actions)
	_slots = OptionButton.new()
	actions.add_child(_slots)
	_equip = _button(actions, "Equip", _equip_selected)
	_drop = _button(actions, "Drop", _drop_selected)
	_transfer = _button(actions, "Transfer", _transfer_selected)
	_status = Label.new()
	column.add_child(_status)
	visibility_changed.connect(refresh)
	refresh()


func _button(parent:Control, caption:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func bind_inventory(inventory:InventoryComponent, destination:InventoryComponent = null, transfer_item:Callable = Callable()) -> void:
	if is_instance_valid(_inventory) and _inventory.inventory_changed.is_connected(refresh):
		_inventory.inventory_changed.disconnect(refresh)
		_inventory.ammo_changed.disconnect(_update_ammo)
		_inventory.added_money.disconnect(_update_money)
		_inventory.removed_money.disconnect(_update_money)
	_inventory = inventory
	_destination = destination
	_transfer_item = transfer_item
	if is_instance_valid(_inventory):
		_inventory.inventory_changed.connect(refresh)
		_inventory.ammo_changed.connect(_update_ammo)
		_inventory.added_money.connect(_update_money)
		_inventory.removed_money.connect(_update_money)
	refresh()


func _update_ammo(_type:StringName, _total:int) -> void:
	refresh()


func _update_money(_amount:int) -> void:
	refresh()


func refresh() -> void:
	if not is_instance_valid(_list):
		return
	var previous := _selected()
	_list.clear()
	_balance.text = ""
	if is_instance_valid(_inventory):
		var entries:Array[String] = []
		for currency in _inventory.currencies:
			entries.append("%s %d" % [currency, _inventory.currencies[currency]])
		for ammo_type in _inventory.ammo:
			entries.append("%s %d" % [ammo_type, _inventory.ammo[ammo_type]])
		if _inventory.item_capacity >= 0:
			entries.append("%d/%d items" % [_inventory.inventory.size(), _inventory.item_capacity])
		entries.sort()
		_balance.text = "   ".join(entries)
		var rows:Array[Dictionary] = []
		for ref in _inventory.inventory:
			if ref.is_empty():
				continue
			var item := ItemComponent.get_item_component(StringName(ref))
			if item:
				var caption := item.get_translated_name()
				if _search.text.is_empty() or caption.to_lower().contains(_search.text.to_lower()):
					rows.append({"label": caption, "ref": StringName(ref)})
		rows.sort_custom(func(a:Dictionary, b:Dictionary): return a.label.naturalnocasecmp_to(b.label) < 0)
		for row in rows:
			var index := _list.add_item(row.label)
			_list.set_item_metadata(index, row.ref)
			if row.ref == previous:
				_list.select(index)
	_update_actions()


func _selected() -> StringName:
	var selection := _list.get_selected_items()
	return _list.get_item_metadata(selection[0]) if not selection.is_empty() else &""


func _equipment() -> EquipmentComponent:
	if is_instance_valid(_inventory) and is_instance_valid(_inventory.parent_entity):
		return _inventory.parent_entity.get_node_or_null("EquipmentComponent") as EquipmentComponent
	return null


func _update_actions() -> void:
	_slots.clear()
	var ref := _selected()
	var item := ItemComponent.get_item_component(ref) if not ref.is_empty() else null
	var gear := _equipment()
	var equipped := gear != null and gear.equipment_slot.values().has(ref) and ref != &""
	if item and gear:
		var definition := item.get_component("EquippableDataComponent") as EquippableDataComponent
		if definition:
			for slot in definition.valid_slots:
				_slots.add_item(str(slot))
	_equip.text = "Unequip" if equipped else "Equip"
	_equip.disabled = not equipped and _slots.item_count == 0
	_drop.disabled = not item or item.quest_item or not item.in_inventory
	_transfer.disabled = not item or not is_instance_valid(_destination) or _destination == _inventory


func _equip_selected() -> void:
	var gear := _equipment()
	var ref := _selected()
	if not gear or ref.is_empty() or not _inventory.has_item(ref):
		return
	if gear.equipment_slot.values().has(ref):
		gear.unequip_item(ref)
	elif _slots.selected >= 0:
		_status.text = "" if gear.equip(ref, StringName(_slots.get_item_text(_slots.selected))) else "Cannot equip this item."
	_update_actions()


func _drop_selected() -> void:
	var ref := _selected()
	if ref.is_empty() or not is_instance_valid(_inventory) or not _inventory.has_item(ref):
		return
	var item := ItemComponent.get_item_component(ref)
	if item and not item.quest_item and item.in_inventory:
		item.drop()


func _transfer_selected() -> void:
	var ref := _selected()
	if not ref.is_empty() and is_instance_valid(_inventory) and is_instance_valid(_destination):
		var transferred:bool
		if _transfer_item.is_valid():
			transferred = _transfer_item.call(ref)
		else:
			transferred = _inventory.transfer_item_to(_destination, String(ref))
		_status.text = "" if transferred else "Transfer refused."
