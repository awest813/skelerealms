class_name SKCraftingStation
extends Node
## Abstract base class for crafting stations.
##
## Attach to any scene node (a world object, NPC, etc.) to give it crafting
## capability. Register [SKRecipe] resources in [member recipes], then call
## [method craft] from your game's interaction handler.
##
## Override [method _on_craft_success] and [method _on_craft_fail] for
## game-specific feedback (animations, sounds, UI popups, etc.).
##
## ## Minimal setup
## 1. Add a node that extends [SKCraftingStation] to your crafting table scene.
## 2. Assign [SKRecipe] resources to [member recipes].
## 3. In your interaction code call [code]station.craft(recipe_id, crafter_entity)[/code].
##
## ## Extending
## ```gdscript
## class_name MyForge
## extends SKCraftingStation
##
## func _on_craft_success(recipe: SKRecipe, crafter: SKEntity) -> void:
##     $AnimationPlayer.play("forge_spark")
##     SoundManager.play_at("anvil_clang", global_position)
## ```


## All recipes available at this station.
@export var recipes: Array[SKRecipe] = []

## Emitted when a craft succeeds. [param crafter] is the entity that performed it.
signal craft_succeeded(recipe: SKRecipe, crafter: SKEntity)
## Emitted when a craft fails (missing ingredients or skill).
signal craft_failed(recipe: SKRecipe, reason: StringName, crafter: SKEntity)


## Why [param crafter] cannot make [param recipe] right now, or &"" when
## it can. Reasons: no_inventory, invalid_output, skill_too_low,
## missing_perk, missing_tools, missing_ingredients, insufficient_funds,
## no_entity_manager, unknown_output.
func check_recipe(recipe: SKRecipe, crafter: SKEntity) -> StringName:
	if recipe == null or crafter == null:
		return &"unknown_recipe"
	var inventory := crafter.get_node_or_null(^"InventoryComponent") as InventoryComponent
	if not inventory:
		return &"no_inventory"
	if recipe.output_item == &"" or recipe.output_count <= 0 or not recipe.validate().is_empty():
		return &"invalid_output"
	var skill_component := crafter.get_node_or_null("SkillsComponent") as SKEntityComponent
	if skill_component == null:
		skill_component = crafter.get_node_or_null("AttributesComponent") as SKEntityComponent
	if recipe.required_skill != &"" and not recipe.meets_skill_requirement(skill_component):
		return &"skill_too_low"
	if recipe.required_perk != &"" and not PerkSystem.entity_has_perk(crafter, recipe.required_perk):
		return &"missing_perk"
	for tool_id in recipe.required_tools:
		if inventory.count_stack(tool_id) <= 0 and inventory.get_items_of_form(str(tool_id)).is_empty():
			return &"missing_tools"
	for form_id: StringName in recipe.ingredients:
		if inventory.count_stack(form_id) + inventory.get_spendable_items_of_form(form_id).size() < int(recipe.ingredients[form_id]):
			return &"missing_ingredients"
	if recipe.money_cost > 0 and int(inventory.currencies.get(recipe.currency, 0)) < recipe.money_cost:
		return &"insufficient_funds"
	if not recipe.output_as_stack:
		if not SKEntityManager.instance:
			return &"no_entity_manager"
		if SKEntityManager.instance.get_disk_data_for_entity(recipe.output_item).is_empty():
			return &"unknown_output"
	return &""


## Attempt to craft [param recipe_id]. Returns [code]true[/code] on success.
## [param crafter] must have an [InventoryComponent].
## The craft is transactional: ingredients are only consumed after the output
## is validated, and any failure rolls back so materials are never lost.
## Failures emit [signal craft_failed] with a reason from
## [method check_recipe], or inventory_full / output_failed.
func craft(recipe_id: StringName, crafter: SKEntity) -> bool:
	var recipe := get_recipe(recipe_id)
	if not recipe:
		push_warning("SKCraftingStation: recipe '%s' not found." % recipe_id)
		return false
	var reason := check_recipe(recipe, crafter)
	if reason != &"":
		craft_failed.emit(recipe, reason, crafter)
		if reason != &"no_inventory":
			_on_craft_fail(recipe, crafter)
		return false
	var inventory := crafter.get_node_or_null(^"InventoryComponent") as InventoryComponent

	# Consume ingredients, remembering what was taken so we can roll back.
	var consumed := _consume_ingredients(recipe, inventory)
	if not _consumed_all(recipe, consumed, inventory):
		_rollback_consumed(consumed, inventory)
		_fail(recipe, &"missing_ingredients", crafter)
		return false

	# Deliver the output.
	var delivered: Array[StringName] = []
	var stacked := 0
	var failure := &""
	if recipe.output_as_stack:
		stacked = inventory.add_stack(recipe.output_item, recipe.output_count)
		if stacked < recipe.output_count:
			failure = &"inventory_full"
	else:
		for i in recipe.output_count:
			var new_id: StringName = SKEntityManager.instance.create_entity(recipe.output_item)
			if new_id == &"":
				failure = &"output_failed"
				break
			if not inventory.add_to_inventory(new_id):
				var item := ItemComponent.get_item_component(new_id)
				failure = &"inventory_full" if item and not inventory.can_carry_weight(item.weight) else &"output_failed"
				SKEntityManager.instance.remove_entity(new_id)
				break
			delivered.append(new_id)

	if failure == &"" and recipe.money_cost > 0 and not inventory.remove_money(recipe.money_cost, recipe.currency):
		failure = &"insufficient_funds"

	if failure != &"":
		# Roll back: remove partial outputs and restore every ingredient.
		if stacked > 0:
			inventory.remove_stack(recipe.output_item, stacked)
		for id in delivered:
			inventory.remove_from_inventory(id)
			SKEntityManager.instance.remove_entity(id)
		_rollback_consumed(consumed, inventory)
		_fail(recipe, failure, crafter)
		return false

	# Consumed ingredients are gone, not merely detached. Leaving them in the
	# manager would let them re-enter the scene and persist as orphan entities.
	if SKEntityManager.instance:
		for ref_id in consumed.refs:
			SKEntityManager.instance.remove_entity(StringName(ref_id))

	# Practice makes perfect.
	var xp_skill := recipe.xp_target_skill()
	var skills := crafter.get_node_or_null(^"SkillsComponent") as SkillsComponent
	if recipe.skill_xp > 0 and xp_skill != &"" and skills and skills.skills.has(xp_skill):
		skills.add_skill_xp(xp_skill, recipe.skill_xp)

	craft_succeeded.emit(recipe, crafter)
	_on_craft_success(recipe, crafter)
	return true


## Craft [param recipe_id] up to [param times] times, stopping at the first
## failure. Returns how many crafts succeeded.
func craft_many(recipe_id: StringName, crafter: SKEntity, times: int) -> int:
	var made := 0
	for i in maxi(times, 0):
		if not craft(recipe_id, crafter):
			break
		made += 1
	return made


## How many times [param crafter] could make [param recipe_id] now (0 when
## a skill, perk or other requirement fails).
func max_craftable(recipe_id: StringName, crafter: SKEntity) -> int:
	var recipe := get_recipe(recipe_id)
	if recipe == null or check_recipe(recipe, crafter) != &"":
		return 0
	return recipe.max_craftable(crafter.get_node_or_null(^"InventoryComponent") as InventoryComponent)


func _fail(recipe: SKRecipe, reason: StringName, crafter: SKEntity) -> void:
	craft_failed.emit(recipe, reason, crafter)
	_on_craft_fail(recipe, crafter)


## Return all recipes the crafter can currently make.
func get_available_recipes(crafter: SKEntity) -> Array[SKRecipe]:
	var available: Array[SKRecipe] = []
	for r in recipes:
		if check_recipe(r, crafter) == &"":
			available.append(r)
	return available


## Return a recipe by id, or null.
func get_recipe(recipe_id: StringName) -> SKRecipe:
	for r in recipes:
		if r.id == recipe_id:
			return r
	return null


## Called after a successful craft. Override for effects.
func _on_craft_success(_recipe: SKRecipe, _crafter: SKEntity) -> void:
	pass


## Called after a failed craft. Override for effects.
func _on_craft_fail(_recipe: SKRecipe, _crafter: SKEntity) -> void:
	pass


## Remove the recipe's ingredients from [param inventory]: quantity stacks
## first, then item entities (never quest items, unequipped before
## equipped). Returns {refs: Array[String], stacks: {form_id: count}} for
## rollback.
func _consume_ingredients(recipe: SKRecipe, inventory: InventoryComponent) -> Dictionary:
	var removed: Array[String] = []
	var from_stacks: Dictionary = {}
	for form_id: StringName in recipe.ingredients:
		var needed: int = recipe.ingredients[form_id]
		var taken := inventory.remove_stack(form_id, needed)
		if taken > 0:
			from_stacks[form_id] = taken
		needed -= taken
		if needed <= 0:
			continue
		var refs := inventory.get_spendable_items_of_form(form_id)
		for i in mini(needed, refs.size()):
			if inventory.remove_from_inventory(refs[i]):
				removed.append(str(refs[i]))
	return {"refs": removed, "stacks": from_stacks}


## Whether every ingredient quantity was actually consumed.
func _consumed_all(recipe: SKRecipe, consumed: Dictionary, _inventory: InventoryComponent = null) -> bool:
	for form_id: StringName in recipe.ingredients:
		var needed: int = recipe.ingredients[form_id]
		var found: int = int(consumed.stacks.get(form_id, 0))
		for ref_id in consumed.refs:
			var entity := SKEntityManager.instance.get_entity(StringName(ref_id)) if SKEntityManager.instance else null
			if entity and entity.form_id == form_id:
				found += 1
		if found < needed:
			return false
	return true


## Return consumed ingredients to the inventory after a failed craft.
## Ingredient entities still exist (only their inventory slot was removed),
## so re-adding the same RefIDs fully restores the prior state.
func _rollback_consumed(consumed: Dictionary, inventory: InventoryComponent) -> void:
	for form_id in consumed.stacks:
		inventory.stacks[form_id] = inventory.count_stack(form_id) + int(consumed.stacks[form_id])
		inventory.stack_changed.emit(form_id, inventory.stacks[form_id])
	for ref_id in consumed.refs:
		inventory.add_to_inventory(ref_id)
