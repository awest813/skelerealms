@tool
extends VBoxContainer
## Edits the existing worldspace resource used by CellStreamer.

const HTerrainCell := preload("res://addons/skelerealms/tools/hterrain_cell.gd")
const Grid := preload("res://addons/skelerealms/tools/world_editor_grid.gd")
const Palette := preload("res://addons/skelerealms/tools/world_editor_palette.gd")
const Preview := preload("res://addons/skelerealms/tools/world_preview.gd")
const RegionDialog := preload("res://addons/skelerealms/tools/world_region_dialog.gd")
const InstanceSearch := preload("res://addons/skelerealms/tools/world_instance_search.gd")
const LayoutDraft := preload("res://addons/skelerealms/tools/world_layout_draft.gd")
const TerrainEdges := preload("res://addons/skelerealms/tools/terrain_edge_check.gd")
const EDGE_NEIGHBORS := {
	Vector2i.LEFT: "West (−X)", Vector2i.RIGHT: "East (+X)",
	Vector2i.UP: "North (−Z)", Vector2i.DOWN: "South (+Z)",
}

enum CellAction { OPEN, PREVIEW, USES, DUPLICATE, SET_ENTRY, ASSIGN, NEW_SCENE, NEW_TERRAIN }
enum CellFilter { ALL, EXTERIORS, INTERIORS, NEEDS_SCENE }

var undo:EditorUndoRedoManager
var world:WorldspaceDefinition
var _selection := Vector2i.ZERO
var _grid:Grid
var _cell_menu:PopupMenu
var _cells:ItemList
var _cell_rows:Array[CellDefinition] = []
var _cell_labels:PackedStringArray
var _cell_search_text:PackedStringArray
var _scene_rows:Dictionary[String, Array] = {}
var _visible_rows:Dictionary[Vector2i, int] = {}
var _search:LineEdit
var _cell_filter:OptionButton
var _cell_count:Label
var _heading:Label
var _status:Label
var _validation:AcceptDialog
var _issues:ItemList
var _validation_summary:Label
var _validation_detail:TextEdit
var _locate_issue:Button
var _check_terrain_edges:Button
var _match_edge:Button
var _match_edge_dialog:ConfirmationDialog
var _edge_matches:Dictionary[int, Dictionary] = {}
var _pending_edge_match:Dictionary = {}
var _terrain_changes:Dictionary[int, Dictionary] = {}
var _discard:ConfirmationDialog
var _save_before_switch:ConfirmationDialog
var _palette:Palette
var _pending_navigation:Callable
var _pending_world_switch:Callable
var _original_form:Array
var _saved_cells:Array[CellDefinition] = []
var _saved_entry:StringName
var _saved_arrival_host:DoorArrivalHost
var _draft_timer:Timer
var _draft_dialog:ConfirmationDialog
var _save_conflict:ConfirmationDialog
var _copy_draft_button:Button
var _draft_hash := ""
var _draft:Dictionary = {}
var _can_write_draft := false
var _opening_scene:String
var _on_scene_opened:Callable
var _id:LineEdit
var _x:SpinBox
var _z:SpinBox
var _scene:LineEdit
var _scene_use:Button
var _scene_usage:AcceptDialog
var _scene_usage_title:Label
var _scene_usage_cells:ItemList
var _locate_scene_user:Button
var _replace_scene_users:Button
var _usage_key := ""
var _interior:CheckBox
var _apply:Button
var _remove:Button
var _entry:Button
var _preview:Button
var _duplicate_cell:Button
var _jump:ConfirmationDialog
var _jump_x:LineEdit
var _jump_z:LineEdit
var _jump_status:Label
var _duplicate_source:CellDefinition
var _region:RegionDialog
var _instance_search:InstanceSearch
var _world_actions:Array[Button] = []


func _ready() -> void:
	name = "SkelerealmsWorldEditor"
	custom_minimum_size.y = 360
	add_theme_constant_override("separation", 7)
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_button(toolbar, "New World…", _navigate.bind(_switch_world.bind(_pick_file.bind("new_world"))))
	_button(toolbar, "Open World…", _navigate.bind(_switch_world.bind(_pick_file.bind("open_world"))))
	_world_actions.append(_button(toolbar, "Save World", _save_from_toolbar))
	_world_actions.append(_button(toolbar, "Validate", _validate))
	_world_actions.append(_button(toolbar, "Find in World…", _resume_world_search))
	_preview = _button(toolbar, "Preview World", _preview_world)
	_world_actions.append(_preview)
	_world_actions.append(_button(toolbar, "World Settings", _inspect))
	_heading = Label.new()
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	toolbar.add_child(_heading)

	var content := HSplitContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(content)
	var navigation := HSplitContainer.new()
	navigation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(navigation)
	var browser := VBoxContainer.new()
	browser.custom_minimum_size.x = 180
	navigation.add_child(browser)
	var map_panel := VBoxContainer.new()
	map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	navigation.add_child(map_panel)
	_grid = Grid.new()
	_grid.clip_contents = true
	_grid.focus_mode = Control.FOCUS_ALL
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.cell_selected.connect(func(coords:Vector2i):
		if coords != _selection:
			_navigate.call(_select.bind(coords))
	)
	_grid.cell_step_requested.connect(func(coords:Vector2i): _navigate.call(_step_to_cell.bind(coords)))
	_grid.cell_open_requested.connect(_request_grid_open)
	_grid.cell_menu_requested.connect(_request_cell_menu)
	_grid.region_selected.connect(func(start:Vector2i, corner:Vector2i):
		_navigate.call(_open_selected_region.bind(world, start, corner))
	)
	map_panel.add_child(_grid)
	_cell_menu = PopupMenu.new()
	_cell_menu.id_pressed.connect(_run_cell_action)
	add_child(_cell_menu)
	var map_actions := HBoxContainer.new()
	map_panel.add_child(map_actions)
	_world_actions.append(_button(map_actions, "Frame World", _grid.frame_world))
	_world_actions.append(_button(map_actions, "Go to Entry", _go_to_entry))
	_world_actions.append(_button(map_actions, "Go to Cell…", _open_cell_jump))
	var regions := MenuButton.new()
	regions.text = "Regions"
	regions.tooltip_text = "Edit a region starting from the selected grid square."
	regions.get_popup().add_item("Add Region…", RegionDialog.RegionAction.ADD)
	regions.get_popup().add_item("Move Region…", RegionDialog.RegionAction.MOVE)
	regions.get_popup().add_item("Assign Scene in Region…", RegionDialog.RegionAction.ASSIGN)
	regions.get_popup().id_pressed.connect(func(action:int): _navigate.call(_open_region.bind(action)))
	map_actions.add_child(regions)
	_world_actions.append(regions)
	var help := Label.new()
	help.text = "Shift-drag to select a region  ·  Middle-drag to pan  ·  Scroll to zoom"
	help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	help.tooltip_text = "Click or use the arrow keys to select a cell. Double-click or press Enter to open it. Shift-drag to choose a region to edit, or use Shift+arrow keys and Enter. Right-click for cell actions."
	map_panel.add_child(help)

	var cell_panel := VBoxContainer.new()
	cell_panel.custom_minimum_size.x = 310
	content.add_child(cell_panel)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cell_panel.add_child(scroll)
	var detail := VBoxContainer.new()
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(detail)
	var browser_header := HBoxContainer.new()
	browser.add_child(browser_header)
	_label(browser_header, "Cells")
	_cell_count = Label.new()
	_cell_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cell_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	browser_header.add_child(_cell_count)
	_search = LineEdit.new()
	_search.placeholder_text = "Filter cells…"
	_search.tooltip_text = "Filter by cell ID, coordinate, or scene path. All words must match."
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_query:String): _refresh_cells())
	browser.add_child(_search)
	_cell_filter = OptionButton.new()
	_cell_filter.add_item("All Cells", CellFilter.ALL)
	_cell_filter.add_item("Exteriors", CellFilter.EXTERIORS)
	_cell_filter.add_item("Interiors", CellFilter.INTERIORS)
	_cell_filter.add_item("Needs Scene", CellFilter.NEEDS_SCENE)
	_cell_filter.item_selected.connect(func(_index:int): _refresh_cells())
	browser.add_child(_cell_filter)
	EditorInterface.get_resource_filesystem().filesystem_changed.connect(func():
		if world and _cell_filter.get_selected_id() == CellFilter.NEEDS_SCENE:
			_refresh_cells()
	)
	_cells = ItemList.new()
	_cells.custom_minimum_size.y = 110
	_cells.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cells.item_selected.connect(_select_list_item)
	_cells.item_activated.connect(_open_list_item)
	browser.add_child(_cells)
	_label(detail, "Cell ID")
	_id = LineEdit.new()
	detail.add_child(_id)
	var coords := HBoxContainer.new()
	detail.add_child(coords)
	_x = _coordinate(coords, "X")
	_z = _coordinate(coords, "Z")
	_label(detail, "Cell scene")
	var path := HBoxContainer.new()
	detail.add_child(path)
	_scene = LineEdit.new()
	_scene.placeholder_text = "res://worlds/cell.tscn"
	_scene.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene.text_changed.connect(_refresh_scene_use)
	path.add_child(_scene)
	_world_actions.append(_button(path, "Browse…", _pick_file.bind("scene")))
	var cell_tools := HBoxContainer.new()
	detail.add_child(cell_tools)
	_scene_use = _button(cell_tools, "Scene Use", _show_scene_usage)
	_scene_use.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_scene_use.tooltip_text = "Find cells in this world that have been assigned this scene."
	_duplicate_cell = _button(cell_tools, "Duplicate Cell…", _navigate.bind(_open_cell_duplicate))
	_duplicate_cell.tooltip_text = "Copy this cell's settings to another square and reuse its scene."
	var scene_actions := HBoxContainer.new()
	detail.add_child(scene_actions)
	_world_actions.append(_button(scene_actions, "New Scene…", _pick_file.bind("new_scene")))
	_world_actions.append(_button(scene_actions, "Terrain…", _new_terrain))
	var copy_scene := _button(scene_actions, "Copy Scene…", _copy_scene)
	copy_scene.tooltip_text = "Copy the saved cell scene. External resources stay linked."
	_world_actions.append(copy_scene)
	var edit_actions := HBoxContainer.new()
	detail.add_child(edit_actions)
	_world_actions.append(_button(edit_actions, "Open Scene", _open_scene))
	_world_actions.append(_button(edit_actions, "Sculpt Terrain", _open_scene_then.bind(_select_terrain)))
	_world_actions.append(_button(edit_actions, "World Objects", _open_palette))
	_world_actions.append(_button(edit_actions, "Bake & Check Navigation", _bake_navigation))
	var terrain_actions := HBoxContainer.new()
	terrain_actions.visible = HTerrainCell.is_installed()
	detail.add_child(terrain_actions)
	var unique_terrain := _button(terrain_actions, "Make Terrain Unique", _make_terrain_unique)
	unique_terrain.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	unique_terrain.tooltip_text = "Assign a private copy of the saved HTerrain maps to this scene."
	_world_actions.append(unique_terrain)
	_check_terrain_edges = _button(terrain_actions, "Check Terrain Edges", _audit_terrain_edges)
	_check_terrain_edges.tooltip_text = "Compare the saved borders of this terrain with its exterior neighbors."
	_interior = CheckBox.new()
	_interior.text = "Interior (excluded from streaming)"
	detail.add_child(_interior)
	var actions := HBoxContainer.new()
	cell_panel.add_child(actions)
	_apply = _button(actions, "Add Cell", _apply_form)
	_entry = _button(actions, "Set Entry", _navigate.bind(_set_entry))
	_remove = _button(actions, "Remove Cell", _navigate.bind(_remove_cell))
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_scene_usage = AcceptDialog.new()
	_scene_usage.title = "Scene Use in This World"
	_scene_usage.ok_button_text = "Close"
	add_child(_scene_usage)
	var usage_content := VBoxContainer.new()
	_scene_usage.add_child(usage_content)
	_scene_usage_title = Label.new()
	_scene_usage_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	usage_content.add_child(_scene_usage_title)
	_scene_usage_cells = ItemList.new()
	_scene_usage_cells.custom_minimum_size = Vector2(420, 150)
	_scene_usage_cells.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scene_usage_cells.item_activated.connect(_locate_scene_use)
	usage_content.add_child(_scene_usage_cells)
	_locate_scene_user = _scene_usage.add_button("Locate Cell", false, &"locate")
	_replace_scene_users = _scene_usage.add_button("Replace in All…", false, &"replace")
	_replace_scene_users.tooltip_text = "Choose a replacement 3D scene for every listed cell in this world."
	_scene_usage.custom_action.connect(func(action:StringName):
		if action == &"replace":
			_scene_usage.hide()
			_navigate.call(_choose_scene_replacement.bind(_usage_key))
			return
		var selected := _scene_usage_cells.get_selected_items()
		if not selected.is_empty():
			_locate_scene_use(selected[0])
	)
	_validation = AcceptDialog.new()
	_validation.title = "World Validation"
	_validation.ok_button_text = "Close"
	add_child(_validation)
	var validation_content := VBoxContainer.new()
	_validation.add_child(validation_content)
	_validation_summary = Label.new()
	validation_content.add_child(_validation_summary)
	_issues = ItemList.new()
	_issues.custom_minimum_size = Vector2(450, 180)
	_issues.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_issues.item_selected.connect(_show_validation_issue)
	_issues.item_activated.connect(_focus_issue)
	validation_content.add_child(_issues)
	_validation_detail = TextEdit.new()
	_validation_detail.custom_minimum_size.y = 84
	_validation_detail.editable = false
	_validation_detail.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	validation_content.add_child(_validation_detail)
	_locate_issue = _validation.add_button("Locate Cell", false, &"locate")
	_match_edge = _validation.add_button("Match This Edge…", false, &"match_edge")
	_match_edge.hide()
	_validation.custom_action.connect(func(action:StringName):
		var selected := _issues.get_selected_items()
		if selected.is_empty():
			return
		if action == &"match_edge":
			_request_terrain_match(selected[0])
		else:
			_focus_issue(selected[0])
	)
	_match_edge_dialog = ConfirmationDialog.new()
	_match_edge_dialog.title = "Match Terrain Edge"
	_match_edge_dialog.ok_button_text = "Match Edge"
	_match_edge_dialog.dialog_autowrap = true
	_match_edge_dialog.confirmed.connect(_confirm_terrain_match)
	_match_edge_dialog.canceled.connect(func(): _pending_edge_match = {})
	add_child(_match_edge_dialog)
	_discard = ConfirmationDialog.new()
	_discard.title = "Discard Cell Edits?"
	_discard.dialog_text = "Apply the cell to keep its edits, or discard them and continue."
	_discard.ok_button_text = "Discard Edits"
	_discard.confirmed.connect(_discard_edits)
	_discard.canceled.connect(func(): _pending_navigation = Callable())
	add_child(_discard)
	_save_before_switch = ConfirmationDialog.new()
	_save_before_switch.title = "Save World Layout?"
	_save_before_switch.dialog_text = "The current world has applied cell changes that are still unsaved."
	_save_before_switch.ok_button_text = "Save and Continue"
	_save_before_switch.add_button("Continue Without Saving", true, &"leave")
	_save_before_switch.confirmed.connect(_save_and_switch)
	_save_before_switch.custom_action.connect(_leave_world)
	_save_before_switch.canceled.connect(func(): _pending_world_switch = Callable())
	add_child(_save_before_switch)
	_draft_timer = Timer.new()
	_draft_timer.one_shot = true
	_draft_timer.wait_time = 0.4
	_draft_timer.timeout.connect(_persist_layout_draft)
	add_child(_draft_timer)
	_draft_dialog = ConfirmationDialog.new()
	_draft_dialog.title = "Recover World Layout"
	_draft_dialog.ok_button_text = "Recover Draft"
	_draft_dialog.dialog_hide_on_ok = false
	_draft_dialog.add_button("Discard Draft", true, &"discard")
	_copy_draft_button = _draft_dialog.add_button("Save Draft as New World…", false, &"copy")
	_draft_dialog.custom_action.connect(func(choice:StringName):
		if choice == &"copy":
			_choose_layout_draft_copy()
		else:
			_discard_layout_draft()
	)
	_draft_dialog.confirmed.connect(_recover_layout_draft)
	add_child(_draft_dialog)
	_save_conflict = ConfirmationDialog.new()
	_save_conflict.title = "World File Changed"
	_save_conflict.ok_button_text = "Open Saved World"
	_save_conflict.dialog_hide_on_ok = false
	_save_conflict.confirmed.connect(_open_changed_world)
	add_child(_save_conflict)
	_build_cell_jump()
	_region = RegionDialog.new()
	_region.region_confirmed.connect(_create_region)
	_region.move_confirmed.connect(_move_region)
	_region.assignment_confirmed.connect(_assign_region_scene)
	add_child(_region)
	_instance_search = InstanceSearch.new()
	_instance_search.refresh_requested.connect(_resume_world_search)
	_instance_search.locate_requested.connect(_request_world_instance)
	add_child(_instance_search)
	_reload()


func edit(definition:WorldspaceDefinition, coords:Variant = null) -> void:
	if world == definition:
		if coords is Vector2i and coords != _selection:
			_navigate.call(_focus_cell.bind(coords))
		elif not _draft.is_empty():
			_show_layout_draft.call_deferred(world)
		return
	_navigate.call(_switch_world.bind(func():
		_edit_world(definition)
		if coords is Vector2i:
			_focus_cell(coords)
	))


func _edit_world(definition:WorldspaceDefinition) -> void:
	if world == definition:
		if not _draft.is_empty():
			_show_layout_draft.call_deferred(world)
		return
	if not _draft_timer.is_stopped():
		_persist_layout_draft()
	_draft_dialog.hide()
	_save_conflict.hide()
	_region.hide()
	_instance_search.reset_search()
	_match_edge_dialog.hide()
	_pending_edge_match = {}
	_opening_scene = ""
	_on_scene_opened = Callable()
	if world and world.changed.is_connected(_layout_changed):
		world.changed.disconnect(_layout_changed)
	world = definition
	_palette.set_world_available(world != null)
	scene_opened(EditorInterface.get_edited_scene_root())
	if world:
		world.changed.connect(_layout_changed)
	_remember_saved_layout()
	_search.set_text("")
	_cell_filter.select(0)
	_selection = Vector2i.ZERO
	if world:
		for cell in world.cells:
			if cell == null:
				continue
			_selection = cell.grid_position
			if world.entry_cell.is_empty() or cell.id == world.entry_cell:
				break
	_grid.world = world
	_reload()
	_grid.frame_world()
	_status.text = "Select a grid square to add or edit a cell." if world else "Open or create a worldspace resource."
	_open_layout_draft()


func _draft_world_path() -> String:
	if world and world.resource_path.begins_with("res://") and not world.resource_path.contains("::"):
		return world.resource_path
	return ""


func _open_layout_draft() -> void:
	var path := _draft_world_path()
	_draft_hash = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	_draft = LayoutDraft.read(path) if not path.is_empty() else {}
	_can_write_draft = not _draft_hash.is_empty() and _draft.is_empty()
	if _draft.is_empty():
		return
	var compatible:bool = _draft.base_hash == _draft_hash
	_draft_dialog.get_ok_button().disabled = not compatible
	_draft_dialog.get_ok_button().visible = compatible
	_copy_draft_button.visible = not compatible
	if compatible:
		_draft_dialog.dialog_text = "Recover applied layout edits for %s?" % path.get_file()
	else:
		_show_changed_world_draft()
	_show_layout_draft.call_deferred(world)


func _show_layout_draft(owner:WorldspaceDefinition) -> void:
	if world == owner and not _draft.is_empty() and not _has_unsaved_layout() and _form_values() == _original_form:
		_draft_dialog.popup_centered()
		if _copy_draft_button.visible:
			_copy_draft_button.grab_focus()


func _layout_changed() -> void:
	_reload()
	if _can_write_draft:
		_draft_timer.start()


func _persist_layout_draft() -> bool:
	_draft_timer.stop()
	if not _can_write_draft:
		return false
	var path := _draft_world_path()
	if path.is_empty():
		return false
	var result := LayoutDraft.write(world, _draft_hash, _selection) if _has_unsaved_layout() else LayoutDraft.remove(path)
	if result != OK:
		_status.text = "Could not update the local world draft (%s)." % error_string(result)
	return result == OK


func _prompt_changed_world_save(path:String, exists:bool) -> void:
	_save_before_switch.hide()
	_status.text = "World save stopped because %s changed on disk." % path.get_file()
	var message := "The saved world changed on disk."
	if not exists:
		message = "The world file has been moved or removed."
	if _has_unsaved_layout():
		if not _persist_layout_draft():
			_save_conflict.dialog_text = message + "\nThe open layout still has edits that could not be written to a recovery draft."
			_save_conflict.get_ok_button().disabled = true
			_save_conflict.popup_centered()
			return
		message += "\nYour applied changes are in a local recovery draft."
	if exists:
		message += "\nOpen the saved version to continue."
	_save_conflict.dialog_text = message
	_save_conflict.get_ok_button().disabled = not exists
	_save_conflict.popup_centered()


func _open_changed_world() -> void:
	var path := _draft_world_path()
	if path.is_empty() or not FileAccess.file_exists(path):
		_save_conflict.dialog_text = "The saved world is unavailable. The open layout was kept."
		_save_conflict.get_ok_button().disabled = true
		return
	# Bypass the cache so a branch switch or external edit is read from disk.
	var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as WorldspaceDefinition
	if not saved:
		_save_conflict.dialog_text = "The file no longer contains a readable world layout. The open layout was kept."
		return
	if _has_unsaved_layout() and not _persist_layout_draft():
		_save_conflict.dialog_text = "The local draft could not be written. The open layout was kept."
		return
	if not _draft_timer.is_stopped():
		_persist_layout_draft()
	var coords := _selection
	saved.take_over_path(path)
	_edit_world(saved)
	_focus_cell(coords)


func _discard_layout_draft() -> void:
	var result := LayoutDraft.remove(_draft_world_path())
	if result != OK:
		_draft_dialog.dialog_text = "Could not discard the local draft (%s)." % error_string(result)
		return
	_draft = {}
	_can_write_draft = not _draft_hash.is_empty()
	_draft_dialog.hide()


func _recover_layout_draft() -> void:
	var path := _draft_world_path()
	if _draft.is_empty():
		return
	if not FileAccess.file_exists(path) or _draft.base_hash != FileAccess.get_sha256(path):
		_show_changed_world_draft()
		return
	_can_write_draft = true
	var draft := _draft
	_draft = {}
	_draft_dialog.hide()
	_commit("Recover World Layout", draft.cells, draft.entry, draft.selection, draft)
	_status.text = "Recovered the local draft. Save World to write the layout to disk."


func _show_changed_world_draft() -> void:
	_draft_dialog.get_ok_button().disabled = true
	_draft_dialog.get_ok_button().hide()
	_copy_draft_button.show()
	_draft_dialog.dialog_text = "The saved world changed. Save the draft as a separate world to review its cells.\nThe copy shares the cell scenes and needs its own door arrival host."
	if _draft.world_settings.is_empty():
		_draft_dialog.dialog_text += "\nThis older draft uses the current world's cell size and streaming settings."
	if _draft_dialog.visible:
		_copy_draft_button.grab_focus()


func _choose_layout_draft_copy() -> void:
	if _draft.is_empty():
		return
	_pick_file("new_draft_world", _save_layout_draft_copy.bind(world, _draft), "Save Draft as New World")


func _save_layout_draft_copy(path:String, source:WorldspaceDefinition, draft:Dictionary) -> void:
	if world != source or _draft.is_empty() or _draft != draft:
		return
	if not path.begins_with("res://") or path.get_extension().to_lower() not in ["tres", "res"] or FileAccess.file_exists(path):
		_draft_dialog.dialog_text = "Choose a new .tres or .res file for the recovered world."
		return
	var id := StringName(path.get_file().get_basename().to_snake_case())
	if id.is_empty() or id == source.id:
		_draft_dialog.dialog_text = "Choose a filename that gives the recovered world a different world ID."
		return
	var definition := WorldspaceDefinition.new()
	definition.id = id
	definition.cells = draft.cells
	definition.entry_cell = draft.entry
	var settings:Dictionary = draft.world_settings
	definition.cell_size = settings.get("cell_size", source.cell_size)
	definition.active_radius = settings.get("active_radius", source.active_radius)
	definition.preload_radius = settings.get("preload_radius", source.preload_radius)
	definition.actor_fade_distance = settings.get("actor_fade_distance", source.actor_fade_distance)
	# The exported layout needs its own streamer host before capturing door arrivals.
	var error := ResourceSaver.save(definition, path)
	if error != OK:
		_draft_dialog.dialog_text = "Could not save the recovered world (%s)." % error_string(error)
		return
	definition.take_over_path(path)
	EditorInterface.get_resource_filesystem().update_file(path)
	_edit_world(definition)
	_focus_cell(draft.selection)
	_status.text = "Opened recovered world %s. The original draft is still available." % path.get_file()


func _exit_tree() -> void:
	if is_instance_valid(_draft_timer) and not _draft_timer.is_stopped():
		_persist_layout_draft()


func _reload() -> void:
	_refresh_heading()
	for button in _world_actions:
		button.disabled = world == null
	_search.editable = world != null
	_cell_filter.disabled = world == null
	_rebuild_cell_rows()
	_grid.rebuild_layout()
	_refresh_cells()
	_select(_selection)


func _refresh_heading() -> void:
	_heading.text = "%s   ·   %s m cells" % [world.id, world.cell_size] if world else "No world open"
	if _has_unsaved_layout():
		_heading.text += " *"
	_heading.tooltip_text = world.resource_path if world else ""
	if world and world.door_arrival_host:
		_heading.tooltip_text += "\nDoor arrival host · %s" % world.door_arrival_host.scene_path


func _remember_saved_layout() -> void:
	_saved_cells.clear()
	if world:
		_saved_cells.assign(world.cells)
	_saved_entry = world.entry_cell if world else &""
	_saved_arrival_host = world.door_arrival_host if world else null


func _has_unsaved_layout() -> bool:
	return world != null and (world.entry_cell != _saved_entry or world.cells != _saved_cells
		or world.door_arrival_host != _saved_arrival_host)


func set_door_arrival_host(definition:WorldspaceDefinition, host:DoorArrivalHost) -> bool:
	if definition == world and _form_values() != _original_form:
		_status.text = "Apply the cell edits before changing the door arrival host."
		return false
	var current := definition.door_arrival_host
	if current == host or (current and host and current.scene_path == host.scene_path
		and current.streamer_path == host.streamer_path and current.transform.is_equal_approx(host.transform)):
		return true
	undo.create_action("Set Door Arrival Host" if host else "Clear Door Arrival Host", UndoRedo.MERGE_DISABLE, definition)
	undo.add_do_property(definition, &"door_arrival_host", host)
	undo.add_do_method(definition, &"emit_changed")
	undo.add_undo_property(definition, &"door_arrival_host", current)
	undo.add_undo_method(definition, &"emit_changed")
	undo.commit_action()
	if definition == world:
		_status.text = "Save World to keep the door arrival host change."
	return true


func resource_saved(resource:Resource) -> void:
	if world == resource:
		_remember_saved_layout()
		if _can_write_draft:
			_persist_layout_draft()
		var path := _draft_world_path()
		_draft_hash = FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
		_can_write_draft = not _draft_hash.is_empty() and _draft.is_empty()
		_refresh_heading()


func _rebuild_cell_rows() -> void:
	_cell_rows.clear()
	_cell_labels.clear()
	_cell_search_text.clear()
	_scene_rows.clear()
	if world == null:
		return
	for cell in world.cells:
		if cell == null:
			continue
		var coords := "%d, %d" % [cell.grid_position.x, cell.grid_position.y]
		var kind := "Exterior"
		if cell.interior:
			kind = "Interior"
		elif cell.id == world.entry_cell and not cell.id.is_empty():
			kind = "Entry"
		var label := "%s   [%s]   %s" % [cell.id, coords, kind]
		var key := _scene_key(cell.scene_path)
		if not key.is_empty():
			var rows:Array = _scene_rows.get_or_add(key, [])
			rows.append(_cell_rows.size())
		_cell_rows.append(cell)
		_cell_labels.append(label)
		_cell_search_text.append((label + " " + cell.scene_path).to_lower())


func _refresh_cells() -> void:
	_cells.clear()
	_visible_rows.clear()
	var terms := _search.text.to_lower().split(" ", false)
	var filter := _cell_filter.get_selected_id()
	var scene_exists:Dictionary[String, bool] = {}
	for row in _cell_rows.size():
		var cell := _cell_rows[row]
		if not _matches_cell_text(_cell_search_text[row], terms):
			continue
		match filter:
			CellFilter.EXTERIORS:
				if cell.interior:
					continue
			CellFilter.INTERIORS:
				if not cell.interior:
					continue
			CellFilter.NEEDS_SCENE:
				var path := _scene_key(cell.scene_path)
				if not path.is_empty():
					if not scene_exists.has(path):
						scene_exists[path] = ResourceLoader.exists(path, "PackedScene")
					if scene_exists[path]:
						continue
		var index := _cells.add_item(_cell_labels[row])
		var coords := cell.grid_position
		_cells.set_item_metadata(index, coords)
		_cells.set_item_tooltip(index, cell.scene_path if not cell.scene_path.is_empty() else "No cell scene assigned")
		if not _visible_rows.has(coords):
			_visible_rows[coords] = index
	var total := _cell_rows.size()
	var filtering := filter != CellFilter.ALL or not terms.is_empty()
	_cell_count.text = "%d / %d" % [_cells.item_count, total] if filtering else str(total)
	_grid.set_cell_filter(filtering, _visible_rows)
	_sync_list_selection()


func _matches_cell_text(text:String, terms:PackedStringArray) -> bool:
	for term in terms:
		if not text.contains(term):
			return false
	return true


func _select(coords:Vector2i) -> void:
	_selection = coords
	_grid.selection = coords if world else null
	_grid.queue_redraw()
	var cell := world.get_cell(coords) if world else null
	_id.text = String(cell.id) if cell else ("cell_%d_%d" % [coords.x, coords.y] if world else "")
	_x.set_value_no_signal(coords.x)
	_z.set_value_no_signal(coords.y)
	_set_scene_path(cell.scene_path if cell else "")
	_interior.set_pressed_no_signal(cell != null and cell.interior)
	_apply.text = "Update Cell" if cell else "Add Cell"
	_apply.disabled = world == null
	_remove.disabled = cell == null
	_duplicate_cell.disabled = cell == null
	_entry.disabled = cell == null or cell.interior or cell.id.is_empty() or world.entry_cell == cell.id
	var interior := cell != null and cell.interior
	_check_terrain_edges.disabled = cell == null or interior or cell.scene_path.strip_edges().is_empty()
	_preview.text = "Preview Interior" if interior else "Preview World"
	_preview.tooltip_text = "Fly through the saved interior scene." if interior else "Preview streaming around the selected square."
	_original_form = _form_values()
	_sync_list_selection()


func _sync_list_selection() -> void:
	_cells.deselect_all()
	if _visible_rows.has(_selection):
		_cells.select(_visible_rows[_selection])


func _select_list_item(index:int) -> void:
	var coords:Vector2i = _cells.get_item_metadata(index)
	if coords != _selection:
		_sync_list_selection()
		_navigate.call(_focus_cell.bind(coords))


func _open_list_item(index:int) -> void:
	var coords:Vector2i = _cells.get_item_metadata(index)
	if coords == _selection:
		_open_scene()


func _focus_cell(coords:Vector2i) -> void:
	_grid.focus_cell(coords)
	_select(coords)
	_status.text = "Selected cell (%d, %d)." % [coords.x, coords.y]


func find_asset_uses(source:String) -> void:
	_find_world_instances(_scene_key(source), true)


func _resume_world_search() -> void:
	_find_world_instances(_instance_search.source_filter)


func _find_world_instances(source:String = "", reset_query:bool = false) -> void:
	if not world:
		return
	var scenes:Dictionary[String, Array] = {}
	for cell in world.cells:
		if not cell:
			continue
		var path := _scene_key(cell.scene_path)
		if path.is_empty():
			continue
		var coords := cell.grid_position
		var label := "%s · %d, %d" % [cell.id, coords.x, coords.y]
		var locations:Array = scenes.get_or_add(path, [])
		locations.append({coords = coords, label = label, search = ("%s %d,%d" % [label, coords.x, coords.y]).to_lower()})
	_instance_search.open_search(scenes, source, reset_query)


func _request_world_instance(coords:Vector2i, path:String, node_path:NodePath, identity:Dictionary) -> void:
	_navigate.call(_locate_world_instance.bind(coords, path, node_path, identity))


func _locate_world_instance(coords:Vector2i, path:String, node_path:NodePath, identity:Dictionary) -> void:
	var cell := world.get_cell(coords) if world else null
	if not cell or _scene_key(cell.scene_path) != path:
		_status.text = "The cell assignment changed. Refresh Find in World and try again."
		return
	_focus_cell(coords)
	_open_scene_then(_select_world_instance.bind(node_path, identity))


func _select_world_instance(_path:String, node_path:NodePath, identity:Dictionary) -> void:
	var root := EditorInterface.get_edited_scene_root()
	var node := root.get_node_or_null(node_path) if root else null
	if not node or node.scene_file_path != identity.source:
		_status.text = "The object moved or changed. Save the cell scene and refresh Find in World."
		return
	if not identity.type.is_empty():
		var script := node.get_script() as Script
		var script_path := script.resource_path if script else ""
		if node.get_class() != identity.type or script_path != identity.script:
			_status.text = "The object moved or changed. Save the cell scene and refresh Find in World."
			return
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(node)
	EditorInterface.edit_node(node)


func _step_to_cell(coords:Vector2i) -> void:
	_grid.reveal_cell(coords)
	_select(coords)


func _request_grid_open(coords:Vector2i) -> void:
	if world and world.get_cell(coords):
		_navigate.call(_open_grid_scene.bind(coords))


func _open_grid_scene(coords:Vector2i) -> void:
	_select(coords)
	_open_scene()


func _request_cell_menu(coords:Vector2i, screen_position:Vector2i) -> void:
	if not world:
		return
	if coords == _selection:
		_open_cell_menu(coords, screen_position)
	else:
		_navigate.call(_open_cell_menu.bind(coords, screen_position))


func _open_cell_menu(coords:Vector2i, screen_position:Vector2i) -> void:
	if coords != _selection:
		_select(coords)
	var cell := world.get_cell(coords)
	_cell_menu.clear()
	if cell:
		var scene_path := _scene_key(_scene.text)
		var has_scene := not scene_path.is_empty() and ResourceLoader.exists(scene_path, "PackedScene")
		_cell_menu.add_item("Open Scene", CellAction.OPEN)
		_cell_menu.set_item_disabled(_cell_menu.get_item_index(CellAction.OPEN), not has_scene)
		_cell_menu.add_item("Preview Interior" if cell.interior else "Preview World", CellAction.PREVIEW)
		_cell_menu.set_item_disabled(_cell_menu.get_item_index(CellAction.PREVIEW), not has_scene)
		_cell_menu.add_item("Scene Use", CellAction.USES)
		_cell_menu.set_item_disabled(_cell_menu.get_item_index(CellAction.USES), scene_path.is_empty())
		_cell_menu.add_separator()
		_cell_menu.add_item("Duplicate Cell…", CellAction.DUPLICATE)
		_cell_menu.add_item("Set as Entry Cell", CellAction.SET_ENTRY)
		_cell_menu.set_item_disabled(_cell_menu.get_item_index(CellAction.SET_ENTRY), _entry.disabled)
	else:
		_cell_menu.add_item("Assign Existing Scene…", CellAction.ASSIGN)
		_cell_menu.add_item("New Cell Scene…", CellAction.NEW_SCENE)
		_cell_menu.add_item("Create Terrain…", CellAction.NEW_TERRAIN)
	_cell_menu.reset_size()
	_cell_menu.position = screen_position
	_cell_menu.popup()


func _run_cell_action(id:int) -> void:
	_cell_menu.hide()
	match id:
		CellAction.OPEN: _open_scene()
		CellAction.PREVIEW: _preview_world()
		CellAction.USES: _show_scene_usage()
		CellAction.DUPLICATE: _navigate.call(_open_cell_duplicate)
		CellAction.SET_ENTRY: _navigate.call(_set_entry)
		CellAction.ASSIGN: _pick_file("scene")
		CellAction.NEW_SCENE: _pick_file("new_scene")
		CellAction.NEW_TERRAIN: _new_terrain()


func _go_to_entry() -> void:
	for cell in world.cells:
		if cell != null and not cell.interior and not world.entry_cell.is_empty() and cell.id == world.entry_cell:
			_navigate.call(_focus_cell.bind(cell.grid_position))
			return
	_status.text = "Select an exterior cell and click Set Entry first."


func _build_cell_jump() -> void:
	_jump = ConfirmationDialog.new()
	_jump.title = "Go to Cell"
	_jump.ok_button_text = "Go to Cell"
	_jump.dialog_hide_on_ok = false
	_jump.confirmed.connect(_accept_cell_jump)
	add_child(_jump)
	var layout := VBoxContainer.new()
	layout.custom_minimum_size.x = 320
	_jump.add_child(layout)
	var axes := HBoxContainer.new()
	layout.add_child(axes)
	_jump_x = _jump_field(axes, "X")
	_jump_z = _jump_field(axes, "Z")
	_jump_status = Label.new()
	_jump_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	layout.add_child(_jump_status)


func _jump_field(axes:Control, axis:String) -> LineEdit:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	axes.add_child(column)
	_label(column, axis)
	var field := LineEdit.new()
	field.text_changed.connect(func(_text:String): _refresh_cell_jump())
	_jump.register_text_enter(field)
	column.add_child(field)
	return field


func _open_cell_jump() -> void:
	if not world:
		return
	_duplicate_source = null
	_show_coordinate_dialog(_selection, "Go to Cell")


func _open_cell_duplicate() -> void:
	_duplicate_source = world.get_cell(_selection) if world else null
	if not _duplicate_source:
		return
	var destination := _selection
	for offset:Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		var column := _selection.x + offset.x
		var row := _selection.y + offset.y
		if Grid.coordinates_in_bounds(column, row) and world.get_cell(Vector2i(column, row)) == null:
			destination = Vector2i(column, row)
			break
	_show_coordinate_dialog(destination, "Duplicate Cell")


func _show_coordinate_dialog(coords:Vector2i, action:String) -> void:
	_jump.title = action
	_jump.ok_button_text = action
	_jump_x.text = str(coords.x)
	_jump_z.text = str(coords.y)
	_refresh_cell_jump()
	_jump.popup_centered_clamped(Vector2i(360, 152), 0.85)
	_jump_x.grab_focus()
	_jump_x.select_all()


func _jump_coordinates() -> Variant:
	return Grid.parse_coordinates(_jump_x.text, _jump_z.text)


func _refresh_cell_jump() -> void:
	var coords:Variant = _jump_coordinates()
	_jump.get_ok_button().disabled = coords == null
	if coords == null:
		_jump_status.text = "Enter valid whole-number coordinates."
	else:
		var cell := world.get_cell(coords) if world else null
		if _duplicate_source:
			_jump.get_ok_button().disabled = cell != null
			_jump_status.text = "Occupied by %s" % cell.id if cell else "Empty square · Reuses the source scene"
		else:
			_jump_status.text = "Cell %s" % cell.id if cell else "Empty square"


func _accept_cell_jump() -> void:
	var coords:Variant = _jump_coordinates()
	if not world or coords == null or not _jump.visible:
		return
	if _duplicate_source:
		_duplicate_at(coords)
		return
	_jump.hide()
	if coords == _selection:
		_grid.focus_cell(coords)
	else:
		_navigate.call(_focus_cell.bind(coords))


func _duplicate_at(coords:Vector2i) -> void:
	if world.get_cell(coords):
		_refresh_cell_jump()
		return
	var source := _duplicate_source
	_duplicate_source = null
	_jump.hide()
	if world.get_cell(source.grid_position) != source:
		_status.text = "The source cell changed. Select it again before duplicating."
		return
	var copy := source.duplicate() as CellDefinition
	var rows := world.cells.duplicate()
	var used_ids:Dictionary[StringName, bool] = {}
	for cell:CellDefinition in rows:
		if cell:
			used_ids[cell.id] = true
	var base := String(source.id) + "_copy" if not source.id.is_empty() else "cell_%d_%d" % [coords.x, coords.y]
	var id := StringName(base)
	var suffix := 2
	while used_ids.has(id):
		id = StringName("%s_%d" % [base, suffix])
		suffix += 1
	copy.id = id
	copy.grid_position = coords
	rows.append(copy)
	_selection = coords
	_grid.focus_cell(coords)
	_commit("Duplicate World Cell", rows, world.entry_cell)
	_status.text = "Duplicated %s. Save World to keep the new cell." % source.id


func _open_region(action:RegionDialog.RegionAction = RegionDialog.RegionAction.ADD) -> void:
	if world:
		_region.open_for(world, _selection, action)


func _open_selected_region(owner:WorldspaceDefinition, start:Vector2i, corner:Vector2i) -> void:
	if world and world == owner:
		_region.open_for(world, start, RegionDialog.RegionAction.MOVE, corner)


func _create_region(owner:WorldspaceDefinition, coords:Array[Vector2i], scene_path:String) -> void:
	if world != owner or coords.is_empty():
		return
	var rows := world.cells.duplicate()
	var used_ids:Dictionary[StringName, bool] = {}
	for cell in rows:
		if cell:
			used_ids[cell.id] = true
	for position in coords:
		var cell := CellDefinition.new()
		var base := "cell_%d_%d" % [position.x, position.y]
		var id := StringName(base)
		var suffix := 2
		while used_ids.has(id):
			id = StringName("%s_%d" % [base, suffix])
			suffix += 1
		used_ids[id] = true
		cell.id = id
		cell.grid_position = position
		cell.scene_path = scene_path
		rows.append(cell)
	_commit("Add Exterior Region", rows, world.entry_cell)
	_status.text = "Added %d exterior cells. Save World to keep the region." % coords.size()


func _move_region(owner:WorldspaceDefinition, start:Vector2i, corner:Vector2i, offset:Vector2i) -> void:
	if world != owner or _form_values() != _original_form:
		return
	var plan := RegionDialog.plan_move(world, start, corner, offset)
	if plan.has("error"):
		_status.text = plan.error
		return
	var moves:Dictionary[Vector2i, Vector2i] = plan.moves
	var rows:Array[CellDefinition] = world.cells.duplicate()
	for index in rows.size():
		var cell := rows[index]
		if not cell or not moves.has(cell.grid_position):
			continue
		var relocated := cell.duplicate() as CellDefinition
		relocated.grid_position = moves[cell.grid_position]
		rows[index] = relocated
	_commit("Move Exterior Region", rows, world.entry_cell, moves.get(start, plan.destinations[0]))
	_status.text = "Moved %d %s. Save World to keep the region." % [moves.size(), "cell" if moves.size() == 1 else "cells"]


func _assign_region_scene(owner:WorldspaceDefinition, targets:Array[CellDefinition], path:String) -> void:
	if world != owner or _form_values() != _original_form or targets.is_empty():
		return
	_commit_scene_assignments(path, targets, "Assign Scene in Region")
	_status.text = "Updated scene assignments in %d %s. Save World to keep the region." % [
		targets.size(), "cell" if targets.size() == 1 else "cells"]


func _form_values() -> Array:
	return [_id.text, _x.value, _z.value, _scene.text, _interior.button_pressed]


func _navigate(action:Callable) -> void:
	if world and _form_values() != _original_form:
		_pending_navigation = action
		_discard.popup_centered()
	else:
		action.call()


func _discard_edits() -> void:
	var action := _pending_navigation
	_pending_navigation = Callable()
	if action.is_valid():
		_select(_selection)
		action.call()


func _switch_world(action:Callable) -> void:
	if _has_unsaved_layout():
		_pending_world_switch = action
		_save_before_switch.get_ok_button().disabled = world.resource_path.is_empty() or world.resource_path.contains("::")
		_save_before_switch.popup_centered()
	else:
		action.call()


func _save_and_switch() -> void:
	if _save():
		_leave_world(&"leave")
	else:
		_pending_world_switch = Callable()


func _leave_world(_choice:StringName) -> void:
	var action := _pending_world_switch
	_pending_world_switch = Callable()
	_save_before_switch.hide()
	if action.is_valid():
		if _has_unsaved_layout():
			world.cells = _saved_cells.duplicate()
			world.entry_cell = _saved_entry
			world.door_arrival_host = _saved_arrival_host
			world.emit_changed()
			_draft_timer.stop()
			if _can_write_draft:
				_persist_layout_draft()
		action.call()


func _save_from_toolbar() -> void:
	if _form_values() != _original_form:
		_status.text = "Apply the cell edits before saving the world."
		return
	_save()


func _preview_world() -> void:
	if EditorInterface.is_playing_scene():
		_status.text = "Stop the running game before starting a preview."
		return
	if _form_values() != _original_form:
		_status.text = "Apply the cell edits before previewing."
		return
	var request := _preview_request()
	if not request:
		return
	var result := request.save(Preview.REQUEST)
	if result != OK:
		_status.text = "Could not write the preview request (%s)." % error_string(result)
		return
	EditorInterface.play_custom_scene("res://addons/skelerealms/tools/world_preview.tscn")


func _preview_request() -> ConfigFile:
	var request := ConfigFile.new()
	var cell := world.get_cell(_selection)
	if cell and cell.interior:
		if cell.scene_path.is_empty():
			_status.text = "Assign a valid 3D scene before previewing the interior."
			return null
		var problem := WorldspaceDefinition.check_cell_scene(cell.scene_path)
		if not problem.is_empty():
			_status.text = problem.detail
			return null
		request.set_value("preview", "interior_scene", cell.scene_path)
		request.set_value("preview", "interior_id", cell.id)
		return request
	if world.resource_path.is_empty() or world.resource_path.contains("::"):
		_status.text = "Save the worldspace as a standalone resource before previewing."
		return null
	if not world.validate_content().is_empty():
		_validate()
		return null
	if not _save():
		return null
	request.set_value("preview", "world", world.resource_path)
	request.set_value("preview", "cell", _selection)
	return request


func _apply_form() -> void:
	var coords := Vector2i(int(_x.value), int(_z.value))
	var id := StringName(_id.text.strip_edges())
	var scene_path := _scene.text.strip_edges()
	if id.is_empty():
		_status.text = "Enter a cell ID."
		return
	if not scene_path.is_empty():
		var problem := WorldspaceDefinition.check_cell_scene(scene_path)
		if not problem.is_empty():
			_status.text = problem.detail
			return
	var previous := world.get_cell(_selection)
	var cells := world.cells.duplicate()
	for cell in cells:
		if cell != null and cell != previous and (cell.id == id or cell.grid_position == coords):
			_status.text = "That cell ID or grid square is already in use."
			return
	var replacement := previous.duplicate() as CellDefinition if previous else CellDefinition.new()
	replacement.id = id
	replacement.grid_position = coords
	replacement.scene_path = scene_path
	replacement.interior = _interior.button_pressed
	var entry := world.entry_cell
	if previous:
		cells[cells.find(previous)] = replacement
		if entry == previous.id:
			entry = &"" if replacement.interior else id
	else:
		cells.append(replacement)
	_selection = coords
	_grid.focus_cell(coords)
	_commit("Update World Cell" if previous else "Add World Cell", cells, entry)


func _remove_cell() -> void:
	var cell := world.get_cell(_selection)
	if cell:
		var cells := world.cells.duplicate()
		cells.erase(cell)
		var entry := &"" if world.entry_cell == cell.id else world.entry_cell
		_commit("Remove World Cell", cells, entry)


func _set_entry() -> void:
	var cell := world.get_cell(_selection)
	if cell and not cell.interior and not cell.id.is_empty():
		_commit("Set World Entry Cell", world.cells, cell.id)


func _commit(action:String, cells:Array[CellDefinition], entry:StringName, focus:Variant = null, draft:Dictionary = {}) -> void:
	undo.create_action(action, UndoRedo.MERGE_DISABLE, world)
	undo.add_do_property(world, &"cells", cells)
	undo.add_do_property(world, &"entry_cell", entry)
	if draft.has("host"):
		undo.add_do_property(world, &"door_arrival_host", draft.host)
	undo.add_do_method(world, &"emit_changed")
	undo.add_undo_property(world, &"cells", world.cells)
	undo.add_undo_property(world, &"entry_cell", world.entry_cell)
	if draft.has("host"):
		undo.add_undo_property(world, &"door_arrival_host", world.door_arrival_host)
	undo.add_undo_method(world, &"emit_changed")
	if focus is Vector2i:
		undo.add_do_method(self, &"_focus_if_world", world, focus)
		undo.add_undo_method(self, &"_focus_if_world", world, _selection)
	undo.commit_action()
	_status.text = "World edited. Save World writes the resource to disk."


func _focus_if_world(owner:WorldspaceDefinition, coords:Vector2i) -> void:
	if world == owner:
		_focus_cell(coords)


func _pick_file(operation:String, on_selected:Callable = Callable(), dialog_title:String = "") -> void:
	var dialog := EditorFileDialog.new()
	dialog.access = FileDialog.ACCESS_RESOURCES
	var is_world := operation.ends_with("world")
	var creating := operation.begins_with("new") or operation == "copy_scene"
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if creating else FileDialog.FILE_MODE_OPEN_FILE
	if is_world:
		dialog.filters = PackedStringArray(["*.tres, *.res ; Worldspace resources"])
	else:
		dialog.filters = PackedStringArray(["*.tscn ; Scene"] if creating else ["*.tscn, *.scn, *.glb, *.gltf ; Scenes"])
	if operation == "copy_scene":
		var source := _scene_key(_scene.text)
		dialog.title = "Copy Cell Scene"
		dialog.current_dir = source.get_base_dir()
		dialog.current_file = source.get_file().get_basename() + "_copy.tscn"
	elif operation == "new_draft_world":
		var source := _draft_world_path()
		dialog.current_dir = source.get_base_dir()
		dialog.current_file = source.get_file().get_basename() + "_recovered.tres"
	if not dialog_title.is_empty():
		dialog.title = dialog_title
	dialog.file_selected.connect(on_selected if on_selected.is_valid() else _file_chosen.bind(operation))
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	var parent:Node = _draft_dialog if operation == "new_draft_world" else self
	parent.add_child(dialog)
	dialog.popup_centered_clamped(Vector2i(840, 560), 0.85)


func _file_chosen(path:String, operation:String) -> void:
	match operation:
		"open_world":
			var resource := ResourceLoader.load(path) as WorldspaceDefinition
			if resource:
				_edit_world(resource)
			else:
				_status.text = "This resource is not a WorldspaceDefinition."
		"new_world":
			if FileAccess.file_exists(path):
				_status.text = "Choose a new file for the worldspace."
				return
			var definition := WorldspaceDefinition.new()
			definition.id = StringName(path.get_file().get_basename().to_snake_case())
			if ResourceSaver.save(definition, path) == OK:
				definition.take_over_path(path)
				EditorInterface.get_resource_filesystem().update_file(path)
				_edit_world(definition)
			else:
				_status.text = "Could not create the worldspace."
		"scene":
			_set_scene_path(path)
		"copy_scene":
			_save_scene_copy(path)
		"new_terrain":
			var error := HTerrainCell.create_scene(path, world.cell_size)
			if error.is_empty():
				_set_scene_path(path)
				_status.text = "Terrain created. Apply the cell to assign it, then open the scene to sculpt."
			else:
				_status.text = error
		"new_scene":
			if FileAccess.file_exists(path):
				_status.text = "Choose a new file for the cell scene."
				return
			var scene := PackedScene.new()
			var node := Node3D.new()
			node.name = "Cell"
			var result := scene.pack(node)
			node.free()
			if result == OK and ResourceSaver.save(scene, path) == OK:
				EditorInterface.get_resource_filesystem().update_file(path)
				_set_scene_path(path)
				_status.text = "Scene created. Apply the cell to assign it to this world."
			else:
				_status.text = "Could not create the cell scene."


func _copy_scene() -> void:
	var source := _scene_key(_scene.text)
	if source.is_empty():
		_status.text = "Choose the cell scene you want to copy."
		return
	var problem := WorldspaceDefinition.check_cell_scene(source)
	if not problem.is_empty():
		_status.text = problem.detail
		return
	_pick_file("copy_scene")


func _save_scene_copy(path:String) -> void:
	if not path.begins_with("res://") or path.get_extension().to_lower() != "tscn":
		_status.text = "Choose a new .tscn file inside this project."
		return
	if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		_status.text = "Choose a new name for the copy. That path is already in use."
		return
	var source := _scene_key(_scene.text)
	if not FileAccess.file_exists(source):
		_status.text = "Save the source scene before making a copy."
		return
	# Read the saved scene without taking over the open scene's cached resource.
	var scene := ResourceLoader.load(source, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	if not scene or not scene.can_instantiate():
		_status.text = "The saved scene could not be read."
		return
	var result := ResourceSaver.save(scene, path)
	if result != OK:
		_status.text = "Could not save the scene copy (%s)." % error_string(result)
		return
	EditorInterface.get_resource_filesystem().update_file(path)
	_set_scene_path(path)
	_status.text = "Scene copied. Click %s to assign it. External resources stay linked." % _apply.text


func _set_scene_path(path:String) -> void:
	_scene.text = path
	_refresh_scene_use(path)


static func _scene_key(path:String) -> String:
	return WorldspaceDefinition.cell_scene_key(path)


func _refresh_scene_use(path:String) -> void:
	var key := _scene_key(path)
	var rows:Array = _scene_rows.get(key, [])
	_scene_use.disabled = world == null or key.is_empty()
	_scene_use.text = "Scene Use · %d" % rows.size() if not _scene_use.disabled else "Scene Use"


func _show_scene_usage() -> void:
	var key := _scene_key(_scene.text)
	if world == null or key.is_empty():
		return
	_usage_key = key
	var rows:Array = _scene_rows.get(key, [])
	_scene_usage_cells.clear()
	_scene_usage_title.text = "%s · %d assigned %s" % [key.get_file(), rows.size(), "cell" if rows.size() == 1 else "cells"]
	_scene_usage_title.tooltip_text = key
	for row in rows:
		var index := _scene_usage_cells.add_item(_cell_labels[row])
		_scene_usage_cells.set_item_metadata(index, _cell_rows[row].grid_position)
	_locate_scene_user.disabled = rows.is_empty()
	_replace_scene_users.disabled = rows.is_empty()
	if rows.is_empty():
		var index := _scene_usage_cells.add_item("No cells in this world use the scene yet.")
		_scene_usage_cells.set_item_selectable(index, false)
	else:
		_scene_usage_cells.select(0)
	_scene_usage.popup_centered_clamped(Vector2i(510, 285), 0.85)


func _locate_scene_use(index:int) -> void:
	var coords:Variant = _scene_usage_cells.get_item_metadata(index)
	if coords is Vector2i:
		_scene_usage.hide()
		if coords != _selection:
			_navigate.call(_focus_cell.bind(coords))


func _choose_scene_replacement(key:String) -> void:
	var cells := _cells_using_scene(key)
	if cells.is_empty():
		_status.text = "No cells in this world still use the source scene."
		return
	var label := "Replace Scene in %d %s" % [cells.size(), "Cell" if cells.size() == 1 else "Cells"]
	_pick_file("scene", _replace_scene_assignments.bind(world, key, cells), label)


func _cells_using_scene(key:String) -> Array[CellDefinition]:
	var matches:Array[CellDefinition] = []
	if world and not key.is_empty():
		for cell in world.cells:
			if cell and _scene_key(cell.scene_path) == key:
				matches.append(cell)
	return matches


func _replace_scene_assignments(path:String, owner:WorldspaceDefinition, key:String, expected:Array[CellDefinition]) -> void:
	if world != owner or _cells_using_scene(key) != expected:
		_status.text = "The scene assignments changed. Reopen Scene Use to review them."
		return
	if _scene_key(path) == key:
		_status.text = "Choose a different scene for the replacement."
		return
	var problem := WorldspaceDefinition.check_cell_scene(path)
	if not problem.is_empty():
		_status.text = problem.detail
		return
	_commit_scene_assignments(path, expected, "Replace Cell Scene Assignments")
	var count := expected.size()
	_status.text = "Updated %d %s. Save World to keep the replacement." % [count, "cell" if count == 1 else "cells"]


func _commit_scene_assignments(path:String, targets:Array[CellDefinition], action:String) -> void:
	var matching:Dictionary[CellDefinition, bool] = {}
	for cell in targets:
		matching[cell] = true
	var cells := world.cells.duplicate()
	for index in cells.size():
		var cell:CellDefinition = cells[index]
		if cell and matching.has(cell):
			var replacement := cell.duplicate() as CellDefinition
			replacement.scene_path = path
			cells[index] = replacement
	_commit(action, cells, world.entry_cell)


func _save() -> bool:
	if world.resource_path.is_empty() or world.resource_path.contains("::"):
		_status.text = "Save this worldspace as a standalone resource in the Inspector first."
		return false
	var path := _draft_world_path()
	if not path.is_empty():
		var exists := FileAccess.file_exists(path)
		var current_hash := FileAccess.get_sha256(path) if exists else ""
		if current_hash != _draft_hash:
			_prompt_changed_world_save(path, exists)
			return false
	var error := ResourceSaver.save(world, world.resource_path)
	if error == OK:
		resource_saved(world)
	_status.text = "Saved " + world.resource_path if error == OK else "Save failed (" + error_string(error) + ")."
	return error == OK


func _validate() -> void:
	_issues.clear()
	_edge_matches.clear()
	if world.id.is_empty():
		_add_validation_row("The worldspace needs an ID.")
	for issue:Dictionary in world.validate_content():
		_add_validation_row(issue.detail, issue.get("coords"))
	var count := _issues.item_count
	var summary := "World layout and cell scenes passed validation."
	if count > 0:
		summary = "1 issue found" if count == 1 else "%d issues found" % count
	_show_validation_report("Validate World", summary)


func _audit_terrain_edges() -> void:
	var cell := world.get_cell(_selection) if world else null
	if not cell or cell.interior:
		return
	if _form_values() != _original_form:
		_status.text = "Apply the cell edits before checking saved terrain edges."
		return
	if not EditorInterface.is_plugin_enabled(HTerrainCell.PLUGIN_ID):
		_status.text = "Enable Heightmap Terrain before checking terrain edges."
		return
	if not is_finite(world.cell_size) or world.cell_size <= 0.0:
		_status.text = "Set a positive world cell size before checking terrain edges."
		return
	_issues.clear()
	_edge_matches.clear()
	var origin := _selection
	var source_path := _scene_key(cell.scene_path)
	var tile := TerrainEdges.read_tile(source_path, world.cell_size)
	var title := "Check Terrain Edges"
	var summary := "%s · X %d, Z %d · saved heightmaps" % [cell.id, origin.x, origin.y]
	if tile.has("error"):
		_add_validation_row(tile.error, origin)
	else:
		var tiles:Dictionary[String, Dictionary] = {}
		tiles[source_path] = tile
		for direction:Vector2i in EDGE_NEIGHBORS:
			var coords := origin + direction
			var neighbor := world.get_cell(coords)
			var label:String = EDGE_NEIGHBORS[direction]
			if not neighbor or neighbor.interior:
				_add_validation_row("%s · No exterior neighbor" % label)
				continue
			var path := _scene_key(neighbor.scene_path)
			if not tiles.has(path):
				tiles[path] = TerrainEdges.read_tile(path, world.cell_size)
			var other := tiles[path]
			var detail := "%s · %s · " % [label, neighbor.id]
			if other.has("error"):
				detail += other.error
			else:
				var result := TerrainEdges.compare(tile, other, direction)
				if result.has("error"):
					detail += result.error
				elif result.matched:
					detail += "Matches within %.0f cm" % (TerrainEdges.HEIGHT_TOLERANCE * 100.0)
				else:
					detail += TerrainEdges.describe_gap(result, direction, world.cell_size)
					if tile.data_path != other.data_path:
						_edge_matches[_issues.item_count] = {
							world = world, coords = origin, direction = direction, label = label,
							target = source_path, reference = path,
						}
			_add_validation_row(detail, coords)
	_show_validation_report(title, summary)


func _add_validation_row(detail:String, coords:Variant = null) -> void:
	var index := _issues.add_item(detail)
	_issues.set_item_tooltip(index, detail)
	_issues.set_item_metadata(index, coords)


func _show_validation_report(title:String, summary:String) -> void:
	var count := _issues.item_count
	_validation.title = title
	_validation_summary.text = summary
	_issues.visible = count > 0
	_validation_detail.visible = count > 0
	_locate_issue.visible = count > 0
	_match_edge.hide()
	if count > 0:
		_issues.select(0)
		_show_validation_issue(0)
	_validation.popup_centered_clamped(Vector2i(660, 385) if count else Vector2i(520, 130), 0.85)


func _show_validation_issue(index:int) -> void:
	_validation_detail.text = _issues.get_item_text(index)
	_locate_issue.disabled = not _issues.get_item_metadata(index) is Vector2i
	_match_edge.visible = _edge_matches.has(index)


func _focus_issue(index:int) -> void:
	var coords:Variant = _issues.get_item_metadata(index)
	if coords is Vector2i:
		_validation.hide()
		_navigate.call(_focus_cell.bind(coords))


func _request_terrain_match(index:int) -> void:
	var request := _edge_matches.get(index, {}) as Dictionary
	if request.is_empty():
		return
	if not _can_match_terrain_edge(request):
		_validation_detail.text = _issues.get_item_text(index) + "\n" + _status.text
		return
	var target := world.get_cell(request.coords)
	var neighbor := world.get_cell(request.coords + request.direction)
	_pending_edge_match = request
	_match_edge_dialog.dialog_text = (
		"Match the %s border of %s to the saved edge of %s?\n\n"
		+ "Only the border heights change. Scenes that share this heightmap will use the new border. "
		+ "Undo is available until the scene is closed. Save the edited cell scene to keep the match."
	) % [request.label, target.id, neighbor.id]
	_validation.hide()
	_match_edge_dialog.popup_centered_clamped(Vector2i(510, 220), 0.85)


func _can_match_terrain_edge(request:Dictionary) -> bool:
	if world != request.world or _selection != request.coords or _form_values() != _original_form:
		_status.text = "The selected cell changed. Check Terrain Edges again."
		return false
	if not is_finite(world.cell_size) or world.cell_size <= 0.0:
		_status.text = "Set a positive world cell size before matching terrain edges."
		return false
	var target := world.get_cell(request.coords)
	var neighbor := world.get_cell(request.coords + request.direction)
	if not target or target.interior or _scene_key(target.scene_path) != request.target or not neighbor or neighbor.interior or _scene_key(neighbor.scene_path) != request.reference:
		_status.text = "A cell assignment changed. Check Terrain Edges again."
		return false
	if _cells_using_scene(request.target).size() > 1:
		_status.text = "This scene is assigned to several cells. Use Copy Scene and Make Terrain Unique before matching its edge."
		return false
	return true


func _confirm_terrain_match() -> void:
	var request := _pending_edge_match
	_pending_edge_match = {}
	if not request.is_empty() and _can_match_terrain_edge(request):
		_open_scene_then(_apply_terrain_match.bind(request))


func _apply_terrain_match(path:String, request:Dictionary) -> void:
	if path != request.target or not _can_match_terrain_edge(request):
		return
	var tile := TerrainEdges.read_tile(path, world.cell_size)
	var neighbor := TerrainEdges.read_tile(request.reference, world.cell_size)
	if tile.has("error") or neighbor.has("error") or tile.data_path == neighbor.data_path:
		_status.text = "The saved terrain changed or both cells share the same heightmap. Check Terrain Edges again."
		return
	var gap := TerrainEdges.compare(tile, neighbor, request.direction)
	if gap.has("error") or gap.matched:
		_status.text = gap.get("error", "These saved borders already match.")
		return
	var root := EditorInterface.get_edited_scene_root() as Node3D
	var terrain := root.get_node_or_null("Terrain") as Node3D
	var script := terrain.get_script() as Script if terrain else null
	if not script or script.resource_path != TerrainEdges.TERRAIN:
		_status.text = "Open a cell with its generated Terrain node before matching."
		return
	var transform := Transform3D(root.transform.basis, Vector3.ZERO) * terrain.transform
	var data := terrain.call("get_data") as Resource
	if not data or data.resource_path != tile.data_path or not transform.is_equal_approx(tile.transform) or terrain.get("map_scale") != tile.map_scale or not terrain.get("centered"):
		_status.text = "Save the cell scene after changing its terrain settings, then check the edges again."
		return
	var image := data.call("get_image", 0) as Image
	var patch := TerrainEdges.plan_match(tile, neighbor, request.direction, image)
	if patch.has("error"):
		_status.text = patch.error
		return
	var size := image.get_size()
	undo.create_action("Match Terrain Edge", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_method(self, &"_apply_terrain_patch", terrain, data, size, patch.area, patch.after)
	undo.add_undo_method(self, &"_apply_terrain_patch", terrain, data, size, patch.area, patch.before)
	undo.commit_action()
	_select_terrain(path)
	_status.text = "%s border matched. Save the cell scene to keep the edit." % request.label


func _apply_terrain_patch(terrain:Node3D, data:Resource, size:Vector2i, area:Rect2i, patch:Image) -> void:
	if not is_instance_valid(terrain) or terrain.call("get_data") != data:
		return
	var image := data.call("get_image", 0) as Image
	if not image or image.get_size() != size or image.get_format() != patch.get_format():
		return
	image.blit_rect(patch, Rect2i(Vector2i.ZERO, area.size), area.position)
	data.call("notify_region_change", area, 0)
	if terrain.get("collision_enabled"):
		terrain.call("update_collider")
	_terrain_changes[terrain.get_instance_id()] = {terrain = weakref(terrain), data = weakref(data), area = area}


func persist_terrain_changes(path:String) -> void:
	for id in _terrain_changes.keys():
		var change := _terrain_changes[id]
		var terrain := change.terrain.get_ref() as Node3D
		var data := change.data.get_ref() as Resource
		if not terrain or not terrain.get_parent() or not data or terrain.call("get_data") != data:
			_terrain_changes.erase(id)
			continue
		if terrain.get_parent().scene_file_path != path:
			continue
		if data.call("save_data", data.resource_path.get_base_dir()):
			_terrain_changes.erase(id)
			_status.text = "Saved terrain edge changes."
		else:
			# HTerrain clears the modified flag after a save attempt. Restore it
			# so the author can retry by saving the scene again.
			data.call("notify_region_change", change.area, 0, 0, false, false)
			_status.text = "Could not save the terrain edge. Check the terrain folder and save the cell scene again."
			push_warning(_status.text + " " + data.resource_path)


func _inspect() -> void:
	EditorInterface.inspect_object(world)


func _new_terrain() -> void:
	if not HTerrainCell.is_installed():
		_status.text = "Install HTerrain with tools/install_hterrain.ps1 to create terrain cells."
		return
	if not EditorInterface.is_plugin_enabled(HTerrainCell.PLUGIN_ID):
		EditorInterface.set_plugin_enabled(HTerrainCell.PLUGIN_ID, true)
	if EditorInterface.is_plugin_enabled(HTerrainCell.PLUGIN_ID):
		_pick_file("new_terrain")
	else:
		_status.text = "HTerrain could not be enabled. Check Project Settings → Plugins."


func get_selected_cell_for_scene(path:String) -> CellDefinition:
	var cell := world.get_cell(_selection) if world else null
	if cell and not path.is_empty() and _scene_key(cell.scene_path) == _scene_key(path):
		return cell
	return null


func _open_scene() -> void:
	var path := _scene_key(_scene.text)
	if ResourceLoader.exists(path, "PackedScene"):
		EditorInterface.open_scene_from_path(path)
	else:
		_status.text = "Choose a cell scene to open."


func _open_palette() -> void:
	_open_scene_then(_palette.open_for_cell)


func _bake_navigation() -> void:
	_open_scene_then(_palette.bake_cell_navigation)


func _open_scene_then(action:Callable) -> void:
	var path := _scene_key(_scene.text)
	if path.get_extension().to_lower() not in ["tscn", "scn"] or not ResourceLoader.exists(path, "PackedScene"):
		_status.text = "Choose an editable 3D cell scene first."
		return
	var root := EditorInterface.get_edited_scene_root()
	if root != null and root.scene_file_path == path:
		_edit_opened_scene(root, action)
		return
	_opening_scene = path
	_on_scene_opened = action
	EditorInterface.open_scene_from_path(path)


func scene_opened(root:Node) -> void:
	var path := root.scene_file_path if root is Node3D else ""
	var active_path := ""
	if world and not path.is_empty():
		for cell in world.cells:
			if cell and _scene_key(cell.scene_path) == path:
				active_path = path
				break
	_palette.set_cell_scene(active_path)
	if _opening_scene.is_empty() or root == null or root.scene_file_path != _opening_scene:
		return
	var action := _on_scene_opened
	_opening_scene = ""
	_on_scene_opened = Callable()
	_edit_opened_scene.call_deferred(root, action)


func _edit_opened_scene(root:Node, action:Callable) -> void:
	if not is_instance_valid(root) or root != EditorInterface.get_edited_scene_root():
		return
	if root is Node3D:
		action.call(root.scene_file_path)
	else:
		_status.text = "Choose a cell scene with a Node3D root."


func _select_terrain(_path:String) -> void:
	var terrain := _find_terrain()
	if not terrain:
		_status.text = "This cell has no generated HTerrain node."
		return
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(terrain)
	EditorInterface.edit_node(terrain)


func _find_terrain() -> Node3D:
	var root := EditorInterface.get_edited_scene_root()
	var terrain := root.find_child("Terrain") as Node3D if root else null
	var script := terrain.get_script() as Script if terrain else null
	if script == null or script.resource_path != HTerrainCell.ADDON + "hterrain.gd":
		return null
	return terrain


func _make_terrain_unique() -> void:
	var key := _scene_key(_scene.text)
	var users:Array = _scene_rows.get(key, [])
	if users.size() > 1:
		_status.text = "This scene is assigned to several cells. Use Copy Scene before making its terrain unique."
		return
	_open_scene_then(_assign_private_terrain)


func _assign_private_terrain(path:String) -> void:
	var root := EditorInterface.get_edited_scene_root()
	var terrain := _find_terrain()
	if not terrain or terrain.owner != root:
		_status.text = "Open the scene that owns the generated HTerrain node first."
		return
	var source:Resource = terrain.call("get_data")
	var result := HTerrainCell.copy_data(source, path)
	if result.has("error"):
		_status.text = result.error
		return
	undo.create_action("Make Cell Terrain Unique", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_method(terrain, &"set_data", result.data)
	undo.add_undo_method(terrain, &"set_data", source)
	undo.commit_action()
	_status.text = "Private terrain assigned. Save the cell scene to keep the assignment."


func _button(parent:Control, title:String, callback:Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _label(parent:Control, title:String) -> void:
	var label := Label.new()
	label.text = title
	parent.add_child(label)


func _coordinate(parent:Control, axis:String) -> SpinBox:
	var spin := SpinBox.new()
	spin.prefix = axis + " "
	spin.min_value = -100000
	spin.max_value = 100000
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spin)
	return spin
