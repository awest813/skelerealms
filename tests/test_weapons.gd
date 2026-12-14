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


func test_unequip_clears_saved_weapon_id() -> void:
	var wc := _make_weapon("w_unequip_save")
	wc.equip_weapon(_def())
	assert_eq(wc.save()["equipped_id"], "rifle")
	wc.unequip()
	assert_eq(wc.get_pending_weapon_id(), &"", "Unequipping drops the pending id.")
	assert_eq(wc.save()["equipped_id"], "", "An intentionally unequipped weapon stays unequipped on load.")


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
	var inventory := InventoryComponent.new()
	wc.parent_entity.add_child(inventory)
	inventory.add_to_inventory("rifle_item")
	wc.link_inventory(inventory)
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


func test_burst_single_fires_once() -> void:
	var d := _def()
	d.fire_mode = WeaponDefinition.FireMode.BURST
	d.burst_count = 1
	d.magazine_size = 10
	var wc := _make_weapon("w_burst_one")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 4:
		_tick(wc, ctrl, 0.15)
	assert_signal_emit_count(ctrl, "shot_fired", 1, "A one-round burst fires exactly once.")
	assert_false(ctrl.trigger_held)


func test_controller_setup_relinks_reload_signals() -> void:
	var first := _make_weapon("w_relink_first")
	first.equip_weapon(_def())
	var second := _make_weapon("w_relink_second")
	second.equip_weapon(_def())
	var ctrl := _make_controller(first)
	ctrl.setup(second)
	for i in 2:
		first.try_fire()
		_clear_cooldown(first)
		second.try_fire()
		_clear_cooldown(second)
	first.add_ammo(5)
	second.add_ammo(5)
	watch_signals(ctrl)
	assert_true(first.start_reload())
	assert_signal_not_emitted(ctrl, "reload_started", "The replaced component is disconnected.")
	assert_true(second.start_reload())
	assert_signal_emitted(ctrl, "reload_started", "The current component stays connected.")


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


# ── Inventory-backed ammo stacks ─────────────────────────────────────────


func _make_inventory(id: String) -> InventoryComponent:
	var e := _make_entity(id)
	var inv := InventoryComponent.new()
	e.add_child(inv)
	inv.process_mode = Node.PROCESS_MODE_DISABLED
	return inv


func _make_weapon_item(id: String, def: WeaponDefinition) -> SKEntity:
	var item := _make_entity(id)
	var ic := ItemComponent.new()
	item.add_child(ic)
	var wd := WeaponDataComponent.new()
	wd.weapon_definition = def
	ic.add_child(wd)
	return item


## Entity with an inventory and a linked weapon component.
func _make_armed_actor(id: String) -> Array:
	var e := _make_entity(id)
	var inv := InventoryComponent.new()
	e.add_child(inv)
	var wc := WeaponComponent.new()
	e.add_child(wc)
	wc.process_mode = Node.PROCESS_MODE_DISABLED
	return [e, inv, wc]


func test_inventory_ammo_stacks() -> void:
	var inv := _make_inventory("inv_ammo")
	watch_signals(inv)
	assert_eq(inv.add_ammo(&"rounds", 12), 12)
	assert_eq(inv.count_ammo(&"rounds"), 12)
	assert_true(inv.has_ammo(&"rounds", 12))
	assert_false(inv.has_ammo(&"rounds", 13))
	assert_eq(inv.add_ammo(&"rounds", -1), 0, "Negative ammo is rejected.")
	assert_eq(inv.add_ammo(&"", 5), 0, "Empty ammo type is rejected.")
	assert_eq(inv.remove_ammo(&"rounds", 5), 5)
	assert_eq(inv.count_ammo(&"rounds"), 7)
	assert_eq(inv.remove_ammo(&"rounds", 100), 7, "Never removes more than the stack.")
	assert_eq(inv.count_ammo(&"rounds"), 0)
	assert_eq(inv.remove_ammo(&"rounds", 1), 0)
	assert_signal_emit_count(inv, "ammo_changed", 3)


func test_inventory_ammo_transfer_and_json_round_trip() -> void:
	var a := _make_inventory("inv_a")
	var b := _make_inventory("inv_b")
	a.add_ammo(&"arrows", 20)
	assert_true(a.transfer_ammo_to(b, &"arrows", 6))
	assert_eq(a.count_ammo(&"arrows"), 14)
	assert_eq(b.count_ammo(&"arrows"), 6)
	assert_false(a.transfer_ammo_to(b, &"arrows", 100), "Overdraft is rejected.")
	assert_false(a.transfer_ammo_to(a, &"arrows", 1), "Self-transfer is rejected.")
	a.add_ammo(&"cells", 3)

	# JSON turns StringName keys into Strings; loading must accept both.
	var round_tripped: Dictionary = JSON.parse_string(JSON.stringify(a.save()))
	var loaded := _make_inventory("inv_loaded")
	loaded.load_data(round_tripped)
	assert_eq(loaded.count_ammo(&"arrows"), 14)
	assert_eq(loaded.count_ammo(&"cells"), 3)


func test_weapon_reserve_uses_linked_inventory() -> void:
	var parts := _make_armed_actor("armed")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	assert_eq(wc.inventory, inv, "A sibling inventory is linked automatically.")
	wc.equip_weapon(_def())
	assert_eq(wc.add_ammo(10), 10)
	assert_eq(inv.count_ammo(&"rounds"), 10, "Reserve ammo is stored as an inventory stack.")
	assert_eq(wc.get_reserve_ammo(), 10)
	assert_eq(wc.reserve_ammo, 10, "The public reserve property reads the stack.")
	assert_eq(wc.get_total_ammo(), 14)
	wc.add_ammo(3, &"arrows")
	assert_eq(wc.get_reserve_ammo(), 10, "Another ammo type does not change the equipped reserve.")

	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	assert_eq(wc.get_ready_ammo(), 0)
	assert_true(wc.start_reload())
	wc._process(1.0)
	assert_eq(wc.get_ready_ammo(), 3)
	assert_eq(wc.get_reserve_ammo(), 7)
	assert_eq(wc.reserve_ammo, 7, "The public reserve property follows the stack after a reload.")
	assert_eq(inv.count_ammo(&"rounds"), 7, "Reload consumes the inventory stack.")

	inv.remove_ammo(&"rounds", 7)
	assert_false(wc.start_reload(), "No stack means no reload.")


# ── Weapon restore after load ────────────────────────────────────────────


func test_restore_weapon_from_inventory_item() -> void:
	_make_weapon_item("owned_rifle", _def())
	var parts := _make_armed_actor("restorer")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	assert_true(inv.add_to_inventory("owned_rifle"))
	inv.add_ammo(&"rounds", 7)

	wc.load_data({
		"equipped_id": "rifle",
		"magazine_ammo": 2,
		"chambered": true,
		"reserve_ammo": 7,
		"condition": 55.0,
	})
	assert_true(wc.try_restore_equipped())
	assert_eq(wc.equipped.id, &"rifle")
	assert_eq(wc.magazine_ammo, 2, "Saved magazine state survives restore.")
	assert_true(wc.chambered)
	assert_eq(wc.condition, 55.0)
	assert_eq(wc.get_reserve_ammo(), 7)


func test_restore_migrates_legacy_reserve_into_inventory() -> void:
	_make_weapon_item("legacy_rifle", _def())
	var parts := _make_armed_actor("legacy_restorer")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	assert_true(inv.add_to_inventory("legacy_rifle"))
	# Pre-inventory-stack save: reserve lived only on the weapon component.
	wc.load_data({"equipped_id": "rifle", "reserve_ammo": 7, "condition": 88.0})
	assert_true(wc.try_restore_equipped())
	assert_eq(inv.count_ammo(&"rounds"), 7, "Legacy reserve is seeded into the stack.")
	assert_eq(wc.get_reserve_ammo(), 7)
	assert_eq(wc.get_pending_weapon_id(), &"", "A successful restore clears the pending id.")


func test_restore_migrates_legacy_reserve_when_already_equipped() -> void:
	_make_weapon_item("legacy_equipped", _def())
	var parts := _make_armed_actor("legacy_pre_equipped")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	assert_true(inv.add_to_inventory("legacy_equipped"))
	# The host restores the same weapon before applying the save, so the live
	# definition already matches the saved id.
	wc.equip_weapon(_def())
	wc.load_data({"equipped_id": "rifle", "reserve_ammo": 6, "condition": 70.0})
	assert_true(wc.try_restore_equipped())
	assert_eq(inv.count_ammo(&"rounds"), 6, "Legacy reserve still migrates on the live-definition path.")
	assert_eq(wc.condition, 70.0)
	assert_eq(wc.get_pending_weapon_id(), &"")


func test_restore_weapon_from_equipment_slot() -> void:
	var item := _make_weapon_item("equipped_rifle", _def())
	var eq := EquippableDataComponent.new()
	eq.valid_slots = [&"hand"]
	(item.get_component("ItemComponent") as ItemComponent).add_child(eq)

	var parts := _make_armed_actor("equipment_restorer")
	var entity: SKEntity = parts[0]
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	var equipment := EquipmentComponent.new()
	entity.add_child(equipment)
	_make_weapon_item("spare_rifle", _def())
	assert_true(inv.add_to_inventory("spare_rifle"))
	assert_true(inv.add_to_inventory("equipped_rifle"))
	assert_true(equipment.equip(&"equipped_rifle", &"hand"))
	# Both rifles are owned. Prefer the equipped one over the first inventory
	# match; removing ownership must now also remove equipment.

	wc.load_data({"equipped_id": "rifle", "magazine_ammo": 1, "chambered": true, "condition": 90.0})
	assert_true(wc.try_restore_equipped())
	assert_eq(wc.equipped.id, &"rifle")
	assert_eq(wc.magazine_ammo, 1)
	assert_eq(wc.equipped_item_ref, &"equipped_rifle")


func test_restore_weapon_without_matching_item_fails() -> void:
	var parts := _make_armed_actor("no_weapon_restorer")
	var wc: WeaponComponent = parts[2]
	wc.load_data({"equipped_id": "pistol", "magazine_ammo": 3, "chambered": true})
	assert_false(wc.try_restore_equipped())
	assert_null(wc.equipped)
	assert_eq(wc.get_pending_weapon_id(), &"pistol")


# ── Puppet bridge ────────────────────────────────────────────────────────


func _make_bridge(wc: WeaponComponent) -> Array:
	var ctrl := _make_controller(wc)
	var muzzle := Node3D.new()
	add_child_autofree(muzzle)
	muzzle.position = Vector3(1, 2, 3)
	var body := CharacterBody3D.new()
	add_child_autofree(body)
	body.position = Vector3(5, 0, 5)
	var bridge := WeaponPuppetBridge.new()
	add_child_autofree(bridge)
	bridge.setup(ctrl, muzzle, body)
	return [bridge, ctrl, wc, muzzle, body]


func test_bridge_muzzle_transform_and_exclusions() -> void:
	var wc := _make_weapon("bridge_transform")
	wc.equip_weapon(_def())
	var s := _make_bridge(wc)
	var bridge: WeaponPuppetBridge = s[0]
	var body: CharacterBody3D = s[4]
	assert_eq(bridge.get_muzzle_position(), Vector3(1, 2, 3))
	assert_almost_eq(bridge.get_muzzle_direction().length(), 1.0, 0.001)
	assert_true(bridge.get_exclusions().has(body.get_rid()), "The shooter body is excluded.")


func test_bridge_presentation_hooks() -> void:
	var wc := _make_weapon("bridge_hooks")
	var def := _def()
	def.fire_animation = &"rifle_fire"
	def.fire_sound = &"rifle_shot"
	def.reload_animation = &"rifle_reload"
	def.reload_sound = &"rifle_reload_sound"
	wc.equip_weapon(def)
	var s := _make_bridge(wc)
	var bridge: WeaponPuppetBridge = s[0]
	var ctrl: WeaponController = s[1]
	watch_signals(bridge)
	ctrl.pull_trigger()
	assert_signal_emitted_with_parameters(bridge, "animation_requested", [&"rifle_fire"])
	assert_signal_emitted_with_parameters(bridge, "sound_requested", [&"rifle_shot"])

	ctrl.release_trigger()
	wc.add_ammo(5)
	assert_true(wc.start_reload())
	assert_signal_emitted_with_parameters(bridge, "animation_requested", [&"rifle_reload"])
	assert_signal_emitted_with_parameters(bridge, "sound_requested", [&"rifle_reload_sound"])


func test_bridge_dry_fire_hook() -> void:
	var wc := _make_weapon("bridge_dry")
	var def := _def()
	def.empty_animation = &"rifle_empty"
	def.empty_sound = &"rifle_click"
	wc.equip_weapon(def)
	var s := _make_bridge(wc)
	var bridge: WeaponPuppetBridge = s[0]
	var ctrl: WeaponController = s[1]
	ctrl.auto_reload = false
	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	watch_signals(bridge)
	ctrl.pull_trigger()
	assert_signal_emitted_with_parameters(bridge, "animation_requested", [&"rifle_empty"])
	assert_signal_emitted_with_parameters(bridge, "sound_requested", [&"rifle_click"])


func test_bridge_resolves_hitscan_from_muzzle() -> void:
	var wc := _make_weapon("bridge_hit")
	var def := _def()
	def.spread = 0.0
	def.ads_spread = 0.0
	wc.equip_weapon(def)
	var ctrl := _make_controller(wc)
	var muzzle := Node3D.new()
	add_child_autofree(muzzle)
	var bridge := WeaponPuppetBridge.new()
	add_child_autofree(bridge)
	bridge.setup(ctrl, muzzle, null)

	var target := _make_entity("bridge_target")
	var damageable := DamageableComponent.new()
	target.add_child(damageable)
	var captured: Array = []
	damageable.damaged.connect(func(info): captured.append(info))
	var hurtbox := SKHurtbox.new()
	hurtbox.owner_entity_ref = &"bridge_target"
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2, 2)
	shape.shape = box
	hurtbox.add_child(shape)
	add_child_autofree(hurtbox)
	hurtbox.position = Vector3(0, 0, -10)

	await get_tree().physics_frame
	watch_signals(bridge)
	var result := bridge.resolve_shot(get_viewport().world_3d.direct_space_state)
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_signal_emitted(bridge, "shot_resolved")
	assert_eq(captured.size(), 1)


func test_bridge_resolves_all_projectiles_from_released_shot() -> void:
	var wc := _make_weapon("scatter_weapon")
	var definition := _def()
	definition.spread = 0.0
	definition.ads_spread = 0.0
	definition.recoil = 0.0
	definition.condition_min_damage_multiplier = 0.0
	definition.condition_wear_per_shot = 20.0
	definition.projectile_offsets = PackedVector2Array([Vector2.ZERO, Vector2(-0.1, 0), Vector2(0.1, 0)])
	assert_true(wc.equip_weapon(definition))
	var controller := _make_controller(wc)
	var muzzle := Node3D.new()
	add_child_autofree(muzzle)
	muzzle.rotation.z = PI * 0.5
	var bridge := WeaponPuppetBridge.new()
	add_child_autofree(bridge)
	bridge.setup(controller, muzzle)

	var damage:Array[float] = []
	for side in [-1, 1]:
		var target := _make_entity("scatter_target_%d" % side)
		var damageable := DamageableComponent.new()
		target.add_child(damageable)
		damageable.damaged.connect(func(packet:DamageInfo): damage.append(packet.damage_effects[&"ballistic"]))
		var hurtbox := SKHurtbox.new()
		hurtbox.owner_entity_ref = target.name
		hurtbox.position = Vector3(0, side, -10)
		var shape := CollisionShape3D.new()
		var bounds := BoxShape3D.new()
		bounds.size = Vector3(0.45, 0.45, 0.45)
		shape.shape = bounds
		hurtbox.add_child(shape)
		add_child_autofree(hurtbox)

	await get_tree().physics_frame
	watch_signals(controller)
	wc.fired.connect(func(_action): definition.projectile_offsets = PackedVector2Array())
	controller.pull_trigger()
	assert_eq(wc.get_ready_ammo(), 3)
	assert_eq(wc.condition, 80.0)
	assert_signal_emit_count(controller, "shot_fired", 1)
	assert_eq(bridge.resolve_shot(get_viewport().world_3d.direct_space_state), HitPipeline.HitResult.LANDED)
	assert_eq(damage.size(), 2, "Both off-center targets take damage despite the center ray missing.")
	for amount in damage:
		assert_almost_eq(amount, 8.0, 0.0001, "Every ray receives condition-scaled damage.")


func test_definition_rejects_invalid_projectile_offsets() -> void:
	var definition := _def()
	definition.projectile_offsets = PackedVector2Array([Vector2(0, INF)])
	assert_has(definition.validate(), "invalid_projectile_offsets")
	var offsets := PackedVector2Array()
	offsets.resize(HitPipeline.MAX_HITSCAN_PROJECTILES + 1)
	definition.projectile_offsets = offsets
	assert_has(definition.validate(), "invalid_projectile_offsets")


# ── NPC line of sight / cover / suppression ──────────────────────────────


func test_npc_line_of_sight_wall_blocks_shot() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	var wall := StaticBody3D.new()
	add_child_autofree(wall)
	wall.position = Vector3(0, 1.5, 5)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 2)
	shape.shape = box
	wall.add_child(shape)
	await get_tree().physics_frame

	watch_signals(module)
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_signal_emitted(module, "line_of_sight_blocked")
	assert_signal_not_emitted(module, "request_shot")
	assert_eq(wc.get_ready_ammo(), before, "A wall is cover: no ammo is spent.")


func test_npc_suppression_holds_fire_then_decays() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	module.add_suppression(2.0)
	assert_false(is_zero_approx(module.suppression))
	watch_signals(module)
	var before := wc.get_ready_ammo()
	module._process(module.decision_interval + 0.01)
	assert_signal_not_emitted(module, "request_shot")
	assert_eq(wc.get_ready_ammo(), before)
	module._process(1.0)
	assert_signal_emitted(module, "request_shot")


func test_npc_suppression_decays_out_of_combat() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var npc: NPCComponent = s[2]
	npc.in_combat = false
	module.add_suppression(1.0)
	module._process(0.25)
	assert_almost_eq(module.suppression, 0.75, 0.001, "Suppression recovers outside combat.")


# ── Loot drop on death ───────────────────────────────────────────────────


func _make_item_scene(id: String) -> PackedScene:
	var root := SKEntity.new()
	root.name = id
	root.form_id = StringName(id)
	var ic := ItemComponent.new()
	root.add_child(ic)
	ic.owner = root
	var packed := PackedScene.new()
	assert_eq(packed.pack(root), OK)
	root.free()
	return packed


func _make_loot_entity(id: String, loot_scene: PackedScene) -> Array:
	var corpse := _make_entity(id)
	var vitals := VitalsComponent.new()
	corpse.add_child(vitals)
	var inv := InventoryComponent.new()
	corpse.add_child(inv)
	var loot := LootDropComponent.new()
	corpse.add_child(loot)
	var table := SKLootTable.new()
	var entry := SKLTItem.new()
	entry.data = loot_scene
	table.add_child(entry)
	loot.add_child(table)
	return [corpse, vitals, inv, loot, table]


func test_loot_drop_spawns_table_and_inventory_items() -> void:
	var loot_scene := _make_item_scene("loot_rifle")
	var parts := _make_loot_entity("corpse", loot_scene)
	var inv: InventoryComponent = parts[2]
	var loot: LootDropComponent = parts[3]

	var carried := _make_entity("carried_gear")
	var carried_ic := ItemComponent.new()
	carried.add_child(carried_ic)
	assert_true(inv.add_to_inventory("carried_gear"))

	var captured: Array = []
	loot.loot_dropped.connect(func(items: Array[SKEntity], _currencies: Dictionary): captured.append(items))
	assert_true(loot.drop_loot())
	assert_true(loot.was_dropped())
	assert_eq(captured.size(), 1, "Loot is reported exactly once.")
	assert_eq((captured[0] as Array).size(), 2, "Table item + carried inventory item.")
	assert_true(_manager.entities.has("loot_rifle"))
	assert_false(inv.has_item("carried_gear"), "Carried items leave the inventory.")
	assert_eq(carried_ic.contained_inventory, ItemComponent.NONE)


func test_loot_drops_automatically_on_death_once() -> void:
	var loot_scene := _make_item_scene("death_loot")
	var parts := _make_loot_entity("dead_actor", loot_scene)
	var vitals: VitalsComponent = parts[1]
	var loot: LootDropComponent = parts[3]
	vitals.set_health(0.0)
	assert_true(loot.was_dropped(), "Death triggers the drop.")
	assert_false(loot.drop_loot(), "A second death/drop does nothing.")
	vitals.set_health(0.0)
	assert_false(loot.drop_loot())


func test_loot_drop_persists_dropped_flag() -> void:
	var loot_scene := _make_item_scene("saved_loot")
	var parts := _make_loot_entity("saved_corpse", loot_scene)
	var loot: LootDropComponent = parts[3]
	assert_false(loot.was_dropped())
	var before := loot.save()
	assert_false(before["dropped"])

	assert_true(loot.drop_loot())
	var after := loot.save()
	assert_true(after["dropped"])
	var fresh := LootDropComponent.new()
	_manual_free.append(fresh)
	fresh.load_data(after)
	assert_true(fresh.was_dropped(), "A restored corpse does not re-roll loot.")


# ── Full combat loop save/restore ────────────────────────────────────────


func test_combat_loop_save_restore() -> void:
	var def := _def()
	var parts := _make_armed_actor("loop_actor")
	var entity: SKEntity = parts[0]
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	var vitals := VitalsComponent.new()
	entity.add_child(vitals)

	var loop_item := _make_weapon_item("loop_rifle", def)
	var equippable := EquippableDataComponent.new()
	equippable.valid_slots = [&"hand"]
	(loop_item.get_component("ItemComponent") as ItemComponent).add_child(equippable)
	assert_true(inv.add_to_inventory("loop_rifle"))
	var equipment := EquipmentComponent.new()
	entity.add_child(equipment)
	assert_true(equipment.equip(&"loop_rifle", &"hand"))

	wc.equip_weapon(def)
	wc.add_ammo(9)
	wc.try_fire()
	_clear_cooldown(wc)
	wc.condition = 42.0
	vitals.set_health(25.0)
	var saved_weapon := wc.save()
	var saved_inventory := inv.save()
	var saved_vitals := vitals.save()

	var fresh := _make_armed_actor("loop_actor_restored")
	var fresh_entity: SKEntity = fresh[0]
	var fresh_inv: InventoryComponent = fresh[1]
	var fresh_wc: WeaponComponent = fresh[2]
	var fresh_vitals := VitalsComponent.new()
	fresh_entity.add_child(fresh_vitals)
	fresh_inv.load_data(saved_inventory)
	fresh_vitals.load_data(saved_vitals)
	fresh_wc.load_data(saved_weapon)
	assert_true(fresh_wc.try_restore_equipped())

	assert_eq(fresh_vitals.vitals["health"], 25.0)
	assert_eq(fresh_wc.equipped.id, &"rifle")
	assert_eq(fresh_wc.magazine_ammo, saved_weapon["magazine_ammo"])
	assert_eq(fresh_wc.get_reserve_ammo(), 9)
	assert_eq(fresh_wc.condition, 42.0)


# ── Gun combat polish: rate of fire, recoil, trigger feel ────────────────


func _auto_def(interval: float, mag: int) -> WeaponDefinition:
	var d := _def()
	d.fire_mode = WeaponDefinition.FireMode.FULL_AUTO
	d.shot_interval = interval
	d.magazine_size = mag
	d.condition_wear_per_shot = 0.0
	return d


func test_full_auto_rate_of_fire_is_not_frame_quantized() -> void:
	# 0.1 s interval at 60 fps used to round up to 7 frames (0.1167 s).
	var wc := _make_weapon("w_rof")
	wc.equip_weapon(_auto_def(0.1, 200))
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 120:
		_tick(wc, ctrl, 1.0 / 60.0)
	var shots: int = get_signal_emit_count(ctrl, "shot_fired")
	assert_between(shots, 20, 21, "2 s of fire at 10 rounds/s plus the opening shot.")


func test_full_auto_catches_up_when_faster_than_frame_rate() -> void:
	var wc := _make_weapon("w_rof_fast")
	wc.equip_weapon(_auto_def(0.01, 200))
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 10:
		_tick(wc, ctrl, 0.03)
	var shots: int = get_signal_emit_count(ctrl, "shot_fired")
	assert_gt(shots, 20, "Several shots release per frame at 6000 rpm / 33 fps.")
	assert_lt(shots, 40)


func test_cooldown_carry_never_banks_more_than_one_shot() -> void:
	var wc := _make_weapon("w_carry")
	wc.equip_weapon(_auto_def(0.1, 50))
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)
	wc._process(5.0) # Long hitch.
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED, "One owed shot after a hitch.")
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.COOLDOWN, "Never a stream.")
	wc._process(0.0)
	assert_eq(wc.get_shot_cooldown(), 0.1)


func test_first_shot_spread_excludes_its_own_recoil() -> void:
	var wc := _make_weapon("w_first_shot")
	var d := _def()
	d.recoil = 3.0
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	ctrl.pull_trigger()
	assert_almost_eq(float(ctrl._shot_context.spread_degrees), 2.0, 0.001, "First shot uses hip spread only.")
	assert_almost_eq(ctrl.compute_spread(), 5.0, 0.001, "Its kick affects the next shot.")


func test_recoil_is_capped() -> void:
	var d := _auto_def(0.01, 200)
	d.recoil = 2.0
	var wc := _make_weapon("w_recoil_cap")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	ctrl.max_recoil = 6.0
	ctrl.recoil_recovery_rate = 0.0
	ctrl.pull_trigger()
	for i in 20:
		_tick(wc, ctrl, 0.02)
	assert_eq(ctrl.recoil_accumulated, 6.0)


func test_full_auto_pull_on_empty_clicks_and_reloads() -> void:
	var wc := _make_weapon("w_auto_empty")
	wc.equip_weapon(_auto_def(0.1, 3), false)
	wc.add_ammo(10)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	assert_signal_emit_count(ctrl, "dry_fire", 1)
	assert_true(wc.is_reloading(), "Auto reload starts from the dry pull.")
	assert_false(ctrl.trigger_held)


func test_full_auto_running_dry_ends_the_hold() -> void:
	var wc := _make_weapon("w_auto_dry")
	wc.equip_weapon(_auto_def(0.1, 1))
	wc.add_ammo(10)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 40:
		_tick(wc, ctrl, 0.1)
	assert_signal_emit_count(ctrl, "shot_fired", 2, "Mag 1 + chamber; no fire resumes after the reload.")
	assert_signal_emit_count(ctrl, "dry_fire", 1, "One click, not one per frame.")
	assert_eq(wc.get_ready_ammo(), 1, "Auto reload completed (empty reload: mag fills, one is chambered from it).")
	ctrl.release_trigger()
	ctrl.pull_trigger()
	assert_signal_emit_count(ctrl, "shot_fired", 3, "A fresh pull fires again.")


func test_burst_interrupted_by_empty_does_not_resume_after_reload() -> void:
	var d := _def()
	d.fire_mode = WeaponDefinition.FireMode.BURST
	d.burst_count = 3
	d.magazine_size = 1
	var wc := _make_weapon("w_burst_dry")
	wc.equip_weapon(d)
	wc.add_ammo(10)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	for i in 30:
		_tick(wc, ctrl, 0.15)
	assert_signal_emit_count(ctrl, "shot_fired", 2)
	assert_false(ctrl.trigger_held)


func test_semi_auto_early_click_is_buffered() -> void:
	var wc := _make_weapon("w_buffer")
	wc.equip_weapon(_def())
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	ctrl.release_trigger()
	_tick(wc, ctrl, 0.05)
	ctrl.pull_trigger() # 0.05 s early: buffered, not swallowed.
	ctrl.release_trigger()
	assert_signal_emit_count(ctrl, "shot_fired", 1)
	_tick(wc, ctrl, 0.06)
	assert_signal_emit_count(ctrl, "shot_fired", 2)
	for i in 5:
		_tick(wc, ctrl, 0.1)
	assert_signal_emit_count(ctrl, "shot_fired", 2, "A buffered pull fires once.")


func test_semi_auto_very_early_click_is_not_buffered() -> void:
	var d := _def()
	d.shot_interval = 1.0
	var wc := _make_weapon("w_no_buffer")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	ctrl.release_trigger()
	ctrl.pull_trigger()
	ctrl.release_trigger()
	for i in 12:
		_tick(wc, ctrl, 0.1)
	assert_signal_emit_count(ctrl, "shot_fired", 1)


func test_interrupt_reload_to_fire() -> void:
	var wc := _make_weapon("w_interrupt")
	wc.equip_weapon(_def())
	wc.try_fire()
	_clear_cooldown(wc)
	wc.add_ammo(5)
	assert_true(wc.start_reload())
	var ctrl := _make_controller(wc)
	watch_signals(ctrl)
	ctrl.pull_trigger()
	assert_signal_not_emitted(ctrl, "shot_fired", "Off by default.")
	ctrl.release_trigger()
	ctrl.interrupt_reload_to_fire = true
	ctrl.pull_trigger()
	assert_signal_emitted(ctrl, "shot_fired")
	assert_false(wc.is_reloading())


# ── Gun combat polish: pellets and hitscan pass-through ──────────────────


func _hurtbox_target(id: String, pos: Vector3) -> Array:
	var target := _make_entity(id)
	var damageable := DamageableComponent.new()
	target.add_child(damageable)
	var captured: Array = []
	damageable.damaged.connect(func(info): captured.append(info))
	var hurtbox := SKHurtbox.new()
	hurtbox.owner_entity_ref = StringName(id)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2, 2)
	shape.shape = box
	hurtbox.add_child(shape)
	hurtbox.position = pos
	return [hurtbox, captured]


func test_pellets_validate() -> void:
	var d := _def()
	d.pellets_per_shot = 0
	assert_has(d.validate(), "nonpositive_pellets_per_shot")


func test_shotgun_resolves_one_ray_per_pellet() -> void:
	var d := _def()
	d.pellets_per_shot = 6
	d.spread = 1.0
	var wc := _make_weapon("w_shotgun")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	var t := _hurtbox_target("pellet_target", Vector3(0, 0, -5))
	add_child_autofree(t[0])
	await get_tree().physics_frame
	ctrl.pull_trigger()
	assert_eq(wc.get_ready_ammo(), 3, "One shell per shot, not per pellet.")
	var result := ctrl.resolve_shot(get_viewport().world_3d.direct_space_state, Vector3.ZERO, Vector3.FORWARD)
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(t[1].size(), 6)


func test_hitscan_passes_through_trigger_volumes() -> void:
	var t := _hurtbox_target("behind_trigger", Vector3(0, 0, -10))
	add_child_autofree(t[0])
	var trigger := Area3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 4)
	shape.shape = box
	trigger.add_child(shape)
	trigger.position = Vector3(0, 0, -4)
	add_child_autofree(trigger)
	await get_tree().physics_frame
	var result := HitPipeline.resolve_hitscan(get_viewport().world_3d.direct_space_state, Vector3.ZERO,
		Vector3.FORWARD, _action(), "shooter", &"rifle")
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(t[1].size(), 1)


func test_hitscan_reaches_hurtbox_inside_movement_capsule() -> void:
	var t := _hurtbox_target("capsule_target", Vector3.ZERO)
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 3, 3)
	shape.shape = box
	body.add_child(shape)
	body.add_child(t[0])
	body.position = Vector3(0, 0, -10)
	add_child_autofree(body)
	await get_tree().physics_frame
	var result := HitPipeline.resolve_hitscan(get_viewport().world_3d.direct_space_state, Vector3.ZERO,
		Vector3.FORWARD, _action(), "shooter", &"rifle")
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(t[1].size(), 1)


func test_hitscan_still_stops_at_walls() -> void:
	var t := _hurtbox_target("behind_wall", Vector3(0, 0, -10))
	add_child_autofree(t[0])
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -4)
	add_child_autofree(wall)
	await get_tree().physics_frame
	var result := HitPipeline.resolve_hitscan(get_viewport().world_3d.direct_space_state, Vector3.ZERO,
		Vector3.FORWARD, _action(), "shooter", &"rifle")
	assert_eq(result, HitPipeline.HitResult.MISSED)
	assert_eq(t[1].size(), 0)


func test_hitscan_passes_through_shooters_own_hurtbox() -> void:
	var own := _hurtbox_target("self_shooter", Vector3(0, 0, -1))
	add_child_autofree(own[0])
	var t := _hurtbox_target("self_target", Vector3(0, 0, -10))
	add_child_autofree(t[0])
	await get_tree().physics_frame
	var result := HitPipeline.resolve_hitscan(get_viewport().world_3d.direct_space_state, Vector3(0, 0, 2),
		Vector3.FORWARD, _action(), "self_shooter", &"rifle")
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(own[1].size(), 0)
	assert_eq(t[1].size(), 1)


func test_npc_reloads_while_suppressed() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	for i in 4:
		wc.try_fire()
		_clear_cooldown(wc)
	wc.add_ammo(5)
	module.add_suppression(5.0)
	module._process(module.decision_interval + 0.01)
	assert_true(wc.is_reloading(), "Pinned down is when you reload.")


# ── Gun combat polish: falloff, impacts, NPC bursts and resolution ───────


func test_falloff_multiplier_curve() -> void:
	var d := _def()
	assert_eq(d.falloff_scale(500.0), 1.0, "Disabled by default.")
	d.falloff_start = 10.0
	d.falloff_end = 30.0
	d.falloff_min_multiplier = 0.4
	assert_eq(d.falloff_scale(5.0), 1.0)
	assert_almost_eq(d.falloff_scale(20.0), 0.7, 0.0001)
	assert_almost_eq(d.falloff_scale(80.0), 0.4, 0.0001)
	assert_true(d.validate().is_empty())
	d.falloff_end = 5.0
	assert_has(d.validate(), "falloff_end_before_start")
	d.falloff_end = 30.0
	d.falloff_min_multiplier = 1.5
	assert_has(d.validate(), "invalid_falloff_multiplier")


func test_resolve_shot_applies_falloff_and_reports_impacts() -> void:
	var d := _def()
	d.spread = 0.0
	d.falloff_start = 2.0
	d.falloff_end = 6.0
	d.falloff_min_multiplier = 0.5
	d.condition_wear_per_shot = 0.0
	var wc := _make_weapon("w_falloff")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	var t := _hurtbox_target("falloff_target", Vector3(0, 0, -11)) # Front face at 10 m.
	add_child_autofree(t[0])
	await get_tree().physics_frame
	watch_signals(ctrl)
	ctrl.pull_trigger()
	var result := ctrl.resolve_shot(get_viewport().world_3d.direct_space_state, Vector3.ZERO, Vector3.FORWARD)
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(t[1].size(), 1)
	if not t[1].is_empty(): assert_almost_eq(t[1][0].damage_effects[&"ballistic"], 5.0, 0.001, "Half damage past falloff_end.")
	assert_eq(ctrl.last_impacts.size(), 1)
	assert_signal_emit_count(ctrl, "shot_impacted", 1)
	var impact: Dictionary = ctrl.last_impacts[0]
	assert_true(impact.hit)
	assert_almost_eq(impact.distance, 10.0, 0.01)
	assert_almost_eq(impact.position.z, -10.0, 0.01)
	assert_almost_eq(impact.normal.z, 1.0, 0.01)


func test_resolve_shot_reports_wall_impacts_and_clean_misses() -> void:
	var d := _def()
	d.spread = 0.0
	var wc := _make_weapon("w_wall_impact")
	wc.equip_weapon(d)
	var ctrl := _make_controller(wc)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	wall.add_child(shape)
	wall.position = Vector3(0, 0, -5)
	add_child_autofree(wall)
	await get_tree().physics_frame
	watch_signals(ctrl)
	ctrl.pull_trigger()
	var space := get_viewport().world_3d.direct_space_state
	assert_eq(ctrl.resolve_shot(space, Vector3.ZERO, Vector3.FORWARD), HitPipeline.HitResult.MISSED)
	assert_signal_emit_count(ctrl, "shot_impacted", 1, "A wall hit still yields a decal impact.")
	assert_eq(ctrl.last_impacts[0].collider, wall)
	assert_eq(ctrl.resolve_shot(space, Vector3.ZERO, Vector3.BACK), HitPipeline.HitResult.MISSED)
	assert_signal_emit_count(ctrl, "shot_impacted", 1, "Hitting nothing emits no impact.")
	assert_false(ctrl.last_impacts[0].hit)


func test_spread_is_deterministic_with_seeded_rng() -> void:
	var a := RandomNumberGenerator.new()
	a.seed = 42
	var b := RandomNumberGenerator.new()
	b.seed = 42
	var first := WeaponController.spread_direction(Vector3.FORWARD, 5.0, a)
	var second := WeaponController.spread_direction(Vector3.FORWARD, 5.0, b)
	assert_eq(first, second)
	assert_lt(rad_to_deg(first.angle_to(Vector3.FORWARD)), 5.001)


func _npc_auto_scenario(mode: WeaponDefinition.FireMode) -> Array:
	var s := _npc_weapon_scenario(10.0)
	var wc: WeaponComponent = s[1]
	var d := _def()
	d.fire_mode = mode
	d.burst_count = 4
	d.magazine_size = 20
	d.shot_interval = 0.1
	wc.equip_weapon(d)
	return s


func test_npc_full_auto_fires_bursts_at_weapon_rate() -> void:
	var s := _npc_auto_scenario(WeaponDefinition.FireMode.FULL_AUTO)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	module.auto_burst_shots = 3
	watch_signals(module)
	module._process(module.decision_interval + 0.01)
	assert_signal_emit_count(module, "request_shot", 1)
	for i in 4:
		wc._process(0.1)
		module._process(0.1)
	assert_signal_emit_count(module, "request_shot", 3, "Burst of three at the 0.1 s shot interval.")
	assert_eq(module._burst_left, 0)


func test_npc_burst_weapon_uses_burst_count() -> void:
	var s := _npc_auto_scenario(WeaponDefinition.FireMode.BURST)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	watch_signals(module)
	module._process(module.decision_interval + 0.01)
	for i in 4:
		wc._process(0.1)
		module._process(0.1)
	assert_signal_emit_count(module, "request_shot", 4, "The burst completes before the next decision.")


func test_npc_burst_stops_when_combat_ends() -> void:
	var s := _npc_auto_scenario(WeaponDefinition.FireMode.FULL_AUTO)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	var npc: NPCComponent = s[2]
	module.auto_burst_shots = 10
	watch_signals(module)
	module._process(module.decision_interval + 0.01)
	npc.in_combat = false
	for i in 5:
		wc._process(0.1)
		module._process(0.1)
	assert_signal_emit_count(module, "request_shot", 1)


func test_npc_resolve_shot_uses_weapon_context() -> void:
	var s := _npc_weapon_scenario(10.0)
	var module: WeaponCombatModule = s[0]
	var wc: WeaponComponent = s[1]
	var d := _def()
	d.pellets_per_shot = 3
	wc.equip_weapon(d)
	module.accuracy_spread_multiplier = 0.0
	module.suppression_spread = 0.0
	var t := _hurtbox_target("npc_resolve_target", Vector3(0, 0, -6))
	add_child_autofree(t[0])
	await get_tree().physics_frame
	var space := get_viewport().world_3d.direct_space_state
	assert_eq(module.resolve_shot(space, Vector3.ZERO, Vector3.FORWARD), HitPipeline.HitResult.MISSED, "Nothing fired yet.")
	module._process(module.decision_interval + 0.01)
	assert_eq(module.resolve_shot(space, Vector3.ZERO, Vector3.FORWARD), HitPipeline.HitResult.LANDED)
	assert_eq(t[1].size(), 3, "One hit per pellet.")
	assert_eq(module.last_impacts.size(), 3)
	if not t[1].is_empty(): assert_lt(t[1][0].damage_effects[&"ballistic"], 10.0, "Condition wear scales NPC damage too.")


func test_volley_traces_contacts_before_damage_changes_collision() -> void:
	var front := _make_entity("volley_front")
	var rear := _make_entity("volley_rear")
	var received:Array[StringName] = []
	for target in [front, rear]:
		var hurtbox := SKHurtbox.new()
		hurtbox.owner_entity_ref = target.name
		hurtbox.position.z = -4.0 if target == front else -8.0
		hurtbox.collision_layer = 4
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		hurtbox.add_child(shape)
		add_child_autofree(hurtbox)
		var damage := DamageableComponent.new()
		target.add_child(damage)
		damage.damaged.connect(func(_packet:DamageInfo):
			received.append(hurtbox.owner_entity_ref)
			hurtbox.collision_layer = 0
		)

	await get_tree().physics_frame
	var pattern := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
	var result := HitPipeline.resolve_hitscan_pattern(get_viewport().world_3d.direct_space_state,
		Vector3.ZERO, Vector3.FORWARD, _action(), "test_shooter", &"", [], 1.0, pattern)
	assert_eq(result, HitPipeline.HitResult.LANDED)
	assert_eq(received, [&"volley_front", &"volley_front"], "The volley cannot pass through a collider cleared by its first hit.")
