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
var _rcpu_sum := 0.0
var _frames_prof := 0
var _proc_sum := 0.0
var _phys_sum := 0.0
var _pp_n := 0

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
			_rcpu_sum += RenderingServer.viewport_get_measured_render_time_cpu(vrid) + RenderingServer.get_frame_setup_time_cpu()
			_gpu_n += 1
		Prof.enabled = true
		_frames_prof += 1
		_proc_sum += Performance.get_monitor(Performance.TIME_PROCESS)
		_phys_sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		_pp_n += 1
	if game == null:
		return
	if not WorldEnv.active:
		return
	if _loaded_at < 0.0:
		_loaded_at = (Time.get_ticks_msec() - _t_start) / 1000.0
		print("[autotest] loaded in %.1f s, chunks=%d, lots=%d, pois=%d" % [_loaded_at, game.chunk_manager.chunks.size(), game.lots.total_lots, game.lots.pois.size()])
		if args.has("pause"):
			EventBus.pause_requested.emit.call_deferred()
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
		if args.has("hide"):
			for name in str(args["hide"]).split(","):
				for m in game.managers:
					if m is Node3D and (m.get_script() as Script).resource_path.get_file().begins_with(name):
						(m as Node3D).visible = false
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
			if pose.is_empty() or not pose.has("position"):
				print("[autotest] no road near --pos, staying at spawn")
			else:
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
		if args.has("dbg"):
			# what is touching the car? (finds invisible blockers)
			var q := PhysicsShapeQueryParameters3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(p.data.width + 0.6, p.data.height, p.data.length + 1.2)
			q.shape = bs
			q.transform = p.global_transform.translated_local(Vector3(0, p.data.height * 0.5 + 0.3, 0))
			q.exclude = [p.get_rid()]
			q.collision_mask = 0xFFFFFFFF
			var hits := p.get_world_3d().direct_space_state.intersect_shape(q, 16)
			var names: Array = []
			for h in hits:
				var o: Object = h.collider
				var n := str(o)
				if o is Node:
					n = str((o as Node).get_path()).right(60) + " L" + str(o.get("collision_layer"))
					if o is CollisionObject3D:
						var co := o as CollisionObject3D
						var sid: int = h.shape
						var owner_id := co.shape_find_owner(sid)
						var sh := co.shape_owner_get_shape(owner_id, co.shape_owner_get_shape_index(owner_id, sid)) if owner_id >= 0 else null
						var xf := co.global_transform * co.shape_owner_get_transform(owner_id) if owner_id >= 0 else Transform3D()
						n += " shape#%d %s at %s" % [sid, str(sh.get_class()) + ((" " + str(sh.size)) if sh is BoxShape3D else "") + ((" r=%.2f h=%.2f" % [sh.radius, sh.height]) if sh is CylinderShape3D else "") if sh else "?", str(xf.origin.snapped(Vector3(0.01, 0.01, 0.01)))]
				names.append(n)
			print("[dbg] touching: ", names)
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
				if args.has("onroad") and m.has_method("count_on_road"):
					m.count_on_road(true)
		print("[autotest] t=%.0f fps=%d speed=%.0f km/h gear=%s rpm=%.0f pos=(%.0f, %.1f, %.0f) region=%s chunks=%d jobs=%d hour=%.1f weather=%s" % [
			t, Engine.get_frames_per_second(), p.speed_kmh(), p.gear_label(), p.rpm, p.global_position.x, p.global_position.y, p.global_position.z,
			game.current_region, cm.chunks.size(), cm.jobs.size(), WorldEnv.hour, WorldEnv.weather])
		if args.has("census") and t > 10.0 and not args.has("_census_done"):
			args["_census_done"] = true
			_census()
		if args.has("tris") and t > 10.0 and not args.has("_tris_done"):
			args["_tris_done"] = true
			_tri_report()
		if args.has("perf"):
			print("[perf] gpu=%.2fms draws=%d objects=%d prims=%dk process=%.1fms physics=%.1fms avg_frame=%.1fms worst_frame=%.1fms scale=%.2f nodes=%d" % [
				_gpu_sum / maxf(_gpu_n, 1), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				_proc_sum / maxf(_pp_n, 1) * 1000.0,
				_phys_sum / maxf(_pp_n, 1) * 1000.0,
				_sum_dt / maxf(_n_dt, 1) * 1000.0, _max_dt * 1000.0,
				get_viewport().scaling_3d_scale, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
			var vr := get_viewport().get_viewport_rid()
			print("[draws] visible=%d shadow=%d canvas=%d objects_visible=%d" % [
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME),
				RenderingServer.viewport_get_render_info(vr, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)])
			var parts: Array = []
			var keys := Prof.acc.keys()
			keys.sort_custom(func(x, y): return Prof.acc[x] > Prof.acc[y])
			for k in keys:
				parts.append("%s=%.2f" % [k, Prof.acc[k] / 1000.0 / maxf(_frames_prof, 1)])
			print("[cpu] render_cpu=%.2fms %s" % [_rcpu_sum / maxf(_gpu_n, 1), " ".join(parts)])
			Prof.acc.clear()
			_frames_prof = 0
			_proc_sum = 0.0
			_phys_sum = 0.0
			_pp_n = 0
			_rcpu_sum = 0.0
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
## Dev: node census (what the engine has to process every frame).
func _census() -> void:
	var counts := {}
	var playing := 0
	var players := 0
	for n in get_tree().root.find_children("*", "", true, false):
		var c := n.get_class()
		counts[c] = counts.get(c, 0) + 1
		if n is AudioStreamPlayer or n is AudioStreamPlayer3D:
			players += 1
			if n.playing:
				playing += 1
	var keys := counts.keys()
	keys.sort_custom(func(a, b): return counts[a] > counts[b])
	var parts: Array = []
	for k in keys.slice(0, 14):
		parts.append("%s=%d" % [k, counts[k]])
	print("[census] audio players=%d playing=%d | %s" % [players, playing, " ".join(parts)])
	# per-subsystem node counts / visible mesh instances
	var subs := {"chunks": game.chunk_manager, "hud": game.hud}
	for m in game.managers:
		subs[(m.get_script() as Script).resource_path.get_file().get_basename()] = m
	var out: Array = []
	for k in subs:
		var root: Node = subs[k]
		var nodes := root.find_children("*", "", true, false)
		var meshes := 0
		for n in nodes:
			if n is VisualInstance3D and (n as VisualInstance3D).is_visible_in_tree():
				meshes += 1
		out.append("%s=%d/%d" % [k, nodes.size(), meshes])
		if args.get("census") == k:
			var names := {}
			for n in nodes:
				var nm := "%s:%s" % [n.get_class(), String(n.name).rstrip("0123456789").left(16)]
				names[nm] = names.get(nm, 0) + 1
			print("[census] ", k, " ", names)
	print("[census] nodes/visuals per system: ", " ".join(out))
	# what is inside the camera frustum, grouped by node name, weighted by surfaces
	var cam := get_viewport().get_camera_3d()
	var ids := RenderingServer.instances_cull_convex(cam.get_frustum(), get_viewport().world_3d.scenario)
	var groups := {}
	var total := 0
	for id in ids:
		var o = instance_from_id(id)
		if not (o is GeometryInstance3D) or not (o as Node3D).is_visible_in_tree():
			continue
		var gi := o as GeometryInstance3D
		if gi.visibility_range_end > 0.0 and cam.global_position.distance_to(gi.global_transform * gi.get_aabb().get_center()) > gi.visibility_range_end:
			continue
		var surf := 1
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh:
			surf = (gi as MeshInstance3D).mesh.get_surface_count()
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh and (gi as MultiMeshInstance3D).multimesh.mesh:
			surf = (gi as MultiMeshInstance3D).multimesh.mesh.get_surface_count()
		var key := String(gi.name)
		if key.begins_with("@"):
			key = gi.get_class() + "<" + String(gi.get_parent().name).left(12)
		key = key.rstrip("0123456789")
		groups[key] = groups.get(key, 0) + surf
		total += surf
	var gk := groups.keys()
	gk.sort_custom(func(a, b): return groups[a] > groups[b])
	var gp: Array = []
	for k in gk.slice(0, 22):
		gp.append("%s=%d" % [k, groups[k]])
	print("[census] in-frustum surfaces=%d | %s" % [total, " ".join(gp)])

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
