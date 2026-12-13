@tool
extends PanelContainer


const TRACK_WIDTH = 140
const TRACK_OFFSET = 64

var internal_pos:int
var internal_size:int
var editing:ScheduleEvent
var editor:Control
var _dragged := false
## Placeholder event created for a box that has not been edited yet. It is
## freed as soon as a real event arrives (or when the box leaves the tree) so
## boxes do not leak one [ScheduleEvent] node + two [Timestamp]s each.
var _placeholder:ScheduleEvent

signal delete_requested


func _ready() -> void:
	internal_pos = position.x
	internal_size = size.x
	if editing == null:
		_placeholder = ScheduleEvent.new()
		_placeholder.from = Timestamp.new()
		_placeholder.to = Timestamp.new()
		editing = _placeholder


func _exit_tree() -> void:
	if is_instance_valid(_placeholder):
		_placeholder.free()
	_placeholder = null


func _on_beginning_point_dragged(offset: Variant) -> void:
	if not _can_drag():
		return
	_dragged = true
	internal_pos = clampi(internal_pos + int(offset.x), 0, editor.day_width() - 1)
	_place()


func _on_end_point_dragged(offset: Variant) -> void:
	if not _can_drag():
		return
	_dragged = true
	internal_size = clampi(internal_size + int(offset.x), 1, editor.day_width())
	_place()


func _can_drag() -> bool:
	return editor and is_instance_valid(editing) and editing.from and editing.to and editor.can_edit_event(editing)


func _on_drag_finished() -> void:
	if not _dragged:
		return
	_dragged = false
	if not _can_drag():
		return
	var start_pos:int = editor.snap_to_minute(internal_pos)
	var end_pos:int = editor.snap_to_minute(internal_pos + internal_size)
	var width:int = editor.day_width()
	# Midnight at the end of the bar is a valid boundary. Positions beyond
	# it belong to the next day, as with an existing overnight event.
	var minutes_per_hour := int(ProjectSettings.get_setting("skelerealms/minutes_per_hour"))
	var hours_per_day := int(ProjectSettings.get_setting("skelerealms/hours_per_day"))
	start_pos = mini(start_pos, editor.position_from_time({"hour": hours_per_day - 1, "minute": minutes_per_hour - 1}))
	if end_pos > width:
		end_pos -= width
	var start:Dictionary = editor.get_time_from_position(start_pos)
	var end:Dictionary = editor.get_time_from_position(end_pos)
	var properties := {}
	var include_minutes:bool = start.minute != 0 or end.minute != 0
	var from := _retime(editing.from, start, include_minutes)
	var to := _retime(editing.to, end, include_minutes)
	if from:
		properties[&"from"] = from
	if to:
		properties[&"to"] = to
	if properties.is_empty():
		edit(editing, editor)
	else:
		editor.update_event(editing, properties, "Change Schedule Hours")


func _retime(timestamp:Timestamp, time:Dictionary, include_minutes:bool) -> Timestamp:
	if timestamp.hour == time.hour and timestamp.minute == time.minute and (not include_minutes or timestamp.use_minute):
		return null
	var copy := timestamp.duplicate() as Timestamp
	copy.hour = time.hour
	copy.minute = time.minute
	if include_minutes:
		copy.compare |= 1
	return copy


func _place() -> void:
	position.x = internal_pos
	size.x = internal_size
	editor.queue_track_layout()


func switch_track(to:int) -> void:
	position.y = TRACK_OFFSET + TRACK_WIDTH * to


func edit(s:ScheduleEvent, e:Control) -> void:
	if is_instance_valid(_placeholder) and _placeholder != s:
		_placeholder.free()
	_placeholder = null
	editing = s
	editor = e
	internal_pos = editor.position_from_time({&"hour": s.from.hour, &"minute": s.from.minute}) if s.from else 0
	var finish:int = editor.position_from_time({&"hour": s.to.hour, &"minute": s.to.minute}) if s.to else 0
	internal_size = finish - internal_pos
	if internal_size < 0:
		internal_size += editor.day_width()
	_place()
	var editable:bool = editor.can_edit_event(s)
	$MarginContainer/Controls/LineEdit.text = s.name
	$MarginContainer/Controls/LineEdit.editable = editable
	$MarginContainer/Controls/Remove.disabled = not editable
	$MarginContainer/Controls/Button.disabled = not Engine.is_editor_hint() or not s.is_inside_tree()
	tooltip_text = "Set both timestamps in the Inspector to move this event." if not s.from or not s.to else ""


func _on_line_edit_text_submitted(new_text: String) -> void:
	var node_name := new_text.strip_edges().validate_node_name()
	if editor and node_name and node_name != editing.name:
		editor.update_event(editing, {&"name": node_name}, "Rename Schedule Event")
	$MarginContainer/Controls/LineEdit.text = editing.name


func _on_button_pressed() -> void:
	if Engine.is_editor_hint() and is_instance_valid(editing) and editing.is_inside_tree():
		EditorInterface.edit_node(editing)


func _on_remove_pressed() -> void:
	delete_requested.emit()
