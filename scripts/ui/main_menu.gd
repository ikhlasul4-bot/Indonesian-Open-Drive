extends Node
## Main menu: Play/Continue, New game, Garage, Settings, Credits, Exit.
## A 3D showroom with the current car sits behind the buttons.

const WORLD_SCENE := "res://scenes/world/game_world.tscn"
const GARAGE_SCENE := "res://scenes/garage/garage.tscn"

var stage: ShowroomStage
var _ui: Control
var _menu: VBoxContainer
var _settings: SettingsPanel
var _credits: PanelContainer
var _confirm: ConfirmationDialog
var _built_portrait := false
var _reloading := false

func _ready() -> void:
	get_tree().paused = false
	stage = ShowroomStage.new()
	add_child(stage)
	var id := GameState.current_vehicle
	var data := VehicleCatalog.get_data(id)
	if data:
		stage.show_car(data, GameState.custom_of(id))
	var layer := CanvasLayer.new()
	add_child(layer)
	_ui = Control.new()
	_ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui.theme = UiTheme.get_theme()
	layer.add_child(_ui)
	# Layout follows the screen: landscape keeps the menu on the left over the
	# car; a short landscape phone gets a tighter column; portrait puts the
	# car on top and the buttons at the bottom, full width.
	var vp := _ui.get_viewport_rect().size
	_built_portrait = Settings.portrait
	var short := vp.y < 600.0 and not _built_portrait
	var grad := TextureRect.new()
	var gt := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.035, 0.05, 0.92))
	g.set_color(1, Color(0.03, 0.035, 0.05, 0.0))
	gt.gradient = g
	if _built_portrait:
		gt.fill_from = Vector2(0, 1)
		gt.fill_to = Vector2(0, 0.25)
		grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	else:
		gt.fill_from = Vector2(0, 0)
		gt.fill_to = Vector2(1, 0)
		grad.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		grad.custom_minimum_size = Vector2(620, 0)
		grad.offset_right = 620.0
	grad.texture = gt
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(grad)
	var margin := MarginContainer.new()
	if _built_portrait:
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 32)
		margin.add_theme_constant_override("margin_right", 32)
		margin.add_theme_constant_override("margin_top", 24)
		margin.add_theme_constant_override("margin_bottom", 36)
	else:
		margin.set_anchors_preset(Control.PRESET_LEFT_WIDE)
		margin.add_theme_constant_override("margin_left", 40 if short else 56)
		margin.add_theme_constant_override("margin_top", 14 if short else 40)
		margin.add_theme_constant_override("margin_bottom", 12 if short else 30)
	_ui.add_child(margin)
	# scrolls only if a very small screen still cannot fit it
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	_menu = VBoxContainer.new()
	_menu.alignment = BoxContainer.ALIGNMENT_END if _built_portrait else BoxContainer.ALIGNMENT_CENTER
	_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu.add_theme_constant_override("separation", 7 if short else 12)
	scroll.add_child(_menu)
	var title := UiTheme.label("INDONESIAN OPEN ROAD" if short else "INDONESIAN\nOPEN ROAD", 34 if short else 52, Color.WHITE)
	_menu.add_child(title)
	var bar := ColorRect.new()
	bar.color = UiTheme.ACCENT
	bar.custom_minimum_size = Vector2(120, 5)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_menu.add_child(bar)
	var tag := UiTheme.label(tr("TAGLINE"), 16 if short else 18, UiTheme.MUTED)
	tag.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_menu.add_child(tag)
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 2 if short else 18)
	_menu.add_child(sp)
	var bw := 0.0 if _built_portrait else 300.0     # portrait: buttons fill the width
	var bh := 46.0 if short else 50.0
	var has_save := SaveSystem.has_save()
	var play := UiTheme.button(tr("CONTINUE") if has_save else tr("PLAY"), Vector2(bw, bh + 6.0), 22)
	play.pressed.connect(_play)
	_menu.add_child(play)
	if has_save:
		var newg := UiTheme.button(tr("NEW_GAME"), Vector2(bw, bh))
		newg.pressed.connect(func(): _confirm.popup_centered())
		_menu.add_child(newg)
	var garage := UiTheme.button(tr("GARAGE"), Vector2(bw, bh))
	garage.pressed.connect(func(): get_tree().change_scene_to_file.call_deferred(GARAGE_SCENE))
	_menu.add_child(garage)
	var settings := UiTheme.button(tr("SETTINGS"), Vector2(bw, bh))
	settings.pressed.connect(_open_settings)
	_menu.add_child(settings)
	var credits := UiTheme.button(tr("CREDITS"), Vector2(bw, bh))
	credits.pressed.connect(func():
		_menu.visible = false
		_credits.visible = true)
	_menu.add_child(credits)
	# Exit only where an app can actually quit (not inside a browser tab).
	if not OS.has_feature("web"):
		var exit := UiTheme.button(tr("EXIT"), Vector2(bw, bh))
		exit.pressed.connect(func():
			GameState.save_game()
			get_tree().quit())
		_menu.add_child(exit)
	var info := UiTheme.label("%s · Lv %d" % [GameState.format_money(GameState.money), GameState.level()], 16, UiTheme.MUTED)
	_menu.add_child(info)
	# portrait: lift the car into the free space above the buttons
	stage.portrait_lift = 0.5
	Settings.screen_changed.connect(_on_screen_changed)
	# Settings & credits overlays
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(center)
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(func():
		get_tree().reload_current_scene())   # rebuild texts in the chosen language
	center.add_child(_settings)
	_credits = PanelContainer.new()
	_credits.visible = false
	center.add_child(_credits)
	var cv := VBoxContainer.new()
	_credits.add_child(cv)
	var ct := UiTheme.label(tr("CREDITS"), 30, UiTheme.ACCENT)
	cv.add_child(ct)
	var body := UiTheme.label(tr("CREDITS_BODY"), 17)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(min(640.0, _ui.get_viewport_rect().size.x - 60.0), 0)
	cv.add_child(body)
	var back := UiTheme.button(tr("BACK"), Vector2(160, 46))
	back.pressed.connect(func():
		_credits.visible = false
		_menu.visible = true
		play.grab_focus())
	cv.add_child(back)
	_confirm = ConfirmationDialog.new()
	_confirm.dialog_text = tr("NEW_GAME_CONFIRM")
	_confirm.ok_button_text = tr("NEW_GAME")
	_confirm.cancel_button_text = tr("BACK")
	_confirm.confirmed.connect(func():
		GameState.reset_progress()
		get_tree().change_scene_to_file.call_deferred(WORLD_SCENE))
	_ui.add_child(_confirm)
	play.grab_focus()
	AudioManager.start_music()
	# dev screenshots: --open=settings / --open=credits
	for a in OS.get_cmdline_user_args():
		if a == "--open=settings":
			_open_settings.call_deferred()
		elif a == "--open=credits":
			credits.pressed.emit.call_deferred()

## Turning the phone rebuilds the menu in the other layout.
func _on_screen_changed() -> void:
	if Settings.portrait != _built_portrait and not _settings.visible and not _reloading:
		# one resize can report several size changes: reload only once
		_reloading = true
		get_tree().reload_current_scene.call_deferred()

func _play() -> void:
	get_tree().change_scene_to_file.call_deferred(WORLD_SCENE)

func _open_settings() -> void:
	_menu.visible = false
	_settings.visible = true

func _unhandled_input(event: InputEvent) -> void:
	if _credits.visible and event.is_action_pressed("ui_cancel"):
		_credits.visible = false
		_menu.visible = true
