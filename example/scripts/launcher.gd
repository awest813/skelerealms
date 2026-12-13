extends Control
## Example title screen: the project's run scene. Lists every bundled game and
## opens it with change_scene_to_file. Encounters return here through their
## pause menu ("Main menu").

const LAUNCHER_PATH := "res://launcher.tscn"
## [title, tagline, scene]
const GAMES := [
	["The Ashen Ward", "Fantasy — sword, bow and ember magic against two wardens.", "res://fantasy.tscn"],
	["Dead Signal", "Post-apocalyptic — scavenge power cells under raider fire.", "res://post_apoc.tscn"],
	["Clear Line", "Modern tactical — recover intel and escort a civilian out.", "res://modern.tscn"],
	["Last Light", "Zombie survival — recover samples and hold the evacuation beacon.", "res://zombie.tscn"],
	["Starward Relay", "Sci-fi shipboard — restore the reactor and reach the jump console.", "res://scifi.tscn"],
	["Starlane Frontier", "Space — fit your ship, fly the belt and run a salvage contract.", "res://space.tscn"],
	["Burnside District", "Open district — streamed cells, a sentry and a dispatch to recover.", "res://district.tscn"],
]

var _buttons:Array[Button] = []


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if get_tree().paused: get_tree().paused = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.055, 0.06, 0.07)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(620, 0)
	column.add_theme_constant_override("separation", 10)
	center.add_child(column)
	var title := Label.new()
	title.text = "SKELEREALMS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "One framework, seven games. Pick one — Esc pauses in game."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.modulate = Color(1, 1, 1, 0.7)
	column.add_child(subtitle)
	column.add_child(HSeparator.new())
	for game in GAMES:
		var button := Button.new()
		button.text = "%s\n%s" % [game[0], game[1]]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size.y = 58
		button.pressed.connect(launch.bind(game[2]))
		column.add_child(button)
		_buttons.append(button)
	column.add_child(HSeparator.new())
	var quit := Button.new()
	quit.text = "Quit"
	quit.custom_minimum_size.y = 40
	quit.pressed.connect(get_tree().quit)
	column.add_child(quit)
	_buttons.append(quit)
	_buttons[0].grab_focus.call_deferred()


## Open a game scene. Returns the change_scene error code.
func launch(scene_path:String) -> Error:
	return get_tree().change_scene_to_file(scene_path)


func _unhandled_input(event:InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var index:int = (event as InputEventKey).physical_keycode - KEY_1
		if index >= 0 and index < GAMES.size():
			launch(GAMES[index][2])
			get_viewport().set_input_as_handled()
