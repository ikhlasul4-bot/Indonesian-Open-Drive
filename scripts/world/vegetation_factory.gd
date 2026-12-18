class_name VegetationFactory
extends RefCounted
## Procedural tropical plants used through MultiMesh instancing.
## Several variants per species avoid the "copy-pasted tree" look; instances
## are also randomly scaled/rotated. Vertex alpha = wind sway weight.

static var _meshes: Dictionary = {}

const TRUNK := Color(0.42, 0.34, 0.25, 0.0)
const PALM_TRUNK := Color(0.55, 0.47, 0.37, 0.0)

static func mesh(species: String) -> Mesh:
	if _meshes.has(species):
		return _meshes[species]
	var kit := MeshKit.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = species.hash()
	var mat: Material = Mats.foliage()
	match species:
		"coconut_a": _coconut(kit, rng, 0.35)
		"coconut_b": _coconut(kit, rng, -0.2)
		"coconut_c": _coconut(kit, rng, 0.6)
		"banana": _banana(kit, rng)
		"tree_mango": _broadleaf(kit, rng, 5.5, 3.2, Color(0.2, 0.36, 0.12))
		"tree_rain": _rain_tree(kit, rng)
		"tree_forest": _broadleaf(kit, rng, 11.0, 4.2, Color(0.15, 0.3, 0.1))
		"tree_forest_b": _broadleaf(kit, rng, 8.0, 3.6, Color(0.22, 0.34, 0.1))
		"pine": _pine(kit, rng)
		"bamboo": _bamboo(kit, rng)
		"shrub": _shrub(kit, rng, Color(0.2, 0.38, 0.12))
		"shrub_flower": _shrub(kit, rng, Color(0.25, 0.4, 0.14), true)
		"palm_small": _palm_small(kit, rng)
		"tea_row": _tea_row(kit, rng)
		"grass_tall": _grass(kit, rng)
		"rice_seedling": _seedlings(kit, rng)
		"tree_far": _far_tree(kit, Color(0.17, 0.3, 0.1))
		"palm_far": _far_palm(kit)
		"parked_motor":
			var m := TrafficFactory.motorcycle_mesh(Color(0.1, 0.1, 0.12), false)
			_meshes[species] = m
			return m
		"parked_car":
			var m2 := TrafficFactory.parked_car_mesh()
			_meshes[species] = m2
			return m2
		_: _shrub(kit, rng, Color(0.2, 0.38, 0.12))
	if species in ["tea_row", "tree_far", "palm_far"]:
		mat = Mats.foliage_stiff()
	var m := kit.commit(null, mat)
	_meshes[species] = m
	return m

## Recommended visibility range (metres) per species at LOD scale 1.
static func view_range(species: String) -> float:
	match species:
		"grass_tall", "rice_seedling", "shrub", "shrub_flower", "parked_motor": return 110.0
		"tea_row", "banana", "palm_small", "parked_car": return 220.0
		"bamboo": return 300.0
	return 520.0

static func has_trunk_collision(species: String) -> bool:
	return species in ["coconut_a", "coconut_b", "coconut_c", "tree_mango", "tree_rain", "tree_forest", "tree_forest_b", "pine"]

# ------------------------------------------------------------------ species
static func _coconut(kit: MeshKit, rng: RandomNumberGenerator, lean: float) -> void:
	var h := 10.0
	var segs := 8
	var prev := Vector3.ZERO
	var dir := Vector3(lean * 0.12, 1, 0).normalized()
	var pts := [prev]
	for i in segs:
		var t := float(i + 1) / segs
		var p := Vector3(lean * 1.6 * t * t, h * t, 0)
		pts.append(p)
	for i in segs:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var r0 := lerpf(0.2, 0.14, float(i) / segs)
		var r1 := lerpf(0.2, 0.14, float(i + 1) / segs)
		var col := PALM_TRUNK.darkened(0.08 * (i % 2))
		col.a = float(i) / segs * 0.25
		kit.add_cylinder_between(a, b, r0, r1, 7, col)
	var top: Vector3 = pts[segs]
	# fronds
	var n_fronds := 12
	for f in n_fronds:
		var ang := TAU * f / n_fronds + rng.randf() * 0.3
		var droop := rng.randf_range(0.6, 1.4)
		var length := rng.randf_range(3.6, 4.6)
		var d := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-d.z, 0, d.x)
		var prev_c := top
		for k in 6:
			var t0 := float(k) / 6.0
			var t1 := float(k + 1) / 6.0
			var c0 := top + d * length * t0 + Vector3(0, 0.6 * t0 - droop * t0 * t0 * 2.2, 0)
			var c1 := top + d * length * t1 + Vector3(0, 0.6 * t1 - droop * t1 * t1 * 2.2, 0)
			var w0 := 0.9 * sin(PI * clampf(t0 + 0.08, 0, 1))
			var w1 := 0.9 * sin(PI * clampf(t1 + 0.08, 0, 1))
			var col := Color(0.28, 0.45, 0.13).lerp(Color(0.4, 0.5, 0.15), t1 * 0.5)
			col.a = 0.4 + t1 * 0.6
			# V-shaped leaflet surface
			kit.add_quad(c0, c1, c1 + side * w1 - Vector3(0, w1 * 0.3, 0), c0 + side * w0 - Vector3(0, w0 * 0.3, 0), col)
			kit.add_quad(c0 - side * w0 - Vector3(0, w0 * 0.3, 0), c1 - side * w1 - Vector3(0, w1 * 0.3, 0), c1, c0, col)
			prev_c = c1
	# coconuts
	for i in 5:
		var a := TAU * i / 5.0
		var c := Color(0.4, 0.45, 0.12, 0.3)
		kit.add_sphere(top + Vector3(cos(a) * 0.3, -0.35, sin(a) * 0.3), Vector3(0.17, 0.2, 0.17), 3, 5, c)

static func _banana(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	var stem := Color(0.42, 0.5, 0.2, 0.0)
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 1.1, 0)), 0.16, 0.12, 2.2, 6, stem, false)
	for i in 7:
		var ang := TAU * i / 7.0 + rng.randf() * 0.4
		var d := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-d.z, 0, d.x)
		var base := Vector3(0, 2.1, 0)
		var lift := rng.randf_range(0.6, 1.4)
		var prev_c := base
		for k in 4:
			var t1 := float(k + 1) / 4.0
			var c1 := base + d * 2.2 * t1 + Vector3(0, lift * t1 - t1 * t1 * 1.9, 0)
			var w0 := 0.45 * sin(PI * clampf(float(k) / 4.0 + 0.1, 0, 1))
			var w1 := 0.45 * sin(PI * clampf(t1, 0, 0.95))
			var col := Color(0.32, 0.55, 0.16).darkened(0.1 * (i % 2))
			col.a = 0.3 + t1 * 0.7
			kit.add_quad(prev_c - side * w0, prev_c + side * w0, c1 + side * w1, c1 - side * w1, col)
			prev_c = c1

static func _canopy(kit: MeshKit, rng: RandomNumberGenerator, center: Vector3, radius: float, col: Color, blobs := 6) -> void:
	for i in blobs:
		var o := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 0.6), rng.randf_range(-1, 1)) * radius * 0.55
		var r := radius * rng.randf_range(0.5, 0.75)
		var c := col.lightened(rng.randf_range(-0.05, 0.12))
		c.a = 0.5
		kit.add_sphere(center + o, Vector3(r, r * 0.8, r), 4, 7, c)

static func _broadleaf(kit: MeshKit, rng: RandomNumberGenerator, h: float, radius: float, col: Color) -> void:
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, h * 0.35, 0)), 0.3, 0.2, h * 0.7, 7, TRUNK, false)
	for b in 3:
		var a := TAU * b / 3.0 + rng.randf()
		kit.add_beam(Vector3(0, h * 0.5, 0), Vector3(cos(a) * radius * 0.6, h * 0.75, sin(a) * radius * 0.6), 0.14, 0.14, TRUNK)
	_canopy(kit, rng, Vector3(0, h * 0.78, 0), radius, col, 7)

static func _rain_tree(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 2.0, 0)), 0.55, 0.4, 4.0, 8, TRUNK, false)
	for b in 5:
		var a := TAU * b / 5.0 + rng.randf() * 0.5
		kit.add_beam(Vector3(0, 3.6, 0), Vector3(cos(a) * 4.5, 6.2, sin(a) * 4.5), 0.25, 0.25, TRUNK)
	for i in 9:
		var a := TAU * i / 9.0
		var r := rng.randf_range(3.0, 6.5)
		var c := Color(0.2, 0.35, 0.12).lightened(rng.randf_range(-0.05, 0.1))
		c.a = 0.4
		kit.add_sphere(Vector3(cos(a) * r, 7.0 + rng.randf(), sin(a) * r), Vector3(3.2, 1.6, 3.2), 3, 7, c)

static func _pine(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 6.0, 0)), 0.25, 0.08, 12.0, 6, TRUNK, false)
	for i in 5:
		var y := 4.5 + i * 1.7
		var r := 2.6 - i * 0.45
		var c := Color(0.14, 0.27, 0.15)
		c.a = 0.2 + i * 0.12
		kit.add_cylinder(Transform3D(Basis(), Vector3(0, y, 0)), r, 0.2, 2.2, 8, c, true)

static func _bamboo(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf() * 0.8
		var base := Vector3(cos(a) * r, 0, sin(a) * r)
		var top := base * 4.0 + Vector3(0, rng.randf_range(7.0, 11.0), 0) + Vector3(cos(a), 0, sin(a)) * 2.0
		var c := Color(0.45, 0.55, 0.22)
		c.a = 0.0
		var mid := base.lerp(top, 0.5)
		var c2 := c
		c2.a = 0.5
		kit.add_beam(base, mid, 0.09, 0.09, c)
		kit.add_beam(mid, top, 0.07, 0.07, c2)
		var lc := Color(0.35, 0.52, 0.16)
		lc.a = 1.0
		kit.add_sphere(top + Vector3(0, -0.6, 0), Vector3(0.9, 1.6, 0.9), 3, 5, lc)

static func _shrub(kit: MeshKit, rng: RandomNumberGenerator, col: Color, flowers := false) -> void:
	for i in 4:
		var o := Vector3(rng.randf_range(-0.5, 0.5), 0.5 + rng.randf() * 0.3, rng.randf_range(-0.5, 0.5))
		var c := col.lightened(rng.randf() * 0.1)
		c.a = 0.4
		kit.add_sphere(o, Vector3(0.7, 0.6, 0.7), 3, 6, c)
	if flowers:
		for i in 10:
			var fc = [Color(0.9, 0.2, 0.35), Color(0.95, 0.6, 0.1), Color(0.95, 0.95, 0.9)][i % 3]
			fc.a = 0.5
			var p := Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(0.7, 1.1), rng.randf_range(-0.7, 0.7))
			kit.add_sphere(p, Vector3(0.09, 0.09, 0.09), 2, 4, fc)

static func _palm_small(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 1.6, 0)), 0.13, 0.11, 3.2, 6, Color(0.6, 0.55, 0.45, 0.0), false)
	for f in 9:
		var ang := TAU * f / 9.0
		var d := Vector3(cos(ang), 0, sin(ang))
		var side := Vector3(-d.z, 0, d.x)
		var top := Vector3(0, 3.2, 0)
		var tip := top + d * 1.6 + Vector3(0, -0.6, 0)
		var mid := top + d * 0.8 + Vector3(0, 0.25, 0)
		var col := Color(0.25, 0.48, 0.15, 0.8)
		kit.add_quad(top, mid + side * 0.25, tip, mid - side * 0.25, col)
		kit.add_quad(mid - side * 0.25, tip, mid + side * 0.25, top, col)

static func _tea_row(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	# Rounded, clipped hedge: a squashed lofted box 4 m long.
	for i in 4:
		var c := Color(0.2, 0.4, 0.12).lightened(rng.randf() * 0.08)
		c.a = 0.15
		kit.add_sphere(Vector3(0, 0.55, -1.5 + i * 1.0), Vector3(0.65, 0.5, 0.7), 3, 6, c)

static func _grass(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	for i in 10:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var h := rng.randf_range(0.6, 1.2)
		var c := Color(0.45, 0.55, 0.2).lightened(rng.randf() * 0.1)
		c.a = 1.0
		var b := Color(c.r, c.g, c.b, 0.0)
		var side := Vector3(-d.z, 0, d.x) * 0.06
		kit.add_vertex(-side, Vector3.UP, b)
		kit.add_vertex(side, Vector3.UP, b)
		kit.add_vertex(d * 0.25 + Vector3(0, h, 0), Vector3.UP, c)
		var n := kit.vcount()
		kit.indices.append_array([n - 3, n - 1, n - 2])

static func _seedlings(kit: MeshKit, rng: RandomNumberGenerator) -> void:
	# a 3 x 3 m patch of young rice clumps in neat rows
	for x in 6:
		for z in 6:
			var p := Vector3(-1.25 + x * 0.5, 0, -1.25 + z * 0.5)
			for k in 3:
				var a := rng.randf() * TAU
				var d := Vector3(cos(a), 0, sin(a)) * 0.08
				var c := Color(0.42, 0.62, 0.2, 1.0)
				var b := Color(0.3, 0.45, 0.15, 0.0)
				kit.add_vertex(p - Vector3(-d.z, 0, d.x) * 0.3, Vector3.UP, b)
				kit.add_vertex(p + Vector3(-d.z, 0, d.x) * 0.3, Vector3.UP, b)
				kit.add_vertex(p + d + Vector3(0, 0.35, 0), Vector3.UP, c)
				var n := kit.vcount()
				kit.indices.append_array([n - 3, n - 1, n - 2])

static func _far_tree(kit: MeshKit, col: Color) -> void:
	var c := col
	c.a = 0.0
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 1.5, 0)), 0.3, 0.3, 3.0, 4, TRUNK, false)
	kit.add_sphere(Vector3(0, 6.0, 0), Vector3(3.5, 3.2, 3.5), 2, 5, c)

static func _far_palm(kit: MeshKit) -> void:
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 5.0, 0)), 0.2, 0.15, 10.0, 4, PALM_TRUNK, false)
	var c := Color(0.28, 0.45, 0.13, 0.0)
	kit.add_cylinder(Transform3D(Basis(), Vector3(0, 9.8, 0)), 3.5, 0.3, 1.6, 6, c, true)
