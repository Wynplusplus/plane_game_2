extends Node
## Registers the game's input actions at startup, so they live in one readable place
## (and can later be rebound from a settings menu) instead of in project.godot.

const KEYS := {
	"pitch_up": [KEY_S],
	"pitch_down": [KEY_W],
	"roll_left": [KEY_A],
	"roll_right": [KEY_D],
	"yaw_left": [KEY_Q],
	"yaw_right": [KEY_E],
	"throttle_up": [KEY_SHIFT],
	"throttle_down": [KEY_CTRL],
	"flaps_down": [KEY_F],
	"flaps_up": [KEY_G],
	"free_look": [KEY_C],
	"camera_next": [KEY_V],
	"control_mode": [KEY_M],
	"reset_flight": [KEY_R],
	"toggle_debug": [KEY_F3],
	"save_recording": [KEY_F8],
	"release_mouse": [KEY_ESCAPE],
}

const MOUSE_BUTTONS := {
	"fire_primary": [MOUSE_BUTTON_LEFT],
	"fire_secondary": [MOUSE_BUTTON_RIGHT],
}

func _init() -> void:
	for action: String in KEYS:
		_ensure(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in MOUSE_BUTTONS:
		_ensure(action)
		for button: MouseButton in MOUSE_BUTTONS[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)

func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.1)
