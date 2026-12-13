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


## Attempt to craft [param recipe_id]. Returns [code]true[/code] on success.
## [param crafter] must have an [InventoryComponent].
## The craft is transactional: ingredients are only consumed after the output
## is validated, and any failure rolls back so materials are never lost.
func craft(recipe_id: StringName, crafter: SKEntity) -> bool:
	var recipe := get_recipe(recipe_id)
	if not recipe:
		push_warning("SKCraftingStation: recipe '%s' not found." % recipe_id)
		return false

	var inventory := crafter.get_component("InventoryComponent") as InventoryComponent
	if not inventory:
		craft_failed.emit(recipe, &"no_inventory", crafter)
		return false

	# Skill check
	var skill_component := crafter.get_node_or_null("SkillsComponent") as SKEntityComponent
	if skill_component == null:
		skill_component = crafter.get_node_or_null("AttributesComponent") as SKEntityComponent
	if recipe.required_skill != &"" and not recipe.meets_skill_requirement(skill_component):
		craft_failed.emit(recipe, &"skill_too_low", crafter)
		_on_craft_fail(recipe, crafter)
		return false

	# Ingredient check
	if not recipe.can_craft(inventory):
		craft_failed.emit(recipe, &"missing_ingredients", crafter)
		_on_craft_fail(recipe, crafter)
		return false

	# Validate the output BEFORE consuming anything.
	if not SKEntityManager.instance:
		craft_failed.emit(recipe, &"no_entity_manager", crafter)
		_on_craft_fail(recipe, crafter)
		return false
	if recipe.output_item == &"" or recipe.output_count <= 0:
		craft_failed.emit(recipe, &"invalid_output", crafter)
		_on_craft_fail(recipe, crafter)
		return false
	if SKEntityManager.instance.get_disk_data_for_entity(recipe.output_item).is_empty():
		craft_failed.emit(recipe, &"unknown_output", crafter)
		_on_craft_fail(recipe, crafter)
		return false

	# Consume ingredients, remembering what was taken so we can roll back.
	var consumed := _consume_ingredients(recipe, inventory)
	if not _consumed_all(recipe, consumed, inventory):
		_rollback_consumed(consumed, inventory)
		craft_failed.emit(recipe, &"missing_ingredients", crafter)
		_on_craft_fail(recipe, crafter)
		return false

	# Spawn output items and add to crafter's inventory.
	var delivered: Array[StringName] = []
	var ok := true
	for i in recipe.output_count:
		var new_id: StringName = SKEntityManager.instance.create_entity(recipe.output_item)
		if new_id == &"":
			ok = false
			break
		if not inventory.add_to_inventory(new_id):
			SKEntityManager.instance.remove_entity(new_id)
			ok = false
			break
		delivered.append(new_id)

	if not ok:
		# Roll back: remove partial outputs and restore every ingredient.
		for id in delivered:
			inventory.remove_from_inventory(id)
			SKEntityManager.instance.remove_entity(id)
		_rollback_consumed(consumed, inventory)
		craft_failed.emit(recipe, &"output_failed", crafter)
		_on_craft_fail(recipe, crafter)
		return false

	# Consumed ingredients are gone, not merely detached. Leaving them in the
	# manager would let them re-enter the scene and persist as orphan entities.
	if SKEntityManager.instance:
		for ref_id in consumed.refs:
			SKEntityManager.instance.remove_entity(StringName(ref_id))

	craft_succeeded.emit(recipe, crafter)
	_on_craft_success(recipe, crafter)
	return true


## Return all recipes the crafter can currently make.
func get_available_recipes(crafter: SKEntity) -> Array[SKRecipe]:
	var inventory := crafter.get_component("InventoryComponent") as InventoryComponent
	var skill_component := crafter.get_node_or_null("SkillsComponent") as SKEntityComponent
	if skill_component == null:
		skill_component = crafter.get_node_or_null("AttributesComponent") as SKEntityComponent
	var available: Array[SKRecipe] = []
	for r in recipes:
		if inventory and r.can_craft(inventory):
			if r.required_skill != &"" and not r.meets_skill_requirement(skill_component):
				continue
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
