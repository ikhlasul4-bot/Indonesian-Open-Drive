class_name LoadingScreen
extends CanvasLayer
## Simple loading overlay with real progress and rotating driving tips.

const TIPS := [
	["Indonesia drives on the left: keep to the left lane and overtake on the right.", "Indonesia berkendara di kiri: tetap di lajur kiri, menyalip dari kanan."],
	["Wet roads reduce grip. Brake earlier when the rain starts.", "Jalan basah mengurangi cengkeraman. Mengerem lebih awal saat hujan."],
	["Press C (or the camera button) to switch between chase, cockpit and cinematic views.", "Tekan C (atau tombol kamera) untuk berganti sudut pandang."],
	["Explore landmarks and finish challenges to earn money for new cars and upgrades.", "Jelajahi landmark dan selesaikan tantangan untuk membeli mobil dan upgrade."],
	["Drop your own .ogg or .mp3 files into assets/audio/music to add songs.", "Tambahkan lagu .ogg atau .mp3 ke assets/audio/music."],
]

var _bar: ProgressBar
var _label: Label
var _tip: Label
var _t := 0.0
var _tip_i := 0

func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiTheme.get_theme()
	add_child(root)
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.05, 0.06, 0.08)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(minf(640.0, root.get_viewport_rect().size.x - 40.0), 0)
	v.add_theme_constant_override("separation", 16)
	center.add_child(v)
	var title := UiTheme.label("INDONESIAN OPEN ROAD", 40, UiTheme.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	_label = UiTheme.label("", 18, UiTheme.MUTED)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_label)
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 14)
	_bar.add_theme_stylebox_override("background", UiTheme.box(Color(1, 1, 1, 0.1), 7, Color(0, 0, 0, 0), 0, 0))
	_bar.add_theme_stylebox_override("fill", UiTheme.box(UiTheme.ACCENT, 7, Color(0, 0, 0, 0), 0, 0))
	v.add_child(_bar)
	_tip = UiTheme.label("", 16)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_tip)
	_tip_i = randi() % TIPS.size()
	_show_tip()

func _show_tip() -> void:
	var idx := 1 if Settings.language == "id" else 0
	_tip.text = TIPS[_tip_i][idx]

func _process(delta: float) -> void:
	_t += delta
	if _t > 5.0:
		_t = 0.0
		_tip_i = (_tip_i + 1) % TIPS.size()
		_show_tip()

func set_progress(f: float, text: String) -> void:
	_bar.value = f
	_label.text = "%s  %d%%" % [text, int(f * 100.0)]

func finish() -> void:
	var tw := create_tween()
	for c in get_children():
		if c is CanvasItem:
			tw.parallel().tween_property(c, "modulate:a", 0.0, 0.6)
	tw.tween_callback(queue_free)
