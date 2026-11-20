extends Node
## End-to-end input playback through the scene's actual event/controller paths.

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
	event.position = get_viewport().get_visible_rect().size / 2
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _settle(game:Node) -> void:
	for frame in 600:
		await get_tree().process_frame
		if game.ready_to_play and not game.transitioning: return
	_check(false, "Fantasy input scene did not settle.")

func _run() -> void:
	get_viewport().size = Vector2i(1280, 720)
	var game = (load("res://fantasy.tscn") as PackedScene).instantiate()
	game.ai_enabled = false
	game.save_slot = "fantasy_input_smoke"
	add_child(game)
	await _settle(game)
	await _key(KEY_3)
	_check(game.selected == 2, "3 must select the ember spell through input dispatch.")
	game.camera.look_at(game.enemies[0].position + Vector3(0, 0.9, 0), Vector3.UP)
	_mouse(MOUSE_BUTTON_LEFT, true)
	_mouse(MOUSE_BUTTON_LEFT, false)
	await get_tree().physics_frame
	_check(game.enemies[0].get_node("VitalsComponent").vitals.health == 66.0, "Left click must deliver the selected spell.")
	_check(game._vitals().vitals.will < 90, "Spell input must pay mana.")
	await _key(KEY_2)
	for frame in 60: await get_tree().physics_frame
	_check(game.selected == 1, "2 must select the bow.")
	_mouse(MOUSE_BUTTON_LEFT, true)
	_mouse(MOUSE_BUTTON_LEFT, false)
	for frame in 60: await get_tree().physics_frame
	_check(game.enemies[0].get_node("VitalsComponent").vitals.health == 42.0, "Bow input must deliver a physical arrow.")
	_check(game.player.get_node("WeaponComponent").get_total_ammo() == 11, "Bow input must consume exactly one arrow.")
	await _key(KEY_1)
	_mouse(MOUSE_BUTTON_RIGHT, true)
	for frame in 2: await get_tree().physics_frame
	_check(game.player.get_node("CombatantComponent").blocking, "Right mouse must block with the sword.")
	_mouse(MOUSE_BUTTON_RIGHT, false)
	var start:Vector3 = game.body.position
	Input.action_press(&"move_forward")
	for frame in 20: await get_tree().physics_frame
	Input.action_release(&"move_forward")
	_check(game.body.position.distance_to(start) > 0.25, "The movement action must move the actual player body.")
	await _key(KEY_F5)
	_check(FileAccess.file_exists("user://saves/fantasy_input_smoke.dat"), "F5 must write the dedicated save slot.")
	game.player.get_node("InventoryComponent").add_money(777, &"gold")
	await _key(KEY_TAB)
	await _settle(game)
	_check(game.room == 1, "Tab must travel to the other room.")
	await _key(KEY_F9)
	await _settle(game)
	_check(game.room == 0, "F9 must restore the saved room.")
	_check(game.player.get_node("InventoryComponent").currencies.get(&"gold", 0) == 0, "F9 must restore inventory state.")
	await game.streamer.stop_and_wait()
	game.queue_free()
	await get_tree().process_frame
	for suffix in [".dat", ".dat.bak"]:
		DirAccess.remove_absolute("user://saves/fantasy_input_smoke" + suffix)
	print("FANTASY INPUT SMOKE: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
