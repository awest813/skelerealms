class_name DialogueChoiceEffect
extends Resource
## An effect applied when a dialogue choice is selected.
## Unknown types are handed to [method DialogueContext.apply_custom_effect].


## The effect type. Built-in: "set_flag", "clear_flag", "set_value",
## "add_value", "faction_delta", "faction_join", "faction_leave",
## "faction_promote", "faction_demote", "emit_event", "activate_quest", "consume_item",
## "give_item", "recruit_companion", "dismiss_companion".
## [br]"consume_item" effects are applied first and all-or-nothing: if one
## cannot be paid, earlier payments are refunded and the choice does not apply.
@export var type: String = "set_flag"

# ── Flag / value effects ──
## Flag / value key (when type is "set_flag", "clear_flag", "set_value" or
## "add_value").
@export var flag: String
## Value to set (when type == "set_flag").
@export var flag_value: bool = true
## Number to store ("set_value") or add ("add_value"; negative subtracts).
@export var value: float = 0.0

# ── Faction effect ──
## Coven/faction ID (when type is one of [constant FACTION_TYPES]).
@export var faction_id: StringName
## Amount to adjust reputation by ("faction_delta"), or the rank to join at
## ("faction_join"; 0 = the coven's lowest rank).
@export var amount: int = 0

## Effect types that read [member faction_id].
const FACTION_TYPES:Array[String] = ["faction_delta", "faction_join", "faction_leave",
	"faction_promote", "faction_demote"]

# ── Event effect ──
## Custom event ID to emit (when type == "emit_event").
@export var event_id: StringName

# ── Quest effect ──
## Quest ID to activate (when type == "activate_quest").
@export var quest_id: StringName

# ── Companion effects ──
## Companion ref-ID (when type == "recruit_companion" or "dismiss_companion").
@export var companion_id: StringName

# ── Item effects ──
## Item ref-ID (when type == "consume_item" or "give_item").
@export var item_id: StringName
## Quantity (when type == "consume_item" or "give_item").
@export var quantity: int = 1
