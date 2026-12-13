@tool
extends RefCounted
## Samples authored loot properties without running node scripts or changing game RNG.

const MAX_ROLLS := 1000
const MAX_OPERATIONS := 80000

var _rng := RandomNumberGenerator.new()
var _include_conditional:bool
var _level:int
var _remaining:int
var _skipped:Dictionary[String, bool] = {}


func sample(table:SKLootTable, rolls:int, seed_value:int, include_conditional:bool, level:int = 1) -> Dictionary:
	_rng.seed = seed_value
	_include_conditional = include_conditional
	_level = maxi(level, 1)
	_remaining = MAX_OPERATIONS
	_skipped.clear()
	var requested := clampi(rolls, 1, MAX_ROLLS)
	var counts:Dictionary[String, Dictionary] = {}
	var completed := 0
	for index in requested:
		var result := _resolve_table(table)
		if _remaining <= 0:
			break
		completed += 1
		_record_roll(result, counts)
	var keys := counts.keys()
	keys.sort()
	var rows:Array[Dictionary] = []
	for key in keys:
		rows.append(counts[key])
	return {"rolls": completed, "requested": requested, "rows": rows, "skipped": _skipped.keys()}


func _resolve_table(table:SKLootTable) -> SKLootTable.LootTableResult:
	var result := SKLootTable.LootTableResult.new()
	if table:
		_remaining -= table.get_child_count()
		for entry in table.get_children():
			if _remaining <= 0:
				break
			if entry is SKLootTableItem:
				result.concat(_resolve(entry))
	return result


func _resolve(entry:SKLootTableItem) -> SKLootTable.LootTableResult:
	_remaining -= 1
	var result := SKLootTable.LootTableResult.new()
	if _remaining <= 0:
		return result
	var script := entry.get_script() as Script
	if script == SKLTItem or script == SKLTWeightedItem or script == SKLTLeveledItem:
		if entry.data:
			result.items.append(entry.data)
	elif script == SKLTItemEntry:
		if entry.item:
			result.items.append(entry.item)
	elif script == SKLTItemEntity:
		if entry.item and not entry.item._bundled.names.is_empty():
			result.entities.append(entry.item._bundled.names[0])
	elif script == SKLTItemChance:
		if entry.item and entry.chance > 0.0 and _rng.randf() < entry.chance:
			result.items.append(entry.item)
	elif script == SKLTCurrency:
		result.currencies[entry.currency] = _amount(entry.amount_min, entry.amount_max)
	elif script == SKLTWeightedPool or script == SKLTLeveledPool:
		return _resolve_pool(entry as SKLTWeightedPool)
	elif script == SKLTXOfItem:
		return _resolve_quantity(entry as SKLTXOfItem)
	elif script == SKLTOnCondition:
		if _include_conditional:
			return _resolve_table(_nested_table(entry))
		_skipped["Conditional lists excluded"] = true
	else:
		_skipped["Custom loot entries excluded"] = true
	return result


func _resolve_pool(pool:SKLTWeightedPool) -> SKLootTable.LootTableResult:
	var result := SKLootTable.LootTableResult.new()
	_remaining -= pool.get_child_count()
	if _remaining <= 0:
		return result
	var leveled := pool as SKLTLeveledPool
	var children := pool.get_children()
	var entries := (
		SKLTLeveledPool.eligible_entries_at_level(children, _level, leveled.highest_tier_only)
		if leveled else SKLTWeightedPool.eligible_entries(children)
	)
	if entries.is_empty():
		return result
	var total := 0.0
	var expected_script := SKLTLeveledItem if leveled else SKLTWeightedItem
	for entry in entries:
		if entry.get_script() != expected_script:
			_skipped["Pools with custom weighted items excluded"] = true
			return result
		total += entry.weight
	if not is_finite(total):
		_skipped["Pools with invalid weights excluded"] = true
		return result
	var picks := pool.picks if pool.allow_duplicates else mini(pool.picks, entries.size())
	for index in picks:
		_remaining -= entries.size()
		if _remaining <= 0:
			break
		var selected := SKLTWeightedPool.pick_weighted(entries, _rng.randf())
		result.concat(_resolve(selected))
		if not pool.allow_duplicates:
			entries.erase(selected)
	return result


func _resolve_quantity(entry:SKLTXOfItem) -> SKLootTable.LootTableResult:
	# The runtime draws even when the quantity range collapses to one value.
	var quantity := _rng.randi_range(entry.x_min, maxi(entry.x_min, entry.x_max))
	var result := SKLootTable.LootTableResult.new()
	var table := _nested_table(entry)
	if not table or quantity <= 0:
		return result
	_remaining -= table.get_child_count()
	if _remaining <= 0:
		return result
	var items := table.get_children().filter(func(child:Node): return child is SKLootTableItem)
	if items.is_empty():
		return result
	var attempts := mini(items.size(), MAX_OPERATIONS) * mini(quantity, MAX_OPERATIONS) * 4
	for index in attempts:
		if result.size() >= quantity or _remaining <= 0:
			break
		result.concat(_resolve(items[index % items.size()]))
	result.items = result.items.slice(0, quantity)
	return result


func _amount(low:int, high:int) -> int:
	return low if high <= low else _rng.randi_range(low, high)


static func _nested_table(entry:Node) -> SKLootTable:
	return entry.get_child(0) as SKLootTable if entry.get_child_count() > 0 else null


static func _record_roll(result:SKLootTable.LootTableResult, counts:Dictionary[String, Dictionary]) -> void:
	var rolled:Dictionary[String, int] = {}
	for item in result.items:
		if item:
			var path := item.resource_path
			var key := "Item:%d" % item.get_instance_id()
			var label := path.get_file()
			var state := item.get_state()
			if label.is_empty() and state.get_node_count() > 0:
				label = String(state.get_node_name(0))
			_record_quantity(rolled, counts, key, label, "Item", 1, path)
	for entity in result.entities:
		_record_quantity(rolled, counts, "Entity:" + String(entity), String(entity), "Unique entity", 1)
	for currency in result.currencies:
		var label := String(currency) if not String(currency).is_empty() else "(unnamed currency)"
		_record_quantity(rolled, counts, "Currency:" + String(currency), label, "Currency", result.currencies[currency])
	for key in rolled:
		var row := counts[key]
		row.hits += 1
		row.total += rolled[key]


static func _record_quantity(rolled:Dictionary[String, int], counts:Dictionary[String, Dictionary],
		key:String, label:String, kind:String, amount:int, path:String = "") -> void:
	if amount == 0:
		return
	if not counts.has(key):
		counts[key] = {"label": label, "kind": kind, "path": path, "hits": 0, "total": 0.0}
	rolled[key] = rolled.get(key, 0) + amount
