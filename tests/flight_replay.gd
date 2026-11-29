class_name FlightReplay
extends RefCounted
## Replays a flight recording (F8) through the simulation and scores fine-aim behaviour.
## Shared by tools/replay.gd (--score) and tests/test_recorded_flights.gd.

const TICKS := 120.0
const WARMUP_S := 1.5

static func load_rows(path: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return rows
	var header := f.get_csv_line()
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() != header.size():
			continue
		var r := {}
		for i in header.size():
			r[header[i]] = line[i]
		if float(r["ias_kmh"]) >= 20.0:
			rows.append(r)
	return rows

static func v3(r: Dictionary, k: String) -> Vector3:
	return Vector3(float(r[k + "_x"]), float(r[k + "_y"]), float(r[k + "_z"]))

## x: + nose right of the aim circle, y: + nose above it (degrees, camera frame).
static func screen_err(aim: Vector3, nose: Vector3, cam_up: Vector3) -> Vector2:
	var cam := Basis.looking_at(aim, cam_up)
	var n := nose * cam
	return Vector2(rad_to_deg(atan2(n.x, -n.z)), rad_to_deg(atan2(n.y, -n.z)))

## Metrics over fine aim (nose within 6 deg of the aim, after warm-up):
## err_rms (deg), bank_rms (deg), rudder_sat / aileron_sat (fraction at the stops),
## dropping (fraction of time the nose is below the aim and itself moving down while the
## aim is not - the "nose drops just before reaching the aim" symptom), drop_times.
static func score(tree: SceneTree, path: String, from_s := 0.0, to_s := 1e9, law := "chase") -> Dictionary:
	var all_rows := load_rows(path)
	var rows: Array[Dictionary] = []
	if not all_rows.is_empty():
		var t_first := float(all_rows[0]["t"])
		for r in all_rows:
			var tr := float(r["t"]) - t_first
			if tr >= from_s and tr <= to_s:
				rows.append(r)
	var out := {"ok": false}
	if rows.size() < 10:
		return out
	var r0 := rows[0]
	var spec: AircraftSpec = load("res://aircraft/data/%s.gd" % r0["aircraft"]).make()
	var world := Node3D.new()
	tree.root.add_child(world)
	var ac := Aircraft.create(spec, law)
	world.add_child(ac)
	ac.global_transform = Transform3D(Basis.looking_at(v3(r0, "nose"), v3(r0, "up")), Vector3(0, maxf(float(r0["alt"]), 300.0), 0))
	ac.linear_velocity = v3(r0, "vel")
	if r0.has("angvel_x"):
		ac.angular_velocity = v3(r0, "angvel")
	ac.uncommitted_last_linear_velocity = ac.linear_velocity
	var n := 0
	var err2 := 0.0
	var bank2 := 0.0
	var rud_sat := 0
	var ail_sat := 0
	var drops := 0
	var worst_drop := 0.0
	var drop_times: Array[float] = []
	var prev_nose := -ac.global_basis.z
	var prev_aim := v3(r0, "aim")
	var t0 := float(all_rows[0]["t"])
	for r in rows:
		ac.pilot.aim_dir = v3(r, "aim")
		ac.pilot.mouse_aim = r["mouse_aim"] == "1"
		ac.pilot.pitch = float(r["key_pitch"])
		ac.pilot.yaw = float(r["key_yaw"])
		ac.pilot.roll = float(r["key_roll"])
		ac.pilot.throttle = float(r["throttle"])
		await tree.physics_frame
		var t := float(r["t"]) - t0
		var nose := -ac.global_basis.z
		var e := screen_err(ac.pilot.aim_dir, nose, v3(r, "cam_up"))
		if e.length() < 6.0 and t > from_s + WARMUP_S:
			n += 1
			err2 += e.length_squared()
			if absf(nose.y) < 0.8:
				bank2 += pow(rad_to_deg(ac.bank_angle), 2)
			if absf(ac.get_control_command("yaw")) > 0.95:
				rud_sat += 1
			if absf(ac.get_control_command("roll")) > 0.95:
				ail_sat += 1
			var cam := Basis.looking_at(ac.pilot.aim_dir, v3(r, "cam_up"))
			var nose_up_rate := rad_to_deg((nose - prev_nose).dot(cam.y)) * TICKS
			var aim_up_rate := rad_to_deg((ac.pilot.aim_dir - prev_aim).dot(cam.y)) * TICKS
			if e.y < -0.3 and nose_up_rate < -4.0 and aim_up_rate > -1.0:
				drops += 1
				worst_drop = maxf(worst_drop, -e.y)
				if drop_times.is_empty() or t - drop_times[-1] > 0.3:
					drop_times.append(t)
		prev_nose = nose
		prev_aim = ac.pilot.aim_dir
	world.free()
	var m := maxf(n, 1)
	return {"ok": true, "ticks": n, "err_rms": sqrt(err2 / m), "bank_rms": sqrt(bank2 / m),
		"rudder_sat": rud_sat / m, "aileron_sat": ail_sat / m, "dropping": drops / m, "drop_times": drop_times, "worst_drop": worst_drop}

static func describe(path: String, s: Dictionary) -> String:
	if not s.ok:
		return "%s: no data" % path.get_file()
	var line := "%s: fine-aim ticks %d, nose err rms %.2f deg, bank rms %.1f deg, rudder sat %.0f%%, aileron sat %.0f%%, nose-dropping %.1f%% (worst %.1f deg below)" % [
		path.get_file(), s.ticks, s.err_rms, s.bank_rms, 100.0 * s.rudder_sat, 100.0 * s.aileron_sat, 100.0 * s.dropping, s.worst_drop]
	if not s.drop_times.is_empty():
		line += "  drops at " + ", ".join(s.drop_times.slice(0, 6).map(func(x): return "%.1f" % x))
	return line
