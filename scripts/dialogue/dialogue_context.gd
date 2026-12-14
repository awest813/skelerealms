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


## Get the player's reputation with a coven/faction: the coven's opinion of
## the player coven ([method CovenSystem.get_reputation]). Override this if
## your game tracks reputation differently.
func get_faction_reputation(faction_id: StringName) -> int:
	return CovenSystem.get_reputation(faction_id)


## Adjust the player's reputation with a coven/faction (clamped).
func adjust_faction_reputation(faction_id: StringName, amount: int) -> void:
	CovenSystem.change_reputation(faction_id, amount)


## The player's rank in a coven, or 0 when not a member.
func get_faction_rank(faction_id: StringName) -> int:
	var player := find_player()
	return CovenSystem.get_rank(player, faction_id) if player else 0


## Set the player's rank in a coven. A rank below 0 leaves the coven; 0 joins
## at the coven's lowest rank. With [param join_only], an existing member
## keeps their rank (joining twice never demotes).
func set_faction_rank(faction_id: StringName, rank: int, join_only: bool = false) -> void:
	var player := find_player()
	if player == null:
		push_warning("DialogueContext: no player entity to change faction '%s'." % faction_id)
		return
	if rank < 0:
		CovenSystem.leave(player, faction_id)
	elif not (join_only and CovenSystem.get_rank(player, faction_id) > 0):
		CovenSystem.join(player, faction_id, rank)


## Promote ([param step] 1) or demote (-1) the player one rank in a coven
## they belong to.
func step_faction_rank(faction_id: StringName, step: int) -> void:
	var player := find_player()
	var cc := player.get_node_or_null(^"CovensComponent") as CovensComponent if player else null
	if cc == null or not cc.is_in_coven(faction_id):
		return
	if step > 0:
		cc.promote(faction_id)
	else:
		cc.demote(faction_id)


## The player entity (the first entity with a PlayerComponent), or null.
func find_player() -> SKEntity:
	return CovenSystem.find_player()


## Get the status of a quest.
func get_quest_status(quest_id: StringName) -> String:
	return QuestSystem.get_quest_status(quest_id)


## Get the count of an item in the player's inventory.
## Override this to hook into your inventory system.
func get_inventory_count(item_id: StringName) -> int:
	return 0


## Get the player's skill level by ID, including perk skill bonuses.
## Returns 0 without a player or a [SkillsComponent]. Override to read a
## different skills system.
func get_skill_level(skill_id: StringName) -> int:
	var player: SKEntity = find_player()
	if player == null:
		return 0
	var skills := player.get_component("SkillsComponent") as SkillsComponent
	return skills.get_effective_skill(skill_id) if skills else 0


## Get an NPC's disposition toward the player (-100..100) by speaker name.
## Override to hook into opinion systems. The default of 0 keeps persuasion
## purely skill-vs-difficulty.
func get_disposition(speaker: String) -> int:
	return 0


## Resolve a persuasion roll using the session's random source.
func resolve_persuasion(chance:float, rng:RandomNumberGenerator) -> bool:
	return rng.randf_range(0.0, 100.0) < chance


func is_companion_recruited(companion_id:StringName) -> bool:
	return CompanionSystem.get_party().has(companion_id)


func get_companion_affinity(companion_id:StringName) -> int:
	return CompanionSystem.get_affinity(companion_id)


func recruit_companion(companion_id:StringName) -> bool:
	return CompanionSystem.recruit(companion_id)


func dismiss_companion(companion_id:StringName) -> bool:
	return CompanionSystem.dismiss(companion_id)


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
