class_name SKLTCurrency
extends SKLootTableItem


@export var currency:StringName = &""
@export_range(0, 100, 1, "or_greater") var amount_min:int = 0
@export_range(0, 100, 1, "or_greater") var amount_max:int = 10
## Chance the money is there at all.
@export_range(0.0, 1.0) var chance:float = 1.0


func resolve() -> SKLootTable.LootTableResult:
	if currency == &"" or not SKLootTable.roll_chance(chance):
		return SKLootTable.LootTableResult.new()
	return SKLootTable.LootTableResult.new([], {currency: SKLootTable.roll_range(maxi(amount_min, 0), amount_max)})


func validate() -> Array[String]:
	var issues:Array[String] = []
	if currency == &"": issues.append("no currency")
	if amount_max > 0 and amount_max < amount_min: issues.append("amount_max below amount_min")
	return issues
