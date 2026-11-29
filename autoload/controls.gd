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
	"flaps_cycle": [KEY_F],
	"gear": [KEY_G],
	"brake": [KEY_B],
	"free_look": [KEY_C],
	"camera_next": [KEY_V],
	"control_mode": [KEY_M],
	"instructor_law": [KEY_N],
	"reset_flight": [KEY_R],
	"spawn_target": [KEY_T],
	"toggle_debug": [KEY_F3],
	"save_recording": [KEY_F8],
	"fire_secondary": [KEY_SPACE],
	"release_mouse": [KEY_ESCAPE],
	"next_target": [KEY_TAB],
	"replay_pause": [KEY_P],
	"save_replay": [KEY_F9],
	"scoreboard": [KEY_TAB],
	"chat": [KEY_ENTER],
	"chat_team": [KEY_Y],
}

const MOUSE_BUTTONS := {
	"fire_primary": [MOUSE_BUTTON_LEFT],
	"zoom": [MOUSE_BUTTON_RIGHT],
	"flaps_down": [MOUSE_BUTTON_WHEEL_DOWN],
	"flaps_up": [MOUSE_BUTTON_WHEEL_UP],
}

## Gamepad / HOTAS defaults (axis, direction). Stick forward = nose down.
const JOY_AXES := {
	"pitch_down": [JOY_AXIS_LEFT_Y, -1.0],
	"pitch_up": [JOY_AXIS_LEFT_Y, 1.0],
	"roll_left": [JOY_AXIS_LEFT_X, -1.0],
	"roll_right": [JOY_AXIS_LEFT_X, 1.0],
	"yaw_left": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	"yaw_right": [JOY_AXIS_TRIGGER_RIGHT, 1.0],
	"aim_left": [JOY_AXIS_RIGHT_X, -1.0],
	"aim_right": [JOY_AXIS_RIGHT_X, 1.0],
	"aim_up": [JOY_AXIS_RIGHT_Y, -1.0],
	"aim_down": [JOY_AXIS_RIGHT_Y, 1.0],
}
const JOY_BUTTONS := {
	"fire_primary": [JOY_BUTTON_RIGHT_SHOULDER],
	"fire_secondary": [JOY_BUTTON_LEFT_SHOULDER],
	"throttle_up": [JOY_BUTTON_DPAD_UP],
	"throttle_down": [JOY_BUTTON_DPAD_DOWN],
	"flaps_cycle": [JOY_BUTTON_X],
	"gear": [JOY_BUTTON_Y],
	"brake": [JOY_BUTTON_B],
	"camera_next": [JOY_BUTTON_BACK],
	"free_look": [JOY_BUTTON_RIGHT_STICK],
	"zoom": [JOY_BUTTON_LEFT_STICK],
	"next_target": [JOY_BUTTON_DPAD_RIGHT],
}

func _init() -> void:
	register_defaults(false)

## Registers the default events; with `reset`, existing events are replaced first.
func register_defaults(reset: bool) -> void:
	for action: String in KEYS:
		_ensure(action)
		if reset:
			InputMap.action_erase_events(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for action: String in MOUSE_BUTTONS:
		_ensure(action)
		if reset:
			InputMap.action_erase_events(action)
		for button: MouseButton in MOUSE_BUTTONS[action]:
			var ev := InputEventMouseButton.new()
			ev.button_index = button
			InputMap.action_add_event(action, ev)

	for action: String in JOY_AXES:
		_ensure(action)
		if reset and not KEYS.has(action):
			InputMap.action_erase_events(action)
		var m := InputEventJoypadMotion.new()
		m.axis = JOY_AXES[action][0]
		m.axis_value = JOY_AXES[action][1]
		InputMap.action_add_event(action, m)
	for action: String in JOY_BUTTONS:
		_ensure(action)
		for button: JoyButton in JOY_BUTTONS[action]:
			var b := InputEventJoypadButton.new()
			b.button_index = button
			InputMap.action_add_event(action, b)

func _ensure(action: String) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.1)
