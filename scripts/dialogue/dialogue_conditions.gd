class_name DialogueConditions
extends RefCounted
## Shared evaluation for [DialogueChoiceCondition] lists.
##
## Extracted from DialogueSession so one-liner bark queries use the exact
## same semantics as tree choices. Pure static functions over an explicit
## [DialogueContext] — no session or tree state involved.


## Condition types the engine evaluates itself. Anything else is delegated to
## [method DialogueContext.evaluate_custom_condition].
const BUILT_IN_TYPES:Array[String] = ["flag", "flag_set", "value_compare", "any_of", "faction_min",
	"faction_member", "faction_rank_min",
	"quest_status", "has_item", "skill_min", "companion_recruited", "companion_affinity_min"]
## Condition types that read [member DialogueChoiceCondition.faction_id].
const FACTION_TYPES:Array[String] = ["faction_min", "faction_member", "faction_rank_min"]
## Nesting limit for "any_of" groups (guards against self-referencing resources).
const MAX_DEPTH := 8


## True when every condition in the list passes (vacuously true when empty).
static func passes_all(conditions: Array[DialogueChoiceCondition], context: DialogueContext) -> bool:
	return first_failure(conditions, context) == null


## First failing condition, or null when all pass.
static func first_failure(conditions: Array[DialogueChoiceCondition], context: DialogueContext) -> DialogueChoiceCondition:
	for condition: DialogueChoiceCondition in conditions:
		if not passes(condition, context):
			return condition
	return null


## Evaluate one condition against game state, honouring [member DialogueChoiceCondition.negate].
static func passes(condition: DialogueChoiceCondition, context: DialogueContext, depth: int = 0) -> bool:
	if condition == null:
		return true
	if depth > MAX_DEPTH:
		push_warning("DialogueConditions: any_of nested deeper than %d." % MAX_DEPTH)
		return false
	return _evaluate(condition, context, depth) != condition.negate


static func _evaluate(condition: DialogueChoiceCondition, context: DialogueContext, depth: int) -> bool:
	match condition.type:
		"flag":
			return context.get_flag(condition.flag) == condition.flag_equals
		"flag_set":
			return context.has_value(condition.flag)
		"value_compare":
			return ContinuityFlags.compare(context.get_value(condition.flag), condition.compare_op, condition.compare_value)
		"any_of":
			for sub: Resource in condition.any_of:
				if sub is DialogueChoiceCondition and passes(sub as DialogueChoiceCondition, context, depth + 1):
					return true
			return false
		"faction_min":
			return context.get_faction_reputation(condition.faction_id) >= condition.min_value
		"faction_member":
			return context.get_faction_rank(condition.faction_id) > 0
		"faction_rank_min":
			return context.get_faction_rank(condition.faction_id) >= maxi(condition.min_value, 1)
		"quest_status":
			return context.get_quest_status(condition.quest_id) == condition.quest_status
		"has_item":
			return context.get_inventory_count(condition.item_id) >= condition.min_quantity
		"skill_min":
			return context.get_skill_level(condition.skill_id) >= condition.min_value
		"companion_recruited":
			return context.is_companion_recruited(condition.companion_id)
		"companion_affinity_min":
			return context.get_companion_affinity(condition.companion_id) >= condition.min_value
		_:
			return context.evaluate_custom_condition(condition)
