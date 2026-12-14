extends Node3D
## The First Row. Game policy lives here, outside the reusable addon.

const Arsenal := preload("res://scripts/aeternum/arsenal.gd")
const Ridge := preload("res://scripts/aeternum/cedar_ridge.gd")
const HUD := preload("res://scripts/aeternum/hud.gd")
const OpeningConversation := preload("res://scripts/aeternum/opening_conversation.gd")
const SurveyMap := preload("res://scripts/aeternum/survey_map.gd")
const WristPDA := preload("res://scripts/aeternum/wrist_pda.gd")
const DamagePolicy := preload("res://scripts/zombie_damage.gd")
const WORLD := &"cedar_ridge"
const TALK := &"olivia_first_row"
const SLOT := "aeternum_blues_first_row"

@export var save_slot := SLOT
var _noise:AudioEventEmitter
var ai_enabled := true
var ready_to_play := false
var ridge:Node3D
var body:FPSPlayerPuppet
var camera:Camera3D
var player:SKEntity
var manager:SKEntityManager
var maps:SKMapManager
var menus:SKUIService
var conversation_camera:SKDialogueCamera
var pda:Control
var olivia:Node3D
var enemies:Array[SKEntity] = []
var husks:Array[CharacterBody3D] = []
var _olivia_animation:AnimationPlayer
var _husk_models:Array[Node3D] = []
var husk_presentations:Array[SKActorPresentation] = []
var _emergence:Array[Tween] = []
var briefed := false
var olivia_agreed := false
var gps := false
var well_ready := false
var planted := false
var selected := 0
var _blade_time := 0.0
var _bite_time:Array[float] = [0, 0]
var _hit_time:Array[float] = [0, 0]
var _message := ""
var _hud:HUD
var _baseline:Dictionary
var _held_gear:Node3D
var _weapon_models:Array[Node3D] = []
var _weapon_motion:Tween
var _fire_sound:AudioStreamPlayer
var _gun_pickups:Dictionary[int, Node3D] = {}
var _guns:Dictionary[int, WeaponComponent] = {}
var _strike := CombatAction.new()


func _ready() -> void:
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	GameInfo.world = WORLD
	GameInfo.is_loading = false
	_noise = AudioEventEmitter.new()
	_noise.world_id = WORLD
	add_child(_noise)
	ridge = Ridge.new()
	add_child(ridge)
	manager = SKEntityManager.new()
	add_child(manager)
	player = _make_actor(&"aeternum_player", Ridge.START)
	player.add_child(InventoryComponent.new())
	_prepare_weapons()
	if DisplayServer.get_name() != "headless":
		_fire_sound = AudioStreamPlayer.new()
		_fire_sound.volume_db = -12
		add_child(_fire_sound)
	_make_player()
	_make_gun_pickups()
	_make_cast()
	if "--expect-nashville-art" in OS.get_cmdline_user_args():
		var grouped := get_tree().get_nodes_in_group(&"aeternum_imported_art")
		for id in ["farmhouse", "barn", "silo", "crate", "wheat", "tree_1", "tree_2", "tree_6", "tree_9", "tile_wall", "tile_door", "deck", "solar_well", "rifle", "pistol", "shotgun",
			"wrist_terminal", "grip_hand", "olivia", "soil_husk", "husk_mound", "disturbed_soil"]:
			if not grouped.any(func(model:Node): return model.name == id):
				push_error("Expected Nashville model was not placed: " + id)
		print("NASHVILLE ART: ready")
	_make_ui()
	_register_dialogue()
	maps.discover(WORLD, &"bunker")
	_baseline = {"schema_version": SaveSystem.SAVE_SCHEMA_VERSION, "entity_data": {}, "game_info": {},
		"other_data": {String(name): save(), String(maps.name): maps.save()}, "removed_entities": []}
	for actor:SKEntity in manager.entities.values():
		_baseline.entity_data[String(actor.name)] = actor.save()
	for info in get_tree().get_nodes_in_group("savegame_gameinfo"):
		_baseline.game_info[String(info.name)] = info.save()
	_baseline = _baseline.duplicate(true)
	ready_to_play = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _make_actor(id:StringName, point:Vector3) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = id
	actor.world = String(WORLD)
	actor.position = point
	var vitals := VitalsComponent.new()
	vitals.moxie_recharge_rate = 10
	actor.add_child(vitals)
	actor.add_child(DamageableComponent.new())
	actor.add_child(CombatantComponent.new())
	actor.add_child(DamagePolicy.new())
	manager._add_entity_raw(actor)
	return actor


func _prepare_weapons() -> void:
	_guns = {
		Arsenal.RIFLE: Arsenal.make_gun(&"WeaponComponent", Arsenal.RIFLE, &"rifle_round", 5, 1.5, 0.32, 45, 52),
		Arsenal.PISTOL: Arsenal.make_gun(&"SidearmWeapon", Arsenal.PISTOL, &"sidearm_round", 6, 1.18, 0.23, 29, 36),
		Arsenal.SHOTGUN: Arsenal.make_gun(&"ShotgunWeapon", Arsenal.SHOTGUN, &"shotgun_shell", 1, 2.05, 0.69, 16, 25)
	}
	for gun:WeaponComponent in _guns.values():
		player.add_child(gun)
	_strike.hitscan_range = 2.8
	_strike.crit_chance = 0
	_strike.stamina_cost = 16
	_strike.base_damage.assign({&"sharp": 36.0})
	inventory().add_ammo(&"rifle_round", 10)


func inventory() -> InventoryComponent:
	return player.get_node("InventoryComponent") as InventoryComponent


func gun_in_slot(index:int) -> WeaponComponent:
	return _guns.get(index)


func weapon() -> WeaponComponent:
	return _guns.get(selected, _guns[Arsenal.RIFLE])


func carries_weapon(index:int) -> bool:
	return not _gun_pickups.has(index) or not _gun_pickups[index].visible


func _pickup_slot() -> int:
	for index:int in _gun_pickups:
		var pickup := _gun_pickups[index]
		if pickup.visible and _near(pickup.position, 1.6):
			return index
	return -1


func _make_gun_pickups() -> void:
	var locations := {Arsenal.PISTOL: Ridge.SIDEARM, Arsenal.SHOTGUN: Ridge.SHOTGUN}
	for index:int in locations:
		var pickup := Node3D.new()
		pickup.position = locations[index]
		add_child(pickup)
		ridge.box(pickup, Vector3.UP * 0.18, Vector3(0.96, 0.36, 0.52), Color("#685742"))
		_make_gun_model(pickup, index, Vector3(0, 0.365, 0))
		_gun_pickups[index] = pickup


func _make_gun_model(parent:Node3D, index:int, point:Vector3, yaw:float = 0.0) -> void:
	var extents := Vector3(0.68, 0.20, 0.10) if index == Arsenal.PISTOL else Vector3(1.05, 0.22, 0.16)
	if not ridge._art.place(Arsenal.MODEL_IDS[index], parent, point, extents, yaw):
		var frame := Node3D.new()
		frame.position = point
		frame.rotation.y = yaw
		parent.add_child(frame)
		ridge.box(frame, Vector3(0, 0.10, 0), Vector3(extents.x * 0.83, 0.07, 0.084), Color("#343637"))
		ridge.box(frame, Vector3(-extents.x * 0.21, 0.049, 0), Vector3(0.11, 0.10, 0.068), Color("#65503b"))


func _vitals(actor:SKEntity) -> VitalsComponent:
	return actor.get_node("VitalsComponent") as VitalsComponent


func _capsule(radius:float, height:float) -> CollisionShape3D:
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = height
	collider.shape = shape
	collider.position.y = height * 0.5
	return collider


func _make_player() -> void:
	body = FPSPlayerPuppet.new()
	body.name = "Explorer"
	body.position = Ridge.START
	body.collision_layer = 2
	body.collision_mask = 1 | 8
	var standing := _capsule(0.35, 1.8)
	standing.name = "StandingCollisionShape"
	body.add_child(standing)
	var crouched := _capsule(0.35, 0.9)
	crouched.name = "CrouchingCollisionShape"
	crouched.disabled = true
	body.add_child(crouched)
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.position.y = 1.55
	camera.current = true
	body.add_child(camera)
	add_child(body)
	body._entity = player
	body._vitals = _vitals(player)
	body.update_position.connect(func(point:Vector3): player.position = point)
	GameInfo.world_origin = body
	_held_gear = Node3D.new()
	camera.add_child(_held_gear)
	for index in Arsenal.NAMES.size():
		var view := Node3D.new()
		_held_gear.add_child(view)
		_weapon_models.append(view)
		if index == Arsenal.HATCHET:
			var handle:MeshInstance3D = ridge.box(view, Vector3(0.39, -0.28, -0.62), Vector3(0.08, 0.48, 0.11), Color("#78624e"))
			ridge.box(handle, Vector3(-0.07, 0.21, 0), Vector3(0.22, 0.12, 0.1), Color("#6f7a72"))
		else:
			var offset := Vector3(0.29, -0.34, -0.63) if index == Arsenal.PISTOL else Vector3(0.35, -0.33, -0.66)
			var facing := -PI * 0.51 if index == Arsenal.PISTOL else PI * 0.49
			_make_gun_model(view, index, offset, facing)
		var grip := Vector3(0.35, -0.34, -0.40)
		if index == Arsenal.PISTOL:
			grip = Vector3(0.29, -0.405, -0.40)
		ridge._art.place("grip_hand", view, grip, Vector3(0.14, 0.17, 0.42), -0.19)
		view.visible = index == selected
	ridge._art.place("wrist_terminal", _held_gear, Vector3(-0.38, -0.42, -0.57), Vector3(0.185, 0.22, 0.45), 0.24)


func _make_cast() -> void:
	olivia = Node3D.new()
	olivia.position = Ridge.OLIVIA
	add_child(olivia)
	var visual:Node3D = ridge._art.place("olivia", olivia, Vector3.ZERO, Vector3(2.0, 1.68, 1.5))
	_olivia_animation = _find_animation(visual, [&"idle", &"talk"])
	_play_pose(_olivia_animation, &"idle")
	if not visual:
		ridge.box(olivia, Vector3(0, 0.86, 0), Vector3(0.55, 1.25, 0.35), Color("#a26446"))
		ridge.box(olivia, Vector3(0, 1.57, 0), Vector3(0.29, 0.31, 0.28), Color("#cfad89"))
	ridge.label_at("OLIVIA", Ridge.OLIVIA + Vector3(0, 2.13, 0))
	for index in Ridge.HUSKS.size():
		var actor := _make_actor(StringName("aeternum_husk_%d" % index), Ridge.HUSKS[index])
		enemies.append(actor)
		var puppet := CharacterBody3D.new()
		puppet.position = Ridge.HUSKS[index]
		puppet.collision_layer = 8
		puppet.collision_mask = 1 | 2 | 8
		puppet.add_child(_capsule(0.32, 1.7))
		var model:Node3D = ridge._art.place("soil_husk", puppet, Vector3.ZERO, Vector3(2.1, 1.80, 1.7))
		_husk_models.append(model)
		var animation := _find_animation(model, [&"idle", &"walk"])
		_emergence.append(null)
		if not model:
			ridge.box(puppet, Vector3(0, 0.9, 0), Vector3(0.54, 1.3, 0.43), Color("#626c43"))
			ridge.box(puppet, Vector3(0, 1.58, 0), Vector3(0.31, 0.31, 0.29), Color("#a4ab70"))
		var hurtbox := SKHurtbox.new()
		hurtbox.owner_entity_ref = actor.name
		hurtbox.collision_layer = 4
		hurtbox.collision_mask = 0
		hurtbox.add_child(_capsule(0.43, 1.8))
		var ears := PerceptionEars.new()
		ears.world_id = WORLD
		ears.noise_heard.connect(_on_noise_heard.bind(index))
		puppet.add_child(ears)
		puppet.add_child(hurtbox)
		add_child(puppet)
		husks.append(puppet)
		var presentation := SKActorPresentation.new()
		presentation.starts_active = false
		presentation.show_corpse = animation != null
		presentation.death_clip = &"fall"
		actor.add_component(presentation)
		var live_collision:Array[CollisionObject3D] = [puppet, hurtbox]
		presentation.bind_puppet(puppet, animation, live_collision)
		husk_presentations.append(presentation)
		_vitals(actor).dies.connect(_husk_fell.bind(index))
		var damageable := actor.get_node("DamageableComponent") as DamageableComponent
		damageable.damaged.connect(_husk_hit.bind(index))
	_refresh_visuals()


func _find_animation(model:Node3D, loops:Array[StringName]) -> AnimationPlayer:
	if not model:
		return null
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		return null
	var animation := players[0] as AnimationPlayer
	for clip in loops:
		if animation.has_animation(clip):
			animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	return animation


func _play_pose(animation:AnimationPlayer, clip:StringName) -> void:
	if animation and animation.has_animation(clip) and animation.assigned_animation != clip:
		animation.play(clip, 0.12)
		animation.advance(0)


func _husk_hit(_packet:DamageInfo, index:int) -> void:
	if not _vitals(enemies[index]).is_dead:
		_hit_time[index] = 0.30
		husk_presentations[index].play_clip(&"hit")


func _reset_emergence(index:int) -> void:
	if _emergence[index]:
		_emergence[index].kill()
		_emergence[index] = null
	if _husk_models[index]:
		_husk_models[index].position.y = 0


func _husk_fell(index:int) -> void:
	_reset_emergence(index)
	_refresh_visuals()


func _register_dialogue() -> void:
	var definition := DialogueDefinition.new()
	definition.id = TALK
	var greeting := DialogueNode.new()
	greeting.id = &"greeting"
	greeting.speaker = "Olivia"
	greeting.text = "You came from the quarry? I have a gasket and a ration crate. Bring Cedar Ridge the first crate of surplus, after your people are fed."
	var agreement := DialogueChoice.new()
	agreement.id = &"agree"
	agreement.text = "Cedar Ridge gets the first surplus crate."
	agreement.next_node_id = &"agreed"
	greeting.choices = [agreement]
	var conclusion := DialogueNode.new()
	conclusion.id = &"agreed"
	conclusion.speaker = "Olivia"
	conclusion.text = "Take both. If you've walked the farm road, check the survey locker behind me. Its receiver should fit that wrist terminal."
	conclusion.terminal = true
	definition.nodes = [greeting, conclusion]
	definition.start_node_id = greeting.id
	DialogueSystem.register_dialogue(definition)
	DialogueSystem.choice_made.connect(_on_choice)


func _on_choice(dialogue:StringName, choice:StringName) -> void:
	if dialogue == TALK and choice == &"agree" and not olivia_agreed:
		olivia_agreed = true
		_message = "Gasket and ration crate secured. Cedar Ridge gets the first surplus."


func _make_ui() -> void:
	maps = SKMapManager.new()
	maps.name = "AeternumSurvey"
	maps.persist_exploration = true
	add_child(maps)
	SurveyMap.register(maps, WORLD)
	menus = SKUIService.new()
	add_child(menus)
	pda = WristPDA.new()
	pda.game = self
	menus.register_menu(&"pda", pda)
	var dialogue := OpeningConversation.new()
	dialogue.service = menus
	menus.register_menu(dialogue.menu_key, dialogue)
	menus.menu_opened.connect(_set_conversation_presentation.bind(true))
	menus.menu_closed.connect(_set_conversation_presentation.bind(false))
	conversation_camera = SKDialogueCamera.new()
	add_child(conversation_camera)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	menus.menu_opened.connect(func(_key:StringName): canvas.hide())
	menus.menu_closed.connect(func(_key:StringName): canvas.visible = not menus.is_menu_open())
	_hud = HUD.new()
	_hud.game = self
	canvas.add_child(_hud)


func _set_conversation_presentation(menu:StringName, active:bool) -> void:
	if menu == &"conversation":
		if _olivia_animation:
			_olivia_animation.process_mode = Node.PROCESS_MODE_ALWAYS if active else Node.PROCESS_MODE_INHERIT
		_play_pose(_olivia_animation, &"talk" if active else &"idle")
		_held_gear.visible = not active
		for label:Label3D in ridge.signs:
			label.visible = not active


func _near(point:Vector3, radius:float = 2.5) -> bool:
	return Vector2(body.position.x - point.x, body.position.z - point.z).length_squared() <= radius * radius


func objective() -> String:
	if planted: return "First row planted. The ration crate buys the bunker time."
	if not briefed: return "E at the exit to collect the bunker seed packet."
	if not maps.is_discovered(WORLD, &"farm"): return "Follow the wagon road north to Stones River Farm."
	if not olivia_agreed: return "Follow the road east to Olivia at the rec center."
	if not gps: return "Open the survey locker beside Olivia to recover the GPS."
	if not well_ready: return "Return to the solar well and fit the gasket."
	if not _field_clear(): return "Clear the two dormant Husks beside the first plot."
	return "Press E at the first plot to plant the heirloom seeds."


func _field_clear() -> bool:
	for enemy in enemies:
		if not _vitals(enemy).is_dead:
			return false
	return true


func _can_act() -> bool:
	return ready_to_play and not get_tree().paused and not _vitals(player).is_dead


func interact() -> bool:
	if not _can_act():
		return false
	var pickup_slot := _pickup_slot()
	if _near(Ridge.QUARRY, 3) and not briefed:
		briefed = true
		_message = "Seed packet secured. One test row is all we can spare."
	elif pickup_slot >= 0:
		var slot := pickup_slot
		var gun := gun_in_slot(slot)
		inventory().add_ammo(gun.equipped.ammo_type, Arsenal.RESERVES[slot])
		_gun_pickups[slot].hide()
		_message = "Picked up %s and spare ammunition. [%d]" % [Arsenal.NAMES[slot], slot + 1]
	elif _near(Ridge.OLIVIA, 2.4):
		if olivia_agreed:
			_message = "Olivia: Cedar Ridge gets the first surplus crate. I'll keep a ledger."
		elif not maps.is_discovered(WORLD, &"farm"):
			_message = "Olivia: Find the farmhouse first. We need to know what shape the well is in."
		elif DialogueSystem.start_dialogue(TALK):
			var viewer := Vector3(body.position.x, olivia.position.y, body.position.z)
			if viewer.distance_squared_to(olivia.position) > 0.01:
				olivia.look_at(viewer, Vector3.UP, true)
			conversation_camera.focus(olivia)
	elif _near(Ridge.LOCKER) and not gps:
		if not olivia_agreed or not maps.is_discovered(WORLD, &"farm") or not maps.is_discovered(WORLD, &"rec"):
			_message = "Locked. Survey the farm road and speak with Olivia."
			return false
		gps = true
		_message = "Receiver fitted to the wrist PDA. Only surveyed landmarks are marked."
	elif _near(Ridge.WELL) and not well_ready:
		if not olivia_agreed:
			_message = "The solar well needs Olivia's gasket."
			return false
		well_ready = true
		ridge.set_well_power(well_ready)
		_message = "Solar well repaired."
	elif _near(Ridge.PLOT) and not planted:
		if not briefed or not well_ready or not _field_clear() or not gps:
			_message = "Finish surveying, clear both Husks, restore water and bring the seeds."
			return false
		planted = true
		_message = "First row planted. From the ridge, someone waves back."
		_refresh_visuals()
	else:
		return false
	return true


func _on_noise_heard(_emitter:AudioEventEmitter, _origin:Vector3, _radius:float, kind:StringName, index:int) -> void:
	if kind == &"gunshot" and not husk_presentations[index].active and not _vitals(enemies[index]).is_dead:
		_wake(index)


func _wake(index:int) -> void:
	husk_presentations[index].set_active(true)
	if _husk_models[index]:
		var model := _husk_models[index]
		model.position.y = -1.35
		_emergence[index] = create_tween()
		_emergence[index].tween_property(model, "position:y", 0.0, 0.46).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_refresh_visuals()


func _refresh_visuals() -> void:
	if husks.size() != Ridge.HUSKS.size():
		return
	for index in husks.size():
		ridge.set_husk_site(index, husk_presentations[index].active or _vitals(enemies[index]).is_dead)
	ridge.crops.visible = planted
	ridge.set_well_power(well_ready)


func attack() -> bool:
	if not _can_act() or not briefed:
		return false
	var space := get_world_3d().direct_space_state
	var aim := camera.global_basis
	var origin := camera.global_position
	var exclude:Array[RID] = [body.get_rid()]
	if selected == Arsenal.HATCHET:
		if _blade_time > 0 or not _strike.can_afford(_vitals(player)):
			return false
		_strike.pay_cost(_vitals(player))
		_blade_time = 0.49
		HitPipeline.resolve_hitscan(space, origin, -aim.z, _strike, String(player.name), &"hatchet", exclude)
	else:
		var gun := weapon()
		var result := gun.try_fire()
		if result != WeaponComponent.FireResult.FIRED:
			if result == WeaponComponent.FireResult.EMPTY:
				_message = "Empty. Press R to reload." if gun.get_reserve_ammo() > 0 else "Out of ammunition."
			return false
		var shot := gun.last_shot
		_noise.emit_noise_at(body.global_position, Arsenal.NOISE_RADIUS[selected], &"gunshot")
		_play_weapon_kick()
		if _fire_sound:
			_fire_sound.stream = Arsenal.FIRE_SOUNDS[selected]
			_fire_sound.play()
		HitPipeline.resolve_hitscan_pattern(space, origin, -aim.z, shot.action, shot.offender, shot.weapon_id,
			exclude, shot.damage_scale, shot.projectile_offsets, aim.y)
	_refresh_visuals()
	return true


func _play_weapon_kick() -> void:
	var view := _weapon_models[selected]
	if _weapon_motion:
		_weapon_motion.kill()
	view.position.z = 0.09 if selected == Arsenal.SHOTGUN else 0.045
	_weapon_motion = create_tween()
	_weapon_motion.tween_property(view, "position:z", 0.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _physics_process(delta:float) -> void:
	if not _can_act():
		if ready_to_play and _vitals(player).is_dead:
			_message = "You died. F9 loads the last save. Enter restarts."
			body.set_physics_process(false)
			_update_hud()
		return
	_blade_time = maxf(0, _blade_time - delta)
	maps.discover_at_position(WORLD, body.global_position)
	for index in husks.size():
		if _vitals(enemies[index]).is_dead:
			continue
		var puppet := husks[index]
		if not husk_presentations[index].active and _near(Ridge.HUSKS[index], 2.3):
			_wake(index)
			_message = "The soil breaks open."
		if not husk_presentations[index].active or not ai_enabled:
			continue
		var offset := body.position - puppet.position
		offset.y = 0
		var in_reach := offset.length_squared() < 1.22 * 1.22
		if offset.length_squared() > 0.01:
			puppet.look_at(puppet.position + offset, Vector3.UP, true)
		_hit_time[index] = maxf(0.0, _hit_time[index] - delta)
		var staggered := _hit_time[index] > 0.0
		puppet.velocity = Vector3.DOWN if in_reach or staggered else offset.normalized() * 1.8 + Vector3.DOWN
		puppet.move_and_slide()
		enemies[index].position = puppet.position
		enemies[index].rotation = puppet.quaternion
		_bite_time[index] = maxf(0, _bite_time[index] - delta)
		if staggered:
			continue
		if in_reach and _bite_time[index] <= 0:
			_bite_time[index] = 1.25
			husk_presentations[index].play_clip(&"lunge")
			_vitals(player).change_health(-11)
		elif _bite_time[index] < 0.80:
			husk_presentations[index].play_clip(&"idle" if in_reach else &"walk")
	_update_hud()


func _update_hud() -> void:
	_hud.refresh()


func interaction_prompt() -> String:
	if _near(Ridge.QUARRY, 3) and not briefed:
		return "E   Collect seeds"
	var slot := _pickup_slot()
	if slot >= 0:
		return "E   Take " + Arsenal.NAMES[slot].to_lower()
	if _near(Ridge.OLIVIA, 2.4):
		return "E   Talk to Olivia"
	if _near(Ridge.LOCKER) and not gps:
		return "E   Check survey locker"
	if _near(Ridge.WELL) and not well_ready:
		return "E   Inspect solar well"
	if _near(Ridge.PLOT) and not planted:
		return "E   Inspect first plot"
	return ""


func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_F5:
				player.position = body.position
				player.rotation = body.quaternion
				_message = "Run saved." if SaveSystem.save(save_slot) else "Save failed."
			KEY_F9: _message = "Run restored." if SaveSystem.load_slot(save_slot) else "No readable save."
			KEY_ENTER:
				SaveSystem.restore_snapshot(_baseline.duplicate(true))
				_message = ""
			KEY_E: interact()
			KEY_R:
				if _can_act() and selected != Arsenal.HATCHET:
					var gun := weapon()
					if gun.start_reload():
						_message = "Reloading " + gun.equipped.display_name.to_lower() + "."
			KEY_1: select_weapon(Arsenal.RIFLE)
			KEY_2: select_weapon(Arsenal.HATCHET)
			KEY_3: select_weapon(Arsenal.PISTOL)
			KEY_4: select_weapon(Arsenal.SHOTGUN)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		attack()


func select_weapon(index:int) -> void:
	if index < 0 or index >= _weapon_models.size() or not carries_weapon(index):
		return
	if index != selected:
		weapon().cancel_reload()
	selected = index
	for slot in _weapon_models.size():
		_weapon_models[slot].visible = slot == selected
		_weapon_models[slot].position.z = 0.0


func save() -> Dictionary:
	return {"briefed": briefed, "trade": olivia_agreed, "gps": gps, "well": well_ready,
		"planted": planted, "weapon": selected, "look_pitch": camera.rotation.x,
		"sidearm_taken": not _gun_pickups[Arsenal.PISTOL].visible,
		"shotgun_taken": not _gun_pickups[Arsenal.SHOTGUN].visible}


func load_data(data:Dictionary) -> void:
	briefed = data.get("briefed") == true
	olivia_agreed = data.get("trade") == true
	gps = olivia_agreed and data.get("gps") == true
	well_ready = olivia_agreed and data.get("well") == true
	planted = briefed and well_ready and gps and data.get("planted") == true
	# Older openings recorded the activation flags on the scene.
	var previous:Variant = data.get("awake")
	for index in husk_presentations.size():
		if previous is Array:
			husk_presentations[index].set_active(previous.size() > index and previous[index] == true)
			husk_presentations[index].restore_pose()
		husks[index].position = enemies[index].position
		husks[index].quaternion = enemies[index].rotation
		husks[index].velocity = Vector3.ZERO
		_reset_emergence(index)
	body.position = player.position
	body.quaternion = player.rotation
	body.velocity = Vector3.ZERO
	var pitch:Variant = data.get("look_pitch", 0)
	camera.rotation.x = clampf(float(pitch), -1.55, 1.55) if typeof(pitch) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(pitch)) else 0
	_gun_pickups[Arsenal.PISTOL].visible = data.get("sidearm_taken") != true
	_gun_pickups[Arsenal.SHOTGUN].visible = data.get("shotgun_taken") != true
	for index:int in _gun_pickups:
		if _gun_pickups[index].visible:
			var gun := gun_in_slot(index)
			gun.equip_weapon(gun.equipped)
	var stored_slot:Variant = data.get("weapon", 0)
	var slot := int(stored_slot) if typeof(stored_slot) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(stored_slot)) else Arsenal.RIFLE
	if slot < 0 or slot >= Arsenal.NAMES.size() or not carries_weapon(slot):
		slot = Arsenal.RIFLE
	select_weapon(slot)
	_blade_time = 0
	_bite_time.fill(0)
	_hit_time.fill(0)
	body.set_physics_process(not _vitals(player).is_dead)
	_refresh_visuals()


func reset_data() -> void:
	load_data({})


func _exit_tree() -> void:
	if GameInfo.world_origin == body:
		GameInfo.world_origin = null
