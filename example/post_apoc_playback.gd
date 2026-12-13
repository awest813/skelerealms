extends Node
## Actual input playback, isolated from player save slots.

var failures:int = 0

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
	await get_tree().physics_frame
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().physics_frame

func _mouse(button:MouseButton, pressed:bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = Vector2(640, 360)
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _settle(game:Node) -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	_check(false, "Dead Signal scene did not settle.")

func _run() -> void:
	get_viewport().size = Vector2i(1280, 720)
	var game = load("res://post_apoc.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "post_apoc_input_smoke"
	add_child(game)
	await _settle(game)
	var weapon = game.player.get_node("WeaponComponent")
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for frame in 20: await get_tree().physics_frame
	_check(game.controller.aiming and game.camera.fov < 60, "Right click must aim down sights.")
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	_check(weapon.get_ready_ammo() == 8, "Left click must consume one chambered round.")
	_check(game.enemies[0].get_node("VitalsComponent").vitals.health < 69, "Rifle input must damage the aimed raider.")
	await _key(KEY_R)
	for frame in 110: await get_tree().physics_frame
	_check(weapon.get_ready_ammo() == 9 and weapon.get_reserve_ammo() == 35, "R must reload without creating ammunition.")
	await _key(KEY_2)
	_check(game.selected == 1 and game._crowbar_visual.visible, "2 must equip the visible crowbar.")
	await _key(KEY_1)
	game._vitals().set_health(40)
	await _key(KEY_H)
	_check(game._vitals().vitals.health == 85 and game.supplies.medkit == 1, "H must heal and consume one medkit.")
	game.radiation = 40
	await _key(KEY_J)
	_check(game.radiation == 0 and game.supplies.purge == 0, "J must consume the radiation treatment.")
	game._needs().set_need(&"hunger", 0.2)
	game._needs().set_need(&"thirst", 0.2)
	await _key(KEY_K)
	await _key(KEY_L)
	_check(game.supplies.food == 1 and game.supplies.water == 1, "Food and water input must consume one supply each.")
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	await _key(KEY_E)
	_check(game.crates[0] and game._inventory().count_ammo(&"rifle_round") == 51, "E must scavenge the nearby cache once.")
	game.body.position = game.CENTERS[0] + game.WARDEN_POS + Vector3(0, 0, -1.5)
	await _key(KEY_E)
	_check(game._message.begins_with("Ivo:") and game.warden_standing() == "Neutral", "E must talk to the neutral Warden.")
	_check(game._hud.text.contains("WARDENS NEUTRAL"), "The HUD must show Warden standing.")
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	var start:Vector3 = game.body.position
	Input.action_press(&"move_forward")
	for frame in 20: await get_tree().physics_frame
	Input.action_release(&"move_forward")
	_check(game.body.position.distance_to(start) > 0.25, "Movement must drive the player body.")
	await _key(KEY_F5)
	_check(FileAccess.file_exists("user://saves/post_apoc_input_smoke.dat"), "F5 must write the isolated save slot.")
	game.supplies.medkit = 99
	await _key(KEY_TAB)
	await _settle(game)
	_check(game.sector == 1, "Tab must stream the substation.")
	await _key(KEY_F9)
	await _settle(game)
	_check(game.sector == 0 and game.supplies.medkit == 2 and game.crates[0], "F9 must restore mission and consumable state.")
	# Pause uses an always-processing menu; process frames continue while the
	# simulation is frozen. Exercise Escape through actual event dispatch.
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(get_tree().paused and game.pause_menu.visible and not game.controller.trigger_held, "Escape must open the pause menu and clear firing.")
	game.pause_menu.close()
	_check(not get_tree().paused, "Resuming must release the menu-owned pause.")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/post_apoc_input_smoke" + suffix)
	print("POST APOC INPUT SMOKE: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
