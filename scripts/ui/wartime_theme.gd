class_name WartimeTheme
extends RefCounted
## Programmatic 1941 British Army Ordnance Map / Brass & Gunmetal UI Theme.
## High-contrast ivory text (>7:1 contrast), gunmetal translucent panels,
## weathered brass borders, and distinct hover/focus/pressed states.

const COL_BG_DARK := Color(0.075, 0.098, 0.118, 0.90)
const COL_BG_PANEL := Color(0.095, 0.122, 0.145, 0.88)
const COL_BORDER_BRASS := Color(0.62, 0.54, 0.36, 0.85)
const COL_BORDER_BRIGHT := Color(0.90, 0.78, 0.48, 1.0)
const COL_TEXT_IVORY := Color(0.93, 0.91, 0.85, 1.0)
const COL_TEXT_MUTED := Color(0.68, 0.70, 0.66, 1.0)
const COL_ACCENT_AMBER := Color(0.96, 0.76, 0.34, 1.0)
const COL_ACCENT_GREEN := Color(0.42, 0.88, 0.48, 1.0)
const COL_ACCENT_RED := Color(0.95, 0.32, 0.26, 1.0)
const COL_ACCENT_CYAN := Color(0.42, 0.86, 0.98, 1.0)


static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 13

	# PanelContainer style (gunmetal slate + weathered brass 1px border)
	var panel_sb := _make_box(COL_BG_PANEL, COL_BORDER_BRASS, 1, 4, 8, 6)
	theme.set_stylebox("panel", "PanelContainer", panel_sb)

	# Buttons (normal, hover, pressed, focus, disabled)
	var btn_normal := _make_box(Color(0.13, 0.165, 0.195, 0.95), Color(0.48, 0.43, 0.31, 0.85), 1, 3, 7, 3)
	var btn_hover := _make_box(Color(0.20, 0.245, 0.28, 0.98), COL_BORDER_BRIGHT, 1, 3, 7, 3)
	var btn_pressed := _make_box(Color(0.30, 0.26, 0.16, 0.98), COL_ACCENT_AMBER, 2, 3, 7, 3)
	var btn_focus := _make_box(Color(0.18, 0.22, 0.26, 0.95), COL_ACCENT_CYAN, 2, 3, 7, 3)
	var btn_disabled := _make_box(Color(0.10, 0.11, 0.12, 0.65), Color(0.28, 0.28, 0.28, 0.5), 1, 3, 7, 3)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("focus", "Button", btn_focus)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_color("font_color", "Button", COL_TEXT_IVORY)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", COL_ACCENT_AMBER)
	theme.set_color("font_disabled_color", "Button", COL_TEXT_MUTED)
	theme.set_font_size("font_size", "Button", 12)

	# Labels
	theme.set_color("font_color", "Label", COL_TEXT_IVORY)
	theme.set_font_size("font_size", "Label", 12)

	# ProgressBars
	var pb_bg := _make_box(Color(0.05, 0.065, 0.08, 0.95), Color(0.34, 0.32, 0.26, 0.8), 1, 2, 0, 0)
	var pb_fill := _make_box(COL_ACCENT_GREEN, Color(0.0, 0.0, 0.0, 0.0), 0, 2, 0, 0)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	# Separator
	var sep := StyleBoxFlat.new()
	sep.bg_color = Color(0.50, 0.44, 0.30, 0.45)
	sep.content_margin_top = 1
	sep.content_margin_bottom = 1
	theme.set_stylebox("separator", "HSeparator", sep)

	return theme


static func make_bar_fill(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_left = 2
	sb.corner_radius_bottom_right = 2
	return sb


static func _make_box(
	bg: Color,
	border: Color,
	border_w: int,
	radius: int,
	pad_x: int,
	pad_y: int
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb
