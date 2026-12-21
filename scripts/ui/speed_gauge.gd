class_name SpeedGauge
extends Control
## Analogue RPM arc + digital speed and gear readout.
## Text lives in Labels (shaped only when the value changes) and the arc is
## redrawn only when the needle actually moves, so the gauge costs almost
## nothing while cruising.

var speed := 0.0:
	set(v):
		speed = v
		var s := str(int(round(v)))
		if _speed_l and _speed_l.text != s:
			_speed_l.text = s
var rpm := 0.0:
	set(v):
		rpm = v
		var q := int(clampf(v / maxf(max_rpm, 1.0), 0.0, 1.0) * 200.0)
		if q != _rpm_q:
			_rpm_q = q
			queue_redraw()
var max_rpm := 6500.0:
	set(v):
		if v != max_rpm:
			max_rpm = v
			queue_redraw()
var gear := "D":
	set(v):
		gear = v
		if _gear_l and _gear_l.text != v:
			_gear_l.text = v
			_gear_l.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3) if v == "R" else Color(0.6, 0.9, 1.0))
var unit := "km/h":
	set(v):
		unit = v
		if _unit_l and _unit_l.text != v:
			_unit_l.text = v
var font: Font
var _rpm_q := -1
var _speed_l: Label
var _unit_l: Label
var _gear_l: Label
var _rpm_l: Label

func _ready() -> void:
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_l = _mk_label(Color.WHITE, 6)
	_unit_l = _mk_label(Color(1, 1, 1, 0.7), 0)
	_gear_l = _mk_label(Color(0.6, 0.9, 1.0), 0)
	_rpm_l = _mk_label(Color(1, 1, 1, 0.45), 0)
	_rpm_l.text = "x1000 rpm"
	_speed_l.text = str(int(round(speed)))
	_unit_l.text = unit
	_gear_l.text = gear
	resized.connect(_layout)
	_layout()

func _mk_label(col: Color, outline: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override("font_color", col)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	add_child(l)
	return l

## Places the labels where the old drawn strings were (baseline-centred).
func _layout() -> void:
	if size.x < 8.0 or size.y < 8.0:
		return
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.46
	var fs := int(r * 0.62)
	var us := int(r * 0.16)
	var gs := int(r * 0.26)
	var rsz := int(r * 0.1)
	_place(_speed_l, fs, c.y + fs * 0.28)
	_place(_unit_l, us, c.y + fs * 0.28 + us * 1.3)
	_place(_gear_l, gs, c.y + r * 0.82)
	_place(_rpm_l, rsz, c.y - r * 0.42)
	queue_redraw()

func _place(l: Label, fsize: int, baseline_y: float) -> void:
	fsize = maxi(fsize, 1)
	l.add_theme_font_size_override("font_size", fsize)
	var asc := font.get_ascent(fsize)
	var h := font.get_height(fsize)
	l.position = Vector2(0, baseline_y - asc)
	l.size = Vector2(size.x, h)

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.46
	draw_circle(c, r + 6.0, Color(0.03, 0.04, 0.06, 0.55))
	var a0 := deg_to_rad(135.0)
	var a1 := deg_to_rad(405.0)
	draw_arc(c, r - 8.0, a0, a1, 48, Color(1, 1, 1, 0.12), 10.0, true)
	var f := clampf(rpm / max_rpm, 0.0, 1.0)
	var red := 0.86
	var col := Color(0.35, 0.85, 1.0) if f < red else Color(1.0, 0.3, 0.25)
	if f > 0.001:
		draw_arc(c, r - 8.0, a0, lerpf(a0, a1, f), maxi(4, int(48 * f)), col, 10.0, true)
	# redline zone
	draw_arc(c, r - 18.0, lerpf(a0, a1, red), a1, 12, Color(1.0, 0.25, 0.2, 0.6), 4.0, true)
	# ticks every 1000 rpm, all in one draw call
	var n := int(max_rpm / 1000.0)
	var ticks := PackedVector2Array()
	for i in n + 1:
		var a := lerpf(a0, a1, (i * 1000.0) / max_rpm)
		var d := Vector2(cos(a), sin(a))
		ticks.append(c + d * (r - 26.0))
		ticks.append(c + d * (r - 18.0))
	draw_multiline(ticks, Color(1, 1, 1, 0.6), 2.0)
