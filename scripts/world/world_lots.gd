class_name WorldLots
extends RefCounted
## Deterministic placement of every building lot and hand-placed POI.
## Generated once at world load (time-sliced for the loading screen) and then
## read-only, so chunk jobs on worker threads can query it safely.

const OCC_CELL := 3.0
const CHUNK := 256.0

var terrain: Terrain
var roads: RoadNetwork
var by_chunk: Dictionary = {}       # Vector2i -> Array[Dictionary]
var pois_by_chunk: Dictionary = {}  # Vector2i -> Array[Dictionary]
var pois: Array = []
var occupancy: Dictionary = {}      # Vector2i -> true
var total_lots := 0

var _edge_i := 0
var _side := 1
var _s := 0.0
var _poi_done := false
var _rng := RandomNumberGenerator.new()

func _init(t: Terrain, r: RoadNetwork) -> void:
	terrain = t
	roads = r

func progress() -> float:
	return float(_edge_i) / maxf(1.0, roads.edges.size())

## Runs until the time budget is used. Returns true when finished.
func generate_step(budget_usec: int) -> bool:
	var t0 := Time.get_ticks_usec()
	if not _poi_done:
		_place_pois()
		_poi_done = true
		_reset_edge()
	while _edge_i < roads.edges.size():
		if Time.get_ticks_usec() - t0 > budget_usec:
			return false
		_step_edge()
	return true

func generate_all() -> void:
	while not generate_step(1_000_000_000):
		pass

static func chunk_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))

func is_occupied(x: float, z: float) -> bool:
	return occupancy.has(Vector2i(floori(x / OCC_CELL), floori(z / OCC_CELL)))

# ------------------------------------------------------------------ POIs
const POI_SIZE := {
	"gas_station": Vector2(32, 26), "rest_area": Vector2(96, 64), "mosque": Vector2(20, 20), "mall": Vector2(84, 56),
	"school": Vector2(44, 18), "market": Vector2(38, 28), "viewpoint": Vector2(18, 12), "warung_kopi": Vector2(9, 7),
	"beach_huts": Vector2(34, 10), "workshop": Vector2(14, 11), "toll_plaza": Vector2(60, 40),
}

func _place_pois() -> void:
	for p in terrain.layout.get("pois", []):
		var type: String = p["type"]
		var poi = p.duplicate()
		var size: Vector2 = POI_SIZE.get(type, Vector2(20, 20)) * float(p.get("size", 1.0))
		if type == "toll_plaza":
			var n := roads.node_index(p["node"])
			if n < 0:
				continue
			var np := roads.node_pos[n]
			var eid: int = roads.node_edges[n][0]
			var re: RoadEdge = roads.edges[eid]
			var s := 0.0 if re.a == n else re.length
			var t := re.tangent_at(clampf(s, 1.0, re.length - 1.0))
			poi["pos"] = np
			poi["yaw"] = atan2(-t.x, -t.z)
			poi["w"] = size.x
			poi["d"] = size.y
			poi["no_occupy"] = true
		elif type in ["viewpoint", "beach_huts"]:
			var x := float(p["x"])
			var z := float(p["z"])
			poi["pos"] = Vector3(x, terrain.height(x, z), z)
			poi["yaw"] = float(p.get("yaw", 0.0))
			poi["w"] = size.x
			poi["d"] = size.y
		else:
			# Snap beside the nearest road, facing it.
			var x := float(p["x"])
			var z := float(p["z"])
			var near := roads.nearest(x, z, 160.0)
			if near.is_empty():
				continue
			var re: RoadEdge = roads.edges[near["edge"]]
			var side := 1.0 if float(near["lateral"]) >= 0.0 else -1.0
			var t: Vector3 = near["tangent"]
			var l := RoadEdge.left_of(t)
			var c: Vector3 = (near["point"] as Vector3) + l * side * (re.half_total + 2.0 + size.y * 0.5)
			var front := -l * side
			poi["pos"] = Vector3(c.x, _base_height(c, size, atan2(-front.x, -front.z)), c.z)
			poi["yaw"] = atan2(-front.x, -front.z)
			poi["w"] = size.x
			poi["d"] = size.y
		poi["seed"] = hash(type + str(poi["pos"]))
		pois.append(poi)
		var ck := chunk_of(poi["pos"])
		if not pois_by_chunk.has(ck):
			pois_by_chunk[ck] = []
		pois_by_chunk[ck].append(poi)
		if not poi.get("no_occupy", false):
			_mark(poi["pos"], poi["yaw"], poi["w"] + 4.0, poi["d"] + 4.0)

# ------------------------------------------------------------------ lots
func _reset_edge() -> void:
	_side = 1
	if _edge_i < roads.edges.size():
		var re: RoadEdge = roads.edges[_edge_i]
		_s = re.trim_a + 8.0
		_rng.seed = 9001 + _edge_i * 31

func _advance() -> void:
	if _side == 1:
		_side = -1
		var re: RoadEdge = roads.edges[_edge_i]
		_s = re.trim_a + 8.0
		_rng.seed = 7001 + _edge_i * 17
	else:
		_edge_i += 1
		_reset_edge()

func _step_edge() -> void:
	var re: RoadEdge = roads.edges[_edge_i]
	if re.cls_name in ["highway", "ramp"] or _s > re.length - re.trim_b - 8.0:
		_advance()
		return
	var p := re.pos_at(_s)
	var region := terrain.region_at(p.x, p.z)
	var spec := _choose(region, re)
	if spec.is_empty():
		_s += 22.0 + _rng.randf() * 14.0
		return
	var w: float = spec["w"]
	var d: float = spec["d"]
	var s_mid := _s + w * 0.5
	if s_mid > re.length - re.trim_b - 6.0:
		_advance()
		return
	var c := re.pos_at(s_mid)
	var t := re.tangent_at(s_mid)
	var l := RoadEdge.left_of(t)
	var setback: float = spec.get("setback", 2.0)
	var center := c + l * float(_side) * (re.half_total + setback + d * 0.5)
	var front := -l * float(_side)
	var yaw := atan2(-front.x, -front.z)
	if _valid(center, yaw, w, d, region):
		var lot := spec.duplicate()
		lot["pos"] = Vector3(center.x, _base_height(center, Vector2(w, d), yaw), center.z)
		lot["yaw"] = yaw
		lot["seed"] = _rng.randi()
		lot["region"] = region
		_mark(center, yaw, w, d)
		var ck := chunk_of(lot["pos"])
		if not by_chunk.has(ck):
			by_chunk[ck] = []
		by_chunk[ck].append(lot)
		total_lots += 1
	_s += w + float(spec.get("gap", 2.0))

func _choose(region: String, re: RoadEdge) -> Dictionary:
	var r := _rng.randf()
	match region:
		"city":
			if re.cls_name == "urban_arterial":
				if r < 0.22: return {"type": "office", "w": _rng.randf_range(24, 34), "d": _rng.randf_range(22, 30), "floors": _rng.randi_range(8, 22), "setback": 3.0, "gap": 6.0}
				if r < 0.38: return {"type": "apartment", "w": _rng.randf_range(30, 40), "d": _rng.randf_range(15, 19), "floors": _rng.randi_range(10, 24), "setback": 3.0, "gap": 8.0}
				return {"type": "ruko", "w": 5.5, "d": 14.0, "floors": _rng.randi_range(2, 4), "setback": 0.6, "gap": 0.0 if _rng.randf() < 0.85 else 5.0}
			if r < 0.72: return {"type": "ruko", "w": _rng.randf_range(4.8, 6.0), "d": 13.0, "floors": _rng.randi_range(2, 3), "setback": 0.6, "gap": 0.0 if _rng.randf() < 0.8 else 4.0}
			if r < 0.82: return {"type": "apartment", "w": _rng.randf_range(26, 34), "d": 15.0, "floors": _rng.randi_range(8, 16), "setback": 2.5, "gap": 6.0}
			if r < 0.9: return {"type": "office", "w": _rng.randf_range(18, 24), "d": _rng.randf_range(16, 22), "floors": _rng.randi_range(6, 12), "setback": 3.0, "gap": 6.0}
			if r < 0.95: return {"type": "warung", "w": 5.0, "d": 4.0, "setback": 1.0, "gap": 2.0}
			return {}
		"suburb":
			if r < 0.72: return {"type": "house_modern", "w": _rng.randf_range(9, 11), "d": _rng.randf_range(11, 13), "setback": 2.0, "gap": 1.0}
			if r < 0.8: return {"type": "minimarket", "w": 13.0, "d": 14.0, "setback": 6.0, "gap": 3.0}
			if r < 0.88: return {"type": "warung", "w": 5.0, "d": 4.0, "setback": 1.5, "gap": 3.0}
			if r < 0.95: return {"type": "ruko", "w": 5.5, "d": 12.0, "floors": 2, "setback": 1.0, "gap": 0.0}
			return {}
		"village":
			if r < 0.5: return {"type": "rumah", "w": _rng.randf_range(7, 9), "d": _rng.randf_range(8, 10), "setback": _rng.randf_range(3, 5), "gap": _rng.randf_range(2, 6)}
			if r < 0.62: return {"type": "rumah_bata", "w": _rng.randf_range(6, 8), "d": _rng.randf_range(7, 9), "setback": _rng.randf_range(3, 5), "gap": _rng.randf_range(2, 5)}
			if r < 0.78: return {"type": "warung", "w": _rng.randf_range(4.5, 6), "d": 4.0, "setback": 2.0, "gap": 3.0}
			if r < 0.83: return {"type": "joglo", "w": 10.0, "d": 9.0, "setback": 5.0, "gap": 5.0}
			if r < 0.87: return {"type": "pos_ronda", "w": 3.0, "d": 3.0, "setback": 1.5, "gap": 4.0}
			return {}
		"mountain":
			var near_village := terrain.village_weight(re.pos_at(_s).x, re.pos_at(_s).z) > 0.2
			if near_village:
				if r < 0.5: return {"type": "wooden", "w": _rng.randf_range(6, 8), "d": _rng.randf_range(6, 8), "setback": 3.0, "gap": _rng.randf_range(3, 8)}
				if r < 0.7: return {"type": "rumah", "w": 7.0, "d": 8.0, "setback": 4.0, "gap": 5.0}
				if r < 0.85: return {"type": "warung", "w": 5.0, "d": 4.0, "setback": 2.0, "gap": 4.0}
				return {}
			if r < 0.04: return {"type": "warung", "w": 5.0, "d": 4.0, "setback": 2.0, "gap": 3.0}
			if r < 0.07: return {"type": "wooden", "w": 6.0, "d": 6.0, "setback": 4.0, "gap": 3.0}
			return {}
		_:
			if r < 0.1: return {"type": "rumah", "w": _rng.randf_range(7, 9), "d": _rng.randf_range(8, 10), "setback": _rng.randf_range(4, 8), "gap": 6.0}
			if r < 0.14: return {"type": "warung", "w": 5.0, "d": 4.0, "setback": 2.5, "gap": 4.0}
			if r < 0.16: return {"type": "rumah_bata", "w": 7.0, "d": 8.0, "setback": 5.0, "gap": 4.0}
			return {}

func _corners(c: Vector3, yaw: float, w: float, d: float) -> Array:
	var b := Basis(Vector3.UP, yaw)
	return [c + b * Vector3(-w * 0.5, 0, -d * 0.5), c + b * Vector3(w * 0.5, 0, -d * 0.5),
		c + b * Vector3(w * 0.5, 0, d * 0.5), c + b * Vector3(-w * 0.5, 0, d * 0.5)]

func _valid(c: Vector3, yaw: float, w: float, d: float, region: String) -> bool:
	var pts := _corners(c, yaw, w, d)
	pts.append(c)
	var hmin := 1e9
	var hmax := -1e9
	for p in pts:
		var inf := roads.road_influence(p.x, p.z)
		if inf.z < 0.4:
			return false
		var nh := terrain.natural_height(p.x, p.z)
		if nh < terrain.sea_level + 1.4:
			return false
		hmin = minf(hmin, nh)
		hmax = maxf(hmax, nh)
	if hmax - hmin > (5.0 if region == "mountain" else 3.0):
		return false
	var b := Basis(Vector3.UP, yaw)
	var x := -w * 0.5
	while x <= w * 0.5:
		var z := -d * 0.5
		while z <= d * 0.5:
			var q := c + b * Vector3(x, 0, z)
			if is_occupied(q.x, q.z):
				return false
			z += 2.0
		x += 2.0
	return true

func _mark(c: Vector3, yaw: float, w: float, d: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	var x := -w * 0.5
	while x <= w * 0.5 + 0.01:
		var z := -d * 0.5
		while z <= d * 0.5 + 0.01:
			var q := c + b * Vector3(x, 0, z)
			occupancy[Vector2i(floori(q.x / OCC_CELL), floori(q.z / OCC_CELL))] = true
			z += 1.5
		x += 1.5

func _base_height(c: Vector3, size: Vector2, yaw: float) -> float:
	var h := 0.0
	var pts := _corners(c, yaw, size.x * 0.9, size.y * 0.9)
	pts.append(c)
	for p in pts:
		h += terrain.height(p.x, p.z)
	return h / pts.size()
