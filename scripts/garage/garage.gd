extends Node
## Garage: browse / buy vehicles, customise paint, wheels, body parts and
## ride height, buy performance upgrades. Live 3D preview on a turntable.
## All purchases go through GameState (money check + save).

const WORLD_SCENE := "res://scenes/world/game_world.tscn"
const MENU_SCENE := "res://scenes/main_menu/main_menu.tscn"
const RIM_COLORS := ["c0c4c8", "1c1c1f", "d4af37", "8a8f96", "f2f2f0", "c8102e"]
const RIDE_PRICE := 1_500_000

var stage: ShowroomStage
var _ui: Control
var _list: BoxContainer
var _money: Label
var _name: Label
var _desc: Label
var _stats: VBoxContainer
var _action: Button
var _tabs: TabContainer
var _selected_id := ""
var _list_buttons: Dictionary = {}
var _built_portrait := false
var _reloading := false
static var _keep_selected := ""      # survives the scene reload on rotation

func _ready() -> void:
	get_tree().paused = false
	stage = ShowroomStage.new()
	add_child(stage)
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UiTheme.get_theme()
	_ui.mouse_filter = Control.MOUSE_FILTER_PASS
	_ui.gui_input.connect(func(e): stage.handle_drag(e))
	layer.add_child(_ui)
	_build_ui()
	EventBus.money_changed.connect(func(_m, _d): _update_money())
	EventBus.notify.connect(_on_notify)
	var first := _keep_selected if _keep_selected != "" else GameState.current_vehicle
	_keep_selected = ""
	_select(first)
	Settings.screen_changed.connect(func():
		if Settings.portrait != _built_portrait and not _reloading:
			# one resize can report several size changes: reload only once
			_reloading = true
			_keep_selected = _selected_id
			get_tree().reload_current_scene.call_deferred())

func _vp() -> Vector2:
	return _ui.get_viewport_rect().size

func _build_ui() -> void:
	var compact := _vp().x < 1000.0
	var port := Settings.portrait
	_built_portrait = port
	# top bar
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 12 if port else 16
	top.offset_right = -12 if port else -16
	top.offset_top = 12
	_ui.add_child(top)
	var back := UiTheme.button(tr("BACK"), Vector2(100 if port else 120, 48), 18)
	back.pressed.connect(func(): get_tree().change_scene_to_file.call_deferred(MENU_SCENE))
	top.add_child(back)
	var title := UiTheme.label(tr("GARAGE"), 30, UiTheme.ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.visible = not port          # portrait: no room, the money takes its place
	top.add_child(title)
	_money = UiTheme.label("", 18 if port else 22, Color(0.75, 1.0, 0.6))
	if port:
		_money.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_money.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_money.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(_money)
	var drive := UiTheme.button(tr("DRIVE"), Vector2(110 if port else 150, 48), 20)
	drive.pressed.connect(func(): get_tree().change_scene_to_file.call_deferred(WORLD_SCENE))
	top.add_child(drive)
	# vehicle list: left column, or a sideways strip under the top bar in portrait
	var lp := PanelContainer.new()
	if port:
		lp.set_anchors_preset(Control.PRESET_TOP_WIDE)
		lp.offset_left = 12
		lp.offset_right = -12
		lp.offset_top = 70
		lp.offset_bottom = 70 + 86
	else:
		lp.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		lp.offset_left = 12
		lp.offset_top = 72
		lp.offset_bottom = -12
		lp.offset_right = 12 + (220 if compact else 290)
	_ui.add_child(lp)
	var sc := ScrollContainer.new()
	if port:
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_list = HBoxContainer.new()
	else:
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_list = VBoxContainer.new()
		_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lp.add_child(sc)
	_list.add_theme_constant_override("separation", 6)
	sc.add_child(_list)
	for d in VehicleCatalog.all():
		var b := Button.new()
		b.custom_minimum_size = Vector2(190, 60) if port else Vector2(0, 60)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", 15 if port else 16)
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.toggle_mode = true
		b.pressed.connect(_select.bind(d.id))
		_list.add_child(b)
		_list_buttons[d.id] = b
	# details + customisation (right; bottom half in portrait)
	var rp := PanelContainer.new()
	if port:
		rp.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		rp.anchor_top = 0.5
		rp.offset_top = 0
		rp.offset_left = 12
		rp.offset_right = -12
		rp.offset_bottom = -12
		# the car fills the gap between the strip and this panel
		stage.portrait_lift = 0.32
	else:
		rp.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		var rw := 330 if compact else 420
		rp.offset_left = -rw - 12
		rp.offset_right = -12
		rp.offset_top = 72
		rp.offset_bottom = -12
	_ui.add_child(rp)
	var rsc := ScrollContainer.new()
	rsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rp.add_child(rsc)
	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rsc.add_child(rv)
	_name = UiTheme.label("", 26)
	_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_name)
	_desc = UiTheme.label("", 15, UiTheme.MUTED)
	_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_desc)
	_stats = VBoxContainer.new()
	_stats.add_theme_constant_override("separation", 4)
	rv.add_child(_stats)
	_action = UiTheme.button("", Vector2(0, 54), 20)
	_action.pressed.connect(_on_action)
	rv.add_child(_action)
	_tabs = TabContainer.new()
	_tabs.custom_minimum_size = Vector2(0, 300)
	_tabs.add_theme_font_size_override("font_size", 15)
	_tabs.clip_tabs = false
	rv.add_child(_tabs)
	var hint := UiTheme.label(tr("GARAGE_HINT"), 13, UiTheme.MUTED)
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -200
	hint.offset_right = 200
	hint.offset_top = -34
	hint.offset_bottom = -10
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.visible = not Settings.portrait     # would sit on the details panel
	_ui.add_child(hint)

func _update_money() -> void:
	_money.text = GameState.format_money(GameState.money) + "   Lv %d" % GameState.level()

func _refresh_list() -> void:
	for d in VehicleCatalog.all():
		var b: Button = _list_buttons[d.id]
		var status := ""
		if d.id == GameState.current_vehicle:
			status = tr("SELECTED")
		elif GameState.owned.has(d.id):
			status = tr("OWNED")
		elif GameState.level() < d.required_level:
			status = "%s (Lv %d)" % [tr("LOCKED"), d.required_level]
		else:
			status = GameState.format_money(d.price)
		b.text = "%s\n%s" % [d.display_name, status]
		b.button_pressed = d.id == _selected_id

func _select(id: String) -> void:
	_selected_id = id
	_refresh_all()

func _refresh_all() -> void:
	_update_money()
	_refresh_list()
	var d := VehicleCatalog.get_data(_selected_id)
	if d == null:
		return
	var owned := GameState.owned.has(d.id)
	var custom := GameState.custom_of(d.id)
	stage.show_car(d, custom)
	_name.text = d.display_name if d.display_name.begins_with(d.brand) else "%s %s" % [d.brand, d.display_name]
	_desc.text = "%s · %s · %s\n%s" % [tr("CAT_" + d.category.to_upper()), d.drive.to_upper(), "%d kg" % int(d.mass), d.description]
	_build_stats(d, custom)
	if d.id == GameState.current_vehicle:
		_action.text = tr("SELECTED")
		_action.disabled = true
	elif owned:
		_action.text = tr("SELECT")
		_action.disabled = false
	elif GameState.level() < d.required_level:
		_action.text = "%s · Lv %d" % [tr("LOCKED"), d.required_level]
		_action.disabled = true
	else:
		_action.text = "%s  %s" % [tr("BUY"), GameState.format_money(d.price)]
		_action.disabled = GameState.money < d.price
	_build_tabs(d, owned)

func _bar(label: String, value: float, bonus: float) -> Control:
	var h := HBoxContainer.new()
	var l := UiTheme.label(label, 15)
	l.custom_minimum_size = Vector2(130, 0)
	h.add_child(l)
	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 1.0
	pb.value = clampf(value + bonus, 0.02, 1.0)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 12)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.add_theme_stylebox_override("background", UiTheme.box(Color(1, 1, 1, 0.1), 6, Color(0, 0, 0, 0), 0, 0))
	pb.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.ACCENT2 if bonus <= 0.001 else UiTheme.ACCENT, 6, Color(0, 0, 0, 0), 0, 0))
	h.add_child(pb)
	return h

func _build_stats(d: VehicleData, custom: Dictionary) -> void:
	for c in _stats.get_children():
		c.queue_free()
	var up: Dictionary = custom.get("upgrades", {})
	var top = d.top_speed_kmh * (1.0 + 0.035 * up.get("engine", 0) + 0.015 * up.get("accel", 0))
	var p2w := d.engine_torque / d.mass
	var accel := clampf((p2w - 0.06) / 0.12, 0.0, 1.0)
	var accel_b := clampf((p2w * (1.0 + 0.12 * up.get("engine", 0)) * (1.0 + 0.09 * up.get("accel", 0)) - 0.06) / 0.12, 0.0, 1.0) - accel
	var hand := clampf((d.grip - 0.8) / 0.5, 0.0, 1.0)
	var brake := clampf((d.brake_force - 0.7) / 0.6, 0.0, 1.0)
	_stats.add_child(UiTheme.label("%s: %d km/h" % [tr("TOP_SPEED"), int(top)], 15, UiTheme.MUTED))
	_stats.add_child(_bar(tr("TOP_SPEED"), (d.top_speed_kmh - 120.0) / 110.0, (top - d.top_speed_kmh) / 110.0))
	_stats.add_child(_bar(tr("ACCEL"), accel, accel_b))
	_stats.add_child(_bar(tr("HANDLING"), hand, 0.07 * up.get("handling", 0) * 1.4))
	_stats.add_child(_bar(tr("BRAKING"), brake, 0.15 * up.get("brakes", 0) * 0.9))

func _on_action() -> void:
	var d := VehicleCatalog.get_data(_selected_id)
	if d == null:
		return
	if GameState.owned.has(d.id):
		GameState.select_vehicle(d.id)
	elif GameState.buy_vehicle(d.id):
		EventBus.notify.emit("%s %s" % [d.display_name, tr("OWNED")], "reward")
	_refresh_all()

# ------------------------------------------------------------------ customisation
func _build_tabs(d: VehicleData, owned: bool) -> void:
	for c in _tabs.get_children():
		_tabs.remove_child(c)
		c.queue_free()
	if not owned:
		var l := UiTheme.label(tr("BUY_TO_CUSTOMISE"), 15, UiTheme.MUTED)
		l.name = tr("BODY")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tabs.add_child(l)
		return
	var custom := GameState.custom_of(d.id)
	# Paint
	var paint := GridContainer.new()
	paint.name = tr("PAINT")
	paint.columns = 6
	for col in GameState.PAINTS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(48, 48)
		var sb := UiTheme.box(col, 24, Color.WHITE if custom["paint"] == col.to_html(false) else Color(1, 1, 1, 0.15), 3)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", UiTheme.box(col.lightened(0.15), 24, UiTheme.ACCENT, 3))
		b.add_theme_stylebox_override("pressed", sb)
		b.tooltip_text = GameState.format_money(GameState.UPGRADE_PRICES_PAINT)
		b.pressed.connect(func(): _custom(d.id, "paint", col.to_html(false), GameState.UPGRADE_PRICES_PAINT))
		paint.add_child(b)
	_tabs.add_child(_wrap(paint, tr("PAINT"), "%s: %s" % [tr("PRICE"), GameState.format_money(GameState.UPGRADE_PRICES_PAINT)]))
	# Wheels
	var wv := VBoxContainer.new()
	var styles := HFlowContainer.new()
	for i in GameState.WHEEL_STYLES:
		var b := UiTheme.button(tr("RIM_%d" % i), Vector2(110, 44), 15)
		b.toggle_mode = true
		b.button_pressed = int(custom["wheel_style"]) == i
		b.pressed.connect(func(): _custom(d.id, "wheel_style", i, GameState.PRICE_WHEELS))
		styles.add_child(b)
	wv.add_child(styles)
	var rims := HFlowContainer.new()
	for rc in RIM_COLORS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(44, 44)
		var c := Color.html(rc)
		b.add_theme_stylebox_override("normal", UiTheme.box(c, 22, Color.WHITE if custom["rim_color"] == rc else Color(1, 1, 1, 0.15), 3))
		b.add_theme_stylebox_override("hover", UiTheme.box(c.lightened(0.15), 22, UiTheme.ACCENT, 3))
		b.pressed.connect(func(): _custom(d.id, "rim_color", rc, GameState.PRICE_WHEELS / 3))
		rims.add_child(b)
	wv.add_child(UiTheme.label(tr("RIM_COLOR"), 15, UiTheme.MUTED))
	wv.add_child(rims)
	_tabs.add_child(_wrap(wv, tr("WHEELS"), "%s: %s" % [tr("PRICE"), GameState.format_money(GameState.PRICE_WHEELS)]))
	# Body
	var bv := VBoxContainer.new()
	bv.add_child(UiTheme.label(tr("SPOILER"), 15, UiTheme.MUTED))
	var sp := HFlowContainer.new()
	for i in GameState.SPOILERS:
		var b := UiTheme.button(tr("SPOILER_%d" % i), Vector2(110, 44), 15)
		b.toggle_mode = true
		b.button_pressed = int(custom["spoiler"]) == i
		b.pressed.connect(func(): _custom(d.id, "spoiler", i, GameState.PRICE_SPOILER if i > 0 else 0))
		sp.add_child(b)
	bv.add_child(sp)
	bv.add_child(UiTheme.label(tr("BODYKIT"), 15, UiTheme.MUTED))
	var bk := HFlowContainer.new()
	for i in GameState.BODYKITS:
		var b := UiTheme.button(tr("KIT_%d" % i), Vector2(110, 44), 15)
		b.toggle_mode = true
		b.button_pressed = int(custom["bodykit"]) == i
		b.pressed.connect(func(): _custom(d.id, "bodykit", i, GameState.PRICE_BODYKIT if i > 0 else 0))
		bk.add_child(b)
	bv.add_child(bk)
	bv.add_child(UiTheme.label(tr("RIDE_HEIGHT"), 15, UiTheme.MUTED))
	var rh := HFlowContainer.new()
	for v in [-1.0, 0.0, 1.0]:
		var b := UiTheme.button(tr(["RIDE_LOW", "RIDE_STOCK", "RIDE_HIGH"][int(v) + 1]), Vector2(110, 44), 15)
		b.toggle_mode = true
		b.button_pressed = is_equal_approx(float(custom["ride_height"]), v)
		b.pressed.connect(func(): _custom(d.id, "ride_height", v, RIDE_PRICE))
		rh.add_child(b)
	bv.add_child(rh)
	_tabs.add_child(_wrap(bv, tr("BODY"), ""))
	# Performance
	var pv := VBoxContainer.new()
	for key in GameState.UPGRADE_KEYS:
		var h := HBoxContainer.new()
		var lvl: int = custom["upgrades"].get(key, 0)
		var l := UiTheme.label("%s  Lv %d/%d" % [tr("UP_" + key.to_upper()), lvl, GameState.MAX_UPGRADE], 16)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		var cost := GameState.upgrade_cost(d.id, key)
		var b := UiTheme.button(tr("MAXED") if cost < 0 else GameState.format_money(cost), Vector2(150, 44), 15)
		b.disabled = cost < 0 or cost > GameState.money
		b.pressed.connect(func():
			if GameState.buy_upgrade(d.id, key):
				EventBus.notify.emit("%s +1" % tr("UP_" + key.to_upper()), "reward")
			_refresh_all())
		h.add_child(b)
		pv.add_child(h)
	var note := UiTheme.label(tr("UPGRADE_NOTE"), 13, UiTheme.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(note)
	_tabs.add_child(_wrap(pv, tr("PERFORMANCE"), ""))

func _wrap(content: Control, tab_name: String, footer: String) -> Control:
	var v := VBoxContainer.new()
	v.name = tab_name
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 10)
	m.add_child(content)
	v.add_child(m)
	if footer != "":
		v.add_child(UiTheme.label(footer, 13, UiTheme.MUTED))
	return v

func _custom(id: String, key: String, value, cost: int) -> void:
	GameState.set_custom(id, key, value, cost)
	var tab := _tabs.current_tab
	_refresh_all()
	_tabs.current_tab = clampi(tab, 0, _tabs.get_tab_count() - 1)

var _toast: Label
func _on_notify(text: String, kind: String) -> void:
	if _toast == null:
		_toast = UiTheme.label("", 20)
		_toast.anchor_left = 0.5
		_toast.anchor_right = 0.5
		_toast.offset_left = -250
		_toast.offset_right = 250
		_toast.offset_top = 80
		_toast.offset_bottom = 110
		_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ui.add_child(_toast)
	_toast.text = text
	_toast.add_theme_color_override("font_color", Color(0.6, 1, 0.5) if kind == "reward" else Color(1, 0.7, 0.4))
	_toast.modulate.a = 1.0
	var tw := _toast.create_tween()
	tw.tween_interval(2.0)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)
	if kind == "reward":
		AudioManager.play_ui("reward", -4.0)
