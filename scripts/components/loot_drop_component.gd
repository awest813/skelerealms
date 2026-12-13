class_name LootDropComponent
extends SKEntityComponent
## Rolls an entity's loot when it dies (exactly once) and makes its body
## searchable.
##
## Loot resolution reuses the [SKLootTable] pipeline. Add an [SKLootTable] as a
## child of this component (or point [member loot_table_path] at one) and it is
## rolled on death. What happens next depends on [member mode]:
##
## - [constant DROP_TO_GROUND] (default): rolled item scenes spawn at the body
##   and carried items are dropped with [method ItemComponent.drop]. Rolled
##   money, stacks and ammo go onto the body.
## - [constant KEEP_ON_BODY]: everything rolled goes into the body's
##   [InventoryComponent], and the carried gear stays there. The corpse is
##   then a container: search it with [method get_loot], [method take_item]
##   and [method take_all] (Bethesda-style looting).
##
## Either way, whatever remains on a dead body can be looted. With an
## [InteractiveComponent] on the entity, interacting with the corpse emits
## [signal loot_requested] (open your loot UI there), or takes everything
## at once when [member take_all_on_interact] is set.
##
## [member _dropped] is saved, so restoring a save never re-rolls a corpse.


## Emitted once, after loot has been rolled. [param items] are the item
## entities dropped on the ground (DROP_TO_GROUND) or placed on the body
## (KEEP_ON_BODY); [param currencies] is the rolled money.
signal loot_dropped(items: Array[SKEntity], currencies: Dictionary)
## Emitted when someone interacts with the dead body.
signal loot_requested(looter: StringName)
## Emitted after a looter takes something. [param taken] has the shape of
## [method get_loot].
signal looted(looter: StringName, taken: Dictionary)
## Emitted when the last thing is taken from the body.
signal emptied

enum Mode {
	DROP_TO_GROUND, ## Spawn items on the ground around the body.
	KEEP_ON_BODY, ## Keep everything in the body's inventory for looting.
}

## Optional path to a loot table when it is not a direct child. Relative to this
## component.
@export var loot_table_path: NodePath
## Where rolled and carried items end up. See the class description.
@export var mode: Mode = Mode.DROP_TO_GROUND
## Whether the entity's carried inventory items are dropped on death
## (DROP_TO_GROUND only; KEEP_ON_BODY always keeps them).
@export var drop_inventory: bool = true
## Interacting with the corpse takes everything at once instead of only
## emitting [signal loot_requested].
@export var take_all_on_interact: bool = false
## Interact verb shown on the corpse.
@export var search_verb: String = "SEARCH"

var _dropped: bool = false
var _restore_revision:int = 0


func _init() -> void:
	name = "LootDropComponent"


func _ready() -> void:
	super._ready()
	var vitals := _get_vitals()
	if vitals and not vitals.dies.is_connected(drop_loot):
		vitals.dies.connect(drop_loot)


func _entity_ready() -> void:
	var interactive := _get_interactive()
	if interactive and not interactive.interacted.is_connected(_on_interacted):
		interactive.interacted.connect(_on_interacted)
	if is_dead():
		_mark_searchable()


## Roll the loot table and place or drop the loot. Returns false when loot
## was already dropped.
func drop_loot() -> bool:
	if _dropped:
		return false
	_dropped = true
	dirty = true

	var dropped: Array[SKEntity] = []
	var currencies: Dictionary = {}
	var manager := SKEntityManager.instance
	var inv := _get_inventory()
	var keep := mode == Mode.KEEP_ON_BODY and inv != null
	if mode == Mode.KEEP_ON_BODY and inv == null:
		push_warning("LootDropComponent '%s': KEEP_ON_BODY needs an InventoryComponent; dropping to the ground." % (parent_entity.name if parent_entity else name))

	var table := _get_loot_table()
	if table and manager:
		var resolved := table.resolve()
		currencies = resolved.get(&"currencies", {})
		if keep:
			for ref in inv.add_loot(resolved):
				var e := manager.get_entity(ref)
				if e:
					dropped.append(e)
		else:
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
			# Money, stacks and ammo cannot lie on the ground: they go on the body.
			if inv:
				inv.add_loot({&"currencies": currencies, &"stacks": resolved.get(&"stacks", {}),
					&"ammo": resolved.get(&"ammo", {})})

	if not keep and drop_inventory and manager and inv:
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

	_mark_searchable()
	loot_dropped.emit(dropped, currencies)
	return true


## Whether loot has already been dropped.
func was_dropped() -> bool:
	return _dropped


# ── Looting ──────────────────────────────────────────────────────────────


## Whether the entity is dead (no vitals counts as dead: a plain container).
func is_dead() -> bool:
	var vitals := _get_vitals()
	return vitals == null or vitals.is_dead


## Whether the body can be searched now: dead and carrying something.
func is_lootable() -> bool:
	return is_dead() and not is_empty()


## Whether the body carries nothing to take.
func is_empty() -> bool:
	var inv := _get_inventory()
	if inv == null:
		return true
	if not inv.inventory.is_empty() or not inv.stacks.is_empty() or not inv.ammo.is_empty():
		return false
	for c in inv.currencies:
		if int(inv.currencies[c]) > 0:
			return false
	return true


## What the body carries, for a loot UI:
## {items: Array[StringName], stacks: {form: n}, ammo: {type: n}, currencies: {name: n}}.
func get_loot() -> Dictionary:
	var out := {"items": [] as Array[StringName], "stacks": {}, "ammo": {}, "currencies": {}}
	var inv := _get_inventory()
	if inv == null:
		return out
	for ref in inv.inventory:
		(out.items as Array[StringName]).append(StringName(ref))
	out.stacks = (inv.stacks as Dictionary).duplicate()
	out.ammo = (inv.ammo as Dictionary).duplicate()
	for c in inv.currencies:
		if int(inv.currencies[c]) > 0:
			out.currencies[c] = int(inv.currencies[c])
	return out


## Take one item off the dead body (quest items included). Returns success.
func take_item(ref: StringName, looter: StringName) -> bool:
	var target := _looter_inventory(looter)
	var inv := _get_inventory()
	if target == null or inv == null or not is_dead() or not inv.has_item(ref):
		return false
	if not inv.transfer_item_to(target, ref, true):
		return false
	_report(looter, {"items": [ref] as Array[StringName], "stacks": {}, "ammo": {}, "currencies": {}})
	return true


## Take everything the looter can carry. Items too heavy for a
## [member InventoryComponent.refuse_when_full] looter stay on the body, as
## do stack units and rounds that do not fit. Returns what was taken (shape
## of [method get_loot]).
func take_all(looter: StringName) -> Dictionary:
	var taken := {"items": [] as Array[StringName], "stacks": {}, "ammo": {}, "currencies": {}}
	var target := _looter_inventory(looter)
	var inv := _get_inventory()
	if target == null or inv == null or not is_dead():
		return taken
	for ref in inv.inventory.duplicate():
		if inv.transfer_item_to(target, ref, true):
			(taken.items as Array[StringName]).append(StringName(ref))
	for form in inv.stacks.keys():
		var moved := target.add_stack(form, inv.count_stack(form))
		if moved > 0:
			inv.remove_stack(form, moved)
			taken.stacks[form] = moved
	for kind in inv.ammo.keys():
		var moved := target.add_ammo(kind, inv.count_ammo(kind))
		if moved > 0:
			inv.remove_ammo(kind, moved)
			taken.ammo[kind] = moved
	for currency in inv.currencies.keys():
		var amount := int(inv.currencies[currency])
		if amount > 0 and inv.transfer_money_to(target, amount, currency):
			taken.currencies[currency] = amount
	_report(looter, taken)
	return taken


func _report(looter: StringName, taken: Dictionary) -> void:
	var any: bool = not (taken.items as Array).is_empty() or not (taken.stacks as Dictionary).is_empty() \
		or not (taken.ammo as Dictionary).is_empty() or not (taken.currencies as Dictionary).is_empty()
	if not any:
		return
	looted.emit(looter, taken)
	if is_empty():
		var interactive := _get_interactive()
		if interactive and interactive.interact_verb == search_verb:
			interactive.interactible = false
		emptied.emit()


func _on_interacted(looter: String) -> void:
	# Only a corpse is searched; living actors keep their normal interaction.
	if _get_vitals() == null or not is_dead():
		return
	if take_all_on_interact:
		take_all(StringName(looter))
	else:
		loot_requested.emit(StringName(looter))


func _mark_searchable() -> void:
	var interactive := _get_interactive()
	if interactive and _get_vitals() != null and is_dead():
		interactive.interact_verb = search_verb
		interactive.interactible = not is_empty()


func _looter_inventory(looter: StringName) -> InventoryComponent:
	if looter == &"" or SKEntityManager.instance == null:
		return null
	if parent_entity and looter == StringName(parent_entity.name):
		return null
	var e := SKEntityManager.instance.get_entity(looter)
	return e.get_node_or_null(^"InventoryComponent") as InventoryComponent if e else null


func _get_vitals() -> VitalsComponent:
	if parent_entity == null:
		return null
	return parent_entity.get_node_or_null("VitalsComponent") as VitalsComponent


func _get_inventory() -> InventoryComponent:
	if parent_entity == null:
		return null
	return parent_entity.get_node_or_null("InventoryComponent") as InventoryComponent


func _get_interactive() -> InteractiveComponent:
	if parent_entity == null:
		return null
	return parent_entity.get_node_or_null("InteractiveComponent") as InteractiveComponent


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
	_after_restore.call_deferred(_restore_revision)


func _after_restore(revision:int) -> void:
	if revision != _restore_revision:
		return
	var vitals := _get_vitals()
	if vitals and vitals.is_dead and not _dropped:
		drop_loot()
	elif _dropped:
		_mark_searchable()
