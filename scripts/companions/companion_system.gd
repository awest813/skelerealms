extends Node
## Autoload singleton: the companion roster, follow orders, and affinity.
##
## Companion state itself lives on [CompanionComponent] (saved with its
## entity), so this system keeps no save data — the roster is always derived
## live from the entity manager, which also means it can never drift.
## NOTE: intentionally no class_name — like GameInfo and SaveSystem, the
## autoload instance is referenced dynamically by name.


## Emitted when an NPC joins the party.
signal companion_recruited(ref_id: StringName)
## Emitted on dismissal. sent_home is false when no home was set.
signal companion_dismissed(ref_id: StringName, sent_home: bool)
## Emitted when follow/wait orders change.
signal follow_state_changed(ref_id: StringName, following: bool)
## Emitted on every affinity change: companion, old, new, reason.
signal affinity_changed(ref_id: StringName, old_value: int, new_value: int, reason: String)
## Emitted when affinity crosses a band boundary (see LEVELS).
signal affinity_milestone(ref_id: StringName, level: String)
## Emitted when affinity bottoms out and the companion walks away.
signal companion_left(ref_id: StringName)


## Affinity bands, lowest first: [ceiling_exclusive_upper... ] — see level_for().
## FRACTURED: -100..-50 (walks away), WARY: -49..-1, NEUTRAL: 0..24,
## TRUSTED: 25..59 (perk hook), SWORN: 60..100 (companion-quest hook).
const LEVELS := ["FRACTURED", "WARY", "NEUTRAL", "TRUSTED", "SWORN"]

## Max simultaneously recruited companions. Games override per party design.
var max_party_size: int = 2
## When true, companions whose affinity is FRACTURED refuse to (re)join until
## their affinity recovers, and dead NPCs can never be recruited.
var refuse_fractured: bool = true
## Whether recruited companions join the player's fights (see [method assist_player]).
var combat_assist: bool = true
## Only companions within this distance of the player join a fight. 0 = any distance.
var assist_range: float = 60.0
## Affinity lost per volley of player friendly fire (rate-limited to once per
## [member friendly_fire_cooldown] seconds per companion). 0 disables.
var friendly_fire_affinity: int = 1
var friendly_fire_cooldown: float = 3.0
var _last_friendly_fire: Dictionary = {}

## Emitted when a companion engages an enemy on the player's behalf.
signal companion_assisting(ref_id: StringName, enemy_ref: StringName)


## Band name for an affinity value.
static func level_for(affinity: int) -> String:
	if affinity <= -50:
		return "FRACTURED"
	if affinity < 0:
		return "WARY"
	if affinity < 25:
		return "NEUTRAL"
	if affinity < 60:
		return "TRUSTED"
	return "SWORN"


## CompanionComponent for a ref, or null (unknown ref, no component).
## Uses entities.has() first so misses stay silent (no warning spam).
func get_companion(ref_id: StringName) -> CompanionComponent:
	var manager := SKEntityManager.instance
	if manager == null or not manager.entities.has(ref_id):
		return null
	var entity: SKEntity = manager.entities[ref_id]
	if entity == null or not is_instance_valid(entity):
		return null
	if not entity.has_component("CompanionComponent"):
		return null
	return entity.get_component("CompanionComponent") as CompanionComponent


## Currently recruited companion refs, in registry order.
func get_party() -> Array:
	var party := []
	var manager := SKEntityManager.instance
	if manager == null:
		return party
	for ref in manager.entities:
		var comp := get_companion(ref)
		if comp and comp.recruited:
			party.append(ref)
	return party


## Whether [param ref_id] is currently a recruited companion.
func is_companion(ref_id: StringName) -> bool:
	var comp := get_companion(ref_id)
	return comp != null and comp.recruited


## Send every able, nearby recruited companion after [param enemy_ref].
## Called automatically when an NPC targets the player, when the player is hit
## and when the player strikes someone who fights back. Companions, the player
## and dead enemies are never targeted. Returns how many companions engaged.
func assist_player(enemy_ref: StringName) -> int:
	if not combat_assist or enemy_ref == &"" or is_companion(enemy_ref) or CovenSystem.is_player(enemy_ref):
		return 0
	var manager := SKEntityManager.instance
	if manager == null:
		return 0
	var enemy := manager.get_entity(enemy_ref)
	if enemy == null or _is_dead(enemy):
		return 0
	var player := CovenSystem.find_player()
	var engaged := 0
	for ref in get_party():
		if _engage(ref, enemy, player):
			engaged += 1
	return engaged


func _engage(ref: StringName, enemy: SKEntity, player: SKEntity) -> bool:
	var comp := get_companion(ref)
	if comp == null or not comp.recruited:
		return false
	var entity := comp.parent_entity
	if entity == null or _is_dead(entity) or entity.world != enemy.world:
		return false
	if player and assist_range > 0.0 and entity.world == player.world \
			and entity.position.distance_to(player.position) > assist_range:
		return false
	var npc := entity.get_node_or_null("NPCComponent") as NPCComponent
	if npc == null:
		return false
	npc.add_enemy(enemy.name)
	if not npc.in_combat or npc.get_combat_target() == &"":
		npc.set_combat_target(enemy.name)
	companion_assisting.emit(ref, enemy.name)
	return true


## A companion was hit by the player. Costs [member friendly_fire_affinity]
## affinity at most once per [member friendly_fire_cooldown] seconds.
func on_friendly_fire(ref_id: StringName) -> void:
	if friendly_fire_affinity <= 0 or not is_companion(ref_id):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _last_friendly_fire.has(ref_id) and now - float(_last_friendly_fire[ref_id]) < friendly_fire_cooldown:
		return
	_last_friendly_fire[ref_id] = now
	adjust_affinity(ref_id, -friendly_fire_affinity, "friendly_fire")


## Connect to the player's [DamageableComponent] so companions retaliate when
## the player is hit. Called by the follow module; safe to call repeatedly.
func watch_player() -> void:
	var player := CovenSystem.find_player()
	if player == null:
		return
	var damageable := player.get_node_or_null("DamageableComponent") as DamageableComponent
	if damageable and not damageable.damaged.is_connected(_on_player_damage):
		damageable.damaged.connect(_on_player_damage)


func _on_player_damage(info: DamageInfo) -> void:
	if info and info.offender != "":
		on_player_damaged(StringName(info.offender))


## The player took damage from [param attacker_ref]: companions retaliate.
func on_player_damaged(attacker_ref: StringName) -> void:
	assist_player(attacker_ref)


## The player struck [param victim_ref]. Companions join only when the victim
## is fighting the player (or hostile to them), not after a stray hit on a
## bystander.
func on_player_attacked(victim_ref: StringName) -> void:
	var manager := SKEntityManager.instance
	var victim := manager.get_entity(victim_ref) if manager else null
	if victim == null:
		return
	var npc := victim.get_node_or_null("NPCComponent") as NPCComponent
	var player := CovenSystem.find_player()
	var fighting_back := npc != null and npc.in_combat and player != null and npc.get_combat_target() == StringName(player.name)
	if fighting_back or (player != null and CovenSystem.is_hostile_to(victim, player)):
		assist_player(victim_ref)


static func _is_dead(entity: SKEntity) -> bool:
	var vitals := entity.get_node_or_null("VitalsComponent") as VitalsComponent
	return vitals != null and vitals.is_dead


## Recruit an NPC. Captures home (world + position) when unset.
## Returns false for unknown/non-companion refs and full parties.
func recruit(ref_id: StringName) -> bool:
	var comp := get_companion(ref_id)
	if comp == null:
		push_warning("CompanionSystem: cannot recruit unknown '%s'." % ref_id)
		return false
	if comp.recruited:
		return true
	var reason := can_recruit(ref_id)
	if not reason.is_empty():
		return false
	var entity: SKEntity = comp.parent_entity
	var vitals := entity.get_node_or_null("VitalsComponent") as VitalsComponent if entity else null
	if vitals and vitals.is_dead:
		return false
	if comp.home_world.is_empty() and entity:
		comp.home_world = entity.world
		comp.home_position = entity.position
	comp.recruited = true
	comp.following = true
	watch_player()
	companion_recruited.emit(ref_id)
	return true


## Why [param ref_id] cannot be recruited right now ("" when it can):
## "unknown", "dead", "fractured" or "party_full". Already-recruited returns "".
func can_recruit(ref_id: StringName) -> String:
	var comp := get_companion(ref_id)
	if comp == null:
		return "unknown"
	if comp.recruited:
		return ""
	var entity: SKEntity = comp.parent_entity
	if entity and entity.has_component("VitalsComponent"):
		var vitals := entity.get_component("VitalsComponent") as VitalsComponent
		if vitals and vitals.is_dead:
			return "dead"
	if refuse_fractured and level_for(comp.affinity) == "FRACTURED":
		return "fractured"
	if get_party().size() >= max_party_size:
		return "party_full"
	return ""


## Dismiss back home when a home is set. Returns false when not recruited.
func dismiss(ref_id: StringName, send_home: bool = true) -> bool:
	var comp := get_companion(ref_id)
	if comp == null or not comp.recruited:
		return false
	comp.recruited = false
	comp.following = false
	var went_home := false
	if send_home and not comp.home_world.is_empty():
		var entity: SKEntity = comp.parent_entity
		if entity:
			if entity.has_component("TeleportComponent"):
				(entity.get_component("TeleportComponent") as TeleportComponent).teleport(comp.home_world, comp.home_position)
			else:
				entity.world = comp.home_world
				entity.position = comp.home_position
			went_home = true
	companion_dismissed.emit(ref_id, went_home)
	return true


## Order a recruited companion to follow (true) or wait (false).
func set_following(ref_id: StringName, following: bool) -> bool:
	var comp := get_companion(ref_id)
	if comp == null or not comp.recruited:
		return false
	if comp.following == following:
		return true
	comp.following = following
	if not following:
		var spawner := comp.parent_entity.get_node_or_null("PuppetSpawnerComponent") as PuppetSpawnerComponent
		if spawner and spawner.puppet is Node3D and spawner.puppet.has_method("set_movement_target"):
			spawner.puppet.call("set_movement_target", spawner.puppet.global_position)
	follow_state_changed.emit(ref_id, following)
	return true


## Transfer gear through the same ownership transaction used by other inventories.
func transfer_gear(ref_id:StringName, player_inventory:InventoryComponent, item_id:StringName, give:bool) -> bool:
	var comp := get_companion(ref_id)
	if not comp or not comp.recruited or not is_instance_valid(player_inventory):
		return false
	var cargo := comp.parent_entity.get_node_or_null("InventoryComponent") as InventoryComponent
	if not cargo:
		return false
	if give:
		return comp.can_carry() and player_inventory.transfer_item_to(cargo, String(item_id))
	return cargo.transfer_item_to(player_inventory, String(item_id))


func set_home(ref_id:StringName, world:StringName, position:Vector3) -> bool:
	var comp := get_companion(ref_id)
	if not comp or world.is_empty() or not position.is_finite():
		return false
	comp.home_world = String(world)
	comp.home_position = position
	return true


## Current affinity (0 for unknown refs).
func get_affinity(ref_id: StringName) -> int:
	var comp := get_companion(ref_id)
	return comp.affinity if comp else 0


## Affinity band name ("NEUTRAL" for unknown refs).
func get_affinity_level(ref_id: StringName) -> String:
	return level_for(get_affinity(ref_id))


## Adjust affinity, clamped to -100..100. Entering FRACTURED dismisses
## the companion home and emits companion_left. Milestone crossings emit
## affinity_milestone — the game applies perk/quest hooks there.
func adjust_affinity(ref_id: StringName, delta: int, reason: String = "") -> bool:
	var comp := get_companion(ref_id)
	if comp == null:
		return false
	var old := comp.affinity
	var new_value := clampi(old + delta, -100, 100)
	if new_value == old:
		return true
	comp.affinity = new_value
	affinity_changed.emit(ref_id, old, new_value, reason)
	if level_for(old) != level_for(new_value):
		affinity_milestone.emit(ref_id, level_for(new_value))
	if level_for(new_value) == "FRACTURED" and level_for(old) != "FRACTURED":
		dismiss(ref_id, true)
		companion_left.emit(ref_id)
	return true
