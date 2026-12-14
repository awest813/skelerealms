class_name SKConversationPanel
extends SKDialogueMenu
## Stock dialogue choices and terminal-line dismissal. Bind to a UI service
## by registering this control under menu_key.

@export var menu_key := &"conversation"
var service:SKUIService
var _speaker:Label
var _line:Label
var _options:VBoxContainer


func _ready() -> void:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var column := VBoxContainer.new()
	panel.add_child(column)
	_speaker = Label.new()
	_line = Label.new()
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size.x = 330
	_options = VBoxContainer.new()
	column.add_child(_speaker)
	column.add_child(_line)
	column.add_child(_options)
	DialogueSystem.dialogue_started.connect(_started)
	DialogueSystem.dialogue_ended.connect(_ended)
	SaveSystem.load_complete.connect(_restore_display)


func _started(_id:StringName, _name:String) -> void:
	if is_instance_valid(service):
		service.open_menu(menu_key)
	else:
		show()
	_refresh()


func _ended(_id:StringName) -> void:
	clear()
	if is_instance_valid(service):
		service.close_menu(menu_key)
	else:
		hide()


func _restore_display() -> void:
	if DialogueSystem.is_in_dialogue():
		_started(&"", "")
	else:
		_ended(&"")


func _refresh() -> void:
	var node := DialogueSystem.get_current_node()
	if not node:
		return
	show_line(node.speaker, node.text)
	show_choices(node.choices)


func show_line(speaker:String, line:String) -> void:
	_speaker.text = speaker
	_line.text = line


func show_choices(choices:Array) -> void:
	for old in _options.get_children():
		_options.remove_child(old)
		old.queue_free()
	for choice in choices:
		var button := Button.new()
		button.text = choice.text
		button.disabled = not choice.is_available
		button.pressed.connect(_choose.bind(choice.id))
		_options.add_child(button)
	var close := Button.new()
	close.text = "Close" if choices.is_empty() else "Leave"
	close.pressed.connect(DialogueSystem.end_dialogue)
	_options.add_child(close)


func _choose(id:StringName) -> void:
	var result := DialogueSystem.choose(id)
	if not result.is_complete:
		_refresh()


func clear() -> void:
	_speaker.text = ""
	_line.text = ""
	for child in _options.get_children():
		_options.remove_child(child)
		child.queue_free()
