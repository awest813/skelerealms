class_name PerkEffect
extends Resource
## One mechanical effect of a [Perk]. Effects scale with the perk's rank.
##
## Kinds:
## [br]- [code]vital_max[/code]: raise a vital's max (and heal alongside) by
##   [member amount] per rank. Reversed on revoke.
## [br]- [code]skill_xp_rate[/code]: multiply skill XP by [member multiplier]
##   per rank (blank [member skill_id] = all skills).
## [br]- [code]skill_bonus[/code]: add [member amount] per rank to the
##   effective level of [member skill_id] (not to requirements).
## [br]- [code]stat_add[/code] / [code]stat_mult[/code]: modify a named stat
##   read through [method PerkSystem.get_stat]. Built-in stats are listed in
##   [constant PerkSystem.BUILT_IN_STATS]; games may read their own.
## [br]- [code]ability[/code]: an active feat used with
##   [method PerkSystem.use_ability], with a cooldown and an optional cost.
## [br]- [code]flag[/code]: a marker games check with [method PerkSystem.has_flag].


const TYPES: Array[String] = ["vital_max", "skill_xp_rate", "skill_bonus", "stat_add", "stat_mult", "ability", "flag"]

## Effect kind, one of [constant TYPES].
@export var type: String = "flag"
## Vital raised (when type == "vital_max"): "health", "moxie", or "will".
@export var vital: String = "health"
## Amount per rank: vital max ("vital_max"), skill levels ("skill_bonus") or
## added stat value ("stat_add").
@export var amount: float = 0.0
## Skill for "skill_xp_rate" (empty = all) and "skill_bonus".
@export var skill_id: StringName
## Multiplier per rank ("skill_xp_rate", "stat_mult"). Must be above zero.
@export var multiplier: float = 1.0
## Stat name for "stat_add" / "stat_mult", e.g. &"damage_dealt_piercing".
@export var stat: StringName
## Marker id for game-checked powers (when type == "flag").
@export var flag: StringName

@export_group("Ability")
## Ability id (when type == "ability").
@export var ability: StringName
## Seconds before the ability can be used again.
@export var cooldown: float = 0.0
## Vital paid on use: "", "health", "moxie" or "will".
@export var cost_vital: String = ""
## Amount of [member cost_vital] paid on use.
@export var cost_amount: float = 0.0
