## Stamina regeneration/exhaustion, ammunition (capacity, per-shot cost,
## per-round reloads, unload) and first-person camera feel.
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


var _manager: SKEntityManager
var _owned_perks: Array[StringName] = []


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)


func after_each() -> void:
	for pid in _owned_perks:
		PerkSystem.unregister_perk(pid)
	_owned_perks.clear()


func _entity(id: String) -> _EntityFixture:
	var e := _EntityFixture.new()
	e.name = id
	_manager._add_entity_raw(e)
	return e


func _vitals(id: String) -> VitalsComponent:
	var e := _entity(id)
	var v := VitalsComponent.new()
	e.add_child(v)
	v.set_physics_process(false)
	return v


func _action() -> CombatAction:
	var a := CombatAction.new()
	a.id = &"shoot"
	a.action_type = CombatAction.ActionType.RANGED
	a.base_damage = {&"ballistic": 10.0}
	a.crit_chance = 0.0
	a.hitscan_range = 100.0
	return a


func _def() -> WeaponDefinition:
	var d := WeaponDefinition.new()
	d.id = &"shotgun"
	d.attack_action = _action()
	d.ammo_type = &"shells"
	d.magazine_size = 3
	d.reload_time = 1.0
	d.shot_interval = 0.1
	d.equip_time = 0.0
	d.max_condition = 0.0
	d.recoil = 1.0
	return d


func _armed(id: String) -> Array:
	var e := _entity(id)
	var inv := InventoryComponent.new()
	e.add_child(inv)
	var wc := WeaponComponent.new()
	e.add_child(wc)
	wc.process_mode = Node.PROCESS_MODE_DISABLED
	wc.link_inventory(inv)
	return [e, inv, wc]


# ── Stamina ──────────────────────────────────────────────────────────────


func test_regen_waits_after_spending() -> void:
	var v := _vitals("regen")
	v.moxie_recharge_rate = 10.0
	v.moxie_regen_delay = 1.0
	v.change_moxie(-50.0)
	v.tick_regen(0.5)
	assert_eq(v.vitals["moxie"], 50.0, "No regen inside the delay.")
	v.tick_regen(0.6)
	v.tick_regen(1.0)
	assert_almost_eq(v.vitals["moxie"], 61.0, 0.01, "Regen resumes for the time after the delay.")
	v.change_moxie(-1.0)
	v.tick_regen(0.5)
	assert_almost_eq(v.vitals["moxie"], 60.0, 0.01, "Each spend restarts the delay.")


func test_exhaustion_emits_once_and_winds_until_recovery() -> void:
	var v := _vitals("winded")
	v.moxie_recharge_rate = 10.0
	v.moxie_regen_delay = 0.0
	v.exhaustion_recovery = 0.25
	watch_signals(v)
	v.change_moxie(-100.0)
	for i in 10:
		v.tick_regen(0.05)
	assert_signal_emit_count(v, "exhausted", 1, "Regenerating out of zero must not re-emit.")
	assert_true(v.is_winded, "Still winded below the recovery threshold.")
	assert_false(v.spend_moxie(1.0), "Winded actors cannot spend.")
	v.tick_regen(2.5)
	assert_false(v.is_winded, "Recovered at 25%.")
	assert_true(v.spend_moxie(10.0))
	assert_false(v.spend_moxie(500.0), "Short actors cannot spend.")
	assert_true(v.spend_moxie(0.0))


func test_dead_do_not_regenerate_and_bad_values_are_ignored() -> void:
	var v := _vitals("corpse")
	v.moxie_regen_delay = 0.0
	v.change_moxie(-40.0)
	v.set_health(0.0)
	v.tick_regen(5.0)
	assert_eq(v.vitals["moxie"], 60.0, "The dead do not recover.")
	v.set_moxie(NAN)
	v.change_health(INF)
	assert_eq(v.vitals["moxie"], 60.0)
	assert_eq(v.vitals["health"], 0.0)


func test_hurt_signal_and_load_clamps() -> void:
	var v := _vitals("loaded")
	watch_signals(v)
	v.change_health(-10.0)
	v.change_health(5.0)
	assert_signal_emit_count(v, "hurt", 1, "Only losses hurt.")
	v.load_data({"max_moxie": 50.0, "moxie": 80.0, "health": NAN, "will": -5.0})
	assert_eq(v.vitals["moxie"], 50.0, "Clamped to the loaded max.")
	assert_eq(v.vitals["health"], 95.0, "Non-finite entries are skipped.")
	assert_eq(v.vitals["will"], 0.0)
	assert_signal_emitted(v, "vitals_updated", "Loads refresh listeners.")


func test_regen_perk_multiplier() -> void:
	var v := _vitals("perky")
	v.add_sibling(PerkComponent.new())
	var p := Perk.new()
	p.id = &"second_wind"
	var fx := PerkEffect.new()
	fx.type = "stat_mult"
	fx.stat = &"moxie_regen"
	fx.multiplier = 2.0
	p.effects.append(fx)
	PerkSystem.register_perk(p)
	_owned_perks.append(p.id)
	PerkSystem.grant_free(v.parent_entity, &"second_wind")
	v.moxie_recharge_rate = 5.0
	v.moxie_regen_delay = 0.0
	v.change_moxie(-50.0)
	v.tick_regen(0.016)
	v.tick_regen(1.0)
	assert_almost_eq(v.vitals["moxie"], 60.0, 0.01, "Twice the rate.")


# ── Ammunition ───────────────────────────────────────────────────────────


func test_inventory_ammo_capacity() -> void:
	var inv := InventoryComponent.new()
	_entity("pack").add_child(inv)
	inv.ammo_capacity = {&"shells": 20} as Dictionary[StringName, int]
	assert_eq(inv.add_ammo(&"shells", 15), 15)
	assert_eq(inv.add_ammo(&"shells", 15), 5, "Only what fits.")
	assert_eq(inv.add_ammo(&"shells", 1), 0)
	assert_eq(inv.count_ammo(&"shells"), 20)
	assert_eq(inv.add_ammo(&"cells", 500), 500, "Unlisted types are unlimited.")
	var other := InventoryComponent.new()
	_entity("crate").add_child(other)
	other.add_ammo(&"shells", 10)
	assert_false(other.transfer_ammo_to(inv, &"shells", 10), "A full pack refuses the transfer.")
	assert_eq(other.count_ammo(&"shells"), 10, "Nothing is lost.")


func test_ammo_per_shot() -> void:
	var parts := _armed("double")
	var wc: WeaponComponent = parts[2]
	var d := _def()
	d.ammo_per_shot = 2
	assert_true(wc.equip_weapon(d))
	assert_eq(wc.get_ready_ammo(), 4)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)
	assert_eq(wc.get_ready_ammo(), 2)
	wc._process(0.5)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED)
	assert_eq(wc.get_ready_ammo(), 0)
	d = _def()
	d.id = &"odd"
	d.ammo_per_shot = 3
	d.magazine_size = 3
	assert_true(wc.equip_weapon(d))
	wc.try_fire()
	wc._process(0.5)
	assert_eq(wc.get_ready_ammo(), 1)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.EMPTY, "Too few rounds for a shot.")
	var bad := _def()
	bad.ammo_per_shot = 9
	assert_true(bad.validate().has("ammo_per_shot_exceeds_capacity"))


func test_per_round_reload_and_interrupt() -> void:
	var parts := _armed("tube")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	var d := _def()
	d.reload_per_round = true
	wc.equip_weapon(d, false)
	inv.add_ammo(&"shells", 10)
	watch_signals(wc)
	assert_true(wc.start_reload())
	wc._process(1.0)
	assert_true(wc.chambered, "The first round chambers.")
	assert_true(wc.is_reloading(), "Keeps loading.")
	wc._process(1.0)
	wc._process(1.0)
	assert_eq(wc.magazine_ammo, 2)
	assert_signal_emit_count(wc, "round_loaded", 3)
	assert_eq(wc.try_fire(), WeaponComponent.FireResult.FIRED, "A chambered tube fires mid-reload.")
	assert_false(wc.is_reloading(), "Firing ends the reload.")
	assert_eq(inv.count_ammo(&"shells"), 7)
	wc._process(0.5)
	assert_true(wc.start_reload())
	for i in 3:
		wc._process(1.0)
	assert_false(wc.is_reloading())
	assert_true(wc.is_ammo_full())
	assert_signal_emitted(wc, "reload_finished")


func test_unload_returns_rounds() -> void:
	var parts := _armed("unload")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	wc.equip_weapon(_def())
	assert_eq(wc.unload(), 4)
	assert_eq(wc.get_ready_ammo(), 0)
	assert_eq(inv.count_ammo(&"shells"), 4)
	wc.start_reload()
	wc._process(1.0)
	assert_eq(inv.count_ammo(&"shells"), 1)
	inv.ammo_capacity = {&"shells": 3} as Dictionary[StringName, int]
	assert_eq(wc.unload(), 2, "Only what the pack holds.")
	assert_eq(wc.get_ready_ammo(), 1, "The rest stays in the gun.")
	assert_true(wc.chambered)


func test_ammo_changed_signal() -> void:
	var parts := _armed("signals")
	var inv: InventoryComponent = parts[1]
	var wc: WeaponComponent = parts[2]
	wc.equip_weapon(_def())
	watch_signals(wc)
	wc.try_fire()
	assert_signal_emitted_with_parameters(wc, "ammo_changed", [3, 0])
	inv.add_ammo(&"shells", 6)
	assert_signal_emitted_with_parameters(wc, "ammo_changed", [3, 6])
	inv.add_ammo(&"bolts", 6)
	assert_signal_emit_count(wc, "ammo_changed", 2, "Other ammo types are ignored.")


# ── Camera ───────────────────────────────────────────────────────────────


func _puppet() -> FPSPlayerPuppet:
	var body := FPSPlayerPuppet.new()
	var cam := Camera3D.new()
	cam.name = "Camera3D"
	cam.position.y = 1.6
	cam.fov = 80.0
	body.add_child(cam)
	add_child_autofree(body)
	body.set_physics_process(false)
	return body


func test_camera_feel_kick_recovers_and_shake_decays() -> void:
	var feel := SKCameraFeel.new()
	feel.seed_rng(7)
	feel.kick(2.0)
	assert_almost_eq(feel.recoil_pitch, 2.4, 0.001)
	assert_true(absf(feel.recoil_yaw) <= 2.4 * feel.recoil_yaw_ratio)
	feel.kick(100.0)
	assert_eq(feel.recoil_pitch, feel.max_recoil_pitch, "Capped.")
	for i in 120:
		feel.step(1.0 / 60.0)
	assert_eq(feel.recoil_pitch, 0.0, "Settles back.")
	feel.add_trauma(0.5)
	feel.step(0.05)
	assert_true(feel.shake_offset.length() > 0.0)
	feel.step(1.0)
	assert_eq(feel.trauma, 0.0)
	assert_eq(feel.shake_offset, Vector2.ZERO)
	feel.kick(NAN)
	feel.add_trauma(INF)
	assert_eq(feel.recoil_pitch, 0.0)
	assert_eq(feel.trauma, 0.0)


func test_target_fov() -> void:
	assert_eq(SKCameraFeel.target_fov(80.0, 0.0, 0.5, 0.0), 80.0)
	assert_eq(SKCameraFeel.target_fov(80.0, 1.0, 0.5, 0.0), 40.0)
	assert_eq(SKCameraFeel.target_fov(80.0, 0.0, 0.5, 6.0), 86.0, "Sprint widens.")
	assert_eq(SKCameraFeel.target_fov(80.0, 1.0, 0.5, 6.0), 40.0, "But not while aimed.")


func test_look_direction_and_pitch_clamp() -> void:
	var body := _puppet()
	var cam := body.get_node("Camera3D") as Camera3D
	body.add_look(0.0, 10.0)
	assert_almost_eq(cam.rotation.x, deg_to_rad(10.0), 0.0001, "Positive pitch looks up.")
	body.add_look(0.0, 500.0)
	assert_almost_eq(rad_to_deg(cam.rotation.x), body.max_pitch_degrees, 0.001)
	body.add_look(30.0, 0.0)
	assert_almost_eq(body.rotation.y, deg_to_rad(30.0), 0.0001, "Yaw turns the body.")


func test_external_look_at_is_adopted() -> void:
	var body := _puppet()
	var cam := body.get_node("Camera3D") as Camera3D
	var target := Vector3(6, 0, -4)
	cam.look_at(target, Vector3.UP)
	var aim := -cam.global_basis.z
	body._update_camera(0.016)
	assert_almost_eq(cam.rotation.y, 0.0, 0.0001, "Yaw moves onto the body.")
	assert_true((-cam.global_basis.z).is_equal_approx(aim), "The view does not move.")
	assert_almost_eq(body.get_look_pitch(), cam.rotation.x, 0.0001)


func test_recoil_kick_is_deferred_then_settles() -> void:
	var body := _puppet()
	var cam := body.get_node("Camera3D") as Camera3D
	var parts := _armed("puppet_gun")
	var wc: WeaponComponent = parts[2]
	wc.equip_weapon(_def())
	var controller := WeaponController.new()
	add_child_autofree(controller)
	controller.set_process(false)
	controller.setup(wc)
	body.weapon_controller = controller
	controller.pull_trigger()
	assert_eq(cam.rotation.x, 0.0, "The shot leaves along the current aim.")
	body._update_camera(0.016)
	assert_true(cam.rotation.x > 0.0, "Then the view climbs.")
	assert_eq(body.get_look_pitch(), 0.0, "Recoil is not saved as look.")
	for i in 120:
		body._update_camera(1.0 / 60.0)
	assert_almost_eq(cam.rotation.x, 0.0, 0.0001, "And settles back.")
	body.weapon_controller = null
	assert_false(controller.shot_fired.is_connected(body._on_shot_fired))


func test_ads_zoom_and_damage_shake() -> void:
	var body := _puppet()
	var cam := body.get_node("Camera3D") as Camera3D
	var parts := _armed("ads_gun")
	var wc: WeaponComponent = parts[2]
	var d := _def()
	d.ads_fov_multiplier = 0.5
	wc.equip_weapon(d)
	var controller := WeaponController.new()
	add_child_autofree(controller)
	controller.set_process(false)
	controller.setup(wc)
	body.weapon_controller = controller
	controller.ads_progress = 1.0
	for i in 60:
		body._update_camera(1.0 / 60.0)
	assert_almost_eq(cam.fov, 40.0, 0.05, "Zoomed to half the base FOV.")
	assert_almost_eq(body.look_sensitivity_scale(), body.ads_sensitivity_multiplier, 0.0001)
	var v := _vitals("shaken")
	body._vitals = v
	body._update_camera(0.016)
	v.change_health(-50.0)
	var basis_before := cam.global_basis
	body._update_camera(0.016)
	assert_true(body.camera_feel.trauma > 0.0, "Damage shakes the view.")
	assert_true(Vector2(cam.h_offset, cam.v_offset).length() > 0.0)
	assert_true(cam.global_basis.is_equal_approx(basis_before), "Shake never turns the aim.")


func test_set_look_and_sprint_gate() -> void:
	var body := _puppet()
	body.camera_feel.kick(3.0)
	body.set_look(1.0, 0.25)
	assert_eq(body.camera_feel.recoil_pitch, 0.0, "Restores clear recoil.")
	assert_almost_eq(body.rotation.y, 1.0, 0.0001)
	assert_almost_eq(body.get_look_pitch(), 0.25, 0.0001)
	var v := _vitals("runner")
	body._vitals = v
	assert_true(body.can_sprint())
	v.change_moxie(-100.0)
	v.change_moxie(10.0)
	assert_false(body.can_sprint(), "Winded runners walk.")
	body.jump_moxie_cost = 5.0
	assert_false(body._can_pay_jump(), "Winded runners cannot jump.")
	v.change_moxie(50.0)
	assert_true(body._can_pay_jump())
	assert_almost_eq(v.vitals["moxie"], 55.0, 0.001, "The jump costs stamina.")
