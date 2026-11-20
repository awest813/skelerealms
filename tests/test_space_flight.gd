extends GutTest
var game:Node3D
var previous_world:StringName
var previous_origin:Node3D
func before_each() -> void:
	previous_world=GameInfo.world;previous_origin=GameInfo.world_origin
	await _open()
func _open() -> void:
	game=load("res://space.tscn").instantiate();game.ai_enabled=false;game.save_slot="space_test";add_child(game)
	await _settle();game.set_physics_process(false)
func _settle() -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning:return
	assert_true(false,"Space scenario must settle")
func _dispose() -> void:
	game.pause_menu.close();await game.streamer.stop_and_wait();game.free();await get_tree().process_frame
func after_each() -> void:
	await _dispose();SaveSystem._snapshot={};GameInfo.world=previous_world;GameInfo.world_origin=previous_origin if is_instance_valid(previous_origin) else null
	for suffix in [".dat",".dat.bak"]:DirAccess.remove_absolute("user://saves/space_test"+suffix)
func _launch() -> void:game.interact();game._close_overlay()
func _clear() -> void:
	for index in range((game.sector-1)*2,game.sector*2):game.enemies[index].get_node("StarshipComponent").apply_damage(10000)

func test_starter_ship_has_bounded_registry_and_hangar() -> void:
	assert_eq(game.manager.entities.size(),5)
	assert_true(game.docked)
	assert_true(game._overlay.visible)
	assert_eq(game.ship.stats.power,9.0)
	assert_eq(game.ship.stats.max_hull,120.0)
	assert_eq(game.credits,450)

func test_flight_thrust_braking_and_boost_spend_energy() -> void:
	_launch()
	var start:Vector3=game.body.position
	await get_tree().physics_frame
	game.flight_step(Vector3(1,1,-1),false,false,0.1)
	assert_gt(game.ship.velocity.length(),0.0)
	assert_lt(game.ship.velocity.z,0.0)
	assert_gt(game.ship.velocity.x,0.0)
	assert_gt(game.ship.velocity.y,0.0)
	assert_gt(game.body.position.distance_to(start),0.0)
	var energy:float=game.ship.energy
	game.flight_step(Vector3.FORWARD,true,false,0.1)
	assert_eq(game.ship.energy,energy-3.5)
	var speed:float=game.ship.velocity.length()
	game.flight_step(Vector3.ZERO,false,true,0.1)
	assert_lt(game.ship.velocity.length(),speed)

func test_refit_is_paid_once_and_preserves_existing_damage() -> void:
	game.ship.hull=55;game.ship.shield=20
	assert_true(game.fit_module("reinforced_frame"))
	assert_eq(game.credits,290)
	assert_eq(game.ship.stats.max_hull,200.0)
	assert_eq(game.ship.hull,55.0)
	assert_eq(game.ship.shield,20.0)
	assert_true(game.fit_module("light_frame"))
	assert_true(game.fit_module("reinforced_frame"))
	assert_eq(game.credits,290)
	assert_eq(game.ship.hull,55.0)

func test_invalid_power_fit_is_atomic_and_mass_changes_handling() -> void:
	game.credits=1000
	assert_true(game.fit_module("interceptor_drive"))
	var speed:float=game.ship.stats.speed
	var credits:int=game.credits
	assert_false(game.fit_module("heavy_lance"))
	assert_eq(game.credits,credits)
	assert_false(game.owned.has("heavy_lance"))
	assert_eq(game.ship.loadout.fitted.weapon,"pulse_turret")
	assert_true(game.fit_module("reinforced_frame"))
	assert_lt(game.ship.stats.speed,speed)

func test_fitting_requires_docking_and_funds() -> void:
	game.credits=1
	assert_false(game.fit_module("heavy_lance"))
	assert_eq(game.credits,1)
	_launch();game.credits=500
	assert_false(game.fit_module("efficient_drive"))
	assert_false(game.set_paint("amber"))
	assert_eq(game.credits,500)

func test_paint_and_paid_services_are_bounded() -> void:
	assert_true(game.set_paint("amber"))
	assert_eq(game.paint,"amber")
	assert_false(game.set_paint("unknown"))
	assert_false(game.service("repair"))
	game.ship.hull=100
	assert_true(game.service("repair"))
	assert_eq(game.ship.hull,120.0)
	assert_eq(game.credits,430)
	game.ship.missiles=4
	assert_true(game.service("missiles"))
	assert_eq(game.ship.missiles,6)
	assert_eq(game.credits,380)

func test_route_fuel_is_not_charged_until_arrival_and_damage_cancels() -> void:
	_launch()
	assert_false(game.request_jump(2))
	assert_true(game.request_jump(1))
	assert_eq(game.ship.fuel,100.0)
	game.ship.apply_damage(1)
	assert_eq(game.jump_destination,-1)
	assert_eq(game.ship.fuel,100.0)
	assert_true(game.request_jump(1))
	game._step_jump(3)
	await _settle()
	assert_eq(game.sector,1)
	assert_eq(game.ship.fuel,80.0)
	assert_eq(game.enemy_bodies.size(),2)

func test_jump_rejects_combat_speed_and_insufficient_fuel() -> void:
	_launch();game.ship.velocity=Vector3(0,0,-20)
	assert_false(game.request_jump(1))
	game.ship.velocity=Vector3.ZERO;game.ship.fuel=1
	assert_false(game.request_jump(1))
	await game._mount_sector(1,true)
	game.ship.fuel=100
	assert_false(game.request_jump(0))
	assert_eq(game.ship.fuel,100.0)

func test_energy_fire_cooldown_and_shield_damage_are_real() -> void:
	_launch();await game._mount_sector(1,true)
	var enemy:SKEntity=game.enemies[0]
	game.camera.look_at(enemy.position,Vector3.UP)
	await get_tree().physics_frame
	assert_true(game.fire_primary())
	assert_lt(enemy.get_node("StarshipComponent").shield,36.0)
	assert_eq(game.ship.energy,92.0)
	assert_false(game.fire_primary())
	assert_eq(game.ship.energy,92.0)

func test_missile_requires_real_lock_and_spends_one_round() -> void:
	_launch();await game._mount_sector(1,true);game.cycle_target()
	assert_false(game.fire_missile())
	assert_eq(game.ship.missiles,6)
	await get_tree().physics_frame
	game._step_lock(1.1)
	assert_eq(game.lock_seconds,1.0)
	assert_true(game.fire_missile())
	assert_eq(game.ship.missiles,5)
	assert_false(game.fire_missile())
	assert_eq(game._projectiles.get_child_count(),1)

func test_kill_rewards_and_salvage_are_once_only() -> void:
	_launch();await game._mount_sector(1,true)
	var credits:int=game.credits
	_clear()
	assert_eq(game.credits,credits+70)
	game._enemy_destroyed(0)
	assert_eq(game.credits,credits+70)
	game.body.position=game.CENTERS[1]+Vector3(0,0,-240)
	assert_true(game.interact())
	assert_true(game.cargo)
	assert_eq(game.credits,credits+145)
	assert_false(game.interact())

func test_complete_contract_requires_cargo_relay_and_docking() -> void:
	_launch();await game._mount_sector(2,true);_clear()
	game.body.position=game.CENTERS[2]+Vector3(0,0,-200)
	assert_false(game.interact())
	game.cargo=true
	assert_true(game.interact())
	assert_true(game.relay_online)
	await game._mount_sector(0,true)
	game.body.position=game.CENTERS[0]+Vector3(0,0,28);game.ship.velocity=Vector3(0,0,20)
	assert_false(game.interact())
	game.ship.velocity=Vector3.ZERO
	var credits:int=game.credits
	assert_true(game.interact())
	assert_true(game.completed)
	assert_eq(game.credits,credits+250)
	assert_true(game.interact(),"Completed contracts must still allow sandbox flight")
	assert_eq(game.credits,credits+250)

func test_fresh_scene_restore_keeps_modules_paint_motion_damage_and_charge() -> void:
	game.fit_module("interceptor_drive");game.set_paint("ivory");_launch()
	game.body.position+=Vector3(30,20,-30);game.ship.velocity=Vector3(1,2,3);game.ship.hull=73;game.ship.shield=17
	assert_true(game.request_jump(1))
	game.jump_remaining=1.2
	assert_true(game.save_run())
	await _dispose();await _open()
	assert_true(game.load_run());await _settle()
	assert_eq(game.ship.loadout.fitted.engine,"interceptor_drive")
	assert_eq(game.paint,"ivory")
	assert_eq(game.credits,270)
	assert_eq(game.ship.hull,73.0)
	assert_eq(game.ship.shield,17.0)
	assert_eq(game.ship.velocity,Vector3(1,2,3))
	assert_eq(game.jump_destination,1)
	assert_almost_eq(game.jump_remaining,1.2,0.001)

func test_pause_blocks_actions_and_restart_restores_whole_contract() -> void:
	_launch();game.pause_menu.open()
	assert_false(game.fire_primary())
	assert_false(game.request_jump(1))
	assert_true(GameInfo.paused)
	game.pause_menu.close();game.ship.apply_damage(10000)
	assert_false(game.fire_primary())
	game.restart();await _settle()
	assert_true(game.docked)
	assert_eq(game.ship.hull,120.0)
	assert_eq(game.credits,450)
	assert_eq(game.manager.entities.size(),5)

func test_hundred_sector_mounts_preserve_registry_and_dead_pirates() -> void:
	_launch();await game._mount_sector(1,true);game.enemies[0].get_node("StarshipComponent").apply_damage(10000)
	for i in 100:await game._mount_sector(i%3,true)
	assert_eq(game.manager.entities.size(),5)
	await game._mount_sector(1,true)
	assert_eq(game.enemy_bodies.size(),1)
	assert_true(game.enemies[0].get_node("StarshipComponent").dead)
	assert_eq(game._projectiles.get_child_count(),0)

func test_guided_missile_physically_delivers_damage_once() -> void:
	_launch();await game._mount_sector(1,true);game.cycle_target()
	await get_tree().physics_frame
	game._step_lock(1.1)
	assert_true(game.fire_missile())
	var victim:StarshipComponent=game.enemies[0].get_node("StarshipComponent")
	for frame in 180:
		await get_tree().physics_frame
		if game._projectiles.get_child_count()==0:break
	assert_eq(victim.shield,0.0)
	assert_eq(victim.hull,76.0)
	assert_eq(game._projectiles.get_child_count(),0)
	assert_eq(game.ship.missiles,5)

func test_solid_cover_blocks_target_lock_and_cannon_damage() -> void:
	_launch();await game._mount_sector(1,true);game.cycle_target()
	var enemy:SKEntity=game.enemies[0]
	var cover:=StaticBody3D.new();cover.position=game.body.position.lerp(enemy.position,0.5)
	var shape:=CollisionShape3D.new();shape.shape=BoxShape3D.new();shape.shape.size=Vector3(60,60,20);cover.add_child(shape);game.add_child(cover)
	game.camera.look_at(enemy.position,Vector3.UP)
	await get_tree().physics_frame
	game._step_lock(2)
	assert_eq(game.lock_seconds,0.0)
	assert_false(game.fire_missile())
	assert_true(game.fire_primary())
	assert_eq(enemy.get_node("StarshipComponent").shield,36.0)
	assert_eq(game.ship.missiles,6)

func test_station_collision_stops_ship_and_applies_impact_damage() -> void:
	_launch();game.body.position=game.CENTERS[0]+Vector3(0,0,31);game.ship.velocity=Vector3(0,0,-80)
	for frame in 20:
		await get_tree().physics_frame
		game.flight_step(Vector3.ZERO,false,false,1.0/60)
	assert_lt(game.ship.shield,60.0)
	assert_gte(game.body.position.z,game.CENTERS[0].z+23)

func test_hangar_buttons_bind_each_module_and_paint_separately() -> void:
	var grid:GridContainer=game._overlay.get_child(0).get_child(2)
	grid.get_child(1).pressed.emit()
	assert_eq(game.ship.loadout.fitted.engine,"interceptor_drive")
	assert_eq(game.credits,270)
	var colors:HBoxContainer=game._overlay.get_child(0).get_child(3)
	colors.get_child(2).pressed.emit()
	assert_eq(game.paint,"amber")

func test_unowned_fit_is_removed_even_from_destroyed_ship() -> void:
	game.fit_module("reinforced_frame");game.ship.apply_damage(10000)
	game.ship.reconcile_ownership(StarshipLoadout.STARTER.values())
	assert_eq(game.ship.loadout.fitted.hull,"light_frame")
	assert_eq(game.ship.hull,0.0)
	assert_true(game.ship.dead)

func test_saved_double_vectors_cannot_overflow_godot_float_vectors() -> void:
	game.ship.load_data({"velocity":[1e300,-1e300,1e300],"attitude":[1e300,-1e300,1e300],"fuel":1e300,"missiles":99,"energy":-10})
	assert_true(game.ship.velocity.is_finite())
	assert_lte(game.ship.velocity.length(),250.001)
	assert_true(game.ship.attitude.is_finite())
	assert_lte(game.ship.attitude.abs().x,TAU+0.001)
	assert_eq(game.ship.fuel,120.0)
	assert_eq(game.ship.missiles,6)
	assert_eq(game.ship.energy,0.0)
	assert_false(game.ship.dead)

func test_malformed_saved_pools_and_fit_fall_back_without_regenerating_death() -> void:
	game.ship.load_data({"fitted":{"engine":"missing"},"hull":NAN,"shield":INF,"energy":"bad","fuel":-10,"velocity":[NAN,0,0],"shield_delay":NAN})
	assert_eq(game.ship.loadout.fitted,StarshipLoadout.STARTER)
	assert_eq(game.ship.hull,0.0)
	assert_eq(game.ship.shield,0.0)
	assert_eq(game.ship.energy,0.0)
	assert_eq(game.ship.fuel,0.0)
	assert_eq(game.ship.velocity,Vector3.ZERO)
	assert_eq(game.ship.shield_delay,0.0)
	game.ship.step(100)
	assert_true(game.ship.dead)
	assert_false(game.ship.try_fire())
	assert_false(game.ship.try_missile())

func test_module_definitions_reject_missing_unknown_and_nonfinite_stats() -> void:
	var module:ShipModuleDefinition=game.ship.loadout.catalog["cruise_drive"].duplicate(true)
	assert_true(module.validate())
	module.stats.speed=INF
	assert_false(module.validate())
	module.stats.speed=80.0;module.stats["max_hull"]=999
	assert_false(module.validate())
	module.stats.erase("max_hull");module.mass=-1
	assert_false(module.validate())
	module.mass=2;module.price=-1
	assert_false(module.validate())
	module.price=0;module.slot=&"weapon"
	assert_false(module.validate())
