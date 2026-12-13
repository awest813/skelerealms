class_name SKLootTable
extends Node


## This is a loot table. It can resolve into a collection of items, unique
## entities, currencies, quantity stacks and ammunition.
##
## Entries are its [SKLootTableItem] children, read at every [method resolve],
## so tables built in code (or edited at runtime) roll what they hold now.
## Every random roll goes through [member rng] when it is set, so replays and
## tests can be deterministic.


## Optional shared generator for every loot roll. Null uses the global RNG.
static var rng: RandomNumberGenerator = null

## Entries found at the last [method resolve] (or [method _ready]).
var items:Array[SKLootTableItem] = []


func _ready() -> void:
	_collect()


func _collect() -> void:
	items.clear()
	for c:Node in get_children():
		if c is SKLootTableItem:
			items.append(c)


func size() -> int:
	_collect()
	return items.size()


## Generate all members of the loot table. Returns a dictionary shaped like
## {items: Array[PackedScene], currencies: {name: amount}, entities:
## Array[StringName], stacks: {form_id: count}, ammo: {type: rounds}}.
func resolve() -> Dictionary:
	_collect()
	var output:LootTableResult = LootTableResult.new()
	for i:SKLootTableItem in items:
		output.concat(i.resolve())
	return output.to_dict()


## Authoring problems with this table and its entries (empty = sound).
func validate() -> Array[String]:
	var issues:Array[String] = []
	_collect()
	if items.is_empty():
		issues.append("%s: no entries" % name)
	for entry in items:
		for issue in entry.validate():
			issues.append("%s/%s: %s" % [name, entry.name, issue])
	return issues


## A float in [0, 1) from [member rng] or the global generator.
static func roll() -> float:
	return rng.randf() if rng else randf()


## An integer in [lo, hi] (hi below lo returns lo).
static func roll_range(lo:int, hi:int) -> int:
	if hi <= lo:
		return lo
	return rng.randi_range(lo, hi) if rng else randi_range(lo, hi)


## Whether a [param chance] (0..1) succeeds. 1 always, 0 never.
static func roll_chance(chance:float) -> bool:
	if chance >= 1.0:
		return true
	if chance <= 0.0 or not is_finite(chance):
		return false
	return roll() < chance


class LootTableResult:
	extends RefCounted
	
	
	var items: Array[PackedScene] = []
	var currencies: Dictionary = {}
	var entities: Array[StringName] = []
	var stacks: Dictionary = {}
	var ammo: Dictionary = {}
	
	
	func _init(i:Array[PackedScene] = [], c:Dictionary = {}, e:Array[StringName] = []) -> void:
		for scene in i:
			if scene != null:
				items.append(scene)
		for key in c:
			if StringName(str(key)) != &"" and int(c[key]) > 0:
				currencies[StringName(str(key))] = int(c[key])
		entities = e
	
	
	func concat(other:LootTableResult) -> void:
		if other == null:
			return
		items.append_array(other.items)
		_merge(currencies, other.currencies)
		_merge(stacks, other.stacks)
		_merge(ammo, other.ammo)
		for id:StringName in other.entities:
			if not entities.has(id):
				entities.append(id)
	
	
	static func _merge(into:Dictionary, from:Dictionary) -> void:
		for key in from:
			into[key] = int(into.get(key, 0)) + int(from[key])
	
	
	func to_dict() -> Dictionary:
		return {
			&"items": items,
			&"currencies": currencies,
			&"entities": entities,
			&"stacks": stacks,
			&"ammo": ammo,
		}
	
	
	## Number of distinct things rolled (item scenes, entities, and one per
	## stack/ammo entry).
	func size() -> int:
		return items.size() + entities.size() + stacks.size() + ammo.size()
