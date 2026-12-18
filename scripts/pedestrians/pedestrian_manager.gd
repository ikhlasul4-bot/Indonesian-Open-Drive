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
		var n := _acquire("walker")
		n.mode = "walk"
		n.path = path
		n.path_dir = 1 if _rng.randf() < 0.5 else -1
		n.path_i = 1 if n.path_dir > 0 else 0
		n.speed = _rng.randf_range(1.0, 1.6)
		# small lateral spread so walkers don't share one line
		var side := (path[1] - path[0]).normalized().cross(Vector3.UP) * _rng.randf_range(-0.6, 0.6)
		n.global_position = p + side
		n.dodge = side
		_active.append(n)
		walkers += 1

func _spawn_at_spot(s: Dictionary, sid: String) -> void:
	var role: String = ROLE_FOR_SPOT[s["type"]]
	var n := _acquire(role)
	n.spot = s
	_used_spots[sid] = n
	var p: Vector3 = s["pos"]
	n.global_position = p
	n.rotation = Vector3(0, float(s.get("yaw", 0.0)), 0)
	match s["type"]:
		"sit":
			n.mode = "sit"
		"farmer":
			n.mode = "bend"
		"parking_attendant", "police":
			n.mode = "wave"
		"walker_local":
			n.mode = "walk"
			var yaw := float(s.get("yaw", 0.0))
			var dirv := Vector3(-sin(yaw), 0, -cos(yaw))
			n.path = PackedVector3Array([p - dirv * float(s.get("radius", 20.0)), p + dirv * float(s.get("radius", 20.0))])
			n.path_dir = 1
			n.path_i = 1
			n.speed = _rng.randf_range(0.9, 1.3)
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
		if approach > 0.7:
			var away := pv.normalized().cross(Vector3.UP)
			if away.dot(-to_car) < 0.0:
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
			n.mode = "walk" if n.path.size() >= 2 else ("idle" if prev == "startled" else prev)
		return
	match n.mode:
		"walk", "cross":
			_walk(n, dt)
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
	var target := n.path[n.path_i] + (n.dodge if n.mode == "walk" else Vector3.ZERO)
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
	var from := p - across * w
	var to := p + across * w
	if n.global_position.distance_to(to) < n.global_position.distance_to(from):
		var tmp := from
		from = to
		to = tmp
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
	return "[peds] active=%d cap=%d spots_loaded=%d modes=%s" % [_active.size(), max_npcs(), nspots, str(modes)]
