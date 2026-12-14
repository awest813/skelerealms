@tool
extends VBoxContainer
## Scene Check: the "Scene Check" page of the Skelerealms authoring workspace.
##
## - Lists every world under [code]skelerealms/worlds_path[/code]; double-click
##   one to open it.
## - Lists what the open world places (world entities, doors, loose entities)
##   with their status; double-click to select the node.
## - Validates the open world (unsynced or duplicate entities, broken or
##   one-way doors, stale door data, a root not named after its file) and lists
##   the issues; double-click one to select the node it is about.
## - Syncs every world entity and door in one click, and places new entities.
##
## The logic lives in [SKWorldAuthoring]; this panel only presents it. It runs
## without an editor (tests set [member root_override] and
## [member worlds_override]); editor-only actions are skipped then.


## The [EditorPlugin] that owns the panel, or null outside the editor.
var plugin: EditorPlugin
## Tests: the world root to show instead of the edited scene.
var root_override: Node
## Tests: the world map to use instead of scanning the worlds path.
var worlds_override: Variant = null

## Last validation result.
var issues: Array = []

var _worlds_tree: Tree
var _contents_tree: Tree
var _issues_list: ItemList
var _summary: Label
var _filter: LineEdit
var _deep: CheckBox
var _place_dialog: Window
var _issue_nodes: Array = []

## Emitted after every refresh with the current summary dictionary.
signal refreshed(summary: Dictionary)
## Emitted after validation with the issue list.
signal validated(issues: Array)


func _ready() -> void:
	name = "SceneCheck"
	custom_minimum_size = Vector2(0, 200)
	_build_ui()
	refresh()


func _build_ui() -> void:
	var bar := HBoxContainer.new()
	add_child(bar)
	_add_button(bar, "Refresh", refresh, "Rescan worlds and the open scene.")
	_add_button(bar, "Validate", validate, "Check the open world for authoring problems.")
	_add_button(bar, "Sync all", sync_all, "Write every world entity's transform into its entity scene, and every door's own position into its instance data.")
	_add_button(bar, "Place entity…", _on_place_pressed, "Add an SKWorldEntity marker for an entity scene.")
	_deep = CheckBox.new()
	_deep.text = "Check return doors"
	_deep.tooltip_text = "Also open each destination world to make sure a door leads back."
	bar.add_child(_deep)
	_filter = LineEdit.new()
	_filter.placeholder_text = "Filter…"
	_filter.custom_minimum_size.x = 160
	_filter.text_changed.connect(func(_t: String) -> void: refresh())
	bar.add_child(_filter)
	_summary = Label.new()
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(_summary)

	var split := HSplitContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)

	_worlds_tree = _make_tree(["World", "Scene"])
	_worlds_tree.item_activated.connect(_on_world_activated)
	split.add_child(_worlds_tree)

	var right := HSplitContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)

	_contents_tree = _make_tree(["Placed", "Details"])
	_contents_tree.item_activated.connect(_on_content_activated)
	right.add_child(_contents_tree)

	_issues_list = ItemList.new()
	_issues_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_issues_list.custom_minimum_size.x = 260
	_issues_list.item_activated.connect(_on_issue_activated)
	right.add_child(_issues_list)


func _add_button(bar: Control, text: String, cb: Callable, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(cb)
	bar.add_child(b)
	return b


func _make_tree(columns: Array) -> Tree:
	var t := Tree.new()
	t.columns = columns.size()
	t.column_titles_visible = true
	for i in columns.size():
		t.set_column_title(i, columns[i])
	t.hide_root = true
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return t


# ── Data sources ─────────────────────────────────────────────────────────


## The world scene being edited (or [member root_override]).
func current_root() -> Node:
	if root_override and is_instance_valid(root_override):
		return root_override
	if plugin and Engine.is_editor_hint():
		return EditorInterface.get_edited_scene_root()
	return null


## World id -> scene path for every world on disk.
func worlds() -> Dictionary:
	if worlds_override is Dictionary:
		return worlds_override
	return SKWorldAuthoring.scan_worlds(ProjectSettings.get_setting("skelerealms/worlds_path", "res://worlds"))


# ── Actions ──────────────────────────────────────────────────────────────


## Rebuild the world list and the contents of the open world.
func refresh() -> void:
	if _worlds_tree == null:
		return
	var root := current_root()
	var map := worlds()
	var current_id := SKWorldAuthoring.world_id_of(root)
	var needle := _filter.text.strip_edges().to_lower() if _filter else ""

	_worlds_tree.clear()
	var wroot := _worlds_tree.create_item()
	var ids := map.keys()
	ids.sort()
	for id in ids:
		if not needle.is_empty() and not String(id).to_lower().contains(needle):
			continue
		var it := _worlds_tree.create_item(wroot)
		it.set_text(0, ("▶ %s" % id) if String(id) == current_id else String(id))
		it.set_text(1, String(map[id]))
		it.set_metadata(0, String(map[id]))

	_contents_tree.clear()
	var croot := _contents_tree.create_item()
	var placed := SKWorldAuthoring.collect(root)
	_add_group(croot, "World entities", placed.world_entities, needle, func(n: Node) -> String:
		var m := n as SKWorldEntity
		return String(SKWorldAuthoring.entity_ref_of(m)) if m.entity else "(no entity scene)")
	_add_group(croot, "Doors", placed.doors, needle, func(n: Node) -> String:
		var d := n as Door
		if d.destination_instance == null:
			return "(no destination)"
		return "→ %s %s" % [d.destination_instance.world, d.destination_instance.position])
	_add_group(croot, "Loose entities", placed.entities, needle, func(n: Node) -> String:
		return String((n as SKEntity).form_id))

	var summary := SKWorldAuthoring.summarize(root)
	summary["world"] = current_id
	summary["worlds"] = map.size()
	_summary.text = "No world open" if root == null else "%s — %d world entities, %d doors, %d loose entities · %d worlds" % [
		current_id, summary.world_entities, summary.doors, summary.entities, map.size()]
	refreshed.emit(summary)


func _add_group(parent: TreeItem, title: String, nodes: Array, needle: String, describe: Callable) -> void:
	var group := _contents_tree.create_item(parent)
	group.set_text(0, "%s (%d)" % [title, nodes.size()])
	group.set_selectable(0, false)
	group.set_selectable(1, false)
	var root := current_root()
	for n: Node in nodes:
		var detail: String = describe.call(n)
		if not needle.is_empty() and not String(n.name).to_lower().contains(needle) and not detail.to_lower().contains(needle):
			continue
		var it := _contents_tree.create_item(group)
		it.set_text(0, String(n.name))
		it.set_text(1, detail)
		it.set_metadata(0, SKWorldAuthoring._rel(root, n))


## Run every check on the open world and list the issues (errors first).
func validate() -> Array:
	var root := current_root()
	issues = SKWorldAuthoring.validate(root, worlds(), _deep != null and _deep.button_pressed)
	issues.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.severity == "error" and b.severity != "error")
	_issues_list.clear()
	_issue_nodes.clear()
	if issues.is_empty():
		_issues_list.add_item("✔ No problems found." if root else "No world open.")
		_issue_nodes.append("")
	for issue: Dictionary in issues:
		var mark := "✖" if issue.severity == "error" else "⚠"
		var idx := _issues_list.add_item("%s %s" % [mark, issue.detail])
		_issues_list.set_item_tooltip(idx, "%s\n%s" % [issue.type, issue.node])
		if issue.severity == "error":
			_issues_list.set_item_custom_fg_color(idx, Color(1.0, 0.45, 0.45))
		else:
			_issues_list.set_item_custom_fg_color(idx, Color(1.0, 0.8, 0.35))
		_issue_nodes.append(issue.node)
	validated.emit(issues)
	return issues


## Sync every world entity into its entity scene (saved to disk in the editor)
## and every door's own instance data. Returns the [SKWorldAuthoring.sync_all]
## result plus a "doors" count.
func sync_all() -> Dictionary:
	var root := current_root()
	if root == null:
		return {"synced": 0, "failed": [], "doors": 0}
	var world_id := SKWorldAuthoring.world_id_of(root)
	var result := SKWorldAuthoring.sync_all(root, world_id, plugin != null)
	var doors := 0
	for door: Door in SKWorldAuthoring.collect(root).doors:
		if SKWorldAuthoring.sync_door(door, world_id):
			doors += 1
	result["doors"] = doors
	if plugin and Engine.is_editor_hint():
		EditorInterface.mark_scene_as_unsaved()
	for failed in result.failed:
		push_warning("Scene Check: could not sync '%s'." % failed)
	refresh()
	if not issues.is_empty():
		validate()
	return result


## Add an [SKWorldEntity] for [param scene] under the world root (or
## [param parent]) at [param position]. In the editor this is undoable and
## the new marker is selected.
func place_entity(scene: PackedScene, position: Vector3 = Vector3.ZERO, parent: Node = null) -> SKWorldEntity:
	var root := current_root()
	if root == null or scene == null:
		return null
	if parent == null:
		parent = root
	var marker := SKWorldEntity.new()
	var base := scene.resource_path.get_file().get_basename() if not scene.resource_path.is_empty() else "Entity"
	marker.name = _unique_child_name(parent, base)
	marker.position = position
	if plugin and Engine.is_editor_hint():
		var ur := plugin.get_undo_redo()
		ur.create_action("Place world entity")
		ur.add_do_method(parent, "add_child", marker, true)
		ur.add_do_method(marker, "set_owner", root)
		ur.add_do_property(marker, "entity", scene)
		ur.add_do_reference(marker)
		ur.add_undo_method(parent, "remove_child", marker)
		ur.commit_action()
		EditorInterface.get_selection().clear()
		EditorInterface.get_selection().add_node(marker)
	else:
		parent.add_child(marker, true)
		marker.owner = root
		marker.entity = scene
	refresh()
	return marker


static func _unique_child_name(parent: Node, base: String) -> String:
	var candidate := base
	var i := 2
	while parent.has_node(NodePath(candidate)):
		candidate = "%s%d" % [base, i]
		i += 1
	return candidate


# ── Activation ───────────────────────────────────────────────────────────


func _on_world_activated() -> void:
	var it := _worlds_tree.get_selected()
	if it == null or plugin == null or not Engine.is_editor_hint():
		return
	EditorInterface.open_scene_from_path(String(it.get_metadata(0)))
	EditorInterface.set_main_screen_editor("3D")
	refresh.call_deferred()


func _on_content_activated() -> void:
	var it := _contents_tree.get_selected()
	if it and it.get_metadata(0) != null:
		select_node(String(it.get_metadata(0)))


func _on_issue_activated(index: int) -> void:
	if index >= 0 and index < _issue_nodes.size():
		select_node(String(_issue_nodes[index]))


## Select (and focus) the node at [param rel_path] in the open world. Returns
## the node, or null.
func select_node(rel_path: String) -> Node:
	var root := current_root()
	if root == null or rel_path.is_empty():
		return null
	var node := root if rel_path == "." else root.get_node_or_null(NodePath(rel_path))
	if node and plugin and Engine.is_editor_hint():
		EditorInterface.get_selection().clear()
		EditorInterface.get_selection().add_node(node)
		EditorInterface.edit_node(node)
	return node


func _on_place_pressed() -> void:
	if plugin == null or not Engine.is_editor_hint():
		return
	var dialog := EditorFileDialog.new()
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = PackedStringArray(["*.tscn ; Entity scenes"])
	dialog.title = "Place entity"
	dialog.file_selected.connect(func(path: String) -> void:
		var scene := load(path) as PackedScene
		var at := Vector3.ZERO
		var selected := EditorInterface.get_selection().get_selected_nodes()
		if not selected.is_empty() and selected[0] is Node3D:
			at = (selected[0] as Node3D).global_position
		place_entity(scene, at)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	EditorInterface.get_base_control().add_child(dialog)
	dialog.popup_file_dialog()
