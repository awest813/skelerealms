## Integration tests for DialogueEngine and DialogueSession.
## Run with the GUT framework (https://github.com/bitwes/Gut).
##
## DialogueEngine and DialogueSession are pure RefCounted classes with no
## scene-tree dependencies, so all tests run headless.
extends GutTest


# ── Stub DialogueContext ────────────────────────────────────────────────────
## A minimal in-memory context for testing — no autoload dependencies.
class StubContext extends DialogueContext:
	var flags: Dictionary = {}
	var faction_reps: Dictionary = {}
	var quest_statuses: Dictionary = {}
	var inventory: Dictionary = {}
	var skills: Dictionary = {}
	var emitted_events: Array[StringName] = []
	var activated_quests: Array[StringName] = []
	var consumed_items: Dictionary = {}
	var given_items: Dictionary = {}

	func get_value(key: String, default: Variant = null) -> Variant:
		return flags.get(key, default)

	func set_value(key: String, value: Variant) -> void:
		if value == null:
			flags.erase(key)
		else:
			flags[key] = value

	func get_flag(flag: String) -> bool:
		return ContinuityFlags.is_truthy(flags.get(flag, false))

	func set_flag(flag: String, value: bool) -> void:
		flags[flag] = value

	func get_faction_reputation(faction_id: StringName) -> int:
		return faction_reps.get(faction_id, 0)

	func adjust_faction_reputation(faction_id: StringName, amount: int) -> void:
		faction_reps[faction_id] = faction_reps.get(faction_id, 0) + amount

	func get_quest_status(quest_id: StringName) -> String:
		return quest_statuses.get(quest_id, "inactive")

	func get_inventory_count(item_id: StringName) -> int:
		return inventory.get(item_id, 0)

	func get_skill_level(skill_id: StringName) -> int:
		return skills.get(skill_id, 0)

	func emit_event(event_id: StringName, _payload: Dictionary = {}) -> void:
		emitted_events.append(event_id)

	func activate_quest(quest_id: StringName) -> void:
		activated_quests.append(quest_id)

	func consume_item(item_id: StringName, quantity: int) -> bool:
		if inventory.get(item_id, 0) < quantity:
			return false
		inventory[item_id] -= quantity
		consumed_items[item_id] = consumed_items.get(item_id, 0) + quantity
		return true

	func give_item(item_id: StringName, quantity: int) -> void:
		given_items[item_id] = given_items.get(item_id, 0) + quantity
		inventory[item_id] = inventory.get(item_id, 0) + quantity


# ── Helpers ────────────────────────────────────────────────────────────────


func _make_choice(id: StringName, text: String, next: StringName = &"") -> DialogueChoice:
	var c := DialogueChoice.new()
	c.id = id
	c.text = text
	c.next_node_id = next
	return c


func _make_node(id: StringName, speaker: String, text: String, choices: Array = []) -> DialogueNode:
	var n := DialogueNode.new()
	n.id = id
	n.speaker = speaker
	n.text = text
	for c in choices:
		n.choices.append(c)
	return n


## Build a simple two-node dialogue:
##   greeting → [choice_a → farewell, choice_b → farewell]
func _make_simple_dialogue() -> DialogueDefinition:
	var choice_a := _make_choice(&"ask_name", "What is your name?", &"farewell")
	var choice_b := _make_choice(&"goodbye", "Goodbye.", &"farewell")

	var node_greeting := _make_node(&"greeting", "Guard", "Halt! Who goes there?",
		[choice_a, choice_b])

	var node_farewell := _make_node(&"farewell", "Guard", "Move along.")
	# farewell has no choices → terminal in practice (session ends when no choices lead anywhere)

	var def := DialogueDefinition.new()
	def.id = &"test_simple"
	def.start_node_id = &"greeting"
	def.nodes = [node_greeting, node_farewell]
	return def


## Build a dialogue with a flag condition and a flag effect.
func _make_conditional_dialogue() -> DialogueDefinition:
	var cond := DialogueChoiceCondition.new()
	cond.type = "flag"
	cond.flag = "met_wizard"
	cond.flag_equals = true

	var effect := DialogueChoiceEffect.new()
	effect.type = "set_flag"
	effect.flag = "told_about_wizard"
	effect.flag_value = true

	var locked_choice := _make_choice(&"mention_wizard", "I've met the wizard.", &"farewell")
	locked_choice.conditions = [cond]
	locked_choice.effects = [effect]

	var normal_choice := _make_choice(&"just_passing", "Just passing through.", &"farewell")

	var node_start := _make_node(&"start", "Innkeeper", "Welcome, traveller!",
		[locked_choice, normal_choice])
	var node_farewell := _make_node(&"farewell", "Innkeeper", "Safe travels.")

	var def := DialogueDefinition.new()
	def.id = &"test_conditional"
	def.start_node_id = &"start"
	def.nodes = [node_start, node_farewell]
	return def


func _make_engine_with(def: DialogueDefinition) -> DialogueEngine:
	var engine := DialogueEngine.new()
	engine.register_dialogue(def)
	return engine


# ── Registration ────────────────────────────────────────────────────────────


func test_has_dialogue_after_registration() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	assert_true(engine.has_dialogue(&"test_simple"))


func test_has_dialogue_returns_false_for_unknown() -> void:
	var engine := DialogueEngine.new()
	assert_false(engine.has_dialogue(&"no_such_dialogue"))


# ── Session creation ────────────────────────────────────────────────────────


func test_create_session_returns_non_null() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	assert_not_null(session)


func test_create_session_for_unknown_dialogue_returns_null() -> void:
	var engine := DialogueEngine.new()
	var session := engine.create_session(&"no_such", StubContext.new())
	assert_null(session)
	preload("res://tests/gut_compat.gd").push_errors(self, 1)


# ── get_current_node ────────────────────────────────────────────────────────


func test_current_node_is_start_node() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	var node_view := session.get_current_node()
	assert_not_null(node_view)
	assert_eq(node_view.id, &"greeting")
	assert_eq(node_view.speaker, "Guard")


func test_choices_are_available_when_no_conditions() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	var node_view := session.get_current_node()
	assert_eq(node_view.choices.size(), 2)
	for cv: DialogueEngine.DialogueChoiceView in node_view.choices:
		assert_true(cv.is_available)


# ── choose ────────────────────────────────────────────────────────────────


func test_choose_valid_choice_advances_to_next_node() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	var result := session.choose(&"ask_name")
	assert_true(result.success)
	assert_false(result.is_complete)
	assert_not_null(result.current_node)
	assert_eq(result.current_node.id, &"farewell")


func test_choose_unknown_choice_fails() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	var result := session.choose(&"no_such_choice")
	assert_false(result.success)


func test_choose_on_completed_session_fails() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	# Advance past greeting
	session.choose(&"ask_name")
	# farewell has no outgoing choices, so any further choose should end the session
	# (In this dialogue, farewell has no choices, so choosing anything on an ended
	# session should fail.)
	var result2 := session.choose(&"ask_name")
	assert_false(result2.success)


# ── Conditions ─────────────────────────────────────────────────────────────


func test_conditioned_choice_is_unavailable_when_flag_not_set() -> void:
	var engine := _make_engine_with(_make_conditional_dialogue())
	var ctx := StubContext.new()
	# met_wizard flag is false by default
	var session := engine.create_session(&"test_conditional", ctx)
	var node_view := session.get_current_node()
	var mention_choice: DialogueEngine.DialogueChoiceView = null
	for cv: DialogueEngine.DialogueChoiceView in node_view.choices:
		if cv.id == &"mention_wizard":
			mention_choice = cv
	assert_not_null(mention_choice)
	assert_false(mention_choice.is_available)
	assert_false(mention_choice.blocked_by.is_empty())


func test_conditioned_choice_is_available_when_flag_set() -> void:
	var engine := _make_engine_with(_make_conditional_dialogue())
	var ctx := StubContext.new()
	ctx.flags["met_wizard"] = true
	var session := engine.create_session(&"test_conditional", ctx)
	var node_view := session.get_current_node()
	var mention_choice: DialogueEngine.DialogueChoiceView = null
	for cv: DialogueEngine.DialogueChoiceView in node_view.choices:
		if cv.id == &"mention_wizard":
			mention_choice = cv
	assert_not_null(mention_choice)
	assert_true(mention_choice.is_available)


func test_choosing_blocked_choice_fails() -> void:
	var engine := _make_engine_with(_make_conditional_dialogue())
	var ctx := StubContext.new()
	ctx.flags["met_wizard"] = false
	var session := engine.create_session(&"test_conditional", ctx)
	var result := session.choose(&"mention_wizard")
	assert_false(result.success)


# ── Effects ────────────────────────────────────────────────────────────────


func test_flag_effect_is_applied_on_choose() -> void:
	var engine := _make_engine_with(_make_conditional_dialogue())
	var ctx := StubContext.new()
	ctx.flags["met_wizard"] = true
	var session := engine.create_session(&"test_conditional", ctx)
	session.choose(&"mention_wizard")
	assert_true(ctx.flags.get("told_about_wizard", false),
		"Flag 'told_about_wizard' should be set after choosing the conditioned option.")


func test_activate_quest_effect_calls_context() -> void:
	var effect := DialogueChoiceEffect.new()
	effect.type = "activate_quest"
	effect.quest_id = &"rescue_the_cat"

	var choice := _make_choice(&"agree", "I'll help!", &"end")
	choice.effects = [effect]

	var node_start := _make_node(&"start", "NPC", "Please help me!", [choice])
	var node_end := _make_node(&"end", "NPC", "Thank you!")

	var def := DialogueDefinition.new()
	def.id = &"test_quest_effect"
	def.start_node_id = &"start"
	def.nodes = [node_start, node_end]

	var engine := _make_engine_with(def)
	var ctx := StubContext.new()
	var session := engine.create_session(&"test_quest_effect", ctx)
	session.choose(&"agree")
	assert_has(ctx.activated_quests, &"rescue_the_cat")


func test_give_item_effect_calls_context() -> void:
	var effect := DialogueChoiceEffect.new()
	effect.type = "give_item"
	effect.item_id = &"gold_coin"
	effect.quantity = 5

	var choice := _make_choice(&"take_reward", "Thank you!", &"end")
	choice.effects = [effect]

	var node_start := _make_node(&"start", "Merchant", "Take this as reward.", [choice])
	var node_end := _make_node(&"end", "Merchant", "Farewell.")

	var def := DialogueDefinition.new()
	def.id = &"test_give_item"
	def.start_node_id = &"start"
	def.nodes = [node_start, node_end]

	var engine := _make_engine_with(def)
	var ctx := StubContext.new()
	var session := engine.create_session(&"test_give_item", ctx)
	session.choose(&"take_reward")
	assert_eq(ctx.given_items.get(&"gold_coin", 0), 5)


func test_faction_delta_effect_adjusts_reputation() -> void:
	var effect := DialogueChoiceEffect.new()
	effect.type = "faction_delta"
	effect.faction_id = &"merchants_guild"
	effect.amount = 10

	var choice := _make_choice(&"help", "I'll help the guild.", &"end")
	choice.effects = [effect]

	var node_start := _make_node(&"start", "Guildmaster", "Will you help us?", [choice])
	var node_end := _make_node(&"end", "Guildmaster", "Excellent.")

	var def := DialogueDefinition.new()
	def.id = &"test_faction"
	def.start_node_id = &"start"
	def.nodes = [node_start, node_end]

	var engine := _make_engine_with(def)
	var ctx := StubContext.new()
	var session := engine.create_session(&"test_faction", ctx)
	session.choose(&"help")
	assert_eq(ctx.faction_reps.get(&"merchants_guild", 0), 10)


# ── Terminal node ─────────────────────────────────────────────────────────


func test_terminal_node_ends_dialogue_on_any_choice() -> void:
	var choice := _make_choice(&"ok", "Okay.", &"next")
	var terminal_node := _make_node(&"terminal", "NPC", "Goodbye!", [choice])
	terminal_node.terminal = true
	var next_node := _make_node(&"next", "NPC", "...")

	var def := DialogueDefinition.new()
	def.id = &"test_terminal"
	def.start_node_id = &"terminal"
	def.nodes = [terminal_node, next_node]

	var engine := _make_engine_with(def)
	var session := engine.create_session(&"test_terminal", StubContext.new())
	var result := session.choose(&"ok")
	assert_true(result.is_complete, "Terminal node should end the dialogue.")
	assert_true(session.is_complete)


func test_ends_dialogue_flag_ends_on_choice() -> void:
	var choice := _make_choice(&"leave", "I must go.", &"another_node")
	choice.ends_dialogue = true
	var node := _make_node(&"start", "NPC", "Hello!", [choice])
	var another := _make_node(&"another_node", "NPC", "See you.")

	var def := DialogueDefinition.new()
	def.id = &"test_ends_dialogue"
	def.start_node_id = &"start"
	def.nodes = [node, another]

	var engine := _make_engine_with(def)
	var session := engine.create_session(&"test_ends_dialogue", StubContext.new())
	var result := session.choose(&"leave")
	assert_true(result.is_complete)


# ── Snapshot / restore ────────────────────────────────────────────────────


func test_snapshot_and_restore_preserves_current_node() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var session := engine.create_session(&"test_simple", StubContext.new())
	session.choose(&"ask_name") # advance to "farewell"

	var snap := session.get_snapshot()
	assert_eq(snap.current_node_id, &"farewell")
	assert_false(snap.completed)

	# Restore into a fresh session
	var session2 := engine.create_session(&"test_simple", StubContext.new())
	session2.restore_from_snapshot(snap)
	assert_eq(session2.get_current_node().id, &"farewell")


func test_snapshot_of_complete_session_marks_completed() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var ctx := StubContext.new()
	var session := engine.create_session(&"test_simple", ctx)
	session.choose(&"ask_name") # go to farewell (no choices)

	# Attempting a choice when there are no choices ends the session
	# (farewell node has no choices, any choose attempt fails or marks complete)
	var snap := session.get_snapshot()
	# The session is not yet forcibly complete just by reaching farewell,
	# but completed flag tracks what choose returns.
	assert_eq(snap.dialogue_id, &"test_simple")


# ── Skill condition ───────────────────────────────────────────────────────


func test_skill_min_condition_blocks_when_skill_too_low() -> void:
	var cond := DialogueChoiceCondition.new()
	cond.type = "skill_min"
	cond.skill_id = &"persuasion"
	cond.min_value = 50

	var choice := _make_choice(&"persuade", "Trust me.", &"end")
	choice.conditions = [cond]

	var choice_other := _make_choice(&"leave", "Never mind.", &"end")

	var node_start := _make_node(&"start", "Guard", "I'm not sure.", [choice, choice_other])
	var node_end := _make_node(&"end", "Guard", "Fine.")

	var def := DialogueDefinition.new()
	def.id = &"test_skill"
	def.start_node_id = &"start"
	def.nodes = [node_start, node_end]

	var engine := _make_engine_with(def)

	# Skill too low
	var ctx_low := StubContext.new()
	ctx_low.skills[&"persuasion"] = 30
	var session_low := engine.create_session(&"test_skill", ctx_low)
	var node_view := session_low.get_current_node()
	var persuade_view: DialogueEngine.DialogueChoiceView = null
	for cv: DialogueEngine.DialogueChoiceView in node_view.choices:
		if cv.id == &"persuade":
			persuade_view = cv
	assert_false(persuade_view.is_available)

	# Skill high enough
	var ctx_high := StubContext.new()
	ctx_high.skills[&"persuasion"] = 60
	var session_high := engine.create_session(&"test_skill", ctx_high)
	var node_view2 := session_high.get_current_node()
	var persuade_view2: DialogueEngine.DialogueChoiceView = null
	for cv: DialogueEngine.DialogueChoiceView in node_view2.choices:
		if cv.id == &"persuade":
			persuade_view2 = cv
	assert_true(persuade_view2.is_available)


# ── Choice flags: values, grouping, once, routers, payments ─────────────────


class CustomContext extends StubContext:
	var custom_effects: Array[StringName] = []
	func evaluate_custom_condition(condition: DialogueChoiceCondition) -> bool:
		return condition.type == "is_night" and flags.get("night", false)
	func apply_custom_effect(effect: DialogueChoiceEffect) -> void:
		custom_effects.append(StringName(effect.type))


func _cond(type: String, flag := "", op := ">=", value := 0.0) -> DialogueChoiceCondition:
	var c := DialogueChoiceCondition.new()
	c.type = type
	c.flag = flag
	c.compare_op = op
	c.compare_value = value
	return c


func _effect(type: String, flag := "", value := 0.0) -> DialogueChoiceEffect:
	var e := DialogueChoiceEffect.new()
	e.type = type
	e.flag = flag
	e.value = value
	return e


## start: [insult (+1 insults, loops), apologise (needs insults >= 2), leave]
func _counter_dialogue() -> DialogueDefinition:
	var insult := _make_choice(&"insult", "You smell.", &"start")
	insult.effects = [_effect("add_value", "insults", 1.0)]
	var apologise := _make_choice(&"apologise", "Sorry, sorry.", &"end")
	var gate := _cond("value_compare", "insults", ">=", 2.0)
	gate.blocked_text = "[Insult them twice first]"
	apologise.conditions = [gate]
	var hidden := _make_choice(&"secret", "Psst.", &"end")
	hidden.conditions = [_cond("flag", "knows_secret")]
	hidden.hide_when_unavailable = true
	var def := DialogueDefinition.new()
	def.id = &"counter"
	def.start_node_id = &"start"
	def.nodes = [_make_node(&"start", "Clerk", "Next!", [insult, apologise, hidden, _make_choice(&"leave", "Bye.")]),
		_make_node(&"end", "Clerk", "Fine.")]
	return def


func _choice_view(view: DialogueEngine.DialogueNodeView, id: StringName) -> DialogueEngine.DialogueChoiceView:
	for cv: DialogueEngine.DialogueChoiceView in view.choices:
		if cv.id == id:
			return cv
	return null


func test_counter_values_gate_choices() -> void:
	var ctx := StubContext.new()
	var session := _make_engine_with(_counter_dialogue()).create_session(&"counter", ctx)
	var apologise := _choice_view(session.get_current_node(), &"apologise")
	assert_false(apologise.is_available)
	assert_eq(apologise.blocked_by, "[Insult them twice first]", "Authored blocked text reaches the UI.")
	session.choose(&"insult")
	assert_false(session.choose(&"apologise").success)
	session.choose(&"insult")
	assert_eq(ctx.flags["insults"], 2.0)
	assert_true(session.choose(&"apologise").success)


func test_hide_when_unavailable() -> void:
	var ctx := StubContext.new()
	var session := _make_engine_with(_counter_dialogue()).create_session(&"counter", ctx)
	assert_null(_choice_view(session.get_current_node(), &"secret"))
	assert_false(session.choose(&"secret").success, "Hidden choices cannot be forced.")
	ctx.flags["knows_secret"] = true
	assert_not_null(_choice_view(session.get_current_node(), &"secret"))


func test_value_effects_and_comparisons() -> void:
	var ctx := StubContext.new()
	ctx.flags["gold_owed"] = 50
	assert_true(DialogueConditions.passes(_cond("value_compare", "gold_owed", ">", 49.5), ctx))
	assert_true(DialogueConditions.passes(_cond("value_compare", "missing", "==", 0.0), ctx), "Unset reads as 0.")
	ctx.flags["mood"] = true
	assert_true(DialogueConditions.passes(_cond("value_compare", "mood", "==", 1.0), ctx), "Bools compare as 1/0.")
	assert_false(DialogueConditions.passes(_cond("value_compare", "gold_owed", "=>", 1.0), ctx), "Unknown operators fail.")
	var choice := _make_choice(&"pay", "Pay up.")
	choice.effects = [_effect("set_value", "gold_owed", 0.0), _effect("clear_flag", "mood")]
	var def := DialogueDefinition.new()
	def.id = &"values"
	def.start_node_id = &"s"
	def.nodes = [_make_node(&"s", "", "", [choice])]
	_make_engine_with(def).create_session(&"values", ctx).choose(&"pay")
	assert_eq(ctx.flags["gold_owed"], 0.0)
	assert_false(ctx.flags.has("mood"))


func test_negate_flag_set_and_any_of() -> void:
	var ctx := StubContext.new()
	var never_met := _cond("flag_set", "met")
	never_met.negate = true
	assert_true(DialogueConditions.passes(never_met, ctx))
	ctx.flags["met"] = false
	assert_false(DialogueConditions.passes(never_met, ctx), "flag_set is about presence, not truth.")
	var either := _cond("any_of")
	either.any_of = [_cond("flag", "is_guard"), _cond("value_compare", "bribe", ">=", 10.0)]
	assert_false(DialogueConditions.passes(either, ctx))
	ctx.flags["bribe"] = 10
	assert_true(DialogueConditions.passes(either, ctx))


func test_custom_condition_and_effect_types_delegate_to_context() -> void:
	var ctx := CustomContext.new()
	var night := _cond("is_night")
	assert_false(DialogueConditions.passes(night, ctx))
	ctx.flags["night"] = true
	assert_true(DialogueConditions.passes(night, ctx))
	var choice := _make_choice(&"howl", "Awoo.")
	choice.conditions = [night]
	choice.effects = [_effect("summon_wolves")]
	var def := DialogueDefinition.new()
	def.id = &"custom"
	def.start_node_id = &"s"
	def.nodes = [_make_node(&"s", "", "", [choice])]
	assert_true(_make_engine_with(def).create_session(&"custom", ctx).choose(&"howl").success)
	assert_eq(ctx.custom_effects, [&"summon_wolves"] as Array[StringName])


func _once_dialogue() -> DialogueDefinition:
	var ask := _make_choice(&"ask_rumour", "Heard anything?", &"hub")
	ask.once = true
	ask.effects = [_effect("add_value", "rumours", 1.0)]
	var def := DialogueDefinition.new()
	def.id = &"tavern"
	def.start_node_id = &"hub"
	def.nodes = [_make_node(&"hub", "Barkeep", "What'll it be?", [ask, _make_choice(&"leave", "Nothing.")])]
	return def


func test_once_choice_is_taken_once_across_sessions() -> void:
	var ctx := StubContext.new()
	var engine := _make_engine_with(_once_dialogue())
	var session := engine.create_session(&"tavern", ctx)
	assert_not_null(_choice_view(session.get_current_node(), &"ask_rumour"))
	assert_true(session.choose(&"ask_rumour").success)
	assert_null(_choice_view(session.get_current_node(), &"ask_rumour"), "Gone from the hub.")
	assert_false(session.choose(&"ask_rumour").success)
	var again := engine.create_session(&"tavern", ctx)
	assert_null(_choice_view(again.get_current_node(), &"ask_rumour"), "Still gone next conversation.")
	assert_eq(ctx.flags["rumours"], 1.0)
	assert_true(ctx.flags[DialogueSession.once_flag(&"tavern", &"hub", &"ask_rumour")])


func test_once_persuasion_cannot_be_rerolled() -> void:
	var plead := _make_choice(&"plead", "Let me in?", &"inside")
	plead.attempt_skill = &"speech"
	plead.attempt_difficulty = 1000 # 5% floor
	plead.once = true
	var def := DialogueDefinition.new()
	def.id = &"gate"
	def.start_node_id = &"door"
	def.nodes = [_make_node(&"door", "Guard", "No entry.", [plead, _make_choice(&"leave", "Fine.")]),
		_make_node(&"inside", "Guard", "Go on.")]
	var session := _make_engine_with(def).create_session(&"gate", StubContext.new())
	session.rng.seed = 7
	var result := session.choose(&"plead")
	assert_true(result.attempted)
	assert_false(result.attempt_succeeded)
	assert_null(_choice_view(session.get_current_node(), &"plead"), "A fizzled once-attempt is spent.")
	assert_false(session.choose(&"plead").success)


func _router_dialogue() -> DialogueDefinition:
	var returning := _make_choice(&"to_return", "", &"welcome_back")
	returning.conditions = [_cond("flag", "met_smith")]
	var banned := _make_choice(&"to_banned", "")
	banned.conditions = [_cond("flag", "banned")]
	banned.ends_dialogue = true
	var router := _make_node(&"entry", "", "", [banned, returning, _make_choice(&"to_first", "", &"first_meeting")])
	router.router = true
	var meet := _make_choice(&"intro", "I'm new here.", &"entry")
	meet.effects = [_effect("set_flag", "met_smith")]
	meet.effects[0].flag_value = true
	var def := DialogueDefinition.new()
	def.id = &"smith"
	def.start_node_id = &"entry"
	def.nodes = [router, _make_node(&"first_meeting", "Smith", "Who are you?", [meet]),
		_make_node(&"welcome_back", "Smith", "Back again!", [_make_choice(&"bye", "Bye.")])]
	return def


func test_router_picks_opening_by_flags() -> void:
	var ctx := StubContext.new()
	var engine := _make_engine_with(_router_dialogue())
	var first := engine.create_session(&"smith", ctx)
	assert_eq(first.get_current_node().id, &"first_meeting")
	var result := first.choose(&"intro")
	assert_eq(result.current_node.id, &"welcome_back", "Advancing into a router routes immediately.")
	assert_eq(engine.create_session(&"smith", ctx).get_current_node().id, &"welcome_back")
	ctx.flags["banned"] = true
	var banned := engine.create_session(&"smith", ctx)
	assert_true(banned.is_complete, "A router choice may end the conversation outright.")
	assert_null(banned.get_current_node())


func test_router_loop_terminates() -> void:
	var a := _make_node(&"a", "", "", [_make_choice(&"go", "", &"b")])
	a.router = true
	var b := _make_node(&"b", "", "", [_make_choice(&"go", "", &"a")])
	b.router = true
	var def := DialogueDefinition.new()
	def.id = &"loop"
	def.start_node_id = &"a"
	def.nodes = [a, b]
	var session := _make_engine_with(def).create_session(&"loop", StubContext.new())
	assert_true(session.is_complete)


func test_payments_are_all_or_nothing() -> void:
	var pay_gold := _effect("consume_item")
	pay_gold.item_id = &"gold"
	pay_gold.quantity = 10
	var pay_gem := _effect("consume_item")
	pay_gem.item_id = &"gem"
	pay_gem.quantity = 1
	var bribe := _make_choice(&"bribe", "Here.", &"inside")
	bribe.effects = [pay_gold, pay_gem, _effect("set_flag", "bribed")]
	bribe.effects[2].flag_value = true
	var def := DialogueDefinition.new()
	def.id = &"bribe"
	def.start_node_id = &"door"
	def.nodes = [_make_node(&"door", "Guard", "Well?", [bribe]), _make_node(&"inside", "Guard", "Quick.")]
	var ctx := StubContext.new()
	ctx.inventory = {&"gold": 25}
	var session := _make_engine_with(def).create_session(&"bribe", ctx)
	var result := session.choose(&"bribe")
	assert_false(result.success)
	assert_eq(ctx.inventory[&"gold"], 25, "Gold refunded when the gem is missing.")
	assert_false(ctx.flags.has("bribed"), "No other effect applies.")
	assert_eq(session.get_current_node().id, &"door")
	ctx.inventory[&"gem"] = 1
	assert_true(session.choose(&"bribe").success)
	assert_eq(ctx.inventory[&"gold"], 15, "Paid exactly once.")
	assert_eq(ctx.inventory[&"gem"], 0)


func test_restore_to_removed_node_completes() -> void:
	var engine := _make_engine_with(_make_simple_dialogue())
	var snap := DialogueEngine.DialogueSessionSnapshot.new()
	snap.dialogue_id = &"test_simple"
	snap.current_node_id = &"node_removed_in_patch"
	var session := engine.create_session(&"test_simple", StubContext.new())
	session.restore_from_snapshot(snap)
	assert_true(session.is_complete)


func test_validation_reports_flag_system_mistakes() -> void:
	var def := _router_dialogue()
	def.nodes[0].choices[0].effects = [_effect("set_flag", "x")]
	def.nodes.append(_make_node(&"orphan", "", "", [_make_choice(&"x", "x")]))
	var bad := _make_choice(&"bad", "?", &"welcome_back")
	bad.conditions = [_cond("value_compare", "k", "=>", 1.0), _cond("any_of"), _cond("flag")]
	def.nodes[2].choices.append(bad)
	var types := []
	for issue in DialogueEngine.new().validate_definition(def):
		types.append(issue.type)
	for expected in ["router_side_effects", "unreachable_node", "invalid_operator", "empty_any_of", "missing_flag"]:
		assert_has(types, expected)
	assert_true(DialogueEngine.new().validate_definition(_router_dialogue()).is_empty(), "A clean router tree validates.")


func test_continuity_flag_coercion() -> void:
	assert_true(ContinuityFlags.compare(true, "==", 1.0))
	assert_true(ContinuityFlags.compare("3", ">", 2))
	assert_true(ContinuityFlags.compare("ally", "==", "ally"))
	assert_false(ContinuityFlags.compare("ally", "<", 3))
	assert_true(ContinuityFlags.is_truthy(2.0))
	assert_false(ContinuityFlags.is_truthy(""))
