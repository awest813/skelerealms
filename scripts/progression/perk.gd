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
