class_name TrafficSignals
extends Node3D
## Traffic-light controller for every signalised junction of the road graph.
## Approaches are grouped by axis (north-south vs east-west); groups alternate
## green -> yellow -> all-red. Each junction is offset in time so the city
## does not switch in lock-step. Builds pole + lamp visuals per approach.

const GREEN := 15.0
const YELLOW := 3.0
const ALL_RED := 2.0
const CYCLE := (GREEN + YELLOW + ALL_RED) * 2.0

var roads: RoadNetwork
var _time := 0.0
var _offset: Dictionary = {}        # node -> seconds
var _group: Dictionary = {}         # Vector2i(node, edge) -> 0/1
var _heads: Array = []              # [{node, group, mi}]
var _last_states: Dictionary = {}   # head index -> state
const LIT := {"red": 0.0, "yellow": 1.0, "green": 2.0}

func setup(net: RoadNetwork) -> void:
	roads = net
	var head_mesh := _head_mesh()
	var view := 220.0 if Settings.is_constrained_device() else 320.0
	for n in roads.node_pos.size():
		if not roads.node_signal[n]:
			continue
		_offset[n] = float(hash(roads.node_ids[n]) % 1000) / 1000.0 * CYCLE
		for eid in roads.node_edges[n]:
			var re: RoadEdge = roads.edges[eid]
			var at_a := re.a == n
			var s := re.usable_start() if at_a else re.usable_end()
			# direction pointing away from the node along the edge
			var away := re.tangent_at(s) * (1.0 if at_a else -1.0)
			var g := 0 if absf(away.x) > absf(away.z) else 1
			_group[Vector2i(n, eid)] = g
			# Incoming traffic on this edge drives toward the node: dir = -1 if at_a.
			var in_dir := -1 if at_a else 1
			if re.lane_count(in_dir) == 0:
				continue
			# Pole on the kerb to the left of the incoming lanes, at the stop line.
			var toward := -away
			var left := RoadEdge.left_of(toward)
			var base := re.pos_at(s) + left * (re.half_paved + 0.6) - toward * 0.5
			# One node and one draw call per signal; the lit lamp is a shader uniform.
			var head := MeshInstance3D.new()
			head.mesh = head_mesh
			head.visibility_range_end = view
			add_child(head)
			head.global_transform = Transform3D(Basis.looking_at(away, Vector3.UP), base)
			_heads.append({"node": n, "group": g, "mi": head})

## Pole, housing and three lamp lenses merged into one mesh (UV2.x tags the lamps).
func _head_mesh() -> ArrayMesh:
	var pole := _pole_mesh()
	var arrays := pole.surface_get_arrays(0)
	var V: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var N: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var C: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var I := PackedInt32Array()
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
		I = idx
	else:
		for j in V.size():
			I.append(j)
	var T2 := PackedVector2Array()
	T2.resize(V.size())
	T2.fill(Vector2.ZERO)
	var sphere := SphereMesh.new()
	sphere.radius = 0.11
	sphere.height = 0.2
	sphere.radial_segments = 10
	sphere.rings = 5
	var sa := sphere.get_mesh_arrays()
	var sv: PackedVector3Array = sa[Mesh.ARRAY_VERTEX]
	var sn: PackedVector3Array = sa[Mesh.ARRAY_NORMAL]
	var si: PackedInt32Array = sa[Mesh.ARRAY_INDEX]
	for i in 3:
		# local -Z points 'away' from the junction, i.e. toward approaching drivers
		var xf := Transform3D(Basis(), Vector3(0, 4.55 - i * 0.3, -0.13))
		var base := V.size()
		V.append_array(xf * sv)
		N.append_array(sn)
		var cc := PackedColorArray()
		cc.resize(sv.size())
		cc.fill(Color(1, 1, 1))
		C.append_array(cc)
		var t2 := PackedVector2Array()
		t2.resize(sv.size())
		t2.fill(Vector2(i + 1, 0.0))
		T2.append_array(t2)
		for j in si:
			I.append(base + j)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_TEX_UV2] = T2
	a[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/traffic_light.gdshader")
	m.surface_set_material(0, mat)
	return m

func _pole_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	var dark := Color(0.12, 0.13, 0.14)
	k.add_cylinder(Transform3D(Basis(), Vector3(0, 2.4, 0)), 0.09, 0.08, 4.8, 8, Color(0.55, 0.56, 0.58), false)
	k.add_box(Transform3D(Basis(), Vector3(0, 4.25, -0.02)), Vector3(0.36, 1.05, 0.2), dark)          # housing
	for i in 3:
		k.add_box(Transform3D(Basis(), Vector3(0, 4.62 - i * 0.3, -0.16)), Vector3(0.3, 0.04, 0.12), dark)   # visors
	k.add_box(Transform3D(Basis(), Vector3(0, 0.55, 0.0)), Vector3(0.26, 0.4, 0.2), Color(0.85, 0.85, 0.8))   # controller box
	return k.commit(null, Mats.vertex_color(0.6, 0.3))

## "green", "yellow" or "red" for traffic arriving at `node` along edge `eid`.
func state(node: int, eid: int) -> String:
	var g: int = _group.get(Vector2i(node, eid), 0)
	return _state_for(node, g)

func _state_for(node: int, g: int) -> String:
	var t := fposmod(_time + _offset.get(node, 0.0), CYCLE)
	var half := CYCLE * 0.5
	var local := t if g == 0 else fposmod(t - half, CYCLE)
	if local < GREEN:
		return "green"
	if local < GREEN + YELLOW:
		return "yellow"
	return "red"

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("signals", _pt)

func _process_body(delta: float) -> void:
	_time += delta
	var cam := get_viewport().get_camera_3d()
	var cp := cam.global_position if cam else Vector3.ZERO
	for i in _heads.size():
		var h: Dictionary = _heads[i]
		var n: int = h["node"]
		if roads.node_pos[n].distance_squared_to(cp) > 360.0 * 360.0:
			continue
		var st := _state_for(n, h["group"])
		if _last_states.get(i, "") == st:
			continue
		_last_states[i] = st
		(h["mi"] as MeshInstance3D).set_instance_shader_parameter("lit", LIT[st])
