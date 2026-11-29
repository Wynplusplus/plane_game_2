class_name Hud
extends Control
## Flight HUD drawn in screen space: aim circle, nose cross, flight-path marker and a
## compact instrument readout. F3 toggles a debug block for flight-model work.

const FAR := 1500.0
const COL := Color(0.92, 0.95, 0.9, 0.9)
const COL_NOSE := Color(0.55, 1.0, 0.55, 0.95)
const COL_WARN := Color(1.0, 0.45, 0.3, 1.0)

var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var show_debug: bool = false
var message: String = ""
var _flash_text: String = ""
var _flash_until: int = 0

## Shows a short notice for two seconds.
func flash(text: String) -> void:
	_flash_text = text
	_flash_until = Time.get_ticks_msec() + 2000
var _font: Font

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		show_debug = not show_debug

func _process(_delta: float) -> void:
	queue_redraw()

func _project(world_pos: Vector3) -> Variant:
	var cam := rig.camera
	if cam.is_position_behind(world_pos):
		return null
	return cam.unproject_position(world_pos)

func _draw() -> void:
	if aircraft == null or not is_instance_valid(aircraft) or rig == null:
		_text(Vector2(24, 40), message, COL_WARN, 22)
		return
	var t := aircraft.get_global_transform_interpolated()
	if controller.mouse_aim:
		var aim = _project(t.origin + rig.aim_direction() * FAR)
		if aim != null:
			draw_arc(aim, 11.0, 0.0, TAU, 32, COL, 2.0)
	var nose = _project(t.origin - t.basis.z * FAR)
	if nose != null:
		draw_line(nose - Vector2(9, 0), nose + Vector2(9, 0), COL_NOSE, 2.0)
		draw_line(nose - Vector2(0, 9), nose + Vector2(0, 9), COL_NOSE, 2.0)
	if aircraft.linear_velocity.length() > 5.0:
		var fpm = _project(t.origin + aircraft.linear_velocity.normalized() * FAR)
		if fpm != null:
			draw_arc(fpm, 5.0, 0.0, TAU, 16, COL_NOSE, 1.5)
			draw_line(fpm + Vector2(5, 0), fpm + Vector2(14, 0), COL_NOSE, 1.5)
			draw_line(fpm - Vector2(5, 0), fpm - Vector2(14, 0), COL_NOSE, 1.5)
			draw_line(fpm - Vector2(0, 5), fpm - Vector2(0, 11), COL_NOSE, 1.5)

	var thr := aircraft.pilot.throttle
	var thr_text := "WEP" if thr > 1.0 else "%d%%" % roundi(thr * 100.0)
	var lines := [
		"IAS  %4d km/h" % roundi(aircraft.ias() * 3.6),
		"ALT  %4d m" % roundi(aircraft.altitude),
		"THR  %s" % thr_text,
		"G    %4.1f" % aircraft.g_load,
		"TEMP %3d C%s" % [roundi(aircraft.engine.temperature), "" if aircraft.engine.running else "  ENGINE OUT"],
	]
	if aircraft.pilot.flaps > 0.01:
		lines.append("FLAPS %s" % ["", "COMBAT", "TAKE-OFF", "LANDING"][controller.flap_step])
	var mode := "direct"
	if controller.mouse_aim:
		mode = "keys" if controller.keys_active else "instructor"
	lines.append("MODE %s" % mode)
	if controller.mouse_aim:
		lines.append("LAW  %s" % ("wt-mouse-aim" if aircraft.law == "chase" else "legacy"))
	var y := 40.0
	for line: String in lines:
		_text(Vector2(24, y), line, COL, 18)
		y += 24.0
	if aircraft.g_load > aircraft.spec.g_limit * 0.85:
		_text(Vector2(size.x * 0.5 - 80, size.y * 0.18), "OVERLOAD %dG" % roundi(aircraft.g_load), COL_WARN, 24)
	var assist = aircraft.instructor()
	if controller.mouse_aim and assist.avoiding_ground > 0.0:
		_text(Vector2(size.x * 0.5 - 50, size.y * 0.62), "PULL UP", COL_WARN, 26)
	if not controller.mouse_aim:
		var c := Vector2(size.x - 90, size.y - 90)
		draw_rect(Rect2(c - Vector2(50, 50), Vector2(100, 100)), Color(1, 1, 1, 0.3), false, 1.0)
		draw_circle(c + controller.stick * 50.0, 4.0, COL)
	if message != "":
		_text(Vector2(size.x * 0.5 - 160, size.y * 0.3), message, COL_WARN, 26)
	if show_debug:
		_draw_debug()
	if Time.get_ticks_msec() < _flash_until:
		_text(Vector2(size.x * 0.5 - 90, 60), _flash_text, COL, 20)

func _draw_debug() -> void:
	var ac := aircraft
	var lines := [
		"TAS %d km/h  M %.2f" % [roundi(ac.air_speed * 3.6), ac.mach],
		"AoA %.1f  slip %.1f" % [rad_to_deg(ac.angle_of_attack), rad_to_deg(ac.sideslip_angle)],
		"bank %.0f  climb %.1f m/s" % [rad_to_deg(ac.bank_angle), ac.linear_velocity.y],
		"power %d hp  thrust %d N" % [roundi(ac.engine.power_w / PistonEngine3D.HP_TO_W), roundi(ac.engine.thrust_n)],
		"cmd p %.2f y %.2f r %.2f" % [ac.get_control_command("pitch"), ac.get_control_command("yaw"), ac.get_control_command("roll")],
		"rho %.3f  energy h %d m" % [ac.air_density, roundi(ac.altitude + ac.air_speed * ac.air_speed / 19.62)],
	]
	var y := size.y - 24.0 * lines.size() - 16.0
	for line: String in lines:
		_text(Vector2(24, y), line, COL, 15)
		y += 24.0

func _text(pos: Vector2, text: String, color: Color, font_size: int) -> void:
	draw_string(_font, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.6))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
