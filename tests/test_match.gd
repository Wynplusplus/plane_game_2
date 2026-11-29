extends TestCase
## M5: match rules (tickets, one life, bounds, repair on the own airfield, end conditions).

const Spit := preload("res://aircraft/data/spitfire_mk5.gd")
var terrain: TerrainWorld
var rules: MatchRules

func _setup_match() -> void:
	terrain = TerrainWorld.new()
	tree.root.add_child(terrain)
	world = terrain
	rules = MatchRules.new()
	rules.setup(terrain)
	terrain.add_child(rules)
	await tree.physics_frame

func _plane(team: int, pos: Vector3, pname: String) -> Aircraft:
	var ac := Aircraft.create(Spit.make(), law)
	ac.team = team
	world.add_child(ac)
	ac.ground_height_func = terrain.ground_height
	ac.start_in_air(pos, Vector3(1, 0, 0), 110.0)
	rules.register_aircraft(ac, pname)
	return ac

func test_kill_costs_tickets_and_credits() -> void:
	await _setup_match()
	var a := _plane(0, Vector3(0, 2000, 0), "Blue1")
	var b := _plane(1, Vector3(0, 2000, 500), "Red1")
	var _c := _plane(1, Vector3(0, 2500, 900), "Red2")
	var events: Array[String] = []
	rules.event.connect(func(t): events.append(t))
	b.damage.last_attacker = a
	b.damage.apply_damage("pilot", 999.0, a)
	await run(0.2)
	note("events %s tickets %s" % [events, rules.tickets])
	check(rules.tickets[1] == MatchRules.TICKETS - MatchRules.KILL_COST, "red tickets %d" % rules.tickets[1])
	check(rules.pilots[a].kills == 1, "kill not credited")
	check(not rules.pilots[b].alive, "victim still alive")
	check(events.size() == 1 and "Blue1 shot down Red1" in events[0], "kill feed %s" % [events])
	check(not rules.over, "match ended early")

func test_last_plane_ends_match() -> void:
	await _setup_match()
	var _a := _plane(0, Vector3(0, 2000, 0), "Blue1")
	var b := _plane(1, Vector3(0, 2000, 500), "Red1")
	var results := []
	rules.match_over.connect(func(r): results.append(r))
	b.damage.mark_destroyed("test")
	await run(0.2)
	note("result %s" % [results])
	check(results.size() == 1 and results[0].winner == 0 and results[0].reason == "no aircraft left", "wrong result %s" % [results])

func test_ground_unit_costs_tickets() -> void:
	await _setup_match()
	var a := _plane(0, Vector3(0, 2000, 0), "Blue1")
	var _b := _plane(1, Vector3(0, 2000, 500), "Red1")
	var u := GroundUnit.new()
	u.setup(1, "truck")
	terrain.add_child(u)
	rules.register_ground_unit(u)
	var p := Guns.get_preset("hispano_20")
	for i in 3:
		u.on_bullet_hit(0, p, p.muzzle_velocity, a, u.global_position)
	check(u.is_destroyed, "truck survived three 20 mm hits")
	check(rules.tickets[1] == MatchRules.TICKETS - MatchRules.GROUND_COST, "tickets %d" % rules.tickets[1])
	check(rules.pilots[a].ground_kills == 1, "ground kill not credited")

func test_out_of_bounds_destroys() -> void:
	await _setup_match()
	var a := _plane(0, Vector3(terrain.bounds.end.x - 200.0, 2000, 0), "Blue1")
	var _b := _plane(1, Vector3(0, 2000, 500), "Red1")
	var _c := _plane(0, Vector3(0, 2500, 900), "Blue2")
	await run(MatchRules.OUT_OF_BOUNDS_LIMIT + 4.0)
	note("outside %.1f s, destroyed %s alive %s dmg %s pos %s over %s" % [rules.out_of_bounds_time(a), a.destroyed, rules.pilots[a].alive, a.damage.is_destroyed, a.global_position, rules.over])
	check(a.destroyed and not rules.pilots[a].alive, "left the battle area without consequence")

func test_repair_on_own_airfield() -> void:
	await _setup_match()
	var af: Dictionary = terrain.airfield_for_team(0)
	var a := Aircraft.create(Spit.make(), law, true)
	world.add_child(a)
	a.ground_height_func = terrain.ground_height
	a.start_on_ground(af.center, af.heading)
	rules.register_aircraft(a, "Blue1")
	var _b := _plane(1, Vector3(0, 2000, 500), "Red1")
	a.damage.apply_damage("wing_l_out", 50.0, null)
	a.weapons.guns[0].ammo = 0
	var done := [false]
	rules.repaired.connect(func(x): done[0] = x == a)
	await run(MatchRules.REPAIR_TIME + 2.0)
	note("repaired %s, wing %.2f, rounds %d" % [done[0], a.damage.fraction("wing_l_out"), a.weapons.guns[0].ammo])
	check(done[0] and a.damage.fraction("wing_l_out") == 1.0, "not repaired")
	check(a.weapons.guns[0].ammo > 0, "not rearmed")
