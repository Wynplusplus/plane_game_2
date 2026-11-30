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
var _hit_until: int = 0
var _kill_text: String = ""
var _kill_until: int = 0
const MARKER_RANGE := 2500.0
var COL_ENEMY := Color(1.0, 0.35, 0.3, 0.95)
var COL_FRIEND := Color(0.45, 0.75, 1.0, 0.95)
var _settings: Node
var message: String = ""
## Set in a match: tickets, timer, kill feed, marker range, repair and results.
var rules: MatchRules
var _hit_player: AudioStreamPlayer
var _feed: Array = []   # [text, expires_msec]
## Line under the results ("R: new battle ..." offline; the server's countdown online).
var results_hint := "R: new battle    Esc: menu"
## Training: a waypoint to fly to (marker with distance), or INF for none.
var waypoint := Vector3.INF
## Training: the current task, shown in a box at the top.
var objective := ""
## Replays: no scoreboard on Tab (Tab picks the aircraft to follow).
var allow_scoreboard := true

signal chat_submitted(text: String, team_only: bool)
const COL_CHAT := Color(1.0, 0.95, 0.75, 0.95)
var _chat: Array = []   # [text, color, expires_msec]
var _chat_edit: LineEdit
var _chat_team := false

## A chat line (from the server, or our own echo).
func chat_line(from: String, team_only: bool, text: String) -> void:
	var col := COL_FRIEND if team_only else COL_CHAT
	_chat.append(["%s%s: %s" % ["[team] " if team_only else "", from, text], col, Time.get_ticks_msec() + 12000])
	if _chat.size() > 30:
		_chat.pop_front()

func is_typing() -> bool:
	return _chat_edit != null and _chat_edit.visible

func open_chat(team_only: bool) -> void:
	_chat_team = team_only
	_chat_edit.placeholder_text = "Message to your team" if team_only else "Message to everyone"
	_chat_edit.text = ""
	_chat_edit.show()
	_chat_edit.grab_focus()
	if controller:
		controller.blocked = true

func _close_chat() -> void:
	_chat_edit.hide()
	_chat_edit.release_focus()
	if controller:
		controller.blocked = false

func _on_chat_submit(text: String) -> void:
	var t := text.strip_edges()
	_close_chat()
	if t != "":
		chat_submitted.emit(t, _chat_team)

func feed(text: String) -> void:
	_feed.append([text, Time.get_ticks_msec() + 8000])
	if _feed.size() > 6:
		_feed.pop_front()
var _flash_text: String = ""
var _flash_until: int = 0

## Hit confirmation near the crosshair (player's rounds hit something).
func show_hit() -> void:
	if DisplayServer.get_name() != "headless":
		if _hit_player == null:
			_hit_player = AudioStreamPlayer.new()
			_hit_player.stream = SoundBank.get_sound("hit")
			_hit_player.volume_db = -6.0
			_hit_player.max_polyphony = 3
			add_child(_hit_player)
		_hit_player.play()
	_hit_until = Time.get_ticks_msec() + 250

func show_kill(text: String) -> void:
	_kill_text = text
	_kill_until = Time.get_ticks_msec() + 3500

## Shows a short notice for two seconds.
func flash(text: String) -> void:
	_flash_text = text
	_flash_until = Time.get_ticks_msec() + 2000
var _font: Font

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	_settings = get_node_or_null("/root/Settings")
	if _settings and _settings.colorblind:
		# Blue against orange: tells the teams apart with red-green colour blindness.
		COL_FRIEND = Color(0.35, 0.65, 1.0, 0.95)
		COL_ENEMY = Color(1.0, 0.62, 0.1, 0.95)
	_chat_edit = LineEdit.new()
	_chat_edit.max_length = 120
	_chat_edit.custom_minimum_size = Vector2(420, 0)
	_chat_edit.position = Vector2(24, 0)
	_chat_edit.hide()
	_chat_edit.text_submitted.connect(_on_chat_submit)
	_chat_edit.gui_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			_close_chat()
			accept_event())
	add_child(_chat_edit)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		show_debug = not show_debug
	elif rules != null and not is_typing() and chat_submitted.get_connections().size() > 0:
		if event.is_action_pressed("chat"):
			open_chat(false)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("chat_team"):
			open_chat(true)
			get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	queue_redraw()

func _project(world_pos: Vector3) -> Variant:
	var cam := rig.camera
	if cam.is_position_behind(world_pos):
		return null
	return cam.unproject_position(world_pos)

func _draw() -> void:
	_draw_chat()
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

	_draw_markers(t.origin)
	if waypoint.is_finite():
		var wp = _project(waypoint)
		var d := t.origin.distance_to(waypoint)
		if wp != null:
			var pts := PackedVector2Array([wp + Vector2(0, -12), wp + Vector2(12, 0), wp + Vector2(0, 12), wp + Vector2(-12, 0), wp + Vector2(0, -12)])
			draw_polyline(pts, COL_CHAT, 2.0)
			_text(wp + Vector2(16, 5), "%.1f km" % (d / 1000.0), COL_CHAT, 15)
		else:
			var vps := get_viewport_rect().size
			_text(Vector2(vps.x * 0.5 - 60, vps.y - 60), "waypoint behind you", COL_CHAT, 16)
	if objective != "":
		var vp := get_viewport_rect().size
		var w := minf(720.0, vp.x - 560.0)
		var lines := _wrap(objective, int(w / 8.6))
		draw_rect(Rect2(vp.x * 0.5 - w * 0.5, 24, w, 18 + lines.size() * 21), Color(0.05, 0.07, 0.1, 0.75))
		var y := 46.0
		for line in lines:
			_text(Vector2(vp.x * 0.5 - w * 0.5 + 16, y), line, COL_CHAT, 16)
			y += 21.0
	if Time.get_ticks_msec() < _hit_until and nose != null:
		for a: float in [0.785, 2.356, 3.927, 5.498]:
			var d := Vector2(cos(a), sin(a))
			draw_line(nose + d * 12.0, nose + d * 20.0, COL_WARN, 2.5)
	if Time.get_ticks_msec() < _kill_until:
		_text(Vector2(size.x * 0.5 - 110, size.y * 0.24), _kill_text, COL_WARN, 22)

	var thr := aircraft.pilot.throttle
	var thr_text := "WEP" if thr > 1.0 else "%d%%" % roundi(thr * 100.0)
	var lines := [
		"IAS  " + (_settings.speed_text(aircraft.ias()) if _settings else "%4d km/h" % roundi(aircraft.ias() * 3.6)),
		"ALT  " + (_settings.altitude_text(aircraft.altitude) if _settings else "%4d m" % roundi(aircraft.altitude)),
		"THR  %s" % thr_text,
		"G    %4.1f" % aircraft.g_load,
		"TEMP %3d C%s" % [roundi(aircraft.engine.temperature), "" if aircraft.engine.running else "  ENGINE OUT"],
	]
	if aircraft.pilot.flaps > 0.01:
		lines.append("FLAPS %s" % ["", "COMBAT", "TAKE-OFF", "LANDING"][controller.flap_step])
	var mode := "direct"
	if controller.mouse_aim:
		mode = "keys" if controller.keys_active else ("instructor + keys" if controller.overriding else "instructor")
	lines.append("MODE %s" % mode)
	if controller.mouse_aim:
		lines.append("LAW  %s" % ("neural network" if aircraft.pilot.neural_aim and aircraft.law == "chase" else ("wt-mouse-aim" if aircraft.law == "chase" else "legacy")))
	var cn := aircraft.weapons.total_ammo("cannon")
	var mg := aircraft.weapons.total_ammo("mg")
	var ammo := ""
	if cn.y > 0:
		ammo += "CNN %d  " % cn.x
	if mg.y > 0:
		ammo += "MG %d" % mg.x
	lines.append(ammo)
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
		var c := size - Vector2(90, 180)
		draw_rect(Rect2(c - Vector2(50, 50), Vector2(100, 100)), Color(1, 1, 1, 0.3), false, 1.0)
		draw_circle(c + controller.stick * 50.0, 4.0, COL)
	_draw_controls(assist.control_command)
	if message != "":
		_text(Vector2(size.x * 0.5 - 160, size.y * 0.3), message, COL_WARN, 26)
	_draw_damage(Vector2(70, size.y - 170))
	if show_debug:
		_draw_debug()
	if rules:
		_draw_match()
	if Time.get_ticks_msec() < _flash_until:
		_text(Vector2(size.x * 0.5 - 90, 60), _flash_text, COL, 20)

## Bottom right: the commands going to the control surfaces (after the instructor), -100 ..
## +100 %. Signs as in the game: + pitch nose up, + roll left, + yaw nose left.
func _draw_controls(cmd: Vector3) -> void:
	const BAR := 90.0
	var x := size.x - 230.0
	var y := size.y - 78.0
	for row: Array in [["PITCH", cmd.x, "up", "down"], ["ROLL", cmd.z, "left", "right"], ["YAW", cmd.y, "left", "right"]]:
		var v := clampf(float(row[1]), -1.0, 1.0)
		_text(Vector2(x, y), row[0], COL, 15)
		var mid := Vector2(x + 50.0 + BAR * 0.5, y - 5.0)
		draw_rect(Rect2(mid - Vector2(BAR * 0.5, 4), Vector2(BAR, 8)), Color(1, 1, 1, 0.25), false, 1.0)
		draw_line(mid - Vector2(0, 6), mid + Vector2(0, 6), Color(1, 1, 1, 0.5), 1.0)
		# Roll and yaw: the bar grows towards the side they turn to; pitch: up to the right.
		var dx := -v * BAR * 0.5 if row[0] != "PITCH" else v * BAR * 0.5
		draw_rect(Rect2(Vector2(mid.x + minf(dx, 0.0), mid.y - 3), Vector2(absf(dx), 6)), COL)
		var word: String = row[2] if v > 0.005 else (row[3] if v < -0.005 else "")
		_text(Vector2(x + 150.0, y), "%3d%% %s" % [roundi(absf(v) * 100.0), word], COL, 15)
		y += 24.0

## Markers over other aircraft within range: name and distance (team colours from M5).
func _draw_markers(own: Vector3) -> void:
	for other in WorldQuery.in_world(aircraft, "aircraft"):
		if other == aircraft or not is_instance_valid(other) or other.crashed:
			continue
		var at: Vector3 = other.get_global_transform_interpolated().origin
		var dist := own.distance_to(at)
		if rules:
			if not rules.marker_visible(aircraft, other):
				continue
		elif dist > MARKER_RANGE:
			continue
		var p = _project(at + Vector3(0, 3, 0))
		if p == null:
			continue
		var col := COL_FRIEND if other.team == aircraft.team else COL_ENEMY
		if other.destroyed:
			col = Color(0.6, 0.6, 0.6, 0.8)
		draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), col, false, 1.5)
		_text(p + Vector2(-30, -12), "%s %.1f km" % [other.spec.display_name, dist / 1000.0], col, 13)

func _draw_match() -> void:
	var w := get_viewport_rect().size.x
	# Ticket bars (own team left, blue) and the clock.
	var own := aircraft.team
	var bar := 220.0
	for k in 2:
		var team: int = own if k == 0 else 1 - own
		var frac: float = rules.tickets[team] / float(maxi(rules.start_tickets, 1))
		var x := w * 0.5 - 40.0 - bar if k == 0 else w * 0.5 + 40.0
		var col := COL_FRIEND if k == 0 else COL_ENEMY
		draw_rect(Rect2(x, 14, bar, 12), Color(0, 0, 0, 0.35))
		var fill := bar * frac
		draw_rect(Rect2(x + (bar - fill if k == 0 else 0.0), 14, fill, 12), col)
		_text(Vector2(x + (bar - 70 if k == 0 else 4), 44), "%d  x%d" % [rules.tickets[team], rules.alive_count(team)], col, 14)
	var t := maxf(rules.time_left, 0.0)
	_text(Vector2(w * 0.5 - 22, 26), "%02d:%02d" % [int(t) / 60, int(t) % 60], COL, 16)
	# Kill feed, top right.
	var now := Time.get_ticks_msec()
	var y := 70.0
	for e: Array in _feed:
		if now < e[1]:
			_text(Vector2(w - 360, y), e[0], COL, 15)
			y += 20.0
	var rp := rules.repair_progress(aircraft)
	if rp >= 0.0:
		_text(Vector2(w * 0.5 - 90, get_viewport_rect().size.y * 0.7), "Repairing / rearming %d%%" % roundi(rp * 100.0), COL, 20)
	var oob := rules.out_of_bounds_time(aircraft)
	if oob > 0.0:
		_text(Vector2(w * 0.5 - 170, get_viewport_rect().size.y * 0.36), "RETURN TO THE BATTLE AREA  %d" % ceili(MatchRules.OUT_OF_BOUNDS_LIMIT - oob), COL_WARN, 22)
	if rules.over:
		_draw_results()
	elif allow_scoreboard and Input.is_action_pressed("scoreboard") and not is_typing():
		_draw_scoreboard()

func _draw_chat() -> void:
	var vp := get_viewport_rect().size
	var y := vp.y * 0.62
	_chat_edit.position.y = y + 8.0
	var now := Time.get_ticks_msec()
	var lines := _chat.filter(func(c): return is_typing() or now < c[2])
	for c: Array in lines.slice(maxi(0, lines.size() - 8)):
		y -= 20.0
	for c: Array in lines.slice(maxi(0, lines.size() - 8)):
		_text(Vector2(24, y), c[0], c[1], 15)
		y += 20.0

## Both teams' pilots while the scoreboard key is held.
func _draw_scoreboard() -> void:
	var vp := get_viewport_rect().size
	var box := Rect2(vp.x * 0.5 - 330, vp.y * 0.5 - 220, 660, 440)
	draw_rect(box, Color(0.05, 0.07, 0.1, 0.82))
	for team in 2:
		var x := box.position.x + 20 + team * 325
		var col := COL_FRIEND if team == aircraft.team else COL_ENEMY
		_text(Vector2(x, box.position.y + 34), "%s   %d tickets" % ["Blue" if team == 0 else "Red", rules.tickets[team]], col, 18)
		_text(Vector2(x, box.position.y + 62), "Pilot                 K   G  Score", COL, 13)
		var rows: Array = rules.pilots.values().filter(func(p): return p.team == team)
		rows.sort_custom(func(a, b): return a.score > b.score)
		var y := box.position.y + 62.0
		for p: Dictionary in rows.slice(0, 16):
			y += 20.0
			_text(Vector2(x, y), "%-20s %2d  %2d  %5d%s" % [str(p.name).left(20), p.kills, p.ground_kills, p.score, "" if p.alive else "  †"], col if p.alive else col.darkened(0.45), 13)

func _draw_results() -> void:
	var r := rules.result
	var vp := get_viewport_rect().size
	var box := Rect2(vp.x * 0.5 - 260, vp.y * 0.5 - 170, 520, 340)
	draw_rect(box, Color(0.05, 0.07, 0.1, 0.85))
	var title := "DRAW"
	if r.winner == aircraft.team:
		title = "VICTORY"
	elif r.winner >= 0:
		title = "DEFEAT"
	_text(box.position + Vector2(24, 44), "%s  (%s)" % [title, r.reason], COL_WARN if title == "DEFEAT" else COL_NOSE, 26)
	var y := box.position.y + 84.0
	_text(Vector2(box.position.x + 24, y), "Pilot                 Kills  Ground  Score", COL, 15)
	var rows: Array = rules.pilots.values()
	rows.sort_custom(func(a, b): return a.score > b.score)
	for p: Dictionary in rows.slice(0, 10):
		y += 22.0
		var col := COL_FRIEND if p.team == aircraft.team else COL_ENEMY
		_text(Vector2(box.position.x + 24, y), "%-20s  %5d  %6d  %5d%s" % [p.name, p.kills, p.ground_kills, p.score, "" if p.alive else "  †"], col, 15)
	_text(Vector2(box.position.x + 24, box.end.y - 16), results_hint, COL, 14)

## Top-view damage schematic: green -> yellow -> red, black = lost.
func _draw_damage(c: Vector2) -> void:
	var d: DamageModel = aircraft.damage
	var boxes := {
		"engine": Rect2(-6, -60, 12, 18), "fuel": Rect2(-6, -42, 12, 14), "pilot": Rect2(-6, -28, 12, 12),
		"fuselage": Rect2(-5, -16, 10, 52), "wing_l_in": Rect2(-34, -36, 28, 16), "wing_l_out": Rect2(-62, -36, 28, 14),
		"wing_r_in": Rect2(6, -36, 28, 16), "wing_r_out": Rect2(34, -36, 28, 14), "htail": Rect2(-20, 30, 40, 8),
		"vtail": Rect2(-2, 24, 4, 16),
	}
	for part: String in boxes:
		var f := d.fraction(part)
		var col := Color(0.3, 0.9, 0.35, 0.5).lerp(Color(1.0, 0.85, 0.2, 0.7), clampf((1.0 - f) * 2.0, 0.0, 1.0))
		if f < 0.5:
			col = Color(1.0, 0.85, 0.2, 0.7).lerp(Color(1.0, 0.2, 0.15, 0.85), clampf((0.5 - f) * 2.0, 0.0, 1.0))
		if f <= 0.0:
			col = Color(0.05, 0.05, 0.05, 0.9)
		var r: Rect2 = boxes[part]
		draw_rect(Rect2(c + r.position, r.size), col, true)
	if d.on_fire:
		_text(c + Vector2(-30, 62), "FIRE", COL_WARN, 16)
	elif d.oil_leak:
		_text(c + Vector2(-34, 62), "OIL LEAK", COL_WARN, 14)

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

static func _wrap(text: String, width: int) -> PackedStringArray:
	var out := PackedStringArray()
	var line := ""
	for word in text.split(" "):
		if line.length() + word.length() + 1 > width and line != "":
			out.append(line)
			line = word
		else:
			line = word if line == "" else line + " " + word
	if line != "":
		out.append(line)
	return out

func _text(pos: Vector2, text: String, color: Color, font_size: int) -> void:
	draw_string(_font, pos + Vector2(1, 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.6))
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
