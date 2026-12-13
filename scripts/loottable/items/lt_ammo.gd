class_name SKLTAmmo
extends SKLootTableItem
## Rolls rounds of an ammunition type (see [method InventoryComponent.add_ammo]).


@export var ammo_type:StringName = &""
@export_range(0, 100, 1, "or_greater") var amount_min:int = 1
@export_range(0, 100, 1, "or_greater") var amount_max:int = 1
@export_range(0.0, 1.0) var chance:float = 1.0


func resolve() -> SKLootTable.LootTableResult:
	var out := SKLootTable.LootTableResult.new()
	if ammo_type == &"" or not SKLootTable.roll_chance(chance):
		return out
	var amount := SKLootTable.roll_range(maxi(amount_min, 0), amount_max)
	if amount > 0:
		out.ammo[ammo_type] = amount
	return out


func validate() -> Array[String]:
	var issues:Array[String] = []
	if ammo_type == &"": issues.append("no ammo type")
	if amount_max > 0 and amount_max < amount_min: issues.append("amount_max below amount_min")
	return issues
