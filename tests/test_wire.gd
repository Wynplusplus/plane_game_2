extends TestCase
## R3: the compact network encoding (snapshots and pilot input).

func test_snapshot_round_trip_and_size() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var planes := []
	for i in 16:
		var q := Quaternion(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(-3, 3))
		var state := [Vector3(rng.randf_range(-16000, 16000), rng.randf_range(0, 9000), rng.randf_range(-16000, 16000)), q,
			Vector3(rng.randf_range(-200, 200), rng.randf_range(-100, 100), rng.randf_range(-200, 200)),
			Vector3(rng.randf_range(-3, 3), rng.randf_range(-3, 3), rng.randf_range(-3, 3)), rng.randf_range(0, 1.1), rng.randi() % 16]
		var dmg := [DamageModel.PARTS.keys().map(func(_k): return snappedf(rng.randf_range(0, 140), 0.1)), rng.randf() < 0.5, rng.randf() < 0.5]
		planes.append([i + 1, state, dmg])
	var b := Wire.encode_snapshot(1234.5, 600.0, 900, 750, 3, planes)
	var no_dmg := Wire.encode_snapshot(1234.5, 600.0, 900, 750, 3, planes.map(func(p): return [p[0], p[1]]))
	note("16 aircraft: %d bytes without damage, %d with damage (MTU ~1392)" % [no_dmg.size(), b.size()])
	check(no_dmg.size() < 700 and b.size() < 1392, "snapshot too large")
	var s := Wire.decode_snapshot(b)
	check(s.size() == 6 and s[4].size() == 16 and s[5] == 3 and s[2] == 900, "header wrong")
	var worst := Vector4.ZERO   # pos, rot (deg), vel, angvel
	for i in 16:
		var a: Array = planes[i][1]
		var d: Array = s[4][i][1]
		worst.x = maxf(worst.x, (a[0] as Vector3).distance_to(d[0]))
		worst.y = maxf(worst.y, rad_to_deg((a[1] as Quaternion).angle_to(d[1])))
		worst.z = maxf(worst.z, (a[2] as Vector3).distance_to(d[2]))
		worst.w = maxf(worst.w, (a[3] as Vector3).distance_to(d[3]))
		check(d[5] == a[5], "flags lost")
		check(s[4][i][2][1] == planes[i][2][1] and s[4][i][2][2] == planes[i][2][2], "fire/oil lost")
		for k in DamageModel.PARTS.size():
			check(absf(s[4][i][2][0][k] - planes[i][2][0][k]) < 0.06, "damage value off")
	note("worst error: position %.3f m, rotation %.3f deg, velocity %.3f m/s, rate %.4f rad/s" % [worst.x, worst.y, worst.z, worst.w])
	check(worst.x < 0.01 and worst.y < 0.02 and worst.z < 0.05 and worst.w < 0.002, "quantisation too coarse")

func test_malformed_data_is_rejected() -> void:
	check(Wire.decode_snapshot(PackedByteArray()).is_empty(), "empty snapshot accepted")
	var b := Wire.encode_snapshot(1.0, 1.0, 1, 1, 0, [[1, [Vector3.ONE, Quaternion.IDENTITY, Vector3.ZERO, Vector3.ZERO, 1.0, 0]]])
	check(Wire.decode_snapshot(b.slice(0, b.size() - 3)).is_empty(), "truncated snapshot accepted")
	var bad := b.duplicate()
	bad.encode_float(Wire.HEADER + 4, INF)
	check(Wire.decode_snapshot(bad).is_empty(), "non-finite position accepted")
	var p := PilotInput.new()
	check(Wire.decode_input(PackedByteArray([1, 2, 3]), p) == -1, "short input accepted")
	var src := PilotInput.new()
	src.aim_dir = Vector3(0.2, 0.3, -0.9).normalized()
	src.pitch = 0.5
	src.throttle = 1.1
	src.fire_primary = true
	src.gear_down = true
	src.rudder_boost = true
	src.push_boost = true
	src.response = 0.8
	src.neural_aim = true
	var enc := Wire.encode_input(77, src)
	check(Wire.decode_input(enc, p) == 77, "seq lost")
	check(p.aim_dir.angle_to(src.aim_dir) < 0.001 and absf(p.pitch - 0.5) < 0.001 and absf(p.throttle - 1.1) < 0.01 and p.fire_primary and p.gear_down \
		and p.rudder_boost and p.push_boost and absf(p.response - 0.8) < 0.01 and p.neural_aim, "input not round-tripped")
	# Hostile values stay in range.
	var evil := enc.duplicate()
	evil.encode_u8(17, 255)
	evil.encode_s16(5, 0)
	evil.encode_s16(7, 0)
	evil.encode_s16(9, 0)
	var q := PilotInput.new()
	var before := q.aim_dir
	Wire.decode_input(evil, q)
	check(q.throttle <= 1.1 and q.aim_dir == before, "out-of-range input accepted")
	PilotInput.new()
