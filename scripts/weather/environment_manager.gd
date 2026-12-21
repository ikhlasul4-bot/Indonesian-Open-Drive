class_name EnvironmentManager
extends Node
## Continuous day/night cycle: sun & moon, sky colours, ambient light, fog,
## night lighting (street-light pool) and global shader parameters.
## Weather (WeatherManager) feeds cloudiness/fog/rain modifiers in.

signal period_changed(period: String)

const KEYS := [
	# hour, sky_top, sky_horizon, sun_color, sun_energy, ambient, amb_energy, fog_color
	[0.0, Color(0.02, 0.03, 0.07), Color(0.05, 0.07, 0.12), Color(0.55, 0.62, 0.85), 0.14, Color(0.2, 0.24, 0.36), 0.45, Color(0.05, 0.07, 0.11)],
	[4.5, Color(0.03, 0.04, 0.09), Color(0.08, 0.09, 0.15), Color(0.55, 0.62, 0.85), 0.14, Color(0.2, 0.23, 0.34), 0.45, Color(0.08, 0.09, 0.14)],
	[5.6, Color(0.16, 0.22, 0.42), Color(0.85, 0.5, 0.35), Color(1.0, 0.55, 0.3), 0.35, Color(0.42, 0.38, 0.45), 0.39, Color(0.6, 0.48, 0.45)],
	[6.6, Color(0.25, 0.45, 0.78), Color(0.92, 0.75, 0.6), Color(1.0, 0.82, 0.6), 0.9, Color(0.55, 0.58, 0.65), 0.47, Color(0.75, 0.72, 0.7)],
	[9.0, Color(0.2, 0.45, 0.85), Color(0.68, 0.8, 0.92), Color(1.0, 0.95, 0.86), 1.25, Color(0.6, 0.66, 0.75), 0.53, Color(0.72, 0.8, 0.88)],
	[12.0, Color(0.16, 0.42, 0.86), Color(0.66, 0.79, 0.92), Color(1.0, 0.98, 0.93), 1.4, Color(0.62, 0.68, 0.78), 0.56, Color(0.72, 0.8, 0.9)],
	[15.5, Color(0.2, 0.44, 0.82), Color(0.72, 0.8, 0.88), Color(1.0, 0.93, 0.8), 1.25, Color(0.62, 0.64, 0.7), 0.51, Color(0.75, 0.79, 0.84)],
	[17.4, Color(0.25, 0.35, 0.62), Color(0.98, 0.62, 0.35), Color(1.0, 0.62, 0.32), 0.85, Color(0.6, 0.5, 0.48), 0.43, Color(0.85, 0.6, 0.45)],
	[18.3, Color(0.18, 0.18, 0.38), Color(0.9, 0.4, 0.3), Color(1.0, 0.45, 0.25), 0.35, Color(0.45, 0.36, 0.42), 0.35, Color(0.55, 0.36, 0.35)],
	[19.2, Color(0.05, 0.07, 0.17), Color(0.2, 0.17, 0.25), Color(0.55, 0.62, 0.85), 0.08, Color(0.2, 0.22, 0.32), 0.30, Color(0.12, 0.12, 0.18)],
	[24.0, Color(0.02, 0.03, 0.07), Color(0.05, 0.07, 0.12), Color(0.55, 0.62, 0.85), 0.14, Color(0.2, 0.24, 0.36), 0.45, Color(0.05, 0.07, 0.11)],
]

var hour := 8.0
var minutes_per_game_hour := 1.0      # real minutes per in-game hour (24 min day)
var paused := false
var sun: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var weather: WeatherManager
var period := ""
var night_factor := 0.0
var _lamp_pool: Array[OmniLight3D] = []
var _lamp_points: Dictionary = {}     # chunk coord -> PackedVector3Array
var _pool_timer := 0.0
var camera: Camera3D
var flash := 0.0

func setup(world_env: WorldEnvironment, sun_light: DirectionalLight3D, w: WeatherManager) -> void:
	env = world_env.environment
	sun = sun_light
	weather = w
	sky_mat = (env.sky.sky_material as ShaderMaterial)
	hour = GameState.time_of_day
	_build_pool()
	_apply(0.0)

func _build_pool() -> void:
	for l in _lamp_pool:
		l.queue_free()
	_lamp_pool.clear()
	var n := int(Settings.gfx("street_lights"))
	for i in n:
		var o := OmniLight3D.new()
		o.omni_range = 26.0
		o.omni_attenuation = 0.9
		o.light_energy = 0.0
		o.light_color = Color(1.0, 0.82, 0.55)
		o.shadow_enabled = false
		o.visible = false
		add_child(o)
		_lamp_pool.append(o)

func register_lamps(coord: Vector2i, pts: PackedVector3Array) -> void:
	if pts.is_empty():
		_lamp_points.erase(coord)
	else:
		_lamp_points[coord] = pts

func unregister_lamps(coord: Vector2i) -> void:
	_lamp_points.erase(coord)

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("env", _pt)

func _process_body(delta: float) -> void:
	if not paused:
		hour = fposmod(hour + delta / (60.0 * minutes_per_game_hour), 24.0)
	GameState.time_of_day = hour
	_apply(delta)

func period_for(h: float) -> String:
	if h >= 4.5 and h < 6.0: return "early_morning"
	if h >= 6.0 and h < 10.0: return "morning"
	if h >= 10.0 and h < 14.0: return "noon"
	if h >= 14.0 and h < 17.0: return "afternoon"
	if h >= 17.0 and h < 18.6: return "sunset"
	if h >= 18.6 and h < 20.5: return "evening"
	if h >= 20.5: return "night"
	return "late_night"

func _sample(h: float) -> Array:
	for i in KEYS.size() - 1:
		var a: Array = KEYS[i]
		var b: Array = KEYS[i + 1]
		if h >= a[0] and h <= b[0]:
			var t = (h - a[0]) / maxf(b[0] - a[0], 0.001)
			t = t * t * (3.0 - 2.0 * t)
			var out := [h]
			for k in range(1, a.size()):
				if a[k] is Color:
					out.append((a[k] as Color).lerp(b[k], t))
				else:
					out.append(lerpf(a[k], b[k], t))
			return out
	return KEYS[0]

func _apply(delta: float) -> void:
	var k := _sample(hour)
	var p := period_for(hour)
	if p != period:
		period = p
		period_changed.emit(p)
		EventBus.time_period_changed.emit(p)
	# Sun path: rises in the east (+x), sets in the west, high tropical arc.
	var day_t := (hour - 6.0) / 12.0
	var elev := sin(day_t * PI) * deg_to_rad(78.0)
	var azim := lerpf(deg_to_rad(-80.0), deg_to_rad(80.0), clampf(day_t, 0.0, 1.0))
	var sun_up := elev > deg_to_rad(-4.0)
	var dir: Vector3
	if sun_up:
		dir = Vector3(cos(elev) * cos(azim + PI * 0.5), sin(maxf(elev, deg_to_rad(4.0))), cos(elev) * sin(azim + PI * 0.5) * 0.35 + 0.25).normalized()
	else:
		# moon: high in the sky at night
		var night_t := fposmod(hour - 18.0, 24.0) / 12.0
		var me := sin(clampf(night_t, 0.0, 1.0) * PI) * deg_to_rad(60.0) + deg_to_rad(12.0)
		dir = Vector3(cos(me) * -0.6, sin(me), 0.45).normalized()
	sun.look_at_from_position(Vector3.ZERO, -dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	var w := weather.state if weather else {}
	var cloud: float = w.get("cloud", 0.3)
	var dark: float = w.get("dark", 0.0)
	var fog: float = w.get("fog", 0.0)
	var sun_mult: float = w.get("sun", 1.0)
	night_factor = clampf(1.0 - (k[4] - 0.15) / 0.6, 0.0, 1.0)
	if not sun_up:
		night_factor = 1.0
	var sun_col: Color = k[3]
	sun.light_color = sun_col.lerp(Color(0.75, 0.78, 0.85), dark * 0.6)
	sun.light_energy = k[4] * sun_mult + flash * 2.5
	var shadows_on := bool(Settings.gfx("shadows"))
	sun.shadow_enabled = shadows_on and k[4] * sun_mult > 0.3
	sun.directional_shadow_max_distance = maxf(float(Settings.gfx("shadow_distance")), 20.0)
	var top: Color = k[1]
	var hor: Color = k[2]
	var grey := Color(0.55, 0.58, 0.62) * (0.25 + 0.75 * (1.0 - night_factor))
	top = top.lerp(grey * 0.8, dark * 0.75)
	hor = hor.lerp(grey, dark * 0.7 + fog * 0.5)
	sky_mat.set_shader_parameter("top_color", top)
	sky_mat.set_shader_parameter("horizon_color", hor)
	sky_mat.set_shader_parameter("ground_color", hor.darkened(0.5))
	sky_mat.set_shader_parameter("sun_color", sun_col)
	sky_mat.set_shader_parameter("cloud_cover", cloud)
	sky_mat.set_shader_parameter("cloud_darkness", dark)
	sky_mat.set_shader_parameter("cloud_color", Color(1, 1, 1).lerp(Color(1.0, 0.75, 0.6), clampf(1.0 - absf(hour - 18.0) / 1.2, 0.0, 1.0) + clampf(1.0 - absf(hour - 6.0) / 1.0, 0.0, 1.0)) * (0.25 + 0.75 * (1.0 - night_factor * 0.85)))
	sky_mat.set_shader_parameter("star_amount", pow(clampf((night_factor - 0.6) / 0.4, 0.0, 1.0), 2.0) * (1.0 - cloud))
	sky_mat.set_shader_parameter("flash", flash)
	var amb: Color = k[5]
	env.ambient_light_color = amb.lerp(Color(0.6, 0.62, 0.66) * (0.4 + 0.6 * (1.0 - night_factor)), dark * 0.5)
	env.ambient_light_energy = k[6] * (1.0 + dark * 0.15) + flash
	var fog_col: Color = k[7]
	env.fog_light_color = fog_col.lerp(grey, dark * 0.6 + fog * 0.4)
	var far := float(Settings.gfx("fog_far"))
	var base_density := 1.6 / far
	env.fog_density = base_density + fog * 0.012 + w.get("rain", 0.0) * 0.004
	env.fog_sun_scatter = 0.15 * (1.0 - dark)
	# extra valley/mountain mist in the morning
	var morning_mist := clampf(1.0 - absf(hour - 6.5) / 2.0, 0.0, 1.0)
	env.fog_height = 30.0 + 160.0 * fog
	env.fog_height_density = 0.004 + morning_mist * 0.012 + fog * 0.02
	env.glow_enabled = bool(Settings.gfx("glow"))
	env.adjustment_enabled = bool(Settings.gfx("post"))
	env.adjustment_saturation = 1.08 - dark * 0.25
	env.adjustment_contrast = 1.04
	RenderingServer.global_shader_parameter_set("night_factor", night_factor)
	WorldEnv.night_factor = night_factor
	WorldEnv.hour = hour
	_update_pool(delta)
	flash = maxf(0.0, flash - delta * 3.0)

func _update_pool(delta: float) -> void:
	_pool_timer -= delta
	if _pool_timer > 0.0:
		return
	_pool_timer = 0.4
	var active := night_factor > 0.35 and not _lamp_pool.is_empty() and camera != null
	if not active:
		for l in _lamp_pool:
			l.visible = false
		return
	var cam := camera.global_position
	var best: Array = []
	for coord in _lamp_points:
		var pts: PackedVector3Array = _lamp_points[coord]
		for p in pts:
			var d2 := p.distance_squared_to(cam)
			if d2 < 140.0 * 140.0:
				best.append([d2, p])
	best.sort_custom(func(a, b): return a[0] < b[0])
	for i in _lamp_pool.size():
		var l := _lamp_pool[i]
		if i < best.size():
			l.global_position = best[i][1]
			l.light_energy = 2.6 * night_factor
			l.visible = true
		else:
			l.visible = false

func set_hour(h: float) -> void:
	hour = fposmod(h, 24.0)
