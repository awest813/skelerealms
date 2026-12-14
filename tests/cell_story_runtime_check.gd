extends Node
## Runs the saved content from the editor authoring fixture in a new game.

var _passed := true


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var manager := SKEntityManager.new()
	add_child(manager)
	var room_scene := load("res://authoring_room.tscn") as PackedScene
	var room := room_scene.instantiate()
	add_child(room)
	await get_tree().process_frame
	var guide := _find_guide(manager)
	_check(guide != null, "The room spawns its authored NPC")
	if guide == null:
		get_tree().quit(1)
		return
	var inventory := guide.get_component("InventoryComponent") as InventoryComponent
	_check(inventory.get_items_of_form("authoring_supplies").size() == 1, "The NPC gets its authored starting loot")
	_check(DialogueSystem.has_dialogue(&"authoring_offer"), "The story catalog installs the conversation at startup")
	_check(QuestSystem.get_quest_status(&"authoring_quest") == "inactive", "The story catalog installs an inactive quest")
	var interaction := guide.get_component("InteractiveComponent") as InteractiveComponent
	interaction.interact("stranger")
	_check(not DialogueSystem.is_in_dialogue(), "An unrelated actor cannot open the player's conversation")
	interaction.interactible = false
	interaction.interact_by_player()
	_check(not DialogueSystem.is_in_dialogue(), "A disabled interaction cannot start a conversation")
	interaction.interactible = true
	var player := SKEntity.new()
	player.name = &"story_test_player"
	player.world = "__test_unloaded__"
	player.add_child(PlayerComponent.new())
	manager._add_entity_raw(player)
	interaction.interact(player.name)
	var session := DialogueSystem.active_session
	_check(session != null and SKUIManager.is_menu_open(), "The player interaction opens the stock conversation menu")
	interaction.interact_by_player()
	_check(session != null and DialogueSystem.active_session == session, "A second interaction preserves the active conversation")
	var panel := SKUIManager._menus.get(&"conversation") as SKConversationPanel
	var button := panel._options.get_child(0) as Button if panel and panel._options.get_child_count() > 0 else null
	_check(button != null and button.text == "I'll deliver them.", "The stock panel displays the authored choice")
	if button:
		button.pressed.emit()
	_check(QuestSystem.get_quest_status(&"authoring_quest") == "active", "The authored choice activates its quest")
	_check(not SKUIManager.is_menu_open() and not DialogueSystem.is_in_dialogue(), "Ending the conversation closes its menu")
	interaction.interact_by_player()
	var dialogue_save:Dictionary = JSON.parse_string(JSON.stringify(DialogueSystem.save()))
	var quest_save:Dictionary = JSON.parse_string(JSON.stringify(QuestSystem.save()))
	DialogueSystem.end_dialogue()
	QuestSystem.reset_data()
	QuestSystem.load_data(quest_save)
	DialogueSystem.load_data(dialogue_save)
	SaveSystem.load_complete.emit()
	_check(QuestSystem.get_quest_status(&"authoring_quest") == "active", "The registered quest restores from saved state")
	_check(DialogueSystem.is_in_dialogue() and SKUIManager.is_menu_open(), "A saved conversation restores its stock panel")
	DialogueSystem.end_dialogue()
	room.free()
	add_child(room_scene.instantiate())
	var count := 0
	for actor in manager.get_children():
		if actor is SKEntity and actor.form_id == &"authoring_guide":
			count += 1
	_check(count == 1, "Re-entering the room does not duplicate its one-shot NPC")
	ModLoader._load_all_mods()
	_check(ModLoader.loaded_mods == [&"story_base", &"story_patch"], "Mounted mod packs follow dependency order")
	var patched := DialogueSystem.start_dialogue(&"authoring_offer")
	_check(patched != null and patched.text == "Patch pack", "The dependent mod overrides the intended saved record")
	DialogueSystem.end_dialogue()
	_check_mod_report()
	await _check_magic_runtime(manager)
	_check_perk_runtime(manager)
	await _check_navigation_preview()
	if _passed:
		print("CELL STORY RUNTIME: PASS")
	get_tree().quit(0 if _passed else 1)


func _check_mod_report() -> void:
	SKUIManager.open_mods()
	var panel := SKUIManager._menus.get(&"mods") as SKModsPanel
	if not panel:
		_check(false, "The stock Mods menu is registered")
		return
	var order := panel._table.get_root()
	_check(order.get_child_count() == 2 and order.get_child(0).get_text(2) == "story_base"
		and order.get_child(1).get_text(2) == "story_patch" and order.get_child(1).get_text(3) == "story_base",
		"The Mods menu shows applied load order and the dependency")
	panel._tabs.current_tab = 1
	var changes := panel._table.get_root()
	_check(changes.get_child_count() == 2 and changes.get_child(1).get_text(2) == "story_base"
		and changes.get_child(0).get_text(3) == "story_patch", "The report shows the override chain and current provider")
	const FOLDER := "user://mod_report_fixture"
	const PATH := FOLDER + "/blocked.tres"
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var blocked := ModManifest.new()
	blocked.mod_id = &"blocked_story"
	blocked.dependencies = [&"missing_story"]
	_check(ResourceSaver.save(blocked, PATH) == OK, "The blocked mod fixture saves")
	var old_path:Variant = ProjectSettings.get_setting("skelerealms/mods_path", "res://mods")
	ProjectSettings.set_setting("skelerealms/mods_path", FOLDER)
	ModLoader._load_all_mods()
	ProjectSettings.set_setting("skelerealms/mods_path", old_path)
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(FOLDER)
	_check(panel._table.get_root().get_child_count() == 2, "Rescanning retains the override history")
	panel._tabs.current_tab = 2
	var problems := panel._table.get_root()
	_check(problems.get_child_count() == 1 and problems.get_child(0).get_text(1).contains("missing_story"),
		"The Mods menu explains which dependency blocked the mod")
	panel._search.text = "unmatched filter"
	panel._search.text_changed.emit(panel._search.text)
	_check(panel._empty.visible and panel._empty.text.contains("No matches"), "Filtering distinguishes no matches from no problems")
	SKUIManager.close_top_menu()
	_check(not get_tree().paused, "Closing the Mods menu restores gameplay")


func _find_guide(manager:SKEntityManager) -> SKEntity:
	for actor in manager.get_children():
		if actor is SKEntity and actor.form_id == &"authoring_guide":
			return actor
	return null


func _check_magic_runtime(manager:SKEntityManager) -> void:
	var spell := ResourceLoader.load("res://mending_spell.tres") as EffectSpell
	_check(spell != null and SkeleRealmsGlobal.status_effects.has(&"mending_focus"),
		"The authored spell and startup registry are available in a new game")
	if not spell:
		return
	var actor := _magic_actor(manager, &"magic_test_caster")
	var target := _magic_actor(manager, &"magic_test_target")
	var hand := SpellHand.new()
	hand.position = Vector3(80, 0, 80)
	actor.add_child(hand)
	hand.entity = actor
	var caster_vitals := actor.get_node("VitalsComponent") as VitalsComponent
	var caster_effects := actor.get_node("EffectsComponent") as EffectsComponent
	hand.load_spell(spell)
	caster_vitals.set_will(5.0)
	hand.cast_spell()
	_check(caster_vitals.vitals.will == 5.0 and caster_effects.host.effects.is_empty(), "A spell cannot cast with insufficient will")
	caster_vitals.set_will(20.0)
	caster_vitals.set_health(40.0)
	hand.cast_spell()
	var applied := caster_effects.host.effects.has(&"mending_focus")
	caster_effects.host._process(3.0)
	_check(applied and caster_vitals.vitals.will == 10.0 and caster_vitals.vitals.health == 48.0
		and caster_effects.host.effects.is_empty(), "A self cast pays its cost and ticks only for the saved duration")
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	body.add_child(shape)
	body.position = hand.position + Vector3(0, 0, -4)
	target.add_child(body)
	spell.delivery = EffectSpell.Delivery.AIMED
	hand.load_spell(spell)
	await get_tree().physics_frame
	await get_tree().physics_frame
	hand.cast_spell()
	await get_tree().physics_frame
	await get_tree().process_frame
	var target_effects := target.get_node("EffectsComponent") as EffectsComponent
	_check(target_effects.host.effects.has(&"mending_focus") and caster_effects.host.effects.is_empty(),
		"An aimed cast applies the authored effect to a modern EffectsComponent on the hit actor")
	manager.remove_entity(actor.name)
	manager.remove_entity(target.name)
	await get_tree().physics_frame
	await get_tree().process_frame


func _magic_actor(manager:SKEntityManager, id:StringName) -> SKEntity:
	var actor := SKEntity.new()
	actor.name = id
	actor.add_child(VitalsComponent.new())
	actor.add_child(EffectsComponent.new())
	manager._add_entity_raw(actor)
	actor.set_process(false)
	actor.get_node("VitalsComponent").set_process(false)
	actor.get_node("EffectsComponent").host.set_process(false)
	return actor


func _check_perk_runtime(manager:SKEntityManager) -> void:
	_check(PerkSystem.has_perk(&"steady_hands") and PerkSystem.has_perk(&"field_surgeon"),
		"Perks registered through Content Browser are installed at game startup")
	var actor := SKEntity.new()
	actor.name = &"perk_test_actor"
	var skills := SkillsComponent.new()
	var tracking := PerkComponent.new()
	var vitals := VitalsComponent.new()
	actor.add_child(skills)
	actor.add_child(tracking)
	actor.add_child(vitals)
	manager._add_entity_raw(actor)
	tracking.perk_points = 2
	skills.level = 2
	var level_gate:Dictionary = PerkSystem.can_take(actor, &"field_surgeon")
	skills.level = 3
	var prerequisite_gate:Dictionary = PerkSystem.can_take(actor, &"field_surgeon")
	_check(not level_gate.ok and String(level_gate.reason).contains("level 3")
		and not prerequisite_gate.ok and String(prerequisite_gate.reason).contains("steady_hands"),
		"The saved graph enforces its level gate and prerequisite in the runtime")
	var granted:bool = (
		PerkSystem.can_take(actor, &"steady_hands").ok and PerkSystem.grant(actor, &"steady_hands")
		and PerkSystem.can_take(actor, &"field_surgeon").ok and PerkSystem.grant(actor, &"field_surgeon")
	)
	_check(granted and tracking.perk_points == 0 and vitals.vitals.max_health == 110.0,
		"The authored perk chain spends two points and applies the saved vital effect")
	manager.remove_entity(actor.name)


func _check_navigation_preview() -> void:
	const LAYOUT := "user://route_preview_world.tres"
	const CONNECTED := "user://route_preview_connected.tscn"
	const SEPARATE := "user://route_preview_separate.tscn"
	var space := WorldspaceDefinition.new()
	space.id = &"route_preview"
	space.cell_size = 32
	space.active_radius = 2
	space.preload_radius = 2
	for column in 3:
		var cell := CellDefinition.new()
		cell.grid_position = Vector2i(column, 0)
		cell.id = StringName("route_%d" % column)
		cell.scene_path = SEPARATE if column == 2 else CONNECTED
		space.cells.append(cell)
	var request := ConfigFile.new()
	request.set_value("preview", "world", LAYOUT)
	request.set_value("preview", "cell", Vector2i.ZERO)
	var saved := _save_navigation_tile(CONNECTED, -16.0) and _save_navigation_tile(SEPARATE, -10.0)
	saved = saved and ResourceSaver.save(space, LAYOUT) == OK and request.save("user://skelerealms_world_preview.cfg") == OK
	_check(saved, "Save the navigation route fixtures")
	if not saved:
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 600)
	viewport.own_world_3d = true
	add_child(viewport)
	var preview := (load("res://addons/skelerealms/tools/world_preview.tscn") as PackedScene).instantiate()
	viewport.add_child(preview)
	var streamer := preview.get_node("CellStreamer") as CellStreamer
	var camera := preview.get_node("Camera3D") as Camera3D
	var navigation = preview.get_node("NavigationPreview")
	var map := streamer.get_world_3d().navigation_map
	camera.size = 104.0
	await streamer.origin_updated
	var start := Vector3(8, 0, 16)
	var adjacent := Vector3(47, 0, 16)
	var disconnected := Vector3(80, 0, 16)
	for frame in 90:
		var regions := NavigationServer3D.map_get_regions(map)
		if regions.size() == 3 and regions.all(func(region:RID): return NavigationServer3D.region_get_iteration_id(region) > 0):
			var path := NavigationServer3D.map_get_path(map, start, adjacent, true)
			if not path.is_empty() and path[-1].distance_to(adjacent) < 0.02:
				break
		await get_tree().physics_frame
	navigation._toggle.button_pressed = true
	_click_route(viewport, camera, start)
	_click_route(viewport, camera, adjacent)
	_check(navigation._status.text.begins_with("Route reaches") and navigation._status.text.contains("(0, 0) → (1, 0)")
		and navigation._mesh.get_surface_count() == 1, "Picking two cells draws a route across a connected seam")
	_click_route(viewport, camera, start)
	_click_route(viewport, camera, disconnected)
	_check(navigation._status.text.begins_with("Route stops short") and navigation._status.text.contains("(0, 0) → (2, 0)"),
		"A native partial route must not be reported as a successful crossing")
	navigation._layers.select(1)
	navigation._layers.item_selected.emit(1)
	_click_route(viewport, camera, start)
	_check(navigation._status.text.contains("No walkable surface") and navigation._start == null,
		"The selected navigation layer controls which surfaces can be picked")
	await streamer.stop_and_wait()
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	NavigationServer3D.map_force_update(map)
	viewport.queue_free()
	for frame in 4:
		await get_tree().physics_frame
		await get_tree().process_frame


func _save_navigation_tile(path:String, west:float) -> bool:
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([
		Vector3(west, 0, -16), Vector3(16, 0, -16), Vector3(16, 0, 16), Vector3(west, 0, 16),
	])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = mesh
	var scene := PackedScene.new()
	var saved := scene.pack(region) == OK and ResourceSaver.save(scene, path) == OK
	region.free()
	return saved


func _click_route(viewport:SubViewport, camera:Camera3D, point:Vector3) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = camera.unproject_position(point)
	viewport.push_input(event, true)


func _check(condition:bool, detail:String) -> void:
	if not condition:
		push_error(detail)
		_passed = false
