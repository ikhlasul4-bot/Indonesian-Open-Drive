class_name ChunkManager
extends Node3D
## Streams the world in 256 m chunks around a focus point.
## - LOD0 (full detail + collision) within detail_radius,
##   LOD1 (simplified) up to detail_radius + 2, LOD2 (terrain/roads) to view_radius.
## - Separate load/unload radii (hysteresis) so chunks don't thrash at borders.
## - The old version of a chunk stays visible until its replacement is ready,
##   so LOD swaps never open holes.
## - Work is prioritised by distance to a point predicted ahead of the player.
## - Uses WorkerThreadPool where threads exist, otherwise time-slices on the
##   main thread with a per-frame budget (web builds).
## Chunks never store progression: they only reference deterministic data.

signal chunk_loaded(coord: Vector2i, lod: int, data: ChunkData)
signal chunk_unloaded(coord: Vector2i)

const SIZE := 256.0

var terrain: Terrain
var roads: RoadNetwork
var lots: WorldLots
var detail_radius := 1
var view_radius := 4
var budget_ms := 5.0
var use_threads := false
var max_parallel := 2

var chunks: Dictionary = {}       # Vector2i -> {node, lod, data}
var jobs: Dictionary = {}         # Vector2i -> ChunkJob (in progress)
var _focus := Vector3.ZERO
var _predicted := Vector3.ZERO
var _pending_finalize: Array = []
var stats := {"loaded": 0, "jobs": 0, "built_total": 0, "last_build_ms": 0.0}

func setup(t: Terrain, r: RoadNetwork, l: WorldLots) -> void:
	terrain = t
	roads = r
	lots = l
	use_threads = OS.has_feature("threads") and not OS.has_feature("web") and OS.get_processor_count() > 1
	max_parallel = clampi(OS.get_processor_count() - 1, 1, 3)
	apply_settings()

func apply_settings() -> void:
	detail_radius = int(Settings.gfx("detail_radius"))
	view_radius = int(Settings.gfx("view_radius"))
	budget_ms = 4.0 if Settings.is_constrained_device() else 6.0

static func coord_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / SIZE), floori(p.z / SIZE))

func chunk_center(c: Vector2i) -> Vector3:
	return Vector3((c.x + 0.5) * SIZE, 0, (c.y + 0.5) * SIZE)

func desired_lod(c: Vector2i, center: Vector2i) -> int:
	var d := maxi(absi(c.x - center.x), absi(c.y - center.y))
	if d <= detail_radius:
		return 0
	if d <= detail_radius + 2:
		return 1
	if d <= view_radius:
		return 2
	return -1

## True when the chunk under `p` has collision (LOD0) ready.
func is_ready_at(p: Vector3) -> bool:
	var c := coord_of(p)
	return chunks.has(c) and chunks[c]["lod"] == 0

func update_focus(pos: Vector3, velocity: Vector3) -> void:
	_focus = pos
	_predicted = pos + velocity * 2.5

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("chunks", _pt)

func _process_body(_delta: float) -> void:
	if terrain == null:
		return
	var center := coord_of(_focus)
	var bounds: Array = terrain.layout.get("bounds", [-4000, -4000, 4000, 4000])
	var cmin := coord_of(Vector3(bounds[0], 0, bounds[1]))
	var cmax := coord_of(Vector3(bounds[2], 0, bounds[3]))
	# 1) schedule wanted chunks
	var wanted := {}
	for dx in range(-view_radius, view_radius + 1):
		for dz in range(-view_radius, view_radius + 1):
			var c := center + Vector2i(dx, dz)
			if c.x < cmin.x - 1 or c.y < cmin.y - 1 or c.x > cmax.x + 1 or c.y > cmax.y + 1:
				continue
			var lod := desired_lod(c, center)
			if lod < 0:
				continue
			wanted[c] = lod
			var have: int = chunks[c]["lod"] if chunks.has(c) else -1
			if have != lod and not jobs.has(c):
				# Keep existing detail a little longer when moving away (hysteresis)
				if have >= 0 and have < lod and _dist(c, center) <= detail_radius + (1 if have == 0 else 3):
					continue
				jobs[c] = ChunkJob.new(c, lod, terrain, roads, lots, float(Settings.gfx("vegetation_density")))
			elif jobs.has(c) and jobs[c].lod != lod and not jobs[c].done and jobs[c].task_id < 0:
				jobs[c] = ChunkJob.new(c, lod, terrain, roads, lots, float(Settings.gfx("vegetation_density")))
	# 2) unload chunks beyond the unload radius
	for c in chunks.keys():
		if _dist(c, center) > view_radius + 1:
			_unload(c)
	for c in jobs.keys():
		if _dist(c, center) > view_radius + 1:
			jobs[c].cancelled = true
			if jobs[c].task_id < 0:
				jobs.erase(c)
	# 3) do work
	if use_threads:
		_work_threaded()
	else:
		_work_sliced()
	_finalize_ready()
	stats["loaded"] = chunks.size()
	stats["jobs"] = jobs.size()

func _dist(c: Vector2i, center: Vector2i) -> int:
	return maxi(absi(c.x - center.x), absi(c.y - center.y))

func _sorted_jobs() -> Array:
	var list := jobs.values()
	var pc := _predicted
	list.sort_custom(func(a, b):
		var pa: float = (chunk_center(a.coord) - pc).length() * (1.0 + a.lod * 0.6)
		var pb: float = (chunk_center(b.coord) - pc).length() * (1.0 + b.lod * 0.6)
		return pa < pb)
	return list

func _work_sliced() -> void:
	var t0 := Time.get_ticks_usec()
	var budget := int(budget_ms * 1000.0)
	for job in _sorted_jobs():
		while not job.done:
			job.run_stage()
			if Time.get_ticks_usec() - t0 > budget:
				return
		if job.done and not job.cancelled and not _pending_finalize.has(job):
			_pending_finalize.append(job)

func _work_threaded() -> void:
	var running := 0
	for job in jobs.values():
		if job.task_id >= 0:
			if WorkerThreadPool.is_task_completed(job.task_id):
				WorkerThreadPool.wait_for_task_completion(job.task_id)
				job.task_id = -2
				if not job.cancelled and not _pending_finalize.has(job):
					_pending_finalize.append(job)
				elif job.cancelled:
					jobs.erase(job.coord)
			else:
				running += 1
	for job in _sorted_jobs():
		if running >= max_parallel:
			break
		if job.task_id == -1 and not job.done:
			job.task_id = WorkerThreadPool.add_task(job.compute_all, false, "chunk")
			running += 1

func _finalize_ready() -> void:
	# Instantiate at most one or two chunks per frame to avoid hitches.
	var t0 := Time.get_ticks_usec()
	var count := 0
	_pending_finalize.sort_custom(func(a, b): return a.lod < b.lod)
	var max_count := 1 if Settings.is_constrained_device() else 2
	while not _pending_finalize.is_empty() and count < max_count:
		var job: ChunkJob = _pending_finalize.pop_front()
		if job.cancelled or jobs.get(job.coord) != job:
			continue
		var node := job.instantiate(float(Settings.gfx("lod_scale")), bool(Settings.gfx("shadows")))
		add_child(node)
		if chunks.has(job.coord):
			_free_chunk(job.coord)
		chunks[job.coord] = {"node": node, "lod": job.lod, "data": job.cd}
		jobs.erase(job.coord)
		stats["built_total"] += 1
		chunk_loaded.emit(job.coord, job.lod, job.cd)
		count += 1
		if Time.get_ticks_usec() - t0 > 6000:
			break
	stats["last_build_ms"] = (Time.get_ticks_usec() - t0) / 1000.0

func _free_chunk(c: Vector2i) -> void:
	var entry: Dictionary = chunks[c]
	(entry["node"] as Node).queue_free()
	chunks.erase(c)
	chunk_unloaded.emit(c)

func _unload(c: Vector2i) -> void:
	if chunks.has(c):
		_free_chunk(c)

func rebuild_all() -> void:
	for c in chunks.keys():
		_free_chunk(c)
	for j in jobs.values():
		j.cancelled = true
	jobs.clear()
	_pending_finalize.clear()

## Blocks (used during the loading screen only) until the area around `pos` is built.
func prewarm(pos: Vector3, budget_usec: int) -> float:
	update_focus(pos, Vector3.ZERO)
	var t0 := Time.get_ticks_usec()
	_process(0.0)
	while Time.get_ticks_usec() - t0 < budget_usec:
		if jobs.is_empty() and _pending_finalize.is_empty():
			break
		if use_threads:
			_work_threaded()
			OS.delay_msec(1)
		else:
			for job in _sorted_jobs():
				if not job.done:
					job.run_stage()
					break
				elif not _pending_finalize.has(job) and not job.cancelled:
					_pending_finalize.append(job)
		_finalize_ready()
	var total := 0
	var ready := 0
	var center := coord_of(pos)
	for dx in range(-view_radius, view_radius + 1):
		for dz in range(-view_radius, view_radius + 1):
			var c := center + Vector2i(dx, dz)
			if desired_lod(c, center) >= 0:
				total += 1
				if chunks.has(c):
					ready += 1
	return float(ready) / maxf(total, 1)
