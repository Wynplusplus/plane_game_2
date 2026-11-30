class_name PauseMenu
extends Control
## Esc in a battle: resume, quick settings (mouse, field of view, volume), the controls
## and leaving. Offline the battle pauses; in a network game it keeps running.

signal leave_requested

const ACTIONS := [
	["Aim", "mouse"], ["Fire guns", "fire_primary"], ["Secondary weapons", "fire_secondary"],
	["Throttle up / down", "throttle_up", "throttle_down"], ["Pitch", "pitch_up", "pitch_down"],
	["Roll", "roll_left", "roll_right"], ["Yaw", "yaw_left", "yaw_right"], ["Flaps", "flaps_cycle"],
	["Landing gear", "gear"], ["Wheel brakes", "brake"], ["Free look", "free_look"], ["Zoom", "zoom"],
	["Camera view", "camera_next"], ["Mouse aim / direct", "control_mode"], ["Scoreboard", "scoreboard"],
	["Chat / team chat", "chat", "chat_team"], ["Save replay", "save_replay"],
]

var pauses_game := true
var _settings: Node
var rig: MouseAimRig
var _title: Label
var _extra: VBoxContainer
var _pending: Array = []

## An extra button for the scene (e.g. free flight's "Change aircraft").
func add_button(text: String, cb: Callable) -> void:
	if _extra == null:
		_pending.append([text, cb])
	else:
		_extra.add_child(_button(text, cb))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings = get_node_or_null("/root/Settings")
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var panel := PanelContainer.new()
	panel.position = Vector2(80, 80)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.11, 0.94)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	panel.add_child(cols)
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Paused"
	title.add_theme_font_size_override("font_size", 28)
	_title = title
	left.add_child(title)
	left.add_child(_button("Resume", close))
	if _settings:
		left.add_child(_slider("Mouse sensitivity", 0.3, 3.0, _settings.mouse_sensitivity, func(v): _settings.mouse_sensitivity = v))
		left.add_child(_slider("Field of view", 55.0, 90.0, _settings.fov, func(v): _settings.fov = v; if rig: rig.camera.fov = v))
		left.add_child(_slider("Volume", 0.0, 1.0, _settings.master_volume, func(v): _settings.master_volume = v; _settings.apply()))
		left.add_child(_slider("Instructor response (smooth .. sharp)", 0.0, 1.0, _settings.instructor_response, func(v): _settings.instructor_response = v))
		var law := CheckBox.new()
		law.text = "Neural network mouse aim"
		law.button_pressed = _settings.aim_law == "neural"
		law.toggled.connect(func(on): _settings.aim_law = "neural" if on else "instructor")
		left.add_child(law)
		var rudder := CheckBox.new()
		rudder.text = "Stronger rudder in mouse aim"
		rudder.button_pressed = _settings.stronger_rudder
		rudder.toggled.connect(func(on): _settings.stronger_rudder = on)
		left.add_child(rudder)
	_extra = VBoxContainer.new()
	_extra.add_theme_constant_override("separation", 8)
	left.add_child(_extra)
	left.add_child(Control.new())
	left.add_child(_button("Leave", func(): leave_requested.emit()))
	cols.add_child(left)
	var right := VBoxContainer.new()
	var h := Label.new()
	h.text = "Controls"
	h.add_theme_font_size_override("font_size", 20)
	right.add_child(h)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	for a: Array in ACTIONS:
		var name_l := Label.new()
		name_l.text = a[0]
		grid.add_child(name_l)
		var keys := Label.new()
		keys.modulate = Color(0.75, 0.85, 1.0)
		if a[1] == "mouse":
			keys.text = "Mouse"
		else:
			keys.text = " / ".join(a.slice(1).map(func(act): return Settings.event_text(act) if InputMap.has_action(act) else "-"))
		grid.add_child(keys)
	right.add_child(grid)
	cols.add_child(right)
	for p in _pending:
		_extra.add_child(_button(p[0], p[1]))
	_pending.clear()
	hide()

func open() -> void:
	_title.text = "Paused" if pauses_game else "Menu (the battle goes on)"
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if pauses_game:
		get_tree().paused = true

func close() -> void:
	hide()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _settings:
		_settings.save_settings()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 36)
	b.pressed.connect(cb)
	return b

func _slider(text: String, lo: float, hi: float, value: float, cb: Callable) -> Control:
	var box := VBoxContainer.new()
	var l := Label.new()
	l.text = text
	box.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.01
	s.value = value
	s.value_changed.connect(cb)
	box.add_child(s)
	return box
