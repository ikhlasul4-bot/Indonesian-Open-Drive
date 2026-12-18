class_name UiTheme
extends RefCounted
## Shared look for menus and HUD (built in code, no external assets).

const ACCENT := Color(0.98, 0.62, 0.18)        # warm "senja" orange
const ACCENT2 := Color(0.2, 0.75, 0.68)        # teal
const PANEL := Color(0.06, 0.07, 0.09, 0.78)
const TEXT := Color(0.96, 0.95, 0.92)
const MUTED := Color(0.75, 0.75, 0.72)

static var _theme: Theme

static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 18
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Sans", "Roboto", "Segoe UI", "Helvetica", "Arial", "sans-serif"])
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	t.default_font = font
	t.set_color("font_color", "Label", TEXT)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color(0.1, 0.08, 0.05))
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	t.set_stylebox("normal", "Button", box(Color(0.12, 0.13, 0.16, 0.92), 10, Color(1, 1, 1, 0.08)))
	t.set_stylebox("hover", "Button", box(Color(0.2, 0.21, 0.25, 0.95), 10, ACCENT.darkened(0.2)))
	t.set_stylebox("pressed", "Button", box(ACCENT, 10, ACCENT.lightened(0.2)))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), 10, ACCENT, 2))
	t.set_stylebox("disabled", "Button", box(Color(0.1, 0.1, 0.12, 0.6), 10, Color(1, 1, 1, 0.04)))
	t.set_stylebox("panel", "PanelContainer", box(PANEL, 14, Color(1, 1, 1, 0.06)))
	t.set_stylebox("panel", "Panel", box(PANEL, 14, Color(1, 1, 1, 0.06)))
	# sliders
	t.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.15), 4, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT, 4, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT.lightened(0.2), 4, Color(0, 0, 0, 0), 0, 4))
	t.set_icon("grabber", "HSlider", _circle_icon(22, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _circle_icon(24, ACCENT.lightened(0.4)))
	t.set_stylebox("normal", "OptionButton", box(Color(0.12, 0.13, 0.16, 0.92), 10, Color(1, 1, 1, 0.08)))
	t.set_stylebox("hover", "OptionButton", box(Color(0.2, 0.21, 0.25, 0.95), 10, ACCENT.darkened(0.2)))
	t.set_stylebox("pressed", "OptionButton", box(Color(0.2, 0.21, 0.25, 0.95), 10, ACCENT))
	t.set_stylebox("panel", "PopupMenu", box(Color(0.1, 0.11, 0.13, 0.98), 8, Color(1, 1, 1, 0.1)))
	t.set_stylebox("tab_selected", "TabContainer", box(ACCENT, 8, Color(0, 0, 0, 0)))
	t.set_stylebox("tab_unselected", "TabContainer", box(Color(0.12, 0.13, 0.16, 0.9), 8, Color(0, 0, 0, 0)))
	t.set_stylebox("tab_hovered", "TabContainer", box(Color(0.22, 0.23, 0.27, 0.95), 8, Color(0, 0, 0, 0)))
	t.set_stylebox("panel", "TabContainer", box(Color(0.06, 0.07, 0.09, 0.0), 0, Color(0, 0, 0, 0)))
	t.set_color("font_selected_color", "TabContainer", Color(0.1, 0.08, 0.05))
	t.set_color("font_unselected_color", "TabContainer", TEXT)
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 10)
	_theme = t
	return t

static func box(bg: Color, radius := 10, border := Color(0, 0, 0, 0), border_w := 1, margin := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w if border.a > 0.0 else 0)
	s.content_margin_left = margin + 4
	s.content_margin_right = margin + 4
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	s.anti_aliasing = true
	return s

static func _circle_icon(d: int, col: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - dist, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, a * col.a))
	return ImageTexture.create_from_image(img)

static func label(text: String, size := 18, col := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l

static func button(text: String, min_size := Vector2(240, 52), font_size := 20) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", font_size)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(func(): AudioManager.play_ui("ui_click"))
	return b
