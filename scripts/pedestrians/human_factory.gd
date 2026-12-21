class_name HumanFactory
extends RefCounted
## Procedural low-poly people with articulated limbs (pivot nodes, animated
## in code — no skeleton/animation assets needed). Role-specific outfits:
## farmers with caping hats, attendants in uniform, police, road workers in
## orange vests, women with hijab, vendors with aprons, etc.

const SKINS := [Color(0.55, 0.38, 0.26), Color(0.62, 0.44, 0.3), Color(0.48, 0.33, 0.22), Color(0.68, 0.5, 0.36), Color(0.42, 0.29, 0.2)]
const SHIRTS := [Color(0.85, 0.85, 0.82), Color(0.2, 0.32, 0.55), Color(0.62, 0.15, 0.15), Color(0.25, 0.45, 0.3), Color(0.9, 0.75, 0.3),
	Color(0.35, 0.35, 0.38), Color(0.55, 0.3, 0.5), Color(0.15, 0.55, 0.6), Color(0.75, 0.45, 0.25)]
const PANTS := [Color(0.15, 0.17, 0.25), Color(0.28, 0.24, 0.2), Color(0.12, 0.12, 0.13), Color(0.4, 0.36, 0.3), Color(0.2, 0.28, 0.4)]
const HIJAB := [Color(0.9, 0.88, 0.82), Color(0.25, 0.35, 0.55), Color(0.55, 0.2, 0.35), Color(0.2, 0.2, 0.22), Color(0.6, 0.5, 0.35), Color(0.35, 0.55, 0.5)]

static var _cache: Dictionary = {}
static var _baked: Dictionary = {}
static var _material: ShaderMaterial

static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/baked_human.gdshader")
	return _material

static func _mesh(key: String, maker: Callable) -> ArrayMesh:
	if not _cache.has(key):
		var k := MeshKit.new()
		maker.call(k)
		_cache[key] = k.commit(null, Mats.vertex_color(0.85, 0.0))
	return _cache[key]

static func _part(parent: Node3D, mesh: ArrayMesh, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(mi)
	return mi

static func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n

## role: walker, vendor, farmer, attendant, police, worker, sit, customer, mechanic, tourist
static func build(role: String, rng: RandomNumberGenerator) -> Npc:
	var npc := Npc.new()
	npc.role = role
	var skin: Color = SKINS[rng.randi() % SKINS.size()]
	var shirt: Color = SHIRTS[rng.randi() % SHIRTS.size()]
	var pants: Color = PANTS[rng.randi() % PANTS.size()]
	var female := rng.randf() < 0.45
	var hat := ""
	match role:
		"farmer":
			shirt = [Color(0.45, 0.4, 0.32), Color(0.3, 0.35, 0.45), Color(0.55, 0.5, 0.42)][rng.randi() % 3]
			pants = Color(0.22, 0.2, 0.18)
			hat = "caping"
		"attendant":
			shirt = Color(0.85, 0.15, 0.12)   # fuel attendant uniform (fictional brand colours)
			pants = Color(0.15, 0.17, 0.25)
			hat = "cap"
		"police":
			shirt = Color(0.42, 0.36, 0.24)
			pants = Color(0.42, 0.36, 0.24)
			hat = "police"
			female = false
		"worker":
			shirt = Color(1.0, 0.45, 0.05)
			pants = Color(0.18, 0.2, 0.28)
			hat = "helmet"
			female = false
		"mechanic":
			shirt = Color(0.2, 0.3, 0.5)
			pants = Color(0.2, 0.3, 0.5)
		"tourist":
			shirt = [Color(0.95, 0.55, 0.2), Color(0.3, 0.7, 0.8), Color(0.95, 0.95, 0.9)][rng.randi() % 3]
			hat = "cap"
	if hat == "" and not female and rng.randf() < 0.18:
		hat = "peci"
	var hijab := female and hat == "" and rng.randf() < 0.7
	var height := rng.randf_range(0.92, 1.05) * (0.95 if female else 1.0)
	npc.scale = Vector3.ONE * height
	var hips := _pivot(npc, Vector3(0, 0.92, 0))
	npc.hips = hips
	var torso_key := "torso_%s_%s" % [shirt.to_html(), female]
	_part(hips, _mesh(torso_key, func(k: MeshKit):
		k.add_box(Transform3D(Basis(), Vector3(0, 0.3, 0)), Vector3(0.36 if not female else 0.32, 0.56, 0.2), shirt)
		if role == "worker":
			k.add_box(Transform3D(Basis(), Vector3(0, 0.36, 0.0)), Vector3(0.38, 0.12, 0.22), Color(0.9, 0.95, 0.3))
		if role == "vendor":
			k.add_box(Transform3D(Basis(), Vector3(0, 0.12, -0.105)), Vector3(0.3, 0.36, 0.02), Color(0.85, 0.82, 0.7))
		if female and role != "worker":
			k.add_box(Transform3D(Basis(), Vector3(0, -0.12, 0)), Vector3(0.36, 0.3, 0.24), pants.lerp(shirt, 0.3))   # long skirt top
		), Vector3.ZERO)
	var head := _pivot(hips, Vector3(0, 0.7, 0))
	npc.head = head
	var head_key := "head_%s_%s_%s_%s" % [skin.to_html(), hat, hijab, (HIJAB[rng.randi() % HIJAB.size()] as Color).to_html() if hijab else ""]
	var hijab_col: Color = HIJAB[hash(head_key) % HIJAB.size()]
	_part(head, _mesh(head_key, func(k: MeshKit):
		k.add_box(Transform3D(Basis(), Vector3(0, -0.04, 0)), Vector3(0.1, 0.08, 0.1), skin)       # neck
		if hijab:
			k.add_sphere(Vector3(0, 0.12, 0), Vector3(0.125, 0.14, 0.13), 5, 10, hijab_col)
			k.add_box(Transform3D(Basis(), Vector3(0, -0.02, 0.01)), Vector3(0.3, 0.14, 0.24), hijab_col)
			k.add_box(Transform3D(Basis(), Vector3(0, 0.11, -0.115)), Vector3(0.12, 0.13, 0.02), skin)   # face opening
		else:
			k.add_sphere(Vector3(0, 0.12, 0), Vector3(0.11, 0.13, 0.115), 5, 10, skin)
			k.add_sphere(Vector3(0, 0.17, 0.02), Vector3(0.115, 0.09, 0.115), 4, 10, Color(0.08, 0.07, 0.06))   # hair
		match hat:
			"caping":
				k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.28, 0)), 0.36, 0.02, 0.2, 14, Color(0.78, 0.66, 0.42), true)
			"cap":
				k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.23, 0)), 0.12, 0.11, 0.07, 10, Color(0.85, 0.15, 0.12), true)
				k.add_box(Transform3D(Basis(), Vector3(0, 0.2, -0.13)), Vector3(0.16, 0.015, 0.1), Color(0.85, 0.15, 0.12))
			"peci":
				k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.25, 0)), 0.11, 0.105, 0.09, 10, Color(0.06, 0.06, 0.07), true)
			"police":
				k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.24, 0)), 0.13, 0.13, 0.08, 10, Color(0.35, 0.3, 0.2), true)
				k.add_box(Transform3D(Basis(), Vector3(0, 0.2, -0.13)), Vector3(0.18, 0.015, 0.08), Color(0.08, 0.08, 0.08))
			"helmet":
				k.add_sphere(Vector3(0, 0.2, 0), Vector3(0.14, 0.11, 0.15), 4, 10, Color(0.95, 0.85, 0.1))
		), Vector3.ZERO)
	# arms
	var arm_key := "arm_%s_%s" % [shirt.to_html(), skin.to_html()]
	var arm := _mesh(arm_key, func(k: MeshKit):
		k.add_box(Transform3D(Basis(), Vector3(0, -0.14, 0)), Vector3(0.09, 0.3, 0.09), shirt)
		k.add_box(Transform3D(Basis(), Vector3(0, -0.42, 0)), Vector3(0.075, 0.28, 0.075), skin)
		k.add_box(Transform3D(Basis(), Vector3(0, -0.6, 0)), Vector3(0.07, 0.08, 0.05), skin))
	for sx in [-1.0, 1.0]:
		var sh := _pivot(hips, Vector3(sx * 0.23, 0.55, 0))
		_part(sh, arm, Vector3.ZERO)
		npc.arms.append(sh)
	# legs
	var leg_key := "leg_%s_%s" % [pants.to_html(), female]
	var leg := _mesh(leg_key, func(k: MeshKit):
		k.add_box(Transform3D(Basis(), Vector3(0, -0.22, 0)), Vector3(0.13, 0.46, 0.13), pants)
		k.add_box(Transform3D(Basis(), Vector3(0, -0.66, 0)), Vector3(0.11, 0.44, 0.11), pants)
		k.add_box(Transform3D(Basis(), Vector3(0, -0.89, -0.04)), Vector3(0.11, 0.06, 0.22), Color(0.12, 0.1, 0.09)))
	for sx in [-1.0, 1.0]:
		var hp := _pivot(hips, Vector3(sx * 0.1, 0.0, 0))
		_part(hp, leg, Vector3.ZERO)
		npc.legs.append(hp)
	npc.phase = rng.randf() * TAU
	_bake(npc, "%s|%s|%s|%s" % [torso_key, head_key, arm_key, leg_key])
	return npc

## Merges the six limb meshes into one mesh (one node, one draw call). Each
## vertex remembers its limb in UV2.x; baked_human.gdshader poses the limbs.
static func _bake(npc: Npc, key: String) -> void:
	var mesh: ArrayMesh = _baked.get(key)
	if mesh == null:
		var parts := [[npc.hips, 0], [npc.head, 1], [npc.arms[0], 2], [npc.arms[1], 3], [npc.legs[0], 4], [npc.legs[1], 5]]
		var V := PackedVector3Array()
		var N := PackedVector3Array()
		var C := PackedColorArray()
		var T2 := PackedVector2Array()
		var I := PackedInt32Array()
		for part in parts:
			var pivot: Node3D = part[0]
			var mi: MeshInstance3D = null
			for c in pivot.get_children():
				if c is MeshInstance3D:
					mi = c
					break
			if mi == null:
				continue
			# rest-pose transform in npc space (pivots only carry offsets at build time)
			var xf := Transform3D(Basis(), npc.hips.position)
			if pivot != npc.hips:
				xf = xf * Transform3D(Basis(), pivot.position)
			xf = xf * mi.transform
			var arr := mi.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var n := verts.size()
			var base := V.size()
			V.append_array(xf * verts)
			N.append_array(arr[Mesh.ARRAY_NORMAL])
			C.append_array(arr[Mesh.ARRAY_COLOR])
			var uv2 := PackedVector2Array()
			uv2.resize(n)
			uv2.fill(Vector2(part[1], 0.0))
			T2.append_array(uv2)
			var idx = arr[Mesh.ARRAY_INDEX]
			if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
				var start := I.size()
				I.append_array(idx)
				for j in range(start, I.size()):
					I[j] += base
			else:
				var start2 := I.size()
				I.resize(start2 + n)
				for j in n:
					I[start2 + j] = base + j
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = V
		a[Mesh.ARRAY_NORMAL] = N
		a[Mesh.ARRAY_COLOR] = C
		a[Mesh.ARRAY_TEX_UV2] = T2
		a[Mesh.ARRAY_INDEX] = I
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(0, material())
		# poses (sitting, bending, swinging limbs) stay inside this box
		mesh.custom_aabb = AABB(Vector3(-0.7, -0.1, -0.9), Vector3(1.4, 2.2, 1.8))
		_baked[key] = mesh
	for c in npc.get_children():
		npc.remove_child(c)
		c.free()
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	npc.add_child(body)
	npc.body = body
	npc.hips = null
	npc.head = null
	npc.arms.clear()
	npc.legs.clear()
	npc.apply_pose()
