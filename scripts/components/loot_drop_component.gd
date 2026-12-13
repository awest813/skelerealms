class_name LootDropComponent
extends SKEntityComponent
## Drops an entity's carried inventory and loot table when it dies, exactly once.
##
## Loot resolution reuses the existing [SKLootTable] pipeline. Add an
## [SKLootTable] as a child of this component (or point [member loot_table_path]
## at one) and it is rolled on death. Resolved item scenes are spawned through
## [SKEntityManager] at the dead entity's position; the entity's own
## [InventoryComponent] items are dropped with [method ItemComponent.drop].
##
## Currency results are surfaced through [signal loot_dropped] so the game can
## create its own pickups — the framework does not assume a currency model.
## Carried [member InventoryComponent.currencies] stay on the entity; only the
## loot table's currency results are reported.
##
## [member _dropped] is saved, so restoring a save never re-rolls a corpse.


## Emitted once, after loot and inventory have been dropped.
signal loot_dropped(items: Array[SKEntity], currencies: Dictionary)

## Optional path to a loot table when it is not a direct child. Relative to this
## component.
@export var loot_table_path: NodePath
## Whether the entity's carried inventory items are dropped on death.
@export var drop_inventory: bool = true

var _dropped: bool = false
var _restore_revision:int = 0


func _init() -> void:
	name = "LootDropComponent"


func _ready() -> void:
	super._ready()
	var vitals := _get_vitals()
	if vitals and not vitals.dies.is_connected(drop_loot):
		vitals.dies.connect(drop_loot)


## Roll the loot table and drop the entity's inventory. Returns false when loot
## was already dropped (or there is nothing to drop from).
func drop_loot() -> bool:
	if _dropped:
		return false
	_dropped = true
	dirty = true

	var dropped: Array[SKEntity] = []
	var currencies: Dictionary = {}
	var manager := SKEntityManager.instance

	var table := _get_loot_table()
	if table and manager:
		var resolved := table.resolve()
		currencies = resolved.currencies
		for scene: PackedScene in resolved.items:
			if scene == null:
				continue
			var item_entity := manager.add_entity(scene)
			if item_entity == null:
				continue
			_place_at_owner(item_entity)
			var ic := item_entity.get_component("ItemComponent") as ItemComponent
			if ic:
				# drop() also spawns the puppet at the corpse. It is not a
				# coroutine here because the item is not inside an inventory.
				ic.drop()
			dropped.append(item_entity)
		for ref: StringName in resolved.entities:
			if ref == &"":
				continue
			var existing := manager.get_entity(ref)
			if existing:
				_place_at_owner(existing)
				dropped.append(existing)

	if drop_inventory and manager and parent_entity:
		var inv := parent_entity.get_node_or_null("InventoryComponent") as InventoryComponent
		if inv:
			for ref: StringName in inv.inventory.duplicate():
				if ref == &"":
					continue
				var item_entity := manager.get_entity(ref)
				if item_entity == null:
					continue
				var ic := item_entity.get_component("ItemComponent") as ItemComponent
				if ic:
					ic.drop(true) # quest items drop too, so they can be recovered
				dropped.append(item_entity)

	loot_dropped.emit(dropped, currencies)
	return true


## Whether loot has already been dropped.
func was_dropped() -> bool:
	return _dropped


func _get_vitals() -> VitalsComponent:
	if parent_entity == null:
		return null
	return parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent


func _get_loot_table() -> SKLootTable:
	if loot_table_path != NodePath():
		var path_node := get_node_or_null(loot_table_path)
		if path_node is SKLootTable:
			return path_node as SKLootTable
	for child in get_children():
		if child is SKLootTable:
			return child as SKLootTable
	return null


func _place_at_owner(entity: SKEntity) -> void:
	if parent_entity == null:
		return
	entity.position = parent_entity.position
	entity.world = parent_entity.world


func save() -> Dictionary:
	dirty = false
	return {
		"dropped": _dropped,
	}


func load_data(data: Dictionary) -> void:
	_restore_revision += 1
	_dropped = bool(data.get("dropped", false))
	dirty = false
	# A dead entity restored without having dropped yet (e.g. an older save)
	# still yields its loot, deferred so the entity is fully constructed.
	# Component restore order is unspecified. Vitals may still contain the
	# previous save's health here; inspect death only after all components load.
	if not _dropped:
		_drop_after_restore.call_deferred(_restore_revision)


func _drop_after_restore(revision:int) -> void:
	var vitals := _get_vitals()
	if revision == _restore_revision and vitals and vitals.is_dead and not _dropped:
		drop_loot()
