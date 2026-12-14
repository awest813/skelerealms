@tool
extends EditorPlugin


const DoorJumpPlugin = preload("res://addons/skelerealms/tools/door_connect.gd")
const WorldEntityPlugin = preload("res://addons/skelerealms/tools/world_entity_plugin.gd")
const PointGizmo = preload("res://addons/skelerealms/tools/point_gizmo.gd")
const ScheduleEditorPlugin = preload("res://addons/skelerealms/tools/schedule_editor_plugin.gd")
const ConfigSyncPlugin = preload("res://addons/skelerealms/tools/config_sync_plugin.gd")
const EditInWorldButton = preload("res://addons/skelerealms/tools/edit_button.gd")
const QuestEditorPlugin = preload("res://addons/skelerealms/tools/quest_editor_plugin.gd")
const QuestEditor = preload("res://addons/skelerealms/tools/quest_editor.gd")
const DialogueEditorPlugin = preload("res://addons/skelerealms/tools/dialogue_editor_plugin.gd")
const DialogueEditor = preload("res://addons/skelerealms/tools/dialogue_editor.gd")
const CovenMatrixPlugin = preload("res://addons/skelerealms/tools/coven_matrix_plugin.gd")
const CovenMatrix = preload("res://addons/skelerealms/tools/coven_matrix.gd")
const WorldEditor = preload("res://addons/skelerealms/tools/world_editor.gd")
const WorldEditorPlugin = preload("res://addons/skelerealms/tools/world_editor_plugin.gd")
const WorldObjects = preload("res://addons/skelerealms/tools/world_editor_palette.gd")
const AuthoringWorkspace = preload("res://addons/skelerealms/tools/authoring_workspace.gd")
const ContentBrowser = preload("res://addons/skelerealms/tools/content_browser.gd")
const RecordIdInspector = preload("res://addons/skelerealms/tools/record_id_inspector.gd")
const LootTableInspector = preload("res://addons/skelerealms/tools/loot_table_inspector.gd")
const SpellEffectInspector = preload("res://addons/skelerealms/tools/spell_effect_inspector.gd")
const SpawnPointInspector = preload("res://addons/skelerealms/tools/spawn_point_inspector.gd")
const SaveInspector = preload("res://addons/skelerealms/tools/save_inspector.gd")
const WorldCheckPanel = preload("res://addons/skelerealms/tools/world_check_panel.gd")
const PluginMigrationRegistry = preload("res://addons/skelerealms/scripts/system/plugin_migration_registry.gd")

## Plugin version — keep in sync with plugin.cfg.
const PLUGIN_VERSION := "1.6.0"
const AUTOLOAD_MANIFEST := "res://addons/skelerealms/tools/runtime_autoloads.cfg"
var _autoload_paths:Dictionary = {}

## Container we add the toolbar to
const container = CONTAINER_SPATIAL_EDITOR_MENU
const RAY_LENGTH:float = 500
const SNAP_DISTANCE:float = 0.1

## The active [NetworkEditorUtility].
var utility:NetworkEditorUtility
## Gizmo instance for a [NetworkInstance].
var network_gizmo:NetworkGizmo = NetworkGizmo.new()
## Currently editing network.
var target:Network:
	get:
		return target
	set(val):
		if target == val: # Prevent reinitializing a whole lot. may be redundant.
			return
		if target and target.redraw.is_connected(_redraw_gizmo.bind()):
			# unsubscribe from redraw if we are changing selection
			target.redraw.disconnect(_redraw_gizmo.bind())
		target = val
		if target:
			target.redraw.connect(_redraw_gizmo.bind()) # subscribe to redraw
		_set_toolbar_visibility(not val == null) # set toolbar visibility to true if it isnt null
var _target_node:NetworkInstance


var door_jump_plugin := DoorJumpPlugin.new(self)
var we_plugin := WorldEntityPlugin.new()
var point_gizmo := PointGizmo.new()
var se_plugin := ScheduleEditorPlugin.new()
var cs_plugin := ConfigSyncPlugin.new()
var edit_button := EditInWorldButton.new()
var quest_editor_plugin := QuestEditorPlugin.new()
var dialogue_editor_plugin := DialogueEditorPlugin.new()
var coven_matrix_plugin := CovenMatrixPlugin.new()

var _workspace:AuthoringWorkspace
var se: Control
var _quest_editor:QuestEditor
var _dialogue_editor:DialogueEditor
var _coven_matrix:CovenMatrix
var _save_inspector: Control
var _world_check: Control
var _world_editor:WorldEditor
var _world_editor_plugin := WorldEditorPlugin.new()
var _world_objects:WorldObjects
var _content_browser:ContentBrowser
var _record_id_inspector:RecordIdInspector
var _loot_table_inspector:LootTableInspector
var _spell_effect_inspector:SpellEffectInspector
var _spawn_point_inspector:SpawnPointInspector


func _enter_tree() -> void:
	# Run pending project-level migrations before any other plugin setup so
	# autoloads and inspector plugins see the already-upgraded ProjectSettings.
	_run_plugin_migrations()
	_ensure_project_defaults()
	# gizmos
	add_node_3d_gizmo_plugin(point_gizmo)
	add_inspector_plugin(door_jump_plugin)
	add_inspector_plugin(we_plugin)
	add_inspector_plugin(se_plugin)
	add_inspector_plugin(cs_plugin)
	add_inspector_plugin(quest_editor_plugin)
	add_inspector_plugin(dialogue_editor_plugin)
	add_inspector_plugin(coven_matrix_plugin)
	add_inspector_plugin(_world_editor_plugin)
	# autoload
	_register_autoloads()
	
	_workspace = AuthoringWorkspace.new()
	_workspace.name = "SkelerealmsAuthoringWorkspace"
	_workspace.custom_minimum_size.y = 300
	add_control_to_bottom_panel(_workspace, "Skelerealms")
	_workspace.reveal_requested.connect(func(): make_bottom_panel_item_visible(_workspace))

	_content_browser = ContentBrowser.new()
	_content_browser.open_requested.connect(_open_content_record)
	_workspace.add_page(_content_browser, "Content")

	_world_objects = WorldObjects.new()
	_world_objects.undo = get_undo_redo()
	add_dock(_world_objects)
	main_screen_changed.connect(_clear_placement_on_screen_change)
	_world_editor = WorldEditor.new()
	_world_editor.undo = get_undo_redo()
	_world_editor._palette = _world_objects
	door_jump_plugin.world_editor = _world_editor
	_world_editor_plugin.set_arrival_host = _world_editor.set_door_arrival_host
	_workspace.add_page(_world_editor, "World")
	_world_objects.world_uses_requested.connect(_world_editor.find_asset_uses)
	scene_changed.connect(_world_editor.scene_opened)
	scene_saved.connect(_world_editor.persist_terrain_changes)
	resource_saved.connect(_world_editor.resource_saved)
	_world_editor_plugin.request_open.connect(func(definition:WorldspaceDefinition):
		_world_editor.edit(definition)
		_workspace.reveal(_world_editor)
	)
	_content_browser.world_location_requested.connect(func(definition:WorldspaceDefinition, coords:Variant):
		_workspace.reveal(_world_editor)
		_world_editor.edit(definition, coords)
	)
	_quest_editor = QuestEditor.new()
	_quest_editor.workspace_hosted = true
	_quest_editor.closed.connect(_show_content_browser)
	_workspace.add_page(_quest_editor, "Quests")
	quest_editor_plugin.request_open.connect(func(definition:QuestDefinition):
		_workspace.reveal(_quest_editor)
		_quest_editor.request_open(definition)
	)

	_dialogue_editor = DialogueEditor.new()
	_dialogue_editor.workspace_hosted = true
	_dialogue_editor.closed.connect(_show_content_browser)
	_workspace.add_page(_dialogue_editor, "Dialogue")
	dialogue_editor_plugin.request_open.connect(func(definition:DialogueDefinition):
		_workspace.reveal(_dialogue_editor)
		_dialogue_editor.request_open(definition)
	)

	_coven_matrix = CovenMatrix.new()
	_workspace.add_page(_coven_matrix, "Factions")
	coven_matrix_plugin.request_open.connect(func():
		_coven_matrix.refresh()
		_workspace.reveal(_coven_matrix)
	)

	se = ScheduleEditorPlugin.ScheduleEditor.instantiate()
	se.undo = get_undo_redo()
	_workspace.add_page(se, "Schedules")
	se_plugin.request_open.connect(func(schedule:Schedule):
		se.open_schedule(schedule)
		_workspace.reveal(se)
	)
	# Scene Check: validates the open world scene (placed entities, doors).
	# Added last so the established workspace tab order stays stable.
	_world_check = WorldCheckPanel.new()
	_world_check.plugin = self
	_workspace.add_page(_world_check, "Scene Check")
	scene_changed.connect(_refresh_world_check)
	add_tool_menu_item("Browse Skelerealms Content", _show_content_browser)
	resource_saved.connect(_content_browser.record_saved)
	_record_id_inspector = RecordIdInspector.new()
	_record_id_inspector.browser = _content_browser
	add_inspector_plugin(_record_id_inspector)
	_loot_table_inspector = LootTableInspector.new(get_undo_redo())
	add_inspector_plugin(_loot_table_inspector)
	_spell_effect_inspector = SpellEffectInspector.new()
	add_inspector_plugin(_spell_effect_inspector)
	_spawn_point_inspector = SpawnPointInspector.new(get_undo_redo())
	add_inspector_plugin(_spawn_point_inspector)

	# Save inspector bottom panel
	_save_inspector = SaveInspector.new()
	_save_inspector.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_control_to_bottom_panel(_save_inspector, "Save Inspector")
	
	# Initialize utility
	utility = load("res://addons/skelerealms/scripts/network/Editor/editor_toolbar.tscn").instantiate()
	add_control_to_container(container, utility) # add to spatial toolbar
	_set_toolbar_visibility(false) # hide by default
	# Connect the buttons
	utility.link.connect(_on_link.bind())
	utility.merge.connect(_on_merge.bind())
	utility.remove.connect(_on_remove.bind())
	utility.dissolve.connect(_on_dissolve.bind())
	utility.subdivide.connect(_on_subdivide.bind())
	utility.unlink.connect(_on_unlink.bind())
	utility.change_cost_accepted.connect(_change_cost.bind())

	# Selection
	get_editor_interface()\
		.get_selection()\
		.selection_changed\
		.connect(_selection_changed.bind())
	
	# Gizmo
	network_gizmo._plugin = self
	add_node_3d_gizmo_plugin(network_gizmo)
	
	# Edit button
	add_control_to_container(EditorPlugin.CONTAINER_TOOLBAR, edit_button)


func _show_content_browser() -> void:
	_workspace.reveal(_content_browser)
	_content_browser.focus_search()


func _open_content_record(record:Resource) -> void:
	if record is WorldspaceDefinition:
		_world_editor_plugin.request_open.emit(record)
	elif record is QuestDefinition:
		quest_editor_plugin.request_open.emit(record)
	elif record is DialogueDefinition:
		dialogue_editor_plugin.request_open.emit(record)
	elif record is Perk:
		_content_browser.open_perk_tree(record)
	else:
		EditorInterface.inspect_object(record)


func _register_autoloads() -> void:
	var manifest := ConfigFile.new()
	var status := manifest.load(AUTOLOAD_MANIFEST)
	if status != OK:
		push_error("Could not load Skelerealms autoloads: %s" % error_string(status))
		return
	for singleton_name in manifest.get_section_keys("autoload"):
		var path := String(manifest.get_value("autoload", singleton_name)).trim_prefix("*")
		_autoload_paths[singleton_name] = path
		if not ProjectSettings.has_setting("autoload/" + singleton_name):
			add_autoload_singleton(singleton_name, path)


func _remove_own_autoload(singleton_name:String) -> void:
	var expected:String = "*" + str(_autoload_paths.get(singleton_name, ""))
	if ProjectSettings.get_setting("autoload/" + singleton_name, "") == expected:
		remove_autoload_singleton(singleton_name)


func _refresh_world_check(_root: Node) -> void:
	if is_instance_valid(_world_check):
		_world_check.refresh()


func _exit_tree() -> void:
	# gizmos
	remove_node_3d_gizmo_plugin(point_gizmo)
	remove_inspector_plugin(door_jump_plugin)
	remove_inspector_plugin(we_plugin)
	remove_inspector_plugin(se_plugin)
	remove_inspector_plugin(cs_plugin)
	remove_inspector_plugin(quest_editor_plugin)
	remove_inspector_plugin(dialogue_editor_plugin)
	remove_inspector_plugin(coven_matrix_plugin)
	remove_inspector_plugin(_world_editor_plugin)
	remove_inspector_plugin(_record_id_inspector)
	remove_inspector_plugin(_loot_table_inspector)
	remove_inspector_plugin(_spell_effect_inspector)
	remove_inspector_plugin(_spawn_point_inspector)
	# autoload
	for singleton_name in _autoload_paths:
		_remove_own_autoload(singleton_name)

	remove_control_from_container(container, utility)
	utility.queue_free()
	remove_node_3d_gizmo_plugin(network_gizmo)
	
	scene_changed.disconnect(_world_editor.scene_opened)
	if scene_changed.is_connected(_refresh_world_check):
		scene_changed.disconnect(_refresh_world_check)
	scene_saved.disconnect(_world_editor.persist_terrain_changes)
	resource_saved.disconnect(_world_editor.resource_saved)
	resource_saved.disconnect(_content_browser.record_saved)
	remove_tool_menu_item("Browse Skelerealms Content")
	remove_control_from_bottom_panel(_workspace)
	_workspace.queue_free()
	remove_dock(_world_objects)
	_world_objects.queue_free()

	remove_control_from_bottom_panel(_save_inspector)
	_save_inspector.queue_free()

	remove_control_from_container(EditorPlugin.CONTAINER_TOOLBAR, edit_button)
	edit_button.queue_free()


func _ensure_project_defaults() -> void:
	var defaults := {
		"actor_fade_distance": 100.0,
		"entity_cleanup_timer": 300.0,
		"granular_navigation_sim_distance": 1000.0,
		"savegame_indents": true,
		"seconds_per_minute": 2.0,
		"minutes_per_hour": 31.0,
		"hours_per_day": 15.0,
		"days_per_week": 8,
		"weeks_in_month": 4,
		"months_in_year": 8,
		"worlds_path": "res://worlds",
		"entities_path": "res://entities",
		"covens_path": "res://covens",
		"doors_path": "res://doors",
		"networks_path": "res://networks",
		"config_path": "res://sk_config.res",
		"mods_path": "res://mods",
		"mod_packs_path": "user://mods",
		"capture_mouse_on_start": false,
		"entity_archetypes": PackedStringArray([
			"res://addons/skelerealms/npc_entity_template.tscn",
			"res://addons/skelerealms/item_entity_template.tscn"
		]),
	}
	var changed := false
	for name: String in defaults:
		var key := "skelerealms/" + name
		if not ProjectSettings.has_setting(key):
			ProjectSettings.set_setting(key, defaults[name])
			changed = true
	if changed:
		var status := ProjectSettings.save()
		if status != OK:
			push_error("Could not save Skelerealms defaults: %s" % error_string(status))


func _disable_plugin() -> void:
	# Project configuration belongs to the game; disabling editor tooling must
	# not erase authored settings or reset them when the plugin is re-enabled.
	pass


func _run_plugin_migrations() -> void:
	var registry := PluginMigrationRegistry.new(PLUGIN_VERSION)

	# beta 0.7 → beta 0.8: no project-level schema changes. The stub below
	# exists so future migrations have a reference pattern.
	registry.register("beta 0.7", func() -> void:
		# No-op — Phase 8 (debug overlays) and Phase 9 (architecture docs)
		# did not change ProjectSettings keys or resource schemas.
		pass)

	# beta 0.8 → beta 0.9: Godot 4.4 modernization.
	# No project-level schema changes — typed dictionaries and store_*
	# return-value handling are code-only changes with no effect on
	# ProjectSettings keys or resource schemas.
	registry.register("beta 0.8", func() -> void:
		pass)

	registry.run()


func _handles(object: Object) -> bool:
	return object is NetworkInstance or (object is Node3D and is_instance_valid(_world_objects) and _world_objects.is_placing())


func _selection_changed() -> void:
	# Get selected nodes
	var selections = get_editor_interface()\
							.get_selection()\
							.get_selected_nodes()
	# Skip if no selections 
	if selections.is_empty():
		target = null
		return
	# Set target if network instance
	if selections[0] is NetworkInstance:
		_target_node = selections[0]
		target = selections[0].network
		return
	target = null


func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if is_instance_valid(_world_objects) and _world_objects.forward_placement_input(viewport_camera, event):
		return AFTER_GUI_INPUT_STOP
	# if no utility, pass
	if not utility:
		return AFTER_GUI_INPUT_PASS
	# if no target, pass
	if target == null:
		return AFTER_GUI_INPUT_PASS
	# if not in add mode, pass
	if not utility.add_mode:
		return AFTER_GUI_INPUT_PASS
	# pass if event isn't a mouse button
	if not event is InputEventMouseButton:
		return AFTER_GUI_INPUT_PASS
	# pass if not mouse left click down
	if not (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT or \
		not (event as InputEventMouseButton).pressed:
			return AFTER_GUI_INPUT_PASS
	# If we passed all failure conditions, we block and add point
	_on_add_point(viewport_camera, event)
	return AFTER_GUI_INPUT_STOP


func _clear_placement_on_screen_change(screen:String) -> void:
	if screen != "3D" and is_instance_valid(_world_objects):
		_world_objects.clear_placement_hover()


func _set_toolbar_visibility(state:bool) -> void:
	if utility:
		if state:
			utility.show()
		else:
			utility.hide()


func _on_dissolve() -> void:
	if target and network_gizmo.last_modified:
		# dissolve selected point
		target.dissolve_point(network_gizmo.last_modified)

		network_gizmo.last_modified = null
		network_gizmo.second_last_modified = null


func _on_remove() -> void:
	if target and network_gizmo.last_modified:
		# remove selected point
		target.remove_point(network_gizmo.last_modified)

		network_gizmo.last_modified = null
		network_gizmo.second_last_modified = null


func _on_merge() -> void:
	if target and network_gizmo.last_modified and network_gizmo.second_last_modified:
		# Merge the last two selected points
		target.merge_points(network_gizmo.last_modified, network_gizmo.second_last_modified)

		network_gizmo.last_modified = null
		network_gizmo.second_last_modified = null


func _on_link() -> void:
	if target and network_gizmo.last_modified and network_gizmo.second_last_modified:
		# Add an edge between the two last selected points
		target.add_edge(network_gizmo.last_modified, network_gizmo.second_last_modified)


func _on_subdivide() -> void:
	if target and network_gizmo.last_modified and network_gizmo.second_last_modified:
		var edge = target.find_edge(network_gizmo.last_modified, network_gizmo.second_last_modified)
		if edge:
			var middle_node = target.subdivide_edge(edge)
			network_gizmo.last_modified = middle_node


func _on_unlink() -> void:
	if target and network_gizmo.last_modified and network_gizmo.second_last_modified:
		var edge = target.find_edge(network_gizmo.last_modified, network_gizmo.second_last_modified)
		if edge:
			target.remove_edge(edge)


func _on_add_point(camera: Camera3D, event: InputEventMouseButton) -> void:
	_add_point(camera, event.position, utility.portal_mode)


## Add or link nodes.
func _add_point(camera: Camera3D, position:Vector2, portal:bool = false) -> void:
	# return if no target
	if not _target_node:
		return
	var hit_pos:Vector3

	# Step 1: find hit point
	var from = camera.project_ray_origin(position)
	var to = from + (camera.project_ray_normal(position) * RAY_LENGTH)
	var ray = PhysicsRayQueryParameters3D.create(from, to)
	# wait for physics. Snapshot first: the selection may change during the
	# await, and editing a newly-selected network would corrupt both.
	var awaited_node := _target_node
	var awaited_network: Network = target
	await _target_node.get_tree().physics_frame
	if _target_node != awaited_node or target != awaited_network or _target_node == null or target == null:
		return
	var hits = _target_node.get_world_3d().direct_space_state.intersect_ray(ray)
	if hits:
		hit_pos = hits["position"]
	else:
		return
	
	# Step 2: determine if linking to anything else
	var linking:bool = false
	var link_target:NetworkPoint
	var candidates = target.points.filter(func(x:NetworkPoint): return hit_pos.distance_to(x.position) <= SNAP_DISTANCE) # Get all points within distance
	candidates.sort_custom(func(a:NetworkPoint, b:NetworkPoint): return hit_pos.distance_to(a.position) < hit_pos.distance_to(b.position)) # sort by distance
	# if we have candidates, grab closest one
	if not candidates.is_empty():
		linking = true
		link_target = candidates[0]
	
	# Step 3: perform link or add
	if linking: # we are linking
		target.add_edge(link_target, network_gizmo.last_modified) # add between last selected and this one
		network_gizmo.last_modified = link_target # set last modified to link target for easier chaining
	else: # add new node
		var new_pt = target.add_point(hit_pos, portal)
		# if there is something to link, try linking
		if network_gizmo.last_modified:
			target.add_edge(new_pt, network_gizmo.last_modified)
		
		network_gizmo.last_modified = new_pt # set last modified so we can chain
	
	utility.reset_portal_mode()


func _change_cost(text:String) -> void:
	if target and network_gizmo.last_modified and network_gizmo.second_last_modified:
		var edge = target.find_edge(network_gizmo.last_modified, network_gizmo.second_last_modified)
		if edge:
			edge.cost = text.to_float()
			return
	
	push_warning("must select two connected nodes")


func _redraw_gizmo() -> void:
	if _target_node:
		_target_node.update_gizmos()
