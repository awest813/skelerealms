class_name Perk
extends Resource
## One purchasable perk in a trait tree. Requirements gate [method PerkSystem.can_take];
## effects apply on grant. There is no respec in v1 — grants are permanent.


## Unique ID, e.g. &"tough_hide".
@export var id: StringName
## Display name.
@export var perk_name: String
## What it does, for tooltips.
@export_multiline var description: String
## Minimum character level (SkillsComponent.level).
@export var required_level: int = 0
## Skill minimums: skill id String -> level int.
@export var required_skills: Dictionary = {}
## Perk ids that must already be granted.
@export var required_perks: Array[StringName] = []
## Mechanical effects, applied once on grant.
@export var effects: Array[PerkEffect] = []


## Check authored fields without installing the record or applying effects.
static func definition_issues(definition:Perk) -> Array[Dictionary]:
	var issues:Array[Dictionary] = []
	if not definition or String(definition.id).strip_edges().is_empty():
		issues.append({type = "missing_id", detail = "Assign a perk ID."})
	if not definition:
		return issues
	if definition.required_level < 0:
		issues.append({type = "bad_level", detail = "Set the required character level to zero or higher."})
	for index in definition.effects.size():
		var effect := definition.effects[index]
		if not effect:
			issues.append({type = "missing_effect", detail = "Assign or remove effect %d." % (index + 1)})
			continue
		match effect.type:
			"vital_max":
				if effect.vital not in ["health", "moxie", "will"] or not is_finite(effect.amount):
					issues.append({type = "bad_vital", detail = "Effect %d needs a valid vital and a finite amount." % (index + 1)})
			"skill_xp_rate":
				if not is_finite(effect.multiplier) or effect.multiplier <= 0.0:
					issues.append({type = "bad_multiplier", detail = "Effect %d needs a finite XP multiplier above zero." % (index + 1)})
			"flag":
				if String(effect.flag).strip_edges().is_empty():
					issues.append({type = "missing_flag", detail = "Name the flag for effect %d." % (index + 1)})
			_:
				issues.append({type = "bad_effect", detail = "Effect %d has unknown type '%s'." % [index + 1, effect.type]})
	return issues
