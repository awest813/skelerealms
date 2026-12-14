@tool
extends AcceptDialog
## Presents validation findings and locates nodes whose IDs identify a single graph element.

signal node_located(node:GraphNode)

const GraphNodeSearch := preload("res://addons/skelerealms/tools/graph_node_search.gd")

var _graph:GraphEdit
var _summary:Label
var _issues:ItemList
var _details:TextEdit
var _locate:Button


func _ready() -> void:
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size.x = 480
	add_child(content)
	_summary = Label.new()
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_summary)
	_issues = ItemList.new()
	_issues.custom_minimum_size.y = 130
	_issues.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_issues.item_selected.connect(_show_details)
	_issues.item_activated.connect(_locate_issue)
	content.add_child(_issues)
	_details = TextEdit.new()
	_details.editable = false
	_details.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_details.custom_minimum_size.y = 94
	content.add_child(_details)
	_locate = add_button("Go to Node", false, &"locate")
	custom_action.connect(func(_action:StringName):
		var selected := _issues.get_selected_items()
		if not selected.is_empty():
			_locate_issue(selected[0])
	)


func open_report(graph:GraphEdit, node_ids:Dictionary[String, StringName], results:Array, valid_message:String) -> void:
	_graph = graph
	var paths:Dictionary[StringName, Array] = {}
	for node_name in node_ids:
		var names:Array = paths.get_or_add(node_ids[node_name], [])
		names.append(NodePath(node_name))
	_issues.clear()
	for issue:Dictionary in results:
		var id := StringName(issue.get("node_id", &""))
		var kind := String(issue.get("type", "Issue")).replace("_", " ").capitalize()
		var names:Array = paths.get(id, []) if issue.has("node_id") else []
		var target := NodePath()
		if names.size() == 1:
			target = names[0]
		var label := kind if id.is_empty() else "%s · %s" % [kind, id]
		var index := _issues.add_item(label)
		_issues.set_item_metadata(index, {target = target, detail = issue.get("detail", ""), ambiguous = names.size() > 1})
	title = "Validation Passed" if results.is_empty() else "Graph Validation"
	var count := results.size()
	_summary.text = valid_message if count == 0 else "%d %s found" % [count, "finding" if count == 1 else "findings"]
	_issues.visible = count > 0
	_details.visible = count > 0
	_locate.visible = count > 0
	_locate.disabled = true
	_details.text = ""
	if count > 0:
		_issues.select(0)
		_show_details(0)
	reset_size()
	popup_centered_clamped(Vector2i(620, 370 if count > 0 else 135), 0.85)


func _show_details(index:int) -> void:
	var issue:Dictionary = _issues.get_item_metadata(index)
	_details.text = issue.detail
	_locate.disabled = issue.target.is_empty()
	if issue.ambiguous:
		_details.text += "\n\nMultiple nodes share this ID. Use Find Node to review them."


func _locate_issue(index:int) -> void:
	var issue:Dictionary = _issues.get_item_metadata(index)
	if issue.target.is_empty():
		return
	var node := _graph.get_node_or_null(issue.target) as GraphNode
	if not node:
		_details.text = "The graph changed. Run Validate again to update this finding."
		_locate.disabled = true
		return
	hide()
	GraphNodeSearch.focus_node(_graph, node)
	node_located.emit(node)
