class_name RoadNetwork
extends RefCounted
## Road graph built from data/world/world_layout.json.
## Provides geometry (sampled polylines with elevation), spatial queries used
## by terrain/streaming/traffic, and junction topology for the traffic AI.

const SAMPLE_STEP := 4.0
const CELL := 32.0

var classes: Dictionary = {}
var edges: Array[RoadEdge] = []
var node_ids: PackedStringArray = PackedStringArray()
var node_pos: PackedVector3Array = PackedVector3Array()
var node_edges: Array = []           # node -> Array[int] edge ids
var node_radius: PackedFloat32Array = PackedFloat32Array()
var node_signal: Array[bool] = []
var node_toll: Array[bool] = []
var node_region: PackedStringArray = PackedStringArray()
var _id_to_index: Dictionary = {}
var _hash: Dictionary = {}           # Vector2i -> PackedInt32Array (edge << 16 | seg)
var _max_reach := 40.0

func build(layout: Dictionary, road_classes: Dictionary, terrain: Terrain) -> void:
	classes = road_classes
	for n in layout["nodes"]:
		var idx := node_ids.size()
		_id_to_index[n["id"]] = idx
		node_ids.append(n["id"])
		var x := float(n["x"])
		var z := float(n["z"])
		var h := 0.0
		for o in [Vector2.ZERO, Vector2(12, 0), Vector2(-12, 0), Vector2(0, 12), Vector2(0, -12)]:
			h += terrain.natural_height(x + o.x, z + o.y)
		h = maxf(h / 5.0, terrain.sea_level + 1.8)
		node_pos.append(Vector3(x, h, z))
		node_edges.append([])
		node_radius.append(0.0)
		node_signal.append(bool(n.get("signal", false)))
		node_toll.append(bool(n.get("toll", false)))
		node_region.append(str(n.get("region", "rice")))
	for e in layout["edges"]:
		var re := RoadEdge.new()
		re.id = edges.size()
		re.a = _id_to_index[e["a"]]
		re.b = _id_to_index[e["b"]]
		var cname: String = e["cls"]
		re.setup_class(cname, classes.get(cname, classes["rural"]))
		re.region = node_region[re.a]
		var ctrl: Array[Vector2] = [Vector2(node_pos[re.a].x, node_pos[re.a].z)]
		for p in e["pts"]:
			ctrl.append(Vector2(p[0], p[1]))
		ctrl.append(Vector2(node_pos[re.b].x, node_pos[re.b].z))
		_sample_edge(re, ctrl, terrain)
		edges.append(re)
		node_edges[re.a].append(re.id)
		if re.b != re.a:
			node_edges[re.b].append(re.id)
		else:
			node_edges[re.b].append(re.id)
	# Junction radius (where edges are trimmed and a junction patch is drawn)
	for n in node_pos.size():
		var list: Array = node_edges[n]
		if list.size() >= 3 or node_signal[n]:
			var r := 0.0
			for eid in list:
				r = maxf(r, edges[eid].half_total)
			node_radius[n] = r + 1.5
		elif list.size() == 2:
			node_radius[n] = 0.0
	for re in edges:
		re.trim_a = node_radius[re.a]
		re.trim_b = node_radius[re.b]
		re.compute_stations()
	_build_hash()

func _sample_edge(re: RoadEdge, ctrl: Array[Vector2], terrain: Terrain) -> void:
	var pts2 := PackedVector2Array()
	if ctrl.size() == 2:
		var d := ctrl[0].distance_to(ctrl[1])
		var n := maxi(1, ceili(d / SAMPLE_STEP))
		for i in n + 1:
			pts2.append(ctrl[0].lerp(ctrl[1], float(i) / n))
	else:
		# Centripetal Catmull-Rom through the control points.
		var ext: Array[Vector2] = [ctrl[0] * 2.0 - ctrl[1]]
		ext.append_array(ctrl)
		ext.append(ctrl[-1] * 2.0 - ctrl[-2])
		for i in range(1, ext.size() - 2):
			var p0 := ext[i - 1]
			var p1 := ext[i]
			var p2 := ext[i + 1]
			var p3 := ext[i + 2]
			var seg_len := p1.distance_to(p2)
			var n := maxi(1, ceili(seg_len / SAMPLE_STEP))
			for k in n:
				pts2.append(_catmull(p0, p1, p2, p3, float(k) / n))
		pts2.append(ctrl[-1])
	# Raw terrain heights along the road
	var raw := PackedFloat32Array()
	raw.resize(pts2.size())
	for i in pts2.size():
		raw[i] = terrain.natural_height(pts2[i].x, pts2[i].y)
	# Smooth with a distance window
	var window := float(re.cls.get("smooth", 80.0))
	var half_n := maxi(1, int(window / SAMPLE_STEP / 2.0))
	var sm := PackedFloat32Array()
	sm.resize(raw.size())
	for i in raw.size():
		var acc := 0.0
		var wsum := 0.0
		for k in range(maxi(0, i - half_n), mini(raw.size(), i + half_n + 1)):
			var w := 1.0 - absf(k - i) / float(half_n + 1)
			acc += raw[k] * w
			wsum += w
		sm[i] = acc / wsum
	# Pin ends to node heights
	var ha := node_pos[re.a].y
	var hb := node_pos[re.b].y
	var da := ha - sm[0]
	var db := hb - sm[sm.size() - 1]
	re.pts.resize(pts2.size())
	var total := 0.0
	var cum := PackedFloat32Array([0.0])
	for i in range(1, pts2.size()):
		total += pts2[i].distance_to(pts2[i - 1])
		cum.append(total)
	for i in pts2.size():
		var t := cum[i] / maxf(total, 0.001)
		var y := sm[i] + lerpf(da, db, t)
		y = maxf(y, terrain.sea_level + 1.6)
		re.pts[i] = Vector3(pts2[i].x, y, pts2[i].y)
	re.compute_cum()

static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var a := 0.5
	var t0 := 0.0
	var t1 := t0 + pow(maxf(p0.distance_to(p1), 0.01), a)
	var t2 := t1 + pow(maxf(p1.distance_to(p2), 0.01), a)
	var t3 := t2 + pow(maxf(p2.distance_to(p3), 0.01), a)
	var tt := lerpf(t1, t2, t)
	var a1 := p0 * ((t1 - tt) / (t1 - t0)) + p1 * ((tt - t0) / (t1 - t0))
	var a2 := p1 * ((t2 - tt) / (t2 - t1)) + p2 * ((tt - t1) / (t2 - t1))
	var a3 := p2 * ((t3 - tt) / (t3 - t2)) + p3 * ((tt - t2) / (t3 - t2))
	var b1 := a1 * ((t2 - tt) / (t2 - t0)) + a2 * ((tt - t0) / (t2 - t0))
	var b2 := a2 * ((t3 - tt) / (t3 - t1)) + a3 * ((tt - t1) / (t3 - t1))
	return b1 * ((t2 - tt) / (t2 - t1)) + b2 * ((tt - t1) / (t2 - t1))

func _build_hash() -> void:
	var tmp := {}
	for re in edges:
		var reach := re.half_total + float(re.cls.get("blend", 15.0)) + 2.0
		_max_reach = maxf(_max_reach, reach)
		for i in re.pts.size() - 1:
			var p0 := re.pts[i]
			var p1 := re.pts[i + 1]
			var x0 := floori((minf(p0.x, p1.x) - reach) / CELL)
			var x1 := floori((maxf(p0.x, p1.x) + reach) / CELL)
			var z0 := floori((minf(p0.z, p1.z) - reach) / CELL)
			var z1 := floori((maxf(p0.z, p1.z) + reach) / CELL)
			var packed := (re.id << 16) | i
			for cx in range(x0, x1 + 1):
				for cz in range(z0, z1 + 1):
					var key := Vector2i(cx, cz)
					if not tmp.has(key):
						tmp[key] = []
					tmp[key].append(packed)
	for key in tmp:
		_hash[key] = PackedInt32Array(tmp[key])

## Influence of the nearest road on the terrain at (x, z):
## returns Vector3(road_height, weight 0..1, distance beyond paved/sidewalk edge).
func road_influence(x: float, z: float) -> Vector3:
	var key := Vector2i(floori(x / CELL), floori(z / CELL))
	if not _hash.has(key):
		return Vector3(0, 0, 1e9)
	var list: PackedInt32Array = _hash[key]
	var best_ed := 1e9
	var best_h := 0.0
	var best_blend := 1.0
	for packed in list:
		var re: RoadEdge = edges[packed >> 16]
		var i := packed & 0xffff
		var p0 := re.pts[i]
		var p1 := re.pts[i + 1]
		var dx := p1.x - p0.x
		var dz := p1.z - p0.z
		var l2 := dx * dx + dz * dz
		var t := 0.0
		if l2 > 1e-6:
			t = clampf(((x - p0.x) * dx + (z - p0.z) * dz) / l2, 0.0, 1.0)
		var px := p0.x + dx * t
		var pz := p0.z + dz * t
		var d := sqrt((x - px) * (x - px) + (z - pz) * (z - pz))
		var ed := d - re.half_total
		if ed < best_ed:
			best_ed = ed
			best_h = lerpf(p0.y, p1.y, t)
			best_blend = float(re.cls.get("blend", 15.0))
	if best_ed > best_blend:
		return Vector3(best_h, 0.0, best_ed)
	var w := 1.0
	if best_ed > 0.6:
		var f := clampf((best_ed - 0.6) / best_blend, 0.0, 1.0)
		w = 1.0 - f * f * (3.0 - 2.0 * f)
	return Vector3(best_h, w, maxf(best_ed, 0.0))

## Nearest point on any road centreline within max_d. Returns {} if none.
func nearest(x: float, z: float, max_d := 60.0) -> Dictionary:
	var best := {}
	var best_d := max_d
	var r := ceili(max_d / CELL)
	var cx := floori(x / CELL)
	var cz := floori(z / CELL)
	var seen := {}
	for ix in range(cx - r, cx + r + 1):
		for iz in range(cz - r, cz + r + 1):
			var key := Vector2i(ix, iz)
			if not _hash.has(key):
				continue
			for packed in _hash[key]:
				if seen.has(packed):
					continue
				seen[packed] = true
				var re: RoadEdge = edges[packed >> 16]
				var i: int = packed & 0xffff
				var p0 := re.pts[i]
				var p1 := re.pts[i + 1]
				var seg := Vector2(p1.x - p0.x, p1.z - p0.z)
				var l2 := seg.length_squared()
				var t := 0.0
				if l2 > 1e-6:
					t = clampf(Vector2(x - p0.x, z - p0.z).dot(seg) / l2, 0.0, 1.0)
				var pp := p0.lerp(p1, t)
				var d := Vector2(x - pp.x, z - pp.z).length()
				if d < best_d:
					best_d = d
					var tang := Vector3(seg.x, 0, seg.y).normalized()
					var lat := Vector2(x - pp.x, z - pp.z).dot(Vector2(tang.z, -tang.x))
					best = {"edge": re.id, "seg": i, "t": t, "dist": d, "point": pp,
						"s": re.cum[i] + sqrt(l2) * t, "lateral": lat, "tangent": tang}
	return best

## Pose on the nearest proper lane (for spawning / resetting the player).
func nearest_lane_pose(pos: Vector3, max_d := 400.0) -> Dictionary:
	var n := nearest(pos.x, pos.z, max_d)
	if n.is_empty():
		return {}
	var re: RoadEdge = edges[n["edge"]]
	var dir := 1 if n["lateral"] >= 0.0 else -1
	if re.lane_count(dir) == 0:
		dir = -dir
	var s: float = clampf(n["s"], re.usable_start() + 2.0, re.usable_end() - 2.0)
	var lane := re.lane_count(dir) - 1
	var p := re.lane_pos(s, re.lane_offset(dir, lane))
	var t := re.tangent_at(s) * float(dir)
	return {"position": p, "yaw": atan2(-t.x, -t.z), "edge": re.id, "dir": dir, "s": s}

func node_index(id: String) -> int:
	return _id_to_index.get(id, -1)

func edges_in_rect(r: Rect2) -> Array:
	var out := {}
	var x0 := floori(r.position.x / CELL)
	var x1 := floori(r.end.x / CELL)
	var z0 := floori(r.position.y / CELL)
	var z1 := floori(r.end.y / CELL)
	for ix in range(x0, x1 + 1):
		for iz in range(z0, z1 + 1):
			var key := Vector2i(ix, iz)
			if _hash.has(key):
				for packed in _hash[key]:
					out[packed >> 16] = true
	return out.keys()

## Distance from (x,z) to the nearest road's outer edge (sidewalk included).
func clearance(x: float, z: float) -> float:
	var inf := road_influence(x, z)
	return inf.z
