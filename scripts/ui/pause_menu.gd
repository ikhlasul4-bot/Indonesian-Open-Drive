class_name PauseMenu
extends CanvasLayer
## Pause overlay: resume, reset vehicle, settings, garage, main menu.

signal resume_requested
signal garage_requested
signal main_menu_requested
signal reset_requested

var _root: Control
var _menu: VBoxContainer
var _settings: SettingsPanel
var _stats: Label

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiTheme.get_theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.05, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	_menu = VBoxContainer.new()
	_menu.add_theme_constant_override("separation", 12)
	panel.add_child(_menu)
	var title := UiTheme.label(tr("PAUSED"), 34, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(title)
	_stats = UiTheme.label("", 15, UiTheme.MUTED)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(_stats)
	var b_resume := UiTheme.button(tr("RESUME"), Vector2(300, 56))
	b_resume.pressed.connect(func(): resume_requested.emit())
	_menu.add_child(b_resume)
	var b_reset := UiTheme.button(tr("RESET"), Vector2(300, 56))
	b_reset.pressed.connect(func(): reset_requested.emit())
	_menu.add_child(b_reset)
	var b_set := UiTheme.button(tr("SETTINGS"), Vector2(300, 56))
	b_set.pressed.connect(_open_settings)
	_menu.add_child(b_set)
	var b_gar := UiTheme.button(tr("GARAGE"), Vector2(300, 56))
	b_gar.pressed.connect(func(): garage_requested.emit())
	_menu.add_child(b_gar)
	var b_main := UiTheme.button(tr("MAIN_MENU"), Vector2(300, 56))
	b_main.pressed.connect(func(): main_menu_requested.emit())
	_menu.add_child(b_main)
	_settings = SettingsPanel.new()
	_settings.visible = false
	_settings.closed.connect(_close_settings)
	center.add_child(_settings)
	visible = false
	b_resume.grab_focus.call_deferred()

func open() -> void:
	visible = true
	_menu.get_parent().visible = true
	_settings.visible = false
	_stats.text = "%s · %s: %.1f km · Lv %d" % [GameState.format_money(GameState.money), tr("DISTANCE"), GameState.distance_m / 1000.0, GameState.level()]
	(_menu.get_child(2) as Button).grab_focus()

func close() -> void:
	visible = false

func _open_settings() -> void:
	_menu.get_parent().visible = false
	_settings.visible = true

func _close_settings() -> void:
	_settings.visible = false
	_menu.get_parent().visible = true
	(_menu.get_child(2) as Button).grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if visible and not _settings.visible and event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		resume_requested.emit()

func is_in_settings() -> bool:
	return _settings.visible
