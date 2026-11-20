extends GutTest
## Firearm lifecycle, item-state ownership and survival persistence boundaries.

class Actor extends SKEntity:
	func _process(_delta:float) -> void: pass
	func get_component(type:String) -> SKEntityComponent: return get_node_or_null(type)

class Manager extends SKEntityManager:
	func _ready() -> void: pass

class RefusingAmmo extends InventoryComponent:
	func add_ammo(_type:StringName, _amount:int) -> int: return 0

class PartialAmmo extends InventoryComponent:
	func add_ammo(type:StringName, amount:int) -> int: return super.add_ammo(type, mini(1, amount))

class NPC extends NPCComponent:
	func _ready() -> void: pass
	func refresh_combat_target() -> StringName: return StringName(_combat_target)

var manager:SKEntityManager

func before_each() -> void:
	manager = Manager.new()
	add_child_autofree(manager)

func after_each() -> void:
	SaveSystem._snapshot = {}
	for suffix in [".dat", ".dat.bak", ".tmp"]: DirAccess.remove_absolute("user://saves/post_production_io" + suffix)

func _actor(id:String) -> SKEntity:
	var actor := Actor.new()
	actor.name = id
	for node in [VitalsComponent.new(), InventoryComponent.new(), WeaponComponent.new()]: actor.add_child(node)
	manager._add_entity_raw(actor)
	for node in actor.get_children(): node.set_process(false); node.set_physics_process(false)
	return actor

func _definition(id:StringName = &"rifle") -> WeaponDefinition:
	var definition := WeaponDefinition.new()
	definition.id = id
	definition.attack_action = CombatAction.new()
	definition.attack_action.base_damage.assign({&"ballistic": 20.0})
	definition.attack_action.crit_chance = 0
	definition.ammo_type = &"rounds"
	definition.magazine_size = 3
	definition.equip_time = 0
	definition.reload_time = 1
	definition.condition_wear_per_shot = 1
	return definition

func _item(id:String, owner:SKEntity) -> SKEntity:
	var item := Actor.new()
	item.name = id
	var component := ItemComponent.new()
	var data := WeaponDataComponent.new()
	data.weapon_definition = _definition()
	component.add_child(data)
	item.add_child(component)
	manager._add_entity_raw(item)
	owner.get_node("InventoryComponent").add_to_inventory(id)
	item.set_process(false)
	return item

func _controller(weapon:WeaponComponent) -> WeaponController:
	var controller := WeaponController.new()
	controller.setup(weapon)
	add_child_autofree(controller)
	controller.set_process(false)
	return controller

func test_nonfinite_and_negative_definitions_cannot_replace_live_gun() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	var original := _definition()
	assert_true(weapon.equip_weapon(original))
	for field in ["shot_interval", "reload_time", "spread", "ads_spread", "recoil", "ads_time", "equip_time", "max_condition", "condition_wear_per_shot", "condition_min_damage_multiplier"]:
		for bad in [NAN, INF, -1.0]:
			var invalid := _definition()
			invalid.set(field, bad)
			assert_false(invalid.validate().is_empty(), field)
			assert_false(weapon.equip_weapon(invalid), field)
	assert_eq(weapon.equipped, original)
	assert_eq(weapon.get_ready_ammo(), 4)

func test_live_invalid_action_dead_owner_and_insufficient_cost_cannot_fire() -> void:
	var actor := _actor("owner")
	var weapon:WeaponComponent = actor.get_node("WeaponComponent")
	var definition := _definition()
	weapon.equip_weapon(definition)
	definition.attack_action.mana_cost = NAN
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.UNAVAILABLE)
	definition.attack_action.mana_cost = 10
	actor.get_node("VitalsComponent").set_will(0)
	assert_false(weapon.can_fire())
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.UNAVAILABLE)
	actor.get_node("VitalsComponent").set_will(100)
	actor.get_node("VitalsComponent").set_health(0)
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.UNAVAILABLE)
	assert_false(weapon.start_reload())
	assert_eq(weapon.get_ready_ammo(), 4)

func test_weapon_action_cost_is_paid_once_per_committed_shot() -> void:
	var actor := _actor("owner")
	var weapon:WeaponComponent = actor.get_node("WeaponComponent")
	var definition := _definition()
	definition.attack_action.stamina_cost = 8
	weapon.equip_weapon(definition)
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.FIRED)
	assert_eq(actor.get_node("VitalsComponent").vitals.moxie, 92.0)
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.COOLDOWN)
	assert_eq(actor.get_node("VitalsComponent").vitals.moxie, 92.0)

func test_condition_callback_can_unequip_without_losing_released_shot_context() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	weapon.equip_weapon(_definition())
	var controller := _controller(weapon)
	weapon.condition_changed.connect(func(_value): weapon.unequip())
	watch_signals(controller)
	controller.pull_trigger()
	assert_null(weapon.equipped)
	assert_signal_emitted(controller, "shot_fired")
	assert_eq(controller._shot_context.weapon_id, &"rifle")
	assert_eq(controller._shot_context.action.base_damage[&"ballistic"], 20.0)

func test_callback_swap_keeps_original_damage_and_blocks_recursive_shot() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	weapon.equip_weapon(_definition())
	var replacement := _definition(&"replacement")
	replacement.attack_action.base_damage.assign({&"ballistic": 999.0})
	var recursive:Array = []
	weapon.condition_changed.connect(func(_value):
		weapon.equip_weapon(replacement)
		recursive.append(weapon.try_fire()))
	var controller := _controller(weapon)
	controller.pull_trigger()
	assert_eq(weapon.equipped, replacement)
	assert_eq(recursive, [WeaponComponent.FireResult.UNAVAILABLE])
	assert_eq(controller._shot_context.weapon_id, &"rifle")
	assert_eq(controller._shot_context.action.base_damage[&"ballistic"], 20.0)
	assert_eq(weapon.get_ready_ammo(), 4)

func test_reload_callback_swap_refunds_rounds_and_keeps_replacement_state() -> void:
	var actor := _actor("owner")
	var weapon:WeaponComponent = actor.get_node("WeaponComponent")
	var inventory:InventoryComponent = actor.get_node("InventoryComponent")
	weapon.equip_weapon(_definition(), false)
	inventory.add_ammo(&"rounds", 10)
	var replacement := _definition(&"replacement")
	inventory.ammo_changed.connect(func(_kind, _count):
		if weapon.equipped != replacement: weapon.equip_weapon(replacement))
	assert_true(weapon.start_reload())
	weapon._process(2)
	assert_eq(weapon.equipped, replacement)
	assert_eq(weapon.get_ready_ammo(), 4)
	assert_eq(inventory.count_ammo(&"rounds"), 10)
	assert_eq(weapon._state, WeaponComponent.WeaponState.READY)

func test_item_repeated_equip_and_swaps_do_not_create_ammo_or_repair() -> void:
	var actor := _actor("owner")
	var weapon:WeaponComponent = actor.get_node("WeaponComponent")
	_item("gun_a", actor)
	_item("gun_b", actor)
	assert_true(weapon.equip_from_item(&"gun_a"))
	weapon.try_fire()
	assert_true(weapon.equip_from_item(&"gun_a"))
	assert_eq(weapon.get_ready_ammo(), 3)
	assert_eq(weapon.condition, 99.0)
	assert_true(weapon.equip_from_item(&"gun_b"))
	assert_eq(weapon.get_ready_ammo(), 4)
	assert_true(weapon.equip_from_item(&"gun_a"))
	assert_eq(weapon.get_ready_ammo(), 3)
	assert_eq(weapon.condition, 99.0)

func test_transferred_item_keeps_loaded_rounds_and_condition_with_new_owner() -> void:
	var owner := _actor("owner")
	var recipient := _actor("recipient")
	_item("gun", owner)
	var weapon:WeaponComponent = owner.get_node("WeaponComponent")
	weapon.equip_from_item(&"gun")
	weapon.try_fire()
	assert_true(owner.get_node("InventoryComponent").transfer_item_to(recipient.get_node("InventoryComponent"), "gun"))
	assert_null(weapon.equipped)
	var other:WeaponComponent = recipient.get_node("WeaponComponent")
	assert_true(other.equip_from_item(&"gun"))
	assert_eq(other.get_ready_ammo(), 3)
	assert_eq(other.condition, 99.0)
	assert_eq(other.get_reserve_ammo(), 0)
	assert_false(weapon.equip_from_item(&"gun"))

func test_unequipped_item_state_survives_item_json_snapshot() -> void:
	var owner := _actor("owner")
	var item := _item("gun", owner)
	var weapon:WeaponComponent = owner.get_node("WeaponComponent")
	weapon.equip_from_item(&"gun")
	weapon.try_fire()
	weapon.unequip()
	var component:ItemComponent = item.get_node("ItemComponent")
	var snapshot:Dictionary = JSON.parse_string(JSON.stringify(component.save()))
	component.get_component("WeaponDataComponent").runtime_state = {}
	component.load_data(snapshot)
	assert_true(weapon.equip_from_item(&"gun"))
	assert_eq(weapon.get_ready_ammo(), 3)
	assert_eq(weapon.condition, 99.0)

func test_load_clamps_capacity_negative_ammo_and_nonfinite_condition() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	weapon.equip_weapon(_definition())
	weapon.load_data({"equipped_id": "rifle", "magazine_ammo": 999, "chambered": true, "condition": NAN, "reserve_ammo": -5})
	assert_eq(weapon.get_ready_ammo(), 4)
	assert_eq(weapon.condition, 0.0)
	assert_eq(weapon.get_reserve_ammo(), 0)
	assert_eq(weapon.try_fire(), WeaponComponent.FireResult.BROKEN)
	weapon.load_data({"equipped_id": "", "magazine_ammo": 999, "chambered": true})
	assert_eq(weapon.get_ready_ammo(), 0)

func test_restore_and_swap_cancel_controller_transients() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	weapon.equip_weapon(_definition())
	var controller := _controller(weapon)
	controller.pull_trigger()
	controller.set_aiming(true)
	controller.ads_progress = 1
	weapon.load_data(weapon.save())
	assert_false(controller.trigger_held)
	assert_false(controller.aiming)
	assert_eq(controller.ads_progress, 0.0)
	assert_eq(controller.recoil_accumulated, 0.0)
	controller.pull_trigger()
	weapon.unequip()
	assert_false(controller.trigger_held)

func test_controller_tolerates_component_unload_and_invalid_directions() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	var controller := _controller(weapon)
	weapon.free()
	controller._process(1)
	controller.pull_trigger()
	assert_eq(controller.compute_spread(), 0.0)
	assert_eq(controller.apply_spread(Vector3.ZERO), Vector3.ZERO)
	assert_eq(controller.apply_spread(Vector3(NAN, 0, 0)), Vector3.ZERO)
	assert_eq(controller.resolve_shot(null, Vector3.ZERO, Vector3.FORWARD), HitPipeline.HitResult.MISSED)

func test_burst_held_press_cannot_restart_finished_burst() -> void:
	var weapon:WeaponComponent = _actor("owner").get_node("WeaponComponent")
	var definition := _definition()
	definition.fire_mode = WeaponDefinition.FireMode.BURST
	definition.burst_count = 2
	weapon.equip_weapon(definition)
	var controller := _controller(weapon)
	controller.pull_trigger()
	weapon._process(1)
	controller._process(1)
	assert_eq(weapon.get_ready_ammo(), 2)
	controller.pull_trigger()
	assert_eq(weapon.get_ready_ammo(), 2)
	controller.release_trigger()
	weapon._process(1)
	controller.pull_trigger()
	assert_eq(weapon.get_ready_ammo(), 1)

func test_deferred_legacy_loot_does_not_drop_after_loading_living_save() -> void:
	var actor := _actor("owner")
	var loot := LootDropComponent.new()
	actor.add_child(loot)
	var vitals:VitalsComponent = actor.get_node("VitalsComponent")
	vitals.vitals.health = 0
	loot.load_data({"dropped": false})
	vitals.set_health(100)
	loot.load_data({"dropped": false})
	await get_tree().process_frame
	assert_false(loot.was_dropped())

func test_refused_ammo_transfer_refunds_source_and_blocks_callback_reentry() -> void:
	var source := _actor("source").get_node("InventoryComponent") as InventoryComponent
	var recipient := _actor("recipient")
	recipient.get_node("InventoryComponent").free()
	var target := RefusingAmmo.new()
	recipient.add_child(target)
	source.add_ammo(&"rounds", 12)
	var attempts:Array = []
	source.ammo_changed.connect(func(_type, _count): attempts.append(source.transfer_ammo_to(target, &"rounds", 1)))
	assert_false(source.transfer_ammo_to(target, &"rounds", 6))
	assert_eq(source.count_ammo(&"rounds"), 12)
	assert_eq(target.count_ammo(&"rounds"), 0)
	assert_eq(attempts, [false, false])

func test_need_snapshot_isolated_and_restore_bookkeeping_is_silent() -> void:
	var actor := _actor("owner")
	var needs := NeedsComponent.new()
	actor.add_child(needs)
	needs.set_need(&"hunger", 0.1)
	var saved := needs.save()
	needs.set_need(&"hunger", 1)
	assert_eq(saved.needs[&"hunger"], 0.1)
	watch_signals(needs)
	needs.load_data(saved)
	assert_signal_not_emitted(needs, "need_critical")
	assert_true(needs._critical_set.has(&"hunger"))
	needs.set_need(&"hunger", 1)
	assert_signal_emitted(needs, "need_satisfied")

func test_need_callbacks_can_mutate_definitions_and_invalid_rates_do_not_poison() -> void:
	var actor := _actor("owner")
	var needs := NeedsComponent.new()
	actor.add_child(needs)
	needs.needs = {&"hunger": 0.21, &"thirst": 1.0}
	needs.decay_rates = {&"hunger": 0.02, &"thirst": NAN}
	needs.need_critical.connect(func(_need, _value): needs.needs[&"new_need"] = 1)
	needs._on_minute()
	assert_almost_eq(needs.get_need(&"hunger"), 0.19, 0.00001)
	assert_eq(needs.get_need(&"thirst"), 1.0)
	assert_eq(needs.get_need(&"new_need"), 1.0)
	needs.set_need(&"hunger", INF)
	assert_almost_eq(needs.get_need(&"hunger"), 0.19, 0.00001)
	assert_true(needs.dirty)

func _npc_module(shooter:SKEntity, target:SKEntity) -> WeaponCombatModule:
	var npc := NPC.new()
	shooter.add_child(npc)
	npc.in_combat = true
	npc._combat_target = str(target.name)
	npc.set_process(false)
	var module := WeaponCombatModule.new()
	npc.add_child(module)
	module.set_process(false)
	module.link(npc)
	module.initialize()
	return module

func test_npc_does_not_fire_across_worlds_or_after_shooter_death() -> void:
	var shooter := _actor("shooter")
	var target := _actor("target")
	target.position.z = -10
	var weapon:WeaponComponent = shooter.get_node("WeaponComponent")
	weapon.equip_weapon(_definition())
	var module := _npc_module(shooter, target)
	watch_signals(module)
	target.world = &"elsewhere"
	module._decide()
	assert_eq(weapon.get_ready_ammo(), 4)
	target.world = shooter.world
	shooter.get_node("VitalsComponent").set_health(0)
	module._decide()
	assert_eq(weapon.get_ready_ammo(), 4)
	assert_signal_not_emitted(module, "request_shot")

func test_npc_ammo_less_weapon_can_fire_and_invalid_suppression_is_ignored() -> void:
	var shooter := _actor("shooter")
	var target := _actor("target")
	target.position.z = -10
	var weapon:WeaponComponent = shooter.get_node("WeaponComponent")
	var definition := _definition()
	definition.ammo_type = &""
	weapon.equip_weapon(definition)
	var module := _npc_module(shooter, target)
	module.add_suppression(INF)
	assert_eq(module.suppression, 0.0)
	watch_signals(module)
	module._decide()
	assert_signal_emitted(module, "request_shot")

func test_npc_excludes_external_puppet_collision_tree() -> void:
	var actor := _actor("shooter")
	var target := _actor("target")
	var spawner := PuppetSpawnerComponent.new()
	actor.add_child(spawner)
	var puppet := CharacterBody3D.new()
	var hurtbox := Area3D.new()
	puppet.add_child(hurtbox)
	add_child_autofree(puppet)
	spawner.puppet = puppet
	var module := _npc_module(actor, target)
	var exclusions := module._collect_collision_rids(actor)
	assert_has(exclusions, puppet.get_rid())
	assert_has(exclusions, hurtbox.get_rid())

func test_partial_ammo_acceptance_rolls_back_both_inventories() -> void:
	var source := _actor("source").get_node("InventoryComponent") as InventoryComponent
	var recipient := _actor("recipient")
	recipient.get_node("InventoryComponent").free()
	var target := PartialAmmo.new()
	recipient.add_child(target)
	source.add_ammo(&"rounds", 12)
	assert_false(source.transfer_ammo_to(target, &"rounds", 6))
	assert_eq(source.count_ammo(&"rounds"), 12)
	assert_eq(target.count_ammo(&"rounds"), 0)

func test_save_returns_failure_without_replacing_previous_slot_on_io_error() -> void:
	assert_true(SaveSystem.save("post_production_io"))
	var previous := FileAccess.get_sha256("user://saves/post_production_io.dat")
	DirAccess.make_dir_absolute("user://saves/post_production_io.tmp")
	assert_false(SaveSystem.save("post_production_io"))
	preload("res://tests/gut_compat.gd").push_errors(self, 1)
	assert_eq(FileAccess.get_sha256("user://saves/post_production_io.dat"), previous)

func test_save_reports_rejected_world_transition_and_reentrant_save() -> void:
	SaveSystem._saving = true
	var rejected:bool = SaveSystem.save("post_production_io")
	SaveSystem._saving = false
	assert_false(rejected)
	GameInfo.is_loading = true
	rejected = SaveSystem.save("post_production_io")
	GameInfo.is_loading = false
	assert_false(rejected)

func test_legacy_loot_waits_for_vitals_restored_after_its_component() -> void:
	var actor := _actor("owner")
	var loot := LootDropComponent.new()
	actor.add_child(loot)
	loot.load_data({"dropped": false})
	actor.get_node("VitalsComponent").load_data({"health": 0})
	await get_tree().process_frame
	assert_true(loot.was_dropped())

func _drop_fixture() -> Dictionary:
	var owner := _actor("owner")
	var item := _item("gun", owner)
	var spawner := PuppetSpawnerComponent.new()
	owner.add_child(spawner)
	var puppet := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 0.9
	puppet.add_child(shape)
	add_child_autofree(puppet)
	spawner.puppet = puppet
	return {"owner": owner, "item": item, "component": item.get_node("ItemComponent"), "puppet": puppet}

func test_carried_item_drop_queries_owner_world_and_stops_at_wall() -> void:
	var fixture := _drop_fixture()
	var wall := StaticBody3D.new()
	wall.position = Vector3(0, 1.5, -1)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(4, 4, 0.3)
	wall.add_child(shape)
	add_child_autofree(wall)
	fixture.component.item_radius = 0.2
	for frame in 2: await get_tree().physics_frame
	fixture.component.drop()
	for frame in 2: await get_tree().physics_frame
	assert_eq(fixture.component.contained_inventory, &"")
	assert_gt(fixture.item.position.z, -0.9)
	assert_lt(fixture.item.position.z, -0.5)
	assert_false(fixture.owner.get_node("InventoryComponent").has_item("gun"))

func test_pending_drop_cannot_override_a_new_inventory_owner() -> void:
	var fixture := _drop_fixture()
	var recipient := _actor("recipient")
	fixture.component.drop()
	assert_true(recipient.get_node("InventoryComponent").add_to_inventory("gun"))
	for frame in 2: await get_tree().physics_frame
	assert_eq(fixture.component.contained_inventory, &"recipient")
	assert_true(recipient.get_node("InventoryComponent").has_item("gun"))

func test_pending_drop_survives_source_puppet_unload() -> void:
	var fixture := _drop_fixture()
	fixture.component.drop()
	fixture.puppet.free()
	for frame in 2: await get_tree().physics_frame
	assert_eq(fixture.component.contained_inventory, &"")
	assert_true(fixture.item.position.is_finite())

func test_npc_queries_external_puppets_own_physics_world() -> void:
	var actor := _actor("shooter")
	var target := _actor("target")
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(64, 64)
	add_child_autofree(viewport)
	var puppet := Node3D.new()
	viewport.add_child(puppet)
	var spawner := PuppetSpawnerComponent.new()
	actor.add_child(spawner)
	spawner.puppet = puppet
	var module := _npc_module(actor, target)
	assert_ne(puppet.get_world_3d(), actor.get_viewport().find_world_3d())
	assert_eq(module._get_space_state(actor), puppet.get_world_3d().direct_space_state)
