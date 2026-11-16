extends GutTest
## Unit tests for the genre-agnostic weapon framework (Milestone 2):
## WeaponDefinition data, WeaponComponent state (equip/ammo/reload/condition/
## fire gating/save-load), WeaponController (fire modes/ADS/recoil/spread), the
## item bridge, and condition-scaled damage through HitPipeline.


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass
	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


var _manager: SKEntityManager
var _manual_free: Array = []


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)


func after_each() -> void:
	for o in _manual_free:
		if is_instance_valid(o):
			o.free()
	_manual_free.clear()


func _make_entity(id: String) -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	_manager._add_entity_raw(e)
	return e


## Entity with a WeaponComponent; processing disabled so tests drive it manually.
func _make_weapon(id: String) -> WeaponComponent:
	var e := _make_entity(id)
	var wc := WeaponComponent.new()
	e.add_child(wc)
	wc.process_mode = Node.PROCESS_MODE_DISABLED
	return wc


func _action() -> CombatAction:
	var a := CombatAction.new()
	a.id = &"shoot"
	a.action_type = CombatAction.ActionType.RANGED
	a.base_damage = {&"ballistic": 10.0}
	a.crit_chance = 0.0
	a.hitscan_range = 100.0
	return a


## Standard firearm definition; tests override fields as needed.
func _def() -> WeaponDefinition:
	var d := WeaponDefinition.new()
	d.id = &"rifle"
	d.weapon_class = &"firearm"
	d.attack_action = _action()
	d.ammo_type = &"rounds"
	d.magazine_size = 3
	d.reload_time = 1.0
	d.fire_mode = WeaponDefinition.FireMode.SEMI_AUTO
	d.shot_interval = 0.1
	d.equip_time = 0.0
	d.max_condition = 100.0
	d.condition_wear_per_shot = 1.0
	d.condition_min_damage_multiplier = 0.6
	d.spread = 2.0
	d.ads_spread = 0.5
	d.ads_time = 0.2
	d.recoil = 1.0
	return d


func _clear_cooldown(wc: WeaponComponent) -> void:
	wc._process(0.5)


# ── WeaponDefinition ─────────────────────────────────────────────────────


func test_definition_ammo_helpers() -> void:
	var d := _def()
	assert_true(d.uses_ammo())
	assert_true(d.has_magazine())
	assert_true(d.uses_condition())
	d.magazine_size = 0
	assert_true(d.uses_ammo())
	assert_false(d.has_magazine(), "Single-shot has ammo but no magazine.")
	d.ammo_type = &""
	assert_false(d.uses_ammo())
	assert_false(d.has_magazine())


func test_definition_condition_scale() -> void:
	var d := _def()
	assert_eq(d.condition_damage_scale(100.0), 1.0)
	assert_eq(d.condition_damage_scale(0.0), 0.6)
	assert_almost_eq(d.condition_damage_scale(50.0), 0.8, 0.001)
	d.max_condition = 0.0
	assert_eq(d.condition_damage_scale(0.0), 1.0, "Disabled condition never scales.")


func test_definition_validate() -> void:
	assert_eq(_def().validate(), [])
	var bad := _def()
	bad.id = &""
	bad.attack_action = null
	assert_true(bad.validate().has("missing_id"))
	assert_true(bad.validate().has("missing_attack_action"))
	var neg := _def()
	neg.magazine_size = -1
	assert_true(neg.validate().has("negative_magazine_size"))


# ── WeaponComponent: equipping & ammo ────────────────────────────────────


func test_equip_loaded_magazine_weapon() -> void:
	var wc := _make_weapon("w_equip")
	assert_true(wc.equip_weapon(_def()))
	assert_eq(wc.magazine_ammo, 3)
	assert_true(wc.chambered)
	assert_eq(wc.get_ready_ammo(), 4, "Magazine plus one chambered (+1).")
	assert_eq(wc.condition, 100.0)
	assert_true(wc.can_fire())


func test_equip_single_shot_weapon() -> void:
	var d := _def()
	d.magazine_size = 0
	var wc := _make_weapon("w_single")
	wc.equip_weapon(d)
	assert_eq(wc.magazine_ammo, 0)
	assert_true(wc.chambered)
	assert_eq(wc.get_ready_ammo(), 1)


func test_equip_melee_ignores_ammo() -> void:
	var d := _def()
	d.ammo_type = &""
	d.weapon_class = &"melee"
	d.attack_action.action_type = CombatAction.ActionType.MELEE
	var wc := _make_weapon("w_melee")
	wc.equip_weapon(d)
	assert_false(wc.equipped.uses_ammo())
	assert_true(wc.can_fire())
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)


func test_equip_unloaded() -> void:
	var wc := _make_weapon("w_unloaded")
	wc.equip_weapon(_def(), false)
	assert_eq(wc.magazine_ammo, 0)
	assert_false(wc.chambered)
	assert_false(wc.can_fire())


func test_equip_null_fails() -> void:
	var wc := _make_weapon("w_null")
	assert_false(wc.equip_weapon(null))
	assert_null(wc.equipped)


func test_add_ammo_and_totals() -> void:
	var wc := _make_weapon("w_ammo")
	wc.equip_weapon(_def())
	assert_eq(wc.add_ammo(10), 10)
	assert_eq(wc.reserve_ammo, 10)
	assert_eq(wc.get_total_ammo(), 14, "4 ready + 10 reserve.")
	assert_eq(wc.add_ammo(-5), 0, "Negative ammo is rejected.")


func test_equip_time_gates_firing() -> void:
	var d := _def()
	d.equip_time = 0.5
	var wc := _make_weapon("w_equiptime")
	wc.equip_weapon(d)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.EQUIPPING)
	wc._process(0.5)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)


# ── WeaponComponent: firing ──────────────────────────────────────────────


func test_fire_consumes_and_chambers() -> void:
	var wc := _make_weapon("w_fire")
	wc.equip_weapon(_def())
	watch_signals(wc)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)
	assert_signal_emitted(wc, "fired")
	assert_eq(wc.magazine_ammo, 2)
	assert_true(wc.chambered)
	assert_eq(wc.get_ready_ammo(), 3)


func test_fire_until_empty_then_dry_fire() -> void:
	var wc := _make_weapon("w_empty")
	wc.equip_weapon(_def())
	watch_signals(wc)
	# 3 in mag + 1 chambered = 4 shots.
	for i in 4:
		assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED, "Shot %d" % (i + 1))
		_clear_cooldown(wc)
	assert_eq(wc.get_ready_ammo(), 0)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.EMPTY)
	assert_signal_emitted(wc, "dry_fired")


func test_fire_cooldown_gating() -> void:
	var wc := _make_weapon("w_cd")
	wc.equip_weapon(_def())
	wc.try_fire()
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.COOLDOWN)
	_clear_cooldown(wc)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)


func test_fire_no_weapon() -> void:
	var wc := _make_weapon("w_none")
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.NO_WEAPON)


func test_fire_broken_condition() -> void:
	var d := _def()
	d.condition_wear_per_shot = 100.0
	var wc := _make_weapon("w_broken")
	wc.equip_weapon(d)
	watch_signals(wc)
	wc.try_fire()
	assert_eq(wc.condition, 0.0)
	assert_signal_emitted(wc, "jammed")
	_clear_cooldown(wc)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.BROKEN)


# ── WeaponComponent: reloading ───────────────────────────────────────────


func test_reload_magazine_from_empty() -> void:
	var wc := _make_weapon("w_reload")
	wc.equip_weapon(_def())
	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	wc.add_ammo(10)
	watch_signals(wc)
	assert_true(wc.start_reload())
	assert_signal_emitted(wc, "reload_started")
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.RELOADING)
	wc._process(1.0)
	assert_signal_emitted(wc, "reload_finished")
	assert_eq(wc.magazine_ammo, 2)
	assert_true(wc.chambered)
	assert_eq(wc.reserve_ammo, 7)
	assert_eq(wc.get_ready_ammo(), 3)


func test_tactical_reload_preserves_chambered() -> void:
	var wc := _make_weapon("w_tactical")
	wc.equip_weapon(_def())
	wc.try_fire() # mag 2, chambered
	_clear_cooldown(wc)
	wc.add_ammo(10)
	wc.start_reload()
	wc._process(1.0)
	assert_eq(wc.magazine_ammo, 3)
	assert_true(wc.chambered, "Chambered round is kept on tactical reload.")
	assert_eq(wc.get_ready_ammo(), 4)
	assert_eq(wc.reserve_ammo, 9)


func test_reload_single_shot_chambers_from_reserve() -> void:
	var d := _def()
	d.magazine_size = 0
	var wc := _make_weapon("w_ss_reload")
	wc.equip_weapon(d)
	wc.try_fire()
	_clear_cooldown(wc)
	assert_false(wc.chambered)
	wc.add_ammo(5)
	wc.start_reload()
	wc._process(1.0)
	assert_true(wc.chambered)
	assert_eq(wc.reserve_ammo, 4)


func test_reload_requires_reserve_and_need() -> void:
	var wc := _make_weapon("w_reload_guard")
	wc.equip_weapon(_def())
	assert_false(wc.start_reload(), "Full weapon cannot reload.")
	wc.try_fire()
	_clear_cooldown(wc)
	assert_false(wc.start_reload(), "No reserve ammo.")
	wc.add_ammo(1)
	assert_true(wc.start_reload())


func test_cancel_reload() -> void:
	var wc := _make_weapon("w_cancel")
	wc.equip_weapon(_def())
	wc.try_fire()
	_clear_cooldown(wc)
	wc.add_ammo(5)
	wc.start_reload()
	wc.cancel_reload()
	assert_true(wc.can_fire(), "Cancelled reload returns to ready.")


func test_melee_cannot_reload() -> void:
	var d := _def()
	d.ammo_type = &""
	var wc := _make_weapon("w_melee_reload")
	wc.equip_weapon(d)
	assert_false(wc.start_reload())


# ── WeaponComponent: condition & damage scaling ──────────────────────────


func test_condition_wears_per_shot() -> void:
	var wc := _make_weapon("w_wear")
	wc.equip_weapon(_def())
	wc.try_fire()
	assert_eq(wc.condition, 99.0)


func test_build_shot_packet_scales_with_condition() -> void:
	var wc := _make_weapon("w_scale")
	wc.equip_weapon(_def())
	var full := wc.build_shot_packet("shooter")
	assert_eq(full.damage_effects[&"ballistic"], 10.0)
	wc.condition = 0.0
	var broken := wc.build_shot_packet("shooter")
	assert_almost_eq(broken.damage_effects[&"ballistic"], 6.0, 0.001)
	assert_eq(broken.source_weapon, &"rifle")


func test_repair_restores_condition() -> void:
	var wc := _make_weapon("w_repair")
	wc.equip_weapon(_def())
	wc.condition = 20.0
	wc.repair(50.0)
	assert_eq(wc.condition, 70.0)
	wc.repair(1000.0)
	assert_eq(wc.condition, 100.0, "Repair clamps to max.")


# ── WeaponComponent: save / load ─────────────────────────────────────────


func test_save_load_round_trip() -> void:
	var wc := _make_weapon("w_save")
	wc.equip_weapon(_def())
	wc.try_fire()
	_clear_cooldown(wc)
	wc.add_ammo(7)
	wc.condition = 55.0
	var data := wc.save()

	var wc2 := _make_weapon("w_load")
	wc2.load_data(data)
	assert_eq(wc2.magazine_ammo, wc.magazine_ammo)
	assert_eq(wc2.chambered, wc.chambered)
	assert_eq(wc2.reserve_ammo, 7)
	assert_eq(wc2.condition, 55.0)
	assert_eq(wc2.get_pending_weapon_id(), &"rifle")


func test_load_mismatched_id_clears_equipped() -> void:
	var wc := _make_weapon("w_mismatch")
	wc.equip_weapon(_def())
	var other := _def()
	other.id = &"pistol"
	wc.load_data({"equipped_id": "pistol", "magazine_ammo": 1, "chambered": true})
	assert_null(wc.equipped, "Live def must not survive an id mismatch.")
	assert_eq(wc.get_pending_weapon_id(), &"pistol")
	assert_eq(wc.magazine_ammo, 1)


# ── Item bridge ──────────────────────────────────────────────────────────


func test_equip_from_item() -> void:
	var item := _make_entity("rifle_item")
	var ic := ItemComponent.new()
	item.add_child(ic)
	var wd := WeaponDataComponent.new()
	wd.weapon_definition = _def()
	ic.add_child(wd)
	var eq := EquippableDataComponent.new()
	eq.valid_slots = [&"hand"]
	ic.add_child(eq)

	var wc := _make_weapon("w_from_item")
	assert_true(wc.equip_from_item(&"rifle_item"))
	assert_eq(wc.equipped.id, &"rifle")
	assert_false(wc.equip_from_item(&"no_such_item"))


# ── WeaponController: fire modes ─────────────────────────────────────────


func _make_controller(wc: WeaponComponent) -> WeaponController:
	var ctrl := WeaponController.new()
	add_child_autofree(ctrl)
	ctrl.process_mode = Node.PROCESS_MODE_DISABLED
	ctrl.setup(wc)
	return ctrl


func _tick(wc: WeaponComponent, ctrl: WeaponController, delta: float) -> void:
	wc._process(delta)
	ctrl._process(delta)


func test_semi_auto_one_shot_per_pull() -> void:
	var wc := _make_weapon("w_semi")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	assert_signal_emit_count(ctrl, "shot_fired", 1)
	_tick(wc, ctrl, 0.2)
	ctrl.pull_trigger() # still latched — no second shot
	assert_signal_emit_count(ctrl, "shot_fired", 1)
	ctrl.release_trigger()
	_tick(wc, ctrl, 0.2)
	ctrl.pull_trigger()
	assert_signal_emit_count(ctrl, "shot_fired", 2)


func test_full_auto_fires_while_held() -> void:
	var d := _def()
	d.fire_mode = WeaponDefinition.FireMode.FULL_AUTO
	var wc := _make_weapon("w_auto")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 6:
		_tick(wc, ctrl, 0.15)
	assert_signal_emit_count(ctrl, "shot_fired", 4, "Mag 3 + chamber 1 = 4 shots.")
	ctrl.release_trigger()


func test_burst_fires_fixed_count() -> void:
	var d := _def()
	d.fire_mode = WeaponDefinition.FireMode.BURST
	d.burst_count = 2
	d.magazine_size = 10
	var wc := _make_weapon("w_burst")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 6:
		_tick(wc, ctrl, 0.15)
	assert_signal_emit_count(ctrl, "shot_fired", 2, "Burst stops at burst_count.")
	assert_false(ctrl.trigger_held)


func test_auto_reload_on_empty() -> void:
	var wc := _make_weapon("w_autoreload")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	ctrl.auto_reload = true
	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	wc.add_ammo(5)
	ctrl.pull_trigger() # empty -> dry fire -> auto reload
	assert_true(wc._state == WeaponComponent.WeaponState.RELOADING)


# ── WeaponController: ADS / recoil / spread ──────────────────────────────


func test_ads_transition_and_spread() -> void:
	var wc := _make_weapon("w_ads")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	assert_eq(ctrl.compute_spread(), 2.0, "Hip spread.")
	ctrl.set_aiming(true)
	for i in 10:
		_tick(wc, ctrl, 0.05)
	assert_almost_eq(ctrl.ads_progress, 1.0, 0.01)
	assert_almost_eq(ctrl.compute_spread(), 0.5, 0.01, "ADS spread.")


func test_recoil_accumulates_and_recovers() -> void:
	var wc := _make_weapon("w_recoil")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	ctrl.pull_trigger()
	assert_gt(ctrl.recoil_accumulated, 0.0)
	assert_gt(ctrl.compute_spread(), 2.0, "Recoil widens spread.")
	ctrl.release_trigger()
	for i in 20:
		_tick(wc, ctrl, 0.1)
	assert_eq(ctrl.recoil_accumulated, 0.0, "Recoil recovers to zero.")


func test_apply_spread_normalized() -> void:
	var wc := _make_weapon("w_spread")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	var dir := ctrl.apply_spread(Vector3.FORWARD)
	assert_almost_eq(dir.length(), 1.0, 0.001)


func test_resolve_shot_without_weapon_misses() -> void:
	var wc := _make_weapon("w_noresolve")
	var ctrl := _make_controller(wc)
	assert_eq(ctrl.resolve_shot(null, Vector3.ZERO, Vector3.FORWARD), HitPipeline.HitResult.MISSED)


# ── HitPipeline condition-scale integration ──────────────────────────────


func test_hit_pipeline_applies_damage_scale() -> void:
	var target := _make_entity("target")
	var damageable := DamageableComponent.new()
	target.add_child(damageable)
	var hurtbox := SKHurtbox.new()
	hurtbox.owner_entity_ref = &"target"
	target.add_child(hurtbox)
	var captured: Array = []
	damageable.damaged.connect(func(info): captured.append(info))

	var action := _action()
	var hitbox := SKHitbox.new()
	hitbox.owner_entity_ref = &"shooter"
	var result := HitPipeline.resolve_hit(hitbox, hurtbox, action, "shooter", &"rifle", 2.0)
	hitbox.free()
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(captured.size(), 1)
	assert_eq(captured[0].damage_effects[&"ballistic"], 20.0, "10 base × 2 scale.")


# ── NPC weapon AI (WeaponCombatModule) ───────────────────────────────────


## Shooter entity with a loaded weapon + an NPC stub targeting "target" at dist.
func _npc_weapon_scenario(dist: float) -> Array:
	var shooter := _make_entity("shooter")
	var wc := WeaponComponent.new()
	shooter.add_child(wc)
	wc.process_mode = Node.PROCESS_MODE_DISABLED
	wc.equip_weapon(_def())
	var target := _make_entity("target")
	target.position = Vector3(0, 0, dist)
	var npc := NPCComponent.new()
	_manual_free.append(npc)
	npc.parent_entity = shooter
	npc.in_combat = true
	npc._combat_target = "target"
	var module := WeaponCombatModule.new()
	_manual_free.append(module)
	module.link(npc)
	module.initialize()
	return [module, wc, npc]


func test_npc_fires_when_ready_and_in_range() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	watch_signals(module)
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_signal_emitted(module, "request_shot")
	assert_eq(wc.get_ready_ammo(), before - 1)


func test_npc_reloads_when_empty() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	wc.add_ammo(5)
	module._process(module.decision_interval + 0.01)
	assert_true(wc._state == WeaponComponent.WeaponState.RELOADING)


func test_npc_holds_fire_out_of_range() -> void:
	var s := _npc_weapon_scenario(100.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	watch_signals(module)
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_signal_not_emitted(module, "request_shot")
	assert_eq(wc.get_ready_ammo(), before)


func test_npc_holds_fire_out_of_combat() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	var npc: NPCComponent = s[2]
	npc.in_combat = false
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_eq(wc.get_ready_ammo(), before)


func test_npc_holds_fire_without_target() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	var npc: NPCComponent = s[2]
	npc._combat_target = ""
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_eq(wc.get_ready_ammo(), before)
