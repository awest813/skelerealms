class_name BarterSystem
extends Node


var current_transaction:Transaction

## Emitted when the barter process begins
signal begun_barter(vendor:InventoryComponent, customer:InventoryComponent, tx:Transaction)
## Emitted when the barter process is ended - cancelled or accepted.
signal ended_barter
## Emitted when the barter is cancelled. Note that `ended_barter` is also called when this happens.
signal cancelled_barter
## Emitted when a haggle attempt succeeds, carrying the new modifier.
signal haggle_succeeded(new_modifier:float)
## Emitted when a haggle attempt fails.
signal haggle_failed

## The current haggle modifier applied to the customer's side of the transaction.
## Starts at 1.0 (no discount) and moves toward 0 as haggling succeeds.
var _haggle_modifier:float = 1.0
## How many haggle attempts have been made this session.
var _haggle_attempts:int = 0
## Maximum number of haggle rounds per barter session.
@export var max_haggle_attempts:int = 3
## Reference to the shop being bartered with (set on start_barter).
var _current_shop:ShopComponent
var _committing:bool = false


## Begin the barter process.
func start_barter(vendor:InventoryComponent, customer:InventoryComponent) -> void:
	if _committing: return
	if not vendor or not vendor.parent_entity:
		push_error("BarterSystem: vendor or vendor.parent_entity is null.")
		return
	current_transaction = Transaction.new(vendor, customer)
	_haggle_modifier = 1.0
	_haggle_attempts = 0
	_current_shop = vendor.parent_entity.get_component("ShopComponent") as ShopComponent
	begun_barter.emit(vendor, customer, current_transaction)


## Attempt to haggle for a better price. [param skill_factor] is a 0–1 value
## representing the customer's persuasion/speech skill (higher = better chance).
## Returns true if the haggle succeeded.
func haggle(skill_factor:float = 0.5) -> bool:
	if not current_transaction:
		return false
	if _haggle_attempts >= max_haggle_attempts:
		haggle_failed.emit()
		return false
	
	_haggle_attempts += 1
	
	var tolerance:float = 0.1 # default if no shop
	if _current_shop:
		tolerance = _current_shop.haggle_tolerance
	# Never let a misconfigured vendor give items away (or pay to sell them).
	tolerance = clampf(tolerance, 0.0, 0.95) if is_finite(tolerance) else 0.0
	
	if tolerance <= 0.0:
		haggle_failed.emit()
		return false
	
	# Success chance: skill_factor vs (1 - tolerance).
	# Higher tolerance = vendor more willing to haggle.
	# Higher skill_factor = customer more persuasive.
	var threshold:float = 1.0 - tolerance
	if skill_factor >= threshold:
		# Discount scales with tolerance and attempt number
		var discount_step:float = tolerance / float(max_haggle_attempts)
		_haggle_modifier = maxf(_haggle_modifier - discount_step, 1.0 - tolerance)
		haggle_succeeded.emit(_haggle_modifier)
		return true
	else:
		haggle_failed.emit()
		return false


## Get the current haggle modifier (1.0 = no discount, lower = better deal).
func get_haggle_modifier() -> float:
	return _haggle_modifier


## Sell or cancel buying an item. Returns whether it succeeded.
## Will return false if the item cannot be sold, or is cancelling a buy.
func sell_item(item:String) -> bool:
	if _committing: return false
	# Skip if no transaction
	if not current_transaction:
		return false
	# can't sell if already selling item
	if current_transaction.selling.has(item):
		return false
	# Cancel buying
	if current_transaction.buying.has(item):
		current_transaction.buying.erase(item)
		return true
	# Else, add to selling
	current_transaction.selling.append(item)
	return true


## Buy or cancel selling an item. Returns whether it succeeded.
## Will return false if the item cannot be bought, or is cancelling a sell.
func buy_item(item:String) -> bool:
	if _committing: return false
	# Skip if no transaction
	if not current_transaction:
		return false
	# can't sell if already buying item
	if current_transaction.buying.has(item):
		return false
	# Cancel selling
	if current_transaction.selling.has(item):
		current_transaction.selling.erase(item)
		return true
	# Else, add to buying
	current_transaction.buying.append(item)
	return true


## Cancel the current barter session if applicable.
func cancel_barter() -> void:
	if _committing: return
	if current_transaction:
		current_transaction = null
		_current_shop = null
		ended_barter.emit()
		cancelled_barter.emit()


## Resolve the transaction, and stop the transaction. The arguments are multipliers for the money being moved around - for vendor to customer, and customer to vendor, respectively.
## The haggle modifier is applied to the buying modifier automatically.
## Will return false if either part doesn't have enough money to complete the transaction.
func accept_barter(selling_modifier:float, buying_modifier:float, currency: StringName) -> bool:
	if _committing or not current_transaction:
		return false
	if not is_finite(selling_modifier) or not is_finite(buying_modifier) or selling_modifier < 0 or buying_modifier < 0:
		return false
	var tx := current_transaction
	if not is_instance_valid(tx.vendor) or not is_instance_valid(tx.customer) or tx.vendor == tx.customer:
		return false
	var moves:Array[Dictionary] = []
	var seen:Dictionary = {}
	for side in [{"ids": tx.selling, "source": tx.customer, "target": tx.vendor}, {"ids": tx.buying, "source": tx.vendor, "target": tx.customer}]:
		for id:String in side.ids:
			if seen.has(id) or not SKEntityManager.instance or not side.source.has_item(id) or side.target.has_item(id): return false
			var entity := SKEntityManager.instance.get_entity(StringName(id))
			var item := entity.get_node_or_null("ItemComponent") as ItemComponent if entity else null
			if item == null or item.quest_item or not side.source.parent_entity or item.contained_inventory != side.source.parent_entity.name: return false
			if side.source == tx.customer and _current_shop and not shop_will_accept_item(_current_shop, StringName(id)): return false
			seen[id] = true
			moves.append({"source": side.source, "target": side.target, "id": id})

	# Apply haggle discount to buying price
	var effective_buying_modifier:float = buying_modifier * _haggle_modifier

	var total: int = current_transaction.total_transaction(selling_modifier, effective_buying_modifier)
	# Adding and subtracting is done here because the total is how much money is leaving the customer
	# If vendor cash is less than 0 when the balance is applied, return failure
	if current_transaction.vendor.currencies.get(currency, 0) - total < 0: # subtracting because if selling the total will be positive flow to customer
		return false
	# If customer cash is less than 0 when the balance is applied, return failure
	if current_transaction.customer.currencies.get(currency, 0) + total < 0: # plus because if buying the total will be negative flow to customer
		return false
	var customer_state := _gear_state(tx.customer)
	var vendor_state := _gear_state(tx.vendor)
	var completed:Array[Dictionary] = []
	_committing = true
	for move in moves:
		if not move.source.transfer_item_to(move.target, move.id):
			_rollback_moves(completed)
			_restore_gear(tx.customer, customer_state)
			_restore_gear(tx.vendor, vendor_state)
			_committing = false
			return false
		completed.append(move)

	# Move the balance in the correct direction with an atomic transfer.
	# A positive total flows vendor -> customer (customer sold more);
	# a negative total flows customer -> vendor (customer bought more).
	var paid := true
	if total > 0: paid = tx.vendor.transfer_money_to(tx.customer, total, currency)
	elif total < 0: paid = tx.customer.transfer_money_to(tx.vendor, -total, currency)
	if not paid:
		_rollback_moves(completed)
		_restore_gear(tx.customer, customer_state)
		_restore_gear(tx.vendor, vendor_state)
		_committing = false
		return false

	#clean up
	current_transaction = null
	_current_shop = null
	_committing = false
	ended_barter.emit()
	return true


func _rollback_moves(completed:Array[Dictionary]) -> void:
	for index in range(completed.size() - 1, -1, -1):
		var move := completed[index]
		move.target.transfer_item_to(move.source, move.id)


func _gear_state(inventory:InventoryComponent) -> Dictionary:
	var state:Dictionary = {}
	if not inventory.parent_entity: return state
	for name in ["EquipmentComponent", "WeaponComponent"]:
		var component := inventory.parent_entity.get_node_or_null(name)
		if component: state[name] = component.save().duplicate(true)
	return state


func _restore_gear(inventory:InventoryComponent, state:Dictionary) -> void:
	if not inventory.parent_entity: return
	var equipment = inventory.parent_entity.get_node_or_null("EquipmentComponent")
	if equipment and state.has("EquipmentComponent"):
		for slot in equipment.equipment_slot.keys(): equipment.clear_slot(slot)
		for slot in state.EquipmentComponent.equipment_slot:
			var item:String = state.EquipmentComponent.equipment_slot[slot]
			if not item.is_empty(): equipment.equip(StringName(item), StringName(slot))
	var weapon = inventory.parent_entity.get_node_or_null("WeaponComponent")
	if weapon and state.has("WeaponComponent"):
		weapon.load_data(state.WeaponComponent)
		weapon.try_restore_equipped()


## Determine whether a shop will accept an item or not.
func shop_will_accept_item(shop:ShopComponent, item:StringName) -> bool:
	var entity = SKEntityManager.instance.get_entity(item)
	if not entity:
		return false
	var ic:ItemComponent = entity.get_component("ItemComponent")
	if not ic:
		return false
	
	# Collect item data component type tags
	var item_tags:Array[StringName] = []
	for child in ic.get_children():
		if child is ItemDataComponent:
			item_tags.append(StringName(child.get_type()))
	
	if not shop.whitelist.is_empty():
		if not item_tags.any(func(tag): return shop.whitelist.has(tag)): # if no tags in whitelist
			return false
	
	if not shop.blacklist.is_empty():
		if item_tags.any(func(tag): return shop.blacklist.has(tag)): # if any tag in blacklist
			return false
	
	if not shop.accept_stolen and ic.stolen: # if item stolen and vendor accepts no stolen
		return false
	
	return true
