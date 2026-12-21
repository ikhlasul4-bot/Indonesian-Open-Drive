class_name ChallengeManager
extends Node3D
## Earning money while free-roaming:
##  - Time trials: drive into the start ring, pass the checkpoints in order,
##    beat the target time (reward; repeats pay a third).
##  - Speed traps: pass the camera faster than the target speed.
##  - Landmarks: discover named places (one-off reward).
##  - Region exploration: first visit of every region.
##  - Toll plaza fee when driving through the gate.
## Results are recorded in GameState (saved); markers appear on the minimap.

const RING_RADIUS := 9.0
const TRAP_RADIUS := 16.0
const TRAP_COOLDOWN := 90.0

var game: Node
var layout: Dictionary
var trials: Array = []
var traps: Array = []
var landmarks: Array = []
var active: Dictionary = {}          # running time trial
var _rings: Dictionary = {}          # id -> start ring node
var _cp_node: Node3D
var _countdown := 0.0
var _trap_cool: Dictionary = {}
var _toll_cool := 0.0
var _check_t := 0.0
var _restart_cool := 0.0
var _ring_mesh: ArrayMesh

func _ready() -> void:
	layout = game.layout
	_ring_mesh = _make_ring()
	for c in layout.get("challenges", []):
		if c.get("type", "") == "time_trial":
			trials.append(c)
		elif c.get("type", "") == "speed_trap":
			traps.append(c)
	landmarks = layout.get("landmarks", [])
	for t in trials:
		var p := _ground(Vector2(t["route"][0][0], t["route"][0][1]))
		var ring := _ring(p, Color(1.0, 0.7, 0.1))
		var l := Label3D.new()
		l.text = "%s\n%s · %s" % [tr("TIME_TRIAL"), t["name"], GameState.format_money(int(t["reward"]))]
		l.font_size = 64
		l.pixel_size = 0.02
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.position = Vector3(0, 6.0, 0)
		l.outline_size = 12
		l.visibility_range_end = 400.0
		ring.add_child(l)
		_rings[t["id"]] = ring
	for t in traps:
		_build_trap(t)

func _ground(p: Vector2) -> Vector3:
	var pose: Dictionary = game.roads.nearest(p.x, p.y, 60.0)
	if not pose.is_empty():
		return pose["point"]
	return Vector3(p.x, game.terrain.height(p.x, p.y), p.y)

func _make_ring() -> ArrayMesh:
	var k := MeshKit.new()
	var segs := 40
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var r := RING_RADIUS
		for h in [[0.0, 0.25], [0.25, 3.0]]:
			var c := Color(1, 1, 1, 1.0 if h[0] == 0.0 else 0.0)
			var p0 := Vector3(cos(a0) * r, h[0], sin(a0) * r)
			var p1 := Vector3(cos(a1) * r, h[0], sin(a1) * r)
			var q0 := Vector3(cos(a0) * r, h[1], sin(a0) * r)
			var q1 := Vector3(cos(a1) * r, h[1], sin(a1) * r)
			k.add_vertex(p0, Vector3.UP, Color(1, 1, 1, 0.9))
			k.add_vertex(p1, Vector3.UP, Color(1, 1, 1, 0.9))
			k.add_vertex(q1, Vector3.UP, c)
			k.add_vertex(q0, Vector3.UP, c)
			var b := k.vcount() - 4
			k.indices.append_array([b, b + 2, b + 1, b, b + 3, b + 2, b, b + 1, b + 2, b, b + 2, b + 3])
	return k.commit()

func _ring(p: Vector3, col: Color) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	var mi := MeshInstance3D.new()
	mi.mesh = _ring_mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = col
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.add_child(mi)
	return n

func _build_trap(t: Dictionary) -> void:
	var p := _ground(Vector2(t["x"], t["z"]))
	var near: Dictionary = game.roads.nearest(p.x, p.z, 40.0)
	var side := Vector3.RIGHT
	if not near.is_empty():
		var re: RoadEdge = game.roads.edges[near["edge"]]
		side = RoadEdge.left_of(near["tangent"]) * (re.half_total + 1.0)
	var k := MeshKit.new()
	k.add_cylinder(Transform3D(Basis(), Vector3(0, 2.5, 0)), 0.1, 0.1, 5.0, 8, Color(0.6, 0.6, 0.62), false)
	k.add_box(Transform3D(Basis(), Vector3(0, 5.1, 0)), Vector3(0.5, 0.35, 0.6), Color(0.15, 0.15, 0.17))
	k.add_box(Transform3D(Basis(), Vector3(0, 5.1, -0.32)), Vector3(0.22, 0.22, 0.06), Color(0.05, 0.05, 0.05))
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.5, 0.4))
	add_child(mi)
	mi.global_position = p + side
	var l := Label3D.new()
	l.text = "%s %d km/h" % [tr("SPEED_TRAP"), int(t["target"])]
	l.font_size = 48
	l.pixel_size = 0.015
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = Vector3(0, 6.3, 0)
	l.outline_size = 10
	l.modulate = Color(0.6, 0.9, 1.0)
	l.visibility_range_end = 300.0
	mi.add_child(l)
	t["_pos"] = p

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("challenges", _pt)

func _process_body(delta: float) -> void:
	if game == null or not WorldEnv.active:
		return
	var player: PlayerVehicle = game.player
	var pp := player.global_position
	var kmh := player.speed_kmh()
	_toll_cool = maxf(0.0, _toll_cool - delta)
	_restart_cool = maxf(0.0, _restart_cool - delta)
	for k in _trap_cool.keys():
		_trap_cool[k] -= delta
		if _trap_cool[k] <= 0.0:
			_trap_cool.erase(k)
	if not active.is_empty():
		_run_trial(delta, pp, kmh)
	else:
		for t in trials:
			var ring: Node3D = _rings[t["id"]]
			ring.visible = true
			if _restart_cool > 0.0:
				continue
			if ring.global_position.distance_to(pp) < RING_RADIUS and GameState.level() >= int(t.get("level", 0)):
				_start_trial(t)
				break
			elif ring.global_position.distance_to(pp) < RING_RADIUS and _toll_cool <= 0.0:
				_toll_cool = 5.0
				EventBus.notify.emit("%s Lv %d" % [tr("LOCKED"), int(t.get("level", 0))], "warning")
	# speed traps
	for t in traps:
		if not t.has("_pos") or _trap_cool.has(t["id"]):
			continue
		var tp: Vector3 = t["_pos"]
		if Vector2(tp.x - pp.x, tp.z - pp.z).length() < TRAP_RADIUS:
			_trap_cool[t["id"]] = TRAP_COOLDOWN
			var target: float = t["target"]
			if kmh >= target:
				var first := not GameState.completed_challenges.has(t["id"])
				GameState.record_challenge(t["id"], -kmh, int(t["reward"]))
				game.hud.big_toast("%s  %d km/h" % [tr("SPEED_TRAP"), int(kmh)])
				if not first:
					pass
			else:
				EventBus.notify.emit("%s: %d / %d km/h" % [tr("SPEED_TRAP"), int(kmh), int(target)], "info")
	# landmarks, regions, toll (checked a few times per second)
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.3
		for lm in landmarks:
			if GameState.discovered.has(lm["id"]):
				continue
			if Vector2(float(lm["x"]) - pp.x, float(lm["z"]) - pp.z).length() < float(lm.get("radius", 60.0)):
				if GameState.discover(lm["id"], int(lm.get("reward", 3000000))):
					game.hud.big_toast("%s: %s" % [tr("DISCOVERED"), lm["name"]], 5.0)
		var reg: String = game.current_region
		if reg != "" and not GameState.discovered.has("region_" + reg):
			GameState.discover("region_" + reg, 1_000_000)
		for n in game.roads.node_pos.size():
			if game.roads.node_toll[n] and _toll_cool <= 0.0 and game.roads.node_pos[n].distance_to(pp) < 12.0:
				_toll_cool = 30.0
				GameState.add_money(-15_000)
				EventBus.notify.emit(tr("TOLL_PAID") + "  Rp 15.000", "info")
				AudioManager.play_ui("toll_beep", -2.0)

func _start_trial(t: Dictionary) -> void:
	active = t.duplicate(true)
	active["cp"] = 1
	active["time"] = 0.0
	_countdown = 3.0
	for id in _rings:
		_rings[id].visible = false
	game.player.controls_enabled = false
	game.player.linear_velocity *= 0.0
	_show_cp()
	EventBus.challenge_started.emit(t["id"])

func _show_cp() -> void:
	if _cp_node:
		_cp_node.queue_free()
	var route: Array = active["route"]
	var i: int = active["cp"]
	var p := _ground(Vector2(route[i][0], route[i][1]))
	var last := i == route.size() - 1
	_cp_node = _ring(p, Color(0.3, 1.0, 0.5) if last else Color(0.2, 0.8, 1.0))
	active["cp_pos"] = p

func _run_trial(delta: float, pp: Vector3, _kmh: float) -> void:
	var route: Array = active["route"]
	var cp: int = active["cp"]
	var hud: Hud = game.hud
	if _countdown > 0.0:
		_countdown -= delta
		hud.set_challenge(active["name"], str(int(ceil(_countdown))) if _countdown > 0.0 else "GO!")
		if _countdown <= 0.0:
			game.player.controls_enabled = true
		return
	active["time"] += delta
	var target: float = active["target"]
	hud.set_challenge("%s · %s %d/%d" % [active["name"], tr("CHECKPOINT"), cp, route.size() - 1],
		"%s  /  %s" % [_fmt(active["time"]), _fmt(target)])
	hud.minimap.target_point = active["cp_pos"]
	var cpp: Vector3 = active["cp_pos"]
	if Vector2(cpp.x - pp.x, cpp.z - pp.z).length() < RING_RADIUS + 2.0:
		AudioManager.play_ui("toll_beep", -6.0)
		if cp >= route.size() - 1:
			_finish(active["time"] <= target)
			return
		active["cp"] = cp + 1
		_show_cp()
	elif active["time"] > target * 1.8 or cpp.distance_to(pp) > 900.0:
		_finish(false)

func _finish(success: bool) -> void:
	var t := active
	active = {}
	if _cp_node:
		_cp_node.queue_free()
		_cp_node = null
	game.hud.set_challenge("", "")
	game.hud.minimap.target_point = Vector3.INF
	if success:
		GameState.record_challenge(t["id"], t["time"], int(t["reward"]))
		game.hud.big_toast("%s  %s" % [tr("COMPLETED"), _fmt(t["time"])], 5.0)
	else:
		EventBus.notify.emit(tr("FAILED"), "warning")
	EventBus.challenge_finished.emit(t["id"], success, int(t["reward"]) if success else 0)
	# short cooldown so finishing inside a start ring doesn't restart instantly
	_restart_cool = 10.0

func cancel() -> void:
	if not active.is_empty():
		_finish(false)

static func _fmt(t: float) -> String:
	return "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]

func markers() -> Array:
	var out := []
	if active.is_empty():
		for t in trials:
			out.append({"pos": _rings[t["id"]].global_position, "color": Color(1.0, 0.75, 0.15)})
		for t in traps:
			if t.has("_pos"):
				out.append({"pos": t["_pos"], "color": Color(0.5, 0.85, 1.0)})
	for lm in landmarks:
		if not GameState.discovered.has(lm["id"]):
			out.append({"pos": Vector3(float(lm["x"]), 0, float(lm["z"])), "color": Color(1.0, 0.45, 0.85)})
	return out

func debug_line() -> String:
	return "[challenges] trials=%d traps=%d landmarks=%d active=%s" % [trials.size(), traps.size(), landmarks.size(), str(active.get("id", "-"))]
