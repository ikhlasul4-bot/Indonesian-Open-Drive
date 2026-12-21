class_name Npc
extends Node3D
## One procedural person. Pose/animation is driven by `pose()` from the
## PedestrianManager (walk cycle, idle, sit, bend over paddy, wave, startle).
## The body is a single baked mesh (HumanFactory); joint angles go to its
## shader as instance uniforms, so animation moves no nodes.

var role := "walker"
var body: MeshInstance3D
# Build-time limb pivots (freed after baking; kept for the factory).
var hips: Node3D
var head: Node3D
var arms: Array[Node3D] = []
var legs: Array[Node3D] = []
var phase := 0.0

# joint state (same meaning as the old pivot rotations)
var leg_x := [0.0, 0.0]
var arm_x := [0.0, 0.0]
var arm_z := [0.0, 0.0]
var hips_y := 0.92
var hips_x := 0.0
var head_y := 0.0
var _sent_a := Vector4.INF
var _sent_b := Vector4.INF
var _sent_h := INF

# behaviour state (owned by PedestrianManager)
var mode := "idle"            # idle, walk, sit, bend, wave, startled, cross, return
var path: PackedVector3Array
var path_i := 0
var path_dir := 1
var speed := 1.3
var spot: Dictionary = {}
var startle_t := 0.0
var dodge := Vector3.ZERO     # sideways offset while startled
var spread := Vector3.ZERO    # fixed sideways offset from the walk path
var home := Vector3.INF       # where a spot-bound person returns after dodging
var timer := 0.0
var blocker = null

func pose(delta: float, moving_speed: float) -> void:
	phase += delta * (moving_speed * 4.2 if moving_speed > 0.05 else 1.4)
	var s := sin(phase)
	match mode:
		"walk", "cross", "return":
			var amp := clampf(moving_speed / 1.4, 0.3, 1.2) * 0.5
			leg_x[0] = s * amp
			leg_x[1] = -s * amp
			arm_x[0] = -s * amp * 0.8
			arm_x[1] = s * amp * 0.8
			arm_z[0] = 0.0
			arm_z[1] = 0.0
			hips_y = 0.92 + absf(cos(phase)) * 0.03
			hips_x = 0.0
		"sit":
			hips_y = 0.5
			hips_x = 0.0
			leg_x[0] = -PI * 0.5
			leg_x[1] = -PI * 0.5
			arm_x[0] = -0.5 + s * 0.05
			arm_x[1] = -0.35
			head_y = sin(phase * 0.3) * 0.4
		"bend":
			# planting / weeding rice
			hips_y = 0.86
			hips_x = -1.0
			leg_x[0] = 1.0 - 0.1
			leg_x[1] = 1.0 + 0.1
			arm_x[0] = -0.4 + s * 0.35
			arm_x[1] = -0.4 - s * 0.35
		"wave":
			# directing traffic / calling customers
			hips_y = 0.92
			hips_x = 0.0
			leg_x[0] = 0.0
			leg_x[1] = 0.0
			arm_x[1] = 0.0
			arm_z[1] = -1.3 + s * 0.6
			arm_x[0] = 0.1
		"startled":
			hips_y = 0.92
			arm_z[0] = 0.9
			arm_z[1] = -0.9
			arm_x[0] = -0.6
			arm_x[1] = -0.6
			leg_x[0] = 0.25
			leg_x[1] = -0.15
		_:
			# idle: subtle breathing / weight shift, looking around
			hips_y = 0.92 + s * 0.005
			hips_x = 0.0
			leg_x[0] = 0.0
			leg_x[1] = 0.0
			arm_x[0] = sin(phase * 0.7) * 0.06
			arm_x[1] = -sin(phase * 0.7) * 0.06
			arm_z[0] = 0.06
			arm_z[1] = -0.06
			head_y = sin(phase * 0.25) * 0.5
	apply_pose()

## Sends the joint state to the shader (only what changed).
func apply_pose() -> void:
	if body == null:
		return
	var a := Vector4(leg_x[0], leg_x[1], arm_x[0], arm_x[1])
	var b := Vector4(arm_z[0], arm_z[1], hips_y, hips_x)
	if a != _sent_a:
		_sent_a = a
		body.set_instance_shader_parameter("pose_a", a)
	if b != _sent_b:
		_sent_b = b
		body.set_instance_shader_parameter("pose_b", b)
	if head_y != _sent_h:
		_sent_h = head_y
		body.set_instance_shader_parameter("head_yaw", head_y)
