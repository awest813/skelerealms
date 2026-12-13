@tool
extends EditorDock
## Browses reusable scenes and linked instances in the active 3D cell.

signal world_uses_requested(scene:String)

const META_SECTION := "skelerealms_world_objects"
const YAW_STEP := 15.0
const MAX_LINE_OBJECTS := 128
const PlacementPreview := preload("res://addons/skelerealms/tools/world_placement_preview.gd")
const ReplacementReferences := preload("res://addons/skelerealms/tools/world_replacement_references.gd")
const EntityScenes := preload("res://addons/skelerealms/tools/entity_scene_authoring.gd")
const CellLayers := preload("res://addons/skelerealms/tools/cell_layers.gd")
const CellNavigation := preload("res://addons/skelerealms/tools/cell_navigation.gd")

enum UseScope { CELL, WORLD }
enum PlacementMode { SINGLE, STAMP, LINE }

class AssetList extends ItemList:
	var can_drag:Callable

	func _get_drag_data(position:Vector2) -> Variant:
		var index := get_item_at_position(position, true)
		if index < 0 or not can_drag.call():
			return null
		var path:String = get_item_metadata(index)
		var label := Label.new()
		label.text = path.get_file()
		set_drag_preview(label)
		# FileSystemDock's scene drag format is handled by Godot's 3D viewport.
		return {"type": "files", "files": PackedStringArray([path])}


class ReferenceRow:
	var path:String
	var source:String
	var search_text:String

	func _init(node_path:String, source_path:String) -> void:
		path = node_path
		source = source_path
		search_text = (path + " " + source).to_lower()


var undo:EditorUndoRedoManager
var _cell_path:String
var _paths:PackedStringArray
var _archetypes:PackedStringArray
var _favorites:PackedStringArray
var _context:Label
var _search:LineEdit
var _filter_mode:OptionButton
var _objects:AssetList
var _favorite:Button
var _place_button:Button
var _npc_spawn_button:Button
var _place_in_view_button:Button
var _stamp_button:Button
var _line_button:Button
var _find_uses:MenuButton
var _world_available := false
var _replace_button:Button
var _replace_dialog:ConfirmationDialog
var _replacement_target_ids:PackedInt64Array
var _replacement_referrer_id := 0
var _replacement_referrer_field:StringName
var _inspect_replacement_referrer:Button
var _replacement_source := ""
var _placement_path := ""
var _placement_mode := PlacementMode.SINGLE
var _line_start:Dictionary = {}
var _line_spacing:SpinBox
var _face_line:CheckBox
var _placement_pending := false
var _placement_generation := 0
var _snap_placement:CheckBox
var _grid_step:SpinBox
var _placement_yaw:SpinBox
var _placement_preview := PlacementPreview.new()
var _hover_camera:Camera3D
var _hover_position:Vector2
var _hover_origin:Vector3
var _hover_direction:Vector3
var _hover_far:float
var _hover_dirty := false
var _preview:TextureRect
var _references:ItemList
var _references_tab:Control
var _layers:CellLayers
var _navigation:CellNavigation
var _tabs:TabContainer
var _reference_search:LineEdit
var _reference_source := ""
var _reference_source_button:Button
var _highlight_references_button:Button
var _select_references_button:Button
var _status:Label
var _needs_index := true
var _reference_refresh_queued := false
var _references_dirty := true
var _reference_root_id := 0
var _reference_rows:Dictionary[int, ReferenceRow] = {}


func _init() -> void:
	name = "SkelerealmsWorldObjects"
	title = "World Objects"
	icon_name = &"Node3D"
	default_slot = EditorDock.DOCK_SLOT_LEFT_BR


func _ready() -> void:
	set_physics_process(false)
	set_process_input(false)
	EditorInterface.get_base_control().get_window().mouse_exited.connect(clear_placement_hover)
	var content := VBoxContainer.new()
	add_child(content)
	_context = Label.new()
	_context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(_context)
	var tabs := TabContainer.new()
	_tabs = tabs
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(tabs)
	var catalog := VBoxContainer.new()
	catalog.name = "Assets"
	tabs.add_child(catalog)
	_search = LineEdit.new()
	_search.placeholder_text = "Search scenes…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_query:String): _filter())
	catalog.add_child(_search)
	_filter_mode = OptionButton.new()
	for label in ["All Scenes", "Favorites", "Entity Archetypes"]:
		_filter_mode.add_item(label)
	_filter_mode.item_selected.connect(func(_index:int): _filter())
	catalog.add_child(_filter_mode)
	_objects = AssetList.new()
	_objects.can_drag = _has_active_cell
	_objects.custom_minimum_size.y = 72.0 * EditorInterface.get_editor_scale()
	_objects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_objects.item_activated.connect(func(_index:int): _place())
	_objects.item_selected.connect(func(_index:int): _asset_selected())
	catalog.add_child(_objects)
	_preview = TextureRect.new()
	_preview.custom_minimum_size.y = 68
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_preview.hide()
	catalog.add_child(_preview)
	var actions := HBoxContainer.new()
	catalog.add_child(actions)
	_favorite = Button.new()
	_favorite.text = "Favorite"
	_favorite.pressed.connect(_toggle_favorite)
	actions.add_child(_favorite)
	_place_button = Button.new()
	_place_button.text = "Place"
	_place_button.pressed.connect(_place)
	_place_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(_place_button)
	var view_actions := HBoxContainer.new()
	catalog.add_child(view_actions)
	_place_in_view_button = Button.new()
	_place_in_view_button.text = "Place in View"
	_place_in_view_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_place_in_view_button.pressed.connect(_toggle_placement.bind(PlacementMode.SINGLE))
	view_actions.add_child(_place_in_view_button)
	_find_uses = MenuButton.new()
	_find_uses.text = "Find Uses"
	_find_uses.tooltip_text = "Find instances of this asset in the current cell or across the world."
	var scopes := _find_uses.get_popup()
	scopes.add_item("In Current Cell", UseScope.CELL)
	scopes.add_item("Across World…", UseScope.WORLD)
	scopes.id_pressed.connect(_find_asset_uses)
	view_actions.add_child(_find_uses)
	var edit_actions := HBoxContainer.new()
	catalog.add_child(edit_actions)
	_stamp_button = Button.new()
	_stamp_button.text = "Stamp in View"
	_stamp_button.tooltip_text = "Keep placing a copy at each viewport click until you press Esc."
	_stamp_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stamp_button.pressed.connect(_toggle_placement.bind(PlacementMode.STAMP))
	edit_actions.add_child(_stamp_button)
	_replace_button = Button.new()
	_replace_button.text = "Replace Instance"
	_replace_button.pressed.connect(_request_replacement)
	edit_actions.add_child(_replace_button)
	_npc_spawn_button = Button.new()
	_npc_spawn_button.text = "Place NPC Spawn…"
	_npc_spawn_button.tooltip_text = "Choose an NPC template and create a spawn point at the selected node or cell origin."
	_npc_spawn_button.pressed.connect(_choose_npc_template)
	catalog.add_child(_npc_spawn_button)
	_build_placement_settings(catalog)
	_replace_dialog = ConfirmationDialog.new()
	_replace_dialog.title = "Replace World Object"
	_replace_dialog.ok_button_text = "Replace Instance"
	_replace_dialog.dialog_autowrap = true
	_replace_dialog.confirmed.connect(_confirm_replacement)
	_replace_dialog.canceled.connect(func():
		_replacement_target_ids.clear()
		_replacement_source = ""
	)
	add_child(_replace_dialog)

	_references_tab = VBoxContainer.new()
	_references_tab.name = "In Cell"
	tabs.add_child(_references_tab)
	_reference_search = LineEdit.new()
	_reference_search.placeholder_text = "Search scene instances…"
	_reference_search.tooltip_text = "Search by node path or source scene. All words must match."
	_reference_search.clear_button_enabled = true
	_reference_search.text_changed.connect(func(_query:String): _refresh_references())
	_references_tab.add_child(_reference_search)
	_reference_source_button = Button.new()
	_reference_source_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_reference_source_button.pressed.connect(_clear_reference_source)
	_reference_source_button.hide()
	_references_tab.add_child(_reference_source_button)
	_references = ItemList.new()
	_references.select_mode = ItemList.SELECT_MULTI
	_references.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_references.item_activated.connect(_inspect_reference)
	_references.multi_selected.connect(func(_index:int, _selected:bool): _update_reference_actions())
	_references_tab.add_child(_references)
	var reference_actions := HBoxContainer.new()
	_references_tab.add_child(reference_actions)
	_highlight_references_button = Button.new()
	_highlight_references_button.text = "Highlight All"
	_highlight_references_button.tooltip_text = "Highlight every result in this list."
	_highlight_references_button.disabled = true
	_highlight_references_button.pressed.connect(_highlight_references)
	reference_actions.add_child(_highlight_references_button)
	_select_references_button = Button.new()
	_select_references_button.text = "Select in Scene"
	_select_references_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_select_references_button.tooltip_text = "Select the highlighted instances in the scene. Double-click a row to inspect one instance."
	_select_references_button.disabled = true
	_select_references_button.pressed.connect(func(): _select_references(_references.get_selected_items()))
	reference_actions.add_child(_select_references_button)
	_layers = CellLayers.new()
	_layers.undo = undo
	tabs.add_child(_layers)
	_navigation = CellNavigation.new()
	_navigation.undo = undo
	tabs.add_child(_navigation)
	tabs.tab_changed.connect(func(index:int):
		if index != catalog.get_index():
			_cancel_placement()
		if index == _references_tab.get_index():
			_refresh_references.call_deferred()
		elif index == catalog.get_index():
			_show_placement_hint()
	)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_status)
	_inspect_replacement_referrer = Button.new()
	_inspect_replacement_referrer.text = "Inspect Referrer"
	_inspect_replacement_referrer.pressed.connect(func():
		var node := instance_from_id(_replacement_referrer_id) as Node
		var root := EditorInterface.get_edited_scene_root()
		if node and root and (node == root or root.is_ancestor_of(node)):
			EditorInterface.inspect_object(node, _replacement_referrer_field, true)
	)
	_inspect_replacement_referrer.hide()
	content.add_child(_inspect_replacement_referrer)
	_favorites = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, "favorites", PackedStringArray())
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(_index_changed)
	undo.history_changed.connect(_invalidate_references)
	undo.version_changed.connect(_invalidate_references)
	get_tree().node_added.connect(_reference_tree_changed)
	get_tree().node_removed.connect(_reference_tree_changed)
	get_tree().node_renamed.connect(_reference_tree_changed)
	EditorInterface.get_selection().selection_changed.connect(_update_replacement_action)
	visibility_changed.connect(_refresh_visible)
	_update_context()


func open_for_cell(path:String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	if not root is Node3D or root.scene_file_path != path:
		return
	set_cell_scene(path)
	make_visible()
	_refresh_visible()
	if _references_tab.is_visible_in_tree():
		_reference_search.grab_focus()
	else:
		if _tabs.current_tab == 0:
			_search.grab_focus()


func bake_cell_navigation(path:String) -> void:
	open_for_cell(path)
	if _has_active_cell():
		_tabs.current_tab = _navigation.get_index()
		_navigation.bake_and_check()


func _build_placement_settings(parent:VBoxContainer) -> void:
	var actions := HBoxContainer.new()
	parent.add_child(actions)
	_line_button = Button.new()
	_line_button.text = "Place Line"
	_line_button.tooltip_text = "Choose a start and end for a row of linked copies."
	_line_button.pressed.connect(_toggle_placement.bind(PlacementMode.LINE))
	actions.add_child(_line_button)
	var toggle := Button.new()
	toggle.text = "Placement Settings"
	toggle.toggle_mode = true
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toggle.tooltip_text = "Set grid spacing, rotation, and options for placing a line."
	actions.add_child(toggle)
	var settings := VBoxContainer.new()
	settings.hide()
	parent.add_child(settings)
	toggle.toggled.connect(func(expanded:bool): settings.visible = expanded)
	var saved:Dictionary = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, "placement", {})
	var grid := HBoxContainer.new()
	settings.add_child(grid)
	_snap_placement = CheckBox.new()
	_snap_placement.text = "Snap X/Z"
	_snap_placement.tooltip_text = "Snap to the grid measured from the cell origin."
	_snap_placement.button_pressed = saved.get("snap", false)
	grid.add_child(_snap_placement)
	_grid_step = SpinBox.new()
	_grid_step.min_value = 0.01
	_grid_step.max_value = 128.0
	_grid_step.step = 0.01
	_grid_step.suffix = "m"
	_grid_step.tooltip_text = "Distance between grid points in cell-local units."
	_grid_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_step.value = saved.get("step", 1.0)
	_grid_step.editable = _snap_placement.button_pressed
	grid.add_child(_grid_step)
	var rotation := HBoxContainer.new()
	settings.add_child(rotation)
	var label := Label.new()
	label.text = "Yaw"
	rotation.add_child(label)
	_placement_yaw = SpinBox.new()
	_placement_yaw.min_value = -180.0
	_placement_yaw.max_value = 180.0
	_placement_yaw.step = 0.1
	_placement_yaw.suffix = "°"
	_placement_yaw.tooltip_text = "Rotate around the cell's up axis. In the viewport, [ and ] turn 15 degrees."
	_placement_yaw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_placement_yaw.value = saved.get("yaw", 0.0)
	rotation.add_child(_placement_yaw)
	var line := HBoxContainer.new()
	settings.add_child(line)
	var spacing_label := Label.new()
	spacing_label.text = "Line Spacing"
	line.add_child(spacing_label)
	_line_spacing = SpinBox.new()
	_line_spacing.min_value = 0.1
	_line_spacing.max_value = 128.0
	_line_spacing.step = 0.1
	_line_spacing.suffix = "m"
	_line_spacing.value = saved.get("line_spacing", 2.0)
	_line_spacing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_line_spacing)
	_face_line = CheckBox.new()
	_face_line.text = "Face Along Line"
	_face_line.tooltip_text = "Point asset forward along the row and apply Yaw as an offset."
	_face_line.button_pressed = saved.get("face_line", false)
	settings.add_child(_face_line)
	_snap_placement.toggled.connect(func(enabled:bool):
		_grid_step.editable = enabled
		_store_placement_settings()
	)
	_grid_step.value_changed.connect(func(_value:float): _store_placement_settings())
	_placement_yaw.value_changed.connect(func(_value:float): _store_placement_settings())
	_line_spacing.value_changed.connect(func(_value:float): _store_placement_settings())
	_face_line.toggled.connect(func(_enabled:bool): _store_placement_settings())


func _store_placement_settings() -> void:
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, "placement", {
		snap = _snap_placement.button_pressed, step = _grid_step.value, yaw = _placement_yaw.value,
		line_spacing = _line_spacing.value, face_line = _face_line.button_pressed,
	})
	if is_placing():
		_show_placement_hint()
		_hover_dirty = true


func set_cell_scene(path:String) -> void:
	if _cell_path != path:
		_cancel_placement()
		_reference_source = ""
		_reference_source_button.hide()
		_references_dirty = true
	_cell_path = path
	_update_context()
	_refresh_references_later()


func set_world_available(available:bool) -> void:
	_world_available = available
	_update_use_actions()


func _update_context() -> void:
	var active := _has_active_cell()
	_layers.set_cell(EditorInterface.get_edited_scene_root() as Node3D if active else null)
	_navigation.set_cell(EditorInterface.get_edited_scene_root() as Node3D if active else null)
	_context.text = _cell_path.get_file() if active else "No world cell active"
	_context.tooltip_text = _cell_path if active else "Open a scene using World Editor → World Objects."
	_show_placement_hint()
	_filter()


func _show_placement_hint() -> void:
	_inspect_replacement_referrer.hide()
	if is_placing():
		if _placement_mode == PlacementMode.LINE:
			_status.text = "Click the start of the line." if _line_start.is_empty() else "Click the end to place the line."
			_status.text += " Esc cancels.\nSpacing %.1f m" % _line_spacing.value
		else:
			var action := "stamp copies of" if _placement_mode == PlacementMode.STAMP else "place"
			_status.text = "Click to %s %s. [ and ] rotate. Esc cancels." % [action, _placement_path.get_file()]
		_status.text += "\nYaw %.1f°" % _placement_yaw.value
		if _snap_placement.button_pressed:
			_status.text += " · Snap %.2f m" % _grid_step.value
	elif _has_active_cell():
		_status.text = "Drag an asset into the 3D view or choose how to place it."
	else:
		_status.text = "Open a cell from the World Editor to place or inspect objects."


func _has_active_cell() -> bool:
	var root := EditorInterface.get_edited_scene_root()
	return root is Node3D and not _cell_path.is_empty() and root.scene_file_path == _cell_path


func _index_changed() -> void:
	_needs_index = true
	_references_dirty = true
	_refresh_visible()


func _refresh_visible() -> void:
	if not is_visible_in_tree():
		_cancel_placement()
		return
	if _needs_index:
		_needs_index = false
		_paths.clear()
		_collect(EditorInterface.get_resource_filesystem().get_filesystem())
		_archetypes = ProjectSettings.get_setting("skelerealms/entity_archetypes", PackedStringArray())
		for path in _archetypes:
			if not _paths.has(path) and ResourceLoader.exists(path, "PackedScene"):
				_paths.append(path)
		_paths.sort()
		_filter()
	_refresh_references_later()


func _collect(folder:EditorFileSystemDirectory) -> void:
	if folder == null or folder.get_path() == "res://addons":
		return
	for i in folder.get_file_count():
		var path := folder.get_file_path(i)
		if folder.get_file_type(i) == "PackedScene":
			_paths.append(path)
	for i in folder.get_subdir_count():
		_collect(folder.get_subdir(i))


func _filter() -> void:
	var selection := _selected_path()
	_objects.clear()
	var query := _search.text.strip_edges().to_lower()
	var icon := get_theme_icon(&"PackedScene", &"EditorIcons")
	var paths := _paths
	match _filter_mode.selected:
		1: paths = _favorites
		2: paths = _archetypes
	for path in paths:
		if path == _cell_path or (_filter_mode.selected != 0 and not _paths.has(path)):
			continue
		if query.is_empty() or path.to_lower().contains(query):
			var index := _objects.add_item(path.get_file().get_basename(), icon)
			_objects.set_item_metadata(index, path)
			_objects.set_item_tooltip(index, path)
			if path == selection:
				_objects.select(index)
	_asset_selected()


func _selected_path() -> String:
	var selected := _objects.get_selected_items()
	return "" if selected.is_empty() else _objects.get_item_metadata(selected[0])


func _asset_selected() -> void:
	var path := _selected_path()
	if is_placing() and path != _placement_path:
		_cancel_placement()
	_favorite.disabled = path.is_empty()
	_favorite.text = "Unfavorite" if _favorites.has(path) else "Favorite"
	_place_button.disabled = path.is_empty() or not _has_active_cell()
	_npc_spawn_button.disabled = not _has_active_cell()
	_place_in_view_button.disabled = _place_button.disabled
	_stamp_button.disabled = _place_button.disabled
	_line_button.disabled = _place_button.disabled
	_update_use_actions()
	_update_replacement_action()
	_preview.texture = null
	_preview.hide()
	if not path.is_empty() and is_visible_in_tree() and DisplayServer.get_name() != "headless":
		EditorInterface.get_resource_previewer().queue_resource_preview(path, self, &"_preview_ready", null)


func _preview_ready(path:String, preview:Texture2D, _thumbnail:Texture2D, _data:Variant) -> void:
	if path == _selected_path():
		_preview.texture = preview
		_preview.visible = preview != null


func _update_use_actions() -> void:
	var selected := not _selected_path().is_empty()
	var cell_available := _has_active_cell()
	_find_uses.disabled = not selected or not (cell_available or _world_available)
	var scopes := _find_uses.get_popup()
	scopes.set_item_disabled(scopes.get_item_index(UseScope.CELL), not cell_available)
	scopes.set_item_disabled(scopes.get_item_index(UseScope.WORLD), not _world_available)


func _find_asset_uses(scope:int) -> void:
	if scope == UseScope.CELL:
		_find_instances()
	elif scope == UseScope.WORLD and _world_available:
		var source := _selected_path()
		if not source.is_empty():
			_cancel_placement()
			world_uses_requested.emit(source)


func _toggle_favorite() -> void:
	var path := _selected_path()
	if path.is_empty():
		return
	var index := _favorites.find(path)
	if index < 0:
		_favorites.append(path)
	else:
		_favorites.remove_at(index)
	EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, "favorites", _favorites)
	_filter()


func _refresh_references_later() -> void:
	if _references_tab.is_visible_in_tree() and not _reference_refresh_queued:
		_reference_refresh_queued = true
		_flush_reference_refresh.call_deferred()


func _flush_reference_refresh() -> void:
	if _reference_refresh_queued:
		_refresh_references()


func _invalidate_references() -> void:
	_references_dirty = true
	_refresh_references_later()


func _reference_tree_changed(node:Node) -> void:
	if _references_dirty or _reference_root_id == 0:
		return
	var root := instance_from_id(_reference_root_id) as Node
	if root and (node == root or root.is_ancestor_of(node) or _reference_rows.has(node.get_instance_id())):
		_invalidate_references()


func _refresh_references() -> void:
	_reference_refresh_queued = false
	if not _references_tab.is_visible_in_tree():
		return
	var selected_ids:Dictionary[int, bool] = {}
	for index in _references.get_selected_items():
		selected_ids[_references.get_item_metadata(index)] = true
	_references.clear()
	if _has_active_cell():
		var root := EditorInterface.get_edited_scene_root()
		if _references_dirty or root.get_instance_id() != _reference_root_id:
			_reference_root_id = root.get_instance_id()
			_reference_rows.clear()
			_collect_references(root, root)
			_references_dirty = false
		var terms := _reference_search.text.to_lower().split(" ", false)
		var icon := get_theme_icon(&"Node3D", &"EditorIcons")
		for id in _reference_rows:
			var row := _reference_rows[id]
			if not _matches_reference(row, terms):
				continue
			var index := _references.add_item(row.path, icon)
			_references.set_item_metadata(index, id)
			_references.set_item_tooltip(index, "%s\n%s" % [row.path, row.source])
			if selected_ids.has(id):
				_references.select(index, false)
		if _references.item_count == 1:
			_status.text = "1 linked scene instance."
		elif _references.item_count > 1:
			_status.text = "%d linked scene instances." % _references.item_count
		elif not terms.is_empty() or not _reference_source.is_empty():
			_status.text = "No linked scenes match."
		else:
			_status.text = "No linked scenes in this cell."
	else:
		_reference_rows.clear()
		_reference_root_id = 0
		_show_placement_hint()
	_update_reference_actions()


func _collect_references(parent:Node, root:Node) -> void:
	for node in parent.get_children():
		var source := node.scene_file_path
		if node.owner == root and not source.is_empty():
			_reference_rows[node.get_instance_id()] = ReferenceRow.new(str(root.get_path_to(node)), source)
		_collect_references(node, root)


func _matches_reference(row:ReferenceRow, terms:PackedStringArray) -> bool:
	if not _reference_source.is_empty() and row.source != _reference_source:
		return false
	for term in terms:
		if not row.search_text.contains(term):
			return false
	return true


func _find_instances() -> void:
	var source := _selected_path()
	if source.is_empty() or not _has_active_cell():
		return
	_reference_source = source
	_reference_source_button.text = "Clear Filter: %s" % source.get_file()
	_reference_source_button.tooltip_text = source
	_reference_source_button.show()
	_reference_search.clear()
	var tabs := _references_tab.get_parent() as TabContainer
	tabs.current_tab = _references_tab.get_index()
	_refresh_references()
	_reference_search.grab_focus()


func _clear_reference_source() -> void:
	_reference_source = ""
	_reference_source_button.hide()
	_refresh_references()


func _update_reference_actions() -> void:
	_highlight_references_button.disabled = _references.item_count == 0
	_select_references_button.disabled = _references.get_selected_items().is_empty()


func _highlight_references() -> void:
	for index in _references.item_count:
		_references.select(index, false)
	_update_reference_actions()


func _inspect_reference(index:int) -> void:
	_select_references(PackedInt32Array([index]))


func _select_references(indices:PackedInt32Array) -> void:
	if not _has_active_cell():
		return
	var root := EditorInterface.get_edited_scene_root()
	var nodes:Array[Node] = []
	for index in indices:
		var node := instance_from_id(_references.get_item_metadata(index)) as Node
		if node and node.owner == root and root.is_ancestor_of(node) and _layers.allows_edit(node):
			nodes.append(node)
	if nodes.is_empty():
		return
	var selection := EditorInterface.get_selection()
	selection.clear()
	for node in nodes:
		selection.add_node(node)
	if nodes.size() == 1:
		EditorInterface.edit_node(nodes[0])


func _place() -> void:
	_cancel_placement()
	var path := _selected_path()
	if path.is_empty():
		return
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if root == null or root.scene_file_path != _cell_path:
		_status.text = "Reopen the cell scene before placing objects."
		return
	_place_scene(root, path, _placement_anchor(root))


func _placement_anchor(root:Node3D) -> Vector3:
	var nodes := EditorInterface.get_selection().get_selected_nodes()
	var anchor := nodes[0] as Node3D if nodes.size() == 1 else null
	return root.to_local(anchor.global_position) if anchor and root.is_ancestor_of(anchor) else Vector3.ZERO


func _choose_npc_template() -> void:
	if not _has_active_cell():
		return
	_cancel_placement()
	var folder := EntityScenes.folder()
	if not DirAccess.dir_exists_absolute(folder):
		_status.text = "Create an NPC Template from the Content Browser first."
		return
	var root := EditorInterface.get_edited_scene_root()
	var dialog := EditorFileDialog.new()
	dialog.access = FileDialog.ACCESS_RESOURCES
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.title = "Choose NPC Template"
	dialog.filters = PackedStringArray(["*.tscn, *.scn ; Entity scene"])
	dialog.current_dir = folder
	dialog.file_selected.connect(_place_npc_spawn.bind(root.get_instance_id()))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_clamped(Vector2i(810, 520), 0.85)


func _place_npc_spawn(path:String, cell_id:int) -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if not _has_active_cell() or root.get_instance_id() != cell_id:
		_status.text = "The active cell changed. Open the NPC template picker again."
		return
	if not EntityScenes.is_registered_path(path) or not ResourceLoader.exists(path, "PackedScene"):
		_status.text = "Choose an NPC template from %s." % EntityScenes.folder()
		return
	var point := EntityScenes.spawn_point(load(path) as PackedScene)
	if not point:
		_status.text = "Choose an SKEntity scene with an NPCComponent. Create one in the Content Browser."
		return
	point.position = _placement_anchor(root)
	_commit_placed_objects(root, [point], "Place NPC Spawn")
	EditorInterface.edit_node(point)
	_status.text = "Placed an NPC spawn for %s. Save the cell scene to keep it." % path.get_file()


func is_placing() -> bool:
	return not _placement_path.is_empty()


func _toggle_placement(mode:PlacementMode) -> void:
	if is_placing():
		var same_mode := mode == _placement_mode
		_cancel_placement()
		if same_mode:
			return
	var path := _selected_path()
	if path.is_empty() or not _has_active_cell():
		return
	_placement_path = path
	_placement_mode = mode
	_placement_preview.prepare(path)
	match mode:
		PlacementMode.SINGLE: _place_in_view_button.text = "Cancel Placement"
		PlacementMode.STAMP: _stamp_button.text = "Stop Stamping"
		PlacementMode.LINE: _line_button.text = "Cancel Line"
	_show_placement_hint()
	EditorInterface.set_main_screen_editor("3D")
	EditorInterface.inspect_object(EditorInterface.get_edited_scene_root())


func _cancel_placement(show_hint:bool = true) -> void:
	if not is_placing():
		return
	_placement_path = ""
	_placement_mode = PlacementMode.SINGLE
	_line_start.clear()
	_placement_pending = false
	_placement_generation += 1
	clear_placement_hover()
	_placement_preview.clear()
	_place_in_view_button.text = "Place in View"
	_stamp_button.text = "Stamp in View"
	_line_button.text = "Place Line"
	if show_hint:
		_show_placement_hint()


func forward_placement_input(camera:Camera3D, event:InputEvent) -> bool:
	if not is_placing():
		return false
	if not _has_active_cell():
		_cancel_placement()
		return false
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_cancel_placement()
		return true
	if event is InputEventKey and event.pressed and not event.echo and event.get_modifiers_mask() == 0:
		if event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			var step := YAW_STEP if event.keycode == KEY_BRACKETRIGHT else -YAW_STEP
			_placement_yaw.value = wrapf(_placement_yaw.value + step, -180.0, 180.0)
			return true
	if event is InputEventMouseMotion:
		if event.button_mask or event.get_modifiers_mask():
			clear_placement_hover()
		else:
			_hover_camera = camera
			_hover_position = event.position
			_hover_dirty = true
			set_physics_process(true)
			set_process_input(true)
		return false
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return false
	if event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed:
		return false
	if _placement_pending or (_placement_mode != PlacementMode.SINGLE and event.double_click):
		return true
	var root := EditorInterface.get_edited_scene_root() as Node3D
	var origin := camera.project_ray_origin(event.position)
	var direction := camera.project_ray_normal(event.position)
	_placement_pending = true
	_place_from_ray(root, origin, direction, camera.far, _placement_generation)
	return true


func clear_placement_hover() -> void:
	_hover_camera = null
	_placement_preview.hide()
	set_physics_process(false)
	set_process_input(false)


func _input(event:InputEvent) -> void:
	if event is InputEventMouseMotion and is_instance_valid(_hover_camera) and _hover_camera.is_inside_tree():
		var viewport_container := _hover_camera.get_viewport().get_parent() as SubViewportContainer
		if viewport_container and not viewport_container.get_global_rect().has_point(event.position):
			clear_placement_hover()


func _exit_tree() -> void:
	clear_placement_hover()
	_placement_preview.clear()


func _physics_process(_delta:float) -> void:
	if not is_instance_valid(_hover_camera) or not _hover_camera.is_inside_tree() or not _has_active_cell() or not is_placing():
		clear_placement_hover()
		return
	var origin := _hover_camera.project_ray_origin(_hover_position)
	var direction := _hover_camera.project_ray_normal(_hover_position)
	var distance := _hover_camera.far
	if not _hover_dirty and origin == _hover_origin and direction == _hover_direction and distance == _hover_far:
		return
	_hover_dirty = false
	_hover_origin = origin
	_hover_direction = direction
	_hover_far = distance
	var root := EditorInterface.get_edited_scene_root() as Node3D
	var target := _resolve_placement(root, origin, direction, distance)
	if target.has("error"):
		_placement_preview.hide()
		return
	var scenario := _hover_camera.get_world_3d().scenario
	if not _line_start.is_empty():
		var plan := _plan_line(root, target)
		if plan.has("error"):
			_placement_preview.hide()
			_status.text = plan.error
		else:
			var positions:Array[Vector3] = plan.positions
			var facing := Basis(Vector3.UP, deg_to_rad(plan.yaw))
			_placement_preview.show_line(scenario, root.global_transform, facing, positions)
			_status.text = "Click to place %d copies at %.1f m spacing. Esc cancels." % [positions.size(), _line_spacing.value]
		return
	var yaw := Basis(Vector3.UP, deg_to_rad(_placement_yaw.value))
	_placement_preview.show_at(scenario, root.global_transform * Transform3D(yaw, target.position))


func _place_from_ray(root:Node3D, origin:Vector3, direction:Vector3, distance:float, generation:int) -> void:
	await get_tree().physics_frame
	if generation != _placement_generation:
		return
	_placement_pending = false
	if not is_instance_valid(root) or root != EditorInterface.get_edited_scene_root() or not _has_active_cell():
		_cancel_placement()
		return
	var target := _resolve_placement(root, origin, direction, distance)
	if target.has("error"):
		_placement_preview.hide()
		_status.text = target.error
		return
	if _placement_mode == PlacementMode.LINE:
		_place_line_click(root, target)
		return
	var path := _placement_path
	var repeats := _placement_mode == PlacementMode.STAMP
	if not repeats:
		_cancel_placement()
	if _place_scene(root, path, target.position, _placement_yaw.value):
		if repeats and is_placing():
			_hover_dirty = true
			_show_placement_hint()
	elif repeats:
		_cancel_placement(false)


func _resolve_placement(root:Node3D, origin:Vector3, direction:Vector3, distance:float) -> Dictionary:
	var hit := _placement_target(root, origin, direction, distance)
	if hit.is_empty():
		return {error = "Aim at a surface with collision or the cell ground plane."}
	var position := root.to_local(hit.position)
	if _snap_placement.button_pressed:
		var snapped:Variant = _snap_to_surface(root, position, hit.get("rid", RID()))
		if snapped == null:
			return {error = "The surface ends before the nearest grid point. Try a smaller grid step or turn off Snap X/Z."}
		position = snapped
	return {position = position, surface = hit.get("rid", RID())}


func _plan_line(root:Node3D, target:Dictionary) -> Dictionary:
	var start:Vector3 = _line_start.position
	var endpoint:Vector3 = target.position
	var delta := Vector2(endpoint.x - start.x, endpoint.z - start.z)
	var length := delta.length()
	var spacing := _line_spacing.value
	var segments := floori(length / spacing + 0.00001)
	if segments == 0:
		return {error = "Choose an end at least %.1f m from the start." % spacing}
	if segments >= MAX_LINE_OBJECTS:
		return {error = "A line can place up to %d copies. Shorten the line or increase its spacing." % MAX_LINE_OBJECTS}
	var positions:Array[Vector3] = [start]
	var needs_surface:bool = _line_start.surface.is_valid() or target.surface.is_valid()
	for index in range(1, segments + 1):
		var fraction := minf(index * spacing / length, 1.0)
		var point := start.lerp(endpoint, fraction)
		if needs_surface and fraction < 1.0:
			var hit := _surface_at_grid_point(root, point, maxf(spacing, 1.0))
			if hit.is_empty():
				return {error = "A line point has no nearby surface. Shorten the line or choose a different end."}
			point.y = root.to_local(hit.position).y
		positions.append(point)
	var yaw := _placement_yaw.value
	if _face_line.button_pressed:
		yaw += rad_to_deg(atan2(-delta.x, -delta.y))
	return {positions = positions, yaw = yaw}


func _place_line_click(root:Node3D, target:Dictionary) -> void:
	if _line_start.is_empty():
		_line_start = target
		_hover_dirty = true
		_show_placement_hint()
		return
	var plan := _plan_line(root, target)
	if plan.has("error"):
		_placement_preview.hide()
		_status.text = plan.error
		return
	if _place_objects(root, _placement_path, plan.positions, plan.yaw, "Place World Object Line"):
		_cancel_placement(false)


func _placement_target(root:Node3D, origin:Vector3, direction:Vector3, distance:float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * distance)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return hit
	var ground := Plane(root.global_basis.y.normalized(), root.global_position)
	var point:Variant = ground.intersects_ray(origin, direction)
	return {position = point} if point is Vector3 and origin.distance_to(point) <= distance else {}


func _snap_to_surface(root:Node3D, position:Vector3, surface:RID) -> Variant:
	var step := _grid_step.value
	var snapped := Vector3(snappedf(position.x, step), position.y, snappedf(position.z, step))
	if not surface.is_valid() or snapped.is_equal_approx(position):
		return snapped
	# Re-sample the same collision body near the hit elevation so a snapped
	# object follows slopes and does not jump to an unrelated floor or roof.
	var hit := _surface_at_grid_point(root, snapped, step)
	if hit.is_empty() or hit.rid != surface:
		return null
	snapped.y = root.to_local(hit.position).y
	return snapped


func _surface_at_grid_point(root:Node3D, point:Vector3, margin:float) -> Dictionary:
	var vertical := Vector3.UP * margin
	var query := PhysicsRayQueryParameters3D.create(root.to_global(point + vertical), root.to_global(point - vertical))
	return root.get_world_3d().direct_space_state.intersect_ray(query)


func _place_scene(root:Node3D, path:String, position:Vector3, yaw_degrees:float = 0.0) -> bool:
	return _place_objects(root, path, [position], yaw_degrees, "Place World Object")


func _place_objects(root:Node3D, path:String, positions:Array[Vector3], yaw_degrees:float, action:String) -> bool:
	var instances:Array[Node3D] = []
	var yaw := Basis(Vector3.UP, deg_to_rad(yaw_degrees))
	for position in positions:
		var instance := _instantiate_asset(path)
		if instance == null:
			for staged in instances:
				staged.free()
			return false
		instance.position = position
		if not is_zero_approx(yaw_degrees):
			instance.basis = yaw * instance.basis
		instances.append(instance)
	_commit_placed_objects(root, instances, action)
	_status.text = "Placed %s. Save the cell scene to keep it." % path.get_file() if instances.size() == 1 else (
		"Placed %d copies of %s. Save the cell scene to keep them." % [instances.size(), path.get_file()])
	return true


func _commit_placed_objects(root:Node3D, instances:Array[Node3D], action:String) -> void:
	undo.create_action(action, UndoRedo.MERGE_DISABLE, root)
	for instance in instances:
		undo.add_do_method(root, &"add_child", instance, true)
		undo.add_do_property(instance, &"owner", root)
		undo.add_do_reference(instance)
		undo.add_undo_method(root, &"remove_child", instance)
	undo.commit_action()
	var editor_selection := EditorInterface.get_selection()
	editor_selection.clear()
	for instance in instances:
		editor_selection.add_node(instance)


func _replacement_targets(source:String) -> Array[Node3D]:
	var targets:Array[Node3D] = []
	if source.is_empty() or not _has_active_cell():
		return targets
	var root := EditorInterface.get_edited_scene_root()
	for node in EditorInterface.get_selection().get_selected_nodes():
		if not node is Node3D or node.owner != root or node.scene_file_path.is_empty() or node.scene_file_path == source or not _layers.allows_edit(node):
			return []
		targets.append(node)
	return targets


func _update_replacement_action() -> void:
	_inspect_replacement_referrer.hide()
	var count := _replacement_targets(_selected_path()).size()
	_replace_button.disabled = count == 0
	_replace_button.text = "Replace %d" % count if count > 1 else "Replace Instance"
	_replace_button.tooltip_text = "Select linked 3D instances in the cell and a different asset to replace them."


func _request_replacement() -> void:
	var source := _selected_path()
	var targets := _replacement_targets(source)
	var root := EditorInterface.get_edited_scene_root()
	if targets.is_empty() or not _can_replace_instances(root, targets):
		return
	_cancel_placement()
	_replacement_target_ids = _target_ids(targets)
	_replacement_source = source
	var count := targets.size()
	var subject := str(root.get_path_to(targets[0])) if count == 1 else "%d selected instances" % count
	_replace_dialog.title = "Replace World Objects" if count > 1 else "Replace World Object"
	_replace_dialog.ok_button_text = "Replace %d Instances" % count if count > 1 else "Replace Instance"
	_replace_dialog.dialog_text = ("Replace %s with %s?\n\n"
		+ "Each node keeps its path and transform. The replacement uses its own properties and children. "
		+ "Review any references to the old asset or its children after replacement.") % [subject, source.get_file()]
	_replace_dialog.popup_centered_clamped(Vector2i(510, 200), 0.85)


func _target_ids(targets:Array[Node3D]) -> PackedInt64Array:
	var ids := PackedInt64Array()
	for target in targets:
		ids.append(target.get_instance_id())
	ids.sort()
	return ids


func _can_replace_instances(root:Node, targets:Array[Node3D]) -> bool:
	_inspect_replacement_referrer.hide()
	var cell_scene := ResourceLoader.load(root.scene_file_path) as PackedScene
	if cell_scene and cell_scene.get_state().get_base_scene_state() != null:
		_status.text = "Replace instances in the base scene of an inherited cell."
		return false
	for target in targets:
		var parent := target.get_parent()
		if (parent != root and (parent.owner != root or not parent.scene_file_path.is_empty())
			or root.is_editable_instance(target) or _has_cell_children(target, root)):
			_status.text = "%s has editable children or belongs to another instance. Choose standalone instances." % root.get_path_to(target)
			return false
		if _has_external_connections(target, target):
			_status.text = "%s has scene signal connections. Disconnect them before replacing it." % root.get_path_to(target)
			return false
	var blocker := ReplacementReferences.find_blocker(root, targets)
	if not blocker.is_empty():
		_status.text = "%s · %s links to %s. Update this field before replacing." % [
			root.get_path_to(blocker.node), blocker.property, root.get_path_to(blocker.target),
		]
		_replacement_referrer_id = blocker.node.get_instance_id()
		_replacement_referrer_field = blocker.property
		_inspect_replacement_referrer.show()
		return false
	return true


func _has_cell_children(node:Node, root:Node) -> bool:
	for child in node.get_children():
		if child.owner == root or _has_cell_children(child, root):
			return true
	return false


func _has_external_connections(node:Node, branch:Node) -> bool:
	for connection in node.get_incoming_connections():
		if connection.flags & Object.CONNECT_PERSIST and _outside_branch(connection.signal.get_object(), branch):
			return true
	for signal_info in node.get_signal_list():
		for connection in node.get_signal_connection_list(signal_info.name):
			if connection.flags & Object.CONNECT_PERSIST and _outside_branch(connection.callable.get_object(), branch):
				return true
	for child in node.get_children():
		if _has_external_connections(child, branch):
			return true
	return false


func _outside_branch(object:Object, branch:Node) -> bool:
	return object is Node and object != branch and not branch.is_ancestor_of(object)


func _confirm_replacement() -> void:
	var source := _replacement_source
	var expected := _replacement_target_ids
	_replacement_source = ""
	_replacement_target_ids = PackedInt64Array()
	var targets := _replacement_targets(source)
	if targets.is_empty() or _target_ids(targets) != expected or source != _selected_path():
		_status.text = "The selection changed. Choose the instance and asset again."
		return
	var root := EditorInterface.get_edited_scene_root()
	if not _can_replace_instances(root, targets):
		return
	var replacements:Array[Node3D] = []
	for target in targets:
		var replacement := _instantiate_asset(source)
		if replacement == null:
			for staged in replacements:
				staged.free()
			return
		replacement.name = target.name
		replacement.unique_name_in_owner = target.unique_name_in_owner
		replacement.top_level = target.top_level
		replacement.transform = target.transform
		replacements.append(replacement)
	undo.create_action("Replace World Objects" if targets.size() > 1 else "Replace World Object", UndoRedo.MERGE_DISABLE, root)
	for index in targets.size():
		_record_replacement(root, targets[index], replacements[index])
	undo.commit_action()
	var selection := EditorInterface.get_selection()
	selection.clear()
	for replacement in replacements:
		selection.add_node(replacement)
	_status.text = "Replaced %s with %s. Save the cell scene to keep it." % [targets[0].name, source.get_file()] if targets.size() == 1 else (
		"Replaced %d instances with %s. Save the cell scene to keep them." % [targets.size(), source.get_file()])


func _record_replacement(root:Node, target:Node3D, replacement:Node3D) -> void:
	var parent := target.get_parent()
	var index := target.get_index()
	undo.add_do_method(parent, &"remove_child", target)
	undo.add_do_method(parent, &"add_child", replacement, true)
	undo.add_do_method(parent, &"move_child", replacement, index)
	undo.add_do_property(replacement, &"owner", root)
	undo.add_do_reference(replacement)
	undo.add_undo_method(parent, &"remove_child", replacement)
	undo.add_undo_method(parent, &"add_child", target, true)
	undo.add_undo_method(parent, &"move_child", target, index)
	undo.add_undo_property(target, &"owner", root)
	undo.add_undo_reference(target)


func _instantiate_asset(path:String) -> Node3D:
	var scene := ResourceLoader.load(path) as PackedScene
	var instance := scene.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) if scene and scene.can_instantiate() else null
	if instance is Node3D and not _contains_scene(instance, _cell_path):
		return instance
	if instance:
		instance.free()
	_status.text = "Choose a 3D scene that does not include this cell."
	return null


func _contains_scene(node:Node, path:String) -> bool:
	if node.scene_file_path == path:
		return true
	for child in node.get_children():
		if _contains_scene(child, path):
			return true
	return false
