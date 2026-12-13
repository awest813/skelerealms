class_name SKLootTableItem
extends Node
## Base class for loot table entries. Override [method resolve].


func resolve() -> SKLootTable.LootTableResult:
	return SKLootTable.LootTableResult.new()


## Authoring problems with this entry (empty = sound).
func validate() -> Array[String]:
	return []


## The first [SKLootTable] child, for entries that wrap a sub-table. Read at
## resolve time, so entries built in code work without entering the tree.
func _sub_table() -> SKLootTable:
	for c in get_children():
		if c is SKLootTable:
			return c as SKLootTable
	return null
