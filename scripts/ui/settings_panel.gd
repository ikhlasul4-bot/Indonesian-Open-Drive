class_name SettingsPanel
extends PanelContainer
## Settings UI shared by the main menu and the pause menu. Every control
## applies immediately (Settings.apply) and persists (Settings.save_settings).

signal closed

var _tabs: TabContainer
var _preset_btns: Dictionary = {}
var _info: Label
var _track_opt: OptionButton
var _narrow := false             # portrait phone: labels go above their controls
var _back: Button

func _ready() -> void:
	theme = UiTheme.get_theme()
	_build()
	visibility_changed.connect(func():
		if is_visible_in_tree() and _back:
			_back.grab_focus.call_deferred())
	Settings.screen_changed.connect(func():
		if _is_narrow() != _narrow:
			_build())

func _is_narrow() -> bool:
	return get_viewport_rect().size.x < 700.0

## (Re)builds the whole panel for the current screen shape, keeping the tab.
func _build() -> void:
	var tab := _tabs.current_tab if _tabs else 0
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_preset_btns.clear()
	_narrow = _is_narrow()
	var vs := get_viewport_rect().size
	custom_minimum_size = Vector2(minf(760.0, vs.x - 24.0), minf(760.0 if _narrow else 560.0, vs.y - 24.0))
	var v := VBoxContainer.new()
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := UiTheme.label(tr("SETTINGS"), 28, UiTheme.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var back := UiTheme.button(tr("BACK"), Vector2(140, 46), 18)
	back.pressed.connect(_close)
	head.add_child(back)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	_tabs.add_child(_scroll(_graphics_tab(), tr("GRAPHICS")))
	_tabs.add_child(_scroll(_audio_tab(), tr("AUDIO")))
	_tabs.add_child(_scroll(_controls_tab(), tr("CONTROLS")))
	_tabs.add_child(_scroll(_language_tab(), tr("LANGUAGE")))
	_tabs.current_tab = clampi(tab, 0, _tabs.get_tab_count() - 1)
	_refresh_presets()
	_back = back
	if is_visible_in_tree():
		back.grab_focus.call_deferred()

func _close() -> void:
	Settings.save_settings()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()

func _scroll(content: Control, tab_name: String) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.name = tab_name
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(content)
	sc.add_child(m)
	return sc

func _row(text: String, ctrl: Control) -> Control:
	var l := UiTheme.label(text, 18)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _narrow and not ctrl is CheckButton:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		col.add_child(l)
		col.add_child(ctrl)
		return col
	var h := HBoxContainer.new()
	if _narrow:
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		l.custom_minimum_size = Vector2(250, 0)
	h.add_child(l)
	h.add_child(ctrl)
	return h

func _slider(value: float, lo: float, hi: float, step: float, on_change: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(220, 36)
	s.value_changed.connect(on_change)
	return s

func _check(value: bool, on_change: Callable) -> CheckButton:
	var c := CheckButton.new()
	c.button_pressed = value
	c.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		c.add_theme_stylebox_override(st, empty)
	c.toggled.connect(on_change)
	return c

func _options(items: Array, selected: int, on_select: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.custom_minimum_size = Vector2(220, 44)
	o.item_selected.connect(on_select)
	return o

# ------------------------------------------------------------------ graphics
func _graphics_tab() -> Control:
	var v := VBoxContainer.new()
	var presets := HBoxContainer.new()
	for p in Settings.PRESET_NAMES:
		var b := UiTheme.button(tr("Q_" + p.to_upper()), Vector2(0 if _narrow else 120, 50), 18)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.pressed.connect(func():
			Settings.set_preset(p)
			_refresh_presets())
		presets.add_child(b)
		_preset_btns[p] = b
	v.add_child(_row(tr("QUALITY"), presets))
	v.add_child(_row(tr("SHOW_FPS"), _check(Settings.show_fps, func(on):
		Settings.show_fps = on
		Settings.apply())))
	v.add_child(_row(tr("ADAPTIVE_RES"), _check(Settings.adaptive_resolution, func(on):
		Settings.adaptive_resolution = on
		Settings.apply())))
	_info = UiTheme.label("", 15, UiTheme.MUTED)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_info)
	return v

func _refresh_presets() -> void:
	for p in _preset_btns:
		_preset_btns[p].button_pressed = p == Settings.graphics_preset
	if _info:
		var parts := [
			"%s %d%%" % [tr("RENDER_SCALE"), int(round(Settings.effective_render_scale() * 100.0))],
			"%s %s" % [tr("SHADOWS"), (str(Settings.gfx("shadow_size")) + " / " + str(int(Settings.gfx("shadow_distance"))) + " m") if Settings.gfx("shadows") else tr("OFF")],
			"AA %s" % (["-", "MSAA 2x", "MSAA 4x"][Settings.gfx("msaa")] + (" + FXAA" if Settings.gfx("fxaa") else "")),
			"%s %d m" % [tr("VIEW_DIST"), int((Settings.gfx("view_radius") + 0.5) * 256)],
			"%s %d%%" % [tr("VEGETATION"), int(Settings.gfx("vegetation_density") * 100.0)],
			"%s x%.2f" % [tr("LOD_DIST"), Settings.gfx("lod_scale")],
			"%s %d%%" % [tr("TRAFFIC"), int(Settings.gfx("traffic_scale") * 100.0)],
			"%s %s" % [tr("POST_FX"), tr("ON") if Settings.gfx("post") else tr("OFF")],
		]
		var txt := " · ".join(parts)
		if Settings.is_constrained_device() and Settings.graphics_preset == "uhd":
			txt += "\n" + tr("UHD_CLAMPED")
		_info.text = txt

# ------------------------------------------------------------------ audio
func _audio_tab() -> Control:
	var v := VBoxContainer.new()
	v.add_child(_row(tr("MASTER_VOL"), _slider(Settings.master_volume, 0, 1, 0.01, func(x):
		Settings.master_volume = x
		AudioManager.apply_volumes())))
	v.add_child(_row(tr("MUSIC_VOL"), _slider(Settings.music_volume, 0, 1, 0.01, func(x):
		Settings.music_volume = x
		AudioManager.apply_volumes())))
	v.add_child(_row(tr("SFX_VOL"), _slider(Settings.sfx_volume, 0, 1, 0.01, func(x):
		Settings.sfx_volume = x
		AudioManager.apply_volumes())))
	v.add_child(_row(tr("AMB_VOL"), _slider(Settings.ambience_volume, 0, 1, 0.01, func(x):
		Settings.ambience_volume = x
		AudioManager.apply_volumes())))
	v.add_child(_row(tr("MUSIC_ON"), _check(Settings.music_enabled, func(on):
		Settings.music_enabled = on
		if on:
			AudioManager.play()
		else:
			AudioManager.pause())))
	var names := []
	for t in AudioManager.tracks:
		names.append(str(t.get("title", t.get("file", "?"))))
	if names.is_empty():
		names.append("—")
	_track_opt = _options(names, maxi(AudioManager.current, 0), func(i): AudioManager.select(i))
	v.add_child(_row(tr("TRACK"), _track_opt))
	var h := HBoxContainer.new()
	var prev := UiTheme.button("", Vector2(64, 46))
	prev.icon = UiIcons.get_icon("prev", 28)
	prev.pressed.connect(func():
		AudioManager.prev_track()
		_track_opt.selected = AudioManager.current)
	var tog := UiTheme.button("", Vector2(64, 46))
	tog.icon = UiIcons.get_icon("play", 28)
	tog.pressed.connect(AudioManager.toggle)
	var nxt := UiTheme.button("", Vector2(64, 46))
	nxt.icon = UiIcons.get_icon("next", 28)
	nxt.pressed.connect(func():
		AudioManager.next_track()
		_track_opt.selected = AudioManager.current)
	h.add_child(prev)
	h.add_child(tog)
	h.add_child(nxt)
	v.add_child(_row(tr("MUSIC"), h))
	var hint := UiTheme.label(tr("MUSIC_HINT"), 14, UiTheme.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	return v

# ------------------------------------------------------------------ controls
func _controls_tab() -> Control:
	var v := VBoxContainer.new()
	v.add_child(_row(tr("STEER_SENS"), _slider(Settings.steering_sensitivity, 0.5, 1.5, 0.05, func(x): Settings.steering_sensitivity = x)))
	var modes := ["auto", "always", "never"]
	v.add_child(_row(tr("TOUCH_MODE"), _options([tr("T_AUTO"), tr("T_ALWAYS"), tr("T_NEVER")], modes.find(Settings.touch_controls_mode), func(i):
		Settings.touch_controls_mode = modes[i]
		Settings.apply())))
	v.add_child(_row(tr("TOUCH_SCALE"), _slider(Settings.touch_scale, 0.7, 1.4, 0.05, func(x):
		Settings.touch_scale = x
		Settings.apply())))
	v.add_child(_row(tr("CAM_DIST"), _slider(Settings.camera_distance, 0.7, 1.6, 0.05, func(x): Settings.camera_distance = x)))
	var units := ["kmh", "mph"]
	v.add_child(_row(tr("SPEED_UNIT"), _options(["km/h", "mph"], units.find(Settings.speed_unit), func(i): Settings.speed_unit = units[i])))
	v.add_child(_row(tr("MAP_ROTATE"), _check(Settings.minimap_rotate, func(on):
		Settings.minimap_rotate = on
		Settings.apply())))
	var keys := UiTheme.label(tr("HELP_KEYS"), 14, UiTheme.MUTED)
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(keys)
	return v

# ------------------------------------------------------------------ language
func _language_tab() -> Control:
	var v := VBoxContainer.new()
	var codes := I18n.LANGUAGES.keys()
	var names := []
	for c in codes:
		names.append(I18n.LANGUAGES[c])
	v.add_child(_row(tr("LANGUAGE"), _options(names, codes.find(Settings.language), func(i):
		Settings.language = codes[i]
		Settings.apply()
		Settings.save_settings())))
	var note := UiTheme.label(tr("LANG_NOTE"), 14, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	return v
