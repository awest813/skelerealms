@tool
class_name ChestComponent
extends SKEntityComponent


## Optionally refreshing inventories.
##
## The first [SKLootTable] child is rolled into the sibling
## [InventoryComponent] on generation. When [member reset_time_minutes] is
## set, the chest restocks that many in-game minutes after it was last looted
## (anything taken out of it), but never while it is in the scene. Quest items
## stored in it survive a restock.


## Emitted after a restock.
signal restocked

@onready var loot_table:SKLootTable = get_child(0) as SKLootTable if get_child_count() > 0 else null
@export_range(0, 100, 1, "or_greater") var reset_time_minutes:int ## How long it takes to refresh this chest, in in-game minutes. 0 will not refresh.
## Owner of the chest's generated contents ([member ItemComponent.item_owner]):
## an entity or coven id. Empty leaves them free to take.
@export var owner_id:StringName
## Absolute in-game minute of the last looting, or -1 when untouched since
## the last restock.
var looted_at_minute:int = -1
## Kept for compatibility: the [Timestamp] of the last looting, or null.
var looted_time:Timestamp
var _restocking:bool = false


func _init() -> void:
	name = "ChestComponent"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	super._ready()
	if reset_time_minutes > 0 and not GameInfo.minute_incremented.is_connected(_check_should_restore):
		GameInfo.minute_incremented.connect(_check_should_restore)
	# If none provided, just generate a dummy loot table that will do nothing.
	if loot_table == null:
		var nlt := SKLootTable.new()
		add_child(nlt)
		loot_table = nlt
	var ic := _inventory()
	if ic:
		ic.removed_from_inventory.connect(func(_id): _mark_looted())
		ic.removed_money.connect(func(_amount): _mark_looted())
		ic.stack_changed.connect(func(_f, _t): _mark_looted())
		ic.ammo_changed.connect(func(_a, _t): _mark_looted())


func _inventory() -> InventoryComponent:
	return parent_entity.get_node_or_null(^"InventoryComponent") as InventoryComponent if parent_entity else null


## Current absolute in-game minute.
static func now_minute() -> int:
	var now := Timestamp.build_from_world_timestamp()
	return Timestamp.dict_to_minutes({&"year": now.year, &"month": now.month, &"week": now.week,
		&"day": now.day, &"hour": now.hour, &"minute": now.minute})


func _mark_looted() -> void:
	if _restocking or looted_at_minute >= 0:
		return
	looted_at_minute = now_minute()
	looted_time = Timestamp.build_from_world_timestamp()
	dirty = true


## Whether the restock time has passed (independent of scene presence).
func is_due_for_restock() -> bool:
	return reset_time_minutes > 0 and looted_at_minute >= 0 and now_minute() - looted_at_minute >= reset_time_minutes


func _check_should_restore() -> void:
	if not is_due_for_restock() or parent_entity.in_scene: # will not refresh while in scene
		return
	restock()


## Clear and reroll now, and reset the looted clock.
func restock() -> void:
	clear()
	reroll()
	looted_at_minute = -1
	looted_time = null
	dirty = true
	restocked.emit()


func clear() -> void:
	var ic := _inventory()
	if ic == null:
		return
	_restocking = true
	# Quest items survive a restock; everything else is destroyed.
	for i in ic.inventory.duplicate():
		if ic.is_quest_item(i):
			continue
		ic.remove_from_inventory(i)
		if SKEntityManager.instance:
			SKEntityManager.instance.remove_entity(StringName(i))
	ic.currencies.clear()
	ic.stacks.clear()
	ic.ammo.clear()
	ic.dirty = true
	ic.inventory_changed.emit()
	_restocking = false


func reroll() -> void:
	var ic := _inventory()
	if ic == null or loot_table == null:
		return
	_restocking = true
	var added := ic.add_loot(loot_table.resolve())
	if owner_id != &"":
		for ref in added:
			var item := ItemComponent.get_item_component(ref)
			if item:
				item.item_owner = owner_id
	_restocking = false


func on_generate() -> void:
	reroll()


func save() -> Dictionary:
	dirty = false
	return {"looted_at_minute": looted_at_minute}


func load_data(data: Dictionary) -> void:
	looted_at_minute = int(data.get("looted_at_minute", -1))
	looted_time = null
	dirty = false


func get_dependencies() -> Array[String]:
	return [
		"InventoryComponent",
	]
