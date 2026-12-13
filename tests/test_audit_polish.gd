## Framework-wide audit fixes: component lifecycle, status effect reapply,
## attributes persistence, companion recruit rules, crime bounties, haggling.
extends GutTest


class _ManagerFixture extends SKEntityManager:
	func _ready() -> void:
		pass


class _EntityFixture extends SKEntity:
	func _process(_delta: float) -> void:
		pass

	func get_component(type: String) -> SKEntityComponent:
		return get_node_or_null(type) as SKEntityComponent


class _Timed extends TimedStatusEffect:
	pass


class _Plain extends StatusEffect:
	var reapplies := 0
	func on_reapply(_target:StatusEffectHost) -> void: reapplies += 1


var _manager: SKEntityManager
var _registered: Array[StringName] = []
var _old_max_party: int


func before_each() -> void:
	_manager = _ManagerFixture.new()
	add_child_autofree(_manager)
	_old_max_party = CompanionSystem.max_party_size


func after_each() -> void:
	for id in _registered: SkeleRealmsGlobal.status_effects.erase(id)
	_registered.clear()
	CompanionSystem.max_party_size = _old_max_party


func _register(id: StringName, effect: StatusEffect) -> void:
	SkeleRealmsGlobal.status_effects[id] = effect
	_registered.append(id)


func _host() -> StatusEffectHost:
	var host := StatusEffectHost.new()
	add_child_autofree(host)
	host.set_process(false)
	return host


func _crime_master() -> Node:
	var cm = preload("res://scripts/crime/crime_master.gd").new()
	add_child_autofree(cm)
	cm.set_process(false)
	return cm


# ── Component lifecycle ──────────────────────────────────────────────────


func test_component_outside_entity_does_not_crash() -> void:
	var holder := Node.new()
	add_child_autofree(holder)
	var goap := GOAPComponent.new()
	goap.set_process(false)
	holder.add_child(goap)
	assert_null(goap.parent_entity, "A component outside an entity must have no parent entity.")


func test_goap_ready_connects_scene_signals() -> void:
	var e := _EntityFixture.new()
	e.name = &"g1"
	var goap := GOAPComponent.new()
	goap.set_process(false)
	e.add_child(goap)
	_manager._add_entity_raw(e)
	assert_true(e.left_scene.is_connected(goap._on_exit_scene.bind()) or e.left_scene.get_connections().size() > 0,
		"GOAPComponent must run the base component _ready.")


# ── Status effects ───────────────────────────────────────────────────────


func test_timed_effect_refreshes_on_reapply() -> void:
	var def := _Timed.new()
	def.duration = 10.0
	_register(&"t_refresh", def)
	var host := _host()
	assert_true(host.add_effect(&"t_refresh"))
	host._process(7.0)
	var eff := host.get_effect(&"t_refresh") as TimedStatusEffect
	assert_almost_eq(eff.remaining, 3.0, 0.001)
	watch_signals(host)
	assert_true(host.add_effect(&"t_refresh"), "Reapply keeps the effect active.")
	assert_almost_eq(eff.remaining, 10.0, 0.001, "Refresh resets to the full duration.")
	assert_signal_emitted(host, "effect_reapplied")
	assert_signal_not_emitted(host, "effect_added")


func test_timed_effect_extend_and_ignore_modes() -> void:
	var ext := _Timed.new()
	ext.duration = 10.0
	ext.reapply_mode = 2
	ext.max_duration = 25.0
	_register(&"t_extend", ext)
	var ign := _Timed.new()
	ign.duration = 10.0
	ign.reapply_mode = 0
	_register(&"t_ignore", ign)
	var host := _host()
	host.add_effect(&"t_extend")
	host.add_effect(&"t_extend")
	assert_almost_eq((host.get_effect(&"t_extend") as TimedStatusEffect).remaining, 20.0, 0.001)
	host.add_effect(&"t_extend")
	assert_almost_eq((host.get_effect(&"t_extend") as TimedStatusEffect).remaining, 25.0, 0.001, "Extend is capped.")
	host.add_effect(&"t_ignore")
	host._process(4.0)
	host.add_effect(&"t_ignore")
	assert_almost_eq((host.get_effect(&"t_ignore") as TimedStatusEffect).remaining, 6.0, 0.001, "Ignore mode keeps the timer.")


func test_plain_effect_reapply_hook_and_tag_helpers() -> void:
	var a := _Plain.new()
	a.tags = [&"poison"]
	_register(&"p_a", a)
	var b := _Plain.new()
	b.tags = [&"poison", &"magic"]
	_register(&"p_b", b)
	var c := _Plain.new()
	c.incompatible = [&"p_a"]
	_register(&"p_c", c)
	var host := _host()
	host.add_effect(&"p_a")
	host.add_effect(&"p_a")
	assert_eq((host.get_effect(&"p_a") as _Plain).reapplies, 1)
	assert_false(host.add_effect(&"p_c"), "Incompatible effects report failure.")
	host.add_effect(&"p_b")
	var ids := host.get_effects_with_tag(&"poison")
	assert_eq(ids.size(), 2)
	assert_true(ids.has(&"p_a") and ids.has(&"p_b"))
	watch_signals(host)
	assert_eq(host.remove_effects_with_tag(&"poison"), 2)
	assert_signal_emit_count(host, "effect_removed", 2)
	assert_false(host.has_effect_with_tag(&"magic"))
	host.add_effect(&"p_c")
	host.clear_effects()
	assert_true(host.effects.is_empty())


# ── Attributes ───────────────────────────────────────────────────────────


func test_attributes_save_is_a_copy_and_json_ints_survive() -> void:
	var attrs := AttributesComponent.new()
	add_child_autofree(attrs)
	attrs.attributes = {&"strength": 5, &"luck": 1.5}
	var snap := attrs.save()
	attrs.modify_attribute(&"strength", 2)
	assert_eq(int(snap[&"strength"]), 5, "Saved snapshots must not alias live data.")
	assert_eq(attrs.get_attribute(&"strength"), 7)
	assert_typeof(attrs.get_attribute(&"strength"), TYPE_INT)
	var loaded: Dictionary = JSON.parse_string(JSON.stringify(attrs.save()))
	var fresh := AttributesComponent.new()
	add_child_autofree(fresh)
	fresh.load_data(loaded)
	assert_typeof(fresh.get_attribute(&"strength"), TYPE_INT, "Whole JSON numbers reload as ints.")
	assert_eq(fresh.get_attribute(&"strength"), 7)
	assert_almost_eq(float(fresh.get_attribute(&"luck")), 1.5, 0.0001)
	assert_eq(fresh.get_attribute(&"missing", -1), -1)


# ── Companions ───────────────────────────────────────────────────────────


func _companion(ref: StringName, with_vitals := false) -> SKEntity:
	var e := _EntityFixture.new()
	e.name = ref
	e.form_id = &"npc"
	e.add_child(CompanionComponent.new())
	if with_vitals:
		e.add_child(VitalsComponent.new())
	for c in e.get_children():
		(c as Node).set_process(false)
	_manager._add_entity_raw(e)
	return e


func test_cannot_recruit_dead_or_fractured() -> void:
	CompanionSystem.max_party_size = 5
	var dead := _companion(&"ac_dead", true)
	(dead.get_component("VitalsComponent") as VitalsComponent).vitals["health"] = 0.0
	assert_eq(CompanionSystem.can_recruit(&"ac_dead"), "dead")
	assert_false(CompanionSystem.recruit(&"ac_dead"))
	_companion(&"ac_angry")
	CompanionSystem.get_companion(&"ac_angry").affinity = -80
	assert_eq(CompanionSystem.can_recruit(&"ac_angry"), "fractured")
	assert_false(CompanionSystem.recruit(&"ac_angry"))
	CompanionSystem.get_companion(&"ac_angry").affinity = -10
	assert_true(CompanionSystem.recruit(&"ac_angry"), "Recovered affinity can rejoin.")
	assert_eq(CompanionSystem.can_recruit(&"ghost"), "unknown")


# ── Crime ────────────────────────────────────────────────────────────────


func test_same_crime_reported_twice_is_charged_once() -> void:
	var cm := _crime_master()
	var coven := Coven.new()
	coven.coven_id = &"audit_guild"
	coven.track_crime = true
	CovenSystem.add_coven(coven)
	var crime := Crime.new(&"theft", "player", "audit_guild")
	cm.add_crime(crime, &"w1")
	cm.add_crime(crime, &"w1")
	assert_eq(crime.witnesses.size(), 1, "Duplicate witnesses are not repeated.")
	cm._process_crime_queue()
	# A second witness reports the same crime in a later frame.
	cm.add_crime(crime, &"w2")
	cm._process_crime_queue()
	CovenSystem.remove_coven(&"audit_guild")
	assert_eq((cm.crimes[&"audit_guild"]["unpunished"] as Array).count(crime), 1)
	assert_eq(cm.bounty_for_coven(&"player", &"audit_guild"), 500)
	assert_eq(crime.witnesses, [&"w1", &"w2"] as Array[StringName])


func test_bounty_for_unlisted_severity_falls_back() -> void:
	var cm := _crime_master()
	assert_eq(cm.bounty_for_severity(2, cm.bounty_amount), 10000)
	assert_eq(cm.bounty_for_severity(3, cm.bounty_amount), 10000, "Severity 3 uses the severity 2 bounty.")
	assert_eq(cm.bounty_for_severity(9, cm.bounty_amount), 100000)
	assert_eq(cm.bounty_for_severity(-1, cm.bounty_amount), 0)


func test_punish_and_pay_bounty_for_one_perpetrator() -> void:
	var cm := _crime_master()
	cm.crimes[&"guild"] = {"punished": [], "unpunished": [
		Crime.new(&"theft", "player", "v"),
		Crime.new(&"theft", "other", "v"),
	]}
	cm.crimes[&"town"] = {"punished": [], "unpunished": [Crime.new(&"assault", "player", "v")]}
	assert_eq(cm.total_bounty(&"player"), 10500)
	var wanting: Array[StringName] = cm.covens_wanting(&"player")
	assert_eq(wanting.size(), 2)
	assert_true(wanting.has(&"guild") and wanting.has(&"town"))
	var inv := InventoryComponent.new()
	add_child_autofree(inv)
	inv.add_money(300, &"gold")
	assert_false(cm.pay_bounty(&"player", &"guild", inv, &"gold"), "Cannot pay without enough money.")
	assert_eq(cm.bounty_for_coven(&"player", &"guild"), 500)
	inv.add_money(300, &"gold")
	assert_true(cm.pay_bounty(&"player", &"guild", inv, &"gold"))
	assert_eq(int(inv.currencies[&"gold"]), 100)
	assert_eq(cm.bounty_for_coven(&"player", &"guild"), 0)
	assert_eq(cm.bounty_for_coven(&"other", &"guild"), 500, "Other perpetrators keep their bounty.")
	assert_eq(cm.total_bounty(&"player"), 10000)


# ── Barter ───────────────────────────────────────────────────────────────


func test_haggle_tolerance_is_clamped() -> void:
	var barter := BarterSystem.new()
	add_child_autofree(barter)
	var vendor_e := _EntityFixture.new()
	vendor_e.name = &"vendor_x"
	var shop := ShopComponent.new()
	shop.haggle_tolerance = 5.0
	var vinv := InventoryComponent.new()
	vendor_e.add_child(vinv)
	vendor_e.add_child(shop)
	for c in vendor_e.get_children():
		(c as Node).set_process(false)
	_manager._add_entity_raw(vendor_e)
	var cinv := InventoryComponent.new()
	add_child_autofree(cinv)
	barter.start_barter(vinv, cinv)
	for i in 5:
		barter.haggle(1.0)
	assert_true(barter.get_haggle_modifier() >= 0.05 - 0.0001, "Prices never drop to zero or below.")
