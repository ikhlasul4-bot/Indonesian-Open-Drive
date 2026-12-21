class_name RoadEventManager
extends Node3D
## Random, region-aware road events placed on roads ahead of the player:
## accident, police checkpoint, road repair, fallen tree, breakdown,
## congestion (macet), flooding (banjir), maintenance crew, emergency vehicle,
## road closure. Each event builds its own props, NPC spots and traffic
## blockers, has a lifetime, and cleans up after itself.

const MAX_ACTIVE := 3
const CHECK_EVERY := 18.0
const TYPES := ["accident", "police_checkpoint", "road_repair", "fallen_tree", "breakdown", "congestion",
	"flooding", "maintenance", "emergency_vehicle", "closure"]
const REGION_WEIGHTS := {
	"city":     {"accident": 3, "police_checkpoint": 2, "road_repair": 2, "congestion": 4, "emergency_vehicle": 2, "closure": 1, "maintenance": 1, "breakdown": 2, "flooding": 2},
	"suburb":   {"accident": 2, "police_checkpoint": 2, "road_repair": 2, "congestion": 2, "emergency_vehicle": 1, "closure": 1, "maintenance": 2, "breakdown": 2, "flooding": 2},
	"highway":  {"accident": 2, "breakdown": 4, "road_repair": 2, "maintenance": 2, "congestion": 2, "emergency_vehicle": 2, "police_checkpoint": 1},
	"village":  {"fallen_tree": 2, "breakdown": 2, "flooding": 3, "road_repair": 1, "maintenance": 2, "police_checkpoint": 1, "congestion": 1, "closure": 1},
	"rice":     {"fallen_tree": 2, "breakdown": 2, "flooding": 3, "road_repair": 2, "maintenance": 2, "accident": 1},
	"mountain": {"fallen_tree": 4, "breakdown": 2, "road_repair": 3, "accident": 1, "maintenance": 1},
}
const LABELS := {
	"accident": ["Accident ahead — slow down", "Ada kecelakaan di depan — pelan-pelan"],
	"police_checkpoint": ["Police checkpoint ahead", "Pemeriksaan polisi di depan"],
	"road_repair": ["Road works ahead", "Ada perbaikan jalan di depan"],
	"fallen_tree": ["Fallen tree blocking the road", "Pohon tumbang menghalangi jalan"],
	"breakdown": ["Broken-down vehicle ahead", "Kendaraan mogok di depan"],
	"congestion": ["Heavy traffic ahead (macet)", "Macet di depan"],
	"flooding": ["Flooded road ahead — drive slowly", "Banjir di depan — pelan-pelan"],
	"maintenance": ["Maintenance crew on the road", "Petugas pemeliharaan jalan"],
	"emergency_vehicle": ["Emergency vehicle approaching — give way", "Kendaraan darurat — beri jalan"],
	"closure": ["Road closed ahead", "Jalan ditutup di depan"],
}

class RoadEvent:
	var type := ""
	var root: Node3D
	var pos := Vector3.ZERO
	var edge := -1
	var life := 240.0
	var blockers: Array = []
	var spots: Array = []
	var warned := false
	var flood_rect := Rect2()
	var flood_y := 0.0
	var max_d := 0.0

var game: Node
var events: Array = []
var _rng := RandomNumberGenerator.new()
var _check_t := 8.0

func _ready() -> void:
	_rng.randomize()

func _traffic() -> TrafficManager:
	for m in game.managers:
		if m is TrafficManager:
			return m
	return null

func _peds() -> PedestrianManager:
	for m in game.managers:
		if m is PedestrianManager:
			return m
	return null

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("events", _pt)

func _process_body(delta: float) -> void:
	if game == null or not WorldEnv.active:
		return
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = CHECK_EVERY * _rng.randf_range(0.7, 1.3)
		if events.size() < MAX_ACTIVE and _rng.randf() < 0.55:
			spawn_random()
	var in_flood := false
	for i in range(events.size() - 1, -1, -1):
		var e: RoadEvent = events[i]
		e.life -= delta
		var d := e.pos.distance_to(pp)
		if not e.warned and d < 320.0:
			e.warned = true
			EventBus.notify.emit(LABELS[e.type][1 if Settings.language == "id" else 0], "warning")
		if e.type == "flooding" and e.flood_rect.has_point(Vector2(pp.x, pp.z)) and pp.y < e.flood_y + 1.0:
			in_flood = true
		if e.life <= 0.0 and d > 250.0 or d > 1200.0:
			_remove(e)
			events.remove_at(i)
	# flood water: drag and reduced traction for the player
	player.water_drag = 1.6 if in_flood else 0.0
	player.traction_multiplier = WorldEnv.traction * (0.7 if in_flood else 1.0)

## Picks a road ahead of the player and spawns an event suited to the region.
func spawn_random(forced_type := "") -> bool:
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	var fwd := player.linear_velocity
	if fwd.length() < 3.0:
		fwd = -player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var probe := pp + fwd * _rng.randf_range(260.0, 520.0)
	var near: Dictionary = game.roads.nearest(probe.x, probe.z, 160.0)
	if near.is_empty():
		return false
	var re: RoadEdge = game.roads.edges[near["edge"]]
	if re.usable_end() - re.usable_start() < 60.0:
		return false
	var point: Vector3 = near["point"]
	if point.distance_to(pp) < 200.0:
		return false
	for e in events:
		if e.pos.distance_to(point) < 300.0:
			return false
	var region: String = game.terrain.region_at(point.x, point.z)
	if re.cls_name in ["highway", "ramp"]:
		region = "highway"
	var type := forced_type
	if type == "":
		var w: Dictionary = REGION_WEIGHTS.get(region, REGION_WEIGHTS["rice"]).duplicate()
		if WorldEnv.wetness < 0.35:
			w.erase("flooding")
		elif w.has("flooding"):
			w["flooding"] *= 2
		if game.weather_manager.target == "thunderstorm" and w.has("fallen_tree"):
			w["fallen_tree"] *= 3
		var total := 0
		for k in w:
			total += w[k]
		if total <= 0:
			return false
		var r := _rng.randi() % total
		for k in w:
			r -= w[k]
			if r < 0:
				type = k
				break
	var s: float = clampf(near["s"], re.usable_start() + 25.0, re.usable_end() - 25.0)
	var e := RoadEvent.new()
	e.type = type
	e.edge = re.id
	e.pos = re.pos_at(s)
	e.life = _rng.randf_range(180.0, 360.0)
	e.root = Node3D.new()
	e.root.name = "Event_" + type
	add_child(e.root)
	_build(e, re, s)
	events.append(e)
	EventBus.road_event_spawned.emit(type, e.pos)
	return true

func _remove(e: RoadEvent) -> void:
	var tm := _traffic()
	if tm:
		for b in e.blockers:
			tm.remove_blocker(b)
	var pm := _peds()
	if pm:
		for s in e.spots:
			pm.extra_spots.erase(s)
	e.root.queue_free()

# ------------------------------------------------------------------ builders
func _frame_at(re: RoadEdge, s: float, dir: int, lat: float) -> Transform3D:
	var t := re.tangent_at(s) * float(dir)
	var p := re.pos_at(s) + RoadEdge.left_of(re.tangent_at(s)) * lat
	return Transform3D(Basis.looking_at(t, Vector3.UP), p)

func _block(e: RoadEvent, re: RoadEdge, s: float, dir: int, lane: int, half_len: float, speed: float, squeeze := true) -> void:
	var tm := _traffic()
	if tm == null or re.lane_count(dir) == 0:
		return
	var ls := tm.lane_s_of(re.id, dir, s)
	e.blockers.append(tm.add_blocker(re.id, dir, lane, ls - half_len, ls + half_len, speed, squeeze))

func _npc(e: RoadEvent, type: String, xf: Transform3D, yaw_off := 0.0) -> void:
	var pm := _peds()
	if pm == null:
		return
	var fwd := -xf.basis.z
	var spot := {"type": type, "pos": xf.origin, "yaw": atan2(-fwd.x, -fwd.z) + yaw_off, "radius": 2.0, "event": true}
	e.spots.append(spot)
	pm.extra_spots.append(spot)

func _static_vehicle(e: RoadEvent, type: String, xf: Transform3D, hazards := true, collide := true) -> CarVisual:
	var v := TrafficFactory.build(type, _rng)
	var body := StaticBody3D.new()
	body.collision_layer = 4
	body.collision_mask = 0
	var spec: Dictionary = TrafficFactory.TYPES[type]
	if collide:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(spec["width"], 1.5, spec["length"])
		cs.shape = bs
		cs.position = Vector3(0, 0.9, 0)
		body.add_child(cs)
	body.add_child(v)
	e.root.add_child(body)
	body.global_transform = xf
	if hazards and v.lamps.has("head"):
		v.set_meta("hazard", true)
		v.set_lamp_state(WorldEnv.night_factor > 0.3, false, false, true, true)
	return v

func _cone(e: RoadEvent, p: Vector3) -> void:
	var rb := RigidBody3D.new()
	rb.mass = 2.0
	rb.collision_layer = 4
	rb.collision_mask = 1 | 2 | 4
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.18
	cyl.height = 0.7
	cs.shape = cyl
	cs.position = Vector3(0, 0.35, 0)
	rb.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _cone_mesh()
	rb.add_child(mi)
	rb.can_sleep = true
	rb.sleeping = true
	e.root.add_child(rb)
	rb.global_position = p + Vector3.UP * 0.02

static var _cone_cache: ArrayMesh
static func _cone_mesh() -> ArrayMesh:
	if _cone_cache:
		return _cone_cache
	var k := MeshKit.new()
	k.add_box(Transform3D(Basis(), Vector3(0, 0.02, 0)), Vector3(0.4, 0.04, 0.4), Color(0.1, 0.1, 0.1))
	k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.36, 0)), 0.17, 0.03, 0.66, 10, Color(1.0, 0.38, 0.05), false)
	k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.42, 0)), 0.115, 0.09, 0.12, 10, Color(0.95, 0.95, 0.95), false)
	_cone_cache = k.commit(null, Mats.vertex_color(0.6, 0.0))
	return _cone_cache

func _barrier(e: RoadEvent, xf: Transform3D, width: float, text := "") -> void:
	var k := MeshKit.new()
	var red := Color(0.85, 0.1, 0.08)
	var white := Color(0.95, 0.95, 0.92)
	for sx in [-1.0, 1.0]:
		k.add_box(Transform3D(Basis(), Vector3(sx * width * 0.5, 0.5, 0)), Vector3(0.08, 1.0, 0.08), Color(0.3, 0.3, 0.3))
		k.add_box(Transform3D(Basis(), Vector3(sx * width * 0.5, 0.03, 0)), Vector3(0.5, 0.06, 0.5), Color(0.2, 0.2, 0.2))
	var stripes := int(width / 0.4)
	for i in stripes:
		var x := -width * 0.5 + (i + 0.5) * width / stripes
		k.add_box(Transform3D(Basis(), Vector3(x, 0.85, 0)), Vector3(width / stripes, 0.22, 0.04), red if i % 2 == 0 else white)
	var body := StaticBody3D.new()
	body.collision_layer = 4
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(width, 1.0, 0.3)
	cs.shape = bs
	cs.position = Vector3(0, 0.5, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.7, 0.0))
	body.add_child(mi)
	e.root.add_child(body)
	body.global_transform = xf
	if text != "":
		var l := Label3D.new()
		l.text = text
		l.font_size = 48
		l.pixel_size = 0.008
		l.modulate = Color(1, 1, 1)
		l.outline_size = 10
		l.outline_modulate = Color(0.6, 0.05, 0.05)
		l.position = Vector3(0, 1.6, 0)
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		body.add_child(l)

func _sign(e: RoadEvent, xf: Transform3D, text: String) -> void:
	# portable warning sign (A-frame) on the shoulder
	var k := MeshKit.new()
	k.add_box(Transform3D(Basis(Vector3.RIGHT, 0.2), Vector3(0, 0.6, 0)), Vector3(0.9, 1.2, 0.04), Color(1.0, 0.78, 0.1))
	k.add_box(Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(0, 0.6, 0.24)), Vector3(0.9, 1.2, 0.04), Color(0.3, 0.3, 0.3))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.7, 0.0))
	e.root.add_child(mi)
	mi.global_transform = xf
	var l := Label3D.new()
	l.text = text
	l.font_size = 36
	l.pixel_size = 0.006
	l.modulate = Color(0.08, 0.08, 0.08)
	l.outline_size = 0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.width = 140
	l.position = Vector3(0, 0.75, -0.14)
	l.rotation = Vector3(0.2, PI, 0)
	mi.add_child(l)

func _build(e: RoadEvent, re: RoadEdge, s: float) -> void:
	var dir := 1 if re.lane_count(1) > 0 else -1
	var outer := re.lane_count(dir) - 1
	var lane_off := absf(re.lane_offset(dir, outer))
	var side := float(dir)          # +1: left of a->b is the dir=+1 carriageway
	var warn_s := clampf(s - 70.0 * dir, re.usable_start(), re.usable_end())
	var warn_xf := _frame_at(re, warn_s, dir, side * (re.half_paved + 0.8))
	match e.type:
		"accident":
			# two cars at odd angles in the outer lane, police officer, cones
			var xf1 := _frame_at(re, s, dir, side * lane_off).rotated_local(Vector3.UP, 0.5)
			var xf2 := _frame_at(re, s + 6.0 * dir, dir, side * (lane_off - 0.6)).rotated_local(Vector3.UP, -0.9)
			_static_vehicle(e, "car", xf1)
			_static_vehicle(e, ["car", "pickup", "motorcycle"][_rng.randi() % 3], xf2)
			if _rng.randf() < 0.6:
				_static_vehicle(e, "police", _frame_at(re, s - 14.0 * dir, dir, side * (re.half_paved - 0.6)))
			for i in 5:
				_cone(e, re.pos_at(s - (10.0 - i * 2.2) * dir) + RoadEdge.left_of(re.tangent_at(s)) * side * (lane_off - 1.6 + i * 0.3))
			_npc(e, "police", _frame_at(re, s - 9.0 * dir, dir, side * (lane_off - 2.2)), PI)
			_npc(e, "customer", _frame_at(re, s + 3.0 * dir, dir, side * (re.half_paved + 1.0)))
			_sign(e, warn_xf, "HATI-HATI\nKECELAKAAN")
			_block(e, re, s, dir, outer, 12.0, 0.0)
			_block(e, re, s, dir, -1, 50.0, 6.0)
			_block(e, re, s, -dir, -1, 40.0, 7.0)   # rubber-necking on the other side
		"police_checkpoint":
			_static_vehicle(e, "police", _frame_at(re, s + 8.0 * dir, dir, side * (re.half_paved + 1.2)), false)
			var tent := _frame_at(re, s, dir, side * (re.half_paved + 3.0))
			_tent(e, tent)
			for i in 6:
				_cone(e, re.pos_at(s - (12.0 - i * 3.0) * dir) + RoadEdge.left_of(re.tangent_at(s)) * side * (lane_off * 0.2))
			_npc(e, "police", _frame_at(re, s, dir, side * (lane_off * 0.2 + 1.0)), PI)
			_npc(e, "police", _frame_at(re, s + 4.0 * dir, dir, side * (re.half_paved + 0.5)), PI * 0.5)
			_sign(e, warn_xf, "PEMERIKSAAN\nKENDARAAN")
			_block(e, re, s, dir, -1, 25.0, 4.0)
		"road_repair":
			var xf := _frame_at(re, s, dir, side * lane_off)
			_barrier(e, _frame_at(re, s - 10.0 * dir, dir, side * lane_off), re.lane_width * 0.9, "PERBAIKAN JALAN")
			_machine(e, xf)
			for i in 6:
				_cone(e, re.pos_at(s - 8.0 * dir + i * 4.0 * dir) + RoadEdge.left_of(re.tangent_at(s)) * side * (lane_off - re.lane_width * 0.55))
			_npc(e, "worker", _frame_at(re, s + 4.0 * dir, dir, side * lane_off))
			_npc(e, "worker", _frame_at(re, s + 9.0 * dir, dir, side * (lane_off + 0.5)), 1.0)
			_npc(e, "worker", _frame_at(re, s - 14.0 * dir, dir, side * (re.half_paved + 0.5)), PI)
			_sign(e, warn_xf, "AWAS ADA\nPERBAIKAN\nJALAN")
			_block(e, re, s, dir, outer if re.lane_count(dir) > 1 else -1, 14.0, 0.0)
		"fallen_tree":
			var t := re.tangent_at(s)
			var l := RoadEdge.left_of(t)
			var base := re.pos_at(s) + l * side * (re.half_total + 2.0)
			var tip := re.pos_at(s + 2.0) - l * side * (re.half_paved * 0.2)
			_log(e, base, tip)
			_npc(e, "farmer", _frame_at(re, s + 3.0 * dir, dir, side * (lane_off + 0.6)))
			_npc(e, "walker_local", _frame_at(re, s - 4.0 * dir, dir, side * (re.half_paved + 1.0)))
			_sign(e, warn_xf, "HATI-HATI\nPOHON TUMBANG")
			_block(e, re, s, dir, -1, 6.0, 0.0)
			if re.lane_count(-dir) > 0 and re.lanes_fwd + re.lanes_back <= 2:
				_block(e, re, s, -dir, -1, 25.0, 3.0)
		"breakdown":
			var xf := _frame_at(re, s, dir, side * (re.half_paved - 0.4))
			var v := _static_vehicle(e, ["car", "angkot", "box_truck", "truck", "pickup"][_rng.randi() % 5], xf)
			_triangle(e, re.pos_at(s - 12.0 * dir) + RoadEdge.left_of(re.tangent_at(s)) * side * (re.half_paved - 1.0))
			_npc(e, "mechanic", _frame_at(re, s - 2.5 * dir, dir, side * (re.half_paved + 0.6)), PI)
			_block(e, re, s, dir, outer, 10.0, 5.0)
			if v:
				pass
		"congestion":
			_block(e, re, s, dir, -1, 120.0, 3.5)
			_block(e, re, s, -dir, -1, 60.0, 6.0)
			e.life *= 0.6
		"flooding":
			var t := re.tangent_at(s)
			var l := RoadEdge.left_of(t)
			var p := re.pos_at(s)
			var len := 34.0
			var wid := re.half_total * 2.0 + 10.0
			var k := MeshKit.new()
			var a0 := p - t * len * 0.5 - l * wid * 0.5 + Vector3.UP * 0.18
			var a1 := p + t * len * 0.5 - l * wid * 0.5 + Vector3.UP * 0.18
			var a2 := p + t * len * 0.5 + l * wid * 0.5 + Vector3.UP * 0.18
			var a3 := p - t * len * 0.5 + l * wid * 0.5 + Vector3.UP * 0.18
			k.add_quad_n(a0, a1, a2, a3, Vector3.UP, Color(1, 1, 1))
			var mi := MeshInstance3D.new()
			mi.mesh = k.commit(null, Mats.flood_water())
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			e.root.add_child(mi)
			var mn := Vector2(minf(minf(a0.x, a1.x), minf(a2.x, a3.x)), minf(minf(a0.z, a1.z), minf(a2.z, a3.z)))
			var mx := Vector2(maxf(maxf(a0.x, a1.x), maxf(a2.x, a3.x)), maxf(maxf(a0.z, a1.z), maxf(a2.z, a3.z)))
			e.flood_rect = Rect2(mn, mx - mn)
			e.flood_y = p.y
			_sign(e, warn_xf, "AWAS\nBANJIR")
			_npc(e, "walker_local", _frame_at(re, s + 6.0 * dir, dir, side * (re.half_paved + 1.5)))
			_block(e, re, s, dir, -1, 25.0, 3.0)
			_block(e, re, s, -dir, -1, 25.0, 3.0)
		"maintenance":
			# grass cutting / line painting crew on the shoulder, slow zone
			for i in 3:
				_npc(e, "worker", _frame_at(re, s + i * 9.0 * dir, dir, side * (re.half_paved + 0.8)), _rng.randf() * TAU)
			for i in 4:
				_cone(e, re.pos_at(s - 6.0 * dir + i * 8.0 * dir) + RoadEdge.left_of(re.tangent_at(s)) * side * (re.half_paved - 0.4))
			_static_vehicle(e, "pickup", _frame_at(re, s + 30.0 * dir, dir, side * (re.half_paved + 0.2)))
			_sign(e, warn_xf, "PEMELIHARAAN\nJALAN")
			_block(e, re, s, dir, -1, 40.0, 8.0)
		"emergency_vehicle":
			var tm := _traffic()
			if tm:
				tm.spawn_emergency_behind(game.player)
			e.life = 40.0
		"closure":
			var w := re.half_paved * 2.0
			_barrier(e, _frame_at(re, s, dir, 0.0), w * 0.95, "JALAN DITUTUP")
			_barrier(e, _frame_at(re, s + 3.0 * dir, -dir, 0.0), w * 0.95, "JALAN DITUTUP")
			_npc(e, "police", _frame_at(re, s - 3.0 * dir, dir, side * (re.half_paved + 0.5)), PI)
			_sign(e, warn_xf, "JALAN DITUTUP\nGUNAKAN JALUR LAIN")
			for d in [dir, -dir]:
				var tm := _traffic()
				if tm and re.lane_count(d) > 0:
					var ls := tm.lane_s_of(re.id, d, s)
					var b := tm.add_blocker(re.id, d, -1, ls - 6.0, ls + 6.0, 0.0, false)
					b["uturn"] = true
					e.blockers.append(b)
			e.life *= 0.7

func _tent(e: RoadEvent, xf: Transform3D) -> void:
	var k := MeshKit.new()
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			k.add_box(Transform3D(Basis(), Vector3(sx * 1.4, 1.1, sz * 1.4)), Vector3(0.06, 2.2, 0.06), Color(0.6, 0.6, 0.6))
	k.add_hip_roof(Vector3(0, 2.2, 0), 3.2, 3.2, 0.6, 0.0, Color(0.9, 0.9, 0.9), 0.0, 0.1)
	k.add_box(Transform3D(Basis(), Vector3(0, 0.4, 0)), Vector3(1.6, 0.05, 0.7), Color(0.5, 0.35, 0.2))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.8, 0.0))
	e.root.add_child(mi)
	mi.global_transform = xf

func _machine(e: RoadEvent, xf: Transform3D) -> void:
	# compact road roller
	var k := MeshKit.new()
	var yellow := Color(0.95, 0.72, 0.08)
	k.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 0.55, -1.1)), 0.55, 0.55, 1.5, 16, Color(0.35, 0.35, 0.36), true)
	k.add_box(Transform3D(Basis(), Vector3(0, 0.9, 0.5)), Vector3(1.4, 0.8, 1.8), yellow)
	k.add_box(Transform3D(Basis(), Vector3(0, 1.75, 0.6)), Vector3(1.2, 0.08, 1.2), yellow)
	for sx in [-1.0, 1.0]:
		k.add_box(Transform3D(Basis(), Vector3(sx * 0.55, 1.35, 0.6)), Vector3(0.06, 0.8, 0.06), Color(0.2, 0.2, 0.2))
		k.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(sx * 0.6, 0.45, 1.2)), 0.45, 0.45, 0.3, 12, Color(0.08, 0.08, 0.08), true)
	var body := StaticBody3D.new()
	body.collision_layer = 4
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.6, 1.4, 3.4)
	cs.shape = bs
	cs.position = Vector3(0, 0.7, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.6, 0.2))
	body.add_child(mi)
	e.root.add_child(body)
	body.global_transform = xf

func _log(e: RoadEvent, base: Vector3, tip: Vector3) -> void:
	var k := MeshKit.new()
	k.add_cylinder_between(base + Vector3.UP * 0.35, tip + Vector3.UP * 0.25, 0.38, 0.2, 10, Color(0.36, 0.27, 0.18), true)
	# leafy crown at the tip
	var dir := (tip - base).normalized()
	for i in 6:
		var c := tip + dir * (1.0 + i * 0.6) + Vector3(sin(i * 2.1), 0.6 + 0.3 * cos(i * 1.3), cos(i * 2.1)) * 1.2
		k.add_sphere(c, Vector3(1.4, 0.9, 1.4), 4, 7, Color(0.2, 0.38, 0.12))
	var body := StaticBody3D.new()
	body.collision_layer = 4
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.38
	cap.height = base.distance_to(tip) + 0.76
	cs.shape = cap
	body.add_child(cs)
	e.root.add_child(body)
	var mid := (base + tip) * 0.5 + Vector3.UP * 0.3
	body.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5), mid)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.9, 0.0))
	e.root.add_child(mi)

func _triangle(e: RoadEvent, p: Vector3) -> void:
	var k := MeshKit.new()
	var red := Color(0.9, 0.1, 0.08)
	k.add_beam(Vector3(-0.3, 0.05, 0), Vector3(0.3, 0.05, 0), 0.05, 0.05, red)
	k.add_beam(Vector3(-0.3, 0.05, 0), Vector3(0, 0.55, 0), 0.05, 0.05, red)
	k.add_beam(Vector3(0.3, 0.05, 0), Vector3(0, 0.55, 0), 0.05, 0.05, red)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.5, 0.0))
	e.root.add_child(mi)
	mi.global_position = p

func debug_line() -> String:
	var t := []
	for e in events:
		t.append("%s@%.0fm" % [e.type, e.pos.distance_to(game.player.global_position)])
	return "[events] " + ", ".join(t)

## Marker list for the minimap.
func markers() -> Array:
	var out := []
	for e in events:
		out.append({"pos": e.pos, "color": Color(1.0, 0.55, 0.1)})
	return out
