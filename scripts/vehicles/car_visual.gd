class_name CarVisual
extends Node3D
## Runtime handle for a procedurally built car: lamps, wheels, steering wheel.

var data: VehicleData
var body: MeshInstance3D
var lamps: Dictionary = {}
var lamp_mats: Dictionary = {}
var wheels: Array[Node3D] = []
var wheel_meshes: Array[MeshInstance3D] = []
var steering_wheel: Node3D
var cockpit_eye: Marker3D
var _state := [-1, -1, -1, -1, -1]

## head: headlights on, brake: braking, rev: reversing, il/ir: indicator lamps lit
func set_lamp_state(head: bool, brake: bool, rev: bool, il: bool, ir: bool) -> void:
	var s := [int(head), int(brake), int(rev), int(il), int(ir)]
	if s == _state:
		return
	_state = s
	lamps["head"].material_override = lamp_mats["head_on" if head else "head_off"]
	lamps["tail"].material_override = lamp_mats["brake" if brake else ("tail_on" if head else "tail_off")]
	lamps["rev"].material_override = lamp_mats["rev_on" if rev else "rev_off"]
	lamps["ind_l"].material_override = lamp_mats["ind_on" if il else "ind_off"]
	lamps["ind_r"].material_override = lamp_mats["ind_on" if ir else "ind_off"]

func set_paint(col: Color) -> void:
	body.set_surface_override_material(0, Mats.paint(col))

## steer in radians (front wheels), spin = accumulated wheel rotation angle.
func animate_wheels(steer: float, spin: float, suspension: Array = []) -> void:
	for i in wheels.size():
		var w := wheels[i]
		if i < 2:
			w.rotation.y = steer
		wheel_meshes[i].rotation.x = -spin if i % 2 == 1 else spin
		if suspension.size() == 4:
			w.position.y = suspension[i]
	if steering_wheel:
		steering_wheel.rotation.y = -steer * 8.0
