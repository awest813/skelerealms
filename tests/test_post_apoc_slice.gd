extends GutTest
## Actual post-apocalyptic scene, physics combat, survival and disk persistence.

var game:Node3D
var previous_world:StringName
var previous_origin:Node3D

func before_each() -> void:
	previous_world = GameInfo.world
	previous_origin = GameInfo.world_origin
	await _open()

func _open() -> void:
	game = load("res://post_apoc.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "post_apoc_test"
	add_child(game)
	await _settle()
	assert_true(game.ready_to_play)
	game.body.set_physics_process(false)
	for actor:SKEntity in game.manager.entities.values():
		actor.get_node("VitalsComponent").set_physics_process(false)
		actor.get_node("WeaponComponent").set_process(false)

func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	assert_true(false, "Scene must settle.")

func after_each() -> void:
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
	SaveSystem._snapshot = {}
	GameInfo.world = previous_world
	GameInfo.world_origin = previous_origin if is_instance_valid(previous_origin) else null
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/post_apoc_test" + suffix)

func _aim() -> void:
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0

func _kill_sector() -> void:
	for i in range(game.sector * 2, game.sector * 2 + 2): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()

func test_rifle_hits_actual_hurtbox_and_semi_auto_latches() -> void:
	_aim()
	await get_tree().physics_frame
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	assert_eq(weapon.get_ready_ammo(), 9)
	game.attack()
	assert_eq(weapon.get_ready_ammo(), 8)
	assert_almost_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 68.0192, 0.001)
	weapon._process(1)
	game.attack()
	assert_eq(weapon.get_ready_ammo(), 8, "Holding a semi-auto trigger cannot fire again.")
	game.controller.release_trigger()
	game.attack()
	assert_eq(weapon.get_ready_ammo(), 7)

func test_empty_chamber_and_reload_conserve_rounds() -> void:
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	var total := weapon.get_total_ammo()
	weapon.magazine_ammo = 0
	weapon.chambered = false
	game.attack()
	assert_eq(weapon.get_reserve_ammo(), 36)
	assert_true(weapon.start_reload())
	weapon._process(2)
	assert_eq(weapon.get_ready_ammo(), 8)
	assert_eq(weapon.get_reserve_ammo(), 28)
	assert_eq(weapon.get_total_ammo(), total - 9)

func test_scavenging_cache_is_one_time_and_range_checked() -> void:
	assert_false(game.interact())
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	assert_true(game.interact())
	assert_eq(game._inventory().count_ammo(&"rifle_round"), 52)
	assert_eq(game.supplies.medkit, 3)
	assert_eq(game._inventory().currencies[&"scrap"], 10)
	assert_false(game.interact())
	assert_eq(game._inventory().count_ammo(&"rifle_round"), 52)

func test_raider_loot_is_atomic_and_not_duplicated() -> void:
	_kill_sector()
	game.body.position = game.enemies[0].position
	assert_true(game.interact())
	assert_eq(game._inventory().currencies[&"scrap"], 15)
	assert_eq(game._inventory().count_ammo(&"rifle_round"), 48)
	assert_false(game.interact())
	assert_eq(game._inventory().currencies[&"scrap"], 15)

func test_cells_require_clear_sector_and_extract_requires_both() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -12)
	assert_false(game.interact())
	_kill_sector()
	assert_true(game.interact())
	assert_true(game.cells[0])
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_false(game.interact())
	await game.travel(1)
	_kill_sector()
	game.body.position = game.CENTERS[1] + Vector3(0, 0.1, -12)
	assert_true(game.interact())
	await game.travel(0)
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_true(game.interact())
	assert_true(game.extracted)
	var rounds:int = game.player.get_node("WeaponComponent").get_ready_ammo()
	game.attack()
	assert_eq(game.player.get_node("WeaponComponent").get_ready_ammo(), rounds)

func test_radiation_and_consumables_have_costs_and_limits() -> void:
	assert_false(game.use_supply("medkit"))
	assert_false(game.use_supply("purge"))
	game.body.position = game.CENTERS[0] + Vector3(8, 0.1, -2)
	game._step_hazard(5)
	assert_eq(game.radiation, 45.0)
	assert_lt(game._vitals().vitals.health, 100.0)
	assert_true(game.use_supply("medkit"))
	assert_eq(int(game.supplies.medkit), 1)
	assert_true(game.use_supply("purge"))
	assert_eq(game.radiation, 0.0)
	assert_eq(game.supplies.purge, 0)
	assert_false(game.use_supply("purge"))

func test_crowbar_pays_stamina_and_keeps_rifle_state() -> void:
	game.body.position = game.enemies[0].position + Vector3(0, 0, 2)
	_aim()
	game.select_weapon(1)
	await get_tree().physics_frame
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	game.attack()
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 73.0)
	assert_eq(game._vitals().vitals.moxie, 88.0)
	game.attack()
	assert_eq(game._vitals().vitals.moxie, 88.0)
	game.select_weapon(0)
	assert_eq(weapon.get_ready_ammo(), 9)

func test_save_restores_fresh_scene_mission_survival_and_weapon_state() -> void:
	game.cells[0] = true
	game.crates[1] = true
	game.radiation = 22
	game.supplies.medkit = 1
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game.player.get_node("WeaponComponent").magazine_ammo = 3
	await game.travel(1)
	game.save_run()
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
	await _open()
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.sector, 1)
	assert_true(game.cells[0])
	assert_true(game.crates[1])
	assert_almost_eq(game.radiation, 22.0, 0.01)
	assert_eq(typeof(game.supplies.medkit), TYPE_INT, "Restored consumables must retain integer counter semantics.")
	assert_eq(int(game.supplies.medkit), 1)
	assert_true(game.enemies[0].get_node("VitalsComponent").is_dead)
	assert_eq(game.player.get_node("WeaponComponent").magazine_ammo, 3)
	assert_eq(game.streamer.loaded_cells(), [&"waste_1"])

func test_restart_restores_resources_and_cancels_transient_actions() -> void:
	game.cells[0] = true
	game.radiation = 90
	game.supplies.medkit = 0
	game._vitals().set_health(0)
	game.controller.trigger_held = true
	game.restart()
	await _settle()
	assert_eq(game.radiation, 0.0)
	assert_eq(game.supplies.medkit, 2)
	assert_false(game.cells[0])
	assert_false(game.controller.trigger_held)
	assert_eq(game._vitals().vitals.health, 100.0)
	assert_eq(game.player.get_node("WeaponComponent").get_ready_ammo(), 9)

func test_raiders_fire_with_ammo_and_respect_solid_cover() -> void:
	await get_tree().physics_frame
	var enemy:SKEntity = game.enemies[0]
	game.enemy_aim_spread = 0.0
	game._enemy_timers[enemy.name] = 0
	game._enemy_timers[game.enemies[1].name] = 999
	game._step_enemies(0)
	assert_lt(game._vitals().vitals.health, 100.0)
	assert_eq(enemy.get_node("WeaponComponent").get_ready_ammo(), 8)

	var cover := StaticBody3D.new()
	cover.position = (game.camera.global_position + enemy.position + Vector3(0, 1.4, 0)) / 2
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(5, 4, 0.6)
	cover.add_child(shape)
	game.add_child(cover)
	await get_tree().physics_frame
	game.enemy_aim_spread = 0.0
	game._enemy_timers[enemy.name] = 0
	enemy.get_node("WeaponComponent")._process(2)
	var health:float = game._vitals().vitals.health
	game._step_enemies(0)
	assert_eq(game._vitals().vitals.health, health)
	assert_eq(enemy.get_node("WeaponComponent").get_ready_ammo(), 8)

func test_repeated_sector_travel_keeps_actors_and_unlooted_cache_state() -> void:
	game.streamer._manager.max_cached_chunks = 1
	game.crates[0] = true
	game.cells[1] = true
	for i in 100:
		await game.travel(i % 2)
	assert_eq(game.manager.entities.size(), 6, "Four raiders, Ivo and the player.")
	assert_eq(game.streamer.loaded_cells(), [&"waste_1"])
	assert_true(game.crates[0])
	assert_true(game.cells[1])
	assert_eq(game.enemy_bodies.size(), 2)
	assert_lte(game.streamer._manager._chunks.size(), 1)

func test_survival_supplies_and_needs_persist_without_free_consumption() -> void:
	# This assertion measures restore fidelity, not elapsed-time decay. A real
	# minute tick between restore and the assertion legitimately consumes 0.004.
	var timer:Timer = GameInfo.get_node("Timer")
	var was_paused:bool = timer.paused
	timer.paused = true
	# Startup itself may straddle a minute boundary before the clock is frozen.
	game._needs().set_need(&"hunger", 1.0)
	game._needs().set_need(&"thirst", 1.0)
	assert_false(game.use_supply("food"))
	game._needs().set_need(&"hunger", 0.1)
	game._needs().set_need(&"thirst", 0.2)
	assert_true(game.use_supply("food"))
	assert_true(game.use_supply("water"))
	assert_almost_eq(game._needs().get_need(&"hunger"), 0.7, 0.00001)
	assert_eq(game.supplies.food, 1)
	assert_eq(game.supplies.water, 1)
	game.save_run()
	game.supplies.food = 99
	game._needs().set_need(&"hunger", 1)
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.supplies.food, 1)
	assert_almost_eq(game._needs().get_need(&"hunger"), 0.7, 0.00001)
	timer.paused = was_paused

func test_pause_and_focus_loss_cancel_trigger_and_freezing_does_not_spend_ammo() -> void:
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	game.controller.trigger_held = true
	game.controller.set_aiming(true)
	game.pause_menu.open()
	assert_true(get_tree().paused)
	assert_false(game.controller.trigger_held)
	assert_false(game.controller.aiming)
	var rounds := weapon.get_ready_ammo()
	game.attack()
	assert_eq(weapon.get_ready_ammo(), rounds)
	game.pause_menu.close()
	assert_false(get_tree().paused)
	game._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(game.pause_menu.visible)
	game.pause_menu.close()

func test_menu_save_is_available_while_paused_and_exit_releases_pause() -> void:
	game.pause_menu.open()
	game.pause_menu._save()
	assert_true(FileAccess.file_exists("user://saves/post_apoc_test.dat"))
	assert_true(get_tree().paused)
	game.pause_menu.close()

func test_legacy_or_short_mission_arrays_restore_safe_defaults() -> void:
	game.load_data({"cells": [true], "crates": [], "supplies": null})
	await _settle()
	assert_eq(game.cells, [true, false])
	assert_eq(game.crates, [false, false])
	assert_eq(game.supplies.food, 2)

# ── Factions: Raiders and Wardens ────────────────────────────────────────

func _at_warden() -> void:
	game.body.position = game.CENTERS[0] + game.WARDEN_POS + Vector3(0, 0, -1.5)

func test_raider_kills_earn_warden_trust_once_and_unlock_trade() -> void:
	assert_eq(game.warden_standing(), "Neutral")
	_at_warden()
	assert_false(game.interact(), "A neutral Warden will not trade.")
	_kill_sector()
	_kill_sector()
	assert_eq(game.warden_reputation(), 2 * game.RAIDER_KILL_REP, "Each raider death counts once.")
	assert_eq(game.warden_standing(), "Friendly")
	_at_warden()
	assert_false(game.interact(), "Trading costs scrap.")
	game._inventory().add_money(game.TRADE_SCRAP, &"scrap")
	var rounds:int = game._inventory().count_ammo(&"rifle_round")
	var purge:int = game.supplies.purge
	assert_true(game.interact())
	assert_eq(game._inventory().currencies.get(&"scrap", 0), 0)
	assert_eq(game._inventory().count_ammo(&"rifle_round"), rounds + game.TRADE_ROUNDS)
	assert_eq(game.supplies.purge, purge + 1)

func test_allied_player_joins_wardens_and_extraction_promotes() -> void:
	_kill_sector()
	await game.travel(1)
	_kill_sector()
	await game.travel(0)
	assert_eq(game.warden_standing(), "Allied")
	_at_warden()
	assert_true(game.interact())
	assert_true(game.is_warden_member(), "Allies are recruited.")
	assert_eq(CovenSystem.get_rank(game.player, game.WARDENS), 1)
	game.cells[0] = true
	game.cells[1] = true
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_true(game.interact())
	assert_eq(CovenSystem.get_rank(game.player, game.WARDENS), 2, "Extraction promotes a Runner to Warden.")

func test_shooting_ivo_turns_the_wardens_hostile() -> void:
	await get_tree().physics_frame
	for enemy in game.enemies: game._enemy_timers[enemy.name] = 999
	game.camera.look_at(game.warden.position + Vector3(0, 0.9, 0), Vector3.UP)
	HitPipeline.resolve_hitscan(game.get_world_3d().direct_space_state, game.camera.global_position,
		-game.camera.global_basis.z, game.rifle.attack_action, str(game.player.name), game.rifle.id, game._exclusions())
	assert_lt(game.warden.get_node("VitalsComponent").vitals.health, 100.0, "The shot must land on Ivo.")
	assert_eq(game.warden_standing(), "Hostile")
	assert_true(CovenSystem.is_hostile_to(game.warden, game.player))
	_at_warden()
	assert_false(game.interact(), "A hostile Warden refuses to talk.")
	await get_tree().physics_frame
	game.enemy_aim_spread = 0.0
	game._enemy_timers[game.warden.name] = 0
	var health:float = game._vitals().vitals.health
	game._step_enemies(0)
	assert_lt(game._vitals().vitals.health, health, "Hostile Wardens fight back.")

func test_neutral_ivo_holds_fire() -> void:
	await get_tree().physics_frame
	for enemy in game.enemies: game._enemy_timers[enemy.name] = 999
	game.enemy_aim_spread = 0.0
	game._enemy_timers[game.warden.name] = 0
	game._step_enemies(0)
	assert_eq(game._vitals().vitals.health, 100.0)
	assert_eq(game.warden.get_node("WeaponComponent").get_ready_ammo(), 9)

func test_faction_standing_survives_save_load_and_restart() -> void:
	_kill_sector()
	await game.travel(1)
	_kill_sector()
	await game.travel(0)
	_at_warden()
	game.interact()
	assert_true(game.is_warden_member())
	game.save_run()
	await game.streamer.stop_and_wait()
	game.free()
	await get_tree().process_frame
	await _open()
	assert_eq(game.warden_reputation(), 0, "A fresh run starts neutral.")
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.warden_reputation(), 4 * game.RAIDER_KILL_REP)
	assert_true(game.is_warden_member(), "Runtime membership must load.")
	game._refresh_dead()
	assert_eq(game.warden_reputation(), 4 * game.RAIDER_KILL_REP, "Loaded kills must not be credited twice.")
	game.restart()
	await _settle()
	assert_eq(game.warden_reputation(), 0)
	assert_false(game.is_warden_member(), "Restart must undo the membership.")

func test_leaving_the_game_unregisters_its_factions() -> void:
	assert_not_null(CovenSystem.get_coven(game.WARDENS))
	await game.streamer.stop_and_wait()
	remove_child(game)
	assert_null(CovenSystem.get_coven(game.WARDENS))
	assert_null(CovenSystem.get_coven(game.RAIDERS))
	add_child(game)
