class_name Npc
extends Node3D
## One procedural person. Pose/animation is driven by `pose()` from the
## PedestrianManager (walk cycle, idle, sit, bend over paddy, wave, startle).

var role := "walker"
var hips: Node3D
var head: Node3D
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []
var phase := 0.0

# behaviour state (owned by PedestrianManager)
var mode := "idle"            # idle, walk, sit, bend, wave, startled, cross
var path: PackedVector3Array
var path_i := 0
var path_dir := 1
var speed := 1.3
var spot: Dictionary = {}
var startle_t := 0.0
var dodge := Vector3.ZERO
var timer := 0.0
var blocker = null

func pose(delta: float, moving_speed: float) -> void:
	phase += delta * (moving_speed * 4.2 if moving_speed > 0.05 else 1.4)
	var s := sin(phase)
	match mode:
		"walk", "cross":
			var amp := clampf(moving_speed / 1.4, 0.3, 1.2) * 0.5
			legs[0].rotation.x = s * amp
			legs[1].rotation.x = -s * amp
			arms[0].rotation.x = -s * amp * 0.8
			arms[1].rotation.x = s * amp * 0.8
			arms[0].rotation.z = 0.0
			arms[1].rotation.z = 0.0
			hips.position.y = 0.92 + absf(cos(phase)) * 0.03
			hips.rotation.x = 0.0
		"sit":
			hips.position.y = 0.5
			hips.rotation.x = 0.0
			legs[0].rotation.x = -PI * 0.5
			legs[1].rotation.x = -PI * 0.5
			arms[0].rotation.x = -0.5 + s * 0.05
			arms[1].rotation.x = -0.35
			head.rotation.y = sin(phase * 0.3) * 0.4
		"bend":
			# planting / weeding rice
			hips.position.y = 0.86
			hips.rotation.x = -1.0
			legs[0].rotation.x = 1.0 - 0.1
			legs[1].rotation.x = 1.0 + 0.1
			arms[0].rotation.x = -0.4 + s * 0.35
			arms[1].rotation.x = -0.4 - s * 0.35
		"wave":
			# directing traffic / calling customers
			hips.position.y = 0.92
			hips.rotation.x = 0.0
			legs[0].rotation.x = 0.0
			legs[1].rotation.x = 0.0
			arms[1].rotation.x = 0.0
			arms[1].rotation.z = -1.3 + s * 0.6
			arms[0].rotation.x = 0.1
		"startled":
			hips.position.y = 0.92
			arms[0].rotation.z = 0.9
			arms[1].rotation.z = -0.9
			arms[0].rotation.x = -0.6
			arms[1].rotation.x = -0.6
			legs[0].rotation.x = 0.25
			legs[1].rotation.x = -0.15
		_:
			# idle: subtle breathing / weight shift, looking around
			hips.position.y = 0.92 + s * 0.005
			hips.rotation.x = 0.0
			legs[0].rotation.x = 0.0
			legs[1].rotation.x = 0.0
			arms[0].rotation.x = sin(phase * 0.7) * 0.06
			arms[1].rotation.x = -sin(phase * 0.7) * 0.06
			arms[0].rotation.z = 0.06
			arms[1].rotation.z = -0.06
			head.rotation.y = sin(phase * 0.25) * 0.5
