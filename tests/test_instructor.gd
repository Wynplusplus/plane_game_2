extends TestCase
## The mouse-aim instructor: turns to the aim, respects the G limit, hands axes over to
## manual input and back, and pulls out before the ground.


func _init() -> void:
	# These targets were written for Plane Game 2's own law (now "legacy", switchable with N);
	# the wt-mouse-aim port has its own tests in test_chase_law.gd.
	law = "legacy"

func test_turn_90_right() -> void:
	var spec := Content.aircraft("spitfire_mk5")
	var ac := spawn(spec, 1500.0, 120.0)
	ac.pilot.aim_dir = Vector3.RIGHT
	var max_g := 0.0
	var reached := -1.0
	for i in 20 * TICKS_PER_SECOND:
		await tree.physics_frame
		max_g = maxf(max_g, ac.g_load)
		var err := absf(heading_deg(ac.linear_velocity) - -90.0)
		if reached < 0.0 and err < 5.0:
			reached = i / float(TICKS_PER_SECOND)
	note("90 deg turn: reached in %.1f s, max %.1f g, end alt %.0f, end ias %.0f km/h" % [reached, max_g, ac.altitude, ac.ias() * 3.6])
	check(reached > 0.0 and reached < 12.0, "heading not reached in 12 s (%.1f)" % reached)
	check(max_g < spec.g_limit + 1.0, "exceeded G limit: %.1f" % max_g)
	check(absf(ac.altitude - 1500.0) < 250.0, "altitude changed to %.0f" % ac.altitude)
	var final_err := absf(heading_deg(ac.linear_velocity) - -90.0)
	check(final_err < 3.0, "heading settled %.1f deg off" % final_err)
	check(absf(rad_to_deg(ac.bank_angle)) < 10.0, "not rolled level: bank %.1f" % rad_to_deg(ac.bank_angle))

func test_turn_reversal_180() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 130.0)
	ac.pilot.aim_dir = Vector3.BACK
	await run(25.0)
	var err := absf(absf(heading_deg(ac.linear_velocity)) - 180.0)
	var slip := rad_to_deg(ac.sideslip_angle)
	note("180: heading err %.1f, slip %.1f, alt %.0f, ias %.0f km/h" % [err, slip, ac.altitude, ac.ias() * 3.6])
	check(err < 3.0, "180 deg reversal ended %.1f deg off" % err)
	# Nose on the aim is not enough: the flight path must come round too (no held skid).
	check(absf(slip) < 2.0, "still skidding %.1f deg after the reversal" % slip)

func test_manual_roll_override_and_release() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 120.0)
	ac.pilot.aim_dir = Vector3.FORWARD
	ac.pilot.roll = -1.0  # roll right
	ac.pilot.aim_active = false  # keys take over (manual handoff)
	await run(0.8)
	var bank := rad_to_deg(ac.bank_angle)
	note("bank after 0.8 s manual roll: %.0f" % bank)
	check(bank < -40.0, "manual roll did not override: bank %.0f" % bank)
	ac.pilot.roll = 0.0
	ac.pilot.aim_active = true
	await run(8.0)
	var bank_after := rad_to_deg(ac.bank_angle)
	var heading_err := absf(heading_deg(ac.linear_velocity))
	note("after release: bank %.0f, heading err %.1f" % [bank_after, heading_err])
	check(absf(bank_after) < 10.0, "instructor did not take roll back: bank %.0f" % bank_after)
	check(heading_err < 10.0, "instructor did not return to aim: %.1f deg" % heading_err)

func test_ground_avoidance_in_dive() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 800.0, 150.0)
	var dive := Vector3(0, -sin(deg_to_rad(45.0)), -cos(deg_to_rad(45.0)))
	ac.global_transform = Transform3D(Basis.looking_at(dive, Vector3.UP), ac.global_position)
	ac.linear_velocity = dive * 150.0
	ac.pilot.aim_dir = dive  # pilot keeps aiming at the ground
	var min_alt := 1e9
	for i in 15 * TICKS_PER_SECOND:
		await tree.physics_frame
		min_alt = minf(min_alt, ac.altitude)
	note("dive from 800 m at 45 deg: min alt %.0f, end alt %.0f" % [min_alt, ac.altitude])
	check(min_alt > 20.0, "flew into the ground (min alt %.0f)" % min_alt)

func test_no_ground_avoidance_when_high() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 3000.0, 120.0)
	var down := Vector3(0, -0.5, -1).normalized()
	ac.pilot.aim_dir = down
	await run(3.0)
	check(ac.instructor().avoiding_ground == 0.0, "ground avoidance active at %.0f m" % ac.altitude)
	check(ac.linear_velocity.normalized().y < -0.2, "did not follow a moderate dive aim")

func test_low_speed_disturbance_damps() -> void:
	# The rate loop must stay stable at low speed, where the airframe responds slowly.
	for id: String in SAMPLE_AIRCRAFT:
		var ac := spawn(Content.aircraft(id), 800.0, 62.0)
		ac.angular_velocity = ac.global_basis * Vector3(0.6, 0.1, 0.8)
		await run(7.0)
		var rates := ac.local_angular_velocity
		note("%s after kick at 220 km/h: rates %s, g %.2f" % [id, rates, ac.g_load])
		check(rates.length() < 0.05 and absf(ac.g_load - 1.0) < 0.15, "%s still oscillating: %s" % [id, rates])
		cleanup()

func test_aim_tracking_has_no_lag() -> void:
	# Aim swinging at 10 deg/s (a steady mouse movement): the nose must stay on it.
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	await run(2.0)
	var aim := Vector3.FORWARD
	var worst := 0.0
	for i in 6 * TICKS_PER_SECOND:
		aim = Basis(Vector3.UP, deg_to_rad(-10.0) / TICKS_PER_SECOND) * aim
		ac.pilot.aim_dir = aim
		await tree.physics_frame
		if i > 3 * TICKS_PER_SECOND:
			worst = maxf(worst, rad_to_deg((-ac.global_basis.z).angle_to(aim)))
	note("tracking 10 deg/s: worst nose error %.2f deg" % worst)
	check(worst < 0.6, "nose lags the aim by %.2f deg" % worst)

func test_small_aim_step_is_quick() -> void:
	# A 3 deg flick up or sideways settles within 0.5 deg quickly.
	for dir: Vector3 in [Vector3(0, 0.0524, -1).normalized(), Vector3(0.0524, 0, -1).normalized()]:
		var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
		await run(1.0)
		ac.pilot.aim_dir = dir
		var t := -1.0
		for i in 3 * TICKS_PER_SECOND:
			await tree.physics_frame
			if (-ac.global_basis.z).angle_to(dir) < deg_to_rad(0.5):
				t = i / float(TICKS_PER_SECOND)
				break
		note("3 deg step %s: within 0.5 deg after %.2f s" % [dir, t])
		check(t > 0.0 and t < 0.9, "3 deg step took %.2f s" % t)
		cleanup()

func test_keys_fly_the_aircraft_when_aim_inactive() -> void:
	# Flying on the keys (aim_active = false): the instructor must not steer toward the aim,
	# only assist the key input.
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	ac.pilot.aim_dir = Vector3.RIGHT  # far off: would make the instructor turn hard
	ac.pilot.aim_active = false
	await run(2.0)
	var heading := heading_deg(ac.linear_velocity)
	note("aim inactive, no keys, aim 90 deg right: heading %.1f after 2 s" % heading)
	check(absf(heading) < 3.0, "instructor steered toward an inactive aim (heading %.1f)" % heading)
	ac.pilot.pitch = 1.0
	await run(0.5)
	note("pitch key held: pitch rate %.2f rad/s, g %.1f" % [ac.local_angular_velocity.x, ac.g_load])
	check(ac.local_angular_velocity.x > 0.2, "pitch key did not pitch the aircraft")
	check(ac.g_load < Content.aircraft("spitfire_mk5").g_limit + 1.0, "G limit not applied on keys (%.1f g)" % ac.g_load)
	# Release with the aim reset to the nose: no jump in the controls.
	ac.pilot.pitch = 0.0
	ac.pilot.aim_dir = -ac.global_basis.z
	ac.pilot.aim_active = true
	var worst := 0.0
	for i in TICKS_PER_SECOND:
		await tree.physics_frame
		worst = maxf(worst, absf(ac.get_control_command("roll")) + absf(ac.get_control_command("yaw")))
	note("after release: worst roll+yaw command %.2f" % worst)
	check(worst < 1.0, "controls jumped when the aim resumed (%.2f)" % worst)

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
