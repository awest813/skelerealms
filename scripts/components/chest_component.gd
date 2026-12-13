@tool
class_name ChestComponent
extends SKEntityComponent


## Optionally refreshing inventories.


@onready var loot_table:SKLootTable = get_child(0) as SKLootTable if get_child_count() > 0 else null
@export_range(0, 100, 1, "or_greater") var reset_time_minutes:int ## How long it takes to refresh this chest, in in-game minutes. 0 will not refresh.
@export var owner_id:StringName
var looted_time:Timestamp


func _init() -> void:
	name = "ChestComponent"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	super._ready()
	if reset_time_minutes > 0:
		GameInfo.minute_incremented.connect(_check_should_restore.bind())
	# If none provided, just generate a dummy loot table that will do nothing.
	if loot_table == null:
		var nlt := SKLootTable.new()
		add_child(nlt)
		loot_table = nlt


func _check_should_restore() -> void:
	if not looted_time:
		return
	if parent_entity.in_scene or Timestamp.dict_to_minutes(Timestamp.build_from_world_timestamp().time_since(looted_time)) < reset_time_minutes: # will not refresh while in scene
		return
	clear()
	reroll()


func clear() -> void:
	var ic:InventoryComponent = parent_entity.get_component("InventoryComponent")
	# Quest items survive a restock; everything else is destroyed.
	for i in ic.inventory.duplicate():
		if ic.is_quest_item(i):
			continue
		ic.remove_from_inventory(i)
		SKEntityManager.instance.remove_entity(StringName(i))
	ic.currencies.clear()
	ic.stacks.clear()
	ic.ammo.clear()
	ic.dirty = true
	ic.inventory_changed.emit()


func reroll() -> void:
	var ic:InventoryComponent = parent_entity.get_component("InventoryComponent")
	var res: Dictionary = loot_table.resolve()
	
	for id:PackedScene in res.items:
		if id == null or SKEntityManager.instance == null:
			continue
		var e:SKEntity = SKEntityManager.instance.add_entity(id)
		if e:
			ic.add_to_inventory(e.name)
	for id:StringName in res.entities:
		ic.add_to_inventory(id)
	ic.merge_currencies(res.currencies)


func on_generate() -> void:
	reroll()


func get_dependencies() -> Array[String]:
	return [
		"InventoryComponent",
	]
