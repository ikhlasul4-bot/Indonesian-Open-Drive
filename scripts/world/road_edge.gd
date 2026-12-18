class_name RoadEdge
extends RefCounted
## One road between two graph nodes, sampled as a 3D polyline (~4 m spacing).
## Lateral convention: `left(s)` is to the left of travel a->b. Lanes for a->b
## sit on the left half (Indonesia drives on the left).

var id := 0
var a := 0
var b := 0
var cls_name := ""
var cls: Dictionary = {}
var pts := PackedVector3Array()
var cum := PackedFloat32Array()
var length := 0.0
var trim_a := 0.0
var trim_b := 0.0
var lanes_fwd := 1
var lanes_back := 1
var lane_width := 3.2
var median := 0.0
var shoulder := 0.5
var sidewalk := 0.0
var half_paved := 3.5        # centre to outer edge of paved shoulder
var half_total := 3.5        # including sidewalks
var speed_ms := 13.0
var region := "rice"
var traffic_weight := 0.5

func setup_class(name: String, c: Dictionary) -> void:
	cls_name = name
	cls = c
	lanes_fwd = int(c.get("lanes_fwd", 1))
	lanes_back = int(c.get("lanes_back", 1))
	lane_width = float(c.get("lane_width", 3.2))
	median = float(c.get("median", 0.0))
	shoulder = float(c.get("shoulder", 0.5))
	sidewalk = float(c.get("sidewalk", 0.0))
	var lanes_half := maxi(lanes_fwd, lanes_back)
	half_paved = median * 0.5 + lane_width * lanes_half + shoulder
	half_total = half_paved + sidewalk
	speed_ms = float(c.get("speed", 50)) / 3.6
	traffic_weight = float(c.get("traffic", 0.5))

func compute_cum() -> void:
	cum.resize(pts.size())
	var acc := 0.0
	cum[0] = 0.0
	for i in range(1, pts.size()):
		var d := Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
		acc += d
		cum[i] = acc
	length = acc

## Index of the segment containing distance s.
func seg_at(s: float) -> int:
	var lo := 0
	var hi := cum.size() - 1
	if s <= 0.0:
		return 0
	if s >= length:
		return hi - 1
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	return lo

func pos_at(s: float) -> Vector3:
	var i := seg_at(s)
	var seg_len := cum[i + 1] - cum[i]
	var t := 0.0 if seg_len <= 0.0001 else (s - cum[i]) / seg_len
	return pts[i].lerp(pts[i + 1], clampf(t, 0.0, 1.0))

func tangent_at(s: float) -> Vector3:
	var i := seg_at(s)
	var t := pts[i + 1] - pts[i]
	if t.length_squared() < 1e-8:
		return Vector3.FORWARD
	return t.normalized()

## Smoothed tangent (averaged over neighbouring segments) for nicer geometry.
func tangent_smooth(i: int) -> Vector3:
	var i0 := maxi(i - 1, 0)
	var i1 := mini(i + 1, pts.size() - 1)
	var t := pts[i1] - pts[i0]
	t.y = 0.0
	if t.length_squared() < 1e-8:
		return Vector3.FORWARD
	return t.normalized()

static func left_of(t: Vector3) -> Vector3:
	return Vector3(t.z, 0.0, -t.x).normalized()

## Lateral offset (metres, + = left of a->b) of a lane centre.
## dir = +1 travelling a->b, -1 travelling b->a. lane 0 is next to the centre.
func lane_offset(dir: int, lane: int) -> float:
	var off := median * 0.5 + lane_width * (lane + 0.5)
	return off if dir > 0 else -off

func lane_count(dir: int) -> int:
	return lanes_fwd if dir > 0 else lanes_back

## Position on a lane at distance s measured along a->b.
func lane_pos(s: float, offset: float) -> Vector3:
	var p := pos_at(s)
	return p + left_of(tangent_at(s)) * offset

func usable_start() -> float:
	return trim_a

func usable_end() -> float:
	return length - trim_b

func other(node: int) -> int:
	return b if node == a else a

# ------------------------------------------------------------------ stations
## Trimmed geometry stations used for meshes: distance, centre point, left vector.
var st_s := PackedFloat32Array()
var st_p := PackedVector3Array()
var st_left := PackedVector3Array()

func compute_stations() -> void:
	st_s.clear()
	st_p.clear()
	st_left.clear()
	var s0 := trim_a
	var s1 := length - trim_b
	if s1 - s0 < 0.5:
		return
	st_s.append(s0)
	for i in cum.size():
		if cum[i] > s0 + 0.3 and cum[i] < s1 - 0.3:
			st_s.append(cum[i])
	st_s.append(s1)
	for s in st_s:
		st_p.append(pos_at(s))
	for k in st_s.size():
		var k0 := maxi(k - 1, 0)
		var k1 := mini(k + 1, st_s.size() - 1)
		var t := st_p[k1] - st_p[k0]
		t.y = 0.0
		if t.length_squared() < 1e-8:
			t = tangent_at(st_s[k])
		st_left.append(left_of(t.normalized()))

## Lane lines for the road shader: [[metres from left edge, type], ...]
func marking_lines() -> Array:
	var out := []
	var hp := half_paved
	var lw := lane_width
	var m := median * 0.5
	var edge_t := int(cls.get("edge_line", 2))
	for dir in [1, -1]:
		var n := lane_count(dir)
		var sgn := float(dir)
		if edge_t > 0:
			out.append([hp - sgn * (m + lw * n), edge_t])
		for k in range(1, n):
			out.append([hp - sgn * (m + lw * k), 1])
		if median >= 1.0:
			out.append([hp - sgn * m, 3 if cls_name == "highway" else 2])
	if median < 1.0 and int(cls.get("center_line", 1)) == 1:
		var t := 1
		if bool(cls.get("center_solid", false)):
			t = 2
		elif lanes_fwd + lanes_back >= 4:
			t = 4
		out.append([hp, t])
	return out
