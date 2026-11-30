extends TestCase
## The neural mouse-aim law (control/neural_law.gd, weights in control/neural_law.json):
## it loads, reaches and holds aims on trained and never-trained aircraft, and the keys still
## override it.

func test_weights_load() -> void:
	var n := NeuralLaw.new()
	note("layers %s, %d parameters" % [n.layers, n.params.size()])
	check(n.ready(), "neural law weights missing or the wrong size")

func _fly(id: String, speed: float, step_deg: float, phi_deg: float, neural: bool) -> Array:
	var ac := spawn(Content.aircraft(id), 3000.0, speed)
	ac.pilot.neural_aim = neural
	ac.pilot.push_boost = true
	await run(0.5)
	var b := ac.global_basis
	var s := deg_to_rad(step_deg)
	var p := deg_to_rad(phi_deg)
	var aim := (b.x * sin(s) * cos(p) + b.y * sin(s) * sin(p) - b.z * cos(s)).normalized()
	var t_hit := -1.0
	var worst_after := 0.0
	for i in 12 * TICKS_PER_SECOND:
		ac.pilot.aim_dir = aim
		await tree.physics_frame
		var err := rad_to_deg((-ac.global_basis.z).angle_to(aim))
		if t_hit < 0.0 and err < 1.5:
			t_hit = i / float(TICKS_PER_SECOND)
		if t_hit >= 0.0:
			worst_after = maxf(worst_after, err)
	var final := rad_to_deg((-ac.global_basis.z).angle_to(aim))
	var rate := ac.local_angular_velocity.length()
	cleanup()
	return [t_hit, worst_after, final, rate]

func test_reaches_and_holds_aims() -> void:
	# Spitfire (trained on), La-5FN and P-47D (never seen in training).
	for c: Array in [["spitfire_mk5", 110.0], ["la5fn", 120.0], ["p47d22", 130.0]]:
		for step: Array in [[5.0, 30.0], [30.0, 200.0], [90.0, 120.0]]:
			var nn: Array = await _fly(c[0], c[1], step[0], step[1], true)
			var ch: Array = await _fly(c[0], c[1], step[0], step[1], false)
			note("%s %3.0f deg: neural %.2f s (worst after %.1f, final %.2f, rate %.3f) | chase %.2f s (worst after %.1f)" % [c[0], step[0], nn[0], nn[1], nn[2], nn[3], ch[0], ch[1]])
			check(nn[0] > 0.0 and nn[2] < 1.0 and nn[3] < 0.08, "%s %.0f deg: neural law does not settle" % [c[0], step[0]])
			check(ch[0] < 0.0 or nn[0] <= ch[0] * 1.05, "%s %.0f deg: neural law slower than the chase law" % [c[0], step[0]])

func test_keys_override_neural() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 3000.0, 110.0)
	ac.pilot.neural_aim = true
	await run(0.5)
	var aim := -ac.global_basis.z
	for i in TICKS_PER_SECOND:
		ac.pilot.aim_dir = aim
		ac.pilot.pitch = 1.0
		await tree.physics_frame
	var pitch_rate := ac.local_angular_velocity.x
	note("pitch key held for 1 s against a level aim: pitch rate %.2f rad/s" % pitch_rate)
	check(pitch_rate > 0.2, "key does not override the neural law")
