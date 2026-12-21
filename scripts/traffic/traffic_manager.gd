class_name TrafficManager
extends Node3D
## Ambient traffic on the road graph (left-hand traffic).
## - Kinematic vehicles follow lane centre lines; car-following uses the
##   Intelligent Driver Model (safe gaps, smooth queues).
## - Traffic lights, unsignalled-junction reservation, toll gate slow-down.
## - Lane changes / overtaking on multi-lane roads with indicators.
## - Reacts to the player (brakes, gives way to horn), emergency vehicles
##   (pull over), road events (blocked lanes / speed limits).
## - Spawns ahead/behind the player by region density, despawns far away and
##   recycles visuals through a per-type pool.

const SPAWN_MIN := 110.0
const SPAWN_MAX := 360.0
const DESPAWN := 430.0
const REGION_DENSITY := {"city": 1.0, "suburb": 0.8, "highway": 0.75, "village": 0.5, "rice": 0.42, "mountain": 0.35}
const REGION_MIX := {
	"city":     {"motorcycle": 34, "car": 34, "angkot": 10, "bus": 4, "box_truck": 6, "pickup": 6, "police": 2, "ambulance": 1},
	"suburb":   {"motorcycle": 32, "car": 34, "angkot": 12, "pickup": 10, "box_truck": 7, "bus": 2, "police": 1, "ambulance": 1},
	"highway":  {"car": 46, "bus": 12, "truck": 16, "box_truck": 14, "pickup": 8, "police": 2, "ambulance": 1},
	"village":  {"motorcycle": 46, "pickup": 18, "car": 18, "angkot": 12, "box_truck": 5},
	"rice":     {"motorcycle": 40, "pickup": 20, "car": 22, "angkot": 10, "box_truck": 6, "truck": 2},
	"mountain": {"car": 40, "pickup": 24, "motorcycle": 18, "truck": 8, "bus": 6, "box_truck": 4},
}

class TCar:
	var type := "car"
	var visual: CarVisual
	var body: AnimatableBody3D
	var length := 4.2
	var width := 1.7
	var edge := 0
	var dir := 1
	var lane := 0
	var s := 0.0               # distance travelled along the lane (0 at lane start in travel direction)
	var v := 0.0
	var v0 := 13.0             # desired speed
	var accel := 2.0
	var lat := 0.0             # extra lateral offset (lane change blending, pulling over)
	var lat_target := 0.0
	var lane_from := -1
	var lc_t := 0.0
	var next_edge := -1
	var next_dir := 1
	var next_lane := 0
	var in_junction := false
	var jp0 := Vector3.ZERO
	var jp1 := Vector3.ZERO
	var jp2 := Vector3.ZERO
	var jlen := 1.0
	var js := 0.0
	var node := -1             # node being approached / crossed
	var indicator := 0
	var braking := false
	var spin := 0.0
	var hit_t := 0.0           # stopped after a collision
	var yield_t := 0.0         # giving way to the player's horn / emergency vehicle
	var stop_t := 0.0          # angkot pick-up stop
	var wait_t := 0.0          # time spent stopped behind a blocker
	var personality := 1.0
	var emergency := false
	var siren: AudioStreamPlayer3D
	var lod_skip := 0
	var pos := Vector3.ZERO
	var fwd := Vector3.FORWARD

var game: Node
var roads: RoadNetwork
var signals: TrafficSignals
var cars: Array = []
var blockers: Array = []          # [{edge, dir, lane (-1 all), s0, s1, speed (m/s, 0 = blocked), id}]
var _pool: Dictionary = {}        # type -> Array[TCar]
var _lanes: Dictionary = {}       # Vector3i(edge, dir, lane) -> Array[TCar] sorted by s
var _reserved: Dictionary = {}    # node -> {car: TCar, from: edge}
var _rng := RandomNumberGenerator.new()
var _spawn_t := 0.0
var _target := 0
var _frame := 0

func _ready() -> void:
	_rng.randomize()
	roads = WorldEnv.road_network
	signals = TrafficSignals.new()
	signals.name = "Signals"
	add_child(signals)
	signals.setup(roads)
	if game and game.player:
		game.player.crashed.connect(func(_i): on_player_crash(game.player.global_position))

func target_count() -> int:
	var base := 30.0 * float(Settings.gfx("traffic_scale"))
	if Settings.is_constrained_device():
		base *= 0.7
	var region: String = game.current_region if game else "rice"
	return int(round(base * REGION_DENSITY.get(region, 0.5)))

# ------------------------------------------------------------------ spawning
func _spawn_tick() -> void:
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	# despawn far cars
	for i in range(cars.size() - 1, -1, -1):
		var c: TCar = cars[i]
		if c.pos.distance_to(pp) > DESPAWN:
			_release(c)
			cars.remove_at(i)
	_target = target_count()
	var tries := 0
	while cars.size() < _target and tries < 6:
		tries += 1
		_try_spawn(pp, player.linear_velocity)

func _try_spawn(pp: Vector3, pv: Vector3) -> void:
	var r := SPAWN_MAX
	var ids: Array = roads.edges_in_rect(Rect2(pp.x - r, pp.z - r, r * 2.0, r * 2.0))
	if ids.is_empty():
		return
	var eid: int = ids[_rng.randi() % ids.size()]
	var re: RoadEdge = roads.edges[eid]
	if re.cls.get("traffic", 0.5) <= 0.0:
		return
	if _rng.randf() > float(re.cls.get("traffic", 0.5)) + 0.3:
		return
	var dir := 1 if _rng.randf() < 0.5 else -1
	if re.lane_count(dir) == 0:
		dir = -dir
	var nl := re.lane_count(dir)
	if nl == 0:
		return
	var lane := _rng.randi() % nl
	var span := re.usable_end() - re.usable_start()
	if span < 20.0:
		return
	var s := _rng.randf_range(4.0, span - 4.0)
	var p := _lane_point(re, dir, lane, s, 0.0)
	var d := p.distance_to(pp)
	if d < SPAWN_MIN or d > SPAWN_MAX:
		return
	# prefer not to pop in right in front of a fast-moving player's view
	if pv.length() > 8.0 and (p - pp).normalized().dot(pv.normalized()) > 0.6 and d < 200.0:
		return
	# keep spacing
	var key := Vector3i(eid, dir, lane)
	for o: TCar in _lanes.get(key, []):
		if absf(o.s - s) < 18.0:
			return
	var region := re.region
	if game.terrain:
		region = game.terrain.region_at(p.x, p.z)
	if re.cls_name == "highway" or re.cls_name == "ramp":
		region = "highway"
	var type := _pick_type(region, re)
	var c := _acquire(type)
	c.edge = eid
	c.dir = dir
	c.lane = lane
	c.s = s
	c.lat = 0.0
	c.lat_target = 0.0
	c.in_junction = false
	c.next_edge = -1
	c.hit_t = 0.0
	c.yield_t = 0.0
	c.stop_t = 0.0
	c.wait_t = 0.0
	c.lane_from = -1
	c.personality = _rng.randf_range(0.85, 1.12)
	c.v0 = re.speed_ms * TrafficFactory.TYPES[type]["speed"] * c.personality
	if type == "motorcycle":
		c.v0 *= 1.05
	c.v = c.v0 * 0.8
	_choose_next(c)
	cars.append(c)
	_place(c, 0.0)

func _pick_type(region: String, re: RoadEdge) -> String:
	var mix: Dictionary = REGION_MIX.get(region, REGION_MIX["rice"])
	var total := 0
	for k in mix:
		total += mix[k]
	var r := _rng.randi() % total
	for k in mix:
		r -= mix[k]
		if r < 0:
			# keep buses/trucks off tiny lanes
			if (k == "bus" or k == "truck") and re.lane_width < 3.0:
				return "car"
			return k
	return "car"

func _acquire(type: String) -> TCar:
	var list: Array = _pool.get(type, [])
	var c: TCar
	if not list.is_empty():
		c = list.pop_back()
		c.visual.visible = true
		c.body.process_mode = Node.PROCESS_MODE_INHERIT
		c.body.get_child(0).disabled = false
	else:
		c = TCar.new()
		c.type = type
		c.visual = TrafficFactory.build(type, _rng)
		var spec: Dictionary = TrafficFactory.TYPES[type]
		c.length = spec["length"]
		c.width = spec["width"]
		c.accel = spec["accel"]
		c.body = AnimatableBody3D.new()
		c.body.sync_to_physics = false
		c.body.collision_layer = 4
		c.body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var h := 1.5 if type != "bus" and type != "truck" and type != "box_truck" else 3.0
		if type == "motorcycle":
			h = 1.6
		bs.size = Vector3(c.width, h, c.length)
		cs.shape = bs
		cs.position = Vector3(0, h * 0.5 + 0.15, 0)
		c.body.add_child(cs)
		c.body.add_child(c.visual)
		add_child(c.body)
		c.emergency = type == "ambulance" or (type == "police" and _rng.randf() < 0.3)
		if c.emergency:
			c.siren = AudioStreamPlayer3D.new()
			c.siren.stream = AudioManager.get_stream("res://assets/audio/sfx/siren_%s.wav" % ("ambulance" if type == "ambulance" else "police"), true)
			c.siren.bus = "SFX"
			c.siren.unit_size = 12.0
			c.siren.max_distance = 400.0
			c.siren.volume_db = -4.0
			c.body.add_child(c.siren)
	if c.siren:
		c.siren.play()
	return c

func _release(c: TCar) -> void:
	_unreserve(c)
	c.visual.visible = false
	c.body.get_child(0).disabled = true
	c.body.process_mode = Node.PROCESS_MODE_DISABLED
	c.body.global_position = Vector3(0, -500, 0)
	if c.siren:
		c.siren.stop()
	if not _pool.has(c.type):
		_pool[c.type] = []
	_pool[c.type].append(c)

func clear_all() -> void:
	for c: TCar in cars:
		_release(c)
	cars.clear()

# ------------------------------------------------------------------ geometry
## Lane length in travel direction for car on (edge, dir).
func _lane_len(re: RoadEdge) -> float:
	return maxf(re.usable_end() - re.usable_start(), 0.5)

func _edge_s(re: RoadEdge, dir: int, s: float) -> float:
	return re.usable_start() + s if dir > 0 else re.usable_end() - s

func _lane_point(re: RoadEdge, dir: int, lane: int, s: float, extra_lat: float) -> Vector3:
	var es := _edge_s(re, dir, s)
	var off := re.lane_offset(dir, lane) + extra_lat * float(dir)
	return re.lane_pos(es, off)

func _end_node(c: TCar) -> int:
	var re: RoadEdge = roads.edges[c.edge]
	return re.b if c.dir > 0 else re.a

func _choose_next(c: TCar) -> void:
	var n := _end_node(c)
	var list: Array = roads.node_edges[n]
	var cand := []
	var weights := []
	for eid in list:
		var re: RoadEdge = roads.edges[eid]
		var ndir := 1 if re.a == n else -1
		if re.a == re.b:
			continue
		if eid == c.edge and list.size() > 1:
			continue
		if re.lane_count(ndir) == 0:
			continue
		cand.append([eid, ndir])
		weights.append(float(re.cls.get("traffic", 0.5)) + 0.1)
	if cand.is_empty():
		# dead end: turn around on the same edge
		c.next_edge = c.edge
		c.next_dir = -c.dir
	else:
		var total := 0.0
		for w in weights:
			total += w
		var r := _rng.randf() * total
		var pick: Array = cand[0]
		for i in cand.size():
			r -= weights[i]
			if r <= 0.0:
				pick = cand[i]
				break
		c.next_edge = pick[0]
		c.next_dir = pick[1]
	var nre: RoadEdge = roads.edges[c.next_edge]
	c.next_lane = clampi(c.lane, 0, nre.lane_count(c.next_dir) - 1)
	# indicator from turn angle
	var re: RoadEdge = roads.edges[c.edge]
	var t_in := re.tangent_at(_edge_s(re, c.dir, _lane_len(re))) * float(c.dir)
	var t_out := nre.tangent_at(_edge_s(nre, c.next_dir, 0.0)) * float(c.next_dir)
	var cross := t_in.cross(t_out).y
	var turn := atan2(cross, t_in.dot(t_out))
	c.indicator = 0
	if absf(turn) > 0.45 and list.size() > 2:
		c.indicator = -1 if turn > 0.0 else 1
		# left turns in LHT use the outer (left) lane, right turns the inner one
		c.next_lane = (nre.lane_count(c.next_dir) - 1) if turn > 0.0 else 0

func _enter_junction(c: TCar) -> void:
	var re: RoadEdge = roads.edges[c.edge]
	var nre: RoadEdge = roads.edges[c.next_edge]
	c.node = _end_node(c)
	c.jp0 = _lane_point(re, c.dir, c.lane, _lane_len(re), 0.0)
	c.jp2 = _lane_point(nre, c.next_dir, c.next_lane, 0.0, 0.0)
	var t0 := re.tangent_at(_edge_s(re, c.dir, _lane_len(re))) * float(c.dir)
	var t2 := nre.tangent_at(_edge_s(nre, c.next_dir, 0.0)) * float(c.next_dir)
	var d := c.jp0.distance_to(c.jp2)
	if c.next_edge == c.edge:
		# U-turn
		c.jp1 = c.jp0 + t0 * 6.0
	else:
		c.jp1 = (c.jp0 + t0 * d * 0.5 + c.jp2 - t2 * d * 0.5) * 0.5
	c.jlen = maxf((c.jp0.distance_to(c.jp1) + c.jp1.distance_to(c.jp2) + d) * 0.5, 0.5)
	c.js = 0.0
	c.in_junction = true
	_lane_remove(c)

func _exit_junction(c: TCar) -> void:
	c.in_junction = false
	_unreserve(c)
	c.edge = c.next_edge
	c.dir = c.next_dir
	c.lane = c.next_lane
	c.s = c.js - c.jlen
	c.lat = 0.0
	c.lat_target = 0.0
	var re: RoadEdge = roads.edges[c.edge]
	c.v0 = re.speed_ms * TrafficFactory.TYPES[c.type]["speed"] * c.personality
	_choose_next(c)

func _unreserve(c: TCar) -> void:
	for n in _reserved.keys():
		if _reserved[n]["car"] == c:
			_reserved.erase(n)

func _lane_remove(c: TCar) -> void:
	pass   # lane lists are rebuilt every frame

# ------------------------------------------------------------------ simulation
func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("traffic", _pt)

func _process_body(delta: float) -> void:
	if game == null or not WorldEnv.active or game.player == null:
		return
	_frame += 1
	_spawn_t -= delta
	if _spawn_t <= 0.0:
		_spawn_t = 0.5
		_spawn_tick()
	_rebuild_lanes()
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	var pv := player.linear_velocity
	var horn: bool = player.audio != null and player.audio.has_method("is_horn_on") and player.audio.is_horn_on()
	var night := WorldEnv.night_factor > 0.35 or WorldEnv.visibility < 0.55
	for c: TCar in cars:
		var d := c.pos.distance_to(pp)
		# Far cars update at a lower rate (accumulated time keeps speed exact).
		var step := delta
		if d > 220.0:
			c.lod_skip += 1
			if c.lod_skip < 3:
				continue
			step = delta * c.lod_skip
		c.lod_skip = 0
		_update_car(c, step, pp, pv, horn)
		_place(c, step)
		_lights(c, night)

func _rebuild_lanes() -> void:
	_lanes.clear()
	for c: TCar in cars:
		if c.in_junction:
			continue
		var key := Vector3i(c.edge, c.dir, c.lane)
		if not _lanes.has(key):
			_lanes[key] = []
		_lanes[key].append(c)
		if c.lane_from >= 0 and c.lane_from != c.lane:
			var k2 := Vector3i(c.edge, c.dir, c.lane_from)
			if not _lanes.has(k2):
				_lanes[k2] = []
			_lanes[k2].append(c)
	for k in _lanes:
		_lanes[k].sort_custom(func(a, b): return a.s < b.s)

## Gap (bumper to bumper) and speed of whatever is ahead in the car's lane.
func _leader(c: TCar, lane: int) -> Vector2:
	var gap := 1e9
	var lv := 0.0
	var list: Array = _lanes.get(Vector3i(c.edge, c.dir, lane), [])
	for o: TCar in list:
		if o != c and o.s > c.s:
			gap = o.s - c.s - (o.length + c.length) * 0.5
			lv = o.v
			break
	if gap > 1e8:
		var re: RoadEdge = roads.edges[c.edge]
		var remain := _lane_len(re) - c.s
		# look into the junction and the next edge
		for o: TCar in cars:
			if o.in_junction and o.node == _end_node(c) and o != c:
				var g := remain + o.js - (o.length + c.length) * 0.5
				if g < gap and o.next_edge == c.next_edge:
					gap = g
					lv = o.v
		if c.next_edge >= 0:
			var nl: Array = _lanes.get(Vector3i(c.next_edge, c.next_dir, c.next_lane), [])
			if not nl.is_empty():
				var o: TCar = nl[0]
				var g := remain + 6.0 + o.s - (o.length + c.length) * 0.5
				if g < gap:
					gap = g
					lv = o.v
	return Vector2(gap, lv)

func _idm(c: TCar, gap: float, lead_v: float, v0: float) -> float:
	var s0 := 2.0 if c.type != "motorcycle" else 1.2
	var t_head := 1.3 if c.type != "motorcycle" else 0.9
	var b := 3.0
	var a := c.accel
	var dv := c.v - lead_v
	var s_star := s0 + maxf(0.0, c.v * t_head + c.v * dv / (2.0 * sqrt(a * b)))
	var free := 1.0 - pow(c.v / maxf(v0, 0.5), 4.0)
	var inter := 0.0
	if gap < 1e8:
		inter = pow(s_star / maxf(gap, 0.3), 2.0)
	return a * (free - inter)

func _update_car(c: TCar, dt: float, pp: Vector3, pv: Vector3, horn: bool) -> void:
	c.hit_t = maxf(0.0, c.hit_t - dt)
	c.yield_t = maxf(0.0, c.yield_t - dt)
	var re: RoadEdge = roads.edges[c.edge]
	var v0 := c.v0 * (0.75 + 0.25 * WorldEnv.traction) * (0.7 + 0.3 * WorldEnv.visibility)
	if c.hit_t > 0.0:
		c.v = move_toward(c.v, 0.0, 8.0 * dt)
		return
	if c.in_junction:
		c.v = move_toward(c.v, minf(v0, 9.0 if c.indicator != 0 else v0), 3.0 * dt)
		var lead := _player_ahead(c, pp, pv)
		if lead.x < 1e8:
			c.v = maxf(0.0, c.v + _idm(c, lead.x, lead.y, v0) * dt)
		c.js += c.v * dt
		if c.js >= c.jlen:
			_exit_junction(c)
		return
	var lane_len := _lane_len(re)
	var remain := lane_len - c.s
	var lead := _leader(c, c.lane)
	var gap := lead.x
	var lv := lead.y
	# player as an obstacle
	var pl := _player_ahead(c, pp, pv)
	if pl.x < gap:
		gap = pl.x
		lv = pl.y
	# stop lines: red lights, occupied junctions, toll booths
	var n := _end_node(c)
	var stop_needed := false
	if roads.node_signal[n] and not c.emergency:
		var st := signals.state(n, c.edge)
		if st == "red" or (st == "yellow" and remain > c.v * c.v / 6.0 + 2.0):
			stop_needed = true
	elif roads.node_radius[n] > 0.0 and remain < 14.0:
		var res: Dictionary = _reserved.get(n, {})
		if res.is_empty() or res["car"] == c or res["from"] == c.edge:
			_reserved[n] = {"car": c, "from": c.edge}
		else:
			stop_needed = true
	if stop_needed:
		var sg := remain - c.length * 0.5 - 0.5
		if sg < gap:
			gap = maxf(sg, 0.05)
			lv = 0.0
	if roads.node_toll[n] and remain < 120.0:
		v0 = minf(v0, lerpf(5.0, v0, clampf((remain - 20.0) / 100.0, 0.0, 1.0)))
	var a0 := re.a if c.dir > 0 else re.b
	if roads.node_toll[a0] and c.s < 60.0:
		v0 = minf(v0, lerpf(5.0, v0, clampf(c.s / 60.0, 0.0, 1.0)))
	# curves: slow down for tight bends ahead
	var es := _edge_s(re, c.dir, c.s)
	var t_now := re.tangent_at(es)
	var t_ahead := re.tangent_at(clampf(es + 25.0 * c.dir, re.usable_start(), re.usable_end()))
	var bend := 1.0 - absf(t_now.dot(t_ahead))
	if bend > 0.02:
		v0 = minf(v0, lerpf(v0, 8.0, clampf(bend * 4.0, 0.0, 1.0)))
	# blockers (road events)
	for bl in blockers:
		if bl["edge"] != c.edge or bl["dir"] != c.dir:
			continue
		if bl["lane"] >= 0 and bl["lane"] != c.lane:
			continue
		var bs0: float = bl["s0"]
		var bs1: float = bl["s1"]
		if c.s > bs1:
			continue
		if bl["speed"] > 0.0:
			if c.s > bs0 - 40.0:
				v0 = minf(v0, bl["speed"])
		else:
			var g2 := bs0 - c.s - c.length * 0.5 - 1.0
			if g2 < gap and c.s < bs0:
				gap = maxf(g2, 0.05)
				lv = 0.0
				if c.v < 0.5:
					c.wait_t += dt
				# road closed: turn around after a short wait
				if bl.get("uturn", false) and c.wait_t > 2.5:
					c.dir = -c.dir
					c.s = maxf(lane_len - c.s, 0.0)
					c.lane = clampi(c.lane, 0, maxi(re.lane_count(c.dir) - 1, 0))
					c.lane_from = -1
					c.wait_t = 0.0
					c.v = 0.0
					_choose_next(c)
					return
				# after waiting, squeeze past slowly (officer waving traffic through)
				if c.wait_t > 6.0 and bl.get("squeeze", true):
					gap = 1e9
					v0 = minf(v0, 2.5)
					c.lat_target = 1.4 * (1.0 if c.lane == re.lane_count(c.dir) - 1 else -1.0)
	# angkot pick-up stops on suburban / village roads
	if c.type == "angkot":
		if c.stop_t > 0.0:
			c.stop_t -= dt
			gap = minf(gap, 0.3)
			lv = 0.0
			c.lat_target = 0.9
			if c.stop_t <= 0.0:
				c.lat_target = 0.0
		elif re.cls_name in ["village", "suburban", "rural", "urban"] and _rng.randf() < dt * 0.012:
			c.stop_t = _rng.randf_range(5.0, 10.0)
	# yielding (horn behind / emergency approaching)
	if c.yield_t > 0.0:
		c.lat_target = 1.0 if c.lane == re.lane_count(c.dir) - 1 else c.lat_target
		v0 *= 0.7
	var acc := _idm(c, gap, lv, v0)
	c.braking = acc < -0.8 or (gap < 6.0 and c.v < 1.0)
	c.v = clampf(c.v + acc * dt, 0.0, v0 * 1.1 + 1.0)
	if gap < 0.3 and lv < 0.5:
		c.v = 0.0
	c.s += c.v * dt
	# lane change / overtaking
	_lane_logic(c, dt, re, lead)
	# horn reaction: car just ahead of the player in the same lane gives way
	if horn and c.yield_t <= 0.0:
		var dp := c.pos - pp
		var pf: Vector3 = pv.normalized() if pv.length() > 1.0 else -game.player.global_transform.basis.z
		if dp.length() < 30.0 and dp.normalized().dot(pf) > 0.85:
			c.yield_t = 4.0
	if c.yield_t <= 0.0 and c.stop_t <= 0.0 and c.wait_t <= 6.0:
		c.lat_target = 0.0
	if c.v > 3.0:
		c.wait_t = 0.0
	if c.lat_target != c.lat:
		c.lat = move_toward(c.lat, c.lat_target, dt * 0.9)
	if c.s >= lane_len:
		if c.next_edge < 0:
			_choose_next(c)
		c.s = lane_len
		_enter_junction(c)

func _lane_logic(c: TCar, dt: float, re: RoadEdge, lead: Vector2) -> void:
	if c.lane_from >= 0:
		c.lc_t += dt / 2.6
		if c.lc_t >= 1.0:
			c.lane_from = -1
			c.lc_t = 0.0
			c.indicator = 0 if c.next_edge < 0 else c.indicator
		return
	var nl := re.lane_count(c.dir)
	if nl < 2 or c.type == "bus" and _rng.randf() < 0.5:
		return
	var remain := _lane_len(re) - c.s
	if remain < 60.0 or c.s < 15.0:
		return
	# overtaking: leader much slower than desired speed -> try the inner lane (0 = fast lane)
	var want := -1
	if lead.x < 35.0 and lead.y < c.v0 * 0.75 and c.lane > 0:
		want = c.lane - 1
	elif c.lane < nl - 1 and _rng.randf() < dt * 0.05:
		want = c.lane + 1    # return to the left (slow) lane when free
	if want < 0:
		return
	# gap acceptance in the target lane
	for o: TCar in _lanes.get(Vector3i(c.edge, c.dir, want), []):
		if o == c:
			continue
		var ds: float = o.s - c.s
		if ds > -c.length - 8.0 - maxf(o.v - c.v, 0.0) * 2.0 and ds < c.length + 10.0:
			return
	c.lane_from = c.lane
	c.lane = want
	c.lc_t = 0.0
	c.indicator = 1 if want < c.lane_from else -1

func _player_ahead(c: TCar, pp: Vector3, pv: Vector3) -> Vector2:
	var dp := pp - c.pos
	var ahead := dp.dot(c.fwd)
	if ahead < 0.0 or ahead > 45.0:
		return Vector2(1e9, 0)
	var lat := absf(dp.dot(RoadEdge.left_of(c.fwd)))
	if lat > 2.2:
		return Vector2(1e9, 0)
	return Vector2(ahead - c.length * 0.5 - 2.3, maxf(pv.dot(c.fwd), 0.0))

func _place(c: TCar, dt: float) -> void:
	var p: Vector3
	var f: Vector3
	if c.in_junction:
		var t := clampf(c.js / c.jlen, 0.0, 1.0)
		var u := 1.0 - t
		p = c.jp0 * u * u + c.jp1 * 2.0 * u * t + c.jp2 * t * t
		f = ((c.jp1 - c.jp0) * 2.0 * u + (c.jp2 - c.jp1) * 2.0 * t)
		if f.length() < 0.001:
			f = c.fwd
		f = f.normalized()
	else:
		var re: RoadEdge = roads.edges[c.edge]
		var lat := c.lat
		if c.type == "motorcycle":
			lat += 0.9   # scooters keep to the kerb side
		if c.lane_from >= 0:
			var off_from := re.lane_offset(c.dir, c.lane_from)
			var off_to := re.lane_offset(c.dir, c.lane)
			var k := c.lc_t * c.lc_t * (3.0 - 2.0 * c.lc_t)
			var es := _edge_s(re, c.dir, c.s)
			p = re.lane_pos(es, lerpf(off_from, off_to, k) + lat * float(c.dir))
		else:
			p = _lane_point(re, c.dir, c.lane, c.s, lat)
		f = re.tangent_at(_edge_s(re, c.dir, c.s)) * float(c.dir)
		var es2 := _edge_s(re, c.dir, minf(c.s + 2.0, _lane_len(re)))
		var es1 := _edge_s(re, c.dir, maxf(c.s - 2.0, 0.0))
		var slope := re.pos_at(es2).y - re.pos_at(es1).y
		f = Vector3(f.x, slope / 4.0, f.z).normalized()
	c.pos = p
	c.fwd = f
	var basis := Basis.looking_at(f, Vector3.UP)
	c.body.global_transform = Transform3D(basis, p + Vector3.UP * 0.02)
	c.spin += c.v * dt / 0.32
	if c.visual.has_wheels():
		c.visual.animate_wheels(0.0, c.spin)

func _lights(c: TCar, night: bool) -> void:
	var blink := fmod(Time.get_ticks_msec() / 1000.0 + float(c.body.get_instance_id() % 7) * 0.1, 0.72) < 0.38
	var hazard := c.hit_t > 0.0 or c.stop_t > 0.0 or c.wait_t > 3.0
	var near_turn := c.indicator != 0 and (c.lane_from >= 0 or c.in_junction or _lane_len(roads.edges[c.edge]) - c.s < 45.0)
	var il := blink and (hazard or (near_turn and c.indicator == -1))
	var ir := blink and (hazard or (near_turn and c.indicator == 1))
	if c.visual.lamps.has("head"):
		c.visual.set_lamp_state(night or c.type == "motorcycle", c.braking, false, il, ir)
	if c.emergency:
		c.visual.set_beacons(fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.25)

## Emergency vehicles ask cars ahead to pull over (called each frame for sirens).
func _physics_process(delta: float) -> void:
	var _pt := Prof.now()
	_physics_process_body(delta)
	Prof.add("traffic_phys", _pt)

func _physics_process_body(_delta: float) -> void:
	if game == null or not WorldEnv.active:
		return
	for e: TCar in cars:
		if not e.emergency or e.in_junction:
			continue
		for o: TCar in _lanes.get(Vector3i(e.edge, e.dir, e.lane), []):
			if o != e and o.s > e.s and o.s - e.s < 50.0:
				o.yield_t = 3.0

## Road event: an ambulance coming up behind the player with its siren on.
func spawn_emergency_behind(player: Node3D) -> void:
	var pose := roads.nearest_lane_pose(player.global_position)
	if pose.is_empty():
		return
	var re: RoadEdge = roads.edges[pose["edge"]]
	var dir: int = pose["dir"]
	var ls := lane_s_of(re.id, dir, pose["s"])
	var s := maxf(ls - 150.0, 2.0)
	var c := _acquire("ambulance")
	c.emergency = true
	if c.siren == null:
		c.siren = AudioStreamPlayer3D.new()
		c.siren.stream = AudioManager.get_stream("res://assets/audio/sfx/siren_ambulance.wav", true)
		c.siren.bus = "SFX"
		c.siren.unit_size = 12.0
		c.siren.max_distance = 400.0
		c.body.add_child(c.siren)
	c.siren.play()
	c.edge = re.id
	c.dir = dir
	c.lane = 0
	c.s = s
	c.lat = 0.0
	c.lat_target = 0.0
	c.in_junction = false
	c.hit_t = 0.0
	c.yield_t = 0.0
	c.stop_t = 0.0
	c.wait_t = 0.0
	c.lane_from = -1
	c.personality = 1.2
	c.v0 = re.speed_ms * 1.35
	c.v = c.v0
	_choose_next(c)
	cars.append(c)
	_place(c, 0.0)

## Notified by the player when it hits something (collision response).
func on_player_crash(pos: Vector3) -> void:
	for c: TCar in cars:
		if c.pos.distance_to(pos) < c.length * 0.5 + 4.0:
			c.hit_t = _rng.randf_range(5.0, 9.0)

# ------------------------------------------------------------------ road events API
## speed > 0: slow zone; speed == 0: blocked. `squeeze`: after waiting, cars
## creep past (an officer waving traffic around an incident).
func add_blocker(edge: int, dir: int, lane: int, s0: float, s1: float, speed: float, squeeze := true) -> Dictionary:
	var b := {"edge": edge, "dir": dir, "lane": lane, "s0": s0, "s1": s1, "speed": speed, "squeeze": squeeze}
	blockers.append(b)
	return b

func remove_blocker(b: Dictionary) -> void:
	blockers.erase(b)

func lane_s_of(edge: int, dir: int, edge_s: float) -> float:
	var re: RoadEdge = roads.edges[edge]
	return edge_s - re.usable_start() if dir > 0 else re.usable_end() - edge_s

func on_chunk_loaded(_c: Vector2i, _lod: int, _d: ChunkData) -> void:
	pass

func on_chunk_unloaded(_c: Vector2i) -> void:
	pass
