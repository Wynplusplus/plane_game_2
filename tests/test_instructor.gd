extends TestCase
## The mouse-aim instructor: turns to the aim, respects the G limit, hands axes over to
## manual input and back, and pulls out before the ground.

const Spit := preload("res://aircraft/data/spitfire_mk5.gd")

func test_turn_90_right() -> void:
	var spec := Spit.make()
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
	var ac := spawn(Spit.make(), 2000.0, 130.0)
	ac.pilot.aim_dir = Vector3.BACK
	await run(25.0)
	var err := absf(absf(heading_deg(ac.linear_velocity)) - 180.0)
	note("180: heading err %.1f, alt %.0f, ias %.0f km/h" % [err, ac.altitude, ac.ias() * 3.6])
	check(err < 5.0, "180 deg reversal ended %.1f deg off" % err)

func test_manual_roll_override_and_release() -> void:
	var ac := spawn(Spit.make(), 1500.0, 120.0)
	ac.pilot.aim_dir = Vector3.FORWARD
	ac.pilot.roll = -1.0  # roll right
	await run(0.8)
	var bank := rad_to_deg(ac.bank_angle)
	note("bank after 0.8 s manual roll: %.0f" % bank)
	check(bank < -40.0, "manual roll did not override: bank %.0f" % bank)
	ac.pilot.roll = 0.0
	await run(8.0)
	var bank_after := rad_to_deg(ac.bank_angle)
	var heading_err := absf(heading_deg(ac.linear_velocity))
	note("after release: bank %.0f, heading err %.1f" % [bank_after, heading_err])
	check(absf(bank_after) < 10.0, "instructor did not take roll back: bank %.0f" % bank_after)
	check(heading_err < 10.0, "instructor did not return to aim: %.1f deg" % heading_err)

func test_ground_avoidance_in_dive() -> void:
	var ac := spawn(Spit.make(), 800.0, 150.0)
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
	var ac := spawn(Spit.make(), 3000.0, 120.0)
	var down := Vector3(0, -0.5, -1).normalized()
	ac.pilot.aim_dir = down
	await run(3.0)
	check(ac.instructor().avoiding_ground == 0.0, "ground avoidance active at %.0f m" % ac.altitude)
	check(ac.linear_velocity.normalized().y < -0.2, "did not follow a moderate dive aim")
