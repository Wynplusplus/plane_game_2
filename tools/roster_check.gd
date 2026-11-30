extends SceneTree
## Flies every aircraft of the roster (or the given ids): a bot patrols over flat ground for
## 20 s from 1500 m; reports crashes, NaN states, altitude loss and speed far from expected.
##   godot --headless --path . --fixed-fps 120 -s res://tools/roster_check.gd -- [id...]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = Array(Content.aircraft_ids())
	var world := FlatWorld.new()
	root.add_child(world)
	var bad := 0
	for id: String in ids:
		var spec := Content.aircraft(id)
		var ac := Aircraft.create(spec, "chase")
		ac.team = 0
		world.add_child(ac)
		var v0 := clampf(spec.ref_top_speed_kmh / 3.6 * 0.7, spec.tuned_airspeed * 0.9, 250.0)
		# Away from the patrol point (straight above the origin on the flat world).
		ac.start_in_air(Vector3(-8000, 1500, 0), Vector3(1, 0, 0), v0)
		var bot := BotController.new()
		bot.aircraft = ac
		bot.world = world
		ac.add_child(bot)
		var min_alt := 1e9
		var nan := false
		for i in 20 * 120:
			await physics_frame
			if not ac.global_position.is_finite() or not ac.linear_velocity.is_finite():
				nan = true
				break
			min_alt = minf(min_alt, ac.global_position.y)
		var speed := ac.linear_velocity.length() * 3.6
		var problems := []
		if nan:
			problems.append("NaN state")
		if ac.crashed or ac.destroyed:
			problems.append("crashed")
		if min_alt < 900.0:
			problems.append("lost altitude (min %.0f m)" % min_alt)
		if speed < spec.ref_top_speed_kmh * 0.3 or speed > spec.ref_top_speed_kmh * 1.25:
			problems.append("speed %.0f km/h" % speed)
		if problems.is_empty():
			print("ok    %-22s %4.0f km/h  min alt %5.0f m  g %.1f" % [id, speed, min_alt, ac.g_load])
		else:
			bad += 1
			print("FAIL  %-22s %s" % [id, ", ".join(problems)])
		ac.queue_free()
		await physics_frame
	print("roster check: %d aircraft, %d with problems" % [ids.size(), bad])
	quit(1 if bad > 0 else 0)
