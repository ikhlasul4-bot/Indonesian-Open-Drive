class_name WeatherManager
extends Node
## Weather state machine with smooth transitions. Drives cloud cover, rain
## (camera-attached shader curtain), fog, road wetness (global shader param),
## tyre traction, thunder/lightning and weather ambience.

signal weather_changed(id: String)

const TYPES := {
	"clear":        {"cloud": 0.15, "dark": 0.0,  "fog": 0.0,  "rain": 0.0,  "sun": 1.0,  "wind": 0.25, "w": 5.0},
	"cloudy":       {"cloud": 0.75, "dark": 0.25, "fog": 0.05, "rain": 0.0,  "sun": 0.55, "wind": 0.45, "w": 3.0},
	"light_rain":   {"cloud": 0.85, "dark": 0.45, "fog": 0.15, "rain": 0.35, "sun": 0.4,  "wind": 0.5,  "w": 2.0},
	"heavy_rain":   {"cloud": 1.0,  "dark": 0.7,  "fog": 0.22, "rain": 1.0,  "sun": 0.25, "wind": 0.8,  "w": 1.0},
	"fog":          {"cloud": 0.6,  "dark": 0.2,  "fog": 1.0,  "rain": 0.0,  "sun": 0.5,  "wind": 0.1,  "w": 1.0},
	"thunderstorm": {"cloud": 1.0,  "dark": 0.85, "fog": 0.3,  "rain": 0.9,  "sun": 0.15, "wind": 1.0,  "w": 0.6},
}
const ORDER := ["clear", "cloudy", "light_rain", "heavy_rain", "fog", "thunderstorm"]

var current := "clear"
var target := "clear"
var state: Dictionary = TYPES["clear"].duplicate()
var wetness := 0.0
var transition_speed := 1.0 / 45.0       # full blend in ~45 s
var auto_cycle := true
var env_manager: EnvironmentManager
var camera: Camera3D
var region := "village"

var _timer := 240.0
var _thunder_t := 12.0
var _rain_node: MeshInstance3D
var _rain_mat: ShaderMaterial
var _rain_loop_l: AudioStreamPlayer
var _rain_loop_h: AudioStreamPlayer
var _wind_loop: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	_build_rain()
	_rain_loop_l = AudioManager.make_loop(self, "res://assets/audio/ambience/rain_light.ogg", "Ambience", -80.0)
	_rain_loop_h = AudioManager.make_loop(self, "res://assets/audio/ambience/rain_heavy.ogg", "Ambience", -80.0)
	_wind_loop = AudioManager.make_loop(self, "res://assets/audio/ambience/wind.ogg", "Ambience", -80.0)

func _build_rain() -> void:
	# Nested open cylinders around the camera, streaks drawn in a shader. Each
	# one is a full-screen transparent layer, so Low uses two instead of three.
	var st := MeshKit.new()
	var radii := [4.5, 11.0] if Settings.graphics_preset == "low" else [3.5, 7.0, 13.0]
	for r in radii:
		st.add_cylinder(Transform3D(Basis(), Vector3(0, 2, 0)), r, r, 18.0, 20, Color(1, 1, 1, r / 13.0), false)
	var mesh := ArrayMesh.new()
	st.commit(mesh, null)
	_rain_mat = ShaderMaterial.new()
	_rain_mat.shader = load("res://shaders/rain.gdshader")
	_rain_node = MeshInstance3D.new()
	_rain_node.mesh = mesh
	_rain_node.material_override = _rain_mat
	_rain_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_node.extra_cull_margin = 50.0
	_rain_node.visible = false
	add_child(_rain_node)

func set_weather(id: String, instant := false) -> void:
	if not TYPES.has(id):
		return
	target = id
	_timer = _rng.randf_range(180.0, 420.0)
	if instant:
		state = TYPES[id].duplicate()
		wetness = state["rain"]
		current = id
	weather_changed.emit(id)
	EventBus.weather_changed.emit(id)

func _pick_next() -> String:
	var weights := {}
	for k in ORDER:
		weights[k] = float(TYPES[k]["w"])
	# Region flavour: mountains are foggy, rice lowlands get afternoon showers.
	if region == "mountain":
		weights["fog"] *= 4.0
		weights["light_rain"] *= 1.5
	var h := WorldEnv.hour
	if h > 13.0 and h < 18.0:
		weights["light_rain"] *= 1.6
		weights["thunderstorm"] *= 1.8
		weights["heavy_rain"] *= 1.4
	if h > 4.5 and h < 8.0:
		weights["fog"] *= 2.5
	# Avoid jumping straight from clear to storm: step through clouds.
	if current == "clear":
		weights["heavy_rain"] *= 0.2
		weights["thunderstorm"] *= 0.1
	weights[current] *= 0.3
	var total := 0.0
	for k in weights:
		total += weights[k]
	var r := _rng.randf() * total
	for k in weights:
		r -= weights[k]
		if r <= 0.0:
			return k
	return "clear"

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("weather", _pt)

func _process_body(delta: float) -> void:
	if auto_cycle:
		_timer -= delta
		if _timer <= 0.0:
			set_weather(_pick_next())
	# Blend numeric state toward target.
	var tgt: Dictionary = TYPES[target]
	var step := transition_speed * delta
	var done := true
	for k in ["cloud", "dark", "fog", "rain", "sun", "wind"]:
		var v: float = state[k]
		var t: float = tgt[k]
		# clouds arrive before rain, rain stops before clouds clear
		var rate := step
		if k == "rain" and t > v and state["cloud"] < tgt["cloud"] - 0.1:
			rate = 0.0
		state[k] = move_toward(v, t, rate)
		if absf(state[k] - t) > 0.01:
			done = false
	if done:
		current = target
	var rain: float = state["rain"]
	# Wetness: soaks up quickly in rain, dries slowly in sun.
	if rain > 0.05:
		wetness = move_toward(wetness, clampf(rain * 1.2, 0.0, 1.0), delta * 0.03)
	else:
		wetness = move_toward(wetness, 0.0, delta * 0.004 * (0.5 + state["sun"]))
	RenderingServer.global_shader_parameter_set("wetness", wetness)
	RenderingServer.global_shader_parameter_set("wind_strength", state["wind"])
	WorldEnv.wetness = wetness
	WorldEnv.weather = current if done else target
	WorldEnv.traction = 1.0 - wetness * 0.22 - rain * 0.05
	WorldEnv.visibility = clampf(1.0 - state["fog"] * 0.75 - rain * 0.3 - state["dark"] * 0.15, 0.15, 1.0)
	_update_rain(rain)
	_update_audio(rain)
	_update_thunder(delta)

func _update_rain(rain: float) -> void:
	var quality := float(Settings.gfx("rain_particles")) / 2500.0
	var show := rain > 0.02 and quality > 0.0 and camera != null
	_rain_node.visible = show
	if show:
		_rain_node.global_position = camera.global_position
		_rain_mat.set_shader_parameter("intensity", rain * clampf(quality, 0.4, 1.0))
		_rain_mat.set_shader_parameter("brightness", lerpf(0.75, 0.25, WorldEnv.night_factor))
		_rain_mat.set_shader_parameter("wind", state["wind"])

func _update_audio(rain: float) -> void:
	var lv := lerpf(-60.0, -6.0, clampf(rain * 2.0, 0.0, 1.0)) if rain < 0.6 else lerpf(-6.0, -14.0, (rain - 0.6) / 0.4)
	AudioManager.set_loop_db(_rain_loop_l, lv if rain > 0.02 else -80.0)
	AudioManager.set_loop_db(_rain_loop_h, lerpf(-50.0, -2.0, clampf((rain - 0.4) / 0.6, 0.0, 1.0)) if rain > 0.4 else -80.0)
	# calm air is silent: the wind loop only runs when there is wind to hear
	var wind: float = state["wind"]
	AudioManager.set_loop_db(_wind_loop, lerpf(-34.0, -10.0, clampf(wind, 0.0, 1.0)) if wind > 0.3 else -80.0)

func _update_thunder(delta: float) -> void:
	if target != "thunderstorm" or state["dark"] < 0.6:
		return
	_thunder_t -= delta
	if _thunder_t <= 0.0:
		_thunder_t = _rng.randf_range(9.0, 26.0)
		if env_manager:
			env_manager.flash = _rng.randf_range(0.6, 1.0)
		var delay := _rng.randf_range(0.4, 3.0)
		get_tree().create_timer(delay).timeout.connect(_play_thunder)

func _play_thunder() -> void:
	var p := AudioStreamPlayer.new()
	p.stream = AudioManager.sfx("thunder_%d" % _rng.randi_range(1, 2))
	p.bus = "Ambience"
	p.volume_db = _rng.randf_range(-6.0, 0.0)
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func display_key() -> String:
	var id := target
	if id == "thunderstorm":
		return "W_STORM"
	return "W_" + id.to_upper()
