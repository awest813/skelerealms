class_name SKLTItemEntry
extends SKLootTableItem


@export var item:PackedScene


func resolve() -> SKLootTable.LootTableResult:
	if item == null:
		return SKLootTable.LootTableResult.new()
	return SKLootTable.LootTableResult.new([item], {})


func validate() -> Array[String]:
	return ["no item scene"] if item == null else []
