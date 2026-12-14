@tool
extends EditorPlugin
## Installed only into a disposable editor host by verify_editor_plugin.ps1.

var failures:Array[String] = []
var checks:int = 0

func _enter_tree() -> void:
	_run.call_deferred()

func _check(condition:bool, message:String) -> void:
	checks += 1
	if not condition: failures.append(message)

func _frames() -> void:
	for frame in 8: await get_tree().process_frame

func _run() -> void:
	await _frames()
	# Toggling plugins during the first filesystem scan can expose autoload
	# entries before the editor has registered their script UIDs.
	var filesystem := EditorInterface.get_resource_filesystem()
	while filesystem.is_scanning():
		await get_tree().process_frame
	await _frames()
	if OS.get_cmdline_user_args().has("--authoring-only"):
		await _check_cell_entity_authoring()
		await _check_saved_navigation_audit()
		await _check_leveled_loot_authoring()
		await _check_magic_authoring()
		await _check_perk_tree_authoring()
		await _check_authoring_workspace()
		_finish("editor-authoring-report.json", "CELL ENTITY AUTHORING")
		return
	var keys := ["skelerealms/actor_fade_distance", "skelerealms/seconds_per_minute", "skelerealms/savegame_indents", "skelerealms/entity_archetypes"]
	var original:Dictionary = {}
	for key in keys: original[key] = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(keys[0], 321.0)
	ProjectSettings.set_setting(keys[1], 12.5)
	ProjectSettings.set_setting(keys[2], false)
	var archetypes := PackedStringArray(["res://addons/skelerealms/item_entity_template.tscn"])
	ProjectSettings.set_setting(keys[3], archetypes)
	EditorInterface.set_plugin_enabled("skelerealms", false)
	await _frames()
	_check(ProjectSettings.get_setting(keys[0], 0) == 321.0, "Disabling erased the game's fade distance")
	_check(ProjectSettings.get_setting(keys[1], 0) == 12.5, "Disabling erased the game's clock configuration")
	_check(ProjectSettings.get_setting(keys[2], true) == false, "Disabling erased the game's save format preference")
	_check(ProjectSettings.get_setting(keys[3], PackedStringArray()) == archetypes, "Disabling erased authored archetypes")
	EditorInterface.set_plugin_enabled("skelerealms", true)
	await _frames()
	_check(ProjectSettings.get_setting(keys[0]) == 321.0, "Re-enabling overwrote the game's fade distance")
	_check(ProjectSettings.get_setting(keys[1]) == 12.5, "Re-enabling overwrote the game's clock configuration")
	_check(ProjectSettings.get_setting(keys[2]) == false, "Re-enabling overwrote the save format preference")
	_check(ProjectSettings.get_setting(keys[3]) == archetypes, "Re-enabling overwrote authored archetypes")
	_check(ProjectSettings.has_setting("autoload/SaveSystem"), "Re-enabling did not restore the save autoload")
	var config := ConfigFile.new()
	config.load("res://addons/skelerealms/plugin.cfg")
	_check(ProjectSettings.get_setting("skelerealms/__installed_version") == config.get_value("plugin", "version"), "Plugin version marker differs from its package")
	for key in original: ProjectSettings.set_setting(key, original[key])
	ProjectSettings.save()
	await _check_world_editor()
	await _check_door_editor()
	_check_world_grid_culling()
	_check_incremental_world_validation()
	await _check_content_browser()
	await _check_graph_node_search()
	await _check_graph_validation()
	await _check_graph_deletion()
	await _check_graph_save_status()
	await _check_graph_duplication()
	await _check_graph_rename()
	await _check_quest_rules()
	await _check_quest_stages()
	await _check_quest_prerequisites()
	await _check_dialogue_branches()
	await _check_dialogue_playtest()
	await _check_quest_playtest()
	await _check_graph_navigation()
	await _check_graph_recovery()
	await _check_graph_checkpoint()
	await _check_graph_recovery_browser()
	await _check_quest_template()
	await _check_dialogue_rule_editor()
	await _check_project_world_audit()
	await _check_project_door_audit()
	await _check_record_picker()
	await _check_loot_authoring()
	await _check_spawn_authoring()
	await _check_project_spawn_audit()
	await _check_project_loot_audit()
	await _check_world_instance_search()
	await _check_world_layout_recovery()
	await _check_world_save_conflict()
	_finish("editor-lifecycle-report.json", "EDITOR PLUGIN LIFECYCLE")


func _finish(filename:String, label:String) -> void:
	var report := FileAccess.open("res://" + filename, FileAccess.WRITE)
	if report: report.store_string(JSON.stringify({"passed": failures.is_empty(), "checks": checks, "failures": failures}, "\t"))
	for failure in failures: push_error(failure)
	print("%s: %d checks, %d failures" % [label, checks, failures.size()])
	get_tree().quit(0 if failures.is_empty() else 1)


func _check_spawn_authoring() -> void:
	const CELL := "res://spawn_point_fixture_qa.tscn"
	const ARCHETYPE := "res://spawn_fixture_ranger.tscn"
	const INHERITED := "res://spawn_fixture_scout.tscn"
	var cell := Node3D.new()
	cell.name = &"SpawnCell"
	var point := NPCSpawnPoint.new()
	point.name = &"PatrolSpawn"
	point.mode = 2
	cell.add_child(point)
	point.owner = cell
	var packed := PackedScene.new()
	var saved := packed.pack(cell) == OK and ResourceSaver.save(packed, CELL) == OK
	cell.free()
	var entity := SKEntity.new()
	entity.name = &"Ranger"
	saved = saved and packed.pack(entity) == OK and ResourceSaver.save(packed, ARCHETYPE) == OK
	entity.free()
	var derived := FileAccess.open(INHERITED, FileAccess.WRITE)
	derived.store_string("""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://spawn_fixture_ranger.tscn" id="1"]

[node name="Scout" instance=ExtResource("1")]
""")
	derived.close()
	_check(saved, "The spawn point and entity archetype fixtures save")
	if not saved:
		return
	var original:PackedStringArray = ProjectSettings.get_setting("skelerealms/entity_archetypes", PackedStringArray())
	ProjectSettings.set_setting("skelerealms/entity_archetypes", PackedStringArray([ARCHETYPE]))
	EditorInterface.open_scene_from_path(CELL)
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	point = root.get_node("PatrolSpawn") as NPCSpawnPoint
	EditorInterface.edit_node(point)
	await _frames()
	var controls := EditorInterface.get_inspector().find_child("SkelerealmsSpawnOptions", true, false) as Control
	var menu:MenuButton = controls.get_child(0) as MenuButton if controls else null
	var popup := menu.get_popup() if menu else null
	ProjectSettings.set_setting("skelerealms/entity_archetypes", original)
	if popup and popup.item_count > 0:
		popup.id_pressed.emit(popup.get_item_id(0))
	_check(point.templates.size() == 1 and point.templates[0].template.resource_path == ARCHETYPE,
		"Configured archetypes can be added through the spawn Inspector")
	if point.templates.size() != 1:
		return
	controls._add_scene("res://main.tscn")
	_check(point.templates.size() == 1 and controls._status.text.contains("SKEntity root"),
		"Spawn template selection rejects scenes with the wrong root")
	controls._add_scene(INHERITED)
	_check(point.templates.size() == 2 and point.templates[1].template.resource_path == INHERITED,
		"An inherited entity scene can be selected without instantiating it")
	if point.templates.size() != 2:
		return
	var ranger := point.templates[0]
	var scout := point.templates[1]
	ranger.chance = 0.5
	scout.chance = 0.5
	controls._refresh()
	var rows:VBoxContainer = controls._rows
	_check(rows.get_child(0).get_child(1).text == "50%"
		and rows.get_child(1).get_child(1).text == "25%"
		and controls._summary.text.contains("25%"), "The spawn Inspector shows ordered selection odds and the chance of no selection")
	var actions := rows.get_child(1).get_child(2) as MenuButton
	actions.get_popup().id_pressed.emit(0)
	await _frames()
	_check(point.templates[0] == scout and rows.get_child(0).get_child(0).text.contains("scout"), "Moving an option updates the active order")
	actions = rows.get_child(0).get_child(2) as MenuButton
	actions.get_popup().id_pressed.emit(2)
	var manager := get_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(point.templates.size() == 1 and history != null and history.undo()
		and point.templates.size() == 2 and point.templates[0] == scout, "Removing a spawn template is undoable")
	var copy := packed.instantiate() if packed.pack(root) == OK else null
	var point_copy := copy.get_node_or_null("PatrolSpawn") as NPCSpawnPoint if copy else null
	_check(point_copy != null and point_copy.templates.size() == 2 and point_copy.templates[0].template.resource_path == INHERITED,
		"The saved scene retains the selected spawn template order")
	if copy:
		copy.free()
	var duplicate := NPCSpawnPoint.new()
	duplicate.mode = 2
	duplicate.persistence_id = &"ranger_post"
	point.persistence_id = &"ranger_post"
	root.add_child(duplicate)
	duplicate.owner = root
	controls._refresh()
	_check(controls._identity_warning.visible, "The spawn Inspector warns when two points share a persistence ID")
	duplicate.free()


func _check_cell_entity_authoring() -> void:
	const CELL := "res://authoring_room.tscn"
	const NPC := "res://entities/authoring_guide.tscn"
	const ITEM := "res://entities/authoring_supplies.tscn"
	var control := EditorInterface.get_base_control()
	var browser = control.find_child("SkelerealmsContentBrowser", true, false)
	var editor = control.find_child("SkelerealmsWorldEditor", true, false)
	var palette = control.find_child("SkelerealmsWorldObjects", true, false)
	var menu:PopupMenu
	if browser:
		for child in browser.get_child(0).get_children():
			if child is MenuButton and child.text == "New Record":
				menu = child.get_popup()
	if not menu or not editor or not palette:
		_check(false, "Entity authoring tools are registered")
		return
	var npc_index := menu.item_count - 2
	menu.id_pressed.emit(menu.get_item_id(npc_index))
	var picker := _find_file_dialog(browser)
	_check(picker != null and picker.title == "New NPC Template", "New Record opens the NPC template picker")
	if not picker:
		return
	picker.hide()
	picker.file_selected.emit(NPC)
	picker.confirmed.emit()
	await _frames()
	menu.id_pressed.emit(menu.get_item_id(npc_index + 1))
	picker = _find_file_dialog(browser, "New Item Template")
	if picker:
		picker.hide()
		picker.file_selected.emit(ITEM)
		picker.confirmed.emit()
	await _frames()
	var npc := _read_authored_entity(NPC)
	var item := _read_authored_entity(ITEM)
	_check(npc != null and not npc.unique and npc.form_id == &"authoring_guide"
		and npc.get_node_or_null(^"NPCComponent") is NPCComponent, "The NPC scene preserves components and its runtime form ID")
	_check(item != null and not item.unique and item.form_id == &"authoring_supplies"
		and item.get_node_or_null(^"ItemComponent") is ItemComponent, "The item scene is a reusable runtime template")
	if npc: npc.free()
	if item: item.free()
	browser._create_entity(NPC, false)
	_check(browser._notice.text.contains("already in use"), "Creating a second template cannot overwrite a registered form")
	EditorInterface.open_scene_from_path(NPC)
	await _frames()
	var entity := EditorInterface.get_edited_scene_root() as SKEntity
	var inventory := entity.get_node_or_null(^"InventoryComponent") as InventoryComponent if entity else null
	if inventory:
		EditorInterface.edit_node(inventory)
		await _frames()
	var loot_controls := EditorInterface.get_inspector().find_child("SkelerealmsLootAuthoring", true, false)
	var add_table := loot_controls.get_child(0) as Button if loot_controls else null
	if add_table and add_table.text == "Add Starting Loot Table":
		add_table.pressed.emit()
		await _frames()
	var table := inventory.get_node_or_null(^"LootTable") as SKLootTable if inventory else null
	_check(table != null and table.owner == entity, "An NPC can receive starting loot through its inventory Inspector")
	if table:
		loot_controls = EditorInterface.get_inspector().find_child("SkelerealmsLootAuthoring", true, false)
		var loot_menu := loot_controls.get_child(0) as MenuButton if loot_controls else null
		if loot_menu:
			loot_menu.get_popup().id_pressed.emit(0)
			await _frames()
		var entry := table.get_node_or_null(^"Item") as SKLTItem
		if entry:
			entry.data = ResourceLoader.load(ITEM) as PackedScene
	await _check_npc_story_authoring(browser, entity)
	var saved_npc := EditorInterface.save_scene() == OK
	var persisted := _read_authored_entity(NPC)
	var persisted_entry := persisted.get_node_or_null(^"InventoryComponent/LootTable/Item") as SKLTItem if persisted else null
	_check(saved_npc and persisted_entry != null and persisted_entry.data != null and persisted_entry.data.resource_path == ITEM,
		"The saved NPC's starting loot references the authored item")
	var persisted_interaction := persisted.get_node_or_null(^"InteractiveComponent") as InteractiveComponent if persisted else null
	_check(persisted_interaction != null and persisted_interaction.dialogue_id == &"authoring_offer",
		"The saved NPC keeps its selected conversation")
	var links := preload("res://addons/skelerealms/tools/content_id_references.gd").new()
	var hits := links.links_in(NPC, ResourceLoader.get_dependencies(NPC))
	_check(hits.any(func(hit:Dictionary) -> bool:
		return hit.domain == &"dialogue" and hit.id == &"authoring_offer"),
		"Saved NPC conversation links appear in the link audit")
	if persisted: persisted.free()
	editor._file_chosen("res://authoring_world.tres", "new_world")
	editor._select(Vector2i.ZERO)
	editor._id.text = "authoring_room"
	editor._interior.button_pressed = true
	editor._file_chosen(CELL, "new_scene")
	editor._apply_form()
	editor._save()
	editor._open_palette()
	await _frames()
	var root := EditorInterface.get_edited_scene_root() as Node3D
	_check(root != null and root.scene_file_path == CELL and not palette._npc_spawn_button.disabled,
		"Opening a new world cell enables NPC placement")
	if not root or root.scene_file_path != CELL:
		return
	palette._place_npc_spawn(ITEM, root.get_instance_id())
	_check(root.get_child_count() == 0 and palette._status.text.contains("NPCComponent"), "NPC placement rejects an item template")
	palette._npc_spawn_button.pressed.emit()
	picker = _find_file_dialog(palette, "Choose NPC Template")
	if picker:
		picker.hide()
		picker.file_selected.emit(NPC)
		picker.confirmed.emit()
	var point := root.get_node_or_null(^"authoring_guide_spawn") as NPCSpawnPoint
	_check(point != null and point.owner == root and point.templates.size() == 1 and point.templates[0].template.resource_path == NPC,
		"Choosing an NPC creates a configured one-shot spawn inside the active cell (%s)" % palette._status.text)
	if not point:
		return
	var manager := get_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history.undo() and not point.is_inside_tree() and history.redo() and point.get_parent() == root,
		"NPC placement participates in ordinary scene undo and redo")
	await _check_cell_layers_and_navigation(palette, root, point)
	_check_mod_pack_export()
	var packed := PackedScene.new()
	var saved := packed.pack(root) == OK and ResourceSaver.save(packed, CELL) == OK
	EditorInterface.get_resource_filesystem().update_file(CELL)
	await _frames()
	var scene := ResourceLoader.load(CELL, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var copy := scene.instantiate() if scene else null
	var copy_point := copy.get_node_or_null(^"authoring_guide_spawn") as NPCSpawnPoint if copy else null
	_check(saved and copy_point != null and copy_point.templates.size() == 1 and copy_point.templates[0].template.resource_path == NPC,
		"The saved room retains its linked NPC spawn")
	if copy: copy.free()
	var audit := preload("res://addons/skelerealms/tools/world_scene_audit.gd")
	_check(audit.inspect_scene(CELL, {}).is_empty(), "The live editor audit accepts the newly authored room")


func _check_saved_navigation_audit() -> void:
	const SceneAudit := preload("res://addons/skelerealms/tools/world_scene_audit.gd")
	const WorldAudit := preload("res://addons/skelerealms/tools/world_project_audit.gd")
	const BASE := "res://authoring_nav_base.tscn"
	const SCENE := "res://worlds/authoring_nav_audit.tscn"
	var container := Node3D.new()
	container.name = &"NavigationAudit"
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([
		Vector3.ZERO, Vector3.RIGHT, Vector3.BACK,
		Vector3(4, 0, 0), Vector3(5, 0, 0), Vector3(4, 0, 1),
	])
	mesh.add_polygon(PackedInt32Array([0, 1, 2]))
	mesh.add_polygon(PackedInt32Array([3, 4, 5]))
	for region_name in [&"Missing", &"Empty", &"NoLayers", &"Split", &"IndoorOnly"]:
		var region := NavigationRegion3D.new()
		region.name = region_name
		if region_name == &"Empty":
			region.navigation_mesh = NavigationMesh.new()
		elif region_name == &"NoLayers":
			region.navigation_layers = 0
		elif region_name == &"Split":
			region.navigation_mesh = mesh
		container.add_child(region)
		region.owner = container
	var packed := PackedScene.new()
	var saved := packed.pack(container) == OK and ResourceSaver.save(packed, BASE) == OK
	container.free()
	var scene_file := FileAccess.open(SCENE, FileAccess.WRITE)
	if scene_file:
		scene_file.store_string("""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://authoring_nav_base.tscn" id="1"]

[node name="NavigationAudit" instance=ExtResource("1")]

[node name="IndoorOnly" parent="." index="4"]
enabled = false
""")
		scene_file.close()
	var findings := {}
	for issue in SceneAudit.inspect_scene(SCENE, {}):
		findings[issue.node] = issue
	_check(saved and findings.get("Missing", {}).get("type") == "nav_missing_mesh"
		and findings.get("Empty", {}).get("type") == "nav_empty_mesh"
		and findings.get("NoLayers", {}).get("type") == "nav_no_layers",
		"The saved world audit identifies missing region layers, meshes and polygons")
	_check(findings.size() == 4 and findings.get("Split", {}).get("type") == "nav_disconnected_mesh"
		and findings.Split.detail.contains("2 disconnected islands") and not findings.has("IndoorOnly"),
		"The saved world audit checks inherited regions and respects a local disable override")
	var audit := WorldAudit.new()
	add_child(audit)
	audit._search.text = "authoring_nav_audit disconnected navigation mesh"
	audit.open_audit()
	audit.start([])
	for frame in 300:
		if not audit._scanning and not audit._filter_next:
			break
		await get_tree().process_frame
	var match_found := audit._matches == 1 and audit._open.text == "Locate Navigation Region"
	if match_found:
		audit._open_selected()
		await _frames()
	var selection := EditorInterface.get_selection().get_selected_nodes()
	_check(match_found and selection.size() == 1 and selection[0].name == &"Split"
		and EditorInterface.get_edited_scene_root().scene_file_path == SCENE,
		"Audit Worlds opens the saved scene and selects the matching navigation region")
	audit.queue_free()


func _check_magic_authoring() -> void:
	const EFFECT := "res://mending_focus.tres"
	const SPELL := "res://mending_spell.tres"
	var browser := EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	_create_catalog_record(browser, "Status Effect", EFFECT)
	_create_catalog_record(browser, "Spell", SPELL)
	await _frames()
	var effect := ResourceLoader.load(EFFECT) as VitalRateEffect if ResourceLoader.exists(EFFECT) else null
	var spell := ResourceLoader.load(SPELL) as EffectSpell if ResourceLoader.exists(SPELL) else null
	_check(effect != null and spell != null and effect.name == &"mending_focus" and spell.spell_name == "mending_spell",
		"Content Browser creates playable spell and timed vital effect resources")
	if not effect or not spell:
		return
	effect.duration = 2.0
	effect.amount_per_second = 4.0
	ResourceSaver.save(effect)
	spell.will_cost = 10.0
	browser.request_index()
	for frame in 600:
		if not browser.is_indexing():
			break
		await get_tree().process_frame
	browser._search.text = "mending_focus"
	browser._show_records()
	var register := browser._register_button as Button
	_check(register.visible and not register.disabled, "The selected status effect offers Register Effect")
	register.pressed.emit()
	var config_path := String(ProjectSettings.get_setting("skelerealms/config_path"))
	var saved_config := ResourceLoader.load(config_path, "", ResourceLoader.CACHE_MODE_IGNORE) as SKConfig
	_check(saved_config.status_effects.size() == 1 and saved_config.status_effects[0].name == effect.name,
		"Register Effect saves the definition in the startup registry")
	var config_hash := FileAccess.get_sha256(config_path)
	register.pressed.emit()
	_check(FileAccess.get_sha256(config_path) == config_hash, "Registering the same effect twice preserves the saved catalog")
	EditorInterface.inspect_object(spell)
	await _frames()
	var editor := EditorInterface.get_inspector().find_child("SkelerealmsSpellEffects", true, false) as EditorProperty
	var choice_available:bool = editor != null and editor._registered.item_count == 2 and editor._registered.get_item_text(1) == "mending_focus"
	_check(choice_available, "The spell Inspector lists newly registered effects by ID")
	if not choice_available:
		return
	editor._registered.item_selected.emit(1)
	var manager := EditorInterface.get_editor_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(spell))
	_check(spell.spell_effects == [&"mending_focus"] and history.undo() and spell.spell_effects.is_empty()
		and history.redo() and spell.spell_effects == [&"mending_focus"],
		"Assigning a registered effect supports native Inspector undo")
	editor._literal.text_submitted.emit("custom_effect_id")
	await _frames()
	_check(spell.spell_effects.has(&"custom_effect_id") and editor._status.text.contains("unique registration"),
		"The Inspector accepts and flags an effect supplied by game scripts")
	editor._effects.select(1)
	editor._effects.item_selected.emit(1)
	editor._up.pressed.emit()
	_check(spell.spell_effects == [&"custom_effect_id", &"mending_focus"] and history.undo()
		and spell.spell_effects == [&"mending_focus", &"custom_effect_id"], "Effect order can be changed and undone")
	await _frames()
	editor._effects.select(1)
	editor._effects.item_selected.emit(1)
	var remove_enabled:bool = not editor._remove.disabled
	editor._remove.pressed.emit()
	_check(remove_enabled and spell.spell_effects == [&"mending_focus"] and ResourceSaver.save(spell) == OK,
		"Removing an effect and saving keeps the authored spell ready for runtime")


func _create_catalog_record(browser:Control, label:String, path:String) -> void:
	for control in browser.find_children("*", "MenuButton", true, false):
		if control.text != "New Record":
			continue
		var popup:PopupMenu = control.get_popup()
		for index in popup.item_count:
			if popup.get_item_text(index) == label:
				popup.id_pressed.emit(popup.get_item_id(index))
				var picker := _find_file_dialog(browser, "New " + label)
				if picker:
					picker.hide()
					picker.file_selected.emit(path)
					picker.confirmed.emit()
				return


func _check_authoring_workspace() -> void:
	var workspace = EditorInterface.get_base_control().find_child("SkelerealmsAuthoringWorkspace", true, false)
	var tabs:PackedStringArray = []
	if workspace:
		for index in workspace.get_tab_count():
			tabs.append(workspace.get_tab_title(index))
	_check(tabs == PackedStringArray(["Content", "World", "Quests", "Dialogue", "Factions", "Schedules", "Scene Check"]),
		"The shared workspace exposes all seven authoring tools")
	if tabs.size() != 7:
		return

	var quest_editor = workspace.get_tab_control(2)
	var quest := QuestDefinition.new()
	quest.id = &"workspace_quest"
	workspace.reveal(quest_editor)
	quest_editor.request_open(quest)
	quest_editor._add_node()
	workspace.reveal(workspace.get_tab_control(1))
	workspace.reveal(quest_editor)
	_check(quest_editor._editing == quest and quest.nodes.size() == 1, "Switching tools preserves a dirty quest")
	quest_editor._close_record.pressed.emit()
	_check(quest_editor._navigation.visible and workspace.current_tab == 2, "Closing a dirty hosted graph offers draft recovery")
	quest_editor._navigation._keep_draft()
	_check(workspace.current_tab == 0 and workspace.get_window().visible, "Closing a hosted record returns to Content")

	const SCENE_PATH := "res://workspace_schedule_qa.tscn"
	var original := Schedule.new()
	original.name = &"FarmSchedule"
	var event := ScheduleEvent.new()
	event.name = &"OpenMarket"
	event.from = Timestamp.new()
	event.from.hour = 2
	event.from.minute = 7
	event.to = Timestamp.new()
	event.to.hour = 4
	original.add_child(event)
	event.owner = original
	var packed := PackedScene.new()
	packed.pack(original)
	original.free()
	_check(ResourceSaver.save(packed, SCENE_PATH) == OK, "The schedule fixture can be saved")
	EditorInterface.open_scene_from_path(SCENE_PATH)
	await _frames()
	var schedule := EditorInterface.get_edited_scene_root() as Schedule
	EditorInterface.inspect_object(schedule)
	await _frames()
	var open_button:Button
	for button:Button in EditorInterface.get_inspector().find_children("*", "Button", true, false):
		if button.text == "Open Schedule Timeline":
			open_button = button
			break
	_check(open_button != null, "The Schedule inspector offers the shared timeline")
	if not open_button:
		return
	open_button.pressed.emit()
	await _frames()
	var timeline = workspace.get_tab_control(5)
	_check(workspace.current_tab == 5 and timeline.editing.size() == 1 and timeline.editing[0] == schedule.get_child(0),
		"The timeline reads the saved child event from the edited scene")
	if timeline.editing.is_empty():
		return
	event = timeline.editing[0]
	var box:Control = timeline.get_node("%Container").get_child(0).get_child(0)
	timeline.get_node("%Scroll").scroll_horizontal = 197
	workspace.reveal(workspace.get_tab_control(0))
	await _frames()
	workspace.reveal(timeline)
	_check(event.from.hour == 2 and event.from.minute == 7 and event.to.hour == 4, "Scrolling and switching tools leave the saved timestamps intact")
	box._on_beginning_point_dragged(Vector2(timeline.timeline.HOUR_SEPARATION, 0))
	box._on_drag_finished()
	_check(event.from.hour == 3 and event.from.minute == 7 and event.to.hour == 5, "Moving an event applies an offset in schedule time")
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(schedule))
	history.undo()
	_check(event.from.hour == 2 and event.from.minute == 7 and event.to.hour == 4, "Scene undo restores the schedule bounds")
	timeline._add_event.pressed.emit()
	await _frames()
	_check(schedule.get_child_count() == 2 and schedule.get_child(1).owner == schedule and timeline.editing.size() == 2,
		"Adding an event creates an owned scene node")
	if schedule.get_child_count() != 2:
		return
	timeline.get_node("%Container").get_child(1).get_child(0)._on_remove_pressed()
	await _frames()
	_check(schedule.get_child_count() == 1 and timeline.editing.size() == 1, "Removing an event updates the scene and timeline")
	history.undo()
	await _frames()
	_check(schedule.get_child_count() == 2 and schedule.get_child(1).owner == schedule, "Undoing removal restores the node and ownership")
	EditorInterface.save_scene()
	var reopened := (ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene).instantiate()
	_check(reopened.get_child_count() == 2 and reopened.get_child(0).from.minute == 7, "Saving and reopening preserves the schedule edits")
	reopened.free()


func _check_perk_tree_authoring() -> void:
	const FIRST := "res://steady_hands.tres"
	const SECOND := "res://field_surgeon.tres"
	var browser := EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	_create_catalog_record(browser, "Perk", FIRST)
	await _frames()
	browser._perk_tree.hide()
	_create_catalog_record(browser, "Perk", SECOND)
	await _frames()
	var base := ResourceLoader.load(FIRST) as Perk if ResourceLoader.exists(FIRST) else null
	var advanced := ResourceLoader.load(SECOND) as Perk if ResourceLoader.exists(SECOND) else null
	var tree = browser._perk_tree
	_check(base != null and advanced != null and tree.visible and tree._selected == advanced,
		"Creating a perk from Content Browser opens it in the Perk Tree")
	if not base or not advanced:
		return
	browser.invalidate()
	browser.request_index()
	for frame in 600:
		if not browser.is_indexing():
			break
		await get_tree().process_frame
	_check(tree._unique_nodes.has(base.id) and tree._unique_nodes.has(advanced.id), "The graph includes both indexed records")
	if not tree._unique_nodes.has(base.id) or not tree._unique_nodes.has(advanced.id):
		return
	advanced.required_level = 3
	var bonus := PerkEffect.new()
	bonus.type = "vital_max"
	bonus.amount = 10.0
	advanced.effects = [bonus]
	var start:GraphNode = tree._unique_nodes[base.id]
	var goal:GraphNode = tree._unique_nodes[advanced.id]
	tree._graph.connection_request.emit(start.name, 0, goal.name, 0)
	await _frames()
	_check(advanced.required_perks == [&"steady_hands"] and tree._graph.get_connection_list().size() == 1
		and tree._selected == advanced and not tree._save.disabled, "Connecting nodes creates an unsaved prerequisite on the dependent")
	start = tree._unique_nodes[base.id]
	goal = tree._unique_nodes[advanced.id]
	tree._graph.connection_request.emit(goal.name, 0, start.name, 0)
	_check(base.required_perks.is_empty() and tree._notice.text.contains("circular"), "The graph rejects a link that would create a cycle")
	tree._undo.pressed.emit()
	await _frames()
	var undone:bool = advanced.required_perks.is_empty() and tree._graph.get_connection_list().is_empty()
	tree._redo.pressed.emit()
	await _frames()
	_check(undone and advanced.required_perks == [&"steady_hands"] and tree._graph.get_connection_list().size() == 1,
		"Undo and redo restore the authored dependency and its graph edge")
	tree._save.pressed.emit()
	var disk := ResourceLoader.load(SECOND, "Resource", ResourceLoader.CACHE_MODE_IGNORE) as Perk
	_check(disk != null and disk.required_perks == [&"steady_hands"] and disk.required_level == 3 and disk.effects.size() == 1,
		"Save Perk persists the prerequisite, level, and effect")
	base.required_perks = [advanced.id]
	advanced.required_perks.append(&"missing_perk")
	tree._validate()
	var report := PackedStringArray()
	for index in tree._report._issues.item_count:
		report.append(tree._report._issues.get_item_text(index))
	var details := " ".join(report)
	_check(details.contains("Blocked By Cycle") and details.contains("Unresolved Prerequisite"),
		"Validate reports both unresolved prerequisites and circular chains")
	tree._report.hide()
	base.required_perks.clear()
	advanced.required_perks.erase(&"missing_perk")
	tree.hide()
	for id in ["steady_hands", "field_surgeon"]:
		browser._search.text = id
		browser._show_records()
		browser._register_button.pressed.emit()
	var config_path := String(ProjectSettings.get_setting("skelerealms/config_path"))
	var catalog := ResourceLoader.load(config_path, "", ResourceLoader.CACHE_MODE_IGNORE) as SKConfig
	var config_hash := FileAccess.get_sha256(config_path)
	browser._register_button.pressed.emit()
	_check(catalog.perks.size() == 2 and catalog.perks[0].id == &"steady_hands" and catalog.perks[1].id == &"field_surgeon"
		and config_hash == FileAccess.get_sha256(config_path), "Register Perk saves both records once in the startup catalog")


func _check_cell_layers_and_navigation(palette:Control, root:Node3D, point:NPCSpawnPoint) -> void:
	var layers = palette.get("_layers")
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(point)
	layers._name_field.text = "Actors"
	layers._add_layer()
	layers._assign_selection()
	_check(point.get_meta(&"_sk_cell_layer", "") == "Actors", "The Layers tab assigns selected cell objects")
	layers._toggle_locked()
	_check(point.get_meta(&"_edit_lock_", false) and not layers.allows_edit(point), "Layer locking uses Godot’s viewport lock")
	layers._toggle_locked()
	_check(not point.has_meta(&"_edit_lock_"), "Unlocking clears the layer’s native lock")
	layers._toggle_hidden()
	_check(point.visible and not layers.allows_edit(point), "Preview hiding preserves the authored runtime visibility")
	layers._toggle_hidden()
	layers._toggle_isolated()
	var region := NavigationRegion3D.new()
	region.name = "Walkable"
	region.navigation_mesh = NavigationMesh.new()
	region.navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_MESH_INSTANCES
	root.add_child(region)
	region.owner = root
	var floor := MeshInstance3D.new()
	var geometry := BoxMesh.new()
	geometry.size = Vector3(8.0, 0.2, 8.0)
	floor.mesh = geometry
	region.add_child(floor)
	floor.owner = root
	await _frames()
	_check(not layers.allows_edit(floor) and layers.allows_edit(point) and floor.visible,
		"Isolation masks other cell objects while preserving their visibility properties")
	layers._toggle_isolated()
	var original := region.navigation_mesh
	var navigation = palette.get("_navigation")
	await navigation.bake_and_check()
	_check(region.navigation_mesh != original and region.navigation_mesh.get_polygon_count() > 0
		and navigation._results.text.contains("1 island"), "Navigation bake generates a walkable mesh and checks its connectivity")
	var history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(root))
	_check(history.undo() and region.navigation_mesh == original and history.redo() and region.navigation_mesh != original,
		"One undo restores the original navigation mesh")


func _check_mod_pack_export() -> void:
	const Export := preload("res://addons/skelerealms/tools/mod_export.gd")
	var exporter := Export.new()
	var path := "res://mods/story_patch/manifest.tres"
	var base_path := "res://mods/story_base/manifest.tres"
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	DirAccess.make_dir_recursive_absolute(base_path.get_base_dir())
	var base := ModManifest.new()
	base.mod_id = &"story_base"
	var base_dialogue := DialogueDefinition.new()
	base_dialogue.id = &"authoring_offer"
	var node := DialogueNode.new()
	node.id = &"intro"
	node.terminal = true
	node.text = "Base pack"
	base_dialogue.start_node_id = node.id
	base_dialogue.nodes = [node]
	base.dialogues = [base_dialogue]
	var patch := ModManifest.new()
	patch.mod_id = &"story_patch"
	patch.dependencies = [base.mod_id]
	var patch_dialogue := base_dialogue.duplicate(true) as DialogueDefinition
	var patch_node := node.duplicate() as DialogueNode
	patch_node.text = "Patch pack"
	patch_dialogue.nodes = [patch_node]
	patch.dialogues = [patch_dialogue]
	var saved := ResourceSaver.save(base, base_path) == OK and ResourceSaver.save(patch, path) == OK
	var report := exporter.inspect_manifest(load(path) as ModManifest)
	_check(saved and report.errors.is_empty() and report.plan.order.map(func(mod:ModManifest): return mod.mod_id) == [&"story_base", &"story_patch"]
		and report.plan.changes.any(func(change:Dictionary): return change.mod == &"story_patch" and change.overrides == &"story_base"),
		"Mod export preview resolves dependencies and identifies the previous record provider")
	DirAccess.make_dir_recursive_absolute("user://mods")
	var destination := ProjectSettings.globalize_path("user://mods/01-patch.pck")
	var base_destination := ProjectSettings.globalize_path("user://mods/02-base.pck")
	var wrote := Export.write_pack(destination, report) == OK and Export.write_pack(base_destination, exporter.inspect_manifest(load(base_path))) == OK
	_check(wrote and FileAccess.file_exists(destination) and FileAccess.file_exists(base_destination)
		and Export.write_pack(destination, report) == ERR_ALREADY_EXISTS, "Mod export writes PCKs and preserves an existing output")
	if wrote:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(base_path)
	exporter.free()


func _check_npc_story_authoring(browser:Control, entity:SKEntity) -> void:
	const QUEST := "res://authoring_quest.tres"
	const DIALOGUE := "res://authoring_offer.tres"
	var quest := QuestDefinition.new()
	quest.id = &"authoring_quest"
	quest.quest_name = "The Supply Request"
	var objective := QuestNodeDefinition.new()
	objective.id = &"return_supplies"
	objective.target_id = &"supplies_returned"
	quest.nodes = [objective]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"authoring_offer"
	var greeting := DialogueNode.new()
	greeting.id = &"greeting"
	greeting.speaker = "Quartermaster"
	greeting.text = "Can you bring these supplies to the gate?"
	var accept := DialogueChoice.new()
	accept.id = &"accept"
	accept.text = "I'll deliver them."
	var start_quest := DialogueChoiceEffect.new()
	start_quest.type = "activate_quest"
	start_quest.quest_id = quest.id
	accept.effects = [start_quest]
	greeting.choices = [accept]
	dialogue.nodes = [greeting]
	dialogue.start_node_id = greeting.id
	var saved := ResourceSaver.save(quest, QUEST) == OK and ResourceSaver.save(dialogue, DIALOGUE) == OK
	var filesystem := EditorInterface.get_resource_filesystem()
	filesystem.update_file(QUEST)
	filesystem.update_file(DIALOGUE)
	browser.call("invalidate")
	browser.call("request_index")
	for frame in 600:
		if not browser.call("is_indexing"):
			break
		await get_tree().process_frame
	var add_story := browser.find_child("AddToStory", true, false) as Button
	var search := browser.get("_search") as LineEdit
	var actions_available := add_story != null and search != null
	var previous_search := search.text if search else ""
	if actions_available:
		for path in [QUEST, DIALOGUE]:
			search.text = path.get_file().get_basename()
			browser.call("_show_records")
			actions_available = actions_available and add_story.visible and not add_story.disabled
			add_story.pressed.emit()
	_check(actions_available, "The content browser offers Add to Story for a quest and a dialogue")
	var config_path:String = ProjectSettings.get_setting("skelerealms/config_path")
	var config := ResourceLoader.load(config_path) as SKConfig
	var catalog := ResourceLoader.load(config_path, "", ResourceLoader.CACHE_MODE_IGNORE) as SKConfig
	_check(saved and catalog.quests.size() == 1 and catalog.quests[0].resource_path == QUEST
		and catalog.dialogues.size() == 1 and catalog.dialogues[0].resource_path == DIALOGUE,
		"Add to Story persists both records in the project configuration")
	var snapshot := FileAccess.get_sha256(config_path)
	if actions_available:
		add_story.pressed.emit()
		search.text = previous_search
		browser.call("_show_records")
	_check(actions_available and FileAccess.get_sha256(config_path) == snapshot,
		"Adding the selected record again preserves the existing catalog file")
	config.use_stock_conversation_panel = true
	_check(ResourceSaver.save(config, config_path) == OK, "The project can enable the stock conversation panel")
	var interaction := entity.get_node_or_null(^"InteractiveComponent") as InteractiveComponent if entity else null
	if interaction:
		EditorInterface.edit_node(interaction)
		await _frames()
	var picker:EditorProperty
	for property:EditorProperty in EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false):
		if property.get_edited_object() == interaction and property.get_edited_property() == &"dialogue_id":
			picker = property
			break
	if picker and picker.has_method("_open_picker"):
		browser.call("invalidate")
		picker._browse.pressed.emit()
		for frame in 600:
			if not browser.call("is_indexing"):
				break
			await get_tree().process_frame
		picker._filter.text = "authoring_offer"
		picker._filter.text_changed.emit(picker._filter.text)
		picker._popup.get_ok_button().pressed.emit()
	_check(interaction != null and interaction.dialogue_id == dialogue.id,
		"The NPC interaction picker links the authored dialogue by ID")


func _find_file_dialog(parent:Node, dialog_title:String = "") -> EditorFileDialog:
	for node in parent.get_children():
		if node is EditorFileDialog and (dialog_title.is_empty() or node.title == dialog_title):
			return node
	return null


func _read_authored_entity(path:String) -> SKEntity:
	var scene := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene if ResourceLoader.exists(path) else null
	return scene.instantiate() as SKEntity if scene else null


func _check_loot_authoring() -> void:
	const PATH := "res://editor_loot_fixture_qa.tscn"
	var fixture := SKEntity.new()
	fixture.name = &"LootCrate"
	var drop := LootDropComponent.new()
	drop.name = &"LootDropComponent"
	fixture.add_child(drop)
	drop.owner = fixture
	var packed := PackedScene.new()
	var saved := packed.pack(fixture) == OK and ResourceSaver.save(packed, PATH) == OK
	fixture.free()
	_check(saved, "The loot authoring fixture saves")
	if not saved:
		return
	EditorInterface.open_scene_from_path(PATH)
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	drop = root.get_node("LootDropComponent") as LootDropComponent
	var controls := await _loot_controls(drop)
	var add_table := _press_loot_button(controls, "Add Loot Table")
	await _frames()
	var table := drop.get_node_or_null("LootTable") as SKLootTable
	_check(add_table and table != null and table.owner == root, "The death-loot Inspector creates an owned table")
	if not table:
		return
	controls = await _loot_controls(table)
	var add_pool := _add_loot_entry(controls, "Weighted Pool")
	await _frames()
	var pool := table.get_node_or_null("WeightedPool") as SKLTWeightedPool
	_check(add_pool and pool != null and pool.owner == root, "Add Loot Entry creates the weighted pool")
	if not pool:
		return
	for index in 2:
		controls = await _loot_controls(pool)
		_press_loot_button(controls, "Add Weighted Item")
		await _frames()
	_check(pool.get_child_count() == 2 and pool.get_child(0) is SKLTWeightedItem and pool.get_child(1).owner == root,
		"Repeated adds create separate weighted entries with scene ownership")
	if pool.get_child_count() != 2:
		return
	var first := pool.get_child(0) as SKLTWeightedItem
	var second := pool.get_child(1) as SKLTWeightedItem
	first.weight = 1.0
	second.weight = 3.0
	pool.picks = 2
	first.data = load("res://addons/skelerealms/item_entity_template.tscn") as PackedScene
	controls = await _loot_controls(pool)
	var texts := PackedStringArray()
	for child in controls.get_children():
		if child is Button or child is Label:
			texts.append(child.text)
	var summary := "\n".join(texts)
	_check(summary.contains("25%") and summary.contains("75%") and summary.contains("first pick")
		and summary.contains("item_entity_template.tscn") and summary.contains("Missing item"),
		"The pool shows first-pick probabilities and item assignment feedback")
	var undo := get_undo_redo()
	var history := undo.get_history_undo_redo(undo.get_object_history_id(root))
	_check(history != null and history.undo() and pool.get_child_count() == 1 and history.redo()
		and pool.get_child_count() == 2 and second.owner == root, "Adding a loot entry is undoable")
	controls = await _loot_controls(table)
	_add_loot_entry(controls, "Conditional List")
	await _frames()
	var conditional := table.get_node_or_null("ConditionalList") as SKLTOnCondition
	_check(conditional != null and conditional.get_child_count() == 1 and conditional.get_child(0) is SKLootTable
		and conditional.get_child(0).owner == root, "A new conditional list includes its required nested table")
	var reloaded := packed.instantiate() if packed.pack(root) == OK else null
	var reloaded_pool := reloaded.get_node_or_null("LootDropComponent/LootTable/WeightedPool") as SKLTWeightedPool if reloaded else null
	_check(reloaded_pool != null and reloaded_pool.get_child_count() == 2 and is_equal_approx(reloaded_pool.get_child(1).weight, 3.0),
		"Authored entries and weights survive scene serialization")
	if reloaded:
		reloaded.free()
	if conditional:
		await _check_loot_preview(table, pool, conditional)


func _check_loot_preview(table:SKLootTable, pool:SKLTWeightedPool, conditional:SKLTOnCondition) -> void:
	pool.picks = 1
	var alternate := pool.get_child(1) as SKLTWeightedItem
	alternate.data = load("res://main.tscn") as PackedScene
	var nested := conditional.get_child(0) as SKLootTable
	var currency := SKLTCurrency.new()
	currency.currency = &"caps"
	currency.amount_min = 3
	currency.amount_max = 3
	nested.add_child(currency)
	conditional.condition = "intentionally invalid ???"
	table.add_child(SKLootTableItem.new())
	var controls := await _loot_controls(table)
	var opened := _press_loot_button(controls, "Preview Loot")
	var preview := controls.get_node_or_null("LootRollPreview") as AcceptDialog
	await _frames()
	_check(opened and preview != null and preview.visible and preview._results.get_root().get_child_count() == 2,
		"Preview Loot samples both weighted item results from the current scene")
	if not preview or not preview.visible:
		return
	var first := _loot_preview_rows(preview._results)
	_check(preview._summary.text.contains("Conditional lists excluded") and preview._summary.text.contains("Custom loot entries excluded"),
		"The report clearly identifies conditional and custom entries it skipped")
	seed(321)
	var expected := randi()
	seed(321)
	preview._run_preview()
	_check(first == _loot_preview_rows(preview._results) and randi() == expected,
		"The same seed repeats the report without consuming the game RNG")
	randomize()
	preview._conditional.button_pressed = true
	preview._run_preview()
	var condition_rows := _loot_preview_rows(preview._results)
	_check(condition_rows.has("caps|Currency|100.0%|3.00"),
		"Including conditional lists rolls their children without evaluating expressions")
	pool.picks = 1000000
	pool.allow_duplicates = true
	preview._run_preview()
	_check(preview._summary.text.contains("work limit") and preview._results.get_root().get_child_count() == 0,
		"Large pools are bounded and the preview discards partially sampled rolls")
	preview.hide()


func _loot_preview_rows(results:Tree) -> PackedStringArray:
	var rows := PackedStringArray()
	var item := results.get_root().get_first_child()
	while item:
		rows.append("%s|%s|%s|%s" % [item.get_text(0), item.get_text(1), item.get_text(2), item.get_text(3)])
		item = item.get_next()
	return rows


func _check_leveled_loot_authoring() -> void:
	const PATH := "res://leveled_loot_qa.tscn"
	const Audit := preload("res://addons/skelerealms/tools/world_scene_audit.gd")
	var table := SKLootTable.new()
	table.name = &"LeveledLoot"
	var packed := PackedScene.new()
	var saved := packed.pack(table) == OK and ResourceSaver.save(packed, PATH) == OK
	table.free()
	var item := SKEntity.new()
	item.name = &"BasicLoot"
	item.add_child(ItemComponent.new())
	item.get_child(0).owner = item
	var basic_scene := PackedScene.new()
	saved = saved and basic_scene.pack(item) == OK
	item.name = &"AdvancedLoot"
	var advanced_scene := PackedScene.new()
	saved = saved and advanced_scene.pack(item) == OK
	item.free()
	_check(saved, "Leveled loot fixtures save")
	if not saved:
		return
	EditorInterface.get_resource_filesystem().update_file(PATH)
	EditorInterface.open_scene_from_path(PATH)
	await _frames()
	table = EditorInterface.get_edited_scene_root() as SKLootTable
	var controls := await _loot_controls(table)
	var added := _add_loot_entry(controls, "Leveled List")
	await _frames()
	var pool := table.get_node_or_null(^"LeveledList") as SKLTLeveledPool
	_check(added and pool != null and pool.owner == table, "Add Loot Entry creates an owned leveled list")
	if not pool:
		return
	for index in 2:
		controls = await _loot_controls(pool)
		_press_loot_button(controls, "Add Leveled Item")
		await _frames()
	var basic := pool.get_child(0) as SKLTLeveledItem
	var advanced := pool.get_child(1) as SKLTLeveledItem
	var undo := get_undo_redo()
	var history := undo.get_history_undo_redo(undo.get_object_history_id(table))
	_check(basic != null and advanced != null and history.undo() and pool.get_child_count() == 1
		and history.redo() and advanced.owner == table, "Leveled items are owned and undoable")
	if not basic or not advanced:
		return
	basic.data = basic_scene
	advanced.minimum_level = 5
	advanced.weight = 3.0
	advanced.data = advanced_scene
	controls = await _loot_controls(pool)
	var level := controls.find_child("LeveledTestLevel", true, false) as SpinBox
	var entry_buttons := controls.get_children().filter(func(control:Node): return control is Button and control.text.contains("Level "))
	var basic_button := entry_buttons[0] as Button
	var advanced_button := entry_buttons[1] as Button
	var locked := advanced_button.text.contains("Level 5+") and advanced_button.text.contains("Outside this pick")
	level.value = 5
	_check(locked and basic_button.text.contains("25%") and advanced_button.text.contains("75%"),
		"The Inspector updates first-pick odds at the chosen tier")
	pool.highest_tier_only = true
	pool.authored_level = 7
	controls = await _loot_controls(table)
	_press_loot_button(controls, "Preview Loot")
	var preview := controls.get_node("LootRollPreview") as AcceptDialog
	var level_one := _loot_preview_rows(preview._results)
	preview._level.get_line_edit().text = "5"
	preview._run_preview()
	var level_five := _loot_preview_rows(preview._results)
	_check(preview._level_settings.visible and level_one.size() == 1 and level_one[0].begins_with("BasicLoot")
		and level_five.size() == 1 and level_five[0].begins_with("AdvancedLoot")
		and preview._summary.text.contains("at level 5"), "Seeded Preview Loot uses the chosen level and highest eligible tier")
	preview.hide()
	saved = EditorInterface.save_scene() == OK
	await _frames()
	var scene := ResourceLoader.load(PATH, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var copy := scene.instantiate() if scene else null
	var copy_pool := copy.get_node_or_null(^"LeveledList") as SKLTLeveledPool if copy else null
	_check(saved and copy_pool != null and copy_pool.highest_tier_only and copy_pool.authored_level == 7
		and copy_pool.get_child(1).minimum_level == 5 and Audit.inspect_scene(PATH, {}).is_empty(),
		"The saved leveled loot list reloads and passes world audit")
	if copy:
		copy.free()
	advanced.minimum_level = 0
	saved = EditorInterface.save_scene() == OK
	await _frames()
	_check(saved and Audit.inspect_scene(PATH, {}).any(func(issue:Dictionary): return issue.type == "loot_invalid_level"),
		"World audit reports invalid minimum levels in a saved list")


func _loot_controls(target:Node) -> Control:
	EditorInterface.edit_node(target)
	await _frames()
	return EditorInterface.get_inspector().find_child("SkelerealmsLootAuthoring", true, false) as Control


func _press_loot_button(controls:Control, title:String) -> bool:
	if controls:
		for child in controls.get_children():
			if child is Button and child.text == title and not child.disabled:
				child.pressed.emit()
				return true
	return false


func _add_loot_entry(controls:Control, label:String) -> bool:
	if controls:
		for child in controls.get_children():
			if child is MenuButton and child.text == "Add Loot Entry" and not child.disabled:
				var menu:PopupMenu = child.get_popup()
				for index in menu.item_count:
					if menu.get_item_text(index) == label:
						menu.id_pressed.emit(menu.get_item_id(index))
						return true
	return false


func _check_door_editor() -> void:
	const DoorTools := preload("res://addons/skelerealms/tools/door_connect.gd")
	const SOURCE := "res://worlds/portal-fixtures/workshop.tscn"
	const TARGET := "res://worlds/portal-fixtures/storeroom.tscn"
	DirAccess.make_dir_recursive_absolute("res://worlds/portal-fixtures")
	var prepared := _write_door_fixture(SOURCE, "WorkshopDisplayName") and _write_door_fixture(TARGET, "StoreroomDisplayName")
	_check(prepared, "Door editor fixtures are saved inside the registered worlds folder")
	if not prepared:
		return
	var editor := DoorTools.new(self)
	EditorInterface.open_scene_from_path(SOURCE)
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	var source := root.get_node("Gate") as Door
	var point := source.get_node("Arrival") as Marker3D
	var arrival_position := point.global_position
	var arrival_rotation := point.global_rotation
	var source_history := get_undo_redo().get_history_undo_redo(get_undo_redo().get_object_history_id(root))
	editor._set_position(source)
	_check(source.instance != null and source.instance.world == &"workshop"
		and source.instance.position.is_equal_approx(arrival_position), "Sync creates an arrival resource when the door has none")
	_check(source_history != null and source_history.undo() and source.instance == null, "Sync is undoable in the source scene")
	var captured := editor._capture_arrival(source)
	_check(captured.contains("workshop") and editor._captured != null and editor._captured.world == &"workshop"
		and editor._captured.position.is_equal_approx(arrival_position)
		and editor._captured.rotation.is_equal_approx(arrival_rotation),
		"Capture uses the registered filename and the Arrival marker's global pose")
	EditorInterface.open_scene_from_path(TARGET)
	await _frames()
	root = EditorInterface.get_edited_scene_root()
	var target := root.get_node("Gate") as Door
	_check(editor._jump_to_door_location(target).contains("Choose"), "A missing destination has actionable feedback")
	editor._use_captured_arrival(target)
	var linked := target.destination_instance
	_check(linked != null and linked != editor._captured and linked.world == &"workshop"
		and linked.position.is_equal_approx(arrival_position), "A door in another scene receives an independent destination")
	var preview := ConfigFile.new()
	var preview_error := editor._build_arrival_preview(linked, preview)
	var preview_pose:Variant = preview.get_value("preview", "arrival", null)
	_check(preview_error.is_empty() and preview.get_value("preview", "interior_scene", "") == SOURCE
		and preview_pose is Transform3D and preview_pose.origin.is_equal_approx(arrival_position),
		"A standalone door preview opens the registered destination at the saved arrival")
	var undo := get_undo_redo()
	var history := undo.get_history_undo_redo(undo.get_object_history_id(root))
	_check(history != null and history.undo() and target.destination_instance == null, "Undo removes a captured destination assignment")
	_check(history != null and history.redo() and target.destination_instance == linked, "Redo restores the destination assignment")
	var serialized := PackedScene.new()
	var saved := serialized.pack(root) == OK and ResourceSaver.save(serialized, "res://serialized_door_link.tscn") == OK
	var packed := ResourceLoader.load("res://serialized_door_link.tscn", "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene if saved else null
	var reloaded := packed.instantiate() if packed else null
	var saved_door := reloaded.get_node_or_null("Gate") as Door if reloaded else null
	_check(saved and saved_door != null and saved_door.destination_instance != null
		and saved_door.destination_instance.world == &"workshop", "Saving the target scene embeds the captured destination")
	if reloaded:
		reloaded.free()
	editor._jump_to_door_location(target)
	await _frames()
	var opened := EditorInterface.get_edited_scene_root()
	_check(opened != null and opened.scene_file_path == SOURCE, "Opening a destination follows the exact world ID into a subfolder")
	_write_door_fixture("res://worlds/workshop.tscn", "Duplicate")
	_check(DoorTools._find_world("res://worlds", "workshop").is_empty()
		and DoorTools._find_world("res://worlds", "work").is_empty(),
		"Destination lookup rejects duplicate world IDs and partial filename matches")
	await _check_streamed_door_arrival(editor, TARGET)


func _check_streamed_door_arrival(editor:EditorInspectorPlugin, target_path:String) -> void:
	const CELL := "res://streamed_door_fixture.tscn"
	const HOST := "res://worlds/portal-fixtures/exterior_qa_host.tscn"
	var host := Node3D.new()
	host.name = &"ExteriorHost"
	var streamer := CellStreamer.new()
	streamer.name = &"Streamer"
	streamer.position = Vector3(50, 8, -20)
	streamer.rotation = Vector3(0, 0.35, 0)
	host.add_child(streamer)
	streamer.owner = host
	var packed := PackedScene.new()
	var host_saved := packed.pack(host) == OK and ResourceSaver.save(packed, HOST) == OK
	host.free()
	var cell_pose := Transform3D(Basis.from_euler(Vector3(0, 0.42, 0)), Vector3(10, 24, 4))
	var fixtures_ready := host_saved and _write_door_fixture(CELL, "ExteriorArrival", cell_pose)
	_check(fixtures_ready, "Streamed door fixtures are authored as distinct host and cell scenes")
	if not fixtures_ready:
		return
	var panel := EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false) as Control
	editor.world_editor = panel
	var layout := WorldspaceDefinition.new()
	layout.id = &"exterior_route"
	layout.cell_size = 64
	for coords:Vector2i in [Vector2i(-3, 2), Vector2i(4, -5)]:
		var cell := CellDefinition.new()
		cell.id = StringName("arrival_%d_%d" % [coords.x, coords.y])
		cell.grid_position = coords
		cell.scene_path = CELL
		layout.cells.append(cell)
	const LAYOUT_PATH := "res://streamed_arrival_layout_qa.tres"
	ResourceSaver.save(layout, LAYOUT_PATH)
	layout.take_over_path(LAYOUT_PATH)
	panel._edit_world(layout)
	EditorInterface.open_scene_from_path(CELL)
	await _frames()
	var door := EditorInterface.get_edited_scene_root().get_node("Gate") as Door
	_check(editor._capture_arrival(door).contains("Use as Door Arrival Host"), "An unbound exterior cell prompts for a host")
	EditorInterface.open_scene_from_path(HOST)
	await _frames()
	streamer = EditorInterface.get_edited_scene_root().get_node("Streamer") as CellStreamer
	var host_transform := streamer.global_transform
	panel._id.text = "unapplied arrival cell"
	_check(editor._capture_host(streamer).contains("Apply the cell edits") and layout.door_arrival_host == null
		and panel._id.text == "unapplied arrival cell", "Choosing a host protects unapplied cell edits")
	panel._select(layout.cells[0].grid_position)
	_check(editor._capture_host(streamer).contains("exterior_qa_host"), "The layout binds to the registered CellStreamer host")
	var binding := layout.door_arrival_host
	_check(binding != null and binding.scene_path == HOST and binding.streamer_path == ^"Streamer"
		and binding.transform.is_equal_approx(host_transform) and panel._has_unsaved_layout(),
		"Binding stores the authored scene, node path, and pose and marks the layout unsaved")
	var undo := get_undo_redo()
	var history := undo.get_history_undo_redo(undo.get_object_history_id(layout))
	_check(history != null and history.undo() and layout.door_arrival_host == null and not panel._has_unsaved_layout()
		and history.redo() and layout.door_arrival_host == binding, "Undo and redo restore the host and dirty state")
	var saved:bool = panel._save()
	var restored := ResourceLoader.load(LAYOUT_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	_check(saved and restored != null and restored.door_arrival_host != null
		and restored.door_arrival_host.transform.is_equal_approx(host_transform), "Save World preserves the arrival host in the layout resource")
	if not restored:
		return
	layout = restored
	panel._edit_world(layout)
	editor = preload("res://addons/skelerealms/tools/door_connect.gd").new(self)
	editor.world_editor = panel
	EditorInterface.open_scene_from_path(CELL)
	await _frames()
	door = EditorInterface.get_edited_scene_root().get_node("Gate") as Door
	panel._select(layout.cells[0].grid_position)
	editor._capture_arrival(door)
	var first:DoorInstance = editor._captured
	panel._select(layout.cells[1].grid_position)
	editor._capture_arrival(door)
	var second:DoorInstance = editor._captured
	var first_pose := _mounted_door_pose(layout, layout.cells[0], host_transform)
	var second_pose := _mounted_door_pose(layout, layout.cells[1], host_transform)
	_check(first != null and first.world == &"exterior_qa_host" and first.position.is_equal_approx(first_pose.origin)
		and first.rotation.is_equal_approx(first_pose.basis.get_euler()), "A captured exterior pose matches the runtime-mounted door")
	_check(second != null and second != first and second.position.is_equal_approx(second_pose.origin)
		and not second.position.is_equal_approx(first.position), "Reused scenes capture the selected cell's distinct arrival")
	EditorInterface.open_scene_from_path(target_path)
	await _frames()
	var target := EditorInterface.get_edited_scene_root().get_node("Gate") as Door
	editor._use_captured_arrival(target)
	_check(target.destination_instance != null and target.destination_instance.world == &"exterior_qa_host"
		and target.destination_instance.position.is_equal_approx(second_pose.origin), "An interior door can link back to the streamed cell")
	var preview := ConfigFile.new()
	var preview_error:String = editor._build_arrival_preview(target.destination_instance, preview)
	var preview_pose:Variant = preview.get_value("preview", "arrival", null)
	_check(preview_error.is_empty() and preview.get_value("preview", "world", "") == LAYOUT_PATH
		and preview.get_value("preview", "streamer_transform", Transform3D.IDENTITY).is_equal_approx(host_transform)
		and preview_pose is Transform3D and preview_pose.origin.is_equal_approx(second_pose.origin),
		"An exterior door preview carries the saved layout, host transform, and destination pose")
	history = undo.get_history_undo_redo(undo.get_object_history_id(layout))
	var clear_succeeded:bool = panel.set_door_arrival_host(layout, null)
	_check(clear_succeeded and layout.door_arrival_host == null and history != null and history.undo()
		and layout.door_arrival_host != null, "Clearing a saved host is undoable")
	panel._edit_world(WorldspaceDefinition.new())
	EditorInterface.open_scene_from_path(CELL)
	await _frames()
	door = EditorInterface.get_edited_scene_root().get_node("Gate") as Door
	_check(editor._capture_arrival(door).contains("select and open"), "A different layout cannot silently reuse an exterior capture binding")


func _mounted_door_pose(layout:WorldspaceDefinition, cell:CellDefinition, host:Transform3D) -> Transform3D:
	var mount := Node3D.new()
	mount.transform = host
	add_child(mount)
	var adapter := CellChunkAdapter.new(mount, layout.cell_size)
	var chunk := SKChunk.new(cell.grid_position)
	chunk.data = {"scene": load(cell.scene_path), "coords": cell.grid_position}
	adapter.mount(chunk)
	var marker := mount.get_child(0).get_node("Gate/Arrival") as Marker3D
	var pose := marker.global_transform
	mount.free()
	return pose


func _write_door_fixture(path:String, label:String, root_pose:Transform3D = Transform3D.IDENTITY) -> bool:
	var root := Node3D.new()
	root.name = label
	root.transform = root_pose
	var door := Door.new()
	door.name = &"Gate"
	door.position = Vector3(2, 1, -4)
	root.add_child(door)
	door.owner = root
	var arrival := Marker3D.new()
	arrival.name = &"Arrival"
	arrival.position = Vector3(1, 2, 3)
	arrival.rotation = Vector3(0, 1.2, 0)
	door.add_child(arrival)
	arrival.owner = root
	var packed := PackedScene.new()
	var saved := packed.pack(root) == OK and ResourceSaver.save(packed, path) == OK
	root.free()
	return saved


func _check_world_editor() -> void:
	var editor = EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false)
	_check(editor != null, "The World Editor panel is registered after enabling the addon")
	if not editor:
		return
	editor._file_chosen("res://editor-fixture-world.tres", "new_world")
	_check(editor.world != null and editor.world.id == &"editor_fixture_world", "New World writes an editable worldspace")
	if not editor.world:
		return
	var world:WorldspaceDefinition = editor.world
	editor._select(Vector2i(-2, 3))
	editor._id.text = "north_gate"
	editor._file_chosen("res://editor-fixture-cell.tscn", "new_scene")
	_check(ResourceLoader.exists("res://editor-fixture-cell.tscn", "PackedScene"), "New Scene creates a saved Node3D cell")
	editor._apply_form()
	_check(world.get_cell(Vector2i(-2, 3)) != null, "The grid places a cell at signed X/Z coordinates")
	editor._set_entry()
	_check(world.entry_cell == &"north_gate", "Set Entry updates the worldspace")
	editor._id.text = "north_road"
	editor._x.value = -1
	editor._apply_form()
	_check(world.entry_cell == &"north_road" and world.get_cell(Vector2i(-2, 3)) == null,
		"Moving and renaming the entry updates both the grid and entry ID")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	history.undo()
	_check(world.entry_cell == &"north_gate" and world.get_cell(Vector2i(-2, 3)) != null,
		"Undo restores the prior cell position and entry ID")
	history.redo()
	_check(world.entry_cell == &"north_road" and world.get_cell(Vector2i(-1, 3)) != null,
		"Redo restores the edited layout")
	editor._select(Vector2i(10, 10))
	editor._id.text = "north_road"
	editor._apply_form()
	_check(world.cells.size() == 1, "Duplicate cell IDs are rejected")
	_check(editor._has_unsaved_layout(), "Applied cell changes mark the world layout unsaved")
	editor._save()
	var saved := ResourceLoader.load("res://editor-fixture-world.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	_check(saved != null and saved.entry_cell == &"north_road" and saved.validate_content().is_empty(),
		"Saving writes a runtime-compatible resource that passes content validation")
	editor._search.text = "fixture-cell"
	editor._refresh_cells()
	_check(editor._cells.item_count == 1, "Search finds cells by scene filename")
	editor._search.text = "unmatched query"
	editor._refresh_cells()
	_check(editor._cells.item_count == 0, "Search hides nonmatching cells")
	editor._search.clear()
	editor._go_to_entry()
	_check(editor._selection == Vector2i(10, 10) and editor._id.text == "north_road",
		"Navigation preserves unapplied form edits until confirmed")
	editor._discard.confirmed.emit()
	editor._discard.hide()
	_check(editor._selection == Vector2i(-1, 3), "Go to Entry focuses the entry after discarding the draft")
	await _check_cell_browser(editor, world)
	_check_add_region(editor, world)
	_check_assign_region_scene(editor, world)
	_check_move_region(editor, world)
	await _check_grid_region_selection(editor, world)
	_check_cell_jump(editor)
	_check_duplicate_cell(editor, world)
	_check_grid_cell_menu(editor)
	if not editor.HTerrainCell.is_installed():
		editor._new_terrain()
		_check(editor._status.text.contains("install_hterrain.ps1"), "Missing HTerrain gives installation help")
	else:
		_check(true, "Optional terrain addon installed")
	editor._select(Vector2i(-1, 3))
	editor._remove_cell()
	_check(world.cells.is_empty() and world.entry_cell.is_empty(), "Removing the entry clears its worldspace reference")
	var next_world := WorldspaceDefinition.new()
	editor.edit(next_world)
	_check(editor.world == world, "Switching worlds asks before leaving an unsaved layout")
	editor._save_before_switch.confirmed.emit()
	editor._save_before_switch.hide()
	var saved_removal := ResourceLoader.load("res://editor-fixture-world.tres", "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	_check(editor.world == next_world and saved_removal != null and saved_removal.cells.is_empty(),
		"Save and Continue saves the current layout before switching worlds")
	editor._select(Vector2i(4, -6))
	editor._interior.button_pressed = true
	editor._scene.text = "res://editor-fixture-cell.tscn"
	editor._apply_form()
	var interior_request:ConfigFile = editor._preview_request()
	_check(editor._preview.text == "Preview Interior" and interior_request != null
		and interior_request.get_value("preview", "interior_scene") == "res://editor-fixture-cell.tscn"
		and not interior_request.has_section_key("preview", "world") and editor._has_unsaved_layout(),
		"Preview Interior targets the selected scene without saving the world layout")
	editor._select(Vector2i(5, -6))
	editor._interior.button_pressed = true
	editor._apply_form()
	_check(editor._preview_request() == null and editor._status.text.contains("Assign a valid 3D scene"),
		"Preview Interior explains how to fix a missing scene assignment")
	editor._remove_cell()
	editor._select(Vector2i(4, -6))
	editor._remove_cell()
	_check_cell_scene_copy(editor)
	_check_replace_shared_scene(editor)
	_check_world_scene_validation(editor)


func _check_cell_jump(editor:Control) -> void:
	editor._open_cell_jump()
	_check(editor._jump_x.text == "-1" and editor._jump_z.text == "3" and editor._jump_status.text.contains("north_road"),
		"Go to Cell starts from the current coordinates and names the authored cell")
	editor._jump_x.text = "2147483648"
	editor._jump_x.text_changed.emit(editor._jump_x.text)
	editor._jump_x.text_submitted.emit(editor._jump_x.text)
	_check(editor._jump.get_ok_button().disabled and editor._jump.visible and editor._selection == Vector2i(-1, 3),
		"Go to Cell rejects coordinates outside the grid range")
	editor._jump_x.text = " -120500 "
	editor._jump_z.text = "+90100"
	editor._jump_z.text_changed.emit(editor._jump_z.text)
	var empty_preview:bool = editor._jump_status.text == "Empty square"
	editor._jump.get_ok_button().pressed.emit()
	var destination := Vector2i(-120500, 90100)
	_check(empty_preview and editor._selection == destination and not editor._jump.visible
		and editor._grid._rect(destination).get_center().is_equal_approx(editor._grid.size * 0.5),
		"Go to Cell centers the map and opens an empty square at signed coordinates")
	editor._id.text = "draft"
	editor._open_cell_jump()
	editor._jump_x.text = "-1"
	editor._jump_z.text = "3"
	editor._jump_z.text_changed.emit(editor._jump_z.text)
	editor._jump_z.text_submitted.emit(editor._jump_z.text)
	_check(editor._discard.visible and editor._selection == destination and editor._id.text == "draft",
		"Keyboard navigation keeps the draft until the user confirms")
	editor._discard.confirmed.emit()
	editor._discard.hide()


func _check_duplicate_cell(editor:Control, world:WorldspaceDefinition) -> void:
	var source := world.get_cell(Vector2i(-1, 3))
	editor._duplicate_cell.pressed.emit()
	_check(editor._jump.title == "Duplicate Cell" and editor._jump_x.text == "0"
		and editor._jump_z.text == "3" and editor._jump_status.text.contains("Reuses the source scene"),
		"Duplicate Cell suggests a nearby empty square and explains scene sharing")
	editor._jump_x.text = "-1"
	editor._jump_x.text_changed.emit(editor._jump_x.text)
	editor._jump_x.text_submitted.emit(editor._jump_x.text)
	_check(editor._jump.get_ok_button().disabled and editor._jump.visible and world.cells.size() == 1,
		"Duplicate Cell refuses an occupied square")
	var destination := Vector2i(44, -53)
	editor._jump_x.text = str(destination.x)
	editor._jump_z.text = str(destination.y)
	editor._jump_z.text_changed.emit(editor._jump_z.text)
	editor._jump.get_ok_button().pressed.emit()
	var copy := world.get_cell(destination)
	_check(copy != null and copy != source and copy.id == &"north_road_copy"
		and copy.scene_path == source.scene_path and copy.interior == source.interior
		and world.entry_cell == source.id and editor._selection == destination and editor._scene_use.text.ends_with("2"),
		"The duplicate shares the scene, gets a unique ID, and leaves the original entry in place")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	var undone := history.undo() and world.get_cell(destination) == null and world.cells.size() == 1
	var redone := undone and history.redo() and world.get_cell(destination) == copy
	_check(redone and history.undo(), "One undo or redo reverses or restores the duplicate")
	editor._select(source.grid_position)


func _check_cell_browser(editor:Control, world:WorldspaceDefinition) -> void:
	var entry := Vector2i(-1, 3)
	var interior := CellDefinition.new()
	interior.id = &"north_archive"
	interior.grid_position = Vector2i(-2, 3)
	interior.interior = true
	interior.scene_path = "res://editor-fixture-cell.tscn"
	var no_assignment := CellDefinition.new()
	no_assignment.id = &"north_empty"
	no_assignment.grid_position = Vector2i(-3, 3)
	var missing := CellDefinition.new()
	missing.id = &"north_missing"
	missing.grid_position = Vector2i(-4, 3)
	missing.scene_path = "res://missing_fixture_cell.tscn"
	world.cells.append_array([interior, no_assignment, missing])
	world.emit_changed()
	var filter:OptionButton = editor._cell_filter
	var grid:Control = editor._grid
	var list:ItemList = editor._cells
	filter.select(filter.get_item_index(editor.CellFilter.INTERIORS))
	filter.item_selected.emit(filter.selected)
	_check(list.item_count == 1 and grid._filter_active and grid._matching_cells.has(interior.grid_position)
		and not grid._matching_cells.has(entry) and editor._selection == entry,
		"The interior filter highlights matches while keeping the current map selection")
	filter.select(filter.get_item_index(editor.CellFilter.EXTERIORS))
	filter.item_selected.emit(filter.selected)
	_check(list.item_count == 3 and grid._matching_cells.has(entry), "The exterior filter includes the entry cell")
	filter.select(filter.get_item_index(editor.CellFilter.NEEDS_SCENE))
	filter.item_selected.emit(filter.selected)
	_check(list.item_count == 2 and grid._matching_cells.has(no_assignment.grid_position)
		and grid._matching_cells.has(missing.grid_position), "Needs Scene includes blank and missing assignments")
	editor._search.text = "MISSING north"
	editor._search.text_changed.emit(editor._search.text)
	_check(list.item_count == 1 and list.get_item_metadata(0) == missing.grid_position,
		"Search terms combine with the selected type filter")
	_check(world.cells.size() == 4 and grid._buckets.values()[0].size() == 4, "Filtering preserves occupied squares in the map index")
	editor._search.clear()
	filter.select(filter.get_item_index(editor.CellFilter.ALL))
	filter.item_selected.emit(filter.selected)
	var arrow := InputEventKey.new()
	arrow.pressed = true
	arrow.keycode = KEY_LEFT
	grid._gui_input(arrow)
	_check(editor._selection == interior.grid_position and list.get_selected_items().size() == 1,
		"Arrow navigation moves the grid and list selection")
	editor._id.text = "unsaved draft"
	grid._gui_input(arrow)
	_check(editor._selection == interior.grid_position and editor._discard.visible and editor._id.text == "unsaved draft",
		"Arrow navigation protects unapplied changes")
	editor._discard.get_ok_button().pressed.emit()
	_check(editor._selection == no_assignment.grid_position, "Confirming a keyboard move reaches the intended cell")
	editor._select(Vector2i(-2147483648, 3))
	grid._gui_input(arrow)
	_check(editor._selection == Vector2i(-2147483648, 3), "Arrow navigation stops at the signed coordinate limit")
	editor._select(interior.grid_position)
	var enter := InputEventKey.new()
	enter.pressed = true
	enter.keycode = KEY_ENTER
	grid._gui_input(enter)
	await _frames()
	var opened := EditorInterface.get_edited_scene_root()
	_check(opened != null and opened.scene_file_path == interior.scene_path, "Enter opens an authored cell scene from the grid")
	EditorInterface.open_scene_from_path("res://main.tscn")
	await _frames()
	grid.focus_cell(entry)
	var double_click := InputEventMouseButton.new()
	double_click.pressed = true
	double_click.button_index = MOUSE_BUTTON_LEFT
	double_click.double_click = true
	double_click.position = grid._rect(entry).get_center()
	grid._gui_input(double_click)
	await _frames()
	opened = EditorInterface.get_edited_scene_root()
	_check(editor._selection == entry and opened != null and opened.scene_file_path == interior.scene_path,
		"Double-click selects and opens the cell at the pointer")
	world.cells.erase(interior)
	world.cells.erase(no_assignment)
	world.cells.erase(missing)
	world.emit_changed()


func _check_add_region(editor:Control, world:WorldspaceDefinition) -> void:
	var entry := world.get_cell(Vector2i(-1, 3))
	var reserved := CellDefinition.new()
	reserved.id = &"cell_0_3"
	reserved.grid_position = Vector2i(20, -8)
	reserved.scene_path = entry.scene_path
	world.cells.append(reserved)
	world.emit_changed()
	editor._open_region()
	var dialog:ConfirmationDialog = editor._region
	_check(dialog.visible and not dialog._action_row.visible
		and dialog._preview._region_cells.size() == 8 and dialog._scene.text.is_empty(),
		"Add Region previews unassigned cells and excludes the occupied start")
	dialog._end_x.text = "1.5"
	dialog._refresh()
	_check(dialog.get_ok_button().disabled and dialog._preview._region_cells.is_empty(), "Region coordinates must be whole numbers")
	dialog._end_x.text = "2147483647"
	dialog._refresh()
	_check(dialog.get_ok_button().disabled and dialog._summary.text.contains("1024"), "Oversized regions are rejected before enumeration")
	dialog._end_x.text = "1"
	dialog._end_z.text = "4"
	dialog._refresh()
	_check(dialog._planned.size() == 5 and dialog._summary.text.contains("1 occupied"), "The preview counts new and occupied squares")
	dialog._set_scene(entry.scene_path)
	_check(dialog._scene.text == entry.scene_path.get_file() and dialog._scene_path == entry.scene_path
		and dialog._summary.text.contains("share"), "A region can assign an existing shared scene")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	dialog.get_ok_button().pressed.emit()
	var occupied := world.get_cell(Vector2i(0, 3))
	_check(not dialog.visible and world.cells.size() == 7 and world.get_cell(entry.grid_position) == entry
		and world.entry_cell == entry.id and occupied != null and occupied.id == &"cell_0_3_2",
		"The region preserves existing cells and chooses a unique ID for every addition")
	var valid_region := true
	for coords in [Vector2i(0, 3), Vector2i(1, 3), Vector2i(-1, 4), Vector2i(0, 4), Vector2i(1, 4)]:
		var cell := world.get_cell(coords)
		valid_region = valid_region and cell != null and not cell.interior and cell.scene_path == entry.scene_path
	_check(valid_region, "The generated rectangle has exterior cells with the chosen scene")
	_check(history != null and history.undo() and world.cells.size() == 2 and world.get_cell(entry.grid_position) == entry,
		"Undo removes the region as one edit")
	_check(history != null and history.redo() and world.cells.size() == 7 and history.undo(),
		"Redo restores the same region as one edit")
	world.cells.erase(reserved)
	world.emit_changed()


func _check_assign_region_scene(editor:Control, world:WorldspaceDefinition) -> void:
	var start := Vector2i(-1, 3)
	var entry := world.get_cell(start)
	var blank := CellDefinition.new()
	blank.id = &"region_blank"
	blank.grid_position = start + Vector2i.RIGHT
	var previous := CellDefinition.new()
	previous.id = &"region_old"
	previous.grid_position = start + Vector2i(2, 0)
	previous.scene_path = "res://old_region_scene.tscn"
	var interior := CellDefinition.new()
	interior.id = &"region_inside"
	interior.grid_position = start + Vector2i.DOWN
	interior.interior = true
	var outside := CellDefinition.new()
	outside.id = &"region_outside"
	outside.grid_position = start + Vector2i.LEFT
	world.cells.append_array([blank, previous, interior, outside])
	world.emit_changed()
	editor._select(start)
	for control:Control in editor._world_actions:
		if control is MenuButton and control.text == "Regions":
			control.get_popup().id_pressed.emit(editor.RegionDialog.RegionAction.ASSIGN)
			break
	var dialog:ConfirmationDialog = editor._region
	_check(dialog.visible and dialog.title == "Assign Scene in Region" and dialog.get_ok_button().disabled
		and not dialog._replace_assignments.button_pressed, "Region assignment opens from the menu and requires a scene")
	dialog._set_scene(entry.scene_path)
	_check(dialog._preview._region_cells == [blank.grid_position] and dialog._summary.text.contains("2 unchanged")
		and not dialog.get_ok_button().disabled, "The default preview targets only blank exterior assignments in the region")
	dialog._replace_assignments.button_pressed = true
	_check(dialog._preview._region_cells == [blank.grid_position, previous.grid_position]
		and dialog._summary.text.contains("1 existing scene"), "Enabling replacement previews the additional cell and its overwrite")
	previous.scene_path = "res://newer_region_scene.tscn"
	dialog.get_ok_button().pressed.emit()
	_check(dialog.visible and dialog._summary.text.contains("Review the updated layout")
		and world.get_cell(blank.grid_position) == blank,
		"A scene assignment changed behind the preview requires confirmation again")
	dialog.get_ok_button().pressed.emit()
	var updated_blank := world.get_cell(blank.grid_position)
	var updated_previous := world.get_cell(previous.grid_position)
	_check(not dialog.visible and world.cells.size() == 5 and world.entry_cell == entry.id
		and updated_blank.id == blank.id and updated_blank.scene_path == entry.scene_path
		and updated_previous.id == previous.id and updated_previous.scene_path == entry.scene_path
		and world.get_cell(interior.grid_position) == interior and world.get_cell(outside.grid_position) == outside,
		"Assigning a region preserves cell IDs, the entry cell, and cells outside the preview")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	_check(history != null and history.undo() and world.get_cell(blank.grid_position) == blank
		and world.get_cell(previous.grid_position) == previous and history.redo()
		and world.get_cell(previous.grid_position) == updated_previous and history.undo(),
		"One undo and redo restore the whole batch")
	for cell in [blank, previous, interior, outside]:
		world.cells.erase(cell)
	world.emit_changed()


func _check_move_region(editor:Control, world:WorldspaceDefinition) -> void:
	var start := Vector2i(-1, 3)
	var entry := world.get_cell(start)
	var second := CellDefinition.new()
	second.id = &"moving_road"
	second.scene_path = entry.scene_path
	second.grid_position = start + Vector2i.RIGHT
	var interior := CellDefinition.new()
	interior.id = &"stationary_interior"
	interior.scene_path = entry.scene_path
	interior.grid_position = start + Vector2i(2, 0)
	interior.interior = true
	world.cells.append_array([second, interior])
	world.emit_changed()
	editor._select(start)
	editor._open_region(editor.RegionDialog.RegionAction.MOVE)
	var dialog:ConfirmationDialog = editor._region
	dialog._end_x.text = str(interior.grid_position.x)
	dialog._end_z.text = str(start.y)
	dialog._refresh()
	_check(dialog.visible and dialog.size.y <= 600.0 * EditorInterface.get_editor_scale()
		and dialog.title == "Move Exterior Region" and dialog.get_ok_button().disabled
		and dialog._preview._move_sources.size() == 2 and dialog._preview._move_blocked == [interior.grid_position],
		"Move Region shows both exterior sources and marks a stationary interior destination as blocked")
	dialog._offset_x.text = "1.5"
	dialog._refresh()
	_check(dialog.get_ok_button().disabled and dialog._summary.text.contains("whole-number offset"),
		"Move Region rejects non-integer offsets")
	dialog._offset_x.text = "0"
	dialog._refresh()
	_check(dialog.get_ok_button().disabled and dialog._summary.text.contains("nonzero"),
		"A zero offset leaves the layout untouched")
	var preview:Control = dialog._preview
	var center:Vector2 = preview._center
	var anchor:Vector2i = preview._anchor
	var tile:float = preview._tile
	var destination := start + Vector2i.LEFT
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = preview._rect(destination + Vector2i.UP).get_center()
	preview._gui_input(click)
	_check(preview.mouse_filter == Control.MOUSE_FILTER_STOP and preview.selection == start
		and dialog._offset_x.text == "-1" and dialog._offset_z.text == "-1"
		and preview._region_cells == [destination + Vector2i.UP, start + Vector2i.UP],
		"Clicking the map positions the start cell and updates both offset fields")
	_check(preview._center == center and preview._anchor == anchor and preview._tile == tile
		and dialog.visible and world.get_cell(start) == entry and world.get_cell(destination) == null,
		"Picking a destination preserves the preview viewport and leaves the world untouched")
	click.double_click = true
	click.position = preview._rect(start + Vector2i.RIGHT).get_center()
	preview._gui_input(click)
	_check(dialog.visible and dialog.get_ok_button().disabled and dialog._offset_x.text == "1"
		and dialog._offset_z.text == "0" and preview._move_blocked == [interior.grid_position],
		"Double-clicking previews a blocked destination without confirming")
	click.double_click = false
	click.position = preview._rect(destination).get_center()
	preview._gui_input(click)
	_check(not dialog.get_ok_button().disabled and dialog._preview._region_cells == [destination, start],
		"A move can overlap source squares that will be vacated in the same action")
	var blocker := CellDefinition.new()
	blocker.grid_position = destination
	world.cells.append(blocker)
	dialog.get_ok_button().pressed.emit()
	_check(dialog.visible and dialog.get_ok_button().disabled and world.get_cell(start) == entry
		and dialog._summary.text.contains("Review the updated layout"),
		"Confirming a stale preview checks newly occupied destinations before editing")
	world.cells.erase(blocker)
	world.emit_changed()
	dialog.get_ok_button().pressed.emit()
	var moved_entry := world.get_cell(destination)
	var moved_road := world.get_cell(start)
	_check(not dialog.visible and moved_entry != null and moved_road != null and editor._selection == destination
		and moved_entry.id == entry.id and moved_road.id == second.id and moved_road.scene_path == second.scene_path
		and world.entry_cell == entry.id and world.get_cell(interior.grid_position) == interior,
		"Moving keeps cell IDs, scene assignments, the entry cell, and untouched interiors")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	_check(history != null and history.undo() and world.get_cell(start) == entry and world.get_cell(second.grid_position) == second
		and world.get_cell(destination) == null and editor._selection == start,
		"One undo restores original cells and selection")
	_check(history != null and history.redo() and world.get_cell(destination) == moved_entry
		and editor._selection == destination and history.undo(),
		"One redo restores the moved region and focuses its destination")
	var extreme := WorldspaceDefinition.new()
	var far := CellDefinition.new()
	far.grid_position = Vector2i(2147483647, 0)
	extreme.cells.append(far)
	var plan:Dictionary = editor.RegionDialog.plan_move(extreme, far.grid_position, far.grid_position, Vector2i.RIGHT)
	_check(plan.has("error") and plan.error.contains("outside the grid") and plan.destinations.is_empty(),
		"Moving beyond the signed grid boundary is rejected before coordinates can wrap")
	world.cells.erase(second)
	world.cells.erase(interior)
	world.emit_changed()


func _check_grid_region_selection(editor:Control, world:WorldspaceDefinition) -> void:
	editor.get_parent().reveal(editor)
	await _frames()
	var start := Vector2i(-1, 3)
	var opposite := start + Vector2i(1, 1)
	var original := world.get_cell(start)
	editor._select(start)
	editor._grid.focus_cell(start)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.shift_pressed = true
	press.position = editor._grid._rect(start).get_center()
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = editor._grid._rect(opposite).get_center()
	editor._grid._gui_input(press)
	editor._grid._gui_input(motion)
	_check(editor._grid._selection_start == start and editor._grid._selection_corner == opposite
		and not editor._region.visible and editor._selection == start and world.get_cell(start) == original,
		"Shift-drag previews a cell-aligned rectangle before opening the move dialog")
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.shift_pressed = false
	release.position = motion.position
	editor._grid._gui_input(release)
	var dialog:ConfirmationDialog = editor._region
	_check(dialog.visible and dialog.title == "Move Exterior Region" and dialog._start == start
		and dialog._end_x.text == str(opposite.x) and dialog._end_z.text == str(opposite.y)
		and editor._grid._selection_start == null and world.get_cell(start) == original,
		"Releasing the mouse opens Move Region with the exact corners after Shift is released")
	var actions:OptionButton = dialog._actions
	dialog._offset_x.text = "-1"
	var assign_index := actions.get_item_index(editor.RegionDialog.RegionAction.ASSIGN)
	actions.select(assign_index)
	actions.item_selected.emit(assign_index)
	_check(dialog._action_row.visible and dialog.title == "Assign Scene in Region"
		and dialog._scene_actions.visible and dialog._replace_assignments.visible and not dialog._move_actions.visible
		and dialog.get_ok_button().disabled and dialog._end_x.text == str(opposite.x)
		and dialog._end_z.text == str(opposite.y),
		"The action selector uses the drawn corners for an assignment preview")
	var add_index := actions.get_item_index(editor.RegionDialog.RegionAction.ADD)
	actions.select(add_index)
	actions.item_selected.emit(add_index)
	_check(dialog.get_ok_button().text == "Add Cells" and not dialog._replace_assignments.visible
		and dialog._preview._region_cells.size() == 3 and not dialog.get_ok_button().disabled
		and world.get_cell(start) == original and world.get_cell(opposite) == null,
		"Switching to Add Cells previews empty squares without changing the world")
	var move_index := actions.get_item_index(editor.RegionDialog.RegionAction.MOVE)
	actions.select(move_index)
	actions.item_selected.emit(move_index)
	_check(dialog.get_ok_button().text == "Move Cells" and dialog._offset_x.text == "-1"
		and dialog._preview.selection == start and not dialog._scene_actions.visible,
		"Switching back to Move Cells retains the move offset and restores the start marker")
	dialog.hide()
	await _frames()

	var extend := InputEventKey.new()
	extend.pressed = true
	extend.shift_pressed = true
	extend.keycode = KEY_LEFT
	var enter := InputEventKey.new()
	enter.pressed = true
	enter.keycode = KEY_ENTER
	var cancel := InputEventKey.new()
	cancel.pressed = true
	cancel.keycode = KEY_ESCAPE
	editor._grid._gui_input(extend)
	editor._grid._gui_input(cancel)
	_check(editor._grid._selection_start == null and not dialog.visible and editor._selection == start,
		"Escape cancels the uncommitted region and preserves the selected cell")
	editor._grid._gui_input(extend)
	extend.keycode = KEY_UP
	editor._grid._gui_input(extend)
	editor._grid._gui_input(enter)
	_check(dialog.visible and dialog._start == start
		and dialog._end_x.text == str(start.x - 1) and dialog._end_z.text == str(start.y - 1),
		"Shift and arrow keys can extend both axes and Enter opens the move dialog")
	dialog.hide()
	await _frames()

	editor._id.text = "region_draft"
	extend.keycode = KEY_RIGHT
	editor._grid._gui_input(extend)
	editor._grid._gui_input(enter)
	_check(editor._discard.visible and not dialog.visible and editor._id.text == "region_draft",
		"Region selection respects the existing unapplied-cell prompt")
	editor._discard.get_ok_button().pressed.emit()
	_check(dialog.visible and dialog._start == start and dialog._end_x.text == str(start.x + 1)
		and editor._id.text == String(original.id) and world.get_cell(start) == original,
		"Discarding the cell draft opens the requested region with its captured corners")
	dialog.hide()


func _check_grid_cell_menu(editor:Control) -> void:
	var entry := Vector2i(-1, 3)
	editor._grid.focus_cell(entry)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_RIGHT
	click.position = editor._grid._rect(entry).get_center()
	editor._grid._gui_input(click)
	var menu:PopupMenu = editor._cell_menu
	var actions := PackedStringArray()
	for index in menu.item_count:
		if not menu.is_item_separator(index) and not menu.is_item_disabled(index):
			actions.append(menu.get_item_text(index))
	_check(menu.visible and "Open Scene" in actions and "Duplicate Cell…" in actions and "Set as Entry Cell" not in actions,
		"Right-click opens the mapped cell menu with valid actions")
	for index in menu.item_count:
		if menu.get_item_text(index) == "Duplicate Cell…":
			menu.id_pressed.emit(menu.get_item_id(index))
			break
	_check(not menu.visible and editor._jump.visible and editor._jump.title == "Duplicate Cell",
		"Duplicate Cell from the map opens the coordinate dialog")
	editor._jump.hide()
	editor._id.text = "draft"
	var empty := Vector2i(2, -4)
	editor._grid.cell_menu_requested.emit(empty, Vector2i(120, 120))
	_check(editor._discard.visible and not menu.visible and editor._selection == entry,
		"Right-clicking another cell preserves the current draft until confirmed")
	editor._discard.get_ok_button().pressed.emit()
	_check(menu.visible and editor._selection == empty and menu.item_count == 3
		and menu.get_item_text(0) == "Assign Existing Scene…",
		"An empty grid square lists scene and terrain authoring actions")
	menu.hide()
	editor._select(entry)


func _check_world_grid_culling() -> void:
	var grid := preload("res://addons/skelerealms/tools/world_editor_grid.gd").new()
	grid.size = Vector2(820, 440)
	var world := WorldspaceDefinition.new()
	for x in range(-64, 64, 4):
		for z in range(-64, 64, 4):
			var cell := CellDefinition.new()
			cell.grid_position = Vector2i(x, z)
			world.cells.append(cell)
	grid.world = world
	grid.rebuild_layout()
	var viewport_rect := Rect2(Vector2.ZERO, grid.size)
	var matched := true
	for position in [Vector2i(-17, -16), Vector2i(0, 0), Vector2i(16, 15), Vector2i(2048, -2048)]:
		grid.focus_cell(position)
		var candidates := grid._draw_candidates(grid._origin())
		var expected := world.cells.filter(func(cell:CellDefinition): return viewport_rect.intersects(grid._rect(cell.grid_position)))
		var actual := candidates.filter(func(cell:CellDefinition): return viewport_rect.intersects(grid._rect(cell.grid_position)))
		matched = matched and expected.size() == actual.size() and expected.all(func(cell:CellDefinition): return actual.has(cell))
		matched = matched and candidates.size() < world.cells.size() / 4
	_check(matched, "The grid culls off-screen cells without losing visible cells across signed bucket boundaries")
	grid.frame_world()
	_check(grid._draw_candidates(grid._origin()) == world.cells, "Wide views can scan the authored cells instead of walking empty buckets")
	var moved := world.cells[0]
	moved.grid_position = Vector2i(820, -715)
	grid.rebuild_layout()
	grid.focus_cell(moved.grid_position)
	_check(grid._draw_candidates(grid._origin()).has(moved), "Rebuilding the grid index brings moved cells into view")
	var far_west := CellDefinition.new()
	far_west.grid_position = Vector2i(-2147483648, 2147483647)
	var far_east := CellDefinition.new()
	far_east.grid_position = Vector2i(2147483647, -2147483648)
	world.cells.append_array([far_west, far_east])
	grid.rebuild_layout()
	grid.frame_world()
	_check(viewport_rect.encloses(grid._rect(far_west.grid_position)) and viewport_rect.encloses(grid._rect(far_east.grid_position)),
		"Frame World includes cells at opposite ends of the coordinate range")
	grid.focus_cell(far_west.grid_position)
	var center := grid.size * 0.5
	var adjacent := far_west.grid_position + Vector2i.RIGHT
	_check(grid._cell_at(center) == far_west.grid_position
		and grid._cell_at(center + Vector2.RIGHT * grid._tile) == adjacent
		and grid._cell_at(center - Vector2.RIGHT * grid._tile) == null
		and grid._draw_candidates(grid._origin()).has(far_west),
		"Close-up rendering and hit testing distinguish adjacent squares at the grid limit")
	grid._move_view(Vector2.RIGHT)
	_check(grid._cell_at(center) == adjacent, "Panning by one cell preserves the exact coordinate near the grid limit")
	grid.free()


func _check_cell_scene_copy(editor:Control) -> void:
	var shared_path := "res://editor-fixture-shared-cell.tscn"
	var shared := Node3D.new()
	shared.name = "SharedCell"
	var mesh := MeshInstance3D.new()
	mesh.name = "LocalMesh"
	mesh.mesh = BoxMesh.new()
	shared.add_child(mesh)
	mesh.owner = shared
	var prop_path := "res://editor-fixture-cell.tscn"
	var prop := (ResourceLoader.load(prop_path) as PackedScene).instantiate()
	prop.name = "SharedProp"
	shared.add_child(prop)
	prop.owner = shared
	var source_scene := PackedScene.new()
	var saved := source_scene.pack(shared) == OK and ResourceSaver.save(source_scene, shared_path) == OK
	shared.free()
	_check(saved, "The shared cell fixture contains both a local mesh and an external scene")
	var source_contents := FileAccess.get_file_as_string(shared_path)

	var world := WorldspaceDefinition.new()
	world.id = &"fixture_shared_layout"
	var first := CellDefinition.new()
	first.id = &"original"
	first.scene_path = shared_path
	var second := first.duplicate() as CellDefinition
	second.id = &"copy_target"
	second.grid_position = Vector2i(1, 0)
	world.cells = [first, second]
	editor.edit(world)
	editor._select(second.grid_position)
	EditorInterface.get_resource_filesystem().update_file(shared_path)
	var shared_uid := ResourceLoader.get_resource_uid(shared_path)
	if shared_uid != ResourceUID.INVALID_ID and not ResourceUID.has_id(shared_uid):
		ResourceUID.add_id(shared_uid, shared_path)
	editor._set_scene_path(ResourceUID.id_to_text(shared_uid))
	_check(shared_uid != ResourceUID.INVALID_ID and editor._scene_use.text.ends_with("2"),
		"Scene Use matches a UID path with both assignments of the same saved scene")
	editor._select(second.grid_position)
	editor._show_scene_usage()
	var users:ItemList = editor._scene_usage_cells
	var shows_both := users.item_count == 2 and users.get_item_text(1).contains("copy_target")
	editor._locate_scene_user.pressed.emit()
	_check(shows_both and editor._selection == Vector2i.ZERO, "Scene Use identifies both cells and locates the selected result")
	editor._select(second.grid_position)
	editor._id.text = "draft_id"
	editor._show_scene_usage()
	editor._locate_scene_user.pressed.emit()
	_check(editor._discard.visible and editor._selection == second.grid_position and editor._id.text == "draft_id",
		"Scene Use preserves unapplied edits while asking before switching cells")
	editor._discard.canceled.emit()
	editor._discard.hide()
	editor._select(second.grid_position)
	editor._set_scene_path(ResourceUID.id_to_text(shared_uid))
	var copy_path := "res://worlds/editor-fixture-copy.tscn"
	editor._file_chosen(copy_path, "copy_scene")
	_check(editor._scene.text == copy_path and world.get_cell(second.grid_position).scene_path == shared_path
		and not editor._has_unsaved_layout() and editor._scene_use.text.ends_with("0"),
		"Copy Scene stages its assignment and the new file has no assigned users")
	var copied := ResourceLoader.load(copy_path) as PackedScene if ResourceLoader.exists(copy_path, "PackedScene") else null
	var root := copied.instantiate() if copied else null
	var local_mesh := root.get_node_or_null("LocalMesh") as MeshInstance3D if root else null
	var shared_prop := root.get_node_or_null("SharedProp") if root else null
	var copy_uid := ResourceLoader.get_resource_uid(copy_path) if copied else ResourceUID.INVALID_ID
	_check(local_mesh != null and local_mesh.mesh.resource_path.get_slice("::", 0) == copy_path
		and shared_prop != null and shared_prop.scene_file_path == prop_path
		and copy_uid != ResourceUID.INVALID_ID and copy_uid != ResourceLoader.get_resource_uid(shared_path),
		"The copied scene owns its mesh, retains shared scene instances, and gets its own UID")
	if root:
		root.free()
	editor._apply_form()
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	var assigned := world.get_cell(second.grid_position).scene_path == copy_path and world.get_cell(Vector2i.ZERO).scene_path == shared_path
	assigned = assigned and editor._scene_use.text.ends_with("1")
	var undone := assigned and history.undo() and world.get_cell(second.grid_position).scene_path == shared_path
	_check(undone and FileAccess.file_exists(copy_path) and editor._scene_use.text.ends_with("2"),
		"Applying the copy and undoing the assignment refresh Scene Use")
	editor._file_chosen(shared_path, "copy_scene")
	_check(editor._status.text.contains("already in use") and FileAccess.get_file_as_string(shared_path) == source_contents,
		"Copy Scene preserves the original scene when the destination already exists")


func _check_replace_shared_scene(editor:Control) -> void:
	var world := WorldspaceDefinition.new()
	world.id = &"fixture_scene_repair"
	var source := "res://missing-shared-cell-scene.tscn"
	var destination := "res://editor-fixture-cell.tscn"
	var road := CellDefinition.new()
	road.id = &"west_road"
	road.scene_path = source
	var room := CellDefinition.new()
	room.id = &"west_room"
	room.grid_position = Vector2i(-1, -3)
	room.scene_path = "res://./missing-shared-cell-scene.tscn"
	room.interior = true
	var untouched := CellDefinition.new()
	untouched.id = &"east_yard"
	untouched.grid_position = Vector2i(2, 1)
	untouched.scene_path = destination
	world.cells = [road, room, untouched]
	world.entry_cell = road.id
	editor.edit(world)
	var expected:Array[CellDefinition] = editor._cells_using_scene(source)
	room.scene_path = destination
	editor._replace_scene_assignments(destination, world, source, expected)
	_check(road.scene_path == source and editor._status.text.contains("assignments changed"),
		"Bulk scene replacement refuses a stale list of assignments")
	room.scene_path = "res://./missing-shared-cell-scene.tscn"
	editor._replace_scene_assignments("res://editor-fixture-world.tres", world, source, expected)
	_check(road.scene_path == source and world.get_cell(room.grid_position) == room and editor._status.text.contains("packed scene"),
		"Bulk scene replacement validates the destination before changing assignments")
	editor._show_scene_usage()
	_check(editor._scene_usage_cells.item_count == 2 and not editor._replace_scene_users.disabled,
		"Scene Use offers bulk repair for all cells sharing a missing path")
	editor._replace_scene_users.pressed.emit()
	var picker:EditorFileDialog
	for dialog:EditorFileDialog in editor.find_children("*", "EditorFileDialog", false, false):
		if dialog.title == "Replace Scene in 2 Cells":
			picker = dialog
			break
	_check(not editor._scene_usage.visible and picker != null and picker.visible,
		"The replacement picker identifies how many cell assignments it will change")
	if picker:
		picker.file_selected.emit(destination)
		picker.hide()
		picker.queue_free()
	var replaced := world.get_cell(road.grid_position).scene_path == destination and world.get_cell(room.grid_position).scene_path == destination
	replaced = replaced and world.get_cell(room.grid_position).interior and world.entry_cell == road.id and world.get_cell(untouched.grid_position) == untouched
	_check(replaced and editor._scene_use.text.ends_with("3"), "One replacement updates both assignments and preserves other cell settings")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(world))
	var undone := replaced and history.undo() and world.get_cell(road.grid_position) == road and world.get_cell(room.grid_position) == room
	var redone := undone and history.redo() and world.get_cell(room.grid_position).scene_path == destination
	_check(redone and history.undo(), "One undo restores every old assignment and redo applies the replacement again")


func _check_world_scene_validation(editor:Control) -> void:
	var inherited_path := "res://editor-fixture-inherited-cell.tscn"
	var inherited_file := FileAccess.open(inherited_path, FileAccess.WRITE)
	inherited_file.store_string('[gd_scene format=3]\n\n[ext_resource type="PackedScene" path="res://editor-fixture-cell.tscn" id="1"]\n\n[node name="InheritedCell" instance=ExtResource("1")]\n')
	inherited_file.close()
	_check(WorldspaceDefinition.check_cell_scene(inherited_path).is_empty(),
		"World validation accepts a cell inheriting a native 3D scene")

	var flat_path := "res://editor-fixture-flat-cell.tscn"
	var flat_file := FileAccess.open(flat_path, FileAccess.WRITE)
	flat_file.store_string('[gd_scene format=3]\n\n[node name="FlatCell" type="Node2D"]\n')
	flat_file.close()
	var invalid_world := WorldspaceDefinition.new()
	invalid_world.id = &"fixture_invalid_layout"
	var exterior := CellDefinition.new()
	exterior.id = &"first"
	exterior.scene_path = flat_path
	var interior := CellDefinition.new()
	interior.id = &"second"
	interior.interior = true
	interior.grid_position = Vector2i(8, -3)
	interior.scene_path = flat_path
	invalid_world.cells = [exterior, interior]
	invalid_world.entry_cell = interior.id
	editor.edit(invalid_world)
	editor._validate()
	var issues:ItemList = editor._issues
	var affected_index := -1
	var shared_count := 0
	for index in issues.item_count:
		if not issues.get_item_text(index).contains("Node2D root"):
			continue
		shared_count += 1
		if issues.get_item_metadata(index) == interior.grid_position:
			affected_index = index
	if affected_index >= 0:
		issues.select(affected_index)
		issues.item_selected.emit(affected_index)
	_check(affected_index >= 0 and editor._validation_summary.text == "3 issues found"
		and editor._validation_detail.text.contains("Use a Node3D root") and not editor._locate_issue.disabled,
		"World validation shows the complete selected issue and an explicit Locate Cell action")
	if affected_index >= 0:
		editor._locate_issue.pressed.emit()
	else:
		editor._validation.hide()
	_check(shared_count == 2 and affected_index >= 0 and editor._selection == interior.grid_position,
		"World validation finds every cell sharing an invalid 2D scene and focuses the chosen cell")
	_check(invalid_world.validate_content().any(func(issue:Dictionary):
		return issue.type == "interior_entry" and issue.coords == interior.grid_position),
		"World validation flags an interior configured as the exterior arrival")
	_check(editor._preview_request() == null and editor._status.text.contains("Node2D root"),
		"Preview Interior rejects a 2D room before launching another window")
	editor._select(Vector2i(2, 4))
	editor._scene.text = flat_path
	editor._apply_form()
	_check(invalid_world.get_cell(Vector2i(2, 4)) == null and editor._status.text.contains("Node2D root"),
		"Apply Cell keeps an invalid scene out of the layout")
	editor._select(Vector2i.ZERO)


func _check_content_browser() -> void:
	var base := EditorInterface.get_base_control()
	var browser = base.find_child("SkelerealmsContentBrowser", true, false)
	_check(browser != null, "The Content Browser is registered after enabling the addon")
	if not browser:
		return
	var quest_path := "res://catalog-fixture-quest.tres"
	var quest_file := FileAccess.open(quest_path, FileAccess.WRITE)
	quest_file.store_string('[gd_resource type="Resource" load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://addons/skelerealms/scripts/quests/quest_definition.gd" id="1"]\n\n[resource]\nscript = ExtResource("1")\nid = &"quest_catalog"\nquest_name = "Quarry Survey"\n')
	quest_file.close()
	var source_path := "res://catalog-fixture-source.tscn"
	var source_file := FileAccess.open(source_path, FileAccess.WRITE)
	source_file.store_string('[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Resource" path="res://catalog-fixture-quest.tres" id="1"]\n\n[node name="CatalogFixture" type="Node3D"]\nmetadata/quest = ExtResource("1")\n')
	source_file.close()
	var duplicate := QuestDefinition.new()
	duplicate.id = &"quest_catalog"
	duplicate.quest_name = "Survey Copy"
	var duplicate_path := "res://catalog-fixture-copy.tres"
	_check(ResourceSaver.save(duplicate, duplicate_path) == OK, "The duplicate quest fixture is written")
	var weapon := WeaponDefinition.new()
	weapon.id = &"quest_catalog"
	weapon.display_name = "Survey Sidearm"
	var weapon_path := "res://catalog-fixture-weapon.res"
	_check(ResourceSaver.save(weapon, weapon_path) == OK, "The binary record fixture is written")
	var filesystem := EditorInterface.get_resource_filesystem()
	for path in [quest_path, duplicate_path, weapon_path, source_path]:
		filesystem.update_file(path)
	browser.get_parent().reveal(browser)
	browser.invalidate()
	for frame in 180:
		if not browser._needs_scan and not browser.is_processing():
			break
		await get_tree().process_frame
	_check(browser._records.any(func(row:Dictionary): return row.path == quest_path and row.title == "Quarry Survey"),
		"The browser indexes legacy resource files without script_class metadata")
	_check(browser._records.any(func(row:Dictionary): return row.path == weapon_path and row.title == "Survey Sidearm"),
		"The browser indexes saved binary resources")
	browser._search.text = "quest_catalog"
	browser._issues_only.set_pressed_no_signal(true)
	browser._show_records()
	_check(browser._tree.get_root().get_child_count() == 2,
		"The ID issues filter finds both duplicate quests and leaves the separate weapon ID domain clear")
	browser._search.text = "QUARRY survey"
	browser._show_records()
	_check(browser._selected_path == quest_path, "A case-insensitive title match selects the only result")
	browser._find_references()
	for frame in 180:
		if not browser._references.is_processing():
			break
		await get_tree().process_frame
	var reference_list:ItemList = browser._references._results
	var found_source:bool = reference_list.item_count == 1 and reference_list.get_item_metadata(0) == source_path
	_check(found_source and browser._references._inspect.disabled,
		"Where Used finds a saved scene dependency without offering a rule for a file-only match")
	if found_source:
		reference_list.select(0)
		reference_list.item_selected.emit(0)
		browser._references._open_file.pressed.emit()
	else:
		browser._references.hide()
	await _frames()
	var scene_root := EditorInterface.get_edited_scene_root()
	_check(scene_root != null and scene_root.scene_file_path == source_path, "Where Used opens its scene result")
	browser._open_selected()
	await _frames()
	var workspace:TabContainer = browser.get_parent()
	var quest_editor = workspace.get_current_tab_control()
	_check(workspace.get_tab_title(workspace.current_tab) == "Quests" and quest_editor._editing.id == &"quest_catalog",
		"Opening a quest record routes to its graph editor")
	workspace.reveal(browser)
	await _check_id_references(browser, quest_path)
	var world_path := "res://catalog-fixture-world.tres"
	browser._create_record(world_path, 0)
	var editor = base.find_child("SkelerealmsWorldEditor", true, false)
	_check(editor.world != null and editor.world.resource_path == world_path and editor.world.id == &"catalog_fixture_world",
		"New Worldspace creates a native resource, assigns an ID, and opens the World Editor")
	browser._create_record(world_path, 1)
	_check((ResourceLoader.load(world_path, "", ResourceLoader.CACHE_MODE_IGNORE) is WorldspaceDefinition) and browser._notice.text.contains("preserved"),
		"Record creation preserves an existing file")


func _check_id_references(browser:Control, quest_path:String) -> void:
	var prerequisite := DialogueChoiceCondition.new()
	prerequisite.type = "quest_status"
	prerequisite.quest_id = &"quest_catalog"
	var activation := DialogueChoiceEffect.new()
	activation.type = "activate_quest"
	activation.quest_id = &"quest_catalog"
	var inactive := DialogueChoiceEffect.new()
	inactive.quest_id = &"quest_catalog"
	var choice := DialogueChoice.new()
	choice.attempt_skill = &"speech"
	choice.conditions = [prerequisite]
	choice.effects = [inactive]
	choice.fail_effects = [activation]
	var node := DialogueNode.new()
	node.choices = [choice]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"editor_id_dialogue"
	dialogue.nodes = [node]
	var dialogue_path := "res://id-fixture-dialogue.res"
	var scene_record := DialogueScene.new()
	scene_record.dialogue_id = dialogue.id
	var scene_path := "res://id-fixture-performance.tres"
	var faction := Coven.new()
	faction.coven_id = &"editor_id_faction"
	var faction_path := "res://id-fixture-faction.tres"
	var opinions := CovenOpinionOverride.new()
	opinions.target_coven_id = faction.coven_id
	var manifest := ModManifest.new()
	manifest.coven_opinion_overrides = [opinions]
	var manifest_path := "res://id-fixture-manifest.tres"
	var membership_path := "res://id-fixture-membership.tscn"
	var file := FileAccess.open(membership_path, FileAccess.WRITE)
	file.store_string('[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://addons/skelerealms/scripts/components/covens_component.gd" id="1"]\n\n[node name="CatalogMembership" type="Node"]\nscript = ExtResource("1")\ncovens = Dictionary[StringName, int]({&"editor_id_faction": 1, &"quest_catalog": 1})\n')
	file.close()
	var records := {dialogue_path: dialogue, scene_path: scene_record, faction_path: faction, manifest_path: manifest}
	var filesystem := EditorInterface.get_resource_filesystem()
	for path in records:
		ResourceSaver.save(records[path], path)
		filesystem.update_file(path)
	filesystem.update_file(membership_path)

	# The lookup must read the saved record even if its graph is already edited in memory.
	var cached := load(dialogue_path) as DialogueDefinition
	cached.nodes[0].choices[0].fail_effects[0].quest_id = &"unsaved_change"
	if not browser.is_visible_in_tree():
		browser.get_parent().reveal(browser)
	browser.invalidate()
	for frame in 600:
		if not browser._needs_scan and browser._cursor >= browser._paths.size():
			break
		await get_tree().process_frame
	var quest_hits := await _find_id_results(browser, quest_path)
	var dialogue_details:String = quest_hits.get(dialogue_path, "")
	_check(dialogue_details.contains("conditions[0].quest_id") and dialogue_details.contains(".fail_effects[0].quest_id")
		and not dialogue_details.contains(".choices[0].effects[0].quest_id"),
		"Where Used reports saved quest conditions and failure effects while ignoring inactive effect fields")
	_check(quest_hits.size() == 2 and quest_hits.has("res://catalog-fixture-source.tscn"),
		"Where Used retains direct dependencies alongside ID-based links")
	_check(browser._references._summary.text.contains("Multiple records share this ID"),
		"Where Used warns when an ID-based reference is ambiguous")
	var references:AcceptDialog = browser._references
	references.popup_centered()
	for index in references._results.item_count:
		if references._results.get_item_metadata(index) == dialogue_path:
			references._results.select(index)
			references._results.item_selected.emit(index)
			break
	var rules:OptionButton = references._rule_picker
	_check(rules.visible and rules.item_count == 2 and not references._inspect.disabled,
		"A source with multiple supported ID fields offers each rule for inspection")
	var condition_index := -1
	var effect_index := -1
	for index in rules.item_count:
		if rules.get_item_text(index).ends_with("conditions[0].quest_id"):
			condition_index = index
		elif rules.get_item_text(index).ends_with("fail_effects[0].quest_id"):
			effect_index = index
	rules.select(effect_index)
	references._inspect.pressed.emit()
	_check(effect_index >= 0 and references.visible and references._details.text.contains("rule changed or moved"),
		"Where Used keeps the dialog open when the selected match changed in memory")
	rules.select(condition_index)
	references._inspect.pressed.emit()
	await _frames()
	_check(condition_index >= 0 and not references.visible
		and EditorInterface.get_inspector().get_edited_object() == cached.nodes[0].choices[0].conditions[0],
		"Inspect Rule opens the exact selected condition in the Inspector")
	var dialogue_hits := await _find_id_results(browser, dialogue_path)
	_check(str(dialogue_hits.get(scene_path, "")).contains("dialogue_id"),
		"Where Used finds a dialogue scene by its backing dialogue ID")
	var faction_hits := await _find_id_results(browser, faction_path)
	_check(str(faction_hits.get(manifest_path, "")).contains("coven_opinion_overrides[0].target_coven_id")
		and str(faction_hits.get(membership_path, "")).contains(".covens"),
		"Where Used finds faction IDs in mod overrides and saved scene membership")
	await _check_link_audit(browser, dialogue_path, manifest_path, membership_path)


func _check_link_audit(browser:Control, dialogue_path:String, manifest_path:String, membership_path:String) -> void:
	browser._open_link_audit()
	var audit:AcceptDialog = browser._link_audit
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	var issues:Array[Dictionary] = audit._issues
	var ambiguous := issues.filter(func(issue:Dictionary):
		return issue.path == dialogue_path and issue.issue == "Ambiguous ID" and issue.domain == &"quest"
	)
	_check(ambiguous.size() == 2 and not issues.any(func(issue:Dictionary): return issue.id == &"unsaved_change"),
		"Link audit uses saved nested quest rules and flags links with duplicate target records")
	_check(issues.any(func(issue:Dictionary):
		return issue.path == manifest_path and issue.issue == "Empty ID" and issue.field.ends_with(".coven_id")),
		"Link audit flags a required faction ID left blank")
	_check(issues.any(func(issue:Dictionary):
		return issue.path == membership_path and issue.issue == "Unresolved in project" and issue.id == &"quest_catalog"),
		"Link audit finds an unresolved scene link even when a different record type has the same ID")
	_check(not issues.any(func(issue:Dictionary): return issue.id == &"editor_id_faction" or issue.id == &"editor_id_dialogue"),
		"Link audit leaves valid saved faction and dialogue links out of the report")
	var results:Tree = audit._results
	var selected := results.get_root().get_first_child()
	var shows_field := false
	var condition_row:TreeItem
	var effect_row:TreeItem
	var scene_row:TreeItem
	var override_row:TreeItem
	while selected:
		var issue:Dictionary = selected.get_metadata(1)
		if issue.path == dialogue_path:
			if issue.field.ends_with(".conditions[0].quest_id"):
				condition_row = selected
			elif issue.field.ends_with(".fail_effects[0].quest_id"):
				effect_row = selected
		elif issue.path == membership_path:
			scene_row = selected
		elif issue.path == manifest_path:
			override_row = selected
		selected = selected.get_next()
	if effect_row:
		effect_row.select(0)
		results.item_selected.emit()
		audit._inspect.pressed.emit()
	_check(effect_row != null and not audit._inspect.disabled and audit.visible
		and audit._details.text.contains("The rule changed or moved"),
		"Inspect Rule keeps stale saved results open when the live ID changed")
	if scene_row:
		scene_row.select(0)
		results.item_selected.emit()
		shows_field = audit._inspect.disabled and audit._details.text.contains("CatalogMembership.covens")
		audit._open.pressed.emit()
	else:
		audit.hide()
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	_check(shows_field and root != null and root.scene_file_path == membership_path,
		"Link audit shows the full field and opens the selected source")
	if condition_row:
		audit.popup_centered()
		condition_row.select(0)
		results.item_selected.emit()
		audit._inspect.pressed.emit()
	await _frames()
	var live_dialogue := ResourceLoader.load(dialogue_path) as DialogueDefinition
	var condition := live_dialogue.nodes[0].choices[0].conditions[0]
	_check(condition_row != null and not audit.visible and EditorInterface.get_inspector().get_edited_object() == condition,
		"Inspect Rule opens the exact live dialogue condition in the Inspector")
	if override_row:
		audit.popup_centered()
		override_row.select(0)
		results.item_selected.emit()
		audit._inspect.pressed.emit()
	await _frames()
	var manifest := ResourceLoader.load(manifest_path) as ModManifest
	var override_rule := manifest.coven_opinion_overrides[0]
	var inspector := EditorInterface.get_inspector()
	_check(override_row != null and not audit.visible and inspector.get_edited_object() == override_rule,
		"Inspect Rule opens a nested faction override from a text resource")
	var field_selected := false
	for property in inspector.find_children("*", "EditorProperty", true, false):
		if property.get_edited_property() == &"coven_id" and property.has_method("_open_picker"):
			field_selected = property.is_selected()
			property._field.text = "editor_id_faction"
			property._field.text_submitted.emit("editor_id_faction")
			break
	_check(field_selected and override_rule.coven_id == &"editor_id_faction" and ResourceSaver.save(manifest) == OK,
		"An ID corrected in the focused Inspector field saves with its containing resource")
	browser._open_link_audit()
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	_check(not audit._issues.any(func(issue:Dictionary): return issue.path == manifest_path),
		"A fresh audit clears the fixed link after saving the source")
	audit.hide()


func _find_id_results(browser:Control, target_path:String) -> Dictionary:
	browser._issues_only.set_pressed_no_signal(false)
	browser._search.text = target_path
	browser._show_records()
	browser._find_references()
	for frame in 180:
		if not browser._references.is_processing():
			break
		await get_tree().process_frame
	var results := {}
	var items:ItemList = browser._references._results
	for index in items.item_count:
		items.select(index)
		items.item_selected.emit(index)
		results[items.get_item_metadata(index)] = browser._references._details.text
	browser._references.hide()
	return results


func _check_graph_node_search() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var opener := DialogueNode.new()
	opener.id = &"gate"
	opener.speaker = "Guard"
	opener.text = "Keep the road clear."
	var branch := DialogueNode.new()
	branch.id = &"gate"
	branch.speaker = "Olivia"
	branch.text = "The farm opens at dawn."
	branch.editor_position = Vector2(2400, 1600)
	var choice := DialogueChoice.new()
	choice.id = &"ask_permit"
	choice.text = "Ask about the permit"
	branch.choices.append(choice)
	var dialogue := DialogueDefinition.new()
	dialogue.nodes = [opener, branch]
	editor.edit(dialogue)
	var search := editor._find_dialog
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	editor._graph.zoom = 0.8
	var zoom := editor._graph.zoom
	editor._find_button.pressed.emit()
	await _frames()
	_check(search.visible and search._results.item_count == 2,
		"Find Node lists the current dialogue graph from the toolbar")
	search._query.text = "OLIVIA permit"
	search._query.text_changed.emit(search._query.text)
	_check(search._results.item_count == 1 and search._results.get_item_text(0).contains("Ask about the permit"),
		"Search combines text from the speaker and a player choice")
	search._query.text_submitted.emit(search._query.text)
	await _frames()
	var node:GraphNode = editor._node_views[1]
	_check(not search.visible and node.selected and not editor._node_views[0].selected
		and editor._selected_node == branch, "Locating a match selects its exact node even when the ID is duplicated")
	var center := node.position + node.size * editor._graph.zoom * 0.5
	_check(is_equal_approx(editor._graph.zoom, zoom) and center.distance_to(editor._graph.size * 0.5) < 3.0
		and branch.editor_position == Vector2(2400, 1600),
		"Navigation centers the graph at the current zoom and preserves node positions")
	branch.text = "The market opens after the harvest."
	editor._open_find()
	search._query.text = "after harvest"
	search._query.text_changed.emit(search._query.text)
	_check(search._results.item_count == 1, "Find Node searches current unsaved dialogue text")
	search._query.text = "missing phrase"
	search._query.text_changed.emit(search._query.text)
	search._query.text_submitted.emit(search._query.text)
	_check(search.visible and search._locate.disabled and editor._selected_node == branch,
		"Submitting a query with no results keeps the graph selection and the search open")
	editor.edit(DialogueDefinition.new())
	_check(search._query.text.is_empty() and not search.visible,
		"Switching dialogue graphs clears the previous query")
	window.remove_child(editor)
	editor.queue_free()
	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var first := QuestNodeDefinition.new()
	first.id = &"gate"
	first.description = "Get to the gate"
	var objective := QuestNodeDefinition.new()
	objective.id = &"gate"
	objective.description = "Deliver the quarry manifest"
	objective.trigger_type = "talk"
	objective.target_id = &"farm_steward"
	objective.editor_position = Vector2(2300, 1500)
	var quest := QuestDefinition.new()
	quest.nodes = [first, objective]
	quest_editor.edit(quest)
	await _frames()
	quest_editor._graph.zoom = 0.8
	zoom = quest_editor._graph.zoom
	var quest_search := quest_editor._find_dialog
	quest_editor._find_button.pressed.emit()
	_check(quest_search.visible and quest_search._results.item_count == 2,
		"Quest Find Node lists the currently open objectives")
	quest_search._query.text = "TALK steward manifest"
	quest_search._query.text_changed.emit(quest_search._query.text)
	_check(quest_search._results.item_count == 1 and quest_search._results.get_item_text(0).contains("farm_steward"),
		"Quest search combines the objective description, trigger, and target")
	quest_search._locate.pressed.emit()
	await _frames()
	var target:GraphNode = quest_editor._node_views[1]
	_check(not quest_search.visible and target.selected and not quest_editor._node_views[0].selected,
		"Go to Node selects the exact matching quest objective")
	center = target.position + target.size * quest_editor._graph.zoom * 0.5
	_check(is_equal_approx(quest_editor._graph.zoom, zoom) and center.distance_to(quest_editor._graph.size * 0.5) < 3.0
		and objective.editor_position == Vector2(2300, 1500), "Quest navigation centers without moving the node or changing zoom")
	objective.description = "Deliver the sealed letter"
	quest_editor._open_find()
	quest_search._query.text = "sealed letter"
	quest_search._query.text_changed.emit(quest_search._query.text)
	var found_live := quest_search._results.item_count == 1
	quest_editor.edit(QuestDefinition.new())
	_check(found_live and quest_search._query.text.is_empty() and not quest_search.visible,
		"Quest search sees unsaved objective edits and clears the query on switching records")
	window.queue_free()
	await _frames()


func _check_graph_validation() -> void:
	var window := Window.new()
	var dialogue_editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	dialogue_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(dialogue_editor)
	EditorInterface.get_base_control().add_child(window)
	var line := DialogueNode.new()
	line.id = &"gate"
	line.editor_position = Vector2(1800, 1200)
	var choice := DialogueChoice.new()
	choice.id = &"enter"
	choice.next_node_id = &"missing_stop"
	line.choices = [choice]
	var dialogue := DialogueDefinition.new()
	dialogue.nodes = [line]
	dialogue.start_node_id = &"missing_start"
	dialogue_editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	dialogue_editor._validate()
	var report := dialogue_editor._validation
	_check(report.visible and report._issues.item_count == 2 and report._locate.disabled
		and report._details.text.contains("does not exist"),
		"Dialogue validation shows missing start nodes without offering invalid navigation")
	report._issues.select(1)
	report._issues.item_selected.emit(1)
	_check(not report._locate.disabled and report._details.text.contains("missing_stop"),
		"Selecting a broken dialogue choice shows its details and enables navigation")
	report._locate.pressed.emit()
	await _frames()
	_check(not report.visible and dialogue_editor._node_views[0].selected and dialogue_editor._selected_node == line,
		"Dialogue validation selects the affected node and opens its properties")
	dialogue.start_node_id = line.id
	choice.next_node_id = &""
	dialogue_editor._validate()
	_check(report.title == "Validation Passed" and not report._issues.visible and not report._locate.visible,
		"Revalidating after a fix shows a clean report")
	report.hide()
	var duplicate := line.duplicate() as DialogueNode
	dialogue.nodes = [line, duplicate]
	dialogue_editor.edit(dialogue)
	dialogue_editor._validate()
	_check(report._issues.item_count == 1 and report._locate.disabled and report._details.text.contains("Multiple nodes"),
		"An ambiguous dialogue node ID never jumps to an arbitrary match")
	report.hide()
	window.remove_child(dialogue_editor)
	dialogue_editor.queue_free()
	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var objective := QuestNodeDefinition.new()
	objective.id = &"road"
	objective.next_node_ids = [&"missing_objective"]
	objective.editor_position = Vector2(2200, 1400)
	var quest := QuestDefinition.new()
	quest.id = &"graph_validation_qa"
	quest.nodes = [objective]
	quest_editor.edit(quest)
	await _frames()
	quest_editor._validate()
	var quest_report := quest_editor._validation
	var dangling := -1
	for index in quest_report._issues.item_count:
		if quest_report._issues.get_item_text(index).begins_with("Dangling Link"):
			dangling = index
			break
	if dangling >= 0:
		quest_report._issues.select(dangling)
		quest_report._issues.item_selected.emit(dangling)
	_check(dangling >= 0 and not quest_report._locate.disabled and quest_report._details.text.contains("missing_objective"),
		"Quest validation keeps its dangling-link check and links the source objective")
	if dangling >= 0:
		quest_report._issues.item_activated.emit(dangling)
	await _frames()
	var view:GraphNode = quest_editor._node_views[0]
	var center := view.position + view.size * quest_editor._graph.zoom * 0.5
	_check(not quest_report.visible and view.selected and center.distance_to(quest_editor._graph.size * 0.5) < 3.0,
		"Activating a quest finding selects and centers its source")
	window.queue_free()
	await _frames()


func _check_graph_deletion() -> void:
	var window := Window.new()
	var dialogue_editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	dialogue_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(dialogue_editor)
	EditorInterface.get_base_control().add_child(window)
	var survivor := DialogueNode.new()
	survivor.id = &"survivor"
	var branch := DialogueNode.new()
	branch.id = &"branch"
	var duplicate := branch.duplicate() as DialogueNode
	var choice := DialogueChoice.new()
	choice.next_node_id = branch.id
	choice.fail_next_node_id = branch.id
	survivor.choices = [choice]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"delete_dialogue_qa"
	dialogue.start_node_id = branch.id
	dialogue.nodes = [survivor, branch, duplicate]
	dialogue_editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	dialogue_editor._graph.delete_nodes_request.emit([dialogue_editor._node_views[1].name])
	_check(dialogue.nodes == [survivor, duplicate] and dialogue.start_node_id == branch.id
		and choice.next_node_id == branch.id and choice.fail_next_node_id == branch.id,
		"Deleting one of two dialogue nodes with the same ID keeps the other node and its links")
	dialogue_editor._graph.delete_nodes_request.emit([dialogue_editor._node_views[1].name])
	_check(dialogue.nodes == [survivor] and dialogue.start_node_id.is_empty()
		and choice.next_node_id.is_empty() and choice.fail_next_node_id.is_empty(),
		"Deleting the final dialogue target clears its start, success, and failure references")
	var history_key := InputEventKey.new()
	history_key.keycode = KEY_Z
	history_key.ctrl_pressed = true
	history_key.pressed = true
	dialogue_editor._shortcut_input(history_key)
	_check(dialogue.nodes == [survivor, duplicate] and choice.next_node_id == branch.id
		and choice.fail_next_node_id == branch.id and dialogue.start_node_id == branch.id,
		"One dialogue undo restores the node and all affected links")
	history_key.keycode = KEY_Y
	dialogue_editor._shortcut_input(history_key)
	_check(dialogue.nodes == [survivor] and choice.next_node_id.is_empty() and choice.fail_next_node_id.is_empty(),
		"Redo reapplies the dialogue deletion")
	dialogue_editor._add_node()
	var destination := dialogue.nodes[-1]
	dialogue_editor._add_choice(survivor)
	var added_choice := survivor.choices[-1]
	var graph:GraphEdit = dialogue_editor._graph
	var source_view:GraphNode = dialogue_editor._node_views[0]
	var destination_view:GraphNode = dialogue_editor._node_views[1]
	graph.connection_request.emit(source_view.name, 1, destination_view.name, 0)
	_check(added_choice.next_node_id == destination.id and graph.get_connection_list().size() == 1,
		"Dialogue drag connects the exact choice to the newly added node")
	history_key.keycode = KEY_Z
	dialogue_editor._shortcut_input(history_key)
	_check(added_choice.next_node_id.is_empty() and graph.get_connection_list().is_empty(),
		"Dialogue undo clears the latest connection before undoing structural edits")
	dialogue_editor._shortcut_input(history_key)
	dialogue_editor._shortcut_input(history_key)
	_check(survivor.choices == [choice] and dialogue.nodes == [survivor],
		"Dialogue undo removes the added choice and node in sequence")
	history_key.keycode = KEY_Y
	dialogue_editor._shortcut_input(history_key)
	dialogue_editor._shortcut_input(history_key)
	dialogue_editor._shortcut_input(history_key)
	dialogue_editor._remove_choice(survivor, 0)
	var shifted := graph.get_connection_list()
	_check(dialogue.nodes == [survivor, destination] and survivor.choices == [added_choice]
		and added_choice.next_node_id == destination.id and shifted.size() == 1 and shifted[0].from_port == 0,
		"Redo restores the edited structure and removing a choice shifts its outgoing ports")
	history_key.keycode = KEY_Z
	dialogue_editor._shortcut_input(history_key)
	var restored_edges := graph.get_connection_list()
	_check(survivor.choices == [choice, added_choice] and restored_edges.size() == 1 and restored_edges[0].from_port == 1,
		"Undo restores the removed choice and its original outgoing port order")
	var first_position := survivor.editor_position
	var second_position := destination.editor_position
	var move := Vector2(80, 120)
	dialogue_editor._node_views[0].position_offset += move
	dialogue_editor._node_views[1].position_offset += move
	var unchanged_during_drag := survivor.editor_position == first_position and destination.editor_position == second_position
	graph.end_node_move.emit()
	_check(unchanged_during_drag and survivor.editor_position == first_position + move
		and destination.editor_position == second_position + move,
		"A dialogue drag records both moved nodes when the gesture ends")
	dialogue_editor._shortcut_input(history_key)
	_check(survivor.editor_position == first_position and destination.editor_position == second_position
		and dialogue_editor._node_views[0].position_offset == first_position
		and dialogue_editor._node_views[1].position_offset == second_position,
		"One undo restores both nodes' saved and displayed positions")
	history_key.keycode = KEY_Y
	dialogue_editor._shortcut_input(history_key)
	_check(survivor.editor_position == first_position + move and destination.editor_position == second_position + move
		and dialogue_editor._node_views[0].position_offset == survivor.editor_position,
		"Redo reapplies the group movement")
	var history := dialogue_editor.undo
	var version := history.get_version()
	graph.end_node_move.emit()
	_check(history.get_version() == version, "A drag that leaves the layout unchanged adds no undo step")
	history_key.keycode = KEY_Z
	var other_dialogue := DialogueDefinition.new()
	dialogue_editor.edit(other_dialogue)
	dialogue_editor._shortcut_input(history_key)
	_check(dialogue_editor.undo != history and survivor.editor_position == first_position + move
		and other_dialogue.nodes.is_empty(),
		"Undo in a fresh dialogue does not change the previous record")
	dialogue_editor._add_node()
	dialogue_editor.edit(dialogue)
	dialogue_editor._shortcut_input(history_key)
	_check(dialogue_editor.undo == history and survivor.editor_position == first_position
		and other_dialogue.nodes.size() == 1,
		"Reopening a dialogue restores its graph history without touching another dialogue")
	window.remove_child(dialogue_editor)
	dialogue_editor.queue_free()
	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var entry := QuestNodeDefinition.new()
	entry.id = &"entry"
	var gate := QuestNodeDefinition.new()
	gate.id = &"gate"
	var ending := QuestNodeDefinition.new()
	ending.id = &"ending"
	entry.next_node_ids = [gate.id, ending.id, gate.id]
	ending.prerequisites = [entry.id, gate.id]
	var stage := QuestStage.new()
	stage.trigger_nodes = [gate.id, ending.id]
	var quest := QuestDefinition.new()
	quest.id = &"delete_quest_qa"
	quest.nodes = [entry, gate, ending]
	quest.stages = [stage]
	quest.start_node_ids = [entry.id, gate.id]
	quest.completion_node_ids = [gate.id, ending.id]
	quest_editor.edit(quest)
	await _frames()
	quest_editor._graph.delete_nodes_request.emit([quest_editor._node_views[1].name])
	_check(quest.nodes == [entry, ending] and entry.next_node_ids == [ending.id]
		and ending.prerequisites == [entry.id] and stage.trigger_nodes == [ending.id],
		"Quest deletion cleans all occurrences of the deleted ID and preserves remaining order")
	_check(quest.start_node_ids == [entry.id] and quest.completion_node_ids == [ending.id]
		and quest_editor._node_views.size() == 2,
		"Quest start and completion entries follow the deletion")
	history_key.keycode = KEY_Z
	quest_editor._shortcut_input(history_key)
	_check(quest.nodes == [entry, gate, ending] and entry.next_node_ids == [gate.id, ending.id, gate.id]
		and ending.prerequisites == [entry.id, gate.id] and stage.trigger_nodes == [gate.id, ending.id]
		and quest.start_node_ids == [entry.id, gate.id] and quest.completion_node_ids == [gate.id, ending.id],
		"Quest undo restores the entire deletion in one step")
	quest_editor._add_node()
	var added := quest.nodes[-1]
	var quest_graph:GraphEdit = quest_editor._graph
	var from := quest_editor._node_views[0].name
	var to := quest_editor._node_views[-1].name
	quest_graph.connection_request.emit(from, 0, to, 0)
	_check(entry.next_node_ids.back() == added.id, "Quest drag links the newly added objective")
	quest_graph.disconnection_request.emit(from, 0, to, 0)
	_check(not entry.next_node_ids.has(added.id), "Disconnect removes the explicit quest link")
	quest_editor._shortcut_input(history_key)
	_check(entry.next_node_ids.back() == added.id, "Quest undo restores the disconnected link")
	quest_editor._shortcut_input(history_key)
	quest_editor._shortcut_input(history_key)
	_check(quest.nodes == [entry, gate, ending] and entry.next_node_ids == [gate.id, ending.id, gate.id],
		"Quest undo removes the connection and then the added objective")
	var origin_quest := QuestDefinition.new()
	origin_quest.nodes = [QuestNodeDefinition.new()]
	var origin_node := origin_quest.nodes[0]
	quest_editor.edit(origin_quest)
	var previous_origin := origin_node.editor_position
	quest_editor._node_views[0].position_offset = Vector2.ZERO
	quest_graph.end_node_move.emit()
	quest_editor.edit(origin_quest)
	_check(origin_quest.editor_layout_authored and origin_node.editor_position == Vector2.ZERO
		and quest_editor._node_views[0].position_offset == Vector2.ZERO,
		"Reopening a quest preserves a deliberate position at the graph origin")
	quest_editor._shortcut_input(history_key)
	_check(origin_node.editor_position == previous_origin and quest_editor._node_views[0].position_offset == previous_origin,
		"Quest undo restores a node's layout after reopening the graph")
	var other_quest := QuestDefinition.new()
	quest_editor.edit(other_quest)
	history_key.keycode = KEY_Y
	quest_editor._shortcut_input(history_key)
	_check(other_quest.nodes.is_empty() and origin_node.editor_position == previous_origin,
		"Redo in a fresh quest does not apply the previous record's edit")
	quest_editor._add_node()
	quest_editor.edit(origin_quest)
	quest_editor._shortcut_input(history_key)
	_check(origin_node.editor_position == Vector2.ZERO and other_quest.nodes.size() == 1
		and quest_editor._node_views[0].position_offset == Vector2.ZERO,
		"Reopening a quest restores only that record's pending redo")
	window.queue_free()
	await _frames()


func _check_graph_save_status() -> void:
	const PATH := "res://graph_save_dialogue_qa.tres"
	const COPY := "res://graph_save_dialogue_copy_qa.tres"
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var dialogue := DialogueDefinition.new()
	var line := DialogueNode.new()
	line.id = &"intro"
	line.speaker = "Olivia"
	dialogue.nodes = [line]
	dialogue.start_node_id = line.id
	dialogue.take_over_path(PATH)
	ResourceSaver.save(dialogue)
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	_check(not editor._save_button.text.ends_with("*"), "Opening a dialogue initializes a clean graph save marker")
	editor._on_node_selected(editor._node_views[0])
	var fields := editor._props.find_children("*", "LineEdit", true, false)
	var speaker := fields[0] as LineEdit
	speaker.text_changed.emit("Olivia Carter")
	await _frames()
	_check(line.speaker == "Olivia Carter" and editor._save_button.text.ends_with("*"),
		"An inline speaker edit marks the graph as unsaved")
	speaker.text_changed.emit("Olivia")
	await _frames()
	_check(not editor._save_button.text.ends_with("*"), "Returning inline text to its saved value clears the marker")
	speaker.text_changed.emit("Olivia Carter")
	editor._save_button.pressed.emit()
	var disk := ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as DialogueDefinition
	_check(disk != null and disk.nodes[0].speaker == "Olivia Carter" and not editor._save_button.text.ends_with("*"),
		"A successful Save Resource writes the edit and clears the marker")
	editor._add_node()
	await _frames()
	var marked := editor._save_button.text.ends_with("*")
	editor.undo.undo()
	await _frames()
	_check(marked and not editor._save_button.text.ends_with("*"),
		"Undo returns the graph marker to its saved state")
	editor.undo.redo()
	editor._save()
	var version := editor.undo.get_version()
	editor.undo.undo()
	editor._node_views[0].position_offset += Vector2(80, 40)
	editor._graph.end_node_move.emit()
	await _frames()
	_check(editor.undo.get_version() == version and editor._save_button.text.ends_with("*"),
		"A different edit at the saved undo depth still marks the graph dirty")
	editor.edit(DialogueDefinition.new())
	var other_clean := not editor._save_button.text.ends_with("*")
	editor.edit(dialogue)
	_check(other_clean and editor._save_button.text.ends_with("*"), "Reopening a dirty graph restores its unsaved marker")
	disk.nodes[0].speaker = "Outside Edit"
	ResourceSaver.save(disk, PATH)
	var original_hash := FileAccess.get_sha256(PATH)
	editor._save()
	var conflict := editor._save_conflict
	_check(conflict.visible and editor._editing == dialogue and FileAccess.get_sha256(PATH) == original_hash
		and editor._save_button.text.ends_with("*"),
		"An outside dialogue save blocks writing while preserving the open local graph")
	conflict._save_copy(PATH)
	_check(conflict.visible and FileAccess.get_sha256(PATH) == original_hash,
		"Save Graph Copy refuses the original file")
	if FileAccess.file_exists(COPY):
		DirAccess.remove_absolute(COPY)
	conflict.get_ok_button().pressed.emit()
	var picker := conflict.get_child(-1) as EditorFileDialog
	if picker:
		picker.file_selected.emit(COPY)
		picker.hide()
		picker.queue_free()
	var saved_copy := ResourceLoader.load(COPY, "", ResourceLoader.CACHE_MODE_IGNORE) as DialogueDefinition
	_check(saved_copy != null and saved_copy.id == &"graph_save_dialogue_copy_qa"
		and saved_copy.nodes[0].speaker == "Olivia Carter" and saved_copy.nodes[0].editor_position == line.editor_position
		and editor._editing.resource_path == COPY and not editor._save_button.text.ends_with("*")
		and FileAccess.get_sha256(PATH) == original_hash and dialogue.nodes[0] == line,
		"The copy opens with the local graph, a new ID, and the external source preserved")
	window.remove_child(editor)
	editor.queue_free()
	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var quest := QuestDefinition.new()
	var objective := QuestNodeDefinition.new()
	objective.id = &"objective"
	quest.nodes = [objective]
	quest_editor.edit(quest)
	var description := quest_editor._node_views[0].get_child(0).get_child(1) as LineEdit
	description.text_changed.emit("Deliver the parcel")
	await _frames()
	quest_editor._save()
	_check(objective.description == "Deliver the parcel" and quest_editor._save_button.text.ends_with("*")
		and (quest_editor.get_child(-1) as AcceptDialog).title == "Cannot Save",
		"Saving an unnamed quest reports the missing resource and keeps its unsaved marker")
	(quest_editor.get_child(-1) as AcceptDialog).hide()
	const QUEST_PATH := "res://graph_save_quest_qa.tres"
	const MOVED_PATH := "res://graph_save_quest_moved_qa.tres"
	quest.take_over_path(QUEST_PATH)
	ResourceSaver.save(quest)
	quest_editor.edit(quest)
	quest_editor._add_node()
	var moved := DirAccess.rename_absolute(QUEST_PATH, MOVED_PATH) == OK
	quest_editor._save()
	_check(moved and quest_editor._save_conflict.visible and quest_editor._save_conflict.dialog_text.contains("moved")
		and not FileAccess.file_exists(QUEST_PATH),
		"Saving a moved quest keeps the local work without recreating the missing file")
	quest_editor._save_conflict._save_copy(QUEST_PATH)
	_check(quest_editor._save_conflict.visible and not FileAccess.file_exists(QUEST_PATH),
		"The copy workflow cannot recreate the moved source path")
	DirAccess.rename_absolute(MOVED_PATH, QUEST_PATH)
	window.queue_free()
	await _frames()


func _check_graph_duplication() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var first := DialogueNode.new()
	first.id = &"entry"
	var branch := DialogueNode.new()
	branch.id = &"answer"
	var endpoint := DialogueNode.new()
	endpoint.id = &"outside"
	var choice := DialogueChoice.new()
	choice.next_node_id = branch.id
	choice.fail_next_node_id = endpoint.id
	first.choices = [choice]
	var reply := DialogueChoice.new()
	reply.fail_next_node_id = first.id
	branch.choices = [reply]
	var dialogue := DialogueDefinition.new()
	dialogue.start_node_id = first.id
	dialogue.nodes = [first, branch, endpoint]
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	editor._graph.duplicate_nodes_request.emit()
	_check(dialogue.nodes.size() == 3 and not editor.undo.has_undo(), "Duplicate without a selection leaves the graph and undo history unchanged")
	editor._node_views[0].selected = true
	editor._node_views[1].selected = true
	editor._graph.duplicate_nodes_request.emit()
	var a := dialogue.nodes[3]
	var b := dialogue.nodes[4]
	_check(a.id == &"entry_copy" and b.id == &"answer_copy" and a.choices[0] != choice
		and a.choices[0].next_node_id == b.id and a.choices[0].fail_next_node_id == endpoint.id
		and b.choices[0].fail_next_node_id == a.id and dialogue.start_node_id == first.id
		and choice.next_node_id == branch.id,
		"Dialogue duplication remaps internal success and failure branches and leaves external targets and originals in place")
	_check(a.editor_position - first.editor_position == b.editor_position - branch.editor_position
		and editor._node_views[3].selected and editor._node_views[4].selected
		and not editor._node_views[0].selected, "The copied dialogue group is offset together and selected")
	_check(editor.undo.undo() and dialogue.nodes == [first, branch, endpoint]
		and editor._node_views[0].selected and editor._node_views[1].selected
		and editor.undo.redo() and dialogue.nodes[3] == a,
		"One undo restores the original selection and redo restores the copies")
	editor._node_views[3].selected = false
	editor._node_views[4].selected = false
	editor._node_views[0].selected = true
	editor._node_views[1].selected = true
	choice.text = "Copied answer"
	editor._graph.copy_nodes_request.emit()
	choice.text = "Edited after copying"
	var other := DialogueDefinition.new()
	var same_id := DialogueNode.new()
	same_id.id = endpoint.id
	other.nodes = [same_id]
	editor.edit(other)
	editor._graph.paste_nodes_request.emit()
	var pasted := other.nodes[1]
	var pasted_reply := other.nodes[2]
	_check(pasted.choices[0].text == "Copied answer" and pasted.choices[0].next_node_id == pasted_reply.id
		and pasted.choices[0].fail_next_node_id.is_empty() and pasted_reply.choices[0].fail_next_node_id == pasted.id
		and choice.text == "Edited after copying", "Cross-record dialogue paste uses a snapshot and clears links outside the copied branch")
	_check(editor.undo.undo() and other.nodes == [same_id] and editor.undo.redo()
		and other.nodes[1] == pasted and dialogue.nodes.size() == 5,
		"Pasted dialogue nodes share one destination undo action")
	editor.edit(dialogue)
	editor._graph.paste_nodes_request.emit()
	_check(dialogue.nodes[-2].choices[0].fail_next_node_id == endpoint.id and dialogue.nodes[-2].id != pasted.id,
		"Pasting into the source dialogue keeps its outside targets and gets fresh IDs")
	window.remove_child(editor)
	editor.queue_free()
	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var start := QuestNodeDefinition.new()
	start.id = &"start"
	var goal := QuestNodeDefinition.new()
	goal.id = &"goal"
	var outside := QuestNodeDefinition.new()
	outside.id = &"start_copy"
	start.next_node_ids = [goal.id, outside.id]
	goal.prerequisites = [start.id, outside.id]
	var quest := QuestDefinition.new()
	quest.nodes = [start, goal, outside]
	quest.start_node_ids = [start.id]
	quest.completion_node_ids = [goal.id]
	quest_editor.edit(quest)
	await _frames()
	quest_editor._node_views[0].selected = true
	quest_editor._node_views[1].selected = true
	quest_editor._graph.duplicate_nodes_request.emit()
	var copy_start := quest.nodes[3]
	var copy_goal := quest.nodes[4]
	_check(copy_start.id == &"start_copy_2" and copy_start.next_node_ids == [copy_goal.id, outside.id]
		and copy_goal.prerequisites == [copy_start.id, outside.id]
		and quest.start_node_ids == [start.id] and quest.completion_node_ids == [goal.id],
		"Quest duplication picks unique IDs and remaps only internal links and prerequisites")
	_check(quest_editor.undo.undo() and quest.nodes == [start, goal, outside]
		and quest_editor.undo.redo() and quest.nodes.size() == 5,
		"Quest duplication is one undoable operation")
	quest_editor._node_views[3].selected = false
	quest_editor._node_views[4].selected = false
	quest_editor._node_views[0].selected = true
	quest_editor._node_views[1].selected = true
	quest_editor._graph.copy_nodes_request.emit()
	var destination := QuestDefinition.new()
	var unrelated := QuestNodeDefinition.new()
	unrelated.id = outside.id
	destination.nodes = [unrelated]
	quest_editor.edit(destination)
	quest_editor._graph.paste_nodes_request.emit()
	_check(destination.nodes[1].next_node_ids == [destination.nodes[2].id]
		and destination.nodes[2].prerequisites == [destination.nodes[1].id]
		and start.next_node_ids == [goal.id, outside.id],
		"Cross-record quest paste remaps prerequisites and next links within the copied group")
	_check(quest_editor.undo.undo() and destination.nodes == [unrelated] and quest.nodes.size() == 5,
		"Undoing a paste only changes the destination quest")
	window.queue_free()
	await _frames()


func _check_graph_rename() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var first := DialogueNode.new()
	first.id = &"entry"
	var other := DialogueNode.new()
	other.id = &"other"
	var choice := DialogueChoice.new()
	choice.next_node_id = first.id
	choice.fail_next_node_id = first.id
	other.choices = [choice]
	var dialogue := DialogueDefinition.new()
	dialogue.start_node_id = first.id
	dialogue.nodes = [first, other]
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	var rename := editor._rename_dialog
	_check(rename._button.disabled, "Rename requires a selected node")
	editor._node_views[0].selected = true
	editor._node_views[1].selected = true
	await _frames()
	_check(rename._button.disabled, "Rename requires exactly one selected node")
	editor._node_views[1].selected = false
	await _frames()
	rename._button.pressed.emit()
	await _frames()
	_check(rename.visible and rename._id_field.text == "entry" and rename._id_field.get_selected_text() == "entry",
		"Rename opens with the current ID selected")
	rename._id_field.text = " other "
	rename._id_field.text_changed.emit(rename._id_field.text)
	rename.confirmed.emit()
	_check(rename.visible and rename.get_ok_button().disabled and first.id == &"entry" and not editor.undo.has_undo(),
		"Rename rejects existing IDs after trimming whitespace")
	rename._id_field.text = "   "
	rename._id_field.text_changed.emit(rename._id_field.text)
	_check(rename.get_ok_button().disabled and not rename._error.text.is_empty(), "Rename rejects blank IDs")
	rename._id_field.text = " greeting "
	rename._id_field.text_changed.emit(rename._id_field.text)
	rename._id_field.text_submitted.emit(rename._id_field.text)
	await _frames()
	_check(not rename.visible and first.id == &"greeting" and dialogue.start_node_id == first.id
		and choice.next_node_id == first.id and choice.fail_next_node_id == first.id
		and editor._node_views[0].selected and editor._node_views[0].title == "greeting",
		"Dialogue rename updates entry, both branches, and the selected graph node")
	_check(editor.undo.undo() and first.id == &"entry" and dialogue.start_node_id == first.id
		and choice.next_node_id == first.id and choice.fail_next_node_id == first.id
		and editor.undo.redo() and first.id == &"greeting" and choice.fail_next_node_id == first.id,
		"One undo and redo restore dialogue ID and branches together")
	window.remove_child(editor)
	editor.queue_free()

	var quest_editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	quest_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(quest_editor)
	var start := QuestNodeDefinition.new()
	start.id = &"start"
	var goal := QuestNodeDefinition.new()
	goal.id = &"goal"
	start.next_node_ids = [goal.id, &"unrelated"]
	start.prerequisites = [goal.id]
	var stage := QuestStage.new()
	stage.trigger_nodes = [goal.id, start.id]
	var quest := QuestDefinition.new()
	quest.nodes = [start, goal]
	quest.start_node_ids = [goal.id]
	quest.completion_node_ids = [goal.id]
	quest.stages = [stage]
	quest_editor.edit(quest)
	await _frames()
	quest_editor._node_views[1].selected = true
	await _frames()
	rename = quest_editor._rename_dialog
	rename._button.pressed.emit()
	rename._id_field.text = "return_to_farm"
	rename.confirmed.emit()
	_check(goal.id == &"return_to_farm" and quest.start_node_ids == [goal.id]
		and quest.completion_node_ids == [goal.id] and start.next_node_ids == [goal.id, &"unrelated"]
		and start.prerequisites == [goal.id] and stage.trigger_nodes == [goal.id, start.id]
		and quest_editor._node_views[1].selected,
		"Quest rename updates starts, completion, links, prerequisites, and stage triggers")
	_check(quest_editor.undo.undo() and goal.id == &"goal" and quest.completion_node_ids == [goal.id]
		and stage.trigger_nodes == [goal.id, start.id], "One undo restores the quest ID and related fields")
	var duplicate := QuestNodeDefinition.new()
	duplicate.id = goal.id
	quest.nodes.append(duplicate)
	quest_editor.edit(quest)
	quest_editor._node_views[2].selected = true
	await _frames()
	rename._button.pressed.emit()
	rename._id_field.text = "new_objective"
	rename.confirmed.emit()
	_check(duplicate.id == &"new_objective" and quest.start_node_ids == [goal.id]
		and start.next_node_ids == [goal.id, &"unrelated"],
		"Repairing duplicate IDs leaves existing references attached to the original ID")
	window.queue_free()
	await _frames()


func _check_quest_rules() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var start := QuestNodeDefinition.new()
	start.id = &"enter_quarry"
	start.description = "Leave the bunker"
	var goal := QuestNodeDefinition.new()
	goal.id = &"restore_well"
	goal.prerequisites = [start.id]
	var quest := QuestDefinition.new()
	quest.nodes = [start, goal]
	editor.edit(quest)
	window.popup_centered_clamped(Vector2i(980, 640), 0.85)
	await _frames()
	editor._rules_button.pressed.emit()
	await _frames()
	var rules := editor._rules_dialog
	var start_row:TreeItem = rules._objectives.get_root().get_first_child()
	var goal_row := start_row.get_next()
	_check(rules.visible and rules.size.y <= 500 and start_row.get_text(0).contains(start.description) and not goal_row.is_checked(2)
		and rules._summary.text.contains("no prerequisites") and rules._summary.text.contains("every objective")
		and rules.get_ok_button().disabled, "Quest Rules explains the default behavior before any selections")
	_click_quest_rule(rules, start_row, 1)
	_click_quest_rule(rules, goal_row, 2)
	_check(start_row.is_checked(1) and goal_row.is_checked(2) and not rules.get_ok_button().disabled
		and quest.start_node_ids.is_empty() and quest.completion_node_ids.is_empty(),
		"Clicking quest rule checkboxes stages both changes until Apply Rules")
	rules.hide()
	editor._rules_button.pressed.emit()
	await _frames()
	start_row = rules._objectives.get_root().get_first_child()
	goal_row = start_row.get_next()
	_check(not start_row.is_checked(1) and not goal_row.is_checked(2), "Closing without applying discards the draft rules")
	_click_quest_rule(rules, start_row, 1)
	_click_quest_rule(rules, goal_row, 2)
	rules.confirmed.emit()
	rules.hide()
	await _frames()
	var first_badge:Label = editor._node_views[0].get_meta(&"quest_role")
	var goal_badge:Label = editor._node_views[1].get_meta(&"quest_role")
	_check(quest.start_node_ids == [start.id] and quest.completion_node_ids == [goal.id]
		and first_badge.text == "Start" and goal_badge.text == "Required" and editor._save_button.text.ends_with("*"),
		"Applying the draft sets both quest rules and marks their graph nodes")
	_check(editor.undo.undo() and not editor.undo.has_undo() and quest.start_node_ids.is_empty()
		and quest.completion_node_ids.is_empty() and not first_badge.visible and not goal_badge.visible
		and editor.undo.redo() and first_badge.visible and goal_badge.visible,
		"One undo restores both automatic rules and redo restores the markers")
	editor._rules_button.pressed.emit()
	rules._reset_rule(1)
	rules._reset_rule(2)
	rules.confirmed.emit()
	rules.hide()
	_check(quest.start_node_ids.is_empty() and quest.completion_node_ids.is_empty(),
		"Reset buttons restore automatic starts and require all objectives")
	quest.completion_node_ids = [&"missing_objective"]
	goal.prerequisites.append(&"missing_prerequisite")
	var stage := QuestStage.new()
	stage.trigger_nodes = [&"missing_stage_trigger"]
	quest.stages = [stage]
	editor.edit(quest)
	editor._validate()
	var findings := PackedStringArray()
	for index in editor._validation._issues.item_count:
		findings.append(editor._validation._issues.get_item_text(index))
	var report := "\n".join(findings)
	_check(report.contains("Missing Completion") and report.contains("Missing Prerequisite")
		and report.contains("Bad Stage Trigger"), "Quest validation reports malformed rules, prerequisites, and stage triggers")
	editor._validation.hide()
	editor._rules_button.pressed.emit()
	await _frames()
	var stale_row:TreeItem = rules._objectives.get_root().get_first_child().get_next().get_next()
	_check(stale_row.get_text(0).contains("missing objective") and stale_row.is_checked(2) and not stale_row.is_editable(1),
		"Rules expose a stale reference for removal without letting authors assign it elsewhere")
	_click_quest_rule(rules, stale_row, 2)
	rules.confirmed.emit()
	rules.hide()
	_check(quest.completion_node_ids.is_empty(), "Applying a repair removes the stale completion rule")
	window.queue_free()
	await _frames()


func _click_quest_rule(dialog:Window, row:TreeItem, column:int) -> void:
	_click_tree_cell(dialog, dialog._objectives, row, column)


func _click_tree_cell(dialog:Window, tree:Tree, row:TreeItem, column:int) -> void:
	var cell := tree.get_item_area_rect(row, column)
	var point := tree.get_global_transform_with_canvas() * Vector2(cell.position.x + 12, cell.get_center().y)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.global_position = point
	event.pressed = true
	dialog.push_input(event, true)
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	dialog.push_input(release, true)


func _check_quest_stages() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var quest := QuestDefinition.new()
	quest.id = &"journal_fixture"
	var planting := QuestNodeDefinition.new()
	planting.id = &"plant_seeds"
	planting.target_id = &"seeds"
	var irrigation := QuestNodeDefinition.new()
	irrigation.id = &"repair_irrigation"
	irrigation.target_id = &"water"
	quest.nodes = [planting, irrigation]
	var opening := QuestStage.new()
	opening.objective = "Restore the farm"
	opening.log_entry = "I found an abandoned farm."
	quest.stages = [opening]
	editor.edit(quest)
	window.popup_centered_clamped(Vector2i(1100, 715), 0.85)
	await _frames()
	editor._stages_button.pressed.emit()
	await _frames()
	var dialog := editor._stages_dialog
	_check(dialog.visible and dialog.size.y <= 600 and dialog._journal.text == opening.log_entry
		and dialog._status.text.contains("lowest-numbered") and dialog.get_ok_button().disabled,
		"Journal Stages opens on the existing stage at a usable size")
	dialog._add_stage()
	_check(dialog._number.text == "20" and dialog._status.text.contains("script") and quest.stages == [opening],
		"Adding a stage suggests an unused number and keeps changes in the draft")
	dialog._number.text = "10"
	dialog._number.text_changed.emit(dialog._number.text)
	_check(dialog.get_ok_button().disabled and dialog._status.text.contains("used more than once"),
		"Duplicate stage numbers are rejected before applying")
	dialog._number.text = "9223372036854775808"
	dialog._number.text_changed.emit(dialog._number.text)
	_check(dialog.get_ok_button().disabled and dialog._status.text.contains("whole number"),
		"Stage numbers outside the integer range are rejected")
	dialog._number.text = "30"
	dialog._number.text_changed.emit(dialog._number.text)
	dialog._objective.text = "The farm is ready"
	dialog._objective.text_changed.emit(dialog._objective.text)
	dialog._journal.text = "I repaired the water lines and planted the seeds."
	dialog._journal.text_changed.emit()
	dialog._outcome.select(1)
	dialog._outcome.item_selected.emit(1)
	await _frames()
	var first:TreeItem = dialog._triggers.get_root().get_first_child()
	_click_tree_cell(dialog, dialog._triggers, first, 0)
	_click_tree_cell(dialog, dialog._triggers, first.get_next(), 0)
	_check(first.is_checked(0) and first.get_next().is_checked(0) and not dialog.get_ok_button().disabled,
		"Stage trigger checkboxes configure joint objective completion")
	dialog._earlier.pressed.emit()
	_check(dialog._stages.get_item_text(0).begins_with("30") and dialog._number.text == "30",
		"Moving a stage preserves its fields and sets evaluation order independently of its number")
	dialog.confirmed.emit()
	dialog.hide()
	await _frames()
	var ending := quest.stages[0]
	_check(quest.stages.size() == 2 and quest.stages[1] == opening and ending.index == 30
		and ending.trigger_nodes == [planting.id, irrigation.id] and ending.completes_quest
		and ending.objective == "The farm is ready" and editor._save_button.text.ends_with("*"),
		"Apply Stages saves the draft as one edit and retains untouched stage resources")
	_check(editor.undo.undo() and quest.stages == [opening] and not editor.undo.has_undo()
		and editor.undo.redo() and quest.stages == [ending, opening],
		"One undo and redo restore the stage changes and their evaluation order")
	const authored_path := "user://journal_stage_fixture.tres"
	var result := ResourceSaver.save(quest, authored_path)
	var reloaded := ResourceLoader.load(authored_path, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(result == OK and reloaded and reloaded.stages.size() == 2 and reloaded.stages[1].index == 10
		and reloaded.stages[0].log_entry == ending.log_entry
		and reloaded.stages[0].trigger_nodes == ending.trigger_nodes and reloaded.stages[0].completes_quest,
		"Authored stages round-trip through a saved quest resource")
	editor._stages_button.pressed.emit()
	dialog._remove.pressed.emit()
	dialog.hide()
	editor._stages_button.pressed.emit()
	_check(quest.stages == [ending, opening] and dialog._stages.item_count == 2,
		"Closing Journal Stages without applying discards removal")
	window.queue_free()
	await _frames()


func _check_quest_prerequisites() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var first := QuestNodeDefinition.new()
	first.id = &"help_rangers"
	first.editor_position = Vector2(25, 55)
	var other := QuestNodeDefinition.new()
	other.id = &"find_supplies"
	other.editor_position = Vector2(25, 280)
	var gate := QuestNodeDefinition.new()
	gate.id = &"open_market"
	gate.editor_position = Vector2(460, 140)
	gate.prerequisites = [&"lost_objective"]
	first.next_node_ids = [gate.id]
	var quest := QuestDefinition.new()
	quest.id = &"prerequisite_fixture"
	quest.nodes = [first, other, gate]
	editor.edit(quest)
	window.popup_centered_clamped(Vector2i(1080, 670), 0.88)
	await _frames()
	var source:GraphNode = editor._node_views[0]
	var alternative:GraphNode = editor._node_views[1]
	var destination:GraphNode = editor._node_views[2]
	var graph := editor._graph
	graph.zoom = 1.0
	graph.scroll_offset = Vector2.ZERO
	await _frames()
	_check(source.get_output_port_type(0) != source.get_output_port_type(1)
		and graph.is_node_connected(source.name, 0, destination.name, 0),
		"Prerequisites and explicit next-objective links use different ports")
	if DisplayServer.get_name() == "headless":
		graph.connection_request.emit(source.name, 1, destination.name, 1)
	else:
		_drag_graph_wire(window, source.get_global_transform_with_canvas() * source.get_output_port_position(1),
			destination.get_global_transform_with_canvas() * destination.get_input_port_position(1))
	await _frames()
	_check(gate.prerequisites.has(first.id) and graph.is_node_connected(source.name, 1, destination.name, 1)
		and first.next_node_ids == [gate.id], "Dragging between blue ports adds a prerequisite without changing next links")
	graph.disconnection_request.emit(source.name, 0, destination.name, 0)
	_check(first.next_node_ids.is_empty() and graph.is_node_connected(source.name, 1, destination.name, 1),
		"Removing an explicit next link preserves the prerequisite connection")
	var button:Button = destination.get_meta(&"quest_prerequisites")
	button.pressed.emit()
	await _frames()
	var dialog := editor._prerequisites_dialog
	var root := dialog._objectives.get_root()
	var first_row := root.get_first_child()
	var other_row := first_row.get_next()
	var stale_row := other_row.get_next()
	_check(dialog.visible and dialog.size.y <= 430 and first_row.is_checked(0)
		and stale_row.get_text(0).contains("missing objective") and stale_row.get_next() == null,
		"Prerequisite picker shows current and missing requirements and omits the objective itself")
	_click_tree_cell(dialog, dialog._objectives, other_row, 0)
	_click_tree_cell(dialog, dialog._objectives, stale_row, 0)
	dialog._mode.select(1)
	dialog._mode.item_selected.emit(1)
	_check(gate.join_mode == QuestNodeDefinition.JoinMode.ALL and not gate.prerequisites.has(other.id)
		and not stale_row.is_editable(0) and not dialog.get_ok_button().disabled,
		"Checkboxes and join mode stage changes before applying, and missing IDs can only be removed")
	dialog.confirmed.emit()
	dialog.hide()
	_check(gate.join_mode == QuestNodeDefinition.JoinMode.ANY and gate.prerequisites == [first.id, other.id]
		and button.text.contains("Any 2") and graph.is_node_connected(alternative.name, 1, destination.name, 1),
		"Apply Prerequisites updates the join mode, badge, and graph wires")
	_check(editor.undo.undo() and gate.join_mode == QuestNodeDefinition.JoinMode.ALL
		and gate.prerequisites == [&"lost_objective", first.id] and not graph.is_node_connected(alternative.name, 1, destination.name, 1)
		and editor.undo.redo() and gate.join_mode == QuestNodeDefinition.JoinMode.ANY,
		"Undo and redo restore the prerequisites and their join mode together")
	graph.disconnection_request.emit(alternative.name, 1, destination.name, 1)
	_check(gate.prerequisites == [first.id] and not graph.is_node_connected(alternative.name, 1, destination.name, 1),
		"Removing a blue wire edits the receiving objective")
	window.queue_free()
	await _frames()


func _drag_graph_wire(window:Window, from:Vector2, to:Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = from
	press.global_position = from
	window.push_input(press, true)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.relative = to - from
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	window.push_input(motion, true)
	var release := press.duplicate() as InputEventMouseButton
	release.position = to
	release.global_position = to
	release.pressed = false
	window.push_input(release, true)


func _check_dialogue_branches() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var opening := DialogueNode.new()
	opening.id = &"at_the_gate"
	opening.editor_position = Vector2(30, 100)
	var success := DialogueNode.new()
	success.id = &"welcome"
	success.editor_position = Vector2(440, 55)
	var failure := DialogueNode.new()
	failure.id = &"turned_away"
	failure.editor_position = Vector2(440, 340)
	var goodbye := DialogueChoice.new()
	goodbye.id = &"leave"
	var choice := DialogueChoice.new()
	choice.id = &"ask_to_enter"
	choice.next_node_id = success.id
	opening.choices = [goodbye, choice]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"gate_conversation"
	dialogue.start_node_id = failure.id
	dialogue.nodes = [opening, success, failure]
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(1140, 690), 0.88)
	await _frames()
	var source:GraphNode = editor._node_views[0]
	var good:GraphNode = editor._node_views[1]
	var bad:GraphNode = editor._node_views[2]
	var start_badge:Label = source.get_meta(&"start_badge")
	var old_badge:Label = bad.get_meta(&"start_badge")
	editor._graph.set_selected(source)
	await _frames()
	var start:Button = editor._props.get_child(1)
	start.pressed.emit()
	_check(dialogue.start_node_id == opening.id and start_badge.visible and not old_badge.visible,
		"Set as Start updates the conversation entry and moves the graph badge")
	_check(editor.undo.undo() and dialogue.start_node_id == failure.id and old_badge.visible
		and editor.undo.redo() and start_badge.visible, "One undo and redo restore dialogue entry and badges")
	editor._open_persuasion(opening, choice)
	await _frames()
	_check(editor._persuasion.visible and editor._persuasion.size.y <= 290
		and editor._failure_target.get_item_text(0) == "Stay on This Line",
		"Persuasion dialog opens with the default stay-on-failure behavior")
	editor._attempt_difficulty.text = "broken"
	editor._attempt_difficulty.text_changed.emit("broken")
	_check(editor._persuasion.get_ok_button().disabled, "An invalid persuasion difficulty disables Apply Check")
	editor._attempt_skill.text = " speechcraft "
	editor._attempt_difficulty.text = "25"
	editor._attempt_difficulty.text_changed.emit("25")
	editor._failure_target.select(3)
	editor._persuasion.confirmed.emit()
	editor._persuasion.hide()
	var graph:GraphEdit = editor._graph
	_check(choice.attempt_skill == &"speechcraft" and choice.attempt_difficulty == 25
		and choice.fail_next_node_id == failure.id and graph.is_node_connected(source.name, 1, good.name, 0)
		and graph.is_node_connected(source.name, 2, bad.name, 0),
		"Apply Check stores the skill and difficulty and displays separate success and failure wires")
	_check(editor.undo.undo() and choice.attempt_skill.is_empty() and choice.fail_next_node_id.is_empty()
		and source.get_output_port_count() == 2 and editor.undo.redo() and source.get_output_port_count() == 3,
		"Undo removes persuasion fields and the failure port, and redo restores them")
	graph.disconnection_request.emit(source.name, 2, bad.name, 0)
	_check(choice.fail_next_node_id.is_empty() and choice.next_node_id == success.id and source.get_output_port_count() == 3,
		"Removing a failure wire keeps its success branch and check")
	graph.zoom = 1.0
	graph.scroll_offset = Vector2.ZERO
	await _frames()
	if DisplayServer.get_name() == "headless":
		graph.connection_request.emit(source.name, 2, bad.name, 0)
	else:
		_drag_graph_wire(window, source.get_global_transform_with_canvas() * source.get_output_port_position(2),
			bad.get_global_transform_with_canvas() * bad.get_input_port_position(0))
	await _frames()
	_check(choice.fail_next_node_id == failure.id and choice.next_node_id == success.id,
		"Connecting the failure port sets only the failure target")
	editor._remove_choice(opening, 0)
	_check(graph.is_node_connected(source.name, 0, good.name, 0) and graph.is_node_connected(source.name, 1, bad.name, 0),
		"Removing an earlier choice remaps both branch ports")
	window.queue_free()
	await _frames()


func _check_dialogue_playtest() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var opening := DialogueNode.new()
	opening.id = &"at_the_gate"
	opening.speaker = "Olivia"
	opening.text = "What brings you to the farm?"
	var welcome := DialogueNode.new()
	welcome.id = &"welcome"
	welcome.text = "Come inside."
	welcome.terminal = true
	var refused := DialogueNode.new()
	refused.id = &"refused"
	refused.text = "Try again tomorrow."
	refused.terminal = true
	var flag := DialogueChoiceCondition.new()
	flag.flag = "preview_gate_pass"
	var check := DialogueChoice.new()
	check.id = &"ask_to_enter"
	check.text = "Can I come in?"
	check.attempt_skill = &"speechcraft"
	check.next_node_id = welcome.id
	check.fail_next_node_id = refused.id
	check.conditions = [flag]
	var invite := DialogueChoiceEffect.new()
	invite.type = "recruit_companion"
	invite.companion_id = &"preview_olivia"
	var entry := DialogueChoiceEffect.new()
	entry.flag = "preview_admitted"
	check.effects = [invite, entry]
	var failure := DialogueChoiceEffect.new()
	failure.type = "emit_event"
	failure.event_id = &"preview_refused"
	check.fail_effects = [failure]
	opening.choices = [check]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"playtest_fixture"
	dialogue.start_node_id = opening.id
	dialogue.nodes = [opening, welcome, refused]
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(1100, 680), 0.90)
	await _frames()
	editor._playtest_button.pressed.emit()
	await _frames()
	var preview := editor._playtest
	var choice:Button = preview._choices.get_child(0)
	_check(preview.visible and preview.size.y <= 640 and preview._speaker.text == "Olivia"
		and preview._line.text == opening.text and preview._visible_node == opening.id,
		"Playtest displays the current draft at its authored starting node")
	_check(choice.disabled and choice.text.contains("blocked by flag"), "Playtest reports why a choice is blocked")
	preview._tabs.current_tab = 1
	await _frames()
	var row := preview._state.get_root().get_first_child()
	while row and row.get_text(0) != "Flag":
		row = row.get_next()
	_click_tree_cell(preview, preview._state, row, 2)
	preview._tabs.current_tab = 0
	choice = preview._choices.get_child(0)
	_check(not choice.disabled and preview._context.get_flag(flag.flag),
		"Editing referenced test state changes live choice availability")
	preview._outcome.select(2)
	preview._outcome.item_selected.emit(2)
	choice.pressed.emit()
	_check(preview._visible_node == refused.id and preview._log.text.contains("Persuasion failed")
		and preview._log.text.contains("preview_refused") and not preview._context.is_companion_recruited(invite.companion_id),
		"Forced failure follows the runtime failure branch and logs only failure effects")
	preview._restart()
	_check(preview._visible_node == opening.id and not preview._log.text.contains("preview_refused")
		and preview._context.get_flag(flag.flag), "Restart clears effects but keeps the configured test state")
	preview._outcome.select(1)
	preview._outcome.item_selected.emit(1)
	choice = preview._choices.get_child(0)
	choice.pressed.emit()
	_check(preview._visible_node == welcome.id and preview._status.text.contains("ends here")
		and preview._context.is_companion_recruited(invite.companion_id) and preview._context.get_flag(entry.flag)
		and preview._log.text.contains("Recruited"), "Forced success applies companion and flag effects in the preview")
	_check(not editor._graph_histories.is_dirty(dialogue) and not editor.undo.has_undo(),
		"Playtesting does not change the resource or graph undo history")
	preview._locate.pressed.emit()
	await _frames()
	_check(not preview.visible and editor._selected_node == welcome and editor._node_views[1].selected,
		"Show Node in Graph selects the last previewed line")
	dialogue.start_node_id = &"missing"
	editor._playtest_button.pressed.emit()
	_check(preview._session == null and preview._status.text.contains("Set a conversation start node") and preview._locate.disabled,
		"A missing entry point is reported without attempting to run a session")
	window.queue_free()
	await _frames()


func _check_quest_playtest() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var gather := QuestNodeDefinition.new()
	gather.id = &"gather_supplies"
	gather.trigger_type = "pickup"
	gather.target_id = &"{supply}"
	gather.required_count = 2
	var report := QuestNodeDefinition.new()
	report.id = &"report_to_leader"
	report.trigger_type = "talk"
	report.target_id = &"{Leader}"
	report.prerequisites = [gather.id]
	var leader := QuestAlias.new()
	leader.id = &"Leader"
	var opening := QuestStage.new()
	opening.log_entry = "Find supplies."
	var end := QuestStage.new()
	end.index = 20
	end.log_entry = "I returned to {Leader}."
	end.trigger_nodes = [report.id]
	end.completes_quest = true
	var fail := QuestStage.new()
	fail.index = 30
	fail.log_entry = "The farm was lost."
	fail.fails_quest = true
	var quest := QuestDefinition.new()
	quest.id = &"quest_playtest_fixture"
	quest.nodes = [gather, report]
	quest.stages = [opening, end, fail]
	quest.aliases = [leader]
	quest.parameters = {"supply": "water"}
	editor.edit(quest)
	window.popup_centered_clamped(Vector2i(1150, 720), 0.9)
	await _frames()
	editor._playtest_button.pressed.emit()
	await _frames()
	var playtest := editor._playtest
	var tree:Tree = playtest._objectives
	var first := tree.get_root().get_first_child()
	_check(playtest.visible and playtest.size.y <= 650 and playtest._status.text.contains("Stage 10")
		and first and first.get_text(1) == "Active" and first.get_next().get_text(1) == "Locked"
		and not playtest._fire.disabled and playtest._target.text == "water",
		"Quest playtest opens the real starting stage and objective states")
	if not first:
		window.queue_free()
		return
	first.select(0)
	playtest._select_objective()
	_check(playtest._target.text == "water" and playtest._trigger.text == "pickup",
		"Selecting an objective fills the resolved runtime event fields")
	playtest._target.text = "unrelated"
	playtest._fire.pressed.emit()
	_check(playtest._events.text.contains("No active objective matched") and tree.get_root().get_first_child().get_text(2) == "0 / 2",
		"An unmatched event changes no objective progress")
	playtest._target.text = "water"
	playtest._fire.pressed.emit()
	_check(tree.get_root().get_first_child().get_text(2) == "1 / 2"
		and tree.get_root().get_first_child().get_next().get_text(1) == "Locked",
		"A partial event updates the count without unlocking dependents")
	playtest._fire.pressed.emit()
	first = tree.get_root().get_first_child()
	_check(first.get_text(1) == "Done" and first.get_next().get_text(1) == "Active"
		and playtest._events.text.contains("Activated report_to_leader"), "Completing an objective unlocks and logs its dependent")
	first.get_next().select(0)
	playtest._select_objective()
	_check(playtest._target.text == "preview_Leader", "The event picker uses the simulated alias target")
	playtest._fire.pressed.emit()
	_check(playtest._status.text.contains("completed") and playtest._journal.text.contains("I returned to preview_Leader.")
		and playtest._fire.disabled, "The authored journal records the resolved alias and quest completion")
	playtest._restart()
	playtest._stage.select(2)
	playtest._stage_button.pressed.emit()
	_check(playtest._status.text.contains("failed") and playtest._journal.text.contains(fail.log_entry)
		and playtest._stage_button.disabled, "Run Stage simulates a scripted failure from a fresh run")
	_check(not editor.undo.has_undo() and not editor._graph_histories.is_dirty(quest)
		and gather.target_id == &"{supply}" and end.log_entry == "I returned to {Leader}.",
		"Quest playtesting leaves the draft, its aliases, and graph history untouched")
	playtest._restart()
	tree.get_root().get_first_child().get_next().select(0)
	playtest._select_objective()
	playtest._locate.pressed.emit()
	await _frames()
	_check(not playtest.visible and editor._node_views[1].selected, "Show Objective in Graph selects the previewed objective")
	window.queue_free()
	await _frames()


func _check_graph_navigation() -> void:
	const SOURCE := "res://graph_navigation_source.tres"
	const COPY := "res://graph_navigation_copy.tres"
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	window.close_requested.connect(editor.request_close)
	var first := QuestDefinition.new()
	first.id = &"first_quest"
	first.take_over_path(SOURCE)
	ResourceSaver.save(first)
	var second := QuestDefinition.new()
	second.id = &"second_quest"
	editor.request_open(first)
	await _frames()
	editor._add_node()
	editor.request_open(second)
	await _frames()
	var navigation := editor._navigation
	_check(window.visible and navigation.visible and editor._editing == first and first.nodes.size() == 1,
		"Opening another quest waits for a decision while the current graph has edits")
	navigation.get_cancel_button().pressed.emit()
	await _frames()
	_check(not navigation.visible and editor._editing == first, "Keep Editing cancels the switch")
	window.close_requested.emit()
	await _frames()
	_check(window.visible and navigation.visible, "Closing a dirty quest waits for a decision")
	navigation.custom_action.emit(&"keep_draft")
	await _frames()
	var disk := ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(not window.visible and editor._editing == null and disk.nodes.is_empty(), "Closing with Keep Draft leaves the source file unchanged")
	for index in 27:
		editor._graph_histories.history_for(QuestDefinition.new())
	editor.request_open(second)
	await _frames()
	_check(navigation._draft_menu.visible and navigation._draft_menu.get_popup().item_count == 1,
		"The toolbar lists the kept draft when another quest is open")
	navigation._draft_menu.get_popup().id_pressed.emit(0)
	await _frames()
	_check(editor._editing == first and editor.undo.has_undo() and editor._save_button.text.ends_with("*"),
		"Reopening a kept draft preserves the edited resource and history beyond cache eviction")
	editor.request_open(second)
	navigation.get_ok_button().pressed.emit()
	await _frames()
	disk = ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(editor._editing == second and disk.nodes.size() == 1 and not navigation._draft_menu.visible,
		"Save and Continue writes before switching and removes the saved draft from the menu")
	editor.request_open(first)
	editor._add_node()
	disk.quest_name = "External change"
	ResourceSaver.save(disk, SOURCE)
	var external_hash := FileAccess.get_sha256(SOURCE)
	editor.request_open(second)
	navigation.get_ok_button().pressed.emit()
	_check(editor._editing == first and editor._save_conflict.visible and navigation._waiting_for_copy
		and FileAccess.get_sha256(SOURCE) == external_hash, "An external save holds navigation until the conflict is resolved")
	editor._save_conflict.get_cancel_button().pressed.emit()
	await _frames()
	_check(editor._editing == first and not navigation._waiting_for_copy,
		"Canceling a save conflict keeps the working graph open")
	editor.request_open(second)
	navigation.get_ok_button().pressed.emit()
	if FileAccess.file_exists(COPY):
		DirAccess.remove_absolute(COPY)
	editor._save_conflict._save_copy(COPY)
	await _frames()
	var saved_copy := ResourceLoader.load(COPY, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(editor._editing == second and saved_copy != null and saved_copy.nodes.size() == 2
		and FileAccess.get_sha256(SOURCE) == external_hash,
		"An external-save copy preserves both versions and then opens the requested quest")
	window.remove_child(editor)
	editor.queue_free()
	var dialogue_editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	dialogue_editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(dialogue_editor)
	var dialogue := DialogueDefinition.new()
	dialogue_editor.request_open(dialogue)
	dialogue_editor._add_node()
	dialogue_editor.request_close()
	var dialogue_navigation := dialogue_editor._navigation
	_check(dialogue_navigation.visible and dialogue_navigation.get_ok_button().disabled,
		"An untitled dialogue offers to keep its draft without writing to an unknown path")
	dialogue_navigation.custom_action.emit(&"keep_draft")
	dialogue_editor.request_open(DialogueDefinition.new())
	dialogue_navigation._draft_menu.get_popup().id_pressed.emit(0)
	await _frames()
	_check(dialogue_editor._editing == dialogue and dialogue.nodes.size() == 1 and dialogue_editor.undo.has_undo(),
		"An untitled dialogue draft reopens with its graph history")
	window.queue_free()
	await _frames()


func _check_graph_recovery() -> void:
	const SOURCE := "res://recover_quest_graph.tres"
	const COPY := "res://recover_quest_graph_copy.tres"
	const Draft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")
	const Editor := preload("res://addons/skelerealms/tools/quest_editor.gd")
	Draft.remove(SOURCE)
	var window := Window.new()
	EditorInterface.get_base_control().add_child(window)
	var editor := Editor.new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	var quest := QuestDefinition.new()
	quest.id = &"farm_recovery"
	quest.take_over_path(SOURCE)
	ResourceSaver.save(quest)
	var base_hash := FileAccess.get_sha256(SOURCE)
	editor.request_open(quest)
	await _frames()
	editor._add_node()
	quest.nodes[0].description = "Repair the well."
	editor.request_close()
	editor._navigation.custom_action.emit(&"keep_draft")
	var saved := Draft.read(SOURCE)
	_check(not saved.is_empty() and saved.base_hash == base_hash and saved.graph.nodes.size() == 1
		and saved.graph.nodes[0].description == "Repair the well." and FileAccess.get_sha256(SOURCE) == base_hash,
		"Keep Draft stores the graph and its base hash without writing the source")
	window.remove_child(editor)
	editor.queue_free()
	editor = Editor.new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	var disk := ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	editor.request_open(disk)
	await _frames()
	var recovery := editor._recovery
	_check(recovery.visible and recovery.get_ok_button().text == "Restore Draft" and disk.nodes.is_empty(),
		"A fresh graph editor offers recovery before changing the file or record")
	recovery.get_ok_button().pressed.emit()
	await _frames()
	_check(not recovery.visible and disk.nodes.size() == 1 and disk.nodes[0].description == "Repair the well."
		and editor._save_button.text.ends_with("*") and editor.undo.undo() and disk.nodes.is_empty()
		and editor.undo.redo() and disk.nodes.size() == 1, "Recovery restores the draft in one undoable operation")
	editor._save()
	var current := ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(Draft.read(SOURCE).is_empty() and current.nodes.size() == 1 and current.nodes[0].description == "Repair the well."
		and not current.nodes[0].resource_path.contains("graph_drafts"),
		"Saving recovered work clears the draft and writes a standalone resource")
	editor._add_node()
	editor.request_close()
	editor._navigation.custom_action.emit(&"keep_draft")
	editor.request_open(disk)
	editor._add_node()
	editor.request_close()
	editor._navigation.custom_action.emit(&"keep_draft")
	_check(Draft.read(SOURCE).graph.nodes.size() == 3, "Keeping later edits replaces the same session's stored draft")
	window.remove_child(editor)
	editor.queue_free()
	current.quest_name = "Changed Outside the Editor"
	ResourceSaver.save(current, SOURCE)
	var outside_hash := FileAccess.get_sha256(SOURCE)
	current = ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	editor = Editor.new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	editor.request_open(current)
	await _frames()
	recovery = editor._recovery
	_check(recovery.visible and recovery.get_ok_button().text == "Save Draft as New Graph…" and current.nodes.size() == 1,
		"An outside save turns recovery into a copy workflow")
	recovery.get_ok_button().pressed.emit()
	editor._save_conflict._save_copy(SOURCE)
	_check(editor._save_conflict.visible and FileAccess.get_sha256(SOURCE) == outside_hash,
		"Recovery copies cannot overwrite the outside version")
	if FileAccess.file_exists(COPY):
		DirAccess.remove_absolute(COPY)
	editor._save_conflict._save_copy(COPY)
	await _frames()
	var saved_copy := ResourceLoader.load(COPY, "", ResourceLoader.CACHE_MODE_IGNORE) as QuestDefinition
	_check(saved_copy != null and saved_copy.nodes.size() == 3 and editor._editing.resource_path == COPY
		and FileAccess.get_sha256(SOURCE) == outside_hash and Draft.read(SOURCE).is_empty(),
		"Saving the stale draft opens its new record and preserves the outside version")
	window.queue_free()
	await _frames()


func _check_graph_checkpoint() -> void:
	const SOURCE := "res://checkpoint_dialogue_graph.tres"
	const Draft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")
	Draft.remove(SOURCE)
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"checkpoint_dialogue"
	dialogue.take_over_path(SOURCE)
	ResourceSaver.save(dialogue)
	var base := FileAccess.get_sha256(SOURCE)
	editor.request_open(dialogue)
	await _frames()
	var recovery := editor._recovery
	recovery._checkpoint_timer.wait_time = 0.05
	_check(Draft.revision(SOURCE).is_empty(), "Opening an unedited graph creates no recovery file")
	editor._add_node()
	await _frames()
	await get_tree().create_timer(0.12).timeout
	var checkpoint := Draft.read(SOURCE)
	_check(window.visible and not checkpoint.is_empty() and checkpoint.graph.nodes.size() == 1
		and checkpoint.base_hash == base and FileAccess.get_sha256(SOURCE) == base,
		"The timer checkpoints an active graph without touching its source")
	_check(editor._save_button.text.ends_with("*") and editor._save_button.tooltip_text.contains("checkpoint"),
		"A checkpoint leaves the normal save marker and advertises recovery")
	editor.undo.undo()
	await _frames()
	_check(Draft.revision(SOURCE).is_empty() and not editor._save_button.text.ends_with("*"),
		"Undo to the saved graph clears the checkpoint")
	editor.undo.redo()
	await _frames()
	await get_tree().create_timer(0.12).timeout
	var revision := Draft.revision(SOURCE)
	_check(not revision.is_empty(), "Redo recreates the recovery checkpoint")
	var outside := ResourceLoader.load(SOURCE, "", ResourceLoader.CACHE_MODE_IGNORE) as DialogueDefinition
	outside.resource_name = "Checkpoint from another editor"
	Draft.write(outside, base, revision)
	var outside_revision := Draft.revision(SOURCE)
	editor._add_node()
	await _frames()
	await get_tree().create_timer(0.12).timeout
	_check(outside_revision != revision and Draft.revision(SOURCE) == outside_revision
		and editor._save_button.tooltip_text.contains("earlier recovery draft"),
		"An automatic checkpoint preserves an independently replaced recovery file")
	editor._save()
	await _frames()
	_check(Draft.revision(SOURCE) == outside_revision and not editor._save_button.text.ends_with("*"),
		"Saving the current graph does not remove an independent recovery file")
	Draft.remove(SOURCE)
	editor._add_node()
	await _frames()
	await get_tree().create_timer(0.12).timeout
	editor._save()
	await _frames()
	_check(Draft.revision(SOURCE).is_empty() and not editor._save_button.text.ends_with("*"),
		"Saving clears the current session's checkpoint")
	window.queue_free()
	await _frames()


func _check_graph_recovery_browser() -> void:
	const LIVE := "res://recovery_browser_live_quest.tres"
	const ORPHAN := "res://removed_chapter_folder/orphaned_conversation.tres"
	const COPY_FIRST := "res://recovered_conversation_first.tres"
	const COPY_LATEST := "res://recovered_conversation_latest.tres"
	const Draft := preload("res://addons/skelerealms/tools/graph_recovery_draft.gd")
	Draft.remove(LIVE)
	Draft.remove(ORPHAN)
	if FileAccess.file_exists(COPY_FIRST):
		DirAccess.remove_absolute(COPY_FIRST)
	if FileAccess.file_exists(COPY_LATEST):
		DirAccess.remove_absolute(COPY_LATEST)
	var quest := QuestDefinition.new()
	quest.id = &"recovery_browser_quest"
	quest.take_over_path(LIVE)
	ResourceSaver.save(quest)
	var base := FileAccess.get_sha256(LIVE)
	quest.quest_name = "Recoverable quest"
	Draft.write(quest, base, "")
	var conversation := DialogueDefinition.new()
	conversation.id = &"orphaned_conversation"
	conversation.take_over_path(ORPHAN)
	var line := DialogueNode.new()
	line.id = &"intro"
	line.text = "Earlier wording"
	conversation.nodes = [line]
	conversation.start_node_id = line.id
	Draft.write(conversation, "missing-source-baseline", "")

	var window := Window.new()
	var content := preload("res://addons/skelerealms/tools/content_browser.gd").new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(content)
	EditorInterface.get_base_control().add_child(window)
	window.popup_centered_clamped(Vector2i(1100, 620), 0.85)
	await _frames()
	var opened:Array[Resource] = []
	content.open_requested.connect(func(record:Resource): opened.append(record))
	var recovery := content._graph_recovery
	recovery.open()
	await _frames()
	var statuses := {}
	for entry in recovery._entries:
		statuses[entry.source] = entry.status
	_check(recovery.visible and recovery.size.y <= 530 and statuses.get(LIVE) == "Ready to restore"
		and statuses.get(ORPHAN) == "Source missing", "Graph Drafts lists both restorable and missing-source checkpoints")
	recovery._search.text = "recovery_browser_live_quest"
	recovery._show_entries()
	var root := recovery._tree.get_root()
	var row := root.get_first_child()
	_check(row.get_metadata(0) == LIVE and row.get_next() == null, "Searching original file paths filters the draft list")
	row.select(0)
	recovery._selection_changed()
	recovery._recover_button.pressed.emit()
	_check(not recovery.visible and opened.size() == 1 and opened[0] == quest and not Draft.read(LIVE).is_empty(),
		"Recovering a matching draft opens its original record for the normal graph recovery workflow")
	recovery.open()
	recovery._search.text = "orphaned_conversation"
	recovery._show_entries()
	recovery._tree.get_root().get_first_child().select(0)
	recovery._selection_changed()
	recovery._recover_button.pressed.emit()
	var copy_dialog := recovery._copy_dialog
	var picker := copy_dialog.get_child(-1) as EditorFileDialog
	_check(copy_dialog.visible and picker and picker.visible and picker.current_dir == "res://",
		"A missing source opens the copy picker at the project root when its folder is gone")
	copy_dialog._save_copy(ORPHAN)
	_check(copy_dialog.visible and not FileAccess.file_exists(ORPHAN), "Recovery cannot recreate the missing source by accident")
	var revision := Draft.revision(ORPHAN)
	line.text = "Newer wording"
	Draft.write(conversation, "missing-source-baseline", revision)
	picker.file_selected.emit(COPY_FIRST)
	await _frames()
	var older := ResourceLoader.load(COPY_FIRST, "", ResourceLoader.CACHE_MODE_IGNORE) as DialogueDefinition
	_check(older and older.nodes[0].text == "Earlier wording" and Draft.read(ORPHAN).graph.nodes[0].text == "Newer wording",
		"Saving the selected draft version preserves a newer checkpoint written during the picker")
	recovery.open()
	recovery._search.text = "orphaned_conversation"
	recovery._show_entries()
	recovery._tree.get_root().get_first_child().select(0)
	recovery._selection_changed()
	recovery._copy_button.pressed.emit()
	picker = copy_dialog.get_child(-1) as EditorFileDialog
	picker.file_selected.emit(COPY_LATEST)
	await _frames()
	var newest := ResourceLoader.load(COPY_LATEST, "", ResourceLoader.CACHE_MODE_IGNORE) as DialogueDefinition
	_check(newest and newest.nodes[0].text == "Newer wording" and newest.id == &"recovered_conversation_latest"
		and opened.size() == 3 and opened[2].resource_path == COPY_LATEST,
		"Saving an orphaned draft creates and opens a new graph with its edits and a distinct ID")
	_check(Draft.revision(ORPHAN).is_empty() and not FileAccess.file_exists(ORPHAN)
		and FileAccess.get_sha256(LIVE) == base, "Copying the latest checkpoint clears only that draft")
	Draft.remove(LIVE)
	window.queue_free()
	await _frames()


func _check_quest_template() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/quest_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var quest := QuestDefinition.new()
	quest.id = &"quest_template_fixture"
	quest.quest_name = "Olivia → {Supply} for {Leader}"
	quest.description = "{Leader} needs {Supply}, {SupplyExtra}."
	quest.parameters = {"Supply": "water"}
	var leader := QuestAlias.new()
	leader.id = &"Leader"
	var guard := QuestAlias.new()
	guard.id = &"Guard"
	guard.nearest_to = leader.id
	quest.aliases = [leader, guard]
	var objective := QuestNodeDefinition.new()
	objective.id = &"report"
	objective.target_id = &"{Leader}"
	objective.description = "Bring {Supply}."
	quest.nodes = [objective]
	var stage := QuestStage.new()
	stage.objective = "Meet {Leader}."
	stage.log_entry = "Delivered {Supply} to {Leader}."
	quest.stages = [stage]
	editor.edit(quest)
	window.popup_centered_clamped(Vector2i(1140, 700), 0.9)
	await _frames()
	editor._template_button.pressed.emit()
	await _frames()
	var dialog := editor._template_dialog
	_check(dialog.visible and dialog.size.y <= 600 and dialog._alias_list.item_count == 2
		and dialog._alias_id.text == "Leader" and dialog.get_ok_button().disabled,
		"Quest Template opens the saved alias order without creating edits")
	dialog._show_alias(1)
	_check(dialog._nearest.text == "Leader", "An existing anchor appears by name")
	dialog._earlier.pressed.emit()
	_check(dialog.get_ok_button().disabled and dialog._status.text.contains("earlier alias"),
		"Moving an alias ahead of its anchor blocks applying the invalid fill order")
	dialog._later.pressed.emit()
	dialog._show_alias(0)
	dialog._alias_id.text = "Quartermaster"
	dialog._alias_id.text_changed.emit(dialog._alias_id.text)
	dialog._faction.text = "rangers"
	dialog._faction.text_changed.emit("rangers")
	dialog._form.text = "guard_form"
	dialog._form.text_changed.emit("guard_form")
	dialog._optional.button_pressed = true
	dialog._npc.button_pressed = false
	dialog._exclude.text = "retired_ranger\nformer_leader\n"
	dialog._exclude.text_changed.emit()
	dialog._show_alias(1)
	_check(dialog._nearest.text == "Quartermaster" and guard.nearest_to == &"Leader"
		and leader.required_coven.is_empty(), "The draft keeps anchors linked across renames without editing the live aliases")
	dialog._tabs.current_tab = 1
	await _frames()
	var row := dialog._parameter_list.get_root().get_first_child()
	_check(row.get_text(0) == "Supply" and row.get_text(1) == "water", "The Parameters tab shows the saved defaults")
	dialog._parameters[0].name = "WaterType"
	dialog._parameters[0].value = "lake_water"
	dialog._refresh_status()
	dialog.confirmed.emit()
	dialog.hide()
	await _frames()
	var saved := quest.aliases[0]
	_check(saved.id == &"Quartermaster" and saved.required_coven == &"rangers"
		and saved.required_form == &"guard_form" and saved.optional and not saved.must_be_npc
		and saved.exclude_ids == [&"retired_ranger", &"former_leader"] and quest.aliases[1].nearest_to == saved.id,
		"Applying the template stores the fill rules and renamed anchor together")
	_check(quest.quest_name == "Olivia → {WaterType} for {Quartermaster}" and quest.description.ends_with("{SupplyExtra}.")
		and objective.target_id == &"{Quartermaster}" and objective.description == "Bring {WaterType}."
		and stage.objective == "Meet {Quartermaster}." and stage.log_entry == "Delivered {WaterType} to {Quartermaster}."
		and quest.parameters == {"WaterType": "lake_water"}, "Renaming replaces exact placeholders in quest, objective, and journal text")
	_check(editor.undo.undo() and quest.aliases == [leader, guard] and objective.target_id == &"{Leader}"
		and quest.parameters == {"Supply": "water"} and editor.undo.redo() and objective.target_id == &"{Quartermaster}",
		"One undo restores aliases, defaults, anchors, and references together")
	editor._playtest_button.pressed.emit()
	var playtest := editor._playtest
	_check(playtest._target.text == "preview_Quartermaster" and playtest._status.text.contains("active"),
		"Quest Playtest uses the authored alias template and resolved target")
	playtest.hide()
	quest.aliases[0].nearest_to = &"missing_anchor"
	editor._validate()
	var findings := PackedStringArray()
	for index in editor._validation._issues.item_count:
		findings.append(editor._validation._issues.get_item_text(index))
	_check("Bad Anchor" in findings, "Graph validation reports malformed alias anchors")
	editor._validation.hide()
	quest.aliases[0].nearest_to = &""
	await _check_quest_targets(editor, quest, objective)
	window.queue_free()
	await _frames()


func _check_quest_targets(editor:Control, quest:QuestDefinition, objective:QuestNodeDefinition) -> void:
	var view:GraphNode = editor._node_views[0]
	var field:LineEdit = view.get_meta(&"quest_target_field")
	var browse := view.find_child("ChooseTarget", true, false) as Button
	browse.pressed.emit()
	await _frames()
	var picker = editor._target_dialog
	_check(picker.visible and picker._table.get_selected().get_text(0) == "{Quartermaster}"
		and picker._details.text.contains("Optional") and picker._details.text.contains("rangers"),
		"The objective picker preselects the current alias and explains its fill rules")
	picker._search.text = "nothing matches this"
	picker._search.text_changed.emit(picker._search.text)
	picker._search.text_submitted.emit(picker._search.text)
	_check(picker.visible and picker.get_ok_button().disabled and objective.target_id == &"{Quartermaster}",
		"An empty target search cannot alter the objective")
	picker._search.text = "lake_water"
	picker._search.text_changed.emit(picker._search.text)
	picker._search.text_submitted.emit(picker._search.text)
	_check(not picker.visible and objective.target_id == &"{WaterType}" and field.text == "{WaterType}",
		"Choosing a parameter by its default writes the target placeholder")
	_check(editor.undo.undo() and objective.target_id == &"{Quartermaster}" and field.text == "{Quartermaster}"
		and editor.undo.redo() and objective.target_id == &"{WaterType}" and field.text == "{WaterType}",
		"The target picker adds one graph undo step and keeps the field in sync")
	browse.pressed.emit()
	picker._search.text = "quartermaster"
	picker._search.text_changed.emit(picker._search.text)
	picker._table.item_activated.emit()
	await _frames()
	editor._playtest_button.pressed.emit()
	_check(objective.target_id == &"{Quartermaster}" and editor._playtest._target.text == "preview_Quartermaster",
		"Playtest resolves the alias selected from the objective picker")
	editor._playtest.hide()
	quest.parameters[&"Quartermaster"] = "scout_ref"
	browse.pressed.emit()
	picker._search.text = "{Quartermaster}"
	picker._search.text_changed.emit(picker._search.text)
	_check(picker._table.get_root().get_child_count() == 1 and picker._details.text.contains("scout_ref")
		and picker._details.text.contains("takes precedence") and not picker.get_ok_button().disabled,
		"A parameter sharing an alias name has a single row explaining runtime precedence")
	picker.hide()
	quest.parameters.erase(&"Quartermaster")
	var duplicate := quest.aliases[0].duplicate() as QuestAlias
	quest.aliases.append(duplicate)
	browse.pressed.emit()
	_check(picker.get_ok_button().disabled and picker._details.text.contains("Multiple aliases"),
		"Duplicate alias declarations are explained and cannot be chosen")
	picker.hide()
	quest.aliases.pop_back()
	field.text = "scripted_event"
	field.text_changed.emit(field.text)
	browse.pressed.emit()
	picker._search.text = "Empty Target"
	picker._search.text_changed.emit(picker._search.text)
	picker.confirmed.emit()
	_check(objective.target_id.is_empty() and field.text.is_empty() and editor.undo.undo()
		and objective.target_id == &"scripted_event" and field.text == "scripted_event",
		"Empty Target clears the field and undo restores a directly entered literal ID")
	browse.pressed.emit()
	picker.custom_action.emit(&"template")
	await _frames()
	_check(not picker.visible and editor._template_dialog.visible and objective.target_id == &"scripted_event",
		"The picker opens the quest template settings without changing the target")
	editor._template_dialog.hide()


func _check_dialogue_rule_editor() -> void:
	var window := Window.new()
	var editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	window.add_child(editor)
	EditorInterface.get_base_control().add_child(window)
	var intro := DialogueNode.new()
	intro.id = &"intro"
	var success := DialogueNode.new()
	success.id = &"success"
	success.terminal = true
	var failure := DialogueNode.new()
	failure.id = &"failure"
	failure.terminal = true
	var choice := DialogueChoice.new()
	choice.id = &"trade"
	choice.text = "Trade for supplies"
	choice.attempt_skill = &"speechcraft"
	choice.next_node_id = success.id
	choice.fail_next_node_id = failure.id
	intro.choices = [choice]
	var dialogue := DialogueDefinition.new()
	dialogue.id = &"rule_editor_fixture"
	dialogue.start_node_id = intro.id
	dialogue.nodes = [intro, success, failure]
	editor.edit(dialogue)
	window.popup_centered_clamped(Vector2i(1130, 690), 0.85)
	await _frames()
	editor._graph.set_selected(editor._node_views[0])
	await _frames()
	for child in editor._props.find_children("*", "Button", true, false):
		if child.text == "Conditions and Effects…":
			child.pressed.emit()
			break
	await _frames()
	var dialog := editor._rule_dialog
	_check(dialog.visible and dialog.size.y <= 500 and dialog.get_ok_button().disabled and dialog._items.item_count == 0,
		"Conditions and Effects opens from the choice panel without creating edits")
	dialog._add.pressed.emit()
	_check(dialog.get_ok_button().disabled and dialog._status.text.contains("Flag Name"),
		"Adding a condition requires its target field before Apply")
	_rule_text(dialog._controls["flag"], "merchant_open")
	dialog._add.pressed.emit()
	_rule_type(dialog._type, "has_item")
	_rule_text(dialog._controls["item_id"], "ration")
	_rule_text(dialog._controls["min_quantity"], "1.5")
	_check(dialog.get_ok_button().disabled and dialog._status.text.contains("whole number"),
		"Invalid numeric input prevents applying the choice rules")
	_rule_text(dialog._controls["min_quantity"], "2")
	dialog._tabs.current_tab = 1
	dialog._add.pressed.emit()
	_rule_type(dialog._type, "give_item")
	_rule_text(dialog._controls["item_id"], "water")
	_rule_text(dialog._controls["quantity"], "3")
	dialog._add.pressed.emit()
	_rule_text(dialog._controls["flag"], "trade_complete")
	dialog._up.pressed.emit()
	_check(dialog._items.get_item_text(0).contains("trade_complete") and dialog._items.get_item_text(1).contains("water"),
		"Success effects can be reordered in their execution order")
	dialog._tabs.current_tab = 2
	dialog._add.pressed.emit()
	_rule_type(dialog._type, "emit_event")
	_rule_text(dialog._controls["event_id"], "trade_refused")
	_check(choice.conditions.is_empty() and choice.effects.is_empty() and choice.fail_effects.is_empty()
		and not dialog.get_ok_button().disabled, "All three lists are staged until Apply Rules")
	dialog.get_ok_button().pressed.emit()
	await _frames()
	_check(choice.conditions.size() == 2 and choice.conditions[1].min_quantity == 2
		and choice.effects.size() == 2 and choice.effects[0].flag == "trade_complete" and choice.effects[1].quantity == 3
		and choice.fail_effects.size() == 1 and choice.fail_effects[0].event_id == &"trade_refused",
		"Apply Rules stores conditions and ordered success and failure effects")
	_check(editor.undo.undo() and choice.conditions.is_empty() and choice.effects.is_empty() and choice.fail_effects.is_empty()
		and editor.undo.redo() and choice.conditions.size() == 2 and choice.fail_effects.size() == 1,
		"One undo and redo restores the entire rule edit")
	editor._playtest_button.pressed.emit()
	var preview := editor._playtest
	_check((preview._choices.get_child(0) as Button).disabled, "Configured conditions block the choice in Playtest")
	preview._context.set_test_value("Flag", "merchant_open", true)
	preview._context.set_test_value("Inventory", "ration", 2)
	preview._context.persuasion_mode = 1
	preview._render(preview._session.get_current_node())
	(preview._choices.get_child(0) as Button).pressed.emit()
	_check(preview._visible_node == success.id and preview._context.get_flag("trade_complete")
		and preview._context.get_inventory_count(&"water") == 3 and not preview._log.text.contains("trade_refused"),
		"Runtime choice success applies the authored success effects")
	preview._restart()
	preview._context.set_test_value("Flag", "merchant_open", true)
	preview._context.set_test_value("Inventory", "ration", 2)
	preview._context.persuasion_mode = 2
	preview._render(preview._session.get_current_node())
	(preview._choices.get_child(0) as Button).pressed.emit()
	_check(preview._visible_node == failure.id and preview._log.text.contains("trade_refused")
		and not preview._context.get_flag("trade_complete") and preview._context.get_inventory_count(&"water") == 0,
		"Runtime choice failure applies only the authored failure effects")
	preview.hide()
	editor._open_choice_rules(intro, choice)
	dialog._remove.pressed.emit()
	dialog.get_cancel_button().pressed.emit()
	_check(choice.conditions.size() == 2, "Cancel discards staged removal from the choice")
	window.queue_free()
	await _frames()


func _rule_text(field:LineEdit, value:String) -> void:
	field.text = value
	field.text_changed.emit(value)


func _rule_type(picker:OptionButton, key:String) -> void:
	for index in range(picker.item_count):
		if picker.get_item_metadata(index) == key:
			picker.select(index)
			picker.item_selected.emit(index)
			return


func _check_incremental_world_validation() -> void:
	var world := WorldspaceDefinition.new()
	world.id = &"incremental_fixture"
	var bad := CellDefinition.new()
	bad.id = &"ridge"
	bad.scene_path = "res://incremental-missing-scene.tscn"
	var duplicate := bad.duplicate() as CellDefinition
	duplicate.grid_position = Vector2i(-1, 2)
	world.cells = [null, bad, duplicate]
	var task := world.begin_content_validation()
	task.step()
	_check(task.phase == WorldspaceDefinition.Validation.Phase.LAYOUT and task.cursor == 1
		and task.issues.size() == 1 and task.issues[0].type == "null_cell", "World validation can yield after an individual cell")
	var completed := task.finish()
	_check(completed == world.validate_content() and completed.size() == 4
		and task.phase == WorldspaceDefinition.Validation.Phase.DONE and world.validate().size() == 2,
		"Incremental validation preserves structural and scene diagnostics, including shared missing files")


func _check_world_instance_search() -> void:
	const PROP := "res://world_search_asset.tscn"
	const BASE := "res://world_search_base.tscn"
	const DERIVED := "res://world_search_derived.tscn"
	var scenes := {
		PROP: """[gd_scene format=3]
[node name="Crate" type="Node3D"]
""",
		BASE: """[gd_scene format=3]
[ext_resource type="PackedScene" path="%s" id="1"]
[ext_resource type="Script" path="res://addons/skelerealms/scripts/points/spawn_point.gd" id="2"]
[node name="BaseCell" type="Node3D"]
[node name="Props" type="Node3D" parent="."]
[node name="SupplyCrate" parent="Props" instance=ExtResource("1")]
[node name="GateArrival" type="Marker3D" parent="."]
[node name="NightWatch" type="Node3D" parent="."]
script = ExtResource("2")
[node name="CellMetadata" type="Node" parent="."]
""" % PROP,
		DERIVED: """[gd_scene format=3]
[ext_resource type="PackedScene" path="%s" id="1"]
[node name="InteriorCell" instance=ExtResource("1")]
""" % BASE,
	}
	for path:String in scenes:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(scenes[path])
		file.close()
	var editor = EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false)
	var world := WorldspaceDefinition.new()
	world.id = &"search_fixture"
	var cell_ids := [&"north_yard", &"south_yard", &"storage", &"unavailable"]
	var cell_paths := [BASE, BASE, DERIVED, "res://world_search_missing.tscn"]
	for index in cell_ids.size():
		var cell := CellDefinition.new()
		cell.id = cell_ids[index]
		cell.grid_position = Vector2i(index, -2)
		cell.scene_path = cell_paths[index]
		cell.interior = index == 2
		world.cells.append(cell)
	editor._edit_world(world)
	editor._find_world_instances()
	await _frames()
	var dialog = editor._instance_search
	_check(dialog._results.get_root().get_child_count() == 12 and dialog._summary.text.contains("2 saved scenes searched")
		and dialog._summary.text.contains("1 unavailable"), "Search indexes shared scenes once and includes inherited 3D objects")
	dialog._search.text = "south_yard supplycrate"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	var result:TreeItem = dialog._results.get_root().get_first_child()
	_check(result != null and result.get_text(0).begins_with("south_yard")
		and result.get_text(2) == PROP.get_file(), "Search matches terms across cell ID and object path")
	dialog._search.text = "no matching object"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	dialog._search.text_submitted.emit(dialog._search.text)
	_check(dialog.visible and dialog._locate.disabled, "Submitting an empty result set keeps the search open")
	dialog._search.text = "2,-2 world_search_asset"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	result = dialog._results.get_root().get_first_child()
	_check(result != null and result.get_text(0).begins_with("storage") and not dialog._locate.disabled,
		"Coordinate and asset search finds a linked object in an inherited interior")
	dialog.custom_action.emit(&"refresh")
	await _frames()
	_check(dialog._results.get_root().get_child_count() == 1 and dialog._search.text == "2,-2 world_search_asset",
		"Refreshing saved scenes keeps the current search")
	dialog._search.text_submitted.emit(dialog._search.text)
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	var selection := EditorInterface.get_selection().get_selected_nodes()
	_check(root != null and root.scene_file_path == DERIVED and editor._selection == Vector2i(2, -2)
		and selection.size() == 1 and selection[0] == root.get_node_or_null("Props/SupplyCrate"),
		"Submitting a search opens the matching cell and selects its inherited object")

	editor._find_world_instances()
	dialog._search.text = "storage marker3d"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	result = dialog._results.get_root().get_first_child()
	_check(dialog._results.get_root().get_child_count() == 1 and result.get_text(1) == "GateArrival"
		and result.get_text(2) == "Marker3D", "A built-in 3D type finds the authored arrival marker")
	dialog._search.text = "storage npcspawnpoint"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	result = dialog._results.get_root().get_first_child()
	_check(dialog._results.get_root().get_child_count() == 1 and result.get_text(1) == "NightWatch"
		and result.get_text(2) == "NPCSpawnPoint", "An inherited authored node is searchable by its script class")
	dialog._search.text_submitted.emit(dialog._search.text)
	await _frames()
	var spawner := root.get_node_or_null("NightWatch")
	selection = EditorInterface.get_selection().get_selected_nodes()
	_check(spawner != null and selection.size() == 1 and selection[0] == spawner,
		"Locating an authored node selects it in the cell scene")

	const OTHER_ASSET := "res://search_other/world_search_asset.tscn"
	const OTHER_CELL := "res://world_search_other_cell.tscn"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OTHER_ASSET.get_base_dir()))
	var duplicate_asset := FileAccess.open(OTHER_ASSET, FileAccess.WRITE)
	duplicate_asset.store_string(scenes[PROP])
	duplicate_asset.close()
	var duplicate_cell := FileAccess.open(OTHER_CELL, FileAccess.WRITE)
	duplicate_cell.store_string(scenes[BASE].replace(PROP, OTHER_ASSET))
	duplicate_cell.close()
	var other_cell := CellDefinition.new()
	other_cell.id = &"other_yard"
	other_cell.grid_position = Vector2i(4, -2)
	other_cell.scene_path = OTHER_CELL
	world.cells.append(other_cell)
	EditorInterface.open_scene_from_path("res://main.tscn")
	await _frames()
	editor.hide()
	var palette = editor._palette
	palette.make_visible()
	await _frames()
	if not palette._paths.has(PROP):
		palette._paths.append(PROP)
	palette._search.text = "world_search_asset"
	palette._filter()
	for index in palette._objects.item_count:
		if palette._objects.get_item_metadata(index) == PROP:
			palette._objects.select(index)
			break
	palette._asset_selected()
	var scope_menu:PopupMenu = palette._find_uses.get_popup()
	_check(not palette._find_uses.disabled and scope_menu.is_item_disabled(0) and not scope_menu.is_item_disabled(1),
		"Find Uses offers world search from the palette without an active cell")
	scope_menu.id_pressed.emit(scope_menu.get_item_id(1))
	await _frames()
	_check(dialog.visible and dialog._source_button.visible and dialog.source_filter == PROP
		and dialog._search.text.is_empty() and dialog._results.get_root().get_child_count() == 3,
		"Across World opens from the palette and excludes another asset with the same filename")
	dialog._search.text = "south"
	dialog._search.text_changed.emit(dialog._search.text)
	dialog.custom_action.emit(&"refresh")
	await _frames()
	_check(dialog._results.get_root().get_child_count() == 1 and dialog.source_filter == PROP and dialog._search.text == "south",
		"Refreshing preserves the asset and text filters together")
	dialog._search.text = "supply"
	dialog._search.text_changed.emit(dialog._search.text)
	await _frames()
	var south_result:TreeItem = dialog._results.get_root().get_child(1)
	south_result.select(0)
	dialog.custom_action.emit(&"locate")
	await _frames()
	for button:Button in editor._world_actions:
		if button.text == "Find in World…":
			button.pressed.emit()
			break
	await _frames()
	var restored:TreeItem = dialog._results.get_selected()
	_check(dialog.visible and dialog.source_filter == PROP and dialog._search.text == "supply"
		and restored != null and restored.get_text(0).begins_with("south_yard"),
		"Reopening from the toolbar restores the exact asset filter and highlighted shared-scene result")
	dialog.custom_action.emit(&"refresh")
	await _frames()
	restored = dialog._results.get_selected()
	_check(restored != null and restored.get_text(0).begins_with("south_yard"),
		"Refreshing an open search keeps the highlighted result")
	world.cells[1].scene_path = ""
	dialog.custom_action.emit(&"refresh")
	await _frames()
	restored = dialog._results.get_selected()
	_check(restored != null and restored.get_text(0).begins_with("north_yard"),
		"Removing a result falls back to the first remaining match")
	world.cells[1].scene_path = BASE
	dialog.custom_action.emit(&"refresh")
	await _frames()
	dialog._search.clear()
	dialog._source_button.pressed.emit()
	await _frames()
	_check(not dialog._source_button.visible and dialog._results.get_root().get_child_count() == 16,
		"Clearing the exact asset filter restores other assets and authored 3D nodes")
	dialog._search.text = "night"
	editor._edit_world(null)
	_check(not dialog.visible and palette._find_uses.disabled and dialog._search.text.is_empty()
		and dialog.source_filter.is_empty(), "Closing the world clears the search and palette context")


func _check_world_layout_recovery() -> void:
	const WORLD := "res://world_layout_recovery_qa.tres"
	const COPY := "res://world_layout_recovered_copy_qa.tres"
	var editor = EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false)
	var world := WorldspaceDefinition.new()
	world.id = &"recovery_fixture"
	world.take_over_path(WORLD)
	editor.LayoutDraft.remove(WORLD)
	var saved := ResourceSaver.save(world, WORLD) == OK
	editor._edit_world(world)
	var cell := CellDefinition.new()
	cell.id = &"recovered_road"
	cell.grid_position = Vector2i(9, -4)
	cell.scene_path = "res://main.tscn"
	var cells:Array[CellDefinition] = [cell]
	editor._commit("Test Recovery", cells, cell.id, cell.grid_position)
	var host := DoorArrivalHost.new()
	host.scene_path = "res://main.tscn"
	host.streamer_path = ^"District/Streamer"
	host.transform.origin = Vector3(3, 5, 8)
	editor.set_door_arrival_host(world, host)
	await get_tree().create_timer(0.5).timeout
	var captured := FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD))
	editor._persist_layout_draft()
	var disk := ResourceLoader.load(WORLD, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	var draft:Dictionary = editor.LayoutDraft.read(WORLD)
	_check(saved and captured and disk != null and disk.cells.is_empty() and disk.door_arrival_host == null
		and draft.get("base_hash") == FileAccess.get_sha256(WORLD),
		"Layout recovery writes a replaceable local draft without touching the saved world")
	disk.take_over_path(WORLD)
	editor._edit_world(disk)
	await _frames()
	_check(editor._draft_dialog.visible and not editor._draft_dialog.get_ok_button().disabled,
		"Reopening the world offers a compatible local draft")
	editor._draft_dialog.get_ok_button().pressed.emit()
	var restored := disk.get_cell(cell.grid_position)
	_check(restored != null and restored.id == cell.id and restored.scene_path == cell.scene_path
		and disk.entry_cell == cell.id and editor._selection == cell.grid_position and disk.door_arrival_host != null
		and disk.door_arrival_host.streamer_path == host.streamer_path and disk.door_arrival_host.transform == host.transform,
		"Recovering restores the cell, entry, editor selection, and arrival host")
	var manager:EditorUndoRedoManager = editor.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(disk))
	_check(history != null and history.undo() and disk.cells.is_empty() and disk.door_arrival_host == null
		and history.redo() and disk.get_cell(cell.grid_position) == restored,
		"One undo and redo replay the recovered layout")
	disk.cell_size = 192.0
	disk.active_radius = 2
	disk.preload_radius = 3
	disk.actor_fade_distance = 160.0
	_check(editor._save() and not FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"Saving the recovered world clears the local draft")
	var moved := restored.duplicate() as CellDefinition
	moved.grid_position += Vector2i.RIGHT
	var moved_cells:Array[CellDefinition] = [moved]
	editor._commit("Test Moving Recovered Cell", moved_cells, moved.id, moved.grid_position)
	editor.set_door_arrival_host(disk, null)
	editor._persist_layout_draft()
	var changed := ResourceLoader.load(WORLD, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	changed.id = &"external_world_update"
	changed.cell_size = 512.0
	changed.active_radius = 4
	ResourceSaver.save(changed, WORLD)
	changed.take_over_path(WORLD)
	editor._edit_world(changed)
	await _frames()
	_check(editor._draft_dialog.visible and editor._draft_dialog.get_ok_button().disabled and editor._copy_draft_button.visible
		and changed.get_cell(cell.grid_position) != null and FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"An external save blocks direct recovery and offers a separate world copy")
	var unchanged := FileAccess.get_sha256(WORLD)
	editor._save_layout_draft_copy(WORLD, changed, editor._draft)
	_check(editor.world == changed and editor._draft_dialog.visible and FileAccess.get_sha256(WORLD) == unchanged,
		"Exporting a draft rejects an existing destination without changing the saved world")
	if FileAccess.file_exists(COPY):
		DirAccess.remove_absolute(COPY)
	editor._copy_draft_button.pressed.emit()
	var picker := editor._draft_dialog.get_child(-1) as EditorFileDialog
	if picker:
		picker.file_selected.emit(COPY)
		picker.hide()
		picker.queue_free()
	var copy := ResourceLoader.load(COPY, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	_check(copy != null and copy.id == &"world_layout_recovered_copy_qa" and copy.entry_cell == moved.id
		and copy.get_cell(moved.grid_position) != null and copy.get_cell(cell.grid_position) == null
		and copy.cell_size == 192.0 and copy.active_radius == 2 and copy.preload_radius == 3
		and copy.actor_fade_distance == 160.0 and copy.door_arrival_host == null
		and editor.world.id == copy.id and editor._selection == moved.grid_position,
		"The new world opens with the draft layout and its captured scale and streaming settings")
	_check(FileAccess.get_sha256(WORLD) == unchanged and FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD))
		and changed.get_cell(cell.grid_position) != null and changed.door_arrival_host != null,
		"Saving a separate world keeps the original world and its recovery draft")
	editor._edit_world(changed)
	await _frames()
	editor._draft_dialog.custom_action.emit(&"discard")
	_check(not editor._draft_dialog.visible and not FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"Discard Draft removes the inactive recovery file")
	editor._select(cell.grid_position)
	editor._remove_cell()
	editor._persist_layout_draft()
	editor._switch_world(editor._edit_world.bind(null))
	editor._save_before_switch.custom_action.emit(&"leave")
	_check(editor.world == null and changed.get_cell(cell.grid_position) != null
		and not FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"Continuing without saving clears the draft and restores the cached resource")


func _check_world_save_conflict() -> void:
	const WORLD := "res://world_save_conflict_qa.tres"
	const MOVED := "res://world_save_conflict_moved_qa.tres"
	var editor = EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false)
	var live := WorldspaceDefinition.new()
	live.id = &"open_world"
	live.take_over_path(WORLD)
	editor.LayoutDraft.remove(WORLD)
	ResourceSaver.save(live, WORLD)
	editor._edit_world(live)
	var cell := CellDefinition.new()
	cell.id = &"unsaved_cell"
	cell.grid_position = Vector2i(6, -1)
	cell.scene_path = "res://main.tscn"
	var cells:Array[CellDefinition] = [cell]
	editor._commit("Test Save Conflict", cells, cell.id, cell.grid_position)
	var external := WorldspaceDefinition.new()
	external.id = &"other_authors_world"
	external.cell_size = 384.0
	ResourceSaver.save(external, WORLD)
	var disk_hash := FileAccess.get_sha256(WORLD)
	editor._save_from_toolbar()
	var draft:Dictionary = editor.LayoutDraft.read(WORLD)
	_check(editor._save_conflict.visible and not editor._save_conflict.get_ok_button().disabled
		and FileAccess.get_sha256(WORLD) == disk_hash and live.get_cell(cell.grid_position) == cell
		and draft.get("entry") == cell.id and draft.get("base_hash") != disk_hash,
		"Saving after an external edit preserves both the disk and the active layout")
	editor._save_conflict.hide()
	_check(editor._preview_request() == null and editor._save_conflict.visible
		and FileAccess.get_sha256(WORLD) == disk_hash,
		"Outdoor preview cannot overwrite a changed world file")
	editor._save_conflict.hide()
	editor._switch_world(editor._edit_world.bind(null))
	editor._save_before_switch.get_ok_button().pressed.emit()
	_check(editor.world == live and not editor._save_before_switch.visible and editor._save_conflict.visible,
		"Save and Continue keeps the current world and opens the conflict dialog")
	editor._save_conflict.get_ok_button().pressed.emit()
	await _frames()
	_check(editor.world != live and editor.world.id == external.id and editor.world.cell_size == 384.0
		and editor._selection == cell.grid_position and editor._draft_dialog.visible
		and editor._copy_draft_button.visible and FileAccess.get_sha256(WORLD) == disk_hash,
		"Opening the saved world bypasses the cache and offers the local draft")
	editor._draft_dialog.custom_action.emit(&"discard")
	editor._commit("Test Missing World", cells, cell.id, cell.grid_position)
	var moved := DirAccess.rename_absolute(WORLD, MOVED) == OK
	_check(moved and not editor._save() and editor._save_conflict.visible
		and editor._save_conflict.get_ok_button().disabled and not FileAccess.file_exists(WORLD)
		and FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"Saving after an external rename keeps a draft and avoids recreating the original file")
	DirAccess.rename_absolute(MOVED, WORLD)
	editor._save_conflict.hide()
	var saved:bool = editor._save()
	var restored := ResourceLoader.load(WORLD, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	_check(saved and restored != null and restored.get_cell(cell.grid_position) != null
		and not FileAccess.file_exists(editor.LayoutDraft.path_for(WORLD)),
		"Restoring the original file allows the save and clears its draft")
	editor._edit_world(null)


func _check_project_loot_audit() -> void:
	const CELL := "res://audit_loot_cell_qa.tscn"
	const WORLD := "res://audit_loot_layout_qa.tres"
	var root := Node3D.new()
	root.name = &"LootAudit"
	var table := SKLootTable.new()
	_add_audit_node(root, root, table, &"Drops")
	_add_audit_node(root, root, SKLootTable.new(), &"EmptyTable")
	_add_audit_node(root, table, SKLTItem.new(), &"Unassigned")
	var invalid := SKLTItemEntry.new()
	invalid.item = load("res://main.tscn") as PackedScene
	_add_audit_node(root, table, invalid, &"BadEntity")
	var valid_scene := load("res://spawn_fixture_scout.tscn") as PackedScene
	var chance := SKLTItemChance.new()
	chance.item = valid_scene
	chance.chance = 1.5
	_add_audit_node(root, table, chance, &"BadChance")
	var pool := SKLTWeightedPool.new()
	pool.picks = 0
	_add_audit_node(root, table, pool, &"DisabledPool")
	var weight := SKLTWeightedItem.new()
	weight.data = valid_scene
	weight.weight = -3.0
	_add_audit_node(root, pool, weight, &"BadWeight")
	var broken := SKLTOnCondition.new()
	broken.condition = "1 +"
	_add_audit_node(root, table, broken, &"BadCondition")
	_add_audit_node(root, broken, Node.new(), &"WrongFirstChild")
	var valid := SKLTOnCondition.new()
	valid.condition = "randf() < 1.0"
	_add_audit_node(root, table, valid, &"GoodCondition")
	var nested := SKLootTable.new()
	_add_audit_node(root, valid, nested, &"Nested")
	var entry := SKLTItem.new()
	entry.data = valid_scene
	_add_audit_node(root, nested, entry, &"ValidItem")
	_add_audit_node(root, table, SKLTCurrency.new(), &"UnnamedCurrency")
	var packed := PackedScene.new()
	var saved := packed.pack(root) == OK and ResourceSaver.save(packed, CELL) == OK
	root.free()
	var layout := WorldspaceDefinition.new()
	layout.id = &"loot_audit_qa"
	var cell := CellDefinition.new()
	cell.id = &"loot"
	cell.scene_path = CELL
	layout.cells = [cell]
	saved = saved and ResourceSaver.save(layout, WORLD) == OK
	var browser := EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	var audit:AcceptDialog = browser._world_audit
	audit._search.clear()
	audit._type_filter.select(0)
	audit.open_audit()
	audit.start(PackedStringArray([WORLD]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	var results:Tree = audit._results
	var item := results.get_root().get_first_child()
	var issues := PackedStringArray()
	while item:
		var details:Dictionary = item.get_metadata(0)
		if details.path == CELL:
			issues.append("%s|%s" % [details.node_path, item.get_text(2)])
		item = item.get_next()
	_check(saved and "Drops/Unassigned|Missing loot item" in issues and "Drops/BadEntity|Invalid loot item" in issues,
		"The loot audit checks assignments without instantiating item scenes")
	_check("Drops/BadChance|Invalid loot chance" in issues and "Drops/DisabledPool/BadWeight|Invalid loot weight" in issues
		and "Drops/DisabledPool|Weighted pool cannot select an item" in issues and "Drops/DisabledPool|Invalid weighted pick count" in issues,
		"The loot audit flags unusable weights, chances, and pick counts")
	_check("EmptyTable|Empty loot table" in issues and "Drops/BadCondition|Missing nested loot table" in issues
		and "Drops/BadCondition|Invalid loot condition" in issues and "Drops/UnnamedCurrency|Missing currency ID" in issues,
		"The loot audit checks table structure, currency IDs, and conditional syntax")
	_check(issues.size() == 10, "Valid nested loot and inherited entity templates pass the report")
	audit._search.text = "Unassigned Missing"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(audit._matches == 1 and audit._open.text == "Locate Loot Node", "Loot findings can be filtered by source node")
	audit._open.pressed.emit()
	await _frames()
	root = EditorInterface.get_edited_scene_root()
	_check(root != null and root.scene_file_path == CELL and EditorInterface.get_selection().get_selected_nodes().has(root.get_node("Drops/Unassigned")),
		"Locate Loot Node opens and selects the audited entry")


func _add_audit_node(root:Node, parent:Node, child:Node, node_name:StringName) -> void:
	child.name = node_name
	parent.add_child(child)
	child.owner = root


func _check_project_spawn_audit() -> void:
	const CELL := "res://audit_spawn_cell_qa.tscn"
	const WORLD := "res://audit_spawn_layout_qa.tres"
	var fixture := Node3D.new()
	fixture.name = &"SpawnAudit"
	var inherited := load("res://spawn_fixture_scout.tscn") as PackedScene
	var wrong := load("res://main.tscn") as PackedScene
	_add_audit_spawn(fixture, &"EmptyPost", &"patrol")
	_add_audit_spawn(fixture, &"WrongPost", &"", wrong)
	_add_audit_spawn(fixture, &"DisabledPost", &"patrol", inherited, 0.0)
	_add_audit_spawn(fixture, &"OverRangePost", &"", inherited, 1.5)
	_add_audit_spawn(fixture, &"GoodPost", &"", inherited)
	var packed := PackedScene.new()
	var saved := packed.pack(fixture) == OK and ResourceSaver.save(packed, CELL) == OK
	fixture.free()
	var layout := WorldspaceDefinition.new()
	layout.id = &"spawn_audit_qa"
	for x in 2:
		var cell := CellDefinition.new()
		cell.id = StringName("patrol_cell_%d" % x)
		cell.grid_position = Vector2i(x, 0)
		cell.scene_path = CELL
		layout.cells.append(cell)
	saved = saved and ResourceSaver.save(layout, WORLD) == OK
	var browser := EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	var audit:AcceptDialog = browser._world_audit
	audit._search.clear()
	audit._type_filter.select(0)
	audit.open_audit()
	audit.start(PackedStringArray([WORLD]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	var results:Tree = audit._results
	var item := results.get_root().get_first_child()
	var issues := PackedStringArray()
	while item:
		var details:Dictionary = item.get_metadata(0)
		if details.path == CELL:
			issues.append("%s|%s" % [details.node_path, item.get_text(2)])
		item = item.get_next()
	_check(saved and "EmptyPost|Spawn point without templates" in issues and "WrongPost|Invalid spawn template" in issues,
		"Audit Worlds reports empty spawn points and non-entity templates")
	_check("DisabledPost|Spawn point cannot select a template" in issues and "OverRangePost|Invalid spawn chance" in issues,
		"Audit Worlds reports zero and out-of-range selection chances")
	_check("EmptyPost|Duplicate spawn persistence ID" in issues and "DisabledPost|Duplicate spawn persistence ID" in issues,
		"Both owners of a duplicate persistence ID appear in the report")
	_check(issues.size() == 6, "An inherited valid entity passes and shared cells report each source issue once")
	audit._search.text = "WrongPost Invalid"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(audit._matches == 1 and audit._open.text == "Locate Spawn Point", "The audit filters spawn issues by node and issue")
	audit._open.pressed.emit()
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	_check(root != null and root.scene_file_path == CELL and EditorInterface.get_selection().get_selected_nodes().has(root.get_node("WrongPost")),
		"Locate Spawn Point opens and selects the problem node")


func _add_audit_spawn(root:Node, node_name:StringName, id:StringName, scene:PackedScene = null, chance:float = 1.0) -> void:
	var point := NPCSpawnPoint.new()
	point.name = node_name
	point.mode = 2
	point.persistence_id = id
	if scene:
		var option := NPCTemplateOption.new()
		option.template = scene
		option.chance = chance
		point.templates = [option]
	root.add_child(point)
	point.owner = root


func _check_project_door_audit() -> void:
	const PORTAL := "res://worlds/audit_portal_qa.tscn"
	const CELL := "res://door_audit_cell_qa.tscn"
	const LAYOUT := "res://door_audit_layout_qa.tres"
	const HOST := "res://worlds/audit_stream_host_qa.tscn"
	var base := EditorInterface.get_base_control()
	var browser := base.find_child("SkelerealmsContentBrowser", true, false)
	var portal := FileAccess.open(PORTAL, FileAccess.WRITE)
	portal.store_string("""[gd_scene format=3]

[ext_resource type="PackedScene" path="res://door_audit_cell_qa.tscn" id="1"]
[ext_resource type="Script" path="res://addons/skelerealms/scripts/instance_data/door_instance.gd" id="2"]

[sub_resource type="Resource" id="valid"]
script = ExtResource("2")
world = &"storeroom"

[sub_resource type="Resource" id="unknown"]
script = ExtResource("2")
world = &"unknown_world_qa"

[sub_resource type="Resource" id="ambiguous"]
script = ExtResource("2")
world = &"workshop"

[sub_resource type="Resource" id="streamed"]
script = ExtResource("2")
world = &"audit_stream_host_qa"
position = Vector3(248, 0, 328)

[sub_resource type="Resource" id="vacated"]
script = ExtResource("2")
world = &"audit_stream_host_qa"
position = Vector3(248, 0, 728)

[sub_resource type="Resource" id="interior"]
script = ExtResource("2")
world = &"audit_stream_host_qa"
position = Vector3(248, 0, -568)

[node name="AuditPortal" type="Node3D"]

[node name="CorrectGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("valid")

[node name="UnknownGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("unknown")

[node name="AmbiguousGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("ambiguous")

[node name="MissingGate" parent="." instance=ExtResource("1")]

[node name="StreamGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("streamed")

[node name="VacatedGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("vacated")

[node name="InteriorGate" parent="." instance=ExtResource("1")]
destination_instance = SubResource("interior")
""")
	portal.close()
	var host_scene := FileAccess.open(HOST, FileAccess.WRITE)
	host_scene.store_string("[gd_scene format=3]\n\n[node name=\"StreamHost\" type=\"Node3D\"]\n")
	host_scene.close()
	var cell_scene := FileAccess.open(CELL, FileAccess.WRITE)
	cell_scene.store_string("""[gd_scene format=3]

[ext_resource type="Script" path="res://addons/skelerealms/scripts/world_objects/door.gd" id="1"]

[node name="CellGate" type="Node3D"]
script = ExtResource("1")
""")
	cell_scene.close()
	var layout := WorldspaceDefinition.new()
	layout.id = &"door_audit_layout_qa"
	layout.door_arrival_host = DoorArrivalHost.new()
	layout.door_arrival_host.scene_path = HOST
	layout.door_arrival_host.transform = Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3.ONE * 2.0), Vector3(120, 0, 200))
	for i in [-1, 0, 1]:
		var cell := CellDefinition.new()
		cell.id = StringName("cell_%d" % i)
		cell.grid_position = Vector2i(i, 0)
		cell.scene_path = CELL
		cell.interior = i == 1
		layout.cells.append(cell)
	var saved := ResourceSaver.save(layout, LAYOUT) == OK
	var audit:AcceptDialog = browser._world_audit
	audit._search.clear()
	audit._type_filter.select(0)
	audit.open_audit()
	audit.start(PackedStringArray([LAYOUT]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	var results:Tree = audit._results
	var item := results.get_root().get_first_child()
	var portal_issues:Dictionary[String, String] = {}
	var cell_rows := 0
	var unknown:TreeItem
	var vacated:TreeItem
	while item:
		var issue:Dictionary = item.get_metadata(0)
		if issue.path == PORTAL:
			portal_issues[issue.node_path] = item.get_text(2)
			if issue.node_path == "UnknownGate":
				unknown = item
			if issue.node_path == "VacatedGate":
				vacated = item
		if issue.path == CELL and issue.node_path == ".":
			cell_rows += 1
		item = item.get_next()
	_check(saved and portal_issues.get("UnknownGate") == "Unknown door world ID"
		and portal_issues.get("AmbiguousGate") == "Ambiguous door world ID",
		"Audit Worlds reports missing and ambiguous runtime IDs on instanced doors")
	_check(portal_issues.get("MissingGate") == "Door without destination" and not portal_issues.has("CorrectGate"),
		"Saved instance overrides resolve the correct destination instead of the base defaults")
	_check(cell_rows == 1, "Audit Worlds checks a shared exterior scene once and includes root doors")
	_check(not portal_issues.has("StreamGate") and portal_issues.get("VacatedGate") == "Door arrival outside streamed cells"
		and vacated != null and vacated.get_tooltip_text(2).contains("cell (-2, 0)"),
		"The audit projects world poses through the saved rotated and scaled host and flags a vacated cell")
	_check(portal_issues.get("InteriorGate") == "Door arrival outside streamed cells",
		"Interior cells do not count as streamed door destinations")
	audit._search.text = "UnknownGate unknown_world_qa"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(unknown != null and unknown.visible and audit._matches == 1 and audit._open.text == "Locate Door",
		"The report finds door paths and target IDs together")
	audit._open.pressed.emit()
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	_check(root != null and root.scene_file_path == PORTAL and EditorInterface.get_selection().get_selected_nodes().has(root.get_node("UnknownGate")),
		"Locate Door opens its source scene and selects the authored instance")
	var world_editor = base.find_child("SkelerealmsWorldEditor", true, false)
	world_editor._edit_world(null)
	audit._search.text = "vacatedgate -2,0"
	audit.open_audit()
	audit.start(PackedStringArray([LAYOUT]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	_check(audit._matches == 1 and audit._alternate_open.visible and audit._alternate_open.text == "Locate Arrival Cell"
		and audit._open.text == "Locate Door", "An arrival issue is searchable by coordinates and offers both locations")
	audit._search.text = "audit_portal_qa"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	audit._alternate_open.pressed.emit()
	await _frames()
	_check(not audit.visible and world_editor.world != null and world_editor.world.resource_path == LAYOUT
		and world_editor._selection == Vector2i(-2, 0) and world_editor.world.get_cell(Vector2i(-2, 0)) == null,
		"Locate Arrival Cell opens the saved layout and focuses the empty destination square")
	audit.open_audit()
	audit.start(PackedStringArray([LAYOUT]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	var restored:TreeItem = audit._results.get_selected()
	_check(audit._matches > 1 and restored != null and restored != audit._first_match
		and restored.get_metadata(0).node_path == "VacatedGate",
		"Returning to a report with multiple visible findings restores the previously selected row")
	audit._prepare_scan()
	audit.start(PackedStringArray([LAYOUT]))
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	restored = audit._results.get_selected()
	_check(restored != null and restored.get_metadata(0).node_path == "VacatedGate",
		"Refreshing a visible report restores a finding that still exists")
	audit._open.pressed.emit()
	await _frames()
	root = EditorInterface.get_edited_scene_root()
	_check(root != null and root.scene_file_path == PORTAL and EditorInterface.get_selection().get_selected_nodes().has(root.get_node("VacatedGate")),
		"Reopening the filtered report lets Locate Door return to the affected source")
	audit.open_audit()
	audit.start(PackedStringArray())
	for frame in 600:
		if not audit.is_processing():
			break
		await get_tree().process_frame
	restored = audit._results.get_selected()
	_check(restored != null and restored == audit._first_match and restored.get_metadata(0).node_path != "VacatedGate",
		"A finding that no longer exists falls back to another visible result")
	audit.hide()


func _check_project_world_audit() -> void:
	var base := EditorInterface.get_base_control()
	var browser = base.find_child("SkelerealmsContentBrowser", true, false)
	var editor = base.find_child("SkelerealmsWorldEditor", true, false)
	var cell_path := "res://audit-fixture-cell.tres"
	var exterior := CellDefinition.new()
	exterior.id = &"quarry_road"
	exterior.grid_position = Vector2i(-7, 12)
	exterior.scene_path = "res://audit-fixture-missing.tscn"
	ResourceSaver.save(exterior, cell_path)
	var broken := WorldspaceDefinition.new()
	broken.id = &"ridge_audit"
	broken.cells = [ResourceLoader.load(cell_path) as CellDefinition]
	var broken_path := "res://audit-fixture-ridge.tres"
	ResourceSaver.save(broken, broken_path)
	var duplicate := WorldspaceDefinition.new()
	duplicate.id = broken.id
	var duplicate_path := "res://audit-fixture-ridge-copy.res"
	ResourceSaver.save(duplicate, duplicate_path)
	var live := ResourceLoader.load(broken_path) as WorldspaceDefinition
	live.cells[0].scene_path = "res://editor-fixture-cell.tscn"
	var filesystem := EditorInterface.get_resource_filesystem()
	for path in [cell_path, broken_path, duplicate_path]:
		filesystem.update_file(path)
	browser.get_parent().reveal(browser)
	browser.invalidate()
	browser._open_world_audit()
	var audit:AcceptDialog = browser._world_audit
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	var results:Tree = audit._results
	var selected:TreeItem
	var duplicate_paths := PackedStringArray()
	var item := results.get_root().get_first_child()
	while item:
		var issue:Dictionary = item.get_metadata(0)
		if issue.path == broken_path and issue.coords == exterior.grid_position and issue.detail.contains("audit-fixture-missing"):
			selected = item
		if item.get_text(2) == "Duplicate worldspace ID" and issue.detail.contains("ridge_audit") and item.get_text(3) == issue.path.trim_prefix("res://"):
			duplicate_paths.append(issue.path)
		item = item.get_next()
	_check(selected != null and live.cells[0].scene_path == "res://editor-fixture-cell.tscn",
		"Audit Worlds reads saved external cell data without changing its open editor copy")
	_check(duplicate_paths.size() == 2 and broken_path in duplicate_paths and duplicate_path in duplicate_paths,
		"Audit Worlds reports each saved text or binary worldspace sharing a duplicate ID")
	audit._search.text = "RIDGE_AUDIT -7,12"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(audit._matches == 1 and selected != null and selected.visible and audit._summary.text.ends_with("1 shown"),
		"Audit Worlds searches across world IDs and signed cell coordinates")
	audit._search.text = "ridge_audit"
	var types:OptionButton = audit._type_filter
	for index in types.item_count:
		if types.get_item_text(index) == "Duplicate worldspace ID":
			types.select(index)
			types.item_selected.emit(index)
			break
	await _frames()
	_check(audit._matches == 2 and selected != null and not selected.visible and audit._open.text == "Open World",
		"An issue filter combines with search and replaces a selection hidden by the filter")
	audit._search.text = "unmatched_fixture_query"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(audit._matches == 0 and audit._open.disabled and audit._details.text.is_empty(),
		"A filter with no results clears the details and disables navigation")
	audit._search.text = ""
	types.select(0)
	types.item_selected.emit(0)
	await _frames()
	_check(audit._matches == results.get_root().get_child_count() and selected != null and selected.visible,
		"Clearing filters restores the existing report without scanning again")
	audit._search.text = "ridge_audit"
	for index in types.item_count:
		if types.get_item_text(index) == "Missing scene file":
			types.select(index)
			types.item_selected.emit(index)
			break
	await _frames()
	if selected:
		selected.select(0)
		results.item_selected.emit()
	_check(selected != null and audit._open.text == "Locate Cell" and audit._details.text.contains(broken_path),
		"Audit Worlds shows the full saved source and offers cell navigation")
	if selected:
		audit._open.pressed.emit()
	else:
		audit.hide()
	await _frames()
	_check(not audit.visible and editor.world == live and editor._selection == exterior.grid_position,
		"Locate Cell opens the live worldspace in the World Editor and selects the flagged square")
	browser._open_world_audit()
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	_check(audit._search.text == "ridge_audit" and types.get_item_text(types.selected) == "Missing scene file"
		and audit._matches == 1 and not audit._refresh.disabled, "Reopening Audit Worlds keeps filters after visiting a cell")
	var before_refresh := results.get_root().get_child_count()
	var fixed := ResourceSaver.save(live.cells[0], cell_path) == OK
	audit._refresh.pressed.emit()
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	_check(fixed and audit.visible and not audit._refresh.disabled and results.get_root().get_child_count() == before_refresh - 1,
		"Refresh Report rechecks saved fixes without closing the dialog")
	_check(audit._search.text == "ridge_audit" and types.get_item_text(types.selected) == "Missing scene file"
		and audit._matches == 0 and audit._open.disabled,
		"Refresh keeps a selected issue filter even after all its matches are fixed")
	audit.hide()
	audit.open_audit()
	audit.start(PackedStringArray([broken_path]))
	audit._begin_world(broken_path)
	var scanning:bool = audit._active != null and audit.is_processing()
	audit.hide()
	_check(scanning and not audit.is_processing() and audit._active == null,
		"Closing Audit Worlds stops the scan and releases the in-progress worldspace")


func _check_record_picker() -> void:
	var browser = EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	var condition := DialogueChoiceCondition.new()
	condition.type = "quest_status"
	var choice := DialogueChoice.new()
	choice.conditions = [condition]
	var dialogue_editor := preload("res://addons/skelerealms/tools/dialogue_editor.gd").new()
	var choice_row := dialogue_editor._build_choice_row(DialogueNode.new(), choice, 0)
	for button in choice_row.find_children("*", "Button", true, false):
		if button.text == "Inspect Choice":
			button.pressed.emit()
			break
	await _frames()
	_check(EditorInterface.get_inspector().get_edited_object() == choice, "A dialogue choice opens its rules in the Inspector")
	choice_row.free()
	dialogue_editor.free()
	EditorInterface.inspect_object(condition)
	await _frames()
	var picker:EditorProperty
	for property in EditorInterface.get_inspector().find_children("*", "EditorProperty", true, false):
		if property.get_edited_property() == &"quest_id" and property.has_method("_open_picker"):
			picker = property
			break
	_check(picker != null, "The Inspector installs a record picker on a quest ID")
	if not picker:
		return
	browser.invalidate()
	picker._browse.pressed.emit()
	_check(browser.is_processing() and picker._popup.visible, "The record picker requests indexing without opening the Content Browser")
	for frame in 600:
		if not browser.is_indexing():
			break
		await get_tree().process_frame
	picker._filter.text = "catalog-fixture-quest"
	picker._filter.text_changed.emit(picker._filter.text)
	var results:Tree = picker._results
	var selected := results.get_selected()
	_check(results.get_root().get_child_count() == 1 and selected != null
		and selected.get_text(1) == "quest_catalog" and picker._summary.text.contains("share this ID"),
		"The picker filters by filename within the correct record type and warns about shared IDs")
	picker._popup.get_ok_button().pressed.emit()
	_check(condition.quest_id == &"quest_catalog", "Choosing a catalog result writes its ID through the Inspector")
	var manager := EditorInterface.get_editor_undo_redo()
	var history := manager.get_history_undo_redo(manager.get_object_history_id(condition))
	var restored := history != null and history.undo() and condition.quest_id == &""
	_check(restored and history.redo() and condition.quest_id == &"quest_catalog", "Picker changes support native Inspector undo and redo")
	picker._field.text = "external_quest"
	picker._field.text_submitted.emit("external_quest")
	_check(condition.quest_id == &"external_quest", "The Inspector accepts an ID supplied by an external content pack")
	picker._browse.pressed.emit()
	picker._popup.get_cancel_button().pressed.emit()
	_check(condition.quest_id == &"external_quest", "Canceling the picker preserves the authored ID")
