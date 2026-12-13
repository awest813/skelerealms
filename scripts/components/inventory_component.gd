class_name InventoryComponent
extends SKEntityComponent


## Keeps track of an inventory and currencies.
## If you add an [SKLootTable] node underneath, the loot table will be rolled upon generating. See [method SKEntityComponent.on_generate].


## The RefIDs of the items in the inventory. Put any unique items in here.
@export var inventory: PackedStringArray
## Maximum number of item references. -1 means unlimited. Ammunition and
## currencies remain separate quantity pools.
@export var item_capacity:int = -1
## The amount of cash moneys.
var currencies:Dictionary[StringName, int] = {}
## Quantity-based ammunition stacks, keyed by ammo type / form id. This is the
## backing store for [WeaponComponent] reserve ammo, so any genre can define its
## own ammo types (calibres, energy cells, arrows, ...) as plain data.
var ammo:Dictionary[StringName, int] = {}
var _transferring_ammo:bool = false
var _transferring_item:bool = false

signal added_to_inventory(id:String)
signal removed_from_inventory(id:String)
signal inventory_changed
signal added_money(amount:int)
signal removed_money(amount:int)
signal ammo_changed(ammo_type:StringName, total:int)


func _init() -> void:
	name = "InventoryComponent"


func _ready() -> void:
	super._ready()
	added_to_inventory.connect(func(x): inventory_changed.emit())
	removed_from_inventory.connect(func(x): inventory_changed.emit())


## Add an item to the inventory. Returns false if the entity is unknown,
## is not an item, or is already in this inventory (one RefID, one slot).
func add_to_inventory(id:String) -> bool:
	if id.is_empty() or not has_item_space():
		return false
	if inventory.has(id):
		push_warning("InventoryComponent: item '%s' is already in this inventory." % id)
		return false
	var e = SKEntityManager.instance.get_entity(id) if SKEntityManager.instance else null
	if e:
		var ic = e.get_component("ItemComponent")
		if ic:
			var item := ic as ItemComponent
			if item.contained_inventory != ItemComponent.NONE and (parent_entity == null or item.contained_inventory != parent_entity.name):
				push_warning("InventoryComponent: item '%s' is already contained by '%s'." % [id, item.contained_inventory])
				return false
			inventory.append(id)
			# Keep the item's own containment pointer consistent with the array.
			if parent_entity:
				item.contained_inventory = parent_entity.name
			# A generated/authored item that is already visible must be hidden
			# when it becomes contained.
			var spawner := item.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
			if spawner and is_instance_valid(spawner.puppet):
				spawner.despawn()
			dirty = true
			added_to_inventory.emit(id)
			return true
	return false


## Remove an item from the inventory.
func remove_from_inventory(id:String) -> void:
	var index = inventory.find(id)
	if index == -1: # catch if it doesnt have the item
		return
	inventory.remove_at(index)
	if parent_entity:
		var equipment = parent_entity.get_node_or_null("EquipmentComponent")
		if equipment: equipment.unequip_item(StringName(id))
	# Clear the item's back-pointer so it can be added elsewhere (or dropped)
	# without looking like it is still contained here.
	var e = SKEntityManager.instance.entities.get(id) as SKEntity if SKEntityManager.instance else null
	if e:
		var ic = e.get_node_or_null("ItemComponent") as ItemComponent
		if ic and parent_entity and ic.contained_inventory == parent_entity.name:
			ic.contained_inventory = ItemComponent.NONE
	dirty = true
	removed_from_inventory.emit(id)


## Add an amount of snails to the inventory. Negative amounts are rejected.
func add_money(amount:int, currency:StringName) -> bool:
	if amount < 0:
		push_warning("InventoryComponent: add_money rejected negative amount %d." % amount)
		return false
	if currencies.has(currency):
		currencies[currency] += amount
	else:
		currencies[currency] = amount
	dirty = true
	added_money.emit(amount)
	return true


## Remove some snails from the inventory. Negative amounts and overdrafts
## are rejected; the balance is never silently clamped.
func remove_money(amount:int, currency:StringName) -> bool:
	if amount < 0:
		push_warning("InventoryComponent: remove_money rejected negative amount %d." % amount)
		return false
	if currencies.get(currency, 0) < amount:
		push_warning("InventoryComponent: remove_money insufficient funds (%d < %d)." % [currencies.get(currency, 0), amount])
		return false
	if not currencies.has(currency):
		currencies[currency] = 0
		return true
	currencies[currency] -= amount
	dirty = true
	removed_money.emit(amount)
	return true


## Add quantity-based ammunition. Negative/zero amounts are rejected.
## Returns the amount added.
func add_ammo(ammo_type:StringName, amount:int) -> int:
	if ammo_type == &"" or amount <= 0:
		return 0
	ammo[ammo_type] = ammo.get(ammo_type, 0) + amount
	dirty = true
	ammo_changed.emit(ammo_type, ammo[ammo_type])
	return amount


## Remove up to [param amount] rounds of [param ammo_type]. Returns how many
## were actually removed (never negative, never more than the stack).
func remove_ammo(ammo_type:StringName, amount:int) -> int:
	if ammo_type == &"" or amount <= 0:
		return 0
	var have: int = ammo.get(ammo_type, 0)
	var take := mini(have, amount)
	if take <= 0:
		return 0
	var left: int = have - take
	if left <= 0:
		ammo.erase(ammo_type)
	else:
		ammo[ammo_type] = left
	dirty = true
	ammo_changed.emit(ammo_type, left)
	return take


## Rounds of [param ammo_type] carried.
func count_ammo(ammo_type:StringName) -> int:
	return ammo.get(ammo_type, 0)


## Whether at least [param amount] rounds of [param ammo_type] are carried.
func has_ammo(ammo_type:StringName, amount:int = 1) -> bool:
	return count_ammo(ammo_type) >= amount


## Atomically move ammunition to another inventory. Rejects negative amounts
## and overdrafts before touching either stack. Returns success.
func transfer_ammo_to(target:InventoryComponent, ammo_type:StringName, amount:int) -> bool:
	if not is_instance_valid(target) or target == self or ammo_type == &"" or _transferring_ammo or target._transferring_ammo:
		return false
	if amount < 0:
		push_warning("InventoryComponent: transfer_ammo_to rejected negative amount %d." % amount)
		return false
	if amount == 0:
		return true
	if count_ammo(ammo_type) < amount:
		return false
	_transferring_ammo = true
	target._transferring_ammo = true
	var taken := remove_ammo(ammo_type, amount)
	var accepted := target.add_ammo(ammo_type, taken) if is_instance_valid(target) else 0
	if taken != amount or accepted != amount:
		if accepted > 0 and is_instance_valid(target): target.remove_ammo(ammo_type, accepted)
		add_ammo(ammo_type, taken)
	_transferring_ammo = false
	if is_instance_valid(target): target._transferring_ammo = false
	return taken == amount and accepted == amount


## Atomically move an item to another inventory. Validates ownership first;
## rolls back if the destination refuses the item. Returns success.
func transfer_item_to(target:InventoryComponent, id:String) -> bool:
	if not is_instance_valid(target) or target == self or _transferring_item or target._transferring_item:
		return false
	if not inventory.has(id):
		push_warning("InventoryComponent: cannot transfer '%s' — not owned." % id)
		return false
	if target.inventory.has(id):
		push_warning("InventoryComponent: cannot transfer '%s' — destination already has it." % id)
		return false
	if not target.has_item_space():
		return false
	var equipment = parent_entity.get_node_or_null("EquipmentComponent") if parent_entity else null
	var previous_slots:Dictionary = equipment.equipment_slot.duplicate() if equipment else {}
	var weapon = parent_entity.get_node_or_null("WeaponComponent") if parent_entity else null
	var weapon_state:Dictionary = weapon.save().duplicate(true) if weapon and weapon.equipped_item_ref == StringName(id) else {}
	_transferring_item = true
	target._transferring_item = true
	remove_from_inventory(id)
	var accepted := is_instance_valid(target) and target.add_to_inventory(id)
	if not accepted:
		add_to_inventory(id) # rollback
		if equipment:
			for slot in previous_slots:
				if previous_slots[slot] == StringName(id): equipment.equip(StringName(id), slot)
		if weapon and not weapon_state.is_empty():
			weapon.load_data(weapon_state)
			weapon.try_restore_equipped()
	_transferring_item = false
	if is_instance_valid(target):
		target._transferring_item = false
	return accepted


func has_item_space(count:int = 1) -> bool:
	if count < 0 or (item_capacity >= 0 and count > item_capacity - inventory.size()):
		return false
	if is_instance_valid(parent_entity):
		var companion := parent_entity.get_node_or_null("CompanionComponent") as CompanionComponent
		if companion and count > companion.carry_capacity - inventory.size():
			return false
	return true


## Atomically move money to another inventory. Rejects negative amounts and
## overdrafts before touching either balance. Returns success.
func transfer_money_to(target:InventoryComponent, amount:int, currency:StringName) -> bool:
	if not target or target == self:
		return false
	if amount < 0:
		push_warning("InventoryComponent: transfer_money_to rejected negative amount %d." % amount)
		return false
	if currencies.get(currency, 0) < amount:
		return false
	if amount == 0:
		return true
	if not remove_money(amount, currency): return false
	if not target.add_money(amount, currency):
		# Restore the source even when an inventory subclass rejects incoming
		# money; a failed transaction must never consume the payer's balance.
		currencies[currency] = currencies.get(currency, 0) + amount
		dirty = true
		added_money.emit(amount)
		return false
	return true


func count_item_by_data(data_id:String) -> int:
	var amount: int = 0
	for i in inventory:
		var e := SKEntityManager.instance.get_entity(i)
		if not e:
			continue
		var ic:ItemComponent = e.get_component("ItemComponent")
		if not ic:
			continue
		if ic.parent_entity.form_id == data_id:
			amount += 1
	return amount


func has_item(ref_id:String) -> bool:
	return inventory.has(ref_id)


func get_items_that(fn: Callable) -> Array[StringName]:
	var pt: Array[StringName] = []
	for i in inventory:
		if fn.call(i):
			pt.append(i)
	return pt


func get_items_of_form(id:String) -> Array[StringName]:
	return get_items_that(func(x:StringName):
		var ic := ItemComponent.get_item_component(x)
		return ic and ic.parent_entity and ic.parent_entity.form_id == id
	)


func on_generate() -> void:
	if get_child_count() == 0:
		return
	var lt:SKLootTable = get_child(0) as SKLootTable
	if not lt:
		return
	
	var res: Dictionary = lt.resolve()
	
	for id:PackedScene in res.items:
		if id == null or SKEntityManager.instance == null:
			continue
		var e:SKEntity = SKEntityManager.instance.add_entity(id)
		if e:
			add_to_inventory(e.name)
	for id:StringName in res.entities:
		add_to_inventory(id)
	currencies.assign(res.currencies)


func gather_debug_info() -> String:
	return """
[b]InventoryComponent[/b]
	Currency: %s
	Ammo: %s
	Inventory: %s
	""" % [
		JSON.stringify(currencies, "\t"),
		JSON.stringify(ammo, "\t"),
		JSON.stringify(inventory, "\t"),
	]


func save() -> Dictionary:
	dirty = false
	return {
		"inventory": Array(inventory),
		"currencies": currencies,
		"ammo": ammo,
		"item_capacity": item_capacity,
	}


func load_data(data:Dictionary) -> void:
	var capacity:Variant = data.get("item_capacity", item_capacity)
	if typeof(capacity) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(capacity)):
		item_capacity = int(clampf(float(capacity), -1, 2147483647))
	var inv_data = data.get("inventory", null)
	if inv_data is Array:
		inventory = PackedStringArray(inv_data)
	currencies.assign(data.get("currencies", currencies))
	ammo.clear()
	var ammo_data = data.get("ammo", null)
	if ammo_data is Dictionary:
		for key: Variant in ammo_data:
			var ammo_type := StringName(str(key))
			var amount := int(ammo_data[key])
			if ammo_type != &"" and amount > 0:
				ammo[ammo_type] = amount
	dirty = false
	inventory_changed.emit()
