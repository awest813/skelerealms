extends Node3D
## Small game integration example: melee, bow, magic, enemy pursuit, looting,
## two streamed rooms and actual SaveSystem disk persistence.

const DamagePolicy := preload("res://scripts/fantasy_damage.gd")
const PauseMenu := preload("res://scripts/encounter_pause_menu.gd")
const ROOM_CENTERS := [Vector3(16, 0, 16), Vector3(112, 0, 16)]

## Override for isolated integration-test saves.
@export var save_slot:String = "fantasy_arena"

var manager:SKEntityManager
var streamer:CellStreamer
var player:SKEntity
var enemies:Array[SKEntity] = []
var body:FPSPlayerPuppet
var camera:Camera3D
var hand:SpellHand
var hurtboxes:Dictionary = {}
var enemy_bodies:Dictionary = {}
var actions:Array[CombatAction] = []
var bow:WeaponDefinition
var selected:int = 0
var room:int = 0
var ready_to_play:bool = false
var transitioning:bool = false
var ai_enabled:bool = true
var _cooldown:float = 0.0
var _enemy_cooldown:float = 0.0
var _message:String = "Defeat the wardens and recover their gold."
var _hud:Label
var _status:Label
var _weapon_visual:MeshInstance3D
var _baseline:Dictionary
var pause_menu:Control


func _ready() -> void:
	name = "FantasyArena"
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	manager = SKEntityManager.new()
	add_child(manager)
	GameInfo.world = &"fantasy_ruins"
	GameInfo.is_loading = false
	_make_actions()
	player = _actor("fantasy_player", ROOM_CENTERS[0] + Vector3(0, 0.1, 7))
	var inventory := player.get_node("InventoryComponent") as InventoryComponent
	inventory.add_ammo(&"arrow", 12)
	for i in 2:
		var enemy := _actor("fantasy_warden_%d" % i, ROOM_CENTERS[i] + Vector3(0, 0.1, -5))
		(enemy.get_node("InventoryComponent") as InventoryComponent).add_money(25, &"gold")
		enemies.append(enemy)
	_make_player_body()
	_make_lighting()
	_make_hud()
	var pause_canvas := CanvasLayer.new()
	pause_canvas.layer = 20
	add_child(pause_canvas)
	pause_menu = PauseMenu.new()
	pause_menu.title_text = "THE ASHEN WARD"
	pause_menu.encounter = self
	pause_menu.pause_changed.connect(func(_paused): body.velocity = Vector3.ZERO)
	pause_canvas.add_child(pause_menu)
	streamer = CellStreamer.new()
	add_child(streamer)
	var space := WorldspaceDefinition.new()
	space.id = &"fantasy_ruins"
	space.cell_size = 32.0
	space.active_radius = 0
	space.preload_radius = 0
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("ruins_%d" % i)
		cell.grid_position = Vector2i(i * 3, 0)
		cell.scene_path = "res://fantasy_cell.tscn"
		space.cells.append(cell)
	streamer.start(space)
	await travel(0, false)
	_baseline = {"schema_version": SaveSystem.SAVE_SCHEMA_VERSION, "entity_data": {}, "game_info": {}, "other_data": {}}
	for actor:SKEntity in manager.entities.values():
		_baseline.entity_data[str(actor.name)] = actor.save()
	_baseline.other_data[str(name)] = save()
	ready_to_play = true
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _actor(id:String, pos:Vector3) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = &"fantasy_actor"
	actor.world = "fantasy_ruins"
	actor.position = pos
	var vitals := VitalsComponent.new()
	vitals.moxie_recharge_rate = 8
	vitals.will_recharge_rate = 5
	for component in [vitals, DamageableComponent.new(), InventoryComponent.new(), WeaponComponent.new(), CombatantComponent.new(), DamagePolicy.new()]:
		actor.add_child(component)
	manager._add_entity_raw(actor)
	return actor


func _make_actions() -> void:
	for i in 3:
		var action := CombatAction.new()
		action.id = [&"sword", &"bow", &"ember"][i]
		action.display_name = ["Iron sword", "Hunting bow", "Ember spell"][i]
		action.action_type = [CombatAction.ActionType.MELEE, CombatAction.ActionType.RANGED, CombatAction.ActionType.SPELL][i]
		action.base_damage.assign({[&"sharp", &"piercing", &"flame"][i]: [28.0, 24.0, 34.0][i]})
		action.hitscan_range = [3.0, 35.0, 25.0][i]
		action.stamina_cost = 8.0 if i == 0 else 0.0
		action.mana_cost = 18.0 if i == 2 else 0.0
		action.crit_chance = 0
		action.poise_damage = 10
		actions.append(action)
	bow = WeaponDefinition.new()
	bow.id = &"hunting_bow"
	bow.weapon_class = &"bow"
	bow.attack_action = actions[1]
	bow.ammo_type = &"arrow"
	bow.magazine_size = 0
	bow.reload_time = 0.65
	bow.equip_time = 0
	bow.shot_interval = 0.5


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
	hand = SpellHand.new()
	hand.entity = player
	hand.collision_root = body
	camera.add_child(hand)
	_add_hurtbox(body, player)
	_weapon_visual = MeshInstance3D.new()
	_weapon_visual.mesh = BoxMesh.new()
	_weapon_visual.mesh.size = Vector3(0.08, 0.65, 0.08)
	_weapon_visual.position = Vector3(0.42, -0.35, -0.65)
	_weapon_visual.rotation.z = -0.35
	camera.add_child(_weapon_visual)
	select_weapon(0)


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


func _sync_enemy_visuals() -> void:
	for node:Node in enemy_bodies.values():
		remove_child(node)
		node.queue_free()
	enemy_bodies.clear()
	for enemy in enemies:
		hurtboxes.erase(enemy.name)
	var enemy := enemies[room]
	if (enemy.get_node("VitalsComponent") as VitalsComponent).is_dead:
		if (enemy.get_node("InventoryComponent") as InventoryComponent).currencies.get(&"gold", 0) > 0:
			var remains := MeshInstance3D.new()
			remains.mesh = SphereMesh.new()
			remains.scale = Vector3.ONE * 0.4
			remains.position = enemy.position + Vector3(0, 0.4, 0)
			var gold := StandardMaterial3D.new()
			gold.albedo_color = Color("ffcd70")
			gold.emission_enabled = true
			gold.emission = Color("a87630")
			remains.material_override = gold
			add_child(remains)
			enemy_bodies[enemy.name] = remains
		return
	var puppet := Node3D.new()
	puppet.position = enemy.position
	add_child(puppet)
	var mesh := MeshInstance3D.new()
	mesh.mesh = CapsuleMesh.new()
	mesh.position.y = 0.9
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("9a564d")
	mesh.material_override = mat
	puppet.add_child(mesh)
	_add_hurtbox(puppet, enemy)
	enemy_bodies[enemy.name] = puppet


func travel(destination:int, reposition:bool = true) -> void:
	if transitioning:
		return
	transitioning = true
	_clear_projectiles()
	body.set_physics_process(false)
	room = clampi(destination, 0, 1)
	if reposition:
		player.position = ROOM_CENTERS[room] + Vector3(0, 0.1, 7)
	body.position = player.position
	body.velocity = Vector3.ZERO
	await streamer.update_origin(ROOM_CENTERS[room])
	_sync_enemy_visuals()
	# Let newly mounted collision shapes enter the physics space before moving.
	await get_tree().physics_frame
	body.set_physics_process(not _vitals().is_dead)
	transitioning = false


func select_weapon(index:int) -> void:
	selected = clampi(index, 0, 2)
	var weapon := player.get_node("WeaponComponent") as WeaponComponent
	if selected == 1 and weapon.equipped == null:
		weapon.equip_weapon(bow, false)
		weapon.start_reload()
	var material := StandardMaterial3D.new()
	material.albedo_color = [Color("ccd9df"), Color("9d7445"), Color("ffad55")][selected]
	_weapon_visual.material_override = material


func attack() -> HitPipeline.HitResult:
	if not ready_to_play or transitioning or _vitals().is_dead or _cooldown > 0:
		return HitPipeline.HitResult.MISSED
	var action := actions[selected]
	if not action.can_afford(_vitals()):
		_message = "Not enough stamina or mana."
		return HitPipeline.HitResult.MISSED
	if selected == 1:
		var weapon := player.get_node("WeaponComponent") as WeaponComponent
		if weapon.try_fire() != WeaponComponent.FireResult.FIRED:
			weapon.start_reload()
			_message = "Nocking an arrow. Press R to reload."
			return HitPipeline.HitResult.MISSED
	action.pay_cost(_vitals())
	_cooldown = 0.5
	if selected == 1:
		_launch_arrow(action)
		(player.get_node("WeaponComponent") as WeaponComponent).start_reload()
		_message = "Arrow loosed."
		# A launched arrow reports damage later through its impact signal.
		return HitPipeline.HitResult.MISSED
	# Combat queries include area hurtboxes; the game owns the aim and collision mask.
	var result := HitPipeline.resolve_hitscan(get_world_3d().direct_space_state, camera.global_position,
		-camera.global_basis.z, action, str(player.name), action.id, _exclusions())
	_message = "%s — %s" % [action.display_name, "hit" if result != HitPipeline.HitResult.MISSED else "miss"]
	if (enemies[room].get_node("VitalsComponent") as VitalsComponent).is_dead:
		_sync_enemy_visuals()
		_message = "Warden defeated. Press E near its remains to recover gold."
	return result


func _launch_arrow(action:CombatAction) -> void:
	var projectile := CombatProjectile.new()
	projectile.gravity = 1.8
	projectile.launch(action, str(player.name), -camera.global_basis.z, _exclusions(), &"hunting_bow")
	var arrow := MeshInstance3D.new()
	arrow.mesh = CylinderMesh.new()
	arrow.mesh.top_radius = 0.015
	arrow.mesh.bottom_radius = 0.025
	arrow.mesh.height = 0.65
	arrow.rotation.x = PI / 2
	projectile.add_child(arrow)
	add_child(projectile)
	projectile.global_position = camera.global_position
	projectile.look_at(projectile.global_position - camera.global_basis.z, Vector3.UP)
	projectile.impacted.connect(func(result:HitPipeline.HitResult, _pos:Vector3):
		_message = "Arrow hit." if result != HitPipeline.HitResult.MISSED else "Arrow stopped."
		if (enemies[room].get_node("VitalsComponent") as VitalsComponent).is_dead:
			_sync_enemy_visuals()
			_message = "Warden defeated. Press E near its remains to recover gold."
	)


func _clear_projectiles() -> void:
	for child in get_children():
		if child is CombatProjectile:
			child.set_physics_process(false)
			child.queue_free()


func _exclusions() -> Array[RID]:
	return [body.get_rid(), (hurtboxes[player.name] as SKHurtbox).get_rid()]


func loot() -> bool:
	var enemy := enemies[room]
	if not (enemy.get_node("VitalsComponent") as VitalsComponent).is_dead or player.position.distance_to(enemy.position) > 3:
		_message = "Defeat the warden and approach its remains first."
		return false
	var source := enemy.get_node("InventoryComponent") as InventoryComponent
	var amount:int = source.currencies.get(&"gold", 0)
	if amount <= 0:
		_message = "Already looted."
		return false
	var success := source.transfer_money_to(player.get_node("InventoryComponent"), amount, &"gold")
	_message = "Recovered %d gold." % amount
	if (player.get_node("InventoryComponent") as InventoryComponent).currencies.get(&"gold", 0) >= 50:
		_message = "The ward is yours. Both wardens defeated — 50 gold recovered. Enter to restart."
	_sync_enemy_visuals()
	return success


func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning:
		return
	_cooldown = maxf(0, _cooldown - delta)
	_enemy_cooldown = maxf(0, _enemy_cooldown - delta)
	var combatant := player.get_node("CombatantComponent") as CombatantComponent
	combatant.blocking = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and selected == 0 and not _vitals().is_dead
	if ai_enabled and not _vitals().is_dead:
		_step_enemy(delta)
	if _vitals().is_dead:
		body.set_physics_process(false)
		_message = "You fell. Enter: restart encounter   F9: restore save"
	_update_hud()


func _step_enemy(delta:float) -> void:
	var enemy := enemies[room]
	if (enemy.get_node("VitalsComponent") as VitalsComponent).is_dead or not enemy_bodies.has(enemy.name):
		return
	var offset := player.position - enemy.position
	offset.y = 0
	if offset.length() > 2 and offset.length() < 18:
		enemy.position += offset.normalized() * 1.8 * delta
		(enemy_bodies[enemy.name] as Node3D).position = enemy.position
	elif offset.length() <= 2 and _enemy_cooldown <= 0:
		_enemy_cooldown = 1.3
		var action := actions[0].duplicate() as CombatAction
		action.base_damage.assign({&"sharp": 12.0})
		var hitbox := SKHitbox.new()
		HitPipeline.resolve_hit(hitbox, hurtboxes[player.name], action, str(enemy.name))
		hitbox.free()


func _unhandled_input(event:InputEvent) -> void:
	if not ready_to_play:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: select_weapon(0)
			KEY_2: select_weapon(1)
			KEY_3: select_weapon(2)
			KEY_R: (player.get_node("WeaponComponent") as WeaponComponent).start_reload()
			KEY_E: loot()
			KEY_TAB:
				if not _vitals().is_dead: travel(1 - room)
			KEY_F5: save_run()
			KEY_F9: load_run()
			KEY_ENTER: restart()
			KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			attack()


func save_run() -> bool:
	if transitioning:
		return false
	player.position = body.position
	var success := SaveSystem.save(save_slot)
	_message = "Run saved." if success else "Save failed. The previous slot is preserved."
	return success


func load_run() -> bool:
	if transitioning:
		return false
	var success := SaveSystem.load_slot(save_slot)
	_message = "Run restored." if success else "No valid fantasy save found."
	return success


func restart() -> void:
	if not transitioning:
		SaveSystem.restore_snapshot(_baseline.duplicate(true))


func save() -> Dictionary:
	return {"room": room, "selected": selected, "yaw": body.rotation.y, "pitch": camera.rotation.x}


func load_data(data:Dictionary) -> void:
	room = clampi(int(data.get("room", 0)), 0, 1)
	# Resolve a saved bow without overwriting chamber, condition or ammo state.
	var weapon := player.get_node("WeaponComponent") as WeaponComponent
	if weapon.get_pending_weapon_id() == bow.id:
		weapon.equipped = bow
		weapon.try_restore_equipped()
	select_weapon(int(data.get("selected", 0)))
	body.rotation.y = float(data.get("yaw", 0))
	camera.rotation.x = float(data.get("pitch", 0))
	_cooldown = 0
	_enemy_cooldown = 1
	travel(room, false)


func reset_data() -> void:
	load_data({})


func _vitals() -> VitalsComponent:
	return player.get_node("VitalsComponent") as VitalsComponent


func _make_lighting() -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("121d29")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("9ab8cd")
	environment.environment.ambient_light_energy = 0.7
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_color = Color("ffe1b0")
	sun.light_energy = 1.2
	add_child(sun)


func _make_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var panel := ColorRect.new()
	panel.color = Color(0.035, 0.06, 0.08, 0.85)
	panel.position = Vector2(20, 20)
	panel.size = Vector2(650, 162)
	canvas.add_child(panel)
	_hud = Label.new()
	_hud.position = Vector2(36, 30)
	_hud.add_theme_font_size_override("font_size", 19)
	canvas.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(36, 194)
	_status.add_theme_color_override("font_color", Color("ffe1a8"))
	canvas.add_child(_status)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	canvas.add_child(crosshair)


func _update_hud() -> void:
	var inventory := player.get_node("InventoryComponent") as InventoryComponent
	var enemy_vitals := enemies[room].get_node("VitalsComponent") as VitalsComponent
	_hud.text = "SKELEREALMS  /  THE ASHEN WARD\n%s  ·  Warden %d HP\nHealth %d   Stamina %d   Mana %d   Arrows %d   Gold %d\n1 Sword  ·  2 Bow  ·  3 Ember  ·  LMB attack  ·  RMB block\nWASD move  ·  R nock  ·  E loot  ·  Tab travel  ·  F5/F9 save/load  ·  Esc pause" % [
		["Outer shrine", "Inner crypt"][room], enemy_vitals.vitals.health,
		_vitals().vitals.health, _vitals().vitals.moxie, _vitals().vitals.will,
		inventory.count_ammo(&"arrow"), inventory.currencies.get(&"gold", 0)]
	_status.text = _message


func _exit_tree() -> void:
	if is_instance_valid(body) and GameInfo.world_origin == body:
		GameInfo.world_origin = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
