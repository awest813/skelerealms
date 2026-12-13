class_name SKLTItemChance
extends SKLootTableItem


@export var item:PackedScene
@export_range(0.0, 1.0) var chance:float = 1.0


func resolve() -> SKLootTable.LootTableResult:
	if item == null or not SKLootTable.roll_chance(chance):
		return SKLootTable.LootTableResult.new()
	return SKLootTable.LootTableResult.new([item], {})


func validate() -> Array[String]:
	var issues:Array[String] = []
	if item == null: issues.append("no item scene")
	if not is_finite(chance) or chance <= 0.0: issues.append("chance never succeeds")
	return issues
