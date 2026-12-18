class_name CarFactory
extends RefCounted
## Procedural car body builder.
## The body is a lofted shell: a side profile (roofline / underside with wheel
## arches) is swept through rounded cross-sections. Faces are classified as
## paint, glass, trim or lamps, so windows, pillars, bumpers and lights fall out
## of one consistent shape instead of stacked boxes.
## Local space: car faces -Z, +X is the car's left?  No: +X is right side when
## looking forward along -Z. Ground is y = 0, origin at the wheelbase centre.

const RING := 9                  # points per half cross-section
const TRIM_DARK := Color(0.07, 0.07, 0.08)
const TRIM_GREY := Color(0.22, 0.22, 0.24)
const CHROME_C := Color(0.8, 0.82, 0.85)

static var _mesh_cache: Dictionary = {}
static var _wheel_cache: Dictionary = {}

# Shared lamp materials (state is shown by swapping material_override).
static var lamp_mats: Dictionary = {}
## Render layer for lamp meshes: the cockpit/hood cameras cull it so the
## player never sees their own headlamp lenses poking above the bonnet.
const LAMP_LAYER := 1 << 9

static func _lamps() -> Dictionary:
	if lamp_mats.is_empty():
		lamp_mats = {
			"head_off": Mats.lamp(Color(0.95, 0.95, 0.9), 0.0),
			"head_on": Mats.lamp(Color(1.0, 0.97, 0.88), 4.0),
			"tail_off": Mats.lamp(Color(0.55, 0.04, 0.04), 0.0),
			"tail_on": Mats.lamp(Color(0.9, 0.05, 0.04), 1.4),
			"brake": Mats.lamp(Color(1.0, 0.08, 0.05), 5.0),
			"rev_off": Mats.lamp(Color(0.85, 0.85, 0.85), 0.0),
			"rev_on": Mats.lamp(Color(1, 1, 1), 3.0),
			"ind_off": Mats.lamp(Color(0.9, 0.5, 0.05), 0.0),
			"ind_on": Mats.lamp(Color(1.0, 0.55, 0.05), 5.0),
		}
	return lamp_mats

## Front / rear axle positions along local Z (nose at -L/2).
static func axle_z(d: VehicleData) -> Vector2:
	var overhang := d.length - d.wheelbase
	var front_share := 0.40 if d.rear_style == "van" else 0.47
	var zf := -d.length * 0.5 + overhang * front_share
	return Vector2(zf, zf + d.wheelbase)

# ------------------------------------------------------------------ profiles
static func _top_points(d: VehicleData) -> Array:
	var L := d.length
	var H := d.height
	var b := d.belt_height
	var hood := d.hood_length
	var ws := d.windshield_length
	var p := []
	p.append(Vector2(0.0, d.nose_height - 0.06))
	p.append(Vector2(0.05, d.nose_height))
	p.append(Vector2(hood * 0.5, lerpf(d.nose_height, b + 0.04, 0.75)))
	p.append(Vector2(hood, b + 0.06))
	p.append(Vector2(hood + ws, H))
	match d.rear_style:
		"sedan":
			p.append(Vector2(L - d.roof_end, H - 0.02))
			p.append(Vector2(L - d.trunk_length, b + 0.14))
			p.append(Vector2(L - 0.06, d.tail_height + 0.02))
			p.append(Vector2(L, d.tail_height - 0.06))
		"pickup":
			var cab_end := L - d.trunk_length
			p.append(Vector2(cab_end - 0.04, H - 0.02))
			p.append(Vector2(cab_end, H - 0.08))
		_:
			var f := 0.15 + 0.6 * clampf(d.roof_end / 0.4, 0.0, 1.0)
			p.append(Vector2(L - d.roof_end, H - 0.01))
			p.append(Vector2(L - 0.03, lerpf(H, b, f)))
			p.append(Vector2(L, lerpf(H, b, f) - 0.03))
	return p

static func _interp(points: Array, s: float) -> float:
	if s <= points[0].x:
		return points[0].y
	for i in range(1, points.size()):
		if s <= points[i].x:
			var a: Vector2 = points[i - 1]
			var c: Vector2 = points[i]
			var t := (s - a.x) / maxf(c.x - a.x, 0.0001)
			return lerpf(a.y, c.y, t)
	return points[-1].y

static func _stations(d: VehicleData, body_len: float, axles: Vector2) -> PackedFloat32Array:
	var st := PackedFloat32Array([0.0, 0.012, 0.04])
	var s := 0.08
	var wf := axles.x + d.length * 0.5
	var wr := axles.y + d.length * 0.5
	var r := d.wheel_radius + 0.07
	while s < body_len - 0.04:
		st.append(s)
		var near := absf(s - wf) < r + 0.05 or absf(s - wr) < r + 0.05
		s += 0.055 if near else 0.11
	st.append(body_len - 0.04)
	st.append(body_len - 0.012)
	st.append(body_len)
	return st

# ------------------------------------------------------------------ body
static func _body_mesh(d: VehicleData, custom: Dictionary, detail: int) -> ArrayMesh:
	var key := "%s_%d_%d_%d" % [d.id, int(custom.get("bodykit", 0)), int(custom.get("spoiler", 0)), detail]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var L := d.length
	var W := d.width
	var half_l := L * 0.5
	var axles := axle_z(d)
	var pickup := d.rear_style == "pickup"
	var body_len := L - d.trunk_length if pickup else L
	var top_pts := _top_points(d)
	var stations := _stations(d, body_len, axles)
	var n_st := stations.size()
	var wf := axles.x + half_l
	var wr := axles.y + half_l
	var arch_r := d.wheel_radius + 0.06
	var rf := 0.30 + d.roundness * 0.3
	var hood := d.hood_length
	var ws := d.windshield_length
	var crown := 0.03
	var vertical_rear := d.roof_end < 0.45 and d.rear_style != "sedan" and not pickup

	# Build the grid of positions [station][k] for the right half (x >= 0).
	var grid := []
	var tops := PackedFloat32Array()
	var gfs := PackedFloat32Array()
	for i in n_st:
		var s: float = stations[i]
		var top := _interp(top_pts, s)
		# light smoothing of the roofline for rounded transitions
		top = (top * 2.0 + _interp(top_pts, s - 0.07) + _interp(top_pts, s + 0.07)) * 0.25
		var bot := d.ground_clearance + 0.04
		bot += 0.10 * (1.0 - smoothstep(0.0, 0.35, s)) + 0.12 * smoothstep(L - 0.45, L, s)
		for w in [wf, wr]:
			var ds: float = s - w
			if absf(ds) < arch_r:
				bot = maxf(bot, d.wheel_radius + sqrt(arch_r * arch_r - ds * ds) * 0.98)
		var plan := 1.0
		if s < rf:
			plan = 0.8 + 0.2 * sqrt(maxf(0.0, 1.0 - pow(1.0 - s / rf, 2.0)))
		elif s > L - rf * 0.8:
			plan = 0.84 + 0.16 * sqrt(maxf(0.0, 1.0 - pow(1.0 - (L - s) / (rf * 0.8), 2.0)))
		var hw := W * 0.5 * plan
		var belt := d.belt_height + 0.04 * (s / L)
		var g := clampf((top - belt - 0.04) / 0.22, 0.0, 1.0)
		var hw_roof := hw * (0.80 if d.category != "van" else 0.9)
		var sh := minf(belt, top) - 0.03
		bot = minf(bot, sh - 0.12)
		var ring := []
		ring.append(Vector2(0.0, bot))
		ring.append(Vector2(hw * 0.9, bot))
		ring.append(Vector2(hw * 0.99, minf(bot + 0.09, sh - 0.08)))
		ring.append(Vector2(hw * 1.0, lerpf(bot, sh, 0.55)))
		ring.append(Vector2(hw * 0.985, sh))
		var gh := [Vector2(hw * 0.95, belt + 0.02), Vector2(hw_roof, top - 0.07), Vector2(hw_roof * 0.86, top - 0.004), Vector2(0.0, top)]
		var hd := [Vector2(hw * 0.93, top - 0.004), Vector2(hw * 0.7, top + crown * 0.45), Vector2(hw * 0.38, top + crown * 0.85), Vector2(0.0, top + crown)]
		for k in 4:
			ring.append(gh[k].lerp(hd[k], 1.0 - g))
		# nose / tail end caps: collapse x toward the centre line
		var xs := 1.0
		if i == 0 or i == n_st - 1:
			xs = 0.0
		elif i == 1 or i == n_st - 2:
			xs = 0.8
		elif i == 2 or i == n_st - 3:
			xs = 0.94
		var pts := []
		for v in ring:
			pts.append(Vector3(v.x * xs, v.y, s - half_l))
		grid.append(pts)
		tops.append(top)
		gfs.append(g)

	# Smooth normals over the grid.
	var nrm := []
	for i in n_st:
		var row := []
		for k in RING:
			var p: Vector3 = grid[i][k]
			var pa: Vector3 = grid[maxi(i - 1, 0)][k]
			var pb: Vector3 = grid[mini(i + 1, n_st - 1)][k]
			var pc: Vector3 = grid[i][maxi(k - 1, 0)]
			var pd: Vector3 = grid[i][mini(k + 1, RING - 1)]
			var t_s := pb - pa
			var t_k := pd - pc
			var n := t_k.cross(t_s)
			if n.length_squared() < 1e-10:
				n = Vector3(0, 1, 0) if k > 4 else Vector3(1, 0, 0)
			if k == 0 or k == 1:
				n = n.lerp(Vector3.DOWN, 0.5)
			row.append(n.normalized())
		nrm.append(row)

	var paint := MeshKit.new()
	var glass := MeshKit.new()
	var trim := MeshKit.new()
	var white := Color(1, 1, 1)
	var b_pillar := hood + ws + (L - d.roof_end - hood - ws) * (0.42 if d.category != "van" else 0.3)
	var side_end := L - d.roof_end - (0.16 if d.rear_style in ["hatch", "sedan"] and d.category != "mpv" else 0.1)
	if pickup:
		side_end = body_len - 0.14
	var c_pillar := -1.0
	if d.category in ["mpv", "suv", "van"]:
		c_pillar = b_pillar + (side_end - b_pillar) * 0.58
	for i in n_st - 1:
		var s0: float = stations[i]
		var s1: float = stations[i + 1]
		var sm := (s0 + s1) * 0.5
		var gm := (gfs[i] + gfs[i + 1]) * 0.5
		var topm := (tops[i] + tops[i + 1]) * 0.5
		var end_face := i == 0 or i == n_st - 2
		for k in RING - 1:
			var kind := 0   # 0 paint, 1 glass, 2 trim-dark
			if k == 0:
				kind = 2
			elif k == 5 and gm > 0.55 and not end_face:
				var in_side := sm > hood + ws * 0.32 and sm < side_end
				var pillar := absf(sm - b_pillar) < 0.055 or (c_pillar > 0.0 and absf(sm - c_pillar) < 0.06)
				if in_side and not pillar:
					kind = 1
			elif k >= 6 and not end_face:
				if sm > hood + 0.03 and sm < hood + ws - 0.02:
					kind = 1
				elif d.rear_style == "sedan" and sm > L - d.roof_end + 0.03 and sm < L - d.trunk_length - 0.03:
					kind = 1
				elif d.rear_style != "sedan" and not pickup and sm > L - d.roof_end + 0.02 and topm > d.belt_height + 0.14:
					kind = 1
			elif end_face and i == n_st - 2 and vertical_rear and k >= 5:
				var y0: float = grid[i][k].y
				if y0 > d.belt_height + 0.12 and topm > d.belt_height + 0.2:
					kind = 1
			if pickup and end_face and i == n_st - 2 and k >= 5 and grid[i][k].y > d.belt_height + 0.1:
				kind = 1
			var target: MeshKit = [paint, glass, trim][kind]
			var col := white if kind != 2 else TRIM_DARK
			# right side quad (x >= 0) and mirrored left side
			_emit(target, grid[i][k], grid[i + 1][k], grid[i + 1][k + 1], grid[i][k + 1],
				nrm[i][k], nrm[i + 1][k], nrm[i + 1][k + 1], nrm[i][k + 1], col, false)
			_emit(target, grid[i][k], grid[i + 1][k], grid[i + 1][k + 1], grid[i][k + 1],
				nrm[i][k], nrm[i + 1][k], nrm[i + 1][k + 1], nrm[i][k + 1], col, true)

	_add_details(d, custom, detail, trim, paint, axles, body_len, top_pts)
	if pickup:
		_add_pickup_bed(d, paint, trim, body_len)

	var mesh := ArrayMesh.new()
	paint.commit(mesh, null)          # surface 0: paint (override per instance)
	glass.commit(mesh, Mats.glass(0.55 if detail == 0 else 1.0))  # surface 1
	trim.commit(mesh, Mats.vertex_color(0.6, 0.1))                 # surface 2
	if detail == 0:
		var interior := _interior(d, axles)
		interior.commit(mesh, Mats.vertex_color(0.8))
	_mesh_cache[key] = mesh
	return mesh

## Emits a quad with per-vertex normals. Mirrors to the left side when asked.
static func _emit(kit: MeshKit, a: Vector3, b: Vector3, c: Vector3, e: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, ne: Vector3, col: Color, mirror: bool) -> void:
	if mirror:
		a.x = -a.x; b.x = -b.x; c.x = -c.x; e.x = -e.x
		na.x = -na.x; nb.x = -nb.x; nc.x = -nc.x; ne.x = -ne.x
	if (a - e).length_squared() < 1e-9 and (b - c).length_squared() < 1e-9:
		return
	var i := kit.vcount()
	kit.add_vertex(a, na, col, Vector2(a.z, a.y))
	kit.add_vertex(b, nb, col, Vector2(b.z, b.y))
	kit.add_vertex(c, nc, col, Vector2(c.z, c.y))
	kit.add_vertex(e, ne, col, Vector2(e.z, e.y))
	# Ring order k goes bottom->top on the right side (+x); station order goes
	# nose->tail (+z). For the right side the outward face is (a,b,c,e) seen
	# from +x, which is clockwise → emit as is. Mirroring flips the winding.
	if mirror:
		kit.indices.append_array([i, i + 2, i + 1, i, i + 3, i + 2])
	else:
		kit.indices.append_array([i, i + 1, i + 2, i, i + 2, i + 3])

static func _add_details(d: VehicleData, custom: Dictionary, detail: int, trim: MeshKit, paint: MeshKit,
		axles: Vector2, body_len: float, top_pts: Array) -> void:
	var L := d.length
	var W := d.width
	var hl := L * 0.5
	var bodykit := int(custom.get("bodykit", 0))
	var spoiler := int(custom.get("spoiler", 0))
	# Bumpers (dark lower bumper lips)
	var fb_y := d.ground_clearance + 0.16
	trim.add_box(Transform3D(Basis(), Vector3(0, fb_y, -hl + 0.06)), Vector3(W * 0.86, 0.16, 0.14), TRIM_GREY)
	var rb_z := -hl + body_len - 0.06
	if d.rear_style != "pickup":
		trim.add_box(Transform3D(Basis(), Vector3(0, fb_y + 0.04, rb_z)), Vector3(W * 0.88, 0.16, 0.14), TRIM_GREY)
	else:
		trim.add_box(Transform3D(Basis(), Vector3(0, fb_y + 0.05, hl - 0.05)), Vector3(W * 0.9, 0.14, 0.14), CHROME_C)
	# Grille styles
	var gy := d.nose_height - 0.2
	var gw := W * (0.42 if d.grille_style < 2 else 0.62)
	var gh := 0.12 + 0.07 * d.grille_style
	trim.add_box(Transform3D(Basis(), Vector3(0, gy, -hl + 0.035)), Vector3(gw, gh, 0.05), TRIM_DARK)
	if d.grille_style >= 2:
		for bar in 3:
			trim.add_box(Transform3D(Basis(), Vector3(0, gy - gh * 0.3 + bar * gh * 0.3, -hl + 0.01)), Vector3(gw * 0.96, 0.018, 0.02), CHROME_C)
	# Lower intake
	trim.add_box(Transform3D(Basis(), Vector3(0, fb_y - 0.02, -hl + 0.0)), Vector3(W * 0.46, 0.07, 0.04), TRIM_DARK)
	# Side mirrors at the A pillar base (both sides)
	var mz := -hl + d.hood_length + 0.14
	for sx in [-1.0, 1.0]:
		var mx: float = sx * (W * 0.5 + 0.06)
		trim.add_box(Transform3D(Basis(), Vector3(mx, d.belt_height + 0.1, mz)), Vector3(0.1, 0.11, 0.16), TRIM_DARK)
		trim.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.02), d.belt_height + 0.06, mz + 0.02)), Vector3(0.08, 0.04, 0.08), TRIM_DARK)
		# door handles
		trim.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 + 0.005), d.belt_height - 0.08, -hl + d.hood_length + 0.75)), Vector3(0.02, 0.03, 0.14), TRIM_GREY)
		if d.category in ["mpv", "suv", "van", "sedan"] or d.rear_style == "pickup":
			trim.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 + 0.005), d.belt_height - 0.08, -hl + d.hood_length + 1.6)), Vector3(0.02, 0.03, 0.14), TRIM_GREY)
	# Number plates (black Indonesian style plates with a white rim)
	trim.add_box(Transform3D(Basis(), Vector3(0, fb_y + 0.02, -hl - 0.012)), Vector3(0.44, 0.13, 0.02), Color(0.04, 0.04, 0.05))
	trim.add_box(Transform3D(Basis(), Vector3(0, fb_y + 0.2, -hl + body_len + 0.01 if d.rear_style != "pickup" else hl + 0.01)), Vector3(0.44, 0.13, 0.02), Color(0.04, 0.04, 0.05))
	# Wheel-arch liners
	for az in [axles.x, axles.y]:
		for sx in [-1.0, 1.0]:
			# only the upper half of the arch, tucked behind the tyre
			trim.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.3), d.wheel_radius * 1.5 + 0.03, az)), Vector3(0.3, d.wheel_radius + 0.1, d.wheel_radius * 1.9), Color(0.03, 0.03, 0.03))
	# Underbody so the car isn't see-through below the shell
	trim.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.14, (axles.x + axles.y) * 0.5)), Vector3(W * 0.62, 0.22, d.wheelbase - d.wheel_radius * 2.2), Color(0.05, 0.05, 0.05))
	# Bodykits
	if bodykit == 1:
		for sx in [-1.0, 1.0]:
			trim.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.01), d.ground_clearance + 0.07, (axles.x + axles.y) * 0.5)), Vector3(0.06, 0.09, d.wheelbase - d.wheel_radius * 2.3), TRIM_DARK)
		trim.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.05, -hl + 0.12)), Vector3(W * 0.92, 0.03, 0.22), TRIM_DARK)
		trim.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.08, -hl + body_len - 0.1)), Vector3(W * 0.7, 0.06, 0.2), TRIM_DARK)
	elif bodykit == 2:
		for az in [axles.x, axles.y]:
			for sx in [-1.0, 1.0]:
				for seg in 5:
					var a := PI * (0.12 + seg * 0.19)
					var r := d.wheel_radius + 0.09
					trim.add_box(Transform3D(Basis(Vector3.RIGHT, a - PI * 0.5), Vector3(sx * (W * 0.5 + 0.015), d.wheel_radius + sin(a) * r, az - cos(a) * r)), Vector3(0.05, 0.03, 0.14), TRIM_DARK)
		trim.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.06, -hl + 0.22)), Vector3(W * 0.6, 0.04, 0.4), CHROME_C)
		var roof_y := _interp(top_pts, d.hood_length + d.windshield_length + 0.4)
		trim.add_box(Transform3D(Basis(), Vector3(0, roof_y + 0.1, -hl + d.hood_length + d.windshield_length + 0.7)), Vector3(W * 0.66, 0.05, 1.0), TRIM_DARK)
	if d.has_roof_rails or bodykit == 2:
		var rz0 := -hl + d.hood_length + d.windshield_length + 0.1
		var rz1 := hl - d.roof_end - 0.1
		var ry := d.height + 0.04
		for sx in [-1.0, 1.0]:
			trim.add_box(Transform3D(Basis(), Vector3(sx * W * 0.36, ry, (rz0 + rz1) * 0.5)), Vector3(0.04, 0.04, rz1 - rz0), Color(0.6, 0.62, 0.64))
	# Spoilers
	if spoiler == 1:
		var z := hl - d.roof_end - 0.02 if d.rear_style != "sedan" else hl - 0.08
		var y := d.height - 0.01 if d.rear_style != "sedan" else d.tail_height + 0.04
		trim.add_box(Transform3D(Basis(Vector3.RIGHT, 0.12), Vector3(0, y, z + 0.08)), Vector3(W * 0.74, 0.035, 0.22), TRIM_DARK)
	elif spoiler == 2:
		var wy := (d.height + 0.08) if d.rear_style in ["hatch", "suv", "van"] else d.tail_height + 0.2
		var wz := hl - d.roof_end + 0.02 if d.rear_style in ["hatch", "suv", "van"] else hl - 0.18
		paint.add_box(Transform3D(Basis(Vector3.RIGHT, 0.08), Vector3(0, wy, wz)), Vector3(W * 0.86, 0.035, 0.26), Color(1, 1, 1))
		for sx in [-1.0, 1.0]:
			trim.add_box(Transform3D(Basis(), Vector3(sx * W * 0.3, wy - 0.07, wz)), Vector3(0.03, 0.14, 0.1), TRIM_DARK)

static func _add_pickup_bed(d: VehicleData, paint: MeshKit, trim: MeshKit, body_len: float) -> void:
	var L := d.length
	var W := d.width
	var hl := L * 0.5
	var z0 := -hl + body_len + 0.03
	var z1 := hl
	var bed_l := z1 - z0
	var floor_y := d.wheel_radius * 2.0 + 0.08
	var rail_y := d.belt_height + 0.02
	var h := rail_y - floor_y
	var zc := (z0 + z1) * 0.5
	var white := Color(1, 1, 1)
	for sx in [-1.0, 1.0]:
		paint.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.04), floor_y + h * 0.5, zc)), Vector3(0.08, h, bed_l), white)
		# lower side panel down to the arch line
		paint.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.04), d.ground_clearance + 0.25 + (floor_y - d.ground_clearance - 0.25) * 0.5, zc - bed_l * 0.32)), Vector3(0.08, floor_y - d.ground_clearance - 0.25, bed_l * 0.36), white)
		paint.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.04), d.ground_clearance + 0.25 + (floor_y - d.ground_clearance - 0.25) * 0.5, z1 - 0.12)), Vector3(0.08, floor_y - d.ground_clearance - 0.25, 0.24), white)
	paint.add_box(Transform3D(Basis(), Vector3(0, floor_y + h * 0.5, z1 - 0.04)), Vector3(W - 0.02, h, 0.08), white)   # tailgate
	paint.add_box(Transform3D(Basis(), Vector3(0, floor_y + h * 0.5, z0 + 0.03)), Vector3(W - 0.1, h, 0.06), white)    # front bed wall
	trim.add_box(Transform3D(Basis(), Vector3(0, floor_y, zc)), Vector3(W - 0.16, 0.04, bed_l - 0.1), Color(0.1, 0.1, 0.11))
	trim.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.2, zc)), Vector3(W * 0.6, 0.2, bed_l), Color(0.05, 0.05, 0.05))

static func _interior(d: VehicleData, axles: Vector2) -> MeshKit:
	var k := MeshKit.new()
	var hl := d.length * 0.5
	var W := d.width
	var dash_z := -hl + d.hood_length + 0.22
	var seat_y := d.ground_clearance + 0.28
	var dash_col := Color(0.2, 0.19, 0.18)
	var seat_col := Color(0.36, 0.31, 0.26)     # beige fabric, common in local MPVs
	# Dashboard and centre console
	k.add_box(Transform3D(Basis(), Vector3(0, d.belt_height - 0.06, dash_z)), Vector3(W - 0.16, 0.22, 0.36), dash_col)
	k.add_box(Transform3D(Basis(), Vector3(0, d.belt_height - 0.32, dash_z + 0.35)), Vector3(0.22, 0.3, 0.5), dash_col)
	# Instrument hood on the right (right-hand drive)
	k.add_box(Transform3D(Basis(), Vector3(W * 0.22, d.belt_height + 0.07, dash_z + 0.08)), Vector3(0.36, 0.08, 0.18), dash_col)
	k.add_box(Transform3D(Basis(), Vector3(0, d.belt_height + 0.03, dash_z + 0.12)), Vector3(0.2, 0.12, 0.03), Color(0.1, 0.25, 0.35))  # head unit
	# Seats: driver right, passenger left, rear bench
	var row_z := dash_z + 0.75
	for sx in [-1.0, 1.0]:
		var x: float = sx * W * 0.22
		k.add_box(Transform3D(Basis(), Vector3(x, seat_y, row_z)), Vector3(0.48, 0.14, 0.5), seat_col)
		k.add_box(Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(x, seat_y + 0.36, row_z + 0.27)), Vector3(0.46, 0.62, 0.1), seat_col)
		k.add_box(Transform3D(Basis(), Vector3(x, seat_y + 0.76, row_z + 0.33)), Vector3(0.24, 0.18, 0.09), seat_col)
	if d.category != "hatch" or d.length > 3.8:
		var rz := row_z + 0.9
		k.add_box(Transform3D(Basis(), Vector3(0, seat_y + 0.02, rz)), Vector3(W - 0.3, 0.14, 0.5), seat_col)
		k.add_box(Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(0, seat_y + 0.36, rz + 0.27)), Vector3(W - 0.3, 0.6, 0.1), seat_col)
	# Floor
	k.add_box(Transform3D(Basis(), Vector3(0, d.ground_clearance + 0.16, dash_z + 0.8)), Vector3(W - 0.2, 0.04, 1.8), Color(0.16, 0.15, 0.14))
	return k

# ------------------------------------------------------------------ wheels
static func wheel_mesh(radius: float, width: float, style: int, rim_col: Color) -> ArrayMesh:
	var key := "%.3f_%.3f_%d_%s" % [radius, width, style, rim_col.to_html()]
	if _wheel_cache.has(key):
		return _wheel_cache[key]
	var tire := MeshKit.new()
	var rim := MeshKit.new()
	var segs := 20
	var rr := radius * (0.62 if style != 4 else 0.56)
	var tire_col := Color(0.06, 0.06, 0.065)
	var side_col := Color(0.09, 0.09, 0.095)
	var hw := width * 0.5
	var axis := Basis(Vector3.FORWARD, PI * 0.5)   # cylinder Y -> X axis
	# Tread with rounded shoulders
	tire.add_cylinder(Transform3D(axis, Vector3.ZERO), radius, radius, width * 0.82, segs, tire_col, false)
	for sx in [-1.0, 1.0]:
		tire.add_cylinder(Transform3D(axis, Vector3(sx * width * 0.455, 0, 0)), radius if sx < 0 else radius * 0.95, radius * 0.95 if sx < 0 else radius, width * 0.09, segs, tire_col, false)
		# sidewall annulus
		for i in segs:
			var a0 := TAU * i / segs
			var a1 := TAU * (i + 1) / segs
			var o0 := Vector3(sx * hw, cos(a0) * radius * 0.95, sin(a0) * radius * 0.95)
			var o1 := Vector3(sx * hw, cos(a1) * radius * 0.95, sin(a1) * radius * 0.95)
			var i0 := Vector3(sx * (hw - 0.01), cos(a0) * rr, sin(a0) * rr)
			var i1 := Vector3(sx * (hw - 0.01), cos(a1) * rr, sin(a1) * rr)
			if sx > 0:
				tire.add_quad(o0, o1, i1, i0, side_col)
			else:
				tire.add_quad(o1, o0, i0, i1, side_col)
	# Rim faces on the outer (+x) side; mirrored copy on -x for the other side of the car.
	var dish := hw - 0.025
	for sx in [-1.0, 1.0]:
		var x: float = sx * dish
		# rim barrel lip
		rim.add_cylinder(Transform3D(axis, Vector3(x, 0, 0)), rr, rr, 0.03, segs, rim_col, false)
		match style:
			0:  # steel wheel with plastic hubcap
				rim.add_cylinder(Transform3D(axis, Vector3(x, 0, 0)), rr * 0.97, rr * 0.97, 0.02, segs, rim_col.darkened(0.1), true)
				for i in 8:
					var a := TAU * i / 8.0
					rim.add_box(Transform3D(Basis(Vector3.RIGHT, a), Vector3(x + sx * 0.012, cos(a) * rr * 0.6, sin(a) * rr * 0.6)), Vector3(0.01, rr * 0.06, rr * 0.25), rim_col.darkened(0.35))
			1, 2, 4:
				var spokes: int = [5, 5, 10, 5, 6][style]
				rim.add_cylinder(Transform3D(axis, Vector3(x, 0, 0)), rr * 0.24, rr * 0.24, 0.05, 10, rim_col, true)
				for i in spokes:
					var a := TAU * i / float(spokes)
					var sw := rr * (0.22 if style == 1 else (0.1 if style == 2 else 0.26))
					rim.add_box(Transform3D(Basis(Vector3.RIGHT, a), Vector3(x + sx * 0.005, cos(a) * rr * 0.6, sin(a) * rr * 0.6)), Vector3(0.035, rr * 0.8, sw), rim_col)
				# dark barrel visible between spokes
				rim.add_cylinder(Transform3D(axis, Vector3(x - sx * 0.04, 0, 0)), rr * 0.95, rr * 0.95, 0.01, segs, Color(0.1, 0.1, 0.1), true)
			3:  # mesh / cross-spoke
				rim.add_cylinder(Transform3D(axis, Vector3(x, 0, 0)), rr * 0.2, rr * 0.2, 0.05, 10, rim_col, true)
				for i in 14:
					var a := TAU * i / 14.0
					rim.add_box(Transform3D(Basis(Vector3.RIGHT, a + 0.25), Vector3(x + sx * 0.005, cos(a) * rr * 0.55, sin(a) * rr * 0.55)), Vector3(0.025, rr * 0.85, rr * 0.07), rim_col)
				rim.add_cylinder(Transform3D(axis, Vector3(x - sx * 0.04, 0, 0)), rr * 0.95, rr * 0.95, 0.01, segs, Color(0.1, 0.1, 0.1), true)
	var mesh := tire.commit(null, Mats.rubber())
	rim.commit(mesh, Mats.vertex_color(0.3, 0.75))
	_wheel_cache[key] = mesh
	return mesh

# ------------------------------------------------------------------ lamps
static func _lamp_kits(d: VehicleData, body_len: float) -> Dictionary:
	var hl := d.length * 0.5
	var W := d.width
	var head := MeshKit.new()
	var tail := MeshKit.new()
	var rev := MeshKit.new()
	var ind_l := MeshKit.new()
	var ind_r := MeshKit.new()
	var white := Color(1, 1, 1)
	var hy := d.nose_height - 0.08
	var hz := -hl + 0.06
	var tz := -hl + body_len - 0.035 if d.rear_style != "pickup" else hl - 0.02
	var ty := d.tail_height - 0.12 if d.rear_style != "van" else d.belt_height
	for sx in [-1.0, 1.0]:
		var hx: float = sx * (W * 0.5 - 0.2)
		head.add_box(Transform3D(Basis(Vector3.UP, sx * 0.25), Vector3(hx, hy, hz)), Vector3(0.3, 0.1, 0.08), white)
		var tx: float = sx * (W * 0.5 - 0.13)
		var tail_h := 0.14 if d.rear_style != "van" and d.rear_style != "pickup" else 0.3
		tail.add_box(Transform3D(Basis(Vector3.UP, -sx * 0.2), Vector3(tx, ty, tz)), Vector3(0.2, tail_h, 0.06), white)
		rev.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.3), ty - 0.02, tz + 0.01)), Vector3(0.07, 0.05, 0.05), white)
		var ik := ind_r if sx > 0 else ind_l
		ik.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.05), hy - 0.02, hz + 0.04)), Vector3(0.08, 0.06, 0.08), white)
		ik.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 - 0.06), ty + tail_h * 0.5 + 0.03, tz + 0.01)), Vector3(0.1, 0.04, 0.05), white)
		# side repeater on the mirror
		ik.add_box(Transform3D(Basis(), Vector3(sx * (W * 0.5 + 0.1), d.belt_height + 0.08, -hl + d.hood_length + 0.06)), Vector3(0.05, 0.02, 0.06), white)
	return {"head": head, "tail": tail, "rev": rev, "ind_l": ind_l, "ind_r": ind_r}

# ------------------------------------------------------------------ public
## Builds the visual for a vehicle. detail 0 = player (interior, transparent
## glass), 1 = traffic (opaque glass, no interior).
static func build(d: VehicleData, custom: Dictionary, detail := 0) -> CarVisual:
	var v := CarVisual.new()
	v.name = "CarVisual"
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = _body_mesh(d, custom, detail)
	var col := Color.html(str(custom.get("paint", d.default_color.to_html(false))))
	body.set_surface_override_material(0, Mats.paint(col))
	v.add_child(body)
	v.body = body
	var axles := axle_z(d)
	var body_len := d.length - d.trunk_length if d.rear_style == "pickup" else d.length
	var lk := _lamp_kits(d, body_len)
	var lm := _lamps()
	for key in lk:
		var mi := MeshInstance3D.new()
		mi.name = "Lamp_" + key
		mi.mesh = (lk[key] as MeshKit).commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		v.add_child(mi)
		v.lamps[key] = mi
	v.lamp_mats = lm
	v.set_lamp_state(false, false, false, false, false)
	var wstyle := int(custom.get("wheel_style", 0))
	var rim_col := Color.html(str(custom.get("rim_color", "c0c4c8")))
	var wmesh := wheel_mesh(d.wheel_radius, d.tire_width, wstyle, rim_col)
	var tx := d.track * 0.5
	for i in 4:
		var front := i < 2
		var right := i % 2 == 1
		var pivot := Node3D.new()
		pivot.name = "Wheel%d" % i
		pivot.position = Vector3(tx if right else -tx, d.wheel_radius, axles.x if front else axles.y)
		var wm := MeshInstance3D.new()
		wm.mesh = wmesh
		if not right:
			wm.rotation.y = PI
		pivot.add_child(wm)
		v.add_child(pivot)
		v.wheels.append(pivot)
		v.wheel_meshes.append(wm)
	# Driver position (right-hand drive, as in Indonesia)
	var eye := Marker3D.new()
	eye.name = "CockpitEye"
	var eye_y := clampf(maxf(d.ground_clearance + 0.28 + 0.8, d.belt_height + 0.36), 0.0, d.height - 0.14)
	eye.position = Vector3(d.width * 0.22, eye_y, -d.length * 0.5 + d.hood_length + 0.22 + 0.66)
	v.add_child(eye)
	v.cockpit_eye = eye
	if detail == 0:
		var sw := _steering_wheel()
		sw.position = Vector3(d.width * 0.22, d.belt_height + 0.02, -d.length * 0.5 + d.hood_length + 0.22 + 0.27)
		sw.rotation.x = deg_to_rad(-62.0)
		v.add_child(sw)
		v.steering_wheel = sw.get_child(0)
		v.add_child(_plate_label(d, body_len))
	v.data = d
	return v

static func _steering_wheel() -> Node3D:
	var n := Node3D.new()
	n.name = "SteeringWheel"
	var k := MeshKit.new()
	var r := 0.18
	var segs := 18
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := Vector3(cos(a0) * r, 0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0, sin(a1) * r)
		var xf := Transform3D(Basis.looking_at((p1 - p0).normalized(), Vector3.UP).rotated(Vector3.UP, 0.0), (p0 + p1) * 0.5)
		k.add_box(xf, Vector3(0.03, 0.03, p0.distance_to(p1) + 0.005), Color(0.05, 0.05, 0.05))
	k.add_box(Transform3D(Basis(), Vector3.ZERO), Vector3(0.1, 0.04, 0.1), Color(0.08, 0.08, 0.09))
	for a in [0.0, PI * 0.5, PI]:
		k.add_box(Transform3D(Basis(Vector3.UP, a), Vector3(cos(a) * r * 0.5, 0, -sin(a) * r * 0.5)), Vector3(r, 0.02, 0.03), Color(0.07, 0.07, 0.07))
	var spin := Node3D.new()
	spin.name = "Spin"
	n.add_child(spin)
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit(null, Mats.vertex_color(0.6))
	spin.add_child(mi)
	return n

static func _plate_label(d: VehicleData, body_len: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Plates"
	var text := "AR %d %s" % [1000 + (d.id.hash() & 0x1fff) % 8999, ["KN", "RJ", "ST", "NS"][absi(d.id.hash()) % 4]]
	var hl := d.length * 0.5
	var fb_y := d.ground_clearance + 0.16
	for i in 2:
		var l := Label3D.new()
		l.text = text
		l.font_size = 32
		l.pixel_size = 0.0028
		l.modulate = Color(0.95, 0.95, 0.95)
		l.outline_size = 0
		l.double_sided = false
		if i == 0:
			l.position = Vector3(0, fb_y + 0.02, -hl - 0.025)
			l.rotation.y = PI
		else:
			var z := -hl + body_len + 0.025 if d.rear_style != "pickup" else hl + 0.025
			l.position = Vector3(0, fb_y + 0.2, z)
		root.add_child(l)
	return root
