class_name CarBaker
extends RefCounted
## Flattens a procedurally built NPC vehicle (body, glass, trim, lamps, wheels,
## light bar, stripes) into ONE mesh surface drawn with one shader, so each
## traffic vehicle costs one node and one draw call instead of ~15 of each.
## What each triangle is lives in its vertex data (see baked_vehicle.gdshader);
## paint colour, lamp states and wheel spin are per-instance shader uniforms.
## Merged meshes are cached by a geometry key and shared between vehicles.

const KIND := {"head": 2, "tail": 3, "rev": 4, "ind_l": 5, "ind_r": 6}
# Albedo of each lamp lens when unlit (matches CarFactory's lamp materials).
const LAMP_ALBEDO := {
	2: Color(0.95, 0.95, 0.9), 3: Color(0.55, 0.04, 0.04), 4: Color(0.85, 0.85, 0.85),
	5: Color(0.9, 0.5, 0.05), 6: Color(0.9, 0.5, 0.05),
}

static var _cache: Dictionary = {}
static var _material: ShaderMaterial

static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/baked_vehicle.gdshader")
	return _material

## Replaces v's mesh children with one baked MeshInstance3D. `key` must name
## everything that shapes the geometry (not the paint colour).
static func bake(v: CarVisual, key: String) -> void:
	var paint := Color(0.8, 0.8, 0.8)
	if v.body and v.body.get_surface_override_material_count() > 0:
		var pm := v.body.get_surface_override_material(0)
		if pm is StandardMaterial3D:
			paint = (pm as StandardMaterial3D).albedo_color
	var entry: Dictionary = _cache.get(key, {})
	if entry.is_empty():
		var geo := Vector4.ZERO
		var has_wheels := v.wheels.size() == 4
		if has_wheels:
			geo = Vector4(v.wheels[0].position.z, v.wheels[2].position.z, v.wheels[0].position.y, 0.0)
		entry = {"mesh": _merge(v), "geo": geo, "wheels": has_wheels, "beacons": v.has_meta("beacons"),
			"lamp_state": v._state.duplicate()}      # e.g. motorbikes ride with lights on
		_cache[key] = entry
	for c in v.get_children():
		v.remove_child(c)
		c.free()
	_apply(v, entry, paint)

## True once a vehicle with this geometry key has been baked.
static func has(key: String) -> bool:
	return _cache.has(key)

## Fast path for a key baked before: a ready CarVisual straight from the
## cache, without building (and throwing away) the multi-part model again.
static func instance(key: String, paint: Color) -> CarVisual:
	var v := CarVisual.new()
	var entry: Dictionary = _cache[key]
	v._state = (entry["lamp_state"] as Array).duplicate()
	_apply(v, entry, paint)
	return v

static func _apply(v: CarVisual, entry: Dictionary, paint: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = entry["mesh"]
	v.add_child(mi)
	v.body = mi
	v.lamps = {"head": mi}
	v.lamp_mats = {}
	v.wheels.clear()
	v.wheel_meshes.clear()
	v.cockpit_eye = null
	v.steering_wheel = null
	v.baked = true
	v.baked_wheels = entry["wheels"]
	v.baked_beacons = entry["beacons"]
	if v.baked_beacons:
		v.set_meta("beacons", [])
	mi.set_instance_shader_parameter("paint", paint)
	v.wheel_geo = entry["geo"]
	mi.set_instance_shader_parameter("wheel", v.wheel_geo)
	v.force_lamp_refresh()

static func _rel_xform(n: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != root:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf

static func _merge(v: CarVisual) -> ArrayMesh:
	var kinds := {}
	for k in v.lamps:
		if KIND.has(k) and v.lamps[k] is MeshInstance3D:
			kinds[v.lamps[k]] = KIND[k]
	if v.has_meta("beacons"):
		var b: Array = v.get_meta("beacons")
		for i in b.size():
			kinds[b[i]] = 7 + i
	for i in v.wheel_meshes.size():
		kinds[v.wheel_meshes[i]] = 9 if i < 2 else 10
	var paint_mi := v.body
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var T := PackedVector2Array()
	var T2 := PackedVector2Array()
	var I := PackedInt32Array()
	for node in v.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or not mi.visible:
			continue
		var xf := _rel_xform(mi, v)
		var nb := Transform3D(xf.basis.orthonormalized(), Vector3.ZERO)
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n := verts.size()
			if n == 0:
				continue
			var mat: Material = mi.material_override
			if mat == null:
				mat = mi.get_surface_override_material(s)
			if mat == null:
				mat = mi.mesh.surface_get_material(s)
			var kind: int = kinds.get(mi, 0)
			# the body's first surface takes the per-car paint colour, unless it
			# is vertex coloured (motorbikes and riders, bus liveries): then its
			# own colours are kept
			if kind == 0 and mi == paint_mi and s == 0:
				var vc := mat is StandardMaterial3D and (mat as StandardMaterial3D).vertex_color_use_as_albedo
				if not vc:
					kind = 1
			var rough := 0.6
			var metal := 0.0
			var flat = null
			var sm := mat as StandardMaterial3D
			if kind >= 2 and kind <= 6:
				rough = 0.2
				flat = LAMP_ALBEDO[kind].darkened(0.25)
			elif sm:
				rough = sm.roughness
				metal = sm.metallic
				if kind == 7 or kind == 8 or not sm.vertex_color_use_as_albedo:
					flat = sm.albedo_color
			var base := V.size()
			V.append_array(xf * verts)
			var nrm = arr[Mesh.ARRAY_NORMAL]
			if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == n:
				N.append_array(nb * (nrm as PackedVector3Array))
			else:
				var up := PackedVector3Array()
				up.resize(n)
				up.fill(Vector3.UP)
				N.append_array(up)
			var cols = arr[Mesh.ARRAY_COLOR]
			if flat == null and cols is PackedColorArray and (cols as PackedColorArray).size() == n:
				C.append_array(cols)
			else:
				var cc := PackedColorArray()
				cc.resize(n)
				cc.fill(flat if flat != null else Color(1, 1, 1))
				C.append_array(cc)
			var uv := PackedVector2Array()
			uv.resize(n)
			uv.fill(Vector2(rough, metal))
			T.append_array(uv)
			var uv2 := PackedVector2Array()
			uv2.resize(n)
			uv2.fill(Vector2(kind, 0.0))
			T2.append_array(uv2)
			var idx = arr[Mesh.ARRAY_INDEX]
			if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
				var ii := idx as PackedInt32Array
				var start := I.size()
				I.append_array(ii)
				for j in range(start, I.size()):
					I[j] += base
			else:
				var start2 := I.size()
				I.resize(start2 + n)
				for j in n:
					I[start2 + j] = base + j
	var out := ArrayMesh.new()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_TEX_UV] = T
	a[Mesh.ARRAY_TEX_UV2] = T2
	a[Mesh.ARRAY_INDEX] = I
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	out.surface_set_material(0, material())
	# room for the wheels to turn and the lamps to glow without popping out of view
	out.custom_aabb = out.get_aabb().grow(0.1)
	return out
