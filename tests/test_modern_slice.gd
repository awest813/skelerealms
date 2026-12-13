extends GutTest
## Real modern scene: item-backed loadouts, fire modes, armor and civilian escort.

var game:Node3D
var previous_world:StringName
var previous_origin:Node3D

func before_each() -> void:
	previous_world = GameInfo.world
	previous_origin = GameInfo.world_origin
	await _open()

func _open() -> void:
	game = load("res://modern.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "modern_test"
	add_child(game)
	await _settle()
	assert_true(game.ready_to_play)
	game.set_physics_process(false)
	game.body.set_physics_process(false)
	game.controller.set_process(false)
	for actor:SKEntity in game.manager.entities.values():
		var weapon := actor.get_node_or_null("WeaponComponent")
		if weapon: weapon.set_process(false)
		var vitals := actor.get_node_or_null("VitalsComponent")
		if vitals: vitals.set_physics_process(false)

func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	assert_true(false, "Modern scene must settle.")

func after_each() -> void:
	if is_instance_valid(game.pause_menu): game.pause_menu.close()
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
	SaveSystem._snapshot = {}
	GameInfo.world = previous_world
	GameInfo.world_origin = previous_origin if is_instance_valid(previous_origin) else null
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/modern_test" + suffix)

func _clear_sector() -> void:
	for i in range(game.sector * 2, game.sector * 2 + 2): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()

func _aim(actor:SKEntity) -> void:
	game.camera.look_at(actor.position + Vector3(0, 0.9, 0), Vector3.UP)
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0
	game.pistol.spread = 0
	game.pistol.ads_spread = 0
	game.pistol.recoil = 0

func test_loadout_uses_two_owned_items_with_separate_calibers() -> void:
	assert_eq(game.manager.entities.size(), 8)
	assert_true(game._inventory().has_item("modern_carbine"))
	assert_true(game._inventory().has_item("modern_sidearm"))
	assert_eq(game._weapon().get_ready_ammo(), 31)
	assert_eq(game._weapon().get_reserve_ammo(), 60)
	game.select_weapon(1)
	assert_eq(game._weapon().get_ready_ammo(), 18)
	assert_eq(game._weapon().get_reserve_ammo(), 36)
	assert_eq(game._weapon().equipped_item_ref, &"modern_sidearm")

func test_held_automatic_fire_and_release_consume_only_committed_rounds() -> void:
	game.attack()
	# 0.4 s held at a 0.09 s interval releases shots at t = 0, .09, .18, .27
	# and .36: the rate of fire is not quantized to the 0.2 s test frames.
	for i in 2:
		game._weapon()._process(0.2)
		game.controller._process(0.2)
	assert_eq(game._weapon().get_ready_ammo(), 26)
	game.controller.release_trigger()
	game._weapon()._process(1)
	game.controller._process(1)
	assert_eq(game._weapon().get_ready_ammo(), 26)
	assert_almost_eq(game._weapon().condition, 99.8, 0.0001)

func test_burst_mode_fires_three_and_requires_a_new_pull() -> void:
	game.toggle_fire_mode()
	assert_eq(game.rifle.fire_mode, WeaponDefinition.FireMode.BURST)
	game.attack()
	for i in 4:
		game._weapon()._process(0.2)
		game.controller._process(0.2)
	assert_eq(game._weapon().get_ready_ammo(), 28)
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), 28)
	game.toggle_fire_mode()
	assert_eq(game.rifle.fire_mode, WeaponDefinition.FireMode.FULL_AUTO)
	assert_false(game.controller.trigger_held)

func test_weapon_swapping_preserves_each_items_magazine_and_condition() -> void:
	game.attack()
	game.select_weapon(1)
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), 17)
	game.select_weapon(0)
	assert_eq(game._weapon().get_ready_ammo(), 30)
	assert_almost_eq(game._weapon().condition, 99.96, 0.0001)
	game.select_weapon(1)
	assert_eq(game._weapon().get_ready_ammo(), 17)
	assert_almost_eq(game._weapon().condition, 99.96, 0.0001)

func test_reload_conserves_reserve_and_does_not_fill_the_other_weapon() -> void:
	game.attack()
	game.controller.release_trigger()
	assert_true(game._weapon().start_reload())
	game._weapon()._process(2)
	assert_eq(game._weapon().get_ready_ammo(), 31)
	assert_eq(game._weapon().get_reserve_ammo(), 59)
	game.select_weapon(1)
	assert_eq(game._weapon().get_ready_ammo(), 18)
	assert_eq(game._weapon().get_reserve_ammo(), 36)

func test_ballistic_armor_absorbs_and_plates_do_not_overfill() -> void:
	var protection = game.player.get_node("ModernProtection")
	var hitbox := SKHitbox.new()
	var action := CombatAction.new()
	action.crit_chance = 0
	action.base_damage.assign({&"ballistic": 50.0})
	assert_eq(HitPipeline.resolve_hit(hitbox, game.hurtboxes[game.player.name], action, "modern_guard_0"), HitPipeline.HitResult.LANDED)
	hitbox.free()
	assert_eq(protection.armor, 45.0)
	assert_eq(game._vitals().vitals.health, 80.0)
	assert_true(game.use_supply("plate"))
	assert_eq(protection.armor, 75.0)
	assert_eq(game.supplies.plate, 0)
	assert_false(game.use_supply("plate"))

func test_station_range_and_once_only_rewards() -> void:
	assert_false(game.interact())
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	assert_true(game.interact())
	assert_eq(game._inventory().count_ammo(&"556"), 84)
	assert_eq(game._inventory().count_ammo(&"9mm"), 48)
	assert_eq(game.supplies.medkit, 3)
	assert_false(game.interact())
	assert_eq(game._inventory().count_ammo(&"556"), 84)

func test_rescue_intel_and_extraction_require_living_escort_at_beacon() -> void:
	assert_false(game.interact())
	await game.travel(1)
	game.body.position = game.civilian.position
	assert_false(game.interact())
	_clear_sector()
	assert_true(game.interact())
	assert_true(game.rescued)
	game.body.position = game.CENTERS[1] + Vector3(0, 0.1, -12)
	assert_true(game.interact())
	assert_true(game.intel)
	await game.travel(0)
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	game.civilian.position = game.CENTERS[0] + Vector3(0, 0.1, 4)
	assert_false(game.interact(), "An escort left behind cannot extract remotely.")
	game.civilian.position = game.body.position + Vector3(0, 0, -1)
	game.civilian_body.position = game.civilian.position
	assert_true(game.interact())
	assert_true(game.extracted)
	var ammo:int = game._weapon().get_ready_ammo()
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), ammo)

func test_live_physics_escort_follows_and_remains_persistent_on_travel() -> void:
	await game.travel(1)
	game.body.set_physics_process(false)
	_clear_sector()
	game.body.position = game.civilian.position
	assert_true(game.interact())
	game.body.position += Vector3(0, 0, 6)
	var start:Vector3 = game.civilian.position
	for frame in 60:
		await get_tree().physics_frame
		game._step_civilian()
	assert_gt(game.civilian.position.distance_to(start), 1.0)
	await game.travel(0)
	assert_not_null(game.civilian_body)
	assert_lt(game.civilian.position.distance_to(game.body.position), 4.0)
	assert_eq(game.manager.entities.size(), 8)

func test_shooting_civilian_fails_mission_and_blocks_completion() -> void:
	await game.travel(1)
	game.body.set_physics_process(false)
	_aim(game.civilian)
	await get_tree().physics_frame
	for i in 5:
		game.attack()
		game.controller.release_trigger()
		game._weapon()._process(1)
		_aim(game.civilian)
	assert_true(game.civilian.get_node("VitalsComponent").is_dead)
	assert_true(game.mission_failed)
	assert_false(game.interact())
	assert_false(game.controller.trigger_held)

func test_fresh_scene_disk_restore_keeps_both_guns_armor_and_objectives() -> void:
	game.attack()
	game.select_weapon(1)
	game.attack()
	game.controller.release_trigger()
	game.player.get_node("ModernProtection").armor = 32
	game.intel = true
	game.rescued = true
	game.supplies.plate = 0
	game.rifle.fire_mode = WeaponDefinition.FireMode.BURST
	await game.travel(1)
	assert_true(game.save_run())
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
	await _open()
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.sector, 1)
	assert_eq(game.selected, 1)
	assert_eq(game._weapon().get_ready_ammo(), 17)
	assert_eq(game.player.get_node("ModernProtection").armor, 32.0)
	assert_true(game.intel)
	assert_true(game.rescued)
	assert_eq(int(game.supplies.plate), 0)
	game.select_weapon(0)
	assert_eq(game._weapon().get_ready_ammo(), 30)
	assert_eq(game.rifle.fire_mode, WeaponDefinition.FireMode.BURST)
	assert_eq(game.streamer.loaded_cells(), [&"modern_1"])

func test_restart_restores_civilian_and_all_loadout_state() -> void:
	game.civilian.get_node("VitalsComponent").set_health(0)
	game.attack()
	game.intel = true
	game.rescued = true
	game.restart()
	await _settle()
	assert_false(game.mission_failed)
	assert_false(game.intel)
	assert_false(game.rescued)
	assert_false(game.civilian.get_node("VitalsComponent").is_dead)
	assert_eq(game._weapon().get_ready_ammo(), 31)
	assert_eq(game.player.get_node("ModernProtection").armor, 75.0)
	assert_false(game.controller.trigger_held)

func test_streaming_churn_keeps_loadouts_and_actor_count() -> void:
	game.streamer._manager.max_cached_chunks = 1
	game.attack()
	game.controller.release_trigger()
	game.rescued = true
	for i in 100: await game.travel(i % 2)
	assert_eq(game.manager.entities.size(), 8)
	assert_eq(game._weapon().get_ready_ammo(), 30)
	assert_eq(game.enemy_bodies.size(), 2)
	assert_not_null(game.civilian_body)
	assert_eq(game.streamer.loaded_cells(), [&"modern_1"])
	assert_lte(game.streamer._manager._chunks.size(), 1)

func test_guard_fire_consumes_ammo_and_solid_cover_stops_it() -> void:
	await get_tree().physics_frame
	var guard:SKEntity = game.enemies[0]
	game.enemy_aim_spread = 0.0
	game._enemy_timers[guard.name] = 0
	game._enemy_timers[game.enemies[1].name] = 999
	game._step_enemies(0)
	assert_eq(guard.get_node("WeaponComponent").get_ready_ammo(), 8)
	assert_lt(game._vitals().vitals.health, 100.0)
	assert_lt(game.player.get_node("ModernProtection").armor, 75.0)
	var cover := StaticBody3D.new()
	cover.position = (game.camera.global_position + guard.position + Vector3(0, 1.4, 0)) / 2
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(5, 4, 0.6)
	cover.add_child(shape)
	game.add_child(cover)
	await get_tree().physics_frame
	game.enemy_aim_spread = 0.0
	game._enemy_timers[guard.name] = 0
	guard.get_node("WeaponComponent")._process(2)
	var hp:float = game._vitals().vitals.health
	game._step_enemies(0)
	assert_eq(game._vitals().vitals.health, hp)
	assert_eq(guard.get_node("WeaponComponent").get_ready_ammo(), 8)

func test_healing_pause_and_player_death_do_not_grant_free_actions() -> void:
	assert_false(game.use_supply("medkit"))
	assert_false(game.use_supply("plate"))
	game._vitals().set_health(40)
	assert_true(game.use_supply("medkit"))
	assert_eq(game._vitals().vitals.health, 80.0)
	assert_eq(game.supplies.medkit, 1)
	game.pause_menu.open()
	assert_true(get_tree().paused)
	assert_eq(game.pause_menu.title_text, "CLEAR LINE")
	var rounds:int = game._weapon().get_ready_ammo()
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), rounds)
	game.pause_menu.close()
	game._vitals().set_health(0)
	assert_false(game.use_supply("medkit"))
	game.attack()
	assert_eq(game._weapon().get_ready_ammo(), rounds)
	assert_false(game._weapon().start_reload())

func test_legacy_mission_envelope_does_not_refill_loaded_items() -> void:
	game.attack()
	game.controller.release_trigger()
	game.load_data({"stations": [], "supplies": null, "mode": 999})
	await _settle()
	assert_eq(game.stations, [false, false])
	assert_eq(game.supplies.medkit, 2)
	assert_eq(game.rifle.fire_mode, WeaponDefinition.FireMode.FULL_AUTO)
	assert_eq(game._weapon().get_ready_ammo(), 30)

func test_pause_menu_freezes_world_clock_as_well_as_scene_simulation() -> void:
	var original_clock:Dictionary = GameInfo.world_time.duplicate(true)
	var original_fraction:float = GameInfo._internal_seconds
	game.pause_menu.open()
	var before:int = GameInfo.world_time[&"world_time"]
	await get_tree().create_timer(2.2, true).timeout
	var after:int = GameInfo.world_time[&"world_time"]
	var tracked_pause:bool = GameInfo.paused
	game.pause_menu.close()
	GameInfo.world_time.assign(original_clock)
	GameInfo._internal_seconds = original_fraction
	assert_eq(after, before, "The always-processing game clock must stop while the menu owns the pause.")
	assert_true(tracked_pause, "The scene pause and GameInfo pause must agree.")
	assert_false(GameInfo.paused)

func test_menu_destruction_releases_only_its_owned_pause() -> void:
	var was_paused:bool = GameInfo.get_node("Timer").paused
	game.pause_menu.open()
	game.pause_menu.free()
	assert_false(get_tree().paused)
	assert_false(GameInfo.paused)
	assert_eq(GameInfo.get_node("Timer").paused, was_paused)

func test_menu_cannot_steal_an_existing_global_pause() -> void:
	GameInfo.pause_game()
	game.pause_menu.open()
	assert_false(game.pause_menu.visible)
	game.pause_menu.close()
	assert_true(get_tree().paused)
	assert_true(GameInfo.paused)
	assert_true(GameInfo.get_node("Timer").paused)
	GameInfo.unpause_game()
