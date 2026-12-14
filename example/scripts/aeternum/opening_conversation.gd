extends SKConversationPanel

const Terminal := preload("res://scripts/aeternum/terminal_theme.gd")


func _ready() -> void:
	theme = Terminal.create()
	super._ready()
	_speaker.add_theme_color_override("font_color", Terminal.ACCENT)
	_speaker.add_theme_font_size_override("font_size", 20)
	var panel := get_child(0) as PanelContainer
	panel.minimum_size_changed.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var viewport_size := get_viewport_rect().size
	var panel := get_child(0) as PanelContainer
	size = Vector2(minf(540, viewport_size.x - 40), panel.get_combined_minimum_size().y)
	position = Vector2(20, viewport_size.y - size.y - 20)
