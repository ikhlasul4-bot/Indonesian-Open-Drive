class_name ChunkJob
extends RefCounted
## Builds one world chunk at a given LOD in small resumable stages.
## compute stages only touch plain data (ChunkData), so they can run on a
## worker thread (desktop/Android) or be time-sliced on the main thread (web).
## instantiate() creates the scene nodes and must run on the main thread.

const SIZE := 256.0
const RES := [64, 16, 8]          # terrain quads per side for LOD 0/1/2

var coord: Vector2i
var lod := 0
var cd: ChunkData
var stage := 0
var done := false
var cancelled := false
var task_id := -1
var _row := 0
var _terrain: Terrain
var _roads: RoadNetwork
var _lots: WorldLots
var _density := 1.0
var _rng := RandomNumberGenerator.new()

func _init(c: Vector2i, level: int, terrain: Terrain, roads: RoadNetwork, lots: WorldLots, density: float) -> void:
	coord = c
	lod = level
	_terrain = terrain
	_roads = roads
	_lots = lots
	_density = density
	cd = ChunkData.new()
	cd.coord = c
	cd.lod = level
	cd.origin = Vector2(c.x * SIZE, c.y * SIZE)
	cd.size = SIZE
	cd.terrain_res = RES[level]
	var n := cd.terrain_res + 1
	cd.heights.resize(n * n)
	cd.colors.resize(n * n)
	_rng.seed = hash(c) + level * 7919

## Runs one stage. Returns true when everything is computed.
func run_stage() -> bool:
	if cancelled:
		done = true
		return true
	match stage:
		0:
			var n := cd.terrain_res + 1
			var rows := 9 if lod == 0 else n
			var r1 := mini(_row + rows, n)
			_terrain.fill_grid(cd.origin, SIZE / cd.terrain_res, n, cd.heights, cd.colors, _row, r1)
			_row = r1
			if _row >= n:
				stage = 1
		1:
			_build_terrain_mesh()
			stage = 2
		2:
			RoadBuilder.build(cd, _roads, _terrain, lod)
			stage = 3
		3:
			if lod <= 1:
				_paddies()
			stage = 4
		4:
			_buildings()
			stage = 5
		5:
			_vegetation()
			stage = 6
		6:
			_merge_kits()
			stage = 7
		_:
			done = true
	return done

## Kits that share a material are merged so each costs one draw call:
## sidewalks / plazas (concrete) and street furniture join the buildings,
## paddy dikes join the terrain.
func _merge_kits() -> void:
	for key in ["concrete", "furniture"]:
		if cd.kits.has(key):
			var k: MeshKit = cd.kits[key]
			if not k.is_empty():
				cd.kit("bld").append_kit(k)
			cd.kits.erase(key)
	if cd.kits.has("terrain_detail") and cd.terrain_kit != null:
		cd.terrain_kit.append_kit(cd.kits["terrain_detail"])
		cd.kits.erase("terrain_detail")

func compute_all() -> void:
	while not run_stage():
		pass

# ------------------------------------------------------------------ terrain
func _build_terrain_mesh() -> void:
	var res := cd.terrain_res
	var n := res + 1
	var step := SIZE / res
	var kit := MeshKit.new()
	var hmin := 1e9
	var hmax := -1e9
	for j in n:
		for i in n:
			var h := cd.heights[j * n + i]
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
			var hl := cd.heights[j * n + maxi(i - 1, 0)]
			var hr := cd.heights[j * n + mini(i + 1, res)]
			var hd := cd.heights[maxi(j - 1, 0) * n + i]
			var hu := cd.heights[mini(j + 1, res) * n + i]
			var dx := (hr - hl) / (step * (2.0 if i > 0 and i < res else 1.0))
			var dz := (hu - hd) / (step * (2.0 if j > 0 and j < res else 1.0))
			var nrm := Vector3(-dx, 1.0, -dz).normalized()
			kit.add_vertex(Vector3(cd.origin.x + i * step, h, cd.origin.y + j * step), nrm, cd.colors[j * n + i])
	for j in res:
		for i in res:
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			# alternate the diagonal for a less regular look
			if (i + j) % 2 == 0:
				kit.indices.append_array([a, b, d, a, d, c])
			else:
				kit.indices.append_array([a, b, c, b, d, c])
	# skirts hide cracks between neighbouring chunks of different LOD
	var skirt := 4.0 + step * 0.5
	var border := []
	for i in n: border.append(i)                         # north edge (j = 0)
	for j in range(1, n): border.append(j * n + res)     # east edge
	for i in range(res - 1, -1, -1): border.append(res * n + i)   # south edge
	for j in range(res - 1, 0, -1): border.append(j * n)          # west edge
	border.append(0)
	for k in border.size() - 1:
		var ia: int = border[k]
		var ib: int = border[k + 1]
		var pa := kit.verts[ia]
		var pb := kit.verts[ib]
		var col := cd.colors[ia].darkened(0.2)
		var center := Vector3(cd.origin.x + SIZE * 0.5, (pa.y + pb.y) * 0.5, cd.origin.y + SIZE * 0.5)
		var out := ((pa + pb) * 0.5 - center)
		out.y = 0
		kit.add_quad_n(pa, pb, pb - Vector3(0, skirt, 0), pa - Vector3(0, skirt, 0), out.normalized(), col)
	cd.terrain_kit = kit
	cd.min_h = hmin
	cd.max_h = hmax
	cd.has_sea = hmin < _terrain.sea_level + 0.5
	if cd.has_sea:
		var y := _terrain.sea_level
		var o := cd.origin
		cd.kit("sea").add_quad_n(Vector3(o.x, y, o.y), Vector3(o.x + SIZE, y, o.y), Vector3(o.x + SIZE, y, o.y + SIZE), Vector3(o.x, y, o.y + SIZE), Vector3.UP, Color(1, 1, 1))

# ------------------------------------------------------------------ paddies
func _paddies() -> void:
	var cs := Terrain.PADDY_CELL
	var c0 := _terrain.paddy_cell(cd.origin.x, cd.origin.y)
	var c1 := _terrain.paddy_cell(cd.origin.x + SIZE - 0.01, cd.origin.y + SIZE - 0.01)
	var water := cd.kit("paddy_water")
	var rice := cd.kit("rice")
	var dike := cd.kit("terrain_detail")
	var rect := Rect2(cd.origin, Vector2(SIZE, SIZE))
	for cx in range(c0.x, c1.x + 1):
		for cz in range(c0.y, c1.y + 1):
			var cell := Vector2i(cx, cz)
			var center := Vector2((cx + 0.5) * cs.x, (cz + 0.5) * cs.y)
			if not rect.has_point(center):
				continue
			if _terrain.landuse(center.x, center.y) != Terrain.Use.PADDY:
				continue
			var x0 := cx * cs.x + Terrain.PADDY_DIKE
			var x1 := (cx + 1) * cs.x - Terrain.PADDY_DIKE
			var z0 := cz * cs.y + Terrain.PADDY_DIKE
			var z1 := (cz + 1) * cs.y - Terrain.PADDY_DIKE
			var blocked := false
			for p in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1), Vector2(x0, z1), center]:
				if _roads.road_influence(p.x, p.y).y > 0.02:
					blocked = true
					break
			if blocked:
				continue
			var h := _terrain.paddy_cell_height(cell) - 0.25
			var stage_i := _terrain.paddy_stage(cell)
			var wy := h + 0.06
			if lod <= 1:
				_dikes(dike, cx, cz, h)
			if stage_i <= 2:
				water.add_quad_n(Vector3(x0, wy, z0), Vector3(x1, wy, z0), Vector3(x1, wy, z1), Vector3(x0, wy, z1), Vector3.UP, Color(1, 1, 1))
			if stage_i >= 1 and stage_i <= 3 and lod == 0:
				var tall = [0.0, 0.45, 0.85, 0.95][stage_i]
				var col: Color = Terrain.CROP_COLORS[stage_i]
				# Shell layers cost overdraw (every layer discards most pixels), so
				# lower presets use fewer: Low 3, Medium 4, High 5, UHD 6.
				var layers := clampi(int(2.0 + _density * 4.0), 3, 6)
				for k in layers:
					var f := float(k + 1) / layers
					var y = wy + f * tall
					var c := Color(col.r, col.g, col.b, f)
					rice.add_quad_n(Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1), Vector3.UP, c)
			elif stage_i == 0 and lod == 0:
				var z := z0 + 1.6
				while z < z1 - 1.4:
					var x := x0 + 1.6
					while x < x1 - 1.4:
						cd.add_instance("rice_seedling", Transform3D(Basis(), Vector3(x, wy - 0.02, z)))
						x += 3.0
					z += 3.0
			var r := _rng.randf()
			if lod == 0 and (stage_i == 0 or stage_i == 3) and r < 0.3:
				var n_f := 1 + _rng.randi() % 2
				for k in n_f:
					var fp := Vector3(_rng.randf_range(x0 + 2, x1 - 2), wy, _rng.randf_range(z0 + 2, z1 - 2))
					cd.spots.append({"type": "farmer", "pos": fp, "yaw": _rng.randf() * TAU, "radius": 3.0})
			if lod == 0 and r > 0.88:
				var corner := Vector3(x0 - Terrain.PADDY_DIKE * 0.5, h + 0.2, z0 - Terrain.PADDY_DIKE * 0.5)
				cd.add_instance(["coconut_a", "coconut_b", "coconut_c"][_rng.randi() % 3], _tree_xf(corner, 0.8, 1.2))
				cd.trunks.append([corner, 0.25, 4.0])

## Raised earth bunds (pematang) on the west and north edge of a paddy cell;
## neighbouring cells supply the other two, so every edge gets one bund.
func _dikes(k: MeshKit, cx: int, cz: int, h: float) -> void:
	var cs := Terrain.PADDY_CELL
	var w := Terrain.PADDY_DIKE * 0.9
	var top := h + 0.38
	var bot := h - 0.2
	var grass := Color(0.27, 0.4, 0.12)
	var side := Color(0.33, 0.3, 0.2)
	var x0 := cx * cs.x
	var z0 := cz * cs.y
	# west bund (along z)
	_bund(k, Vector3(x0 - w * 0.5, 0, z0), Vector3(x0 - w * 0.5, 0, z0 + cs.y), w, top, bot, grass, side)
	# north bund (along x)
	_bund(k, Vector3(x0, 0, z0 - w * 0.5), Vector3(x0 + cs.x, 0, z0 - w * 0.5), w, top, bot, grass, side)

func _bund(k: MeshKit, a: Vector3, b: Vector3, w: float, top: float, bot: float, grass: Color, side: Color) -> void:
	var d := (b - a).normalized()
	var l := Vector3(d.z, 0, -d.x) * w * 0.5
	var lt := l * 0.7    # slightly narrower crown
	var a_t := Vector3(a.x, top, a.z)
	var b_t := Vector3(b.x, top, b.z)
	var a_b := Vector3(a.x, bot, a.z)
	var b_b := Vector3(b.x, bot, b.z)
	k.add_quad_n(a_t + lt, b_t + lt, b_t - lt, a_t - lt, Vector3.UP, grass)
	k.add_quad_n(a_b + l, b_b + l, b_t + lt, a_t + lt, l.normalized(), side)
	k.add_quad_n(a_t - lt, b_t - lt, b_b - l, a_b - l, -l.normalized(), side)

# ------------------------------------------------------------------ buildings
func _buildings() -> void:
	for lot in _lots.by_chunk.get(coord, []):
		BuildingFactory.build_lot(cd, lot, 0 if lod == 0 else 1)
	if lod == 0:
		for poi in _lots.pois_by_chunk.get(coord, []):
			PoiFactory.build(cd, poi, _roads, _terrain)
	elif lod == 1:
		for poi in _lots.pois_by_chunk.get(coord, []):
			var xf := Transform3D(Basis(Vector3.UP, poi["yaw"]), poi["pos"])
			if poi["type"] != "toll_plaza":
				cd.kit("bld").add_box(xf * Transform3D(Basis(), Vector3(0, 3.0, 0)), Vector3(poi["w"] * 0.6, 6.0, poi["d"] * 0.5), Color(0.9, 0.9, 0.88))

# ------------------------------------------------------------------ vegetation
func _tree_xf(p: Vector3, smin: float, smax: float) -> Transform3D:
	var s := _rng.randf_range(smin, smax)
	var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.15), s))
	return Transform3D(b, p)

func _vegetation() -> void:
	if lod >= 2:
		return
	var step := (7.0 if lod == 0 else 14.0) / sqrt(maxf(_density, 0.1))
	var trunks := 0
	var z := cd.origin.y + _rng.randf() * step
	while z < cd.origin.y + SIZE:
		var x := cd.origin.x + _rng.randf() * step
		while x < cd.origin.x + SIZE:
			var px := x + _rng.randf_range(-0.45, 0.45) * step
			var pz := z + _rng.randf_range(-0.45, 0.45) * step
			x += step
			if px < cd.origin.x or pz < cd.origin.y or px >= cd.origin.x + SIZE or pz >= cd.origin.y + SIZE:
				continue
			var use := _terrain.landuse(px, pz)
			var species := _pick_species(use, px, pz)
			if species == "":
				continue
			var clearance := _roads.road_influence(px, pz).z
			var need := 3.5 if species.begins_with("tree") or species.begins_with("coconut") or species == "pine" or species == "bamboo" else 1.2
			if species == "tea_row":
				need = 1.5
				if clearance > 160.0:
					continue
			if clearance < need:
				continue
			if _lots.is_occupied(px, pz):
				continue
			var h := _terrain.height(px, pz)
			if h < _terrain.sea_level + 0.4:
				continue
			if lod == 1:
				if species.begins_with("coconut"):
					species = "palm_far"
				elif species.begins_with("tree") or species == "pine" or species == "bamboo":
					species = "tree_far"
				else:
					continue
			var xf: Transform3D
			if species == "tea_row":
				xf = Transform3D(Basis(Vector3.UP, 0.0).scaled(Vector3(1, _rng.randf_range(0.85, 1.1), 1)), Vector3(px, h - 0.05, pz))
			else:
				xf = _tree_xf(Vector3(px, h - 0.1, pz), 0.75, 1.3)
			cd.add_instance(species, xf)
			if lod == 0 and VegetationFactory.has_trunk_collision(species) and trunks < 450:
				cd.trunks.append([Vector3(px, h, pz), 0.3, 4.0])
				trunks += 1
		z += step

func _pick_species(use: int, x: float, z: float) -> String:
	var r := _rng.randf()
	match use:
		Terrain.Use.GARDEN:
			if r < 0.22: return ["coconut_a", "coconut_b", "coconut_c"][_rng.randi() % 3]
			if r < 0.42: return "banana"
			if r < 0.52: return "tree_mango"
			if r < 0.56: return "bamboo"
			if r < 0.66: return "shrub"
			if r < 0.78: return "grass_tall"
			return ""
		Terrain.Use.VILLAGE:
			if r < 0.12: return ["coconut_a", "coconut_b"][_rng.randi() % 2]
			if r < 0.22: return "banana"
			if r < 0.3: return "tree_mango"
			if r < 0.36: return "shrub_flower"
			if r < 0.38: return "tree_rain"
			return ""
		Terrain.Use.FOREST:
			var nh := _terrain.natural_height(x, z)
			if nh > 260.0 and r < 0.35: return "pine"
			if r < 0.4: return "tree_forest"
			if r < 0.62: return "tree_forest_b"
			if r < 0.68: return "bamboo"
			if r < 0.74: return "banana"
			if r < 0.84: return "shrub"
			return ""
		Terrain.Use.TEA:
			if fposmod(x, 2.2) < 0.9 and r < 0.95:
				return "tea_row"
			if r > 0.985: return "tree_mango"
			return ""
		Terrain.Use.GRASS:
			if r < 0.25: return "grass_tall"
			if r < 0.29: return "tree_rain"
			if r < 0.33: return "tree_mango"
			return ""
		Terrain.Use.SUBURB:
			if r < 0.06: return "tree_mango"
			if r < 0.12: return "palm_small"
			if r < 0.2: return "shrub_flower"
			return ""
		Terrain.Use.URBAN:
			if r < 0.03: return "tree_rain"
			if r < 0.06: return "palm_small"
			return ""
		Terrain.Use.BEACH:
			if r < 0.16: return "coconut_c"
			if r < 0.2: return "coconut_b"
			if r < 0.3: return "grass_tall"
			return ""
	return ""

# ------------------------------------------------------------------ nodes
func instantiate(lod_scale: float, shadows: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d_L%d" % [coord.x, coord.y, lod]
	# terrain
	var tm := MeshInstance3D.new()
	tm.name = "Terrain"
	tm.mesh = cd.terrain_kit.commit(null, Mats.terrain())
	tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if lod > 0 or not shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(tm)
	if lod == 0:
		_add_collision(root)
	# merged kits
	for key in cd.kits:
		var kit: MeshKit = cd.kits[key]
		if kit.is_empty():
			continue
		var mi := MeshInstance3D.new()
		mi.name = key
		mi.mesh = kit.commit(null, _material_for(key))
		var shadow = shadows and key in ["bld", "furniture"] and lod == 0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key == "rice":
			mi.visibility_range_end = 260.0 * lod_scale
			mi.visibility_range_end_margin = 20.0
		root.add_child(mi)
	# instanced vegetation / props
	for species in cd.instances:
		var list: Array = cd.instances[species]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = VegetationFactory.mesh(species)
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + species
		mmi.multimesh = mm
		var vr := VegetationFactory.view_range(species) * lod_scale
		if lod == 0:
			mmi.visibility_range_end = vr
			mmi.visibility_range_end_margin = 15.0
		var big = species.begins_with("tree") or species.begins_with("coconut") or species in ["pine", "bamboo", "parked_car"]
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (shadows and big and lod == 0) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mmi)
	# signs and shop names
	if lod == 0:
		for l in cd.labels:
			var lab := Label3D.new()
			lab.text = l[0]
			lab.transform = l[1]
			lab.font_size = l[2]
			lab.modulate = l[3]
			lab.pixel_size = l[4]
			lab.outline_size = 0
			lab.double_sided = false
			lab.visibility_range_end = 110.0 * lod_scale
			lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			root.add_child(lab)
	return root

func _material_for(key: String) -> Material:
	if key.begins_with("road_"):
		var cname := key.substr(5)
		if cname == "junction":
			return Mats.road("junction", [], Color(0.19, 0.19, 0.2), 0.35)
		var c: Dictionary = _roads.classes.get(cname, {})
		var a: Array = c.get("asphalt", [0.19, 0.19, 0.2])
		var probe := RoadEdge.new()
		probe.setup_class(cname, c)
		return Mats.road(cname, probe.marking_lines(), Color(a[0], a[1], a[2]), float(c.get("wear", 0.4)))
	match key:
		"zebra": return Mats.zebra()
		"water", "paddy_water": return Mats.water()
		"sea": return Mats.sea()
		"rice": return Mats.rice()
		"terrain_detail": return Mats.terrain()
		"concrete", "furniture": return Mats.building()
	return Mats.building()

func _add_collision(root: Node3D) -> void:
	var res := cd.terrain_res
	var n := res + 1
	var step := SIZE / res
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	ground.collision_mask = 0
	ground.set_meta("surface", "grass")
	var hs := HeightMapShape3D.new()
	hs.map_width = n
	hs.map_depth = n
	var data := PackedFloat32Array()
	data.resize(n * n)
	for i in n * n:
		data[i] = cd.heights[i] / step
	hs.map_data = data
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3(step, step, step)
	cs.position = Vector3(cd.origin.x + SIZE * 0.5, 0.0, cd.origin.y + SIZE * 0.5)
	ground.add_child(cs)
	root.add_child(ground)
	if not cd.road_tris.is_empty():
		var road := StaticBody3D.new()
		road.name = "RoadSurface"
		road.collision_layer = 1
		road.collision_mask = 0
		road.set_meta("surface", "asphalt")
		var cps := ConcavePolygonShape3D.new()
		cps.backface_collision = true
		cps.set_faces(cd.road_tris)
		var rcs := CollisionShape3D.new()
		rcs.shape = cps
		road.add_child(rcs)
		root.add_child(road)
	if not cd.boxes.is_empty() or not cd.trunks.is_empty():
		var props := StaticBody3D.new()
		props.name = "Props"
		props.collision_layer = 4
		props.collision_mask = 0
		for b in cd.boxes:
			var shape := BoxShape3D.new()
			shape.size = b[1]
			var s := CollisionShape3D.new()
			s.shape = shape
			s.transform = b[0]
			props.add_child(s)
		var trunk_shape := CylinderShape3D.new()
		trunk_shape.radius = 0.3
		trunk_shape.height = 4.0
		for t in cd.trunks:
			var s2 := CollisionShape3D.new()
			s2.shape = trunk_shape
			s2.position = (t[0] as Vector3) + Vector3(0, 2.0, 0)
			props.add_child(s2)
		root.add_child(props)
