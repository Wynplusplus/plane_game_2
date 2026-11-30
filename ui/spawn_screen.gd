class_name SpawnScreen
extends Control
## Network games: before each match the player picks an aircraft from the ones the server
## allows for their team. The last choice is preselected and taken automatically when the
## countdown runs out.

signal chosen(spec_id: String)

const ACCENT := Color(0.85, 0.9, 0.95)

var _title: Label
var _info: Label
var _list: VBoxContainer
var _countdown: Label
var _selected := ""
var _time_left := 0.0
var _ids: Array = []
var _names: Dictionary = {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	panel.position = Vector2(60, 120)
	panel.custom_minimum_size = Vector2(380, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.1, 0.85)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 24)
	col.add_child(_title)
	_info = Label.new()
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size = Vector2(340, 0)
	_info.add_theme_color_override("font_color", ACCENT)
	col.add_child(_info)
	_list = VBoxContainer.new()
	col.add_child(_list)
	_countdown = Label.new()
	_countdown.add_theme_color_override("font_color", ACCENT)
	col.add_child(_countdown)
	hide()

## Shows the choice. `delay` < 0 waits for a click; 0 takes `preferred` at once.
func open(map_name: String, team: int, ids: Array, preferred: String, delay: float, motd := "") -> void:
	_ids = ids
	_title.text = map_name
	_info.text = ("Team %s.  %s" % ["blue" if team == 0 else "red", motd]).strip_edges()
	for c in _list.get_children():
		c.queue_free()
	for id: String in ids:
		_names[id] = Content.aircraft(id).display_name
		var b := Button.new()
		b.text = _names[id]
		b.toggle_mode = true
		b.pressed.connect(func(): _pick(id, true))
		b.set_meta("id", id)
		_list.add_child(b)
	_pick(preferred if preferred in ids else ids[0], false)
	_time_left = delay
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if delay == 0.0:
		_confirm()

func _pick(id: String, confirm: bool) -> void:
	_selected = id
	for b in _list.get_children():
		if b.has_meta("id"):
			(b as Button).button_pressed = b.get_meta("id") == id
	if confirm:
		_confirm()

func _confirm() -> void:
	if not visible:
		return
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	chosen.emit(_selected)

func _process(delta: float) -> void:
	if not visible or _time_left < 0.0:
		_countdown.text = "Click an aircraft to fly it" if visible else ""
		return
	_time_left -= delta
	_countdown.text = "Click an aircraft, or flying the %s in %d s" % [_names.get(_selected, _selected), ceili(maxf(_time_left, 0.0))]
	if _time_left <= 0.0:
		_confirm()
