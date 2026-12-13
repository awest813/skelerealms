class_name SKLTStack
extends SKLootTableItem
## Rolls units of a quantity stack (see [method InventoryComponent.add_stack]):
## crafting materials, consumables, junk.


## Stack form id, e.g. &"iron_ingot".
@export var form_id:StringName = &""
@export_range(0, 100, 1, "or_greater") var amount_min:int = 1
@export_range(0, 100, 1, "or_greater") var amount_max:int = 1
@export_range(0.0, 1.0) var chance:float = 1.0


func resolve() -> SKLootTable.LootTableResult:
	var out := SKLootTable.LootTableResult.new()
	if form_id == &"" or not SKLootTable.roll_chance(chance):
		return out
	var amount := SKLootTable.roll_range(maxi(amount_min, 0), amount_max)
	if amount > 0:
		out.stacks[form_id] = amount
	return out


func validate() -> Array[String]:
	var issues:Array[String] = []
	if form_id == &"": issues.append("no form id")
	if amount_max > 0 and amount_max < amount_min: issues.append("amount_max below amount_min")
	return issues
