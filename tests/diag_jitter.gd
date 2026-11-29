extends TestCase
## Diagnostic: roll activity for small, mouse-like aim inputs. The aim is updated every
## second physics tick (60 fps rendering), like real mouse input.

static func rms(values: Array) -> float:
	var s := 0.0
	for v: float in values:
		s += v * v
	return sqrt(s / maxf(1.0, values.size()))

## Small alternating sideways flicks of `deg` every second.
func flicks(spec: AircraftSpec, deg: float) -> String:
	var ac := spawn(spec, 1500.0, 110.0)
	await run(2.0)
	var base := -ac.global_basis.z
	base = Vector3(base.x, 0, base.z).normalized()
	var roll_rates := []
	var max_bank := 0.0
	var nose_err := []
	for i in 8 * TICKS_PER_SECOND:
		var side := 1.0 if (i / TICKS_PER_SECOND) % 2 == 0 else -1.0
		if i % 2 == 0:
			ac.pilot.aim_dir = Basis(Vector3.UP, deg_to_rad(deg * side)) * base
		await tree.physics_frame
		roll_rates.append(ac.local_angular_velocity.z)
		max_bank = maxf(max_bank, absf(rad_to_deg(ac.bank_angle)))
		if i % TICKS_PER_SECOND > 60:
			nose_err.append(rad_to_deg((-ac.global_basis.z).angle_to(ac.pilot.aim_dir)))
	cleanup()
	return "flicks %.1f deg: roll-rate rms %.3f rad/s, max bank %.1f deg, nose err (2nd half of each s) rms %.2f deg" % [deg, rms(roll_rates), max_bank, rms(nose_err)]

## Slow sweep with 60 fps stepped aim plus small hand noise.
func sweep(spec: AircraftSpec, rate_dps: float, noise_deg := 0.15) -> String:
	var ac := spawn(spec, 1500.0, 110.0)
	await run(2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var yaw := 0.0
	var base := -ac.global_basis.z
	base = Vector3(base.x, 0, base.z).normalized()
	var roll_rates := []
	var banks := []
	var errs := []
	for i in 8 * TICKS_PER_SECOND:
		if i % 2 == 0:
			yaw += deg_to_rad(rate_dps) * 2.0 / TICKS_PER_SECOND + deg_to_rad(rng.randf_range(-noise_deg, noise_deg))
			ac.pilot.aim_dir = Basis(Vector3.UP, -yaw) * base
		await tree.physics_frame
		if i > 2 * TICKS_PER_SECOND:
			roll_rates.append(ac.local_angular_velocity.z)
			banks.append(rad_to_deg(ac.bank_angle))
			errs.append(rad_to_deg((-ac.global_basis.z).angle_to(ac.pilot.aim_dir)))
	cleanup()
	var mean := 0.0
	for b: float in banks:
		mean += b / banks.size()
	var dev := []
	for b: float in banks:
		dev.append(b - mean)
	return "sweep %.0f deg/s, noise %.2f: roll-rate rms %.3f rad/s, bank wobble rms %.2f deg, nose err rms %.2f deg" % [rate_dps, noise_deg, rms(roll_rates), rms(dev), rms(errs)]

func diag() -> void:
	var spec: AircraftSpec = preload("res://aircraft/data/spitfire_mk5.gd").make()
	note(await flicks(spec, 1.0))
	note(await flicks(spec, 3.0))
	for n: float in [0.15, 0.05]:
		note(await sweep(spec, 0.0, n))
		note(await sweep(spec, 3.0, n))
		note(await sweep(spec, 10.0, n))
