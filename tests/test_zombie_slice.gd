extends GutTest
## Actual streamed outbreak scene; physics, finite resources and disk restore.

var game:Node3D
var previous_world:StringName
var previous_origin:Node3D

func before_each() -> void:
	previous_world = GameInfo.world
	previous_origin = GameInfo.world_origin
	await _open()

func _open() -> void:
	game = load("res://zombie.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "zombie_test"
	add_child(game)
	await _settle()
	game.set_physics_process(false)
	game.body.set_physics_process(false)
	game.controller.set_process(false)
	for actor:SKEntity in game.manager.entities.values():
		actor.get_node("VitalsComponent").set_physics_process(false)
		actor.get_node("WeaponComponent").set_process(false)

func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	assert_true(false, "Zombie scene must settle")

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
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/zombie_test" + suffix)

func _weapon() -> WeaponComponent: return game.player.get_node("WeaponComponent")
func _clear() -> void:
	for i in range(game.sector * 6, game.sector * 6 + 6): game.enemies[i].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()

func _aim(index:int) -> void:
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0
	game.camera.look_at(game.enemies[index].position + Vector3(0, 0.9, 0), Vector3.UP)

func _bite_setup() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 8)
	var puppet:CharacterBody3D = game.enemy_bodies[game.enemies[0].name]
	puppet.position = game.body.position + Vector3(0, 0, -1.5)
	game.enemies[0].position = puppet.position
	game._enemy_timers[game.enemies[0].name] = 0
	await get_tree().physics_frame

func test_separate_scene_has_bounded_melee_horde_and_finite_ammo() -> void:
	assert_eq(game.manager.entities.size(), 13)
	assert_eq(game.enemy_bodies.size(), 6)
	assert_eq(_weapon().get_ready_ammo(), 9)
	assert_eq(_weapon().get_reserve_ammo(), 36)
	assert_eq(game.supplies.lure, 3)
	assert_eq(game.infection, 0.0)
	for enemy in game.enemies: assert_null(enemy.get_node("WeaponComponent").equipped)

func test_actual_gunshot_delivers_damage_and_noise() -> void:
	_aim(2)
	await get_tree().physics_frame
	game.attack()
	game.controller.release_trigger()
	assert_eq(_weapon().get_ready_ammo(), 8)
	assert_lt(game.enemies[2].get_node("VitalsComponent").vitals.health, 100.0)
	assert_true(game.alerts.has(game.enemies[0].name))
	assert_false(game.alerts.has(game.enemies[6].name), "Inactive cell must not hear gunfire")

func test_noise_respects_radius_death_and_last_heard_position() -> void:
	var target:Vector3 = game.enemies[0].position
	game.enemies[1].get_node("VitalsComponent").set_health(0)
	game.emit_noise(target, 1)
	assert_eq(game.last_heard[game.enemies[0].name], target)
	assert_eq(game.alerts[game.enemies[0].name], 8.0)
	assert_false(game.alerts.has(game.enemies[1].name))
	assert_false(game.alerts.has(game.enemies[2].name))
	game.emit_noise(Vector3(INF, 0, 0), 30)
	assert_eq(game.alerts.size(), 1)

func test_noisemakers_are_finite_and_land_inside_active_cell() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -13)
	for i in 3: assert_true(game.throw_lure())
	assert_eq(game.supplies.lure, 0)
	assert_false(game.throw_lure())
	for point:Vector3 in game.last_heard.values():
		assert_gte(point.z, 2.0)
		assert_lte(point.z, 30.0)

func test_hearing_drives_real_collision_movement() -> void:
	var enemy:SKEntity = game.enemies[0]
	var puppet:CharacterBody3D = game.enemy_bodies[enemy.name]
	puppet.position = game.CENTERS[0] + Vector3(-10, 0.1, 1)
	enemy.position = puppet.position
	game.body.position = game.CENTERS[0] + Vector3(10, 0.1, 10)
	var destination:Vector3 = puppet.position + Vector3(0, 0, 5)
	game.emit_noise(destination, 10)
	var before:float = puppet.position.distance_to(destination)
	for frame in 20:
		await get_tree().physics_frame
		game._step_enemies(1.0 / 60)
	assert_lt(puppet.position.distance_to(destination), before - 0.2)
	assert_eq(enemy.position, puppet.position)

func test_close_bite_uses_hit_pipeline_and_adds_infection_once_per_cooldown() -> void:
	await _bite_setup()
	game._step_enemies(0.01)
	assert_eq(game._vitals().vitals.health, 92.0)
	assert_eq(game.infection, 12.0)
	game._step_enemies(0.01)
	assert_eq(game.infection, 12.0)
	assert_eq(game._vitals().vitals.health, 92.0)

func test_cover_blocks_bites_and_infection() -> void:
	await _bite_setup()
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(2, 3, 0.2)
	wall.position = game.body.position + Vector3(0, 1, -0.75)
	wall.add_child(shape)
	game.add_child(wall)
	await get_tree().physics_frame
	game._step_enemies(0.01)
	assert_eq(game._vitals().vitals.health, 100.0)
	assert_eq(game.infection, 0.0)

func test_invincibility_prevents_bite_damage_and_infection() -> void:
	await _bite_setup()
	game.player.get_node("CombatantComponent").invincible = true
	game._step_enemies(0.01)
	assert_eq(game.infection, 0.0)
	assert_eq(game._vitals().vitals.health, 100.0)

func test_infection_progresses_only_after_exposure_and_antidote_is_consumed() -> void:
	game._step_hazard(10)
	assert_eq(game.infection, 0.0)
	assert_false(game.use_supply("antidote"))
	game.infection = 65
	game._step_hazard(5)
	assert_eq(game.infection, 66.0)
	assert_lt(game._vitals().vitals.health, 100.0)
	assert_true(game.use_supply("antidote"))
	assert_eq(game.infection, 6.0)
	assert_eq(game.supplies.antidote, 0)
	assert_false(game.use_supply("antidote"))

func test_terminal_infection_kills_and_blocks_free_actions() -> void:
	game.infection = 99.9
	game._step_hazard(1)
	assert_true(game._vitals().is_dead)
	assert_false(game.throw_lure())
	assert_false(game.use_supply("medkit"))
	var rounds:int = _weapon().get_ready_ammo()
	game.attack()
	assert_eq(_weapon().get_ready_ammo(), rounds)

func test_medkit_does_not_cure_infection_or_spend_at_full_health() -> void:
	assert_false(game.use_supply("medkit"))
	game.infection = 30
	game._vitals().set_health(30)
	assert_true(game.use_supply("medkit"))
	assert_eq(game._vitals().vitals.health, 75.0)
	assert_eq(game.infection, 30.0)
	assert_eq(game.supplies.medkit, 1)

func test_medical_sample_requires_all_six_infected_dead() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, -12)
	assert_false(game.interact())
	for i in 5: game.enemies[i].get_node("VitalsComponent").set_health(0)
	assert_false(game.interact())
	_clear()
	assert_true(game.interact())
	assert_true(game.samples_collected[0])
	assert_false(game.interact())

func test_cache_awards_resources_once_and_never_restocks_on_travel() -> void:
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	assert_true(game.interact())
	assert_eq(_weapon().get_reserve_ammo(), 52)
	assert_eq(game.supplies.antidote, 2)
	assert_eq(game.supplies.lure, 4)
	assert_false(game.interact())
	await game.travel(1)
	await game.travel(0)
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	assert_false(game.interact())
	assert_eq(_weapon().get_reserve_ammo(), 52)

func test_evacuation_requires_samples_and_ten_seconds_in_range() -> void:
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_false(game.interact())
	game.samples_collected.assign([true, true])
	assert_true(game.interact())
	assert_false(game.extracted)
	game._step_hazard(9.9)
	assert_false(game.extracted)
	game._step_hazard(0.2)
	assert_true(game.extracted)
	assert_eq(game.evac_seconds, 10.0)
	assert_false(game.throw_lure())

func test_leaving_beacon_cancels_evacuation_and_pause_cannot_advance_it() -> void:
	game.samples_collected.assign([true, true])
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	game.interact()
	game._step_hazard(4)
	game.pause_menu.open()
	game._step_hazard(100)
	assert_eq(game.evac_seconds, 4.0)
	game.pause_menu.close()
	game.body.position.x += 5
	game._step_hazard(1)
	assert_false(game.evac_called)
	assert_eq(game.evac_seconds, 0.0)

func test_fresh_scene_restore_preserves_horde_infection_supplies_and_hearing() -> void:
	game.infection = 42
	game.throw_lure()
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game.samples_collected[0] = true
	game.attack()
	game.controller.release_trigger()
	game.select_weapon(1)
	var hearing:Dictionary = game.save().hearing.duplicate(true)
	assert_true(game.save_run())
	await _dispose()
	await _open()
	assert_true(game.load_run())
	await _settle()
	assert_eq(game.infection, 42.0)
	assert_eq(game.supplies.lure, 2)
	assert_true(game.enemies[0].get_node("VitalsComponent").is_dead)
	assert_true(game.samples_collected[0])
	assert_eq(_weapon().get_ready_ammo(), 8)
	assert_eq(game.selected, 1)
	assert_eq(game.save().hearing, hearing)
	assert_false(game.controller.trigger_held)

func test_restart_resets_the_entire_run_without_adding_entities() -> void:
	game.infection = 80
	game.supplies.lure = 0
	_clear()
	game.samples_collected.assign([true, true])
	game.extracted = true
	game.restart()
	await _settle()
	assert_eq(game.infection, 0.0)
	assert_eq(game.supplies.lure, 3)
	assert_eq(game.manager.entities.size(), 13)
	assert_eq(game.enemy_bodies.size(), 6)
	assert_false(game.extracted)
	assert_false(game.samples_collected[0])
	assert_eq(_weapon().get_ready_ammo(), 9)

func test_one_hundred_streams_keep_population_bounded_and_corpses_dead() -> void:
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	for i in 100: await game.travel(i % 2)
	assert_eq(game.manager.entities.size(), 13)
	assert_eq(game.enemy_bodies.size(), 6)
	await game.travel(0)
	assert_eq(game.enemy_bodies.size(), 5)
	assert_false(game.enemy_bodies.has(game.enemies[0].name))
	assert_true(game.enemies[0].get_node("VitalsComponent").is_dead)

func test_infected_navigates_around_cover_to_reach_survivor() -> void:
	var enemy:SKEntity = game.enemies[0]
	var puppet:CharacterBody3D = game.enemy_bodies[enemy.name]
	puppet.position = game.CENTERS[0] + Vector3(-4, 0.1, -4)
	enemy.position = puppet.position
	game.body.position = game.CENTERS[0] + Vector3(-4, 0.1, 4)
	game.player.get_node("CombatantComponent").invincible = true
	game.emit_noise(game.body.position, 20)
	var detour:float = 0
	for frame in 600:
		await get_tree().physics_frame
		game._step_enemies(1.0 / 60)
		detour = maxf(detour, absf(puppet.position.x - 12))
		if puppet.position.distance_to(game.body.position) < 1.6: break
	assert_gt(detour, 1.8, "Infected must go around the cover footprint")
	assert_lt(puppet.position.distance_to(game.body.position), 1.6, "Infected must reach the far side, not push against cover")
	assert_eq(game.infection, 0.0)

func test_bite_cooldown_survives_restore_and_sector_travel() -> void:
	var id:StringName = game.enemies[0].name
	game._enemy_timers[id] = 0.25
	assert_true(game.save_run())
	game._enemy_timers[id] = 1.5
	assert_true(game.load_run())
	await _settle()
	assert_almost_eq(game._enemy_timers[id], 0.25, 0.001)
	await game.travel(1)
	await game.travel(0)
	assert_almost_eq(game._enemy_timers[id], 0.25, 0.001)

func test_navigation_unregisters_on_travel_and_reconnects_after_save_restore() -> void:
	var map:RID = game.get_world_3d().navigation_map
	var start:Vector3 = game.CENTERS[0] + Vector3(-4, 0.04, -4)
	var finish:Vector3 = game.CENTERS[0] + Vector3(-4, 0.04, 4)
	var route := NavigationServer3D.map_get_path(map, start, finish, true)
	assert_gt(route.size(), 2)
	assert_true(game.save_run())
	await game.travel(1)
	route = NavigationServer3D.map_get_path(map, start, finish, true)
	assert_false(route.is_empty())
	if not route.is_empty(): assert_gt(route[0].x, 90.0, "Unloaded quarantine navigation cannot remain in the map")
	assert_true(game.load_run())
	await _settle()
	route = NavigationServer3D.map_get_path(map, start, finish, true)
	assert_gt(route.size(), 2)
	if not route.is_empty(): assert_lt(route[0].x, 32.0)

func test_crowbar_hits_without_spending_ammunition_or_alerting_others() -> void:
	await _bite_setup()
	game.select_weapon(1)
	_aim(0)
	var stamina:float = game._vitals().vitals.moxie
	game.attack()
	assert_lt(game.enemies[0].get_node("VitalsComponent").vitals.health, 100.0)
	assert_eq(_weapon().get_ready_ammo(), 9)
	assert_eq(game._vitals().vitals.moxie, stamina - 12)
	assert_true(game.alerts.is_empty())
	var health:float = game.enemies[0].get_node("VitalsComponent").vitals.health
	game.attack()
	assert_eq(game.enemies[0].get_node("VitalsComponent").vitals.health, health, "Melee cooldown cannot be bypassed")

func test_active_evacuation_survives_save_but_sector_travel_cancels_it() -> void:
	game.samples_collected.assign([true, true])
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	game.interact()
	game._step_hazard(4)
	assert_true(game.save_run())
	game.evac_seconds = 0
	assert_true(game.load_run())
	await _settle()
	game.set_physics_process(false)
	assert_true(game.evac_called)
	assert_almost_eq(game.evac_seconds, 4.0, 0.1)
	await game.travel(1)
	assert_false(game.evac_called)
	assert_eq(game.evac_seconds, 0.0)

func test_evacuation_reinforcements_reuse_six_slots_only_once_and_persist_deaths() -> void:
	_clear()
	game.samples_collected.assign([true, true])
	game.body.position = game.CENTERS[0] + Vector3(0, 0.1, 12)
	assert_true(game.interact())
	assert_true(game.wave_started)
	assert_eq(game.enemy_bodies.size(), 6)
	assert_eq(game.manager.entities.size(), 13)
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()
	assert_true(game.interact())
	assert_true(game.enemies[0].get_node("VitalsComponent").is_dead)
	assert_true(game.save_run())
	assert_true(game.load_run())
	await _settle()
	assert_true(game.wave_started)
	assert_true(game.interact())
	assert_true(game.enemies[0].get_node("VitalsComponent").is_dead)
	assert_eq(game.enemy_bodies.size(), 5)

func _make_offtree_cell(clinic:bool = false) -> Node3D:
	var cell = load("res://zombie_cell.tscn").instantiate()
	cell.position.x = 112 if clinic else 16
	cell._ready()
	return cell

func test_compact_navigation_preserves_every_original_walkable_tile() -> void:
	for clinic in [false, true]:
		var cell := _make_offtree_cell(clinic)
		var mesh:NavigationMesh = cell.get_node("WalkableRegion").navigation_mesh
		var vertices:PackedVector3Array = mesh.get_vertices()
		var rectangles:Array[Rect2] = []
		for index in mesh.get_polygon_count():
			var polygon:PackedInt32Array = mesh.get_polygon(index)
			var low := Vector2(INF, INF)
			var high := Vector2(-INF, -INF)
			for vertex in polygon:
				var point := Vector2(vertices[vertex].x, vertices[vertex].z)
				low = low.min(point)
				high = high.max(point)
			rectangles.append(Rect2(low, high - low))
		var mismatches:int = 0
		# Independent reference: the original 56x56 clearance mask from 1.4.1.
		for z in 56:
			for x in 56:
				var centre := Vector2(-14 + (x + 0.5) * 0.5, -14 + (z + 0.5) * 0.5)
				var expected:bool = true
				for obstacle:Rect2 in cell._obstacles:
					if obstacle.grow(0.8).has_point(centre): expected = false; break
				var actual:bool = false
				for rectangle in rectangles:
					if rectangle.has_point(centre): actual = true; break
				if actual != expected: mismatches += 1
		assert_eq(mismatches, 0, "Compression must preserve all 3,136 reference tiles per sector")
		assert_lt(mesh.get_polygon_count(), 100)
		assert_lt(vertices.size(), 200)
		cell.free()

func test_navigation_cache_shares_matching_geometry_and_rejects_other_footprints() -> void:
	var first := _make_offtree_cell()
	var second := _make_offtree_cell()
	var clinic := _make_offtree_cell(true)
	var changed = load("res://zombie_cell.tscn").instantiate()
	changed._obstacles.append(Rect2(Vector2(-1, -1), Vector2(2, 2)))
	changed._ready()
	var mesh:NavigationMesh = first.get_node("WalkableRegion").navigation_mesh
	assert_eq(mesh, second.get_node("WalkableRegion").navigation_mesh)
	assert_ne(mesh, clinic.get_node("WalkableRegion").navigation_mesh)
	assert_ne(mesh, changed.get_node("WalkableRegion").navigation_mesh)
	for cell in [first, second, clinic, changed]: cell.free()

func test_cached_sight_queries_follow_puppet_lifetimes() -> void:
	var id:StringName = game.enemies[0].name
	var old:PhysicsRayQueryParameters3D = game._sight_queries[id]
	await game.travel(1)
	await game.travel(0)
	var current:PhysicsRayQueryParameters3D = game._sight_queries[id]
	assert_ne(current, old)
	var expected:Array[RID] = [game.enemy_bodies[id].get_rid(), game.hurtboxes[id].get_rid()]
	assert_eq(current.exclude, expected, "Cached queries must exclude the current physics objects")
	game.enemies[0].get_node("VitalsComponent").set_health(0)
	game._refresh_dead()
	assert_false(game._sight_queries.has(id))
	assert_eq(game._sight_queries.size(), 5)
	game.restart()
	await _settle()
	assert_eq(game._sight_queries.size(), 6)
