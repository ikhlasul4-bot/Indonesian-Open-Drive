class_name ShowroomStage
extends Node3D
## Small 3D set used by the main menu and the garage: a covered Indonesian
## workshop bay (tiled floor, rolling shutter, warm lamps) with a turntable
## and an orbiting camera. Displays a CarVisual built by CarFactory.

var camera: Camera3D
var turntable: Node3D
var car: CarVisual
var auto_rotate := true
var orbit_yaw := 0.6
var orbit_pitch := 0.18
var orbit_dist := 6.5
var _drag := false
var focus_height := 0.7
## Portrait only: how far up the car is moved on screen, as a fraction of half
## the screen height, to clear the UI below it.
var portrait_lift := 0.0

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.075, 0.085)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.55, 0.6)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = not Settings.is_constrained_device()
	env.glow_intensity = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-50, 35, 0)
	key.light_energy = 1.1
	key.light_color = Color(1.0, 0.95, 0.88)
	key.shadow_enabled = true
	add_child(key)
	for i in 3:
		var o := OmniLight3D.new()
		o.position = Vector3(-4.0 + i * 4.0, 4.2, -1.5 + (i % 2) * 2.5)
		o.omni_range = 9.0
		o.light_energy = 0.9
		o.light_color = Color(1.0, 0.86, 0.66)
		add_child(o)
	_build_set()
	turntable = Node3D.new()
	add_child(turntable)
	camera = Camera3D.new()
	add_child(camera)
	_fit_screen()
	Settings.screen_changed.connect(_fit_screen)
	camera.current = true

func _fit_screen() -> void:
	Settings.apply_fov(camera, 45.0, 1.25)

func _build_set() -> void:
	var k := MeshKit.new()
	# Floor tiles (checker of two warm greys), raised turntable disc
	# (wide enough that a tall portrait view never sees past the floor)
	for x in range(-14, 14):
		for z in range(-8, 16):
			var c := Color(0.36, 0.35, 0.33) if (x + z) % 2 == 0 else Color(0.31, 0.3, 0.29)
			k.add_quad_n(Vector3(x, 0, z), Vector3(x + 1, 0, z), Vector3(x + 1, 0, z + 1), Vector3(x, 0, z + 1), Vector3.UP, c)
	k.add_cylinder(Transform3D(Basis(), Vector3(0, 0.04, 0)), 3.1, 3.1, 0.08, 48, Color(0.18, 0.18, 0.2))
	# Back wall with rolling shutter and a sign band
	k.add_box(Transform3D(Basis(), Vector3(0, 2.6, -6.2)), Vector3(16, 5.2, 0.3), Color(0.82, 0.8, 0.72), Vector2.ZERO, false)
	for i in 14:
		k.add_box(Transform3D(Basis(), Vector3(0, 0.25 + i * 0.27, -6.0)), Vector3(5.6, 0.2, 0.08), Color(0.55, 0.57, 0.6))
	k.add_box(Transform3D(Basis(), Vector3(0, 4.4, -6.0)), Vector3(7.0, 0.7, 0.12), Color(0.12, 0.35, 0.62))
	# Side walls, tool shelves, tyre stacks
	k.add_box(Transform3D(Basis(), Vector3(-8.0, 2.6, -1.0)), Vector3(0.3, 5.2, 10.5), Color(0.75, 0.73, 0.66), Vector2.ZERO, false)
	k.add_box(Transform3D(Basis(), Vector3(8.0, 2.6, -1.0)), Vector3(0.3, 5.2, 10.5), Color(0.75, 0.73, 0.66), Vector2.ZERO, false)
	for i in 4:
		k.add_cylinder(Transform3D(Basis(), Vector3(-6.6, 0.14 + i * 0.27, -4.8)), 0.38, 0.38, 0.25, 16, Color(0.08, 0.08, 0.09))
		k.add_cylinder(Transform3D(Basis(), Vector3(-5.8, 0.14 + i * 0.27, -5.0)), 0.36, 0.36, 0.25, 16, Color(0.08, 0.08, 0.09))
	for i in 3:
		k.add_box(Transform3D(Basis(), Vector3(6.2, 0.6 + i * 0.75, -5.5)), Vector3(2.4, 0.06, 0.8), Color(0.3, 0.32, 0.36))
		for j in 4:
			k.add_box(Transform3D(Basis(), Vector3(5.4 + j * 0.5, 0.78 + i * 0.75, -5.5)), Vector3(0.3, 0.3, 0.4),
				[Color(0.8, 0.2, 0.15), Color(0.2, 0.4, 0.75), Color(0.85, 0.7, 0.2), Color(0.3, 0.6, 0.3)][(i + j) % 4])
	# Ceiling lamps
	for i in 3:
		k.add_box(Transform3D(Basis(), Vector3(-4.0 + i * 4.0, 4.9, -1.0)), Vector3(1.6, 0.08, 0.25), Color(1, 0.95, 0.85))
	var mesh := k.commit(null, Mats.vertex_color(0.75, 0.0))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	add_child(mi)
	var sign := Label3D.new()
	sign.text = "BENGKEL & SHOWROOM NUSA"
	sign.font_size = 64
	sign.pixel_size = 0.006
	sign.position = Vector3(0, 4.4, -5.92)
	sign.modulate = Color(1, 0.95, 0.8)
	sign.outline_size = 0
	add_child(sign)

func show_car(data: VehicleData, custom: Dictionary) -> void:
	if car:
		car.queue_free()
		car = null
	car = CarFactory.build(data, custom, 0)
	turntable.add_child(car)
	car.position = Vector3(0, 0.08 + float(custom.get("ride_height", 0.0)) * 0.0, 0)
	# Wheels resting on the floor: CarVisual pivots are placed at rest height.
	orbit_dist = data.length * 1.15 + 1.8
	focus_height = data.height * 0.45
	var night := false
	car.set_lamp_state(true, false, false, false, false)
	if night:
		pass

func _process(delta: float) -> void:
	if auto_rotate and not _drag:
		orbit_yaw += delta * 0.18
	var p := Vector3(sin(orbit_yaw) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_yaw) * cos(orbit_pitch)) * orbit_dist
	camera.position = p + Vector3(0, focus_height, 0)
	camera.look_at(Vector3(0, focus_height, 0), Vector3.UP)
	if Settings.portrait and portrait_lift > 0.0:
		# off-centre lens: the car sits higher in the frame, above the menu,
		# without tilting the view down onto the floor
		var vs := get_viewport().get_visible_rect().size
		var half_w := camera.near * tan(deg_to_rad(camera.fov) * 0.5)
		var half_h := half_w * vs.y / maxf(vs.x, 1.0)
		camera.set_frustum(half_w * 2.0, Vector2(0, -portrait_lift * half_h), camera.near, camera.far)
	elif camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE

## Drag-to-orbit (mouse or one finger) for the garage preview.
func handle_drag(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		return false
	if event is InputEventMouseMotion and _drag:
		orbit_yaw -= event.relative.x * 0.008
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, 0.02, 0.7)
		return true
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_dist = maxf(3.5, orbit_dist - 0.4)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_dist = minf(12.0, orbit_dist + 0.4)
	return false
