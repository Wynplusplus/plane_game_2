extends TestCase
func test_diag_slip_sign() -> void:
	var ac := spawn(preload("res://aircraft/data/spitfire_mk5.gd").make(), 1500.0, 110.0)
	ac.pilot.mouse_aim = false
	ac.pilot.yaw = 1.0
	await run(0.6)
	note("yaw +1 (nose left) -> sideslip %+.2f deg, body vel x %+.2f" % [rad_to_deg(ac.sideslip_angle), (ac.linear_velocity * ac.global_basis).x])
