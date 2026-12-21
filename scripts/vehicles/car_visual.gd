class_name CarVisual
extends Node3D
## Runtime handle for a procedurally built car: lamps, wheels, steering wheel.
## NPC vehicles are "baked" (see CarBaker): one mesh whose lamp states, paint
## and wheel spin are shader instance uniforms instead of separate nodes.

var data: VehicleData
var body: MeshInstance3D
var lamps: Dictionary = {}
var lamp_mats: Dictionary = {}
var wheels: Array[Node3D] = []
var wheel_meshes: Array[MeshInstance3D] = []
var steering_wheel: Node3D
var cockpit_eye: Marker3D
var baked := false
var baked_wheels := false
var baked_beacons := false
var wheel_geo := Vector4.ZERO     # baked: front axle z, rear axle z, hub height
var _state := [-1, -1, -1, -1, -1]
var _ind := Vector4(-1, -1, -1, -1)
var _beacon := -1

## head: headlights on, brake: braking, rev: reversing, il/ir: indicator lamps lit
func set_lamp_state(head: bool, brake: bool, rev: bool, il: bool, ir: bool) -> void:
	var s := [int(head), int(brake), int(rev), int(il), int(ir)]
	if s == _state:
		return
	_state = s
	if baked:
		body.set_instance_shader_parameter("lamps", Vector4(4.0 if head else 0.0, 5.0 if brake else (1.4 if head else 0.0), 3.0 if rev else 0.0, 0.0))
		_push_ind()
		return
	lamps["head"].material_override = lamp_mats["head_on" if head else "head_off"]
	lamps["tail"].material_override = lamp_mats["brake" if brake else ("tail_on" if head else "tail_off")]
	lamps["rev"].material_override = lamp_mats["rev_on" if rev else "rev_off"]
	lamps["ind_l"].material_override = lamp_mats["ind_on" if il else "ind_off"]
	lamps["ind_r"].material_override = lamp_mats["ind_on" if ir else "ind_off"]

## Emergency light bar: phase true lights beacon A, false beacon B.
func set_beacons(phase: bool) -> void:
	if baked:
		if not baked_beacons or int(phase) == _beacon:
			return
		_beacon = int(phase)
		_push_ind()
		return
	if has_meta("beacons"):
		var b: Array = get_meta("beacons")
		if b.size() == 2:
			b[0].visible = phase
			b[1].visible = not phase

func _push_ind() -> void:
	var v := Vector4(5.0 if _state[3] == 1 else 0.0, 5.0 if _state[4] == 1 else 0.0,
		4.0 if _beacon == 1 else 0.0, 4.0 if _beacon == 0 else 0.0)
	if v != _ind:
		_ind = v
		body.set_instance_shader_parameter("ind", v)

## Re-sends the lamp state (after the visual was rebuilt).
func force_lamp_refresh() -> void:
	var s: Array = _state.duplicate()
	_state = [-1, -1, -1, -1, -1]
	_ind = Vector4(-1, -1, -1, -1)
	if s[0] >= 0:
		set_lamp_state(s[0] == 1, s[1] == 1, s[2] == 1, s[3] == 1, s[4] == 1)
	else:
		set_lamp_state(false, false, false, false, false)

func set_paint(col: Color) -> void:
	if baked:
		body.set_instance_shader_parameter("paint", col)
		return
	body.set_surface_override_material(0, Mats.paint(col))

func has_wheels() -> bool:
	return baked_wheels or not wheels.is_empty()

## steer in radians (front wheels), spin = accumulated wheel rotation angle.
func animate_wheels(steer: float, spin: float, suspension: Array = []) -> void:
	if baked:
		if baked_wheels:
			body.set_instance_shader_parameter("wheel", Vector4(wheel_geo.x, wheel_geo.y, wheel_geo.z, fmod(spin, TAU)))
		return
	for i in wheels.size():
		var w := wheels[i]
		if i < 2:
			w.rotation.y = steer
		wheel_meshes[i].rotation.x = -spin if i % 2 == 1 else spin
		if suspension.size() == 4:
			w.position.y = suspension[i]
	if steering_wheel:
		steering_wheel.rotation.y = -steer * 8.0
