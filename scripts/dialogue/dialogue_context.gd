class_name DialogueContext
extends RefCounted
## Provides game-state queries and mutation methods for the dialogue engine.
## Implement this interface by subclassing and overriding the methods.
## The dialogue engine calls these to evaluate conditions and apply effects.


## Read a continuity value (bool, number or string), or [param default] when
## unset. Override this (with [method set_value], [method has_value] and
## [method clear_value]) to keep dialogue state somewhere other than
## [code]GameInfo.continuity_flags[/code].
func get_value(key: String, default: Variant = null) -> Variant:
	return GameInfo.get_continuity_flag(key, default)


## Store a continuity value. Null clears it.
func set_value(key: String, value: Variant) -> void:
	GameInfo.set_continuity_flag(key, value)


## Whether a continuity value is set at all.
func has_value(key: String) -> bool:
	return get_value(key) != null


## Remove a continuity value.
func clear_value(key: String) -> void:
	set_value(key, null)


## Get a continuity flag as a bool (numbers and strings use truthiness, so
## flags written by other systems never break dialogue).
func get_flag(flag: String) -> bool:
	return ContinuityFlags.is_truthy(get_value(flag, false))


## Set a continuity flag.
func set_flag(flag: String, value: bool) -> void:
	set_value(flag, value)


## Get the player's reputation with a coven/faction.
func get_faction_reputation(faction_id: StringName) -> int:
	var coven: Coven = CovenSystem.get_coven(faction_id)
	if not coven:
		return 0
	# Default implementation: return the coven's opinion of the player coven.
	# Override this if your game tracks per-entity reputation differently.
	var opinions := coven.get_coven_opinions([&"Player"])
	return opinions[0] if opinions.size() > 0 else 0


## Adjust the player's reputation with a coven/faction.
func adjust_faction_reputation(faction_id: StringName, amount: int) -> void:
	CovenSystem.change_opinion(faction_id, &"Player", amount)


## Get the status of a quest.
func get_quest_status(quest_id: StringName) -> String:
	return QuestSystem.get_quest_status(quest_id)


## Get the count of an item in the player's inventory.
## Override this to hook into your inventory system.
func get_inventory_count(item_id: StringName) -> int:
	return 0


## Get a skill level by ID. Override to hook into your skills system.
func get_skill_level(skill_id: StringName) -> int:
	return 0


## Get an NPC's disposition toward the player (-100..100) by speaker name.
## Override to hook into opinion systems. The default of 0 keeps persuasion
## purely skill-vs-difficulty.
func get_disposition(speaker: String) -> int:
	return 0


## Emit a custom event. Override to handle game-specific events.
func emit_event(event_id: StringName, payload: Dictionary = {}) -> void:
	push_warning("DialogueContext: Unhandled event '%s'. Override emit_event() to handle." % event_id)


## Activate a quest.
func activate_quest(quest_id: StringName) -> void:
	QuestSystem.activate_quest(quest_id)


## Remove items from the player's inventory. Override to hook into your inventory.
## Returns true if the items were successfully consumed.
func consume_item(_item_id: StringName, _quantity: int) -> bool:
	push_warning("DialogueContext: consume_item not implemented. Override to handle.")
	return false


## Give items to the player. Override to hook into your inventory.
func give_item(_item_id: StringName, _quantity: int) -> void:
	push_warning("DialogueContext: give_item not implemented. Override to handle.")


## Evaluate a condition whose [member DialogueChoiceCondition.type] the engine
## does not know. Override to add game-specific condition types. The default
## warns and fails closed.
func evaluate_custom_condition(condition: DialogueChoiceCondition) -> bool:
	push_warning("DialogueContext: Unknown condition type '%s'. Override evaluate_custom_condition() to handle." % condition.type)
	return false


## Apply an effect whose [member DialogueChoiceEffect.type] the engine does not
## know. Override to add game-specific effect types. The default warns.
func apply_custom_effect(effect: DialogueChoiceEffect) -> void:
	push_warning("DialogueContext: Unknown effect type '%s'. Override apply_custom_effect() to handle." % effect.type)
