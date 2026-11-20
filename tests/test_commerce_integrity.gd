extends GutTest
## Ownership, gear consistency and transaction rollback using real entities.

class _Manager extends SKEntityManager:
	func _ready() -> void: pass

class _PolicyInventory extends InventoryComponent:
	var rejected_item:String = ""
	var reject_money:bool = false
	func add_to_inventory(id:String) -> bool:
		return false if id == rejected_item else super.add_to_inventory(id)
	func add_money(amount:int, currency:StringName) -> bool:
		return false if reject_money else super.add_money(amount, currency)

var manager:SKEntityManager

func before_each() -> void:
	manager = _Manager.new()
	add_child_autofree(manager)

func _actor(id:String, inventory:InventoryComponent = null) -> SKEntity:
	var entity := SKEntity.new()
	entity.name = id
	entity.world = "commerce"
	entity.add_child(inventory if inventory else InventoryComponent.new())
	entity.add_child(EquipmentComponent.new())
	entity.add_child(WeaponComponent.new())
	return manager._add_entity_raw(entity)

func _item(id:String, inventory:InventoryComponent) -> SKEntity:
	var entity := SKEntity.new()
	entity.name = id
	entity.form_id = &"sword"
	var item := ItemComponent.new()
	item.worth = 10
	var equippable := EquippableDataComponent.new()
	equippable.valid_slots = [&"hand", &"offhand"]
	item.add_child(equippable)
	var weapon := WeaponDataComponent.new()
	weapon.weapon_definition = WeaponDefinition.new()
	weapon.weapon_definition.id = StringName(id)
	weapon.weapon_definition.attack_action = CombatAction.new()
	weapon.weapon_definition.equip_time = 0
	item.add_child(weapon)
	entity.add_child(item)
	manager._add_entity_raw(entity)
	assert_true(inventory.add_to_inventory(id))
	return entity

func _trade(vendor:InventoryComponent, customer:InventoryComponent) -> BarterSystem:
	var barter := BarterSystem.new()
	add_child_autofree(barter)
	barter.current_transaction = Transaction.new(vendor, customer)
	vendor.currencies[&"gold"] = 100
	customer.currencies[&"gold"] = 100
	return barter

func test_replacing_equipped_item_emits_unequip_for_previous_slot_occupant() -> void:
	var actor := _actor("owner")
	var inv:InventoryComponent = actor.get_node("InventoryComponent")
	_item("first", inv)
	_item("second", inv)
	var gear:EquipmentComponent = actor.get_node("EquipmentComponent")
	assert_true(gear.equip(&"first", &"hand"))
	watch_signals(gear)
	assert_true(gear.equip(&"second", &"hand"))
	assert_signal_emitted_with_parameters(gear, "unequipped", [&"first", &"hand"])
	assert_true(gear.is_item_equipped(&"second", &"hand"))

func test_silent_equipment_move_has_no_presentation_signals() -> void:
	var actor := _actor("owner")
	_item("sword", actor.get_node("InventoryComponent"))
	var gear:EquipmentComponent = actor.get_node("EquipmentComponent")
	gear.equip(&"sword", &"hand")
	watch_signals(gear)
	assert_true(gear.equip(&"sword", &"offhand", true))
	assert_signal_not_emitted(gear, "equipped")
	assert_signal_not_emitted(gear, "unequipped")

func test_transferring_equipped_weapon_clears_source_gear_and_weapon() -> void:
	var source := _actor("source")
	var target := _actor("target")
	var inv:InventoryComponent = source.get_node("InventoryComponent")
	_item("sword", inv)
	source.get_node("EquipmentComponent").equip(&"sword", &"hand")
	var weapon:WeaponComponent = source.get_node("WeaponComponent")
	assert_true(weapon.equip_from_item(&"sword"))
	assert_true(inv.transfer_item_to(target.get_node("InventoryComponent"), "sword"))
	assert_false(source.get_node("EquipmentComponent").is_item_equipped(&"sword", &"hand"))
	assert_null(weapon.equipped)
	assert_eq(weapon.equipped_item_ref, &"")

func test_rejected_transfer_restores_equipment_and_weapon_condition() -> void:
	var source := _actor("source")
	var policy := _PolicyInventory.new()
	policy.rejected_item = "sword"
	_actor("target", policy)
	var inv:InventoryComponent = source.get_node("InventoryComponent")
	_item("sword", inv)
	source.get_node("EquipmentComponent").equip(&"sword", &"hand")
	var weapon:WeaponComponent = source.get_node("WeaponComponent")
	weapon.equip_from_item(&"sword")
	weapon.condition = 37
	assert_false(inv.transfer_item_to(policy, "sword"))
	assert_true(inv.has_item("sword"))
	assert_true(source.get_node("EquipmentComponent").is_item_equipped(&"sword", &"hand"))
	assert_not_null(weapon.equipped)
	assert_eq(weapon.condition, 37.0)
	assert_eq(weapon.equipped_item_ref, &"sword")

func test_weapon_cannot_equip_item_owned_by_other_actor() -> void:
	var source := _actor("source")
	var thief := _actor("thief")
	_item("sword", source.get_node("InventoryComponent"))
	assert_false(thief.get_node("WeaponComponent").equip_from_item(&"sword"))

func test_money_rejection_restores_payer_balance() -> void:
	var source := _actor("source")
	var policy := _PolicyInventory.new()
	_actor("target", policy)
	policy.reject_money = true
	var inv:InventoryComponent = source.get_node("InventoryComponent")
	inv.add_money(100, &"gold")
	assert_false(inv.transfer_money_to(policy, 20, &"gold"))
	assert_eq(inv.currencies[&"gold"], 100)
	assert_eq(policy.currencies.get(&"gold", 0), 0)

func test_barter_rejects_foreign_or_duplicate_items_before_payment() -> void:
	var vendor := _actor("vendor")
	var customer := _actor("customer")
	_item("sword", vendor.get_node("InventoryComponent"))
	var barter := _trade(vendor.get_node("InventoryComponent"), customer.get_node("InventoryComponent"))
	barter.current_transaction.selling = ["sword"]
	assert_false(barter.accept_barter(1, 1, &"gold"))
	barter.current_transaction.selling.clear()
	barter.current_transaction.buying = ["sword", "sword"]
	assert_false(barter.accept_barter(1, 1, &"gold"))
	assert_eq(vendor.get_node("InventoryComponent").currencies[&"gold"], 100)
	assert_eq(customer.get_node("InventoryComponent").currencies[&"gold"], 100)

func test_barter_rolls_back_partial_items_and_gear_on_destination_rejection() -> void:
	var vendor := _actor("vendor")
	var policy := _PolicyInventory.new()
	var customer := _actor("customer", policy)
	var inv:InventoryComponent = vendor.get_node("InventoryComponent")
	_item("first", inv)
	_item("second", inv)
	vendor.get_node("EquipmentComponent").equip(&"first", &"hand")
	var weapon:WeaponComponent = vendor.get_node("WeaponComponent")
	weapon.equip_from_item(&"first")
	weapon.condition = 42
	policy.rejected_item = "second"
	var barter := _trade(inv, policy)
	barter.current_transaction.buying = ["first", "second"]
	assert_false(barter.accept_barter(1, 1, &"gold"))
	assert_true(inv.has_item("first"))
	assert_true(inv.has_item("second"))
	assert_false(policy.has_item("first"))
	assert_eq(inv.currencies[&"gold"], 100)
	assert_eq(policy.currencies[&"gold"], 100)
	assert_true(vendor.get_node("EquipmentComponent").is_item_equipped(&"first", &"hand"))
	assert_eq(weapon.condition, 42.0)
	assert_not_null(barter.current_transaction)

func test_barter_rolls_back_items_when_payment_recipient_rejects_money() -> void:
	var policy := _PolicyInventory.new()
	_actor("vendor", policy)
	var customer := _actor("customer")
	_item("sword", policy)
	var inv:InventoryComponent = customer.get_node("InventoryComponent")
	var barter := _trade(policy, inv)
	policy.reject_money = true
	barter.current_transaction.buying = ["sword"]
	assert_false(barter.accept_barter(1, 1, &"gold"))
	assert_true(policy.has_item("sword"))
	assert_false(inv.has_item("sword"))
	assert_eq(inv.currencies[&"gold"], 100)
	assert_eq(policy.currencies[&"gold"], 100)

func test_successful_barter_cannot_commit_again_from_inventory_callback() -> void:
	var vendor := _actor("vendor")
	var customer := _actor("customer")
	var source:InventoryComponent = vendor.get_node("InventoryComponent")
	var target:InventoryComponent = customer.get_node("InventoryComponent")
	_item("sword", source)
	var barter := _trade(source, target)
	barter.current_transaction.buying = ["sword"]
	var reentrant:Array = []
	target.added_to_inventory.connect(func(_id): reentrant.append(barter.accept_barter(1, 1, &"gold")))
	assert_true(barter.accept_barter(1, 1, &"gold"))
	assert_eq(reentrant, [false])
	assert_eq(source.currencies[&"gold"], 110)
	assert_eq(target.currencies[&"gold"], 90)
	assert_null(barter.current_transaction)

func test_negative_or_nonfinite_barter_modifiers_are_rejected() -> void:
	var vendor := _actor("vendor")
	var customer := _actor("customer")
	var barter := _trade(vendor.get_node("InventoryComponent"), customer.get_node("InventoryComponent"))
	assert_false(barter.accept_barter(-1, 1, &"gold"))
	assert_false(barter.accept_barter(1, NAN, &"gold"))

func test_malformed_recipe_cannot_create_free_output_from_negative_ingredients() -> void:
	var actor := _actor("crafter")
	var recipe := SKRecipe.new()
	recipe.id = &"broken"
	recipe.output_item = &"sword"
	recipe.ingredients[&"iron"] = -2
	assert_has(recipe.validate(), "invalid_ingredient")
	assert_false(recipe.can_craft(actor.get_node("InventoryComponent")))
