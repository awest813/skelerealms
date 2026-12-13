extends Node3D
## Starward Relay: shipboard shields, weapon heat and suit survival.

const Protection := preload("res://scripts/scifi_shield.gd")
const PauseMenu := preload("res://scripts/encounter_pause_menu.gd")
const CENTERS := [Vector3(16, 0, 16), Vector3(112, 0, 16)]
const GUN_ITEMS := [&"scifi_carbine", &"scifi_sidearm"]
@export var save_slot:String = "starward_relay"
## Seconds an enemy needs after gaining sight before its first shot.
const ENEMY_REACTION_TIME := 0.7
## Enemy aim cone half-angle in degrees against a stationary player. Tests
## pin it to 0 for deterministic hits.
var enemy_aim_spread:float = 6.0
var ai_enabled:bool = true
var ready_to_play:bool = false
var transitioning:bool = false
var manager:SKEntityManager
var streamer:CellStreamer
var player:SKEntity
var enemies:Array[SKEntity] = []
var body:FPSPlayerPuppet
var camera:Camera3D
var controller:WeaponController
var rifle:WeaponDefinition
var pistol:WeaponDefinition
var guard_rifle:WeaponDefinition
var sector:int = 0
var selected:int = 0
var intel:bool = false
var reactor_online:bool = false
var extracted:bool = false
var navigation_ready:bool = false
var oxygen:float = 100
var heat:Array[float] = [0, 0]
var heat_delay:Array[float] = [0, 0]
var overheated:Array[bool] = [false, false]
var _beam:MeshInstance3D
var supplies:Dictionary = {"medkit": 2, "oxygen": 2, "coolant": 2}
var stations:Array[bool] = [false, false]
var hurtboxes:Dictionary = {}
var enemy_bodies:Dictionary = {}
var pause_menu:Control
var _baseline:Dictionary
var _enemy_timers:Dictionary = {}
var _hud:Label
var _status:Label
var _markers:Node3D
var _gun_models:Array[Node3D] = []
var _flash:OmniLight3D
var _flash_time:float = 0
var _message:String = "Restore the reactor, recover the bridge chart, then return to the jump console."

func _ready() -> void:
	name = "StarwardRelay"
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	manager = SKEntityManager.new()
	add_child(manager)
	GameInfo.world = &"starward_relay"
	GameInfo.is_loading = false
	_make_weapons()
	player = _actor("scifi_player", CENTERS[0] + Vector3(0, 0.1, 10), 100)
	_inventory().add_ammo(&"pulse_cell", 54)
	_inventory().add_ammo(&"ion_cell", 18)
	_weapon_item(GUN_ITEMS[0], rifle)
	_weapon_item(GUN_ITEMS[1], pistol)
	# Initialize each new item's loaded state once. Later swaps preserve it.
	_weapon().equip_from_item(GUN_ITEMS[1])
	_weapon().equip_from_item(GUN_ITEMS[0])
	for i in 4:
		var guard := _actor("scifi_guard_%d" % i, CENTERS[i / 2] + Vector3(-2 if i % 2 == 0 else 2, 0.1, -7 - i % 2 * 3), 30)
		guard.get_node("InventoryComponent").add_ammo(&"pulse_cell", 30)
		guard.get_node("WeaponComponent").equip_weapon(guard_rifle)
		enemies.append(guard)
	_make_player_body()
	controller = WeaponController.new()
	controller.setup(_weapon())
	body.weapon_controller = controller
	controller.auto_reload = false
	controller.shot_fired.connect(_on_shot)
	controller.dry_fire.connect(func(): _message = "Empty. R to reload or switch weapons.")
	add_child(controller)
	_make_lighting()
	_make_hud()
	var canvas := CanvasLayer.new()
	canvas.layer = 20
	add_child(canvas)
	pause_menu = PauseMenu.new()
	pause_menu.title_text = "STARWARD RELAY"
	pause_menu.encounter = self
	pause_menu.pause_changed.connect(func(_paused): controller.reset_transient(); body.velocity = Vector3.ZERO)
	canvas.add_child(pause_menu)
	streamer = CellStreamer.new()
	add_child(streamer)
	var world := WorldspaceDefinition.new()
	world.id = &"starward_relay"
	world.cell_size = 32
	world.active_radius = 0
	world.preload_radius = 0
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("scifi_%d" % i)
		cell.grid_position = Vector2i(i * 3, 0)
		cell.scene_path = "res://scifi_cell.tscn"
		world.cells.append(cell)
	streamer.start(world)
	await travel(0, false)
	_baseline = {"schema_version": SaveSystem.SAVE_SCHEMA_VERSION, "entity_data": {}, "game_info": {}, "other_data": {}, "removed_entities": []}
	for actor:SKEntity in manager.entities.values(): _baseline.entity_data[str(actor.name)] = actor.save()
	for info:Node in get_tree().get_nodes_in_group("savegame_gameinfo"): _baseline.game_info[str(info.name)] = info.save().duplicate(true)
	_baseline.other_data[str(name)] = save()
	ready_to_play = true
	if DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _make_weapons() -> void:
	rifle = _definition(&"scifi_carbine", &"pulse_cell", 18, 24)
	rifle.display_name = "Pulse carbine"
	rifle.fire_mode = WeaponDefinition.FireMode.FULL_AUTO
	rifle.shot_interval = 0.12
	pistol = _definition(&"scifi_sidearm", &"ion_cell", 6, 35)
	pistol.display_name = "Ion disruptor"
	pistol.shot_interval = 0.35
	pistol.attack_action.base_damage.assign({&"ion": 35.0})
	guard_rifle = _definition(&"scifi_sentry", &"pulse_cell", 8, 12)
	guard_rifle.shot_interval = 1.2

func _definition(id:StringName, ammo:StringName, magazine:int, damage:float) -> WeaponDefinition:
	var definition := WeaponDefinition.new()
	definition.id = id
	definition.ammo_type = ammo
	definition.magazine_size = magazine
	definition.equip_time = 0
	definition.reload_time = 1.7
	definition.condition_wear_per_shot = 0.04
	definition.spread = 0
	definition.ads_spread = 0
	definition.recoil = 0
	definition.attack_action = CombatAction.new()
	definition.attack_action.id = id
	definition.attack_action.action_type = CombatAction.ActionType.RANGED
	definition.attack_action.hitscan_range = 70
	definition.attack_action.crit_chance = 0
	definition.attack_action.base_damage.assign({&"energy": damage})
	return definition

func _actor(id:String, position_in_world:Vector3, armor:float) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = &"scifi_actor"
	actor.world = "starward_relay"
	actor.position = position_in_world
	var protection := Protection.new()
	protection.max_shield = armor
	for component in [VitalsComponent.new(), DamageableComponent.new(), InventoryComponent.new(), WeaponComponent.new(), CombatantComponent.new(), protection]: actor.add_child(component)
	manager._add_entity_raw(actor)
	return actor

func _weapon_item(id:StringName, definition:WeaponDefinition) -> void:
	var item := SKEntity.new()
	item.name = id
	item.form_id = id
	item.world = "starward_relay"
	var component := ItemComponent.new()
	var data := WeaponDataComponent.new()
	data.weapon_definition = definition
	component.add_child(data)
	item.add_child(component)
	manager._add_entity_raw(item)
	_inventory().add_to_inventory(str(id))

func _inventory() -> InventoryComponent: return player.get_node("InventoryComponent")
func _weapon() -> WeaponComponent: return player.get_node("WeaponComponent")
func _vitals() -> VitalsComponent: return player.get_node("VitalsComponent")
func _can_act() -> bool: return ready_to_play and not get_tree().paused and navigation_ready and not transitioning and not extracted and not _vitals().is_dead

func select_weapon(index:int) -> void:
	if is_instance_valid(controller): controller.reset_transient()
	var next := clampi(index, 0, 1)
	if not _weapon().equip_from_item(GUN_ITEMS[next]): return
	selected = next
	for i in _gun_models.size(): _gun_models[i].visible = i == selected

func attack() -> void:
	if _can_act() and not overheated[selected]: controller.pull_trigger()

func _on_shot(action:CombatAction) -> void:
	var fired:int = 0 if action.id == rifle.id else 1
	var result := controller.resolve_shot(get_world_3d().direct_space_state, camera.global_position, -camera.global_basis.z, _exclusions())
	heat[fired] = minf(100, heat[fired] + (18 if fired == 0 else 45))
	heat_delay[fired] = 0.75
	if heat[fired] >= 100:
		overheated[fired] = true
		controller.release_trigger()
	_flash_time = 0.06
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, camera.global_position - camera.global_basis.z * 70, 1 | 2 | 4 | 8, _exclusions())
	ray.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var length:float = camera.global_position.distance_to(hit.position) if not hit.is_empty() else 70.0
	_beam.mesh.size.z = length
	_beam.position.z = -length * 0.5
	_message = "Weapon overheated. Cool to 35% or use K coolant." if overheated[fired] else ("Shield/target hit." if result != HitPipeline.HitResult.MISSED else "Beam fired.")
	_refresh_dead()

func travel(destination:int, reposition:bool = true) -> void:
	if transitioning: return
	transitioning = true
	navigation_ready = false
	controller.reset_transient()
	body.set_physics_process(false)
	sector = clampi(destination, 0, 1)
	if reposition:
		player.position = CENTERS[sector] + Vector3(0, 0.1, 10)
	body.position = player.position
	body.velocity = Vector3.ZERO
	await streamer.update_origin(CENTERS[sector])
	_sync_visuals()
	navigation_ready = await _wait_for_navigation()
	body.set_physics_process(navigation_ready and not _vitals().is_dead and not extracted)
	transitioning = false
	if not navigation_ready:
		_message = "Ship navigation unavailable. Enter restart / F9 restore."
		push_error("Ship sector navigation failed to synchronize")

func _wait_for_navigation() -> bool:
	var map:RID = get_world_3d().navigation_map
	var active:Vector3 = CENTERS[sector] + Vector3(0, 0.04, 8)
	var inactive:Vector3 = CENTERS[1 - sector] + Vector3(0, 0.04, 8)
	for frame in 120:
		await get_tree().physics_frame
		NavigationServer3D.map_force_update(map)
		if NavigationServer3D.map_get_iteration_id(map) == 0: continue
		var current:Vector3 = NavigationServer3D.map_get_closest_point(map, active)
		var retired:Vector3 = NavigationServer3D.map_get_closest_point(map, inactive)
		if current.distance_to(active) < 1 and absf(retired.x - inactive.x) > 64: return true
	return false


func _sync_visuals() -> void:
	for node:Node in enemy_bodies.values(): remove_child(node); node.queue_free()
	enemy_bodies.clear()
	for actor in enemies: hurtboxes.erase(actor.name)
	for i in range(sector * 2, sector * 2 + 2):
		var guard := enemies[i]
		if guard.get_node("VitalsComponent").is_dead: continue
		var puppet := _person(guard, Color("535d62"), true)
		enemy_bodies[guard.name] = puppet
		if not _enemy_timers.has(guard.name): _enemy_timers[guard.name] = 1.5 + randf_range(0.0, 0.6)
	_sync_markers()

func _person(actor:SKEntity, color:Color, armed:bool) -> CharacterBody3D:
	var puppet := CharacterBody3D.new()
	puppet.position = actor.position
	puppet.collision_layer = 8 if armed else 16
	puppet.collision_mask = 1
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = 0.35
	shape.shape.height = 1.8
	shape.position.y = 0.9
	puppet.add_child(shape)
	var agent := NavigationAgent3D.new()
	agent.name = "NavigationAgent3D"
	agent.path_desired_distance = 0.3
	agent.target_desired_distance = 1.1
	puppet.add_child(agent)
	_box_visual(puppet, Vector3(0, 1.1, 0), Vector3(0.55, 0.65, 0.35), color)
	_box_visual(puppet, Vector3(0, 1.65, 0), Vector3(0.33, 0.33, 0.33), Color("bda389"))
	for x in [-0.16, 0.16]: _box_visual(puppet, Vector3(x, 0.45, 0), Vector3(0.22, 0.7, 0.25), Color("394754"))
	if armed: _box_visual(puppet, Vector3(0.22, 1.2, -0.4), Vector3(0.12, 0.15, 0.7), Color("202c32"))
	add_child(puppet)
	_add_hurtbox(puppet, actor)
	return puppet

func _refresh_dead() -> void:
	for guard in enemies:
		if guard.get_node("VitalsComponent").is_dead and enemy_bodies.has(guard.name):
			var puppet:Node = enemy_bodies[guard.name]
			remove_child(puppet)
			puppet.queue_free()
			enemy_bodies.erase(guard.name)
			hurtboxes.erase(guard.name)
	_sync_markers()

func _sync_markers() -> void:
	if is_instance_valid(_markers): remove_child(_markers); _markers.queue_free()
	_markers = Node3D.new()
	add_child(_markers)
	if not stations[sector]: _marker(CENTERS[sector] + Vector3(-6, 0.6, 9), Color("67b2c2"), "SHIP STORES / E")
	if sector == 1 and not reactor_online: _marker(CENTERS[1] + Vector3(8, 0.6, -2), Color("df754c"), "BREACH / REACTOR RESET / E")
	if sector == 0 and not intel: _marker(CENTERS[0] + Vector3(0, 1.4, -12), Color("80cde2"), "NAVIGATION CHART / E")
	if sector == 0: _marker(CENTERS[0] + Vector3(0, 0.6, 12), Color("a376df"), "JUMP CONSOLE / E")

func interact() -> bool:
	if not _can_act(): return false
	var pos := body.position
	if sector == 0 and pos.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) < 3:
		if intel and reactor_online:
			extracted = true
			controller.reset_transient()
			body.set_physics_process(false)
			_message = "JUMP COMPLETE — cruiser recovered. Enter to restart."
			return true
		_message = "Restore the reactor and recover the navigation chart before jumping."
		return false
	if not stations[sector] and pos.distance_to(CENTERS[sector] + Vector3(-6, 0.1, 9)) < 3:
		stations[sector] = true
		_inventory().add_ammo(&"pulse_cell", 18)
		_inventory().add_ammo(&"ion_cell", 6)
		for kind in supplies: supplies[kind] += 1
		_message = "Stores: cells, medgel, oxygen and coolant."
		_sync_markers()
		return true
	var clear:bool = enemies[sector * 2].get_node("VitalsComponent").is_dead and enemies[sector * 2 + 1].get_node("VitalsComponent").is_dead
	if sector == 1 and not reactor_online and pos.distance_to(CENTERS[1] + Vector3(8, 0.1, -2)) < 3:
		if not clear: _message = "Disable the engineering sentries first."; return false
		reactor_online = true
		_message = "Reactor online. Breach sealed. Recover the bridge navigation chart."
		_sync_markers()
		return true
	if sector == 0 and not intel and pos.distance_to(CENTERS[0] + Vector3(0, 0.1, -12)) < 3:
		if not reactor_online or not clear: _message = "Restore power and disable bridge sentries first."; return false
		intel = true
		_message = "Chart secured. Return to the jump console."
		_sync_markers()
		return true
	_message = "Approach stores, the reactor, chart terminal or jump console."
	return false

func use_supply(kind:String) -> bool:
	if not _can_act() or supplies.get(kind, 0) <= 0: return false
	if kind == "medkit" and _vitals().vitals.health < _vitals().vitals.max_health: _vitals().change_health(40)
	elif kind == "oxygen" and oxygen < 100: oxygen = minf(100, oxygen + 60)
	elif kind == "coolant" and heat[selected] > 0:
		heat[selected] = maxf(0, heat[selected] - 70)
		heat_delay[selected] = 0
		if heat[selected] <= 35: overheated[selected] = false
	else: return false
	supplies[kind] -= 1
	_message = "Used " + kind + "."
	return true

func _step_systems(delta:float) -> void:
	if not _can_act() or not is_finite(delta) or delta <= 0: return
	for i in 2:
		var available:float = maxf(0, delta - heat_delay[i])
		heat_delay[i] = maxf(0, heat_delay[i] - delta)
		heat[i] = maxf(0, heat[i] - available * 20)
		if heat[i] <= 35: overheated[i] = false
	for actor in [player] + enemies: actor.get_node("StarwardShield").step(delta)
	var breach:bool = sector == 1 and not reactor_online and body.position.distance_to(CENTERS[1] + Vector3(8, 0.1, -2)) < 4
	if breach:
		var unprotected:float = maxf(0, delta - oxygen / 10.0)
		oxygen = maxf(0, oxygen - delta * 10)
		if unprotected > 0: _vitals().change_health(-8 * unprotected)
	else: oxygen = minf(100, oxygen + 25 * delta)

func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning: return
	_flash_time = maxf(0, _flash_time - delta)
	_flash.visible = _flash_time > 0
	_beam.visible = _flash_time > 0
	if _can_act():
		_step_systems(delta)
		if ai_enabled and _can_act(): _step_enemies(delta)
	else:
		controller.reset_transient()
		body.set_physics_process(false)
		if _vitals().is_dead: _message = "OPERATOR DOWN — F9 restore / Enter restart."
	_update_hud()

func _step_enemies(delta:float) -> void:
	for i in range(sector * 2, sector * 2 + 2):
		var guard := enemies[i]
		if guard.get_node("VitalsComponent").is_dead or not enemy_bodies.has(guard.name): continue
		var puppet := enemy_bodies[guard.name] as CharacterBody3D
		var offset := body.position - puppet.position
		offset.y = 0
		_enemy_timers[guard.name] = maxf(0, _enemy_timers.get(guard.name, 0) - delta)
		if offset.length() > 25: continue
		var muzzle := puppet.global_position + Vector3(0, 1.4, 0)
		var exclusions:Array[RID] = [puppet.get_rid(), (hurtboxes[guard.name] as SKHurtbox).get_rid()]
		var query := PhysicsRayQueryParameters3D.create(muzzle, camera.global_position, 1 | 2 | 4 | 8 | 16, exclusions)
		query.collide_with_areas = true
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		var sight:bool = not hit.is_empty() and (hit.collider == body or hit.collider == hurtboxes[player.name])
		puppet.velocity = Vector3.ZERO
		if not sight or offset.length() > 10:
			var agent := puppet.get_node("NavigationAgent3D") as NavigationAgent3D
			if agent.target_position.distance_to(body.position) > 1: agent.target_position = body.position
			var direction:Vector3 = agent.get_next_path_position() - puppet.position
			direction.y = 0
			if not agent.is_navigation_finished() and direction.length() > 0.05: puppet.velocity = direction.normalized() * 1.6
		puppet.velocity.y = -2
		puppet.move_and_slide()
		guard.position = puppet.position
		if offset.length_squared() > 0.01: puppet.look_at(Vector3(body.position.x, puppet.position.y, body.position.z), Vector3.UP)
		# Out of sight the shot timer holds at a reaction delay, so an enemy that
		# spots the player (or rounds a corner) does not fire on the same frame.
		if not sight: _enemy_timers[guard.name] = maxf(_enemy_timers[guard.name], ENEMY_REACTION_TIME)
		if not sight or _enemy_timers[guard.name] > 0: continue
		var weapon:WeaponComponent = guard.get_node("WeaponComponent")
		if weapon.get_ready_ammo() == 0: weapon.start_reload(); continue
		if weapon.try_fire() == WeaponComponent.FireResult.FIRED:
			_enemy_timers[guard.name] = 1.4 + randf_range(-0.2, 0.35) # desynchronise volleys
			HitPipeline.resolve_hitscan(get_world_3d().direct_space_state, muzzle, _enemy_aim(muzzle), guard_rifle.attack_action,
				str(guard.name), guard_rifle.id, exclusions, weapon.get_damage_scale())

## Enemy marksmanship: a few degrees of cone standing still, wider against a
## moving player, so distance, movement and cover decide fights instead of
## every enemy round landing.
func _enemy_aim(from:Vector3) -> Vector3:
	var speed := Vector2(body.velocity.x, body.velocity.z).length()
	return WeaponController.spread_direction(camera.global_position - from, enemy_aim_spread + minf(speed * 0.6, 3.5))

func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F5: save_run()
			KEY_F9: load_run()
			KEY_ENTER: restart()
		if not _can_act(): return
		match event.physical_keycode:
			KEY_1: select_weapon(0)
			KEY_2: select_weapon(1)
			KEY_R: _weapon().start_reload()
			KEY_E: interact()
			KEY_H: use_supply("medkit")
			KEY_J: use_supply("oxygen")
			KEY_K: use_supply("coolant")
			KEY_TAB: travel(1 - sector)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed: controller.release_trigger()
			elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else: attack()
		if event.button_index == MOUSE_BUTTON_RIGHT: controller.set_aiming(event.pressed and _can_act())

func save_run() -> bool:
	if transitioning: return false
	player.position = body.position
	var success := SaveSystem.save(save_slot)
	_message = "Starward Relay run saved." if success else "Save failed; previous slot preserved."
	return success

func load_run() -> bool:
	var success := SaveSystem.load_slot(save_slot) if not transitioning else false
	if not success: _message = "No valid Starward Relay save could be restored."
	return success

func save() -> Dictionary:
	return {"sector":sector, "selected":selected, "intel":intel, "reactor":reactor_online, "extracted":extracted,
		"stations":stations.duplicate(), "supplies":supplies.duplicate(), "oxygen":oxygen, "heat":heat.duplicate(),
		"heat_delay":heat_delay.duplicate(), "overheated":overheated.duplicate(), "enemy_timers":_enemy_timers.duplicate(),
		"yaw":body.rotation.y, "pitch":body.get_look_pitch()}

func load_data(data:Dictionary) -> void:
	sector = clampi(int(data.get("sector", 0)), 0, 1)
	intel = bool(data.get("intel", false))
	reactor_online = bool(data.get("reactor", false))
	extracted = bool(data.get("extracted", false))
	var saved_stations:Variant = data.get("stations", [])
	for i in 2: stations[i] = bool(saved_stations[i]) if saved_stations is Array and saved_stations.size() > i else false
	var saved_supplies:Variant = data.get("supplies", {})
	if not saved_supplies is Dictionary: saved_supplies = {}
	supplies = {"medkit":maxi(0, int(saved_supplies.get("medkit", 2))), "oxygen":maxi(0, int(saved_supplies.get("oxygen", 2))), "coolant":maxi(0, int(saved_supplies.get("coolant", 2)))}
	oxygen = _number(data.get("oxygen", 100), 100)
	for i in 2:
		for pair in [["heat", heat, 100.0], ["heat_delay", heat_delay, 0.75]]:
			var values:Variant = data.get(pair[0], [])
			pair[1][i] = _number(values[i], pair[2]) if values is Array and values.size() > i else 0
		var flags:Variant = data.get("overheated", [])
		var saved_lock:bool = bool(flags[i]) if flags is Array and flags.size() > i else false
		overheated[i] = heat[i] >= 100 or (saved_lock and heat[i] > 35)
	_enemy_timers.clear()
	var timers:Variant = data.get("enemy_timers", {})
	for guard in enemies:
		_enemy_timers[guard.name] = _number(timers.get(str(guard.name), 1.5), 1.5) if timers is Dictionary else 1.5
	for guard in enemies:
		guard.get_node("WeaponComponent").equipped = guard_rifle
		guard.get_node("WeaponComponent").try_restore_equipped()
	_weapon().try_restore_equipped()
	select_weapon(int(data.get("selected", 0)))
	body.set_look(float(data.get("yaw", 0)), float(data.get("pitch", 0)))
	_message = "JUMP COMPLETE — Enter to restart." if extracted else "Run restored. Recover power and the navigation chart."
	travel(sector, false)

func _number(value:Variant, maximum:float) -> float:
	if not typeof(value) in [TYPE_INT, TYPE_FLOAT]: return 0
	var result:float = float(value)
	return clampf(result, 0, maximum) if is_finite(result) else 0

func reset_data() -> void: load_data({})
func restart() -> void:
	if not transitioning: SaveSystem.restore_snapshot(_baseline.duplicate(true))

func _make_lighting() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("050a17")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("8eacd7")
	world.environment.ambient_light_energy = 0.7
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -25, 0)
	sun.light_energy = 1.1
	add_child(sun)

func _make_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var panel := ColorRect.new()
	panel.color = Color(0.025, 0.06, 0.09, 0.9)
	panel.position = Vector2(20, 20)
	panel.size = Vector2(940, 174)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(panel)
	_hud = Label.new()
	_hud.position = Vector2(36, 30)
	_hud.add_theme_font_size_override("font_size", 18)
	canvas.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(36, 210)
	_status.add_theme_color_override("font_color", Color("a7dded"))
	canvas.add_child(_status)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	canvas.add_child(crosshair)

func _update_hud() -> void:
	_hud.text = "STARWARD RELAY / %s / REACTOR %s / CHART %s\nHP %d   Shield %d   Oxygen %d%%   %s   Cells %d / %d\nHeat %d%% %s   Medgel %d / O2 %d / Coolant %d\nLMB fire  RMB aim  R reload  1 pulse  2 ion  E interact\nH medgel  J oxygen  K coolant  Tab airlock  F5/F9 save/load  Esc pause" % [
		["COMMAND DECK", "ENGINEERING"][sector], "ONLINE" if reactor_online else "OFFLINE", "SECURED" if intel else "PENDING",
		_vitals().vitals.health, player.get_node("StarwardShield").shield, oxygen, "PULSE" if selected == 0 else "ION",
		_weapon().get_ready_ammo(), _weapon().get_reserve_ammo(), heat[selected], "OVERHEATED" if overheated[selected] else "",
		supplies.medkit, supplies.oxygen, supplies.coolant]
	_status.text = _message

func _make_gun() -> void:
	for i in 2:
		var model := Node3D.new()
		model.position = Vector3(0.3, -0.27, -0.55)
		camera.add_child(model)
		_gun_models.append(model)
		_box_visual(model, Vector3.ZERO, Vector3(0.13, 0.16, 0.5 if i == 0 else 0.25), Color("34434d"))
		_box_visual(model, Vector3(0, -0.16, 0.04), Vector3(0.1, 0.24, 0.12), Color("242e37"))
		if i == 0: _box_visual(model, Vector3(0, 0.02, -0.4), Vector3(0.05, 0.05, 0.4), Color("172731"))
		model.visible = i == selected
	_beam = MeshInstance3D.new()
	_beam.mesh = BoxMesh.new()
	_beam.mesh.size = Vector3(0.025, 0.025, 1)
	var beam_material := StandardMaterial3D.new()
	beam_material.albedo_color = Color("65e2ef")
	beam_material.emission_enabled = true
	beam_material.emission = Color("65e2ef")
	_beam.material_override = beam_material
	_beam.visible = false
	camera.add_child(_beam)
	_flash = OmniLight3D.new()
	_flash.position = Vector3(0.3, -0.2, -1.1)
	_flash.light_color = Color("67ddec")
	_flash.light_energy = 4
	_flash.omni_range = 5
	_flash.visible = false
	camera.add_child(_flash)

func _box_visual(parent:Node3D, pos:Vector3, size:Vector3, color:Color) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material_override = material
	parent.add_child(mesh)

func _make_player_body() -> void:
	body = FPSPlayerPuppet.new()
	body.name = "Explorer"
	body.position = player.position
	body.collision_layer = 2
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	collision.name = "StandingCollisionShape"
	collision.position.y = 0.9
	collision.shape = CapsuleShape3D.new()
	collision.shape.radius = 0.35
	collision.shape.height = 1.8
	body.add_child(collision)
	var crouching := CollisionShape3D.new()
	crouching.name = "CrouchingCollisionShape"
	crouching.position.y = 0.45
	crouching.shape = CapsuleShape3D.new()
	crouching.shape.radius = 0.35
	crouching.shape.height = 0.9
	crouching.disabled = true
	body.add_child(crouching)
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.position.y = 1.55
	camera.current = true
	body.add_child(camera)
	camera.fov = 78
	body.base_fov = 78
	add_child(body)
	body._entity = player
	body._vitals = player.get_node("VitalsComponent")
	body.update_position.connect(func(pos): player.position = pos)
	GameInfo.world_origin = body
	_add_hurtbox(body, player)
	_make_gun()


func _add_hurtbox(parent:Node3D, actor:SKEntity) -> void:
	var hurtbox := SKHurtbox.new()
	hurtbox.owner_entity_ref = actor.name
	hurtbox.position.y = 0.9
	hurtbox.collision_layer = 4
	hurtbox.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = CapsuleShape3D.new()
	collision.shape.radius = 0.5
	collision.shape.height = 1.8
	hurtbox.add_child(collision)
	parent.add_child(hurtbox)
	hurtboxes[actor.name] = hurtbox



func _exclusions() -> Array[RID]:
	return [body.get_rid(), (hurtboxes[player.name] as SKHurtbox).get_rid()]


func _marker(pos:Vector3, color:Color, text:String) -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = Vector3(0.7, 0.6, 0.7)
	mesh.position = pos
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color * 0.3
	mesh.material_override = material
	_markers.add_child(mesh)
	var label := Label3D.new()
	label.text = text
	label.position = pos + Vector3(0, 0.7, 0)
	label.font_size = 32
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_markers.add_child(label)


func _exit_tree() -> void:
	if is_instance_valid(body) and GameInfo.world_origin == body: GameInfo.world_origin = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what:int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and ready_to_play and is_instance_valid(pause_menu):
		pause_menu.open()
