extends Node
## Keyboard/mouse dispatch against the real encounter, in an isolated save slot.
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
	_check(false, "Zombie scene did not settle")
func _run() -> void:
	get_viewport().size = Vector2i(1280, 720)
	var game = load("res://zombie.tscn").instantiate()
	game.ai_enabled = false
	game.save_slot = "zombie_input_smoke"
	add_child(game)
	await _settle(game)
	game.rifle.spread = 0
	game.rifle.ads_spread = 0
	game.rifle.recoil = 0
	game.camera.look_at(game.enemies[2].position + Vector3(0, 0.9, 0), Vector3.UP)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for frame in 20: await get_tree().physics_frame
	_check(game.controller.aiming and game.camera.fov < 58, "RMB must aim down sights")
	_mouse(MOUSE_BUTTON_LEFT, true)
	for frame in 20: await get_tree().physics_frame
	_mouse(MOUSE_BUTTON_LEFT, false)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	var weapon:WeaponComponent = game.player.get_node("WeaponComponent")
	_check(weapon.get_ready_ammo() == 8, "Semi-auto must spend one round per pull")
	_check(game.enemies[2].get_node("VitalsComponent").vitals.health < 100, "Real mouse input must damage infected")
	_check(not game.alerts.is_empty(), "Gunfire must alert the horde")
	await _key(KEY_2)
	_check(game.selected == 1, "2 must select the silent crowbar")
	await _key(KEY_1)
	await _key(KEY_R)
	for frame in 105: await get_tree().physics_frame
	_check(weapon.get_ready_ammo() == 9 and weapon.get_reserve_ammo() == 35, "Reload must conserve rounds")
	game._vitals().set_health(40)
	game.infection = 40
	await _key(KEY_H)
	await _key(KEY_J)
	_check(game._vitals().vitals.health == 85 and game.supplies.medkit == 1, "H must consume a medkit")
	_check(game.infection == 0 and game.supplies.antidote == 0, "J must consume an antidote")
	await _key(KEY_G)
	_check(game.supplies.lure == 2, "G must consume one noisemaker")
	game.body.position = game.CENTERS[0] + Vector3(-6, 0.1, 9)
	await _key(KEY_E)
	_check(game.crates[0] and game.supplies.lure == 3, "E must collect the one-time cache")
	var start:Vector3 = game.body.position
	Input.action_press(&"move_forward")
	for frame in 20: await get_tree().physics_frame
	Input.action_release(&"move_forward")
	_check(game.body.position.distance_to(start) > 0.25, "Actual movement must move the survivor")
	await _key(KEY_F5)
	_check(FileAccess.file_exists("user://saves/zombie_input_smoke.dat"), "F5 must commit a save")
	await _key(KEY_TAB)
	await _settle(game)
	_check(game.sector == 1 and game.enemy_bodies.size() == 6, "Tab must stream the second horde")
	game.supplies.lure = 99
	await _key(KEY_F9)
	await _settle(game)
	_check(game.sector == 0 and game.supplies.lure == 3 and game.crates[0], "F9 must restore sector, supplies and cache")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	Input.parse_input_event(escape)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(get_tree().paused and game.pause_menu.visible and GameInfo.paused, "Escape must freeze scene and world clock")
	game.pause_menu.close()
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]: DirAccess.remove_absolute("user://saves/zombie_input_smoke" + suffix)
	print("ZOMBIE INPUT SMOKE: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
