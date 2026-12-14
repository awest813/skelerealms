@tool
extends EditorInspectorPlugin


const ScheduleEditor := preload("res://addons/skelerealms/tools/schedule_editor.tscn")

signal request_open(schedule: Schedule)


func _can_handle(object: Object) -> bool:
	return object is Schedule


func _parse_begin(object: Object) -> void:
	var b := Button.new()
	b.text = "Open Schedule Timeline"
	b.pressed.connect(func() -> void: request_open.emit(object as Schedule))
	add_custom_control(b)
