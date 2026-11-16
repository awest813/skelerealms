class_name InventoryComponent
extends SKEntityComponent


## Keeps track of an inventory and currencies.
## If you add an [SKLootTable] node underneath, the loot table will be rolled upon generating. See [method SKEntityComponent.on_generate].


## The RefIDs of the items in the inventory. Put any unique items in here.
@export var inventory: PackedStringArray
## The amount of cash moneys.
var currencies:Dictionary[StringName, int] = {}

signal added_to_inventory(id:String)
signal removed_from_inventory(id:String)
signal inventory_changed
signal added_money(amount:int)
signal removed_money(amount:int)


func _init() -> void:
	name = "InventoryComponent"


func _ready() -> void:
	super._ready()
	added_to_inventory.connect(func(x): inventory_changed.emit())
	removed_from_inventory.connect(func(x): inventory_changed.emit())


## Add an item to the inventory. Returns false if the entity is unknown,
## is not an item, or is already in this inventory (one RefID, one slot).
func add_to_inventory(id:String) -> bool:
	if inventory.has(id):
		push_warning("InventoryComponent: item '%s' is already in this inventory." % id)
		return false
	var e = SKEntityManager.instance.get_entity(id) if SKEntityManager.instance else null
	if e:
		var ic = e.get_component("ItemComponent")
		if ic:
			inventory.append(id)
			# Keep the item's own containment pointer consistent with the array.
			if parent_entity:
				(ic as ItemComponent).contained_inventory = parent_entity.name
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
	dirty = true
	removed_from_inventory.emit(id)


## Add an amount of snails to the inventory. Negative amounts are rejected.
func add_money(amount:int, currency:StringName) -> bool:
	if amount < 0:
		push_warning("InventoryComponent: add_money rejected negative amount %d." % amount)
		return false
	added_money.emit(amount)
	if currencies.has(currency):
		currencies[currency] += amount
	else:
		currencies[currency] = amount
	dirty = true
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


## Atomically move an item to another inventory. Validates ownership first;
## rolls back if the destination refuses the item. Returns success.
func transfer_item_to(target:InventoryComponent, id:String) -> bool:
	if not target or target == self:
		return false
	if not inventory.has(id):
		push_warning("InventoryComponent: cannot transfer '%s' — not owned." % id)
		return false
	if target.inventory.has(id):
		push_warning("InventoryComponent: cannot transfer '%s' — destination already has it." % id)
		return false
	remove_from_inventory(id)
	if not target.add_to_inventory(id):
		add_to_inventory(id) # rollback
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
	remove_money(amount, currency)
	target.add_money(amount, currency)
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
		var e:SKEntity = SKEntityManager.instance.add_entity(id)
		add_to_inventory(e.name)
	for id:StringName in res.entities:
		add_to_inventory(id)
	currencies = res.currencies


func gather_debug_info() -> String:
	return """
[b]InventoryComponent[/b]
	Currency: %s
	Inventory: %s
	""" % [
		JSON.stringify(currencies, "\t"),
		JSON.stringify(inventory, "\t"),
	]


func save() -> Dictionary:
	dirty = false
	return {
		"inventory": Array(inventory),
		"currencies": currencies,
	}


func load_data(data:Dictionary) -> void:
	var inv_data = data.get("inventory", null)
	if inv_data is Array:
		inventory = PackedStringArray(inv_data)
	currencies.assign(data.get("currencies", currencies))
	dirty = false
