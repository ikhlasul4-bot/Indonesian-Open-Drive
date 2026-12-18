class_name Minimap
extends Control
## Circular-ish minimap drawn from the road graph (no textures needed):
## roads by class, POIs, landmarks, challenge starts, active checkpoint, player arrow.

const ROAD_COLS := {
	"highway": Color(1.0, 0.78, 0.35), "ramp": Color(0.95, 0.72, 0.35),
	"urban_arterial": Color(0.95, 0.95, 0.95), "urban": Color(0.82, 0.82, 0.85),
	"suburban_main": Color(0.9, 0.9, 0.9), "suburban": Color(0.75, 0.75, 0.78),
	"rural": Color(0.78, 0.8, 0.7), "mountain": Color(0.9, 0.8, 0.65), "village": Color(0.68, 0.7, 0.62),
}
const POI_COLS := {
	"gas_station": Color(0.2, 0.75, 1.0), "rest_area": Color(0.5, 1.0, 0.5), "toll_plaza": Color(1.0, 0.85, 0.3),
	"mosque": Color(0.4, 0.95, 0.75), "viewpoint": Color(1.0, 0.5, 0.9), "workshop": Color(1.0, 0.6, 0.3),
}

var net: RoadNetwork
var pois: Array = []
var focus := Vector3.ZERO
var heading := 0.0            # radians, car yaw
var meters_per_px := 1.6
var rotate_map := true
var target_point := Vector3.INF
var markers: Array = []       # [{pos: Vector3, color: Color}]
var _lines: Array = []        # per edge PackedVector2Array (x,z)
var _widths: PackedFloat32Array
var _cols: Array = []

func setup(n: RoadNetwork, placed_pois: Array) -> void:
	net = n
	pois = placed_pois
	_lines.clear()
	_cols.clear()
	_widths = PackedFloat32Array()
	for e in net.edges:
		var pl := PackedVector2Array()
		var step := maxi(1, e.pts.size() / 120)
		for i in range(0, e.pts.size(), step):
			pl.append(Vector2(e.pts[i].x, e.pts[i].z))
		pl.append(Vector2(e.pts[e.pts.size() - 1].x, e.pts[e.pts.size() - 1].z))
		_lines.append(pl)
		_cols.append(ROAD_COLS.get(e.cls_name, Color(0.8, 0.8, 0.8)))
		_widths.append(clampf(e.half_paved * 2.0, 4.0, 22.0))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true

func _w2m(p: Vector2) -> Vector2:
	var d := (p - Vector2(focus.x, focus.z)) / meters_per_px
	if rotate_map:
		d = d.rotated(heading)
	return size * 0.5 + d

func _draw() -> void:
	if net == null:
		return
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	draw_circle(c, r, Color(0.1, 0.14, 0.11, 0.93))
	var reach := r * meters_per_px * 1.5
	var rect := Rect2(focus.x - reach, focus.z - reach, reach * 2.0, reach * 2.0)
	var ids: Array = net.edges_in_rect(rect)
	for pass_i in 2:
		for id in ids:
			var pl: PackedVector2Array = _lines[id]
			var out := PackedVector2Array()
			out.resize(pl.size())
			for i in pl.size():
				out[i] = _w2m(pl[i])
			var w := maxf(_widths[id] / meters_per_px, 1.6)
			for run: PackedVector2Array in _clip_to_circle(out, c, r - w * 0.5 - 1.5):
				if pass_i == 0:
					draw_polyline(run, Color(0, 0, 0, 0.55), w + 2.0, false)
				else:
					draw_polyline(run, _cols[id], w, false)
	# POIs
	for poi in pois:
		var p3: Vector3 = poi["pos"]
		var p := Vector2(p3.x, p3.z)
		var m := _w2m(p)
		if m.distance_to(c) < r - 4.0:
			draw_circle(m, 4.0, POI_COLS.get(poi["type"], Color(0.9, 0.9, 0.9)))
	for mk in markers:
		var pos: Vector3 = mk["pos"]
		var m := _w2m(Vector2(pos.x, pos.z))
		var d := m - c
		if d.length() > r - 6.0:
			m = c + d.normalized() * (r - 6.0)
		draw_circle(m, 5.0, Color(0, 0, 0, 0.6))
		draw_circle(m, 3.6, mk["color"])
	if target_point != Vector3.INF:
		var m := _w2m(Vector2(target_point.x, target_point.z))
		var d := m - c
		if d.length() > r - 8.0:
			m = c + d.normalized() * (r - 8.0)
		draw_circle(m, 7.0, Color(1, 0.85, 0.1))
		draw_circle(m, 4.0, Color(0.2, 0.1, 0.0))
	# Player arrow
	var ang := 0.0 if rotate_map else -heading
	var pts := PackedVector2Array([Vector2(0, -11), Vector2(7, 8), Vector2(0, 4), Vector2(-7, 8)])
	for i in pts.size():
		pts[i] = c + pts[i].rotated(ang)
	draw_colored_polygon(pts, Color(0.2, 0.8, 1.0))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color.WHITE, 1.5, true)
	# North marker
	var n := Vector2(0, -(r - 12.0))
	if rotate_map:
		n = n.rotated(heading)
	draw_circle(c + n, 9.0, Color(0, 0, 0, 0.6))
	var f := get_theme_default_font()
	draw_string(f, c + n + Vector2(-5, 5), "U", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.4, 0.35))
	draw_arc(c, r - 1.0, 0, TAU, 64, Color(1, 1, 1, 0.5), 2.0, true)


## Splits a polyline into the pieces that lie inside the circle (c, r), so roads
## never spill past the round map frame.
static func _clip_to_circle(pl: PackedVector2Array, c: Vector2, r: float) -> Array:
	var runs: Array = []
	var cur := PackedVector2Array()
	var r2 := r * r
	for i in pl.size() - 1:
		var a := pl[i]
		var d := pl[i + 1] - a
		var f := a - c
		var qa := d.dot(d)
		var lo := 0.0
		var hi := 1.0
		if qa < 1e-6:
			if f.length_squared() > r2:
				continue
		else:
			var qb := 2.0 * f.dot(d)
			var qc := f.dot(f) - r2
			var disc := qb * qb - 4.0 * qa * qc
			if disc <= 0.0:
				if cur.size() >= 2:
					runs.append(cur)
				cur = PackedVector2Array()
				continue
			var sq := sqrt(disc)
			lo = maxf((-qb - sq) / (2.0 * qa), 0.0)
			hi = minf((-qb + sq) / (2.0 * qa), 1.0)
			if lo >= hi:
				if cur.size() >= 2:
					runs.append(cur)
				cur = PackedVector2Array()
				continue
		if lo > 0.0 or cur.is_empty():
			if cur.size() >= 2:
				runs.append(cur)
			cur = PackedVector2Array([a + d * lo])
		cur.append(a + d * hi)
		if hi < 1.0:
			runs.append(cur)
			cur = PackedVector2Array()
	if cur.size() >= 2:
		runs.append(cur)
	return runs
