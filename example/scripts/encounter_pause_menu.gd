extends Control
## Example-only pause UI. Owns its pause and releases it when the encounter exits.

signal pause_changed(paused:bool)
var encounter:Node
var _owns_pause:bool = false
var _timer_was_paused:bool = false
var _status:Label
var title_text:String = "DEAD SIGNAL"
const LAUNCHER_PATH := "res://launcher.tscn"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.035, 0.025, 0.94)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var buttons := VBoxContainer.new()
	buttons.custom_minimum_size = Vector2(320, 0)
	buttons.add_theme_constant_override("separation", 14)
	center.add_child(buttons)
	_status = Label.new()
	_status.text = title_text + " / PAUSED"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 24)
	buttons.add_child(_status)
	var entries:Array = [["Resume", close], ["Save run", _save], ["Load run", _load], ["Restart run", _restart]]
	if ResourceLoader.exists(LAUNCHER_PATH): entries.append(["Main menu", main_menu])
	entries.append(["Quit", _quit])
	for entry in entries:
		var button := Button.new()
		button.text = entry[0]
		button.custom_minimum_size.y = 42
		button.pressed.connect(entry[1])
		buttons.add_child(button)
	hide()

func _unhandled_input(event:InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		if not is_instance_valid(encounter) or not encounter.ready_to_play: return
		if visible: close()
		else: open()
		get_viewport().set_input_as_handled()

func open() -> void:
	if visible or get_tree().paused or GameInfo.paused or GameInfo.command_paused: return
	_timer_was_paused = GameInfo.get_node("Timer").paused
	GameInfo.pause_game()
	if not GameInfo.paused: return
	_owns_pause = true
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_status.text = title_text + " / PAUSED"
	pause_changed.emit(true)

func close() -> void:
	hide()
	_release_pause()
	if not get_tree().paused and DisplayServer.get_name() != "headless": Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	pause_changed.emit(get_tree().paused)

func _release_pause() -> void:
	if not _owns_pause: return
	_owns_pause = false
	GameInfo.unpause_game()
	if not GameInfo.paused and not GameInfo.command_paused:
		GameInfo.get_node("Timer").paused = _timer_was_paused or not GameInfo.game_running

func _save() -> void:
	_status.text = "RUN SAVED" if encounter.save_run() else "SAVE FAILED — previous slot preserved"

func _load() -> void:
	close()
	encounter.load_run()

func _restart() -> void:
	close()
	encounter.restart()

## Leave the encounter for the title screen. Unsaved progress is dropped.
func main_menu() -> void:
	close()
	get_tree().change_scene_to_file(LAUNCHER_PATH)

func _quit() -> void:
	get_tree().quit()

func _exit_tree() -> void:
	_release_pause()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
