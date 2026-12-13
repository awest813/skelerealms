extends Control

const Arsenal := preload("res://scripts/aeternum/arsenal.gd")
const SurveyMap := preload("res://scripts/aeternum/survey_map.gd")
const Terminal := preload("res://scripts/aeternum/terminal_theme.gd")
var game:Node3D
var minimap:SKMinimap
var _task:Label
var _message:Label
var _hint:Label
var _health:ProgressBar
var _stamina:ProgressBar
var _ammo:Label
var _gear:Label
var _vitals_panel:PanelContainer
var _gear_panel:PanelContainer
var _last_message := ""
var _message_until := 0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = Terminal.create()
	var objective := VBoxContainer.new()
	objective.position = Vector2(22, 20)
	add_child(objective)
	var caption := _label(objective, 12, Terminal.ACCENT)
	caption.text = "THE FIRST ROW"
	_task = _label(objective, 17)
	_task.custom_minimum_size.x = 350
	_task.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message = _label(objective, 14, Terminal.MUTED)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint = _label(self, 15)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_vitals_panel = PanelContainer.new()
	add_child(_vitals_panel)
	var vitals := VBoxContainer.new()
	_vitals_panel.add_child(vitals)
	_health = _meter(vitals, "HEALTH")
	_stamina = _meter(vitals, "STAMINA")
	_gear_panel = PanelContainer.new()
	add_child(_gear_panel)
	var equipment := VBoxContainer.new()
	_gear_panel.add_child(equipment)
	_gear = _label(equipment, 12, Terminal.MUTED)
	_ammo = _label(equipment, 24)
	var pda_hint := _label(equipment, 12, Terminal.MUTED)
	pda_hint.text = "I   Wrist terminal    M   Map"
	minimap = SKMinimap.new()
	SurveyMap.configure(minimap, game.maps, game.body, game.WORLD)
	minimap.local_range = 28.0
	minimap.show_player_position = false
	minimap.show_waypoint = false
	minimap.hide()
	add_child(minimap)
	_gear.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	get_viewport().size_changed.connect(_layout)
	_layout()


func _label(parent:Control, font_size:int, color:Color = Terminal.INK) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("#191611"))
	label.add_theme_constant_override("outline_size", 5)
	parent.add_child(label)
	return label


func _meter(parent:Control, title:String) -> ProgressBar:
	_label(parent, 12, Terminal.MUTED).text = title
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(140, 5)
	bar.show_percentage = false
	bar.add_theme_stylebox_override("fill", Terminal.panel(Terminal.ACCENT, Color.TRANSPARENT, 0))
	bar.add_theme_stylebox_override("background", Terminal.panel(Terminal.LINE, Color.TRANSPARENT, 0))
	parent.add_child(bar)
	return bar


func _layout() -> void:
	size = get_viewport_rect().size
	_vitals_panel.size = Vector2(180, 84)
	_vitals_panel.position = Vector2(20, size.y - 104)
	_gear_panel.size = Vector2(195, 100)
	_gear_panel.position = Vector2(size.x - 215, size.y - 120)
	minimap.size = Vector2(160, 160)
	minimap.position = Vector2(size.x - minimap.size.x - 18, 20)
	_hint.position = Vector2(0, size.y * 0.5 + 20)
	_hint.size.x = size.x
	queue_redraw()


func refresh() -> void:
	var vitals:VitalsComponent = game._vitals(game.player)
	_health.value = vitals.vitals.health
	_stamina.value = vitals.vitals.moxie
	minimap.visible = game.gps
	minimap.show_player_position = game.gps
	minimap.show_waypoint = game.gps
	_task.text = game.objective()
	_hint.text = game.interaction_prompt() if not vitals.is_dead else ""
	_gear.text = Arsenal.NAMES[game.selected].to_upper()
	var gun:WeaponComponent = game.gun_in_slot(game.selected)
	_ammo.text = "%02d / %02d" % [gun.get_ready_ammo(), gun.get_reserve_ammo()] if gun else "Melee"
	var now := Time.get_ticks_msec()
	if game._message != _last_message:
		_last_message = game._message
		_message_until = now + 4400
	_message.text = _last_message if now < _message_until or vitals.is_dead else ""


func _draw() -> void:
	draw_circle(size * 0.5, 3.0, Color("#171511"))
	draw_circle(size * 0.5, 1.55, Terminal.INK)
