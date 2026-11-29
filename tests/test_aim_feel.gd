extends "res://tests/diag_jitter.gd"
## Mouse-aim feel (user feedback: rocking back and forth). Small aim movements are flown
## with yaw, not by banking; hand tremor must not move the wings.


func _init() -> void:
	# These targets were written for Plane Game 2's own law (now "legacy", switchable with N);
	# the wt-mouse-aim port has its own tests in test_chase_law.gd.
	law = "legacy"

func _metric(line: String, key: String) -> float:
	var i := line.find(key)
	return float(line.substr(i + key.length()).split(" ")[0])

func test_holding_still_does_not_rock() -> void:
	var r: String = await sweep(Content.aircraft("spitfire_mk5"), 0.0, 0.15)
	note(r)
	check(_metric(r, "bank wobble rms ") < 0.5, "wings rock with hand tremor: " + r)

func test_small_flicks_use_yaw() -> void:
	var r1: String = await flicks(Content.aircraft("spitfire_mk5"), 1.0)
	var r3: String = await flicks(Content.aircraft("spitfire_mk5"), 3.0)
	note(r1)
	note(r3)
	check(_metric(r1, "max bank ") < 2.0, "1 deg flick banks: " + r1)
	check(_metric(r3, "max bank ") < 6.0, "3 deg flick banks: " + r3)

func test_fast_sweep_is_smooth() -> void:
	var r: String = await sweep(Content.aircraft("spitfire_mk5"), 10.0, 0.05)
	note(r)
	check(_metric(r, "bank wobble rms ") < 1.5 and _metric(r, "nose err rms ") < 0.6, "10 deg/s sweep: " + r)

func test_no_offset_in_climb_or_dive() -> void:
	# User feedback: the nose settled above the aim circle (in dives). After a 15 deg aim
	# change the nose must sit on the aim, with no slowly fading offset.
	for pitch_deg: float in [15.0, -15.0]:
		for speed: float in [90.0, 150.0]:
			var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, speed)
			var aim := Vector3(0, sin(deg_to_rad(pitch_deg)), -cos(deg_to_rad(pitch_deg)))
			ac.pilot.aim_dir = aim
			await run(3.0)
			var err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
			note("aim %+.0f deg at %.0f km/h: nose %.2f deg off after 3 s" % [pitch_deg, speed * 3.6, err])
			check(err < 0.2, "offset %.2f deg (aim %+.0f, %.0f km/h)" % [err, pitch_deg, speed * 3.6])
			cleanup()

func test_big_steps_do_not_porpoise() -> void:
	# A 15 deg pull must not oscillate (elevator banging between the stops).
	for speed: float in [70.0, 103.0, 160.0]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, speed)
		await run(1.0)
		var aim := Vector3(0, sin(deg_to_rad(15.0)), -cos(deg_to_rad(15.0)))
		ac.pilot.aim_dir = aim
		var overshoot := 0.0
		for i in 4 * TICKS_PER_SECOND:
			await tree.physics_frame
			var local := aim * ac.global_basis
			overshoot = maxf(overshoot, -rad_to_deg(atan2(local.y, -local.z)))
		note("15 deg pull at %.0f km/h: overshoot %.2f deg" % [speed * 3.6, overshoot])
		check(overshoot < 0.5, "15 deg pull at %.0f km/h overshoots %.2f deg" % [speed * 3.6, overshoot])
		cleanup()

func test_nose_lands_on_aim_after_turn() -> void:
	# User feedback: the nose sometimes settled just right of the aim. That was the end of a
	# right turn: bank and rudder trim held it past the aim for seconds.
	for rate_dps: float in [10.0, -10.0, 25.0, -25.0]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
		await run(1.0)
		var aim := Vector3.FORWARD
		for i in 2 * TICKS_PER_SECOND:
			if i % 2 == 0:
				aim = Basis(Vector3.UP, deg_to_rad(-rate_dps) * 2.0 / TICKS_PER_SECOND) * aim
				ac.pilot.aim_dir = aim
			await tree.physics_frame
		await run(2.0)
		var err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
		note("turn at %+.0f deg/s, stop: nose %.2f deg off 2 s later" % [rate_dps, err])
		# 0.2: after fast turns the aircraft ends steeply banked; the steep-bank handling
		# (coordinated yaw, roll lead) leaves up to ~0.17 deg at 2 s.
		check(err < 0.2, "nose %.2f deg off the aim 2 s after a %+.0f deg/s turn" % [err, rate_dps])
		cleanup()

func test_vertical_sweep_stops_cleanly() -> void:
	# User feedback: when pitching up, the nose swung past the aim and dipped back just
	# before settling. After a 20 deg/s upward sweep stops, the overshoot must be small and
	# the nose must not dip below the aim afterwards.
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
	var final_err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
	note("20 deg/s pull-up stop: overshoot %.2f deg, later dip %.2f deg, end %.2f deg" % [past, dip, final_err])
	check(past < 1.6, "nose swings %.2f deg past the aim" % past)
	check(dip < 0.2, "nose dips %.2f deg below the aim after settling" % dip)
	check(final_err < 0.15, "nose %.2f deg off at the end" % final_err)
