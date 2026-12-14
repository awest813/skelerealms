@tool
class_name ItemComponent
extends SKEntityComponent
## Keeps track of item data


const DROP_DISTANCE:float = 2
const NONE:StringName = &""


## What inventory this item is in.
@export var contained_inventory: StringName = NONE:
	get:
		return contained_inventory
	set(val):
		_containment_revision += 1
		contained_inventory = val
		dirty = true
		if parent_entity:
			parent_entity.supress_spawning = not contained_inventory == NONE # prevent spawning if item is in inventory
## Whether this item is in inventory or not.
@export var in_inventory:bool:
	get:
		return not contained_inventory == NONE
## If this is a quest item.
@export var quest_item:bool
## If this item is "owned" by someone.
@export var item_owner:StringName = NONE:
	get:
		return item_owner
	set(val):
		item_owner = val
		dirty = true
		if get_parent() == null: #stops this from being called while setting up
			return
		_update_interact_verb()
## Base monetary worth of this item. Used by the barter system and theft
## severity calculations.
@export var worth:int = 0
## Approximate radius of the item mesh, used to offset the drop position
## away from walls so the item doesn't clip into geometry.
@export var item_radius:float = 0.0
## Carry weight of this item (see [member InventoryComponent.max_weight]).
@export var weight:float = 0.0
## Free-form UI grouping (&"weapon", &"apparel", &"aid", &"misc", ...). See
## [method InventoryComponent.get_items_in_category].
@export var category:StringName = &""
var stolen:bool ## If this has been stolen or not.
var durability:float ## This item's durability, if your game has condition/durability mechanics like Fallout or Morrowind.
var psc:PuppetSpawnerComponent
var inv:InteractiveComponent
var _containment_revision:int = 0


## Shorthand to get an item component for an entity by ID.
static func get_item_component(id:StringName) -> ItemComponent:
	if SKEntityManager.instance == null or id == &"":
		return null
	var eop = SKEntityManager.instance.get_entity(id)
	if not eop:
		return null
	var icop = eop.get_component("ItemComponent")
	if icop:
		return icop
	else:
		return null


func _init() -> void:
	name = "ItemComponent"


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	super._ready()
	if parent_entity:
		parent_entity.supress_spawning = in_inventory
	psc = parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	inv = parent_entity.get_node_or_null("InteractiveComponent") as InteractiveComponent


func _entity_ready() -> void:
	inv = parent_entity.get_node_or_null("InteractiveComponent") as InteractiveComponent
	if inv:
		if not inv.interacted.is_connected(interact):
			inv.interacted.connect(interact)
		inv.translation_callback = get_translated_name
	_update_interact_verb()
	if in_inventory and psc:
		psc.despawn()


## Determine whether taking this item counts as theft for a given entity.
## [member item_owner] may name an entity or a coven (faction-owned items).
## Faction-owned: members, and anyone the coven regards as friendly or
## better, may take it. Entity-owned: it is not theft when one of the
## owner's covens regards the taker as friendly or better.
func _is_theft_for(entity_ref:StringName) -> bool:
	if item_owner == &"":
		return false
	if entity_ref == item_owner:
		return false
	if SKEntityManager.instance == null:
		return true
	var entity := SKEntityManager.instance.get_entity(entity_ref)
	if not entity:
		return true # no relationship data — assume theft

	# Faction-owned items.
	if CovenSystem.get_coven(item_owner) != null:
		if CovenSystem.covens_of(entity).has(item_owner):
			return false
		return not _is_friendly(CovenSystem.coven_disposition_of(item_owner, entity))

	var owner_entity := SKEntityManager.instance.get_entity(item_owner)
	if not owner_entity:
		return true
	# The owner's factions decide whether the taker is trusted.
	for coven_id in CovenSystem.covens_of(owner_entity):
		if CovenSystem.get_coven(coven_id) == null:
			continue
		if _is_friendly(CovenSystem.coven_disposition_of(coven_id, entity)):
			return false
	return true


static func _is_friendly(disposition:int) -> bool:
	return disposition == Coven.Disposition.FRIENDLY or disposition == Coven.Disposition.ALLIED


## Update the interact verb based on ownership.
func _update_interact_verb() -> void:
	if not inv:
		return
	if item_owner == &"":
		inv.interact_verb = "TAKE"
	else:
		inv.interact_verb = "STEAL"


func _process(delta:float) -> void:
	if Engine.is_editor_hint():
		return
	if in_inventory:
		# Read the manager's live table rather than get_entity(): get_entity()
		# resets the container's stale timer, which would make any inventory
		# owner immortal to stale-entity cleanup.
		var container := SKEntityManager.instance.entities.get(contained_inventory) as SKEntity
		if container:
			parent_entity.position = container.position
			parent_entity.world = container.world


## Move this to another inventory. Adds and removes the item from the inventories.
## Validates the destination before committing. A refused move leaves the
## item where it was (in its inventory or on the ground); an item in an
## inventory with an invalid destination is dropped rather than lost.
## Returns whether the item ended up in [param refID].
func move_to_inventory(refID:StringName) -> bool:
	var mgr := SKEntityManager.instance
	if not mgr:
		push_error("ItemComponent: SKEntityManager not available; cannot move item '%s'." % parent_entity.name)
		return false

	# drop if moved to inventory is empty
	if refID == &"":
		drop()
		return false
	if in_inventory and contained_inventory == refID:
		return true

	# Validate the destination before removing from the source.
	var target := mgr.get_entity(refID)
	var target_ic := target.get_component("InventoryComponent") as InventoryComponent if target else null
	if not target_ic:
		push_warning("ItemComponent: '%s' has no InventoryComponent; dropping item '%s' instead." % [refID, parent_entity.name])
		drop()
		return false
	# A full destination refuses up front: the item stays put.
	if not target_ic.has_item_space() or not target_ic.can_carry_weight(weight):
		return false

	# Move between inventories through the source so quest-item rules,
	# equipment and rollback apply.
	if in_inventory:
		var source := mgr.get_entity(contained_inventory)
		var source_ic := source.get_component("InventoryComponent") as InventoryComponent if source else null
		if source_ic and source_ic.has_item(parent_entity.name):
			return source_ic.transfer_item_to(target_ic, parent_entity.name)
		contained_inventory = NONE

	if not target_ic.add_to_inventory(parent_entity.name):
		push_warning("ItemComponent: inventory '%s' refused item '%s'." % [refID, parent_entity.name])
		return false

	contained_inventory = refID

	if psc:
		psc.despawn()
	return true


## Drop this on the ground. Quest items stay in their inventory unless
## [param force] (death loot forces).
func drop(force:bool = false) -> void:
	if not is_instance_valid(parent_entity) or not is_instance_valid(SKEntityManager.instance): return
	if quest_item and in_inventory and not force: return
	var e:SKEntity = SKEntityManager.instance.get_entity(contained_inventory) if contained_inventory != NONE else null
	# Use the entity's forward direction (-Z in Godot) for drop direction
	var drop_forward := -Basis(e.rotation).z.normalized() if e else -Basis(parent_entity.rotation).z.normalized()
	# This whole bit is genericizing dropping the item in front of the player. It's meant to be used with the player, it should work with anything with a puppet.
	if in_inventory:
		var container := SKEntityManager.instance.get_entity(contained_inventory)
		var container_ic := container.get_component(&"InventoryComponent") if container else null
		if container_ic:
			container_ic.remove_from_inventory(parent_entity.name)
			if in_inventory: return # A removal callback transferred it elsewhere.
	contained_inventory = NONE
	var revision := _containment_revision
	var origin := (e.position if e else parent_entity.position) + Vector3(0, 1.5, 0)
	var source_spawner := e.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent if e else null
	var source_puppet := source_spawner.puppet as Node3D if source_spawner and is_instance_valid(source_spawner.puppet) else null
	if is_instance_valid(source_puppet) and source_puppet.is_inside_tree():
		# The item puppet is hidden while carried. Query from the owner's live
		# physics world and exclude its entire collision tree, including its root.
		await get_tree().physics_frame
		if not is_instance_valid(parent_entity) or revision != _containment_revision or in_inventory: return
		if is_instance_valid(source_puppet) and source_puppet.is_inside_tree():
			var exclusions:Array[RID] = []
			if source_puppet is CollisionObject3D: exclusions.append(source_puppet.get_rid())
			for node in source_puppet.find_children("*", "CollisionObject3D", true, false): exclusions.append(node.get_rid())
			var query := PhysicsRayQueryParameters3D.create(origin, origin + drop_forward * DROP_DISTANCE, 0xFFFFFFFF, exclusions)
			var hit := source_puppet.get_world_3d().direct_space_state.intersect_ray(query)
			origin = origin + drop_forward * DROP_DISTANCE if hit.is_empty() else hit.position + hit.normal.normalized() * maxf(0, item_radius)
	parent_entity.position = origin
	if is_instance_valid(psc): psc.spawn()


## Interact with this item. Called from [InteractiveComponent].
func interact(interacted_refID:StringName) -> void:
	var was_contained := contained_inventory
	move_to_inventory(interacted_refID)
	# Only report theft when the item actually ended up in the interactor's
	# inventory. A refused destination drops it, which is not a theft.
	if (
		contained_inventory != was_contained
		and contained_inventory == interacted_refID
		and _is_theft_for(interacted_refID)
	):
		stolen = true
		CrimeMaster.crime_committed.emit(
			Crime.new(&"theft",
			interacted_refID,
			item_owner),
			parent_entity.position
			)


## Allows an item to be taken without being stolen.
func allow() -> void:
	item_owner = &"";


## Whether it has a component type. [code]c[/code] is the name of the component type, like "HoldableDataComponent".
func has_component(c:String) -> bool:
	return get_component(c) != null


## Gets the first component of a type. [code]c[/code] is the name of the component type, like "HoldableDataComponent".
func get_component(c:String) -> ItemDataComponent:
	for child in get_children():
		if child is ItemDataComponent and (child as ItemDataComponent).get_type() == c:
			return child as ItemDataComponent
	return null


func save() -> Dictionary:
	dirty = false
	var weapon_data := get_component("WeaponDataComponent") as WeaponDataComponent
	return {
		"weapon_runtime" = weapon_data.runtime_state.duplicate(true) if weapon_data else {},
		"contained_inventory" = str(contained_inventory),
		"item_owner" = str(item_owner),
		"stolen" = stolen,
		"worth" = worth,
		"durability" = durability,
	}


func load_data(data:Dictionary) -> void:
	# Cancel a pending drop even when an older snapshot omits containment.
	_containment_revision += 1
	var weapon_data := get_component("WeaponDataComponent") as WeaponDataComponent
	if weapon_data:
		var state:Variant = data.get("weapon_runtime", {})
		weapon_data.runtime_state = state.duplicate(true) if state is Dictionary else {}
	var ci = data.get("contained_inventory", null)
	if ci != null:
		contained_inventory = StringName(ci)
	var io = data.get("item_owner", null)
	if io != null:
		item_owner = StringName(io)
	var st = data.get("stolen", null)
	if st != null:
		stolen = bool(st)
	var w = data.get("worth", null)
	if w != null:
		worth = int(w)
	var d = data.get("durability", null)
	if d != null:
		durability = float(d)
	if in_inventory and psc:
		psc.despawn()
	dirty = false


func get_translated_name() -> String:
	var t = tr(parent_entity.name)
	if t == parent_entity.name:
		return tr(parent_entity.form_id)
	else :
		return t


func gather_debug_info() -> String:
	return """
[b]ItemComponent[/b]
	Contained Inventory: %s
	Owner: %s
	Quest Item?: %s
	Worth: %s
	Stolen: %s
	""" % [
		contained_inventory if in_inventory else "None",
		item_owner,
		quest_item,
		worth,
		stolen
	]


func get_dependencies() -> Array[String]:
	return [
		"PuppetSpawnerComponent",
		"InteractiveComponent"
	]
