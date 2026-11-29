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
var battle := {"aircraft": "spitfire_mk5", "enemy_aircraft": "", "bots": 4, "skill": 0.55, "runway_start": false}
## action -> Array of serialized events ({"key": physical keycode} or {"mouse": button}).
var bindings: Dictionary = {}

func _ready() -> void:
	load_settings()
	apply()

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	mouse_sensitivity = cfg.get_value("controls", "mouse_sensitivity", mouse_sensitivity)
	invert_y = cfg.get_value("controls", "invert_y", invert_y)
	fov = cfg.get_value("video", "fov", fov)
	fullscreen = cfg.get_value("video", "fullscreen", fullscreen)
	shadows = cfg.get_value("video", "shadows", shadows)
	clouds = cfg.get_value("video", "clouds", clouds)
	master_volume = cfg.get_value("audio", "master_volume", master_volume)
	var b: Dictionary = cfg.get_value("game", "battle", {})
	battle.merge(b, true)
	bindings = cfg.get_value("controls", "bindings", {})

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "clouds", clouds)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("game", "battle", battle)
	cfg.set_value("controls", "bindings", bindings)
	cfg.save(PATH)

func apply() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(master_volume, 0.0001)))
	for action: String in bindings:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			for e: Dictionary in bindings[action]:
				var ev := deserialize(e)
				if ev:
					InputMap.action_add_event(action, ev)

## Rebind an action to a single event (replaces its existing events).
func rebind(action: String, event: InputEvent) -> void:
	var e := serialize(event)
	if e.is_empty():
		return
	bindings[action] = [e]
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, deserialize(e))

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
	return null

static func event_text(action: String) -> String:
	var parts: PackedStringArray = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			parts.append(OS.get_keycode_string(ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode))
		elif ev is InputEventMouseButton:
			parts.append(["", "Left mouse", "Right mouse", "Middle mouse", "Wheel up", "Wheel down"][ev.button_index] if ev.button_index <= 5 else "Mouse %d" % ev.button_index)
		elif ev is InputEventJoypadButton:
			parts.append("Pad %d" % ev.button_index)
	return ", ".join(parts)
