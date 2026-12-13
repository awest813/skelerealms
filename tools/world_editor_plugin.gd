@tool
extends EditorInspectorPlugin

signal request_open(definition:WorldspaceDefinition)
var set_arrival_host:Callable


class ArrivalHostControls extends VBoxContainer:
	var definition:WorldspaceDefinition
	var set_host:Callable
	var _label:Label

	func _ready() -> void:
		_label = Label.new()
		_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(_label)
		var clear := Button.new()
		clear.text = "Clear Arrival Host"
		clear.pressed.connect(func(): set_host.call(definition, null))
		add_child(clear)
		definition.changed.connect(_refresh)
		_refresh()

	func _refresh() -> void:
		var host := definition.door_arrival_host
		visible = host != null
		if host:
			_label.text = "Arrival host · %s" % host.scene_path.get_file()
			_label.tooltip_text = "%s\n%s" % [host.scene_path, host.streamer_path]


func _can_handle(object:Object) -> bool:
	return object is WorldspaceDefinition


func _parse_begin(object:Object) -> void:
	var button := Button.new()
	button.text = "Open World Editor"
	button.pressed.connect(func(): request_open.emit(object))
	add_custom_control(button)
	if set_arrival_host.is_valid():
		var controls := ArrivalHostControls.new()
		controls.definition = object as WorldspaceDefinition
		controls.set_host = set_arrival_host
		add_custom_control(controls)
