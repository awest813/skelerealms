@tool
extends AcceptDialog
## Node search and navigation shared by the quest and dialogue graphs.

signal node_located(node:GraphNode)

const RESULT_LIMIT := 200

var placeholder_text := ""
var _graph:GraphEdit
var _nodes:Array[GraphNode] = []
var _describe:Callable
var _query:LineEdit
var _summary:Label
var _results:ItemList
var _locate:Button


static func make_button(action:Callable) -> Button:
	var button := Button.new()
	button.text = "Find Node…"
	button.disabled = true
	button.shortcut = Shortcut.new()
	var key := InputEventKey.new()
	key.keycode = KEY_F
	key.ctrl_pressed = true
	button.shortcut.events = [key]
	button.pressed.connect(action)
	return button


static func matches(text:String, terms:PackedStringArray) -> bool:
	var normalized := text.to_lower()
	for term in terms:
		if not normalized.contains(term):
			return false
	return true


static func focus_node(graph:GraphEdit, node:GraphNode) -> void:
	graph.set_selected(node)
	graph.scroll_offset = (node.position_offset + node.size * 0.5) * graph.zoom - graph.size * 0.5


func _ready() -> void:
	ok_button_text = "Close"
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(420, 250)
	add_child(content)
	_query = LineEdit.new()
	_query.placeholder_text = placeholder_text
	_query.clear_button_enabled = true
	_query.text_changed.connect(func(_text:String): _filter())
	_query.text_submitted.connect(func(_text:String): _locate_selected())
	content.add_child(_query)
	_summary = Label.new()
	content.add_child(_summary)
	_results = ItemList.new()
	_results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results.item_activated.connect(_locate_node)
	content.add_child(_results)
	_locate = add_button("Go to Node", false, &"locate")
	custom_action.connect(func(_action:StringName): _locate_selected())


func open_for(graph:GraphEdit, nodes:Array[GraphNode], describe:Callable) -> void:
	if visible:
		return
	_graph = graph
	_nodes = nodes
	_describe = describe
	_filter()
	popup_centered_clamped(Vector2i(650, 390), 0.85)
	_query.grab_focus()
	_query.select_all()


func reset_query() -> void:
	_query.text = ""


func _filter() -> void:
	_results.clear()
	var terms := _query.text.to_lower().split(" ", false)
	var count := 0
	for node in _nodes:
		var label:String = _describe.call(node, terms)
		if label.is_empty():
			continue
		count += 1
		if count > RESULT_LIMIT:
			continue
		label = label.replace("\n", " ").strip_edges()
		var index := _results.add_item(label.left(140) + "…" if label.length() > 140 else label)
		_results.set_item_metadata(index, node.name)
		_results.set_item_tooltip(index, label)
	_summary.text = "%d %s" % [count, "node" if count == 1 else "nodes"]
	if count > RESULT_LIMIT:
		_summary.text += " · Showing first %d. Narrow the search for more." % RESULT_LIMIT
	_locate.disabled = count == 0
	if count > 0:
		_results.select(0)


func _locate_selected() -> void:
	var selected := _results.get_selected_items()
	if not selected.is_empty():
		_locate_node(selected[0])


func _locate_node(index:int) -> void:
	var target: StringName = _results.get_item_metadata(index)
	var node := _graph.get_node_or_null(NodePath(target)) as GraphNode
	if not node:
		_filter()
		return
	hide()
	focus_node(_graph, node)
	node_located.emit(node)
