extends TestCase
## Sign conventions of the control chain: +pitch = nose up (+X rate), +yaw = nose left
## (+Y rate), +roll = roll left (+Z rate), all in body axes, with no assist.

const Spit := preload("res://aircraft/data/spitfire_mk5.gd")

func _response(axis: String) -> Vector3:
	var ac := spawn(Spit.make(), 1500.0, 120.0)
	ac.pilot.mouse_aim = false
	ac.pilot.set(axis, 1.0)
	await run(0.3)
	var rate := ac.local_angular_velocity
	cleanup()
	return rate

func test_pitch_up_is_positive_x() -> void:
	var r: Vector3 = await _response("pitch")
	check(r.x > 0.1, "pitch +1 gave body rates %s" % r)

func test_roll_left_is_positive_z() -> void:
	var r: Vector3 = await _response("roll")
	check(r.z > 0.3, "roll +1 gave body rates %s" % r)

func test_yaw_left_is_positive_y() -> void:
	var r: Vector3 = await _response("yaw")
	check(r.y > 0.02, "yaw +1 gave body rates %s" % r)

func test_hands_off_is_stable() -> void:
	# No assist, no input: a stable aircraft must not diverge within 10 s.
	var ac := spawn(Spit.make(), 1500.0, 120.0)
	ac.pilot.mouse_aim = false
	await run(10.0)
	var rates := ac.local_angular_velocity
	note("hands-off after 10 s: alt %.0f, ias %.0f km/h, rates %s" % [ac.altitude, ac.ias() * 3.6, rates])
	check(rates.length() < 0.3, "hands-off diverged, rates %s" % rates)
