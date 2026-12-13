@tool
extends AcceptDialog
## Finds linked scenes and 3D nodes saved in a cell scene or its inherited layout.

signal locate_requested(coords:Vector2i, scene:String, node:NodePath, identity:Dictionary)
signal refresh_requested

const FRAME_BUDGET_USEC := 3000
const RESULT_LIMIT := 500

var source_filter := ""
var _scenes:Dictionary[String, Array] = {}
var _paths:PackedStringArray
var _cursor:int
var _unreadable:int
var _records:Array[Dictionary] = []
var _record_cursor:int
var _cell_cursor:int
var _matches:int
var _terms:PackedStringArray
var _preferred_result:Dictionary = {}
var _search:LineEdit
var _source_button:Button
var _summary:Label
var _results:Tree
var _locate:Button


func _ready() -> void:
	title = "Find in World"
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(490, 255)
	add_child(content)
	_search = LineEdit.new()
	_search.placeholder_text = "Search by object, type, asset, cell, or coordinates…"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_value:String): _restart_filter())
	_search.text_submitted.connect(func(_value:String): _locate_selected())
	content.add_child(_search)
	_source_button = Button.new()
	_source_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_source_button.pressed.connect(func():
		_set_source_filter("")
		_restart_filter()
		_search.grab_focus()
	)
	_source_button.hide()
	content.add_child(_source_button)
	_summary = Label.new()
	content.add_child(_summary)
	_results = Tree.new()
	_results.columns = 3
	_results.column_titles_visible = true
	_results.hide_root = true
	_results.select_mode = Tree.SELECT_ROW
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.set_column_title(0, "Cell")
	_results.set_column_title(1, "Object")
	_results.set_column_title(2, "Asset or Type")
	_results.set_column_expand_ratio(1, 2)
	_results.set_column_expand_ratio(2, 2)
	_results.item_selected.connect(_update_locate)
	_results.nothing_selected.connect(_update_locate)
	_results.item_activated.connect(_locate_selected)
	content.add_child(_results)
	_locate = add_button("Locate Object", false, &"locate")
	add_button("Refresh Saved Scenes", true, &"refresh")
	custom_action.connect(func(action:StringName):
		if action == &"refresh":
			refresh_requested.emit()
		else:
			_locate_selected()
	)
	visibility_changed.connect(func():
		if not visible:
			set_process(false)
			_records.clear()
			_scenes.clear()
	)
	set_process(false)


func open_search(scenes:Dictionary[String, Array], source:String, reset_query:bool) -> void:
	var previous:Dictionary = {}
	var selected := _results.get_selected()
	if not reset_query and source == source_filter:
		previous = selected.get_metadata(0) if selected else _preferred_result
	_scenes = scenes
	_paths = PackedStringArray(scenes.keys())
	_paths.sort()
	_cursor = 0
	_unreadable = 0
	_records.clear()
	if reset_query:
		_search.clear()
	_set_source_filter(source)
	_restart_filter()
	_preferred_result = previous
	if not visible:
		popup_centered_clamped(Vector2i(810, 410), 0.9)
	_search.grab_focus()
	_search.select_all()


func reset_search() -> void:
	hide()
	set_process(false)
	_records.clear()
	_scenes.clear()
	_paths.clear()
	_results.clear()
	_preferred_result = {}
	_search.text = ""
	_set_source_filter("")


func _set_source_filter(path:String) -> void:
	source_filter = path
	_source_button.visible = not path.is_empty()
	_source_button.text = "Clear Asset Filter · %s" % path.get_file()
	_source_button.tooltip_text = path


func _restart_filter() -> void:
	_preferred_result = {}
	_terms = _search.text.to_lower().split(" ", false)
	_results.clear()
	_results.create_item()
	_record_cursor = 0
	_cell_cursor = 0
	_matches = 0
	_update_locate()
	_summary.text = "Searching saved cell scenes…"
	set_process(true)


func _process(_delta:float) -> void:
	var deadline := Time.get_ticks_usec() + FRAME_BUDGET_USEC
	while _record_cursor < _records.size() or _cursor < _paths.size():
		if _record_cursor < _records.size():
			var record := _records[_record_cursor]
			var cells:Array = _scenes[record.scene]
			_publish(record, cells[_cell_cursor])
			_cell_cursor += 1
			if _cell_cursor == cells.size():
				_cell_cursor = 0
				_record_cursor += 1
		else:
			_scan_scene(_paths[_cursor])
			_cursor += 1
		if Time.get_ticks_usec() >= deadline:
			_summary.text = "Searching saved cell scenes · %d of %d" % [_cursor, _paths.size()]
			return
	set_process(false)
	if _results.get_selected() == null:
		var first := _results.get_root().get_first_child()
		if first:
			first.select(0)
	_preferred_result = {}
	var searched := _paths.size() - _unreadable
	_summary.text = "%d %s · %d saved %s searched" % [
		_matches, "match" if _matches == 1 else "matches",
		searched, "scene" if searched == 1 else "scenes",
	]
	if _matches > RESULT_LIMIT:
		_summary.text += " · showing first %d, narrow your search for more" % RESULT_LIMIT
	if _unreadable:
		_summary.text += " · %d unavailable" % _unreadable


func _scan_scene(path:String) -> void:
	var scene:PackedScene
	if ResourceLoader.exists(path, "PackedScene"):
		scene = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as PackedScene
	if not scene:
		_unreadable += 1
		return
	var placements:Dictionary[String, Dictionary] = {}
	_collect_placements(scene.get_state(), placements)
	for node in placements:
		var identity := placements[node]
		_records.append({node = node, identity = identity, scene = path,
			search = ("%s %s %s %s %s %s" % [node, path, identity.source, identity.type,
				identity.script, identity.label]).to_lower()})


func _collect_placements(state:SceneState, placements:Dictionary[String, Dictionary]) -> void:
	var base := state.get_base_scene_state()
	if base:
		_collect_placements(base, placements)
	for index in range(1, state.get_node_count()):
		var path := String(state.get_node_path(index)).trim_prefix("./")
		var instance := state.get_node_instance(index)
		if instance:
			var source := instance.resource_path
			placements[path] = {source = source, type = &"", script = "", label = source.get_file(), detail = source}
			continue
		var type := state.get_node_type(index)
		if not type.is_empty():
			if not ClassDB.is_parent_class(type, &"Node3D"):
				placements.erase(path)
				continue
			placements[path] = {source = "", type = type, script = "", label = String(type), detail = String(type)}
		var identity:Dictionary = placements.get(path, {})
		if identity.is_empty() or identity.type.is_empty():
			continue
		for property in state.get_node_property_count(index):
			if state.get_node_property_name(index, property) != &"script":
				continue
			var script := state.get_node_property_value(index, property) as Script
			identity.script = script.resource_path if script else ""
			identity.label = String(identity.type)
			identity.detail = identity.label
			if script:
				var script_name := script.get_global_name()
				identity.label = String(script_name) if not script_name.is_empty() else script.resource_path.get_file()
				identity.detail = "%s · %s" % [identity.type, script.resource_path]
			break


func _publish(record:Dictionary, cell:Dictionary) -> void:
	var identity:Dictionary = record.identity
	if not source_filter.is_empty() and identity.source != source_filter:
		return
	var search:String = record.search + " " + cell.search
	for term in _terms:
		if not search.contains(term):
			return
	_matches += 1
	if _matches > RESULT_LIMIT:
		return
	var item := _results.create_item(_results.get_root())
	item.set_text(0, cell.label)
	item.set_tooltip_text(0, record.scene)
	item.set_text(1, record.node)
	item.set_tooltip_text(1, record.node)
	item.set_text(2, identity.label)
	item.set_tooltip_text(2, identity.detail)
	item.set_metadata(0, {coords = cell.coords, scene = record.scene,
		node = record.node, identity = identity})
	if not _preferred_result.is_empty() and _preferred_result.coords == cell.coords \
			and _preferred_result.scene == record.scene and _preferred_result.node == record.node:
		item.select(0)
		_results.scroll_to_item(item)
	elif _matches == 1 and _preferred_result.is_empty():
		item.select(0)


func _update_locate() -> void:
	_locate.disabled = _results.get_selected() == null
	if not _locate.disabled:
		_preferred_result = {}


func _locate_selected() -> void:
	var item := _results.get_selected()
	if item:
		var data:Dictionary = item.get_metadata(0)
		hide()
		locate_requested.emit(data.coords, data.scene, NodePath(data.node), data.identity)
