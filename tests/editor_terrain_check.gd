@tool
extends EditorPlugin
## Run in a disposable Skelerealms project with the pinned HTerrain installed.

const SCENE := "res://terrain_fixture.tscn"
const DATA := "res://terrain_fixture_terrain"
const COORDS := Vector2i(-2, 1)
const PROP := "res://terrain_fixture_prop.tscn"
const REPLACEMENT := "res://terrain_fixture_replacement.tscn"

var _failures:Array[String] = []
var _checks := 0


func _enter_tree() -> void:
	_run.call_deferred()


func _run() -> void:
	await _frames()
	# The fixture host opens its main scene during editor layout restoration.
	for frame in 240:
		if EditorInterface.get_edited_scene_root() != null:
			break
		await get_tree().process_frame
	await _frames()
	var panel = EditorInterface.get_base_control().find_child("SkelerealmsWorldEditor", true, false)
	_check(panel != null, "World Editor is available")
	if panel != null:
		await _check_terrain(panel)
	for failure in _failures:
		push_error(failure)
	print("TERRAIN EDITOR: %d checks, %d failures" % [_checks, _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_terrain(panel:Control) -> void:
	_check(ResourceLoader.exists(PROP, "PackedScene"), "The reusable scene fixture is available")
	var world := WorldspaceDefinition.new()
	world.id = &"terrain_fixture"
	world.cell_size = 96
	panel.edit(world)
	panel._select(COORDS)
	panel._file_chosen(SCENE, "new_terrain")
	_check(panel._scene.text == SCENE and FileAccess.file_exists(DATA + "/data.hterrain"),
		"Terrain creation writes a scene and private heightmap. " + panel._status.text)
	if panel._scene.text != SCENE:
		return
	panel._apply_form()
	panel._set_entry()
	_check(world.get_cell(COORDS) != null and world.validate_content().is_empty(), "Terrain is assigned to a valid cell")
	_check(ResourceSaver.save(world, "res://terrain_fixture_world.tres") == OK, "The terrain world is saved")
	var packed := load(SCENE) as PackedScene
	_check(packed != null and packed.can_instantiate(), "Terrain scene loads from disk")
	if not packed:
		return
	var instance := packed.instantiate()
	var terrain := instance.get_node("Terrain") as Node3D
	var data:Resource = terrain.call("get_data")
	_check(data != null and data.call("get_resolution") == 129, "Scene reload resolves the external heightmap")
	_check(terrain.get("centered") and is_equal_approx(terrain.get("map_scale").x * 128, 96.0),
		"Centered terrain spans the entire cell")
	if data:
		var heightmap:Image = data.call("get_image", 0)
		heightmap.set_pixel(64, 64, Color(3.0, 0.0, 0.0))
		data.call("notify_region_change", Rect2i(64, 64, 1, 1), 0, 0, false)
		_check(data.call("save_data", DATA), "Terrain edits save to the private heightmap")
	instance.free()
	var collision_error:String = panel.HTerrainCell.create_scene(SCENE, world.cell_size)
	_check(not collision_error.is_empty(), "An existing terrain scene cannot be overwritten")
	var filesystem := EditorInterface.get_resource_filesystem()
	while filesystem.is_scanning():
		await get_tree().process_frame
	await _frames()
	panel._open_scene_then(panel._select_terrain)
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	_check(root != null and root.scene_file_path == SCENE, "Open Scene opens terrain for sculpting")
	if root == null or root.scene_file_path != SCENE:
		return
	var selected := EditorInterface.get_selection().get_selected_nodes()
	_check(selected.has(root.get_node("Terrain")), "Sculpt Terrain selects the terrain node after opening the cell")
	panel._open_palette()
	var palette:EditorDock = panel._palette
	# Terrain creation requests an import. Wait for the World Objects index
	# to receive the fixture scene before exercising placement.
	for frame in 600:
		if palette.is_visible_in_tree() and palette._paths.has(PROP):
			break
		await get_tree().process_frame
	root = EditorInterface.get_edited_scene_root()
	if root == null or root.scene_file_path != SCENE:
		_check(false, "The terrain scene stays active during palette indexing")
		return
	var objects:ItemList = palette._objects
	for index in objects.item_count:
		if objects.get_item_metadata(index) == PROP:
			objects.select(index)
			break
	var count := root.get_child_count()
	palette._place()
	_check(root.get_child_count() == count + 1 and root.get_child(-1).scene_file_path == PROP,
		"The object browser places a reusable scene in the active cell")
	var manager:EditorUndoRedoManager = panel.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and root.get_child_count() == count, "Undo removes the placed object")
	_check(history != null and history.redo() and root.get_child_count() == count + 1 and root.get_child(-1).owner == root,
		"Redo restores the placed object and its scene ownership")
	_check(palette.is_visible_in_tree(), "The World Objects dock stays visible after placement")
	palette._toggle_favorite()
	palette._filter_mode.select(1)
	palette._filter()
	_check(objects.item_count == 1 and objects.get_item_metadata(0) == PROP, "Favorites narrow the catalog to bookmarked scenes")
	var favorites:PackedStringArray = EditorInterface.get_editor_settings().get_project_metadata(palette.META_SECTION, "favorites", PackedStringArray())
	_check(favorites.has(PROP), "Favorites are stored in this project's editor settings")
	var tabs := palette._references_tab.get_parent() as TabContainer
	tabs.current_tab = 1
	await _frames()
	var references:ItemList = palette._references
	_check(references.item_count == 1 and references.get_item_tooltip(0).ends_with(PROP), "In Cell lists the authored scene instance")
	if references.item_count == 1:
		palette._inspect_reference(0)
	_check(references.item_count == 1 and EditorInterface.get_selection().get_selected_nodes().has(root.get_child(-1)), "Inspecting a reference selects the instance")
	await _check_reference_filters(palette, root)
	await _check_place_in_view(palette, root)
	await _check_replace_in_cell(palette, root)
	await _check_replace_selection(palette, root)
	await _check_replacement_links(palette, root)
	await _check_private_terrain(panel, world, root)


func _check_reference_filters(palette:EditorDock, root:Node3D) -> void:
	var first := root.get_child(-1)
	var group := Node3D.new()
	group.name = "NorthYard"
	root.add_child(group)
	group.owner = root
	var second := (load(PROP) as PackedScene).instantiate()
	group.add_child(second)
	second.owner = root
	var other := (load("res://main.tscn") as PackedScene).instantiate()
	group.add_child(other)
	other.owner = root
	var tabs := palette._references_tab.get_parent() as TabContainer
	tabs.current_tab = 0
	palette._find_uses.get_popup().id_pressed.emit(0)
	var references:ItemList = palette._references
	_check(tabs.current_tab == 1 and references.item_count == 2 and palette._reference_source_button.visible,
		"Find Uses in the current cell opens In Cell and lists only instances of the selected asset")
	var cached_row:RefCounted = palette._reference_rows.get(second.get_instance_id())
	palette._reference_search.text = "fixture_prop  NORTHYARD"
	palette._reference_search.text_changed.emit(palette._reference_search.text)
	_check(references.item_count == 1 and references.get_item_text(0).begins_with("NorthYard/"),
		"Case-insensitive search terms can match both the source and parent path")
	_check(cached_row != null and cached_row == palette._reference_rows.get(second.get_instance_id()),
		"Filtering reuses the scene index")
	palette._highlight_references_button.pressed.emit()
	_check(references.get_selected_items().size() == 1 and references.get_item_metadata(0) == second.get_instance_id(),
		"Highlight All selects only the current results")
	palette._reference_search.clear()
	palette._reference_search.text_changed.emit("")
	palette._highlight_references_button.pressed.emit()
	palette._refresh_references()
	_check(references.get_selected_items().size() == 2 and not palette._select_references_button.disabled,
		"Refreshing In Cell preserves highlighted instances by node identity")
	palette._select_references_button.pressed.emit()
	var selected := EditorInterface.get_selection().get_selected_nodes()
	_check(selected.size() == 2 and selected.has(first) and selected.has(second),
		"Select in Scene selects every highlighted instance")
	palette._reference_source_button.pressed.emit()
	_check(references.item_count == 3 and not palette._reference_source_button.visible,
		"Clearing the source filter shows linked scenes from other assets")
	tabs.current_tab = 0
	palette._find_uses.get_popup().id_pressed.emit(0)
	palette.set_cell_scene("")
	palette.set_cell_scene(SCENE)
	palette._refresh_references()
	_check(references.item_count == 3 and not palette._reference_source_button.visible,
		"Leaving the cell clears the source filter")
	group.name = "SouthYard"
	await _frames()
	_check(references.get_item_text(1).begins_with("SouthYard/") and references.get_item_text(2).begins_with("SouthYard/"),
		"Renaming a parent automatically updates its descendants' paths")
	group.free()
	await _frames()
	_check(references.item_count == 1 and references.get_item_metadata(0) == first.get_instance_id(),
		"Removing a parent discards the indexed instances below it")


func _check_place_in_view(palette:EditorDock, root:Node3D) -> void:
	var tabs:TabContainer = palette._references_tab.get_parent()
	tabs.current_tab = 0
	var count := root.get_child_count()
	var camera := Camera3D.new()
	root.add_child(camera)
	var target := root.to_global(Vector3(16, 0, 8))
	camera.look_at_from_position(target + Vector3.UP * 14.0, target, Vector3.FORWARD)
	var cancel := InputEventKey.new()
	cancel.pressed = true
	cancel.keycode = KEY_ESCAPE
	palette._place_in_view_button.pressed.emit()
	var armed:bool = palette.is_placing()
	var canceled:bool = palette.forward_placement_input(camera, cancel)
	_check(armed and canceled and not palette.is_placing() and root.get_child_count() == count + 1,
		"Esc cancels an armed viewport placement without changing the cell")
	palette._place_in_view_button.pressed.emit()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = camera.get_viewport().get_visible_rect().size * 0.5
	click.alt_pressed = true
	var passed_through:bool = not palette.forward_placement_input(camera, click)
	_check(passed_through and palette.is_placing() and root.get_child_count() == count + 1,
		"Modified clicks are available to the viewport's camera controls while placement is armed")
	click.alt_pressed = false
	palette.forward_placement_input(camera, click)
	palette.forward_placement_input(camera, cancel)
	await get_tree().physics_frame
	await _frames()
	_check(not palette.is_placing() and root.get_child_count() == count + 1, "Canceling a pending click prevents placement")
	palette._place_in_view_button.pressed.emit()
	var handled:bool = palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	var instance := root.get_child(-1) as Node3D
	_check(handled and not palette.is_placing() and root.get_child_count() == count + 2 and instance.owner == root
		and instance.global_position.is_equal_approx(target) and instance.scene_file_path == PROP,
		"Place in View places one owned instance at the clicked ground position")
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and root.get_child_count() == count + 1,
		"Viewport placement is undoable")
	await _check_stamp_in_view(palette, root, camera, click, cancel)
	await _check_placement_settings(palette, root, camera, click)
	await _check_place_line(palette, root, camera, click, cancel)
	_check_preview_mesh()
	camera.free()


func _check_stamp_in_view(palette:EditorDock, root:Node3D, camera:Camera3D, click:InputEventMouseButton, cancel:InputEventKey) -> void:
	var count := root.get_child_count()
	palette._stamp_button.pressed.emit()
	_check(palette.is_placing() and palette._stamp_button.text == "Stop Stamping", "Stamp in View arms repeat placement")
	for offset in [Vector3(12, 0, 3), Vector3(-10, 0, -4)]:
		var target := root.to_global(offset)
		camera.look_at_from_position(target + Vector3.UP * 14.0, target, Vector3.FORWARD)
		palette.forward_placement_input(camera, click)
		await get_tree().physics_frame
		await _frames()
		var stamped := root.get_child(-1) as Node3D
		_check(palette.is_placing() and stamped.scene_file_path == PROP and stamped.owner == root
			and stamped.global_position.is_equal_approx(target), "Stamping places a linked copy at each click and stays armed")
	var double_click := click.duplicate() as InputEventMouseButton
	double_click.double_click = true
	palette.forward_placement_input(camera, double_click)
	await get_tree().physics_frame
	await _frames()
	palette.forward_placement_input(camera, cancel)
	_check(not palette.is_placing() and root.get_child_count() == count + 2, "Esc exits stamping and a double-click adds no extra copy")
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and root.get_child_count() == count + 1 and history.undo()
		and root.get_child_count() == count, "Each stamp is independently undoable")


func _check_placement_settings(palette:EditorDock, root:Node3D, camera:Camera3D, click:InputEventMouseButton) -> void:
	var settings := EditorInterface.get_editor_settings()
	var original:Dictionary = settings.get_project_metadata(palette.META_SECTION, "placement", {})
	var original_snap:bool = palette._snap_placement.button_pressed
	var original_step:float = palette._grid_step.value
	var original_yaw:float = palette._placement_yaw.value
	palette._snap_placement.button_pressed = true
	palette._grid_step.value = 2.0
	palette._placement_yaw.value = 45.0
	var terrain_target := root.to_global(Vector3(55.4, 0.0, -9.1))
	camera.look_at_from_position(terrain_target + Vector3.UP * 14.0, terrain_target, Vector3.FORWARD)
	palette._place_in_view_button.pressed.emit()
	var bracket := InputEventKey.new()
	bracket.pressed = true
	bracket.keycode = KEY_BRACKETRIGHT
	var rotated:bool = palette.forward_placement_input(camera, bracket)
	var metadata:Dictionary = settings.get_project_metadata(palette.META_SECTION, "placement", {})
	_check(rotated and metadata.snap and is_equal_approx(metadata.step, 2.0) and is_equal_approx(metadata.yaw, 60.0),
		"Viewport rotation advances by 15° and saves viewport placement settings")
	var motion := InputEventMouseMotion.new()
	motion.position = click.position
	var count_before := root.get_child_count()
	var passed_through:bool = not palette.forward_placement_input(camera, motion)
	await get_tree().physics_frame
	await _frames()
	var preview_transform:Transform3D = palette._placement_preview.transform
	_check(passed_through and palette._placement_preview.visible and root.get_child_count() == count_before,
		"Hovering previews the target without consuming camera input or adding nodes to the cell")
	palette.clear_placement_hover()
	_check(not palette._placement_preview.visible and palette.is_placing(), "Leaving the viewport hides the preview and keeps placement armed")
	palette.forward_placement_input(camera, motion)
	await get_tree().physics_frame
	await _frames()
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	var placed := root.get_child(-1) as Node3D
	_check(placed.scene_file_path == PROP and placed.position.is_equal_approx(Vector3(56.0, 0.0, -10.0))
		and placed.basis.is_equal_approx(Basis(Vector3.UP, deg_to_rad(60.0)))
		and placed.global_transform.is_equal_approx(preview_transform) and palette._placement_preview._instances.is_empty(),
		"Place in View uses the previewed position and yaw and releases its temporary graphics")

	var slope := StaticBody3D.new()
	root.add_child(slope)
	slope.position = Vector3(24.0, 5.0, 6.0)
	slope.rotation.z = atan(0.5)
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 0.5, 8.0)
	collider.shape = box
	slope.add_child(collider)
	await get_tree().physics_frame
	await _frames()
	var slope_target := root.to_global(Vector3(24.7, 0.0, 6.4))
	camera.look_at_from_position(slope_target + Vector3.UP * 14.0, slope_target, Vector3.FORWARD)
	palette._stamp_button.pressed.emit()
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	var stamp := root.get_child(-1) as Node3D
	var expected := Vector3(24.0, 5.0 + 0.25 / cos(slope.rotation.z), 6.0)
	_check(palette.is_placing() and stamp.scene_file_path == PROP and stamp.position.distance_to(expected) < 0.01
		and stamp.basis.is_equal_approx(placed.basis), "A snapped stamp follows the slope at the grid point and keeps the chosen yaw")
	var count := root.get_child_count()
	box.size = Vector3(0.4, 0.5, 0.4)
	slope.position = Vector3(31.2, 5.0, 6.0)
	slope.rotation.z = 0.0
	await get_tree().physics_frame
	await _frames()
	var ledge_target := root.to_global(Vector3(31.2, 0.0, 6.0))
	camera.look_at_from_position(ledge_target + Vector3.UP * 14.0, ledge_target, Vector3.FORWARD)
	palette.forward_placement_input(camera, motion)
	await get_tree().physics_frame
	await _frames()
	_check(not palette._placement_preview.visible, "The placement preview hides when the grid point is off the clicked surface")
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	_check(palette.is_placing() and root.get_child_count() == count and palette._status.text.contains("nearest grid point"),
		"Stamping stays armed when the grid point falls off the clicked collision body")
	palette._cancel_placement()
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and root.get_child_count() == count - 1
		and history.undo() and root.get_child_count() == count - 2, "Snapped and rotated placements each undo in one step")
	slope.free()
	palette._snap_placement.button_pressed = original_snap
	palette._grid_step.value = original_step
	palette._placement_yaw.value = original_yaw
	settings.set_project_metadata(palette.META_SECTION, "placement", original)


func _check_place_line(palette:EditorDock, root:Node3D, camera:Camera3D,
		click:InputEventMouseButton, cancel:InputEventKey) -> void:
	var settings := EditorInterface.get_editor_settings()
	var original:Dictionary = settings.get_project_metadata(palette.META_SECTION, "placement", {})
	palette._snap_placement.button_pressed = false
	palette._placement_yaw.value = 0.0
	palette._line_spacing.value = 2.0
	palette._face_line.button_pressed = true
	var count := root.get_child_count()
	var start := root.to_global(Vector3(54.0, 0.0, 8.0))
	camera.look_at_from_position(start + Vector3.UP * 14.0, start, Vector3.FORWARD)
	palette._line_button.pressed.emit()
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	_check(palette.is_placing() and palette._line_start.position.is_equal_approx(Vector3(54.0, 0.0, 8.0))
		and root.get_child_count() == count, "The first line click records an anchor without placing any copies")
	var over_limit:Dictionary = palette._plan_line(root, {position = Vector3(500.0, 0.0, 8.0), surface = RID()})
	_check(over_limit.has("error"), "The line rejects oversize batches before allocating instances")
	palette.forward_placement_input(camera, cancel)
	_check(not palette.is_placing() and palette._line_start.is_empty() and root.get_child_count() == count,
		"Escape cancels a line draft without touching the scene")
	palette._line_button.pressed.emit()
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	var end := root.to_global(Vector3(64.4, 0.0, 8.0))
	camera.look_at_from_position(end + Vector3.UP * 14.0, end, Vector3.FORWARD)
	var motion := InputEventMouseMotion.new()
	motion.position = click.position
	palette.forward_placement_input(camera, motion)
	await get_tree().physics_frame
	await _frames()
	var ghost:Transform3D = palette._placement_preview.transform
	_check(palette._placement_preview.visible and palette._placement_preview._line_instance.is_valid()
		and palette._status.text.contains("6 copies") and ghost.origin.is_equal_approx(root.to_global(Vector3(64.0, 0, 8.0))),
		"The line preview shows an exact count and the last position on the chosen spacing")
	var double_click := click.duplicate() as InputEventMouseButton
	double_click.double_click = true
	palette.forward_placement_input(camera, double_click)
	await _frames()
	_check(root.get_child_count() == count and palette.is_placing(), "A double-click does not confirm the line")
	palette.forward_placement_input(camera, click)
	await get_tree().physics_frame
	await _frames()
	var correct := root.get_child_count() == count + 6
	if correct:
		for index in 6:
			var placed := root.get_child(count + index) as Node3D
			correct = correct and placed.owner == root and placed.scene_file_path == PROP and (
				placed.position.is_equal_approx(Vector3(54.0 + index * 2.0, 0.0, 8.0))
				and (placed.basis * Vector3.FORWARD).is_equal_approx(Vector3.RIGHT))
	_check(correct and not palette.is_placing() and not palette._placement_preview._line_instance.is_valid(),
		"Confirming places linked copies with exact spacing and optional line-facing orientation")
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	var removed := history != null and history.undo() and root.get_child_count() == count
	var restored := removed and history.redo() and root.get_child_count() == count + 6
	_check(restored and history.undo() and root.get_child_count() == count, "One undo or redo operates on the entire line")
	palette._snap_placement.button_pressed = original.get("snap", false)
	palette._placement_yaw.value = original.get("yaw", 0.0)
	palette._line_spacing.value = original.get("line_spacing", 2.0)
	palette._face_line.button_pressed = original.get("face_line", false)
	settings.set_project_metadata(palette.META_SECTION, "placement", original)


func _check_preview_mesh() -> void:
	const SCRIPT := "res://placement_preview_probe.gd"
	const CHILD := "res://placement_preview_nested.tscn"
	const ASSET := "res://placement_preview_asset.tscn"
	var script_file := FileAccess.open(SCRIPT, FileAccess.WRITE)
	script_file.store_string("@tool\nextends Node3D\nfunc _init() -> void:\n\tpush_error(\"The placement preview instantiated a tool script\")\n")
	script_file.close()
	var child_file := FileAccess.open(CHILD, FileAccess.WRITE)
	child_file.store_string("""[gd_scene format=3]
[ext_resource type="Script" path="%s" id="1"]
[sub_resource type="BoxMesh" id="2"]
[node name="NestedProp" type="Node3D"]
script = ExtResource("1")
[node name="FixtureMesh" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 2, 0, 0)
mesh = SubResource("2")
[node name="Hidden" type="Node3D" parent="."]
visible = false
[node name="HiddenMesh" type="MeshInstance3D" parent="Hidden"]
mesh = SubResource("2")
""" % SCRIPT)
	child_file.close()
	var asset_file := FileAccess.open(ASSET, FileAccess.WRITE)
	asset_file.store_string("""[gd_scene format=3]
[ext_resource type="PackedScene" path="%s" id="1"]
[node name="Asset" type="Node3D"]
transform = Transform3D(2, 0, 0, 0, 2, 0, 0, 0, 2, 30, 0, 0)
[node name="Prop" parent="." instance=ExtResource("1")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 0, 0)
""" % CHILD)
	asset_file.close()
	var preview := preload("res://addons/skelerealms/tools/world_placement_preview.gd").new()
	preview.prepare(ASSET)
	_check(preview._parts.size() == 1 and preview._parts[0].pose.origin.is_equal_approx(Vector3(6.0, 0.0, 0.0)),
		"Preview reads nested mesh transforms, ignores authored root position, and skips hidden meshes without instantiation")


func _check_replace_in_cell(palette:EditorDock, root:Node3D) -> void:
	var group := Node3D.new()
	group.name = &"Storage"
	root.add_child(group)
	group.owner = root
	var placeholder := (load(PROP) as PackedScene).instantiate() as Node3D
	placeholder.name = &"NorthCrate"
	placeholder.transform = Transform3D(Basis.from_euler(Vector3(0.1, 0.7, 0.2)).scaled(Vector3.ONE * 1.5), Vector3(4, 2, -3))
	group.add_child(placeholder)
	placeholder.owner = root
	placeholder.unique_name_in_owner = true
	var sibling := Node3D.new()
	group.add_child(sibling)
	sibling.owner = root
	var transform_before := placeholder.transform
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(placeholder)
	palette._filter_mode.select(0)
	palette._search.text = "terrain_fixture_replacement"
	palette._filter()
	var assets:ItemList = palette._objects
	if assets.item_count == 1:
		assets.select(0)
		assets.item_selected.emit(0)
	_check(assets.item_count == 1 and not palette._replace_button.disabled, "An asset can replace one selected linked instance")
	var extra := Node3D.new()
	placeholder.add_child(extra)
	extra.owner = root
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and group.get_child(0) == placeholder, "Replacement protects cell-owned children")
	extra.free()
	var connection := sibling.request_ready
	placeholder.renamed.connect(connection, Object.CONNECT_PERSIST)
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and group.get_child(0) == placeholder, "Replacement protects external persistent connections")
	placeholder.renamed.disconnect(connection)
	palette._replace_button.pressed.emit()
	_check(palette._replace_dialog.visible and group.get_child(0) == placeholder, "Replacement previews the change before mutating the cell")
	palette._replace_dialog.hide()
	selection.clear()
	selection.add_node(sibling)
	palette._replace_dialog.confirmed.emit()
	_check(group.get_child(0) == placeholder and group.get_child(1) == sibling, "A stale confirmation cannot replace a different selection")
	selection.clear()
	selection.add_node(placeholder)
	palette._replace_button.pressed.emit()
	palette._replace_dialog.hide()
	palette._replace_dialog.confirmed.emit()
	await _frames()
	var replaced := group.get_child(0) as Node3D
	_check(replaced != placeholder and replaced.name == &"NorthCrate" and replaced.scene_file_path == REPLACEMENT
		and replaced.transform.is_equal_approx(transform_before) and replaced.owner == root and group.get_child(1) == sibling
		and selection.get_selected_nodes().has(replaced), "Replacement preserves the name, transform, owner, and sibling order")
	var packed := PackedScene.new()
	var saved := packed.pack(root) == OK
	var reloaded := packed.instantiate() if saved else null
	var reloaded_prop:Node3D = reloaded.get_node_or_null("Storage/NorthCrate") if reloaded else null
	_check(reloaded_prop != null and reloaded_prop.scene_file_path == REPLACEMENT and reloaded_prop.has_node("Detail")
		and reloaded.get_node_or_null("%NorthCrate") == reloaded_prop,
		"The serialized cell points to the replacement scene and restores its children and unique name")
	if reloaded:
		reloaded.free()
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and group.get_child(0) == placeholder and placeholder.owner == root,
		"Undo restores the exact original linked instance")
	_check(history != null and history.redo() and group.get_child(0) == replaced and replaced.owner == root,
		"Redo restores the replacement in place")


func _check_replace_selection(palette:EditorDock, root:Node3D) -> void:
	var group := Node3D.new()
	group.name = &"NorthRow"
	root.add_child(group)
	group.owner = root
	var originals:Array[Node3D] = []
	for index in 3:
		var prop := (load(PROP) as PackedScene).instantiate() as Node3D
		prop.name = "Post%d" % index
		prop.transform = Transform3D(Basis(Vector3.UP, 0.2 * index).scaled(Vector3.ONE * 1.2), Vector3(index * 3, 1.0, 6.0))
		var parent := root if index == 2 else group
		parent.add_child(prop)
		prop.owner = root
		originals.append(prop)
	originals[0].unique_name_in_owner = true
	var divider := Marker3D.new()
	group.add_child(divider)
	group.move_child(divider, 1)
	divider.owner = root
	var selection := EditorInterface.get_selection()
	selection.clear()
	for prop in originals:
		selection.add_node(prop)
	palette._update_replacement_action()
	_check(not palette._replace_button.disabled and palette._replace_button.text == "Replace 3",
		"The palette exposes the selected replacement count")
	originals[1].renamed.connect(divider.request_ready, Object.CONNECT_PERSIST)
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and palette._status.text.contains("Post1")
		and group.get_child(0) == originals[0] and root.get_node("Post2") == originals[2],
		"One unsafe target blocks the whole replacement and identifies the affected node")
	originals[1].renamed.disconnect(divider.request_ready)
	palette._replace_button.pressed.emit()
	_check(palette._replace_dialog.visible and palette._replace_dialog.get_ok_button().text == "Replace 3 Instances"
		and palette._replace_dialog.dialog_text.contains(REPLACEMENT.get_file()),
		"Batch confirmation shows the exact count and replacement asset")
	selection.remove_node(originals[1])
	palette._replace_dialog.hide()
	palette._replace_dialog.confirmed.emit()
	_check(group.get_child(0) == originals[0] and group.get_child(2) == originals[1] and root.get_node("Post2") == originals[2],
		"A stale confirmation leaves all selected instances unchanged")
	selection.add_node(originals[1])
	palette._replace_button.pressed.emit()
	selection.clear()
	for index in range(originals.size() - 1, -1, -1):
		selection.add_node(originals[index])
	palette._replace_dialog.hide()
	palette._replace_dialog.confirmed.emit()
	await _frames()
	var replacements:Array[Node3D] = [group.get_child(0), group.get_child(2), root.get_node("Post2")]
	var valid := group.get_child(1) == divider
	for index in originals.size():
		var old := originals[index]
		var replacement := replacements[index]
		valid = valid and replacement != old and replacement.owner == root and replacement.name == old.name
		valid = valid and replacement.scene_file_path == REPLACEMENT and replacement.transform.is_equal_approx(old.transform)
		valid = valid and selection.get_selected_nodes().has(replacement)
	_check(valid and root.get_node_or_null("%Post0") == replacements[0],
		"The batch keeps paths, transforms, sibling order, unique names, and selects the new instances")
	var packed := PackedScene.new()
	var reloaded := packed.instantiate() if packed.pack(root) == OK else null
	_check(reloaded != null and reloaded.get_node("%Post0").scene_file_path == REPLACEMENT
		and reloaded.has_node("NorthRow/Post1/Detail") and reloaded.has_node("Post2/Detail"),
		"Serialized replacements stay linked across different parents")
	if reloaded:
		reloaded.free()
	var manager:EditorUndoRedoManager = palette.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	_check(history != null and history.undo() and group.get_child(0) == originals[0]
		and group.get_child(1) == divider and group.get_child(2) == originals[1] and root.get_node("Post2") == originals[2],
		"One undo restores the entire original selection")
	_check(history != null and history.redo() and group.get_child(0) == replacements[0]
		and group.get_child(1) == divider and group.get_child(2) == replacements[1] and root.get_node("Post2") == replacements[2],
		"One redo reapplies the entire batch in place")


func _check_replacement_links(palette:EditorDock, root:Node3D) -> void:
	const LINK_SCRIPT := "res://editor_replacement_links_qa.gd"
	var script_file := FileAccess.open(LINK_SCRIPT, FileAccess.WRITE)
	script_file.store_string("""@tool
extends Node3D

@export var anchor:Node3D
@export var target_path:NodePath
@export var linked_nodes:Array[Node3D] = []
@export var links:Dictionary = {}
var transient:Node3D
""")
	script_file.close()
	var script := load(LINK_SCRIPT) as GDScript
	var link = script.new()
	link.name = &"LinkOwner"
	root.add_child(link)
	link.owner = root
	var target := (load(REPLACEMENT) as PackedScene).instantiate() as Node3D
	target.name = &"LinkedGate"
	root.add_child(target)
	target.owner = root
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(target)
	if not palette._paths.has(PROP):
		palette._paths.append(PROP)
	palette._filter_mode.select(0)
	palette._search.text = PROP.get_file()
	palette._filter()
	for index in palette._objects.item_count:
		if palette._objects.get_item_metadata(index) == PROP:
			palette._objects.select(index)
			break
	palette._asset_selected()
	link.anchor = target
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and palette._inspect_replacement_referrer.visible
		and palette._status.text.contains("LinkOwner · anchor links to LinkedGate"),
		"A stored direct node reference blocks replacement and names its field")
	palette._inspect_replacement_referrer.pressed.emit()
	await _frames()
	_check(EditorInterface.get_inspector().get_edited_object() == link, "Inspect Referrer opens the owning node in the Inspector")
	selection.clear()
	selection.add_node(target)
	link.anchor = null
	link.linked_nodes.append(target)
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and palette._status.text.contains("linked_nodes"),
		"A stored typed array protects referenced nodes")
	link.linked_nodes.clear()
	link.links = {route = [target.get_node("Detail")]}
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and palette._status.text.contains("links to LinkedGate/Detail"),
		"A nested collection protects references into a replaced branch")
	link.links.clear()
	link.target_path = ^"../LinkedGate/Detail"
	palette._replace_button.pressed.emit()
	_check(not palette._replace_dialog.visible and palette._status.text.contains("target_path"),
		"A stored path into the removed branch is reported")
	link.target_path = ^"../LinkedGate"
	link.transient = target
	palette._replace_button.pressed.emit()
	_check(palette._replace_dialog.visible, "A path to the replacement root remains valid and transient fields do not block placement")
	link.anchor = target
	palette._replace_dialog.hide()
	palette._replace_dialog.confirmed.emit()
	_check(root.get_node("LinkedGate") == target and palette._status.text.contains("anchor"),
		"Confirmation rechecks stored references before any edit")
	link.anchor = null
	palette._replace_button.pressed.emit()
	palette._replace_dialog.hide()
	palette._replace_dialog.confirmed.emit()
	await _frames()
	var replacement := root.get_node_or_null("LinkedGate")
	_check(replacement != null and replacement != target and replacement.scene_file_path == PROP
		and link.get_node_or_null(link.target_path) == replacement, "A root NodePath resolves to the new instance after replacement")
	link.free()


func _check_private_terrain(panel:Control, world:WorldspaceDefinition, source_root:Node) -> void:
	var source:Resource = source_root.get_node("Terrain").call("get_data")
	var duplicate := world.get_cell(COORDS).duplicate() as CellDefinition
	duplicate.id = &"shared_terrain"
	duplicate.grid_position += Vector2i.RIGHT
	world.cells.append(duplicate)
	world.emit_changed()
	panel._make_terrain_unique()
	_check(panel._status.text.contains("Use Copy Scene") and source.resource_path == DATA.path_join("data.hterrain"),
		"Making terrain unique explains how to separate a scene shared by multiple cells")
	world.cells.erase(duplicate)
	world.emit_changed()
	var copy := "res://terrain_fixture_copy.tscn"
	var private_folder := "res://terrain_fixture_copy_terrain"
	panel._file_chosen(copy, "copy_scene")
	panel._make_terrain_unique()
	for frame in 240:
		if FileAccess.file_exists(private_folder.path_join("data.hterrain")):
			break
		await get_tree().process_frame
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	var terrain := root.get_node_or_null("Terrain") if root and root.scene_file_path == copy else null
	var private:Resource = terrain.call("get_data") if terrain else null
	_check(private != null and private != source and private.resource_path == private_folder.path_join("data.hterrain"),
		"A copied cell can use its own heightmap folder. " + panel._status.text)
	if not private or not terrain or private == source:
		return
	var map:Image = private.call("get_image", 0)
	var original:Image = source.call("get_image", 0)
	_check(is_equal_approx(map.get_pixel(64, 64).r, 3.0) and FileAccess.file_exists(private_folder.path_join("splat.png")),
		"The private terrain starts with the saved height and paint data")
	var manager:EditorUndoRedoManager = panel.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	var restored:bool = history != null and history.undo() and terrain.call("get_data").resource_path == source.resource_path
	_check(restored and history.redo() and terrain.call("get_data") == private, "Terrain assignment supports undo and redo")
	var filesystem := EditorInterface.get_resource_filesystem()
	# Copying the terrain schedules a scan. Wait before rewriting dependencies in place.
	while filesystem.is_scanning():
		await get_tree().process_frame
	map.set_pixel(64, 64, Color(7.0, 0.0, 0.0))
	private.call("notify_region_change", Rect2i(64, 64, 1, 1), 0, 0, false)
	var saved_scene := PackedScene.new()
	_check(is_equal_approx(original.get_pixel(64, 64).r, 3.0) and private.call("save_data", private_folder)
		and saved_scene.pack(root) == OK and ResourceSaver.save(saved_scene, copy) == OK,
		"Editing and saving the private map leaves the source unchanged")
	while filesystem.is_scanning():
		await get_tree().process_frame
	_check_terrain_edges(panel, world, copy, private)
	await _check_project_terrain_audit(panel, copy)
	await _check_match_terrain_edge(panel, copy)


func _check_terrain_edges(panel:Control, world:WorldspaceDefinition, path:String, data:Resource) -> void:
	var neighbor := CellDefinition.new()
	neighbor.id = &"east_terrain"
	neighbor.grid_position = COORDS + Vector2i.RIGHT
	neighbor.scene_path = path
	world.cells.append(neighbor)
	world.emit_changed()
	panel._select(COORDS)
	panel._check_terrain_edges.pressed.emit()
	_check(panel._validation.visible and panel._issues.item_count == 4
		and panel._issues.get_item_text(1).contains("Matches within 2 cm"),
		"Edge check distinguishes a matching east neighbor and three open edges")
	panel._validation.hide()
	var heights:Image = data.call("get_image", 0)
	heights.set_pixel(0, 32, Color(2.5, 0.0, 0.0))
	data.call("notify_region_change", Rect2i(0, 32, 1, 1), 0, 0, false)
	panel._audit_terrain_edges()
	_check(panel._issues.get_item_text(1).contains("Matches within 2 cm"), "Unsaved brush edits stay out of the report")
	panel._validation.hide()
	var saved:bool = data.call("save_data", data.resource_path.get_base_dir())
	panel._audit_terrain_edges()
	_check(saved and panel._issues.get_item_text(1).contains("2.500 m gap at 24.00 m from the low-Z corner"),
		"Saved border changes report the worst height difference and position")
	panel._focus_issue(1)
	_check(panel._selection == neighbor.grid_position and not panel._validation.visible,
		"Locate Cell focuses the neighbor from the seam report")
	panel._audit_terrain_edges()
	_check(panel._issues.get_item_text(0).contains("West") and panel._issues.get_item_text(0).contains("2.500 m gap"),
		"The same seam reports correctly when checked from the west-facing edge")
	panel._validation.hide()
	var footprint:Dictionary = panel.TerrainEdges.read_tile(path, 110.0)
	_check(footprint.has("error") and footprint.error.contains("96.000 × 96.000"),
		"Changing the cell size flags the terrain footprint before comparing heights")
	var low := Image.create_empty(3, 3, false, Image.FORMAT_RF)
	var high := Image.create_empty(5, 5, false, Image.FORMAT_RF)
	high.set_pixel(1, 0, Color(1.0, 0.0, 0.0))
	var result:Dictionary = panel.TerrainEdges.compare(
		{borders = panel.TerrainEdges.capture_borders(low, 1.0, 0.0)},
		{borders = panel.TerrainEdges.capture_borders(high, 2.0, 0.0)}, Vector2i.DOWN)
	_check(not result.matched and is_equal_approx(result.difference, 2.0) and is_equal_approx(result.at, 0.25),
		"A finer north border can expose a discrepancy between coarse south samples")
	panel._id.text = "unapplied_neighbor"
	panel._audit_terrain_edges()
	_check(not panel._validation.visible and panel._status.text.contains("Apply the cell edits"),
		"An unapplied cell edit is preserved before checking edges")
	panel._select(COORDS)


func _check_project_terrain_audit(panel:Control, neighbor_path:String) -> void:
	const AUDIT_LAYOUT := "res://seam_audit_fixture.tres"
	const WIDE_LAYOUT := "res://seam_audit_large_cells.tres"
	var layout := WorldspaceDefinition.new()
	layout.id = &"seam_audit_fixture"
	layout.cell_size = 96.0
	var deltas := [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
	var ids := [&"middle", &"east_gap", &"south_match", &"west_interior"]
	for index in ids.size():
		var cell := CellDefinition.new()
		cell.id = ids[index]
		cell.grid_position = COORDS + deltas[index]
		cell.scene_path = neighbor_path if index == 1 or index == 3 else SCENE
		cell.interior = index == 3
		layout.cells.append(cell)
	var wide := WorldspaceDefinition.new()
	wide.id = &"seam_audit_large_cells"
	wide.cell_size = 110.0
	wide.cells.append(layout.cells[0].duplicate() as CellDefinition)
	var saved := ResourceSaver.save(layout, AUDIT_LAYOUT) == OK and ResourceSaver.save(wide, WIDE_LAYOUT) == OK
	panel._edit_world(null)
	var browser = EditorInterface.get_base_control().find_child("SkelerealmsContentBrowser", true, false)
	browser.get_parent().reveal(browser)
	var audit = browser._world_audit
	# Supply the freshly saved fixture paths directly. The lifecycle suite
	# checks catalog discovery and the browser's handoff separately.
	audit.open_audit()
	audit.start(PackedStringArray([AUDIT_LAYOUT, WIDE_LAYOUT]))
	for frame in 600:
		if not audit.waiting_for_catalog and not audit.is_processing():
			break
		await get_tree().process_frame
	var item:TreeItem = audit._results.get_root().get_first_child()
	var seam:TreeItem
	var seam_rows := 0
	var footprint_rows := 0
	while item:
		var row:Dictionary = item.get_metadata(0)
		if row.path == AUDIT_LAYOUT and item.get_text(2) == "Terrain height gap":
			seam = item
			seam_rows += 1
		if row.path == WIDE_LAYOUT and item.get_text(2) == "Terrain footprint mismatch" and row.coords == COORDS:
			footprint_rows += 1
		item = item.get_next()
	_check(saved and seam_rows == 1 and seam != null and seam.get_tooltip_text(2).contains("2.500 m gap at 24.00 m"),
		"Audit Worlds reports a shared height gap once with its saved height difference and position")
	_check(audit._summary.text.contains("2 terrain edges checked"),
		"The audit counts flat shared edges and excludes interiors and incompatible footprints")
	_check(footprint_rows == 1, "The same terrain scene is checked against the footprint of each world that uses it")
	audit._search.text = "seam_audit_fixture -1,1 east_gap"
	audit._search.text_changed.emit(audit._search.text)
	await _frames()
	_check(seam != null and seam.visible and audit._matches == 1,
		"Terrain findings are searchable by either cell's coordinates and identity")
	_check(audit._open.text == "Locate Cell" and audit._alternate_open.visible
		and audit._details.get_line(1).begins_with("2.500 m gap"),
		"Shared-edge results show the gap above the source paths and offer navigation to either cell")
	audit.custom_action.emit(&"open_alternate")
	await _frames()
	_check(not audit.visible and panel.world != null and panel.world.resource_path == AUDIT_LAYOUT
		and panel._selection == COORDS + Vector2i.RIGHT, "Locate Neighbor opens the other side of the seam")


func _check_match_terrain_edge(panel:Control, path:String) -> void:
	panel._open_scene()
	await _frames()
	var root := EditorInterface.get_edited_scene_root()
	var terrain := root.get_node_or_null("Terrain") if root and root.scene_file_path == path else null
	if not terrain:
		_check(false, "The destination cell opens for matching")
		return
	var data := terrain.call("get_data") as Resource
	var heights := data.call("get_image", 0) as Image
	var source:Dictionary = panel.TerrainEdges.read_tile(SCENE, 96.0)
	var before := heights.get_pixel(0, 32).r
	panel._audit_terrain_edges()
	_check(panel._match_edge.visible and is_equal_approx(before, 2.5),
		"A mismatched edge of the selected cell exposes Match This Edge")
	panel._validation.custom_action.emit(&"match_edge")
	_check(not panel._match_edge_dialog.visible and panel._status.text.contains("assigned to several cells"),
		"A shared destination scene is protected from edge edits")
	panel._validation.hide()
	var layout:WorldspaceDefinition = panel.world
	layout.cells.erase(layout.get_cell(COORDS + Vector2i.LEFT))
	layout.emit_changed()
	panel._audit_terrain_edges()
	panel._validation.custom_action.emit(&"match_edge")
	_check(panel._match_edge_dialog.visible and panel._match_edge_dialog.dialog_text.contains("border of east_gap")
		and panel._match_edge_dialog.dialog_text.contains("saved edge of middle"),
		"The confirmation clearly identifies the destination cell and the saved reference")
	panel._match_edge_dialog.canceled.emit()
	panel._match_edge_dialog.hide()
	panel._confirm_terrain_match()
	_check(is_equal_approx(heights.get_pixel(0, 32).r, before), "Cancel leaves the live heightmap unchanged")
	heights.set_pixel(0, 32, Color(4.0, 0.0, 0.0))
	data.call("notify_region_change", Rect2i(0, 32, 1, 1), 0, 0, false)
	panel._audit_terrain_edges()
	panel._validation.custom_action.emit(&"match_edge")
	panel._match_edge_dialog.confirmed.emit()
	panel._match_edge_dialog.hide()
	_check(is_equal_approx(heights.get_pixel(0, 32).r, 4.0) and panel._status.text.contains("Save the current border edits"),
		"Matching protects an unsaved change to the destination border")
	heights.set_pixel(0, 32, Color(before, 0.0, 0.0))
	data.call("notify_region_change", Rect2i(0, 32, 1, 1), 0, 0, false)
	panel._audit_terrain_edges()
	panel._validation.custom_action.emit(&"match_edge")
	panel._match_edge_dialog.confirmed.emit()
	panel._match_edge_dialog.hide()
	await _frames()
	_check(is_zero_approx(heights.get_pixel(0, 32).r) and is_equal_approx(heights.get_pixel(64, 64).r, 7.0)
		and panel.TerrainEdges.read_tile(SCENE, 96.0).borders == source.borders,
		"Matching edits the selected edge and preserves the terrain interior and the neighbor")
	var saved:Dictionary = panel.TerrainEdges.read_tile(path, 96.0)
	_check(not panel.TerrainEdges.compare(saved, source, Vector2i.LEFT).matched,
		"The saved terrain remains unchanged until the cell scene is saved")
	var manager:EditorUndoRedoManager = panel.undo
	var history := manager.get_history_undo_redo(manager.get_object_history_id(root))
	var restored := history != null and history.undo() and is_equal_approx(heights.get_pixel(0, 32).r, before)
	_check(restored and history.redo() and is_zero_approx(heights.get_pixel(0, 32).r),
		"Repair uses the cell's undo history and supports redo")
	var saved_scene:Error
	if DisplayServer.get_name() == "headless":
		# EditorInterface.save_scene() also captures a viewport thumbnail.
		# The Windows editor check exercises that path with a renderer.
		var packed := PackedScene.new()
		saved_scene = packed.pack(root)
		if saved_scene == OK:
			saved_scene = ResourceSaver.save(packed, path)
		if saved_scene == OK:
			panel.persist_terrain_changes(path)
	else:
		saved_scene = EditorInterface.save_scene()
	saved = panel.TerrainEdges.read_tile(path, 96.0)
	_check(saved_scene == OK and panel.TerrainEdges.compare(saved, source, Vector2i.LEFT).matched,
		"Saving the edited scene persists the matching edge")
	heights.set_pixel(0, 32, Color(before, 0.0, 0.0))
	data.call("notify_region_change", Rect2i(0, 32, 1, 1), 0, 0, false)
	data.call("save_data", data.resource_path.get_base_dir())


func _frames() -> void:
	for frame in 12:
		await get_tree().process_frame


func _check(condition:bool, message:String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
