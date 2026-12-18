class_name SpeedGauge
extends Control
## Analogue RPM arc + digital speed and gear readout.

var speed := 0.0
var rpm := 0.0
var max_rpm := 6500.0
var gear := "D"
var unit := "km/h"
var font: Font

func _ready() -> void:
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.46
	draw_circle(c, r + 6.0, Color(0.03, 0.04, 0.06, 0.55))
	var a0 := deg_to_rad(135.0)
	var a1 := deg_to_rad(405.0)
	draw_arc(c, r - 8.0, a0, a1, 64, Color(1, 1, 1, 0.12), 10.0, true)
	var f := clampf(rpm / max_rpm, 0.0, 1.0)
	var red := 0.86
	var col := Color(0.35, 0.85, 1.0) if f < red else Color(1.0, 0.3, 0.25)
	draw_arc(c, r - 8.0, a0, lerpf(a0, a1, f), 64, col, 10.0, true)
	# redline zone
	draw_arc(c, r - 18.0, lerpf(a0, a1, red), a1, 16, Color(1.0, 0.25, 0.2, 0.6), 4.0, true)
	# ticks every 1000 rpm
	var n := int(max_rpm / 1000.0)
	for i in n + 1:
		var a := lerpf(a0, a1, (i * 1000.0) / max_rpm)
		var d := Vector2(cos(a), sin(a))
		draw_line(c + d * (r - 26.0), c + d * (r - 18.0), Color(1, 1, 1, 0.6), 2.0, true)
	var s := str(int(round(speed)))
	var fs := int(r * 0.62)
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(font, c + Vector2(-w * 0.5, fs * 0.28), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(0, 0, 0, 0.5))
	draw_string(font, c + Vector2(-w * 0.5, fs * 0.28), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	var us := int(r * 0.16)
	var uw := font.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, us).x
	draw_string(font, c + Vector2(-uw * 0.5, fs * 0.28 + us * 1.3), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, us, Color(1, 1, 1, 0.7))
	var gs := int(r * 0.26)
	var gw := font.get_string_size(gear, HORIZONTAL_ALIGNMENT_LEFT, -1, gs).x
	var gcol := Color(1.0, 0.8, 0.3) if gear == "R" else Color(0.6, 0.9, 1.0)
	draw_string(font, c + Vector2(-gw * 0.5, r * 0.82), gear, HORIZONTAL_ALIGNMENT_LEFT, -1, gs, gcol)
	var rs := "x1000 rpm"
	var rsz := int(r * 0.1)
	var rw := font.get_string_size(rs, HORIZONTAL_ALIGNMENT_LEFT, -1, rsz).x
	draw_string(font, c + Vector2(-rw * 0.5, -r * 0.42), rs, HORIZONTAL_ALIGNMENT_LEFT, -1, rsz, Color(1, 1, 1, 0.45))
