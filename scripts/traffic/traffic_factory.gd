class_name TrafficFactory
extends RefCounted
## Builds visuals for NPC vehicles. Meshes are cached and shared between
## instances; per-vehicle state (lights) is shown by swapping shared materials.

const TYPES := {
	"motorcycle": {"length": 1.9, "width": 0.75, "speed": 1.0, "accel": 2.6},
	"car": {"length": 4.2, "width": 1.7, "speed": 1.0, "accel": 2.2},
	"angkot": {"length": 4.1, "width": 1.66, "speed": 0.85, "accel": 1.8},
	"pickup": {"length": 4.5, "width": 1.68, "speed": 0.9, "accel": 1.8},
	"box_truck": {"length": 6.2, "width": 2.0, "speed": 0.8, "accel": 1.3},
	"truck": {"length": 7.4, "width": 2.2, "speed": 0.72, "accel": 1.0},
	"bus": {"length": 11.8, "width": 2.5, "speed": 0.82, "accel": 1.0},
	"ambulance": {"length": 4.7, "width": 1.75, "speed": 1.15, "accel": 2.4},
	"police": {"length": 4.4, "width": 1.73, "speed": 1.0, "accel": 2.2},
}
const CAR_IDS := ["kencana_mungil", "kencana_lincah", "rajawali_keluarga", "rajawali_sahabat", "kencana_riang",
	"kencana_anggun", "rajawali_priyayi", "satria_perkasa", "satria_gagah", "satria_tangguh"]
const CAR_PAINTS := [Color("f2f2f0"), Color("1c1c1f"), Color("9aa3ad"), Color("c8102e"), Color("f2f2f0"), Color("5d6670"),
	Color("1f4e9c"), Color("7a1f3d"), Color("e8e4dc"), Color("2f2f33"), Color("b8b2a8")]
const ANGKOT_COLS := [Color(0.1, 0.45, 0.8), Color(0.15, 0.6, 0.25), Color(0.85, 0.15, 0.15), Color(0.95, 0.7, 0.1), Color(0.55, 0.15, 0.6)]

static var _cache: Dictionary = {}

static func moto_rider_kit(kit: MeshKit, body_col: Color, with_rider: bool, helmet: Color, shirt: Color) -> void:
	var dark := Color(0.08, 0.08, 0.09)
	# wheels
	for z in [-0.62, 0.62]:
		kit.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 0.27, z)), 0.27, 0.27, 0.1, 12, dark, true)
		kit.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(0, 0.27, z)), 0.14, 0.14, 0.12, 8, Color(0.6, 0.6, 0.62), true)
	# scooter body (matic) — floorboard, front shield, seat, rear body
	kit.add_box(Transform3D(Basis(), Vector3(0, 0.42, 0.05)), Vector3(0.32, 0.12, 0.6), dark)
	kit.add_box(Transform3D(Basis(Vector3.RIGHT, -0.35), Vector3(0, 0.75, -0.42)), Vector3(0.38, 0.7, 0.14), body_col)
	kit.add_box(Transform3D(Basis(), Vector3(0, 0.66, 0.45)), Vector3(0.36, 0.36, 0.62), body_col)
	kit.add_box(Transform3D(Basis(), Vector3(0, 0.88, 0.38)), Vector3(0.3, 0.1, 0.66), Color(0.1, 0.1, 0.1))
	kit.add_box(Transform3D(Basis(Vector3.RIGHT, -0.4), Vector3(0, 0.62, -0.62)), Vector3(0.14, 0.5, 0.08), Color(0.3, 0.3, 0.3))
	kit.add_box(Transform3D(Basis(), Vector3(0, 1.08, -0.52)), Vector3(0.62, 0.04, 0.04), dark)        # handlebar
	kit.add_box(Transform3D(Basis(), Vector3(0, 1.08, -0.6)), Vector3(0.2, 0.12, 0.1), body_col)      # headlight housing
	for s in [-1.0, 1.0]:
		kit.add_box(Transform3D(Basis(), Vector3(s * 0.2, 1.25, -0.5)), Vector3(0.02, 0.28, 0.02), dark)   # mirrors
		kit.add_box(Transform3D(Basis(), Vector3(s * 0.2, 1.38, -0.5)), Vector3(0.1, 0.06, 0.02), dark)
	if with_rider:
		var skin := Color(0.62, 0.45, 0.32)
		var pants := Color(0.12, 0.14, 0.22)
		kit.add_box(Transform3D(Basis(Vector3.RIGHT, 0.15), Vector3(0, 1.28, 0.3)), Vector3(0.42, 0.62, 0.26), shirt)   # torso
		kit.add_sphere(Vector3(0, 1.74, 0.2), Vector3(0.15, 0.16, 0.16), 4, 8, helmet)                                    # helmet
		kit.add_box(Transform3D(Basis(), Vector3(0, 1.72, 0.06)), Vector3(0.2, 0.08, 0.04), Color(0.1, 0.1, 0.1))       # visor
		for s in [-1.0, 1.0]:
			kit.add_beam(Vector3(s * 0.2, 1.5, 0.28), Vector3(s * 0.28, 1.1, -0.48), 0.09, 0.09, shirt)                 # arms
			kit.add_beam(Vector3(s * 0.13, 0.98, 0.42), Vector3(s * 0.17, 0.95, -0.02), 0.14, 0.14, pants)             # thighs
			kit.add_beam(Vector3(s * 0.17, 0.95, -0.02), Vector3(s * 0.15, 0.5, 0.02), 0.11, 0.11, pants)              # shins
			kit.add_box(Transform3D(Basis(), Vector3(s * 0.15, 0.48, -0.05)), Vector3(0.1, 0.08, 0.22), Color(0.1, 0.1, 0.1))
			kit.add_sphere(Vector3(s * 0.28, 1.1, -0.5), Vector3(0.05, 0.05, 0.05), 2, 4, skin)

static func motorcycle_mesh(body_col: Color, with_rider: bool, helmet := Color(0.9, 0.9, 0.9), shirt := Color(0.2, 0.3, 0.6)) -> ArrayMesh:
	var key := "moto_%s_%s_%s_%s" % [body_col.to_html(), with_rider, helmet.to_html(), shirt.to_html()]
	if _cache.has(key):
		return _cache[key]
	var kit := MeshKit.new()
	moto_rider_kit(kit, body_col, with_rider, helmet, shirt)
	var m := kit.commit(null, Mats.vertex_color(0.55, 0.1))
	_cache[key] = m
	return m

static func parked_car_mesh() -> ArrayMesh:
	if _cache.has("parked_car"):
		return _cache["parked_car"]
	var d := VehicleCatalog.get_data("rajawali_keluarga")
	var v = CarFactory.build(d, {"paint": "b8b2a8"}, 1)
	# Flatten into one mesh with explicit materials so it can be MultiMesh-instanced.
	var src: ArrayMesh = v.body.mesh
	var m := ArrayMesh.new()
	for i in src.get_surface_count():
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(i))
		var mat := src.surface_get_material(i)
		m.surface_set_material(i, mat if mat else Mats.paint(Color("b8b2a8")))
	# wheels baked in
	var wk := MeshKit.new()
	var ax = CarFactory.axle_z(d)
	for z in [ax.x, ax.y]:
		for x in [-d.track * 0.5, d.track * 0.5]:
			wk.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(x, d.wheel_radius, z)), d.wheel_radius, d.wheel_radius, d.tire_width, 12, Color(0.06, 0.06, 0.06), true)
	wk.commit(m, Mats.vertex_color(0.9))
	v.free()
	_cache["parked_car"] = m
	return m

## Returns a CarVisual for an NPC vehicle of `type`, baked to a single mesh
## (one node, one draw call; see CarBaker).
static func build(type: String, rng: RandomNumberGenerator) -> CarVisual:
	# Make the random choices first; if that model was baked before, take it
	# straight from the cache (no multi-part build). Otherwise replay the
	# same choices and build + bake it once.
	var st := rng.state
	var pick := _build_parts(type, rng, true)
	if CarBaker.has(pick[1]):
		return CarBaker.instance(pick[1], pick[2])
	rng.state = st
	var r := _build_parts(type, rng)
	CarBaker.bake(r[0], r[1])
	return r[0]

## Builds the multi-node visual and returns [visual, geometry cache key].
## With `dry`, only makes the random choices: returns [null, key, paint].
static func _build_parts(type: String, rng: RandomNumberGenerator, dry := false) -> Array:
	match type:
		"car", "pickup", "police":
			var id: String
			if type == "pickup":
				id = "satria_tangguh"
			elif type == "police":
				id = "kencana_anggun"
			else:
				id = CAR_IDS[rng.randi() % CAR_IDS.size()]
			var d := VehicleCatalog.get_data(id)
			var paint: Color = CAR_PAINTS[rng.randi() % CAR_PAINTS.size()]
			if type == "police":
				paint = Color(0.93, 0.93, 0.93)
			var ws := rng.randi() % 3
			if dry:
				return [null, "%s_%s_%d" % [type, id, ws], paint]
			var v = CarFactory.build(d, {"paint": paint.to_html(false), "wheel_style": ws}, 1)
			if type == "police":
				_add_light_bar(v, d.height + 0.02, -d.length * 0.5 + d.hood_length + d.windshield_length + 0.5, Color(0.1, 0.2, 0.9), Color(0.9, 0.1, 0.1))
				_add_stripe(v, d, Color(0.05, 0.1, 0.35))
			return [v, "%s_%s_%d" % [type, id, ws]]
		"angkot":
			var d := VehicleCatalog.get_data("rajawali_serbaguna")
			var col: Color = ANGKOT_COLS[rng.randi() % ANGKOT_COLS.size()]
			if dry:
				return [null, "angkot", col]
			var v = CarFactory.build(d, {"paint": col.to_html(false)}, 1)
			_add_stripe(v, d, Color(0.95, 0.95, 0.95))
			# roof route sign
			var kit := MeshKit.new()
			kit.add_box(Transform3D(Basis(), Vector3(0, d.height + 0.12, -d.length * 0.5 + 0.8)), Vector3(0.9, 0.22, 0.3), Color(0.95, 0.85, 0.2))
			_attach(v, kit, "roof_sign")
			return [v, "angkot"]
		"ambulance":
			var d := VehicleCatalog.get_data("rajawali_serbaguna")
			if dry:
				return [null, "ambulance", Color("f2f2f0")]
			var v = CarFactory.build(d, {"paint": "f2f2f0"}, 1)
			_add_stripe(v, d, Color(0.85, 0.1, 0.1))
			_add_light_bar(v, d.height + 0.02, -d.length * 0.5 + 0.6, Color(0.9, 0.1, 0.1), Color(0.9, 0.1, 0.1))
			return [v, "ambulance"]
		"bus", "truck", "box_truck":
			return _big_vehicle(type, rng, dry)
	return _moto_visual(rng, dry)

static func _attach(v: CarVisual, kit: MeshKit, name: String, mat: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = kit.commit(null, mat if mat else Mats.vertex_color(0.5, 0.2))
	v.add_child(mi)
	return mi

static func _add_stripe(v: CarVisual, d: VehicleData, col: Color) -> void:
	var key := "stripe_%s_%s" % [d.id, col.to_html()]
	var mi := MeshInstance3D.new()
	if _cache.has(key):
		mi.mesh = _cache[key]
	else:
		var kit := MeshKit.new()
		for s in [-1.0, 1.0]:
			kit.add_box(Transform3D(Basis(), Vector3(s * (d.width * 0.5 + 0.004), d.belt_height - 0.22, 0.1)), Vector3(0.01, 0.14, d.length * 0.82), col)
		mi.mesh = kit.commit(null, Mats.vertex_color(0.4, 0.1))
		_cache[key] = mi.mesh
	v.add_child(mi)

static func _add_light_bar(v: CarVisual, y: float, z: float, c1: Color, c2: Color) -> void:
	var kit := MeshKit.new()
	kit.add_box(Transform3D(Basis(), Vector3(0, y + 0.06, z)), Vector3(1.1, 0.1, 0.25), Color(0.15, 0.15, 0.15))
	_attach(v, kit, "LightBarBase")
	var lk := MeshKit.new()
	lk.add_box(Transform3D(Basis(), Vector3(-0.3, y + 0.16, z)), Vector3(0.4, 0.1, 0.22), Color(1, 1, 1))
	var rk := MeshKit.new()
	rk.add_box(Transform3D(Basis(), Vector3(0.3, y + 0.16, z)), Vector3(0.4, 0.1, 0.22), Color(1, 1, 1))
	var l := _attach(v, lk, "BeaconL", Mats.emissive(c1, 4.0))
	var r := _attach(v, rk, "BeaconR", Mats.emissive(c2, 4.0))
	v.set_meta("beacons", [l, r])

static func _moto_visual(rng: RandomNumberGenerator, dry := false) -> Array:
	var body_cols := [Color(0.1, 0.1, 0.12), Color(0.85, 0.1, 0.1), Color(0.95, 0.95, 0.95), Color(0.1, 0.3, 0.7), Color(0.5, 0.5, 0.55), Color(0.9, 0.6, 0.7)]
	var helmets := [Color(0.95, 0.95, 0.95), Color(0.1, 0.1, 0.1), Color(0.85, 0.1, 0.1), Color(0.2, 0.5, 0.2), Color(0.95, 0.7, 0.1)]
	var shirts := [Color(0.2, 0.3, 0.6), Color(0.15, 0.5, 0.25), Color(0.8, 0.2, 0.2), Color(0.3, 0.3, 0.3), Color(0.9, 0.85, 0.7), Color(0.95, 0.5, 0.1)]
	var bc: Color = body_cols[rng.randi() % body_cols.size()]
	var hc: Color = helmets[rng.randi() % helmets.size()]
	var sc: Color = shirts[rng.randi() % shirts.size()]
	if dry:
		return [null, "moto_%s_%s_%s" % [bc.to_html(), hc.to_html(), sc.to_html()], Color(0.8, 0.8, 0.8)]
	var v := CarVisual.new()
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = motorcycle_mesh(bc, true, hc, sc)
	v.add_child(body)
	v.body = body
	var lamps := {}
	var specs := {"head": [Vector3(0, 1.08, -0.66), Vector3(0.14, 0.08, 0.03)], "tail": [Vector3(0, 0.82, 0.78), Vector3(0.16, 0.06, 0.03)],
		"rev": [Vector3(0, 0.0, 0.0), Vector3(0.001, 0.001, 0.001)], "ind_l": [Vector3(-0.16, 1.02, -0.64), Vector3(0.05, 0.04, 0.03)],
		"ind_r": [Vector3(0.16, 1.02, -0.64), Vector3(0.05, 0.04, 0.03)]}
	for k in specs:
		var key = "moto_lamp_" + k
		var mi := MeshInstance3D.new()
		if _cache.has(key):
			mi.mesh = _cache[key]
		else:
			var kit := MeshKit.new()
			kit.add_box(Transform3D(Basis(), specs[k][0]), specs[k][1], Color(1, 1, 1))
			mi.mesh = kit.commit()
			_cache[key] = mi.mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.add_child(mi)
		lamps[k] = mi
	v.lamps = lamps
	v.lamp_mats = CarFactory._lamps()
	v.set_lamp_state(true, false, false, false, false)   # motorbikes ride with lights on (law)
	return [v, "moto_%s_%s_%s" % [bc.to_html(), hc.to_html(), sc.to_html()]]

static func _big_vehicle(type: String, rng: RandomNumberGenerator, dry := false) -> Array:
	var variant := rng.randi() % 3
	var key := "%s_%d" % [type, variant]
	if dry:
		return [null, key, Color(0.8, 0.8, 0.8)]
	var v := CarVisual.new()
	var body := MeshInstance3D.new()
	body.name = "Body"
	if _cache.has(key):
		body.mesh = _cache[key]
	else:
		var kit := MeshKit.new()
		var glass := MeshKit.new()
		var dark := Color(0.06, 0.06, 0.07)
		match type:
			"bus":
				var liv: Color = [Color(0.95, 0.95, 0.95), Color(0.1, 0.35, 0.65), Color(0.85, 0.45, 0.1)][variant]
				var acc: Color = [Color(0.85, 0.1, 0.15), Color(0.95, 0.8, 0.2), Color(0.1, 0.2, 0.4)][variant]
				var L := 11.8
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.9, 0)), Vector3(2.5, 2.9, L), liv)
				kit.add_box(Transform3D(Basis(), Vector3(0, 3.38, 0.2)), Vector3(2.3, 0.12, L - 1.0), liv.darkened(0.05))
				for s in [-1.0, 1.0]:
					kit.add_box(Transform3D(Basis(), Vector3(s * 1.255, 1.15, 0)), Vector3(0.02, 0.35, L - 1.0), acc)
					kit.add_box(Transform3D(Basis(), Vector3(s * 1.256, 1.45, 0)), Vector3(0.02, 0.08, L - 1.0), acc.lightened(0.3))
					glass.add_box(Transform3D(Basis(), Vector3(s * 1.255, 2.45, 0.3)), Vector3(0.02, 1.05, L - 2.0), Color(0.1, 0.12, 0.14))
				glass.add_box(Transform3D(Basis(Vector3.RIGHT, -0.08), Vector3(0, 2.3, -L * 0.5 - 0.02)), Vector3(2.3, 1.6, 0.04), Color(0.1, 0.12, 0.14))
				kit.add_box(Transform3D(Basis(), Vector3(0, 0.85, -L * 0.5 - 0.05)), Vector3(2.5, 0.5, 0.12), dark)
				for z in [-L * 0.5 + 2.2, L * 0.5 - 2.8, L * 0.5 - 4.0]:
					for x in [-1.08, 1.08]:
						kit.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(x, 0.5, z)), 0.5, 0.5, 0.32, 12, dark, true)
			"truck":
				var cab: Color = [Color(0.95, 0.8, 0.15), Color(0.2, 0.55, 0.3), Color(0.85, 0.85, 0.85)][variant]
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.55, -2.85)), Vector3(2.1, 1.7, 1.6), cab)
				kit.add_box(Transform3D(Basis(), Vector3(0, 2.5, -2.75)), Vector3(2.0, 0.25, 1.4), cab.darkened(0.1))
				glass.add_box(Transform3D(Basis(Vector3.RIGHT, -0.1), Vector3(0, 1.95, -3.66)), Vector3(1.9, 0.75, 0.04), Color(0.1, 0.12, 0.14))
				kit.add_box(Transform3D(Basis(), Vector3(0, 0.7, -3.7)), Vector3(2.15, 0.35, 0.15), dark)
				kit.add_box(Transform3D(Basis(), Vector3(0, 0.85, 0.6)), Vector3(1.0, 0.3, 6.0), dark)   # chassis
				# wooden cargo bed (bak kayu) with painted tailgate
				var wood := Color(0.55, 0.35, 0.18)
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.1, 0.9)), Vector3(2.2, 0.15, 5.0), wood.darkened(0.2))
				for s in [-1.0, 1.0]:
					kit.add_box(Transform3D(Basis(), Vector3(s * 1.08, 1.75, 0.9)), Vector3(0.06, 1.2, 5.0), wood)
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.75, -1.58)), Vector3(2.2, 1.2, 0.06), wood)
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.75, 3.4)), Vector3(2.2, 1.2, 0.06), [Color(0.1, 0.4, 0.75), Color(0.85, 0.2, 0.15), Color(0.2, 0.6, 0.3)][variant])
				# cargo: sacks or tarp
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.9, 0.9)), Vector3(2.0, 1.1, 4.6), [Color(0.85, 0.8, 0.65), Color(0.2, 0.35, 0.7), Color(0.45, 0.6, 0.3)][variant])
				for z in [-2.9, 1.8, 2.8]:
					for x in [-0.95, 0.95]:
						kit.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(x, 0.48, z)), 0.48, 0.48, 0.3, 12, dark, true)
			_:
				var cab2: Color = [Color(0.95, 0.95, 0.95), Color(0.15, 0.3, 0.6), Color(0.8, 0.1, 0.1)][variant]
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.3, -2.4)), Vector3(1.9, 1.5, 1.5), cab2)
				glass.add_box(Transform3D(Basis(Vector3.RIGHT, -0.1), Vector3(0, 1.65, -3.16)), Vector3(1.75, 0.65, 0.04), Color(0.1, 0.12, 0.14))
				kit.add_box(Transform3D(Basis(), Vector3(0, 0.55, -3.18)), Vector3(1.95, 0.3, 0.12), dark)
				kit.add_box(Transform3D(Basis(), Vector3(0, 1.75, 0.8)), Vector3(2.0, 2.3, 4.2), Color(0.92, 0.92, 0.9))
				for s in [-1.0, 1.0]:
					kit.add_box(Transform3D(Basis(), Vector3(s * 1.005, 1.9, 0.8)), Vector3(0.02, 0.8, 3.4), [Color(0.1, 0.5, 0.3), Color(0.9, 0.5, 0.1), Color(0.2, 0.3, 0.7)][variant])
				kit.add_box(Transform3D(Basis(), Vector3(0, 0.7, 0.3)), Vector3(0.9, 0.25, 5.0), dark)
				for z in [-2.4, 1.9]:
					for x in [-0.88, 0.88]:
						kit.add_cylinder(Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(x, 0.42, z)), 0.42, 0.42, 0.28, 12, dark, true)
		var mesh := kit.commit(null, Mats.vertex_color(0.5, 0.15))
		glass.commit(mesh, Mats.glass(1.0))
		_cache[key] = mesh
		body.mesh = mesh
	v.add_child(body)
	v.body = body
	# lamps
	var L: float = TYPES[type]["length"]
	var W: float = TYPES[type]["width"]
	var front_z := -L * 0.5 - 0.04 if type == "bus" else (-3.72 if type == "truck" else -3.22)
	var rear_z := L * 0.5 + 0.02 if type == "bus" else (3.45 if type == "truck" else 2.92)
	var specs := {
		"head": [[Vector3(-W * 0.36, 0.95, front_z), Vector3(W * 0.36, 0.95, front_z)], Vector3(0.3, 0.16, 0.04)],
		"tail": [[Vector3(-W * 0.42, 1.0, rear_z), Vector3(W * 0.42, 1.0, rear_z)], Vector3(0.18, 0.25, 0.04)],
		"rev": [[Vector3(-W * 0.3, 0.9, rear_z)], Vector3(0.1, 0.08, 0.04)],
		"ind_l": [[Vector3(-W * 0.46, 1.15, front_z), Vector3(-W * 0.42, 1.3, rear_z)], Vector3(0.12, 0.08, 0.05)],
		"ind_r": [[Vector3(W * 0.46, 1.15, front_z), Vector3(W * 0.42, 1.3, rear_z)], Vector3(0.12, 0.08, 0.05)],
	}
	for k in specs:
		var lkey := "%s_lamp_%s" % [type, k]
		var mi := MeshInstance3D.new()
		if _cache.has(lkey):
			mi.mesh = _cache[lkey]
		else:
			var lk := MeshKit.new()
			for p in specs[k][0]:
				lk.add_box(Transform3D(Basis(), p), specs[k][1], Color(1, 1, 1))
			mi.mesh = lk.commit()
			_cache[lkey] = mi.mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.add_child(mi)
		v.lamps[k] = mi
	v.lamp_mats = CarFactory._lamps()
	v.set_lamp_state(false, false, false, false, false)
	return [v, key]
