class_name GameWorld
extends Node3D
## Root of a driving session. Builds the deterministic world description
## (terrain, road graph, building lots), then hands it to the streaming,
## environment, traffic and gameplay managers. Shows a loading screen while
## the area around the player is prepared.

const LAYOUT_PATH := "res://data/world/world_layout.json"
const CLASSES_PATH := "res://data/world/road_classes.json"
const DEFAULT_SPAWN_NODE := "V2"

var layout: Dictionary
var terrain: Terrain
var roads: RoadNetwork
var lots: WorldLots
var chunk_manager: ChunkManager
var env_manager: EnvironmentManager
var weather_manager: WeatherManager
var camera_rig: CameraRig
var player: PlayerVehicle
var hud: Hud
var touch: TouchControls
var pause_menu: PauseMenu
var managers: Array[Node] = []        # traffic, pedestrians, events, challenges...
var current_region := ""

var _loading: LoadingScreen
var _stage := 0
var _ready_to_drive := false
var _region_t := 0.0
var _amb_birds: AudioStreamPlayer
var _amb_night: AudioStreamPlayer
var _amb_city: AudioStreamPlayer
var _adapt_t := 0.0
var _adapt_frames := 0
var _adapt_scale := 1.0
var _spawn_pos := Vector3.ZERO
var _spawn_yaw := 0.0
var _prewarm_t := 0.0
var _resume_frame := -10

func _ready() -> void:
	WorldEnv.reset()
	WorldEnv.world = self
	_loading = LoadingScreen.new()
	add_child(_loading)
	_loading.set_progress(0.0, tr("LOADING"))
	var targs := AutoTest.parse_args()
	if targs.has("autotest"):
		if targs.has("preset"):
			Settings.graphics_preset = str(targs["preset"])
			Settings.apply()
		if targs.has("noadapt"):
			Settings.adaptive_resolution = false
		if targs.has("touch"):
			# test the phone layout on desktop (not saved)
			Settings.touch_controls_mode = "always"
		var at := AutoTest.new()
		at.game = self
		at.args = targs
		add_child(at)

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("world", _pt)

func _process_body(delta: float) -> void:
	if not _ready_to_drive:
		_load_step()
		return
	if get_tree().paused:
		return
	_update_world(delta)

# ------------------------------------------------------------------ loading
func _load_step() -> void:
	match _stage:
		0:
			layout = _read_json(LAYOUT_PATH)
			var classes := _read_json(CLASSES_PATH)
			terrain = Terrain.new(layout)
			roads = RoadNetwork.new()
			roads.build(layout, classes, terrain)
			terrain.roads = roads
			WorldEnv.terrain = terrain
			WorldEnv.road_network = roads
			lots = WorldLots.new(terrain, roads)
			_loading.set_progress(0.08, tr("LOADING"))
			_stage = 1
		1:
			var done := lots.generate_step(12000)
			_loading.set_progress(0.08 + lots.progress() * 0.32, tr("LOADING"))
			if done:
				_stage = 2
		2:
			_build_environment()
			_spawn_player()
			_stage = 3
			_prewarm_t = 0.0
		3:
			var frac := chunk_manager.prewarm(_spawn_pos, 14000)
			_prewarm_t += get_process_delta_time()
			_loading.set_progress(0.4 + frac * 0.58, tr("LOADING"))
			# Drive once collision under the car exists and most of the view is built.
			if chunk_manager.is_ready_at(_spawn_pos) and (frac >= 0.85 or _prewarm_t > 25.0):
				_stage = 4
		4:
			_stage = 5
			_finish_loading()

func _read_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Cannot open " + path)
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}

func _build_environment() -> void:
	# Sky / environment
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky_weather.gdshader")
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_REALTIME if not Settings.is_constrained_device() else Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.35
	env.glow_intensity = 0.6
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.adjustment_brightness = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if Settings.is_constrained_device() else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	add_child(sun)
	weather_manager = WeatherManager.new()
	add_child(weather_manager)
	env_manager = EnvironmentManager.new()
	add_child(env_manager)
	env_manager.setup(we, sun, weather_manager)
	weather_manager.env_manager = env_manager
	weather_manager.set_weather("clear", true)
	# Streaming
	chunk_manager = ChunkManager.new()
	chunk_manager.name = "Chunks"
	add_child(chunk_manager)
	# Physics interpolation (project setting) smooths the player car and the
	# camera between physics ticks. Everything below is either static or moved
	# every rendered frame in _process, so it must not be interpolated.
	for n in [weather_manager, env_manager, chunk_manager]:
		n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	chunk_manager.setup(terrain, roads, lots)
	chunk_manager.chunk_loaded.connect(_on_chunk_loaded)
	chunk_manager.chunk_unloaded.connect(_on_chunk_unloaded)
	EventBus.settings_applied.connect(_on_settings_applied)
	# Ambience beds
	_amb_birds = AudioManager.make_loop(self, "res://assets/audio/ambience/birds_day.ogg", "Ambience", -80.0)
	_amb_night = AudioManager.make_loop(self, "res://assets/audio/ambience/night_insects.ogg", "Ambience", -80.0)
	_amb_city = AudioManager.make_loop(self, "res://assets/audio/ambience/city_traffic.ogg", "Ambience", -80.0)

func _spawn_player() -> void:
	var pos := GameState.last_position
	var yaw := GameState.last_yaw
	var valid := pos != Vector3.INF and pos.is_finite()
	if valid:
		var b: Array = layout.get("bounds", [-4000, -4000, 4000, 4000])
		valid = pos.x > b[0] and pos.x < b[2] and pos.z > b[1] and pos.z < b[3]
	if not valid:
		var n := roads.node_index(DEFAULT_SPAWN_NODE)
		pos = roads.node_pos[maxi(n, 0)] + Vector3(60, 0, 0)
	var pose := roads.nearest_lane_pose(pos)
	if not pose.is_empty() and (not valid or pose.position.distance_to(pos) > 6.0):
		pos = pose.position
		yaw = pose.yaw
	_spawn_pos = pos
	_spawn_yaw = yaw
	player = PlayerVehicle.new()
	player.name = "Player"
	add_child(player)
	var id := GameState.current_vehicle
	var data := VehicleCatalog.get_data(id)
	if data == null:
		id = GameState.STARTER_VEHICLE
		data = VehicleCatalog.get_data(id)
	player.setup(data, GameState.custom_of(id))
	player.teleport(pos + Vector3.UP * 0.8, yaw)
	player.freeze = true
	WorldEnv.player = player
	var va := VehicleAudio.new()
	player.add_child(va)
	va.setup(player)
	player.audio = va
	camera_rig = CameraRig.new()
	add_child(camera_rig)
	camera_rig.attach(player)
	env_manager.camera = camera_rig.camera
	weather_manager.camera = camera_rig.camera

func _finish_loading() -> void:
	# UI
	hud = Hud.new()
	hud.game = self
	add_child(hud)
	hud.minimap.setup(roads, lots.pois)
	touch = TouchControls.new()
	add_child(touch)
	hud._apply_layout()      # the HUD keeps clear of the touch controls
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.resume_requested.connect(_resume)
	pause_menu.reset_requested.connect(func():
		_resume()
		player.reset_to_road())
	pause_menu.garage_requested.connect(func(): _leave("res://scenes/garage/garage.tscn"))
	pause_menu.main_menu_requested.connect(func(): _leave("res://scenes/main_menu/main_menu.tscn"))
	EventBus.pause_requested.connect(_toggle_pause)
	# Gameplay managers (each optional; they find what they need via WorldEnv/GameWorld)
	for script_path in [
		"res://scripts/traffic/traffic_manager.gd",
		"res://scripts/pedestrians/pedestrian_manager.gd",
		"res://scripts/events/road_event_manager.gd",
		"res://scripts/progression/challenge_manager.gd",
	]:
		if ResourceLoader.exists(script_path):
			var scr: Script = load(script_path)
			if scr == null or not scr.can_instantiate():
				push_error("Manager failed to load: " + script_path)
				continue
			var m: Node = scr.new()
			m.set("game", self)
			# traffic / people / event props move in _process: no interpolation
			m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			add_child(m)
			managers.append(m)
	# Replay chunk_loaded for chunks built during the loading screen so late
	# managers see them too.
	for c in chunk_manager.chunks:
		var entry: Dictionary = chunk_manager.chunks[c]
		for m in managers:
			if m.has_method("on_chunk_loaded"):
				m.on_chunk_loaded(c, entry["lod"], entry["data"])
	player.freeze = false
	WorldEnv.active = true
	_ready_to_drive = true
	_loading.finish()
	_loading = null
	_adapt_scale = Settings.effective_render_scale()
	AudioManager.start_music()
	current_region = terrain.region_at(player.global_position.x, player.global_position.z)
	hud.big_toast(tr("R_" + current_region.to_upper()))

func _on_chunk_loaded(coord: Vector2i, lod: int, data: ChunkData) -> void:
	if env_manager:
		env_manager.register_lamps(coord, data.lamp_points if lod <= 1 else PackedVector3Array())
	for m in managers:
		if m.has_method("on_chunk_loaded"):
			m.on_chunk_loaded(coord, lod, data)

func _on_chunk_unloaded(coord: Vector2i) -> void:
	if env_manager:
		env_manager.unregister_lamps(coord)
	for m in managers:
		if m.has_method("on_chunk_unloaded"):
			m.on_chunk_unloaded(coord)

func _on_settings_applied() -> void:
	if chunk_manager:
		var old_detail := chunk_manager.detail_radius
		var old_view := chunk_manager.view_radius
		chunk_manager.apply_settings()
		if old_detail != chunk_manager.detail_radius or old_view != chunk_manager.view_radius:
			pass   # scheduling picks up the new radii on the next frame
	_adapt_scale = Settings.effective_render_scale()
	if env_manager:
		env_manager._build_pool()

# ------------------------------------------------------------------ per frame
func _update_world(delta: float) -> void:
	if Input.is_action_just_pressed("pause") and Engine.get_process_frames() > _resume_frame + 1:
		_toggle_pause()
		return
	if Input.is_action_just_pressed("music_next"):
		AudioManager.next_track()
	if Input.is_action_just_pressed("music_toggle"):
		AudioManager.toggle()
	var ppos := player.global_position
	chunk_manager.update_focus(ppos, player.linear_velocity)
	# Safety: if the car falls through the world (e.g. collision not built yet), put it back.
	if ppos.y < terrain.height(ppos.x, ppos.z) - 6.0 or ppos.y < -40.0:
		player.reset_to_road()
	_region_t -= delta
	if _region_t <= 0.0:
		_region_t = 0.5
		var r := terrain.region_at(ppos.x, ppos.z)
		if r != current_region:
			current_region = r
			weather_manager.region = r
			EventBus.region_changed.emit(r)
		GameState.last_position = ppos
		GameState.last_yaw = player.global_rotation.y
		_update_ambience()
	_adaptive_resolution(delta)

func _update_ambience() -> void:
	var night := WorldEnv.night_factor
	var urban := current_region == "city" or current_region == "suburb"
	var rain: float = weather_manager.state.get("rain", 0.0)
	var quiet := 1.0 - clampf(rain * 1.5, 0.0, 1.0)
	AudioManager.set_loop_db(_amb_birds, linear_to_db(maxf((1.0 - night) * (0.35 if urban else 1.0) * quiet * 0.5, 0.0001)))
	AudioManager.set_loop_db(_amb_night, linear_to_db(maxf(night * (0.3 if urban else 1.0) * quiet * 0.55, 0.0001)))
	AudioManager.set_loop_db(_amb_city, linear_to_db(maxf((0.6 if current_region == "city" else (0.3 if current_region == "suburb" else 0.0)), 0.0001)))

## Lowers the 3D render scale when the frame rate drops and restores it when
## there is headroom; never exceeds the preset's own scale.
func _adaptive_resolution(delta: float) -> void:
	if not Settings.adaptive_resolution:
		return
	_adapt_t += delta
	_adapt_frames += 1
	if _adapt_t < 1.5:
		return
	var fps := _adapt_frames / _adapt_t
	_adapt_t = 0.0
	_adapt_frames = 0
	var target := 30.0 if Settings.is_constrained_device() else 55.0
	var max_scale := Settings.effective_render_scale()
	var min_scale := Settings.min_render_scale()
	var vp := get_viewport()
	if fps < target - 3.0 and _adapt_scale > min_scale:
		# far below target: step down faster
		var step := 0.1 if fps < target * 0.6 else 0.05
		_adapt_scale = maxf(min_scale, _adapt_scale - step)
	elif fps > target + 4.0 and _adapt_scale < max_scale:
		_adapt_scale = minf(max_scale, _adapt_scale + 0.05)
	_adapt_scale = minf(_adapt_scale, max_scale)
	vp.scaling_3d_scale = _adapt_scale

# ------------------------------------------------------------------ pause / exit
func _toggle_pause() -> void:
	if not _ready_to_drive:
		return
	if get_tree().paused:
		if not pause_menu.is_in_settings():
			_resume()
	else:
		get_tree().paused = true
		pause_menu.open()
		touch._release_all()

func _resume() -> void:
	_resume_frame = Engine.get_process_frames()
	pause_menu.close()
	get_tree().paused = false

func _leave(scene: String) -> void:
	if player:
		GameState.last_position = player.global_position
		GameState.last_yaw = player.global_rotation.y
	GameState.save_game()
	get_tree().paused = false
	# Deferred so the input event that triggered this (button release, touch)
	# finishes dispatching before the scene is removed from the tree.
	(func():
		WorldEnv.reset()
		get_tree().change_scene_to_file(scene)).call_deferred()

func _exit_tree() -> void:
	if WorldEnv.world == self:
		WorldEnv.reset()
