class_name TouchControls
extends CanvasLayer
## Android / touchscreen driving layout.
##  Lower-left : steer left / steer right (large).
##  Lower-right: gas (tall) and brake, handbrake above.
##  Small row  : horn, lights, reset.
## Full multitouch: every finger is tracked by index, holding a button keeps
## its action pressed, sliding a finger between buttons hands over cleanly.

class TButton:
	var action := ""
	var icon: Texture2D
	var icon_src := Rect2()       # region of the shared icon atlas
	var rect := Rect2()
	var round := false
	var color := Color(1, 1, 1)
	var pressed := false
	var one_shot := false     # e.g. horn holds, reset taps

var root: Control
var buttons: Array = []
var _fingers: Dictionary = {}     # index -> TButton
var _mouse_btn: TButton = null
var _canvas: Control
var _atlas: ImageTexture          # all icons in one texture: one batched draw
## Height the controls take up from the bottom edge (HUD keeps clear of it).
var controls_top := 0.0

func _ready() -> void:
	layer = 6
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_buttons)
	add_child(_canvas)
	_make("steer_left", "left", Color(0.85, 0.9, 1.0))
	_make("steer_right", "right", Color(0.85, 0.9, 1.0))
	_make("accelerate", "gas", Color(0.55, 1.0, 0.6))
	_make("brake", "brake", Color(1.0, 0.55, 0.5))
	_make("handbrake", "handbrake", Color(1.0, 0.85, 0.45))
	_make("horn", "horn", Color(1, 1, 1), true)
	_make("headlights", "lights", Color(1, 1, 0.8), true)
	_make("reset_vehicle", "reset", Color(1, 1, 1), true)
	_build_atlas()
	get_viewport().size_changed.connect(_layout)
	Settings.screen_changed.connect(_layout)
	EventBus.settings_applied.connect(_on_settings)
	_on_settings()

func _make(action: String, icon_name: String, col: Color, small := false) -> void:
	var b := TButton.new()
	b.action = action
	b.icon = UiIcons.get_icon(icon_name, 96 if not small else 64)
	b.color = col
	b.round = small or action == "handbrake"
	buttons.append(b)

## Packs the button icons side by side into one texture, so the whole control
## set costs a handful of draw calls instead of one per icon.
func _build_atlas() -> void:
	var x := 0
	var h := 0
	var imgs: Array = []
	for b in buttons:
		var img: Image = b.icon.get_image()
		img.convert(Image.FORMAT_RGBA8)
		imgs.append(img)
		b.icon_src = Rect2(x, 0, img.get_width(), img.get_height())
		x += img.get_width() + 2
		h = maxi(h, img.get_height())
	var atlas := Image.create(x, h, false, Image.FORMAT_RGBA8)
	for i in buttons.size():
		var img: Image = imgs[i]
		atlas.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(buttons[i].icon_src.position))
	_atlas = ImageTexture.create_from_image(atlas)

func _on_settings() -> void:
	visible = Settings.touch_controls_wanted()
	if not visible:
		_release_all()
	_layout()

func _layout() -> void:
	var vp := get_viewport().get_visible_rect().size
	# Sized from the screen's short side, so phones (whose UI canvas is
	# smaller, see Settings) get big thumb-sized buttons; the two clusters
	# (606 units wide) must still fit side by side on a phone held upright.
	var s := minf(minf(vp.x, vp.y) / 560.0 * Settings.touch_scale, (vp.x - 24.0) / 606.0)
	s = maxf(s, 0.4)
	var m := 22.0 * s
	var big := 132.0 * s
	var gap := 18.0 * s
	for b in buttons:
		match b.action:
			"steer_left":
				b.rect = Rect2(m, vp.y - m - big, big, big)
			"steer_right":
				b.rect = Rect2(m + big + gap, vp.y - m - big, big, big)
			"accelerate":
				b.rect = Rect2(vp.x - m - big * 0.9, vp.y - m - big * 1.55, big * 0.9, big * 1.55)
			"brake":
				b.rect = Rect2(vp.x - m - big * 0.9 - gap - big * 0.95, vp.y - m - big * 0.95, big * 0.95, big * 0.95)
			"handbrake":
				var hs := big * 0.62
				b.rect = Rect2(vp.x - m - big * 0.9 - gap - big * 0.95 + (big * 0.95 - hs) * 0.5, vp.y - m - big * 0.95 - gap - hs, hs, hs)
			"horn":
				b.rect = Rect2(m + big + gap + big * 0.5 - 30.0 * s, vp.y - m - big - gap - 60.0 * s, 60.0 * s, 60.0 * s)
			"headlights":
				b.rect = Rect2(m, vp.y - m - big - gap - 60.0 * s, 60.0 * s, 60.0 * s)
			"reset_vehicle":
				b.rect = Rect2(m + 60.0 * s + gap, vp.y - m - big - gap - 60.0 * s, 60.0 * s, 60.0 * s)
	controls_top = 0.0
	for b in buttons:
		controls_top = maxf(controls_top, vp.y - b.rect.position.y)
	_canvas.queue_redraw()

func _button_at(p: Vector2) -> TButton:
	for b in buttons:
		# generous hit area (+12 px) for thumbs
		if b.rect.grow(12.0).has_point(p):
			return b
	return null

func _press(b: TButton) -> void:
	if b == null or b.pressed:
		return
	b.pressed = true
	Input.action_press(b.action, 1.0)
	_canvas.queue_redraw()

func _release(b: TButton) -> void:
	if b == null or not b.pressed:
		return
	# Only release if no other finger still holds it.
	for f in _fingers.values():
		if f == b:
			return
	if _mouse_btn == b:
		return
	b.pressed = false
	Input.action_release(b.action)
	_canvas.queue_redraw()

func _release_all() -> void:
	_fingers.clear()
	_mouse_btn = null
	for b in buttons:
		if b.pressed:
			b.pressed = false
			Input.action_release(b.action)
	if _canvas:
		_canvas.queue_redraw()

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var b := _button_at(event.position)
			if b:
				_fingers[event.index] = b
				_press(b)
				get_viewport().set_input_as_handled()
		else:
			if _fingers.has(event.index):
				var b: TButton = _fingers[event.index]
				_fingers.erase(event.index)
				_release(b)
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _fingers.has(event.index):
			var old: TButton = _fingers[event.index]
			var now := _button_at(event.position)
			# Sliding between steer buttons / pedals switches action.
			if now != old:
				if now == null:
					_fingers.erase(event.index)
				else:
					_fingers[event.index] = now
				_release(old)
				_press(now)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# Mouse testing on desktop (emulated touch events are ignored here).
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if event.pressed:
			var b := _button_at(event.position)
			if b:
				_mouse_btn = b
				_press(b)
				get_viewport().set_input_as_handled()
		elif _mouse_btn:
			var b := _mouse_btn
			_mouse_btn = null
			_release(b)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_release_all()

func _draw_buttons() -> void:
	for b in buttons:
		var r: Rect2 = b.rect
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.06, 0.08, 0.42) if not b.pressed else Color(b.color.r, b.color.g, b.color.b, 0.5)
		sb.border_color = Color(b.color.r, b.color.g, b.color.b, 0.75 if b.pressed else 0.4)
		sb.set_border_width_all(3)
		sb.anti_aliasing = true
		# round buttons are a box with fully rounded corners: one draw each
		var rad := minf(r.size.x, r.size.y) * (0.5 if b.round else 0.22)
		sb.set_corner_radius_all(int(rad))
		sb.corner_detail = 12
		_canvas.draw_style_box(sb, r)
	for b in buttons:
		var r: Rect2 = b.rect
		var isz := minf(r.size.x, r.size.y) * 0.62
		var ir := Rect2(r.get_center() - Vector2(isz, isz) * 0.5, Vector2(isz, isz))
		_canvas.draw_texture_rect_region(_atlas, ir, b.icon_src, Color(b.color.r, b.color.g, b.color.b, 0.95 if b.pressed else 0.8))
