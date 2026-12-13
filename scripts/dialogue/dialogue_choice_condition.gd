class_name DialogueChoiceCondition
extends Resource
## A condition that gates whether a dialogue choice is available.
## Unknown types are handed to [method DialogueContext.evaluate_custom_condition],
## so games add their own types without touching the engine.


## The condition type. Built-in types: "flag", "flag_set", "value_compare",
## "any_of", "faction_min", "faction_member", "faction_rank_min", "quest_status", "has_item", "skill_min",
## "companion_recruited", "companion_affinity_min".
@export var type: String = "flag"
## Invert the result (e.g. "flag_set" + negate = "flag has never been set").
@export var negate: bool = false
## Player-facing reason shown when this condition blocks a choice
## (e.g. "[Speech 50]"). Empty falls back to a generic message.
@export var blocked_text: String = ""

# ── Flag condition ──
## Flag / value key to check (when type is "flag", "flag_set" or
## "value_compare").
@export var flag: String
## Expected value of the flag (when type == "flag").
@export var flag_equals: bool = true

# ── Value comparison ──
## Operator for "value_compare": "==", "!=", "<", "<=", ">", ">=".
@export var compare_op: String = ">="
## Right-hand side for "value_compare". Unset flags read as 0.
@export var compare_value: float = 0.0

# ── Grouping ──
## Sub-conditions ([DialogueChoiceCondition]s) for "any_of": passes when at
## least one passes. Typed as Resource because a script naming its own class in
## a member type keeps itself alive at exit (engine leak).
@export var any_of: Array[Resource] = []

# ── Faction condition ──
## Coven/faction ID (when type is "faction_min", "faction_member" or
## "faction_rank_min").
@export var faction_id: StringName
## Minimum reputation ("faction_min"), rank ("faction_rank_min"; at least 1)
## or skill level ("skill_min") required.
@export var min_value: int = 0

# ── Quest condition ──
## Quest ID (when type == "quest_status").
@export var quest_id: StringName
## Expected status: "inactive", "active", or "completed" (when type == "quest_status").
@export var quest_status: String = "completed"

# ── Item condition ──
## Item ref-ID (when type == "has_item").
@export var item_id: StringName
## Minimum quantity required (when type == "has_item").
@export var min_quantity: int = 1

# ── Skill condition ──
## Skill ID (when type == "skill_min").
@export var skill_id: StringName

# ── Companion conditions ──
## Companion ref-ID (when type == "companion_recruited" or "companion_affinity_min").
@export var companion_id: StringName
