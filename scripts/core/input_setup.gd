class_name InputSetup
extends RefCounted
## Registers all input actions at runtime so the bindings live in code
## (readable, diffable) rather than as serialized objects in project.godot.

const BINDINGS := {
	"accelerate": [KEY_W, KEY_UP],
	"brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT],
	"steer_right": [KEY_D, KEY_RIGHT],
	"handbrake": [KEY_SPACE],
	"camera_cycle": [KEY_C],
	"pause": [KEY_ESCAPE, KEY_P],
	"horn": [KEY_H],
	"indicator_left": [KEY_Q],
	"indicator_right": [KEY_E],
	"hazards": [KEY_X],
	"headlights": [KEY_L],
	"reset_vehicle": [KEY_R],
	"music_next": [KEY_N],
	"music_toggle": [KEY_M],
	"toggle_map": [KEY_TAB],
}

const PAD_BUTTONS := {
	"handbrake": [JOY_BUTTON_A],
	"camera_cycle": [JOY_BUTTON_Y],
	"pause": [JOY_BUTTON_START],
	"horn": [JOY_BUTTON_LEFT_STICK],
	"reset_vehicle": [JOY_BUTTON_BACK],
}

static func setup() -> void:
	for action in BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		for key in BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action in PAD_BUTTONS:
		for b in PAD_BUTTONS[action]:
			var jb := InputEventJoypadButton.new()
			jb.button_index = b
			InputMap.action_add_event(action, jb)
	# Analog triggers / stick for gamepads.
	_add_axis("accelerate", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_add_axis("brake", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_add_axis("steer_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis("steer_right", JOY_AXIS_LEFT_X, 1.0)

static func _add_axis(action: String, axis: int, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)
