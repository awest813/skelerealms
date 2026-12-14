class_name HitPipeline
extends RefCounted
## Resolves combat hits by checking invincibility, blocking, parrying,
## applying resistances, delivering damage, and processing poise/stagger.
##
## This is a stateless utility — call [method resolve_hit] or
## [method resolve_hitscan] from hitbox callbacks or hitscan checks.


const MAX_HITSCAN_PROJECTILES := 64


## Result of a hit resolution.
enum HitResult {
	LANDED,     ## Normal hit — damage applied.
	BLOCKED,    ## Target was blocking — reduced or no damage.
	PARRIED,    ## Target was in parry window — special response.
	INVINCIBLE, ## Target was invincible (i-frames) — no effect.
	MISSED,     ## No valid target found (hitscan only).
}


## Resolve a melee/AOE hit between a hitbox and hurtbox.
## Returns the [enum HitResult].
static func resolve_hit(
	hitbox:SKHitbox,
	hurtbox:SKHurtbox,
	action:CombatAction,
	offender_name:String,
	source_weapon:StringName = &"",
	damage_scale:float = 1.0,
) -> HitResult:
	if SKEntityManager.instance == null or hitbox == null or hurtbox == null or action == null or not action.validate().is_empty():
		return HitResult.MISSED
	if hurtbox.owner_entity_ref == StringName(offender_name) or not is_finite(damage_scale) or damage_scale < 0.0:
		return HitResult.MISSED
	var target_entity := SKEntityManager.instance.get_entity(hurtbox.owner_entity_ref)
	if not target_entity:
		return HitResult.MISSED
	var vitals := target_entity.get_node_or_null("VitalsComponent") as VitalsComponent
	if vitals and vitals.is_dead:
		return HitResult.MISSED

	var combatant:CombatantComponent = target_entity.get_component("CombatantComponent") as CombatantComponent

	# I-frame check
	if combatant and combatant.invincible:
		return HitResult.INVINCIBLE

	# Parry check — parried hits deal no damage and notify the attacker.
	if combatant and combatant.parrying:
		combatant.parry_landed.emit(hitbox)
		return HitResult.PARRIED

	# Build damage packet
	var packet := action.build_damage_packet(offender_name, source_weapon)
	if not is_equal_approx(damage_scale, 1.0):
		for key in packet.damage_effects:
			packet.damage_effects[key] *= damage_scale
	# Perk/feat damage modifiers (attacker's "damage_dealt*" and the
	# target's "damage_taken*" stats).
	PerkSystem.modify_damage(packet, _loaded_entity(offender_name), target_entity, action)

	# Block check — blocked hits still deal reduced damage and poise damage.
	var is_blocked := combatant != null and combatant.blocking
	if is_blocked:
		for key in packet.damage_effects:
			packet.damage_effects[key] *= combatant.block_damage_multiplier
		combatant.block_hit.emit(hitbox)

	# Apply hurtbox region multiplier
	if not is_zero_approx(hurtbox.damage_multiplier - 1.0):
		for key in packet.damage_effects:
			packet.damage_effects[key] *= hurtbox.damage_multiplier

	# Apply resistances
	if combatant:
		packet = combatant.apply_resistances(packet)

	# Deliver damage through existing pipeline
	var damageable:DamageableComponent = target_entity.get_component("DamageableComponent") as DamageableComponent
	if damageable:
		damageable.damage(packet)

	# Process poise (reduced when blocked)
	if combatant:
		var effective_poise_damage := action.poise_damage
		if is_blocked:
			effective_poise_damage *= combatant.block_poise_multiplier
		var poise_broken := combatant.apply_poise_damage(effective_poise_damage)
		if poise_broken:
			var csm:CombatStateMachine = target_entity.get_node_or_null("CombatStateMachine") as CombatStateMachine
			if csm:
				if packet.hit_reaction == &"knockdown":
					csm.apply_knockdown()
				else:
					csm.apply_stagger()

	# Notify the hurtbox
	hurtbox.hurt.emit(hitbox)

	if is_blocked:
		return HitResult.BLOCKED
	return HitResult.LANDED


## Resolve a hitscan (raycast) hit.
## [param space_state]: the physics space to raycast in.
## [param from]: ray origin (e.g. muzzle position).
## [param direction]: normalized ray direction.
## [param action]: the combat action being performed.
## [param offender_name]: the attacker's entity name.
## [param source_weapon]: weapon identifier.
## [param exclude]: RIDs to exclude from the ray (e.g. the shooter).
## [param collision_mask]: physics layers the ray can hit.
## [br]Trigger volumes and other non-damageable areas, the shooter's own
## hurtboxes, and bodies that carry their own hurtboxes do not stop the ray (see
## [method is_shot_pass_through]); it continues to whatever is behind them.
static func resolve_hitscan(
	space_state:PhysicsDirectSpaceState3D,
	from:Vector3,
	direction:Vector3,
	action:CombatAction,
	offender_name:String,
	source_weapon:StringName = &"",
	exclude:Array[RID] = [],
	damage_scale:float = 1.0,
	collision_mask:int = 0xFFFFFFFF,
) -> HitResult:
	if space_state == null or action == null or not action.validate().is_empty() or not from.is_finite() or not direction.is_finite() or not is_finite(damage_scale) or damage_scale < 0.0 or direction.is_zero_approx():
		return HitResult.MISSED
	var to := from + direction.normalized() * action.hitscan_range
	var result := cast_shot_ray(space_state, from, to, exclude, collision_mask, offender_name)
	if result.is_empty():
		return HitResult.MISSED
	return resolve_collision(result.get("collider"), action, offender_name, source_weapon, damage_scale)


## Maximum colliders a single shot ray may pass through before it gives up.
const MAX_PASS_THROUGH := 16


## Cast a shot ray from [param from] to [param to], skipping colliders that
## should not stop a shot (see [method is_shot_pass_through]). Returns the
## intersect_ray dictionary of the first stopping collider, or an empty one.
static func cast_shot_ray(space_state:PhysicsDirectSpaceState3D, from:Vector3, to:Vector3,
	exclude:Array[RID] = [], collision_mask:int = 0xFFFFFFFF, offender_name:String = "") -> Dictionary:
	if space_state == null:
		return {}
	var excluded:Array[RID] = exclude.duplicate()
	for i in MAX_PASS_THROUGH:
		var query := PhysicsRayQueryParameters3D.create(from, to, collision_mask, excluded)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		var hit := space_state.intersect_ray(query)
		if hit.is_empty() or not is_shot_pass_through(hit.get("collider"), offender_name):
			return hit
		excluded.append(hit.get("rid"))
	return {}


## Whether a shot should continue through [param collider] instead of stopping:
## [br]- areas that are neither hurtboxes nor damageable (triggers, perception
##   volumes, hitboxes, interaction zones);
## [br]- the shooter's own hurtboxes;
## [br]- physics bodies with no [code]damage[/code] method that own hurtboxes,
##   so the hurtboxes inside a puppet's movement capsule are reachable.
static func is_shot_pass_through(collider:Object, offender_name:String = "") -> bool:
	if not is_instance_valid(collider):
		return false
	if collider is SKHurtbox:
		return offender_name != "" and (collider as SKHurtbox).owner_entity_ref == StringName(offender_name)
	if collider.has_method("damage"):
		return false
	if collider is Area3D:
		return true
	if collider is PhysicsBody3D:
		return _owns_hurtbox(collider as Node)
	return false


static func _owns_hurtbox(node:Node) -> bool:
	for child in node.get_children():
		if child is SKHurtbox or _owns_hurtbox(child):
			return true
	return false
## Resolve all projectile rays in one hitscan shot. Offsets are horizontal and
## vertical ray slopes around [param direction] (zero is straight ahead).
## Each ray receives the action's full damage and poise values. An empty
## pattern uses one centered ray. The result reports the most effective hit.
static func resolve_hitscan_pattern(
	space_state:PhysicsDirectSpaceState3D,
	from:Vector3,
	direction:Vector3,
	action:CombatAction,
	offender_name:String,
	source_weapon:StringName = &"",
	exclude:Array[RID] = [],
	damage_scale:float = 1.0,
	offsets:PackedVector2Array = PackedVector2Array(),
	up_hint:Vector3 = Vector3.UP,
) -> HitResult:
	if space_state == null or not direction.is_finite() or direction.is_zero_approx():
		return HitResult.MISSED
	if offsets.is_empty():
		return resolve_hitscan(space_state, from, direction, action, offender_name, source_weapon, exclude, damage_scale)
	if not valid_hitscan_pattern(offsets) or not up_hint.is_finite() or not from.is_finite():
		return HitResult.MISSED
	if action == null or not action.validate().is_empty() or not is_finite(damage_scale) or damage_scale < 0.0:
		return HitResult.MISSED
	var forward := direction.normalized()
	var right := forward.cross(up_hint.normalized())
	if right.length_squared() < 0.0001:
		right = forward.cross(Vector3.UP if absf(forward.y) < 0.99 else Vector3.RIGHT)
	right = right.normalized()
	var up := right.cross(forward)
	var contacts:Array[Object] = []
	# Trace the volley first. Retiring a hurtbox in a damage callback must
	# not let a later pellet from the same shot pass through its old position.
	for offset in offsets:
		var ray := forward + right * offset.x + up * offset.y
		var endpoint := from + ray.normalized() * action.hitscan_range
		if endpoint.is_finite() and endpoint != from:
			var contact := cast_shot_ray(space_state, from, endpoint, exclude, 0xFFFFFFFF, offender_name)
			if not contact.is_empty():
				contacts.append(contact.get("collider"))
	var best := HitResult.MISSED
	for collider in contacts:
		if not is_instance_valid(collider):
			continue
		var result := resolve_collision(collider, action, offender_name, source_weapon, damage_scale)
		# The enum is ordered from landed through missed.
		if result < best:
			best = result
	return best


static func valid_hitscan_pattern(offsets:PackedVector2Array) -> bool:
	if offsets.size() > MAX_HITSCAN_PROJECTILES:
		return false
	for offset in offsets:
		if not offset.is_finite():
			return false
	return true


## Deliver a projectile/sweep collision through the same block, resistance,
## poise and damage path used by melee and hitscan attacks.
static func resolve_collision(collider:Object, action:CombatAction, offender_name:String,
	source_weapon:StringName = &"", damage_scale:float = 1.0) -> HitResult:
	if not is_instance_valid(collider) or action == null or not action.validate().is_empty() or not is_finite(damage_scale) or damage_scale < 0.0:
		return HitResult.MISSED
	if not collider:
		return HitResult.MISSED

	# Check if we hit a hurtbox
	if collider is SKHurtbox:
		# Create a lightweight hitbox reference for the pipeline.
		# We only need owner_entity_ref for the self-hit check inside
		# resolve_hit, so a bare RefCounted stand-in is fine.  Using a
		# real SKHitbox without adding it to the tree caused a silent
		# leak because queue_free() is a no-op on orphan nodes.
		var temp_hitbox := SKHitbox.new()
		temp_hitbox.owner_entity_ref = StringName(offender_name)
		var hit_result := resolve_hit(temp_hitbox, collider as SKHurtbox, action, offender_name, source_weapon, damage_scale)
		temp_hitbox.free()
		return hit_result

	# If we hit a damageable world object, apply damage directly
	if collider.has_method("damage"):
		var packet := action.build_damage_packet(offender_name, source_weapon)
		if not is_equal_approx(damage_scale, 1.0):
			for key in packet.damage_effects:
				packet.damage_effects[key] *= damage_scale
		PerkSystem.modify_damage(packet, _loaded_entity(offender_name), null, action)
		collider.damage(packet)
		return HitResult.LANDED

	return HitResult.MISSED


## A loaded entity by ref id, or null. Cache-only: a hit never streams an
## attacker in from the save or disk just to read its perks.
static func _loaded_entity(ref:String) -> SKEntity:
	if ref.is_empty() or SKEntityManager.instance == null:
		return null
	var e:Variant = SKEntityManager.instance.entities.get(StringName(ref))
	return e as SKEntity if is_instance_valid(e) else null
