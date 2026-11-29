extends TestCase
## M4: terrain consistency, airfields, AA, terrain-aware ground avoidance.

const Spit := preload("res://aircraft/data/spitfire_mk5.gd")
var terrain: TerrainWorld

func _make_terrain() -> TerrainWorld:
	terrain = TerrainWorld.new()
	tree.root.add_child(terrain)
	world = terrain
	await tree.physics_frame
	await tree.physics_frame
	return terrain

func test_collision_matches_ground_height() -> void:
	var t: TerrainWorld = await _make_terrain()
	var space := t.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var worst := 0.0
	for k in 200:
		var x := rng.randf_range(-15000.0, 15000.0)
		var z := rng.randf_range(-15000.0, 15000.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 3000, z), Vector3(x, -500, z))
		q.collision_mask = 1
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		worst = maxf(worst, absf(hit.position.y - t.ground_height(Vector3(x, 0, z))))
	note("max |collision - ground_height| over 200 points: %.3f m" % worst)
	check(worst < 0.5, "collision and ground_height disagree by %.2f m" % worst)

func test_airfields_are_flat_and_apart() -> void:
	var t: TerrainWorld = await _make_terrain()
	for af: Dictionary in t.airfields:
		var c: Vector3 = af.center
		var worst := 0.0
		for along in range(-700, 701, 100):
			for across in [-40, 0, 40]:
				var p: Vector3 = c + (af.heading as Vector3) * along + Vector3(across, 0, 0)
				worst = maxf(worst, absf(t.terrain_height(p.x, p.z) - c.y))
		note("airfield team %d: runway height deviation %.2f m" % [af.team, worst])
		check(worst < 1.0, "airfield %d not flat (%.2f m)" % [af.team, worst])
	check(t.airfields[0].center.distance_to(t.airfields[1].center) > 15000.0, "airfields too close")

func test_aa_engages_enemies() -> void:
	var t: TerrainWorld = await _make_terrain()
	var af: Dictionary = t.airfield_for_team(1)
	var ac := Aircraft.create(Spit.make(), law)
	ac.team = 0
	world.add_child(ac)
	ac.ground_height_func = t.ground_height
	ac.start_in_air(af.center + Vector3(-1500, 700, 0), Vector3(1, 0, 0), 100.0)
	var hits := [0]
	t.get_node("Projectiles").hit.connect(func(target, attacker, _p): if target == ac and attacker is AAGun: hits[0] += 1)
	var fired := 0
	for i in 25 * TICKS_PER_SECOND:
		await tree.physics_frame
		fired = maxi(fired, t.get_node("Projectiles").round_count())
	note("AA vs aircraft crossing the enemy field at 700 m: rounds in flight max %d, hits %d" % [fired, hits[0]])
	check(fired > 0, "AA never fired")
	check(hits[0] > 0, "AA never hit a non-manoeuvring aircraft over its field")

func test_ground_avoidance_over_terrain() -> void:
	var t: TerrainWorld = await _make_terrain()
	# Find a ridge: highest point along a line, approach it low with a level aim.
	var best := Vector3.ZERO
	for x in range(-14000, 14000, 250):
		var h := t.terrain_height(float(x), 4000.0)
		if h > best.y:
			best = Vector3(x, h, 4000.0)
	var ac := Aircraft.create(Spit.make(), law)
	world.add_child(ac)
	ac.ground_height_func = t.ground_height
	var start := best + Vector3(-5000, 0, 0)
	start.y = maxf(t.terrain_height(start.x, start.z), 0.0) + 150.0
	ac.start_in_air(start, Vector3(1, 0, 0), 120.0)
	var min_clear := 1e9
	for i in 60 * TICKS_PER_SECOND:
		await tree.physics_frame
		min_clear = minf(min_clear, ac.global_position.y - t.ground_height(ac.global_position))
		if ac.global_position.x > best.x + 500.0 or ac.crashed:
			break
	note("ridge %.0f m high, approached at 150 m AGL with a level aim: min clearance %.0f m, crashed %s" % [best.y, min_clear, ac.crashed])
	check(not ac.crashed and min_clear > 15.0, "flew into the ridge (min clearance %.0f m)" % min_clear)
