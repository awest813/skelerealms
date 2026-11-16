class_name SKLTItemChance
extends SKLootTableItem


@export var item:PackedScene
@export_range(0.0, 1.0) var chance:float = 1.0


func resolve() -> SKLootTable.LootTableResult:
	if item == null or chance <= 0.0:
		return SKLootTable.LootTableResult.new()
	if randf() < chance:
		return SKLootTable.LootTableResult.new([item], {})
	else:
		return SKLootTable.LootTableResult.new()
