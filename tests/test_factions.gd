## Faction (coven) support: opinions, reputation, membership, ranks, NPC
## opinions, crime, ownership, saves and dialogue hooks.
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


## Stand-in for a component type the code only checks by name.
class _NamedComponent extends SKEntityComponent:
	func _init(component_name: String) -> void:
		name = component_name


var _manager: SKEntityManager
var _added: Array[StringName] = []


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	_added.clear()


func after_each() -> void:
	for id in _added:
		CovenSystem.remove_coven(id)
		CrimeMaster.crimes.erase(id)
	CrimeMaster.crime_queue.clear()


func _coven(id: StringName, opinions: Dictionary = {}, ranks: Dictionary = {}) -> Coven:
	var c := Coven.new()
	c.coven_id = id
	for k in opinions:
		c.other_coven_opinions[k] = opinions[k]
	for r in ranks:
		c.ranks[r] = ranks[r]
	CovenSystem.add_coven(c)
	_added.append(id)
	return c


func _entity(ref: StringName, covens: Dictionary = {}, player := false) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.form_id = ref
	e.world = &"w"
	if player:
		e.add_child(_NamedComponent.new("PlayerComponent"))
	if not covens.is_empty():
		var cc := CovensComponent.new()
		for k in covens:
			cc.covens[k] = covens[k]
		e.add_child(cc)
	for c in e.get_children():
		(c as Node).set_process(false)
	_manager._add_entity_raw(e)
	return e


func _npc(ref: StringName, covens: Dictionary) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.form_id = ref
	e.world = &"w"
	e.add_child(NPCComponent.new())
	e.add_child(NavigatorComponent.new())
	e.add_child(PuppetSpawnerComponent.new())
	e.add_child(InteractiveComponent.new())
	e.add_child(GOAPComponent.new())
	var cc := CovensComponent.new()
	for k in covens:
		cc.covens[k] = covens[k]
	e.add_child(cc)
	for c in e.get_children():
		(c as Node).set_process(false)
		(c as Node).set_physics_process(false)
	_manager._add_entity_raw(e)
	return e


# ── Opinions ─────────────────────────────────────────────────────────────


func test_opinions_clamp_and_signal_threshold_crossings() -> void:
	_coven(&"t_guild")
	watch_signals(CovenSystem)
	CovenSystem.change_opinion(&"t_guild", &"t_bandits", -10)
	assert_eq(CovenSystem.get_opinion(&"t_guild", &"t_bandits"), -10)
	assert_signal_emit_count(CovenSystem, "disposition_changed", 0, "-10 is still neutral.")
	CovenSystem.change_opinion(&"t_guild", &"t_bandits", -500)
	assert_eq(CovenSystem.get_opinion(&"t_guild", &"t_bandits"), CovenSystem.OPINION_MIN, "Opinions clamp.")
	assert_signal_emitted_with_parameters(CovenSystem, "disposition_changed",
		[&"t_guild", &"t_bandits", Coven.Disposition.NEUTRAL, Coven.Disposition.HOSTILE])
	assert_true(CovenSystem.are_hostile(&"t_bandits", &"t_guild"), "Hostility is checked both ways.")
	CovenSystem.change_opinion(&"t_guild", &"t_bandits", 0)
	assert_signal_emit_count(CovenSystem, "opinion_changed", 2, "No-op changes stay quiet.")


func test_member_opinion_and_mutual_changes() -> void:
	var a := _coven(&"t_a")
	_coven(&"t_b")
	a.member_opinion = 40
	assert_eq(CovenSystem.get_opinion(&"t_a", &"t_a"), 40, "Covens regard members by member_opinion.")
	CovenSystem.change_mutual_opinion(&"t_a", &"t_b", 30)
	assert_eq(CovenSystem.get_opinion(&"t_a", &"t_b"), 30)
	assert_eq(CovenSystem.get_opinion(&"t_b", &"t_a"), 30)


func test_rank_ladder_steps() -> void:
	var c := _coven(&"t_ladder", {}, {1: "Novice", 5: "Adept", 9: "Master"})
	assert_eq(c.min_rank(), 1)
	assert_eq(c.max_rank(), 9)
	assert_eq(c.step_rank(1, 1), 5)
	assert_eq(c.step_rank(9, 1), 9, "Promotion stops at the top.")
	assert_eq(c.step_rank(5, -1), 1)
	assert_eq(c.step_rank(1, -1), 1, "Demotion stops at the bottom.")
	assert_eq(Coven.new().step_rank(3, 1), 4, "Without a ladder ranks are integers.")


# ── Player reputation ────────────────────────────────────────────────────


func test_player_is_implicitly_in_the_player_coven() -> void:
	var guards := _coven(&"t_guards", {&"Player": -40})
	var player := _entity(&"Player", {}, true)
	assert_true(CovenSystem.covens_of(player).has(CovenSystem.player_coven()))
	assert_true(CovenSystem.find_player() == player)
	assert_eq(CovenSystem.get_reputation(&"t_guards"), -40)
	assert_eq(CovenSystem.coven_opinion_of(&"t_guards", player), -40)
	assert_eq(CovenSystem.coven_disposition_of(&"t_guards", player), Coven.Disposition.HOSTILE)
	CovenSystem.change_reputation(&"t_guards", 70)
	assert_eq(guards.other_coven_opinions[&"Player"], 30)


func test_npc_opinion_uses_player_reputation() -> void:
	_coven(&"t_guards", {&"Player": -50})
	_entity(&"Player", {}, true)
	var guard := _npc(&"guard1", {&"t_guards": 1})
	var npc := guard.get_component("NPCComponent") as NPCComponent
	assert_eq(npc.determine_opinion_of(&"Player"), -50.0,
		"A player without a CovensComponent must still be judged by reputation.")


func test_minimum_mode_is_not_masked_by_zero_entries() -> void:
	_coven(&"t_guards", {&"t_merchants": 80})
	_coven(&"t_merchants")
	_entity(&"trader", {&"t_merchants": 1})
	var trader_e := _manager.get_entity(&"trader")
	trader_e.add_child(_NamedComponent.new("NPCComponent")) # a threat-type entity
	var guard := _npc(&"guard2", {&"t_guards": 1})
	var npc := guard.get_component("NPCComponent") as NPCComponent
	npc.opinion_mode = 0
	assert_eq(npc.determine_opinion_of(&"trader"), 80.0, "A zero crime entry must not mask an allied faction.")
	npc.npc_opinions[&"trader"] = 25.0
	npc.opinion_mode = 2
	assert_almost_eq(npc.determine_opinion_of(&"trader"), 52.5, 0.001, "Average mode must not truncate.")


func test_crimes_lower_faction_opinion_of_coven_less_player() -> void:
	_coven(&"t_town")
	var player := _entity(&"Player", {}, true)
	_entity(&"shopkeep", {&"t_town": 1})
	CrimeMaster.add_crime(Crime.new(&"assault", &"Player", &"shopkeep"), &"witness")
	CrimeMaster._process_crime_queue()
	assert_lt(CovenSystem.coven_opinion_of(&"t_town", player), 0, "Crimes count against the player even without covens.")
	assert_true(CovenSystem.is_hostile_to(&"shopkeep", player) or CovenSystem.coven_opinion_of(&"t_town", player) < 0)


# ── Membership ───────────────────────────────────────────────────────────


func test_join_promote_leave_with_signals() -> void:
	_coven(&"t_mages", {}, {1: "Apprentice", 3: "Wizard"})
	var player := _entity(&"Player", {}, true)
	watch_signals(CovenSystem)
	assert_true(CovenSystem.join(player, &"t_mages"), "Joining adds a CovensComponent when missing.")
	var cc := player.get_node("CovensComponent") as CovensComponent
	watch_signals(cc)
	assert_eq(CovenSystem.get_rank(player, &"t_mages"), 1, "Rank 0 joins at the lowest rank.")
	assert_true(player.is_in_group(&"t_mages"))
	assert_eq(cc.promote(&"t_mages"), 3)
	assert_signal_emitted_with_parameters(cc, "rank_changed", [&"t_mages", 1, 3])
	var members := CovenSystem.get_members(&"t_mages")
	assert_true(members.size() == 1 and members[0] == player)
	assert_true(CovenSystem.leave(player, &"t_mages"))
	assert_false(CovenSystem.leave(player, &"t_mages"), "Leaving twice reports false.")
	assert_false(player.is_in_group(&"t_mages"))
	assert_signal_emitted(cc, "left_coven")
	assert_signal_emit_count(CovenSystem, "membership_changed", 3, "Join, promote and leave are announced.")
	assert_eq(cc.promote(&"t_mages"), 0, "Non-members cannot be promoted.")


func test_runtime_membership_survives_save_and_load() -> void:
	_coven(&"t_thieves")
	var player := _entity(&"Player", {}, true)
	CovenSystem.join(player, &"t_thieves", 2)
	var data := player.save()
	var fresh := _entity(&"Player2")
	fresh.load_data(data)
	var cc := fresh.get_node_or_null("CovensComponent") as CovensComponent
	assert_not_null(cc, "A CovensComponent added at runtime must be recreated on load.")
	assert_eq(cc.get_coven_rank(&"t_thieves"), 2)
	assert_true(fresh.is_in_group(&"t_thieves"))


func test_load_drops_groups_for_left_covens() -> void:
	var e := _entity(&"member", {&"t_old": 1})
	_coven(&"t_old")
	var cc := e.get_node("CovensComponent") as CovensComponent
	assert_true(e.is_in_group(&"t_old"))
	cc.load_data({"covens": {"t_new": 1}})
	assert_false(e.is_in_group(&"t_old"), "Stale coven groups must be removed on load.")
	assert_true(e.is_in_group(&"t_new"))


func test_coven_rank_data_without_coven_is_skipped() -> void:
	var bad := CovenRankData.new()
	var cc := CovensComponent.new([bad])
	assert_true(cc.covens.is_empty())
	cc.free()


# ── Ownership ────────────────────────────────────────────────────────────


func _item(owner: StringName) -> ItemComponent:
	var item := ItemComponent.new()
	item.item_owner = owner
	autofree(item)
	return item


func test_faction_owned_items() -> void:
	var guild := _coven(&"t_guild2", {&"t_friends": 30})
	_coven(&"t_friends")
	_entity(&"member", {&"t_guild2": 1})
	_entity(&"friend", {&"t_friends": 1})
	_entity(&"stranger")
	var item := _item(&"t_guild2")
	assert_false(item._is_theft_for(&"member"), "Members may take faction property.")
	assert_false(item._is_theft_for(&"friend"), "Friends of the faction may take it.")
	assert_true(item._is_theft_for(&"stranger"), "Strangers steal.")
	guild.other_coven_opinions[&"t_friends"] = 0
	assert_true(item._is_theft_for(&"friend"))


func test_owner_factions_decide_trust() -> void:
	_coven(&"t_family", {&"Player": 40})
	_coven(&"Player_side", {&"t_family": -90}) # the taker's own view must not matter
	_entity(&"farmer", {&"t_family": 1})
	_entity(&"Player", {}, true)
	var item := _item(&"farmer")
	assert_false(item._is_theft_for(&"Player"), "The owner's family trusts the player.")
	CovenSystem.set_opinion(&"t_family", &"Player", 0)
	assert_true(item._is_theft_for(&"Player"))
	_added.append(&"Player_side")


func test_theft_of_faction_property_is_a_crime_against_the_faction() -> void:
	_coven(&"t_temple")
	var player := _entity(&"Player", {}, true)
	CrimeMaster.add_crime(Crime.new(&"theft", &"Player", &"t_temple"), &"priest")
	CrimeMaster._process_crime_queue()
	assert_gt(CrimeMaster.max_crime_severity(&"Player", &"t_temple"), 0)
	assert_lt(CovenSystem.coven_opinion_of(&"t_temple", player), 0)


# ── Dialogue ─────────────────────────────────────────────────────────────


func _choice(id: StringName, effects: Array = [], conditions: Array = []) -> DialogueChoice:
	var c := DialogueChoice.new()
	c.id = id
	c.text = str(id)
	c.next_node_id = &"start"
	for e in effects:
		c.effects.append(e)
	for k in conditions:
		c.conditions.append(k)
	return c


func test_dialogue_join_and_rank_gates() -> void:
	_coven(&"t_order", {}, {1: "Squire", 2: "Knight"})
	var player := _entity(&"Player", {}, true)
	var join := DialogueChoiceEffect.new()
	join.type = "faction_join"
	join.faction_id = &"t_order"
	var promote := DialogueChoiceEffect.new()
	promote.type = "faction_promote"
	promote.faction_id = &"t_order"
	var knight_only := DialogueChoiceCondition.new()
	knight_only.type = "faction_rank_min"
	knight_only.faction_id = &"t_order"
	knight_only.min_value = 2
	var member := DialogueChoiceCondition.new()
	member.type = "faction_member"
	member.faction_id = &"t_order"
	var node := DialogueNode.new()
	node.id = &"start"
	node.speaker = "Marshal"
	node.text = "..."
	node.choices.append(_choice(&"join", [join]))
	node.choices.append(_choice(&"knight", [promote], [member]))
	node.choices.append(_choice(&"secret", [], [knight_only]))
	var def := DialogueDefinition.new()
	def.id = &"t_order_talk"
	def.start_node_id = &"start"
	def.nodes = [node]
	var engine := DialogueEngine.new()
	engine.register_dialogue(def)
	assert_true(engine.validate_definition(def).filter(func(i): return i.type == "missing_faction").is_empty())
	var ctx := DialogueContext.new()
	var session := engine.create_session(&"t_order_talk", ctx)
	assert_eq(ctx.get_faction_rank(&"t_order"), 0)
	session.choose(&"join")
	assert_eq(CovenSystem.get_rank(player, &"t_order"), 1, "faction_join joins at the lowest rank.")
	session.choose(&"join")
	session.choose(&"knight")
	assert_eq(CovenSystem.get_rank(player, &"t_order"), 2, "faction_promote climbs the ladder.")
	session.choose(&"join")
	assert_eq(CovenSystem.get_rank(player, &"t_order"), 2, "Joining again never demotes.")
	assert_true(DialogueConditions.passes(knight_only, ctx))


func test_dialogue_validation_flags_missing_faction() -> void:
	var cond := DialogueChoiceCondition.new()
	cond.type = "faction_member"
	var eff := DialogueChoiceEffect.new()
	eff.type = "faction_leave"
	var node := DialogueNode.new()
	node.id = &"start"
	node.choices.append(_choice(&"x", [eff], [cond]))
	var def := DialogueDefinition.new()
	def.id = &"t_bad"
	def.start_node_id = &"start"
	def.nodes = [node]
	var issues := DialogueEngine.new().validate_definition(def).filter(func(i): return i.type == "missing_faction")
	assert_eq(issues.size(), 2, "Both the condition and the effect lack a faction.")


func test_reputation_through_dialogue_context() -> void:
	_coven(&"t_merchants")
	var ctx := DialogueContext.new()
	ctx.adjust_faction_reputation(&"t_merchants", 250)
	assert_eq(ctx.get_faction_reputation(&"t_merchants"), CovenSystem.OPINION_MAX)


func test_reset_restores_authored_opinions() -> void:
	var c := _coven(&"t_reset", {&"Player": 10})
	CovenSystem.change_reputation(&"t_reset", 50)
	CovenSystem.reset_data()
	assert_eq(c.other_coven_opinions[&"Player"], 10)
