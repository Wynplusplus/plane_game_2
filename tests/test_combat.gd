extends TestCase
## M3: ballistics, convergence, hit zones, damage effects, shoot-downs and crashes.


## Integrates a round with the projectile system's own step until it has travelled `range_m`.
func _fly(preset: Dictionary, range_m: float) -> Array:
	var pos := Vector3.ZERO
	var vel := Vector3(0, 0, -float(preset.muzzle_velocity))
	var k := Guns.drag_k(preset)
	var t := 0.0
	var dt := 1.0 / 120.0
	while -pos.z < range_m:
		var s := ProjectileSystem.step_ballistic(pos, vel, k, 1.0, dt)
		pos = s[0]
		vel = s[1]
		t += dt
	return [pos, vel, t]

func test_ballistics_drop_and_drag() -> void:
	for id: String in ["m2_50", "hispano_20", "browning_303"]:
		var p := Guns.get_preset(id)
		var r: Array = _fly(p, 500.0)
		var pos: Vector3 = r[0]
		var vel: Vector3 = r[1]
		var t: float = r[2]
		var vacuum_t := 500.0 / float(p.muzzle_velocity)
		note("%s at 500 m: %.2f s, %.0f m/s, drop %.2f m (vacuum %.2f s / %.2f m)" % [id, t, vel.length(), -pos.y, vacuum_t, 0.5 * 9.81 * vacuum_t * vacuum_t])
		check(t > vacuum_t and t < vacuum_t * 1.6, "%s flight time %.2f s implausible" % [id, t])
		check(vel.length() < float(p.muzzle_velocity) and vel.length() > 0.4 * float(p.muzzle_velocity), "%s speed %.0f implausible" % [id, vel.length()])
		check(-pos.y > 0.5 * 9.81 * vacuum_t * vacuum_t, "%s dropped less than in vacuum" % id)

func test_guns_converge_on_the_sight_line() -> void:
	var spec := Content.aircraft("p51d")
	for g: Array in spec.guns:
		var p := Guns.get_preset(g[0])
		var dir := Weapons.aim_dir_for(g[1], p, spec.convergence)
		var pos: Vector3 = g[1]
		var vel := dir * float(p.muzzle_velocity)
		var k := Guns.drag_k(p)
		while -pos.z < spec.convergence:
			var s := ProjectileSystem.step_ballistic(pos, vel, k, 1.0, 1.0 / 240.0)
			pos = s[0]
			vel = s[1]
		check(absf(pos.x) < 0.3 and absf(pos.y) < 0.3, "gun at %s misses the convergence point: %s" % [g[1], pos])
	note("6 x M2 cross the sight line within 0.3 m at %.0f m" % spec.convergence)

func test_hit_zones_map_to_parts() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 1500.0, 110.0)
	await tree.physics_frame
	var space := ac.get_world_3d().direct_space_state
	var wrong := []
	for part: String in ac.damage.part_positions:
		var local: Vector3 = ac.damage.part_positions[part]
		if part == "htail":
			local.x += 1.0  # the centre is inside the rear fuselage and under the fin
		var at := ac.global_transform * local
		# From above, and from below (the fin sits above the tailplane's centre).
		var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 20, 0), at)
		q.collision_mask = 2
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and ac.damage.shape_parts[hit.shape] != part:
			q = PhysicsRayQueryParameters3D.create(at - Vector3(0, 20, 0), at)
			q.collision_mask = 2
			hit = space.intersect_ray(q)
		if hit.is_empty() or ac.damage.shape_parts[hit.shape] != part:
			# Wing roots overlap the fuselage from above; accept a hit on a neighbouring zone
			# only for those.
			if hit.is_empty() or not (part in ["fuel", "pilot", "engine"]):
				wrong.append("%s -> %s" % [part, "nothing" if hit.is_empty() else ac.damage.shape_parts[hit.shape]])
	note("hit-zone ray checks, mismatches: %s" % [wrong])
	check(wrong.is_empty(), "rays hit the wrong zones: %s" % [wrong])

func test_shooting_down_a_target() -> void:
	make_world()
	var shooter := Aircraft.create(Content.aircraft("spitfire_mk5"), law)
	shooter.name = "shooter"
	world.add_child(shooter)
	shooter.start_in_air(Vector3(0, 1500, 0), Vector3.FORWARD, 110.0)
	var target := Aircraft.create(Content.aircraft("spitfire_mk5"), law)
	target.name = "target"
	world.add_child(target)
	target.start_in_air(Vector3(0, 1500, -250), Vector3.FORWARD, 110.0)
	var result := {}
	target.shot_down.connect(func(a, attacker, cause): result.attacker = attacker; result.cause = cause)
	await run(1.0)
	shooter.pilot.fire_primary = true
	await run(3.0)
	shooter.pilot.fire_primary = false
	var dmg := []
	for p: String in target.damage.hp:
		if target.damage.fraction(p) < 1.0:
			dmg.append("%s %.0f%%" % [p, 100.0 * target.damage.fraction(p)])
	note("target damage: %s; destroyed %s (%s)" % [dmg, target.destroyed, result.get("cause", "")])
	check(not dmg.is_empty(), "no hits on a target 250 m dead ahead")
	check(target.destroyed, "3 s of fire into a target 250 m ahead did not bring it down")
	check(result.get("attacker") == shooter, "kill not credited to the shooter")
	var ammo := shooter.weapons.total_ammo("cannon")
	check(ammo.x < ammo.y, "cannon ammunition not used")

func test_damage_acts_on_the_flight_model() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 2000.0, 110.0)
	ac.damage.apply_damage("wing_r_out", 1000.0, null)
	check(ac.surfaces.wing_r_out.lift_scale == 0.0, "lost wing section still lifts")
	ac.pilot.mouse_aim = false
	await run(1.5)
	note("right outer wing shot off: bank after 1.5 s %.0f deg" % rad_to_deg(ac.bank_angle))
	check(rad_to_deg(ac.bank_angle) < -20.0, "losing the right outer wing did not roll the aircraft right")
	cleanup()
	ac = spawn(Content.aircraft("spitfire_mk5"), 2000.0, 110.0)
	ac.damage.apply_damage("engine", 1000.0, null)
	await run(0.2)
	check(not ac.engine.running and ac.engine.thrust_n == 0.0, "dead engine still produces thrust")
	ac.damage.apply_damage("pilot", 1000.0, null)
	check(ac.destroyed, "dead pilot did not destroy the aircraft")
	await run(0.5)
	check(ac.pilot.fire_primary == false and not ac.instructor().instructor_enabled, "destroyed aircraft still flown")

func test_crash_into_the_ground() -> void:
	var ac := spawn(Content.aircraft("spitfire_mk5"), 60.0, 120.0)
	var dive := Vector3(0, -0.7, -0.7).normalized()
	ac.global_transform = Transform3D(Basis.looking_at(dive, Vector3.UP), ac.global_position)
	ac.linear_velocity = dive * 120.0
	ac.pilot.mouse_aim = false
	var crashed := []
	ac.crashed_into_ground.connect(func(a, speed): crashed.append(speed))
	await run(3.0)
	note("crash speeds: %s; alt %.1f, speed %.1f, contacts %d" % [crashed, ac.altitude, ac.linear_velocity.length(), ac.get_contact_count()])
	check(ac.crashed and ac.destroyed and not crashed.is_empty(), "flying into the ground was not a crash")
