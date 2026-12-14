extends PanelContainer
## Wrist terminal display. The receiver adds live navigation on charted ground.

const Arsenal := preload("res://scripts/aeternum/arsenal.gd")
const SurveyMap := preload("res://scripts/aeternum/survey_map.gd")
const Terminal := preload("res://scripts/aeternum/terminal_theme.gd")

var game:Node3D
var _tabs:TabContainer
var _pack:Label
var _gear:Array[Button] = []
var _map:SKMapView
var _gps_status:Label
var _log:Label
var _farm:Label
var _crew:Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = Terminal.create()
	var shell := Terminal.panel(Terminal.SURFACE, Terminal.LINE, 15)
	shell.shadow_color = Color("#000000a0")
	shell.shadow_size = 12
	add_theme_stylebox_override("panel", shell)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := Label.new()
	title.text = "Wrist terminal"
	title.add_theme_font_size_override("font_size", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Lower wrist   Esc"
	close.custom_minimum_size.y = 34
	close.pressed.connect(_close)
	header.add_child(close)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_tabs)
	var pack := _page("Pack")
	for index in Arsenal.NAMES.size():
		var button := Button.new()
		button.custom_minimum_size.y = 37
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(func(): game.select_weapon(index); refresh())
		pack.add_child(button)
		_gear.append(button)
	_pack = _readout(pack, Terminal.MUTED)
	var map := _page("Map")
	_gps_status = _readout(map, Terminal.MUTED)
	_map = SKMapView.new()
	SurveyMap.configure(_map, game.maps, game.body, game.WORLD)
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.custom_minimum_size.y = 160
	map.add_child(_map)
	_log = _readout(_page("Log"))
	_farm = _readout(_page("Farm"))
	_crew = _readout(_page("Crew"))
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var bounds := get_viewport_rect().size
	size = Vector2(minf(bounds.x - 32, 840), bounds.y * 0.72)
	position = (bounds - size) * 0.5


func _page(title:String) -> VBoxContainer:
	var page := VBoxContainer.new()
	page.name = title
	page.add_theme_constant_override("separation", 9)
	_tabs.add_child(page)
	return page


func _readout(parent:Control, tint:Color = Terminal.INK) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func _input(event:InputEvent) -> void:
	if not is_instance_valid(game) or not game.ready_to_play or not event is InputEventKey or not event.pressed or event.echo:
		return
	var code := (event as InputEventKey).physical_keycode
	if code == KEY_ESCAPE and DialogueSystem.is_in_dialogue():
		DialogueSystem.end_dialogue()
	elif code in [KEY_I, KEY_M] and not DialogueSystem.is_in_dialogue():
		if visible and (code == KEY_I or _tabs.current_tab == 1):
			_close()
		else:
			_tabs.current_tab = 1 if code == KEY_M else 0
			refresh()
			game.menus.open_menu(&"pda")
	elif code == KEY_ESCAPE and visible:
		_close()
	else:
		return
	get_viewport().set_input_as_handled()


func _close() -> void:
	game.menus.close_menu(&"pda")


func refresh() -> void:
	for index in _gear.size():
		var button := _gear[index]
		button.visible = game.carries_weapon(index)
		var gun:WeaponComponent = game.gun_in_slot(index)
		var ammo := "   ·   %d loaded / %d spare" % [gun.get_ready_ammo(), gun.get_reserve_ammo()] if gun else ""
		var chosen := "   ·   Equipped" if game.selected == index else ""
		button.text = "%d   %s%s%s" % [index + 1, Arsenal.NAMES[index], ammo, chosen]
	var supplies := PackedStringArray()
	if game.briefed and not game.planted:
		supplies.append("Heirloom seed packet")
	if game.olivia_agreed:
		supplies.append("Olivia's ration crate")
	if game.olivia_agreed and not game.well_ready:
		supplies.append("Solar well gasket")
	if game.gps:
		supplies.append("Survey receiver fitted")
	_pack.text = "\n".join(supplies)
	_map.allow_waypoints = game.gps
	_map.show_player_position = game.gps
	_map.show_waypoint = game.gps
	_gps_status.text = "Field sketch   ·   Survey receiver required for GPS"
	if game.gps:
		_gps_status.text = "GPS online   ·   Pin surveyed ground   ·   Right click to clear"
		if not _map.is_player_position_visible():
			_gps_status.text = "No GPS fix here   ·   Pin surveyed ground   ·   Right click to clear"
	_log.text = "The First Row\n%s\n\n%s" % [game.objective(),
		"Agreement · Cedar Ridge gets the first surplus crate." if game.olivia_agreed else ""]
	_farm.text = "Stones River Farm\n\nSolar well   ·   %s\nFirst plot   ·   %s" % [
		"Working" if game.well_ready else "Broken", "Planted" if game.planted else "Unplanted"]
	_crew.text = "Olivia   ·   Cedar Ridge mechanic\n%s" % [
		"Agreement in place. Find her at the rec center." if game.olivia_agreed else "No agreement recorded."]
