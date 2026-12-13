extends GutTest
## Starward Relay's actual scene: resources, shields, heat and restored ship state.
var game:Node3D
var previous_world:StringName
var previous_origin:Node3D
func before_each() -> void:
	previous_world = GameInfo.world
	previous_origin = GameInfo.world_origin
	await _open()
func _open() -> void:
	game = load("res://scifi.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "scifi_test"
	add_child(game)
	await _settle()
	game.set_physics_process(false)
	game.body.set_physics_process(false)
	game.controller.set_process(false)
	for actor:SKEntity in game.manager.entities.values():
		var vitals := actor.get_node_or_null("VitalsComponent")
		if vitals: vitals.set_physics_process(false)
		var weapon := actor.get_node_or_null("WeaponComponent")
		if weapon: weapon.set_process(false)
func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	assert_true(false, "Ship scene must settle")
func _dispose() -> void:
	game.pause_menu.close()
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
func after_each() -> void:
	await _dispose()
	SaveSystem._snapshot = {}
	GameInfo.world = previous_world
	GameInfo.world_origin = previous_origin if is_instance_valid(previous_origin) else null
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/scifi_test" + suffix)
func _shield(): return game.player.get_node("StarwardShield")
func _clear() -> void:
	for i in range(game.sector * 2, game.sector * 2 + 2): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()
func _damage(kind:StringName, amount:float) -> int:
	var hitbox := SKHitbox.new()
	var action := CombatAction.new()
	action.crit_chance = 0
	action.base_damage.assign({kind:amount})
	var result := HitPipeline.resolve_hit(hitbox, game.hurtboxes[game.player.name], action, "scifi_guard_0")
	hitbox.free()
	return result
func _burst_to_overheat() -> void:
	game.attack()
	for i in 5:
		game._weapon()._process(0.2)
		game.controller._process(0.2)

func test_owned_energy_weapons_have_independent_cells_and_shields() -> void:
	assert_eq(game.manager.entities.size(), 7)
	assert_true(game._inventory().has_item("scifi_carbine"))
	assert_true(game._inventory().has_item("scifi_sidearm"))
	assert_eq(game._weapon().get_ready_ammo(), 19)
	assert_eq(game._weapon().get_reserve_ammo(), 54)
	game.select_weapon(1)
	assert_eq(game._weapon().get_ready_ammo(), 7)
	assert_eq(game._weapon().get_reserve_ammo(), 18)
	assert_eq(_shield().shield, 100.0)
	assert_true(game.navigation_ready)

func test_energy_damage_exhausts_shields_before_health() -> void:
	assert_eq(_damage(&"energy", 120), HitPipeline.HitResult.LANDED)
	assert_eq(_shield().shield, 0.0)
	assert_eq(game._vitals().vitals.health, 80.0)
	assert_eq(_shield().recharge_delay, 4.0)

func test_ion_damage_consumes_two_shield_per_damage_point() -> void:
	_damage(&"ion", 40)
	assert_eq(_shield().shield, 20.0)
	assert_eq(game._vitals().vitals.health, 100.0)
	_damage(&"ion", 20)
	assert_eq(_shield().shield, 0.0)
	assert_eq(game._vitals().vitals.health, 90.0)

func test_invincibility_prevents_shield_drain_and_recharge_delay() -> void:
	game.player.get_node("CombatantComponent").invincible = true
	assert_eq(_damage(&"ion", 100), HitPipeline.HitResult.INVINCIBLE)
	assert_eq(_shield().shield, 100.0)
	assert_eq(_shield().recharge_delay, 0.0)

func test_shield_recharge_observes_delay_and_caps_without_healing() -> void:
	_damage(&"energy", 130)
	game._step_systems(3)
	assert_eq(_shield().shield, 0.0)
	game._step_systems(2)
	assert_eq(_shield().shield, 12.0)
	game._step_systems(100)
	assert_eq(_shield().shield, 100.0)
	assert_eq(game._vitals().vitals.health, 70.0)

func test_dead_actor_cannot_regenerate_shields_or_use_supplies() -> void:
	_damage(&"energy", 1000)
	_shield().step(100)
	assert_true(game._vitals().is_dead)
	assert_eq(_shield().shield, 0.0)
	assert_false(game.use_supply("medkit"))
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), 19)

func test_actual_pulse_hits_sentry_shield_and_draws_transient_beam() -> void:
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	await get_tree().physics_frame
	game.attack()
	game.controller.release_trigger()
	assert_lt(game.enemies[0].get_node("StarwardShield").shield, 30.0)
	assert_eq(game._weapon().get_ready_ammo(), 18)
	assert_eq(game.heat[0], 18.0)
	assert_gt(game._beam.mesh.size.z, 1.0)
	assert_lt(game._beam.mesh.size.z, 30.0)

func test_full_auto_stops_at_overheat_without_spending_more_cells() -> void:
	_burst_to_overheat()
	assert_eq(game.heat[0], 100.0)
	assert_true(game.overheated[0])
	assert_eq(game._weapon().get_ready_ammo(), 13)
	assert_false(game.controller.trigger_held)
	game._weapon()._process(10)
	game.controller._process(10)
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), 13)

func test_cooling_delay_unlock_threshold_and_new_pull() -> void:
	_burst_to_overheat()
	game._step_systems(0.5)
	assert_eq(game.heat[0], 100.0)
	game._step_systems(3)
	assert_eq(game.heat[0], 45.0)
	assert_true(game.overheated[0])
	game._step_systems(0.5)
	assert_eq(game.heat[0], 35.0)
	assert_false(game.overheated[0])
	game._weapon()._process(1)
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), 12)

func test_switching_does_not_clear_heat_or_refill_either_weapon() -> void:
	_burst_to_overheat()
	game.select_weapon(1)
	game.attack()
	game.controller.release_trigger()
	assert_eq(game.heat[1], 45.0)
	assert_eq(game._weapon().get_ready_ammo(), 6)
	game.select_weapon(0)
	assert_eq(game.heat[0], 100.0)
	assert_true(game.overheated[0])
	assert_eq(game._weapon().get_ready_ammo(), 13)

func test_finite_coolant_cannot_be_spent_on_cold_weapon() -> void:
	assert_false(game.use_supply("coolant"))
	_burst_to_overheat()
	assert_true(game.use_supply("coolant"))
	assert_eq(game.heat[0], 30.0)
	assert_false(game.overheated[0])
	assert_eq(game.supplies.coolant, 1)

func test_breach_oxygen_and_asphyxiation_bypass_shields() -> void:
	await game.travel(1)
	game.body.position = game.CENTERS[1] + Vector3(8, 0.1, -2)
	game._step_systems(5)
	assert_eq(game.oxygen, 50.0)
	assert_eq(game._vitals().vitals.health, 100.0)
	game._step_systems(6)
	assert_eq(game.oxygen, 0.0)
	assert_eq(game._vitals().vitals.health, 92.0)
	assert_eq(_shield().shield, 100.0)

func test_canister_consumption_and_safe_compartment_replenishment() -> void:
	assert_false(game.use_supply("oxygen"))
	game.oxygen = 10
	assert_true(game.use_supply("oxygen"))
	assert_eq(game.oxygen, 70.0)
	assert_eq(game.supplies.oxygen, 1)
	game._step_systems(2)
	assert_eq(game.oxygen, 100.0)

func test_reactor_requires_clear_engineering_and_seals_breach() -> void:
	await game.travel(1)
	game.body.position = game.CENTERS[1] + Vector3(8, 0.1, -2)
	assert_false(game.interact())
	_clear()
	assert_true(game.interact())
	assert_true(game.reactor_online)
	game.oxygen = 40
	game._step_systems(1)
	assert_eq(game.oxygen, 65.0)

func test_chart_and_jump_require_power_clear_bridge_and_proximity() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -12)
	assert_false(game.interact())
	_clear()
	assert_false(game.interact())
	game.reactor_online = true
	assert_true(game.interact())
	assert_true(game.intel)
	assert_false(game.extracted)
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_true(game.interact())
	assert_true(game.extracted)
	assert_false(game.use_supply("oxygen"))

func test_stores_are_one_time_and_reload_conserves_cells() -> void:
	game.attack()
	game.controller.release_trigger()
	var total:int = game._weapon().get_total_ammo()
	assert_true(game._weapon().start_reload())
	game._weapon()._process(2)
	assert_eq(game._weapon().get_total_ammo(), total)
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	assert_true(game.interact())
	assert_eq(game._inventory().count_ammo(&"pulse_cell"), 71)
	assert_eq(game.supplies.oxygen, 3)
	assert_false(game.interact())

func test_pause_freezes_suit_shields_heat_and_input() -> void:
	game.oxygen = 50
	_damage(&"energy", 30)
	_burst_to_overheat()
	game.pause_menu.open()
	game._step_systems(100)
	assert_eq(game.oxygen, 50.0)
	assert_eq(_shield().shield, 70.0)
	assert_eq(game.heat[0], 100.0)
	assert_true(GameInfo.paused)
	assert_false(game.controller.trigger_held)

func test_fresh_scene_restore_preserves_two_guns_heat_shields_and_ship_state() -> void:
	_burst_to_overheat()
	_damage(&"ion", 20)
	game.select_weapon(1)
	game.attack()
	game.controller.release_trigger()
	game.reactor_online = true
	game.oxygen = 37
	await game.travel(1)
	game.enemies[2].get_node("VitalsComponent").set_health(0)
	assert_true(game.save_run())
	await _dispose()
	await _open()
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.sector, 1)
	assert_true(game.reactor_online)
	assert_eq(game.oxygen, 37.0)
	assert_eq(_shield().shield, 60.0)
	assert_eq(_shield().recharge_delay, 4.0)
	assert_eq(game.heat[0], 100.0)
	assert_true(game.overheated[0])
	assert_eq(game.heat[1], 45.0)
	assert_eq(game._weapon().get_ready_ammo(), 6)
	assert_true(game.enemies[2].get_node("VitalsComponent").is_dead)
	game.select_weapon(0)
	assert_eq(game._weapon().get_ready_ammo(), 13)
	assert_false(game.controller.trigger_held)

func test_restart_restores_all_ship_systems_without_registry_growth() -> void:
	_burst_to_overheat()
	game.oxygen = 0
	game.reactor_online = true
	_clear()
	game.restart()
	await _settle()
	assert_eq(game.oxygen, 100.0)
	assert_eq(game.heat, [0.0, 0.0])
	assert_false(game.reactor_online)
	assert_eq(game.manager.entities.size(), 7)
	assert_eq(game.enemy_bodies.size(), 2)
	assert_eq(game._weapon().get_ready_ammo(), 19)

func test_one_hundred_airlocks_keep_actor_item_and_navigation_counts_stable() -> void:
	game.streamer._manager.max_cached_chunks = 1
	for i in 100: await game.travel(i % 2)
	assert_eq(game.manager.entities.size(), 7)
	assert_eq(game.enemy_bodies.size(), 2)
	assert_true(game.navigation_ready)
	assert_eq(game.streamer.loaded_cells(), [&"scifi_1"])
	assert_lte(game.streamer._manager._chunks.size(), 1)

func test_nonfinite_system_snapshots_are_canonical_and_empty_legacy_state_loads() -> void:
	game.load_data({"oxygen":NAN, "heat":[INF,-10], "heat_delay":[NAN,100], "overheated":[true,true]})
	await _settle()
	assert_eq(game.oxygen, 0.0)
	assert_eq(game.heat, [0.0,0.0])
	assert_eq(game.heat_delay, [0.0,0.75])
	assert_eq(game.overheated, [false,false])
	game.load_data({"heat":[100,40], "overheated":[false,true]})
	await _settle()
	assert_eq(game.overheated, [true,true], "Full heat cannot restore with its lock disabled")
	game.load_data({})
	await _settle()
	assert_eq(game.oxygen, 100.0)
	assert_eq(game.supplies.coolant, 2)

func test_world_cover_blocks_pulse_damage_and_clips_visual_beam() -> void:
	var enemy:SKEntity = game.enemies[0]
	var target:Vector3 = enemy.position + Vector3(0, 0.9, 0)
	game.camera.look_at(target, Vector3.UP)
	var wall := StaticBody3D.new()
	wall.position = game.camera.global_position.lerp(target, 0.5)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(3, 4, 0.4)
	wall.add_child(shape)
	game.add_child(wall)
	await get_tree().physics_frame
	game.attack()
	game.controller.release_trigger()
	assert_eq(enemy.get_node("StarwardShield").shield, 30.0)
	assert_eq(enemy.get_node("VitalsComponent").vitals.health, 100.0)
	assert_lt(game._beam.mesh.size.z, game.camera.global_position.distance_to(target) * 0.7)
	assert_eq(game._weapon().get_ready_ammo(), 18)

func test_sentry_navigates_around_cover_and_fires_finite_cells() -> void:
	var enemy:SKEntity = game.enemies[0]
	var puppet:CharacterBody3D = game.enemy_bodies[enemy.name]
	puppet.position = game.CENTERS[0] + Vector3(-4, 0.1, -4)
	enemy.position = puppet.position
	game.body.position = game.CENTERS[0] + Vector3(-4, 0.1, 4)
	game.player.get_node("CombatantComponent").invincible = true
	var weapon:WeaponComponent = enemy.get_node("WeaponComponent")
	var before:int = weapon.get_total_ammo()
	var detour:float = 0
	game.enemy_aim_spread = 0.0
	game._enemy_timers[enemy.name] = 0
	for frame in 600:
		await get_tree().physics_frame
		weapon._process(1.0 / 60)
		game._step_enemies(1.0 / 60)
		detour = maxf(detour, absf(puppet.position.x - 12))
		if weapon.get_total_ammo() < before: break
	assert_gt(detour, 1.8)
	assert_lt(weapon.get_total_ammo(), before)
	assert_eq(enemy.position, puppet.position)
	assert_eq(game._vitals().vitals.health, 100.0)

func test_restore_at_heat_unlock_boundary_preserves_lock_until_simulation_advances() -> void:
	game.heat[0] = 35.05
	game.heat_delay[0] = 0
	game.overheated[0] = true
	assert_true(game.save_run())
	assert_true(game.load_run())
	await _settle()
	assert_true(game.overheated[0])
	game._step_systems(0.01)
	assert_false(game.overheated[0], "Cooling after restore must legitimately cross the unlock boundary")
