class_name Minimap
extends Control
## Round minimap drawn from the road graph (no textures needed): roads by
## class, POIs, landmarks, challenge starts, active checkpoint, player arrow.
##
## Cheap by design (the map used to be one of the biggest per-frame costs):
## - Roads and POIs are baked, per 800 m tile, into two 2D meshes (outline +
##   colour), built once and cached. The road layer draws the few tiles in
##   view: a handful of draw calls instead of two per road.
## - Following / rotating with the car is just a transform of that layer; a
##   tiny shader clips it to the round frame.
## - Markers are one shared dot texture, so they batch into one draw call.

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
const OVERLAY_HZ := 30.0
const TILE := 800.0
const OUTLINE := Color(0.045, 0.063, 0.05)

var net: RoadNetwork
var pois: Array = []
var focus := Vector3.ZERO
var heading := 0.0            # radians, car yaw
var meters_per_px := 1.6
var rotate_map := true
var target_point := Vector3.INF
var markers: Array = []       # [{pos: Vector3, color: Color}]
var _lines: Array = []        # per edge PackedVector2Array (x,z), simplified
var _widths: PackedFloat32Array
var _cols: Array = []
var _tile_segs: Dictionary = {}   # Vector2i tile -> PackedInt32Array of (edge << 16 | segment)
var _tile_pois: Dictionary = {}   # Vector2i tile -> Array of poi dictionaries
var _tiles: Dictionary = {}       # Vector3i(tile, big) -> [outline V, C, road V, C]
var _merged: ArrayMesh            # tiles in view, one mesh (kept alive for draw_mesh)
var _roads: Node2D
var _overlay: Control
var _clip: ShaderMaterial
var _drawn_tiles: Array = []
var _drawn_big := false
var _overlay_t := 0.0
var _north := TextLine.new()
static var _dot: ImageTexture

func _ready() -> void:
	clip_contents = false
	_clip = ShaderMaterial.new()
	_clip.shader = load("res://shaders/map_clip.gdshader")
	_roads = Node2D.new()
	_roads.name = "Roads"
	_roads.material = _clip
	_roads.draw.connect(_draw_roads)
	add_child(_roads)
	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_north.add_string("U", get_theme_default_font(), 14)
	resized.connect(func():
		queue_redraw()
		refresh(true))

func setup(n: RoadNetwork, placed_pois: Array) -> void:
	net = n
	pois = placed_pois
	_lines.clear()
	_cols.clear()
	_widths = PackedFloat32Array()
	_tile_segs.clear()
	_tile_pois.clear()
	_tiles.clear()
	for ei in net.edges.size():
		var e: RoadEdge = net.edges[ei]
		# keep a point every ~10 m: plenty for a map, far fewer vertices
		var pl := PackedVector2Array()
		var last := Vector2.INF
		for i in e.pts.size():
			var p := Vector2(e.pts[i].x, e.pts[i].z)
			if i == 0 or i == e.pts.size() - 1 or p.distance_to(last) >= 10.0:
				pl.append(p)
				last = p
		_lines.append(pl)
		_cols.append(ROAD_COLS.get(e.cls_name, Color(0.8, 0.8, 0.8)))
		_widths.append(clampf(e.half_paved * 2.0, 4.0, 22.0))
		for i in pl.size() - 1:
			var key := _tile_of((pl[i] + pl[i + 1]) * 0.5)
			if not _tile_segs.has(key):
				_tile_segs[key] = []
			_tile_segs[key].append((ei << 16) | i)
	# (packed arrays are copy-on-write: collect in Arrays, convert once)
	for key in _tile_segs:
		_tile_segs[key] = PackedInt32Array(_tile_segs[key])
	for poi in pois:
		var p3: Vector3 = poi["pos"]
		var key := _tile_of(Vector2(p3.x, p3.z))
		if not _tile_pois.has(key):
			_tile_pois[key] = []
		_tile_pois[key].append(poi)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drawn_tiles = []
	refresh(true)

static func _tile_of(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))

## Follows focus / heading / zoom. Called every frame by the HUD; the
## expensive part (road layer) is re-drawn only when really needed.
func refresh(force := false) -> void:
	if net == null or _roads == null:
		return
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	var mpp := maxf(meters_per_px, 0.1)
	var f := Vector2(focus.x, focus.z)
	var view_m := r * mpp * 1.05
	var big := mpp > 4.0
	var t0 := _tile_of(f - Vector2(view_m, view_m))
	var t1 := _tile_of(f + Vector2(view_m, view_m))
	var want: Array = []
	for tx in range(t0.x, t1.x + 1):
		for tz in range(t0.y, t1.y + 1):
			want.append(Vector2i(tx, tz))
	if force or big != _drawn_big or want != _drawn_tiles:
		_drawn_tiles = want
		_drawn_big = big
		_roads.queue_redraw()
	var rot := heading if rotate_map else 0.0
	_roads.transform = Transform2D(rot, Vector2(1.0 / mpp, 1.0 / mpp), 0.0, c) * Transform2D(0.0, -f)
	var gc := get_global_transform() * c
	_clip.set_shader_parameter("center", gc)
	_clip.set_shader_parameter("radius", (r - 2.0) * get_global_transform().get_scale().x)
	_overlay_t -= get_process_delta_time()
	if force or _overlay_t <= 0.0:
		_overlay_t = 1.0 / OVERLAY_HZ
		_overlay.queue_redraw()

func _w2m(p: Vector2) -> Vector2:
	var d := (p - Vector2(focus.x, focus.z)) / meters_per_px
	if rotate_map:
		d = d.rotated(heading)
	return size * 0.5 + d

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	draw_circle(c, r, Color(0.1, 0.14, 0.11, 0.93))

## Road layer, in world metres (x, z): the tiles in view merged into ONE
## mesh (outlines of every tile first, then the road colours), rebuilt only
## when the set of tiles changes, so the whole road map is a single draw call.
func _draw_roads() -> void:
	if net == null:
		return
	var V := PackedVector2Array()
	var C := PackedColorArray()
	for pass_i in 2:
		for t in _drawn_tiles:
			var tm: Array = _tile_mesh(t, _drawn_big)
			V.append_array(tm[pass_i * 2])
			C.append_array(tm[pass_i * 2 + 1])
	if V.is_empty():
		_merged = null
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_COLOR] = C
	if _merged == null:
		_merged = ArrayMesh.new()
	_merged.clear_surfaces()
	_merged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_roads.draw_mesh(_merged, null)

## Builds (once) one tile's triangles for one zoom mode:
## [outline verts, outline colours, road verts, road colours] (plain triangle
## lists, so tiles can be concatenated without re-indexing).
func _tile_mesh(t: Vector2i, big: bool) -> Array:
	var key := Vector3i(t.x, t.y, int(big))
	if _tiles.has(key):
		return _tiles[key]
	var min_w := 8.0 if big else 4.0
	var extra := 10.0 if big else 4.0
	var out := []
	var segs: PackedInt32Array = _tile_segs.get(t, PackedInt32Array())
	for pass_i in 2:
		var V := PackedVector2Array()
		var C := PackedColorArray()
		for packed in segs:
			var ei := packed >> 16
			var i := packed & 0xffff
			var pl: PackedVector2Array = _lines[ei]
			var a := pl[i]
			var b := pl[i + 1]
			var w := maxf(_widths[ei], min_w) + (extra if pass_i == 0 else 0.0)
			var d := b - a
			var l := d.length()
			if l < 0.01:
				continue
			d /= l
			var n := Vector2(-d.y, d.x) * (w * 0.5)
			# square caps (half a width past each end) close the joints
			a -= d * (w * 0.5)
			b += d * (w * 0.5)
			var col: Color = OUTLINE if pass_i == 0 else _cols[ei]
			V.append_array([a + n, b + n, b - n, a + n, b - n, a - n])
			C.append_array([col, col, col, col, col, col])
		if pass_i == 1:
			for poi in _tile_pois.get(t, []):
				var p3: Vector3 = poi["pos"]
				var c := Vector2(p3.x, p3.z)
				var rad := 20.0 if big else 6.5
				var col: Color = POI_COLS.get(poi["type"], Color(0.9, 0.9, 0.9))
				for k in 10:
					V.append_array([c, c + Vector2.from_angle(TAU * k / 10.0) * rad, c + Vector2.from_angle(TAU * (k + 1) / 10.0) * rad])
					C.append_array([col, col, col])
		out.append(V)
		out.append(C)
	_tiles[key] = out
	return out

## Markers, target, arrow, north marker, rim: few shapes, redrawn ~30x/s.
func _draw_overlay() -> void:
	if net == null:
		return
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	# all dots share one texture, so they batch into a single draw call
	var dot := _dot_texture()
	for mk in markers:
		var pos: Vector3 = mk["pos"]
		var m := _w2m(Vector2(pos.x, pos.z))
		var d := m - c
		if d.length() > r - 6.0:
			m = c + d.normalized() * (r - 6.0)
		_overlay.draw_texture_rect(dot, Rect2(m - Vector2(5, 5), Vector2(10, 10)), false, mk["color"])
	if target_point != Vector3.INF:
		var m := _w2m(Vector2(target_point.x, target_point.z))
		var d := m - c
		if d.length() > r - 8.0:
			m = c + d.normalized() * (r - 8.0)
		_overlay.draw_texture_rect(dot, Rect2(m - Vector2(8, 8), Vector2(16, 16)), false, Color(1, 0.85, 0.1))
		_overlay.draw_texture_rect(dot, Rect2(m - Vector2(4, 4), Vector2(8, 8)), false, Color(0.2, 0.1, 0.0))
	# North marker disc (same texture as the dots: same batch)
	var n := Vector2(0, -(r - 12.0))
	if rotate_map:
		n = n.rotated(heading)
	_overlay.draw_texture_rect(dot, Rect2(c + n - Vector2(9, 9), Vector2(18, 18)), false, Color(0.15, 0.15, 0.15, 0.85))
	# Player arrow
	var ang := 0.0 if rotate_map else -heading
	var pts := PackedVector2Array([Vector2(0, -11), Vector2(7, 8), Vector2(0, 4), Vector2(-7, 8)])
	for i in pts.size():
		pts[i] = c + pts[i].rotated(ang)
	_overlay.draw_colored_polygon(pts, Color(0.2, 0.8, 1.0))
	_overlay.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Color.WHITE, 1.5, true)
	_north.draw(_overlay.get_canvas_item(), c + n - _north.get_size() * 0.5, Color(1, 0.4, 0.35))
	_overlay.draw_arc(c, r - 1.0, 0, TAU, 64, Color(1, 1, 1, 0.5), 2.0, true)

## White disc with a dark rim (tinted per marker by the draw colour).
static func _dot_texture() -> ImageTexture:
	if _dot == null:
		var n := 32
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var d := Vector2(x + 0.5 - n * 0.5, y + 0.5 - n * 0.5).length() / (n * 0.5)
				var a := clampf((1.0 - d) * n * 0.5, 0.0, 1.0)
				var inner := clampf((0.72 - d) * n * 0.5, 0.0, 1.0)
				var v := inner
				img.set_pixel(x, y, Color(v, v, v, maxf(a * 0.75, inner)))
		_dot = ImageTexture.create_from_image(img)
	return _dot
