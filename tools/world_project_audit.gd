@tool
extends AcceptDialog
## Validates the saved standalone worldspaces indexed by the Content Browser.

signal world_open_requested(path:String, coords:Variant)
signal refresh_requested

const SCAN_BUDGET_USEC := 3000
const DoorTools := preload("res://addons/skelerealms/tools/door_connect.gd")
const SceneAudit := preload("res://addons/skelerealms/tools/world_scene_audit.gd")
const TerrainEdges := preload("res://addons/skelerealms/tools/terrain_edge_check.gd")
const HTerrainCell := preload("res://addons/skelerealms/tools/hterrain_cell.gd")
const ISSUE_LABELS := {
	"bad_cell_size": "Invalid cell size",
	"null_cell": "Empty cell entry",
	"empty_cell_id": "Missing cell ID",
	"duplicate_cell": "Duplicate cell ID",
	"overlapping_cells": "Overlapping cells",
	"missing_scene": "No scene assigned",
	"bad_entry_cell": "Invalid arrival cell",
	"bad_radii": "Invalid streaming radii",
	"interior_entry": "Interior arrival cell",
	"scene_not_found": "Missing scene file",
	"invalid_scene": "Invalid scene file",
	"scene_root_not_3d": "Non-3D scene root",
	"door_without_destination": "Door without destination",
	"door_without_world": "Door without world ID",
	"door_unknown_world": "Unknown door world ID",
	"door_ambiguous_world": "Ambiguous door world ID",
	"door_invalid_pose": "Invalid door arrival pose",
	"door_unstreamed_cell": "Door arrival outside streamed cells",
	"nav_no_layers": "Navigation region without layers",
	"nav_missing_mesh": "Navigation region without a mesh",
	"nav_empty_mesh": "Empty navigation mesh",
	"nav_disconnected_mesh": "Disconnected navigation mesh",
	"spawn_duplicate_id": "Duplicate spawn persistence ID",
	"spawn_without_templates": "Spawn point without templates",
	"spawn_missing_template": "Missing spawn template",
	"spawn_invalid_template": "Invalid spawn template",
	"spawn_invalid_chance": "Invalid spawn chance",
	"spawn_never_selects": "Spawn point cannot select a template",
	"loot_empty": "Empty loot table",
	"loot_missing_item": "Missing loot item",
	"loot_invalid_item": "Invalid loot item",
	"loot_invalid_chance": "Invalid loot chance",
	"loot_invalid_weight": "Invalid loot weight",
	"loot_invalid_level": "Invalid loot level",
	"loot_invalid_picks": "Invalid weighted pick count",
	"loot_unusable_pool": "Weighted pool cannot select an item",
	"loot_missing_nested_table": "Missing nested loot table",
	"loot_missing_currency": "Missing currency ID",
	"loot_invalid_condition": "Invalid loot condition",
}

var waiting_for_catalog := false
var _paths:PackedStringArray
var _cursor:int
var _checked:int
var _world_scene_index:Dictionary[String, PackedStringArray] = {}
var _arrival_layouts:Dictionary[String, Dictionary] = {}
var _scene_sources:Dictionary[String, StringName] = {}
var _scene_paths:PackedStringArray
var _scene_cursor:int
var _check_terrain := false
var _terrain_tiles:Dictionary[String, Dictionary] = {}
var _terrain_worlds:Array[Dictionary] = []
var _terrain_world_cursor:int
var _terrain_cell_cursor:int
var _edges_checked:int
var _active:WorldspaceDefinition.Validation
var _active_path:String
var _active_id:StringName
var _active_cells:int
var _reported:int
var _first_path:Dictionary[StringName, String] = {}
var _duplicate_ids:Dictionary[StringName, bool] = {}
var _scanning := false
var _filter_next:TreeItem
var _first_match:TreeItem
var _finding_to_restore:Array = []
var _restored_match:TreeItem
var _matches := 0
var _query:PackedStringArray
var _filter_type := ""
var _issue_types:Dictionary[String, bool] = {}
var _summary:Label
var _search:LineEdit
var _type_filter:OptionButton
var _results:Tree
var _details:TextEdit
var _open:Button
var _alternate_open:Button
var _refresh:Button


func _ready() -> void:
	title = "Audit Worlds"
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(510, 275)
	add_child(content)
	_summary = Label.new()
	content.add_child(_summary)
	var filters := HBoxContainer.new()
	content.add_child(filters)
	_search = LineEdit.new()
	_search.placeholder_text = "Search worlds, cells, nodes, or files…"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_text:String): _queue_filter())
	filters.add_child(_search)
	_type_filter = OptionButton.new()
	_type_filter.item_selected.connect(func(_index:int): _queue_filter())
	filters.add_child(_type_filter)
	_results = Tree.new()
	_results.columns = 4
	_results.column_titles_visible = true
	_results.hide_root = true
	_results.select_mode = Tree.SELECT_ROW
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.set_column_title(0, "Worldspace")
	_results.set_column_title(1, "Location")
	_results.set_column_title(2, "Issue")
	_results.set_column_title(3, "Source File")
	_results.set_column_expand_ratio(2, 2)
	_results.set_column_expand_ratio(3, 3)
	_results.item_selected.connect(_show_details)
	_results.nothing_selected.connect(_show_details)
	_results.item_activated.connect(_open_selected)
	content.add_child(_results)
	_details = TextEdit.new()
	_details.custom_minimum_size.y = 76
	_details.editable = false
	_details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	content.add_child(_details)
	_open = add_button("Open World", false, &"open_world")
	_alternate_open = add_button("Locate Neighbor", false, &"open_alternate")
	_alternate_open.hide()
	_refresh = add_button("Refresh Report", true, &"refresh")
	_refresh.tooltip_text = "Check saved layouts and scene content again using the current filters."
	custom_action.connect(func(action:StringName):
		if action == &"refresh":
			_prepare_scan()
			refresh_requested.emit()
		elif action == &"open_alternate":
			_open_selected(true)
		else:
			_open_selected()
	)
	visibility_changed.connect(func():
		if not visible:
			waiting_for_catalog = false
			set_process(false)
			_scanning = false
			_active = null
			_filter_next = null
			_clear_terrain()
			_arrival_layouts.clear()
	)
	set_process(false)


func open_audit() -> void:
	_prepare_scan()
	popup_centered_clamped(Vector2i(810, 415), 0.9)


func _prepare_scan() -> void:
	var selected := _results.get_selected()
	_finding_to_restore = _finding_key(selected) if selected and selected.visible and selected.is_selected(0) else []
	_restored_match = null
	waiting_for_catalog = true
	set_process(false)
	_scanning = false
	_active = null
	_filter_next = null
	_clear_terrain()
	_arrival_layouts.clear()
	_first_match = null
	_matches = 0
	_read_filters()
	_issue_types.clear()
	_type_filter.clear()
	_type_filter.add_item("All Issues")
	_type_filter.select(0)
	if not _filter_type.is_empty():
		_type_filter.add_item(_filter_type)
		_type_filter.select(1)
		_issue_types[_filter_type] = true
	_results.clear()
	_results.create_item()
	_show_details()
	_refresh.disabled = true
	_summary.text = "Waiting for the project catalog…"


func start(paths:PackedStringArray) -> void:
	if not waiting_for_catalog or not visible:
		return
	waiting_for_catalog = false
	_paths = paths
	_cursor = 0
	_checked = 0
	_active = null
	_first_path.clear()
	_duplicate_ids.clear()
	_scene_sources.clear()
	_scene_paths.clear()
	_scene_cursor = 0
	_terrain_world_cursor = 0
	_terrain_cell_cursor = 0
	_edges_checked = 0
	_check_terrain = HTerrainCell.is_installed() and EditorInterface.is_plugin_enabled(HTerrainCell.PLUGIN_ID)
	_world_scene_index = DoorTools.world_scene_index(DoorTools._worlds_path())
	_arrival_layouts.clear()
	for id in _world_scene_index:
		for path in _world_scene_index[id]:
			_queue_scene(path, StringName(id))
	_scanning = true
	set_process(true)


func _process(_delta:float) -> void:
	var deadline := Time.get_ticks_usec() + SCAN_BUDGET_USEC
	if _filter_next:
		while _filter_next:
			var item := _filter_next
			_filter_next = item.get_next()
			_apply_filter(item)
			if Time.get_ticks_usec() >= deadline and _filter_next:
				_summary.text = "Filtering audit results…"
				return
		_select_match()
	while _scanning and (_active or _cursor < _paths.size() or _scene_cursor < _scene_paths.size()
			or _terrain_world_cursor < _terrain_worlds.size()):
		if _active:
			_active.step()
			_publish_results()
		elif _cursor < _paths.size():
			var path := _paths[_cursor]
			_cursor += 1
			if FileAccess.file_exists(path):
				_begin_world(path)
		elif _scene_cursor < _scene_paths.size():
			_check_scene(_scene_paths[_scene_cursor])
			_scene_cursor += 1
		else:
			_check_terrain_step()
		if Time.get_ticks_usec() >= deadline:
			if _active:
				var phase := "Layout" if _active.phase == WorldspaceDefinition.Validation.Phase.LAYOUT else "Scenes"
				_summary.text = "World %d of %d · %s · %d / %d cells" % [_cursor, _paths.size(), phase, _active.cursor, _active_cells]
			elif _cursor < _paths.size():
				_summary.text = "Checking saved worldspaces · %d of %d" % [_cursor, _paths.size()]
			elif _scene_cursor < _scene_paths.size():
				_summary.text = "Checking authored scenes · %d of %d" % [_scene_cursor, _scene_paths.size()]
			else:
				_summary.text = "Checking terrain edges · %d compared" % _edges_checked
			return
	_scanning = false
	_clear_terrain()
	_arrival_layouts.clear()
	set_process(false)
	_refresh.disabled = waiting_for_catalog
	_update_summary()
	_select_match()


func _update_summary() -> void:
	if waiting_for_catalog:
		_summary.text = "Waiting for the project catalog…"
		return
	var count := _results.get_root().get_child_count()
	_summary.text = "%d issues · %d saved worldspaces · %d scenes checked" % [count, _checked, _scene_cursor]
	if _edges_checked:
		_summary.text += " · %d terrain %s checked" % [_edges_checked, "edge" if _edges_checked == 1 else "edges"]
	if not _query.is_empty() or not _filter_type.is_empty():
		_summary.text += " · %d shown" % _matches


func _select_match() -> void:
	var selected := _results.get_selected()
	if not selected or not selected.visible or not selected.is_selected(0):
		var match_item := _restored_match if _restored_match else _first_match
		if match_item:
			match_item.select(0)
			if match_item == _restored_match:
				_results.scroll_to_item(match_item)
	_show_details()


static func _finding_key(item:TreeItem) -> Array:
	var issue:Dictionary = item.get_metadata(0)
	return [issue.path, issue.coords, issue.node_path, issue.alternate.get("coords"), item.get_text(2), issue.detail]


func _queue_filter() -> void:
	if not visible:
		return
	_read_filters()
	_filter_next = _results.get_root().get_first_child()
	_first_match = null
	_finding_to_restore.clear()
	_restored_match = null
	_matches = 0
	_show_details()
	set_process(true)


func _read_filters() -> void:
	_query = _search.text.to_lower().split(" ", false)
	_filter_type = _type_filter.get_item_text(_type_filter.selected) if _type_filter.selected > 0 else ""


func _apply_filter(item:TreeItem) -> void:
	var issue:Dictionary = item.get_metadata(0)
	var matches := _filter_type.is_empty() or item.get_text(2) == _filter_type
	if matches:
		for term in _query:
			if not issue.search.contains(term):
				matches = false
				break
	if not matches and item.is_selected(0):
		item.deselect(0)
	item.visible = matches
	if matches:
		_matches += 1
		if not _first_match:
			_first_match = item
		if not _restored_match and not _finding_to_restore.is_empty() and _finding_key(item) == _finding_to_restore:
			_restored_match = item


func _begin_world(path:String) -> void:
	var world := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as WorldspaceDefinition
	_checked += 1
	if not world:
		_add_issue(path, &"", "Unreadable worldspace", "The saved worldspace could not be loaded.")
		return
	if world.id.is_empty():
		_add_issue(path, world.id, "Missing worldspace ID", "The worldspace needs an ID.")
	elif _first_path.has(world.id):
		var message := "Multiple saved worldspaces share the ID '%s'." % world.id
		if not _duplicate_ids.has(world.id):
			_add_issue(_first_path[world.id], world.id, "Duplicate worldspace ID", message)
			_duplicate_ids[world.id] = true
		_add_issue(path, world.id, "Duplicate worldspace ID", message)
	else:
		_first_path[world.id] = path
	var terrain_grid := _check_terrain and is_finite(world.cell_size) and world.cell_size > 0.0
	var host := world.door_arrival_host
	var host_path := _scene_key(host.scene_path) if host else ""
	var coords:Array[Vector2i] = []
	var grid:Dictionary[Vector2i, CellDefinition] = {}
	for cell in world.cells:
		if cell:
			_queue_scene(cell.scene_path, world.id)
			if terrain_grid or not host_path.is_empty():
				var position := cell.grid_position
				if grid.has(position):
					grid[position] = null
				else:
					grid[position] = cell
					coords.append(position)
	if terrain_grid and not coords.is_empty():
		_terrain_worlds.append({path = path, id = world.id, cell_size = world.cell_size, coords = coords, grid = grid})
	if not host_path.is_empty():
		# Multiple layouts bound to one host do not give a unique grid for its doors.
		if _arrival_layouts.has(host_path):
			_arrival_layouts[host_path] = {}
		elif is_finite(world.cell_size) and world.cell_size > 0.0 and host.transform.is_finite() and not is_zero_approx(host.transform.basis.determinant()):
			_arrival_layouts[host_path] = {path = path, size = world.cell_size, inverse = host.transform.affine_inverse(), grid = grid}
		else:
			_arrival_layouts[host_path] = {}
	_active = world.begin_content_validation()
	_active_path = path
	_active_id = world.id
	_active_cells = world.cells.size()
	_reported = 0


func _publish_results() -> void:
	while _reported < _active.issues.size():
		var issue := _active.issues[_reported]
		_add_issue(_active_path, _active_id, ISSUE_LABELS.get(issue.type, "Worldspace issue"), issue.detail, issue.get("coords"))
		_reported += 1
	if _active.phase == WorldspaceDefinition.Validation.Phase.DONE:
		_active = null


static func _scene_key(path:String) -> String:
	path = path.strip_edges()
	if path.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(path)
		if ResourceUID.has_id(uid):
			path = ResourceUID.get_id_path(uid)
	return path.simplify_path() if not path.is_empty() else ""


func _queue_scene(path:String, world_id:StringName) -> void:
	path = _scene_key(path)
	if not path.is_empty() and not _scene_sources.has(path) and ResourceLoader.exists(path, "PackedScene"):
		_scene_sources[path] = world_id
		_scene_paths.append(path)


func _check_scene(path:String) -> void:
	for issue in SceneAudit.inspect_scene(path, _world_scene_index, _terrain_tiles if _check_terrain else null, _arrival_layouts):
		var arrival:Dictionary = issue.get("arrival", {})
		if not arrival.is_empty():
			arrival.label = "Locate Arrival Cell"
		_add_issue(path, _scene_sources[path], ISSUE_LABELS[issue.type], issue.detail, null, issue.node, issue.subject, arrival)


func _clear_terrain() -> void:
	_terrain_tiles.clear()
	_terrain_worlds.clear()


func _check_terrain_step() -> void:
	var layout := _terrain_worlds[_terrain_world_cursor]
	var coords:Vector2i = layout.coords[_terrain_cell_cursor]
	_terrain_cell_cursor += 1
	if _terrain_cell_cursor == layout.coords.size():
		_terrain_cell_cursor = 0
		_terrain_world_cursor += 1
	var tile := _terrain_at(layout.grid, coords)
	if tile.is_empty():
		return
	var cell:CellDefinition = layout.grid[coords]
	var problem := TerrainEdges.tile_issue(tile, layout.cell_size)
	if not problem.is_empty():
		var issue := "Terrain could not be checked" if tile.has("error") else "Terrain footprint mismatch"
		_add_issue(layout.path, layout.id, issue, "%s · %s · %s" % [cell.id, cell.scene_path, problem], coords)
		return
	# Check each shared edge once from its west or north cell.
	for direction:Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
		var adjacent := coords + direction
		var other := _terrain_at(layout.grid, adjacent)
		if other.is_empty() or not TerrainEdges.tile_issue(other, layout.cell_size).is_empty():
			continue
		_edges_checked += 1
		var result := TerrainEdges.compare(tile, other, direction)
		if result.get("matched", false):
			continue
		var neighbor:CellDefinition = layout.grid[adjacent]
		var detail := "%s (%d, %d) ↔ %s (%d, %d)\n%s\n%s" % [
			cell.id, coords.x, coords.y, neighbor.id, adjacent.x, adjacent.y, cell.scene_path, neighbor.scene_path,
		]
		var alternate := {path = layout.path, coords = adjacent, label = "Locate Neighbor"}
		if result.has("error"):
			_add_issue(layout.path, layout.id, "Terrain could not be checked", result.error + "\n" + detail, coords, "", "", alternate)
		else:
			_add_issue(layout.path, layout.id, "Terrain height gap",
				TerrainEdges.describe_gap(result, direction, layout.cell_size) + "\n" + detail, coords, "", "", alternate)


func _terrain_at(grid:Dictionary, coords:Vector2i) -> Dictionary:
	var cell := grid.get(coords) as CellDefinition
	return _terrain_tiles.get(_scene_key(cell.scene_path), {}) if cell and not cell.interior else {}


func _add_issue(path:String, id:StringName, summary:String, detail:String, coords:Variant = null,
		node_path:String = "", subject:String = "", alternate:Dictionary = {}) -> void:
	var item := _results.create_item(_results.get_root())
	item.set_text(0, path.get_file() if id.is_empty() else String(id))
	item.set_tooltip_text(0, path)
	item.set_text(1, "%d, %d" % [coords.x, coords.y] if coords is Vector2i else "—")
	if not node_path.is_empty():
		item.set_text(1, node_path)
		item.set_tooltip_text(1, node_path)
	item.set_text(2, summary)
	item.set_tooltip_text(2, detail)
	item.set_text(3, path.trim_prefix("res://"))
	item.set_tooltip_text(3, path)
	var search := "%s %s %s %s %s" % [id, path, summary, detail, node_path]
	if coords is Vector2i:
		search += " %d, %d %d,%d" % [coords.x, coords.y, coords.x, coords.y]
	if not alternate.is_empty():
		var destination:Vector2i = alternate.coords
		if coords is Vector2i:
			item.set_text(1, "%d, %d ↔ %d, %d" % [coords.x, coords.y, destination.x, destination.y])
		search += " %d, %d %d,%d" % [destination.x, destination.y, destination.x, destination.y]
	item.set_metadata(0, {path = path, coords = coords, alternate = alternate, node_path = node_path,
		subject = subject, detail = detail, search = search.to_lower()})
	if not _issue_types.has(summary):
		_issue_types[summary] = true
		_type_filter.add_item(summary)
	_apply_filter(item)


func _show_details() -> void:
	var selected := _results.get_selected()
	_open.disabled = selected == null or not selected.visible or _filter_next != null
	_alternate_open.hide()
	_details.text = ""
	_open.text = "Open World"
	if not _open.disabled:
		var issue:Dictionary = selected.get_metadata(0)
		_details.text = "%s\n%s" % [issue.path, issue.detail]
		if not issue.alternate.is_empty():
			_alternate_open.text = issue.alternate.label
			_alternate_open.show()
		if issue.coords is Vector2i:
			_open.text = "Locate Cell"
		elif not issue.node_path.is_empty():
			_open.text = "Locate " + issue.subject
			_details.text = "%s\n%s\n%s" % [issue.path, issue.node_path, issue.detail]


func _open_selected(use_alternate:bool = false) -> void:
	var selected := _results.get_selected()
	if selected and selected.visible and not _filter_next:
		var issue:Dictionary = selected.get_metadata(0)
		if use_alternate:
			var alternate:Dictionary = issue.alternate
			if not alternate.is_empty():
				hide()
				world_open_requested.emit(alternate.path, alternate.coords)
			return
		hide()
		if issue.node_path.is_empty():
			world_open_requested.emit(issue.path, issue.coords)
		else:
			_locate_scene_node.call_deferred(issue.path, NodePath(issue.node_path))


func _locate_scene_node(path:String, node_path:NodePath) -> void:
	EditorInterface.open_scene_from_path(path)
	for frame in 60:
		var root := EditorInterface.get_edited_scene_root()
		if root and root.scene_file_path == path:
			var node := root.get_node_or_null(node_path)
			if node:
				var selection := EditorInterface.get_selection()
				selection.clear()
				selection.add_node(node)
				EditorInterface.edit_node(node)
			return
		await get_tree().process_frame
