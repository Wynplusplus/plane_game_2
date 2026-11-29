extends TestCase
## R4: the training scene runs its steps; each goal is detected.

func test_training_steps() -> void:
	var scene: Node = load("res://scenes/training.tscn").instantiate()
	tree.root.add_child(scene)
	scene.controller.set_physics_process(false)
	await run(0.2)
	check(scene.step == 0 and scene.hud.objective.begins_with("1/5"), "training did not start")
	# Step 1: through the ring.
	scene.aircraft.global_position = scene.hud.waypoint
	await run(2.0)
	check(scene.step == 1, "ring not detected (step %d)" % scene.step)
	# Step 2 needs WEP as well as the ring.
	scene.aircraft.global_position = scene.hud.waypoint
	await run(2.0)
	check(scene.step == 1, "ring without WEP accepted")
	scene.aircraft.pilot.throttle = 1.1
	await run(0.1)
	scene.aircraft.global_position = scene.hud.waypoint
	await run(2.0)
	check(scene.step == 2, "WEP + ring not detected (step %d)" % scene.step)
	scene.aircraft.global_position = scene.hud.waypoint
	await run(2.0)
	check(scene.step == 3 and scene._target != null, "gunnery step did not start")
	scene._target.damage.mark_destroyed("test")
	await run(2.0)
	check(scene.step == 4, "kill not detected (step %d)" % scene.step)
	note("objective: %s" % scene.hud.objective)
	check(scene.hud.objective.begins_with("5/5"), "landing step missing")
	scene.free()
