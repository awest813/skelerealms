class_name CombatAction
extends Resource
## Defines a single combat action — an attack, ability, or spell.
##
## Encapsulates timing windows, resource costs, damage templates, and combo
## links so the combat state machine can execute it frame-by-frame.


## Action type determines how the hit is detected.
enum ActionType {
	MELEE,   ## Hitbox-based detection via Area3D overlap.
	RANGED,  ## Hitscan ray detection.
	SPELL,   ## Spell-effect delivery (may use projectile or AOE).
}

## Unique identifier for this action.
@export var id:StringName = &""
## Human-readable name for UI display.
@export var display_name:String = ""
## The type of action — melee, ranged, or spell.
@export var action_type:ActionType = ActionType.MELEE

@export_category("Timing")
## Duration of startup phase in seconds (wind-up before the hit becomes active).
@export var startup_duration:float = 0.2
## Duration of active phase in seconds (window during which the hit can land).
@export var active_duration:float = 0.15
## Duration of recovery phase in seconds (cooldown before next action).
@export var recovery_duration:float = 0.3

@export_category("Cost")
## Stamina (moxie) cost to perform this action.
@export var stamina_cost:float = 0.0
## Magicka (will) cost to perform this action.
@export var mana_cost:float = 0.0

@export_category("Animation")
## Animation name to play during this action.
@export var animation:StringName = &""

@export_category("Damage")
## Base damage effects dictionary. Keys are StringName damage types,
## values are float amounts. Used to build a [DamagePacket].
@export var base_damage:Dictionary[StringName, float] = {}
## Spell effects to attach to the damage packet.
@export var spell_effects:Array[StringName] = []
## High-level damage category: &"physical", &"elemental", or &"true".
@export var damage_category:StringName = &"physical"
## Poise damage dealt to the target.
@export var poise_damage:float = 20.0
## Suggested hit reaction: &"flinch", &"stagger", &"knockdown", or &"none".
@export var hit_reaction:StringName = &"flinch"
## Gameplay tags (e.g. &"fire", &"backstab", &"heavy").
@export var tags:Array[StringName] = []

@export_category("Combo")
## Actions that can chain from this one during recovery. Empty = no combo.
@export var combo_links:Array[StringName] = []
## If true, this action can be used as a combo opener.
@export var is_combo_starter:bool = false

@export_category("Ranged")
## Maximum range for hitscan actions.
@export var hitscan_range:float = 100.0

@export_category("Critical")
## Base critical hit chance (0.0 – 1.0).
@export var crit_chance:float = 0.05
## Critical hit damage multiplier.
@export var crit_multiplier:float = 1.5


## Build a [DamagePacket] from this action's template.
func build_damage_packet(offender:String, source_weapon:StringName = &"") -> DamagePacket:
	var is_crit := randf() < crit_chance
	var effects := base_damage.duplicate()
	if is_crit:
		for key in effects:
			effects[key] *= crit_multiplier
	return DamagePacket.new(
		offender,
		effects,
		spell_effects,
		{},
		source_weapon,
		is_crit,
		hit_reaction,
		damage_category,
		tags,
	)


## Total duration of the action across all phases.
func get_total_duration() -> float:
	return startup_duration + active_duration + recovery_duration


## Whether the entity can afford the resource cost given current vitals.
func can_afford(vitals:VitalsComponent) -> bool:
	if vitals == null or not validate().is_empty():
		return false
	if stamina_cost > 0.0 and vitals.vitals.get("moxie", 0.0) < effective_stamina_cost(vitals):
		return false
	if mana_cost > 0.0 and vitals.vitals.get("will", 0.0) < effective_mana_cost(vitals):
		return false
	return true


## Deduct the resource cost from vitals.
func pay_cost(vitals:VitalsComponent) -> void:
	if vitals == null or not validate().is_empty():
		return
	if stamina_cost > 0.0:
		vitals.change_moxie(-effective_stamina_cost(vitals))
	if mana_cost > 0.0:
		vitals.change_will(-effective_mana_cost(vitals))


## Stamina cost after the payer's [code]stamina_cost[/code] perk multiplier.
func effective_stamina_cost(vitals:VitalsComponent) -> float:
	return stamina_cost * _cost_multiplier(vitals, &"stamina_cost")


## Mana cost after the payer's [code]mana_cost[/code] perk multiplier.
func effective_mana_cost(vitals:VitalsComponent) -> float:
	return mana_cost * _cost_multiplier(vitals, &"mana_cost")


func _cost_multiplier(vitals:VitalsComponent, stat:StringName) -> float:
	if vitals == null or not is_instance_valid(vitals.parent_entity):
		return 1.0
	return PerkSystem.multiplier(vitals.parent_entity, stat)


## Authoring/runtime validation. Invalid costs or timings must never grant
## resources, poison timers with NaN, or create indefinitely active attacks.
func validate() -> Array[String]:
	var issues:Array[String] = []
	for field in ["startup_duration", "active_duration", "recovery_duration", "stamina_cost", "mana_cost", "poise_damage", "crit_multiplier"]:
		var value:float = get(field)
		if not is_finite(value) or value < 0.0: issues.append("invalid_" + field)
	if not is_finite(hitscan_range) or hitscan_range <= 0.0: issues.append("invalid_hitscan_range")
	if not is_finite(crit_chance) or crit_chance < 0.0 or crit_chance > 1.0: issues.append("invalid_crit_chance")
	for amount:float in base_damage.values():
		if not is_finite(amount):
			issues.append("nonfinite_damage")
			break
	return issues
