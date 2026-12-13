extends Node
## Autoload singleton: the perk/feat/trait registry, grant and revoke rules,
## live stat modifiers and active abilities.
##
## Perk definitions live here (registered at startup, like templates);
## grants live on [PerkComponent] (saved with their entity), so this system
## keeps no save data and cannot drift.
## NOTE: intentionally no class_name — like GameInfo and SaveSystem, the
## autoload instance is referenced dynamically by name.


## Emitted when a perk is granted or ranked up: entity ref-ID and perk id.
signal perk_granted(ref_id: StringName, perk_id: StringName)
## Emitted when a rank is removed (revoke / respec). [param rank] is the rank left.
signal perk_revoked(ref_id: StringName, perk_id: StringName, rank: int)
## Emitted when an ability is used.
signal ability_used(ref_id: StringName, ability: StringName)

## Stats the framework itself reads. Multiplier stats start at 1.0:
## [code]stat_add[/code] adds to that (0.1 = +10%) and
## [code]stat_mult[/code] multiplies it.
## [br]- damage_dealt, damage_dealt_<damage type>, damage_dealt_melee,
##   damage_dealt_ranged, damage_dealt_<action tag>: outgoing damage.
## [br]- damage_taken, damage_taken_<damage type>: incoming damage.
## [br]- reload_speed: divides weapon reload time.
## [br]- weapon_spread: multiplies weapon spread and recoil.
## [br]- stamina_cost, mana_cost: multiply combat action costs.
const BUILT_IN_STATS: Array[String] = ["damage_dealt", "damage_dealt_<type>", "damage_dealt_melee",
	"damage_dealt_ranged", "damage_dealt_<tag>", "damage_taken", "damage_taken_<type>",
	"reload_speed", "weapon_spread", "stamina_cost", "mana_cost"]


## perk_id -> Perk. Templates persist across resets.
var _perks: Dictionary = {}


## Register a [Perk] definition. Re-registering replaces it.
func register_perk(perk: Perk) -> void:
	_perks[perk.id] = perk


## Remove a perk definition (mod unloading, test isolation).
func unregister_perk(perk_id: StringName) -> void:
	_perks.erase(perk_id)


## Returns true if a perk is registered.
func has_perk(perk_id: StringName) -> bool:
	return _perks.has(perk_id)


## The registered definition, or null.
func get_perk(perk_id: StringName) -> Perk:
	return _perks.get(perk_id)


## Registered definitions, optionally filtered by kind (-1 = any) and tree.
func get_perks(kind: int = -1, tree: StringName = &"") -> Array[Perk]:
	var out: Array[Perk] = []
	for id in _perks:
		var def: Perk = _perks[id]
		if (kind < 0 or def.kind == kind) and (tree == &"" or def.tree == tree):
			out.append(def)
	return out


func _component(entity: SKEntity) -> PerkComponent:
	if entity == null or not is_instance_valid(entity):
		return null
	return entity.get_node_or_null(^"PerkComponent") as PerkComponent


## Whether an entity currently holds a granted perk.
func entity_has_perk(entity: SKEntity, perk_id: StringName) -> bool:
	var comp := _component(entity)
	return comp != null and comp.granted.has(perk_id)


## Rank an entity holds in a perk (0 when not granted).
func get_rank(entity: SKEntity, perk_id: StringName) -> int:
	var comp := _component(entity)
	return comp.rank_of(perk_id) if comp else 0


# ── Requirements ────────────────────────────────────────────────────────


## Can this entity take (the next rank of) this perk? Returns
## {ok: bool, reason: String} for UI display ("requires level 5", ...).
## [param free] skips the point cost and the trait restriction (used by
## [method grant_free] with requirement checks).
func can_take(entity: SKEntity, perk_id: StringName, free: bool = false) -> Dictionary:
	if entity == null:
		return _no("No entity.")
	if not _perks.has(perk_id):
		return _no("Unknown perk.")
	var comp := _component(entity)
	if comp == null:
		return _no("No perk tracking.")
	var def: Perk = _perks[perk_id]
	var rank := comp.rank_of(perk_id)
	if rank >= maxi(def.max_rank, 1):
		return _no("Already granted." if def.max_rank <= 1 else "Already at max rank.")
	if not free:
		if def.kind == Perk.Kind.TRAIT:
			return _no("Traits are chosen at character creation.")
		if comp.points(def.pool()) < maxi(def.cost, 0):
			return _no("No feat points." if def.kind == Perk.Kind.FEAT else "No perk points.")
	var conflict := _conflict(comp, def)
	if conflict != &"":
		return _no("Conflicts with '%s'." % conflict)
	var skills := entity.get_node_or_null(^"SkillsComponent") as SkillsComponent
	var needed_level := def.level_for_rank(rank + 1)
	if skills:
		if skills.level < needed_level:
			return _no("Requires character level %d." % needed_level)
		for skill_id in def.required_skills:
			if skills.get_skill(StringName(skill_id)) < int(def.required_skills[skill_id]):
				return _no("Requires %s %d." % [skill_id, int(def.required_skills[skill_id])])
	elif needed_level > 0 or not def.required_skills.is_empty():
		return _no("No skills to qualify with.")
	if not def.required_attributes.is_empty():
		var attrs := entity.get_node_or_null(^"AttributesComponent") as AttributesComponent
		if attrs == null:
			return _no("No attributes to qualify with.")
		for attr in def.required_attributes:
			if int((attrs.attributes as Dictionary).get(attr, 0)) < int(def.required_attributes[attr]):
				return _no("Requires %s %d." % [attr, int(def.required_attributes[attr])])
	for req in def.required_perks:
		if not comp.granted.has(req):
			return _no("Requires perk '%s'." % req)
	return {"ok": true, "reason": ""}


func _no(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


## A held perk that excludes [param def] (or that it excludes), or &"".
func _conflict(comp: PerkComponent, def: Perk) -> StringName:
	for held in comp.granted:
		if held == def.id:
			continue
		if def.excludes.has(held):
			return held
		var other: Perk = _perks.get(held)
		if other and other.excludes.has(def.id):
			return held
	return &""


# ── Granting and revoking ───────────────────────────────────────────────


## Buy the next rank of a perk or feat: spend its cost, record it, apply
## effects. Returns false (with a warning) when [method can_take] fails.
func grant(entity: SKEntity, perk_id: StringName) -> bool:
	var check := can_take(entity, perk_id)
	if not bool(check["ok"]):
		push_warning("PerkSystem: cannot grant '%s': %s" % [perk_id, str(check["reason"])])
		return false
	var def: Perk = _perks[perk_id]
	var comp := _component(entity)
	var cost := maxi(def.cost, 0)
	comp.add_points(def.pool(), -cost)
	comp.paid[perk_id] = int(comp.paid.get(perk_id, 0)) + cost
	_add_rank(entity, comp, def)
	return true


## Grant the next rank without spending points: traits, origins, quest
## rewards. Exclusions and max rank always apply; other requirements only
## with [param check_requirements].
func grant_free(entity: SKEntity, perk_id: StringName, check_requirements: bool = false) -> bool:
	var comp := _component(entity)
	var def: Perk = _perks.get(perk_id)
	if comp == null or def == null:
		return false
	if check_requirements:
		var check := can_take(entity, perk_id, true)
		if not bool(check["ok"]):
			push_warning("PerkSystem: cannot grant '%s': %s" % [perk_id, str(check["reason"])])
			return false
	elif comp.rank_of(perk_id) >= maxi(def.max_rank, 1) or _conflict(comp, def) != &"":
		return false
	_add_rank(entity, comp, def)
	return true


func _add_rank(entity: SKEntity, comp: PerkComponent, def: Perk) -> void:
	var rank := comp.rank_of(def.id) + 1
	if not comp.granted.has(def.id):
		comp.granted.append(def.id)
	comp.ranks[def.id] = rank
	comp.dirty = true
	_apply_rank_effects(entity, def, 1.0)
	perk_granted.emit(entity.name, def.id)


## Perks that hold [param perk_id] as a requirement, among those granted.
func dependents(entity: SKEntity, perk_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var comp := _component(entity)
	if comp == null:
		return out
	for held in comp.granted:
		var def: Perk = _perks.get(held)
		if def and def.required_perks.has(perk_id):
			out.append(held)
	return out


## Remove one rank of a perk, reversing its effects. With [param refund],
## points paid for that rank go back to the pool. Refused (false) while
## another granted perk requires it, unless it keeps at least one rank.
func revoke(entity: SKEntity, perk_id: StringName, refund: bool = true) -> bool:
	var comp := _component(entity)
	if comp == null or not comp.granted.has(perk_id):
		return false
	var def: Perk = _perks.get(perk_id)
	var rank := comp.rank_of(perk_id)
	if rank <= 1 and not dependents(entity, perk_id).is_empty():
		return false
	if def:
		_apply_rank_effects(entity, def, -1.0)
		if refund:
			var back := mini(int(comp.paid.get(perk_id, 0)), maxi(def.cost, 0))
			if back > 0:
				comp.paid[perk_id] = int(comp.paid[perk_id]) - back
				comp.add_points(def.pool(), back)
	if rank <= 1:
		comp.granted.erase(perk_id)
		comp.ranks.erase(perk_id)
		comp.paid.erase(perk_id)
	else:
		comp.ranks[perk_id] = rank - 1
	comp.dirty = true
	perk_revoked.emit(entity.name, perk_id, rank - 1)
	return true


## Refund every bought perk and feat rank (free grants such as traits and
## origin perks stay). Returns the number of ranks removed.
func respec(entity: SKEntity) -> int:
	var comp := _component(entity)
	if comp == null:
		return 0
	var removed := 0
	var progress := true
	while progress:
		progress = false
		for held in comp.granted.duplicate():
			if int(comp.paid.get(held, 0)) <= 0:
				continue
			var def: Perk = _perks.get(held)
			var cost := maxi(def.cost, 1) if def else 1
			# Remove only the paid ranks; keep any rank granted for free.
			while int(comp.paid.get(held, 0)) >= cost and comp.granted.has(held) and revoke(entity, held):
				removed += 1
				progress = true
	return removed


## Apply the immediate effects of one rank of a perk (vital_max raises the
## max and heals alongside). Kept for [Origin] and existing callers.
func apply_effects(entity: SKEntity, perk_id: StringName) -> void:
	var def: Perk = _perks.get(perk_id)
	if entity == null or def == null:
		return
	_apply_rank_effects(entity, def, 1.0)


## Apply ([param direction] 1) or reverse (-1) one rank of immediate effects.
## Passive effects (stats, skill bonuses, XP rates, flags) are read live.
func _apply_rank_effects(entity: SKEntity, def: Perk, direction: float) -> void:
	var vitals := entity.get_node_or_null(^"VitalsComponent") as VitalsComponent
	if vitals == null:
		return
	for effect: PerkEffect in def.effects:
		if effect == null or effect.type != "vital_max":
			continue
		var key := "max_%s" % effect.vital
		var new_max := maxf(float((vitals.vitals as Dictionary).get(key, 100.0)) + effect.amount * direction, 1.0)
		(vitals.vitals as Dictionary)[key] = new_max
		var change := effect.amount * direction
		match effect.vital:
			"health":
				if direction > 0.0 or vitals.vitals.health > new_max:
					vitals.change_health(change if direction > 0.0 else new_max - vitals.vitals.health)
			"moxie":
				if direction > 0.0 or vitals.vitals.moxie > new_max:
					vitals.change_moxie(change if direction > 0.0 else new_max - vitals.vitals.moxie)
			"will":
				if direction > 0.0 or vitals.vitals.will > new_max:
					vitals.change_will(change if direction > 0.0 else new_max - vitals.vitals.will)
		vitals.dirty = true


# ── Live effects ────────────────────────────────────────────────────────


## Iterate granted effects of one type: calls [param visit] with
## (effect, rank) for each.
func _each_effect(entity: SKEntity, type: String, visit: Callable) -> void:
	var comp := _component(entity)
	if comp == null:
		return
	for pid in comp.granted:
		var def: Perk = _perks.get(pid)
		if def == null:
			continue
		var rank := comp.rank_of(pid)
		for effect: PerkEffect in def.effects:
			if effect and effect.type == type:
				visit.call(effect, rank)


## Multiplied skill-XP rate from granted perks (1.0 baseline).
## Consulted by SkillsComponent on every award.
func skill_xp_rate(entity: SKEntity, skill: StringName) -> float:
	var mult := [1.0]
	_each_effect(entity, "skill_xp_rate", func(effect: PerkEffect, rank: int) -> void:
		if effect.skill_id == &"" or effect.skill_id == skill:
			mult[0] *= pow(effect.multiplier, rank))
	return mult[0]


## Levels granted perks add to a skill's effective level.
func skill_bonus(entity: SKEntity, skill: StringName) -> int:
	var total := [0.0]
	_each_effect(entity, "skill_bonus", func(effect: PerkEffect, rank: int) -> void:
		if effect.skill_id == skill:
			total[0] += effect.amount * rank)
	return int(round(total[0]))


## A stat after perk modifiers: (base + Σ stat_add) × Π stat_mult, each
## scaled by rank. Use base 1.0 for multiplier stats (see [constant BUILT_IN_STATS]).
func get_stat(entity: SKEntity, stat: StringName, base: float = 0.0) -> float:
	var add := [0.0]
	var mult := [1.0]
	_each_effect(entity, "stat_add", func(effect: PerkEffect, rank: int) -> void:
		if effect.stat == stat:
			add[0] += effect.amount * rank)
	_each_effect(entity, "stat_mult", func(effect: PerkEffect, rank: int) -> void:
		if effect.stat == stat:
			mult[0] *= pow(effect.multiplier, rank))
	return (base + add[0]) * mult[0]


## Shorthand for a multiplier stat: [method get_stat] with base 1.0,
## clamped at 0.
func multiplier(entity: SKEntity, stat: StringName) -> float:
	return maxf(get_stat(entity, stat, 1.0), 0.0)


## Damage multiplier for one damage type of an attack, combining the
## attacker's outgoing stats and the target's incoming ones.
func damage_multiplier(attacker: SKEntity, target: SKEntity, damage_type: StringName, action: CombatAction) -> float:
	var scale := 1.0
	if attacker:
		scale *= multiplier(attacker, &"damage_dealt") * multiplier(attacker, StringName("damage_dealt_%s" % damage_type))
		if action:
			scale *= multiplier(attacker, &"damage_dealt_ranged" if action.action_type == CombatAction.ActionType.RANGED else &"damage_dealt_melee")
			for tag in action.tags:
				scale *= multiplier(attacker, StringName("damage_dealt_%s" % tag))
	if target:
		scale *= multiplier(target, &"damage_taken") * multiplier(target, StringName("damage_taken_%s" % damage_type))
	return scale


## Scale a damage packet in place for perk modifiers (attacker and/or target
## may be null). Called by [HitPipeline].
func modify_damage(packet: DamageInfo, attacker: SKEntity, target: SKEntity, action: CombatAction) -> void:
	if packet == null or (_component(attacker) == null and _component(target) == null):
		return
	for key in packet.damage_effects:
		packet.damage_effects[key] *= damage_multiplier(attacker, target, key, action)


## Whether any granted perk carries a flag marker.
func has_flag(entity: SKEntity, flag: StringName) -> bool:
	var found := [false]
	_each_effect(entity, "flag", func(effect: PerkEffect, _rank: int) -> void:
		if effect.flag == flag:
			found[0] = true)
	return found[0]


# ── Abilities (active feats) ────────────────────────────────────────────


func _ability_effect(entity: SKEntity, ability: StringName) -> PerkEffect:
	var found: Array = [null]
	_each_effect(entity, "ability", func(effect: PerkEffect, _rank: int) -> void:
		if effect.ability == ability and found[0] == null:
			found[0] = effect)
	return found[0]


## Ability ids granted to an entity.
func get_abilities(entity: SKEntity) -> Array[StringName]:
	var out: Array[StringName] = []
	_each_effect(entity, "ability", func(effect: PerkEffect, _rank: int) -> void:
		if not out.has(effect.ability):
			out.append(effect.ability))
	return out


## Whether an ability can be used now. Returns {ok, reason, cooldown}.
func can_use_ability(entity: SKEntity, ability: StringName) -> Dictionary:
	var effect := _ability_effect(entity, ability)
	if effect == null:
		return {"ok": false, "reason": "Ability not known.", "cooldown": 0.0}
	var comp := _component(entity)
	var left := comp.cooldown_left(ability)
	if left > 0.0:
		return {"ok": false, "reason": "Ready in %.1f s." % left, "cooldown": left}
	if effect.cost_vital != "" and effect.cost_amount > 0.0:
		var vitals := entity.get_node_or_null(^"VitalsComponent") as VitalsComponent
		if vitals == null or float(vitals.vitals.get(effect.cost_vital, 0.0)) < effect.cost_amount:
			return {"ok": false, "reason": "Not enough %s." % effect.cost_vital, "cooldown": 0.0}
	return {"ok": true, "reason": "", "cooldown": 0.0}


## Use an ability: pay its cost, start its cooldown and emit
## [signal ability_used]. The game applies what the ability does.
func use_ability(entity: SKEntity, ability: StringName) -> bool:
	if not bool(can_use_ability(entity, ability)["ok"]):
		return false
	var effect := _ability_effect(entity, ability)
	if effect.cost_vital != "" and effect.cost_amount > 0.0:
		var vitals := entity.get_node_or_null(^"VitalsComponent") as VitalsComponent
		match effect.cost_vital:
			"health": vitals.change_health(-effect.cost_amount)
			"moxie": vitals.change_moxie(-effect.cost_amount)
			"will": vitals.change_will(-effect.cost_amount)
	_component(entity).start_cooldown(ability, effect.cooldown)
	ability_used.emit(entity.name, ability)
	return true


# ── Validation ──────────────────────────────────────────────────────────


## Validate a perk without registering it. Returns issue dicts with keys
## "type" and "detail". Empty means sound.
func validate_perk(def: Perk) -> Array:
	var issues: Array = []
	if def.id.is_empty():
		issues.append({"type": "missing_id", "detail": "Perk has no id."})
	if def.max_rank < 1:
		issues.append({"type": "bad_rank", "detail": "Perk '%s' max_rank must be at least 1." % def.id})
	if def.cost < 0:
		issues.append({"type": "bad_cost", "detail": "Perk '%s' cost must not be negative." % def.id})
	if def.required_perks.has(def.id) or def.excludes.has(def.id):
		issues.append({"type": "self_reference", "detail": "Perk '%s' requires or excludes itself." % def.id})
	for req in def.required_perks:
		if def.excludes.has(req):
			issues.append({"type": "contradiction", "detail": "Perk '%s' requires and excludes '%s'." % [def.id, req]})
	for effect: PerkEffect in def.effects:
		if effect == null:
			issues.append({"type": "null_effect", "detail": "Perk '%s' has an empty effect slot." % def.id})
		elif not PerkEffect.TYPES.has(effect.type):
			issues.append({"type": "bad_effect", "detail": "Perk '%s' has unknown effect type '%s'." % [def.id, effect.type]})
		elif effect.type == "vital_max" and effect.vital != "health" and effect.vital != "moxie" and effect.vital != "will":
			issues.append({"type": "bad_vital", "detail": "Perk '%s' targets unknown vital '%s'." % [def.id, effect.vital]})
		elif (effect.type == "skill_xp_rate" or effect.type == "stat_mult") and effect.multiplier <= 0.0:
			issues.append({"type": "bad_multiplier", "detail": "Perk '%s' multiplier must be above zero." % def.id})
		elif (effect.type == "stat_add" or effect.type == "stat_mult") and effect.stat == &"":
			issues.append({"type": "missing_stat", "detail": "Perk '%s' has a %s effect with no stat." % [def.id, effect.type]})
		elif effect.type == "skill_bonus" and effect.skill_id == &"":
			issues.append({"type": "missing_skill", "detail": "Perk '%s' has a skill_bonus with no skill." % def.id})
		elif effect.type == "ability":
			if effect.ability == &"":
				issues.append({"type": "missing_ability", "detail": "Perk '%s' has an ability effect with no id." % def.id})
			if effect.cooldown < 0.0 or effect.cost_amount < 0.0:
				issues.append({"type": "bad_ability", "detail": "Perk '%s' ability cooldown and cost must not be negative." % def.id})
			if effect.cost_vital != "" and not ["health", "moxie", "will"].has(effect.cost_vital):
				issues.append({"type": "bad_vital", "detail": "Perk '%s' ability costs unknown vital '%s'." % [def.id, effect.cost_vital]})
	return issues
