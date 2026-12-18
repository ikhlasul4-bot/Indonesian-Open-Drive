class_name AutoTest
extends Node
## Developer test driver, enabled with user args after "--":
##   godot res://scenes/world/game_world.tscn -- --autotest [--shots=dir] [--hour=20] [--weather=heavy_rain] [--cam=1]
## Logs load timings, drives the car with simulated input, reports speed,
## streaming stats and real FPS, and optionally saves screenshots.

var game: GameWorld
var args: Dictionary = {}
var t := 0.0
var _t_start := 0
var _loaded_at := -1.0
var _log_t := 0.0
var _shots := 0
var _phase := 0
var _max_dt := 0.0
var _sum_dt := 0.0
var _n_dt := 0
var _gpu_sum := 0.0
var _gpu_n := 0
var _measuring := false

static func parse_args() -> Dictionary:
	var d := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			d[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return d

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t_start = Time.get_ticks_msec()

func _process(delta: float) -> void:
	_max_dt = maxf(_max_dt, delta)
	_sum_dt += delta
	_n_dt += 1
	if args.has("perf"):
		var vrid := get_viewport().get_viewport_rid()
		if not _measuring:
			RenderingServer.viewport_set_measure_render_time(vrid, true)
			_measuring = true
		else:
			_gpu_sum += RenderingServer.viewport_get_measured_render_time_gpu(vrid)
			_gpu_n += 1
	if game == null:
		return
	if not WorldEnv.active:
		return
	if _loaded_at < 0.0:
		_loaded_at = (Time.get_ticks_msec() - _t_start) / 1000.0
		print("[autotest] loaded in %.1f s, chunks=%d, lots=%d, pois=%d" % [_loaded_at, game.chunk_manager.chunks.size(), game.lots.total_lots, game.lots.pois.size()])
		if args.has("off"):
			# dev profiling: switch systems off to measure what they cost
			for name in str(args["off"]).split(","):
				var nodes: Array = []
				match name:
					"env": nodes = [game.env_manager]
					"weather": nodes = [game.weather_manager]
					"hud": nodes = [game.hud]
					"chunks": nodes = [game.chunk_manager]
					"camera": nodes = [game.camera_rig]
					_:
						for m in game.managers:
							if (m.get_script() as Script).resource_path.get_file().begins_with(name):
								nodes.append(m)
				for n in nodes:
					n.process_mode = Node.PROCESS_MODE_DISABLED
		if args.has("scale"):
			get_viewport().scaling_3d_scale = float(args["scale"])
		if args.has("nothreads"):
			game.chunk_manager.use_threads = false
		if args.has("hour"):
			game.env_manager.set_hour(float(args["hour"]))
		if args.has("weather"):
			game.weather_manager.set_weather(args["weather"], true)
			game.weather_manager.auto_cycle = false
		if args.has("cam"):
			game.camera_rig.set_mode(int(args["cam"]))
		if args.has("bigmap"):
			game.hud.toggle_big_map()
		if args.has("pos"):
			var p: PackedStringArray = str(args["pos"]).split(",")
			var pose := game.roads.nearest_lane_pose(Vector3(float(p[0]), 0, float(p[1])))
			game.player.teleport(pose.position + Vector3.UP * 0.6, pose.yaw)
			game.chunk_manager.prewarm(pose.position, 20_000_000)
	t += delta
	if args.has("leave") and t > 3.0 and not args.has("_left"):
		args["_left"] = true
		print("[autotest] leaving to main menu")
		game.call("_leave", "res://scenes/main_menu/main_menu.tscn")
		var tree := get_tree()
		tree.create_timer(4.0).timeout.connect(tree.quit)
		tree.scene_changed.connect(func(): print("[autotest] scene now: ", tree.current_scene.scene_file_path), CONNECT_ONE_SHOT)
	if args.has("event") and not args.has("_event_done") and t > 1.0:
		args["_event_done"] = true
		for m in game.managers:
			if m is RoadEventManager:
				for ty in str(args["event"]).split(","):
					var ok: bool = m.spawn_random(ty)
					print("[autotest] spawn event %s -> %s" % [ty, ok])
	var p := game.player
	# Drive: accelerate, gentle steering to follow the lane using the road graph
	var drive := not args.has("nodrive")
	if drive:
		var near := game.roads.nearest(p.global_position.x, p.global_position.z, 40.0)
		var steer := 0.0
		if not near.is_empty():
			var re: RoadEdge = game.roads.edges[near["edge"]]
			var fwd := -p.global_transform.basis.z
			var tan: Vector3 = near["tangent"]
			if tan.dot(fwd) < 0.0:
				tan = -tan
			var ahead: Vector3 = near["point"] + tan * 12.0
			# keep left lane
			ahead += RoadEdge.left_of(tan) * re.lane_width * 0.5
			var to := (ahead - p.global_position)
			to.y = 0
			var cross := fwd.cross(to.normalized()).y
			steer = clampf(-cross * 2.5, -1.0, 1.0)
		_set_action("accelerate", 0.0 if p.speed_kmh() > float(args.get("speed", "70")) else 1.0)
		_set_action("steer_left", maxf(-steer, 0.0))
		_set_action("steer_right", maxf(steer, 0.0))
	_log_t -= delta
	if _log_t <= 0.0:
		_log_t = 2.0
		var cm := game.chunk_manager
		if args.has("dbg"): print("[dbg] drag=%.3f fd=%.2f top=%.1f thr=%.2f brk=%.2f steer=%.2f slip=%.2f contacts=%s hb=%s contacts_body=%d comp=%s" % [p._drag_coef, p._final_drive, p._top_speed, p.throttle, p.brake_input, p.steer_input, p.slip_amount, str(p.contacts), str(p.handbrake), p.get_contact_count(), str(p.compression)])
		for m in game.managers:
			if m is TrafficManager:
				var moving := 0
				var stopped := 0
				var junc := 0
				var types := {}
				for c in m.cars:
					if c.v > 0.5: moving += 1
					else: stopped += 1
					if c.in_junction: junc += 1
					types[c.type] = types.get(c.type, 0) + 1
				print("[traffic] cars=%d target=%d moving=%d stopped=%d in_junction=%d reserved=%d types=%s" % [m.cars.size(), m._target, moving, stopped, junc, m._reserved.size(), str(types)])
			elif m.has_method("debug_line"):
				print(m.debug_line())
		print("[autotest] t=%.0f fps=%d speed=%.0f km/h gear=%s rpm=%.0f pos=(%.0f, %.1f, %.0f) region=%s chunks=%d jobs=%d hour=%.1f weather=%s" % [
			t, Engine.get_frames_per_second(), p.speed_kmh(), p.gear_label(), p.rpm, p.global_position.x, p.global_position.y, p.global_position.z,
			game.current_region, cm.chunks.size(), cm.jobs.size(), WorldEnv.hour, WorldEnv.weather])
		if args.has("tris") and t > 10.0 and not args.has("_tris_done"):
			args["_tris_done"] = true
			_tri_report()
		if args.has("perf"):
			print("[perf] gpu=%.2fms draws=%d objects=%d prims=%dk process=%.1fms physics=%.1fms avg_frame=%.1fms worst_frame=%.1fms scale=%.2f nodes=%d" % [
				_gpu_sum / maxf(_gpu_n, 1), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				_sum_dt / maxf(_n_dt, 1) * 1000.0, _max_dt * 1000.0,
				get_viewport().scaling_3d_scale, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			_max_dt = 0.0
			_sum_dt = 0.0
			_n_dt = 0
			_gpu_sum = 0.0
			_gpu_n = 0
	if args.has("shots") and not DisplayServer.get_name() == "headless":
		var every := float(args.get("every", "4"))
		if t > float(args.get("first", "2")) + _shots * every and _shots < int(args.get("count", "3")):
			_shot()
	var dur := float(args.get("time", "20"))
	if t > dur:
		print("[autotest] done")
		get_tree().quit()

func _set_action(a: String, v: float) -> void:
	if v > 0.01:
		Input.action_press(a, v)
	else:
		Input.action_release(a)

## Dev: triangles per category (whole scene, before culling).
func _tri_report() -> void:
	var cats := {}
	var cam := get_viewport().get_camera_3d()
	for n in game.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var d := gi.global_position.distance_to(cam.global_position) if cam else 0.0
		var tris := 0
		var count := 1
		var mesh: Mesh = null
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh:
			var mm := (gi as MultiMeshInstance3D).multimesh
			mesh = mm.mesh
			count = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null and idx.size() > 0 else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var key := str(gi.name).rstrip("0123456789@")
		var par := gi.get_parent()
		if par and not (par.name as String).begins_with("Chunk"):
			key = str(par.get_script().resource_path.get_file() if par.get_script() else par.get_class()) + "/" + key
		if gi.visibility_range_end > 0.0 and d > gi.visibility_range_end:
			continue
		cats[key] = cats.get(key, 0) + tris * count
	var keys := cats.keys()
	keys.sort_custom(func(a, b): return cats[a] > cats[b])
	for k in keys.slice(0, 18):
		print("[tris] %-40s %7dk" % [k, cats[k] / 1000])

func _shot() -> void:
	var img := get_viewport().get_texture().get_image()
	var dir: String = args["shots"]
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/shot_%02d.png" % [dir, _shots]
	img.save_png(path)
	print("[autotest] saved ", path)
	_shots += 1
