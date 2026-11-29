extends TestCase
## Landing gear: resting on a runway, take-off, retraction.


func test_rests_on_the_runway() -> void:
	make_world()
	var ac := Aircraft.create(Content.aircraft("spitfire_mk5"), law, true)
	world.add_child(ac)
	ac.start_on_ground(Vector3(0, 0, 0), Vector3.FORWARD)
	await run(5.0)
	var pitch := rad_to_deg(asin((-ac.global_basis.z).y))
	note("at rest: height of CG %.2f m, pitch %.1f deg, speed %.2f m/s, on ground %s, crashed %s" % [ac.global_position.y, pitch, ac.linear_velocity.length(), ac.gear.on_ground(), ac.crashed])
	check(not ac.crashed and ac.gear.on_ground(), "did not rest on its wheels")
	check(pitch > 5.0 and pitch < 16.0, "tail-dragger attitude wrong: %.1f deg" % pitch)
	check(ac.linear_velocity.length() < 0.5, "not at rest")

func test_takes_off() -> void:
	make_world()
	var ac := Aircraft.create(Content.aircraft("spitfire_mk5"), law, true)
	world.add_child(ac)
	ac.start_on_ground(Vector3(0, 0, 0), Vector3.FORWARD)
	await run(1.0)
	ac.pilot.throttle = 1.0
	ac.pilot.brake = 0.0
	ac.pilot.aim_dir = Vector3(0, sin(deg_to_rad(4.0)), -cos(deg_to_rad(4.0)))
	var lift_off := -1.0
	var roll_dev := 0.0
	for i in 40 * TICKS_PER_SECOND:
		await tree.physics_frame
		if lift_off < 0.0:
			roll_dev = maxf(roll_dev, absf(ac.global_position.x))
		if lift_off < 0.0 and not ac.gear.on_ground() and ac.global_position.y > 3.0:
			lift_off = i / float(TICKS_PER_SECOND)
			note("at lift-off: %.0f m down the runway, %.1f m off the centre line (worst on the roll %.1f m)" % [-ac.global_position.z, ac.global_position.x, roll_dev])
	note("take-off: lift-off after %.1f s, now %.0f m, %.0f km/h IAS, %.1f m off the centre line, crashed %s" % [lift_off, ac.global_position.y, ac.ias() * 3.6, absf(ac.global_position.x), ac.crashed])
	check(not ac.crashed and ac.global_position.y > 60.0, "did not take off")
	check(lift_off > 3.0 and lift_off < 30.0, "lift-off time %.1f s implausible" % lift_off)
	check(roll_dev < 10.0, "swung off the runway on the take-off roll (%.1f m)" % roll_dev)
	ac.pilot.gear_down = false
	await run(0.5)
	check(not ac.gear.down and ac.gear.wheels.is_empty(), "gear did not retract")
