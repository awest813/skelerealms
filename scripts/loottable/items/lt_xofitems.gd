class_name SKLTXOfItem
extends SKLootTableItem
## Rolls between [member x_min] and [member x_max] entries of its child
## [SKLootTable], chosen at random without repeats until every entry has
## been used once (then the order reshuffles). Entries that roll nothing
## (a failed chance) do not count toward X.


@export_range(0, 100, 1, "or_greater") var x_min:int = 1
@export_range(0, 100, 1, "or_greater") var x_max:int = 0
## The wrapped table (also found automatically as the first child).
var items: SKLootTable:
	get:
		return _sub_table()


func resolve() -> SKLootTable.LootTableResult:
	var table := _sub_table()
	var output := SKLootTable.LootTableResult.new()
	if table == null:
		return output
	table._collect()
	var entries := table.items
	var x := SKLootTable.roll_range(x_min, x_max)
	if entries.is_empty() or x <= 0:
		return output
	var picked := 0
	var attempts := 0
	# Bound the retries: entries that keep rolling nothing must not spin.
	var max_attempts := entries.size() * x * 4
	var order: Array[int] = []
	while picked < x and attempts < max_attempts:
		if order.is_empty():
			for i in entries.size():
				order.append(i)
			_shuffle(order)
		var result := entries[order.pop_back()].resolve()
		attempts += 1
		if result.size() > 0:
			output.concat(result)
			picked += 1
	return output


static func _shuffle(values: Array[int]) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := SKLootTable.roll_range(0, i)
		var t := values[i]
		values[i] = values[j]
		values[j] = t


func validate() -> Array[String]:
	var issues:Array[String] = []
	if _sub_table() == null: issues.append("needs an SKLootTable child")
	if x_max > 0 and x_max < x_min: issues.append("x_max below x_min")
	return issues
