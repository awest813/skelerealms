class_name EquipmentComponent
extends SKEntityComponent


var equipment_slot:Dictionary[StringName, Variant] = {}

signal equipped(item:StringName, slot:StringName)
signal unequipped(item:StringName, slot:StringName)


func _init() -> void:
	name = "EquipmentComponent"


func _ready() -> void:
	super._ready()


func equip(item:StringName, slot:StringName, silent:bool = false) -> bool:
	# Get component
	var e = SKEntityManager.instance.get_entity(item) if SKEntityManager.instance else null
	if not e:
		return false
	# Get item component
	var ic = e.get_component("ItemComponent")
	if not ic:
		return false
	# Get equippable data component
	var ec = (ic as ItemComponent).get_component("EquippableDataComponent")
	if not ec:
		return false
	# Check slot validity
	if not (ec as EquippableDataComponent).valid_slots.has(slot):
		return false
	# Ownership: an actor that carries an inventory may only equip items it
	# holds. Actors without an InventoryComponent (e.g. creatures with default
	# gear) are exempt.
	if parent_entity:
		var owner_ic := parent_entity.get_component("InventoryComponent") as InventoryComponent
		if owner_ic and not owner_ic.has_item(item):
			push_warning("EquipmentComponent: '%s' cannot equip '%s' — item not in its inventory." % [parent_entity.name, item])
			return false
	if is_item_equipped(item, slot):
		return true
	# Both the replaced item and the moved item's previous slot must notify
	# consumers, otherwise stat bonuses and puppet visuals retain old gear.
	clear_slot(slot, silent)
	unequip_item(item, silent)

	equipment_slot[slot] = item
	dirty = true
	if not silent:
		equipped.emit(item, slot)
	return true


## Unequip anything in a slot.
func clear_slot(slot:StringName, silent:bool = false) -> void:
	if equipment_slot.has(slot):
		var to_unequip = equipment_slot[slot]
		equipment_slot[slot] = null
		dirty = true
		if not silent:
			unequipped.emit(to_unequip, slot)


## Unequip a specific item, no matter what slot it's in.
func unequip_item(item:StringName, silent:bool = false) -> void:
	for s in equipment_slot:
		if equipment_slot[s] == item:
			equipment_slot[s] = null
			dirty = true
			if not silent:
				unequipped.emit(item, s)
			return


## Whether [param item] is equipped in any slot.
func is_equipped(item:StringName) -> bool:
	return get_slot_of(item) != &""


## The slot holding [param item], or &"".
func get_slot_of(item:StringName) -> StringName:
	for s in equipment_slot:
		if equipment_slot[s] != null and StringName(str(equipment_slot[s])) == item:
			return s
	return &""


## The item in [param slot], or &"".
func get_item_in_slot(slot:StringName) -> StringName:
	var v:Variant = equipment_slot.get(slot, null)
	return StringName(str(v)) if v != null else &""


## Every equipped item, by slot.
func get_equipped_items() -> Dictionary[StringName, StringName]:
	var out:Dictionary[StringName, StringName] = {}
	for s in equipment_slot:
		if equipment_slot[s] != null and str(equipment_slot[s]) != "":
			out[s] = StringName(str(equipment_slot[s]))
	return out


func is_item_equipped(item:StringName, slot:StringName) -> bool:
	if not equipment_slot.has(slot):
		return false
	return equipment_slot[slot] == item


func is_slot_occupied(slot:StringName) -> Option:
	if equipment_slot.has(slot):
		return Option.wrap(equipment_slot[slot])
	else:
		return Option.none()


func save() -> Dictionary:
	dirty = false
	# Convert StringName keys/values to strings for JSON serialization
	var slots := {}
	for s in equipment_slot:
		slots[str(s)] = str(equipment_slot[s]) if equipment_slot[s] else ""
	return {
		"equipment_slot": slots,
	}


func load_data(data:Dictionary) -> void:
	var slot_data = data.get("equipment_slot", null)
	if slot_data is Dictionary:
		equipment_slot = {}
		for s in slot_data:
			var val = slot_data[s]
			if val is String and not val.is_empty():
				equipment_slot[StringName(s)] = StringName(val)
			else:
				equipment_slot[StringName(s)] = null
	dirty = false
