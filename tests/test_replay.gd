extends TestCase
## M9: a recorded bot battle plays back through the client path and matches the original.

func test_record_and_play_back() -> void:
	var battle_script := load("res://scenes/battle.gd")
	battle_script.config = {"bots": 2, "spectate": true, "skill": 0.6}
	var original: Node = load("res://scenes/battle.tscn").instantiate()
	tree.root.add_child(original)
	await run(6.0)
	var positions := {}
	var frames: int = original.net._rec_frames.size()
	var path := "user://replays/test.replay"
	check(original.net.save_replay(path) == path, "replay not saved")
	# Positions at the last recorded frame, by aircraft name.
	var last: Array = Wire.decode_snapshot(original.net._rec_frames[frames - 1])
	var names := {}
	for a: Aircraft in original.rules.pilots:
		names[a.get_meta("net_id")] = String(a.name)
	for entry: Array in last[4]:
		positions[names[entry[0]]] = entry[1][0]
	original.free()
	battle_script.config = {"net": "replay", "replay_path": path}
	var viewer: Node = load("res://scenes/battle.tscn").instantiate()
	tree.root.add_child(viewer)
	battle_script.config = {}
	var length: Vector2 = viewer.net.playback_length()
	note("recorded %d frames (%.1f s), %d aircraft" % [frames, length.y - length.x, positions.size()])
	check(viewer.rules.pilots.size() == positions.size(), "replay has %d aircraft, recorded %d" % [viewer.rules.pilots.size(), positions.size()])
	# Play to the end and compare with the recorded end state.
	await run(length.y - length.x + 0.5)
	var worst := 0.0
	for a: Aircraft in viewer.rules.pilots:
		worst = maxf(worst, a.global_position.distance_to(positions[String(a.name)]))
	note("replay end vs recording: worst %.1f m" % worst)
	check(worst < 1.0, "replay diverges from the recording by %.1f m" % worst)
	viewer.free()
	DirAccess.remove_absolute(path)
