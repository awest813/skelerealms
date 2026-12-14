@tool
extends ConfirmationDialog
## Previews edits to a rectangular section of the exterior layout.

signal region_confirmed(world:WorldspaceDefinition, coords:Array[Vector2i], scene_path:String)
signal move_confirmed(world:WorldspaceDefinition, start:Vector2i, corner:Vector2i, offset:Vector2i)
signal assignment_confirmed(world:WorldspaceDefinition, targets:Array[CellDefinition], scene_path:String)

enum RegionAction { ADD, MOVE, ASSIGN }

const Grid := preload("res://addons/skelerealms/tools/world_editor_grid.gd")
const MAX_REGION_CELLS := 1024

var _world:WorldspaceDefinition
var _start:Vector2i
var _end_x:LineEdit
var _end_z:LineEdit
var _start_label:Label
var _action_row:HBoxContainer
var _actions:OptionButton
var _scene:LineEdit
var _scene_actions:HBoxContainer
var _scene_path := ""
var _replace_assignments:CheckBox
var _move_actions:HBoxContainer
var _offset_x:LineEdit
var _offset_z:LineEdit
var _destination_hint:Label
var _arrival_note:Label
var _action := RegionAction.ADD
var _move_plan:Dictionary = {}
var _assignments:Dictionary[CellDefinition, String] = {}
var _summary:Label
var _preview:Grid
var _preview_minimum := Vector2i.ZERO
var _preview_maximum := Vector2i.ZERO
var _auto_frame_preview := true
var _occupied:Dictionary[Vector2i, bool] = {}
var _planned:Array[Vector2i] = []


func _ready() -> void:
	title = "Add Exterior Region"
	ok_button_text = "Add Cells"
	dialog_hide_on_ok = false
	confirmed.connect(_accept)
	var row := HBoxContainer.new()
	add_child(row)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 314
	row.add_child(form)
	_start_label = Label.new()
	form.add_child(_start_label)
	_action_row = HBoxContainer.new()
	form.add_child(_action_row)
	var action_label := Label.new()
	action_label.text = "Action"
	_action_row.add_child(action_label)
	_actions = OptionButton.new()
	_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions.add_item("Move Cells", RegionAction.MOVE)
	_actions.add_item("Assign Scene", RegionAction.ASSIGN)
	_actions.add_item("Add Cells", RegionAction.ADD)
	_actions.item_selected.connect(func(index:int):
		_set_action(_actions.get_item_id(index) as RegionAction)
	)
	_action_row.add_child(_actions)
	var axes := HBoxContainer.new()
	form.add_child(axes)
	_end_x = _coordinate_field(axes, "End X")
	_end_z = _coordinate_field(axes, "End Z")
	_scene_actions = HBoxContainer.new()
	form.add_child(_scene_actions)
	_scene = LineEdit.new()
	_scene.editable = false
	_scene.placeholder_text = "No scene assigned"
	_scene.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scene_actions.add_child(_scene)
	var browse := Button.new()
	browse.text = "Browse…"
	browse.pressed.connect(_browse_scene)
	_scene_actions.add_child(browse)
	var clear := Button.new()
	clear.text = "Clear"
	clear.pressed.connect(_set_scene.bind(""))
	_scene_actions.add_child(clear)
	_replace_assignments = CheckBox.new()
	_replace_assignments.text = "Replace existing scene assignments"
	_replace_assignments.toggled.connect(func(_enabled:bool): _refresh())
	form.add_child(_replace_assignments)
	_move_actions = HBoxContainer.new()
	form.add_child(_move_actions)
	_offset_x = _coordinate_field(_move_actions, "Offset X")
	_offset_z = _coordinate_field(_move_actions, "Offset Z")
	_destination_hint = Label.new()
	_destination_hint.text = "Click where the start cell should go. Middle-drag to pan or scroll to zoom."
	_destination_hint.custom_minimum_size.x = 314
	_destination_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(_destination_hint)
	_arrival_note = Label.new()
	_arrival_note.text = "Review door arrivals and other absolute world coordinates after moving cells."
	_arrival_note.custom_minimum_size.x = 314
	_arrival_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(_arrival_note)
	_summary = Label.new()
	_summary.custom_minimum_size.x = 314
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(_summary)
	_preview = Grid.new()
	_preview.custom_minimum_size = Vector2(244, 168)
	_preview.clip_contents = true
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.focus_mode = Control.FOCUS_NONE
	_preview.region_selection_enabled = false
	row.add_child(_preview)
	_preview.resized.connect(_frame_preview)
	_preview.cell_selected.connect(_choose_destination)
	_preview.cell_open_requested.connect(_choose_destination)


func _coordinate_field(parent:Control, label:String) -> LineEdit:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	var caption := Label.new()
	caption.text = label
	column.add_child(caption)
	var field := LineEdit.new()
	field.text_changed.connect(func(_text:String): _refresh())
	register_text_enter(field)
	column.add_child(field)
	return field


func open_for(world:WorldspaceDefinition, start:Vector2i, action:RegionAction = RegionAction.ADD, corner:Variant = null) -> void:
	if _world != world:
		if _world:
			_world.changed.disconnect(_world_changed)
		_world = world
		world.changed.connect(_world_changed)
	_start = start
	_action_row.visible = corner is Vector2i
	_actions.select(_actions.get_item_index(action))
	_start_label.text = "Start cell (%d, %d)" % [start.x, start.y]
	_end_x.text = str(corner.x) if corner is Vector2i else str(start.x + (2 if start.x <= Grid.MAX_COORD - 2 else -2))
	_end_z.text = str(corner.y) if corner is Vector2i else str(start.y + (2 if start.y <= Grid.MAX_COORD - 2 else -2))
	_offset_x.text = "1" if start.x < Grid.MAX_COORD else "-1"
	_offset_z.text = "0"
	_scene.text = ""
	_scene_path = ""
	_scene.tooltip_text = "Choose a shared 3D scene for the region."
	_replace_assignments.set_pressed_no_signal(false)
	_rebuild_occupancy()
	_set_action(action)
	reset_size()
	popup_centered_clamped(Vector2i(610, 245 if action == RegionAction.ADD else 310), 0.9)
	if _action_row.visible:
		_actions.grab_focus()
	else:
		_end_x.grab_focus()
		_end_x.select_all()


func _set_action(action:RegionAction) -> void:
	_action = action
	var moving := action == RegionAction.MOVE
	match action:
		RegionAction.ADD:
			title = "Add Exterior Region"
			ok_button_text = "Add Cells"
		RegionAction.MOVE:
			title = "Move Exterior Region"
			ok_button_text = "Move Cells"
		RegionAction.ASSIGN:
			title = "Assign Scene in Region"
			ok_button_text = "Assign Scene"
	_scene_actions.visible = not moving
	_replace_assignments.visible = action == RegionAction.ASSIGN
	_move_actions.visible = moving
	_destination_hint.visible = moving
	_arrival_note.visible = moving
	_preview.mouse_filter = Control.MOUSE_FILTER_STOP if moving else Control.MOUSE_FILTER_IGNORE
	_preview.selection = _start if moving else null
	_refresh()


func _world_changed() -> void:
	if visible:
		_rebuild_occupancy()
		_refresh()


func _rebuild_occupancy() -> void:
	_occupied.clear()
	for cell in _world.cells:
		if cell:
			_occupied[cell.grid_position] = true
	_preview.world = _world
	_preview.rebuild_layout()


func _choose_destination(coords:Vector2i) -> void:
	if not visible or _action != RegionAction.MOVE:
		return
	# Subtract as scalar ints so long distances can be validated without Vector2i overflow.
	_offset_x.text = str(coords.x - _start.x)
	_offset_z.text = str(coords.y - _start.y)
	_refresh(false)


func _refresh(reframe:bool = true) -> void:
	if not _world or not is_instance_valid(_preview):
		return
	_auto_frame_preview = reframe
	_planned = []
	_move_plan = {}
	_assignments = {}
	_preview.set_move_preview([], [], [])
	_summary.tooltip_text = ""
	get_ok_button().disabled = true
	var corner:Variant = Grid.parse_coordinates(_end_x.text, _end_z.text)
	if corner == null:
		_summary.text = "Enter valid whole-number coordinates."
		return
	if _action == RegionAction.MOVE:
		_refresh_move(corner)
		return
	var minimum := _start.min(corner)
	var maximum := _start.max(corner)
	var width := int(maximum.x) - minimum.x + 1
	var depth := int(maximum.y) - minimum.y + 1
	if width > MAX_REGION_CELLS or depth > MAX_REGION_CELLS or width * depth > MAX_REGION_CELLS:
		_summary.text = "Choose a region of up to %d squares." % MAX_REGION_CELLS
		return
	_set_preview_bounds(minimum, maximum)
	if _action == RegionAction.ASSIGN:
		_refresh_assignment(minimum, maximum)
		return
	for z in range(minimum.y, int(maximum.y) + 1):
		for x in range(minimum.x, int(maximum.x) + 1):
			var coords := Vector2i(x, z)
			if not _occupied.has(coords):
				_planned.append(coords)
	_preview.set_region_preview(_planned)
	_summary.text = "%d × %d squares\n%d new cells in green · %d occupied skipped" % [
		width, depth, _planned.size(), width * depth - _planned.size()]
	if not _scene_path.is_empty():
		_summary.text += "\nNew cells share the chosen scene."
	get_ok_button().disabled = _planned.is_empty()


func _refresh_assignment(minimum:Vector2i, maximum:Vector2i) -> void:
	if _scene_path.is_empty():
		_summary.text = "Choose the 3D scene to assign to existing exterior cells."
		return
	var chosen := WorldspaceDefinition.cell_scene_key(_scene_path)
	var unchanged := 0
	var replaced := 0
	for cell in _world.cells:
		if not cell or cell.interior:
			continue
		var coords := cell.grid_position
		if coords.x < minimum.x or coords.x > maximum.x or coords.y < minimum.y or coords.y > maximum.y:
			continue
		var current := WorldspaceDefinition.cell_scene_key(cell.scene_path)
		if current == chosen or (not current.is_empty() and not _replace_assignments.button_pressed):
			unchanged += 1
			continue
		_assignments[cell] = cell.scene_path
		_planned.append(coords)
		replaced += int(not current.is_empty())
	_preview.set_region_preview(_planned)
	var count := _assignments.size()
	_summary.text = "%d exterior %s to update in green · %d unchanged" % [
		count, "cell" if count == 1 else "cells", unchanged]
	if replaced:
		_summary.text += "\n%d existing scene %s will be replaced." % [
			replaced, "assignment" if replaced == 1 else "assignments"]
	elif _assignments.is_empty():
		_summary.text = "No eligible exterior cells in this region."
	get_ok_button().disabled = _assignments.is_empty()


func _refresh_move(corner:Vector2i) -> void:
	var offset:Variant = Grid.parse_coordinates(_offset_x.text, _offset_z.text)
	if offset == null:
		_summary.text = "Enter a whole-number offset in X and Z within the signed 32-bit range."
		return
	_move_plan = plan_move(_world, _start, corner, offset)
	var sources:Array[Vector2i] = _move_plan.sources
	var destinations:Array[Vector2i] = _move_plan.destinations
	var blocked:Array[Vector2i] = _move_plan.blocked
	_preview.set_move_preview(sources, destinations, blocked)
	var minimum := _start.min(corner)
	var maximum := _start.max(corner)
	for coords in destinations:
		minimum = minimum.min(coords)
		maximum = maximum.max(coords)
	for coords in blocked:
		minimum = minimum.min(coords)
		maximum = maximum.max(coords)
	_set_preview_bounds(minimum, maximum)
	if _move_plan.has("error"):
		_summary.text = _move_plan.error
	else:
		_summary.text = "%d %s · Amber outlines mark the source. Green marks the destination." % [
			sources.size(), "cell" if sources.size() == 1 else "cells",
		]
		get_ok_button().disabled = false


func _set_preview_bounds(minimum:Vector2i, maximum:Vector2i) -> void:
	_preview_minimum = minimum
	_preview_maximum = maximum
	_frame_preview()


func _frame_preview() -> void:
	if _auto_frame_preview:
		_preview.frame_bounds(_preview_minimum, _preview_maximum)


static func plan_move(world:WorldspaceDefinition, start:Vector2i, corner:Vector2i, offset:Vector2i) -> Dictionary:
	var low := start.min(corner)
	var high := start.max(corner)
	var sources:Array[Vector2i] = []
	var destinations:Array[Vector2i] = []
	var blocked:Array[Vector2i] = []
	var moves:Dictionary[Vector2i, Vector2i] = {}
	var result := {sources = sources, destinations = destinations, blocked = blocked, moves = moves}
	var occupied:Dictionary[Vector2i, int] = {}
	var moving:Dictionary[Vector2i, bool] = {}
	for cell in world.cells:
		if not cell:
			continue
		var pos := cell.grid_position
		occupied[pos] = occupied.get(pos, 0) + 1
		if not cell.interior and pos.x >= low.x and pos.x <= high.x and pos.y >= low.y and pos.y <= high.y:
			if not moving.has(pos):
				moving[pos] = true
				sources.append(pos)
	if sources.is_empty():
		result.error = "The rectangle contains no exterior cells."
		return result
	if offset == Vector2i.ZERO:
		result.error = "Enter a nonzero offset to move the selected exterior cells."
		return result
	var outside_grid := false
	for pos in sources:
		if occupied[pos] > 1:
			result.error = "The selected region contains overlapping cells. Resolve the overlap before moving it."
			return result
		var column := int(pos.x) + offset.x
		var row := int(pos.y) + offset.y
		if not Grid.coordinates_in_bounds(column, row):
			outside_grid = true
			continue
		var destination := Vector2i(column, row)
		if occupied.has(destination) and not moving.has(destination):
			blocked.append(destination)
		else:
			moves[pos] = destination
			destinations.append(destination)
	if outside_grid:
		result.error = "The offset moves part of the region outside the grid."
	elif not blocked.is_empty():
		var conflict := "1 destination in red is occupied." if blocked.size() == 1 else "%d destinations in red are occupied." % blocked.size()
		result.error = conflict + " Change the offset to move the entire region."
	return result


func _browse_scene() -> void:
	var picker := EditorFileDialog.new()
	picker.title = "Choose Shared Region Scene"
	picker.access = EditorFileDialog.ACCESS_RESOURCES
	picker.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	picker.filters = PackedStringArray(["*.tscn, *.scn, *.glb, *.gltf ; Scenes"])
	picker.file_selected.connect(_set_scene)
	picker.confirmed.connect(picker.queue_free)
	picker.canceled.connect(picker.queue_free)
	add_child(picker)
	picker.popup_centered_clamped(Vector2i(840, 560), 0.85)


func _set_scene(path:String) -> void:
	if not path.is_empty() and not _check_scene(path):
		return
	_scene_path = path
	_scene.text = path.get_file()
	_scene.tooltip_text = path
	_refresh()


func _check_scene(path:String) -> bool:
	var problem := WorldspaceDefinition.check_cell_scene(path)
	if problem.is_empty():
		return true
	_summary.text = "Choose a valid 3D scene."
	_summary.tooltip_text = problem.detail
	return false


func _accept() -> void:
	if _action == RegionAction.MOVE:
		_accept_move()
		return
	if not visible or _planned.is_empty():
		return
	var shown := _planned
	var assignments := _assignments
	_rebuild_occupancy()
	_refresh()
	if shown != _planned or assignments != _assignments:
		_summary.text += "\nReview the updated layout before confirming."
		return
	if not _scene_path.is_empty() and not _check_scene(_scene_path):
		return
	hide()
	if _action == RegionAction.ASSIGN:
		var targets:Array[CellDefinition] = []
		targets.assign(_assignments.keys())
		assignment_confirmed.emit(_world, targets, _scene_path)
	else:
		region_confirmed.emit(_world, _planned, _scene_path)


func _accept_move() -> void:
	if not visible or get_ok_button().disabled:
		return
	var shown := _move_plan
	_rebuild_occupancy()
	_refresh()
	if shown != _move_plan or _move_plan.has("error"):
		_summary.text += "\nReview the updated layout before moving."
		return
	var corner:Vector2i = Grid.parse_coordinates(_end_x.text, _end_z.text)
	var offset:Vector2i = Grid.parse_coordinates(_offset_x.text, _offset_z.text)
	hide()
	move_confirmed.emit(_world, _start, corner, offset)
