extends "res://tests/diag_jitter.gd"
## Scorecard for tuning the ported chase law: the user-reported symptoms and response
## times in one table. Use from a throwaway tests/test_zz_*.gd: await card({"SENS": 4.0}).

var overrides := {}

func spawn(spec: AircraftSpec, altitude: float, speed: float, heading := Vector3.FORWARD) -> Aircraft:
	var ac := super.spawn(spec, altitude, speed, heading)
	for k in overrides:
		ac.instructor().set(k, overrides[k])
	return ac

func _metric(line: String, key: String) -> float:
	var i := line.find(key)
	return float(line.substr(i + key.length()).split(" ")[0])

func step_time(dir: Vector3) -> float:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	await run(1.0)
	ac.pilot.aim_dir = dir
	var t := 9.9
	for i in 4 * TICKS_PER_SECOND:
		await tree.physics_frame
		if (-ac.global_basis.z).angle_to(dir) < deg_to_rad(0.5):
			t = i / float(TICKS_PER_SECOND)
			break
	cleanup()
	return t

func vertical_stop() -> Vector2:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 110.0)
	await run(1.0)
	var aim := Vector3.FORWARD
	for i in int(0.6 * TICKS_PER_SECOND):
		if i % 2 == 0:
			aim = aim.rotated(aim.cross(Vector3.UP).normalized(), deg_to_rad(20.0) * 2.0 / TICKS_PER_SECOND)
			ac.pilot.aim_dir = aim
		await tree.physics_frame
	var past := 0.0
	var dip := 0.0
	for i in 2 * TICKS_PER_SECOND:
		await tree.physics_frame
		var local := aim * ac.global_basis
		var below := rad_to_deg(atan2(local.y, -local.z))
		past = maxf(past, -below)
		if i > TICKS_PER_SECOND / 4:
			dip = maxf(dip, below)
	cleanup()
	return Vector2(past, dip)

func climb_offset() -> float:
	var worst := 0.0
	for p: float in [15.0, -15.0]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 90.0)
		var aim := Vector3(0, sin(deg_to_rad(p)), -cos(deg_to_rad(p)))
		ac.pilot.aim_dir = aim
		await run(3.0)
		worst = maxf(worst, rad_to_deg((-ac.global_basis.z).angle_to(aim)))
		cleanup()
	return worst

func after_turn() -> float:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	await run(1.0)
	var aim := Vector3.FORWARD
	for i in 2 * TICKS_PER_SECOND:
		if i % 2 == 0:
			aim = Basis(Vector3.UP, deg_to_rad(-25.0) * 2.0 / TICKS_PER_SECOND) * aim
			ac.pilot.aim_dir = aim
		await tree.physics_frame
	await run(2.0)
	var e := rad_to_deg((-ac.global_basis.z).angle_to(aim))
	cleanup()
	return e

func reversal() -> Vector2:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 130.0)
	ac.pilot.aim_dir = Vector3.BACK
	await run(25.0)
	var r := Vector2(absf(absf(heading_deg(ac.linear_velocity)) - 180.0), absf(rad_to_deg(ac.sideslip_angle)))
	cleanup()
	return r

func recorded() -> float:
	var worst := 0.0
	for c: Array in [["steep_turn_rudder_drop.csv", 3.8], ["steep_turn_rollout.csv", 3.6], ["steep_turn_rollout_2.csv", 3.3], ["steep_dive_roll.csv", 6.2], ["fine_aim_bursts_1.csv", 8.7]]:
		var s: Dictionary = await FlightReplay.score(tree, ProjectSettings.globalize_path("res://tests/fixtures/" + c[0]), maxf(0.0, c[1] - 2.5), c[1] + 1.0, law)
		worst = maxf(worst, s.get("worst_drop", 0.0))
	return worst

func card(o: Dictionary) -> String:
	overrides = o
	var up: float = await step_time(Vector3(0, 0.0524, -1).normalized())
	var side: float = await step_time(Vector3(0.0524, 0, -1).normalized())
	var f1: String = await flicks(Content.aircraft("spitfire_mk5"), 1.0)
	var f3: String = await flicks(Content.aircraft("spitfire_mk5"), 3.0)
	var hold: String = await sweep(Content.aircraft("spitfire_mk5"), 0.0, 0.15)
	var sw: String = await sweep(Content.aircraft("spitfire_mk5"), 10.0, 0.05)
	var vs: Vector2 = await vertical_stop()
	var co: float = await climb_offset()
	var at: float = await after_turn()
	var rv: Vector2 = await reversal()
	var rec: float = await recorded()
	return "%s\n    step up %.2fs side %.2fs | flick bank 1deg %.1f 3deg %.1f | hold wobble %.2f | sweep10 err %.1f wobble %.1f | vstop past %.1f dip %.1f | climb off %.2f | after-turn %.2f | reversal hdg %.1f slip %.1f | recorded worst drop %.1f" % [
		str(o), up, side, _metric(f1, "max bank "), _metric(f3, "max bank "), _metric(hold, "bank wobble rms "),
		_metric(sw, "nose err rms "), _metric(sw, "bank wobble rms "), vs.x, vs.y, co, at, rv.x, rv.y, rec]
