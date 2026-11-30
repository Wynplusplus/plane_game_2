extends TestCase
## The wt-mouse-aim chase law (default instructor): convergence and safety. Its feel numbers
## against the user-reported symptoms are measured by tests/chase_scorecard.gd (not gated:
## the original is a follow-point law with no aim-rate feed-forward, so tracking a moving
## aim lags by design).


func test_converges_on_small_steps() -> void:
	for dir: Vector3 in [Vector3(0, 0.0524, -1).normalized(), Vector3(0.0524, 0, -1).normalized(), Vector3(-0.0524, -0.0524, -1).normalized()]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
		await run(1.0)
		ac.pilot.aim_dir = dir
		await run(4.0)
		var err := rad_to_deg((-ac.global_basis.z).angle_to(dir))
		note("3 deg step %s: %.2f deg off after 4 s" % [dir, err])
		check(err < 0.5, "did not settle on a 3 deg step (%.2f deg)" % err)
		cleanup()

func test_turn_90_and_reversal() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 120.0)
	ac.pilot.aim_dir = Vector3.RIGHT
	var max_g := 0.0
	for i in 15 * TICKS_PER_SECOND:
		await tree.physics_frame
		max_g = maxf(max_g, ac.g_load)
	var nose_err := rad_to_deg((-ac.global_basis.z).angle_to(Vector3.RIGHT))
	note("90 deg turn: nose %.2f deg off after 15 s, max %.1f g, alt %.0f" % [nose_err, max_g, ac.altitude])
	check(nose_err < 1.0, "90 deg turn: nose %.2f deg off" % nose_err)
	check(max_g < Content.aircraft("spitfire_mk5").g_limit + 1.0, "exceeded G limit: %.1f" % max_g)
	cleanup()
	ac = spawn(Content.aircraft("spitfire_mk5"), 2000.0, 130.0)
	ac.pilot.aim_dir = Vector3.BACK
	await run(25.0)
	nose_err = rad_to_deg((-ac.global_basis.z).angle_to(Vector3.BACK))
	note("180 reversal: nose %.2f deg off after 25 s, alt %.0f" % [nose_err, ac.altitude])
	check(nose_err < 2.0, "180 deg reversal: nose %.2f deg off" % nose_err)

func test_holding_still_is_steady() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	await run(8.0)
	var rates := ac.local_angular_velocity
	note("hands on the mouse, aim ahead: rates %s after 8 s" % rates)
	check(rates.length() < 0.02, "not steady with a still aim: %s" % rates)

func test_ground_avoidance_in_dive() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 800.0, 150.0)
	var dive := Vector3(0, -sin(deg_to_rad(45.0)), -cos(deg_to_rad(45.0)))
	ac.global_transform = Transform3D(Basis.looking_at(dive, Vector3.UP), ac.global_position)
	ac.linear_velocity = dive * 150.0
	ac.pilot.aim_dir = dive
	var min_alt := 1e9
	for i in 15 * TICKS_PER_SECOND:
		await tree.physics_frame
		min_alt = minf(min_alt, ac.altitude)
	note("dive from 800 m at 45 deg: min alt %.0f" % min_alt)
	check(min_alt > 20.0, "flew into the ground (min alt %.0f)" % min_alt)

func test_low_speed_disturbance_damps() -> void:
	for id: String in SAMPLE_AIRCRAFT:
		var ac := spawn(Content.aircraft(id), 800.0, 62.0)
		ac.angular_velocity = ac.global_basis * Vector3(0.6, 0.1, 0.8)
		# Heavy bombers settle more slowly (big inertia, low speed relative to their stall).
		await run(7.0 if ac.spec.mass < 10000.0 else 12.0)
		var rates := ac.local_angular_velocity
		note("%s after kick at 220 km/h: rates %s" % [id, rates])
		check(rates.length() < 0.05, "%s still oscillating: %s" % [id, rates])
		cleanup()

func test_keys_take_over_and_hand_back() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	ac.pilot.aim_dir = Vector3.RIGHT
	ac.pilot.aim_active = false
	await run(2.0)
	check(absf(heading_deg(ac.linear_velocity)) < 3.0, "law steered while the keys had the aircraft")
	ac.pilot.pitch = 1.0
	await run(0.5)
	check(ac.local_angular_velocity.x > 0.2, "pitch key did not pitch the aircraft")
	ac.pilot.pitch = 0.0
	ac.pilot.aim_dir = -ac.global_basis.z
	ac.pilot.aim_active = true
	await run(4.0)
	var err := rad_to_deg((-ac.global_basis.z).angle_to(ac.pilot.aim_dir))
	note("after handing back: nose %.2f deg off the (reset) aim" % err)
	check(err < 1.0, "did not settle after the hand-back (%.2f deg)" % err)

## Override mode: a held key takes over its own axis while the aim stays active; on release
## the instructor flies back to the (unchanged) aim.
func test_key_overrides_axis_and_returns_to_aim() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 120.0)
	var aim := Vector3.FORWARD
	ac.pilot.aim_dir = aim
	ac.pilot.aim_active = true
	await run(2.0)
	# Pull up on the key with the aim still level ahead.
	ac.pilot.pitch = 1.0
	await run(1.5, func(): ac.pilot.aim_dir = aim)
	var nose_up := rad_to_deg(asin(clampf((-ac.global_basis.z).y, -1.0, 1.0)))
	ac.pilot.pitch = 0.0
	var back := -1.0
	for i in 8 * TICKS_PER_SECOND:
		ac.pilot.aim_dir = aim
		await tree.physics_frame
		if back < 0.0 and rad_to_deg((-ac.global_basis.z).angle_to(aim)) < 5.0:
			back = i / float(TICKS_PER_SECOND)
	note("pitch key with a level aim: nose %.0f deg up; back within 5 deg of the aim after %.1f s" % [nose_up, back])
	check(nose_up > 20.0, "pitch key did not override the instructor (nose %.0f deg)" % nose_up)
	check(back > 0.0 and back < 6.0, "did not return to the aim after release")
	# Roll key: the aircraft banks while the key is held, the aim stays.
	ac.pilot.roll = 1.0
	await run(1.0, func(): ac.pilot.aim_dir = aim)
	var bank := rad_to_deg(absf(ac.bank_angle))
	ac.pilot.roll = 0.0
	note("roll key: bank %.0f deg" % bank)
	check(bank > 40.0, "roll key did not override (bank %.0f deg)" % bank)

## "Stronger rudder": a small sideways aim step is taken faster (more on the rudder, less
## banking), and still settles without wobbling.
func test_stronger_rudder_is_quicker_and_stable() -> void:
	var results := {}
	for boost in [false, true]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 110.0)
		ac.pilot.rudder_boost = boost
		await run(1.5)
		var fwd := -ac.global_basis.z
		var aim := fwd.rotated(Vector3.UP, deg_to_rad(-5.0))   # 5 deg to the right
		var t_hit := -1.0
		var max_bank := 0.0
		for i in 6 * TICKS_PER_SECOND:
			ac.pilot.aim_dir = aim
			await tree.physics_frame
			max_bank = maxf(max_bank, rad_to_deg(absf(ac.bank_angle)))
			if t_hit < 0.0 and rad_to_deg((-ac.global_basis.z).angle_to(aim)) < 1.5:
				t_hit = i / float(TICKS_PER_SECOND)
		var err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
		var yaw_rate := absf(ac.local_angular_velocity.y)
		results[boost] = [t_hit, max_bank, err, yaw_rate]
		note("%s rudder: within 1.5 deg after %.2f s, max bank %.0f deg, error after 6 s %.2f deg, yaw rate %.3f" % ["stronger" if boost else "normal", t_hit, max_bank, err, yaw_rate])
		cleanup()
	check(results[true][0] > 0.0 and results[true][0] < results[false][0] * 0.9, "stronger rudder not quicker")
	check(results[true][2] < 0.5 and results[true][3] < 0.05, "stronger rudder does not settle")

## "Stronger push": a full push reaches clearly more negative g than the aircraft's own
## negative limit allows by default (at 400 km/h the Spitfire's wing stalls near -3.5 g, so
## the gain is the aerodynamic limit, not the 60 % cap).
func test_stronger_push_reaches_more_negative_g() -> void:
	var peaks := {}
	for boost in [false, true]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 3000.0, 110.0)
		ac.pilot.push_boost = boost
		await run(0.5)
		var peak := 1.0
		for i in 2 * TICKS_PER_SECOND:
			ac.pilot.pitch = -1.0
			ac.pilot.aim_dir = -ac.global_basis.z
			await tree.physics_frame
			peak = minf(peak, ac.g_load)
		peaks[boost] = peak
		cleanup()
	note("full push: %.1f g normal, %.1f g with stronger push (Spitfire limits +7.5 / -3.0 g)" % [peaks[false], peaks[true]])
	check(peaks[true] < peaks[false] - 0.6, "stronger push not stronger")
	check(peaks[true] > -5.0, "push beyond 60 %% of the positive limit")

## Instructor response: smooth (0) and sharp (1) both settle on a 15 deg aim change without
## oscillating, and sharp gets there sooner than normal, normal sooner than smooth.
func test_instructor_response_range() -> void:
	var t := {}
	for r in [0.0, 0.5, 1.0]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 110.0)
		ac.pilot.response = r
		await run(1.5)
		var fwd := -ac.global_basis.z
		var aim := fwd.rotated(Vector3.UP, deg_to_rad(-15.0)).rotated(ac.global_basis.x, deg_to_rad(5.0))
		var t_hit := -1.0
		var overshoot := 0.0
		var prev := 99.0
		var crossings := 0
		for i in 8 * TICKS_PER_SECOND:
			ac.pilot.aim_dir = aim
			await tree.physics_frame
			var err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
			if t_hit < 0.0 and err < 1.5:
				t_hit = i / float(TICKS_PER_SECOND)
			if t_hit >= 0.0:
				overshoot = maxf(overshoot, err)
				if (err > 1.5) != (prev > 1.5):
					crossings += 1
			prev = err
		var final := rad_to_deg((-ac.global_basis.z).angle_to(aim))
		var rates := ac.local_angular_velocity.length()
		t[r] = t_hit
		note("response %.1f: within 1.5 deg after %.2f s, worst error after that %.2f deg, re-crossings %d, final %.2f deg, body rate %.3f" % [r, t_hit, overshoot, crossings, final, rates])
		check(t_hit > 0.0 and final < 0.6 and rates < 0.05, "response %.1f does not settle" % r)
		check(crossings <= 2, "response %.1f oscillates" % r)
		cleanup()
	check(t[1.0] < t[0.5] and t[0.5] < t[0.0], "response not ordered: %s" % [t])

## Zoomed, the same mouse movement turns the aim proportionally less (same distance on screen).
func test_zoom_scales_mouse_aim() -> void:
	if world == null:
		make_world()
	var rig := MouseAimRig.new()
	world.add_child(rig)
	var turns := []
	for fov in [rig.base_fov, MouseAimRig.ZOOM_FOV]:
		rig.camera.fov = fov
		rig.aim_basis = Basis()
		rig.apply_mouse(Vector2(100, 0))
		turns.append(rad_to_deg(Vector3.FORWARD.angle_to(rig.aim_direction())))
	var expected: float = tan(deg_to_rad(MouseAimRig.ZOOM_FOV) * 0.5) / tan(deg_to_rad(rig.base_fov) * 0.5)
	note("100 px: %.2f deg unzoomed, %.2f deg zoomed (ratio %.2f, expected %.2f)" % [turns[0], turns[1], turns[1] / turns[0], expected])
	check(absf(turns[1] / turns[0] - expected) < 0.02, "zoomed aim not scaled")
	rig.queue_free()
