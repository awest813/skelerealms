extends RefCounted

const INK := Color("#f5d299")
const MUTED := Color("#bdac8d")
const LINE := Color("#514532")
const SURFACE := Color("#181714")
const ACCENT := Color("#eba955")


static func panel(fill:Color, stroke:Color, padding:float = 9.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = stroke
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	box.content_margin_left = padding * 1.5
	box.content_margin_right = padding * 1.5
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box


static func create() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 16
	theme.set_color("font_color", "Label", INK)
	theme.set_stylebox("panel", "PanelContainer", panel(SURFACE, LINE, 14))
	theme.set_stylebox("panel", "TabContainer", panel(Color("#201d17"), LINE, 12))
	var active := panel(Color("#2f2619"), LINE)
	active.border_color = ACCENT
	active.border_width_bottom = 3
	theme.set_stylebox("tab_selected", "TabContainer", active)
	theme.set_stylebox("tab_unselected", "TabContainer", panel(SURFACE, Color.TRANSPARENT))
	theme.set_stylebox("tab_hovered", "TabContainer", panel(Color("#2b251c"), LINE))
	theme.set_color("font_selected_color", "TabContainer", INK)
	theme.set_color("font_unselected_color", "TabContainer", MUTED)
	theme.set_color("font_hovered_color", "TabContainer", INK)
	theme.set_stylebox("normal", "Button", panel(SURFACE, LINE, 6))
	theme.set_stylebox("hover", "Button", panel(Color("#32291e"), ACCENT, 6))
	theme.set_stylebox("pressed", "Button", panel(Color("#49341c"), ACCENT, 6))
	theme.set_stylebox("disabled", "Button", panel(SURFACE, Color.TRANSPARENT, 6))
	var focus := panel(Color.TRANSPARENT, ACCENT)
	focus.set_border_width_all(2)
	theme.set_stylebox("focus", "Button", focus)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(state, "Button", INK)
	theme.set_color("font_disabled_color", "Button", MUTED)
	return theme
