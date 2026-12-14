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
## Most rounds of each ammo type this inventory can carry. Types not listed
## (or with 0) are unlimited. [method add_ammo] accepts only what fits.
@export var ammo_capacity:Dictionary[StringName, int] = {}
## Quantity stacks of interchangeable items (materials, consumables, junk),
## keyed by form id. Cheaper than one entity per unit; counted by
## [method count_item_by_data] and consumed first by crafting.
var stacks:Dictionary[StringName, int] = {}

@export_group("Weight")
## Carry capacity. 0 = unlimited. The owner's [code]carry_weight[/code] perk
## stat raises it (see [method get_max_weight]).
@export var max_weight:float = 0.0
## Refuse items that would exceed [method get_max_weight] instead of
## accepting them and becoming overencumbered.
@export var refuse_when_full:bool = false
## Weight of one round of each ammo type (missing = weightless).
@export var ammo_weight:Dictionary[StringName, float] = {}
## Weight of one unit of each stack form id (missing = weightless).
@export var stack_weight:Dictionary[StringName, float] = {}
@export_group("")

var _transferring_ammo:bool = false
var _was_overencumbered:bool = false
## Item weights by ref, filled on add (or lazily after a load) so weight
## queries never stream items in from disk every frame.
var _weight_cache:Dictionary[String, float] = {}
var _transferring_item:bool = false

signal added_to_inventory(id:String)
signal removed_from_inventory(id:String)
signal inventory_changed
signal added_money(amount:int)
signal removed_money(amount:int)
signal ammo_changed(ammo_type:StringName, total:int)
## Emitted when a quantity stack changes.
signal stack_changed(form_id:StringName, total:int)
## Emitted when the inventory crosses its carry capacity either way.
signal encumbrance_changed(overencumbered:bool)


func _init() -> void:
	name = "InventoryComponent"


func _ready() -> void:
	super._ready()
	added_to_inventory.connect(func(x): inventory_changed.emit())
	removed_from_inventory.connect(func(x): inventory_changed.emit())
	stack_changed.connect(func(_f, _t): inventory_changed.emit())
	inventory_changed.connect(_check_encumbrance)
	ammo_changed.connect(func(_a, _t): _check_encumbrance())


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
			if not can_carry_weight(item.weight):
				return false
			inventory.append(id)
			_weight_cache[id] = maxf(item.weight, 0.0)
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


## Remove an item from the inventory. Returns false when it is not here.
## Quest items can be removed this way; [method transfer_item_to] and
## [method ItemComponent.drop] protect them.
func remove_from_inventory(id:String) -> bool:
	var index = inventory.find(id)
	if index == -1: # catch if it doesnt have the item
		return false
	inventory.remove_at(index)
	_weight_cache.erase(id)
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
	return true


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


## Add quantity-based ammunition. Negative/zero amounts are rejected, and
## a type with an [member ammo_capacity] accepts only what fits.
## Returns the amount added.
func add_ammo(ammo_type:StringName, amount:int) -> int:
	if ammo_type == &"" or amount <= 0:
		return 0
	var have:int = ammo.get(ammo_type, 0)
	var accepted := mini(amount, ammo_space(ammo_type))
	var unit:float = ammo_weight.get(ammo_type, 0.0)
	if refuse_when_full and unit > 0.0 and get_max_weight() > 0.0:
		accepted = mini(accepted, int(floor(maxf(get_max_weight() - get_total_weight(), 0.0) / unit + 0.000001)))
	if accepted <= 0:
		return 0
	ammo[ammo_type] = have + accepted
	dirty = true
	ammo_changed.emit(ammo_type, ammo[ammo_type])
	return accepted


## Rounds of [param ammo_type] that still fit (a large number when unlimited).
func ammo_space(ammo_type:StringName) -> int:
	var cap:int = ammo_capacity.get(ammo_type, 0)
	if cap <= 0:
		return 1 << 30
	return maxi(cap - int(ammo.get(ammo_type, 0)), 0)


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
## rolls back if the destination refuses the item (full, overweight).
## Quest items stay put unless [param force]. Returns success.
func transfer_item_to(target:InventoryComponent, id:String, force:bool = false) -> bool:
	if not is_instance_valid(target) or target == self or _transferring_item or target._transferring_item:
		return false
	if not inventory.has(id):
		push_warning("InventoryComponent: cannot transfer '%s' — not owned." % id)
		return false
	if not force and is_quest_item(id):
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


## Units of a form held: item entities of that form plus its stack.
func count_item_by_data(data_id:String) -> int:
	var amount: int = count_stack(StringName(data_id))
	if SKEntityManager.instance == null:
		return amount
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
	for child in get_children():
		if child is SKLootTable:
			add_loot((child as SKLootTable).resolve())
			return


## Put a resolved loot roll ([method SKLootTable.resolve]) into this
## inventory: spawns item scenes, adds unique entities, money, stacks and
## ammo. Spawned items this inventory refuses are removed again rather than
## left orphaned. Returns the refs of the items added.
func add_loot(res:Dictionary) -> Array[StringName]:
	var added:Array[StringName] = []
	var manager := SKEntityManager.instance
	for scene in res.get(&"items", []):
		if scene == null or manager == null:
			continue
		var e:SKEntity = manager.add_entity(scene)
		if e == null:
			continue
		if add_to_inventory(e.name):
			added.append(StringName(e.name))
		else:
			manager.remove_entity(StringName(e.name))
	for id in res.get(&"entities", []):
		if StringName(id) != &"" and add_to_inventory(str(id)):
			added.append(StringName(id))
	merge_currencies(res.get(&"currencies", {}))
	var stack_roll:Dictionary = res.get(&"stacks", {})
	for form in stack_roll:
		add_stack(StringName(str(form)), int(stack_roll[form]))
	var ammo_roll:Dictionary = res.get(&"ammo", {})
	for kind in ammo_roll:
		add_ammo(StringName(str(kind)), int(ammo_roll[kind]))
	return added


## Add every currency in [param amounts] (e.g. a loot table roll). Untyped
## dictionaries and JSON floats are accepted; non-positive entries skipped.
func merge_currencies(amounts:Dictionary) -> void:
	for key in amounts:
		var amount := int(amounts[key])
		if amount > 0:
			add_money(amount, StringName(str(key)))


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
		"stacks": stacks,
		"item_capacity": item_capacity,
	}


func load_data(data:Dictionary) -> void:
	var capacity:Variant = data.get("item_capacity", item_capacity)
	if typeof(capacity) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(capacity)):
		item_capacity = int(clampf(float(capacity), -1, 2147483647))
	var inv_data = data.get("inventory", null)
	if inv_data is Array:
		inventory = PackedStringArray(inv_data)
		_weight_cache.clear()
	# JSON delivers numbers as floats; a typed assign would reject them.
	var currency_data = data.get("currencies", null)
	if currency_data is Dictionary:
		currencies.clear()
		for key: Variant in currency_data:
			var amount := int(currency_data[key])
			if amount >= 0:
				currencies[StringName(str(key))] = amount
	stacks.clear()
	var stack_data = data.get("stacks", null)
	if stack_data is Dictionary:
		for key: Variant in stack_data:
			var count := int(stack_data[key])
			if count > 0 and str(key) != "":
				stacks[StringName(str(key))] = count
	ammo.clear()
	var ammo_data = data.get("ammo", null)
	if ammo_data is Dictionary:
		for key: Variant in ammo_data:
			var ammo_type := StringName(str(key))
			var amount := int(ammo_data[key])
			if ammo_type != &"" and amount > 0:
				ammo[ammo_type] = amount
	_was_overencumbered = is_overencumbered()
	dirty = false
	inventory_changed.emit()


# ── Quantity stacks ──────────────────────────────────────────────────────


## Add [param amount] units to a stack. Respects [member refuse_when_full].
## Returns the amount added.
func add_stack(form_id:StringName, amount:int) -> int:
	if form_id == &"" or amount <= 0:
		return 0
	var unit:float = stack_weight.get(form_id, 0.0)
	var accepted := amount
	if refuse_when_full and unit > 0.0 and get_max_weight() > 0.0:
		accepted = mini(amount, int(floor(maxf(get_max_weight() - get_total_weight(), 0.0) / unit + 0.000001)))
	if accepted <= 0:
		return 0
	stacks[form_id] = int(stacks.get(form_id, 0)) + accepted
	dirty = true
	stack_changed.emit(form_id, stacks[form_id])
	return accepted


## Remove up to [param amount] units from a stack. Returns how many were
## removed.
func remove_stack(form_id:StringName, amount:int) -> int:
	if form_id == &"" or amount <= 0:
		return 0
	var have:int = stacks.get(form_id, 0)
	var take := mini(have, amount)
	if take <= 0:
		return 0
	if have - take <= 0:
		stacks.erase(form_id)
	else:
		stacks[form_id] = have - take
	dirty = true
	stack_changed.emit(form_id, have - take)
	return take


## Units in a stack.
func count_stack(form_id:StringName) -> int:
	return int(stacks.get(form_id, 0))


## Atomically move stack units to another inventory. All or nothing.
func transfer_stack_to(target:InventoryComponent, form_id:StringName, amount:int) -> bool:
	if not is_instance_valid(target) or target == self or form_id == &"" or amount < 0:
		return false
	if amount == 0:
		return true
	if count_stack(form_id) < amount:
		return false
	var accepted := target.add_stack(form_id, amount)
	if accepted != amount:
		target.remove_stack(form_id, accepted)
		return false
	remove_stack(form_id, amount)
	return true


# ── Weight and encumbrance ───────────────────────────────────────────────


## Total carried weight: items, ammo and stacks.
func get_total_weight() -> float:
	var total := 0.0
	for ref in inventory:
		if not _weight_cache.has(ref):
			var e := SKEntityManager.instance.get_entity(StringName(ref)) if SKEntityManager.instance else null
			var ic := e.get_node_or_null("ItemComponent") as ItemComponent if e else null
			if ic == null:
				continue # unresolvable now; try again next query
			_weight_cache[ref] = maxf(ic.weight, 0.0)
		total += _weight_cache[ref]
	for t in ammo:
		total += float(ammo[t]) * maxf(float(ammo_weight.get(t, 0.0)), 0.0)
	for f in stacks:
		total += float(stacks[f]) * maxf(float(stack_weight.get(f, 0.0)), 0.0)
	return total


## Carry capacity after the owner's [code]carry_weight[/code] perk stat
## (0 = unlimited).
func get_max_weight() -> float:
	if max_weight <= 0.0:
		return 0.0
	if is_instance_valid(parent_entity):
		return maxf(PerkSystem.get_stat(parent_entity, &"carry_weight", max_weight), 0.0)
	return max_weight


## Whether the carried weight exceeds capacity.
func is_overencumbered() -> bool:
	var cap := get_max_weight()
	return cap > 0.0 and get_total_weight() > cap + 0.0001


## Whether [param extra] more weight may be added under
## [member refuse_when_full].
func can_carry_weight(extra:float) -> bool:
	if not refuse_when_full or extra <= 0.0:
		return true
	var cap := get_max_weight()
	return cap <= 0.0 or get_total_weight() + extra <= cap + 0.0001


func _check_encumbrance() -> void:
	var now := is_overencumbered()
	if now != _was_overencumbered:
		_was_overencumbered = now
		encumbrance_changed.emit(now)


# ── Queries ──────────────────────────────────────────────────────────────


## Whether the item is flagged as a quest item.
func is_quest_item(ref_id:String) -> bool:
	var ic := _item(ref_id)
	return ic != null and ic.quest_item


## Item refs in a category ([member ItemComponent.category]).
func get_items_in_category(category:StringName) -> Array[StringName]:
	return get_items_that(func(x): var ic := _item(x); return ic != null and ic.category == category)


## Item refs of a form that may be used up (crafting, consumption): never
## quest items, and unequipped items before equipped ones.
func get_spendable_items_of_form(form_id:StringName) -> Array[StringName]:
	var free:Array[StringName] = []
	var worn:Array[StringName] = []
	var equipment := parent_entity.get_node_or_null("EquipmentComponent") as EquipmentComponent if parent_entity else null
	for ref in inventory:
		var ic := _item(ref)
		if ic == null or ic.quest_item or ic.parent_entity.form_id != form_id:
			continue
		if equipment and equipment.is_equipped(StringName(ref)):
			worn.append(StringName(ref))
		else:
			free.append(StringName(ref))
	free.append_array(worn)
	return free


## Inventory item refs sorted for display: by [param key] ("name", "worth",
## "weight" or "category"), ties broken by ref id.
func get_items_sorted(key:String = "name", descending:bool = false) -> Array[StringName]:
	var refs:Array[StringName] = []
	for ref in inventory:
		refs.append(StringName(ref))
	var value := func(ref:StringName) -> Variant:
		var ic := _item(ref)
		match key:
			"worth": return ic.worth if ic else 0
			"weight": return ic.weight if ic else 0.0
			"category": return str(ic.category) if ic else ""
		return ic.get_translated_name() if ic else str(ref)
	refs.sort_custom(func(a:StringName, b:StringName) -> bool:
		var va:Variant = value.call(a)
		var vb:Variant = value.call(b)
		if va == vb:
			return str(a) < str(b)
		return (va > vb) if descending else (va < vb))
	return refs


func _item(ref_id:String) -> ItemComponent:
	if SKEntityManager.instance == null:
		return null
	var e := SKEntityManager.instance.entities.get(StringName(ref_id)) as SKEntity
	return e.get_node_or_null("ItemComponent") as ItemComponent if e else null
