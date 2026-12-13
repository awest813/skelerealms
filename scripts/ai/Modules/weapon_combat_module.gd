class_name WeaponCombatModule
extends AIModule
## Drives an NPC's [WeaponComponent] during combat: reloads when empty and fires
## when ready and the target is within engagement range.
##
## This is the NPC counterpart of the player's [WeaponController]. It makes the
## weapon *decision* (consume ammo, start reloads), gates fire on a line-of-sight
## raycast and a suppression value, and emits [signal request_shot] so the puppet
## or a controller resolves aim and the actual hit through [HitPipeline]. Cover
## selection, squad tactics and suppression sources are game concerns layered on
## top via [signal line_of_sight_blocked] and [method add_suppression] — the
## framework stays genre-agnostic.


## Seconds between weapon decisions.
@export var decision_interval: float = 0.3
## Maximum range at which the NPC will engage with its weapon.
@export var engage_range: float = 60.0
## Whether a physics raycast must be clear before the NPC fires. Walls treated
## as cover block the shot and emit [signal line_of_sight_blocked].
@export var require_line_of_sight: bool = true
## Height above the shooter's entity position used as the LOS ray origin.
@export var los_from_height: float = 1.5
## Height above the target's entity position used as the LOS ray target.
@export var los_to_height: float = 1.2
## Physics layers that block line of sight (walls, props, vehicles).
@export_flags_3d_physics var los_collision_mask: int = 0xFFFFFFFF
## Suppression units lost per second. Set to 0 to keep suppression permanent.
@export var suppression_decay: float = 1.0
## Suppression at or above this value holds fire. 0 disables the hold.
@export var suppression_hold_threshold: float = 1.0

## Emitted when the NPC releases a shot; the consumer resolves the hit.
signal request_shot(action: CombatAction, target_ref: StringName)
## Emitted when line of sight is blocked. The game can use this to seek cover
## or reposition instead of firing blindly.
signal line_of_sight_blocked(target_ref: StringName)

var _decision_timer: float = 0.0
var _weapon: WeaponComponent
## Current suppression; incoming fire (or scripted events) raises it, time
## lowers it. At [member suppression_hold_threshold] the NPC stops firing.
var suppression: float = 0.0


func initialize() -> void:
	if _npc and _npc.parent_entity:
		_weapon = _npc.parent_entity.get_component("WeaponComponent") as WeaponComponent


func _process(delta: float) -> void:
	if not is_finite(delta) or delta < 0: return
	# Suppression decays even outside combat so an NPC that breaks contact
	# eventually recovers.
	if suppression > 0.0 and suppression_decay > 0.0:
		suppression = maxf(suppression - suppression_decay * delta, 0.0)
	if not is_instance_valid(_npc) or not _npc.in_combat or not is_instance_valid(_npc.parent_entity):
		return
	if not is_instance_valid(_weapon) or _weapon.equipped == null or not _weapon._owner_available():
		return
	_decision_timer += delta
	if _decision_timer < maxf(0.05, decision_interval if is_finite(decision_interval) else 0.3):
		return
	_decision_timer = 0.0
	_decide()


## Raise suppression by [param amount] (e.g. from nearby incoming fire).
func add_suppression(amount: float) -> void:
	if not is_finite(amount) or amount <= 0.0:
		return
	suppression += amount


func _decide() -> void:
	if not is_instance_valid(_npc) or not is_instance_valid(_npc.parent_entity) or not is_instance_valid(_weapon) or not _weapon._owner_available() or _weapon.equipped == null: return
	if not _weapon.equipped.validate().is_empty(): return
	var target_ref := _npc.refresh_combat_target()
	if target_ref == &"":
		return
	var target := SKEntityManager.instance.get_entity(target_ref) if SKEntityManager.instance else null
	if not target:
		_npc.end_combat()
		return
	if target.world != _npc.parent_entity.world: return
	var vitals := target.get_node_or_null("VitalsComponent") as VitalsComponent
	if vitals and vitals.is_dead:
		_npc.end_combat()
		return
	# Reload priority when the weapon is empty. Reloading does not need range
	# or a clear head: a pinned-down or distant NPC uses the lull to reload.
	if _weapon.equipped.uses_ammo() and _weapon.get_ready_ammo() == 0:
		if _weapon.get_reserve_ammo() > 0:
			_weapon.start_reload()
		return

	var dist := _npc.parent_entity.position.distance_to(target.position)
	if not is_finite(dist) or not is_finite(engage_range) or dist > minf(engage_range, _weapon.equipped.attack_action.hitscan_range):
		return
	if suppression_hold_threshold > 0.0 and suppression >= suppression_hold_threshold:
		return

	if require_line_of_sight and not has_line_of_sight(target):
		line_of_sight_blocked.emit(target_ref)
		return

	if _weapon.can_fire():
		var result := _weapon.try_fire()
		if result == WeaponComponent.FireResult.FIRED:
			if not _weapon.last_shot.is_empty(): request_shot.emit(_weapon.last_shot.action, target_ref)


## Whether the NPC has a clear physics ray to [param target]. Returns true when
## no world is available (headless unit tests / entities out of the scene),
## preserving the previous fire-when-ready behaviour.
func has_line_of_sight(target: SKEntity) -> bool:
	if not is_instance_valid(_npc) or not is_instance_valid(_npc.parent_entity) or not is_instance_valid(target):
		return false
	var source := _npc.parent_entity
	var space := _get_space_state(source)
	if space == null:
		return true
	var from := source.position + Vector3.UP * los_from_height
	var to := target.position + Vector3.UP * los_to_height
	var exclude := _collect_collision_rids(source)
	exclude.append_array(_collect_collision_rids(target))
	var query := PhysicsRayQueryParameters3D.create(from, to, los_collision_mask, exclude)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return space.intersect_ray(query).is_empty()


func _get_space_state(entity: SKEntity) -> PhysicsDirectSpaceState3D:
	var spawner := entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	if spawner and is_instance_valid(spawner.puppet) and spawner.puppet is Node3D and spawner.puppet.is_inside_tree():
		return spawner.puppet.get_world_3d().direct_space_state
	if not entity.is_inside_tree():
		return null
	var world := entity.get_viewport().world_3d
	return world.direct_space_state if world else null


func _collect_collision_rids(entity: SKEntity) -> Array[RID]:
	var rids: Array[RID] = []
	for node in entity.find_children("*", "CollisionObject3D", true, false):
		rids.append((node as CollisionObject3D).get_rid())
	var spawner := entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
	if spawner and is_instance_valid(spawner.puppet):
		var puppet := spawner.puppet
		if puppet is CollisionObject3D: rids.append(puppet.get_rid())
		for node in puppet.find_children("*", "CollisionObject3D", true, false):
			var rid:RID = node.get_rid()
			if not rids.has(rid): rids.append(rid)
	return rids


func get_type() -> String:
	return "WeaponCombatModule"
