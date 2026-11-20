extends Node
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
	_check(false, "Ship scene did not settle")
func _run() -> void:
	get_viewport().size = Vector2i(1280, 720)
	var game = load("res://scifi.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "scifi_input_smoke"
	add_child(game)
	await _settle(game)
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for frame in 20: await get_tree().physics_frame
	_check(game.controller.aiming and game.camera.fov < 58, "RMB must aim")
	_mouse(MOUSE_BUTTON_LEFT, true)
	for frame in 50: await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	_check(game.overheated[0] and game._weapon().get_ready_ammo() == 13, "Automatic fire must stop at six shots and overheat")
	_check(game.enemies[0].get_node("StarwardShield").shield < 30, "Pulse input must hit the sentry")
	await _key(KEY_K)
	_check(not game.overheated[0] and game.supplies.coolant == 1, "K must spend coolant and clear the hot lock")
	await _key(KEY_R)
	for frame in 110: await get_tree().physics_frame
	_check(game._weapon().get_ready_ammo() == 19 and game._weapon().get_reserve_ammo() == 48, "Reload must conserve pulse cells")
	await _key(KEY_2)
	_mouse(MOUSE_BUTTON_LEFT, true)
	await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_check(game.selected == 1 and game._weapon().get_ready_ammo() == 6, "2 and LMB must fire the ion item")
	await _key(KEY_1)
	_check(game._weapon().get_ready_ammo() == 19, "Swapping must not refill or drain the pulse gun")
	game._vitals().set_health(40)
	game.oxygen = 10
	await _key(KEY_H)
	await _key(KEY_J)
	_check(game._vitals().vitals.health == 80 and game.supplies.medkit == 1, "H must consume medgel")
	_check(game.oxygen >= 70 and game.supplies.oxygen == 1, "J must consume an oxygen canister")
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	await _key(KEY_E)
	_check(game.stations[0] and game.supplies.coolant == 2, "E must collect stores once")
	var start:Vector3 = game.body.position
	Input.action_press(&"move_forward")
	for frame in 20: await get_tree().physics_frame
	Input.action_release(&"move_forward")
	_check(game.body.position.distance_to(start) > 0.25, "WASD must drive the actual suit body")
	await _key(KEY_F5)
	_check(FileAccess.file_exists("user://saves/scifi_input_smoke.dat"), "F5 must commit the ship slot")
	await _key(KEY_TAB)
	await _settle(game)
	_check(game.sector == 1 and game.navigation_ready, "Tab must mount engineering and its navigation")
	game.supplies.coolant = 99
	await _key(KEY_F9)
	await _settle(game)
	_check(game.sector == 0 and game.supplies.coolant == 2 and game.stations[0], "F9 must restore ship and supplies")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(get_tree().paused and GameInfo.paused and game.pause_menu.visible, "Escape must freeze scene and world clock")
	game.pause_menu.close()
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/scifi_input_smoke" + suffix)
	print("SCIFI INPUT SMOKE: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
