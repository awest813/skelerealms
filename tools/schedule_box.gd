@tool
extends PanelContainer


const TRACK_WIDTH = 140
const TRACK_OFFSET = 64

var internal_pos:int
var internal_size:int
var editing:ScheduleEvent
var editor:Control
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
	internal_pos += offset.x
	position.x = editor.snap_to_hour(editor.snap_to_minute(editor.scroll_value + internal_pos))


func _on_end_point_dragged(offset: Variant) -> void:
	internal_size += offset.x
	size.x = editor.snap_to_hour(editor.snap_to_minute(position.x + internal_size)) - position.x


func _process(_delta: float) -> void:
	if editor == null:
		return
	
	position.x = editor.snap_to_hour(editor.snap_to_minute(editor.scroll_value + internal_pos))
	
	var start:Dictionary = editor.get_time_from_position(position.x)
	var end:Dictionary = editor.get_time_from_position(position.x + size.x)
	editing.from.hour = start.hour
	editing.from.minute = start.minute
	editing.to.hour = end.hour
	editing.to.minute = end.minute


func switch_track(to:int) -> void:
	position.y = TRACK_OFFSET + TRACK_WIDTH * to


func edit(s:ScheduleEvent, e:Control) -> void:
	if is_instance_valid(_placeholder) and _placeholder != s:
		_placeholder.free()
	_placeholder = null
	editing = s
	editor = e
	internal_pos = editor.position_from_time({
		&"hour": s.from.hour,
		&"minute": s.from.minute,
	})
	size.x = editor.position_from_time({
		&"hour": s.to.hour,
		&"minute": s.to.minute,
	}) - internal_pos
	# Keep the drag base in sync with the laid-out size — otherwise the
	# first end-handle drag jumps from the stale _ready-time width.
	internal_size = int(size.x)
	$MarginContainer/Controls/LineEdit.text = editing.name


func _on_line_edit_text_submitted(new_text: String) -> void:
	editing.name = new_text


func _on_button_pressed() -> void:
	return #EditorInterface.edit_resource(editing)


func _on_remove_pressed() -> void:
	delete_requested.emit()
