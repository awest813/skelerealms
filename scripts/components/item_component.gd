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
var stolen:bool ## If this has been stolen or not.
var durability:float ## This item's durability, if your game has condition/durability mechanics like Fallout or Morrowind.
var psc:PuppetSpawnerComponent
var inv:InteractiveComponent


## Shorthand to get an item component for an entity by ID.
static func get_item_component(id:StringName) -> ItemComponent:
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
## Returns true (theft) when the item has an owner and the entity does not
## share a coven with friendly-or-better disposition toward the owner's covens.
func _is_theft_for(entity_ref:StringName) -> bool:
	if item_owner == &"":
		return false
	if entity_ref == item_owner:
		return false
	
	# Check coven relationships between entity and owner
	var entity := SKEntityManager.instance.get_entity(entity_ref)
	var owner_entity := SKEntityManager.instance.get_entity(item_owner)
	if not entity or not owner_entity:
		return true # no relationship data — assume theft
	
	var entity_covens:CovensComponent = entity.get_component("CovensComponent") as CovensComponent
	var owner_covens:CovensComponent = owner_entity.get_component("CovensComponent") as CovensComponent
	if not entity_covens or not owner_covens:
		return true
	
	# For each coven the entity belongs to, check disposition toward the owner's covens
	for coven_id in entity_covens.covens:
		var coven:Coven = CovenSystem.get_coven(coven_id)
		if not coven:
			continue
		var opinions:Array[int] = coven.get_coven_opinions(owner_covens.covens.keys())
		for opinion in opinions:
			var disposition = coven.get_disposition(opinion)
			if disposition == Coven.Disposition.FRIENDLY or disposition == Coven.Disposition.ALLIED:
				return false
	
	return true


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
## Validates the destination before committing; an invalid destination drops
## the item into the world rather than losing it.
func move_to_inventory(refID:StringName) -> void:
	var mgr := SKEntityManager.instance
	if not mgr:
		push_error("ItemComponent: SKEntityManager not available; cannot move item '%s'." % parent_entity.name)
		return

	# drop if moved to inventory is empty
	if refID == &"":
		drop()
		return

	# Validate the destination before removing from the source.
	var target := mgr.get_entity(refID)
	var target_ic := target.get_component("InventoryComponent") as InventoryComponent if target else null
	if not target_ic:
		push_warning("ItemComponent: '%s' has no InventoryComponent; dropping item '%s' instead." % [refID, parent_entity.name])
		drop()
		return

	# remove from inventory if we are in one
	if in_inventory:
		var source := mgr.get_entity(contained_inventory)
		var source_ic := source.get_component("InventoryComponent") as InventoryComponent if source else null
		if source_ic:
			source_ic.remove_from_inventory(parent_entity.name)

	if not target_ic.add_to_inventory(parent_entity.name):
		push_warning("ItemComponent: inventory '%s' refused item '%s'; dropping instead." % [refID, parent_entity.name])
		drop()
		return

	contained_inventory = refID

	if psc:
		psc.despawn()


## Drop this on the ground.
func drop() -> void:
	var e:SKEntity = SKEntityManager.instance.get_entity(contained_inventory) if contained_inventory != NONE else null
	# Use the entity's forward direction (-Z in Godot) for drop direction
	var drop_forward := -Basis(e.rotation).z.normalized() if e else -Basis(parent_entity.rotation).z.normalized()
	# This whole bit is genericizing dropping the item in front of the player. It's meant to be used with the player, it should work with anything with a puppet.
	if in_inventory:
		var container := SKEntityManager.instance.get_entity(contained_inventory)
		var container_ic := container.get_component(&"InventoryComponent") if container else null
		if container_ic:
			container_ic.remove_from_inventory(parent_entity.name)

	# raycast in front of puppet if possible to do wall check
	if e and e.in_scene and psc:
		if psc.puppet:
			# construct raycast
			var from = parent_entity.position + Vector3(0, 1.5, 0)
			var to = parent_entity.position + Vector3(0, 1.5, 0) + (drop_forward * DROP_DISTANCE)
			var query = PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, SkeleRealmsGlobal.get_child_rids(psc.puppet))
			await get_tree().physics_frame
			var space = (psc.puppet as Node3D).get_world_3d().direct_space_state
			var res = space.intersect_ray(query)
			if res.is_empty():
				# spawn in front
				parent_entity.position = to
				contained_inventory = NONE
				psc.spawn()
				return
			else:
				# if hit something, spawn at hit position, offset by item radius
				var hit_pos:Vector3 = res["position"]
				var hit_normal:Vector3 = res.get("normal", -drop_forward).normalized()
				if item_radius > 0.0:
					hit_pos += hit_normal * item_radius
				parent_entity.position = hit_pos
				contained_inventory = NONE
				psc.spawn()
				return

	parent_entity.position = parent_entity.position + Vector3(0, 1.5, 0)

	contained_inventory = NONE
	if psc:
		psc.spawn()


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
	return {
		"contained_inventory" = str(contained_inventory),
		"item_owner" = str(item_owner),
		"stolen" = stolen,
		"worth" = worth,
		"durability" = durability,
	}


func load_data(data:Dictionary) -> void:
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
