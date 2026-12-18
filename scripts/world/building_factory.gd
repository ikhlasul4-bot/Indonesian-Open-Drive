class_name BuildingFactory
extends RefCounted
## Procedural Indonesian architecture. Every building is generated from a lot
## (type, size, seed) into the chunk's merged building mesh, so a whole chunk
## of buildings costs one draw call. Local space: front faces -Z (the road).
## UV2.x kinds: 0 plaster, 1 glass, 2 lit sign, 3 lamp, 4 metal/zinc.

const K_WALL := Vector2(0, 0)
const K_METAL := Vector2(4, 0)
const K_SIGN := Vector2(2, 0)

const PLASTER := [Color(0.93, 0.91, 0.84), Color(0.95, 0.88, 0.72), Color(0.78, 0.88, 0.74), Color(0.74, 0.84, 0.9),
	Color(0.96, 0.8, 0.68), Color(0.98, 0.95, 0.9), Color(0.9, 0.84, 0.95), Color(0.98, 0.9, 0.55)]
const BRICK := Color(0.62, 0.3, 0.2)
const ROOF_TILE := [Color(0.6, 0.27, 0.16), Color(0.52, 0.22, 0.14), Color(0.42, 0.2, 0.15), Color(0.35, 0.34, 0.36)]
const ZINC := Color(0.55, 0.57, 0.58)
const WOOD := Color(0.42, 0.27, 0.15)
const GLASS := Color(0.35, 0.45, 0.5)
const WARUNG_NAMES := ["WARUNG BU SRI", "WARUNG MAKAN RAHAYU", "WARMINDO BERKAH", "WARUNG KOPI PAK DE", "SOTO AYAM CAK NUR",
	"BAKSO MAS JOKO", "NASI PECEL BU TINI", "PULSA & KOPI", "GADO-GADO BU YATI", "ES DAWET AYU", "WARUNG SEMBAKO"]
const SHOP_NAMES := ["TOKO EMAS MULIA", "APOTEK SEHAT", "FOTOKOPI JAYA", "BENGKEL MOTOR", "TOKO BANGUNAN SUBUR",
	"LAUNDRY KILAT", "CELL SHOP 88", "TOKO ROTI ENAK", "PANGKAS RAMBUT", "SATE MADURA", "BAKMI AYAM", "TOKO KELONTONG",
	"KLINIK PRATAMA", "TOKO BESI MAKMUR", "BIMBEL CERDAS", "MARTABAK BANGKA"]
const SIGN_COLS := [Color(0.85, 0.15, 0.1), Color(0.1, 0.35, 0.75), Color(0.95, 0.75, 0.1), Color(0.1, 0.55, 0.3),
	Color(0.9, 0.45, 0.1), Color(0.55, 0.15, 0.55)]

## Builds the lot into cd (mesh kit "bld", colliders, labels, ped spots).
static func build_lot(cd: ChunkData, lot: Dictionary, lod: int) -> void:
	var xf := Transform3D(Basis(Vector3.UP, lot["yaw"]), lot["pos"])
	var rng := RandomNumberGenerator.new()
	rng.seed = lot["seed"]
	var kit := cd.kit("bld")
	var w: float = lot["w"]
	var d: float = lot["d"]
	if lod > 0:
		_lod_block(kit, xf, lot, rng)
		return
	match str(lot["type"]):
		"rumah": _rumah(cd, kit, xf, w, d, rng, false)
		"rumah_bata": _rumah(cd, kit, xf, w, d, rng, true)
		"joglo": _joglo(cd, kit, xf, w, d, rng)
		"warung": _warung(cd, kit, xf, w, d, rng)
		"ruko": _ruko(cd, kit, xf, w, d, int(lot.get("floors", 2)), rng)
		"office": _office(cd, kit, xf, w, d, int(lot.get("floors", 10)), rng)
		"apartment": _apartment(cd, kit, xf, w, d, int(lot.get("floors", 12)), rng)
		"house_modern": _house_modern(cd, kit, xf, w, d, rng)
		"minimarket": _minimarket(cd, kit, xf, w, d, rng)
		"wooden": _wooden(cd, kit, xf, w, d, rng)
		"pos_ronda": _pos_ronda(cd, kit, xf, rng)
		"villa": _house_modern(cd, kit, xf, w, d, rng)
		_: _rumah(cd, kit, xf, w, d, rng, false)
	cd.boxes.append([xf * Transform3D(Basis(), Vector3(0, 2.0, 0)), Vector3(w * 0.95, 4.0, d * 0.95)])

static func _box(kit: MeshKit, xf: Transform3D, center: Vector3, size: Vector3, col: Color, kind := Vector2.ZERO, top := Color(0, 0, 0, 0)) -> void:
	kit.add_box(xf * Transform3D(Basis(), center), size, col, kind, true, top)

static func _box_rot(kit: MeshKit, xf: Transform3D, center: Vector3, size: Vector3, yaw: float, col: Color, kind := Vector2.ZERO) -> void:
	kit.add_box(xf * Transform3D(Basis(Vector3.UP, yaw), center), size, col, kind, true)

## Window with frame on a wall facing local -Z at z = zf (or +X etc. via yaw).
static func _window(kit: MeshKit, xf: Transform3D, c: Vector3, w: float, h: float, facing_yaw: float, seed: float, frame := Color(0.95, 0.95, 0.95)) -> void:
	var b := Basis(Vector3.UP, facing_yaw)
	var out := b * Vector3(0, 0, -1)
	kit.add_box(xf * Transform3D(b, c + out * 0.03), Vector3(w + 0.12, h + 0.12, 0.06), frame)
	kit.add_box(xf * Transform3D(b, c + out * 0.07), Vector3(w, h, 0.03), GLASS, Vector2(1, seed))

static func _rumah(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator, brick: bool) -> void:
	var wall: Color = BRICK if brick else PLASTER[rng.randi() % PLASTER.size()]
	var plinth := Color(0.4, 0.38, 0.35)
	var h := 3.2
	var porch := 2.0 if rng.randf() < 0.75 else 0.0
	var body_d := d - porch
	var zc := porch * 0.5
	_box(kit, xf, Vector3(0, 0.25, zc), Vector3(w + 0.2, 0.5, body_d + 0.2), plinth)
	_box(kit, xf, Vector3(0, 0.5 + h * 0.5, zc), Vector3(w, h, body_d), wall)
	if brick:
		# mortar lines suggestion: lighter horizontal bands
		for i in 6:
			_box(kit, xf, Vector3(0, 0.9 + i * 0.5, zc - body_d * 0.5 - 0.005), Vector3(w, 0.03, 0.01), Color(0.75, 0.65, 0.55))
	# front door and windows
	var fz := zc - body_d * 0.5
	_box(kit, xf, Vector3(-w * 0.12, 0.5 + 1.05, fz - 0.04), Vector3(0.9, 2.1, 0.08), WOOD)
	_window(kit, xf, Vector3(w * 0.25, 2.0, fz - 0.02), 1.2, 1.1, 0.0, rng.randf())
	_window(kit, xf, Vector3(-w * 0.38, 2.0, fz - 0.02), 0.8, 1.1, 0.0, rng.randf())
	# ventilation blocks above windows (roster) — typical detail
	_box(kit, xf, Vector3(w * 0.25, 2.95, fz - 0.03), Vector3(1.2, 0.25, 0.05), wall.darkened(0.25))
	# side windows
	_window(kit, xf, Vector3(w * 0.5 + 0.02, 2.0, zc), 1.0, 1.0, -PI * 0.5, rng.randf())
	_window(kit, xf, Vector3(-w * 0.5 - 0.02, 2.0, zc), 1.0, 1.0, PI * 0.5, rng.randf())
	if porch > 0.0:
		_box(kit, xf, Vector3(0, 0.3, -d * 0.5 + porch * 0.5), Vector3(w, 0.6, porch), Color(0.75, 0.72, 0.68))
		for cx in [-w * 0.5 + 0.2, w * 0.5 - 0.2, 0.0 if w > 7.5 else 99.0]:
			if cx > 50.0: continue
			_box(kit, xf, Vector3(cx, 0.6 + 1.5, -d * 0.5 + 0.2), Vector3(0.22, 3.0, 0.22), Color(0.95, 0.95, 0.93))
		if rng.randf() < 0.5:
			cd.spots.append({"type": "sit", "pos": xf * Vector3(w * 0.25, 0.6, -d * 0.5 + porch * 0.5), "yaw": xf.basis.get_euler().y, "radius": 0.5})
	var roof_col: Color = ROOF_TILE[rng.randi() % ROOF_TILE.size()]
	var rh := 1.6 + rng.randf() * 0.6
	kit.add_hip_roof(xf * Vector3(0, 0.5 + h, 0), w, d, rh, xf.basis.get_euler().y, roof_col, 0.25 + rng.randf() * 0.25, 0.5)
	# low front fence with gate for some houses
	if rng.randf() < 0.45:
		var fzz := -d * 0.5 - 1.2
		_box(kit, xf, Vector3(-w * 0.3, 0.45, fzz), Vector3(w * 0.4, 0.9, 0.12), wall.darkened(0.1))
		_box(kit, xf, Vector3(w * 0.3, 0.45, fzz), Vector3(w * 0.4, 0.9, 0.12), wall.darkened(0.1))
	# water tank on a stand behind the house
	if rng.randf() < 0.35:
		var tc := Color(0.95, 0.55, 0.1) if rng.randf() < 0.5 else Color(0.15, 0.4, 0.75)
		kit.add_cylinder(xf * Transform3D(Basis(), Vector3(w * 0.3, 0.5 + h + 0.9, d * 0.5 - 0.6)), 0.55, 0.55, 1.1, 10, tc, true, K_METAL)

static func _joglo(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var wood := WOOD.lightened(rng.randf() * 0.15)
	_box(kit, xf, Vector3(0, 0.3, 0), Vector3(w + 0.6, 0.6, d + 0.6), Color(0.45, 0.42, 0.38))
	_box(kit, xf, Vector3(0, 2.2, 0.4), Vector3(w * 0.8, 3.2, d * 0.7), Color(0.9, 0.86, 0.76))
	for cx in [-w * 0.45, -w * 0.15, w * 0.15, w * 0.45]:
		_box(kit, xf, Vector3(cx, 2.1, -d * 0.45), Vector3(0.25, 3.0, 0.25), wood)
	_box(kit, xf, Vector3(0, 1.6, -d * 0.35 - 0.02), Vector3(1.4, 2.4, 0.08), wood)
	var yaw := xf.basis.get_euler().y
	var roof := Color(0.5, 0.24, 0.15)
	kit.add_hip_roof(xf * Vector3(0, 3.6, 0), w, d, 1.0, yaw, roof, 0.6, 0.8)
	kit.add_hip_roof(xf * Vector3(0, 4.6, 0), w * 0.55, d * 0.5, 2.0, yaw, roof.darkened(0.1), 0.15, 0.2)

static func _warung(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var wall: Color = PLASTER[rng.randi() % PLASTER.size()] if rng.randf() < 0.6 else Color(0.55, 0.42, 0.28)
	var h := 2.7
	_box(kit, xf, Vector3(0, 0.15, 0), Vector3(w, 0.3, d), Color(0.5, 0.5, 0.48))
	# back + side walls, open front
	_box(kit, xf, Vector3(0, 0.3 + h * 0.5, d * 0.5 - 0.06), Vector3(w, h, 0.12), wall)
	_box(kit, xf, Vector3(-w * 0.5 + 0.06, 0.3 + h * 0.5, 0), Vector3(0.12, h, d), wall)
	_box(kit, xf, Vector3(w * 0.5 - 0.06, 0.3 + h * 0.5, 0), Vector3(0.12, h, d), wall)
	# counter with glass display (etalase)
	_box(kit, xf, Vector3(0, 0.75, -d * 0.5 + 0.4), Vector3(w - 0.4, 0.9, 0.6), Color(0.45, 0.3, 0.18))
	_box(kit, xf, Vector3(-w * 0.2, 1.4, -d * 0.5 + 0.4), Vector3(1.2, 0.4, 0.5), GLASS, Vector2(1, rng.randf()))
	# hanging snack sachets: rows of colourful strips
	for i in 7:
		var c: Color = SIGN_COLS[(i + rng.randi()) % SIGN_COLS.size()]
		_box(kit, xf, Vector3(-w * 0.4 + i * (w * 0.8 / 6.0), 2.3, -d * 0.5 + 0.15), Vector3(0.12, 0.9, 0.02), c)
	# tarp awning sloping toward the road
	var tarp := Color(0.1, 0.35, 0.75) if rng.randf() < 0.5 else Color(0.9, 0.45, 0.1)
	var yaw := xf.basis.get_euler().y
	kit.add_quad_n(xf * Vector3(-w * 0.5 - 0.2, 0.3 + h, -d * 0.5), xf * Vector3(w * 0.5 + 0.2, 0.3 + h, -d * 0.5),
		xf * Vector3(w * 0.5 + 0.2, 0.3 + h - 0.6, -d * 0.5 - 2.2), xf * Vector3(-w * 0.5 - 0.2, 0.3 + h - 0.6, -d * 0.5 - 2.2), Vector3.UP, tarp)
	kit.add_quad_n(xf * Vector3(-w * 0.5 - 0.2, 0.3 + h, -d * 0.5), xf * Vector3(w * 0.5 + 0.2, 0.3 + h, -d * 0.5),
		xf * Vector3(w * 0.5 + 0.2, 0.3 + h - 0.6, -d * 0.5 - 2.2), xf * Vector3(-w * 0.5 - 0.2, 0.3 + h - 0.6, -d * 0.5 - 2.2), Vector3.DOWN, tarp.darkened(0.3))
	for cx in [-w * 0.5, w * 0.5]:
		_box(kit, xf, Vector3(cx, 0.3 + (h - 0.6) * 0.5, -d * 0.5 - 2.1), Vector3(0.06, h - 0.6, 0.06), Color(0.3, 0.3, 0.3), K_METAL)
	# zinc roof
	kit.add_quad_n(xf * Vector3(-w * 0.5 - 0.2, 0.3 + h + 0.3, d * 0.5 + 0.3), xf * Vector3(w * 0.5 + 0.2, 0.3 + h + 0.3, d * 0.5 + 0.3),
		xf * Vector3(w * 0.5 + 0.2, 0.3 + h, -d * 0.5), xf * Vector3(-w * 0.5 - 0.2, 0.3 + h, -d * 0.5), Vector3.UP, ZINC, K_METAL)
	# benches (bangku panjang)
	_box(kit, xf, Vector3(0, 0.45, -d * 0.5 - 1.2), Vector3(w * 0.7, 0.08, 0.35), WOOD)
	_box(kit, xf, Vector3(-w * 0.3, 0.22, -d * 0.5 - 1.2), Vector3(0.08, 0.44, 0.3), WOOD)
	_box(kit, xf, Vector3(w * 0.3, 0.22, -d * 0.5 - 1.2), Vector3(0.08, 0.44, 0.3), WOOD)
	# sign board
	var name: String = WARUNG_NAMES[rng.randi() % WARUNG_NAMES.size()]
	var sc: Color = SIGN_COLS[rng.randi() % SIGN_COLS.size()]
	_box(kit, xf, Vector3(0, 0.3 + h + 0.55, -d * 0.5 - 0.05), Vector3(w * 0.9, 0.6, 0.06), sc, K_SIGN)
	var lt := xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.3 + h + 0.55, -d * 0.5 - 0.1))
	cd.labels.append([name, lt, 40, Color(1, 1, 1), 0.006])
	cd.spots.append({"type": "vendor", "pos": xf * Vector3(0, 0.3, -d * 0.5 + 0.9), "yaw": xf.basis.get_euler().y + PI, "radius": 0.8})
	cd.spots.append({"type": "customer", "pos": xf * Vector3(-w * 0.2, 0.0, -d * 0.5 - 1.5), "yaw": xf.basis.get_euler().y, "radius": 1.2})
	if rng.randf() < 0.6:
		cd.spots.append({"type": "sit", "pos": xf * Vector3(w * 0.15, 0.45, -d * 0.5 - 1.25), "yaw": xf.basis.get_euler().y, "radius": 0.3})
	# parked motorbike in front
	if rng.randf() < 0.6:
		cd.add_instance("parked_motor", xf * Transform3D(Basis(Vector3.UP, PI * 0.5 + rng.randf_range(-0.3, 0.3)), Vector3(w * 0.4, 0, -d * 0.5 - 3.0)))

static func _ruko(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, floors: int, rng: RandomNumberGenerator) -> void:
	var fh := 3.6
	var wall: Color = PLASTER[rng.randi() % PLASTER.size()].darkened(rng.randf() * 0.15)
	var total := floors * fh
	_box(kit, xf, Vector3(0, total * 0.5, 0), Vector3(w, total, d), wall)
	var fz := -d * 0.5
	# ground floor: rolling shutter or open shop
	if rng.randf() < 0.35:
		for i in 10:
			_box(kit, xf, Vector3(0, 0.15 + i * 0.27, fz - 0.03), Vector3(w * 0.86, 0.2, 0.04), Color(0.6, 0.62, 0.64), K_METAL)
	else:
		_box(kit, xf, Vector3(0, 1.4, fz - 0.02), Vector3(w * 0.86, 2.6, 0.04), GLASS, Vector2(1, rng.randf()))
		cd.spots.append({"type": "shopkeeper", "pos": xf * Vector3(rng.randf_range(-1, 1), 0.0, fz - 1.0), "yaw": xf.basis.get_euler().y, "radius": 1.0})
	# shop sign band
	var sc: Color = SIGN_COLS[rng.randi() % SIGN_COLS.size()]
	_box(kit, xf, Vector3(0, fh - 0.45, fz - 0.12), Vector3(w * 0.98, 0.9, 0.12), sc, K_SIGN)
	if rng.randf() < 0.55:
		var lt := xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, fh - 0.45, fz - 0.19))
		cd.labels.append([SHOP_NAMES[rng.randi() % SHOP_NAMES.size()], lt, 40, Color(1, 1, 1), minf(0.0075, w / 520.0)])
	# canopy over the five-foot way
	_box(kit, xf, Vector3(0, fh - 0.05, fz - 0.9), Vector3(w, 0.12, 1.8), wall.darkened(0.2))
	# upper floors: windows + small balconies
	for f in range(1, floors):
		var y := f * fh + 1.7
		_window(kit, xf, Vector3(-w * 0.22, y, fz - 0.01), w * 0.3, 1.5, 0.0, rng.randf())
		_window(kit, xf, Vector3(w * 0.22, y, fz - 0.01), w * 0.3, 1.5, 0.0, rng.randf())
		if rng.randf() < 0.5:
			_box(kit, xf, Vector3(0, f * fh + 0.55, fz - 0.45), Vector3(w * 0.9, 1.0, 0.08), Color(0.2, 0.2, 0.2), K_METAL)
	# roof parapet and water tank
	_box(kit, xf, Vector3(0, total + 0.4, fz + 0.1), Vector3(w, 0.8, 0.2), wall)
	if rng.randf() < 0.6:
		var tc := Color(0.95, 0.55, 0.1) if rng.randf() < 0.5 else Color(0.15, 0.4, 0.75)
		kit.add_cylinder(xf * Transform3D(Basis(), Vector3(0, total + 0.6, d * 0.2)), 0.6, 0.6, 1.2, 10, tc, true, K_METAL)
	cd.boxes.append([xf * Transform3D(Basis(), Vector3(0, total * 0.5, 0)), Vector3(w, total, d)])

static func _office(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, floors: int, rng: RandomNumberGenerator) -> void:
	var fh := 3.8
	var total := floors * fh
	var frame = [Color(0.82, 0.83, 0.85), Color(0.7, 0.72, 0.75), Color(0.88, 0.86, 0.8)][rng.randi() % 3]
	var glass_tint = [Color(0.35, 0.5, 0.6), Color(0.3, 0.42, 0.45), Color(0.45, 0.5, 0.55)][rng.randi() % 3]
	_box(kit, xf, Vector3(0, 2.5, 0), Vector3(w + 1.0, 5.0, d + 1.0), frame.darkened(0.1))   # podium
	for f in range(1, floors):
		var y := f * fh
		_box(kit, xf, Vector3(0, y + 0.3, 0), Vector3(w, 0.6, d), frame)
		kit.add_box(xf * Transform3D(Basis(), Vector3(0, y + 0.6 + (fh - 0.6) * 0.5, 0)), Vector3(w - 0.3, fh - 0.6, d - 0.3), glass_tint, Vector2(1, rng.randf()), true)
	_box(kit, xf, Vector3(0, total + 0.6, 0), Vector3(w, 1.2, d), frame)
	_box(kit, xf, Vector3(w * 0.15, total + 2.0, d * 0.1), Vector3(w * 0.35, 1.6, d * 0.3), Color(0.5, 0.5, 0.5), K_METAL)
	# aviation light
	_box(kit, xf, Vector3(0, total + 1.4, 0), Vector3(0.3, 0.3, 0.3), Color(1, 0.1, 0.05), Vector2(2, 0))
	cd.boxes.append([xf * Transform3D(Basis(), Vector3(0, total * 0.5, 0)), Vector3(w + 1.0, total, d + 1.0)])

static func _apartment(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, floors: int, rng: RandomNumberGenerator) -> void:
	var fh := 3.1
	var total := floors * fh
	var wall: Color = [Color(0.92, 0.9, 0.85), Color(0.85, 0.82, 0.74), Color(0.78, 0.82, 0.86)][rng.randi() % 3]
	var accent: Color = SIGN_COLS[rng.randi() % SIGN_COLS.size()].lightened(0.2)
	_box(kit, xf, Vector3(0, total * 0.5, 0), Vector3(w, total, d), wall)
	var cols := int(w / 4.0)
	for f in range(1, floors):
		var y := f * fh + 1.5
		for c in cols:
			var x := -w * 0.5 + (c + 0.5) * (w / cols)
			kit.add_box(xf * Transform3D(Basis(), Vector3(x, y, -d * 0.5 - 0.02)), Vector3(1.6, 1.5, 0.04), GLASS, Vector2(1, rng.randf()), true)
			kit.add_box(xf * Transform3D(Basis(), Vector3(x, y, d * 0.5 + 0.02)), Vector3(1.6, 1.5, 0.04), GLASS, Vector2(1, rng.randf()), true)
			if c % 2 == 0:
				_box(kit, xf, Vector3(x, f * fh + 0.5, -d * 0.5 - 0.6), Vector3(3.2, 0.12, 1.2), wall.darkened(0.15))
	# vertical accent stripe
	_box(kit, xf, Vector3(w * 0.5 - 1.0, total * 0.5, -d * 0.5 - 0.05), Vector3(1.2, total, 0.1), accent)
	_box(kit, xf, Vector3(0, total + 1.0, 0), Vector3(w * 0.3, 2.0, d * 0.4), wall.darkened(0.2))
	cd.boxes.append([xf * Transform3D(Basis(), Vector3(0, total * 0.5, 0)), Vector3(w, total, d)])

static func _house_modern(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var wall: Color = [Color(0.94, 0.93, 0.9), Color(0.82, 0.8, 0.76), Color(0.55, 0.55, 0.55), Color(0.92, 0.85, 0.75)][rng.randi() % 4]
	var floors := 1 if rng.randf() < 0.55 else 2
	var h := 3.4 * floors
	_box(kit, xf, Vector3(0, 0.15, 0), Vector3(w, 0.3, d), Color(0.55, 0.55, 0.53))
	_box(kit, xf, Vector3(w * 0.15, 0.3 + h * 0.5, d * 0.1), Vector3(w * 0.7, h, d * 0.8), wall)
	# carport with roof slab
	_box(kit, xf, Vector3(-w * 0.35, 2.9, -d * 0.1), Vector3(w * 0.3, 0.2, d * 0.6), Color(0.3, 0.3, 0.3))
	_box(kit, xf, Vector3(-w * 0.48, 1.5, -d * 0.35), Vector3(0.15, 2.8, 0.15), Color(0.3, 0.3, 0.3))
	# stone cladding accent
	_box(kit, xf, Vector3(w * 0.38, 0.3 + h * 0.5, -d * 0.3 - 0.03), Vector3(w * 0.22, h, 0.06), Color(0.45, 0.38, 0.32))
	_window(kit, xf, Vector3(w * 0.05, 1.8, -d * 0.3 - 0.02), 1.6, 1.4, 0.0, rng.randf(), Color(0.15, 0.15, 0.15))
	if floors == 2:
		_window(kit, xf, Vector3(w * 0.15, 5.0, -d * 0.3 - 0.02), 2.4, 1.4, 0.0, rng.randf(), Color(0.15, 0.15, 0.15))
	var roof: Color = ROOF_TILE[3] if rng.randf() < 0.6 else ROOF_TILE[0]
	kit.add_hip_roof(xf * Vector3(w * 0.15, 0.3 + h, d * 0.1), w * 0.7, d * 0.8, 1.4, xf.basis.get_euler().y, roof, 0.3, 0.4)
	# black metal fence & sliding gate (pagar)
	var fz := -d * 0.5 + 0.05
	for i in int(w / 0.25):
		var x := -w * 0.5 + i * 0.25
		_box(kit, xf, Vector3(x, 0.9, fz), Vector3(0.04, 1.5, 0.04), Color(0.08, 0.08, 0.08), K_METAL)
	_box(kit, xf, Vector3(0, 1.62, fz), Vector3(w, 0.06, 0.06), Color(0.08, 0.08, 0.08), K_METAL)
	_box(kit, xf, Vector3(0, 0.25, fz), Vector3(w, 0.5, 0.15), wall.darkened(0.1))
	if rng.randf() < 0.5:
		cd.add_instance("parked_car", xf * Transform3D(Basis(Vector3.UP, 0.0), Vector3(-w * 0.35, 0.3, -d * 0.05)))

static func _minimarket(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var h := 4.2
	_box(kit, xf, Vector3(0, 0.15, -2.0), Vector3(w, 0.3, d + 4.0), Color(0.6, 0.6, 0.58))
	_box(kit, xf, Vector3(0, 0.3 + h * 0.5, 0), Vector3(w, h, d), Color(0.95, 0.95, 0.95))
	_box(kit, xf, Vector3(0, 1.6, -d * 0.5 - 0.02), Vector3(w * 0.85, 2.6, 0.04), GLASS, Vector2(1, 0.9))
	_box(kit, xf, Vector3(0, h - 0.4, -d * 0.5 - 0.1), Vector3(w, 1.0, 0.15), Color(0.8, 0.08, 0.1), K_SIGN)
	_box(kit, xf, Vector3(0, h + 0.3, -d * 0.5 - 0.1), Vector3(w, 0.4, 0.15), Color(0.1, 0.3, 0.7), K_SIGN)
	var lt := xf * Transform3D(Basis(Vector3.UP, PI), Vector3(0, h - 0.4, -d * 0.5 - 0.19))
	cd.labels.append(["SEJAHTERA MART", lt, 64, Color(1, 1, 1), 0.009])
	cd.spots.append({"type": "customer", "pos": xf * Vector3(2.0, 0.3, -d * 0.5 - 2.5), "yaw": xf.basis.get_euler().y, "radius": 2.0})
	cd.spots.append({"type": "parking_attendant", "pos": xf * Vector3(-w * 0.3, 0.3, -d * 0.5 - 4.5), "yaw": xf.basis.get_euler().y + PI, "radius": 2.5})
	for i in 3:
		cd.add_instance("parked_motor", xf * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-w * 0.4 + i * 0.9, 0.3, -d * 0.5 - 3.5)))

static func _wooden(cd: ChunkData, kit: MeshKit, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator) -> void:
	var wood := WOOD.lightened(rng.randf() * 0.2)
	for x in [-w * 0.45, w * 0.45]:
		for z in [-d * 0.45, d * 0.45]:
			_box(kit, xf, Vector3(x, 0.4, z), Vector3(0.2, 0.8, 0.2), wood.darkened(0.3))
	_box(kit, xf, Vector3(0, 0.85, 0), Vector3(w, 0.1, d), wood.darkened(0.2))
	_box(kit, xf, Vector3(0, 0.9 + 1.4, 0), Vector3(w, 2.8, d), wood)
	for i in 5:
		_box(kit, xf, Vector3(0, 1.1 + i * 0.55, -d * 0.5 - 0.02), Vector3(w, 0.04, 0.02), wood.darkened(0.25))
	_window(kit, xf, Vector3(w * 0.2, 2.3, -d * 0.5 - 0.02), 1.0, 0.9, 0.0, rng.randf(), wood.darkened(0.4))
	_box(kit, xf, Vector3(-w * 0.2, 1.9, -d * 0.5 - 0.04), Vector3(0.8, 2.0, 0.05), wood.darkened(0.35))
	var roof := Color(0.25, 0.4, 0.3) if rng.randf() < 0.5 else Color(0.55, 0.28, 0.18)
	kit.add_gable_roof(xf * Vector3(0, 3.7, 0), w, d, 2.2, xf.basis.get_euler().y + PI * 0.5, roof, wood, 0.5)

static func _pos_ronda(cd: ChunkData, kit: MeshKit, xf: Transform3D, rng: RandomNumberGenerator) -> void:
	_box(kit, xf, Vector3(0, 0.5, 0), Vector3(2.4, 0.1, 2.0), WOOD)
	for x in [-1.1, 1.1]:
		for z in [-0.9, 0.9]:
			_box(kit, xf, Vector3(x, 1.25, z), Vector3(0.12, 2.5, 0.12), WOOD.darkened(0.2))
	kit.add_gable_roof(xf * Vector3(0, 2.5, 0), 2.4, 2.0, 0.8, xf.basis.get_euler().y, Color(0.55, 0.27, 0.16), WOOD, 0.3)
	# kentongan (bamboo slit drum)
	kit.add_cylinder(xf * Transform3D(Basis(), Vector3(1.1, 1.6, -0.95)), 0.08, 0.08, 0.7, 6, Color(0.7, 0.6, 0.3))
	cd.spots.append({"type": "sit", "pos": xf * Vector3(0, 0.55, 0), "yaw": xf.basis.get_euler().y, "radius": 0.6})

static func _lod_block(kit: MeshKit, xf: Transform3D, lot: Dictionary, rng: RandomNumberGenerator) -> void:
	var w: float = lot["w"]
	var d: float = lot["d"]
	var t := str(lot["type"])
	var h := 3.5
	var col: Color = PLASTER[rng.randi() % PLASTER.size()]
	match t:
		"ruko": h = 3.6 * int(lot.get("floors", 2))
		"office": h = 3.8 * int(lot.get("floors", 10)); col = Color(0.5, 0.6, 0.68)
		"apartment": h = 3.1 * int(lot.get("floors", 12)); col = Color(0.85, 0.84, 0.8)
		"warung", "pos_ronda": h = 2.6
	kit.add_box(xf * Transform3D(Basis(), Vector3(0, h * 0.5, 0)), Vector3(w, h, d), col)
	if t in ["rumah", "rumah_bata", "joglo", "wooden", "warung", "house_modern", "villa"]:
		kit.add_hip_roof(xf * Vector3(0, h, 0), w, d, 1.6, xf.basis.get_euler().y, ROOF_TILE[rng.randi() % 3], 0.3, 0.3)
