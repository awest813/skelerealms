@tool
extends Control
## Visual graph editor for [QuestDefinition] resources.
## Each [QuestNodeDefinition] appears as a [GraphNode].
## Connections between nodes represent [member QuestNodeDefinition.next_node_ids] links.
## Opened by the [QuestEditorPlugin] inspector plugin.


const _COLOR_IN := Color(0.35, 0.85, 0.45)
const _COLOR_OUT := Color(0.85, 0.45, 0.35)
const _COLOR_PREREQUISITE := Color(0.55, 0.71, 1.0)
const GraphNodeSearch := preload("res://addons/skelerealms/tools/graph_node_search.gd")
const GraphValidationReport := preload("res://addons/skelerealms/tools/graph_validation_report.gd")
const GraphEditActions := preload("res://addons/skelerealms/tools/graph_edit_actions.gd")
const GraphSaveConflict := preload("res://addons/skelerealms/tools/graph_save_conflict.gd")
const GraphNavigationDialog := preload("res://addons/skelerealms/tools/graph_navigation_dialog.gd")
const GraphRecoveryDialog := preload("res://addons/skelerealms/tools/graph_recovery_dialog.gd")
const GraphNodeRename := preload("res://addons/skelerealms/tools/graph_node_rename.gd")
const QuestRulesDialog := preload("res://addons/skelerealms/tools/quest_rules_dialog.gd")
const QuestStageDialog := preload("res://addons/skelerealms/tools/quest_stage_dialog.gd")
const QuestPrerequisiteDialog := preload("res://addons/skelerealms/tools/quest_prerequisite_dialog.gd")
const QuestPlaytest := preload("res://addons/skelerealms/tools/quest_playtest.gd")
const QuestTemplateDialog := preload("res://addons/skelerealms/tools/quest_template_dialog.gd")
const QuestTargetDialog := preload("res://addons/skelerealms/tools/quest_target_dialog.gd")

signal closed

var workspace_hosted := false
var _record_title:Label
var _close_record:Button
var undo: UndoRedo
var _graph_histories := GraphEditActions.new()
var _graph: GraphEdit
var _editing: QuestDefinition
var _find_button: Button
var _playtest_button: Button
var _playtest: QuestPlaytest
var _save_button: Button
var _save_conflict: GraphSaveConflict
var _navigation: GraphNavigationDialog
var _recovery: GraphRecoveryDialog
var _rename_dialog: GraphNodeRename
var _rules_dialog: QuestRulesDialog
var _rules_button: Button
var _stages_dialog: QuestStageDialog
var _stages_button: Button
var _template_dialog: QuestTemplateDialog
var _template_button: Button
var _target_dialog: QuestTargetDialog
var _prerequisites_dialog: QuestPrerequisiteDialog
var _save_status_queued := false
var _find_dialog: GraphNodeSearch
var _validation: GraphValidationReport
var _node_views: Array[GraphNode] = []
## Maps safe node name (String) → QuestNodeDefinition id (StringName).
var _name_to_id: Dictionary[String, StringName] = {}
## Reverse map: definition id → safe node name. All node-name computation
## must go through this (never raw _safe), or ids like "a b" and "a_b"
## will misroute connections.
var _id_to_name: Dictionary = {}


func _ready() -> void:
	_build_ui()
	get_window().focus_entered.connect(_queue_save_status)
	visibility_changed.connect(_queue_save_status)


func _exit_tree() -> void:
	_recovery.flush_checkpoint(_editing)
	if undo and undo.version_changed.is_connected(_queue_save_status):
		undo.version_changed.disconnect(_queue_save_status)


func _build_ui() -> void:
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(vbox)

	# ── Toolbar ──
	var toolbar:Container = HFlowContainer.new() if workspace_hosted else HBoxContainer.new()
	var title_lbl := Label.new()
	title_lbl.text = "  Quest Graph Editor"
	var heading:Container = HBoxContainer.new() if workspace_hosted else toolbar
	vbox.add_child(heading)
	heading.add_child(title_lbl)
	if workspace_hosted:
		_record_title = title_lbl
		_record_title.text = "Open a quest from Content"
		_record_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_record_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_close_record = Button.new()
		_close_record.text = "Close Record"
		_close_record.hide()
		_close_record.pressed.connect(request_close)
		heading.add_child(_close_record)
		vbox.add_child(toolbar)
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		toolbar.add_child(spacer)

	_find_button = GraphNodeSearch.make_button(_open_find)
	toolbar.add_child(_find_button)

	var add_btn := Button.new()
	add_btn.text = "+ Add Node"
	add_btn.pressed.connect(_add_node)
	toolbar.add_child(add_btn)
	var duplicate := Button.new()
	duplicate.text = "Duplicate"
	duplicate.tooltip_text = "Duplicate the selected nodes (Ctrl+D)."
	duplicate.pressed.connect(_duplicate_nodes)
	toolbar.add_child(duplicate)

	_rules_button = Button.new()
	_rules_button.text = "Quest Rules…"
	_rules_button.tooltip_text = "Choose starting objectives and requirements for quest completion."
	_rules_button.disabled = true
	_rules_button.pressed.connect(func(): _rules_dialog.open_for(_editing))
	toolbar.add_child(_rules_button)

	_stages_button = Button.new()
	_stages_button.text = "Journal Stages…"
	_stages_button.disabled = true
	_stages_button.pressed.connect(func(): _stages_dialog.open_for(_editing))
	toolbar.add_child(_stages_button)

	_template_button = Button.new()
	_template_button.text = "Template…"
	_template_button.tooltip_text = "Configure quest aliases and parameter defaults."
	_template_button.disabled = true
	_template_button.pressed.connect(func(): _template_dialog.open_for(_editing))
	toolbar.add_child(_template_button)

	_playtest_button = Button.new()
	_playtest_button.text = "Playtest…"
	_playtest_button.disabled = true
	_playtest_button.pressed.connect(func(): _playtest.open_for(_editing))
	toolbar.add_child(_playtest_button)

	var validate_btn := Button.new()
	validate_btn.text = "Validate"
	validate_btn.pressed.connect(_validate)
	toolbar.add_child(validate_btn)

	_save_button = Button.new()
	_save_button.text = "Save Resource"
	_save_button.disabled = true
	_save_button.pressed.connect(_save)
	toolbar.add_child(_save_button)

	# ── Graph ──
	_graph = GraphEdit.new()
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.connection_request.connect(_on_connection_request)
	_graph.disconnection_request.connect(_on_disconnection_request)
	_graph.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph.duplicate_nodes_request.connect(_duplicate_nodes)
	_graph.copy_nodes_request.connect(_copy_nodes)
	_graph.paste_nodes_request.connect(_paste_nodes)
	_graph.end_node_move.connect(_record_graph_move)
	vbox.add_child(_graph)

	_find_dialog = GraphNodeSearch.new()
	_find_dialog.title = "Find Quest Node"
	_find_dialog.placeholder_text = "Search node ID, objective, trigger, or target ID…"
	add_child(_find_dialog)
	_validation = GraphValidationReport.new()
	add_child(_validation)
	_save_conflict = GraphSaveConflict.new()
	_save_conflict.copy_saved.connect(func(record:Resource):
		_recovery.cancel_checkpoint()
		if not _recovery.copy_saved():
			_graph_histories.forget_draft(_editing)
		if not _navigation.copy_saved():
			edit(record as QuestDefinition))
	add_child(_save_conflict)
	_navigation = GraphNavigationDialog.new()
	_save_conflict.canceled.connect(_navigation.cancel_navigation)
	add_child(_navigation)
	_navigation.install_draft_menu(toolbar, request_open, _graph_histories)
	_recovery = GraphRecoveryDialog.new()
	_recovery.configure(_graph_histories)
	_recovery.checkpoint_finished.connect(_show_checkpoint_status)
	_recovery.restore_requested.connect(_restore_draft)
	_recovery.copy_requested.connect(_save_conflict.open_for)
	_save_conflict.canceled.connect(_recovery.cancel_copy)
	add_child(_recovery)
	_rename_dialog = GraphNodeRename.new()
	add_child(_rename_dialog)
	_rename_dialog.install(toolbar, _graph, &"quest_node", _rename_node)
	_rules_dialog = QuestRulesDialog.new()
	_rules_dialog.rules_applied.connect(_apply_rules)
	add_child(_rules_dialog)
	_stages_dialog = QuestStageDialog.new()
	_stages_dialog.stages_applied.connect(_apply_stages)
	add_child(_stages_dialog)
	_template_dialog = QuestTemplateDialog.new()
	_template_dialog.template_applied.connect(_apply_template)
	add_child(_template_dialog)
	_target_dialog = QuestTargetDialog.new()
	_target_dialog.target_chosen.connect(_apply_target)
	_target_dialog.template_requested.connect(_open_target_template)
	add_child(_target_dialog)
	_prerequisites_dialog = QuestPrerequisiteDialog.new()
	_prerequisites_dialog.requirements_applied.connect(_apply_prerequisites)
	add_child(_prerequisites_dialog)
	_playtest = QuestPlaytest.new()
	_playtest.node_requested.connect(_locate_playtest_node)
	add_child(_playtest)


func _open_find() -> void:
	if _editing:
		_find_dialog.open_for(_graph, _node_views, _describe_node)


func _locate_playtest_node(id:StringName) -> void:
	var path:String = _id_to_name.get(id, "")
	if not path.is_empty():
		var view := _graph.get_node_or_null(NodePath(path)) as GraphNode
		if view:
			GraphNodeSearch.focus_node(_graph, view)


func _describe_node(graph_node:GraphNode, terms:PackedStringArray) -> String:
	var node:QuestNodeDefinition = graph_node.get_meta(&"quest_node")
	var label := "%s · %s" % [graph_node.title, node.trigger_type]
	if not node.target_id.is_empty():
		label += " · " + String(node.target_id)
	if not node.description.is_empty():
		label += " · " + node.description
	return label if GraphNodeSearch.matches(label, terms) else ""


## Open a [QuestDefinition] for editing.
func request_open(definition:QuestDefinition) -> void:
	var record := _graph_histories.draft_for(definition) as QuestDefinition
	_navigation.navigate(_editing, record != _editing and _graph_histories.is_dirty(_editing),
		_open_graph.bind(record), _save)


func request_close() -> void:
	_navigation.navigate(_editing, _graph_histories.is_dirty(_editing), _close_graph, _save)


func _open_graph(definition:QuestDefinition) -> void:
	if definition != _editing:
		edit(definition)
	if not workspace_hosted:
		var window := get_window()
		if window.visible:
			window.grab_focus()
		else:
			window.popup_centered_clamped(Vector2i(1200, 800), 0.9)
	_recovery.offer(_editing)


func _close_graph() -> void:
	if not workspace_hosted:
		get_window().hide()
	edit(null)
	closed.emit()


func edit(definition: QuestDefinition) -> void:
	_save_conflict.hide()
	_recovery.hide()
	if _editing != definition:
		_find_dialog.reset_query()
	_find_dialog.hide()
	_rules_dialog.hide()
	_stages_dialog.hide()
	_template_dialog.hide()
	_prerequisites_dialog.hide()
	_playtest.hide()
	if undo and undo.version_changed.is_connected(_queue_save_status):
		undo.version_changed.disconnect(_queue_save_status)
	_editing = definition
	if workspace_hosted:
		_record_title.text = String(definition.id) if definition else "Open a quest from Content"
		_close_record.visible = definition != null
	if definition and get_parent() is Window:
		get_window().title = "Quest Graph Editor — %s" % definition.id
	undo = _graph_histories.history_for(definition)
	if undo:
		undo.version_changed.connect(_queue_save_status)
	_find_button.disabled = definition == null
	_rules_button.disabled = definition == null
	_stages_button.disabled = definition == null
	_template_button.disabled = definition == null
	_playtest_button.disabled = definition == null
	_rebuild()
	_graph_histories.begin_tracking(definition)
	_refresh_save_status()


func _rebuild() -> void:
	_validation.hide()
	_rename_dialog.reset()
	_node_views.clear()
	_name_to_id.clear()
	_id_to_name.clear()
	# Remove existing GraphNodes.
	var to_remove: Array[Node] = []
	for child: Node in _graph.get_children():
		if child is GraphNode:
			to_remove.append(child)
	for n: Node in to_remove:
		_graph.remove_child(n)
		n.queue_free()
	_graph.clear_connections()

	if not _editing:
		return

	# Use stored layout when any node has one; otherwise grid auto-layout.
	var use_stored := _editing.editor_layout_authored
	for nd: QuestNodeDefinition in _editing.nodes:
		if nd.editor_position != Vector2.ZERO:
			use_stored = true
			break
	var cols := maxi(1, ceili(sqrt(_editing.nodes.size())))
	for i: int in range(_editing.nodes.size()):
		var nd: QuestNodeDefinition = _editing.nodes[i]
		var pos := nd.editor_position if use_stored else Vector2(i % cols * 320 + 40, i / cols * 220 + 40)
		_create_graph_node(nd, pos)

	# Draw links only after all of the objectives have ports.
	for view in _node_views:
		var nd:QuestNodeDefinition = view.get_meta(&"quest_node")
		_draw_next_links(nd, view)
		_draw_prerequisites(nd, view)
	_refresh_rules(_editing)


func _create_graph_node(nd: QuestNodeDefinition, pos: Vector2) -> void:
	var gn := GraphNode.new()
	var safe_name := _unique_safe(nd.id)
	gn.name = safe_name
	gn.set_meta(&"quest_node", nd)
	gn.title = str(nd.id) if nd.id else "(unnamed)"
	var role := Label.new()
	gn.get_titlebar_hbox().add_child(role)
	gn.set_meta(&"quest_role", role)
	gn.position_offset = pos
	nd.editor_position = pos
	_name_to_id[safe_name] = nd.id
	_id_to_name[nd.id] = safe_name

	# ── Row 0: trigger type selector + description ──
	var row0 := HBoxContainer.new()
	gn.add_child(row0)

	var trigger_opt := OptionButton.new()
	var trigger_types := _trigger_types()
	for t: String in trigger_types:
		trigger_opt.add_item(t)
	var ti := trigger_types.find(nd.trigger_type)
	trigger_opt.select(maxi(0, ti))
	trigger_opt.item_selected.connect(func(idx: int) -> void:
		nd.trigger_type = trigger_opt.get_item_text(idx)
		_queue_save_status())
	trigger_opt.custom_minimum_size.x = 80
	row0.add_child(trigger_opt)

	var desc_edit := LineEdit.new()
	desc_edit.placeholder_text = "Description..."
	desc_edit.text = nd.description
	desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_edit.text_changed.connect(func(t: String) -> void:
		nd.description = t
		_queue_save_status())
	row0.add_child(desc_edit)

	# Slot 0 carries both the left (in) and right (out) connection ports.
	gn.set_slot(0, true, 0, _COLOR_IN, true, 0, _COLOR_OUT)

	# ── Row 1: target entity ID + required count ──
	var row1 := HBoxContainer.new()
	gn.add_child(row1)

	var tgt_edit := LineEdit.new()
	tgt_edit.placeholder_text = "Target ID"
	tgt_edit.tooltip_text = "Enter a literal ID, or choose an alias or parameter."
	tgt_edit.text = str(nd.target_id)
	tgt_edit.custom_minimum_size.x = 110
	tgt_edit.text_changed.connect(func(t: String) -> void:
		nd.target_id = StringName(t)
		_queue_save_status())
	row1.add_child(tgt_edit)
	gn.set_meta(&"quest_target_field", tgt_edit)
	var target_picker := Button.new()
	target_picker.name = &"ChooseTarget"
	target_picker.text = "Choose…"
	target_picker.tooltip_text = "Choose a quest alias, template parameter, or an empty target."
	target_picker.pressed.connect(func(): _target_dialog.open_for(_editing, nd))
	row1.add_child(target_picker)

	var x_lbl := Label.new()
	x_lbl.text = "  ×"
	row1.add_child(x_lbl)

	var count_spin := SpinBox.new()
	count_spin.min_value = 1
	count_spin.max_value = 9999
	count_spin.value = nd.required_count
	count_spin.custom_minimum_size.x = 70
	count_spin.value_changed.connect(func(v: float) -> void:
		nd.required_count = int(v)
		_queue_save_status())
	row1.add_child(count_spin)

	var prerequisites := Button.new()
	prerequisites.tooltip_text = "Use these blue ports to connect prerequisites. Click to edit the requirements and choose All or Any."
	prerequisites.pressed.connect(func(): _prerequisites_dialog.open_for(_editing, nd))
	gn.add_child(prerequisites)
	gn.set_slot(2, true, 1, _COLOR_PREREQUISITE, true, 1, _COLOR_PREREQUISITE)
	gn.set_meta(&"quest_prerequisites", prerequisites)
	_update_prerequisite_button(nd, prerequisites)

	_graph.add_child(gn)
	_node_views.append(gn)


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_change_link(from_node, from_port, to_node, to_port, true)


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_change_link(from_node, from_port, to_node, to_port, false)


func _change_link(from_node:StringName, from_port:int, to_node:StringName, to_port:int, connected:bool) -> void:
	if from_port == 1 and to_port == 1:
		_change_prerequisite_link(from_node, to_node, connected)
		return
	if not _editing or not undo or from_port != 0 or to_port != 0 or not _name_to_id.has(String(to_node)):
		return
	var view := _graph.get_node_or_null(NodePath(from_node)) as GraphNode
	if not view:
		return
	var node:QuestNodeDefinition = view.get_meta(&"quest_node")
	var target: StringName = _name_to_id[String(to_node)]
	if target.is_empty() or node.next_node_ids.has(target) == connected:
		return
	var links := node.next_node_ids.duplicate()
	if connected:
		links.append(target)
	else:
		links = GraphEditActions.without_ids(links, {target: true})
	undo.create_action("Connect Quest Nodes" if connected else "Disconnect Quest Nodes")
	GraphEditActions.change(undo, node, &"next_node_ids", links)
	undo.add_do_method(_refresh_links.bind(_editing, node))
	undo.add_undo_method(_refresh_links.bind(_editing, node))
	undo.commit_action()


func _refresh_links(owner:QuestDefinition, node:QuestNodeDefinition) -> void:
	if _editing != owner:
		return
	for view in _node_views:
		if view.get_meta(&"quest_node") == node:
			for link in _graph.get_connection_list():
				if link.from_node == view.name and link.from_port == 0:
					_graph.disconnect_node(link.from_node, link.from_port, link.to_node, link.to_port)
			_draw_next_links(node, view)
			break


func _draw_next_links(node:QuestNodeDefinition, view:GraphNode) -> void:
	for target in node.next_node_ids:
		if _id_to_name.has(target):
			_graph.connect_node(view.name, 0, StringName(_id_to_name[target]), 0)


func _draw_prerequisites(node:QuestNodeDefinition, view:GraphNode) -> void:
	for required_id in node.prerequisites:
		var source := StringName(_id_to_name.get(required_id, &""))
		if not source.is_empty() and source != view.name:
			_graph.connect_node(source, 1, view.name, 1)


func _change_prerequisite_link(from_node:StringName, to_node:StringName, connected:bool) -> void:
	if not _editing or not undo or from_node == to_node:
		return
	var required_id:StringName = _name_to_id.get(String(from_node), &"")
	var target := _graph.get_node_or_null(NodePath(to_node)) as GraphNode
	if required_id.is_empty() or not target or not target.has_meta(&"quest_node"):
		return
	var node:QuestNodeDefinition = target.get_meta(&"quest_node")
	if node.prerequisites.has(required_id) == connected:
		return
	var required := node.prerequisites.duplicate()
	if connected:
		var matches := 0
		for candidate in _editing.nodes:
			matches += int(candidate.id == required_id)
		if matches != 1:
			return
		required.append(required_id)
	else:
		required = GraphEditActions.without_ids(required, {required_id: true})
	_apply_prerequisites(_editing, node, required, node.join_mode)


func _apply_prerequisites(owner:QuestDefinition, node:QuestNodeDefinition,
		required:Array[StringName], mode:QuestNodeDefinition.JoinMode) -> void:
	if owner != _editing or not undo or not owner.nodes.has(node):
		return
	if node.prerequisites == required and node.join_mode == mode:
		return
	undo.create_action("Edit Quest Prerequisites")
	GraphEditActions.change(undo, node, &"prerequisites", required)
	GraphEditActions.change(undo, node, &"join_mode", mode)
	var refresh := _refresh_prerequisites.bind(owner, node)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _refresh_prerequisites(owner:QuestDefinition, node:QuestNodeDefinition) -> void:
	if owner != _editing:
		return
	_validation.hide()
	for view in _node_views:
		if view.get_meta(&"quest_node") != node:
			continue
		for link in _graph.get_connection_list():
			if link.to_node == view.name and link.to_port == 1:
				_graph.disconnect_node(link.from_node, link.from_port, link.to_node, link.to_port)
		_draw_prerequisites(node, view)
		_update_prerequisite_button(node, view.get_meta(&"quest_prerequisites"))
		break


func _update_prerequisite_button(node:QuestNodeDefinition, button:Button) -> void:
	button.text = "Prerequisites…"
	if not node.prerequisites.is_empty():
		var mode := "Any" if node.join_mode == QuestNodeDefinition.JoinMode.ANY else "All"
		button.text = "Prerequisites… · %s %d" % [mode, node.prerequisites.size()]


func _add_node() -> void:
	if not _editing or not undo:
		return
	var nd := QuestNodeDefinition.new()
	nd.id = _next_node_id()
	nd.editor_position = (_graph.scroll_offset + Vector2(80.0 + (_editing.nodes.size() + 1) * 10.0, 80.0)) / _graph.zoom
	var nodes := _editing.nodes.duplicate()
	nodes.append(nd)
	undo.create_action("Add Quest Node")
	GraphEditActions.change(undo, _editing, &"nodes", nodes)
	undo.add_do_method(_refresh_graph.bind(_editing))
	undo.add_undo_method(_refresh_graph.bind(_editing))
	undo.commit_action()


func _duplicate_nodes() -> void:
	if not _editing or not undo:
		return
	var plan := GraphEditActions.duplicate_selection(_node_views, &"quest_node")
	_insert_copies(plan, "Duplicate Quest Nodes")


func _copy_nodes() -> void:
	if _editing:
		_graph_histories.copy_selection(_editing, _node_views, &"quest_node")


func _paste_nodes() -> void:
	if not _editing or not undo:
		return
	var origin := (_graph.scroll_offset + Vector2(100, 100)) / _graph.zoom
	var plan := _graph_histories.paste_selection(_editing, _node_views, &"quest_node", origin)
	_insert_copies(plan, "Paste Quest Nodes")


func _insert_copies(plan:Dictionary, action:String) -> void:
	if plan.is_empty() or plan.copies.is_empty():
		return
	var nodes := _editing.nodes.duplicate()
	var keep_outside:bool = plan.get("keep_outside", true)
	for copy:QuestNodeDefinition in plan.copies.values():
		copy.next_node_ids = GraphEditActions.remap_ids(copy.next_node_ids, plan.targets, keep_outside)
		copy.prerequisites = GraphEditActions.remap_ids(copy.prerequisites, plan.targets, keep_outside)
		nodes.append(copy)
	undo.create_action(action)
	GraphEditActions.change(undo, _editing, &"nodes", nodes)
	undo.add_do_method(_refresh_selection.bind(_editing, plan.copies.values()))
	undo.add_undo_method(_refresh_selection.bind(_editing, GraphEditActions.selected_nodes(_node_views, &"quest_node")))
	undo.commit_action()


func _refresh_selection(owner:QuestDefinition, records:Array) -> void:
	if _editing == owner:
		_rebuild()
		GraphEditActions.select_resources(_node_views, &"quest_node", records)


func _rename_node(node:QuestNodeDefinition, id:StringName, update_links:bool) -> void:
	if not _editing or not undo or not _editing.nodes.has(node):
		return
	undo.create_action("Rename Quest Node")
	GraphEditActions.change(undo, node, &"id", id)
	if update_links:
		var targets := {node.id: id}
		GraphEditActions.change(undo, _editing, &"start_node_ids", GraphEditActions.remap_ids(_editing.start_node_ids, targets))
		GraphEditActions.change(undo, _editing, &"completion_node_ids", GraphEditActions.remap_ids(_editing.completion_node_ids, targets))
		for objective in _editing.nodes:
			GraphEditActions.change(undo, objective, &"next_node_ids", GraphEditActions.remap_ids(objective.next_node_ids, targets))
			GraphEditActions.change(undo, objective, &"prerequisites", GraphEditActions.remap_ids(objective.prerequisites, targets))
		for stage in _editing.stages:
			GraphEditActions.change(undo, stage, &"trigger_nodes", GraphEditActions.remap_ids(stage.trigger_nodes, targets))
	var refresh := _refresh_selection.bind(_editing, [node])
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _apply_rules(owner:QuestDefinition, starts:Array[StringName], completion:Array[StringName]) -> void:
	if owner != _editing or not undo:
		return
	if starts == owner.start_node_ids and completion == owner.completion_node_ids:
		return
	undo.create_action("Edit Quest Rules")
	GraphEditActions.change(undo, owner, &"start_node_ids", starts)
	GraphEditActions.change(undo, owner, &"completion_node_ids", completion)
	undo.add_do_method(_refresh_rules.bind(owner))
	undo.add_undo_method(_refresh_rules.bind(owner))
	undo.commit_action()


func _apply_stages(owner:QuestDefinition, stages:Array[QuestStage]) -> void:
	if owner != _editing or not undo or stages == owner.stages:
		return
	undo.create_action("Edit Quest Journal Stages")
	GraphEditActions.change(undo, owner, &"stages", stages)
	undo.add_do_method(_validation.hide)
	undo.add_undo_method(_validation.hide)
	undo.commit_action()


func _open_target_template(owner:QuestDefinition) -> void:
	if owner == _editing:
		_template_dialog.open_for.call_deferred(owner)


func _apply_target(owner:QuestDefinition, node:QuestNodeDefinition, value:StringName) -> void:
	if owner != _editing or not undo or not owner.nodes.has(node) or node.target_id == value:
		return
	undo.create_action("Set Quest Objective Target")
	GraphEditActions.change(undo, node, &"target_id", value)
	var refresh := _refresh_target.bind(owner, node)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _refresh_target(owner:QuestDefinition, node:QuestNodeDefinition) -> void:
	if owner != _editing:
		return
	for view in _node_views:
		if view.get_meta(&"quest_node") == node:
			var field:LineEdit = view.get_meta(&"quest_target_field")
			field.text = String(node.target_id)
			break
	_validation.hide()
	_queue_save_status()


func _apply_template(owner:QuestDefinition, aliases:Array[QuestAlias], parameters:Dictionary, renames:Dictionary) -> void:
	if owner != _editing or not undo or (aliases == owner.aliases and parameters == owner.parameters):
		return
	undo.create_action("Edit Quest Template")
	GraphEditActions.change(undo, owner, &"aliases", aliases)
	GraphEditActions.change(undo, owner, &"parameters", parameters)
	if not renames.is_empty():
		var tokens := RegEx.create_from_string("\\{([^{}]+)\\}")
		GraphEditActions.change(undo, owner, &"quest_name", _rename_placeholders(owner.quest_name, renames, tokens))
		GraphEditActions.change(undo, owner, &"description", _rename_placeholders(owner.description, renames, tokens))
		for node in owner.nodes:
			GraphEditActions.change(undo, node, &"description", _rename_placeholders(node.description, renames, tokens))
			var target := _rename_placeholders(String(node.target_id), renames, tokens)
			GraphEditActions.change(undo, node, &"target_id", StringName(target))
		for stage in owner.stages:
			if stage:
				GraphEditActions.change(undo, stage, &"objective", _rename_placeholders(stage.objective, renames, tokens))
				GraphEditActions.change(undo, stage, &"log_entry", _rename_placeholders(stage.log_entry, renames, tokens))
	var refresh := _refresh_selection.bind(owner, GraphEditActions.selected_nodes(_node_views, &"quest_node"))
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _rename_placeholders(text:String, renames:Dictionary, tokens:RegEx) -> String:
	var parts := PackedStringArray()
	var cursor := 0
	for token in tokens.search_all(text):
		var name := token.get_string(1)
		if not renames.has(name):
			continue
		parts.append(text.substr(cursor, token.get_start() - cursor))
		parts.append("{%s}" % renames[name])
		cursor = token.get_end()
	parts.append(text.substr(cursor))
	return "".join(parts)


func _refresh_rules(owner:QuestDefinition) -> void:
	if owner != _editing:
		return
	_validation.hide()
	var starts := _id_set(owner.start_node_ids)
	var completion := _id_set(owner.completion_node_ids)
	for view in _node_views:
		var objective:QuestNodeDefinition = view.get_meta(&"quest_node")
		var role:Label = view.get_meta(&"quest_role")
		var badges := PackedStringArray()
		if starts.has(objective.id):
			badges.append("Start")
		if completion.has(objective.id):
			badges.append("Required")
		role.text = " · ".join(badges)
		role.visible = not badges.is_empty()


func _id_set(ids:Array[StringName]) -> Dictionary:
	var result := {}
	for id in ids:
		result[id] = true
	return result


func _on_delete_nodes_request(node_names: Array) -> void:
	if not _editing or not undo:
		return
	var selected := GraphEditActions.selected_resources(_graph, node_names, &"quest_node")
	if selected.is_empty():
		return
	var removed := {}
	for node:QuestNodeDefinition in selected:
		removed[node.id] = true
	var kept: Array[QuestNodeDefinition] = []
	for node in _editing.nodes:
		if not selected.has(node):
			kept.append(node)
			removed.erase(node.id)
	undo.create_action("Delete Quest Nodes")
	GraphEditActions.change(undo, _editing, &"nodes", kept)
	GraphEditActions.change(undo, _editing, &"start_node_ids", GraphEditActions.without_ids(_editing.start_node_ids, removed))
	GraphEditActions.change(undo, _editing, &"completion_node_ids", GraphEditActions.without_ids(_editing.completion_node_ids, removed))
	for node in kept:
		GraphEditActions.change(undo, node, &"next_node_ids", GraphEditActions.without_ids(node.next_node_ids, removed))
		GraphEditActions.change(undo, node, &"prerequisites", GraphEditActions.without_ids(node.prerequisites, removed))
	for stage in _editing.stages:
		GraphEditActions.change(undo, stage, &"trigger_nodes", GraphEditActions.without_ids(stage.trigger_nodes, removed))
	undo.add_do_method(_refresh_graph.bind(_editing))
	undo.add_undo_method(_refresh_graph.bind(_editing))
	undo.commit_action()


func _refresh_graph(owner:QuestDefinition) -> void:
	if _editing == owner:
		_rebuild()


func _shortcut_input(event:InputEvent) -> void:
	if workspace_hosted:
		var focused := get_viewport().gui_get_focus_owner()
		if not focused or not is_ancestor_of(focused):
			return
	if is_visible_in_tree() and GraphEditActions.handle_history_shortcut(event, undo):
		get_viewport().set_input_as_handled()


func _record_graph_move() -> void:
	GraphEditActions.record_positions(undo, _editing, self, _node_views, &"quest_node")


func _sync_graph_positions(owner:QuestDefinition) -> void:
	if owner == _editing:
		GraphEditActions.sync_positions(_node_views, &"quest_node")


## First unused "node_N" id, robust against deletions.
func _next_node_id() -> StringName:
	var taken := {}
	for nd: QuestNodeDefinition in _editing.nodes:
		taken[nd.id] = true
	var n := _editing.nodes.size()
	while taken.has(StringName("node_%d" % n)):
		n += 1
	return StringName("node_%d" % n)


func _validate() -> void:
	if not _editing:
		return
	var engine := QuestGraphEngine.new()
	var report := engine.validate_definition_graph(_editing)
	var issues:Array[Dictionary] = []
	for issue in report.issues:
		issues.append({type = issue.type, node_id = issue.node_id, detail = issue.detail})
	var known := {}
	var reported_duplicates := {}
	for nd: QuestNodeDefinition in _editing.nodes:
		if nd.id.is_empty() and not known.has(nd.id):
			issues.append({type = "missing_node_id", node_id = nd.id, detail = "Assign an ID to the unnamed objective."})
		elif known.has(nd.id) and not reported_duplicates.has(nd.id):
			issues.append({type = "duplicate_node_id", node_id = nd.id,
				detail = "Multiple objectives use the ID '%s'." % nd.id})
			reported_duplicates[nd.id] = true
		known[nd.id] = true
	for nd: QuestNodeDefinition in _editing.nodes:
		for next_id: StringName in nd.next_node_ids:
			if not known.has(next_id):
				issues.append({type = "dangling_link", node_id = nd.id,
					detail = "Node '%s' links to unknown node '%s'." % [nd.id, next_id]})
		for required_id in nd.prerequisites:
			if required_id.is_empty() or not known.has(required_id):
				issues.append({type = "missing_prerequisite", node_id = nd.id,
					detail = "Node '%s' requires unknown node '%s'." % [nd.id, required_id]})
	for id in _editing.start_node_ids:
		if id.is_empty() or not known.has(id):
			issues.append({type = "missing_start", detail = "Quest Rules start at unknown node '%s'." % id})
	for id in _editing.completion_node_ids:
		if id.is_empty() or not known.has(id):
			issues.append({type = "missing_completion", detail = "Quest Rules require unknown node '%s'." % id})
	issues.append_array(engine.validate_stages(_editing))
	issues.append_array(engine.validate_aliases(_editing))
	_validation.open_report(_graph, _name_to_id, issues, "Quest '%s' passed validation." % _editing.id)


func _queue_save_status() -> void:
	if _save_status_queued:
		return
	_save_status_queued = true
	_refresh_save_status.call_deferred()


func _restore_draft(draft:Resource) -> void:
	undo.create_action("Recover Graph Draft")
	GraphEditActions.recover_properties(undo, _editing, draft)
	var refresh := _refresh_graph.bind(_editing)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _refresh_save_status() -> void:
	_save_status_queued = false
	_navigation.refresh_drafts(_graph_histories.kept_drafts())
	_save_button.disabled = _editing == null
	var dirty := _graph_histories.is_dirty(_editing)
	_recovery.schedule_checkpoint(_editing, dirty)
	_save_button.text = "Save Resource *" if dirty else "Save Resource"
	_save_button.tooltip_text = "Save the unsaved graph changes." if dirty else "Write the graph to its resource file."


func _show_checkpoint_status(record:Resource, result:Error) -> void:
	if record != _editing:
		return
	match result:
		OK:
			_save_button.tooltip_text = "Unsaved graph changes. A local recovery checkpoint is available."
		ERR_ALREADY_EXISTS:
			_save_button.tooltip_text = "Unsaved graph changes. An earlier recovery draft is still available."
		_:
			_save_button.tooltip_text = "Could not write a recovery checkpoint (%s)." % error_string(result)


func _save() -> GraphNavigationDialog.SaveResult:
	if not _editing:
		return GraphNavigationDialog.SaveResult.FAILED
	var path := _editing.resource_path
	if path.is_empty() or path.contains("::"):
		_alert("Save the record as a standalone resource, or save its owning scene or resource in Godot.", "Cannot Save")
		return GraphNavigationDialog.SaveResult.FAILED
	if _graph_histories.has_save_conflict(_editing):
		_save_conflict.open_for(_editing)
		return GraphNavigationDialog.SaveResult.WAITING_FOR_COPY
	var result := ResourceSaver.save(_editing)
	if result != OK:
		_alert("Could not save %s (%s)." % [path, error_string(result)], "Cannot Save")
		return GraphNavigationDialog.SaveResult.FAILED
	_graph_histories.remember_saved(_editing)
	_refresh_save_status()
	EditorInterface.get_resource_filesystem().update_file(path)
	return GraphNavigationDialog.SaveResult.SAVED


func _alert(msg: String, title: String) -> void:
	var dlg := AcceptDialog.new()
	add_child(dlg)
	dlg.title = title
	dlg.dialog_text = msg
	dlg.popup_centered()
	_free_dialog_on_close(dlg)


## AcceptDialog has no `cancelled` signal (only ConfirmationDialog does), so
## hook OK plus the window's own close request — otherwise every X-close
## leaks a dialog.
func _free_dialog_on_close(dlg: AcceptDialog) -> void:
	dlg.confirmed.connect(dlg.queue_free)
	dlg.close_requested.connect(dlg.queue_free)


## Convert a node [StringName] id to a valid Godot node name (no spaces or slashes).
func _safe(id: StringName) -> String:
	return str(id).replace(" ", "_").replace("/", "_")


## Trigger types straight from the QuestNodeDefinition export hint, so the
## editor can never drift out of sync with the runtime. Static for tests.
static func _trigger_types() -> Array:
	for prop: Dictionary in ClassDB.class_get_property_list("QuestNodeDefinition"):
		if str(prop.get("name", "")) == "trigger_type":
			var options := str(prop.get("hint_string", "")).split(",", false)
			if not options.is_empty():
				return options
	return ["kill", "pickup", "talk", "custom"]


## Collision-proof variant: "a b" and "a_b" must not share a GraphNode name,
## or connections would misroute.
func _unique_safe(id: StringName) -> String:
	var base := _safe(id)
	if base.is_empty():
		base = "node"
	var candidate := base
	var suffix := 1
	while _name_to_id.has(candidate):
		suffix += 1
		candidate = "%s_%d" % [base, suffix]
	return candidate
