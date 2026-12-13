class_name SKRecipe
extends Resource
## Defines a single crafting recipe: required ingredients and the output item.
##
## Recipes are data-only resources. The crafting logic lives in [SKCraftingStation].
##
## ## Usage
## Create a [SKRecipe] `.tres` file and fill in the properties:
## ```
## id       = &"iron_sword"
## ingredients = { &"iron_ingot": 2, &"wood": 1 }
## output_item = &"iron_sword"
## output_count = 1
## required_skill = &"smithing"
## required_skill_level = 25
## ```


## Unique identifier for this recipe (e.g. &"iron_sword").
@export var id: StringName = &""

## Human-readable name for display in the crafting UI.
@export var display_name: String = ""

## Required ingredients. Keys are item [b]form IDs[/b] (StringName) —
## the template/type ID of the item (see [member SKEntity.form_id]);
## values are the required quantity (int).
@export var ingredients: Dictionary[StringName, int] = {}

## The entity reference ID of the item produced by this recipe.
@export var output_item: StringName = &""

## How many copies of [member output_item] are produced per craft.
@export var output_count: int = 1

## Optional: skill required to craft (e.g. &"smithing"). Empty = no skill required.
@export var required_skill: StringName = &""

## Minimum skill level required ([member required_skill] must be set).
@export var required_skill_level: int = 0

## Optional: gameplay tags for filtering in the UI (e.g. &"weapon", &"armor").
@export var tags: Array[StringName] = []

## Produce the output as a quantity stack ([method InventoryComponent.add_stack])
## instead of item entities: arrows, potions, ingots. The output needs no
## entity template.
@export var output_as_stack: bool = false
## Form ids the crafter must hold (as an item or stack) but does not use up:
## hammers, alembics, sewing kits.
@export var required_tools: Array[StringName] = []
## Perk the crafter must hold. Empty = none.
@export var required_perk: StringName = &""
## Money spent per craft, in [member currency].
@export var money_cost: int = 0
@export var currency: StringName = &"gold"
## Skill XP awarded per craft (to [member xp_skill], else
## [member required_skill]).
@export var skill_xp: int = 0
## Skill that receives [member skill_xp]. Empty uses [member required_skill].
@export var xp_skill: StringName = &""


## Return true if [param inventory] contains all required ingredients,
## tools and money.
func can_craft(inventory: InventoryComponent) -> bool:
	return max_craftable(inventory) > 0


## How many times the recipe can be made from [param inventory] (materials,
## tools and money only; skills and perks are checked by the station).
func max_craftable(inventory: InventoryComponent) -> int:
	if inventory == null or not validate().is_empty():
		return 0
	for tool_id in required_tools:
		if inventory.count_stack(tool_id) <= 0 and inventory.get_spendable_items_of_form(tool_id).is_empty() \
				and inventory.get_items_of_form(str(tool_id)).is_empty():
			return 0
	var best := 1 << 30
	for item_id: StringName in ingredients:
		var have := inventory.count_stack(item_id) + inventory.get_spendable_items_of_form(item_id).size()
		best = mini(best, have / maxi(int(ingredients[item_id]), 1))
	if money_cost > 0:
		best = mini(best, int(inventory.currencies.get(currency, 0)) / money_cost)
	return best if best < (1 << 30) else 1 << 16


## The skill that earns [member skill_xp].
func xp_target_skill() -> StringName:
	return xp_skill if xp_skill != &"" else required_skill


## Reject malformed recipes before any ingredients or outputs are changed.
func validate() -> Array[String]:
	var issues:Array[String] = []
	if id == &"": issues.append("missing_id")
	if output_item == &"" or output_count <= 0: issues.append("invalid_output")
	if required_skill_level < 0: issues.append("negative_skill_level")
	if money_cost < 0: issues.append("negative_money_cost")
	if money_cost > 0 and currency == &"": issues.append("missing_currency")
	if skill_xp < 0: issues.append("negative_skill_xp")
	for tool_id in required_tools:
		if tool_id == &"": issues.append("invalid_tool")
		elif ingredients.has(tool_id): issues.append("tool_is_ingredient")
	for form_id:StringName in ingredients:
		if form_id == &"" or ingredients[form_id] <= 0: issues.append("invalid_ingredient")
	return issues


## Return true if the entity has the required skill level.
## If no skill is required this always returns true.
func meets_skill_requirement(component: SKEntityComponent) -> bool:
	if required_skill == &"" or required_skill_level <= 0:
		return true
	if component == null:
		return false
	var level := 0
	if component is SkillsComponent:
		# Perk skill bonuses count toward crafting checks.
		level = (component as SkillsComponent).get_effective_skill(required_skill)
	elif component is AttributesComponent:
		level = int((component as AttributesComponent).attributes.get(required_skill, 0))
	else:
		return false
	return level >= required_skill_level


## Return a human-readable string listing which ingredients are missing.
func describe_missing(inventory: InventoryComponent) -> String:
	var missing: PackedStringArray = []
	for item_id: StringName in ingredients:
		var required_count: int = ingredients[item_id]
		if not _has_enough(inventory, item_id, required_count):
			missing.append("%s ×%d" % [item_id, required_count])
	for tool_id in required_tools:
		if inventory.count_stack(tool_id) <= 0 and inventory.get_items_of_form(str(tool_id)).is_empty():
			missing.append("%s (tool)" % tool_id)
	if money_cost > 0 and int(inventory.currencies.get(currency, 0)) < money_cost:
		missing.append("%d %s" % [money_cost, currency])
	return ", ".join(missing)


## Stacked units plus spendable item entities (quest items never count).
func _has_enough(inventory: InventoryComponent, form_id: StringName, count: int) -> bool:
	return inventory.count_stack(form_id) + inventory.get_spendable_items_of_form(form_id).size() >= count
