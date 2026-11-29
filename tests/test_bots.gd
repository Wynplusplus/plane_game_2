extends TestCase
## M6: bots fly safely, fight and defend, all through PilotInput.

var terrain: TerrainWorld

func _terrain() -> void:
	terrain = TerrainWorld.new()
	tree.root.add_child(terrain)
	world = terrain
	await tree.physics_frame

func _bot(spec: AircraftSpec, team: int, pos: Vector3, heading: Vector3, skill := 0.6) -> BotController:
	var ac := Aircraft.create(spec, law)
	ac.team = team
	ac.name = "bot_%d_%d" % [team, tree.get_nodes_in_group("aircraft").size()]
	world.add_child(ac)
	ac.ground_height_func = terrain.ground_height
	ac.start_in_air(pos, heading, 120.0)
	var bot := BotController.new()
	bot.aircraft = ac
	bot.world = terrain
	bot.skill = skill
	ac.add_child(bot)
	return bot

func test_bot_patrols_without_crashing() -> void:
	await _terrain()
	var b := await _bot(Content.aircraft("spitfire_mk5"), 0, terrain.airfield_for_team(0).center + Vector3(0, 400, 0), Vector3(1, 0, 0))
	var min_agl := 1e9
	for i in 90 * TICKS_PER_SECOND:
		await tree.physics_frame
		var ac := b.aircraft
		min_agl = minf(min_agl, ac.global_position.y - terrain.ground_height(ac.global_position))
	note("patrol 90 s: min AGL %.0f m, alt %.0f m, state %s, crashed %s" % [min_agl, b.aircraft.global_position.y, b.state, b.aircraft.crashed])
	check(not b.aircraft.crashed and min_agl > 60.0, "patrol unsafe")
	check(b.aircraft.global_position.y > 1500.0, "did not climb to patrol altitude")

func test_bot_shoots_down_straight_flyer() -> void:
	await _terrain()
	var hunter := await _bot(Content.aircraft("spitfire_mk5"), 0, Vector3(0, 2000, 0), Vector3(1, 0, 0))
	var prey := Aircraft.create(Content.aircraft("bf109_f4"), law)
	prey.team = 1
	world.add_child(prey)
	prey.ground_height_func = terrain.ground_height
	prey.start_in_air(Vector3(900, 2100, 300), Vector3(1, 0, 0), 110.0)
	var t := 0.0
	for i in 90 * TICKS_PER_SECOND:
		await tree.physics_frame
		prey.pilot.aim_dir = Vector3(1, 0, 0)
		prey.pilot.throttle = 0.7
		if prey.destroyed:
			t = i / float(TICKS_PER_SECOND)
			break
	note("bot vs non-manoeuvring target: destroyed after %.1f s (%s)" % [t, prey.destroyed])
	check(prey.destroyed, "bot failed to shoot down a straight-flying target in 90 s")
	check(not hunter.aircraft.crashed, "hunter crashed")

func test_bot_breaks_when_attacked() -> void:
	await _terrain()
	var b := await _bot(Content.aircraft("spitfire_mk5"), 0, Vector3(0, 2000, 0), Vector3(1, 0, 0))
	var attacker := Aircraft.create(Content.aircraft("bf109_f4"), law)
	attacker.team = 1
	world.add_child(attacker)
	attacker.ground_height_func = terrain.ground_height
	attacker.start_in_air(Vector3(-400, 2000, 0), Vector3(1, 0, 0), 125.0)
	var saw_defend := false
	var start_hdg := heading_deg(Vector3(1, 0, 0))
	for i in 4 * TICKS_PER_SECOND:
		await tree.physics_frame
		attacker.pilot.aim_dir = (b.aircraft.global_position - attacker.global_position).normalized()
		saw_defend = saw_defend or b.state == "defend"
	var turned := absf(wrapf(heading_deg(-b.aircraft.global_basis.z) - start_hdg, -180, 180))
	note("attacked from 400 m behind: defend %s, heading change in 4 s %.0f deg" % [saw_defend, turned])
	check(saw_defend and turned > 40.0, "no defensive break")

func test_bot_duel_is_resolved() -> void:
	await _terrain()
	var a := await _bot(Content.aircraft("spitfire_mk5"), 0, Vector3(-1500, 2200, 0), Vector3(1, 0, 0), 0.7)
	var b := await _bot(Content.aircraft("bf109_f4"), 1, Vector3(1500, 2200, 200), Vector3(-1, 0, 0), 0.7)
	var t := -1.0
	var min_agl := 1e9
	var causes := []
	for x: BotController in [a, b]:
		x.aircraft.shot_down.connect(func(_ac, att, cause): causes.append(cause if att == null else "%s by %s" % [cause, att.spec.id]))
	for i in 240 * TICKS_PER_SECOND:
		await tree.physics_frame
		for x: BotController in [a, b]:
			if x.aircraft.can_fight():
				min_agl = minf(min_agl, x.aircraft.global_position.y - terrain.ground_height(x.aircraft.global_position))
		if not a.aircraft.can_fight() or not b.aircraft.can_fight():
			t = i / float(TICKS_PER_SECOND)
			break
	note("1v1 bot duel: over after %.0f s; spit %s, 109 %s; causes %s; min AGL of fighting bots %.0f m" % [t, "down" if not a.aircraft.can_fight() else "up", "down" if not b.aircraft.can_fight() else "up", causes, min_agl])
	check(t > 0.0, "nobody won a 4 minute duel")
	check(not ("crashed" in causes), "a bot flew into the ground undamaged")
