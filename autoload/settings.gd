extends Node
## Persistent player settings (user://settings.cfg): controls, video, last battle setup and
## key bindings. Applied on load; scenes read the values from here.

const PATH := "user://settings.cfg"

var mouse_sensitivity: float = 1.0      # multiplier on the rig's base sensitivity
var invert_y: bool = false
var fov: float = 70.0
var fullscreen: bool = false
var shadows: bool = true
var clouds: bool = true
var master_volume: float = 0.8
var vsync: bool = true
var msaa: int = 2                       # 0, 2, 4 or 8
var render_scale: float = 1.0           # 0.5 .. 1 (3D resolution; the HUD stays sharp)
var units: String = "metric"            # "metric" (km/h, m) or "imperial" (mph, ft)
var colorblind: bool = false            # blue/orange teams instead of blue/red
var first_run_done: bool = false
var use_imported_models: bool = true      # aircraft models imported from an IL-2 1946 install
## Flight keys in mouse aim: "override" (a key takes over its own axis, the aim stays) or
## "handoff" (any key hands the whole aircraft to the keys, the mouse looks around).
var key_mode: String = "override"
## Mouse aim: the instructor uses a stronger rudder (quicker, more yaw-led aiming).
var stronger_rudder: bool = false
## Mouse aim law: "instructor" (hand-tuned chase law) or "neural" (trained network).
var aim_law: String = "instructor"
## Mouse aim: instructor response, 0 smooth .. 0.5 normal .. 1 sharp.
var instructor_response: float = 0.5
## Gamepad / HOTAS: deadzone, response curve (0 linear .. 1 strong expo), absolute
## throttle axis index (-1 = none; HOTAS throttles are often axis 2) and its inversion.
var joy_deadzone: float = 0.08
var joy_curve: float = 0.4
var joy_throttle_axis: int = -1
var joy_throttle_invert: bool = true
var battle := {"map": "coast", "aircraft": "spitfire_mk5", "enemy_aircraft": "", "bots": 4, "skill": 0.55, "runway_start": false}
## action -> Array of serialized events ({"key": physical keycode} or {"mouse": button}).
var bindings: Dictionary = {}

func _ready() -> void:
	load_settings()
	apply()

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	# Every value is checked: a hand-edited or old file can't put a wrong type in here.
	mouse_sensitivity = clampf(_num(cfg, "controls", "mouse_sensitivity", mouse_sensitivity), 0.1, 5.0)
	invert_y = _flag(cfg, "controls", "invert_y", invert_y)
	fov = clampf(_num(cfg, "video", "fov", fov), 40.0, 110.0)
	fullscreen = _flag(cfg, "video", "fullscreen", fullscreen)
	shadows = _flag(cfg, "video", "shadows", shadows)
	clouds = _flag(cfg, "video", "clouds", clouds)
	vsync = _flag(cfg, "video", "vsync", vsync)
	msaa = int(_num(cfg, "video", "msaa", msaa))
	if not msaa in [0, 2, 4, 8]:
		msaa = 2
	render_scale = clampf(_num(cfg, "video", "render_scale", render_scale), 0.5, 1.0)
	master_volume = clampf(_num(cfg, "audio", "master_volume", master_volume), 0.0, 1.0)
	joy_deadzone = clampf(_num(cfg, "joystick", "deadzone", joy_deadzone), 0.0, 0.5)
	joy_curve = clampf(_num(cfg, "joystick", "curve", joy_curve), 0.0, 1.0)
	joy_throttle_axis = clampi(int(_num(cfg, "joystick", "throttle_axis", joy_throttle_axis)), -1, 15)
	joy_throttle_invert = _flag(cfg, "joystick", "throttle_invert", joy_throttle_invert)
	var u: Variant = cfg.get_value("hud", "units", units)
	units = u if u in ["metric", "imperial"] else "metric"
	colorblind = _flag(cfg, "hud", "colorblind", colorblind)
	first_run_done = _flag(cfg, "game", "first_run_done", first_run_done)
	use_imported_models = _flag(cfg, "video", "use_imported_models", use_imported_models)
	var km: Variant = cfg.get_value("controls", "key_mode", key_mode)
	key_mode = km if km in ["override", "handoff"] else "override"
	var al: Variant = cfg.get_value("controls", "aim_law", aim_law)
	aim_law = al if al in ["instructor", "neural"] else "instructor"
	stronger_rudder = _flag(cfg, "controls", "stronger_rudder", stronger_rudder)
	instructor_response = clampf(_num(cfg, "controls", "instructor_response", instructor_response), 0.0, 1.0)
	var b: Variant = cfg.get_value("game", "battle", {})
	if b is Dictionary:
		for k: Variant in b:
			if k is String and (not battle.has(k) or typeof(b[k]) == typeof(battle[k])):
				battle[k] = b[k]
	var bnd: Variant = cfg.get_value("controls", "bindings", {})
	bindings = bnd if bnd is Dictionary else {}

static func _num(cfg: ConfigFile, s: String, k: String, default: float) -> float:
	var v: Variant = cfg.get_value(s, k, default)
	return float(v) if (v is float or v is int) and is_finite(float(v)) else default

static func _flag(cfg: ConfigFile, s: String, k: String, default: bool) -> bool:
	var v: Variant = cfg.get_value(s, k, default)
	return v if v is bool else default

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "clouds", clouds)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "msaa", msaa)
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("hud", "units", units)
	cfg.set_value("hud", "colorblind", colorblind)
	cfg.set_value("game", "first_run_done", first_run_done)
	cfg.set_value("video", "use_imported_models", use_imported_models)
	cfg.set_value("controls", "key_mode", key_mode)
	cfg.set_value("controls", "aim_law", aim_law)
	cfg.set_value("controls", "stronger_rudder", stronger_rudder)
	cfg.set_value("controls", "instructor_response", instructor_response)
	cfg.set_value("joystick", "deadzone", joy_deadzone)
	cfg.set_value("joystick", "curve", joy_curve)
	cfg.set_value("joystick", "throttle_axis", joy_throttle_axis)
	cfg.set_value("joystick", "throttle_invert", joy_throttle_invert)
	cfg.set_value("game", "battle", battle)
	cfg.set_value("controls", "bindings", bindings)
	cfg.save(PATH)

func apply() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
		var vp := get_tree().root
		vp.msaa_3d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}[msaa]
		vp.scaling_3d_scale = render_scale
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))
	for action: String in InputMap.get_actions():
		if not String(action).begins_with("ui_"):
			InputMap.action_set_deadzone(action, joy_deadzone)
	for action: String in bindings:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			for e: Dictionary in bindings[action]:
				var ev := deserialize(e)
				if ev:
					InputMap.action_add_event(action, ev)

## Rebind an action: the new event replaces the existing ones of the same kind (keyboard,
## mouse or gamepad), the others are kept.
func rebind(action: String, event: InputEvent) -> void:
	var e := serialize(event)
	if e.is_empty():
		return
	var kept: Array = []
	for old in InputMap.action_get_events(action):
		if old.get_class() != event.get_class() and not (old is InputEventJoypadMotion and event is InputEventJoypadButton):
			kept.append(serialize(old))
	kept.append(e)
	bindings[action] = kept
	InputMap.action_erase_events(action)
	for k: Dictionary in kept:
		var ev := deserialize(k)
		if ev:
			InputMap.action_add_event(action, ev)

func reset_bindings() -> void:
	bindings.clear()
	Controls.register_defaults(true)

static func serialize(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		return {"key": code}
	if event is InputEventMouseButton:
		return {"mouse": event.button_index}
	if event is InputEventJoypadButton:
		return {"joy_button": event.button_index}
	if event is InputEventJoypadMotion:
		return {"joy_axis": event.axis, "value": signf(event.axis_value)}
	return {}

static func deserialize(e: Dictionary) -> InputEvent:
	if e.has("key"):
		var k := InputEventKey.new()
		k.physical_keycode = e.key
		return k
	if e.has("mouse"):
		var m := InputEventMouseButton.new()
		m.button_index = e.mouse
		return m
	if e.has("joy_button"):
		var j := InputEventJoypadButton.new()
		j.button_index = e.joy_button
		return j
	if e.has("joy_axis"):
		var a := InputEventJoypadMotion.new()
		a.axis = e.joy_axis
		a.axis_value = e.value
		return a
	return null

## Speed and altitude for the HUD in the chosen units.
func speed_text(ms: float) -> String:
	return "%4d mph" % roundi(ms * 2.23694) if units == "imperial" else "%4d km/h" % roundi(ms * 3.6)

func altitude_text(m: float) -> String:
	return "%5d ft" % roundi(m * 3.28084) if units == "imperial" else "%4d m" % roundi(m)

static func event_text(action: String) -> String:
	var parts: PackedStringArray = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			parts.append(OS.get_keycode_string(ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode))
		elif ev is InputEventMouseButton:
			parts.append(["", "Left mouse", "Right mouse", "Middle mouse", "Wheel up", "Wheel down"][ev.button_index] if ev.button_index <= 5 else "Mouse %d" % ev.button_index)
		elif ev is InputEventJoypadButton:
			parts.append("Pad %d" % ev.button_index)
		elif ev is InputEventJoypadMotion:
			parts.append("Axis %d%s" % [ev.axis, "+" if ev.axis_value > 0 else "-"])
	return ", ".join(parts)
