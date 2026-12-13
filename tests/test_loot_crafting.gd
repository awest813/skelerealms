## Loot tables, corpse looting, chest restocks and crafting.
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


class _NamedComponent extends SKEntityComponent:
	func _init(component_name: String) -> void:
		name = component_name


var _manager: SKEntityManager
var _owned_perks: Array[StringName] = []
var _saved_time: Dictionary = {}


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	SKLootTable.rng = null
	_saved_time = GameInfo.world_time.duplicate()


func after_each() -> void:
	SKLootTable.rng = null
	for pid in _owned_perks:
		PerkSystem.unregister_perk(pid)
	_owned_perks.clear()
	for k in _saved_time:
		GameInfo.world_time[k] = _saved_time[k]


func _entity(id: String) -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	e.world = &"w"
	_manager._add_entity_raw(e)
	return e


func _holder(id: String) -> InventoryComponent:
	var inv := InventoryComponent.new()
	_entity(id).add_child(inv)
	return inv


func _item(id: String, form: StringName, weight := 0.0) -> ItemComponent:
	var e := _entity(id)
	e.form_id = form
	var ic := ItemComponent.new()
	ic.weight = weight
	e.add_child(ic)
	ic.set_process(false)
	return ic


func _table(entries: Array) -> SKLootTable:
	var t := SKLootTable.new()
	for entry in entries:
		t.add_child(entry)
	autofree(t)
	return t


func _stack(form: StringName, lo: int, hi: int, chance := 1.0) -> SKLTStack:
	var s := SKLTStack.new()
	s.form_id = form
	s.amount_min = lo
	s.amount_max = hi
	s.chance = chance
	return s


func _money(amount: int) -> SKLTCurrency:
	var c := SKLTCurrency.new()
	c.currency = &"gold"
	c.amount_min = amount
	c.amount_max = amount
	return c


func _ammo(kind: StringName, amount: int) -> SKLTAmmo:
	var a := SKLTAmmo.new()
	a.ammo_type = kind
	a.amount_min = amount
	a.amount_max = amount
	return a


# ── Loot tables ──────────────────────────────────────────────────────────


func test_code_built_tables_roll_stacks_ammo_and_money() -> void:
	var table := _table([_stack(&"herb", 2, 2), _ammo(&"arrow", 10), _money(7)])
	var res := table.resolve()
	assert_eq(res.stacks, {&"herb": 2}, "Entries added outside the tree still roll.")
	assert_eq(res.ammo, {&"arrow": 10})
	assert_eq(res.currencies, {&"gold": 7})
	var inv := _holder("pouch")
	inv.add_loot(res)
	assert_eq(inv.count_stack(&"herb"), 2)
	assert_eq(inv.count_ammo(&"arrow"), 10)
	assert_eq(inv.currencies.get(&"gold", 0), 7)


func test_seeded_rolls_repeat() -> void:
	var table := _table([_stack(&"ore", 1, 50), _stack(&"gem", 1, 1, 0.5)])
	SKLootTable.rng = RandomNumberGenerator.new()
	SKLootTable.rng.seed = 1234
	var first := table.resolve()
	SKLootTable.rng.seed = 1234
	assert_eq(table.resolve(), first, "Same seed, same loot.")


func test_x_of_items_is_random_and_capped() -> void:
	var inner := SKLootTable.new()
	for form in [&"a", &"b", &"c", &"d"]:
		inner.add_child(_stack(form, 1, 1))
	var xof := SKLTXOfItem.new()
	xof.x_min = 2
	xof.x_max = 2
	xof.add_child(inner)
	var table := _table([xof])
	SKLootTable.rng = RandomNumberGenerator.new()
	SKLootTable.rng.seed = 99
	var seen := {}
	for i in 40:
		var res := table.resolve()
		assert_eq((res.stacks as Dictionary).size(), 2, "Exactly X distinct entries.")
		for form in res.stacks:
			seen[form] = true
	assert_eq(seen.size(), 4, "Every entry gets picked sometimes, not just the first X.")


func test_x_of_items_skips_entries_that_roll_nothing() -> void:
	var inner := SKLootTable.new()
	inner.add_child(_stack(&"never", 1, 1, 0.0))
	inner.add_child(_stack(&"always", 1, 1))
	var xof := SKLTXOfItem.new()
	xof.x_min = 1
	xof.add_child(inner)
	assert_eq(_table([xof]).resolve().stacks, {&"always": 1}, "An empty roll does not use up a pick.")


func test_condition_helpers() -> void:
	var player := _entity("Player")
	player.add_child(_NamedComponent.new("PlayerComponent"))
	var skills := SkillsComponent.new()
	skills.level = 7
	player.add_child(skills)
	var inner := SKLootTable.new()
	inner.add_child(_money(50))
	var gate := SKLTOnCondition.new()
	gate.condition = "player_level() >= 5 and not has_perk(\"nope\")"
	gate.add_child(inner)
	var table := _table([gate])
	assert_eq(table.resolve().currencies, {&"gold": 50})
	skills.level = 3
	assert_eq(table.resolve().currencies, {}, "Condition false: nothing.")


func test_validate_reports_authoring_problems() -> void:
	var bad := SKLTCurrency.new()
	bad.name = "coins"
	bad.amount_min = 10
	bad.amount_max = 5
	var orphan := SKLTXOfItem.new()
	orphan.name = "pick"
	var issues := _table([bad, orphan]).validate()
	assert_true(issues.any(func(i): return "no currency" in i))
	assert_true(issues.any(func(i): return "amount_max below amount_min" in i))
	assert_true(issues.any(func(i): return "needs an SKLootTable child" in i))
	assert_true(_table([]).validate().any(func(i): return "no entries" in i))


# ── Corpses ──────────────────────────────────────────────────────────────


func _corpse(id: String, mode := LootDropComponent.Mode.KEEP_ON_BODY) -> LootDropComponent:
	var e := _entity(id)
	var vitals := VitalsComponent.new()
	e.add_child(vitals)
	vitals.set_physics_process(false)
	e.add_child(InventoryComponent.new())
	var interactive := InteractiveComponent.new()
	e.add_child(interactive)
	var loot := LootDropComponent.new()
	loot.mode = mode
	loot.add_child(SKLootTable.new())
	e.add_child(loot)
	loot._entity_ready()
	return loot


func test_keep_on_body_rolls_into_the_corpse() -> void:
	var loot := _corpse("bandit")
	var table := loot.get_child(0) as SKLootTable
	table.add_child(_stack(&"bandage", 2, 2))
	table.add_child(_money(12))
	var inv := loot.parent_entity.get_node("InventoryComponent") as InventoryComponent
	inv.add_to_inventory(_item("bandit_knife", &"knife").parent_entity.name)
	assert_false(loot.is_lootable(), "Not while alive.")
	assert_eq(loot.take_all(&"hero").items.size(), 0, "No robbing the living.")
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	assert_true(loot.was_dropped())
	assert_true(loot.is_lootable())
	var contents := loot.get_loot()
	assert_eq(contents.items, [&"bandit_knife"] as Array[StringName], "Carried gear stays on the body.")
	assert_eq(contents.stacks, {&"bandage": 2})
	assert_eq(contents.currencies, {&"gold": 12})
	var interactive := loot.parent_entity.get_node("InteractiveComponent") as InteractiveComponent
	assert_eq(interactive.interact_verb, "SEARCH")


func test_take_item_take_all_and_signals() -> void:
	var loot := _corpse("guard")
	var inv := loot.parent_entity.get_node("InventoryComponent") as InventoryComponent
	inv.add_to_inventory(_item("guard_helm", &"helm").parent_entity.name)
	inv.add_to_inventory(_item("guard_key", &"key").parent_entity.name)
	inv.add_ammo(&"bolt", 6)
	inv.add_money(4, &"gold")
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	var hero := _holder("hero")
	watch_signals(loot)
	assert_true(loot.take_item(&"guard_key", &"hero"))
	assert_true(hero.has_item("guard_key"))
	assert_false(loot.take_item(&"guard_key", &"hero"), "Already taken.")
	var taken := loot.take_all(&"hero")
	assert_eq(taken.items, [&"guard_helm"] as Array[StringName])
	assert_eq(taken.ammo, {&"bolt": 6})
	assert_eq(taken.currencies, {&"gold": 4})
	assert_signal_emit_count(loot, "looted", 2)
	assert_signal_emitted(loot, "emptied")
	assert_true(loot.is_empty())
	assert_false(loot.is_lootable())
	assert_false((loot.parent_entity.get_node("InteractiveComponent") as InteractiveComponent).interactible, "Empty corpses stop offering SEARCH.")
	assert_eq(hero.count_ammo(&"bolt"), 6)
	assert_eq(hero.currencies.get(&"gold", 0), 4)


func test_take_all_leaves_what_does_not_fit() -> void:
	var loot := _corpse("ogre")
	var inv := loot.parent_entity.get_node("InventoryComponent") as InventoryComponent
	inv.add_to_inventory(_item("ogre_club", &"club", 40.0).parent_entity.name)
	inv.add_to_inventory(_item("ogre_ring", &"ring", 0.1).parent_entity.name)
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	var hero := _holder("weakling")
	hero.max_weight = 5.0
	hero.refuse_when_full = true
	var taken := loot.take_all(&"weakling")
	assert_eq(taken.items, [&"ogre_ring"] as Array[StringName])
	assert_true(inv.has_item("ogre_club"), "Too heavy: stays on the body.")
	assert_true(loot.is_lootable())


func test_interacting_with_a_corpse() -> void:
	var loot := _corpse("thug")
	var inv := loot.parent_entity.get_node("InventoryComponent") as InventoryComponent
	inv.add_money(3, &"gold")
	_holder("hero")
	var interactive := loot.parent_entity.get_node("InteractiveComponent") as InteractiveComponent
	watch_signals(loot)
	interactive.interact("hero")
	assert_signal_not_emitted(loot, "loot_requested", "Living actors are not searched.")
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	interactive.interact("hero")
	assert_signal_emitted_with_parameters(loot, "loot_requested", [&"hero"])
	loot.take_all_on_interact = true
	interactive.interact("hero")
	assert_true(loot.is_empty(), "Quick loot takes everything.")


func test_drop_mode_keeps_money_stacks_and_ammo_on_the_body() -> void:
	var loot := _corpse("wolf", LootDropComponent.Mode.DROP_TO_GROUND)
	var table := loot.get_child(0) as SKLootTable
	table.add_child(_stack(&"pelt", 1, 1))
	table.add_child(_ammo(&"arrow", 3))
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	assert_eq(loot.get_loot().stacks, {&"pelt": 1})
	assert_eq(loot.get_loot().ammo, {&"arrow": 3})


func test_corpse_state_survives_save_load() -> void:
	var loot := _corpse("saved")
	(loot.parent_entity.get_node("InventoryComponent") as InventoryComponent).add_money(9, &"gold")
	(loot.parent_entity.get_node("VitalsComponent") as VitalsComponent).set_health(0)
	var data := loot.save()
	loot.load_data(data)
	await get_tree().process_frame
	assert_true(loot.was_dropped(), "No re-roll after a load.")
	assert_true(loot.is_lootable())


# ── Chests ───────────────────────────────────────────────────────────────


func test_chest_restocks_after_being_looted() -> void:
	var e := _entity("crate")
	var inv := InventoryComponent.new()
	e.add_child(inv)
	var chest := ChestComponent.new()
	chest.reset_time_minutes = 60
	chest.owner_id = &"innkeeper"
	e.add_child(chest)
	chest.loot_table = _table([_money(5)])
	chest.reroll()
	assert_eq(chest.looted_at_minute, -1, "Rolling is not looting.")
	assert_false(chest.is_due_for_restock())
	var hero := _holder("hero")
	inv.transfer_money_to(hero, 5, &"gold")
	assert_true(chest.looted_at_minute >= 0, "Taking marks it looted.")
	assert_false(chest.is_due_for_restock(), "Not yet.")
	var restored := ChestComponent.new()
	e.add_child(restored)
	restored.load_data(chest.save())
	assert_eq(restored.looted_at_minute, chest.looted_at_minute, "The clock is saved.")
	restored.free()
	GameInfo.world_time[&"hour"] = GameInfo.hour + 2
	assert_true(chest.is_due_for_restock())
	watch_signals(chest)
	chest._check_should_restore()
	assert_signal_emitted(chest, "restocked")
	assert_eq(inv.currencies.get(&"gold", 0), 5)
	assert_eq(chest.looted_at_minute, -1)


# ── Crafting ─────────────────────────────────────────────────────────────


func _crafter(id: String) -> SKEntity:
	var e := _entity(id)
	e.add_child(InventoryComponent.new())
	var skills := SkillsComponent.new()
	skills.skills = {&"alchemy": 10} as Dictionary
	e.add_child(skills)
	return e


func _station(recipe: SKRecipe) -> SKCraftingStation:
	var station := SKCraftingStation.new()
	add_child_autofree(station)
	station.recipes.append(recipe)
	return station


func _potion_recipe() -> SKRecipe:
	var r := SKRecipe.new()
	r.id = &"potion"
	r.ingredients = {&"herb": 2} as Dictionary[StringName, int]
	r.output_item = &"potion"
	r.output_count = 3
	r.output_as_stack = true
	return r


func test_stack_output_tools_money_and_xp() -> void:
	var crafter := _crafter("alchemist")
	var inv := crafter.get_node("InventoryComponent") as InventoryComponent
	var recipe := _potion_recipe()
	recipe.required_tools = [&"alembic"] as Array[StringName]
	recipe.money_cost = 2
	recipe.currency = &"gold"
	recipe.required_skill = &"alchemy"
	recipe.skill_xp = 30
	var station := _station(recipe)
	inv.add_stack(&"herb", 5)
	assert_eq(station.check_recipe(recipe, crafter), &"missing_tools")
	inv.add_stack(&"alembic", 1)
	assert_eq(station.check_recipe(recipe, crafter), &"insufficient_funds")
	inv.add_money(5, &"gold")
	assert_eq(station.max_craftable(&"potion", crafter), 2, "Herbs allow 2, money allows 2.")
	assert_true(station.craft(&"potion", crafter))
	assert_eq(inv.count_stack(&"potion"), 3, "Stack outputs need no entity template.")
	assert_eq(inv.count_stack(&"alembic"), 1, "Tools are not consumed.")
	assert_eq(inv.count_stack(&"herb"), 3)
	assert_eq(inv.currencies[&"gold"], 3)
	var skills := crafter.get_node("SkillsComponent") as SkillsComponent
	assert_eq(int(skills.skill_xp.get(&"alchemy", 0)), 30, "Crafting trains the skill.")
	assert_eq(station.craft_many(&"potion", crafter, 5), 1, "Stops when materials or money run out.")
	assert_eq(inv.count_stack(&"potion"), 6)


func test_perk_requirement_and_reasons() -> void:
	var crafter := _crafter("novice")
	crafter.add_child(PerkComponent.new())
	var inv := crafter.get_node("InventoryComponent") as InventoryComponent
	inv.add_stack(&"herb", 2)
	var recipe := _potion_recipe()
	recipe.required_perk = &"master_brewer"
	var station := _station(recipe)
	watch_signals(station)
	assert_false(station.craft(&"potion", crafter))
	assert_signal_emitted_with_parameters(station, "craft_failed", [recipe, &"missing_perk", crafter])
	var p := Perk.new()
	p.id = &"master_brewer"
	PerkSystem.register_perk(p)
	_owned_perks.append(p.id)
	PerkSystem.grant_free(crafter, &"master_brewer")
	assert_eq(station.get_available_recipes(crafter), [recipe] as Array[SKRecipe])
	assert_true(station.craft(&"potion", crafter))


func test_full_inventory_rolls_back_stack_output() -> void:
	var crafter := _crafter("overloaded")
	var inv := crafter.get_node("InventoryComponent") as InventoryComponent
	inv.max_weight = 1.0
	inv.refuse_when_full = true
	inv.stack_weight = {&"potion": 0.5} as Dictionary[StringName, float]
	inv.add_stack(&"herb", 2)
	var station := _station(_potion_recipe())
	watch_signals(station)
	assert_false(station.craft(&"potion", crafter))
	assert_signal_emitted_with_parameters(station, "craft_failed", [station.recipes[0], &"inventory_full", crafter])
	assert_eq(inv.count_stack(&"herb"), 2, "Ingredients come back.")
	assert_eq(inv.count_stack(&"potion"), 0, "No partial output.")


func test_recipe_validation() -> void:
	var r := _potion_recipe()
	r.money_cost = -1
	r.required_tools = [&"herb"] as Array[StringName]
	var issues := r.validate()
	assert_true(issues.has("negative_money_cost"))
	assert_true(issues.has("tool_is_ingredient"))
