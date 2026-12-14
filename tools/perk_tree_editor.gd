@tool
extends Window
## Visual authoring for standalone Perk resources.

const Model := preload("res://addons/skelerealms/tools/perk_graph_model.gd")
const Search := preload("res://addons/skelerealms/tools/graph_node_search.gd")
const Validation := preload("res://addons/skelerealms/tools/graph_validation_report.gd")
const GraphEdits := preload("res://addons/skelerealms/tools/graph_edit_actions.gd")

var _records:Array[Perk] = []
var _views:Array[GraphNode] = []
var _names:Dictionary[String, StringName] = {}
var _unique_nodes:Dictionary[StringName, GraphNode] = {}
var _positions:Dictionary[String, Vector2] = {}
var _analysis:Dictionary
var _selected:Perk
var _tracking := GraphEdits.new()
var _history := UndoRedo.new()
var _render_queued := false
var _graph:GraphEdit
var _prerequisites:ItemList
var _summary:Label
var _notice:Label
var _save:Button
var _inspect:Button
var _remove:Button
var _find:Button
var _undo:Button
var _redo:Button
var _search:Search
var _report:Validation


func _ready() -> void:
	name = &"SkelerealmsPerkTree"
	title = "Perk Tree"
	close_requested.connect(hide)
	_history.max_steps = 128
	var layout := VBoxContainer.new()
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(layout)
	var toolbar := HBoxContainer.new()
	layout.add_child(toolbar)
	_find = Search.make_button(func(): _search.open_for(_graph, _views, _describe))
	_find.text = "Find Perk…"
	toolbar.add_child(_find)
	_button(toolbar, "Arrange", _arrange)
	_button(toolbar, "Validate", _validate)
	_undo = _button(toolbar, "Undo", func(): _history.undo())
	_redo = _button(toolbar, "Redo", func(): _history.redo())
	_save = _button(toolbar, "Save Perk", _save_selected)
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(split)
	_graph = GraphEdit.new()
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.connection_request.connect(_connect_perks)
	_graph.disconnection_request.connect(_disconnect_perks)
	_graph.right_disconnects = true
	_graph.node_selected.connect(func(view:Node): _select(view.get_meta(&"perk") as Perk))
	split.add_child(_graph)
	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 250.0
	split.add_child(details)
	_summary = Label.new()
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.add_child(_summary)
	_inspect = _button(details, "Inspect Perk", _inspect_selected)
	_prerequisites = ItemList.new()
	_prerequisites.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_prerequisites.item_selected.connect(func(_index:int): _remove.disabled = false)
	details.add_child(_prerequisites)
	_remove = _button(details, "Remove Prerequisite", _remove_prerequisite)
	_notice = Label.new()
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_notice)
	_search = Search.new()
	_search.title = "Find Perk"
	_search.placeholder_text = "Search perk names or IDs…"
	_search.node_located.connect(func(view:GraphNode): _select(view.get_meta(&"perk") as Perk))
	add_child(_search)
	_report = Validation.new()
	_report.node_located.connect(func(view:GraphNode): _select(view.get_meta(&"perk") as Perk))
	add_child(_report)
	_select(null)


func _exit_tree() -> void:
	_history.free()


func open_tree(records:Array[Perk], focus:Perk) -> void:
	_notice.text = ""
	set_records(records)
	if focus:
		_select(focus)
		for view in _views:
			if view.get_meta(&"perk") == focus:
				Search.focus_node(_graph, view)
				break
	popup_centered_clamped(Vector2i(1000, 660), 0.88)


func set_records(records:Array[Perk]) -> void:
	for perk in _records:
		if perk.changed.is_connected(_queue_render):
			perk.changed.disconnect(_queue_render)
	_records = records.duplicate()
	for perk in _records:
		_tracking.begin_tracking(perk)
		perk.changed.connect(_queue_render)
	if _selected not in _records:
		_selected = null
	_render()


func record_saved(perk:Perk) -> void:
	if perk in _records:
		_tracking.remember_saved(perk)
		_queue_render()


func _queue_render() -> void:
	if visible and not _render_queued:
		_render_queued = true
		_render.call_deferred()


func _render(keep_positions:bool = true) -> void:
	_render_queued = false
	_graph.clear_connections()
	for view in _views:
		if keep_positions:
			var perk := view.get_meta(&"perk") as Perk
			_positions[perk.resource_path] = view.position_offset
		_graph.remove_child(view)
		view.queue_free()
	_views.clear()
	_names.clear()
	_unique_nodes.clear()
	_analysis = Model.analyze(_records)
	var rows := {}
	for perk in _records:
		var view := GraphNode.new()
		view.name = "perk_%d" % _views.size()
		view.title = _label_for(perk)
		view.custom_minimum_size.x = 180
		view.set_meta(&"perk", perk)
		var label := Label.new()
		var level := "Level %d" % perk.required_level if perk.required_level > 0 else "Any level"
		label.text = "%s\n%s" % [String(perk.id) if not perk.id.is_empty() else "Missing ID", level]
		view.add_child(label)
		var unique:bool = _analysis.records.has(perk.id)
		view.set_slot(0, unique, 0, Color.SKY_BLUE, unique, 0, Color.SKY_BLUE)
		var rank:int = _analysis.ranks.get(perk.id, 0)
		var row:int = rows.get(rank, 0)
		rows[rank] = row + 1
		view.position_offset = _positions.get(perk.resource_path, Vector2(48 + rank * 270, 48 + row * 122))
		_graph.add_child(view)
		view.selected = perk == _selected
		_views.append(view)
		_names[String(view.name)] = perk.id
		if unique:
			_unique_nodes[perk.id] = view
	for id in _unique_nodes:
		var view := _unique_nodes[id]
		var perk:Perk = _analysis.records[id]
		for requirement in perk.required_perks:
			var source := _unique_nodes.get(requirement) as GraphNode
			if source and source != view and not _graph.is_node_connected(source.name, 0, view.name, 0):
				_graph.connect_node(source.name, 0, view.name, 0)
	_find.disabled = _views.is_empty()
	_undo.disabled = not _history.has_undo()
	_redo.disabled = not _history.has_redo()
	_select(_selected)


func _arrange() -> void:
	_positions.clear()
	_render(false)


func _select(perk:Perk) -> void:
	_selected = perk
	_prerequisites.clear()
	_remove.disabled = true
	_inspect.disabled = not perk
	_save.disabled = not perk or not _tracking.is_dirty(perk)
	_summary.text = "Connect a prerequisite's output to the perk it unlocks."
	if perk:
		_summary.text = _label_for(perk) + "\n" + String(perk.id)
		if not perk.description.is_empty():
			_summary.text += "\n" + perk.description
		_summary.text += "\n\nPrerequisites"
		for id in perk.required_perks:
			var linked:Perk = _analysis.records.get(id)
			var label := _label_for(linked) + " · " + String(id) if linked else String(id) + " · Unresolved"
			_prerequisites.add_item(label)


func _connect_perks(from:StringName, _from_port:int, to:StringName, _to_port:int) -> void:
	var prerequisite: StringName = _names.get(String(from), &"")
	var dependent:Perk = _analysis.records.get(_names.get(String(to), &""))
	if not dependent or not _analysis.records.has(prerequisite) or prerequisite in dependent.required_perks:
		return
	if Model.would_cycle(_analysis.records, dependent.id, prerequisite):
		_notice.text = "This link would create a circular prerequisite."
		return
	var updated := dependent.required_perks.duplicate()
	updated.append(prerequisite)
	_change_links(dependent, updated)


func _disconnect_perks(from:StringName, _from_port:int, to:StringName, _to_port:int) -> void:
	var prerequisite: StringName = _names.get(String(from), &"")
	var dependent:Perk = _analysis.records.get(_names.get(String(to), &""))
	if dependent and prerequisite in dependent.required_perks:
		var updated := dependent.required_perks.duplicate()
		updated.erase(prerequisite)
		_change_links(dependent, updated)


func _remove_prerequisite() -> void:
	var indexes := _prerequisites.get_selected_items()
	if _selected and not indexes.is_empty() and indexes[0] < _selected.required_perks.size():
		var updated := _selected.required_perks.duplicate()
		updated.remove_at(indexes[0])
		_change_links(_selected, updated)


func _change_links(perk:Perk, updated:Array[StringName]) -> void:
	_history.create_action("Change Perk Prerequisites")
	GraphEdits.change(_history, perk, &"required_perks", updated)
	_history.add_do_method(perk.emit_changed)
	_history.add_undo_method(perk.emit_changed)
	_history.commit_action()
	_selected = perk
	_notice.text = "Prerequisites changed. Save Perk to write them to disk."


func _save_selected() -> void:
	if not _selected or not _tracking.is_dirty(_selected):
		return
	if _tracking.has_save_conflict(_selected):
		_notice.text = "Save stopped because the perk file changed on disk."
		return
	var result := ResourceSaver.save(_selected)
	if result == OK:
		record_saved(_selected)
		_notice.text = "Saved %s." % _label_for(_selected)
	else:
		_notice.text = "Could not save the perk (%s)." % error_string(result)


func _inspect_selected() -> void:
	if _selected:
		EditorInterface.inspect_object(_selected)


func _validate() -> void:
	_report.open_report(_graph, _names, Model.analyze(_records).issues, "All project perk prerequisites resolve. No cycles found.")


static func _label_for(perk:Perk) -> String:
	return perk.perk_name if not perk.perk_name.is_empty() else perk.resource_path.get_file().get_basename()


func _describe(view:GraphNode, terms:PackedStringArray) -> String:
	var perk := view.get_meta(&"perk") as Perk
	var label := "%s · %s" % [_label_for(perk), perk.id]
	return label if Search.matches(label, terms) else ""


static func _button(parent:Control, text:String, action:Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button
