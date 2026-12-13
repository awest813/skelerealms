extends Node3D
## Last Light: bounded zombie hordes, hearing, bites, infection and evacuation.

const DamagePolicy := preload("res://scripts/zombie_damage.gd")
const PauseMenu := preload("res://scripts/encounter_pause_menu.gd")
const WORLD := &"last_light"
const CENTERS := [Vector3(16, 0, 16), Vector3(112, 0, 16)]
@export var save_slot:String = "last_light"
var ai_enabled:bool = true
var ready_to_play:bool = false
var transitioning:bool = false
var navigation_ready:bool = false
var manager:SKEntityManager
var streamer:CellStreamer
var player:SKEntity
var enemies:Array[SKEntity] = []
var body:FPSPlayerPuppet
var camera:Camera3D
var hurtboxes:Dictionary = {}
var enemy_bodies:Dictionary = {}
var controller:WeaponController
var rifle:WeaponDefinition
var melee:CombatAction
var selected:int = 0
var sector:int = 0
var infection:float = 0
var supplies:Dictionary = {"medkit": 2, "antidote": 1, "lure": 3}
var _noise:AudioEventEmitter
var alerts:Dictionary = {}
var last_heard:Dictionary = {}
var evac_called:bool = false
var evac_seconds:float = 0
var wave_started:bool = false
var bite:CombatAction
var samples_collected:Array[bool] = [false, false]
var crates:Array[bool] = [false, false]
var extracted:bool = false
var _baseline:Dictionary
var _cooldown:float = 0
var _enemy_timers:Dictionary = {}
var _path_timers:Dictionary = {}
var _sight_queries:Dictionary = {}
var _message:String = "Recover both medical samples, then hold the evacuation beacon for ten seconds."
var _hud:Label
var _status:Label
var _weapon_visual:Node3D
var _crowbar_visual:MeshInstance3D
var _flash:OmniLight3D
var _flash_time:float = 0
var _markers:Node3D
var pause_menu:Control

func _ready() -> void:
	name = "LastLight"
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	manager = SKEntityManager.new()
	add_child(manager)
	GameInfo.world = WORLD
	GameInfo.is_loading = false
	_noise = AudioEventEmitter.new()
	_noise.world_id = WORLD
	add_child(_noise)
	_make_weapons()
	player = _actor("zombie_player", CENTERS[0] + Vector3(0, 0.1, 10))
	_inventory().add_ammo(&"rifle_round", 36)
	player.get_node("WeaponComponent").equip_weapon(rifle, true)
	for i in 12:
		var enemy := _actor("zombie_infected_%d" % i, CENTERS[i / 6] + Vector3(-6 + (i % 3) * 6, 0.1, -7 - (i % 2) * 3))
		enemies.append(enemy)
	_make_player_body()
	controller = WeaponController.new()
	controller.setup(player.get_node("WeaponComponent"))
	controller.auto_reload = false
	controller.shot_fired.connect(_on_shot)
	controller.dry_fire.connect(func(): _message = "Empty chamber. R to reload; 2 for crowbar.")
	add_child(controller)
	_make_lighting()
	_make_hud()
	var pause_canvas := CanvasLayer.new()
	pause_canvas.layer = 20
	add_child(pause_canvas)
	pause_menu = PauseMenu.new()
	pause_menu.title_text = "LAST LIGHT"
	pause_menu.encounter = self
	pause_menu.pause_changed.connect(func(_paused):
		controller.reset_transient()
		body.velocity = Vector3.ZERO)
	pause_canvas.add_child(pause_menu)
	streamer = CellStreamer.new()
	add_child(streamer)
	var world := WorldspaceDefinition.new()
	world.id = WORLD
	world.cell_size = 32
	world.active_radius = 0
	world.preload_radius = 0
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("zombie_%d" % i)
		cell.grid_position = Vector2i(i * 3, 0)
		cell.scene_path = "res://zombie_cell.tscn"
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
	rifle = WeaponDefinition.new()
	rifle.id = &"survivor_carbine"
	rifle.display_name = "Survivor carbine"
	rifle.magazine_size = 8
	rifle.ammo_type = &"rifle_round"
	rifle.reload_time = 1.6
	rifle.equip_time = 0
	rifle.shot_interval = 0.22
	rifle.spread = 1.4
	rifle.ads_spread = 0.12
	rifle.recoil = 0.35
	rifle.condition_wear_per_shot = 0.15
	rifle.fire_mode = WeaponDefinition.FireMode.SEMI_AUTO
	rifle.attack_action = CombatAction.new()
	rifle.attack_action.id = &"carbine_shot"
	rifle.attack_action.action_type = CombatAction.ActionType.RANGED
	rifle.attack_action.base_damage.assign({&"piercing": 32.0})
	rifle.attack_action.hitscan_range = 65
	rifle.attack_action.crit_chance = 0
	bite = CombatAction.new()
	bite.id = &"infected_bite"
	bite.base_damage.assign({&"blunt": 8.0})
	bite.hitscan_range = 2.0
	bite.crit_chance = 0
	melee = CombatAction.new()
	melee.id = &"crowbar"
	melee.base_damage.assign({&"blunt": 27.0})
	melee.hitscan_range = 2.8
	melee.stamina_cost = 12
	melee.crit_chance = 0

func _inventory() -> InventoryComponent:
	return player.get_node("InventoryComponent")

func _vitals() -> VitalsComponent:
	return player.get_node("VitalsComponent")

func select_weapon(index:int) -> void:
	selected = clampi(index, 0, 1)
	if is_instance_valid(controller):
		controller.reset_transient()
	if is_instance_valid(_weapon_visual): _weapon_visual.visible = selected == 0
	if is_instance_valid(_crowbar_visual): _crowbar_visual.visible = selected == 1

func _on_shot(_action:CombatAction) -> void:
	emit_noise(body.position, 28, &"gunshot")
	var result := controller.resolve_shot(get_world_3d().direct_space_state, camera.global_position, -camera.global_basis.z, _exclusions())
	_flash_time = 0.06
	camera.rotation.x = clampf(camera.rotation.x + deg_to_rad(0.45), -1.4, 1.4)
	_message = "Hit." if result != HitPipeline.HitResult.MISSED else "Shot fired."
	_refresh_dead()

func attack() -> void:
	if not _can_act(): return
	if selected == 0:
		controller.pull_trigger()
	else:
		if _cooldown > 0 or not melee.can_afford(_vitals()): return
		melee.pay_cost(_vitals())
		_cooldown = 0.55
		HitPipeline.resolve_hitscan(get_world_3d().direct_space_state, camera.global_position, -camera.global_basis.z, melee, str(player.name), &"crowbar", _exclusions())
		_refresh_dead()

func _can_act() -> bool:
	return ready_to_play and navigation_ready and not get_tree().paused and not transitioning and not extracted and not _vitals().is_dead

func _exclusions() -> Array[RID]:
	return [body.get_rid(), (hurtboxes[player.name] as SKHurtbox).get_rid()]

func travel(destination:int, reposition:bool = true) -> void:
	if transitioning: return
	if destination != sector:
		evac_called = false
		evac_seconds = 0
	transitioning = true
	navigation_ready = false
	controller.release_trigger()
	controller.set_aiming(false)
	body.set_physics_process(false)
	sector = clampi(destination, 0, 1)
	if reposition: player.position = CENTERS[sector] + Vector3(0, 0.1, 10)
	body.position = player.position
	body.velocity = Vector3.ZERO
	await streamer.update_origin(CENTERS[sector])
	_sync_visuals()
	navigation_ready = await _wait_for_navigation()
	body.set_physics_process(navigation_ready and not _vitals().is_dead and not extracted)
	transitioning = false
	if not navigation_ready:
		_message = "Navigation unavailable. Enter to restart or F9 to restore."
		push_error("Zombie sector navigation failed to synchronize")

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
	for puppet:Node in enemy_bodies.values():
		remove_child(puppet)
		puppet.queue_free()
	enemy_bodies.clear()
	_path_timers.clear()
	_sight_queries.clear()
	for enemy in enemies: hurtboxes.erase(enemy.name)
	for i in range(sector * 6, sector * 6 + 6):
		var enemy := enemies[i]
		if enemy.get_node("VitalsComponent").is_dead: continue
		var puppet := CharacterBody3D.new()
		puppet.position = enemy.position
		puppet.collision_layer = 8
		puppet.collision_mask = 1
		var shape := CollisionShape3D.new()
		shape.position.y = 0.9
		shape.shape = CapsuleShape3D.new()
		shape.shape.radius = 0.35
		shape.shape.height = 1.8
		puppet.add_child(shape)
		var agent := NavigationAgent3D.new()
		agent.name = "NavigationAgent3D"
		agent.path_desired_distance = 0.3
		agent.target_desired_distance = 1.1
		puppet.add_child(agent)
		var mesh := MeshInstance3D.new()
		mesh.mesh = CapsuleMesh.new()
		mesh.position.y = 0.9
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("63745b")
		mesh.material_override = material
		puppet.add_child(mesh)
		for x in [-0.36, 0.36]:
			var arm := MeshInstance3D.new()
			arm.mesh = BoxMesh.new()
			arm.mesh.size = Vector3(0.16, 0.18, 0.65)
			arm.position = Vector3(x, 1.15, -0.25)
			arm.material_override = material
			puppet.add_child(arm)
		var ears := PerceptionEars.new()
		ears.world_id = WORLD
		ears.noise_heard.connect(_on_noise_heard.bind(enemy))
		puppet.add_child(ears)
		add_child(puppet)
		puppet.look_at(Vector3(body.position.x, puppet.position.y, body.position.z), Vector3.UP)
		_add_hurtbox(puppet, enemy)
		var exclusions:Array[RID] = [puppet.get_rid(), (hurtboxes[enemy.name] as SKHurtbox).get_rid()]
		var query := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, 1 | 2 | 4 | 8, exclusions)
		query.collide_with_areas = true
		_sight_queries[enemy.name] = query
		enemy_bodies[enemy.name] = puppet
		if not _enemy_timers.has(enemy.name): _enemy_timers[enemy.name] = 1.5
	_sync_markers()

func _refresh_dead() -> void:
	for enemy in enemies:
		if enemy.get_node("VitalsComponent").is_dead and enemy_bodies.has(enemy.name):
			var puppet:Node = enemy_bodies[enemy.name]
			remove_child(puppet)
			puppet.queue_free()
			enemy_bodies.erase(enemy.name)
			hurtboxes.erase(enemy.name)
			_sight_queries.erase(enemy.name)
	_sync_markers()

func _sync_markers() -> void:
	if is_instance_valid(_markers):
		remove_child(_markers)
		_markers.queue_free()
	_markers = Node3D.new()
	add_child(_markers)
	if not samples_collected[sector]: _marker(CENTERS[sector] + Vector3(0, 0.8, -12), Color("58cbd1"), "MEDICAL SAMPLE")
	if not crates[sector]: _marker(CENTERS[sector] + Vector3(-6, 0.6, 9), Color("cbb377"), "SUPPLY CACHE")
	if sector == 0: _marker(CENTERS[0] + Vector3(0, 0.7, 12), Color("79cc88"), "EXTRACTION")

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

func interact() -> bool:
	if not _can_act(): return false
	var pos := body.position
	if sector == 0 and pos.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) < 3 and samples_collected.all(func(v): return v):
		if not wave_started:
			wave_started = true
			# Reuse six stable encounter slots once; no unbounded spawn registry.
			for i in 6:
				enemies[i].get_node("VitalsComponent").set_health(100)
				enemies[i].position = CENTERS[0] + Vector3(-6 + (i % 3) * 6, 0.1, -2 - (i % 2) * 3)
			_sync_visuals()
		evac_called = true
		emit_noise(body.position, 32, &"evacuation")
		_message = "Evacuation called. Stay at the beacon for ten seconds."
		return true
	if not crates[sector] and pos.distance_to(CENTERS[sector] + Vector3(-6, 0.1, 9)) < 3:
		crates[sector] = true
		_inventory().add_ammo(&"rifle_round", 16)
		supplies.medkit += 1
		supplies.antidote += 1
		supplies.lure += 1
		_message = "Cache: 16 rounds, medkit, antidote and noisemaker."
		_sync_markers()
		return true
	if not samples_collected[sector] and pos.distance_to(CENTERS[sector] + Vector3(0, 0.1, -12)) < 3:
		for i in range(sector * 6, sector * 6 + 6):
			if not enemies[i].get_node("VitalsComponent").is_dead:
				_message = "Clear the six infected guarding this sample."
				return false
		samples_collected[sector] = true
		_message = "Medical sample secured. Recover both and return to evacuation."
		_sync_markers()
		return true
	_message = "Approach a cache, medical sample or evacuation beacon."
	return false

func use_supply(kind:String) -> bool:
	if not _can_act() or supplies.get(kind, 0) <= 0: return false
	if kind == "medkit" and _vitals().vitals.health < _vitals().vitals.max_health:
		_vitals().change_health(45)
	elif kind == "antidote" and infection > 0:
		infection = maxf(0, infection - 60)
	else: return false
	supplies[kind] -= 1
	_message = "Used " + kind + "."
	return true

func emit_noise(origin:Vector3, radius:float, kind:StringName = &"") -> void:
	_noise.emit_noise_at(to_global(origin), radius, kind)

func _on_noise_heard(_emitter:AudioEventEmitter, origin:Vector3, _radius:float, _kind:StringName, enemy:SKEntity) -> void:
	if not enemy.get_node("VitalsComponent").is_dead:
		alerts[enemy.name] = 8.0
		last_heard[enemy.name] = to_local(origin)

func throw_lure() -> bool:
	if not _can_act() or supplies.lure <= 0: return false
	var target:Vector3 = body.position - body.global_basis.z * 8
	target.x = clampf(target.x, CENTERS[sector].x - 14, CENTERS[sector].x + 14)
	target.z = clampf(target.z, 2, 30)
	var ray := PhysicsRayQueryParameters3D.create(camera.global_position, Vector3(target.x, camera.global_position.y, target.z), 1)
	var collision := get_world_3d().direct_space_state.intersect_ray(ray)
	if not collision.is_empty(): target = collision.position + collision.normal * 0.5
	target.y = 0.1
	emit_noise(target, 24, &"lure")
	supplies.lure -= 1
	_message = "Noisemaker thrown eight metres ahead."
	return true

func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning: return
	_cooldown = maxf(0, _cooldown - delta)
	_flash_time = maxf(0, _flash_time - delta)
	_flash.visible = _flash_time > 0
	camera.fov = lerpf(78, 55, controller.ads_progress)
	if _can_act():
		_step_hazard(delta)
		if ai_enabled and _can_act(): _step_enemies(delta)
	else:
		controller.release_trigger()
		body.set_physics_process(false)
		if _vitals().is_dead: _message = "YOU DIED — F9 restore / Enter restart"
	_update_hud()

func _step_hazard(delta:float) -> void:
	if not _can_act() or not is_finite(delta) or delta <= 0: return
	if infection > 0:
		infection = minf(100, infection + 0.2 * delta)
		if infection >= 60: _vitals().change_health(-1.5 * delta)
		if infection >= 100: _vitals().set_health(0)
	if not evac_called: return
	if sector != 0 or body.position.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) >= 3:
		evac_called = false
		evac_seconds = 0
		_message = "Evacuation cancelled: return to the beacon and call again."
		return
	evac_seconds = minf(10, evac_seconds + delta)
	if evac_seconds >= 10 and not _vitals().is_dead:
		extracted = true
		controller.reset_transient()
		body.set_physics_process(false)
		_message = "EVACUATED — samples secured. Enter to restart."

func _step_enemies(delta:float) -> void:
	if not _can_act(): return
	var space := get_world_3d().direct_space_state
	for i in range(sector * 6, sector * 6 + 6):
		var enemy := enemies[i]
		if enemy.get_node("VitalsComponent").is_dead or not enemy_bodies.has(enemy.name): continue
		var puppet := enemy_bodies[enemy.name] as CharacterBody3D
		var offset := body.position - puppet.position
		offset.y = 0
		var muzzle := puppet.global_position + Vector3(0, 1.3, 0)
		var ray:PhysicsRayQueryParameters3D = _sight_queries[enemy.name]
		var sight:bool = false
		if offset.length_squared() <= 18 * 18:
			ray.from = muzzle
			ray.to = camera.global_position
			var collision := space.intersect_ray(ray)
			sight = not collision.is_empty() and (collision.collider == body or collision.collider == hurtboxes[player.name])
		alerts[enemy.name] = maxf(0, alerts.get(enemy.name, 0.0) - delta)
		if sight:
			alerts[enemy.name] = 8.0
			last_heard[enemy.name] = body.position
		_enemy_timers[enemy.name] = maxf(0, _enemy_timers.get(enemy.name, 0) - delta)
		puppet.velocity = Vector3(0, -2, 0)
		if alerts[enemy.name] > 0 and last_heard.has(enemy.name):
			var agent := puppet.get_node("NavigationAgent3D") as NavigationAgent3D
			_path_timers[enemy.name] = maxf(0, _path_timers.get(enemy.name, 0.0) - delta)
			if _path_timers[enemy.name] <= 0:
				if agent.target_position != last_heard[enemy.name]: agent.target_position = last_heard[enemy.name]
				_path_timers[enemy.name] = 0.35
			var pursuit:Vector3 = agent.get_next_path_position() - puppet.position
			pursuit.y = 0
			if not agent.is_navigation_finished() and pursuit.length() > 0.05: puppet.velocity += pursuit.normalized() * 2.1
		puppet.move_and_slide()
		enemy.position = puppet.position
		if not sight or offset.length_squared() > 1.8 * 1.8 or _enemy_timers[enemy.name] > 0: continue
		_enemy_timers[enemy.name] = 1.2
		var health_before:float = _vitals().vitals.health
		HitPipeline.resolve_hitscan(space, muzzle, camera.global_position - muzzle, bite, str(enemy.name), &"bite", ray.exclude)
		if _vitals().vitals.health < health_before: infection = minf(100, infection + 12)

func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play: return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F5: save_run()
			KEY_F9: load_run()
			KEY_ENTER: restart()
			KEY_ESCAPE:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				controller.release_trigger()
				controller.set_aiming(false)
		if not _can_act(): return
		match event.physical_keycode:
			KEY_1: select_weapon(0)
			KEY_2: select_weapon(1)
			KEY_R: player.get_node("WeaponComponent").start_reload()
			KEY_E: interact()
			KEY_H: use_supply("medkit")
			KEY_J: use_supply("antidote")
			KEY_G: throw_lure()
			KEY_TAB: travel(1 - sector)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not event.pressed: controller.release_trigger()
			elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else: attack()
		if event.button_index == MOUSE_BUTTON_RIGHT:
			controller.set_aiming(event.pressed and _can_act() and selected == 0)

func save_run() -> bool:
	if transitioning: return false
	player.position = body.position
	var success := SaveSystem.save(save_slot)
	_message = "Last Light run saved." if success else "Save failed. The previous slot is preserved."
	return success

func load_run() -> bool:
	var success := SaveSystem.load_slot(save_slot) if not transitioning else false
	if not success: _message = "No valid Last Light save could be restored."
	return success

func save() -> Dictionary:
	var hearing:Dictionary = {}
	for enemy in enemies:
		if not last_heard.has(enemy.name): continue
		var pos:Vector3 = last_heard[enemy.name]
		hearing[str(enemy.name)] = {"seconds": alerts.get(enemy.name, 0.0), "position": [pos.x, pos.y, pos.z]}
	return {"sector": sector, "selected": selected, "samples_collected": samples_collected.duplicate(), "crates": crates.duplicate(),
		"supplies": supplies.duplicate(), "infection": infection, "extracted": extracted,
		"evac_called": evac_called, "evac_seconds": evac_seconds, "wave_started": wave_started, "hearing": hearing,
		"bite_cooldowns": _enemy_timers.duplicate(),
		"yaw": body.rotation.y, "pitch": camera.rotation.x}

func load_data(data:Dictionary) -> void:
	sector = clampi(int(data.get("sector", 0)), 0, 1)
	var saved_cells:Variant = data.get("samples_collected", [])
	var saved_crates:Variant = data.get("crates", [])
	for i in 2:
		samples_collected[i] = bool(saved_cells[i]) if saved_cells is Array and saved_cells.size() > i else false
		crates[i] = bool(saved_crates[i]) if saved_crates is Array and saved_crates.size() > i else false
	# JSON snapshots deserialize numeric values as floats. Keep item counters
	# canonical so gameplay, snapshot comparisons and subsequent saves agree.
	var saved_supplies:Variant = data.get("supplies", {})
	if not saved_supplies is Dictionary: saved_supplies = {}
	supplies = {"medkit": maxi(0, int(saved_supplies.get("medkit", 2))), "antidote": maxi(0, int(saved_supplies.get("antidote", 1))), "lure": maxi(0, int(saved_supplies.get("lure", 3)))}
	infection = clampf(float(data.get("infection", 0)), 0, 100)
	if not is_finite(infection): infection = 0
	extracted = bool(data.get("extracted", false))
	wave_started = bool(data.get("wave_started", false))
	var weapon := player.get_node("WeaponComponent") as WeaponComponent
	weapon.equipped = rifle
	weapon.try_restore_equipped()
	evac_seconds = clampf(float(data.get("evac_seconds", 0)), 0, 10)
	if not is_finite(evac_seconds): evac_seconds = 0
	evac_called = bool(data.get("evac_called", false)) and samples_collected.all(func(v): return v)
	alerts.clear()
	last_heard.clear()
	_enemy_timers.clear()
	var cooldowns:Variant = data.get("bite_cooldowns", {})
	if cooldowns is Dictionary:
		for enemy in enemies:
			var seconds:float = float(cooldowns.get(str(enemy.name), 1.5))
			_enemy_timers[enemy.name] = clampf(seconds, 0, 1.5) if is_finite(seconds) else 1.5
	var hearing:Variant = data.get("hearing", {})
	if hearing is Dictionary:
		for enemy in enemies:
			var entry:Variant = hearing.get(str(enemy.name), {})
			if not entry is Dictionary: continue
			var pos:Variant = entry.get("position", [])
			if not pos is Array or pos.size() != 3: continue
			var point := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
			var seconds:float = float(entry.get("seconds", 0))
			if not point.is_finite() or not is_finite(seconds): continue
			last_heard[enemy.name] = point
			alerts[enemy.name] = clampf(seconds, 0, 8)
	controller.release_trigger()
	controller.set_aiming(false)
	controller.recoil_accumulated = 0
	controller.ads_progress = 0
	select_weapon(int(data.get("selected", 0)))
	body.rotation.y = float(data.get("yaw", 0))
	camera.rotation.x = float(data.get("pitch", 0))
	_cooldown = 0
	_message = "EVACUATED — samples secured. Enter to restart." if extracted else "Run restored. Recover both medical samples and evacuate."
	travel(sector, false)

func reset_data() -> void:
	load_data({})

func restart() -> void:
	if not transitioning: SaveSystem.restore_snapshot(_baseline.duplicate(true))

func _make_lighting() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("283d3d")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("a1b9b0")
	world.environment.ambient_light_energy = 0.65
	world.environment.fog_enabled = true
	world.environment.fog_light_color = Color("566962")
	world.environment.fog_density = 0.009
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -25, 0)
	sun.light_color = Color("d1e4ce")
	sun.light_energy = 1.1
	add_child(sun)

func _make_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var panel := ColorRect.new()
	panel.color = Color(0.04, 0.06, 0.05, 0.88)
	panel.position = Vector2(20, 20)
	panel.size = Vector2(880, 202)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(panel)
	_hud = Label.new()
	_hud.position = Vector2(36, 30)
	_hud.add_theme_font_size_override("font_size", 18)
	canvas.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(36, 236)
	_status.add_theme_color_override("font_color", Color("efcc87"))
	canvas.add_child(_status)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	canvas.add_child(crosshair)

func _update_hud() -> void:
	var weapon := player.get_node("WeaponComponent") as WeaponComponent
	var alive:int = 0
	for i in range(sector * 6, sector * 6 + 6):
		if not enemies[i].get_node("VitalsComponent").is_dead: alive += 1
	_hud.text = "LAST LIGHT / %s / SAMPLES %d OF 2 / INFECTED %d\nHP %d   Stamina %d   Infection %d%%   Evac %.1f / 10s\n%s   Ammo %d / %d   Medkits %d / Antidotes %d / Noisemakers %d\nLMB fire  RMB aim  R reload  1 rifle  2 crowbar  E interact\nH heal  J antidote  G throw noisemaker  Tab travel  F5/F9 save/load  Esc pause" % [
		["QUARANTINE BLOCK", "FIELD CLINIC"][sector], int(samples_collected[0]) + int(samples_collected[1]), alive,
		_vitals().vitals.health, _vitals().vitals.moxie, infection, evac_seconds,
		"RELOADING" if weapon._state == WeaponComponent.WeaponState.RELOADING else ("CARBINE" if selected == 0 else "CROWBAR"),
		weapon.get_ready_ammo(), weapon.get_reserve_ammo(), supplies.medkit, supplies.antidote, supplies.lure]
	_status.text = _message

func _exit_tree() -> void:
	if is_instance_valid(body) and GameInfo.world_origin == body: GameInfo.world_origin = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what:int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and ready_to_play and is_instance_valid(pause_menu):
		pause_menu.open()

func _actor(id:String, pos:Vector3) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = &"outbreak_actor"
	actor.world = "last_light"
	actor.position = pos
	var vitals := VitalsComponent.new()
	vitals.moxie_recharge_rate = 8
	vitals.will_recharge_rate = 5
	for component in [vitals, DamageableComponent.new(), InventoryComponent.new(), WeaponComponent.new(), CombatantComponent.new(), DamagePolicy.new()]:
		actor.add_child(component)
	manager._add_entity_raw(actor)
	return actor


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
	add_child(body)
	body._entity = player
	body._vitals = player.get_node("VitalsComponent")
	body.update_position.connect(func(pos): player.position = pos)
	GameInfo.world_origin = body
	_add_hurtbox(body, player)
	_make_gun()

func _make_gun() -> void:
	_weapon_visual = Node3D.new()
	_weapon_visual.position = Vector3(0.3, -0.28, -0.55)
	camera.add_child(_weapon_visual)
	for part in [
		[Vector3.ZERO, Vector3(0.13, 0.16, 0.5), Color("454a45")],
		[Vector3(0, 0.02, -0.38), Vector3(0.06, 0.06, 0.4), Color("222b2a")],
		[Vector3(0, -0.15, 0.03), Vector3(0.09, 0.22, 0.12), Color("393c33")],
		[Vector3(0, -0.05, 0.32), Vector3(0.12, 0.2, 0.22), Color("856849")]]:
		var mesh := MeshInstance3D.new()
		mesh.position = part[0]
		mesh.mesh = BoxMesh.new()
		mesh.mesh.size = part[1]
		var material := StandardMaterial3D.new()
		material.albedo_color = part[2]
		mesh.material_override = material
		_weapon_visual.add_child(mesh)
	_flash = OmniLight3D.new()
	_flash.position = Vector3(0, 0.02, -0.6)
	_flash.light_color = Color("ffd395")
	_flash.light_energy = 4
	_flash.omni_range = 5
	_flash.visible = false
	_weapon_visual.add_child(_flash)
	_crowbar_visual = MeshInstance3D.new()
	_crowbar_visual.mesh = CylinderMesh.new()
	_crowbar_visual.mesh.top_radius = 0.025
	_crowbar_visual.mesh.bottom_radius = 0.035
	_crowbar_visual.mesh.height = 0.7
	_crowbar_visual.position = Vector3(0.4, -0.25, -0.6)
	_crowbar_visual.rotation.z = -0.3
	_crowbar_visual.visible = false
	camera.add_child(_crowbar_visual)
