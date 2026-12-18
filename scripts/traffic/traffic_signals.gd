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
var _heads: Array = []              # [{node, group, lamps:[r,y,g]}]
var _last_states: Dictionary = {}   # head index -> state
var _mats: Dictionary = {}

func setup(net: RoadNetwork) -> void:
	roads = net
	_mats = {
		"r_on": Mats.emissive(Color(1.0, 0.12, 0.08), 3.5), "r_off": Mats.emissive(Color(0.25, 0.04, 0.03), 0.0),
		"y_on": Mats.emissive(Color(1.0, 0.7, 0.05), 3.0), "y_off": Mats.emissive(Color(0.25, 0.18, 0.02), 0.0),
		"g_on": Mats.emissive(Color(0.1, 1.0, 0.45), 3.0), "g_off": Mats.emissive(Color(0.03, 0.2, 0.08), 0.0),
	}
	var pole_mesh := _pole_mesh()
	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.11
	lamp_mesh.height = 0.2
	lamp_mesh.radial_segments = 10
	lamp_mesh.rings = 5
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
			var head := Node3D.new()
			add_child(head)
			head.global_transform = Transform3D(Basis.looking_at(away, Vector3.UP), base)
			var pole := MeshInstance3D.new()
			pole.mesh = pole_mesh
			pole.visibility_range_end = 320.0
			head.add_child(pole)
			var lamps := []
			for i in 3:
				var l := MeshInstance3D.new()
				l.mesh = lamp_mesh
				# local -Z points 'away' from the junction, i.e. toward approaching drivers
				l.position = Vector3(0, 4.55 - i * 0.3, -0.13)
				l.visibility_range_end = 320.0
				l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				head.add_child(l)
				lamps.append(l)
			_heads.append({"node": n, "group": g, "lamps": lamps})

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
		var lamps: Array = h["lamps"]
		lamps[0].material_override = _mats["r_on" if st == "red" else "r_off"]
		lamps[1].material_override = _mats["y_on" if st == "yellow" else "y_off"]
		lamps[2].material_override = _mats["g_on" if st == "green" else "g_off"]
