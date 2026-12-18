class_name PoiFactory
extends RefCounted
## Hand-placed landmark structures: toll plaza, rest area, gas stations,
## mosques, mall, school, market, viewpoint, beach huts, workshop.

const WHITE := Color(0.95, 0.95, 0.94)
const RED := Color(0.8, 0.1, 0.1)
const GREEN := Color(0.1, 0.45, 0.25)
const CONC := Color(0.6, 0.6, 0.58)
const K_SIGN := Vector2(2, 0)
const K_METAL := Vector2(4, 0)

static func build(cd: ChunkData, poi: Dictionary, net: RoadNetwork, terrain: Terrain) -> void:
	var xf := Transform3D(Basis(Vector3.UP, poi["yaw"]), poi["pos"])
	var kit := cd.kit("bld")
	var rng := RandomNumberGenerator.new()
	rng.seed = poi["seed"]
	match str(poi["type"]):
		"toll_plaza": _toll(cd, kit, xf, poi, net)
		"gas_station": _gas(cd, kit, xf, poi)
		"rest_area": _rest(cd, kit, xf, poi)
		"mosque": _mosque(cd, kit, xf, float(poi.get("size", 1.0)))
		"mall": _mall(cd, kit, xf, poi)
		"school": _school(cd, kit, xf, poi)
		"market": _market(cd, kit, xf, poi, rng)
		"viewpoint": _viewpoint(cd, kit, xf, poi)
		"warung_kopi": BuildingFactory.build_lot(cd, {"type": "warung", "pos": poi["pos"], "yaw": poi["yaw"], "w": 6.0, "d": 4.5, "seed": poi["seed"]}, 0)
		"beach_huts": _beach(cd, kit, xf, rng)
		"workshop": _workshop(cd, kit, xf, poi)

static func _b(kit: MeshKit, xf: Transform3D, c: Vector3, s: Vector3, col: Color, kind := Vector2.ZERO) -> void:
	kit.add_box(xf * Transform3D(Basis(), c), s, col, kind, true)

static func _collide(cd: ChunkData, xf: Transform3D, c: Vector3, s: Vector3) -> void:
	cd.boxes.append([xf * Transform3D(Basis(), c), s])

static func _label(cd: ChunkData, xf: Transform3D, text: String, c: Vector3, size := 48, px := 0.01, col := Color(1, 1, 1)) -> void:
	cd.labels.append([text, xf * Transform3D(Basis(Vector3.UP, PI), c), size, col, px])

## Drivable paved apron (adds collision triangles tagged as asphalt).
static func _apron(cd: ChunkData, xf: Transform3D, c: Vector3, w: float, d: float, col := Color(0.55, 0.55, 0.53)) -> void:
	var k := cd.kit("concrete")
	var y := 0.06
	var a := xf * (c + Vector3(-w * 0.5, y, -d * 0.5))
	var b := xf * (c + Vector3(w * 0.5, y, -d * 0.5))
	var e := xf * (c + Vector3(w * 0.5, y, d * 0.5))
	var f := xf * (c + Vector3(-w * 0.5, y, d * 0.5))
	k.add_quad_n(a, b, e, f, Vector3.UP, col)
	cd.road_tris.append_array([a, b, e, a, e, f])

static func _toll(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary, net: RoadNetwork) -> void:
	var half := 13.0
	# canopy
	_b(kit, xf, Vector3(0, 7.2, 0), Vector3(half * 2.0 + 4.0, 0.8, 14.0), WHITE)
	_b(kit, xf, Vector3(0, 6.6, -7.0), Vector3(half * 2.0 + 4.0, 1.2, 0.3), GREEN, K_SIGN)
	_b(kit, xf, Vector3(0, 6.6, 7.0), Vector3(half * 2.0 + 4.0, 1.2, 0.3), GREEN, K_SIGN)
	_label(cd, xf, str(poi.get("name", "GERBANG TOL")).to_upper(), Vector3(0, 6.6, -7.2), 64, 0.014)
	cd.labels.append(["GERBANG TOL ARUNIKA", Transform3D(xf.basis, xf * Vector3(0, 6.6, 7.2)), 64, Color(1, 1, 1), 0.014])
	# booth islands between lanes (lane boundaries at 1.5 + 3.6k)
	for side in [-1.0, 1.0]:
		for k in 3:
			var x: float = side * (1.5 + 3.6 * k + (3.6 if k == 2 else 0.0) * 0.0)
			if k == 2:
				x = side * (1.5 + 7.2 + 1.8)
			_b(kit, xf, Vector3(x, 0.15, 0), Vector3(1.0, 0.3, 9.0), Color(0.9, 0.75, 0.1))
			_b(kit, xf, Vector3(x, 1.3, 1.0), Vector3(0.9, 2.2, 1.6), WHITE)
			_b(kit, xf, Vector3(x, 1.6, 1.0), Vector3(0.95, 0.8, 1.2), Color(0.3, 0.4, 0.45), Vector2(1, 0.5))
			_b(kit, xf, Vector3(x, 3.0, 0), Vector3(0.3, 6.0, 0.3), CONC)
			# raised barrier arm (e-toll gates stay open in this relaxing game)
			kit.add_box(xf * Transform3D(Basis(Vector3.FORWARD, side * 1.2), Vector3(x - side * 0.9, 1.8, -3.5)), Vector3(2.6, 0.08, 0.08), RED, Vector2.ZERO, false)
			# lane light (green)
			_b(kit, xf, Vector3(x, 2.9, -0.5), Vector3(0.25, 0.25, 0.1), Color(0.1, 0.9, 0.2), K_SIGN)
			_collide(cd, xf, Vector3(x, 1.0, 0), Vector3(1.0, 2.0, 9.0))
			cd.spots.append({"type": "attendant", "pos": xf * Vector3(x + side * 0.0, 0.3, 2.5), "yaw": poi["yaw"], "radius": 0.5})
	for x in [-half - 1.5, half + 1.5]:
		_b(kit, xf, Vector3(x, 3.6, 0), Vector3(0.6, 7.2, 12.0), WHITE)
		_collide(cd, xf, Vector3(x, 3.6, 0), Vector3(0.6, 7.2, 12.0))
	# office building beside the plaza
	_b(kit, xf, Vector3(half + 10.0, 2.0, 6.0), Vector3(10.0, 4.0, 8.0), WHITE)
	kit.add_hip_roof(xf * Vector3(half + 10.0, 4.0, 6.0), 10.0, 8.0, 1.6, poi["yaw"], Color(0.55, 0.25, 0.15), 0.3, 0.4)
	_collide(cd, xf, Vector3(half + 10.0, 2.0, 6.0), Vector3(10.0, 4.0, 8.0))

static func _gas(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	_apron(cd, xf, Vector3(0, 0, 0), w, d)
	# canopy
	_b(kit, xf, Vector3(0, 5.6, -1.0), Vector3(w * 0.75, 0.9, d * 0.5), WHITE)
	_b(kit, xf, Vector3(0, 5.6, -1.0 - d * 0.25 - 0.02), Vector3(w * 0.75, 0.9, 0.06), RED, K_SIGN)
	_label(cd, xf, "ENERGI NUSA", Vector3(0, 5.6, -1.1 - d * 0.25), 64, 0.011)
	for px in [-w * 0.28, w * 0.28]:
		for pz in [-d * 0.15, d * 0.1]:
			_b(kit, xf, Vector3(px, 2.6, pz - 1.0), Vector3(0.45, 5.2, 0.45), WHITE)
	# pump islands
	for i in 3:
		var x := -w * 0.25 + i * w * 0.25
		_b(kit, xf, Vector3(x, 0.15, -1.0), Vector3(1.2, 0.3, 5.0), Color(0.85, 0.85, 0.2))
		for z in [-2.0, 0.0]:
			_b(kit, xf, Vector3(x, 1.0, z - 0.5), Vector3(0.7, 1.7, 0.5), RED)
			_b(kit, xf, Vector3(x, 1.4, z - 0.76), Vector3(0.5, 0.4, 0.02), Color(0.2, 0.3, 0.35), Vector2(1, 0.99))
		_collide(cd, xf, Vector3(x, 1.0, -1.0), Vector3(1.2, 2.0, 5.0))
		cd.spots.append({"type": "attendant", "pos": xf * Vector3(x + 1.2, 0.06, -1.0), "yaw": poi["yaw"] + PI * 0.5, "radius": 1.5})
	# shop + toilets at the back
	_b(kit, xf, Vector3(0, 2.0, d * 0.38), Vector3(w * 0.6, 4.0, d * 0.22), WHITE)
	_b(kit, xf, Vector3(-w * 0.1, 1.5, d * 0.38 - d * 0.11 - 0.02), Vector3(w * 0.3, 2.4, 0.04), Color(0.3, 0.4, 0.45), Vector2(1, 0.9))
	_b(kit, xf, Vector3(0, 3.6, d * 0.38 - d * 0.11 - 0.05), Vector3(w * 0.6, 0.6, 0.08), Color(0.1, 0.3, 0.7), K_SIGN)
	_label(cd, xf, "NUSA MART  ·  TOILET  ·  MUSHOLA", Vector3(0, 3.6, d * 0.38 - d * 0.11 - 0.1), 40, 0.007)
	_collide(cd, xf, Vector3(0, 2.0, d * 0.38), Vector3(w * 0.6, 4.0, d * 0.22))
	# price totem
	var tx := w * 0.46
	_b(kit, xf, Vector3(tx, 3.5, -d * 0.45), Vector3(1.6, 7.0, 0.5), RED, K_SIGN)
	_label(cd, xf, "NUSALITE\nNUSAMAX\nSOLAR", Vector3(tx, 3.6, -d * 0.45 - 0.27), 40, 0.009)
	_collide(cd, xf, Vector3(tx, 3.5, -d * 0.45), Vector3(1.6, 7.0, 0.5))

static func _mosque(cd: ChunkData, kit: MeshKit, xf: Transform3D, size: float) -> void:
	var s := 14.0 * size
	_b(kit, xf, Vector3(0, 0.4, 0), Vector3(s + 4.0, 0.8, s + 4.0), Color(0.75, 0.72, 0.68))
	_b(kit, xf, Vector3(0, 0.8 + 2.4, 0), Vector3(s, 4.8, s), WHITE)
	for i in 4:
		var x := -s * 0.375 + i * s * 0.25
		BuildingFactory._window(kit, xf, Vector3(x, 2.8, -s * 0.5 - 0.02), 1.0, 2.0, 0.0, 0.7, Color(0.1, 0.5, 0.3))
	# front porch (serambi)
	_b(kit, xf, Vector3(0, 0.6, -s * 0.5 - 2.5), Vector3(s, 0.4, 5.0), Color(0.8, 0.78, 0.74))
	for i in 5:
		_b(kit, xf, Vector3(-s * 0.5 + 0.3 + i * (s - 0.6) / 4.0, 2.6, -s * 0.5 - 4.6), Vector3(0.35, 3.6, 0.35), WHITE)
	_b(kit, xf, Vector3(0, 4.5, -s * 0.5 - 2.5), Vector3(s + 0.6, 0.3, 5.4), Color(0.2, 0.45, 0.3))
	var yaw := xf.basis.get_euler().y
	var top := 0.8 + 4.8
	if size >= 1.3:
		# city mosque: dome + minaret
		kit.add_sphere(xf * Vector3(0, top + 0.5, 0), Vector3(s * 0.38, s * 0.42, s * 0.38), 8, 14, Color(0.15, 0.5, 0.35), K_METAL)
		_b(kit, xf, Vector3(0, top + 0.2, 0), Vector3(s * 0.8, 0.6, s * 0.8), WHITE)
		var mx := s * 0.5 + 3.0
		kit.add_cylinder(xf * Transform3D(Basis(), Vector3(mx, 11.0, s * 0.3)), 1.1, 0.9, 22.0, 10, WHITE, true)
		_b(kit, xf, Vector3(mx, 18.5, s * 0.3), Vector3(2.8, 0.5, 2.8), Color(0.15, 0.5, 0.35))
		kit.add_sphere(xf * Vector3(mx, 23.0, s * 0.3), Vector3(1.0, 1.3, 1.0), 5, 8, Color(0.15, 0.5, 0.35), K_METAL)
		_b(kit, xf, Vector3(mx, 24.6, s * 0.3), Vector3(0.1, 1.0, 0.1), Color(0.85, 0.75, 0.3), K_METAL)
		_b(kit, xf, Vector3(mx, 22.0, s * 0.3), Vector3(0.6, 0.3, 0.6), Color(1, 1, 1), Vector2(3, 0))
		_collide(cd, xf, Vector3(mx, 11.0, s * 0.3), Vector3(2.2, 22.0, 2.2))
	else:
		# Javanese tiered roof (tajug / atap tumpang)
		var roof := Color(0.25, 0.45, 0.32)
		kit.add_hip_roof(xf * Vector3(0, top, 0), s, s, 2.2, yaw, roof, 0.0, 0.8)
		kit.add_hip_roof(xf * Vector3(0, top + 2.6, 0), s * 0.55, s * 0.55, 1.8, yaw, roof.darkened(0.05), 0.0, 0.4)
		kit.add_hip_roof(xf * Vector3(0, top + 4.7, 0), s * 0.25, s * 0.25, 1.6, yaw, roof.darkened(0.1), 0.0, 0.2)
		_b(kit, xf, Vector3(0, top + 2.4, 0), Vector3(s * 0.5, 0.5, s * 0.5), WHITE)
		_b(kit, xf, Vector3(0, top + 4.5, 0), Vector3(s * 0.22, 0.5, s * 0.22), WHITE)
		_b(kit, xf, Vector3(0, top + 6.6, 0), Vector3(0.12, 1.2, 0.12), Color(0.85, 0.75, 0.3), K_METAL)
	_collide(cd, xf, Vector3(0, 3.0, 0), Vector3(s, 6.0, s))
	cd.spots.append({"type": "customer", "pos": xf * Vector3(2.0, 0.8, -s * 0.5 - 3.0), "yaw": xf.basis.get_euler().y + PI, "radius": 3.0})

static func _mall(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	_apron(cd, xf, Vector3(0, 0, -d * 0.5 + 6.0), w, 12.0, Color(0.32, 0.32, 0.33))
	_b(kit, xf, Vector3(0, 9.0, 6.0), Vector3(w, 18.0, d - 12.0), Color(0.9, 0.88, 0.84))
	for f in 4:
		_b(kit, xf, Vector3(0, 2.4 + f * 4.4, 6.0 - (d - 12.0) * 0.5 - 0.03), Vector3(w * 0.7, 3.4, 0.06), Color(0.35, 0.5, 0.6), Vector2(1, 0.3 + f * 0.2))
	_b(kit, xf, Vector3(0, 19.5, 6.0 - (d - 12.0) * 0.5 + 1.0), Vector3(w * 0.5, 3.0, 0.5), Color(0.1, 0.3, 0.6), K_SIGN)
	_label(cd, xf, str(poi.get("name", "PLAZA")).to_upper(), Vector3(0, 19.5, 6.0 - (d - 12.0) * 0.5 + 0.7), 64, 0.03)
	_b(kit, xf, Vector3(0, 4.5, 6.0 - (d - 12.0) * 0.5 - 3.0), Vector3(w * 0.4, 0.4, 6.0), WHITE)
	_collide(cd, xf, Vector3(0, 9.0, 6.0), Vector3(w, 18.0, d - 12.0))
	for i in 4:
		cd.spots.append({"type": "customer", "pos": xf * Vector3(-w * 0.3 + i * w * 0.2, 0.06, -d * 0.5 + 9.0), "yaw": poi["yaw"], "radius": 4.0})
	for i in 8:
		cd.add_instance("parked_car", xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-w * 0.45 + i * 5.0, 0.06, -d * 0.5 + 3.0)))

static func _school(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	_b(kit, xf, Vector3(0, 0.3, d * 0.2), Vector3(w, 0.6, d * 0.5), Color(0.7, 0.68, 0.64))
	_b(kit, xf, Vector3(0, 2.4, d * 0.25), Vector3(w, 3.6, d * 0.4), WHITE)
	_b(kit, xf, Vector3(0, 0.9, d * 0.25 - d * 0.2 - 0.02), Vector3(w, 1.0, 0.04), Color(0.75, 0.15, 0.12))
	for i in 6:
		var x := -w * 0.42 + i * w * 0.168
		_b(kit, xf, Vector3(x, 1.7, d * 0.05 - 0.05), Vector3(1.0, 2.1, 0.06), Color(0.35, 0.22, 0.12))
		BuildingFactory._window(kit, xf, Vector3(x + 1.8, 2.4, d * 0.05 - 0.03), 1.4, 1.1, 0.0, 0.2)
	kit.add_hip_roof(xf * Vector3(0, 4.2, d * 0.25), w, d * 0.4, 2.0, xf.basis.get_euler().y, Color(0.6, 0.27, 0.16), 0.4, 0.8)
	# flagpole with red & white flag
	_b(kit, xf, Vector3(0, 4.0, -d * 0.35), Vector3(0.1, 8.0, 0.1), Color(0.8, 0.8, 0.8), K_METAL)
	_b(kit, xf, Vector3(0.8, 7.55, -d * 0.35), Vector3(1.5, 0.5, 0.02), RED)
	_b(kit, xf, Vector3(0.8, 7.05, -d * 0.35), Vector3(1.5, 0.5, 0.02), WHITE)
	_b(kit, xf, Vector3(-w * 0.35, 1.2, -d * 0.45), Vector3(3.0, 1.0, 0.1), Color(0.1, 0.35, 0.6), K_SIGN)
	_label(cd, xf, str(poi.get("name", "SEKOLAH")).to_upper(), Vector3(-w * 0.35, 1.2, -d * 0.45 - 0.06), 40, 0.008)
	_collide(cd, xf, Vector3(0, 2.4, d * 0.25), Vector3(w, 4.0, d * 0.4))
	for i in 3:
		cd.spots.append({"type": "walker_local", "pos": xf * Vector3(-6.0 + i * 6.0, 0.0, -d * 0.2), "yaw": 0.0, "radius": 6.0})

static func _market(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	_apron(cd, xf, Vector3.ZERO, w, d, Color(0.5, 0.48, 0.45))
	for row in 2:
		var z := -d * 0.2 + row * d * 0.4
		for i in 5:
			var x := -w * 0.4 + i * w * 0.2
			_b(kit, xf, Vector3(x, 0.45, z), Vector3(w * 0.16, 0.9, 2.2), Color(0.45, 0.3, 0.18))
			for k in 6:
				var pc = [Color(0.9, 0.3, 0.1), Color(0.3, 0.6, 0.15), Color(0.95, 0.8, 0.2), Color(0.7, 0.1, 0.2), Color(0.9, 0.6, 0.3)][rng.randi() % 5]
				_b(kit, xf, Vector3(x - w * 0.06 + (k % 3) * w * 0.06, 1.0, z - 0.5 + (k / 3) * 1.0), Vector3(0.5, 0.25, 0.7), pc)
			cd.spots.append({"type": "vendor", "pos": xf * Vector3(x, 0.06, z + 1.6), "yaw": poi["yaw"] + PI, "radius": 0.6})
			cd.spots.append({"type": "customer", "pos": xf * Vector3(x, 0.06, z - 2.0), "yaw": poi["yaw"], "radius": 1.5})
		# long zinc roof
		var y := 3.6
		kit.add_quad_n(xf * Vector3(-w * 0.5, y + 0.6, z), xf * Vector3(w * 0.5, y + 0.6, z), xf * Vector3(w * 0.5, y, z - 3.2), xf * Vector3(-w * 0.5, y, z - 3.2), Vector3.UP, Color(0.55, 0.55, 0.55), K_METAL)
		kit.add_quad_n(xf * Vector3(-w * 0.5, y + 0.6, z), xf * Vector3(w * 0.5, y + 0.6, z), xf * Vector3(w * 0.5, y, z + 3.2), xf * Vector3(-w * 0.5, y, z + 3.2), Vector3.UP, Color(0.5, 0.5, 0.5), K_METAL)
		for x in [-w * 0.5, 0.0, w * 0.5]:
			_b(kit, xf, Vector3(x, (y + 0.6) * 0.5, z), Vector3(0.2, y + 0.6, 0.2), Color(0.3, 0.3, 0.3), K_METAL)
	_b(kit, xf, Vector3(0, 4.8, -d * 0.5), Vector3(8.0, 1.2, 0.2), GREEN, K_SIGN)
	_label(cd, xf, str(poi.get("name", "PASAR")).to_upper(), Vector3(0, 4.8, -d * 0.5 - 0.12), 64, 0.012)
	for x in [-4.0, 4.0]:
		_b(kit, xf, Vector3(x, 2.4, -d * 0.5), Vector3(0.3, 4.8, 0.3), GREEN)

static func _viewpoint(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	_apron(cd, xf, Vector3.ZERO, 16.0, 10.0, Color(0.55, 0.5, 0.45))
	# gazebo (gazebo / saung) with tiered roof
	for x in [-2.0, 2.0]:
		for z in [-2.0, 2.0]:
			_b(kit, xf, Vector3(x + 3.0, 1.4, z), Vector3(0.2, 2.8, 0.2), Color(0.4, 0.26, 0.14))
	kit.add_hip_roof(xf * Vector3(3.0, 2.8, 0), 4.4, 4.4, 1.8, xf.basis.get_euler().y, Color(0.35, 0.25, 0.15), 0.0, 0.5)
	# railing at the edge
	for i in 9:
		_b(kit, xf, Vector3(-8.0 + i * 2.0, 0.5, 5.0), Vector3(0.1, 1.0, 0.1), Color(0.4, 0.26, 0.14))
	_b(kit, xf, Vector3(0, 1.0, 5.0), Vector3(16.0, 0.1, 0.1), Color(0.4, 0.26, 0.14))
	_b(kit, xf, Vector3(-5.0, 1.6, -4.8), Vector3(3.6, 1.2, 0.15), Color(0.35, 0.22, 0.12))
	_label(cd, xf, str(poi.get("name", "")).to_upper(), Vector3(-5.0, 1.6, -4.9), 48, 0.008, Color(1, 0.95, 0.85))
	for i in 3:
		cd.spots.append({"type": "tourist", "pos": xf * Vector3(-4.0 + i * 3.0, 0.06, 3.5), "yaw": poi["yaw"] + PI, "radius": 1.5})

static func _beach(cd: ChunkData, kit: MeshKit, xf: Transform3D, rng: RandomNumberGenerator) -> void:
	for i in 5:
		var x := -14.0 + i * 7.0
		for px in [-1.4, 1.4]:
			for pz in [-1.2, 1.2]:
				_b(kit, xf, Vector3(x + px, 1.1, pz), Vector3(0.12, 2.2, 0.12), Color(0.6, 0.5, 0.3))
		_b(kit, xf, Vector3(x, 0.6, 0), Vector3(3.0, 0.12, 2.6), Color(0.65, 0.55, 0.35))
		kit.add_hip_roof(xf * Vector3(x, 2.2, 0), 3.0, 2.6, 1.3, xf.basis.get_euler().y, Color(0.55, 0.45, 0.25), 0.2, 0.5)
		cd.spots.append({"type": "sit", "pos": xf * Vector3(x, 0.66, 0), "yaw": xf.basis.get_euler().y, "radius": 0.6})
	# outrigger fishing boats (jukung) on the sand
	for i in 3:
		var bx := -10.0 + i * 9.0
		var bz := 9.0 + rng.randf() * 4.0
		var col = [Color(0.9, 0.2, 0.15), Color(0.15, 0.45, 0.8), Color(0.95, 0.8, 0.2)][i]
		kit.add_box(xf * Transform3D(Basis(Vector3.UP, 0.3 * i), Vector3(bx, 0.35, bz)), Vector3(1.0, 0.6, 6.0), col, Vector2.ZERO, true)
		for s in [-1.0, 1.0]:
			kit.add_box(xf * Transform3D(Basis(Vector3.UP, 0.3 * i), Vector3(bx + s * 2.2, 0.15, bz)), Vector3(0.18, 0.18, 4.5), Color(0.85, 0.85, 0.8), Vector2.ZERO, true)

static func _workshop(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	_apron(cd, xf, Vector3(0, 0, -1.0), w, d, Color(0.45, 0.44, 0.42))
	_b(kit, xf, Vector3(0, 2.2, d * 0.5 - 0.1), Vector3(w, 4.4, 0.2), Color(0.85, 0.85, 0.8))
	for x in [-w * 0.5, w * 0.5]:
		_b(kit, xf, Vector3(x, 2.2, 0), Vector3(0.2, 4.4, d), Color(0.85, 0.85, 0.8))
	kit.add_quad_n(xf * Vector3(-w * 0.5, 4.6, d * 0.5), xf * Vector3(w * 0.5, 4.6, d * 0.5), xf * Vector3(w * 0.5, 4.2, -d * 0.5), xf * Vector3(-w * 0.5, 4.2, -d * 0.5), Vector3.UP, Color(0.5, 0.52, 0.53), K_METAL)
	_b(kit, xf, Vector3(0, 4.8, -d * 0.5 - 0.1), Vector3(w, 0.9, 0.1), Color(0.95, 0.75, 0.1), K_SIGN)
	_label(cd, xf, str(poi.get("name", "BENGKEL")).to_upper(), Vector3(0, 4.8, -d * 0.5 - 0.16), 48, 0.009, Color(0.1, 0.1, 0.1))
	for i in 4:
		kit.add_cylinder(xf * Transform3D(Basis(), Vector3(w * 0.38, 0.12 + i * 0.25, d * 0.3)), 0.35, 0.35, 0.22, 10, Color(0.05, 0.05, 0.05))
	_collide(cd, xf, Vector3(0, 2.2, d * 0.5 - 0.1), Vector3(w, 4.4, 0.4))
	cd.spots.append({"type": "mechanic", "pos": xf * Vector3(-1.0, 0.06, 0.0), "yaw": poi["yaw"], "radius": 1.5})

static func _rest(cd: ChunkData, kit: MeshKit, xf: Transform3D, poi: Dictionary) -> void:
	var w: float = poi["w"]
	var d: float = poi["d"]
	# parking lot
	var k := cd.kit("road_junction")
	var a := xf * Vector3(-w * 0.5, 0.05, -d * 0.5)
	var b := xf * Vector3(w * 0.5, 0.05, -d * 0.5)
	var e := xf * Vector3(w * 0.5, 0.05, d * 0.5)
	var f := xf * Vector3(-w * 0.5, 0.05, d * 0.5)
	k.add_quad_n(a, b, e, f, Vector3.UP, Color(1, 1, 1))
	cd.road_tris.append_array([a, b, e, a, e, f])
	# parking bay lines
	var lk := cd.kit("concrete")
	for i in 14:
		var x := -w * 0.42 + i * 3.0
		lk.add_box(xf * Transform3D(Basis(), Vector3(x, 0.07, -d * 0.15)), Vector3(0.1, 0.02, 5.0), Color(0.9, 0.9, 0.88), Vector2.ZERO, true)
	for i in 6:
		cd.add_instance("parked_car", xf * Transform3D(Basis(Vector3.UP, PI * (i % 2)), Vector3(-w * 0.42 + 1.5 + i * 6.0, 0.06, -d * 0.15)))
	# food court hall
	var fx := w * 0.22
	var fz := d * 0.3
	_b(kit, xf, Vector3(fx, 0.25, fz), Vector3(36.0, 0.5, 14.0), Color(0.7, 0.68, 0.64))
	for i in 7:
		_b(kit, xf, Vector3(fx - 16.5 + i * 5.5, 2.5, fz - 6.5), Vector3(0.35, 4.0, 0.35), WHITE)
	kit.add_hip_roof(xf * Vector3(fx, 4.5, fz), 36.0, 14.0, 2.6, xf.basis.get_euler().y, Color(0.55, 0.26, 0.16), 0.6, 1.0)
	_b(kit, xf, Vector3(fx, 2.2, fz + 6.8), Vector3(36.0, 3.8, 0.3), Color(0.95, 0.9, 0.8))
	for i in 6:
		var sc = BuildingFactory.SIGN_COLS[i % BuildingFactory.SIGN_COLS.size()]
		_b(kit, xf, Vector3(fx - 15.0 + i * 6.0, 3.6, fz + 6.5), Vector3(5.0, 0.7, 0.1), sc, K_SIGN)
		_b(kit, xf, Vector3(fx - 15.0 + i * 6.0, 0.95, fz + 5.0), Vector3(4.0, 0.9, 1.0), Color(0.45, 0.3, 0.18))
		cd.spots.append({"type": "vendor", "pos": xf * Vector3(fx - 15.0 + i * 6.0, 0.5, fz + 5.9), "yaw": poi["yaw"], "radius": 0.5})
		cd.spots.append({"type": "customer", "pos": xf * Vector3(fx - 15.0 + i * 6.0, 0.5, fz + 3.6), "yaw": poi["yaw"] + PI, "radius": 1.5})
	for i in 4:
		_b(kit, xf, Vector3(fx - 10.0 + i * 6.0, 0.9, fz - 1.0), Vector3(2.4, 0.08, 1.0), Color(0.5, 0.33, 0.2))
		cd.spots.append({"type": "sit", "pos": xf * Vector3(fx - 10.0 + i * 6.0, 0.5, fz - 1.8), "yaw": poi["yaw"], "radius": 0.4})
	_label(cd, xf, str(poi.get("name", "REST AREA")).to_upper(), Vector3(fx, 5.6, fz - 7.6), 64, 0.012)
	_collide(cd, xf, Vector3(fx, 2.2, fz + 6.8), Vector3(36.0, 4.0, 0.6))
	# small mosque (mushola) and toilets
	_mosque(cd, kit, xf * Transform3D(Basis(), Vector3(-w * 0.32, 0, d * 0.3)), 0.7)
	_b(kit, xf, Vector3(-w * 0.05, 1.6, d * 0.4), Vector3(10.0, 3.2, 6.0), Color(0.85, 0.88, 0.9))
	_b(kit, xf, Vector3(-w * 0.05, 2.8, d * 0.4 - 3.05), Vector3(4.0, 0.6, 0.1), Color(0.1, 0.35, 0.6), K_SIGN)
	_label(cd, xf, "TOILET", Vector3(-w * 0.05, 2.8, d * 0.4 - 3.12), 48, 0.008)
	_collide(cd, xf, Vector3(-w * 0.05, 1.6, d * 0.4), Vector3(10.0, 3.2, 6.0))
	for i in 5:
		cd.spots.append({"type": "walker_local", "pos": xf * Vector3(-w * 0.3 + i * 8.0, 0.06, -d * 0.35), "yaw": 0.0, "radius": 8.0})
