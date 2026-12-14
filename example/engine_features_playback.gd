extends Node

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


func _run() -> void:
	get_viewport().size = Vector2i(1152, 648)
	var game := (load("res://engine_features.tscn") as PackedScene).instantiate()
	add_child(game)
	for frame in 360:
		await get_tree().process_frame
		if not GameInfo.is_loading and game.world_loader.get_child_count() > 0 and get_viewport().get_camera_3d():
			break
	var original := get_viewport().get_camera_3d()
	_check(is_instance_valid(original), "Feature demo must spawn the normal player camera")
	game._conversation_camera.transition_seconds = 0
	await _key(KEY_T)
	_check(DialogueSystem.is_in_dialogue() and get_tree().paused, "Talk must open the conversation panel and pause gameplay")
	_check(get_viewport().get_camera_3d() != original, "Talk must activate the framed camera")
	var conversation := game._service._menus[&"conversation"] as SKConversationPanel
	_check(conversation._options.get_child_count() >= 2, "Conversation must expose a choice and an exit")
	if conversation._options.get_child_count() >= 2:
		conversation._options.get_child(0).pressed.emit()
		_check(conversation._line.text.contains("quick-save"), "The choice button must advance dialogue")
	await _key(KEY_ESCAPE)
	_check(not DialogueSystem.is_in_dialogue() and not get_tree().paused, "Escape must end the conversation and resume gameplay")
	_check(get_viewport().get_camera_3d() == original, "Ending the conversation must restore the player camera")
	await _key(KEY_M)
	_check(game._map_page.visible and game._minimap.visible, "Map key must open the map while retaining the minimap")
	await _key(KEY_ESCAPE)
	await _key(KEY_O)
	var mods := game._service._menus.get(&"mods") as SKModsPanel
	_check(mods != null and mods.visible and get_tree().paused and mods._empty.visible, "Mods key opens the empty session report")
	await _key(KEY_ESCAPE)
	_check(not game._service.is_menu_open() and not get_tree().paused, "Escape closes the mod report and resumes gameplay")
	await _key(KEY_R)
	_check(CompanionSystem.get_party().has(&"guard"), "Recruit key must add the guard to the party")
	await _key(KEY_H)
	_check(not CompanionSystem.get_companion(&"guard").following, "Wait order must persist on the component")
	await _key(KEY_I)
	_check(game._inventory_browser.visible and game._inventory_browser._destination != null, "Inventory must expose the nearby follower pack")
	await _key(KEY_ESCAPE)
	await _key(KEY_B)
	_check(game._settlement.building_at(&"Bench") == &"workbench", "Build key must place the bench")
	_check(game._inventory(&"player").currencies.get(&"credits") == 20, "Build must debit ten credits")
	await _key(KEY_C)
	_check(game._inventory_browser.visible and game._inventory_browser._inventory == game._settlement.storage, "Storage key must open the settlement inventory")
	await _key(KEY_ESCAPE)
	const SLOT := "engine_features_playback"
	_check(SaveSystem.save(SLOT), "Feature state must save")
	game._settlement.dismantle(&"Bench")
	CompanionSystem.dismiss(&"guard", false)
	_check(SaveSystem.load_slot(SLOT), "Feature state must reload")
	_check(game._settlement.building_at(&"Bench") == &"workbench", "Restore must remount the bench")
	var guard := CompanionSystem.get_companion(&"guard")
	_check(guard.recruited and not guard.following, "Restore must recover follower orders")
	game.queue_free()
	await get_tree().process_frame
	await get_tree().physics_frame
	for suffix in [".dat", ".dat.bak"]:
		DirAccess.remove_absolute("user://saves/" + SLOT + suffix)
	print("ENGINE FEATURES INPUT: %d failures" % failures)
	get_tree().quit(0 if failures == 0 else 1)
