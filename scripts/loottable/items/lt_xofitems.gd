class_name SKLTXOfItem
extends SKLootTableItem


@export_range(0, 100, 1, "or_greater") var x_min:int = 1
@export_range(0, 100, 1, "or_greater") var x_max:int = 0
var items: SKLootTable


func _ready() -> void:
	if get_child_count() == 0:
		push_error("SKLTXOfItem: requires at least one child node.")
		return
	items = get_child(0)


func resolve() -> SKLootTable.LootTableResult:
	var x = randi_range(x_min, x_min if x_max <= x_min else x_max)
	if items == null or items.items.is_empty() or x == 0:
		return SKLootTable.LootTableResult.new()
	
	var output:SKLootTable.LootTableResult = SKLootTable.LootTableResult.new()
	var i:int = 0
	var attempts:int = 0
	# Bound the retries: empty/duplicate child results must not spin forever.
	var max_attempts:int = maxi(items.items.size(), 1) * maxi(x, 1) * 4
	while output.size() < x and attempts < max_attempts:
		output.concat(items.items[i].resolve())
		i += 1
		if i >= items.items.size():
			i = 0
		attempts += 1
	output.items = output.items.slice(0, x)
	return output
