class_name CameraRig
extends Node3D
## Chase (adjustable distance), cockpit (first-person, RHD) and cinematic
## (roadside fly-by shots) cameras. C / camera button cycles modes.

enum Mode { CHASE, CHASE_FAR, COCKPIT, HOOD, CINEMATIC }
const MODE_KEYS := ["CAM_CHASE", "CAM_FAR", "CAM_COCKPIT", "CAM_HOOD", "CAM_CINEMATIC"]

var target: PlayerVehicle
var camera: Camera3D
var mode: int = Mode.CHASE
var _yaw := 0.0
var _pos := Vector3.ZERO
var _cine_pos := Vector3.ZERO
var _cine_timer := 0.0
var _look_offset := 0.0          # touch/mouse orbit offset
var _shake := 0.0
var _rng := RandomNumberGenerator.new()
var _cut := false                # camera jumped: skip interpolation once
var _fov := 68.0                 # landscape fov; Settings.apply_fov adapts it to portrait

func _ready() -> void:
	camera = Camera3D.new()
	Settings.apply_fov(camera, _fov)
	camera.near = 0.08
	camera.far = 2600.0
	add_child(camera)
	camera.current = true
	_rng.randomize()

func attach(v: PlayerVehicle) -> void:
	target = v
	if v.crashed.is_connected(_on_crash) == false:
		v.crashed.connect(_on_crash)
	_yaw = v.global_rotation.y
	_pos = _chase_point(1.0)
	camera.global_position = _pos
	camera.reset_physics_interpolation()

func _on_crash(intensity: float) -> void:
	_shake = clampf(intensity * 0.05, 0.0, 0.6)

func cycle() -> void:
	set_mode((mode + 1) % Mode.size())

func set_mode(m: int) -> void:
	mode = m
	if mode == Mode.CINEMATIC:
		_new_cine_shot()
	_cut = true
	if target and target.visual:
		# hide the steering wheel/interior detail in exterior views is unnecessary;
		# but hide body in cockpit? Body stays visible (pillars, dash) for immersion.
		pass
	EventBus.camera_mode_changed.emit(MODE_KEYS[mode])

func mode_key() -> String:
	return MODE_KEYS[mode]

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_cycle"):
		cycle()
		get_viewport().set_input_as_handled()

func _chase_point(dist_mult: float) -> Vector3:
	var d := target.data
	var dist := (d.length * 0.9 + 3.2) * Settings.camera_distance * dist_mult
	if Settings.portrait:
		dist *= 1.15     # narrower horizontal view: step back a little
	var height := d.height * 0.75 + 1.0 + dist * 0.12
	var back := Vector3(sin(_yaw + _look_offset), 0, cos(_yaw + _look_offset))
	return target.global_position + back * dist + Vector3.UP * height

func _physics_process(delta: float) -> void:
	var _pt := Prof.now()
	_physics_process_body(delta)
	Prof.add("camera", _pt)

func _physics_process_body(delta: float) -> void:
	if target == null or not is_instance_valid(target):
		return
	_update_view(delta)
	Settings.apply_fov(camera, _fov)
	if _cut:
		_cut = false
		camera.reset_physics_interpolation()

func _update_view(delta: float) -> void:
	var vel := target.linear_velocity
	var spd := vel.length()
	var fwd := -target.global_transform.basis.z
	var car_yaw := atan2(-fwd.x, -fwd.z)
	# chase yaw follows velocity direction when moving forward, body when slow
	var desired := car_yaw
	if spd > 3.0 and target.speed_ms > 0.0:
		var vy := atan2(-vel.x, -vel.z)
		desired = lerp_angle(car_yaw, vy, 0.35)
	elif target.speed_ms < -1.0:
		desired = car_yaw
	_yaw = lerp_angle(_yaw, desired, 1.0 - exp(-delta * 4.0))
	_look_offset = lerpf(_look_offset, 0.0, 1.0 - exp(-delta * 1.5))
	var shake := Vector3.ZERO
	if _shake > 0.0:
		shake = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * _shake * 0.25
		_shake = maxf(0.0, _shake - delta * 1.5)
	_update_lamp_layers()
	match mode:
		Mode.CHASE, Mode.CHASE_FAR:
			var mult := 1.0 if mode == Mode.CHASE else 1.6
			var want := _chase_point(mult)
			# keep the camera above terrain
			if WorldEnv.terrain:
				var gh: float = WorldEnv.terrain.height(want.x, want.z) + 0.8
				want.y = maxf(want.y, gh)
			if _pos.distance_to(want) > 40.0:
				# car was reset / teleported: cut instead of flying across the map
				_pos = want
				_cut = true
			_pos = _pos.lerp(want, 1.0 - exp(-delta * 9.0))
			camera.global_position = _pos + shake
			var look := target.global_position + Vector3.UP * (target.data.height * 0.55 + 0.4) + fwd * 2.0
			camera.look_at(look, Vector3.UP)
			_fov = lerpf(_fov, 66.0 + clampf(spd * 0.35, 0.0, 16.0), 1.0 - exp(-delta * 2.0))
			camera.near = 0.1
		Mode.COCKPIT:
			var eye: Node3D = target.visual.cockpit_eye
			var xf := eye.global_transform
			camera.global_transform = xf
			camera.rotate_object_local(Vector3.UP, _look_offset)
			camera.global_position += shake * 0.3
			_fov = lerpf(_fov, 72.0 + clampf(spd * 0.15, 0.0, 8.0), 1.0 - exp(-delta * 2.0))
			camera.near = 0.03
		Mode.HOOD:
			var xf := target.global_transform
			camera.global_transform = xf.translated_local(Vector3(0, target.data.height * 0.82, -target.data.length * 0.12))
			_fov = 72.0
			camera.near = 0.05
		Mode.CINEMATIC:
			_cine_timer -= delta
			var dist := _cine_pos.distance_to(target.global_position)
			if _cine_timer <= 0.0 or dist > 70.0:
				_new_cine_shot()
			camera.global_position = _cine_pos
			camera.look_at(target.global_position + Vector3.UP * 0.8, Vector3.UP)
			_fov = clampf(lerpf(58.0, 22.0, dist / 60.0), 22.0, 60.0)
			camera.near = 0.1

func _new_cine_shot() -> void:
	_cine_timer = _rng.randf_range(5.0, 9.0)
	var vel := target.linear_velocity
	var ahead := vel * _rng.randf_range(1.8, 3.2)
	if vel.length() < 3.0:
		ahead = -target.global_transform.basis.z * 12.0
	var side := Vector3(-ahead.z, 0, ahead.x).normalized() * _rng.randf_range(6.0, 14.0) * (1.0 if _rng.randf() < 0.5 else -1.0)
	var p := target.global_position + ahead + side
	var h := 1.2 + _rng.randf() * 4.0
	if WorldEnv.terrain:
		p.y = WorldEnv.terrain.height(p.x, p.z) + h
	else:
		p.y += h
	_cine_pos = p
	_cut = true

## Touch/mouse drag look-around (radians offset, recentres automatically).
func add_look(delta_yaw: float) -> void:
	_look_offset = clampf(_look_offset + delta_yaw, -PI, PI)


## In-car views hide the player's own lamp meshes (they poke above the bonnet).
## Only the player's lamps move to LAMP_LAYER, so traffic lamps stay visible.
func _update_lamp_layers() -> void:
	var inside := mode == Mode.COCKPIT or mode == Mode.HOOD
	camera.cull_mask = (0xFFFFF & ~CarFactory.LAMP_LAYER) if inside else 0xFFFFF
	if target.visual == null:
		return
	for k in target.visual.lamps:
		var mi: MeshInstance3D = target.visual.lamps[k]
		if mi.layers != CarFactory.LAMP_LAYER:
			mi.layers = CarFactory.LAMP_LAYER
