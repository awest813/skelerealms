## Perks, feats, traits, ranks, stat modifiers, abilities and skills polish.
## Run with the GUT framework (https://github.com/bitwes/Gut).
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _NamedComponent extends SKEntityComponent:
	func _init(component_name: String) -> void:
		name = component_name


var _manager: SKEntityManager
var _old_config = null
var _owned: Array[StringName] = []


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	_old_config = SkeleRealmsGlobal.config
	if SkeleRealmsGlobal.config == null:
		SkeleRealmsGlobal.config = load("res://sk_config.tres")
	SkeleRealmsGlobal.config.compile()


func after_each() -> void:
	SkeleRealmsGlobal.config = _old_config
	for pid in _owned:
		PerkSystem.unregister_perk(pid)
	_owned.clear()


# ── Builders ─────────────────────────────────────────────────────────────


func _entity(ref: StringName, player := false) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.world = &"w"
	var skills := SkillsComponent.new()
	skills.skills = {&"guns": 10, &"speech": 20} as Dictionary
	e.add_child(skills)
	var attrs := AttributesComponent.new()
	attrs.attributes = {&"strength": 5, &"agility": 8} as Dictionary
	e.add_child(attrs)
	e.add_child(VitalsComponent.new())
	e.add_child(PerkComponent.new())
	if player:
		e.add_child(_NamedComponent.new("PlayerComponent"))
	for c in e.get_children():
		(c as Node).set_process(false)
		(c as Node).set_physics_process(false)
	_manager._add_entity_raw(e)
	return e


func _perk(id: StringName, effects: Array = [], setup := Callable()) -> Perk:
	var p := Perk.new()
	p.id = id
	p.perk_name = str(id)
	var typed: Array[PerkEffect] = []
	for fx in effects:
		typed.append(fx)
	p.effects = typed
	if setup.is_valid():
		setup.call(p)
	PerkSystem.register_perk(p)
	_owned.append(id)
	return p


func _fx(type: String, fields := {}) -> PerkEffect:
	var fx := PerkEffect.new()
	fx.type = type
	for k in fields:
		fx.set(k, fields[k])
	return fx


func _comp(e: SKEntity) -> PerkComponent:
	return e.get_component("PerkComponent") as PerkComponent


func _skills(e: SKEntity) -> SKEntityComponent:
	return e.get_component("SkillsComponent")


func _vitals(e: SKEntity) -> VitalsComponent:
	return e.get_component("VitalsComponent") as VitalsComponent


# ── Ranks ────────────────────────────────────────────────────────────────


func test_ranks_stack_and_gate_on_level() -> void:
	var e := _entity(&"r1")
	_perk(&"toughness", [_fx("vital_max", {"vital": "health", "amount": 10.0})], func(p: Perk) -> void:
		p.max_rank = 3
		p.required_level = 2
		p.level_per_rank = 3)
	var comp := _comp(e)
	var skills := _skills(e) as SkillsComponent
	comp.perk_points = 5
	skills.level = 1
	assert_false(PerkSystem.can_take(e, &"toughness").ok, "Rank 1 needs level 2.")
	skills.level = 2
	assert_true(PerkSystem.grant(e, &"toughness"))
	assert_eq(PerkSystem.get_rank(e, &"toughness"), 1)
	var check := PerkSystem.can_take(e, &"toughness")
	assert_false(check.ok, "Rank 2 needs level 5.")
	assert_eq(check.reason, "Requires character level 5.")
	skills.level = 8
	assert_true(PerkSystem.grant(e, &"toughness"))
	assert_true(PerkSystem.grant(e, &"toughness"))
	assert_eq(PerkSystem.get_rank(e, &"toughness"), 3)
	assert_eq(comp.perk_points, 2, "Each rank costs its point.")
	assert_eq(_vitals(e).vitals["max_health"], 130.0, "Three ranks of +10.")
	assert_eq(PerkSystem.can_take(e, &"toughness").reason, "Already at max rank.")


func test_feats_spend_feat_points_and_traits_are_free_only() -> void:
	var e := _entity(&"f1")
	_perk(&"cleave", [], func(p: Perk) -> void: p.kind = Perk.Kind.FEAT)
	_perk(&"night_owl", [], func(p: Perk) -> void: p.kind = Perk.Kind.TRAIT)
	var comp := _comp(e)
	comp.perk_points = 3
	assert_eq(PerkSystem.can_take(e, &"cleave").reason, "No feat points.", "Perk points do not buy feats.")
	comp.feat_points = 1
	assert_true(PerkSystem.grant(e, &"cleave"))
	assert_eq(comp.feat_points, 0)
	assert_eq(comp.perk_points, 3, "Feats leave perk points alone.")
	assert_false(PerkSystem.can_take(e, &"night_owl").ok, "Traits cannot be bought.")
	assert_true(PerkSystem.grant_free(e, &"night_owl"))
	assert_eq(PerkSystem.get_rank(e, &"night_owl"), 1)


func test_feat_point_interval_on_level_up() -> void:
	var e := _entity(&"f2")
	var comp := _comp(e)
	comp.feat_point_interval = 2
	comp._on_character_levelled_up(1)
	comp._on_character_levelled_up(2)
	comp._on_character_levelled_up(3)
	comp._on_character_levelled_up(4)
	assert_eq(comp.perk_points, 4, "One perk point per level.")
	assert_eq(comp.feat_points, 2, "One feat point every second level.")


func test_excludes_block_both_ways() -> void:
	var e := _entity(&"x1")
	_perk(&"pacifist", [], func(p: Perk) -> void: p.excludes = [&"bloodlust"] as Array[StringName])
	_perk(&"bloodlust")
	_comp(e).perk_points = 2
	assert_true(PerkSystem.grant(e, &"bloodlust"))
	assert_eq(PerkSystem.can_take(e, &"pacifist").reason, "Conflicts with 'bloodlust'.", "The newcomer's list counts.")
	assert_false(PerkSystem.grant_free(e, &"pacifist"), "Free grants respect exclusions.")
	var e2 := _entity(&"x2")
	_comp(e2).perk_points = 2
	assert_true(PerkSystem.grant(e2, &"pacifist"))
	assert_false(PerkSystem.can_take(e2, &"bloodlust").ok, "The held perk's list counts too.")


func test_attribute_and_skill_requirements() -> void:
	var e := _entity(&"a1")
	_perk(&"strongarm", [], func(p: Perk) -> void: p.required_attributes = {&"strength": 7})
	_perk(&"marksman", [], func(p: Perk) -> void: p.required_skills = {&"guns": 15})
	_comp(e).perk_points = 2
	assert_eq(PerkSystem.can_take(e, &"strongarm").reason, "Requires strength 7.")
	((e.get_component("AttributesComponent") as AttributesComponent).attributes as Dictionary)[&"strength"] = 7
	assert_true(PerkSystem.can_take(e, &"strongarm").ok)
	assert_eq(PerkSystem.can_take(e, &"marksman").reason, "Requires guns 15.")
	(_skills(e) as SkillsComponent).skills[&"guns"] = 15
	assert_true(PerkSystem.grant(e, &"marksman"))


# ── Revoke / respec ──────────────────────────────────────────────────────


func test_revoke_refunds_reverses_and_respects_dependents() -> void:
	var e := _entity(&"v1")
	_perk(&"base", [_fx("vital_max", {"vital": "health", "amount": 20.0})], func(p: Perk) -> void: p.max_rank = 2)
	_perk(&"advanced", [], func(p: Perk) -> void: p.required_perks = [&"base"] as Array[StringName])
	var comp := _comp(e)
	comp.perk_points = 3
	assert_true(PerkSystem.grant(e, &"base"))
	assert_true(PerkSystem.grant(e, &"base"))
	assert_true(PerkSystem.grant(e, &"advanced"))
	assert_eq(_vitals(e).vitals["max_health"], 140.0)
	assert_true(PerkSystem.revoke(e, &"base"), "Dropping to rank 1 keeps the requirement met.")
	assert_eq(PerkSystem.get_rank(e, &"base"), 1)
	assert_eq(_vitals(e).vitals["max_health"], 120.0, "One rank reversed.")
	assert_eq(_vitals(e).vitals["health"], 120.0, "Health clamps to the lower max.")
	assert_eq(comp.perk_points, 1, "Refunded.")
	assert_false(PerkSystem.revoke(e, &"base"), "Last rank blocked while 'advanced' needs it.")
	assert_eq(PerkSystem.dependents(e, &"base"), [&"advanced"] as Array[StringName])
	assert_true(PerkSystem.revoke(e, &"advanced"))
	assert_true(PerkSystem.revoke(e, &"base"))
	assert_eq(PerkSystem.get_rank(e, &"base"), 0)
	assert_eq(comp.perk_points, 3, "Everything refunded.")
	assert_eq(_vitals(e).vitals["max_health"], 100.0)


func test_respec_keeps_free_grants() -> void:
	var e := _entity(&"v2")
	_perk(&"origin_gift", [_fx("vital_max", {"vital": "moxie", "amount": 10.0})])
	_perk(&"bought", [], func(p: Perk) -> void: p.cost = 2)
	_perk(&"chained", [], func(p: Perk) -> void: p.required_perks = [&"bought"] as Array[StringName])
	var comp := _comp(e)
	comp.perk_points = 3
	assert_true(PerkSystem.grant_free(e, &"origin_gift"))
	assert_true(PerkSystem.grant(e, &"bought"))
	assert_true(PerkSystem.grant(e, &"chained"))
	assert_eq(comp.perk_points, 0)
	assert_eq(PerkSystem.respec(e), 2, "Both bought perks come off, dependents first.")
	assert_eq(comp.perk_points, 3)
	assert_true(PerkSystem.entity_has_perk(e, &"origin_gift"), "Free grants survive.")
	assert_false(PerkSystem.entity_has_perk(e, &"bought"))
	assert_eq(_vitals(e).vitals["max_moxie"], 110.0)


# ── Stats and gameplay hooks ─────────────────────────────────────────────


func test_stat_add_and_mult_scale_by_rank() -> void:
	var e := _entity(&"s1")
	_perk(&"bulk", [_fx("stat_add", {"stat": &"carry_weight", "amount": 25.0})], func(p: Perk) -> void: p.max_rank = 2)
	_perk(&"pack_mule", [_fx("stat_mult", {"stat": &"carry_weight", "multiplier": 1.5})])
	assert_eq(PerkSystem.get_stat(e, &"carry_weight", 100.0), 100.0, "No perks, no change.")
	PerkSystem.grant_free(e, &"bulk")
	PerkSystem.grant_free(e, &"bulk")
	PerkSystem.grant_free(e, &"pack_mule")
	assert_eq(PerkSystem.get_stat(e, &"carry_weight", 100.0), 225.0, "(100 + 2×25) × 1.5.")
	assert_eq(PerkSystem.multiplier(e, &"reload_speed"), 1.0, "Unknown stats are neutral.")


func test_hit_pipeline_applies_attacker_and_target_modifiers() -> void:
	var attacker := _entity(&"shooter")
	var target := _entity(&"victim")
	var damageable := DamageableComponent.new()
	target.add_child(damageable)
	var hurtbox := SKHurtbox.new()
	hurtbox.owner_entity_ref = &"victim"
	target.add_child(hurtbox)
	var captured: Array = []
	damageable.damaged.connect(func(info): captured.append(info))
	_perk(&"gunslinger", [_fx("stat_mult", {"stat": &"damage_dealt_ranged", "multiplier": 2.0})])
	_perk(&"thick_skin", [_fx("stat_mult", {"stat": &"damage_taken_ballistic", "multiplier": 0.75})])
	PerkSystem.grant_free(attacker, &"gunslinger")
	PerkSystem.grant_free(target, &"thick_skin")
	var action := CombatAction.new()
	action.id = &"shoot"
	action.action_type = CombatAction.ActionType.RANGED
	action.base_damage = {&"ballistic": 10.0}
	action.crit_chance = 0.0
	var hitbox := SKHitbox.new()
	hitbox.owner_entity_ref = &"shooter"
	var result := HitPipeline.resolve_hit(hitbox, hurtbox, action, "shooter", &"rifle")
	hitbox.free()
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(captured.size(), 1)
	assert_almost_eq(float(captured[0].damage_effects[&"ballistic"]), 15.0, 0.001, "10 × 2 × 0.75.")
	action.action_type = CombatAction.ActionType.MELEE
	assert_almost_eq(PerkSystem.damage_multiplier(attacker, null, &"ballistic", action), 1.0, 0.001, "Ranged bonus skips melee.")


func test_reload_spread_and_recoil_modifiers() -> void:
	var e := _entity(&"gunner")
	var wc := WeaponComponent.new()
	e.add_child(wc)
	wc.process_mode = Node.PROCESS_MODE_DISABLED
	var def := WeaponDefinition.new()
	def.id = &"rifle"
	def.reload_time = 2.0
	def.spread = 4.0
	def.ads_spread = 1.0
	def.recoil = 2.0
	assert_eq(wc.get_reload_time(def), 2.0)
	_perk(&"quick_hands", [
		_fx("stat_mult", {"stat": &"reload_speed", "multiplier": 2.0}),
		_fx("stat_mult", {"stat": &"weapon_spread", "multiplier": 0.5}),
		_fx("stat_mult", {"stat": &"weapon_recoil", "multiplier": 0.75}),
	])
	PerkSystem.grant_free(e, &"quick_hands")
	assert_eq(wc.get_reload_time(def), 1.0, "Twice as fast.")
	var shot := wc.describe_shot(def, CombatAction.new(), 1.0)
	assert_eq(shot["spread"], 2.0)
	assert_eq(shot["ads_spread"], 0.5)
	assert_eq(shot["recoil"], 1.5)


func test_stamina_cost_multiplier() -> void:
	var e := _entity(&"brawler")
	var vitals := _vitals(e)
	var action := CombatAction.new()
	action.id = &"swing"
	action.stamina_cost = 40.0
	_perk(&"conditioning", [_fx("stat_mult", {"stat": &"stamina_cost", "multiplier": 0.5})])
	PerkSystem.grant_free(e, &"conditioning")
	assert_eq(action.effective_stamina_cost(vitals), 20.0)
	action.pay_cost(vitals)
	assert_eq(vitals.vitals["moxie"], 80.0, "Half the stamina spent.")
	vitals.change_moxie(-65.0)
	assert_false(action.can_afford(vitals), "15 moxie cannot pay a 20-cost swing.")
	vitals.change_moxie(5.0)
	assert_true(action.can_afford(vitals), "20 moxie pays the discounted cost.")


# ── Skills ───────────────────────────────────────────────────────────────


func test_skill_bonus_feeds_effective_skill_and_dialogue() -> void:
	var e := _entity(&"Player", true)
	_perk(&"silver_tongue", [_fx("skill_bonus", {"skill_id": &"speech", "amount": 5.0})], func(p: Perk) -> void: p.max_rank = 2)
	PerkSystem.grant_free(e, &"silver_tongue")
	PerkSystem.grant_free(e, &"silver_tongue")
	var skills := _skills(e) as SkillsComponent
	assert_eq(skills.get_skill(&"speech"), 20, "Base unchanged.")
	assert_eq(skills.get_effective_skill(&"speech"), 30, "20 + 2×5.")
	assert_eq(DialogueContext.new().get_skill_level(&"speech"), 30, "Dialogue checks read the effective skill.")
	assert_eq(DialogueContext.new().get_skill_level(&"unknown"), 0)


func test_skill_cap_stops_levels() -> void:
	var e := _entity(&"cap")
	var skills := _skills(e) as SkillsComponent
	skills.skill_cap = 11
	skills.add_skill_xp(&"guns", 10000)
	assert_eq(skills.get_skill(&"guns"), 11, "Capped.")
	assert_eq(int(skills.skill_xp[&"guns"]), 0, "A capped skill banks nothing.")


func test_skill_levels_feed_character_xp() -> void:
	var e := _entity(&"cx")
	var skills := _skills(e) as SkillsComponent
	skills.character_xp_per_skill_level = 7
	var before := skills.character_xp
	var target := SkeleRealmsGlobal.config.compute_skill(10)
	skills.add_skill_xp(&"guns", target)
	assert_eq(skills.get_skill(&"guns"), 11)
	assert_eq(skills.character_xp, before + 7, "Each skill level awards character XP.")


func test_skills_load_tolerates_json_floats() -> void:
	var e := _entity(&"js")
	var skills := _skills(e) as SkillsComponent
	var data: Variant = JSON.parse_string(JSON.stringify(skills.save()))
	(data as Dictionary)["skills"]["guns"] = 12.0
	(data as Dictionary)["skill_xp"] = {"guns": 30.0}
	skills.load_data(data)
	assert_eq(skills.get_skill(&"guns"), 12)
	assert_true(skills.skills[&"guns"] is int, "Levels stay integral.")
	assert_eq(int(skills.skill_xp[&"guns"]), 30)
	skills.add_skill_xp(&"guns", 1)
	assert_eq(int(skills.skill_xp[&"guns"]), 31, "XP keeps accumulating after a load.")


# ── Abilities ────────────────────────────────────────────────────────────


func test_ability_cost_cooldown_and_save() -> void:
	var e := _entity(&"ab")
	_perk(&"war_cry", [_fx("ability", {"ability": &"war_cry", "cooldown": 10.0, "cost_vital": "moxie", "cost_amount": 30.0})],
		func(p: Perk) -> void: p.kind = Perk.Kind.FEAT)
	assert_false(PerkSystem.can_use_ability(e, &"war_cry").ok, "Unknown before the feat.")
	_comp(e).feat_points = 1
	assert_true(PerkSystem.grant(e, &"war_cry"))
	assert_eq(PerkSystem.get_abilities(e), [&"war_cry"] as Array[StringName])
	watch_signals(PerkSystem)
	assert_true(PerkSystem.use_ability(e, &"war_cry"))
	assert_signal_emitted(PerkSystem, "ability_used")
	assert_eq(_vitals(e).vitals["moxie"], 70.0, "Cost paid.")
	var check := PerkSystem.can_use_ability(e, &"war_cry")
	assert_false(check.ok)
	assert_eq(check.cooldown, 10.0)
	var comp := _comp(e)
	comp.tick_cooldowns(4.0)
	var saved := JSON.parse_string(JSON.stringify(comp.save())) as Dictionary
	var e2 := _entity(&"ab2")
	_comp(e2).load_data(saved)
	assert_almost_eq(_comp(e2).cooldown_left(&"war_cry"), 6.0, 0.001, "Cooldown persists.")
	watch_signals(comp)
	comp.tick_cooldowns(6.5)
	assert_signal_emitted(comp, "ability_ready")
	_vitals(e).change_moxie(-60.0)
	assert_eq(PerkSystem.can_use_ability(e, &"war_cry").reason, "Not enough moxie.")


# ── Persistence and validation ───────────────────────────────────────────


func test_component_save_load_round_trip() -> void:
	var e := _entity(&"sv")
	_perk(&"ranked", [], func(p: Perk) -> void: p.max_rank = 3)
	var comp := _comp(e)
	comp.perk_points = 4
	comp.feat_points = 2
	PerkSystem.grant(e, &"ranked")
	PerkSystem.grant(e, &"ranked")
	var data := JSON.parse_string(JSON.stringify(comp.save())) as Dictionary
	var e2 := _entity(&"sv2")
	var c2 := _comp(e2)
	c2.load_data(data)
	assert_eq(c2.rank_of(&"ranked"), 2)
	assert_eq(int(c2.paid[&"ranked"]), 2)
	assert_eq(c2.perk_points, 2)
	assert_eq(c2.feat_points, 2)
	assert_true(PerkSystem.revoke(e2, &"ranked"), "Loaded ledgers refund.")
	assert_eq(c2.perk_points, 3)


func test_origin_uses_free_grants() -> void:
	var e := _entity(&"org")
	_perk(&"heritage", [_fx("vital_max", {"vital": "health", "amount": 5.0})])
	var origin := Origin.new()
	origin.id = &"wanderer"
	origin.starting_perks = [&"heritage"] as Array[StringName]
	assert_true(origin.apply_to(e))
	assert_true(origin.apply_to(e), "Re-applying is idempotent.")
	assert_eq(PerkSystem.get_rank(e, &"heritage"), 1)
	assert_eq(int(_comp(e).paid.get(&"heritage", 0)), 0, "Origin perks are free.")
	assert_eq(_vitals(e).vitals["max_health"], 105.0)
	assert_eq(PerkSystem.respec(e), 0, "Respec keeps origin perks.")


func test_validate_new_fields() -> void:
	var bad := Perk.new()
	bad.id = &"bad"
	bad.max_rank = 0
	bad.cost = -1
	bad.required_perks = [&"x"] as Array[StringName]
	bad.excludes = [&"x"] as Array[StringName]
	var effects: Array[PerkEffect] = [
		_fx("stat_add"),
		_fx("stat_mult", {"stat": &"a", "multiplier": 0.0}),
		_fx("skill_bonus"),
		_fx("ability", {"cooldown": -1.0}),
	]
	bad.effects = effects
	var types: Array = PerkSystem.validate_perk(bad).map(func(i): return i["type"])
	for t in ["bad_rank", "bad_cost", "contradiction", "missing_stat", "bad_multiplier", "missing_skill", "missing_ability", "bad_ability"]:
		assert_true(types.has(t), "Expected %s in %s." % [t, types])
	var good := Perk.new()
	good.id = &"good"
	good.effects.assign([_fx("stat_mult", {"stat": &"damage_dealt", "multiplier": 1.1})])
	assert_eq(PerkSystem.validate_perk(good), [])


func test_ranged_action_constant_matches_combat_action() -> void:
	assert_eq(PerkSystem._ACTION_RANGED, CombatAction.ActionType.RANGED,
		"PerkSystem mirrors the enum without naming CombatAction (script cycle).")
