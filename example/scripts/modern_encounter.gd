extends Node3D
## Clear Line: modern item-backed loadouts and civilian-protection objectives.

const Protection := preload("res://scripts/modern_damage.gd")
const PauseMenu := preload("res://scripts/encounter_pause_menu.gd")
const CENTERS := [Vector3(16, 0, 16), Vector3(112, 0, 16)]
const GUN_ITEMS := [&"modern_carbine", &"modern_sidearm"]
@export var save_slot:String = "clear_line"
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
var civilian:SKEntity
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
var rescued:bool = false
var extracted:bool = false
var mission_failed:bool = false
var supplies:Dictionary = {"medkit": 2, "plate": 1}
var stations:Array[bool] = [false, false]
var hurtboxes:Dictionary = {}
var enemy_bodies:Dictionary = {}
var civilian_body:CharacterBody3D
var _civilian_label:Label3D
var pause_menu:Control
var _baseline:Dictionary
var _enemy_timers:Dictionary = {}
var _hud:Label
var _status:Label
var _markers:Node3D
var _gun_models:Array[Node3D] = []
var _flash:OmniLight3D
var _flash_time:float = 0
var _message:String = "Recover the annex intel, rescue the civilian, then escort them to extraction."

func _ready() -> void:
	name = "ClearLine"
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	manager = SKEntityManager.new()
	add_child(manager)
	GameInfo.world = &"clear_line"
	GameInfo.is_loading = false
	_make_weapons()
	player = _actor("modern_player", CENTERS[0] + Vector3(0, 0.1, 10), 75)
	_inventory().add_ammo(&"556", 60)
	_inventory().add_ammo(&"9mm", 36)
	_weapon_item(GUN_ITEMS[0], rifle)
	_weapon_item(GUN_ITEMS[1], pistol)
	# Initialize each new item's loaded state once. Later swaps preserve it.
	_weapon().equip_from_item(GUN_ITEMS[1])
	_weapon().equip_from_item(GUN_ITEMS[0])
	for i in 4:
		var guard := _actor("modern_guard_%d" % i, CENTERS[i / 2] + Vector3(-2 if i % 2 == 0 else 2, 0.1, -7 - i % 2 * 3), 15)
		guard.get_node("InventoryComponent").add_ammo(&"556", 30)
		guard.get_node("WeaponComponent").equip_weapon(guard_rifle)
		enemies.append(guard)
	civilian = _actor("modern_civilian", CENTERS[1] + Vector3(-1, 0.1, -4), 0)
	civilian.get_node("VitalsComponent").dies.connect(_civilian_died)
	_make_player_body()
	controller = WeaponController.new()
	controller.setup(_weapon())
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
	pause_menu.title_text = "CLEAR LINE"
	pause_menu.encounter = self
	pause_menu.pause_changed.connect(func(_paused): controller.reset_transient(); body.velocity = Vector3.ZERO)
	canvas.add_child(pause_menu)
	streamer = CellStreamer.new()
	add_child(streamer)
	var world := WorldspaceDefinition.new()
	world.id = &"clear_line"
	world.cell_size = 32
	world.active_radius = 0
	world.preload_radius = 0
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("modern_%d" % i)
		cell.grid_position = Vector2i(i * 3, 0)
		cell.scene_path = "res://modern_cell.tscn"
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
	rifle = _definition(&"modern_carbine", &"556", 30, 29)
	rifle.display_name = "Patrol carbine"
	rifle.fire_mode = WeaponDefinition.FireMode.FULL_AUTO
	rifle.shot_interval = 0.09
	rifle.spread = 1.3
	rifle.ads_spread = 0.12
	rifle.recoil = 0.18
	rifle.burst_count = 3
	pistol = _definition(&"modern_sidearm", &"9mm", 17, 24)
	pistol.display_name = "Service pistol"
	pistol.shot_interval = 0.2
	pistol.reload_time = 1.1
	pistol.recoil = 0.25
	guard_rifle = _definition(&"modern_guard_carbine", &"556", 8, 10)
	guard_rifle.shot_interval = 1.2

func _definition(id:StringName, ammo:StringName, magazine:int, damage:float) -> WeaponDefinition:
	var definition := WeaponDefinition.new()
	definition.id = id
	definition.ammo_type = ammo
	definition.magazine_size = magazine
	definition.equip_time = 0
	definition.reload_time = 1.7
	definition.condition_wear_per_shot = 0.04
	definition.attack_action = CombatAction.new()
	definition.attack_action.id = id
	definition.attack_action.action_type = CombatAction.ActionType.RANGED
	definition.attack_action.hitscan_range = 70
	definition.attack_action.crit_chance = 0
	definition.attack_action.base_damage.assign({&"ballistic": damage})
	return definition

func _actor(id:String, position_in_world:Vector3, armor:float) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = &"modern_actor"
	actor.world = "clear_line"
	actor.position = position_in_world
	var protection := Protection.new()
	protection.max_armor = armor
	for component in [VitalsComponent.new(), DamageableComponent.new(), InventoryComponent.new(), WeaponComponent.new(), CombatantComponent.new(), protection]: actor.add_child(component)
	manager._add_entity_raw(actor)
	return actor

func _weapon_item(id:StringName, definition:WeaponDefinition) -> void:
	var item := SKEntity.new()
	item.name = id
	item.form_id = id
	item.world = "clear_line"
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
func _can_act() -> bool: return ready_to_play and not get_tree().paused and not transitioning and not extracted and not mission_failed and not _vitals().is_dead

func select_weapon(index:int) -> void:
	if is_instance_valid(controller): controller.reset_transient()
	var next := clampi(index, 0, 1)
	if not _weapon().equip_from_item(GUN_ITEMS[next]): return
	selected = next
	for i in _gun_models.size(): _gun_models[i].visible = i == selected

func toggle_fire_mode() -> void:
	if not _can_act() or selected != 0: return
	controller.reset_transient()
	rifle.fire_mode = WeaponDefinition.FireMode.BURST if rifle.fire_mode == WeaponDefinition.FireMode.FULL_AUTO else WeaponDefinition.FireMode.FULL_AUTO
	_message = "Carbine: " + ("three-round burst" if rifle.fire_mode == WeaponDefinition.FireMode.BURST else "automatic")

func attack() -> void:
	if _can_act(): controller.pull_trigger()

func _on_shot(_action:CombatAction) -> void:
	var result := controller.resolve_shot(get_world_3d().direct_space_state, camera.global_position, -camera.global_basis.z, _exclusions())
	_flash_time = 0.05
	camera.rotation.x = clampf(camera.rotation.x + deg_to_rad(0.25), -1.4, 1.4)
	if not mission_failed: _message = "Hit." if result != HitPipeline.HitResult.MISSED else "Shot fired."
	_refresh_dead()

func _civilian_died() -> void:
	mission_failed = true
	if is_instance_valid(controller): controller.reset_transient()
	_message = "MISSION FAILED — civilian killed. F9 restore / Enter restart."

func travel(destination:int, reposition:bool = true) -> void:
	if transitioning: return
	transitioning = true
	controller.reset_transient()
	body.set_physics_process(false)
	sector = clampi(destination, 0, 1)
	if reposition:
		player.position = CENTERS[sector] + Vector3(0, 0.1, 10)
		if rescued and not civilian.get_node("VitalsComponent").is_dead: civilian.position = CENTERS[sector] + Vector3(-1, 0.1, 8)
	body.position = player.position
	body.velocity = Vector3.ZERO
	await streamer.update_origin(CENTERS[sector])
	_sync_visuals()
	await get_tree().physics_frame
	body.set_physics_process(not _vitals().is_dead and not mission_failed and not extracted)
	transitioning = false

func _sync_visuals() -> void:
	for node:Node in enemy_bodies.values(): remove_child(node); node.queue_free()
	enemy_bodies.clear()
	if is_instance_valid(civilian_body): remove_child(civilian_body); civilian_body.queue_free()
	civilian_body = null
	for actor in enemies + [civilian]: hurtboxes.erase(actor.name)
	for i in range(sector * 2, sector * 2 + 2):
		var guard := enemies[i]
		if guard.get_node("VitalsComponent").is_dead: continue
		var puppet := _person(guard, Color("535d62"), true)
		enemy_bodies[guard.name] = puppet
		_enemy_timers[guard.name] = 1.5 + randf_range(0.0, 0.6)
	if not civilian.get_node("VitalsComponent").is_dead and (sector == 1 or rescued): civilian_body = _person(civilian, Color("529fc2"), false)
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
	_box_visual(puppet, Vector3(0, 1.1, 0), Vector3(0.55, 0.65, 0.35), color)
	_box_visual(puppet, Vector3(0, 1.65, 0), Vector3(0.33, 0.33, 0.33), Color("bda389"))
	for x in [-0.16, 0.16]: _box_visual(puppet, Vector3(x, 0.45, 0), Vector3(0.22, 0.7, 0.25), Color("394754"))
	if armed: _box_visual(puppet, Vector3(0.22, 1.2, -0.4), Vector3(0.12, 0.15, 0.7), Color("202c32"))
	else:
		_civilian_label = Label3D.new()
		_civilian_label.text = "CIVILIAN / FOLLOWING" if rescued else "CIVILIAN / E TO RESCUE"
		_civilian_label.position.y = 2.2
		_civilian_label.font_size = 32
		_civilian_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		puppet.add_child(_civilian_label)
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
	if civilian.get_node("VitalsComponent").is_dead and is_instance_valid(civilian_body):
		remove_child(civilian_body)
		civilian_body.queue_free()
		civilian_body = null
		_civilian_died()
	_sync_markers()

func _sync_markers() -> void:
	if is_instance_valid(_markers): remove_child(_markers); _markers.queue_free()
	_markers = Node3D.new()
	add_child(_markers)
	if not stations[sector]: _marker(CENTERS[sector] + Vector3(-6, 0.6, 9), Color("67b2c2"), "AID STATION")
	if sector == 1 and not intel: _marker(CENTERS[1] + Vector3(0, 1.4, -12), Color("80cde2"), "SECURE INTEL / E")
	if sector == 0: _marker(CENTERS[0] + Vector3(0, 0.6, 12), Color("74cba0"), "ESCORT EXTRACTION")

func interact() -> bool:
	if not _can_act(): return false
	var pos := body.position
	if sector == 0 and pos.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) < 3:
		if intel and rescued and is_instance_valid(civilian_body) and civilian.position.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) < 4:
			extracted = true
			controller.reset_transient()
			body.set_physics_process(false)
			_message = "MISSION COMPLETE — intel secured; civilian extracted. Enter to restart."
			return true
		_message = "Bring the intel and the living civilian to extraction. Wait for the escort to catch up."
		return false
	if not stations[sector] and pos.distance_to(CENTERS[sector] + Vector3(-6, 0.1, 9)) < 3:
		stations[sector] = true
		_inventory().add_ammo(&"556", 24)
		_inventory().add_ammo(&"9mm", 12)
		supplies.medkit += 1
		supplies.plate += 1
		_message = "Aid station: ammunition, bandage and armor plate."
		_sync_markers()
		return true
	if sector == 1:
		var clear:bool = enemies[2].get_node("VitalsComponent").is_dead and enemies[3].get_node("VitalsComponent").is_dead
		if not rescued and pos.distance_to(civilian.position) < 3:
			if not clear: _message = "Clear the annex guards before moving the civilian."; return false
			rescued = true
			if is_instance_valid(_civilian_label): _civilian_label.text = "CIVILIAN / FOLLOWING"
			_message = "Civilian following. Move slowly and keep them safe."
			return true
		if not intel and pos.distance_to(CENTERS[1] + Vector3(0, 0.1, -12)) < 3:
			if not clear: _message = "Clear the annex guards before securing intel."; return false
			intel = true
			_message = "Intel secured. Escort the civilian to the street extraction point."
			_sync_markers()
			return true
	_message = "Approach the civilian, intel terminal, aid station or extraction point."
	return false

func use_supply(kind:String) -> bool:
	if not _can_act() or supplies.get(kind, 0) <= 0: return false
	if kind == "medkit" and _vitals().vitals.health < _vitals().vitals.max_health: _vitals().change_health(40)
	elif kind == "plate" and player.get_node("ModernProtection").repair_plate(50): pass
	else: return false
	supplies[kind] -= 1
	_message = "Used " + kind + "."
	return true

func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning: return
	_flash_time = maxf(0, _flash_time - delta)
	_flash.visible = _flash_time > 0
	camera.fov = lerpf(78, 52, controller.ads_progress)
	if _can_act():
		if ai_enabled: _step_enemies(delta)
		_step_civilian()
	else:
		controller.reset_transient()
		body.set_physics_process(false)
		if _vitals().is_dead: _message = "OPERATOR DOWN — F9 restore / Enter restart."
	_update_hud()

func _step_civilian() -> void:
	if not rescued or not is_instance_valid(civilian_body) or civilian.get_node("VitalsComponent").is_dead: return
	var offset := body.position - civilian_body.position
	offset.y = 0
	civilian_body.velocity = offset.normalized() * 2.8 if offset.length() > 2.1 else Vector3.ZERO
	civilian_body.velocity.y = -2
	civilian_body.move_and_slide()
	civilian.position = civilian_body.position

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
		if not sight or offset.length() > 13: puppet.velocity = offset.normalized() * 1.6
		elif offset.length() < 6: puppet.velocity = -offset.normalized() * 1.2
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
			KEY_B: toggle_fire_mode()
			KEY_E: interact()
			KEY_H: use_supply("medkit")
			KEY_J: use_supply("plate")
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
	_message = "Clear Line run saved." if success else "Save failed; previous slot preserved."
	return success

func load_run() -> bool:
	var success := SaveSystem.load_slot(save_slot) if not transitioning else false
	if not success: _message = "No valid Clear Line save could be restored."
	return success

func save() -> Dictionary:
	return {"sector": sector, "selected": selected, "intel": intel, "rescued": rescued, "extracted": extracted,
		"failed": mission_failed, "stations": stations.duplicate(), "supplies": supplies.duplicate(), "mode": int(rifle.fire_mode),
		"yaw": body.rotation.y, "pitch": camera.rotation.x}

func load_data(data:Dictionary) -> void:
	sector = clampi(int(data.get("sector", 0)), 0, 1)
	intel = bool(data.get("intel", false))
	rescued = bool(data.get("rescued", false))
	extracted = bool(data.get("extracted", false))
	mission_failed = bool(data.get("failed", false)) or civilian.get_node("VitalsComponent").is_dead
	var saved_stations:Variant = data.get("stations", [])
	for i in 2: stations[i] = bool(saved_stations[i]) if saved_stations is Array and saved_stations.size() > i else false
	var saved_supplies:Variant = data.get("supplies", {})
	if not saved_supplies is Dictionary: saved_supplies = {}
	supplies = {"medkit": maxi(0, int(saved_supplies.get("medkit", 2))), "plate": maxi(0, int(saved_supplies.get("plate", 1)))}
	rifle.fire_mode = WeaponDefinition.FireMode.BURST if int(data.get("mode", 2)) == 3 else WeaponDefinition.FireMode.FULL_AUTO
	for guard in enemies:
		guard.get_node("WeaponComponent").equipped = guard_rifle
		guard.get_node("WeaponComponent").try_restore_equipped()
	_weapon().try_restore_equipped()
	select_weapon(int(data.get("selected", 0)))
	body.rotation.y = float(data.get("yaw", 0))
	camera.rotation.x = float(data.get("pitch", 0))
	_message = "Civilian lost — F9 restore / Enter restart." if mission_failed else ("MISSION COMPLETE — Enter to restart." if extracted else "Run restored. Recover intel and escort the civilian.")
	travel(sector, false)

func reset_data() -> void: load_data({})
func restart() -> void:
	if not transitioning: SaveSystem.restore_snapshot(_baseline.duplicate(true))

func _make_lighting() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("8ea8ba")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("c1d1da")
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
	_hud.text = "CLEAR LINE / %s / INTEL %s / CIVILIAN %s\nHP %d   Armor %d   %s   Ammo %d / %d\nBandages %d / Plates %d   Fire mode: %s\nLMB fire  RMB aim  R reload  B auto/burst  1 carbine  2 pistol\nE interact  H bandage  J armor plate  Tab travel  F5/F9 save/load  Esc pause" % [
		["SERVICE STREET", "RECORDS ANNEX"][sector], "SECURED" if intel else "PENDING", "LOST" if mission_failed else ("ESCORTING" if rescued else "WAITING"),
		_vitals().vitals.health, player.get_node("ModernProtection").armor, "CARBINE" if selected == 0 else "SIDEARM",
		_weapon().get_ready_ammo(), _weapon().get_reserve_ammo(), supplies.medkit, supplies.plate,
		"RELOADING" if _weapon()._state == WeaponComponent.WeaponState.RELOADING else ("SEMI" if selected == 1 else ("BURST" if rifle.fire_mode == WeaponDefinition.FireMode.BURST else "AUTO"))]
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
	_flash = OmniLight3D.new()
	_flash.position = Vector3(0.3, -0.2, -1.1)
	_flash.light_color = Color("ffdc9b")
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
