class_name SKLTItem
extends SKLootTableItem


@export var data:PackedScene


func resolve() -> SKLootTable.LootTableResult:
	if data == null:
		return SKLootTable.LootTableResult.new()
	return SKLootTable.LootTableResult.new([data], {})


func validate() -> Array[String]:
	return ["no item scene"] if data == null else []
