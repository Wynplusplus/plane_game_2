extends TestCase
## M8: server and client in one process (separate SubViewport worlds and multiplayer APIs)
## over real ENet on localhost.

const PORT := 24791
var server_vp: SubViewport
var client_vp: SubViewport
var server: Node
var client: Node

func _side(name_: String, cfg: Dictionary) -> Array:
	var vp := SubViewport.new()
	vp.name = name_
	vp.own_world_3d = true
	vp.size = Vector2i(64, 64)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(vp)
	tree.set_multiplayer(SceneMultiplayer.new(), vp.get_path())
	var battle_script := load("res://scenes/battle.gd")
	battle_script.config = cfg
	var b: Node = load("res://scenes/battle.tscn").instantiate()
	vp.add_child(b)
	battle_script.config = {}
	return [vp, b]

func _start() -> void:
	var s := _side("ServerSide", {"net": "host", "port": PORT, "bots": 2, "aircraft": "spitfire_mk5"})
	server_vp = s[0]
	server = s[1]
	var c := _side("ClientSide", {"net": "client", "address": "127.0.0.1", "port": PORT, "aircraft": "p51d", "player_name": "Remote", "spawn_delay": 0.0})
	client_vp = c[0]
	client = c[1]
	# Headless: drive the client's aircraft directly, not from the (absent) mouse.
	client.controller.set_physics_process(false)

func _stop() -> void:
	for vp in [client_vp, server_vp]:
		if is_instance_valid(vp):
			tree.set_multiplayer(null, vp.get_path())
			vp.free()

func _wait_for(cond: Callable, seconds: float) -> bool:
	for i in int(seconds * TICKS_PER_SECOND):
		if cond.call():
			return true
		await tree.physics_frame
	return cond.call()

func test_join_replicate_and_control() -> void:
	_start()
	var joined: bool = await _wait_for(func(): return client.aircraft != null, 5.0)
	check(joined, "client never got its aircraft")
	if not joined:
		_stop()
		return
	var own: Aircraft = client.aircraft
	note("client aircraft %s (%s) team %d; client pilots %d, server pilots %d" % [own.name, own.spec.id, own.team, client.rules.pilots.size(), server.rules.pilots.size()])
	check(own.spec.id == "p51d" and own.team == 1, "wrong aircraft/team for the joining player")
	check(client.rules.pilots.size() == server.rules.pilots.size(), "client does not see every aircraft")
	var server_own: Aircraft = server.world.get_node(NodePath(own.name))
	# Control: a climbing aim on the client reaches the server's copy.
	own.pilot.aim_dir = Vector3(0.3, 0.5, -0.8).normalized()
	await run(3.0, func(): own.pilot.aim_dir = Vector3(0.3, 0.5, -0.8).normalized())
	var aim_err := rad_to_deg(server_own.pilot.aim_dir.angle_to(own.pilot.aim_dir))
	var own_err := own.global_position.distance_to(server_own.global_position)
	note("server aim follows client: %.2f deg; own aircraft client vs server %.1f m" % [aim_err, own_err])
	check(aim_err < 1.0, "input not applied on the server")
	check(own_err < 30.0, "own aircraft diverged from the server (%.0f m)" % own_err)
	# Remote aircraft replicas track the server.
	var worst := 0.0
	for a: Aircraft in server.rules.pilots:
		if a.name == own.name:
			continue
		var replica: Aircraft = client.world.get_node(NodePath(a.name))
		# The replica shows the server ~0.1 s in the past.
		worst = maxf(worst, replica.global_position.distance_to(a.global_position) - a.linear_velocity.length() * 0.15)
	note("remote replicas: worst error beyond 0.15 s of travel %.1f m" % worst)
	check(worst < 10.0, "remote aircraft replicas off by %.0f m" % worst)
	# Damage and destruction come from the server.
	server_own.damage.apply_damage("wing_l_out", 40.0, null)
	await run(0.5)
	note("client wing_l_out %.2f (server %.2f)" % [own.damage.fraction("wing_l_out"), server_own.damage.fraction("wing_l_out")])
	check(absf(own.damage.fraction("wing_l_out") - server_own.damage.fraction("wing_l_out")) < 0.01, "damage not replicated")
	var bot_side: Aircraft = null
	for a: Aircraft in server.rules.pilots:
		if a.team == 0 and not server.rules.pilots[a].is_player:
			bot_side = a
	var victim: Aircraft = server.aircraft   # the host's own aircraft
	victim.damage.apply_damage("pilot", 999.0, server_own)
	var seen: bool = await _wait_for(func(): return client.world.get_node(NodePath(victim.name)).destroyed, 2.0)
	note("host shot down by the client: client sees it %s; server kills credited %d" % [seen, server.rules.pilots[server_own].kills])
	check(seen, "destruction not replicated")
	check(server.rules.pilots[server_own].kills == 1, "kill not credited to the network player")
	# Disconnect: a bot takes over.
	tree.set_multiplayer(null, client_vp.get_path())
	client_vp.free()
	var taken: bool = await _wait_for(func(): return server_own.has_node("BotController") or server_own.get_children().any(func(n): return n is BotController), 5.0)
	check(taken, "no bot took over after the player left")
	_stop()

## A bad connection (simulated): ~80 ms each way, 30 ms jitter, 2 % loss. The own aircraft
## must stay close to the server's while turning, and replicas must keep tracking.
func test_latency_and_loss() -> void:
	_start()
	var joined: bool = await _wait_for(func(): return client.aircraft != null, 5.0)
	check(joined, "client never got its aircraft")
	if not joined:
		_stop()
		return
	seed(1946)   # the simulated loss and jitter use randf(): same conditions every run
	for n in [server.net, client.net]:
		n.sim_delay = 0.08
		n.sim_jitter = 0.03
		n.sim_loss = 0.02
	var own: Aircraft = client.aircraft
	var server_own: Aircraft = server.world.get_node(NodePath(own.name))
	var history := {}   # aircraft name -> Array of server positions, one per tick
	var own_errs: Array[float] = []
	var rep_errs: Array[float] = []
	for i in int(8.0 * TICKS_PER_SECOND):
		# A climbing turn that reverses every 2 s.
		var t := i / float(TICKS_PER_SECOND)
		var side := 1.0 if int(t / 2.0) % 2 == 0 else -1.0
		own.pilot.aim_dir = (-own.global_basis.z + own.global_basis.x * 0.6 * side + Vector3.UP * 0.2).normalized()
		await tree.physics_frame
		for a: Aircraft in server.rules.pilots:
			if is_instance_valid(a):
				var h: Array = history.get(a.name, [])
				h.append(a.global_position)
				history[a.name] = h
		if t < 2.0 or i % 12 != 0:
			continue
		var one_way: float = client.net.rtt * 0.5
		# Own aircraft: the client runs ~one way ahead of the server's copy.
		own_errs.append(own.global_position.distance_to(server_own.global_position + server_own.linear_velocity * one_way))
		# Replicas show the server ~(interpolation delay + one way) in the past.
		var back := int((NetSession.INTERP_DELAY + one_way) * TICKS_PER_SECOND)
		for a: Aircraft in server.rules.pilots:
			if a.name == own.name or not is_instance_valid(a):
				continue
			var r: Aircraft = client.world.get_node_or_null(NodePath(a.name))
			var h: Array = history[a.name]
			if r and h.size() > back:
				rep_errs.append(r.global_position.distance_to(h[h.size() - 1 - back]))
	own_errs.sort()
	rep_errs.sort()
	var own_med: float = own_errs[own_errs.size() / 2]
	var own_max: float = own_errs[-1]
	var rep_med: float = rep_errs[rep_errs.size() / 2]
	var rep_p95: float = rep_errs[int(rep_errs.size() * 0.95)]
	var rep_max: float = rep_errs[-1]
	note("rtt %.0f ms; own aircraft vs server (one way ahead): median %.1f m, worst %.1f m; replicas vs server (delay + one way back): median %.1f m, 95 %% %.1f m, worst %.1f m" % [client.net.rtt * 1000.0, own_med, own_max, rep_med, rep_p95, rep_max])
	check(client.net.rtt > 0.12 and client.net.rtt < 0.3, "rtt not measured (%.0f ms)" % (client.net.rtt * 1000.0))
	check(own_max < 12.0, "own aircraft drifts %.0f m from the server under latency" % own_max)
	# A burst of lost snapshots briefly leaves a replica extrapolating: judge the 95th
	# percentile, and only cap the single worst sample loosely.
	check(rep_p95 < 8.0 and rep_max < 20.0, "replicas off by %.0f m (95 %%) / %.0f m (worst) under latency" % [rep_p95, rep_max])
	_stop()
