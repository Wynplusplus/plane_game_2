extends SceneTree
## Replays a flight recording (F8 in the test flight) through the simulation:
##   godot --headless --path . --fixed-fps 120 -s res://tools/replay.gd -- <csv> [from_s] [to_s]
##   ... -- --score <csv>...   one summary line per recording (fine-aim quality metrics)
## Starts the aircraft in the recorded state at from_s, feeds the recorded aim and key
## overrides every tick, and prints recorded vs replayed nose-to-aim error in screen terms
## (x: + nose right of the circle, y: + nose above), plus the replayed control commands.

func _initialize() -> void:
	_run.call_deferred()

static func screen_err(aim: Vector3, nose: Vector3, cam_up: Vector3) -> Vector2:
	var cam := Basis.looking_at(aim, cam_up)
	var n := nose * cam
	return Vector2(rad_to_deg(atan2(n.x, -n.z)), rad_to_deg(atan2(n.y, -n.z)))

func _v(r: Dictionary, k: String) -> Vector3:
	return Vector3(float(r[k + "_x"]), float(r[k + "_y"]), float(r[k + "_z"]))

func _load(path: String) -> Array[Dictionary]:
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

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0] == "--events":
		# --events <csv>:<t> ...  replay 2.5 s before to 1.5 s after each reported moment
		for spec_arg in args.slice(1):
			var parts: PackedStringArray = spec_arg.rsplit(":", true, 1)
			var t := float(parts[1])
			print(FlightReplay.describe("%s@%.1f" % [parts[0].get_file(), t], await FlightReplay.score(self, parts[0], maxf(0.0, t - 2.5), t + 1.5)))
		quit()
		return
	if args.size() > 0 and args[0] == "--score":
		for path in args.slice(1):
			print(FlightReplay.describe(path, await FlightReplay.score(self, path)))
		quit()
		return
	if args.is_empty():
		print("usage: -- <csv> [from_s] [to_s]")
		quit(1)
		return
	var f := FileAccess.open(args[0], FileAccess.READ)
	if f == null:
		print("cannot open ", args[0])
		quit(1)
		return
	var header := f.get_csv_line()
	var rows: Array[Dictionary] = []
	while not f.eof_reached():
		var line := f.get_csv_line()
		if line.size() != header.size():
			continue
		var r := {}
		for i in header.size():
			r[header[i]] = line[i]
		rows.append(r)
	var t0 := float(rows[0]["t"])
	var from_s := float(args[1]) if args.size() > 1 else 0.0
	var to_s := float(args[2]) if args.size() > 2 else 1e9
	var start := 0
	# Skip to from_s, and past rows recorded before the aircraft was placed in flight.
	while start < rows.size() - 1 and (float(rows[start]["t"]) - t0 < from_s or float(rows[start]["ias_kmh"]) < 20.0):
		start += 1
	var r0 := rows[start]
	var spec: AircraftSpec = load("res://aircraft/data/%s.gd" % r0["aircraft"]).make()
	var world := Node3D.new()
	root.add_child(world)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	world.add_child(ground)
	var ac := Aircraft.create(spec)
	world.add_child(ac)
	var nose := _v(r0, "nose")
	var up := _v(r0, "up")
	ac.global_transform = Transform3D(Basis.looking_at(nose, up), Vector3(0, float(r0["alt"]), 0))
	ac.linear_velocity = _v(r0, "vel")
	if r0.has("angvel_x"):
		ac.angular_velocity = _v(r0, "angvel")
	ac.uncommitted_last_linear_velocity = ac.linear_velocity
	print("replaying %s from %.2f s (%s, %d rows)" % [args[0].get_file(), from_s, spec.id, rows.size() - start])
	print("  t     rec(x,y)        sim(x,y)        cmd p/y/r            bank  ias")
	for i in range(start, rows.size()):
		var r := rows[i]
		var t := float(r["t"]) - t0
		if t > to_s:
			break
		ac.pilot.aim_dir = _v(r, "aim")
		ac.pilot.mouse_aim = r["mouse_aim"] == "1"
		ac.pilot.pitch = float(r["key_pitch"])
		ac.pilot.yaw = float(r["key_yaw"])
		ac.pilot.roll = float(r["key_roll"])
		ac.pilot.throttle = float(r["throttle"])
		await physics_frame
		if (i - start) % 6 == 0:
			var cam_up := _v(r, "cam_up")
			var rec := screen_err(_v(r, "aim"), _v(r, "nose"), cam_up)
			var sim := screen_err(ac.pilot.aim_dir, -ac.global_basis.z, cam_up)
			print("%6.2f (%+6.2f,%+6.2f) (%+6.2f,%+6.2f)  %+.2f/%+.2f/%+.2f  %+5.0f %4.0f" % [t, rec.x, rec.y, sim.x, sim.y, ac.get_control_command("pitch"), ac.get_control_command("yaw"), ac.get_control_command("roll"), rad_to_deg(ac.bank_angle), ac.ias() * 3.6])
			if "--debug" in args:
				var d: Dictionary = ac.instructor().debug
				var fa := ac.instructor()
				print("        slip %+.1f aoa %+.1f fin_cl %+.2f fin_stall %.2f" % [rad_to_deg(ac.sideslip_angle), rad_to_deg(ac.angle_of_attack), ac.surfaces["vtail"].cl, ac.surfaces["vtail"].stalled])
				print("        off %.1f pitchErr %+.1f yawErr %+.1f | roll: err %+.0f (bank %+.0f level %+.0f) w %.2f sust %.2f slip %.2f | demand %s rates %s" % [d.get("off", 0), d.get("pitch_err", 0), d.get("yaw_err", 0), d.get("roll_err", 0), d.get("bank_err", 0), d.get("level_err", 0), d.get("bank_w", 0), d.get("sustained", 0), d.get("slip_w", 0), fa.control_input * fa.max_angular_rates, ac.local_angular_velocity])
	quit()
