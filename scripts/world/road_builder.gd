class_name RoadBuilder
extends RefCounted
## Builds road geometry for one chunk: carriageway, sidewalks and curbs,
## junction patches, zebra crossings, irrigation channels, guardrails,
## median barriers, street lamps, power lines, signs and billboards.

const UP := Vector3.UP
const SIDEWALK_H := 0.17
const CONCRETE := Color(0.62, 0.61, 0.58)
const TILE := Color(0.66, 0.63, 0.58)
const POLE_GREY := Color(0.56, 0.58, 0.6)
const DEST_NAMES := {
	"HX_M": "Desa Kabut  ·  Puncak Seruni", "HX_V": "Sukamaju  ·  Karanganyar", "HX_S": "Griya Permai",
	"H_TOLL": "Gerbang Tol Arunika", "H_E": "Kota Arunika", "H_REST": "Rest Area KM 42", "H_W": "Sidodadi  ·  Pesisir",
}
const ADS := [
	["KOPI TUBRUK MANTAP", Color(0.45, 0.22, 0.1)], ["SAMBAL NUSANTARA — PEDASNYA JUJUR", Color(0.75, 0.1, 0.08)],
	["MIE GURIH — SELERA KELUARGA", Color(0.9, 0.62, 0.05)], ["BANK ARUNIKA — MENABUNG ITU KEREN", Color(0.05, 0.3, 0.6)],
	["TEH MELATI SEGAR", Color(0.1, 0.45, 0.2)], ["KENCANA MOTOR — IRIT & LINCAH", Color(0.65, 0.05, 0.1)],
	["MUDIK AMAN, KELUARGA TENANG", Color(0.1, 0.35, 0.55)], ["BATIK SEKAR — WARISAN NUSANTARA", Color(0.4, 0.2, 0.35)],
]

static func build(cd: ChunkData, net: RoadNetwork, terrain: Terrain, detail: int) -> void:
	var rect := Rect2(cd.origin, Vector2(cd.size, cd.size))
	for eid in net.edges_in_rect(rect.grow(4.0)):
		var re: RoadEdge = net.edges[eid]
		if re.st_s.size() < 2:
			continue
		_surfaces(cd, re, rect, detail, terrain)
		if detail == 0:
			_furniture(cd, re, rect, terrain, net)
	for n in net.node_pos.size():
		var p := net.node_pos[n]
		if net.node_radius[n] > 0.0 and rect.has_point(Vector2(p.x, p.z)):
			_junction(cd, net, n, detail)

# ------------------------------------------------------------------ carriageway
static func _surfaces(cd: ChunkData, re: RoadEdge, rect: Rect2, detail: int, terrain: Terrain) -> void:
	var hp := re.half_paved
	var key := "road_" + re.cls_name
	var asphalt := cd.kit(key)
	var tint := Color(1, 1, 1).darkened(float(re.id % 7) * 0.012)
	var stride := 1 if detail == 0 else (2 if detail == 1 else 4)
	var n := re.st_s.size()
	var k := 0
	while k < n - 1:
		var k1 := mini(k + stride, n - 1)
		var p0 := re.st_p[k]
		var p1 := re.st_p[k1]
		var mid := (p0 + p1) * 0.5
		if not rect.has_point(Vector2(mid.x, mid.z)):
			k = k1
			continue
		var l0 := re.st_left[k]
		var l1 := re.st_left[k1]
		var s0 := re.st_s[k]
		var s1 := re.st_s[k1]
		var y := Vector3(0, 0.02, 0)
		var L0 := p0 + l0 * hp + y
		var R0 := p0 - l0 * hp + y
		var L1 := p1 + l1 * hp + y
		var R1 := p1 - l1 * hp + y
		asphalt.add_quad_n(R0, R1, L1, L0, UP, tint, Vector2.ZERO,
			Vector2(hp * 2.0, s0), Vector2(hp * 2.0, s1), Vector2(0, s1), Vector2(0, s0))
		if detail == 0:
			cd.road_tris.append_array([R0, R1, L1, R0, L1, L0])
		else:
			# lower LODs: also draw a dark verge so roads read from afar
			pass
		if re.sidewalk > 0.0 and detail <= 1:
			for side in [1.0, -1.0]:
				_sidewalk_segment(cd, re, p0, p1, l0, l1, side, detail, k)
		if detail == 0 and bool(re.cls.get("irrigation", false)):
			_irrigation(cd, re, terrain, p0, p1, l0, l1, k)
		if detail == 0 and re.cls_name == "highway":
			_median_barrier(cd, p0, p1)
		if detail == 0 and bool(re.cls.get("median_planter", false)):
			_median_planter(cd, re, p0, p1, l0, l1, k)
		k = k1

static func _sidewalk_segment(cd: ChunkData, re: RoadEdge, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3,
		side: float, detail: int, k: int) -> void:
	var hp := re.half_paved
	var ht := re.half_total
	var kit := cd.kit("concrete")
	var top := Vector3(0, SIDEWALK_H, 0)
	var low := Vector3(0, 0.02, 0)
	var i0 := p0 + l0 * hp * side
	var i1 := p1 + l1 * hp * side
	var o0 := p0 + l0 * ht * side
	var o1 := p1 + l1 * ht * side
	var tile := TILE.darkened(0.04 * float((k + int(side)) % 3))
	kit.add_quad_n(i0 + top, i1 + top, o1 + top, o0 + top, UP, tile)
	var out := (l0 * side)
	kit.add_quad_n(o0 + top, o1 + top, o1 - Vector3(0, 0.6, 0), o0 - Vector3(0, 0.6, 0), out, CONCRETE.darkened(0.2))
	if detail == 0:
		cd.road_tris.append_array([i0 + top, i1 + top, o1 + top, i0 + top, o1 + top, o0 + top])
		# Curb face: black & white stripes in the city, plain elsewhere.
		var striped := re.cls_name in ["urban", "urban_arterial"]
		var seg_len := Vector2(p1.x - p0.x, p1.z - p0.z).length()
		var parts := maxi(1, int(round(seg_len / 1.0))) if striped else 1
		for q in parts:
			var ta := float(q) / parts
			var tb := float(q + 1) / parts
			var a := i0.lerp(i1, ta)
			var b := i0.lerp(i1, tb)
			var col := CONCRETE
			if striped:
				col = Color(0.92, 0.92, 0.9) if (q + k * parts) % 2 == 0 else Color(0.08, 0.08, 0.08)
			kit.add_quad_n(a + low, b + low, b + top, a + top, -out, col)
		# walk path for pedestrians (one per segment, merged later)
		var mid_off := (hp + ht) * 0.5 * side
		cd.walk_paths.append(PackedVector3Array([p0 + l0 * mid_off + top, p1 + l1 * mid_off + top]))

static func _irrigation(cd: ChunkData, re: RoadEdge, terrain: Terrain, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3, k: int) -> void:
	var mid := (p0 + p1) * 0.5
	var probe := mid - l0 * (re.half_paved + 2.0)
	var use := terrain.landuse(probe.x, probe.z)
	if use != Terrain.Use.PADDY and use != Terrain.Use.GARDEN:
		return
	var a := re.half_paved + 0.9
	var b := re.half_paved + 2.1
	var y := Vector3(0, -0.02, 0)
	var w := cd.kit("water")
	w.add_quad_n(p0 - l0 * a + y, p1 - l1 * a + y, p1 - l1 * b + y, p0 - l0 * b + y, UP, Color(1, 1, 1))
	var c := cd.kit("concrete")
	for off in [a - 0.1, b + 0.1]:
		c.add_beam(p0 - l0 * off + Vector3(0, 0.02, 0), p1 - l1 * off + Vector3(0, 0.02, 0), 0.2, 0.2, CONCRETE.darkened(0.15))

static func _median_barrier(cd: ChunkData, p0: Vector3, p1: Vector3) -> void:
	var c := cd.kit("concrete")
	c.add_beam(p0 + Vector3(0, 0.2, 0), p1 + Vector3(0, 0.2, 0), 0.6, 0.36, CONCRETE)
	c.add_beam(p0 + Vector3(0, 0.62, 0), p1 + Vector3(0, 0.62, 0), 0.26, 0.5, CONCRETE.lightened(0.05))
	var d := p1 - p0
	var l := d.length()
	if l > 0.1:
		cd.boxes.append([Transform3D(Basis.looking_at(d / l, UP), (p0 + p1) * 0.5 + Vector3(0, 0.5, 0)), Vector3(0.6, 1.0, l)])

static func _median_planter(cd: ChunkData, re: RoadEdge, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3, k: int) -> void:
	var c := cd.kit("concrete")
	var w := re.median * 0.5 - 0.15
	var h := Vector3(0, 0.22, 0)
	c.add_quad_n(p0 + l0 * w + h, p1 + l1 * w + h, p1 - l1 * w + h, p0 - l0 * w + h, UP, Color(0.3, 0.42, 0.16))
	for s in [1.0, -1.0]:
		c.add_quad_n(p0 + l0 * w * s + Vector3(0, 0.02, 0), p1 + l1 * w * s + Vector3(0, 0.02, 0), p1 + l1 * w * s + h, p0 + l0 * w * s + h, l0 * s,
			Color(0.9, 0.9, 0.88) if k % 2 == 0 else Color(0.1, 0.1, 0.1))
	if k % 3 == 0:
		var pos := (p0 + p1) * 0.5 + h
		cd.add_instance("shrub" if k % 2 == 0 else "palm_small", Transform3D(Basis(UP, float(k)), pos))
	var d := p1 - p0
	var l := d.length()
	if l > 0.1:
		cd.boxes.append([Transform3D(Basis.looking_at(d / l, UP), (p0 + p1) * 0.5 + Vector3(0, 0.2, 0)), Vector3(re.median - 0.3, 0.4, l)])

# ------------------------------------------------------------------ junctions
static func _junction(cd: ChunkData, net: RoadNetwork, n: int, detail: int) -> void:
	var c := net.node_pos[n]
	var corners := []    # [angle, point, lateral dir, edge, sidewalk]
	var arms := []
	for eid in net.node_edges[n]:
		var re: RoadEdge = net.edges[eid]
		if re.st_s.size() < 2:
			continue
		var ends := []
		if re.a == n:
			ends.append(0)
		if re.b == n:
			ends.append(re.st_s.size() - 1)
		for idx in ends:
			var p := re.st_p[idx]
			var l := re.st_left[idx]
			var out_dir := (re.st_p[1] - re.st_p[0]) if idx == 0 else (re.st_p[idx - 1] - re.st_p[idx])
			out_dir.y = 0.0
			out_dir = out_dir.normalized()
			arms.append([re, p, l, out_dir])
			for s in [1.0, -1.0]:
				var q: Vector3 = p + l * re.half_paved * s
				var ang := atan2(q.z - c.z, q.x - c.x)
				corners.append([ang, q, (l * s).normalized(), re, re.sidewalk])
	if corners.size() < 3:
		return
	corners.sort_custom(func(x, y): return x[0] < y[0])
	var kit := cd.kit("road_junction")
	var cy := c + Vector3(0, 0.02, 0)
	for i in corners.size():
		var a: Vector3 = corners[i][1] + Vector3(0, 0.02, 0)
		var b: Vector3 = corners[(i + 1) % corners.size()][1] + Vector3(0, 0.02, 0)
		if (b - cy).cross(a - cy).y > 0.0:
			kit.add_tri(cy, b, a, Color(1, 1, 1))
		else:
			kit.add_tri(cy, a, b, Color(1, 1, 1))
		if detail == 0:
			cd.road_tris.append_array([cy, a, b])
	# sidewalk corner fillers between neighbouring arms
	for i in corners.size():
		var ca: Array = corners[i]
		var cb: Array = corners[(i + 1) % corners.size()]
		if ca[3] == cb[3] and corners.size() > 2:
			continue    # same arm (the gap is the carriageway itself)
		var sw := minf(ca[4], cb[4])
		if sw <= 0.0 or detail > 1:
			continue
		var top := Vector3(0, SIDEWALK_H, 0)
		var a0: Vector3 = ca[1]
		var b0: Vector3 = cb[1]
		var a1: Vector3 = a0 + (ca[2] as Vector3) * sw
		var b1: Vector3 = b0 + (cb[2] as Vector3) * sw
		var ck := cd.kit("concrete")
		ck.add_quad_n(a0 + top, a1 + top, b1 + top, b0 + top, UP, TILE)
		var face := ((a0 + b0) * 0.5 - c)
		face.y = 0
		ck.add_quad_n(a0 + Vector3(0, 0.02, 0), b0 + Vector3(0, 0.02, 0), b0 + top, a0 + top, -face.normalized(), CONCRETE)
		if detail == 0:
			cd.road_tris.append_array([a0 + top, a1 + top, b1 + top, a0 + top, b1 + top, b0 + top])
	# zebra crossings on city/suburb arms
	if detail == 0:
		for arm in arms:
			var re: RoadEdge = arm[0]
			if not re.cls_name in ["urban", "urban_arterial", "suburban_main"]:
				continue
			var p: Vector3 = arm[1]
			var l: Vector3 = arm[2]
			var od: Vector3 = arm[3]
			var hp := re.half_paved * 0.96
			var y := Vector3(0, 0.035, 0)
			var p2 := p + od * 3.2
			var z := cd.kit("zebra")
			z.add_quad_n(p - l * hp + y, p2 - l * hp + y, p2 + l * hp + y, p + l * hp + y, UP, Color(1, 1, 1),
				Vector2.ZERO, Vector2(0, 0), Vector2(0, 3), Vector2(hp * 2, 3), Vector2(hp * 2, 0))
			cd.spots.append({"type": "crossing", "pos": p + od * 1.6, "yaw": atan2(l.x, l.z), "radius": hp})

# ------------------------------------------------------------------ furniture
static func _furniture(cd: ChunkData, re: RoadEdge, rect: Rect2, terrain: Terrain, net: RoadNetwork) -> void:
	var s_start := re.st_s[0] + 6.0
	var s_end := re.st_s[re.st_s.size() - 1] - 6.0
	if s_end <= s_start:
		return
	var fk := cd.kit("furniture")
	# Street lamps
	var sp := float(re.cls.get("lamps", 0))
	var region := terrain.region_at(re.pts[re.pts.size() / 2].x, re.pts[re.pts.size() / 2].z)
	if sp <= 0.0 and region == "village":
		sp = 70.0
	if sp > 0.0:
		var s := ceilf(s_start / sp) * sp
		while s < s_end:
			var p := re.pos_at(s)
			if rect.has_point(Vector2(p.x, p.z)):
				var t := re.tangent_at(s)
				var l := RoadEdge.left_of(t)
				match str(re.cls.get("lamp_side", "left")):
					"median":
						_lamp(cd, fk, p, l, 0.0, true, region)
					"both":
						var off := re.half_total + 0.5 if re.sidewalk <= 0.0 else re.half_paved + 0.5
						_lamp(cd, fk, p + l * off, -l, 0.0, false, region)
						_lamp(cd, fk, p - l * off, l, 0.0, false, region)
					"right":
						var off2 := re.half_paved + 0.5
						_lamp(cd, fk, p - l * off2, l, 0.0, false, region)
					_:
						var off3 := re.half_paved + 0.5
						_lamp(cd, fk, p + l * off3, -l, 0.0, false, region)
			s += sp
	# Power poles and sagging cables (right side of a->b)
	var pole_sp := float(re.cls.get("poles", 0))
	if pole_sp > 0.0:
		var off := re.half_total + 1.6 + (2.4 if bool(re.cls.get("irrigation", false)) else 0.0)
		var s := ceilf(s_start / pole_sp) * pole_sp
		while s < s_end:
			var p := re.pos_at(s)
			if rect.has_point(Vector2(p.x, p.z)):
				var l := RoadEdge.left_of(re.tangent_at(s))
				var base := p - l * off
				base.y = terrain.height(base.x, base.z)
				_power_pole(cd, fk, base, l, int(s / pole_sp) % 6 == 3)
				var s2 := s + pole_sp
				if s2 < s_end + pole_sp * 0.5:
					s2 = minf(s2, re.length)
					var p2 := re.pos_at(s2)
					var l2 := RoadEdge.left_of(re.tangent_at(s2))
					var base2 := p2 - l2 * off
					base2.y = terrain.height(base2.x, base2.z)
					_cables(fk, base, base2, l, l2)
			s += pole_sp
	# Guardrails
	var gr := str(re.cls.get("guardrail", "none"))
	if gr != "none":
		for k in re.st_s.size() - 1:
			var p0 := re.st_p[k]
			var p1 := re.st_p[k + 1]
			var mid := (p0 + p1) * 0.5
			if not rect.has_point(Vector2(mid.x, mid.z)):
				continue
			var l0 := re.st_left[k]
			var l1 := re.st_left[k + 1]
			for side in [1.0, -1.0]:
				var off := re.half_paved + 0.45
				if gr == "outer":
					var probe = mid + l0 * side * (re.half_paved + 6.0)
					if terrain.natural_height(probe.x, probe.z) > mid.y - 1.8:
						continue
				_guardrail(cd, fk, p0 + l0 * off * side, p1 + l1 * off * side, l0 * side, k)
	# Speed-limit signs at the start of each direction
	for dir in [1, -1]:
		var s := (s_start + 10.0) if dir == 1 else (s_end - 10.0)
		if s < s_start or s > s_end:
			continue
		var p := re.pos_at(s)
		if not rect.has_point(Vector2(p.x, p.z)):
			continue
		var t := re.tangent_at(s) * float(dir)
		var l := RoadEdge.left_of(t)
		var pos := p + l * (re.half_total + 0.7)
		pos.y = maxf(pos.y, terrain.height(pos.x, pos.z))
		_speed_sign(cd, fk, pos, t, int(re.cls.get("speed", 40)))
	# Highway direction boards and billboards
	if re.cls_name == "highway":
		for dir in [1, -1]:
			var target := re.b if dir == 1 else re.a
			var tid: String = net.node_ids[target]
			if DEST_NAMES.has(tid):
				var s := (s_end - 160.0) if dir == 1 else (s_start + 160.0)
				if s > s_start and s < s_end:
					var p := re.pos_at(s)
					if rect.has_point(Vector2(p.x, p.z)):
						var t := re.tangent_at(s) * float(dir)
						var l := RoadEdge.left_of(t)
						_direction_board(cd, fk, p + l * (re.half_paved + 1.2), t, DEST_NAMES[tid])
		var bs := ceilf(s_start / 620.0) * 620.0 + 210.0
		while bs < s_end:
			var p := re.pos_at(bs)
			if rect.has_point(Vector2(p.x, p.z)):
				var t := re.tangent_at(bs)
				var l := RoadEdge.left_of(t)
				var side := 1.0 if int(bs / 620.0) % 2 == 0 else -1.0
				var pos := p + l * side * (re.half_paved + 14.0)
				pos.y = terrain.height(pos.x, pos.z)
				_billboard(cd, fk, pos, (-l * side - t * 0.6).normalized(), ADS[int(bs / 620.0 + re.id) % ADS.size()])
			bs += 620.0
	# Village lane gates (gapura) at lane entrances
	if re.cls_name == "village":
		for dir in [1, -1]:
			var s := (re.st_s[0] + 5.0) if dir == 1 else (re.st_s[re.st_s.size() - 1] - 5.0)
			var p := re.pos_at(s)
			if rect.has_point(Vector2(p.x, p.z)):
				var t := re.tangent_at(s) * float(dir)
				_gapura(cd, fk, p, t, re.half_paved + 0.6, re.id + dir)

static func _lamp(cd: ChunkData, fk: MeshKit, base: Vector3, toward: Vector3, _yaw: float, double: bool, region: String) -> void:
	var h := 9.0 if region in ["city", "highway"] else 7.0
	var col := POLE_GREY if region in ["city", "highway", "suburb"] else Color(0.35, 0.45, 0.38)
	fk.add_cylinder(Transform3D(Basis(), base + Vector3(0, h * 0.5, 0)), 0.11, 0.07, h, 8, col, true, Vector2(4, 0))
	fk.add_box(Transform3D(Basis(), base + Vector3(0, 0.3, 0)), Vector3(0.36, 0.6, 0.36), col.darkened(0.2), Vector2(4, 0))
	var dirs: Array = [toward] if not double else [toward, -toward]
	for d in dirs:
		var dv: Vector3 = d
		if dv.length_squared() < 0.01:
			continue
		dv = dv.normalized()
		var arm_end := base + Vector3(0, h, 0) + dv * 1.8
		fk.add_beam(base + Vector3(0, h - 0.3, 0), arm_end, 0.08, 0.08, col, Vector2(4, 0))
		fk.add_box(Transform3D(Basis.looking_at(dv, Vector3.UP), arm_end + Vector3(0, -0.05, 0)), Vector3(0.32, 0.12, 0.6), col.darkened(0.3), Vector2(4, 0))
		fk.add_box(Transform3D(Basis.looking_at(dv, Vector3.UP), arm_end + Vector3(0, -0.12, 0)), Vector3(0.26, 0.02, 0.5), Color(1, 1, 1), Vector2(3, 0))
		cd.lamp_points.append(arm_end + Vector3(0, -0.4, 0))
	cd.boxes.append([Transform3D(Basis(), base + Vector3(0, 1.5, 0)), Vector3(0.3, 3.0, 0.3)])

static func _power_pole(cd: ChunkData, fk: MeshKit, base: Vector3, l: Vector3, transformer: bool) -> void:
	var col := Color(0.58, 0.57, 0.54)
	fk.add_cylinder(Transform3D(Basis(), base + Vector3(0, 4.5, 0)), 0.16, 0.1, 9.0, 7, col, true, Vector2(4, 0))
	var arm_c := base + Vector3(0, 8.3, 0)
	fk.add_beam(arm_c + l * 0.9, arm_c - l * 0.9, 0.1, 0.1, Color(0.3, 0.3, 0.3), Vector2(4, 0))
	for o in [-0.8, 0.0, 0.8]:
		fk.add_cylinder(Transform3D(Basis(), arm_c + l * o + Vector3(0, 0.12, 0)), 0.04, 0.03, 0.18, 5, Color(0.75, 0.75, 0.7), false)
	if transformer:
		fk.add_cylinder(Transform3D(Basis(), base + Vector3(0, 6.6, 0) - l * 0.35), 0.28, 0.28, 0.8, 8, Color(0.45, 0.47, 0.48), true, Vector2(4, 0))
	cd.boxes.append([Transform3D(Basis(), base + Vector3(0, 2.0, 0)), Vector3(0.32, 4.0, 0.32)])

static func _cables(fk: MeshKit, a: Vector3, b: Vector3, la: Vector3, lb: Vector3) -> void:
	var dark := Color(0.06, 0.06, 0.06)
	for o in [-0.8, 0.0, 0.8, 0.3]:
		var y := 8.42 if o != 0.3 else 6.9
		var pa = a + la * o + Vector3(0, y, 0)
		var pb = b + lb * o + Vector3(0, y, 0)
		var sag := 0.55 if o != 0.3 else 0.9
		var prev = pa
		for i in range(1, 7):
			var t := i / 6.0
			var q = pa.lerp(pb, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
			fk.add_beam(prev, q, 0.025 if o != 0.3 else 0.05, 0.025 if o != 0.3 else 0.05, dark)
			prev = q

static func _guardrail(cd: ChunkData, fk: MeshKit, a: Vector3, b: Vector3, out: Vector3, k: int) -> void:
	var steel := Color(0.72, 0.74, 0.76)
	fk.add_beam(a + Vector3(0, 0.62, 0), b + Vector3(0, 0.62, 0), 0.05, 0.3, steel, Vector2(4, 0))
	if k % 1 == 0:
		fk.add_box(Transform3D(Basis(), a + Vector3(0, 0.38, 0) + out * 0.08), Vector3(0.09, 0.76, 0.09), steel.darkened(0.3), Vector2(4, 0))
	# reflectors (red/white chevrons on mountain bends read well at night)
	if k % 3 == 0:
		fk.add_box(Transform3D(Basis(), a + Vector3(0, 0.95, 0)), Vector3(0.12, 0.2, 0.12), Color(0.95, 0.95, 0.95), Vector2(2, 0))
	var d := b - a
	var l := d.length()
	if l > 0.1:
		cd.boxes.append([Transform3D(Basis.looking_at(d / l, Vector3.UP), (a + b) * 0.5 + Vector3(0, 0.5, 0) + out * 0.1), Vector3(0.25, 1.0, l)])

static func _speed_sign(cd: ChunkData, fk: MeshKit, pos: Vector3, travel: Vector3, speed: int) -> void:
	fk.add_cylinder(Transform3D(Basis(), pos + Vector3(0, 1.1, 0)), 0.04, 0.04, 2.2, 6, POLE_GREY, true, Vector2(4, 0))
	var face := -travel
	var basis := Basis.looking_at(-face, Vector3.UP)
	var disc := Transform3D(basis * Basis(Vector3.RIGHT, PI * 0.5), pos + Vector3(0, 2.35, 0))
	fk.add_cylinder(disc, 0.33, 0.33, 0.03, 16, Color(0.8, 0.05, 0.05), true)
	fk.add_cylinder(Transform3D(disc.basis, disc.origin + face * 0.018), 0.26, 0.26, 0.01, 16, Color(0.95, 0.95, 0.95), true)
	var lt := Transform3D(Basis.looking_at(face, Vector3.UP).rotated(Vector3.UP, PI), pos + Vector3(0, 2.33, 0) + face * 0.03)
	cd.labels.append([str(speed), lt, 64, Color(0.05, 0.05, 0.05), 0.004])

static func _direction_board(cd: ChunkData, fk: MeshKit, pos: Vector3, travel: Vector3, text: String) -> void:
	var face := -travel
	var l := RoadEdge.left_of(travel)
	for o in [-2.2, 2.2]:
		fk.add_cylinder(Transform3D(Basis(), pos + l * o + Vector3(0, 3.0, 0)), 0.12, 0.12, 6.0, 8, POLE_GREY, true, Vector2(4, 0))
	var basis := Basis.looking_at(-face, Vector3.UP)
	fk.add_box(Transform3D(basis, pos + Vector3(0, 5.4, 0)), Vector3(5.6, 1.8, 0.12), Color(0.05, 0.42, 0.22), Vector2(4, 0))
	var lt := Transform3D(Basis.looking_at(face, Vector3.UP).rotated(Vector3.UP, PI), pos + Vector3(0, 5.4, 0) + face * 0.08)
	cd.labels.append([text, lt, 48, Color(0.97, 0.97, 0.95), 0.009])
	cd.boxes.append([Transform3D(basis, pos + Vector3(0, 1.5, 0)), Vector3(4.8, 3.0, 0.4)])

static func _billboard(cd: ChunkData, fk: MeshKit, pos: Vector3, face_dir: Vector3, ad: Array) -> void:
	var face := face_dir.normalized()
	fk.add_cylinder(Transform3D(Basis(), pos + Vector3(0, 5.0, 0)), 0.35, 0.3, 10.0, 10, Color(0.5, 0.5, 0.52), true, Vector2(4, 0))
	var basis := Basis.looking_at(-face, Vector3.UP)
	fk.add_box(Transform3D(basis, pos + Vector3(0, 11.5, 0)), Vector3(12.0, 4.2, 0.3), ad[1], Vector2(2, 0))
	fk.add_box(Transform3D(basis, pos + Vector3(0, 9.3, 0) + face * 0.5), Vector3(12.0, 0.12, 1.0), Color(0.3, 0.3, 0.3), Vector2(4, 0))
	var lt := Transform3D(Basis.looking_at(face, Vector3.UP).rotated(Vector3.UP, PI), pos + Vector3(0, 11.5, 0) + face * 0.17)
	cd.labels.append([ad[0], lt, 64, Color(1, 1, 1), 0.012])
	cd.boxes.append([Transform3D(Basis(), pos + Vector3(0, 2.0, 0)), Vector3(0.8, 4.0, 0.8)])

static func _gapura(cd: ChunkData, fk: MeshKit, p: Vector3, travel: Vector3, half_w: float, seed: int) -> void:
	var l := RoadEdge.left_of(travel)
	var red := Color(0.72, 0.1, 0.08)
	var white := Color(0.93, 0.92, 0.88)
	for s in [-1.0, 1.0]:
		var base = p + l * half_w * s
		for i in 6:
			fk.add_box(Transform3D(Basis.looking_at(travel, Vector3.UP), base + Vector3(0, 0.3 + i * 0.6, 0)), Vector3(0.6, 0.6, 0.6), red if i % 2 == 0 else white)
		cd.boxes.append([Transform3D(Basis(), base + Vector3(0, 1.8, 0)), Vector3(0.6, 3.6, 0.6)])
	var top := p + Vector3(0, 3.9, 0)
	fk.add_box(Transform3D(Basis.looking_at(travel, Vector3.UP), top), Vector3(half_w * 2.0 + 0.8, 0.7, 0.5), white)
	fk.add_box(Transform3D(Basis.looking_at(travel, Vector3.UP), top + Vector3(0, 0.55, 0)), Vector3(1.0, 0.4, 0.4), red)
	var names := ["GANG MAWAR", "GANG MELATI", "GANG KENANGA", "RT 03 / RW 05", "GANG SALAK", "GANG DAMAI", "GANG RUKUN"]
	var lt := Transform3D(Basis.looking_at(travel, Vector3.UP).rotated(Vector3.UP, PI), top + travel * -0.27)
	cd.labels.append([names[absi(seed) % names.size()], lt, 48, Color(0.1, 0.1, 0.1), 0.006])
