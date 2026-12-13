extends Node3D
## Dead Signal: a separate post-apocalyptic FPS integration example.

const DamagePolicy := preload("res://scripts/post_apoc_damage.gd")
const PauseMenu := preload("res://scripts/encounter_pause_menu.gd")
const CENTERS := [Vector3(16, 0, 16), Vector3(112, 0, 16)]
@export var save_slot:String = "dead_signal"
## Seconds an enemy needs after gaining sight before its first shot.
const ENEMY_REACTION_TIME := 0.7
## Factions. Raiders are hostile to everyone; the Wardens judge the player by
## reputation (the Wardens' opinion of the player coven).
const RAIDERS := &"ds_raiders"
const WARDENS := &"ds_wardens"
const WARDEN_POS := Vector3(5, 0.1, 13) # offset from the Dustway centre
## Reputation with the Wardens per raider killed, per hit on a Warden.
const RAIDER_KILL_REP := 20
const WARDEN_HIT_REP := -40
## Trade: scrap in, rounds and a radiation treatment out.
const TRADE_SCRAP := 10
const TRADE_ROUNDS := 12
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
## Warden Ivo, the Wardens' quartermaster at the extraction beacon.
var warden:SKEntity
## Raiders whose deaths already earned Warden reputation.
var _credited:Dictionary = {}
var body:FPSPlayerPuppet
var camera:Camera3D
var hurtboxes:Dictionary = {}
var enemy_bodies:Dictionary = {}
var controller:WeaponController
var rifle:WeaponDefinition
var raider_rifle:WeaponDefinition
var melee:CombatAction
var selected:int = 0
var sector:int = 0
var radiation:float = 0
var supplies:Dictionary = {"medkit": 2, "purge": 1, "food": 2, "water": 2}
var cells:Array[bool] = [false, false]
var crates:Array[bool] = [false, false]
var extracted:bool = false
var _baseline:Dictionary
var _cooldown:float = 0
var _enemy_timers:Dictionary = {}
var _message:String = "Find two power cells. Return them to the extraction beacon."
var _hud:Label
var _status:Label
var _weapon_visual:Node3D
var _crowbar_visual:MeshInstance3D
var _flash:OmniLight3D
var _flash_time:float = 0
var _markers:Node3D
var pause_menu:Control

func _ready() -> void:
	name = "DeadSignal"
	add_to_group("savegame_other")
	SaveSystem._snapshot = {}
	manager = SKEntityManager.new()
	add_child(manager)
	GameInfo.world = &"dead_signal"
	GameInfo.is_loading = false
	_make_weapons()
	_make_factions()
	player = _actor("waste_player", CENTERS[0] + Vector3(0, 0.1, 10))
	_join_coven(player, CovenSystem.player_coven())
	_inventory().add_ammo(&"rifle_round", 36)
	player.get_node("WeaponComponent").equip_weapon(rifle, true)
	for i in 4:
		var enemy := _actor("waste_raider_%d" % i, CENTERS[i / 2] + Vector3(-2 if i % 2 == 0 else 2, 0.1, -7 - (i % 2) * 3))
		enemy.get_node("InventoryComponent").add_money(15, &"scrap")
		enemy.get_node("InventoryComponent").add_ammo(&"rifle_round", 12)
		enemy.get_node("WeaponComponent").equip_weapon(raider_rifle, true)
		_join_coven(enemy, RAIDERS)
		enemies.append(enemy)
	warden = _actor("warden_ivo", CENTERS[0] + WARDEN_POS)
	warden.get_node("InventoryComponent").add_ammo(&"rifle_round", 24)
	warden.get_node("WeaponComponent").equip_weapon(raider_rifle, true)
	_join_coven(warden, WARDENS)
	warden.get_node("DamageableComponent").damaged.connect(_on_warden_damaged)
	CovenSystem.disposition_changed.connect(_on_disposition_changed)
	CovenSystem.membership_changed.connect(_on_membership_changed)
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
	pause_menu.encounter = self
	pause_menu.pause_changed.connect(func(_paused):
		controller.reset_transient()
		body.velocity = Vector3.ZERO)
	pause_canvas.add_child(pause_menu)
	streamer = CellStreamer.new()
	add_child(streamer)
	var world := WorldspaceDefinition.new()
	world.id = &"dead_signal"
	world.cell_size = 32
	world.active_radius = 0
	world.preload_radius = 0
	for i in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("waste_%d" % i)
		cell.grid_position = Vector2i(i * 3, 0)
		cell.scene_path = "res://post_apoc_cell.tscn"
		world.cells.append(cell)
	streamer.start(world)
	await travel(0, false)
	_baseline = {"schema_version": SaveSystem.SAVE_SCHEMA_VERSION, "entity_data": {}, "game_info": {}, "other_data": {}, "removed_entities": []}
	for actor:SKEntity in manager.entities.values(): _baseline.entity_data[str(actor.name)] = actor.save()
	for info:Node in get_tree().get_nodes_in_group("savegame_gameinfo"): _baseline.game_info[str(info.name)] = info.save().duplicate(true)
	_baseline.other_data[str(name)] = save()
	ready_to_play = true
	if DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## Register Dead Signal's factions. Fresh resources each run, so a previous
## visit (or another game) never leaks opinions in; restart and saves restore
## them through CovenSystem's save data.
func _make_factions() -> void:
	var raiders := Coven.new()
	raiders.coven_id = RAIDERS
	raiders.member_opinion = 30
	raiders.other_coven_opinions[CovenSystem.player_coven()] = -80
	raiders.other_coven_opinions[WARDENS] = -80
	CovenSystem.add_coven(raiders)
	var wardens := Coven.new()
	wardens.coven_id = WARDENS
	wardens.member_opinion = 40
	wardens.other_coven_opinions[RAIDERS] = -80
	wardens.other_coven_opinions[CovenSystem.player_coven()] = 0
	wardens.ranks = {1: "Runner", 2: "Warden"}
	CovenSystem.add_coven(wardens)

func _join_coven(actor:SKEntity, coven:StringName) -> void:
	var covens := CovensComponent.new()
	covens.covens[coven] = 1
	actor.add_child(covens)

## The player's standing with the Wardens: reputation and disposition name.
func warden_reputation() -> int:
	return CovenSystem.get_reputation(WARDENS)

func warden_standing() -> String:
	return ["Hostile", "Neutral", "Friendly", "Allied"][CovenSystem.get_reputation_disposition(WARDENS)]

func is_warden_member() -> bool:
	return CovenSystem.get_rank(player, WARDENS) > 0

## Whether an actor's factions treat the player as an enemy.
func _hostile_to_player(actor:SKEntity) -> bool:
	return CovenSystem.is_hostile_to(actor, player)

func _on_warden_damaged(info:DamageInfo) -> void:
	if info.offender != str(player.name): return
	CovenSystem.change_reputation(WARDENS, WARDEN_HIT_REP)
	if warden.get_node("VitalsComponent").is_dead:
		CovenSystem.set_opinion(WARDENS, CovenSystem.player_coven(), CovenSystem.OPINION_MIN)

func _on_disposition_changed(of:StringName, what:StringName, _old:int, new_disposition:int) -> void:
	if of != WARDENS or what != CovenSystem.player_coven(): return
	match new_disposition:
		Coven.Disposition.HOSTILE:
			_message = "The Wardens now treat you as an enemy."
			if is_warden_member(): CovenSystem.leave(player, WARDENS)
		Coven.Disposition.NEUTRAL: _message = "The Wardens regard you warily."
		Coven.Disposition.FRIENDLY: _message = "The Wardens trust you. Ivo will trade at the beacon."
		Coven.Disposition.ALLIED: _message = "The Wardens count you as an ally. Talk to Ivo."

func _on_membership_changed(ref_id:StringName, coven:StringName, _old_rank:int, new_rank:int) -> void:
	if coven != WARDENS or ref_id != player.name: return
	var wardens := CovenSystem.get_coven(WARDENS)
	_message = "You left the Wardens." if new_rank == 0 else "Warden rank: %s." % wardens.ranks.get(new_rank, str(new_rank))

func _make_weapons() -> void:
	rifle = WeaponDefinition.new()
	rifle.id = &"salvage_rifle"
	rifle.display_name = "Salvage carbine"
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
	raider_rifle = rifle.duplicate(true)
	raider_rifle.id = &"raider_rifle"
	raider_rifle.attack_action.base_damage.assign({&"piercing": 9.0})
	raider_rifle.shot_interval = 1.25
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

func _needs() -> NeedsComponent:
	return player.get_node("NeedsComponent")

func select_weapon(index:int) -> void:
	selected = clampi(index, 0, 1)
	if is_instance_valid(controller):
		controller.release_trigger()
		controller.set_aiming(false)
	if is_instance_valid(_weapon_visual): _weapon_visual.visible = selected == 0
	if is_instance_valid(_crowbar_visual): _crowbar_visual.visible = selected == 1

func _on_shot(_action:CombatAction) -> void:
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
	return ready_to_play and not get_tree().paused and not transitioning and not extracted and not _vitals().is_dead

func _exclusions() -> Array[RID]:
	return [body.get_rid(), (hurtboxes[player.name] as SKHurtbox).get_rid()]

func travel(destination:int, reposition:bool = true) -> void:
	if transitioning: return
	transitioning = true
	controller.release_trigger()
	controller.set_aiming(false)
	body.set_physics_process(false)
	sector = clampi(destination, 0, 1)
	if reposition: player.position = CENTERS[sector] + Vector3(0, 0.1, 10)
	body.position = player.position
	body.velocity = Vector3.ZERO
	await streamer.update_origin(CENTERS[sector])
	_sync_visuals()
	await get_tree().physics_frame
	body.set_physics_process(not _vitals().is_dead and not extracted)
	transitioning = false

func _sync_visuals() -> void:
	for puppet:Node in enemy_bodies.values():
		remove_child(puppet)
		puppet.queue_free()
	enemy_bodies.clear()
	for actor in _npcs(): hurtboxes.erase(actor.name)
	for actor in _sector_npcs():
		if actor.get_node("VitalsComponent").is_dead: continue
		_make_npc_body(actor, actor == warden)
	_sync_markers()

## Every non-player actor, raiders first.
func _npcs() -> Array[SKEntity]:
	var out:Array[SKEntity] = enemies.duplicate()
	out.append(warden)
	return out

## Actors present in the current sector (Ivo stays at the Dustway beacon).
func _sector_npcs() -> Array[SKEntity]:
	var out:Array[SKEntity] = []
	for i in range(sector * 2, sector * 2 + 2): out.append(enemies[i])
	if sector == 0: out.append(warden)
	return out

func _make_npc_body(actor:SKEntity, is_warden:bool) -> void:
	var puppet := CharacterBody3D.new()
	puppet.position = actor.position
	puppet.collision_layer = 8
	puppet.collision_mask = 1
	var shape := CollisionShape3D.new()
	shape.position.y = 0.9
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = 0.35
	shape.shape.height = 1.8
	puppet.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = CapsuleMesh.new()
	mesh.position.y = 0.9
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("5f7a8c") if is_warden else Color("9b6b44")
	mesh.material_override = material
	puppet.add_child(mesh)
	var gear_colors := [Color("d8d2b8"), Color("37515f"), Color("292f2a")] if is_warden \
		else [Color("363e36"), Color("4b5042"), Color("292f2a")]
	for part in [
		[Vector3(0, 1.6, 0), Vector3(0.5, 0.28, 0.5), gear_colors[0]],
		[Vector3(0, 1.1, -0.27), Vector3(0.5, 0.55, 0.14), gear_colors[1]],
		[Vector3(0.3, 1.1, -0.45), Vector3(0.1, 0.13, 0.7), gear_colors[2]]]:
		var gear := MeshInstance3D.new()
		gear.mesh = BoxMesh.new()
		gear.mesh.size = part[1]
		gear.position = part[0]
		var gear_mat := StandardMaterial3D.new()
		gear_mat.albedo_color = part[2]
		gear.material_override = gear_mat
		puppet.add_child(gear)
	add_child(puppet)
	puppet.look_at(Vector3(body.position.x, puppet.position.y, body.position.z), Vector3.UP)
	_add_hurtbox(puppet, actor)
	enemy_bodies[actor.name] = puppet
	_enemy_timers[actor.name] = 1.5 + randf_range(0.0, 0.6)

func _refresh_dead() -> void:
	for actor in _npcs():
		if actor.get_node("VitalsComponent").is_dead and enemy_bodies.has(actor.name):
			var puppet:Node = enemy_bodies[actor.name]
			remove_child(puppet)
			puppet.queue_free()
			enemy_bodies.erase(actor.name)
			hurtboxes.erase(actor.name)
	# Every raider death earns Warden reputation once.
	for enemy in enemies:
		if enemy.get_node("VitalsComponent").is_dead and not _credited.has(str(enemy.name)):
			_credited[str(enemy.name)] = true
			CovenSystem.change_reputation(WARDENS, RAIDER_KILL_REP)
	_sync_markers()

func _sync_markers() -> void:
	if is_instance_valid(_markers):
		remove_child(_markers)
		_markers.queue_free()
	_markers = Node3D.new()
	add_child(_markers)
	if not cells[sector]: _marker(CENTERS[sector] + Vector3(0, 0.8, -12), Color("58cbd1"), "POWER CELL")
	if not crates[sector]: _marker(CENTERS[sector] + Vector3(-6, 0.6, 9), Color("cbb377"), "SUPPLY CACHE")
	for i in range(sector * 2, sector * 2 + 2):
		var enemy := enemies[i]
		if enemy.get_node("VitalsComponent").is_dead and enemy.get_node("InventoryComponent").currencies.get(&"scrap", 0) > 0:
			_marker(enemy.position + Vector3(0, 0.35, 0), Color("a67c4d"), "RAIDER PACK")
	if sector == 0: _marker(CENTERS[0] + Vector3(0, 0.7, 12), Color("79cc88"), "EXTRACTION")
	if sector == 0 and not warden.get_node("VitalsComponent").is_dead:
		var label := Label3D.new()
		label.text = "IVO — WARDENS (%s)" % warden_standing().to_upper()
		label.position = CENTERS[0] + WARDEN_POS + Vector3(0, 2.3, 0)
		label.font_size = 32
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_markers.add_child(label)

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
	if sector == 0 and pos.distance_to(CENTERS[0] + Vector3(0, 0.1, 12)) < 3 and cells.all(func(v): return v):
		extracted = true
		controller.release_trigger()
		body.set_physics_process(false)
		_message = "EXTRACTED — power restored. Enter to start a new run."
		if is_warden_member():
			(player.get_node("CovensComponent") as CovensComponent).promote(WARDENS)
			_message = "EXTRACTED — power restored. The Wardens promote you. Enter to start a new run."
		return true
	if not crates[sector] and pos.distance_to(CENTERS[sector] + Vector3(-6, 0.1, 9)) < 3:
		crates[sector] = true
		_inventory().add_ammo(&"rifle_round", 16)
		_inventory().add_money(10, &"scrap")
		supplies.medkit += 1
		supplies.food += 1
		supplies.water += 1
		_message = "Cache: 16 rounds, one medkit, food, water and 10 scrap."
		_sync_markers()
		return true
	if not cells[sector] and pos.distance_to(CENTERS[sector] + Vector3(0, 0.1, -12)) < 3:
		for i in range(sector * 2, sector * 2 + 2):
			if not enemies[i].get_node("VitalsComponent").is_dead:
				_message = "Clear the two raiders guarding this cell."
				return false
		cells[sector] = true
		_message = "Power cell secured. Recover both and return to extraction."
		_sync_markers()
		return true
	for i in range(sector * 2, sector * 2 + 2):
		var enemy := enemies[i]
		var inventory := enemy.get_node("InventoryComponent") as InventoryComponent
		if not enemy.get_node("VitalsComponent").is_dead or pos.distance_to(enemy.position) >= 3: continue
		var amount:int = inventory.currencies.get(&"scrap", 0)
		if amount <= 0: continue
		if not inventory.transfer_money_to(_inventory(), amount, &"scrap"): return false
		var rounds:int = inventory.remove_ammo(&"rifle_round", inventory.count_ammo(&"rifle_round"))
		_inventory().add_ammo(&"rifle_round", rounds)
		_message = "Scavenged %d scrap and %d reserve rounds." % [amount, rounds]
		_sync_markers()
		return true
	if sector == 0 and not warden.get_node("VitalsComponent").is_dead \
			and pos.distance_to(CENTERS[0] + WARDEN_POS) < 3:
		return talk_to_warden()
	_message = "Approach a cache, fallen raider, power cell, Warden or extraction beacon."
	return false

## Ivo's response depends on the Wardens' disposition toward the player:
## hostile refuses, neutral asks for proof, friendly trades, allied recruits.
func talk_to_warden() -> bool:
	match CovenSystem.get_reputation_disposition(WARDENS):
		Coven.Disposition.HOSTILE:
			_message = "Ivo: \"Walk away while you still can.\""
			return false
		Coven.Disposition.NEUTRAL:
			_message = "Ivo: \"Thin the raiders out and we'll talk trade.\" (Wardens %+d, Friendly at %d)" % [
				warden_reputation(), CovenSystem.get_coven(WARDENS).friendly_at]
			return false
	if CovenSystem.get_reputation_disposition(WARDENS) == Coven.Disposition.ALLIED and not is_warden_member():
		CovenSystem.join(player, WARDENS)
		supplies.medkit += 1
		_message = "Ivo: \"You fight like one of us. Welcome, Runner.\" (+1 medkit; Wardens joined)"
		return true
	if _inventory().currencies.get(&"scrap", 0) < TRADE_SCRAP or not _inventory().remove_money(TRADE_SCRAP, &"scrap"):
		_message = "Ivo: \"%d scrap buys %d rounds and a rad purge.\"" % [TRADE_SCRAP, TRADE_ROUNDS]
		return false
	_inventory().add_ammo(&"rifle_round", TRADE_ROUNDS)
	supplies.purge += 1
	_message = "Traded %d scrap for %d rounds and a rad purge." % [TRADE_SCRAP, TRADE_ROUNDS]
	return true

func use_supply(kind:String) -> bool:
	if not _can_act() or supplies.get(kind, 0) <= 0: return false
	if kind == "medkit" and _vitals().vitals.health < _vitals().vitals.max_health:
		_vitals().change_health(45)
	elif kind == "purge" and radiation > 0:
		radiation = maxf(0, radiation - 60)
	elif kind == "food" and _needs().get_need(&"hunger") < 1:
		_needs().satisfy_need(&"hunger", 0.6)
	elif kind == "water" and _needs().get_need(&"thirst") < 1:
		_needs().satisfy_need(&"thirst", 0.6)
	else: return false
	supplies[kind] -= 1
	_message = "Used " + kind + "."
	return true

func _physics_process(delta:float) -> void:
	if not ready_to_play or transitioning: return
	_cooldown = maxf(0, _cooldown - delta)
	_flash_time = maxf(0, _flash_time - delta)
	_flash.visible = _flash_time > 0
	camera.fov = lerpf(78, 55, controller.ads_progress)
	if _can_act():
		_step_hazard(delta)
		if ai_enabled: _step_enemies(delta)
	else:
		controller.release_trigger()
		body.set_physics_process(false)
		if _vitals().is_dead: _message = "YOU DIED — F9 restore / Enter restart"
	_update_hud()

func _step_hazard(delta:float) -> void:
	var offset:Vector3 = body.position - (CENTERS[sector] + Vector3(8, 0, -2))
	offset.y = 0
	if offset.length() < 4:
		radiation = minf(100, radiation + 9 * delta)
	if radiation >= 35: _vitals().change_health(-((radiation - 30) / 20.0) * delta)
	if _needs().get_need(&"hunger") <= 0.05: _vitals().change_health(-0.2 * delta)
	if _needs().get_need(&"thirst") <= 0.05: _vitals().change_health(-0.4 * delta)

func _step_enemies(delta:float) -> void:
	for enemy in _sector_npcs():
		if enemy.get_node("VitalsComponent").is_dead or not enemy_bodies.has(enemy.name): continue
		# Factions decide who fights: raiders always, Ivo only once the Wardens
		# turn hostile.
		if not _hostile_to_player(enemy): continue
		var puppet := enemy_bodies[enemy.name] as CharacterBody3D
		var offset := body.position - puppet.position
		offset.y = 0
		var weapon := enemy.get_node("WeaponComponent") as WeaponComponent
		_enemy_timers[enemy.name] = maxf(0, _enemy_timers.get(enemy.name, 0) - delta)
		if offset.length() > 24: continue
		var muzzle := puppet.global_position + Vector3(0, 1.4, 0)
		var exclusions:Array[RID] = [puppet.get_rid(), (hurtboxes[enemy.name] as SKHurtbox).get_rid()]
		var ray := PhysicsRayQueryParameters3D.create(muzzle, camera.global_position, 1 | 2 | 4 | 8, exclusions)
		ray.collide_with_areas = true
		var collision := get_world_3d().direct_space_state.intersect_ray(ray)
		var sight:bool = not collision.is_empty() and (collision.collider == body or collision.collider == hurtboxes[player.name])
		puppet.velocity = Vector3.ZERO
		if not sight or offset.length() > 13:
			puppet.velocity = offset.normalized() * 1.6
		elif offset.length() < 6:
			puppet.velocity = -offset.normalized() * 1.2
		puppet.velocity.y = -2
		puppet.move_and_slide()
		enemy.position = puppet.position
		if offset.length_squared() > 0.01:
			puppet.look_at(Vector3(body.position.x, puppet.position.y, body.position.z), Vector3.UP)
		# Out of sight the shot timer holds at a reaction delay, so an enemy that
		# spots the player (or rounds a corner) does not fire on the same frame.
		if not sight: _enemy_timers[enemy.name] = maxf(_enemy_timers[enemy.name], ENEMY_REACTION_TIME)
		if not sight or _enemy_timers[enemy.name] > 0: continue
		if weapon.get_ready_ammo() == 0:
			weapon.start_reload()
			continue
		if weapon.try_fire() == WeaponComponent.FireResult.FIRED:
			_enemy_timers[enemy.name] = 1.4 + randf_range(-0.2, 0.35) # desynchronise volleys
			HitPipeline.resolve_hitscan(get_world_3d().direct_space_state, muzzle, _enemy_aim(muzzle),
				raider_rifle.attack_action, str(enemy.name), raider_rifle.id, exclusions, weapon.get_damage_scale())
	if sector == 0 and enemy_bodies.has(warden.name) and not _hostile_to_player(warden):
		var ivo := enemy_bodies[warden.name] as Node3D
		ivo.look_at(Vector3(body.position.x, ivo.position.y, body.position.z), Vector3.UP)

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
			KEY_J: use_supply("purge")
			KEY_K: use_supply("food")
			KEY_L: use_supply("water")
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
	_message = "Dead Signal run saved." if success else "Save failed. The previous slot is preserved."
	return success

func load_run() -> bool:
	var success := SaveSystem.load_slot(save_slot) if not transitioning else false
	if not success: _message = "No valid Dead Signal save could be restored."
	return success

func save() -> Dictionary:
	return {"sector": sector, "selected": selected, "cells": cells.duplicate(), "crates": crates.duplicate(),
		"supplies": supplies.duplicate(), "radiation": radiation, "extracted": extracted,
		"yaw": body.rotation.y, "pitch": camera.rotation.x, "credited": _credited.keys()}

func load_data(data:Dictionary) -> void:
	sector = clampi(int(data.get("sector", 0)), 0, 1)
	var saved_cells:Variant = data.get("cells", [])
	var saved_crates:Variant = data.get("crates", [])
	for i in 2:
		cells[i] = bool(saved_cells[i]) if saved_cells is Array and saved_cells.size() > i else false
		crates[i] = bool(saved_crates[i]) if saved_crates is Array and saved_crates.size() > i else false
	# JSON snapshots deserialize numeric values as floats. Keep item counters
	# canonical so gameplay, snapshot comparisons and subsequent saves agree.
	var saved_supplies:Variant = data.get("supplies", {})
	if not saved_supplies is Dictionary: saved_supplies = {}
	supplies = {"medkit": maxi(0, int(saved_supplies.get("medkit", 2))), "purge": maxi(0, int(saved_supplies.get("purge", 1))),
		"food": maxi(0, int(saved_supplies.get("food", 2))), "water": maxi(0, int(saved_supplies.get("water", 2)))}
	radiation = clampf(float(data.get("radiation", 0)), 0, 100)
	if not is_finite(radiation): radiation = 0
	extracted = bool(data.get("extracted", false))
	_credited.clear()
	var saved_credit:Variant = data.get("credited", null)
	if saved_credit is Array:
		for ref in saved_credit: _credited[str(ref)] = true
	else: # older saves: raiders already dead were credited when they fell
		for enemy in enemies:
			if enemy.get_node("VitalsComponent").is_dead: _credited[str(enemy.name)] = true
	for actor:SKEntity in manager.entities.values():
		var weapon := actor.get_node("WeaponComponent") as WeaponComponent
		weapon.equipped = rifle if actor == player else raider_rifle
		weapon.try_restore_equipped()
	controller.release_trigger()
	controller.set_aiming(false)
	controller.recoil_accumulated = 0
	controller.ads_progress = 0
	select_weapon(int(data.get("selected", 0)))
	body.rotation.y = float(data.get("yaw", 0))
	camera.rotation.x = float(data.get("pitch", 0))
	_cooldown = 0
	_message = "EXTRACTED — power restored. Enter to start a new run." if extracted else "Run restored. Recover two cells and return to extraction."
	travel(sector, false)

func reset_data() -> void:
	load_data({})

func restart() -> void:
	if not transitioning: SaveSystem.restore_snapshot(_baseline.duplicate(true))

func _make_lighting() -> void:
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("7a7564")
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color("b6aa85")
	world.environment.ambient_light_energy = 0.65
	world.environment.fog_enabled = true
	world.environment.fog_light_color = Color("91846b")
	world.environment.fog_density = 0.009
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -25, 0)
	sun.light_color = Color("ffe0a3")
	sun.light_energy = 1.1
	add_child(sun)

func _make_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var panel := ColorRect.new()
	panel.color = Color(0.04, 0.06, 0.05, 0.88)
	panel.position = Vector2(20, 20)
	panel.size = Vector2(880, 226)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(panel)
	_hud = Label.new()
	_hud.position = Vector2(36, 30)
	_hud.add_theme_font_size_override("font_size", 18)
	canvas.add_child(_hud)
	_status = Label.new()
	_status.position = Vector2(36, 260)
	_status.add_theme_color_override("font_color", Color("efcc87"))
	canvas.add_child(_status)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	canvas.add_child(crosshair)

func _update_hud() -> void:
	var weapon := player.get_node("WeaponComponent") as WeaponComponent
	_hud.text = "DEAD SIGNAL / %s / CELLS %d OF 2\nHP %d   Stamina %d   RAD %d   Scrap %d\n%s   Ammo %d / %d   Condition %d%%   Medkits %d / Purge %d\nHunger %d%%   Hydration %d%%   Food %d / Water %d\nWARDENS %s (%+d)%s\nLMB fire  RMB aim  R reload  1 rifle  2 crowbar  E scavenge/talk\nH heal  J rad purge  K eat  L drink  Tab travel  F5/F9 save/load  Esc pause" % [
		["DUSTWAY", "SUBSTATION"][sector], int(cells[0]) + int(cells[1]),
		_vitals().vitals.health, _vitals().vitals.moxie, radiation, _inventory().currencies.get(&"scrap", 0),
		"RELOADING" if weapon._state == WeaponComponent.WeaponState.RELOADING else ("CARBINE" if selected == 0 else "CROWBAR"),
		weapon.get_ready_ammo(), weapon.get_reserve_ammo(), weapon.condition, supplies.medkit, supplies.purge,
		_needs().get_need(&"hunger") * 100, _needs().get_need(&"thirst") * 100, supplies.food, supplies.water,
		warden_standing().to_upper(), warden_reputation(),
		("   Rank: %s" % CovenSystem.get_coven(WARDENS).ranks.get(CovenSystem.get_rank(player, WARDENS), "")) if is_warden_member() else ""]
	_status.text = _message

func _exit_tree() -> void:
	if CovenSystem.disposition_changed.is_connected(_on_disposition_changed):
		CovenSystem.disposition_changed.disconnect(_on_disposition_changed)
	if CovenSystem.membership_changed.is_connected(_on_membership_changed):
		CovenSystem.membership_changed.disconnect(_on_membership_changed)
	CovenSystem.remove_coven(RAIDERS)
	CovenSystem.remove_coven(WARDENS)
	if is_instance_valid(body) and GameInfo.world_origin == body: GameInfo.world_origin = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _notification(what:int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and ready_to_play and is_instance_valid(pause_menu):
		pause_menu.open()

func _actor(id:String, pos:Vector3) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.form_id = &"wasteland_actor"
	actor.world = "dead_signal"
	actor.position = pos
	var vitals := VitalsComponent.new()
	vitals.moxie_recharge_rate = 8
	vitals.will_recharge_rate = 5
	for component in [vitals, DamageableComponent.new(), InventoryComponent.new(), WeaponComponent.new(), CombatantComponent.new(), DamagePolicy.new()]:
		actor.add_child(component)
	if id == "waste_player":
		var needs := NeedsComponent.new()
		needs.needs = {&"hunger": 1.0, &"thirst": 1.0}
		needs.decay_rates = {&"hunger": 0.004, &"thirst": 0.006}
		actor.add_child(needs)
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
