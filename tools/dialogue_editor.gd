@tool
extends Control
## Visual graph editor for [DialogueDefinition] resources.
##
## Each [DialogueNode] appears as a [GraphNode]:
##   - Slot 0 (row "▷ in"):  left port only  → incoming connections.
##   - Choice rows show the normal branch first, followed by persuasion failure branches.
##
## Connecting from node A port P to node B sets
## [member DialogueChoice.next_node_id] on choice P of A to B's id.
## Disconnecting clears [member DialogueChoice.next_node_id] (keeps the choice text).
##
## The right-hand panel shows full properties and choices for the selected node.
## Opened by the [DialogueEditorPlugin] inspector plugin.


const _COLOR_IN := Color(0.4, 0.7, 1.0)
const _COLOR_OUT := Color(1.0, 0.75, 0.2)
const _COLOR_FAILURE := Color(0.95, 0.45, 0.62)
const GraphNodeSearch := preload("res://addons/skelerealms/tools/graph_node_search.gd")
const GraphValidationReport := preload("res://addons/skelerealms/tools/graph_validation_report.gd")
const GraphEditActions := preload("res://addons/skelerealms/tools/graph_edit_actions.gd")
const GraphSaveConflict := preload("res://addons/skelerealms/tools/graph_save_conflict.gd")
const GraphNavigationDialog := preload("res://addons/skelerealms/tools/graph_navigation_dialog.gd")
const GraphRecoveryDialog := preload("res://addons/skelerealms/tools/graph_recovery_dialog.gd")
const GraphNodeRename := preload("res://addons/skelerealms/tools/graph_node_rename.gd")
const DialoguePlaytest := preload("res://addons/skelerealms/tools/dialogue_playtest.gd")
const DialogueRuleDialog := preload("res://addons/skelerealms/tools/dialogue_rule_dialog.gd")

signal closed

var workspace_hosted := false
var _record_title:Label
var _close_record:Button
var undo: UndoRedo
var _graph_histories := GraphEditActions.new()
var _graph: GraphEdit
var _props_scroll: ScrollContainer
var _props: VBoxContainer
var _editing: DialogueDefinition
var _selected_node: DialogueNode
var _find_button: Button
var _playtest_button: Button
var _playtest: DialoguePlaytest
var _rule_dialog: DialogueRuleDialog
var _save_button: Button
var _save_conflict: GraphSaveConflict
var _navigation: GraphNavigationDialog
var _recovery: GraphRecoveryDialog
var _rename_dialog: GraphNodeRename
var _save_status_queued := false
var _find_dialog: GraphNodeSearch
var _validation: GraphValidationReport
var _persuasion: ConfirmationDialog
var _attempt_skill: LineEdit
var _attempt_difficulty: LineEdit
var _difficulty_error: Label
var _failure_target: OptionButton
var _attempt_node: DialogueNode
var _attempt_choice: DialogueChoice
var _node_views: Array[GraphNode] = []
## Maps safe node name (String) → DialogueNode id (StringName).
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
	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root_vbox)

	# ── Toolbar ──
	var toolbar:Container = HFlowContainer.new() if workspace_hosted else HBoxContainer.new()
	var title_lbl := Label.new()
	title_lbl.text = "  Dialogue Tree Editor"
	var heading:Container = HBoxContainer.new() if workspace_hosted else toolbar
	root_vbox.add_child(heading)
	heading.add_child(title_lbl)
	if workspace_hosted:
		_record_title = title_lbl
		_record_title.text = "Open a dialogue from Content"
		_record_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_record_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_close_record = Button.new()
		_close_record.text = "Close Record"
		_close_record.hide()
		_close_record.pressed.connect(request_close)
		heading.add_child(_close_record)
		root_vbox.add_child(toolbar)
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

	# ── Main area: graph + properties panel ──
	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.split_offset = 800
	root_vbox.add_child(split)

	_graph = GraphEdit.new()
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.connection_request.connect(_on_connection_request)
	_graph.disconnection_request.connect(_on_disconnection_request)
	_graph.delete_nodes_request.connect(_on_delete_nodes_request)
	_graph.duplicate_nodes_request.connect(_duplicate_nodes)
	_graph.copy_nodes_request.connect(_copy_nodes)
	_graph.paste_nodes_request.connect(_paste_nodes)
	_graph.end_node_move.connect(_record_graph_move)
	_graph.add_valid_connection_type(1, 0)
	_graph.node_selected.connect(_on_node_selected)
	split.add_child(_graph)

	_props_scroll = ScrollContainer.new()
	_props_scroll.custom_minimum_size.x = 300
	_props_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(_props_scroll)

	_props = VBoxContainer.new()
	_props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_props_scroll.add_child(_props)

	_show_props_placeholder()
	_build_find()
	_validation = GraphValidationReport.new()
	_validation.node_located.connect(_on_node_located)
	add_child(_validation)
	_save_conflict = GraphSaveConflict.new()
	_save_conflict.copy_saved.connect(func(record:Resource):
		_recovery.cancel_checkpoint()
		if not _recovery.copy_saved():
			_graph_histories.forget_draft(_editing)
		if not _navigation.copy_saved():
			edit(record as DialogueDefinition))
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
	_rename_dialog.install(toolbar, _graph, &"dialogue_node", _rename_node)
	_build_persuasion_dialog()
	_playtest = DialoguePlaytest.new()
	_playtest.node_requested.connect(_locate_playtest_node)
	add_child(_playtest)
	_rule_dialog = DialogueRuleDialog.new()
	_rule_dialog.rules_applied.connect(_apply_choice_rules)
	add_child(_rule_dialog)


func _build_find() -> void:
	_find_dialog = GraphNodeSearch.new()
	_find_dialog.title = "Find Dialogue Node"
	_find_dialog.placeholder_text = "Search node ID, speaker, dialogue, or choice…"
	_find_dialog.node_located.connect(_on_node_located)
	add_child(_find_dialog)


func _open_find() -> void:
	if _editing:
		_find_dialog.open_for(_graph, _node_views, _describe_node)


func _locate_playtest_node(id:StringName) -> void:
	if not _editing or not _is_unique_node_id(id):
		return
	var view := _graph.get_node_or_null(NodePath(_id_to_name[id])) as GraphNode
	if view:
		GraphNodeSearch.focus_node(_graph, view)
		_on_node_located(view)


func _describe_node(graph_node:GraphNode, terms:PackedStringArray) -> String:
	var node:DialogueNode = graph_node.get_meta(&"dialogue_node")
	var searchable := "%s %s %s %s" % [node.id, node.speaker, node.text, node.voice_id]
	var preview := node.text
	for choice in node.choices:
		if not choice:
			continue
		var choice_text := "%s %s" % [choice.id, choice.text]
		if preview == node.text:
			for term in terms:
				if not searchable.containsn(term) and choice_text.containsn(term):
					preview = "Choice · " + choice.text
					break
		searchable += " " + choice_text
	if not GraphNodeSearch.matches(searchable, terms):
		return ""
	var label := graph_node.title
	if not node.speaker.is_empty():
		label += " · " + node.speaker
	if not preview.is_empty():
		label += " · " + preview
	return label


func _on_node_located(node:GraphNode) -> void:
	if _selected_node != node.get_meta(&"dialogue_node"):
		_on_node_selected(node)
	_props_scroll.scroll_vertical = 0


## Open a [DialogueDefinition] for editing.
func request_open(definition:DialogueDefinition) -> void:
	var record := _graph_histories.draft_for(definition) as DialogueDefinition
	_navigation.navigate(_editing, record != _editing and _graph_histories.is_dirty(_editing),
		_open_graph.bind(record), _save)


func request_close() -> void:
	_navigation.navigate(_editing, _graph_histories.is_dirty(_editing), _close_graph, _save)


func _open_graph(definition:DialogueDefinition) -> void:
	if definition != _editing:
		edit(definition)
	if not workspace_hosted:
		var window := get_window()
		if window.visible:
			window.grab_focus()
		else:
			window.popup_centered_clamped(Vector2i(1400, 900), 0.9)
	_recovery.offer(_editing)


func _close_graph() -> void:
	if not workspace_hosted:
		get_window().hide()
	edit(null)
	closed.emit()


func edit(definition: DialogueDefinition) -> void:
	_save_conflict.hide()
	_recovery.hide()
	_persuasion.hide()
	_playtest.hide()
	_rule_dialog.hide()
	if _editing != definition:
		_find_dialog.reset_query()
	_find_dialog.hide()
	if undo and undo.version_changed.is_connected(_queue_save_status):
		undo.version_changed.disconnect(_queue_save_status)
	_editing = definition
	if workspace_hosted:
		_record_title.text = String(definition.id) if definition else "Open a dialogue from Content"
		_close_record.visible = definition != null
	if definition and get_parent() is Window:
		get_window().title = "Dialogue Tree Editor — %s" % definition.id
	undo = _graph_histories.history_for(definition)
	if undo:
		undo.version_changed.connect(_queue_save_status)
	_selected_node = null
	_find_button.disabled = definition == null
	_playtest_button.disabled = definition == null
	_rebuild()
	_graph_histories.begin_tracking(definition)
	_refresh_save_status()
	_show_props_placeholder()


func _rebuild() -> void:
	_validation.hide()
	_rename_dialog.reset()
	_node_views.clear()
	_name_to_id.clear()
	_id_to_name.clear()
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
	for nd: DialogueNode in _editing.nodes:
		if nd.editor_position != Vector2.ZERO:
			use_stored = true
			break
	var cols := maxi(1, ceili(sqrt(_editing.nodes.size())))
	for i: int in range(_editing.nodes.size()):
		var nd: DialogueNode = _editing.nodes[i]
		var pos := nd.editor_position if use_stored else Vector2(i % cols * 340 + 40, i / cols * 240 + 40)
		_create_graph_node(nd, pos)

	for view in _node_views:
		_draw_choice_edges(view, view.get_meta(&"dialogue_node"))


func _create_graph_node(nd: DialogueNode, pos: Vector2) -> void:
	var gn := GraphNode.new()
	var safe_name := _unique_safe(nd.id)
	gn.name = safe_name
	gn.set_meta(&"dialogue_node", nd)
	gn.title = str(nd.id) if nd.id else "(unnamed)"
	var start_badge := Label.new()
	start_badge.text = "Start"
	start_badge.visible = not nd.id.is_empty() and nd.id == _editing.start_node_id
	gn.get_titlebar_hbox().add_child(start_badge)
	gn.set_meta(&"start_badge", start_badge)
	gn.position_offset = pos
	nd.editor_position = pos
	_name_to_id[safe_name] = nd.id
	_id_to_name[nd.id] = safe_name

	# ── Slot 0: input row ──
	var in_row := Label.new()
	in_row.text = " ▷  in"
	gn.add_child(in_row)
	gn.set_slot(0, true, 0, _COLOR_IN, false, 0, _COLOR_OUT)

	# ── Slot 1: speaker + text preview (display only, no ports) ──
	var info_box := VBoxContainer.new()
	gn.add_child(info_box)
	var speaker_lbl := Label.new()
	speaker_lbl.text = nd.speaker if nd.speaker != "" else "(no speaker)"
	speaker_lbl.add_theme_color_override(&"font_color", Color(0.8, 0.8, 0.5))
	info_box.add_child(speaker_lbl)
	var text_lbl := Label.new()
	var preview := nd.text.left(48) + ("…" if nd.text.length() > 48 else "")
	text_lbl.text = preview if preview != "" else "(no text)"
	text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_lbl.custom_minimum_size.x = 200
	info_box.add_child(text_lbl)
	if nd.terminal:
		var term_lbl := Label.new()
		term_lbl.text = "[ terminal ]"
		term_lbl.add_theme_color_override(&"font_color", Color(1.0, 0.5, 0.5))
		info_box.add_child(term_lbl)
	gn.set_slot(1, false, 0, _COLOR_IN, false, 0, _COLOR_OUT)

	# ── Slots 2+: one row per choice (right port only) ──
	_add_choice_slots(gn, nd)

	_graph.add_child(gn)
	_node_views.append(gn)


func _add_choice_slots(gn: GraphNode, nd: DialogueNode) -> void:
	for p: int in range(nd.choices.size()):
		var ch: DialogueChoice = nd.choices[p]
		var ch_row := Label.new()
		var ch_preview := ch.text.left(32) + ("…" if ch.text.length() > 32 else "")
		ch_row.text = "[%d] %s" % [p, ch_preview if ch_preview != "" else "(empty)"]
		gn.add_child(ch_row)
		var slot_idx := p + 2
		gn.set_slot(slot_idx, false, 0, _COLOR_IN, true, 0, _COLOR_OUT)
	for index in range(nd.choices.size()):
		var choice := nd.choices[index]
		if _shows_failure_branch(choice):
			var row := Label.new()
			row.text = "[%d] On Failure" % index
			if choice.attempt_skill.is_empty():
				row.text += " (inactive)"
			gn.add_child(row)
			gn.set_slot(row.get_index(), false, 0, _COLOR_IN, true, 1, _COLOR_FAILURE)


func _shows_failure_branch(choice:DialogueChoice) -> bool:
	return not choice.attempt_skill.is_empty() or not choice.fail_next_node_id.is_empty()


func _failure_choices(node:DialogueNode) -> Array[DialogueChoice]:
	return node.choices.filter(_shows_failure_branch)


func _draw_choice_edges(view:GraphNode, node:DialogueNode) -> void:
	for index in range(node.choices.size()):
		_draw_choice_wire(view, index, node.choices[index].next_node_id)
	var choices := _failure_choices(node)
	for index in range(choices.size()):
		_draw_choice_wire(view, node.choices.size() + index, choices[index].fail_next_node_id)


func _draw_choice_wire(view:GraphNode, port:int, id:StringName) -> void:
	if not id.is_empty() and _id_to_name.has(id):
		_graph.connect_node(view.name, port, StringName(_id_to_name[id]), 0)


func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_change_graph_link(from_node, from_port, to_node, to_port, true)


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	_change_graph_link(from_node, from_port, to_node, to_port, false)


func _change_graph_link(from_node:StringName, port:int, to_node:StringName, to_port:int, connected:bool) -> void:
	if not _editing or to_port != 0 or not _name_to_id.has(String(to_node)):
		return
	var view := _graph.get_node_or_null(NodePath(from_node)) as GraphNode
	if not view:
		return
	var node:DialogueNode = view.get_meta(&"dialogue_node")
	if port < 0:
		return
	var choice:DialogueChoice
	var field := &"next_node_id"
	if port < node.choices.size():
		choice = node.choices[port]
	else:
		var branches := _failure_choices(node)
		var index := port - node.choices.size()
		if index >= branches.size():
			return
		choice = branches[index]
		field = &"fail_next_node_id"
	var target: StringName = _name_to_id[String(to_node)]
	if not connected and choice.get(field) != target:
		return
	_update_choice_target(node, choice, target if connected else &"", field)


func _on_node_selected(node: Node) -> void:
	if not (node is GraphNode):
		return
	_selected_node = node.get_meta(&"dialogue_node") as DialogueNode
	_refresh_props()


func _refresh_props() -> void:
	if not _selected_node:
		_show_props_placeholder()
		return
	_show_props_for_node(_selected_node)


func _show_props_placeholder() -> void:
	_clear_props()
	var lbl := Label.new()
	lbl.text = "Select a node in the graph\nto edit its properties."
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_color_override(&"font_color", Color(0.6, 0.6, 0.6))
	_props.add_child(lbl)


func _show_props_for_node(nd: DialogueNode) -> void:
	_clear_props()

	var id_lbl := Label.new()
	id_lbl.text = "Node: %s" % str(nd.id)
	id_lbl.add_theme_font_size_override(&"font_size", 14)
	_props.add_child(id_lbl)
	var start := Button.new()
	var already_start := not nd.id.is_empty() and nd.id == _editing.start_node_id
	start.text = "Starting Node" if already_start else "Set as Start"
	start.disabled = already_start or not _is_unique_node_id(nd.id)
	start.pressed.connect(_set_start_node.bind(nd))
	_props.add_child(start)

	_props.add_child(HSeparator.new())

	# Speaker
	var spk_lbl := Label.new()
	spk_lbl.text = "Speaker"
	_props.add_child(spk_lbl)
	var spk_edit := LineEdit.new()
	spk_edit.text = nd.speaker
	spk_edit.text_changed.connect(func(t: String) -> void:
		nd.speaker = t
		_queue_save_status()
		_refresh_graph_node_preview(nd))
	_props.add_child(spk_edit)

	# Text
	var txt_lbl := Label.new()
	txt_lbl.text = "Text"
	_props.add_child(txt_lbl)
	var txt_edit := TextEdit.new()
	txt_edit.text = nd.text
	txt_edit.custom_minimum_size = Vector2(0, 80)
	txt_edit.text_changed.connect(func() -> void:
		nd.text = txt_edit.text
		_queue_save_status()
		_refresh_graph_node_preview(nd))
	_props.add_child(txt_edit)

	# Terminal flag
	var term_box := CheckBox.new()
	term_box.text = "Terminal (ends dialogue)"
	term_box.button_pressed = nd.terminal
	term_box.toggled.connect(func(on: bool) -> void:
		nd.terminal = on
		_queue_save_status()
		_refresh_graph_node_preview(nd))
	_props.add_child(term_box)

	_props.add_child(HSeparator.new())

	# Choices
	var ch_hdr := Label.new()
	ch_hdr.text = "Choices"
	ch_hdr.add_theme_font_size_override(&"font_size", 13)
	_props.add_child(ch_hdr)

	for p: int in range(nd.choices.size()):
		var ch: DialogueChoice = nd.choices[p]
		_props.add_child(_build_choice_row(nd, ch, p))

	var add_ch_btn := Button.new()
	add_ch_btn.text = "+ Add Choice"
	add_ch_btn.pressed.connect(func() -> void: _add_choice(nd))
	_props.add_child(add_ch_btn)


func _build_choice_row(nd: DialogueNode, ch: DialogueChoice, p: int) -> Control:
	var panel := PanelContainer.new()
	var inner := VBoxContainer.new()
	panel.add_child(inner)

	var header := HBoxContainer.new()
	inner.add_child(header)

	var idx_lbl := Label.new()
	idx_lbl.text = "[%d]" % p
	idx_lbl.custom_minimum_size.x = 24
	header.add_child(idx_lbl)

	var inspect_btn := Button.new()
	inspect_btn.text = "Inspect Choice"
	inspect_btn.tooltip_text = "Edit advanced choice properties in the Inspector."
	inspect_btn.pressed.connect(func(): EditorInterface.inspect_object(ch))
	header.add_child(inspect_btn)

	var del_btn := Button.new()
	del_btn.text = "✕"
	del_btn.custom_minimum_size.x = 28
	del_btn.pressed.connect(func() -> void: _remove_choice(nd, p))
	header.add_child(del_btn)

	var ch_txt_edit := LineEdit.new()
	ch_txt_edit.placeholder_text = "Choice text…"
	ch_txt_edit.text = ch.text
	ch_txt_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ch_txt_edit.text_changed.connect(func(t: String) -> void:
		ch.text = t
		_queue_save_status()
		_rebuild_graph_node_slots(nd))
	inner.add_child(ch_txt_edit)

	var next_lbl := Label.new()
	next_lbl.text = "Next on Success" if not ch.attempt_skill.is_empty() else "Next Node"
	inner.add_child(next_lbl)
	var next := OptionButton.new()
	_fill_target_picker(next, ch.next_node_id, "End Conversation")
	next.item_selected.connect(func(index:int):
		_update_choice_target(nd, ch, next.get_item_metadata(index)))
	inner.add_child(next)
	var persuasion := Button.new()
	persuasion.text = "Persuasion Check…"
	persuasion.pressed.connect(_open_persuasion.bind(nd, ch))
	inner.add_child(persuasion)
	if _shows_failure_branch(ch):
		var summary := Label.new()
		var target := String(ch.fail_next_node_id) if ch.fail_next_node_id else "Stay on this line"
		summary.text = "On failure · " + target
		summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		summary.tooltip_text = summary.text
		inner.add_child(summary)

	var rules := Button.new()
	rules.text = "Conditions and Effects…"
	rules.tooltip_text = "%d conditions · %d success effects · %d failure effects" % [
		ch.conditions.size(), ch.effects.size(), ch.fail_effects.size()]
	rules.pressed.connect(_open_choice_rules.bind(nd, ch))
	inner.add_child(rules)

	return panel


func _open_choice_rules(node:DialogueNode, choice:DialogueChoice) -> void:
	if _editing and _editing.nodes.has(node) and node.choices.has(choice):
		_rule_dialog.open_for(_editing, node, choice)


func _apply_choice_rules(owner:DialogueDefinition, node:DialogueNode, choice:DialogueChoice,
		conditions:Array[DialogueChoiceCondition], effects:Array[DialogueChoiceEffect], failures:Array[DialogueChoiceEffect]) -> void:
	if owner != _editing or not undo or not owner.nodes.has(node) or not node.choices.has(choice):
		return
	undo.create_action("Edit Dialogue Conditions and Effects")
	GraphEditActions.change(undo, choice, &"conditions", conditions)
	GraphEditActions.change(undo, choice, &"effects", effects)
	GraphEditActions.change(undo, choice, &"fail_effects", failures)
	var refresh := _refresh_choice_rules.bind(owner, node)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _refresh_choice_rules(owner:DialogueDefinition, node:DialogueNode) -> void:
	if owner == _editing:
		_validation.hide()
		if _selected_node == node:
			_refresh_props()


func _update_choice_target(nd:DialogueNode, ch:DialogueChoice, new_id:StringName, field:StringName = &"next_node_id") -> void:
	if not _editing or not undo or not _editing.nodes.has(nd) or not nd.choices.has(ch) or ch.get(field) == new_id:
		return
	undo.create_action("Change Dialogue Choice Target")
	GraphEditActions.change(undo, ch, field, new_id)
	var refresh := _refresh_choice_edges.bind(_editing, nd, field == &"fail_next_node_id")
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _is_unique_node_id(id:StringName) -> bool:
	if id.is_empty():
		return false
	var matches := 0
	for node in _editing.nodes:
		if node.id == id:
			matches += 1
	return matches == 1


func _set_start_node(node:DialogueNode) -> void:
	if not _editing or not undo or not _editing.nodes.has(node) or node.id == _editing.start_node_id \
			or not _is_unique_node_id(node.id):
		return
	undo.create_action("Set Dialogue Start Node")
	GraphEditActions.change(undo, _editing, &"start_node_id", node.id)
	var refresh := _refresh_start_badges.bind(_editing)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _refresh_start_badges(owner:DialogueDefinition) -> void:
	if _editing != owner:
		return
	_validation.hide()
	for view in _node_views:
		var node:DialogueNode = view.get_meta(&"dialogue_node")
		var badge:Label = view.get_meta(&"start_badge")
		badge.visible = not node.id.is_empty() and node.id == owner.start_node_id
	_refresh_props()


func _fill_target_picker(picker:OptionButton, selected:StringName, empty_text:String) -> void:
	picker.clear()
	picker.fit_to_longest_item = false
	picker.add_item(empty_text)
	picker.set_item_metadata(0, &"")
	var counts:Dictionary[StringName, int] = {}
	if _editing:
		for node in _editing.nodes:
			counts[node.id] = counts.get(node.id, 0) + 1
	var current := 0
	for id in counts:
		if id.is_empty() or counts[id] != 1:
			continue
		var index := picker.item_count
		picker.add_item(String(id))
		picker.set_item_metadata(index, id)
		if id == selected:
			current = index
	if current == 0 and not selected.is_empty():
		current = picker.item_count
		var status := "Duplicate ID" if counts.has(selected) else "Missing"
		picker.add_item("%s · %s" % [status, selected])
		picker.set_item_metadata(current, selected)
		picker.set_item_disabled(current, true)
	picker.select(current)


func _build_persuasion_dialog() -> void:
	_persuasion = ConfirmationDialog.new()
	_persuasion.ok_button_text = "Apply Check"
	_persuasion.confirmed.connect(_apply_persuasion)
	var body := VBoxContainer.new()
	_persuasion.add_child(body)
	var skill_label := Label.new()
	skill_label.text = "Skill ID"
	body.add_child(skill_label)
	_attempt_skill = LineEdit.new()
	_attempt_skill.placeholder_text = "Leave blank to disable the check"
	body.add_child(_attempt_skill)
	var difficulty_label := Label.new()
	difficulty_label.text = "Difficulty"
	body.add_child(difficulty_label)
	_attempt_difficulty = LineEdit.new()
	_attempt_difficulty.tooltip_text = "Higher values decrease the chance of success."
	_attempt_difficulty.text_changed.connect(_validate_difficulty)
	body.add_child(_attempt_difficulty)
	_difficulty_error = Label.new()
	_difficulty_error.text = "Enter a whole number for difficulty."
	_difficulty_error.hide()
	body.add_child(_difficulty_error)
	var failure_label := Label.new()
	failure_label.text = "Next on Failure"
	body.add_child(failure_label)
	_failure_target = OptionButton.new()
	body.add_child(_failure_target)
	add_child(_persuasion)


func _open_persuasion(node:DialogueNode, choice:DialogueChoice) -> void:
	_attempt_node = node
	_attempt_choice = choice
	_persuasion.title = "Persuasion Check — %s" % choice.id
	_attempt_skill.text = String(choice.attempt_skill)
	_attempt_difficulty.text = str(choice.attempt_difficulty)
	_validate_difficulty(_attempt_difficulty.text)
	_fill_target_picker(_failure_target, choice.fail_next_node_id, "Stay on This Line")
	_persuasion.reset_size()
	_persuasion.popup_centered_clamped(Vector2i(460, 260), 0.85)
	_attempt_skill.grab_focus()


func _validate_difficulty(value:String) -> void:
	var text := value.strip_edges()
	var digits := text.trim_prefix("-").trim_prefix("+").lstrip("0")
	var canonical := ("-" if text.begins_with("-") else "") + digits
	var valid := text.is_valid_int() and (digits.is_empty() or canonical == str(text.to_int()))
	_persuasion.get_ok_button().disabled = not valid
	_difficulty_error.visible = not valid


func _apply_persuasion() -> void:
	if _persuasion.get_ok_button().disabled or not _editing or not undo \
			or not _editing.nodes.has(_attempt_node) or not _attempt_node.choices.has(_attempt_choice):
		return
	var skill := StringName(_attempt_skill.text.strip_edges())
	var difficulty := _attempt_difficulty.text.strip_edges().to_int()
	var failure:StringName = _failure_target.get_selected_metadata()
	var choice := _attempt_choice
	if choice.attempt_skill == skill and choice.attempt_difficulty == difficulty and choice.fail_next_node_id == failure:
		return
	undo.create_action("Edit Persuasion Check")
	GraphEditActions.change(undo, choice, &"attempt_skill", skill)
	GraphEditActions.change(undo, choice, &"attempt_difficulty", difficulty)
	GraphEditActions.change(undo, choice, &"fail_next_node_id", failure)
	var refresh := _refresh_choice_edges.bind(_editing, _attempt_node, true)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _add_choice(nd: DialogueNode) -> void:
	var ch := DialogueChoice.new()
	ch.id = _next_choice_id(nd)
	var choices := nd.choices.duplicate()
	choices.append(ch)
	_update_choices(nd, choices, "Add Dialogue Choice")


## First unused "choice_N" id on this node, robust against deletions.
func _next_choice_id(nd: DialogueNode) -> StringName:
	var taken := {}
	for ch: DialogueChoice in nd.choices:
		taken[ch.id] = true
	var n := nd.choices.size()
	while taken.has(StringName("choice_%d" % n)):
		n += 1
	return StringName("choice_%d" % n)


func _remove_choice(nd: DialogueNode, idx: int) -> void:
	if idx < 0 or idx >= nd.choices.size():
		return
	var choices := nd.choices.duplicate()
	choices.remove_at(idx)
	_update_choices(nd, choices, "Remove Dialogue Choice")


func _update_choices(nd:DialogueNode, choices:Array[DialogueChoice], action:String) -> void:
	if not _editing or not undo or not _editing.nodes.has(nd):
		return
	undo.create_action(action)
	GraphEditActions.change(undo, nd, &"choices", choices)
	undo.add_do_method(_refresh_choice_edges.bind(_editing, nd, true))
	undo.add_undo_method(_refresh_choice_edges.bind(_editing, nd, true))
	undo.commit_action()


## Rebuild only the choice slots on an existing [GraphNode] without recreating it.
func _rebuild_graph_node_slots(nd: DialogueNode) -> void:
	var gn := _view_for(nd)
	if not gn:
		return
	# Remove all children after slot 1 (keep slot 0 = in row, slot 1 = info box).
	while gn.get_child_count() > 2:
		var last: Node = gn.get_child(gn.get_child_count() - 1)
		gn.clear_slot(last.get_index())
		gn.remove_child(last)
		last.queue_free()
	# Re-add choice rows.
	_add_choice_slots(gn, nd)


## Refresh the speaker/text preview label on a [GraphNode].
func _refresh_graph_node_preview(nd: DialogueNode) -> void:
	var gn := _view_for(nd)
	if not gn:
		return
	# Info box is child 1, speaker is info_box.get_child(0).
	var info_box: Node = gn.get_child(1)
	if info_box and info_box.get_child_count() >= 2:
		(info_box.get_child(0) as Label).text = nd.speaker if nd.speaker != "" else "(no speaker)"
		var preview := nd.text.left(48) + ("…" if nd.text.length() > 48 else "")
		(info_box.get_child(1) as Label).text = preview if preview != "" else "(no text)"


func _refresh_choice_edges(owner:DialogueDefinition, nd:DialogueNode, ports_changed:bool) -> void:
	if _editing != owner:
		return
	var view := _view_for(nd)
	if not view:
		return
	_validation.hide()
	GraphEditActions.clear_outgoing(_graph, view.name)
	if ports_changed:
		_rebuild_graph_node_slots(nd)
	_draw_choice_edges(view, nd)
	if _selected_node == nd:
		_refresh_props()


func _view_for(nd:DialogueNode) -> GraphNode:
	for view in _node_views:
		if view.get_meta(&"dialogue_node") == nd:
			return view
	return null


func _add_node() -> void:
	if not _editing or not undo:
		return
	var nd := DialogueNode.new()
	nd.id = _next_node_id()
	nd.editor_position = (_graph.scroll_offset + Vector2(80.0 + (_editing.nodes.size() + 1) * 10.0, 80.0)) / _graph.zoom
	var nodes := _editing.nodes.duplicate()
	nodes.append(nd)
	undo.create_action("Add Dialogue Node")
	GraphEditActions.change(undo, _editing, &"nodes", nodes)
	undo.add_do_method(_refresh_graph.bind(_editing, _selected_node))
	undo.add_undo_method(_refresh_graph.bind(_editing, _selected_node))
	undo.commit_action()


func _duplicate_nodes() -> void:
	if not _editing or not undo:
		return
	var plan := GraphEditActions.duplicate_selection(_node_views, &"dialogue_node")
	_insert_copies(plan, "Duplicate Dialogue Nodes")


func _copy_nodes() -> void:
	if _editing:
		_graph_histories.copy_selection(_editing, _node_views, &"dialogue_node")


func _paste_nodes() -> void:
	if not _editing or not undo:
		return
	var origin := (_graph.scroll_offset + Vector2(100, 100)) / _graph.zoom
	var plan := _graph_histories.paste_selection(_editing, _node_views, &"dialogue_node", origin)
	_insert_copies(plan, "Paste Dialogue Nodes")


func _insert_copies(plan:Dictionary, action:String) -> void:
	if plan.is_empty() or plan.copies.is_empty():
		return
	var nodes := _editing.nodes.duplicate()
	var keep_outside:bool = plan.get("keep_outside", true)
	var targets:Dictionary = plan.targets
	for copy:DialogueNode in plan.copies.values():
		for choice in copy.choices:
			if not choice:
				continue
			choice.next_node_id = targets.get(choice.next_node_id, choice.next_node_id if keep_outside else &"")
			choice.fail_next_node_id = targets.get(choice.fail_next_node_id, choice.fail_next_node_id if keep_outside else &"")
		nodes.append(copy)
	undo.create_action(action)
	GraphEditActions.change(undo, _editing, &"nodes", nodes)
	undo.add_do_method(_refresh_duplicate_selection.bind(_editing, plan.copies.values()))
	undo.add_undo_method(_refresh_duplicate_selection.bind(_editing, GraphEditActions.selected_nodes(_node_views, &"dialogue_node")))
	undo.commit_action()


func _refresh_duplicate_selection(owner:DialogueDefinition, records:Array) -> void:
	if _editing == owner:
		_refresh_graph(owner, records[0] if not records.is_empty() else null)
		GraphEditActions.select_resources(_node_views, &"dialogue_node", records)


func _rename_node(node:DialogueNode, id:StringName, update_links:bool) -> void:
	if not _editing or not undo or not _editing.nodes.has(node):
		return
	undo.create_action("Rename Dialogue Node")
	GraphEditActions.change(undo, node, &"id", id)
	if update_links:
		if _editing.start_node_id == node.id:
			GraphEditActions.change(undo, _editing, &"start_node_id", id)
		for line in _editing.nodes:
			for choice in line.choices:
				if choice.next_node_id == node.id:
					GraphEditActions.change(undo, choice, &"next_node_id", id)
				if choice.fail_next_node_id == node.id:
					GraphEditActions.change(undo, choice, &"fail_next_node_id", id)
	var refresh := _refresh_graph.bind(_editing, node)
	undo.add_do_method(refresh)
	undo.add_undo_method(refresh)
	undo.commit_action()


func _on_delete_nodes_request(node_names: Array) -> void:
	if not _editing or not undo:
		return
	var selected := GraphEditActions.selected_resources(_graph, node_names, &"dialogue_node")
	if selected.is_empty():
		return
	var removed := {}
	for node:DialogueNode in selected:
		removed[node.id] = true
	var kept: Array[DialogueNode] = []
	for node in _editing.nodes:
		if not selected.has(node):
			kept.append(node)
			removed.erase(node.id)
	undo.create_action("Delete Dialogue Nodes")
	GraphEditActions.change(undo, _editing, &"nodes", kept)
	if removed.has(_editing.start_node_id):
		GraphEditActions.change(undo, _editing, &"start_node_id", &"")
	for node in kept:
		for choice in node.choices:
			if removed.has(choice.next_node_id):
				GraphEditActions.change(undo, choice, &"next_node_id", &"")
			if removed.has(choice.fail_next_node_id):
				GraphEditActions.change(undo, choice, &"fail_next_node_id", &"")
	var next_selection:DialogueNode = null if selected.has(_selected_node) else _selected_node
	undo.add_do_method(_refresh_graph.bind(_editing, next_selection))
	undo.add_undo_method(_refresh_graph.bind(_editing, _selected_node))
	undo.commit_action()


func _refresh_graph(owner:DialogueDefinition, selection:DialogueNode) -> void:
	if _editing != owner:
		return
	_selected_node = selection
	_rebuild()
	for view in _node_views:
		if view.get_meta(&"dialogue_node") == selection:
			_graph.set_selected(view)
			return
	_refresh_props()


func _shortcut_input(event:InputEvent) -> void:
	if workspace_hosted:
		var focused := get_viewport().gui_get_focus_owner()
		if not focused or not is_ancestor_of(focused):
			return
	if is_visible_in_tree() and GraphEditActions.handle_history_shortcut(event, undo):
		get_viewport().set_input_as_handled()


func _record_graph_move() -> void:
	GraphEditActions.record_positions(undo, _editing, self, _node_views, &"dialogue_node")


func _sync_graph_positions(owner:DialogueDefinition) -> void:
	if owner == _editing:
		GraphEditActions.sync_positions(_node_views, &"dialogue_node")


## First unused "node_N" id, robust against deletions.
func _next_node_id() -> StringName:
	var taken := {}
	for nd: DialogueNode in _editing.nodes:
		taken[nd.id] = true
	var n := _editing.nodes.size()
	while taken.has(StringName("node_%d" % n)):
		n += 1
	return StringName("node_%d" % n)


## Collision-proof node name: "a b" and "a_b" must not share a GraphNode.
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


func _validate() -> void:
	if not _editing:
		return
	var engine := DialogueEngine.new()
	_validation.open_report(_graph, _name_to_id, engine.validate_definition(_editing),
		"Dialogue '%s' passed validation." % _editing.id)


func _queue_save_status() -> void:
	if _save_status_queued:
		return
	_save_status_queued = true
	_refresh_save_status.call_deferred()


func _restore_draft(draft:Resource) -> void:
	undo.create_action("Recover Graph Draft")
	GraphEditActions.recover_properties(undo, _editing, draft)
	var refresh := _refresh_graph.bind(_editing, null)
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


func _clear_props() -> void:
	for child: Node in _props.get_children():
		_props.remove_child(child)
		child.queue_free()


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


## Convert a node [StringName] id to a valid Godot node name.
func _safe(id: StringName) -> String:
	return str(id).replace(" ", "_").replace("/", "_")
