extends Node
## End-to-end input dispatch, isolated from player save slots.

var failures:int = 0

func _ready() -> void: _run.call_deferred()

func _check(condition:bool, message:String) -> void:
	if not condition: failures += 1; push_error(message)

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
	_check(false, "Modern scene did not settle.")

func _run() -> void:
	get_viewport().size = Vector2i(1280, 720)
	var game = load("res://modern.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "modern_input_smoke"
	add_child(game)
	await _settle(game)
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for frame in 20: await get_tree().physics_frame
	_check(game.controller.aiming and game.camera.fov < 58, "Right mouse must aim down sights.")
	_mouse(MOUSE_BUTTON_LEFT, true)
	for frame in 14: await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	var carbine_rounds:int = game._weapon().get_ready_ammo()
	_check(carbine_rounds < 30 and carbine_rounds >= 27, "Holding left mouse must release multiple automatic shots.")
	_check(game.enemies[0].get_node("VitalsComponent").vitals.health < 100, "Carbine input must hit the aimed guard.")
	await _key(KEY_2)
	_check(game.selected == 1 and game._weapon().get_ready_ammo() == 18, "2 must equip the independently loaded sidearm.")
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_check(game._weapon().get_ready_ammo() == 17, "The sidearm must spend one round per pull.")
	await _key(KEY_1)
	_check(game._weapon().get_ready_ammo() == carbine_rounds, "Switching back cannot refill the carbine.")
	await _key(KEY_B)
	_check(game.rifle.fire_mode == WeaponDefinition.FireMode.BURST, "B must select three-round burst.")
	await _key(KEY_R)
	for frame in 115: await get_tree().physics_frame
	_check(game._weapon().get_ready_ammo() == 31, "R must reload the selected carbine.")
	game._vitals().set_health(40)
	game.player.get_node("ModernProtection").armor = 20
	await _key(KEY_H)
	await _key(KEY_J)
	_check(game._vitals().vitals.health == 80 and game.supplies.medkit == 1, "H must consume a bandage.")
	_check(game.player.get_node("ModernProtection").armor == 70 and game.supplies.plate == 0, "J must consume an armor plate.")
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	await _key(KEY_E)
	_check(game.stations[0] and game.supplies.medkit == 2, "E must collect the aid station once.")
	var start:Vector3 = game.body.position
	Input.action_press(&"move_forward")
	for frame in 20: await get_tree().physics_frame
	Input.action_release(&"move_forward")
	_check(game.body.position.distance_to(start) > 0.25, "Movement must drive the actual player body.")
	await _key(KEY_F5)
	_check(FileAccess.file_exists("user://saves/modern_input_smoke.dat"), "F5 must commit the isolated slot.")
	game.supplies.medkit = 99
	await _key(KEY_TAB)
	await _settle(game)
	_check(game.sector == 1 and is_instance_valid(game.civilian_body), "Tab must stream the annex and civilian puppet.")
	await _key(KEY_F9)
	await _settle(game)
	_check(game.sector == 0 and game.supplies.medkit == 2 and game.stations[0], "F9 must restore sector and supplies.")
	_check(game.rifle.fire_mode == WeaponDefinition.FireMode.BURST, "F9 must preserve the selected carbine mode.")
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(get_tree().paused and game.pause_menu.visible, "Escape must open the modern pause menu.")
	game.pause_menu.close()
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/modern_input_smoke" + suffix)
	print("MODERN INPUT SMOKE: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
