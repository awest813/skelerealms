class_name Perk
extends Resource
## One perk, feat or trait. Requirements gate [method PerkSystem.can_take];
## effects apply on grant and are removed by [method PerkSystem.revoke].
##
## [b]Kinds[/b]: perks spend perk points (one per character level by
## default), feats spend feat points (awarded every
## [member PerkComponent.feat_point_interval] levels), and traits are never
## bought: they are chosen at character creation ([Origin] or
## [method PerkSystem.grant_free]) and often exclude each other.


enum Kind { PERK, FEAT, TRAIT }

## Unique ID, e.g. &"tough_hide".
@export var id: StringName
## Display name.
@export var perk_name: String
## What it does, for tooltips.
@export_multiline var description: String
## Perk, feat or trait; decides which points pay for it.
@export var kind: Kind = Kind.PERK
## Tree / school / category for menus (e.g. &"marksman"). Free-form.
@export var tree: StringName
## Points spent per rank.
@export var cost: int = 1
## Number of times the perk can be taken. Effects scale with rank.
@export var max_rank: int = 1
## Minimum character level (SkillsComponent.level) for rank 1.
@export var required_level: int = 0
## Extra character levels required for each rank after the first.
@export var level_per_rank: int = 0
## Skill minimums (base skill, not perk bonuses): skill id -> level.
@export var required_skills: Dictionary = {}
## Attribute minimums (AttributesComponent): attribute id -> value.
@export var required_attributes: Dictionary = {}
## Perk ids that must already be granted.
@export var required_perks: Array[StringName] = []
## Perk ids that cannot be held together with this one (either way round).
@export var excludes: Array[StringName] = []
## Mechanical effects, scaled by rank.
@export var effects: Array[PerkEffect] = []


## Character level required to take [param rank].
func level_for_rank(rank: int) -> int:
	return required_level + level_per_rank * maxi(rank - 1, 0)


## The points pool this perk spends: &"perk", &"feat", or &"" for traits.
func pool() -> StringName:
	match kind:
		Kind.FEAT:
			return &"feat"
		Kind.TRAIT:
			return &""
		_:
			return &"perk"


## Check authored fields without installing the record or applying effects.
## Returns issue dicts with keys "type" and "detail". Empty means sound.
static func definition_issues(definition:Perk) -> Array[Dictionary]:
	var issues:Array[Dictionary] = []
	if not definition or String(definition.id).strip_edges().is_empty():
		issues.append({"type": "missing_id", "detail": "Assign a perk ID."})
	if not definition:
		return issues
	var id := definition.id
	if definition.required_level < 0:
		issues.append({"type": "bad_level", "detail": "Set the required character level to zero or higher."})
	if definition.max_rank < 1:
		issues.append({"type": "bad_rank", "detail": "Perk '%s' max_rank must be at least 1." % id})
	if definition.cost < 0:
		issues.append({"type": "bad_cost", "detail": "Perk '%s' cost must not be negative." % id})
	if definition.required_perks.has(id) or definition.excludes.has(id):
		issues.append({"type": "self_reference", "detail": "Perk '%s' requires or excludes itself." % id})
	for req in definition.required_perks:
		if definition.excludes.has(req):
			issues.append({"type": "contradiction", "detail": "Perk '%s' requires and excludes '%s'." % [id, req]})
	for index in definition.effects.size():
		var effect: PerkEffect = definition.effects[index]
		if effect == null:
			issues.append({"type": "null_effect", "detail": "Assign or remove effect %d of perk '%s'." % [index + 1, id]})
		elif not PerkEffect.TYPES.has(effect.type):
			issues.append({"type": "bad_effect", "detail": "Perk '%s' has unknown effect type '%s'." % [id, effect.type]})
		elif effect.type == "vital_max" and (not ["health", "moxie", "will"].has(effect.vital) or not is_finite(effect.amount)):
			issues.append({"type": "bad_vital", "detail": "Perk '%s' effect %d needs a valid vital and a finite amount." % [id, index + 1]})
		elif (effect.type == "skill_xp_rate" or effect.type == "stat_mult") and (not is_finite(effect.multiplier) or effect.multiplier <= 0.0):
			issues.append({"type": "bad_multiplier", "detail": "Perk '%s' multiplier must be finite and above zero." % id})
		elif (effect.type == "stat_add" or effect.type == "stat_mult") and effect.stat == &"":
			issues.append({"type": "missing_stat", "detail": "Perk '%s' has a %s effect with no stat." % [id, effect.type]})
		elif effect.type == "skill_bonus" and effect.skill_id == &"":
			issues.append({"type": "missing_skill", "detail": "Perk '%s' has a skill_bonus with no skill." % id})
		elif effect.type == "flag" and String(effect.flag).strip_edges().is_empty():
			issues.append({"type": "missing_flag", "detail": "Name the flag for effect %d of perk '%s'." % [index + 1, id]})
		elif effect.type == "ability":
			if effect.ability == &"":
				issues.append({"type": "missing_ability", "detail": "Perk '%s' has an ability effect with no id." % id})
			if effect.cooldown < 0.0 or effect.cost_amount < 0.0:
				issues.append({"type": "bad_ability", "detail": "Perk '%s' ability cooldown and cost must not be negative." % id})
			if effect.cost_vital != "" and not ["health", "moxie", "will"].has(effect.cost_vital):
				issues.append({"type": "bad_vital", "detail": "Perk '%s' ability costs unknown vital '%s'." % [id, effect.cost_vital]})
	return issues
