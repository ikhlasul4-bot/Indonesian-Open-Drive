class_name PedestrianManager
extends Node3D
## Brings activity spots from loaded chunks to life near the player:
## sidewalk walkers, vendors and customers at warungs, people sitting at
## pos ronda / benches, farmers bending over paddies, fuel attendants,
## mechanics, tourists at viewpoints, village walkers on road shoulders.
## Pedestrians cross at zebra crossings (traffic stops for them) and jump
## aside when the player drives at them. Distance-based update rates,
## pooled NPC nodes.

const ACTIVE_RADIUS := 110.0
const RELEASE_RADIUS := 135.0
const ROLE_FOR_SPOT := {
	"vendor": "vendor", "shopkeeper": "vendor", "customer": "customer", "sit": "sit", "farmer": "farmer",
	"attendant": "attendant", "parking_attendant": "attendant", "mechanic": "mechanic", "tourist": "tourist",
	"walker_local": "walker", "crossing": "walker", "police": "police", "worker": "worker",
}

var game: Node
var _spots: Dictionary = {}       # chunk -> Array[Dictionary]
var _paths: Dictionary = {}       # chunk -> Array[PackedVector3Array]
var _active: Array[Npc] = []
var _pool: Dictionary = {}        # role -> Array[Npc]
var _used_spots: Dictionary = {}  # spot id -> Npc
var _rng := RandomNumberGenerator.new()
var _scan_t := 0.0
var _frame := 0
var extra_spots: Array = []       # added by road events (police, workers)

func _ready() -> void:
	_rng.randomize()

func on_chunk_loaded(c: Vector2i, lod: int, data: ChunkData) -> void:
	if lod == 0:
		_spots[c] = data.spots
		_paths[c] = data.walk_paths
	else:
		_spots.erase(c)
		_paths.erase(c)

func on_chunk_unloaded(c: Vector2i) -> void:
	_spots.erase(c)
	_paths.erase(c)

func max_npcs() -> int:
	var n := 34.0 * float(Settings.gfx("ped_scale"))
	if Settings.is_constrained_device():
		n *= 0.7
	return int(n)

func _spot_id(s: Dictionary) -> String:
	var p: Vector3 = s["pos"]
	return "%s_%d_%d" % [s["type"], int(p.x * 4.0), int(p.z * 4.0)]

func _acquire(role: String) -> Npc:
	var list: Array = _pool.get(role, [])
	var n: Npc
	if not list.is_empty():
		n = list.pop_back()
		n.visible = true
	else:
		n = HumanFactory.build(role, _rng)
		add_child(n)
	n.startle_t = 0.0
	n.dodge = Vector3.ZERO
	n.spread = Vector3.ZERO
	n.home = Vector3.INF
	n.path = PackedVector3Array()
	n.mode = "idle"
	n.timer = 0.0
	return n

func _release(n: Npc) -> void:
	if n.blocker != null:
		_traffic_unblock(n)
	n.visible = false
	if not _pool.has(n.role):
		_pool[n.role] = []
	_pool[n.role].append(n)
	if not n.spot.is_empty():
		_used_spots.erase(_spot_id(n.spot))
	n.spot = {}

# ------------------------------------------------------------------ road safety
## How far `p` lies inside the paved carriageway of the nearest road, in metres
## (negative = outside, on the verge / sidewalk). `out` receives the unit
## vector pointing from the road centre towards `p` (the way off the road).
func road_depth(p: Vector3, out: Array = []) -> float:
	var net: RoadNetwork = WorldEnv.road_network
	if net == null:
		return -100.0
	var near: Dictionary = net.nearest(p.x, p.z, 30.0)
	if near.is_empty():
		return -100.0
	var re: RoadEdge = net.edges[near["edge"]]
	var lat: float = near["lateral"]
	var tang: Vector3 = near["tangent"]
	var side := Vector3(tang.z, 0.0, -tang.x) * (1.0 if lat >= 0.0 else -1.0)
	out.clear()
	out.append(side)
	return re.half_paved - absf(lat)

## Moves a point that ended up on the carriageway to just past its edge.
## Returns Vector3.INF when that is not possible (e.g. inside a junction).
func _off_road(p: Vector3, margin := 0.8) -> Vector3:
	var out: Array = []
	var depth := road_depth(p, out)
	if depth <= -margin:
		return p
	var q: Vector3 = p + (out[0] as Vector3) * (depth + margin)
	if road_depth(q) > -margin * 0.5:
		return Vector3.INF
	if WorldEnv.terrain:
		q.y = maxf(p.y, WorldEnv.terrain.height(q.x, q.z))
	return q

# ------------------------------------------------------------------ scanning
func _scan(pp: Vector3) -> void:
	# release far NPCs
	for i in range(_active.size() - 1, -1, -1):
		var n := _active[i]
		if n.global_position.distance_to(pp) > RELEASE_RADIUS:
			_release(n)
			_active.remove_at(i)
	var cap := max_npcs()
	if _active.size() >= cap:
		return
	# candidate spots by distance
	var cand: Array = []
	var center := ChunkManager.coord_of(pp)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var ck := center + Vector2i(dx, dz)
			for s in _spots.get(ck, []):
				var d: float = (s["pos"] as Vector3).distance_to(pp)
				if d < ACTIVE_RADIUS and ROLE_FOR_SPOT.has(s["type"]):
					cand.append([d, s])
	for s in extra_spots:
		var d: float = (s["pos"] as Vector3).distance_to(pp)
		if d < ACTIVE_RADIUS * 1.5:
			cand.append([d * 0.5, s])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	for entry in cand:
		if _active.size() >= cap:
			break
		var s: Dictionary = entry[1]
		var sid := _spot_id(s)
		if _used_spots.has(sid):
			continue
		_spawn_at_spot(s, sid)
	# sidewalk walkers (about a third of the budget)
	var walkers := 0
	for n in _active:
		if n.mode == "walk" and n.spot.is_empty():
			walkers += 1
	var want_walkers := int(cap * 0.35)
	var tries := 0
	while walkers < want_walkers and _active.size() < cap and tries < 8:
		tries += 1
		var ck := center + Vector2i(_rng.randi_range(-1, 1), _rng.randi_range(-1, 1))
		var paths: Array = _paths.get(ck, [])
		if paths.is_empty():
			continue
		var path: PackedVector3Array = paths[_rng.randi() % paths.size()]
		if path.size() < 2:
			continue
		var t := _rng.randf()
		var p := path[0].lerp(path[1], t)
		var d := p.distance_to(pp)
		if d > ACTIVE_RADIUS or d < 25.0:
			continue
		# small lateral spread so walkers don't share one line
		var side := (path[1] - path[0]).normalized().cross(Vector3.UP) * _rng.randf_range(-0.4, 0.4)
		# never start (or walk to) a point on the carriageway, e.g. where a
		# sidewalk segment runs into a junction
		if road_depth(p + side) > -0.3 or road_depth(path[0] + side) > -0.3 or road_depth(path[1] + side) > -0.3:
			continue
		var n := _acquire("walker")
		n.mode = "walk"
		n.path = path
		n.path_dir = 1 if _rng.randf() < 0.5 else -1
		n.path_i = 1 if n.path_dir > 0 else 0
		n.speed = _rng.randf_range(1.0, 1.6)
		n.global_position = p + side
		n.spread = side
		_active.append(n)
		walkers += 1

## Where a person stands while waiting at a zebra crossing: on the kerb at
## one end of it (the crossing spot itself is the middle of the road).
func _crossing_end(s: Dictionary, near: Vector3) -> Vector3:
	var p: Vector3 = s["pos"]
	var yaw := float(s.get("yaw", 0.0))
	var across := Vector3(-sin(yaw), 0, -cos(yaw))
	var w := float(s.get("radius", 6.0)) + 1.3
	var a := p - across * w
	var b := p + across * w
	var e := a if a.distance_to(near) <= b.distance_to(near) else b
	if WorldEnv.terrain:
		e.y = maxf(p.y, WorldEnv.terrain.height(e.x, e.z)) + 0.15
	return e

func _spawn_at_spot(s: Dictionary, sid: String) -> void:
	var role: String = ROLE_FOR_SPOT[s["type"]]
	var p: Vector3 = s["pos"]
	var yaw := float(s.get("yaw", 0.0))
	if s["type"] == "crossing":
		p = _crossing_end(s, p + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)))
		yaw += PI * 0.5 if _rng.randf() < 0.5 else -PI * 0.5
	elif not s.get("event", false):
		# Spots from lots / POIs that ended up on a carriageway (lot frontage
		# overlapping a road) are moved to the roadside, or skipped.
		var q := _off_road(p)
		if q == Vector3.INF:
			_used_spots[sid] = null
			return
		p = q
	var n := _acquire(role)
	n.spot = s
	n.home = p
	_used_spots[sid] = n
	n.global_position = p
	n.rotation = Vector3(0, yaw, 0)
	match s["type"]:
		"sit":
			n.mode = "sit"
		"farmer":
			n.mode = "bend"
		"parking_attendant", "police":
			n.mode = "wave"
		"walker_local":
			var dirv := Vector3(-sin(yaw), 0, -cos(yaw))
			var r := float(s.get("radius", 20.0))
			var a := p - dirv * r
			var b := p + dirv * r
			if s.get("event", false) or (road_depth(a) <= -0.3 and road_depth(b) <= -0.3):
				n.mode = "walk"
				n.path = PackedVector3Array([a, b])
				n.path_dir = 1
				n.path_i = 1
				n.speed = _rng.randf_range(0.9, 1.3)
			else:
				n.mode = "idle"
		"crossing":
			n.mode = "idle"
			n.timer = _rng.randf_range(4.0, 14.0)
		"worker":
			n.mode = "bend" if _rng.randf() < 0.5 else "idle"
		_:
			n.mode = "idle"
	_active.append(n)

# ------------------------------------------------------------------ update
func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("peds", _pt)

func _process_body(delta: float) -> void:
	if game == null or not WorldEnv.active or game.player == null:
		return
	_frame += 1
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	var pv := player.linear_velocity
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.6
		_scan(pp)
	var cam := get_viewport().get_camera_3d()
	var cp := cam.global_position if cam else pp
	for i in _active.size():
		var n := _active[i]
		var d := n.global_position.distance_to(cp)
		# distance-based update rate
		if d > 60.0 and (_frame + i) % 3 != 0:
			continue
		var dt := delta if d <= 60.0 else delta * 3.0
		_behave(n, dt, pp, pv)

func _behave(n: Npc, dt: float, pp: Vector3, pv: Vector3) -> void:
	var to_car := pp - n.global_position
	to_car.y = 0.0
	var dist := to_car.length()
	# Dodge a car coming at us.
	if n.mode in ["walk", "idle", "cross", "wave"] and dist < 9.0 and pv.length() > 3.0:
		var approach := -to_car.normalized().dot(pv.normalized())
		if approach > 0.7 and n.startle_t <= 0.0:
			var away := pv.normalized().cross(Vector3.UP)
			if away.dot(-to_car) < 0.0:
				away = -away
			# jump aside, but not into the carriageway (unless already crossing it)
			if n.mode != "cross" and road_depth(n.global_position + away * 3.0) > -0.3:
				away = -away
			n.dodge = away * 2.2
			n.startle_t = 1.4
	if n.startle_t > 0.0:
		n.startle_t -= dt
		var prev := n.mode
		n.mode = "startled"
		n.global_position += n.dodge * dt * 1.6
		n.pose(dt, 0.0)
		n.look_at(n.global_position + to_car.normalized() * Vector3(1, 0, 1) + Vector3(0.001, 0, 0), Vector3.UP)
		if n.startle_t <= 0.0:
			n.dodge = Vector3.ZERO
			if prev == "cross" or (n.spot.is_empty() and n.path.size() >= 2):
				n.mode = "walk" if prev != "cross" else "cross"
			else:
				_return_home(n)
		return
	match n.mode:
		"walk", "cross":
			_walk(n, dt)
		"return":
			_walk_home(n, dt)
		"idle":
			if n.spot.is_empty() and n.path.size() >= 2:
				n.timer -= dt
				if n.timer <= 0.0:
					n.mode = "walk"
			if n.spot.get("type", "") == "crossing":
				n.timer -= dt
				if n.timer <= 0.0:
					_start_crossing(n)
			n.pose(dt, 0.0)
			# vendors and attendants turn to face a nearby stopped car
			if dist < 12.0 and pv.length() < 1.0 and n.role in ["vendor", "attendant"]:
				n.rotation.y = lerp_angle(n.rotation.y, atan2(-to_car.x, -to_car.z) + PI, dt * 2.0)
		_:
			n.pose(dt, 0.0)

func _walk(n: Npc, dt: float) -> void:
	if n.path.size() < 2:
		n.mode = "idle"
		return
	var target := n.path[n.path_i] + (n.spread if n.mode == "walk" else Vector3.ZERO)
	var to := target - n.global_position
	to.y = 0.0
	if to.length() < 0.4:
		if n.mode == "cross":
			_finish_crossing(n)
			return
		n.path_dir = -n.path_dir
		n.path_i = clampi(n.path_i + n.path_dir, 0, n.path.size() - 1)
		if n.spot.is_empty() and _rng.randf() < 0.3:
			n.mode = "idle"   # pause to chat / look at a shop
			n.timer = 3.0
		return
	var step := to.normalized() * n.speed * dt
	var np := n.global_position + step
	# follow the ground: path points carry sidewalk height, interpolate
	var a := n.path[0]
	var b := n.path[n.path.size() - 1]
	var ab := b - a
	var t := clampf((np - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
	np.y = lerpf(a.y, b.y, t)
	if n.mode == "walk" and WorldEnv.terrain and n.spot.get("type", "") == "walker_local":
		np.y = WorldEnv.terrain.height(np.x, np.z)
	n.global_position = np
	n.rotation.y = lerp_angle(n.rotation.y, atan2(-to.x, -to.z), clampf(dt * 6.0, 0.0, 1.0))
	n.pose(dt, n.speed)

# ------------------------------------------------------------------ zebra crossings
func _start_crossing(n: Npc) -> void:
	var s := n.spot
	var p: Vector3 = s["pos"]
	var yaw := float(s.get("yaw", 0.0))
	var across := Vector3(-sin(yaw), 0, -cos(yaw))
	var w := float(s.get("radius", 6.0))
	# don't step out right in front of the player
	var pp: Vector3 = game.player.global_position
	if pp.distance_to(p) < 30.0 and game.player.speed_kmh() > 15.0:
		n.timer = 3.0
		return
	var from := _crossing_end(s, n.global_position)
	var to := _crossing_end(s, p * 2.0 - from)
	n.global_position = from
	n.path = PackedVector3Array([from, to])
	n.path_i = 1
	n.path_dir = 1
	n.speed = 1.3
	n.mode = "cross"
	_traffic_block(n, p)

func _finish_crossing(n: Npc) -> void:
	_traffic_unblock(n)
	n.mode = "idle"
	n.timer = _rng.randf_range(10.0, 25.0)
	n.path = PackedVector3Array()
	n.home = n.global_position

## After jumping aside, walk back to where this person belongs.
func _return_home(n: Npc) -> void:
	if n.home == Vector3.INF or n.global_position.distance_to(n.home) < 0.5:
		n.mode = _spot_mode(n)
		return
	n.mode = "return"
	n.speed = 1.2

func _walk_home(n: Npc, dt: float) -> void:
	var to := n.home - n.global_position
	to.y = 0.0
	if to.length() < 0.3:
		n.global_position = n.home
		n.mode = _spot_mode(n)
		if not n.spot.is_empty():
			n.rotation.y = float(n.spot.get("yaw", n.rotation.y))
		return
	var np := n.global_position + to.normalized() * minf(n.speed * dt, to.length())
	np.y = lerpf(n.global_position.y, n.home.y, clampf(dt * 4.0, 0.0, 1.0))
	n.global_position = np
	n.rotation.y = lerp_angle(n.rotation.y, atan2(-to.x, -to.z), clampf(dt * 6.0, 0.0, 1.0))
	n.pose(dt, n.speed)

## The resting behaviour that belongs to a person's spot.
func _spot_mode(n: Npc) -> String:
	match n.spot.get("type", ""):
		"sit":
			return "sit"
		"farmer":
			return "bend"
		"parking_attendant", "police":
			return "wave"
		"walker_local":
			return "walk" if n.path.size() >= 2 else "idle"
	return "idle"

func _traffic():
	for m in game.managers:
		if m is TrafficManager:
			return m
	return null

func _traffic_block(n: Npc, p: Vector3) -> void:
	var tm = _traffic()
	if tm == null:
		return
	var near: Dictionary = WorldEnv.road_network.nearest(p.x, p.z, 20.0)
	if near.is_empty():
		return
	var eid: int = near["edge"]
	var es: float = near["s"]
	var list := []
	for dir in [1, -1]:
		var ls: float = tm.lane_s_of(eid, dir, es)
		list.append(tm.add_blocker(eid, dir, -1, ls - 4.0, ls + 4.0, 0.0, false))
	n.blocker = list

func _traffic_unblock(n: Npc) -> void:
	var tm = _traffic()
	if tm and n.blocker is Array:
		for b in n.blocker:
			tm.remove_blocker(b)
	n.blocker = null

func debug_line() -> String:
	var modes := {}
	for n in _active:
		modes[n.mode] = modes.get(n.mode, 0) + 1
	var nspots := 0
	for k in _spots:
		nspots += _spots[k].size()
	return "[peds] active=%d cap=%d spots_loaded=%d modes=%s on_road=%d" % [_active.size(), max_npcs(), nspots, str(modes), count_on_road()]

## People standing or walking on a carriageway where they should not be
## (zebra crossings in progress and road-event crews excluded). Test hook.
func count_on_road(verbose := false) -> int:
	var bad := 0
	if verbose:
		# raw spot data before the spawn-time corrections, by type
		var raw := {}
		for k in _spots:
			for sp in _spots[k]:
				if road_depth(sp["pos"]) > 0.15:
					raw[sp["type"]] = raw.get(sp["type"], 0) + 1
		print("[onroad] raw spots on the carriageway: ", raw)
	for n in _active:
		if n.mode == "cross" or (n.mode == "startled" and n.blocker != null) or n.spot.get("event", false):
			continue
		var d := road_depth(n.global_position)
		if d > 0.15:
			bad += 1
			if verbose:
				print("[onroad] %s mode=%s spot=%s depth=%.2f at %s" % [n.role, n.mode, n.spot.get("type", "-"), d, n.global_position])
	return bad
