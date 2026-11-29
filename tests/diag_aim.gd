extends TestCase
## Diagnostic (not run by default): step response and tracking lag of the instructor.
## Use from a throwaway tests/test_zz_*.gd that calls diag().

static func nose_error_deg(ac: Aircraft, aim: Vector3) -> float:
	return rad_to_deg((-ac.global_basis.z).angle_to(aim))

func step(spec: AircraftSpec, yaw_deg: float, pitch_deg: float) -> String:
	var ac := spawn(spec, 1500.0, 110.0)
	await run(3.0)  # settle level
	var fwd := -ac.global_basis.z
	var h := Vector3(fwd.x, 0, fwd.z).normalized()
	var aim := (Basis(Vector3.UP, deg_to_rad(-yaw_deg)) * h).rotated((Vector3.UP.cross(h)).normalized(), deg_to_rad(pitch_deg)).normalized()
	ac.pilot.aim_dir = aim
	var t_half := -1.0
	var t_settle := -1.0
	var max_err := 0.0
	var samples := []
	for i in 4 * TICKS_PER_SECOND:
		await tree.physics_frame
		var e := nose_error_deg(ac, aim)
		var t := i / float(TICKS_PER_SECOND)
		if t_half < 0 and e < 0.5:
			t_half = t
		if i % 30 == 0:
			samples.append("%.1f" % e)
	var final := nose_error_deg(ac, aim)
	cleanup()
	return "step yaw %+.0f pitch %+.0f: <0.5deg at %.2f s, end err %.2f deg, trace %s" % [yaw_deg, pitch_deg, t_half, final, ", ".join(samples)]

func track(spec: AircraftSpec, rate_dps: float) -> String:
	var ac := spawn(spec, 1500.0, 110.0)
	await run(3.0)
	var fwd := -ac.global_basis.z
	var aim := Vector3(fwd.x, 0, fwd.z).normalized()
	var errs := []
	for i in 6 * TICKS_PER_SECOND:
		aim = Basis(Vector3.UP, deg_to_rad(-rate_dps) / TICKS_PER_SECOND) * aim
		ac.pilot.aim_dir = aim
		await tree.physics_frame
		if i > 3 * TICKS_PER_SECOND and i % 60 == 0:
			errs.append("%.1f" % nose_error_deg(ac, aim))
			var fa := ac.instructor()
			note("   bank %.1f rate %s demand %s cmd %s pitchPID p %.3f i %.3f err %.3f rateerr %s" % [rad_to_deg(ac.bank_angle), ac.local_angular_velocity, fa.control_input * fa.max_angular_rates, fa.control_command, fa.pitch_assist_pid.proportional_output, fa.pitch_assist_pid.integral_output, fa.pitch_assist_pid._last_error, fa.angular_rate_error])
	cleanup()
	return "track %.0f deg/s: lag %s deg" % [rate_dps, ", ".join(errs)]

func diag() -> void:
	var spec: AircraftSpec = preload("res://aircraft/data/spitfire_mk5.gd").make()
	note(await step(spec, 0, 0))
	note(await step(spec, 3, 0))
	note(await step(spec, 0, 3))
	note(await step(spec, 0, -3))
	note(await step(spec, 10, 0))
	note(await track(spec, 5))
	note(await track(spec, 15))
