class_name MeshKit
extends RefCounted
## Lightweight procedural mesh accumulator (vertex colours + UV + UV2).
## Quads/triangles are given counter-clockwise as seen from the front; the kit
## emits Godot's clockwise front-face order internally.

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var uvs := PackedVector2Array()
var uv2s := PackedVector2Array()
var indices := PackedInt32Array()
var use_uv2 := false

func is_empty() -> bool:
	return verts.is_empty()

func vcount() -> int:
	return verts.size()

func add_vertex(p: Vector3, n: Vector3, c: Color, uv := Vector2.ZERO, uv2 := Vector2.ZERO) -> int:
	verts.append(p)
	normals.append(n)
	colors.append(c)
	uvs.append(uv)
	uv2s.append(uv2)
	return verts.size() - 1

func add_tri(a: Vector3, b: Vector3, c: Vector3, col: Color, uv2 := Vector2.ZERO) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	var i := verts.size()
	add_vertex(a, n, col, Vector2(a.x + a.y, a.z + a.y), uv2)
	add_vertex(b, n, col, Vector2(b.x + b.y, b.z + b.y), uv2)
	add_vertex(c, n, col, Vector2(c.x + c.y, c.z + c.y), uv2)
	indices.append_array([i, i + 2, i + 1])

## Quad a-b-c-d counter-clockwise when viewed from the front.
func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, uv2 := Vector2.ZERO,
		uva := Vector2(0, 0), uvb := Vector2(1, 0), uvc := Vector2(1, 1), uvd := Vector2(0, 1)) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		n = (c - a).cross(d - a)
		if n.length_squared() < 1e-12:
			return
	n = n.normalized()
	var i := verts.size()
	add_vertex(a, n, col, uva, uv2)
	add_vertex(b, n, col, uvb, uv2)
	add_vertex(c, n, col, uvc, uv2)
	add_vertex(d, n, col, uvd, uv2)
	indices.append_array([i, i + 2, i + 1, i, i + 3, i + 2])

## Quad whose front face points along `want` (order is fixed automatically).
func add_quad_n(a: Vector3, b: Vector3, c: Vector3, d: Vector3, want: Vector3, col: Color, uv2 := Vector2.ZERO,
		uva := Vector2(0, 0), uvb := Vector2(1, 0), uvc := Vector2(1, 1), uvd := Vector2(0, 1)) -> void:
	var n := (b - a).cross(c - a)
	if n.dot(want) < 0.0:
		add_quad(a, d, c, b, col, uv2, uva, uvd, uvc, uvb)
	else:
		add_quad(a, b, c, d, col, uv2, uva, uvb, uvc, uvd)

## Thin box spanning from p0 to p1 (a beam), with given cross-section (w x h).
func add_beam(p0: Vector3, p1: Vector3, w: float, h: float, col: Color, uv2 := Vector2.ZERO) -> void:
	var d := p1 - p0
	var l := d.length()
	if l < 0.001:
		return
	var fwd := d / l
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var basis := Basis.looking_at(fwd, up)
	add_box(Transform3D(basis, (p0 + p1) * 0.5), Vector3(w, h, l), col, uv2, false)

## Axis-aligned box in the given transform. size = full extents.
func add_box(xf: Transform3D, size: Vector3, col: Color, uv2 := Vector2.ZERO, skip_bottom := true, top_col := Color(0, 0, 0, 0)) -> void:
	var h := size * 0.5
	var p := [
		xf * Vector3(-h.x, -h.y, -h.z), xf * Vector3(h.x, -h.y, -h.z), xf * Vector3(h.x, -h.y, h.z), xf * Vector3(-h.x, -h.y, h.z),
		xf * Vector3(-h.x, h.y, -h.z), xf * Vector3(h.x, h.y, -h.z), xf * Vector3(h.x, h.y, h.z), xf * Vector3(-h.x, h.y, h.z),
	]
	var tc := col if top_col.a == 0.0 else top_col
	add_quad(p[7], p[6], p[5], p[4], tc, uv2, Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.z), Vector2(0, size.z))  # top
	add_quad(p[3], p[2], p[6], p[7], col, uv2, Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.y), Vector2(0, size.y))  # +z
	add_quad(p[1], p[0], p[4], p[5], col, uv2, Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, size.y), Vector2(0, size.y))  # -z
	add_quad(p[2], p[1], p[5], p[6], col, uv2, Vector2(0, 0), Vector2(size.z, 0), Vector2(size.z, size.y), Vector2(0, size.y))  # +x
	add_quad(p[0], p[3], p[7], p[4], col, uv2, Vector2(0, 0), Vector2(size.z, 0), Vector2(size.z, size.y), Vector2(0, size.y))  # -x
	if not skip_bottom:
		add_quad(p[0], p[1], p[2], p[3], col, uv2)

## Box from a base center point (bottom face centre), rotated by yaw.
func add_block(base: Vector3, size: Vector3, yaw: float, col: Color, uv2 := Vector2.ZERO, top_col := Color(0, 0, 0, 0)) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), base + Vector3(0, size.y * 0.5, 0))
	if yaw != 0.0:
		xf.origin = base + Basis(Vector3.UP, yaw) * Vector3.ZERO + Vector3(0, size.y * 0.5, 0)
	add_box(xf, size, col, uv2, true, top_col)

## Cylinder along local Y, centred at xf origin.
func add_cylinder(xf: Transform3D, r_bottom: float, r_top: float, height: float, segs: int, col: Color,
		caps := true, uv2 := Vector2.ZERO, smooth := true) -> void:
	var hb := -height * 0.5
	var ht := height * 0.5
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var b0 := xf * (d0 * r_bottom + Vector3(0, hb, 0))
		var b1 := xf * (d1 * r_bottom + Vector3(0, hb, 0))
		var t0 := xf * (d0 * r_top + Vector3(0, ht, 0))
		var t1 := xf * (d1 * r_top + Vector3(0, ht, 0))
		if smooth:
			var n0 := (xf.basis * d0).normalized()
			var n1 := (xf.basis * d1).normalized()
			var i0 := verts.size()
			add_vertex(b0, n0, col, Vector2(float(i) / segs, 0), uv2)
			add_vertex(b1, n1, col, Vector2(float(i + 1) / segs, 0), uv2)
			add_vertex(t1, n1, col, Vector2(float(i + 1) / segs, 1), uv2)
			add_vertex(t0, n0, col, Vector2(float(i) / segs, 1), uv2)
			indices.append_array([i0, i0 + 1, i0 + 2, i0, i0 + 2, i0 + 3])
		else:
			add_quad(b0, t0, t1, b1, col, uv2)
		if caps:
			var ct := xf * Vector3(0, ht, 0)
			var cb := xf * Vector3(0, hb, 0)
			if r_top > 0.001:
				add_tri(ct, t1, t0, col, uv2)
			if r_bottom > 0.001:
				add_tri(cb, b0, b1, col, uv2)

## Tapered cylinder between two points.
func add_cylinder_between(p0: Vector3, p1: Vector3, r0: float, r1: float, segs: int, col: Color, caps := false, uv2 := Vector2.ZERO) -> void:
	var d := p1 - p0
	var l := d.length()
	if l < 0.0001:
		return
	var up := d / l
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := up.cross(ref).normalized()
	var z := x.cross(up).normalized()
	add_cylinder(Transform3D(Basis(x, up, z), (p0 + p1) * 0.5), r0, r1, l, segs, col, caps, uv2)

## Low-poly sphere / ellipsoid.
func add_sphere(center: Vector3, radii: Vector3, rings: int, segs: int, col: Color, uv2 := Vector2.ZERO) -> void:
	var base := verts.size()
	for r in rings + 1:
		var v := float(r) / rings
		var phi := PI * v
		for s in segs + 1:
			var u := float(s) / segs
			var th := TAU * u
			var n := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			add_vertex(center + n * radii, (n / radii).normalized(), col, Vector2(u, v), uv2)
	for r in rings:
		for s in segs:
			var a := base + r * (segs + 1) + s
			var b := a + segs + 1
			indices.append_array([a, b, a + 1, a + 1, b, b + 1])

## Gabled / hipped roof over a rectangle (centre `c` at eave height).
func add_hip_roof(c: Vector3, sx: float, sz: float, h: float, yaw: float, col: Color, ridge_frac := 0.35, overhang := 0.4) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hx := sx * 0.5 + overhang
	var hz := sz * 0.5 + overhang
	var rl := hx * ridge_frac
	var e0 := c + b * Vector3(-hx, 0, -hz)
	var e1 := c + b * Vector3(hx, 0, -hz)
	var e2 := c + b * Vector3(hx, 0, hz)
	var e3 := c + b * Vector3(-hx, 0, hz)
	var r0 := c + b * Vector3(-rl, h, 0)
	var r1 := c + b * Vector3(rl, h, 0)
	add_quad(e3, e2, r1, r0, col)   # +z slope
	add_quad(e1, e0, r0, r1, col)   # -z slope
	add_tri(e2, e1, r1, col)        # +x hip
	add_tri(e0, e3, r0, col)        # -x hip
	# underside (soffit) so overhangs aren't see-through
	var dark := col.darkened(0.45)
	add_quad(e0, e1, e2, e3, dark)

## Gable roof (two slopes + triangular gable walls).
func add_gable_roof(c: Vector3, sx: float, sz: float, h: float, yaw: float, col: Color, wall_col: Color, overhang := 0.35) -> void:
	var b := Basis(Vector3.UP, yaw)
	var hx := sx * 0.5 + overhang
	var hz := sz * 0.5 + overhang
	var e0 := c + b * Vector3(-hx, 0, -hz)
	var e1 := c + b * Vector3(hx, 0, -hz)
	var e2 := c + b * Vector3(hx, 0, hz)
	var e3 := c + b * Vector3(-hx, 0, hz)
	var r0 := c + b * Vector3(-hx, h, 0)
	var r1 := c + b * Vector3(hx, h, 0)
	add_quad(e3, e2, r1, r0, col)
	add_quad(e1, e0, r0, r1, col)
	var w0 := c + b * Vector3(-sx * 0.5, 0, -sz * 0.5)
	var w1 := c + b * Vector3(-sx * 0.5, 0, sz * 0.5)
	var w2 := c + b * Vector3(sx * 0.5, 0, sz * 0.5)
	var w3 := c + b * Vector3(sx * 0.5, 0, -sz * 0.5)
	add_tri(w0, w1, c + b * Vector3(-sx * 0.5, h * (sz * 0.5) / hz, 0), wall_col)
	add_tri(w2, w3, c + b * Vector3(sx * 0.5, h * (sz * 0.5) / hz, 0), wall_col)
	add_quad(e0, e1, e2, e3, col.darkened(0.45))

## Appends another kit's geometry (optionally transformed) so both draw as
## one surface with one material.
func append_kit(other: MeshKit, xf := Transform3D.IDENTITY) -> void:
	if other == null or other.verts.is_empty():
		return
	var base := verts.size()
	if xf == Transform3D.IDENTITY:
		verts.append_array(other.verts)
		normals.append_array(other.normals)
	else:
		var nb := xf.basis.orthonormalized()
		for i in other.verts.size():
			verts.append(xf * other.verts[i])
			normals.append(nb * other.normals[i])
	colors.append_array(other.colors)
	uvs.append_array(other.uvs)
	uv2s.append_array(other.uv2s)
	var start := indices.size()
	indices.append_array(other.indices)
	for j in range(start, indices.size()):
		indices[j] += base
	use_uv2 = use_uv2 or other.use_uv2

func to_arrays() -> Array:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if use_uv2:
		arr[Mesh.ARRAY_TEX_UV2] = uv2s
	arr[Mesh.ARRAY_INDEX] = indices
	return arr

## Adds this kit as a surface on `mesh` (creating one if null). Returns the mesh.
func commit(mesh: ArrayMesh = null, material: Material = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	if verts.is_empty():
		return mesh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays())
	if material:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh

func aabb() -> AABB:
	if verts.is_empty():
		return AABB()
	var bb := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		bb = bb.expand(v)
	return bb
