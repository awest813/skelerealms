## Inventory polish: weight/encumbrance, quantity stacks, quest-item
## protection, crafting ingredient selection, loot currency merging, saves.
## Run with the GUT framework (https://github.com/bitwes/Gut).
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _FixedLoot extends SKLootTable:
	var gold := 0
	func resolve() -> Dictionary:
		var items: Array[PackedScene] = []
		var entities: Array[StringName] = []
		return {&"items": items, &"currencies": {&"gold": gold}, &"entities": entities}


var _manager: SKEntityManager
var _owned_perks: Array[StringName] = []


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)


func after_each() -> void:
	for pid in _owned_perks:
		PerkSystem.unregister_perk(pid)
	_owned_perks.clear()


func _entity(id: String) -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	e.world = &"w"
	_manager._add_entity_raw(e)
	return e


func _holder(id: String) -> InventoryComponent:
	var e := _entity(id)
	var inv := InventoryComponent.new()
	e.add_child(inv)
	return inv


func _item(id: String, form: StringName = &"junk", weight := 0.0, quest := false) -> ItemComponent:
	var e := _entity(id)
	e.form_id = form
	var ic := ItemComponent.new()
	ic.weight = weight
	ic.quest_item = quest
	e.add_child(ic)
	ic.set_process(false)
	return ic


# ── Weight ───────────────────────────────────────────────────────────────


func test_total_weight_counts_items_ammo_and_stacks() -> void:
	var inv := _holder("mule")
	inv.ammo_weight = {&"556": 0.01} as Dictionary[StringName, float]
	inv.stack_weight = {&"iron": 1.0} as Dictionary[StringName, float]
	assert_true(inv.add_to_inventory(_item("sword", &"sword", 12.0).parent_entity.name))
	inv.add_ammo(&"556", 100)
	inv.add_stack(&"iron", 3)
	assert_almost_eq(inv.get_total_weight(), 16.0, 0.001)
	inv.remove_from_inventory("sword")
	assert_almost_eq(inv.get_total_weight(), 4.0, 0.001, "Removed items stop counting.")


func test_encumbrance_signal_and_perk_capacity() -> void:
	var inv := _holder("packer")
	inv.max_weight = 10.0
	watch_signals(inv)
	inv.add_to_inventory(_item("anvil", &"anvil", 15.0).parent_entity.name)
	assert_true(inv.is_overencumbered(), "Accepted by default, but overencumbered.")
	assert_signal_emitted_with_parameters(inv, "encumbrance_changed", [true])
	inv.parent_entity.add_child(PerkComponent.new())
	var p := Perk.new()
	p.id = &"strong_back"
	var fx := PerkEffect.new()
	fx.type = "stat_add"
	fx.stat = &"carry_weight"
	fx.amount = 10.0
	p.effects.append(fx)
	PerkSystem.register_perk(p)
	_owned_perks.append(p.id)
	PerkSystem.grant_free(inv.parent_entity, &"strong_back")
	assert_eq(inv.get_max_weight(), 20.0)
	assert_false(inv.is_overencumbered(), "The perk lifts the limit.")
	inv.remove_from_inventory("anvil")
	assert_signal_emitted_with_parameters(inv, "encumbrance_changed", [false])


func test_refuse_when_full() -> void:
	var inv := _holder("strict")
	inv.max_weight = 10.0
	inv.refuse_when_full = true
	inv.ammo_weight = {&"bolt": 0.5} as Dictionary[StringName, float]
	inv.stack_weight = {&"ore": 3.0} as Dictionary[StringName, float]
	assert_true(inv.add_to_inventory(_item("helm", &"helm", 6.0).parent_entity.name))
	assert_false(inv.add_to_inventory(_item("plate", &"plate", 6.0).parent_entity.name), "Too heavy.")
	assert_eq(inv.add_stack(&"ore", 5), 1, "Only what fits.")
	assert_eq(inv.add_ammo(&"bolt", 10), 2)
	assert_almost_eq(inv.get_total_weight(), 10.0, 0.001)
	assert_true(inv.add_to_inventory(_item("feather", &"feather", 0.0).parent_entity.name), "Weightless items always fit.")


func test_refused_world_pickup_stays_put() -> void:
	var inv := _holder("picker")
	inv.max_weight = 1.0
	inv.refuse_when_full = true
	var boulder := _item("boulder", &"boulder", 50.0)
	boulder.parent_entity.position = Vector3(3, 0, 3)
	assert_false(boulder.move_to_inventory(&"picker"))
	assert_false(boulder.in_inventory, "Still on the ground.")
	assert_eq(boulder.parent_entity.position, Vector3(3, 0, 3), "Not moved.")
	var pebble := _item("pebble", &"pebble", 0.5)
	assert_true(pebble.move_to_inventory(&"picker"))
	assert_true(pebble.move_to_inventory(&"picker"), "Already there.")
	var other := _holder("other")
	assert_true(pebble.move_to_inventory(&"other"), "Moves between inventories.")
	assert_false(inv.has_item("pebble"))
	assert_true(other.has_item("pebble"))
	assert_eq(pebble.contained_inventory, &"other")


# ── Stacks ───────────────────────────────────────────────────────────────


func test_stacks_add_remove_transfer_and_count() -> void:
	var inv := _holder("stacker")
	var other := _holder("receiver")
	watch_signals(inv)
	assert_eq(inv.add_stack(&"herb", 5), 5)
	assert_signal_emitted_with_parameters(inv, "stack_changed", [&"herb", 5])
	inv.add_to_inventory(_item("herb_entity", &"herb").parent_entity.name)
	assert_eq(inv.count_item_by_data("herb"), 6, "Stacks and entities both count.")
	assert_eq(inv.remove_stack(&"herb", 9), 5, "Never more than the stack.")
	assert_eq(inv.count_stack(&"herb"), 0)
	inv.add_stack(&"herb", 4)
	assert_false(inv.transfer_stack_to(other, &"herb", 5), "Overdraft refused.")
	assert_true(inv.transfer_stack_to(other, &"herb", 3))
	assert_eq(inv.count_stack(&"herb"), 1)
	assert_eq(other.count_stack(&"herb"), 3)
	other.max_weight = 1.0
	other.refuse_when_full = true
	other.stack_weight = {&"herb": 1.0} as Dictionary[StringName, float]
	assert_false(inv.transfer_stack_to(other, &"herb", 1), "A full receiver refuses.")
	assert_eq(inv.count_stack(&"herb"), 1, "Nothing is lost.")
	assert_eq(other.count_stack(&"herb"), 3)


func test_save_load_survives_json() -> void:
	var inv := _holder("saver")
	inv.add_money(25, &"gold")
	inv.add_stack(&"bandage", 3)
	inv.add_ammo(&"arrow", 12)
	var data := JSON.parse_string(JSON.stringify(inv.save())) as Dictionary
	var copy := _holder("loader")
	copy.load_data(data)
	assert_eq(copy.currencies.get(&"gold", 0), 25, "Float currencies load.")
	assert_true(copy.currencies[&"gold"] is int)
	assert_eq(copy.count_stack(&"bandage"), 3)
	assert_eq(copy.count_ammo(&"arrow"), 12)


func test_loot_tables_add_to_existing_money() -> void:
	var inv := _holder("looter")
	inv.add_money(3, &"gold")
	var table := _FixedLoot.new()
	table.gold = 5
	inv.add_child(table)
	inv.on_generate()
	assert_eq(inv.currencies.get(&"gold", 0), 8, "Rolled money adds to what is there.")


# ── Quest items ──────────────────────────────────────────────────────────


func test_quest_items_resist_transfer_and_drop() -> void:
	var inv := _holder("hero")
	var other := _holder("thief")
	var amulet := _item("amulet", &"amulet", 0.0, true)
	inv.add_to_inventory("amulet")
	assert_true(inv.is_quest_item("amulet"))
	assert_false(inv.transfer_item_to(other, "amulet"), "Quest items stay.")
	amulet.drop()
	assert_true(inv.has_item("amulet"), "Dropping a quest item does nothing.")
	assert_true(inv.transfer_item_to(other, "amulet", true), "Scripts can force it.")
	assert_true(other.has_item("amulet"))


func test_chest_restock_keeps_quest_items_and_merges_money() -> void:
	var chest_entity := _entity("chest")
	var inv := InventoryComponent.new()
	chest_entity.add_child(inv)
	var chest := ChestComponent.new()
	var table := _FixedLoot.new()
	table.gold = 7
	chest_entity.add_child(chest)
	chest.loot_table = table
	inv.add_to_inventory(_item("letter", &"letter", 0.0, true).parent_entity.name)
	inv.add_to_inventory(_item("cup", &"cup").parent_entity.name)
	inv.add_stack(&"coal", 4)
	chest.clear()
	assert_true(inv.has_item("letter"), "Quest items survive a restock.")
	assert_false(inv.has_item("cup"))
	assert_eq(inv.count_stack(&"coal"), 0)
	chest.reroll()
	assert_eq(inv.currencies.get(&"gold", 0), 7)
	table.free()


# ── Crafting ─────────────────────────────────────────────────────────────


func _register_template(form: StringName, path: String) -> void:
	var root := SKEntity.new()
	root.name = str(form)
	root.form_id = form
	root.world = "w"
	root.unique = false
	var ic := ItemComponent.new()
	root.add_child(ic)
	ic.owner = root
	var scene := PackedScene.new()
	assert_eq(scene.pack(root), OK)
	ResourceSaver.save(scene, path)
	root.free()
	_manager.disk_assets[form] = path


func test_crafting_uses_stacks_and_spares_quest_and_worn_items() -> void:
	_register_template(&"nail", "user://inventory_polish_nail.tscn")
	var crafter := _entity("smith")
	var inv := InventoryComponent.new()
	crafter.add_child(inv)
	var equipment := EquipmentComponent.new()
	crafter.add_child(equipment)
	var recipe := SKRecipe.new()
	recipe.id = &"nails"
	recipe.ingredients = {&"iron": 3} as Dictionary[StringName, int]
	recipe.output_item = &"nail"
	var station := SKCraftingStation.new()
	add_child_autofree(station)
	station.recipes.append(recipe)
	inv.add_stack(&"iron", 1)
	inv.add_to_inventory(_item("iron_quest", &"iron", 0.0, true).parent_entity.name)
	var worn := _item("iron_worn", &"iron")
	var equip_data := EquippableDataComponent.new()
	equip_data.valid_slots = [&"hand"] as Array[StringName]
	worn.add_child(equip_data)
	inv.add_to_inventory("iron_worn")
	assert_true(equipment.equip(&"iron_worn", &"hand"))
	inv.add_to_inventory(_item("iron_loose", &"iron").parent_entity.name)
	assert_eq(inv.get_spendable_items_of_form(&"iron"), [&"iron_loose", &"iron_worn"] as Array[StringName], "Loose before worn; no quest items.")
	assert_true(recipe.can_craft(inv), "1 stacked + 2 spendable.")
	assert_true(station.craft(&"nails", crafter))
	assert_eq(inv.count_stack(&"iron"), 0, "The stack goes first.")
	assert_true(inv.has_item("iron_quest"), "Quest items are never ingredients.")
	assert_eq(inv.count_item_by_data("nail"), 1)
	assert_false(recipe.can_craft(inv), "Only the quest item is left.")


func test_crafting_rollback_restores_stacks() -> void:
	var crafter := _entity("failsmith")
	var inv := InventoryComponent.new()
	crafter.add_child(inv)
	var recipe := SKRecipe.new()
	recipe.id = &"ghost"
	recipe.ingredients = {&"iron": 2} as Dictionary[StringName, int]
	recipe.output_item = &"no_such_form"
	var station := SKCraftingStation.new()
	add_child_autofree(station)
	station.recipes.append(recipe)
	inv.add_stack(&"iron", 2)
	var consumed := station._consume_ingredients(recipe, inv)
	assert_eq(inv.count_stack(&"iron"), 0)
	station._rollback_consumed(consumed, inv)
	assert_eq(inv.count_stack(&"iron"), 2, "Rollback restores stacked units.")


# ── Queries and equipment helpers ────────────────────────────────────────


func test_sorting_categories_and_equipment_helpers() -> void:
	var inv := _holder("sorter")
	var equipment := EquipmentComponent.new()
	inv.parent_entity.add_child(equipment)
	var a := _item("a_item", &"a", 3.0)
	a.worth = 50
	a.category = &"weapon"
	var b := _item("b_item", &"b", 1.0)
	b.worth = 10
	b.category = &"aid"
	inv.add_to_inventory("a_item")
	inv.add_to_inventory("b_item")
	assert_eq(inv.get_items_sorted("worth"), [&"b_item", &"a_item"] as Array[StringName])
	assert_eq(inv.get_items_sorted("weight", true), [&"a_item", &"b_item"] as Array[StringName])
	assert_eq(inv.get_items_in_category(&"aid"), [&"b_item"] as Array[StringName])
	var data := EquippableDataComponent.new()
	data.valid_slots = [&"main"] as Array[StringName]
	a.add_child(data)
	assert_true(equipment.equip(&"a_item", &"main"))
	assert_true(equipment.is_equipped(&"a_item"))
	assert_eq(equipment.get_slot_of(&"a_item"), &"main")
	assert_eq(equipment.get_item_in_slot(&"main"), &"a_item")
	assert_eq(equipment.get_equipped_items(), {&"main": &"a_item"} as Dictionary[StringName, StringName])
	assert_true(inv.remove_from_inventory("a_item"))
	assert_false(equipment.is_equipped(&"a_item"), "Removing unequips.")
	assert_false(inv.remove_from_inventory("a_item"), "Already gone.")
