class_name PlayerVehicle
extends RigidBody3D
## Arcade raycast-suspension car shared by every drivable vehicle.
## Behaviour differences come from VehicleData (mass, torque curve, gearing,
## grip, drive layout, suspension) and from the player's upgrades.

signal crashed(intensity: float)
signal gear_changed(gear: int)

const GRAVITY := 9.81
const REVERSE_MAX_KMH := 28.0

var data: VehicleData
var custom: Dictionary = {}
var visual: CarVisual
var audio: Node

# --- tuned parameters (derived from data + upgrades)
var _k_spring := 30000.0
var _c_damp := 2800.0
var _rest_len := 0.18
var _mount_y := 0.5
var _wheel_pos: Array[Vector3] = []
var _final_drive := 4.0
var _torque_mult := 1.0
var _accel_mult := 1.0
var _grip_mult := 1.0
var _brake_mult := 1.0
var _drag_coef := 0.4
var _top_speed := 42.0
var _driven: Array[bool] = [true, true, false, false]

# --- inputs (0..1, steer -1..1)
var throttle := 0.0
var brake_input := 0.0
var steer_input := 0.0
var handbrake := false
var controls_enabled := true
var speed_cap_kmh := -1.0          # challenges / events can cap speed

# --- state
var gear := 1
var rpm := 900.0
var speed_ms := 0.0                # signed forward speed
var steer_angle := 0.0
var wheel_spin := 0.0
var contacts: Array[bool] = [false, false, false, false]
var compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var slip_amount := 0.0             # 0..1 tyre squeal intensity
var is_drifting := false
var on_road := true
var surface_grip := 1.0
var traction_multiplier := 1.0     # set by WeatherManager (rain / flood)
var water_drag := 0.0
var headlight_mode := 0            # 0 auto, 1 on, 2 off
var headlights_on := false
var indicator := 0                 # -1 left, 1 right, 2 hazards
var _ind_yaw_start := 0.0
var _blink_t := 0.0
var _shift_timer := 0.0
var _prev_vel := Vector3.ZERO
var _flip_timer := 0.0
var _spot_l: SpotLight3D
var _spot_r: SpotLight3D
var _prev_pos := Vector3.ZERO
var _wheel_visual_y: Array = [0.0, 0.0, 0.0, 0.0]
var _ray_query := PhysicsRayQueryParameters3D.new()

func setup(vdata: VehicleData, vcustom: Dictionary) -> void:
	data = vdata
	custom = vcustom.duplicate(true)
	mass = data.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, data.ground_clearance + 0.32, 0.05)
	continuous_cd = true
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.6
	collision_layer = 2          # vehicles
	collision_mask = 1 | 2 | 4   # world, vehicles, props
	var pm := PhysicsMaterial.new()
	pm.friction = 0.35
	pm.bounce = 0.05
	physics_material_override = pm
	_build_visual()
	_build_collision()
	_derive_tuning()
	_build_lights()
	_ray_query.exclude = [get_rid()]
	_ray_query.collision_mask = 1
	_prev_pos = global_position if is_inside_tree() else Vector3.ZERO

func _build_visual() -> void:
	if visual:
		visual.queue_free()
	visual = CarFactory.build(data, custom, 0)
	add_child(visual)

func rebuild_visual(new_custom: Dictionary) -> void:
	custom = new_custom.duplicate(true)
	_build_visual()
	_derive_tuning()

func _build_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			c.queue_free()
	var low := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	var low_h := data.belt_height - data.ground_clearance - 0.08
	bs.size = Vector3(data.width - 0.04, low_h, data.length - 0.1)
	low.shape = bs
	low.position = Vector3(0, data.ground_clearance + 0.1 + low_h * 0.5, 0)
	add_child(low)
	var cab := CollisionShape3D.new()
	var cs := BoxShape3D.new()
	var cab_len := data.length - data.hood_length - data.roof_end - data.trunk_length - 0.2
	cs.size = Vector3(data.width * 0.78, data.height - data.belt_height, maxf(cab_len, 1.0))
	cab.shape = cs
	cab.position = Vector3(0, data.belt_height + cs.size.y * 0.5 - 0.02, -data.length * 0.5 + data.hood_length + 0.1 + cs.size.z * 0.5)
	add_child(cab)

func _derive_tuning() -> void:
	var up: Dictionary = custom.get("upgrades", {})
	var lv_engine: int = up.get("engine", 0)
	var lv_accel: int = up.get("accel", 0)
	var lv_hand: int = up.get("handling", 0)
	var lv_brake: int = up.get("brakes", 0)
	_torque_mult = 1.0 + 0.12 * lv_engine
	_accel_mult = 1.0 + 0.09 * lv_accel
	_grip_mult = data.grip * (1.0 + 0.07 * lv_hand)
	_brake_mult = data.brake_force * (1.0 + 0.15 * lv_brake)
	_top_speed = data.top_speed_kmh / 3.6 * (1.0 + 0.035 * lv_engine + 0.015 * lv_accel)
	var ride := float(custom.get("ride_height", 0.0))     # -1 lowered .. +1 raised
	_k_spring = data.suspension_stiffness * 1000.0 * (1.0 + 0.08 * lv_hand) * (1.0 + maxf(-ride, 0.0) * 0.25)
	_c_damp = data.suspension_damping * 1000.0 * (1.0 + 0.06 * lv_hand)
	_rest_len = data.suspension_travel
	var static_comp := data.mass * GRAVITY / (4.0 * _k_spring)
	_mount_y = data.wheel_radius + _rest_len - static_comp + ride * 0.05
	var ax = CarFactory.axle_z(data)
	var tx := data.track * 0.5
	_wheel_pos = [Vector3(-tx, _mount_y, ax.x), Vector3(tx, _mount_y, ax.x), Vector3(-tx, _mount_y, ax.y), Vector3(tx, _mount_y, ax.y)]
	match data.drive:
		"fwd": _driven = [true, true, false, false]
		"rwd": _driven = [false, false, true, true]
		_: _driven = [true, true, true, true]
	# Gearing: top gear reaches the top speed near redline.
	var wheel_circ := TAU * data.wheel_radius
	var overall_top := (data.max_rpm * 0.96 / 60.0 * wheel_circ) / _top_speed
	_final_drive = overall_top / data.gear_ratios[data.gear_ratios.size() - 1]
	# Aero drag balances the available top-gear force at top speed.
	var top_force := _engine_torque(data.max_rpm * 0.96) * _torque_mult * overall_top * 0.85 / data.wheel_radius
	_drag_coef = top_force * 0.97 / (_top_speed * _top_speed)

func _build_lights() -> void:
	for i in 2:
		var s := SpotLight3D.new()
		s.spot_range = 70.0
		s.spot_angle = 36.0
		s.spot_attenuation = 0.6
		s.light_energy = 8.0
		s.light_color = Color(1.0, 0.96, 0.86)
		s.shadow_enabled = false
		s.position = Vector3((i * 2 - 1) * (data.width * 0.5 - 0.2), data.nose_height - 0.08, -data.length * 0.5 - 0.1)
		s.rotation.x = deg_to_rad(-5.0)
		s.visible = false
		add_child(s)
		if i == 0: _spot_l = s
		else: _spot_r = s

func _engine_torque(r: float) -> float:
	var x := r / data.max_rpm
	var t := 1.0 - pow((x - 0.62) / 0.62, 2.0) * 0.5
	return data.engine_torque * clampf(t, 0.45, 1.0)

# ------------------------------------------------------------------ input
func _read_input(delta: float) -> void:
	if not controls_enabled:
		throttle = 0.0
		brake_input = 1.0 if absf(speed_ms) > 0.5 else 0.0
		steer_input = move_toward(steer_input, 0.0, delta * 4.0)
		handbrake = false
		return
	var acc := Input.get_action_strength("accelerate")
	var brk := Input.get_action_strength("brake")
	var target := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	target *= Settings.steering_sensitivity
	target = clampf(target, -1.0, 1.0)
	var rate := 2.6 if absf(target) > absf(steer_input) else 4.5
	steer_input = move_toward(steer_input, target, delta * rate)
	handbrake = Input.is_action_pressed("handbrake")
	# Automatic reverse: holding brake while (nearly) stopped engages R.
	if gear == -1:
		throttle = brk
		brake_input = acc
		if acc > 0.1 and speed_ms > -0.5:
			_set_gear(1)
	else:
		throttle = acc
		brake_input = brk
		if brk > 0.1 and acc < 0.1 and speed_ms < 0.6:
			_set_gear(-1)
	if Input.is_action_just_pressed("indicator_left"):
		set_indicator(-1 if indicator != -1 else 0)
	if Input.is_action_just_pressed("indicator_right"):
		set_indicator(1 if indicator != 1 else 0)
	if Input.is_action_just_pressed("hazards"):
		set_indicator(2 if indicator != 2 else 0)
	if Input.is_action_just_pressed("headlights"):
		headlight_mode = (headlight_mode + 1) % 3
		EventBus.notify.emit(["Lights: auto", "Lights: on", "Lights: off"][headlight_mode], "info")
	if Input.is_action_just_pressed("reset_vehicle"):
		reset_to_road()

func set_indicator(v: int) -> void:
	indicator = v
	_ind_yaw_start = global_rotation.y
	_blink_t = 0.0

func _set_gear(g: int) -> void:
	if g != gear:
		gear = g
		_shift_timer = 0.22 if g > 1 else 0.0
		gear_changed.emit(gear)

# ------------------------------------------------------------------ physics
func _physics_process(delta: float) -> void:
	var _pt := Prof.now()
	_physics_process_body(delta)
	Prof.add("player_phys", _pt)

func _physics_process_body(delta: float) -> void:
	if data == null:
		return
	_read_input(delta)
	var xf := global_transform
	var fwd := -xf.basis.z
	var right := xf.basis.x
	var up := xf.basis.y
	speed_ms = linear_velocity.dot(fwd)
	var speed_abs := absf(speed_ms)
	var kmh := speed_abs * 3.6

	# Steering: less lock at speed, plus gentle counter-steer assist.
	var max_steer := deg_to_rad(data.steer_angle) * lerpf(1.0, 0.28, clampf(speed_abs / 38.0, 0.0, 1.0))
	var target_steer := steer_input * max_steer
	var lat_v := linear_velocity.dot(right)
	if speed_abs > 6.0 and not handbrake:
		var slide := atan2(lat_v, speed_abs)
		target_steer += clampf(slide * 0.45, -0.25, 0.25) * (1.0 - absf(steer_input) * 0.5)
	steer_angle = move_toward(steer_angle, target_steer, delta * 3.2)

	# Engine & gearbox
	_shift_timer = maxf(0.0, _shift_timer - delta)
	var ratio := 0.0
	if gear > 0:
		ratio = data.gear_ratios[gear - 1] * _final_drive
	elif gear == -1:
		ratio = 3.4 * _final_drive
	var wheel_rps := speed_abs / (TAU * data.wheel_radius)
	var target_rpm := wheel_rps * 60.0 * absf(ratio)
	var clutch_rpm := data.idle_rpm + throttle * data.max_rpm * 0.42
	if gear == 1 or gear == -1:
		target_rpm = maxf(target_rpm, clutch_rpm * clampf(1.0 - speed_abs / 9.0, 0.0, 1.0) + data.idle_rpm)
	target_rpm = clampf(target_rpm, data.idle_rpm, data.max_rpm * 1.02)
	rpm = lerpf(rpm, target_rpm, clampf(delta * 12.0, 0.0, 1.0))
	if gear > 0 and _shift_timer <= 0.0:
		if rpm > data.max_rpm * 0.9 and gear < data.gear_ratios.size() and throttle > 0.2:
			_set_gear(gear + 1)
		elif gear > 1 and rpm < data.max_rpm * (0.38 if throttle > 0.6 else 0.3):
			_set_gear(gear - 1)
	var drive_force := 0.0
	var thr := throttle
	if _shift_timer > 0.0:
		thr *= 0.15
	var limit_kmh := _top_speed * 3.6 * 1.03
	if speed_cap_kmh > 0.0:
		limit_kmh = minf(limit_kmh, speed_cap_kmh)
	if gear == -1:
		limit_kmh = REVERSE_MAX_KMH
	if kmh > limit_kmh:
		thr = 0.0
	if gear != 0:
		var dir := 1.0 if gear > 0 else -1.0
		drive_force = _engine_torque(rpm) * _torque_mult * absf(ratio) * 0.85 / data.wheel_radius * thr * dir
		if gear > 0 and gear <= 2:
			drive_force *= _accel_mult
	var n_driven := 0
	for b in _driven:
		if b: n_driven += 1

	# Wheels
	var space := get_world_3d().direct_space_state
	var com := xf * center_of_mass
	var total_slip := 0.0
	var grounded := 0
	var road_hits := 0
	var weather_grip := traction_multiplier
	for i in 4:
		var mount := xf * _wheel_pos[i]
		var ray_len := _rest_len + data.wheel_radius + 0.15
		_ray_query.from = mount
		_ray_query.to = mount - up * ray_len
		var hit := space.intersect_ray(_ray_query)
		if hit.is_empty():
			contacts[i] = false
			compression[i] = 0.0
			_wheel_visual_y[i] = _wheel_pos[i].y - _rest_len
			continue
		var dist: float = (hit.position as Vector3).distance_to(mount)
		var wheel_travel := dist - data.wheel_radius
		var comp := _rest_len - wheel_travel
		if comp < -0.02:
			contacts[i] = false
			compression[i] = 0.0
			_wheel_visual_y[i] = _wheel_pos[i].y - _rest_len
			continue
		contacts[i] = true
		grounded += 1
		var collider = hit.collider
		var surf := "asphalt"
		if collider and collider.has_meta("surface"):
			surf = collider.get_meta("surface")
		var sgrip := 1.0
		match surf:
			"asphalt": road_hits += 1
			"grass": sgrip = 0.72
			"dirt": sgrip = 0.8
			"mud": sgrip = 0.55
		comp = clampf(comp, 0.0, _rest_len + 0.05)
		var comp_vel := (comp - compression[i]) / delta
		compression[i] = comp
		_wheel_visual_y[i] = _wheel_pos[i].y - wheel_travel
		var n: Vector3 = hit.normal
		var spring := _k_spring * comp + _c_damp * comp_vel
		# Bump stop
		if comp > _rest_len * 0.92:
			spring += (comp - _rest_len * 0.92) * _k_spring * 6.0
		spring = maxf(spring, 0.0)
		var contact: Vector3 = hit.position
		apply_force(n * spring, contact - xf.origin)

		# Tyre frame
		var steer := steer_angle if i < 2 else 0.0
		var wf := (fwd.rotated(up, -steer))
		wf = (wf - n * wf.dot(n)).normalized()
		var ws := n.cross(wf).normalized() * -1.0    # points to the car's right
		var pv := linear_velocity + angular_velocity.cross(contact - com)
		var v_long := pv.dot(wf)
		var v_lat := pv.dot(ws)
		var load := maxf(spring, mass * GRAVITY * 0.1)
		var mu := 1.05 * _grip_mult * sgrip * weather_grip
		var is_rear := i >= 2
		var lat_grip := mu
		if is_rear:
			if handbrake:
				lat_grip *= lerpf(0.42, 0.3, data.drift_tendency)
			elif is_drifting:
				lat_grip *= lerpf(0.9, 0.75, data.drift_tendency)
		# Lateral force from slip angle (saturating), damped at low speed.
		var f_lat := 0.0
		var spd := maxf(absf(v_long), 0.1)
		var slip_angle := atan2(v_lat, spd)
		var peak := clampf(slip_angle / 0.14, -1.0, 1.0)
		f_lat = -peak * load * lat_grip
		if absf(v_long) < 3.0:
			var low := -v_lat * mass * 0.25 / maxf(delta, 0.001) * 0.35
			f_lat = lerpf(low, f_lat, absf(v_long) / 3.0)
			f_lat = clampf(f_lat, -load * lat_grip, load * lat_grip)
		# Longitudinal: drive, brakes, rolling resistance.
		var f_long := 0.0
		if _driven[i] and n_driven > 0:
			f_long += drive_force / n_driven
		var brake_strength := brake_input * 9000.0 * _brake_mult * (0.62 if i < 2 else 0.38) * mass / 1200.0
		if handbrake and is_rear:
			brake_strength = maxf(brake_strength, 3500.0 * mass / 1200.0)
		if brake_strength > 0.0:
			var stop_force := absf(v_long) * mass * 0.25 / maxf(delta, 0.001)
			f_long -= signf(v_long) * minf(brake_strength, stop_force)
		# Rolling resistance (~1.3 % of load), smoothed to zero at standstill.
		f_long -= clampf(v_long * 4.0, -1.0, 1.0) * load * (0.013 if sgrip > 0.9 else 0.035) + v_long * 1.5
		if throttle < 0.05 and gear > 0:
			f_long -= signf(v_long) * minf(absf(v_long) * 60.0, 400.0) * 0.5   # engine braking
		# Friction circle
		var max_f := load * mu * 1.1
		var total := Vector2(f_long, f_lat)
		if total.length() > max_f:
			var over := total.length() / max_f
			total = total / over
			total_slip += clampf((over - 1.0) * 1.5, 0.0, 1.0)
		total_slip += clampf(absf(slip_angle) * 3.0 - 0.45, 0.0, 1.0) * clampf(absf(v_long) / 8.0, 0.0, 1.0)
		apply_force(wf * total.x + ws * total.y, contact - xf.origin)

	on_road = road_hits >= 2
	slip_amount = lerpf(slip_amount, clampf(total_slip / 2.0, 0.0, 1.0), clampf(delta * 8.0, 0.0, 1.0))
	var rear_slide := absf(atan2(lat_v, maxf(speed_abs, 0.5)))
	is_drifting = grounded >= 3 and speed_abs > 8.0 and rear_slide > 0.18
	if is_drifting:
		# Drift assist: limit spin-out by damping yaw beyond a comfortable angle.
		var yaw_rate := angular_velocity.dot(up)
		if rear_slide > 0.6:
			apply_torque(-up * yaw_rate * mass * 0.8)

	# Aero drag, downforce, water
	var v2 := linear_velocity.length_squared()
	if v2 > 0.01:
		apply_central_force(-linear_velocity.normalized() * v2 * (_drag_coef + water_drag))
	if grounded > 0:
		apply_central_force(-up * v2 * 0.9)
	else:
		# Air control: keep the car level-ish so jumps land on the wheels.
		var tilt := up.cross(Vector3.UP)
		apply_torque(tilt * mass * 6.0 - angular_velocity * mass * 0.4)

	# Visual wheel spin
	wheel_spin += speed_ms / data.wheel_radius * delta
	if visual:
		visual.animate_wheels(steer_angle, wheel_spin, _wheel_visual_y)

	# Crash detection (sudden velocity change)
	var dv := (linear_velocity - _prev_vel).length()
	if dv > 4.0 and get_contact_count() > 0:
		crashed.emit(clampf(dv / 15.0, 0.0, 1.0))
	_prev_vel = linear_velocity

	# Upside-down recovery
	if up.y < 0.25 and speed_abs < 2.0:
		_flip_timer += delta
		if _flip_timer > 2.5:
			reset_to_road()
	else:
		_flip_timer = 0.0

	# Distance for progression
	var moved := global_position.distance_to(_prev_pos)
	if moved < 5.0 and grounded > 0:
		GameState.add_distance(moved)
	_prev_pos = global_position

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("player", _pt)

func _process_body(delta: float) -> void:
	if data == null or visual == null:
		return
	# Indicators auto-cancel after completing a turn.
	_blink_t += delta
	var blink_on := fmod(_blink_t, 0.72) < 0.38
	if indicator == -1 or indicator == 1:
		var turned := absf(wrapf(global_rotation.y - _ind_yaw_start, -PI, PI))
		if turned > 1.1 and absf(steer_input) < 0.15:
			indicator = 0
	var il := blink_on and (indicator == -1 or indicator == 2)
	var ir := blink_on and (indicator == 1 or indicator == 2)
	var night := WorldEnv.night_factor if WorldEnv.active else 0.0
	var want_lights := night > 0.3 or WorldEnv.visibility < 0.55
	headlights_on = (headlight_mode == 1) or (headlight_mode == 0 and want_lights)
	visual.set_lamp_state(headlights_on, brake_input > 0.1 and absf(speed_ms) > 0.2 or (speed_ms > -0.1 and absf(speed_ms) < 0.3 and throttle < 0.05), gear == -1, il, ir)
	if _spot_l:
		_spot_l.visible = headlights_on
		_spot_r.visible = headlights_on

func speed_kmh() -> float:
	return absf(speed_ms) * 3.6

func gear_label() -> String:
	if gear == -1:
		return "R"
	if gear == 0:
		return "N"
	if absf(speed_ms) < 0.3 and throttle < 0.05:
		return "D"
	return str(gear)

## Place the car upright on the nearest road lane (also used after spawning).
func reset_to_road() -> void:
	var world = WorldEnv.road_network
	var pos := global_position
	var yaw := global_rotation.y
	if world:
		var hit: Dictionary = world.nearest_lane_pose(pos)
		if not hit.is_empty():
			pos = hit.position
			yaw = hit.yaw
	teleport(pos + Vector3.UP * 0.6, yaw)

func teleport(pos: Vector3, yaw: float) -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	_prev_pos = pos
	_prev_vel = Vector3.ZERO
	rpm = data.idle_rpm
	_set_gear(1)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	# a jump, not motion: don't let physics interpolation streak across it
	reset_physics_interpolation()
