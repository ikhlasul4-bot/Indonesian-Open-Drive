class_name Hud
extends CanvasLayer
## In-game HUD: speed/RPM/gear gauge, minimap, clock + period, weather, region,
## money, camera mode, real FPS counter, notifications, music player, challenge
## timer. Layout adapts when touch controls are shown.

var game: Node            # GameWorld
var root: Control
var gauge: SpeedGauge
var minimap: Minimap
var map_big := false
var fps_label: Label
var clock_label: Label
var weather_label: Label
var region_label: Label
var money_label: Label
var cam_label: Label
var music_title: Label
var music_play_btn: Button
var help_label: Label
var challenge_panel: PanelContainer
var challenge_title: Label
var challenge_info: Label
var _notes: VBoxContainer
var _big_toast: Label
var _big_toast_t := 0.0
var _cam_t := 0.0
var _fps_t := 0.0
var _help_t := 14.0
var _touch_layout := false
var _pause_btn: Button
var _perf_detail := false
var _music: HBoxContainer

func _ready() -> void:
	layer = 5
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiTheme.get_theme()
	add_child(root)
	_build()
	EventBus.notify.connect(_on_notify)
	EventBus.money_changed.connect(func(_m, _d): _update_money())
	EventBus.camera_mode_changed.connect(_on_cam)
	EventBus.region_changed.connect(_on_region)
	EventBus.settings_applied.connect(_apply_layout)
	# deferred: runs after TouchControls has re-laid itself out
	Settings.screen_changed.connect(_apply_layout, CONNECT_DEFERRED)
	AudioManager.track_changed.connect(func(_i): _update_music())
	AudioManager.music_state_changed.connect(func(_p): _update_music())
	_update_money()
	_update_music()
	_apply_layout()

func _build() -> void:
	# --- FPS (top-left corner)
	fps_label = UiTheme.label("FPS --", 14, Color(0.7, 1.0, 0.7))
	fps_label.position = Vector2(8, 2)
	fps_label.custom_minimum_size = Vector2(110, 24)
	# tap / click the FPS counter for a frame-time breakdown (to tell a slow
	# CPU from a slow GPU on a real phone)
	fps_label.mouse_filter = Control.MOUSE_FILTER_STOP
	fps_label.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_perf_detail = not _perf_detail
			_fps_t = 0.0)
	root.add_child(fps_label)
	# --- status column (top-left)
	var status := VBoxContainer.new()
	status.name = "Status"
	status.position = Vector2(16, 26)
	status.add_theme_constant_override("separation", 2)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(status)
	clock_label = UiTheme.label("08:00", 26)
	status.add_child(clock_label)
	weather_label = UiTheme.label("", 16, UiTheme.MUTED)
	status.add_child(weather_label)
	region_label = UiTheme.label("", 16, UiTheme.MUTED)
	status.add_child(region_label)
	money_label = UiTheme.label("", 22, Color(0.75, 1.0, 0.6))
	status.add_child(money_label)
	# --- music widget (under status)
	var music := HBoxContainer.new()
	_music = music
	music.name = "Music"
	music.position = Vector2(16, 150)
	music.add_theme_constant_override("separation", 6)
	root.add_child(music)
	var prev := _small_btn("prev")
	prev.pressed.connect(AudioManager.prev_track)
	music.add_child(prev)
	music_play_btn = _small_btn("play")
	music_play_btn.pressed.connect(AudioManager.toggle)
	music.add_child(music_play_btn)
	var nxt := _small_btn("next")
	nxt.pressed.connect(AudioManager.next_track)
	music.add_child(nxt)
	music_title = UiTheme.label("", 14, UiTheme.MUTED)
	music_title.custom_minimum_size = Vector2(220, 0)
	music_title.clip_text = true
	music_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	music.add_child(music_title)
	# --- pause button (top-right)
	_pause_btn = _small_btn("menu")
	_place(_pause_btn, 1, 0, Vector2(-72, 12), Vector2(56, 48))
	_pause_btn.pressed.connect(func(): EventBus.pause_requested.emit())
	root.add_child(_pause_btn)
	# --- camera button next to pause (useful on touch)
	var cam_btn := _small_btn("camera")
	cam_btn.name = "CamBtn"
	_place(cam_btn, 1, 0, Vector2(-136, 12), Vector2(56, 48))
	cam_btn.pressed.connect(func():
		if game and game.camera_rig:
			game.camera_rig.cycle())
	root.add_child(cam_btn)
	# --- minimap (top-right under buttons)
	minimap = Minimap.new()
	root.add_child(minimap)
	# Tap / click the minimap (or press Tab) to switch to the large map view.
	minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			toggle_big_map())
	# --- gauge (bottom-right, moved to bottom-centre in touch layout)
	gauge = SpeedGauge.new()
	root.add_child(gauge)
	# --- camera mode toast
	cam_label = UiTheme.label("", 20)
	cam_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(cam_label, 0.5, 0, Vector2(-150, 70), Vector2(300, 30))
	cam_label.modulate.a = 0.0
	root.add_child(cam_label)
	# --- big toast (region names, discoveries)
	_big_toast = UiTheme.label("", 34, Color(1, 0.95, 0.85))
	_big_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(_big_toast, 0.5, 0, Vector2(-400, 110), Vector2(800, 50))
	_big_toast.modulate.a = 0.0
	root.add_child(_big_toast)
	# --- notifications (top centre)
	_notes = VBoxContainer.new()
	_place(_notes, 0.5, 0, Vector2(-220, 12), Vector2(440, 0))
	_notes.add_theme_constant_override("separation", 6)
	_notes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_notes)
	# --- challenge panel (left, below music)
	challenge_panel = PanelContainer.new()
	challenge_panel.position = Vector2(16, 205)
	challenge_panel.visible = false
	root.add_child(challenge_panel)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 2)
	challenge_panel.add_child(cv)
	challenge_title = UiTheme.label("", 18, UiTheme.ACCENT)
	cv.add_child(challenge_title)
	challenge_info = UiTheme.label("", 26)
	cv.add_child(challenge_info)
	# --- help line (bottom centre, desktop)
	help_label = UiTheme.label(tr("HELP_KEYS"), 14, Color(1, 1, 1, 0.8))
	help_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(help_label, 0.5, 1, Vector2(-550, -30), Vector2(1100, 24))
	root.add_child(help_label)

## Anchors a control to a point of the screen (0..1) with a pixel offset and size.
func _place(c: Control, ax: float, ay: float, ofs: Vector2, sz: Vector2) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = ofs.x
	c.offset_top = ofs.y
	c.offset_right = ofs.x + sz.x
	c.offset_bottom = ofs.y + sz.y

func _small_btn(icon_name: String) -> Button:
	var b := Button.new()
	b.icon = UiIcons.get_icon(icon_name, 28)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = false
	b.custom_minimum_size = Vector2(44, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	b.add_theme_stylebox_override("normal", UiTheme.box(Color(0.06, 0.07, 0.09, 0.6), 10, Color(1, 1, 1, 0.08), 1, 4))
	return b

func _apply_layout() -> void:
	_touch_layout = Settings.touch_controls_wanted()
	var vp := root.get_viewport_rect().size if root.is_inside_tree() else Vector2(1280, 720)
	var port := vp.y > vp.x
	if _touch_layout:
		var gs := 150.0 if port else 170.0
		var touch: TouchControls = game.touch if game and "touch" in game else null
		if port and touch:
			# portrait: no room between the thumb clusters, so the gauge
			# sits centred just above them
			_place(gauge, 0.5, 1, Vector2(-gs * 0.5, -touch.controls_top - gs - 8.0), Vector2(gs, gs))
		else:
			# landscape: bottom-centre between the steering and pedal clusters
			_place(gauge, 0.5, 1, Vector2(-gs * 0.5, -gs - 6.0), Vector2(gs, gs))
		help_label.visible = false
		_place(minimap, 1, 0, Vector2(-186, 70), Vector2(170, 170))
	else:
		# short screens: smaller gauge and map so they do not overlap
		var short_screen := vp.y < 600.0
		var gs := 190.0 if short_screen else 230.0
		_place(gauge, 1, 1, Vector2(-gs - 16.0, -gs - 16.0), Vector2(gs, gs))
		help_label.visible = _help_t > 0.0
		var ms := 170.0 if short_screen else 210.0
		_place(minimap, 1, 0, Vector2(-ms - 16.0, 70), Vector2(ms, ms))
	# key help: one line on wide screens, wrapped on narrow ones
	var hw := minf(1100.0, vp.x - 20.0)
	help_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if hw < 1000.0 else TextServer.AUTOWRAP_OFF
	help_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_place(help_label, 0.5, 1, Vector2(-hw * 0.5, -30), Vector2(hw, 24))
	# narrow screens: keep the music widget clear of the minimap and the
	# messages below the top row instead of over it
	music_title.custom_minimum_size.x = 110.0 if vp.x < 700.0 else 220.0
	var notes_w := minf(440.0, vp.x - 24.0)
	var notes_y := 250.0 if vp.x < 700.0 else 12.0
	_place(_notes, 0.5, 0, Vector2(-notes_w * 0.5, notes_y), Vector2(notes_w, 0))
	var toast_w := minf(800.0, vp.x - 20.0)
	_place(_big_toast, 0.5, 0, Vector2(-toast_w * 0.5, 110.0 if vp.x >= 700.0 else notes_y - 50.0), Vector2(toast_w, 50))
	_big_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if vp.x < 700.0 else TextServer.AUTOWRAP_OFF
	minimap.meters_per_px = 1.6
	if map_big:
		var h := minf(minf(vp.y * 0.78, vp.x * 0.94), 560.0)
		_place(minimap, 0.5, 0.5, Vector2(-h * 0.5, -h * 0.5 + 10.0), Vector2(h, h))
		minimap.meters_per_px = 5.0
	minimap.refresh(true)
	fps_label.visible = Settings.show_fps
	minimap.rotate_map = Settings.minimap_rotate
	help_label.text = tr("HELP_KEYS")

## Large-map view: same minimap, centred and zoomed out (Tab / tap the map).
func toggle_big_map() -> void:
	map_big = not map_big
	_apply_layout()

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("hud", _pt)

func _process_body(delta: float) -> void:
	if game == null or game.player == null:
		return
	if Input.is_action_just_pressed("toggle_map"):
		toggle_big_map()
	var p: PlayerVehicle = game.player
	# FPS: measured by the engine, refreshed 4x per second.
	_fps_t -= delta
	if _fps_t <= 0.0:
		_fps_t = 0.25
		var fps := Engine.get_frames_per_second()
		if _perf_detail:
			# frame ms, CPU ms of the main loop (on the web this includes issuing
			# the draw calls), physics ms, draw calls, 3D resolution
			var vp := root.get_viewport()
			var px := Vector2(DisplayServer.window_get_size()) * vp.scaling_3d_scale
			fps_label.text = "FPS %d · %.0f ms · CPU %.1f · fis %.1f · draw %d · 3D %dx%d" % [fps,
				1000.0 / maxf(fps, 1.0),
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				int(px.x), int(px.y)]
		else:
			fps_label.text = "FPS %d" % fps
		fps_label.add_theme_color_override("font_color", Color(0.6, 1.0, 0.6) if fps >= 50 else (Color(1.0, 0.9, 0.4) if fps >= 28 else Color(1.0, 0.45, 0.4)))
		_update_status()
		var mk: Array = []
		for m in game.managers:
			if m.has_method("markers"):
				mk.append_array(m.markers())
		minimap.markers = mk
	var unit := "km/h"
	var spd := p.speed_kmh()
	if Settings.speed_unit == "mph":
		unit = "mph"
		spd *= 0.621371
	# The gauge redraws / reshapes text itself, only when a value changes.
	gauge.max_rpm = p.data.max_rpm
	gauge.speed = spd
	gauge.unit = unit
	gauge.rpm = p.rpm
	gauge.gear = p.gear_label()
	# The minimap only moves/rotates its cached road layer each frame; it
	# re-draws roads itself when the car has travelled far (see Minimap).
	_update_minimap(p)
	# toasts
	if _cam_t > 0.0:
		_cam_t -= delta
		cam_label.modulate.a = clampf(_cam_t, 0.0, 1.0)
	if _big_toast_t > 0.0:
		_big_toast_t -= delta
		_big_toast.modulate.a = clampf(minf(_big_toast_t, 4.0 - _big_toast_t) * 1.5, 0.0, 1.0)
	if _help_t > 0.0:
		_help_t -= delta
		if not _touch_layout:
			help_label.modulate.a = clampf(_help_t / 2.0, 0.0, 1.0)
			help_label.visible = _help_t > 0.0

func _update_minimap(p: PlayerVehicle) -> void:
	minimap.focus = p.global_position
	var fwd := -p.global_transform.basis.z
	minimap.heading = atan2(fwd.x, -fwd.z)
	if map_big:
		minimap.meters_per_px = 5.0
	else:
		var spd_factor := clampf(p.speed_kmh() / 120.0, 0.0, 1.0)
		minimap.meters_per_px = lerpf(1.3, 3.0, spd_factor)
	minimap.refresh()

func _update_status() -> void:
	var h: float = WorldEnv.hour
	var hh := int(h)
	var mm := int((h - hh) * 60.0)
	var period: String = game.env_manager.period if game.env_manager else ""
	clock_label.text = "%02d:%02d  %s" % [hh, mm, tr("P_" + period.to_upper()) if period != "" else ""]
	if game.weather_manager:
		weather_label.text = tr(game.weather_manager.display_key())
	var reg: String = game.current_region
	region_label.text = tr("R_" + reg.to_upper()) if reg != "" else ""

func _update_money() -> void:
	money_label.text = GameState.format_money(GameState.money)

func _update_music() -> void:
	var info := AudioManager.track_info()
	if info.is_empty():
		music_title.text = "—"
	else:
		music_title.text = str(info.get("title", "")) + ("" if AudioManager.is_playing() else "  (" + tr("PAUSED") + ")")
	music_play_btn.icon = UiIcons.get_icon("pause" if AudioManager.is_playing() else "play", 28)

func _on_cam(mode_key: String) -> void:
	cam_label.text = tr(mode_key)
	_cam_t = 2.0

func _on_region(region: String) -> void:
	big_toast(tr("R_" + region.to_upper()))

func big_toast(text: String, secs := 4.0) -> void:
	_big_toast.text = text
	_big_toast_t = secs

func _on_notify(text: String, kind: String) -> void:
	var pc := PanelContainer.new()
	var col := Color(0.06, 0.07, 0.09, 0.82)
	var border := Color(1, 1, 1, 0.08)
	match kind:
		"reward":
			border = Color(0.5, 1.0, 0.4)
		"warning":
			border = Color(1.0, 0.6, 0.2)
	pc.add_theme_stylebox_override("panel", UiTheme.box(col, 10, border, 2, 8))
	var l := UiTheme.label(text, 17)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(minf(400.0, root.get_viewport_rect().size.x - 60.0), 0)
	pc.add_child(l)
	_notes.add_child(pc)
	while _notes.get_child_count() > 4:
		_notes.get_child(0).queue_free()
		_notes.remove_child(_notes.get_child(0))
	var tw := pc.create_tween()
	tw.tween_interval(3.5)
	tw.tween_property(pc, "modulate:a", 0.0, 0.6)
	tw.tween_callback(pc.queue_free)
	if kind == "reward":
		AudioManager.play_ui("reward", -2.0)

func set_challenge(title: String, info: String) -> void:
	challenge_panel.visible = title != ""
	challenge_title.text = title
	challenge_info.text = info
