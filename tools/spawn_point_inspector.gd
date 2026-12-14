@tool
extends EditorInspectorPlugin
## Author the ordered template options on an existing NPC spawn point.

var _undo:EditorUndoRedoManager


func _init(undo:EditorUndoRedoManager) -> void:
	_undo = undo


func _can_handle(object:Object) -> bool:
	return object is NPCSpawnPoint


func _parse_begin(object:Object) -> void:
	var controls := SpawnOptions.new()
	controls.name = "SkelerealmsSpawnOptions"
	controls.point = object as NPCSpawnPoint
	controls.undo = _undo
	add_custom_control(controls)


class SpawnOptions extends VBoxContainer:
	const SceneAudit := preload("res://addons/skelerealms/tools/world_scene_audit.gd")
	var point:NPCSpawnPoint
	var undo:EditorUndoRedoManager
	var _rows:VBoxContainer
	var _summary:Label
	var _identity_warning:Label
	var _status:Label
	var _archetypes:PackedStringArray

	func _ready() -> void:
		var add := MenuButton.new()
		add.text = "Add Spawn Template"
		add.flat = false
		add.disabled = _editable_root() == null
		var menu := add.get_popup()
		var paths:PackedStringArray = ProjectSettings.get_setting("skelerealms/entity_archetypes", PackedStringArray())
		for path in paths:
			if ResourceLoader.exists(path, "PackedScene") and not _archetypes.has(path):
				menu.add_item(path.get_file(), _archetypes.size())
				_archetypes.append(path)
		if not _archetypes.is_empty():
			menu.add_separator()
		menu.add_item("Browse Scene…", _archetypes.size())
		menu.id_pressed.connect(func(id:int):
			if id == _archetypes.size():
				_browse()
			else:
				_add_scene(_archetypes[id])
		)
		add_child(add)
		_summary = Label.new()
		add_child(_summary)
		_rows = VBoxContainer.new()
		add_child(_rows)
		_identity_warning = Label.new()
		_identity_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(_identity_warning)
		_status = Label.new()
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(_status)
		if add.disabled:
			_status.text = "Open the source scene to edit these options."
		undo.history_changed.connect(_queue_refresh)
		undo.version_changed.connect(_queue_refresh)
		_refresh()

	func _queue_refresh() -> void:
		_refresh.call_deferred()

	func _refresh() -> void:
		if not is_instance_valid(point):
			return
		for row in _rows.get_children():
			_rows.remove_child(row)
			row.queue_free()
		var remaining := 1.0
		for index in point.templates.size():
			var option := point.templates[index]
			var chance := NPCTemplateOption.roll_probability(option.template, option.chance) if option else 0.0
			_add_row(index, option, remaining * chance)
			remaining *= 1.0 - chance
		_summary.text = "No template selected · %s" % _percent(remaining)
		_summary.tooltip_text = "Each option is tried only if all earlier options fail."
		_identity_warning.visible = _has_duplicate_id()
		_identity_warning.text = "Another point in this scene uses the same persistence ID." if _identity_warning.visible else ""

	func _has_duplicate_id() -> bool:
		if point.persistence_id.is_empty():
			return false
		var root := EditorInterface.get_edited_scene_root()
		if not root:
			return false
		if root is NPCSpawnPoint and root != point and root.persistence_id == point.persistence_id:
			return true
		for other in root.find_children("*", "NPCSpawnPoint", true, false):
			if other != point and other.persistence_id == point.persistence_id:
				return true
		return false

	func _add_row(index:int, option:NPCTemplateOption, actual:float) -> void:
		var row := HBoxContainer.new()
		_rows.add_child(row)
		var open := Button.new()
		var label := "Empty option"
		if option:
			label = "Missing scene"
			if option.template:
				label = option.template.resource_path.get_file() if not option.template.resource_path.is_empty() else "Embedded entity"
		open.text = "%d. %s" % [index + 1, label]
		open.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		open.alignment = HORIZONTAL_ALIGNMENT_LEFT
		open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open.disabled = option == null
		if option:
			open.tooltip_text = "%s\nEntered chance · %s" % [
				option.template.resource_path if option.template else label, _percent(option.chance)]
			if option.template and not SceneAudit.is_entity_scene(option.template):
				open.tooltip_text += "\nThis scene has no SKEntity root."
				open.text = "Invalid entity · %s" % label
			open.pressed.connect(EditorInterface.edit_resource.bind(option), CONNECT_DEFERRED)
		row.add_child(open)
		var odds := Label.new()
		odds.text = _percent(actual)
		odds.tooltip_text = "Effective chance of selecting this option."
		odds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(odds)
		var actions := MenuButton.new()
		actions.text = "⋯"
		actions.tooltip_text = "Reorder or remove this option."
		actions.disabled = _editable_root() == null
		var menu := actions.get_popup()
		menu.add_item("Move Up", 0)
		menu.set_item_disabled(0, index == 0)
		menu.add_item("Move Down", 1)
		menu.set_item_disabled(1, index + 1 == point.templates.size())
		menu.add_item("Remove", 2)
		menu.id_pressed.connect(_change_order.bind(index, option))
		row.add_child(actions)

	func _change_order(action:int, index:int, option:NPCTemplateOption) -> void:
		if not is_instance_valid(point) or index >= point.templates.size() or point.templates[index] != option:
			return
		var options := point.templates.duplicate()
		options.remove_at(index)
		if action != 2:
			options.insert(clampi(index + (-1 if action == 0 else 1), 0, options.size()), option)
		_commit(options, "Remove Spawn Template" if action == 2 else "Reorder Spawn Templates")

	func _browse() -> void:
		var picker := EditorFileDialog.new()
		picker.title = "Choose Spawn Template"
		picker.access = EditorFileDialog.ACCESS_RESOURCES
		picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		picker.filters = PackedStringArray(["*.tscn, *.scn ; Entity scenes"])
		picker.file_selected.connect(_add_scene)
		picker.confirmed.connect(picker.queue_free)
		picker.canceled.connect(picker.queue_free)
		add_child(picker)
		picker.popup_centered_clamped(Vector2i(820, 540), 0.85)

	func _add_scene(path:String) -> void:
		if _editable_root() == null:
			return
		var scene := ResourceLoader.load(path, "PackedScene") as PackedScene if ResourceLoader.exists(path, "PackedScene") else null
		if not SceneAudit.is_entity_scene(scene):
			_status.text = "Choose a scene with an SKEntity root."
			return
		var option := NPCTemplateOption.new()
		option.template = scene
		var options := point.templates.duplicate()
		options.append(option)
		_commit(options, "Add Spawn Template")
		_status.text = "Edit the new option to set its chance."

	func _commit(options:Array[NPCTemplateOption], title:String) -> void:
		var root := _editable_root()
		if not root:
			return
		undo.create_action(title, UndoRedo.MERGE_DISABLE, root)
		undo.add_do_property(point, &"templates", options)
		undo.add_undo_property(point, &"templates", point.templates)
		undo.commit_action()

	func _editable_root() -> Node:
		var root := EditorInterface.get_edited_scene_root()
		if not root or not is_instance_valid(point):
			return null
		return root if point == root or (point.owner == root and point.scene_file_path.is_empty()) else null

	static func _percent(chance:float) -> String:
		return "%s%%" % String.num(chance * 100.0, 2).trim_suffix(".0") if is_finite(chance) else "Invalid"

