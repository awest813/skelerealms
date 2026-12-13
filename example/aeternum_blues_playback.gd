extends Node

const Arsenal := preload("res://scripts/aeternum/arsenal.gd")
const Opening := preload("res://aeternum_blues.tscn")
const Ridge := preload("res://scripts/aeternum/cedar_ridge.gd")
const SLOT := "aeternum_opening_playback"
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(condition:bool, message:String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func _key(code:Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame


func _frames(count:int) -> void:
	for frame in count:
		await get_tree().physics_frame


func _move_fixture(game:Node3D, point:Vector3) -> void:
	game.body.position = point + Vector3.UP * 0.04
	game.body.velocity = Vector3.ZERO
	await _frames(3)


func _click() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _spawn() -> Node3D:
	var game := Opening.instantiate() as Node3D
	game.ai_enabled = false
	game.save_slot = SLOT
	add_child(game)
	game.conversation_camera.transition_seconds = 0
	return game


func _run() -> void:
	get_viewport().size = Vector2i(1152, 648)
	var game := _spawn()
	_check(game._olivia_animation != null and game._olivia_animation.assigned_animation == &"idle",
		"Olivia's imported rig starts in its idle animation")
	for presentation:SKActorPresentation in game.husk_presentations:
		var animation := presentation.animation_player
		_check(animation != null and animation.has_animation(&"fall") and animation.has_animation(&"walk")
			and animation.has_animation(&"hit") and animation.has_animation(&"lunge"),
			"Both Husks have the imported combat and locomotion animations")
	await _key(KEY_M)
	_check(game.pda.visible and get_tree().paused, "Map opens on the wrist terminal")
	_check(not game.pda._map.is_player_position_visible() and not game.pda._map.allow_waypoints,
		"The starting sketch has no live position or pinning")
	var starting_markers:Array = game.pda._map.get_visible_markers()
	_check(starting_markers.size() == 1 and starting_markers[0].id == &"bunker",
		"The first map labels only the bunker")
	_check(not game._hud.minimap.visible, "The minimap stays hidden before the receiver is installed")
	await _key(KEY_ESCAPE)
	Input.action_press(&"move_forward")
	await _frames(105)
	Input.action_release(&"move_forward")
	_check(game.body.position.z < Ridge.START.z - 4.0, "Walking reaches the quarry exit")
	await _key(KEY_E)
	_check(game.briefed, "Interacting at the exit collects the seed packet")
	await _key(KEY_3)
	_check(game.selected == Arsenal.RIFLE, "A gun cannot be equipped before recovery")
	await _move_fixture(game, Ridge.SIDEARM)
	await _key(KEY_E)
	await _key(KEY_E)
	await _key(KEY_3)
	var sidearm:WeaponComponent = game.weapon()
	_check(game.selected == Arsenal.PISTOL and sidearm.get_ready_ammo() == 7 and sidearm.get_reserve_ammo() == 8,
		"The bunker cache grants the sidearm and one spare ammo stack")
	_click()
	_check(sidearm.get_ready_ammo() == 6, "The sidearm consumes a matching cartridge")
	await _key(KEY_R)
	await _frames(90)
	_check(sidearm.get_ready_ammo() == 7 and sidearm.get_reserve_ammo() == 7,
		"Reloading the sidearm transfers one round from its own spare stack")
	_click()
	await _move_fixture(game, Ridge.LOCKER)
	await _key(KEY_E)
	_check(not game.gps, "The survey locker is gated before the farm visit and Olivia's deal")
	await _move_fixture(game, Ridge.FARM)
	_check(game.maps.is_discovered(game.WORLD, &"farm"), "Reaching the farm surveys its landmark")
	await _move_fixture(game, Ridge.OLIVIA)
	await _key(KEY_E)
	_check(DialogueSystem.is_in_dialogue() and get_viewport().get_camera_3d() != game.camera,
		"Olivia opens a framed conversation")
	_check(game._olivia_animation.assigned_animation == &"talk" and game._olivia_animation.can_process(),
		"Olivia talks while the conversation has paused gameplay")
	var conversation := game.menus._menus[&"conversation"] as SKConversationPanel
	if conversation._options.get_child_count() > 0:
		conversation._options.get_child(0).pressed.emit()
	_check(game.olivia_agreed, "The choice button accepts Olivia's trade")
	await _key(KEY_ESCAPE)
	_check(get_viewport().get_camera_3d() == game.camera and not get_tree().paused, "Leaving the conversation restores player control")
	await _move_fixture(game, Ridge.LOCKER)
	await _key(KEY_E)
	await _key(KEY_M)
	_check(game.gps and game.pda._map.allow_waypoints and game.pda._map.is_player_position_visible(),
		"Installing the receiver enables GPS on surveyed ground")
	var bypassed_road := Vector3(11, 0, -17)
	_check(not game.maps.is_position_revealed(game.WORLD, bypassed_road),
		"Discovering both landmarks does not uncover a bypassed road segment")
	var pin := InputEventMouseButton.new()
	pin.button_index = MOUSE_BUTTON_LEFT
	pin.pressed = true
	pin.position = game.pda._map.world_to_map(Vector3(32, 0, 8))
	game.pda._map._gui_input(pin)
	_check(game.maps.get_waypoint(game.WORLD) == null, "Uncharted ground cannot be pinned")
	pin.position = game.pda._map.world_to_map(Ridge.WELL)
	game.pda._map._gui_input(pin)
	_check(game.maps.get_waypoint(game.WORLD) is Vector3, "The receiver supports a player waypoint")
	await _key(KEY_ESCAPE)
	_check(game._hud.minimap.visible and game._hud.minimap.is_player_position_visible(),
		"The HUD minimap activates on surveyed ground")
	await _move_fixture(game, Vector3(32, 0, 8))
	_check(not game._hud.minimap.is_player_position_visible()
		and game._hud.minimap.visible_bounds() == Ridge.MAP_BOUNDS,
		"The minimap neither shows nor follows the player off surveyed ground")
	await _key(KEY_M)
	_check(not game.pda._map.is_player_position_visible(), "The PDA also loses its live fix off surveyed ground")
	await _key(KEY_ESCAPE)
	await _move_fixture(game, bypassed_road)
	_check(game.maps.is_position_revealed(game.WORLD, bypassed_road)
		and game._hud.minimap.is_player_position_visible(), "Walking a road segment charts it for both views")
	await _move_fixture(game, Ridge.WELL)
	await _key(KEY_E)
	_check(game.well_ready and game.ridge.well_light.emission.g > 0.5, "Olivia's gasket repairs the well and lights its indicator")
	await _move_fixture(game, Ridge.SHOTGUN)
	await _key(KEY_E)
	await _key(KEY_4)
	var shotgun:WeaponComponent = game.weapon()
	_check(game.selected == Arsenal.SHOTGUN and shotgun.get_ready_ammo() == 2 and shotgun.get_reserve_ammo() == 4,
		"The barn cache gives the shotgun and the matching shells")
	game.camera.look_at(game.camera.global_position + Vector3(0, 1, -1))
	_click()
	_check(shotgun.get_ready_ammo() == 1 and shotgun.get_reserve_ammo() == 4,
		"A shotgun blast consumes one shell across all pellet rays")
	await _key(KEY_1)
	await _move_fixture(game, Ridge.PLOT)
	await _key(KEY_E)
	_check(not game.planted, "The plot refuses planting while either Husk lives")
	var loaded:int = game.weapon().get_ready_ammo()
	await _move_fixture(game, Vector3(-9, 0, -22))
	game.camera.look_at(game.husks[0].global_position + Vector3.UP * 1.25)
	await _frames(2)
	_click()
	await _frames(25)
	_click()
	await _frames(25)
	_check(game._vitals(game.enemies[0]).is_dead and game.weapon().get_ready_ammo() == loaded - 2,
		"Two aimed rifle hits kill the first Husk and consume two rounds")
	_check(game.husk_presentations[0].animation_player.assigned_animation == &"fall" and game.husks[0].visible
		and game.husks[0].collision_layer == 0, "A defeated Husk falls and stops blocking movement")
	_check(game.husk_presentations[1].active and game.ridge.disturbed_soil[1].visible and not game.ridge.husk_mounds[1].visible,
		"Rifle noise wakes the other Husk and leaves disturbed earth at its mound")
	await _move_fixture(game, Vector3(-6, 0, -24))
	game.camera.look_at(game.husks[1].global_position + Vector3.UP * 1.25)
	await _key(KEY_2)
	_check(game.selected == 1, "The gear shortcut switches to the hatchet")
	var stamina:float = game._vitals(game.player).vitals.moxie
	_click()
	_check(game._vitals(game.player).vitals.moxie < stamina, "A hatchet swing costs stamina")
	await _frames(32)
	_click()
	await _frames(32)
	_click()
	_check(game._field_clear(), "Three aimed hatchet swings kill the second Husk")
	await _move_fixture(game, Ridge.PLOT)
	await _key(KEY_E)
	_check(game.planted and game.ridge.crops.visible, "The restored and cleared plot shows planted crops")
	game.body.rotation.y = 0.8
	await _key(KEY_F5)
	var saved_position:Vector3 = game.body.position
	_check(FileAccess.file_exists("user://saves/" + SLOT + ".dat"), "F5 writes the prototype save")
	game.queue_free()
	await get_tree().process_frame
	await _frames(2)
	game = _spawn()
	await _key(KEY_F9)
	_check(game.planted and game.ridge.crops.visible and game.gps and game._field_clear(), "F9 restores the completed opening in a fresh scene")
	_check(game.ridge.well_light.emission.g > 0.5, "Quicksave restores the solar well's powered indicator")
	_check(game.husks[0].visible and game.husk_presentations[0].animation_player.assigned_animation == &"fall"
		and not game.husk_presentations[0].animation_player.is_playing(), "Loading a defeated Husk restores its settled corpse pose")
	for puppet:CharacterBody3D in game.husks:
		var hurt := puppet.get_child(-1) as SKHurtbox
		_check(puppet.collision_layer == 0 and puppet.collision_mask == 0
			and hurt.collision_layer == 0 and hurt.collision_mask == 0,
			"Restored corpses do not block movement or catch hits")
	_check(game.weapon().get_ready_ammo() == loaded - 2 and game.selected == Arsenal.HATCHET, "The save restores rifle ammo and selected gear")
	_check(game.carries_weapon(Arsenal.PISTOL) and game.carries_weapon(Arsenal.SHOTGUN), "The save restores both firearm pickups")
	var restored_pistol:WeaponComponent = game.gun_in_slot(Arsenal.PISTOL)
	var restored_shotgun:WeaponComponent = game.gun_in_slot(Arsenal.SHOTGUN)
	_check(restored_pistol.get_ready_ammo() == 6 and restored_pistol.get_reserve_ammo() == 7
		and restored_shotgun.get_ready_ammo() == 1 and restored_shotgun.get_reserve_ammo() == 4, "The save restores each firearm's loaded and spare ammo")
	await _key(KEY_I)
	_check(game.pda._gear[Arsenal.PISTOL].visible and game.pda._gear[Arsenal.SHOTGUN].visible, "Pack lists recovered guns")
	await _key(KEY_ESCAPE)
	_check(game.body.position.distance_to(saved_position) < 0.1 and is_equal_approx(game.body.rotation.y, 0.8), "The save restores position and facing")
	_check(game.maps.is_discovered(game.WORLD, &"farm") and game.maps.get_waypoint(game.WORLD) is Vector3
		and game.maps.is_position_revealed(game.WORLD, bypassed_road), "The save restores surveyed road segments and the waypoint")
	var legacy:Dictionary = game._baseline.duplicate(true)
	legacy.other_data[String(game.name)]["awake"] = [true, false]
	for enemy:SKEntity in game.enemies:
		legacy.entity_data[String(enemy.name)].components.erase("SKActorPresentation")
	legacy.entity_data[String(game.enemies[0].name)].components.VitalsComponent.health = 0.0
	_check(SaveSystem.restore_snapshot(legacy), "The opening loads an older save with scene activation flags")
	_check(game.husk_presentations[0].active and game.husks[0].visible and game.husks[0].collision_layer == 0
		and not game.husk_presentations[1].active and not game.husks[1].visible,
		"Legacy saves preserve an emerged corpse and a dormant Husk")
	await _key(KEY_ENTER)
	_check(not game.planted and not game.gps and not game.briefed and not game.husk_presentations[0].active and not game.husk_presentations[1].active
		and game.weapon().get_ready_ammo() == loaded and not game.maps.is_discovered(game.WORLD, &"farm")
		and not game.carries_weapon(Arsenal.PISTOL) and not game.carries_weapon(Arsenal.SHOTGUN), "Enter restores a fresh run")
	await _move_fixture(game, Ridge.QUARRY)
	await _key(KEY_E)
	await _move_fixture(game, Ridge.SHOTGUN)
	await _key(KEY_E)
	await _key(KEY_4)
	await _move_fixture(game, Vector3(-8, 0, -22))
	game.camera.look_at(game.husks[0].global_position + Vector3.UP * 1.2)
	await _frames(2)
	_click()
	await _frames(2)
	_check(game._vitals(game.enemies[0]).is_dead, "A centered close shotgun blast delivers enough pellets to kill a Husk")
	game.queue_free()
	await get_tree().process_frame
	await _frames(2)
	for suffix in [".dat", ".dat.bak"]:
		DirAccess.remove_absolute("user://saves/" + SLOT + suffix)
	print("AETERNUM INPUT: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
