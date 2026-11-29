extends TestCase

func test_level_flight_log() -> void:
	var ac := spawn(preload("res://aircraft/data/spitfire_mk5.gd").make(), 1500.0, 110.0)
	for s in 10:
		await run(1.0)
		note("t=%2d alt=%6.0f ias=%5.0f km/h aoa=%5.1f g=%4.2f pitch_cmd=%5.2f thrust=%5.0f" % [s + 1, ac.altitude, ac.ias() * 3.6, rad_to_deg(ac.angle_of_attack), ac.g_load, ac.get_control_command("pitch"), ac.engine.thrust_n])
	check(absf(ac.altitude - 1500.0) < 300.0, "altitude drifted to %.0f" % ac.altitude)
