extends GutTest
## Real example-scene integration: damage, costs, bow ammo, loot, disk saves,
## streamed remounts and fresh-scene restoration.

var game:Node3D
var _previous_world:StringName
var _previous_origin:Node3D

func before_each() -> void:
	_previous_world = GameInfo.world
	_previous_origin = GameInfo.world_origin
	await _open()

func _open() -> void:
	game = (load("res://fantasy.tscn") as PackedScene).instantiate()
	game.ai_enabled = false
	game.save_slot = "fantasy_test_run"
	add_child(game)
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play:
			break
	assert_true(game.ready_to_play, "Fantasy scene must become playable.")
	game.body.set_physics_process(false)
	for actor:SKEntity in game.manager.entities.values():
		actor.get_node("VitalsComponent").set_physics_process(false)

func after_each() -> void:
	game.free()
	# Travel replaces collision scenery via queue_free; drain those queued nodes
	# even when this is the last test in an isolated run.
	await get_tree().process_frame
	SaveSystem._snapshot = {}
	GameInfo.world = _previous_world
	GameInfo.world_origin = _previous_origin if is_instance_valid(_previous_origin) else null
	for slot in ["fantasy_test_run", "fantasy_bulk_test"]:
		for suffix in [".dat", ".dat.bak"]:
			DirAccess.remove_absolute("user://saves/" + slot + suffix)

func _aim(distance:float = 2.0) -> void:
	var target:SKEntity = game.enemies[game.room]
	game.body.position = target.position + Vector3(0, 0, distance)
	game.player.position = game.body.position
	game.camera.look_at(target.position + Vector3(0, 0.9, 0), Vector3.UP)

func _settle_travel() -> void:
	for frame in 600:
		await get_tree().process_frame
		if not game.transitioning:
			return
	assert_false(true, "Travel must finish within the frame budget.")

func test_sword_hits_and_pays_stamina_once_per_cooldown() -> void:
	_aim()
	await get_tree().physics_frame
	var enemy_vitals:VitalsComponent = game.enemies[0].get_node("VitalsComponent")
	assert_eq(game.attack(), HitPipeline.HitResult.LANDED)
	assert_eq(enemy_vitals.vitals.health, 72.0)
	assert_eq(game._vitals().vitals.moxie, 92.0)
	assert_eq(game.attack(), HitPipeline.HitResult.MISSED)
	assert_eq(enemy_vitals.vitals.health, 72.0)

func test_bow_consumes_inventory_arrows_and_rejects_empty_shot() -> void:
	_aim(8)
	game.select_weapon(1)
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	weapon._process(1.0)
	weapon.set_process(false)
	assert_true(weapon.chambered)
	assert_eq(weapon.get_reserve_ammo(), 11)
	await get_tree().physics_frame
	game.attack()
	assert_false(weapon.chambered)
	for frame in 30: await get_tree().physics_frame
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 76.0, "Physical arrow delivers its damage on impact.")
	game._cooldown = 0
	assert_eq(game.attack(), HitPipeline.HitResult.MISSED)
	assert_eq(weapon.get_reserve_ammo(), 11)

func test_spell_rejects_insufficient_mana_and_hits_after_refill() -> void:
	_aim(8)
	game.select_weapon(2)
	game._vitals().set_will(0)
	assert_eq(game.attack(), HitPipeline.HitResult.MISSED)
	game._vitals().set_will(100)
	await get_tree().physics_frame
	assert_eq(game.attack(), HitPipeline.HitResult.LANDED)
	assert_eq(game._vitals().vitals.will, 82.0)
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 66.0)

func test_enemy_attack_respects_block_and_player_death() -> void:
	_aim(1.5)
	var combatant:CombatantComponent = game.player.get_node("CombatantComponent")
	combatant.blocking = true
	game._step_enemy(0)
	assert_eq(game._vitals().vitals.health, 97.0)
	combatant.blocking = false
	game._enemy_cooldown = 0
	game._step_enemy(0)
	assert_eq(game._vitals().vitals.health, 85.0)
	game._vitals().set_health(0)
	assert_eq(game.attack(), HitPipeline.HitResult.MISSED)

func test_death_and_loot_survive_room_unmount_and_disk_restore() -> void:
	_aim()
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game._sync_enemy_visuals()
	assert_true(game.loot())
	assert_false(game.loot(), "Cannot duplicate the reward.")
	var inventory:InventoryComponent = game.player.get_node("InventoryComponent")
	assert_eq(inventory.currencies.get(&"gold"), 25)
	game.save_run()
	await game.travel(1)
	assert_eq(game.streamer.loaded_cells(), [&"ruins_1"])
	await game.travel(0)
	assert_eq(game.streamer.loaded_cells(), [&"ruins_0"])
	assert_false(game.enemy_bodies.has(game.enemies[0].name))
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 0.0)
	inventory.remove_money(25, &"gold")
	assert_true(game.load_run())
	await _settle_travel()
	assert_eq(inventory.currencies.get(&"gold"), 25)
	assert_false(game.loot())
	assert_false(game.enemy_bodies.has(game.enemies[0].name))

func test_save_restores_bow_state_in_a_fresh_scene() -> void:
	game.select_weapon(1)
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	weapon._process(1.0)
	weapon.set_process(false)
	weapon.condition = 47.0
	game.save_run()
	game.free()
	await _open()
	assert_true(game.load_run())
	await _settle_travel()
	weapon = game.player.get_node("WeaponComponent")
	assert_eq(game.selected, 1)
	assert_eq(weapon.equipped.id, &"hunting_bow")
	assert_true(weapon.chambered)
	assert_eq(weapon.get_reserve_ammo(), 11)
	assert_eq(weapon.condition, 47.0)

func test_save_restore_500_changed_entities() -> void:
	for index in 500:
		var actor:SKEntity = game._actor("bulk_%03d" % index, Vector3(index, 0, 1000))
		actor.get_node("VitalsComponent").set_health(float(index % 99))
		actor.get_node("InventoryComponent").add_money(index, &"gold")
	SaveSystem.save("fantasy_bulk_test")
	for index in 500:
		game.manager.entities[StringName("bulk_%03d" % index)].get_node("VitalsComponent").set_health(100)
	assert_true(SaveSystem.load_slot("fantasy_bulk_test"))
	await _settle_travel()
	for index in 500:
		var actor:SKEntity = game.manager.entities[StringName("bulk_%03d" % index)]
		assert_eq(actor.get_node("VitalsComponent").vitals.health, float(index % 99))
		assert_eq(actor.get_node("InventoryComponent").currencies.get(&"gold"), index)

func test_1000_room_transitions_preserve_dead_looted_actor() -> void:
	_aim()
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	assert_true(game.loot())
	# Keep only one cached cell so the test also exercises repeated loads/evictions.
	game.streamer._manager.max_cached_chunks = 1
	for index in 1000:
		await game.travel((index + 1) % 2)
		assert_eq(game.streamer.loaded_cells(), [StringName("ruins_%d" % game.room)])
	assert_eq(game.manager.entities.size(), 3)
	assert_eq(game.player.get_node("InventoryComponent").currencies.get(&"gold"), 25)
	assert_false(game.enemy_bodies.has(game.enemies[0].name))

func test_restart_restores_initial_rewards_and_living_enemy() -> void:
	_aim()
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	assert_true(game.loot())
	game.restart()
	await _settle_travel()
	assert_eq(game.player.get_node("InventoryComponent").currencies.get(&"gold", 0), 0)
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, 100.0)
	assert_eq(game.enemies[0].get_node("InventoryComponent").currencies.get(&"gold", 0), 25)
