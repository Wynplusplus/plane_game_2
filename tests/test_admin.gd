extends TestCase
## R3: chat, scoreboard sync, console (status/kick), reconnect, flood protection.

const PORT := 24795
var sides: Array = []

func _side(name_: String, cfg: Dictionary) -> Node:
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
	sides.append(vp)
	return b

func _drop(b: Node) -> void:
	var vp: Node = b.get_parent()
	tree.set_multiplayer(null, vp.get_path())
	sides.erase(vp)
	vp.free()

func _stop() -> void:
	for vp: SubViewport in sides:
		if is_instance_valid(vp):
			tree.set_multiplayer(null, vp.get_path())
			vp.free()
	sides.clear()

func _wait_for(cond: Callable, seconds: float) -> bool:
	for i in int(seconds * TICKS_PER_SECOND):
		if cond.call():
			return true
		await tree.physics_frame
	return cond.call()

func _host() -> Node:
	return _side("Host", {"net": "host", "port": PORT, "bots": 2, "aircraft": "spitfire_mk5", "player_name": "Hosty"})

func _client(pname := "Remote") -> Node:
	var c := _side("Client" + pname, {"net": "client", "address": "127.0.0.1", "port": PORT, "aircraft": "p51d", "player_name": pname, "spawn_delay": 0.0})
	c.controller.set_physics_process(false)
	return c

func _chat_has(b: Node, text: String) -> bool:
	return b.hud._chat.any(func(c): return text in c[0])

func test_chat_scores_and_console() -> void:
	var host := _host()
	var client := _client()
	var ok: bool = await _wait_for(func(): return client.aircraft != null, 5.0)
	check(ok, "client never flew")
	if not ok:
		_stop()
		return
	client.net.send_chat("hello\u0007 all", false)
	ok = await _wait_for(func(): return _chat_has(host, "Remote: hello all") and _chat_has(client, "Remote: hello all"), 2.0)
	check(ok, "chat to everyone not delivered (control character must be stripped)")
	client.net.send_chat("secret plan", true)    # client is on team 1, the host on team 0
	await run(0.5)
	check(_chat_has(client, "secret plan") and not _chat_has(host, "secret plan"), "team chat leaked to the other team")
	host.net.send_chat("hi from the host", false)
	ok = await _wait_for(func(): return _chat_has(client, "Hosty: hi from the host"), 2.0)
	check(ok, "host chat not delivered")
	# Scores reach clients during the match, not only at the end.
	var server_own: Aircraft = host.world.get_node(NodePath(client.aircraft.name))
	host.rules.pilots[server_own].kills = 3
	ok = await _wait_for(func(): return client.rules.pilots[client.aircraft].kills == 3, 3.0)
	check(ok, "scores not synchronised")
	var status: String = host.net.console_command("status")
	note(status)
	check("Remote" in status, "status does not list the player")
	host.net.send_chat("/kick Remote", false)
	ok = await _wait_for(func(): return "kicked" in client.hud.message, 2.0)
	note("client after kick: %s" % client.hud.message)
	check(ok, "kick not delivered")
	ok = await _wait_for(func(): return host.net.peers.is_empty(), 2.0)
	check(ok, "kicked player still connected")
	_stop()

func test_reconnect_gets_the_aircraft_back() -> void:
	var host := _host()
	var client := _client()
	var ok: bool = await _wait_for(func(): return client.aircraft != null, 5.0)
	check(ok, "client never flew")
	if not ok:
		_stop()
		return
	var name_before := String(client.aircraft.name)
	var server_ac: Aircraft = host.world.get_node(NodePath(name_before))
	_drop(client)
	ok = await _wait_for(func(): return server_ac.get_children().any(func(n): return n is BotController), 3.0)
	check(ok, "no bot took over")
	var again := _client()
	ok = await _wait_for(func(): return again.aircraft != null and String(again.aircraft.name) == name_before, 6.0)
	note("rejoined: own aircraft %s (before %s); bot still on it: %s" % [again.aircraft.name if again.aircraft else "none", name_before, server_ac.get_children().any(func(n): return n is BotController)])
	check(ok, "player did not get the aircraft back")
	await run(0.2)
	check(not server_ac.get_children().any(func(n): return n is BotController), "bot still flies the returned aircraft")
	check(again.spawn_screen.visible == false, "spawn screen shown to a returning player")
	_stop()

func test_flooding_client_is_dropped() -> void:
	var host := _host()
	var client := _client()
	var ok: bool = await _wait_for(func(): return client.aircraft != null, 5.0)
	check(ok, "client never flew")
	if not ok:
		_stop()
		return
	for i in 8:
		client.net.send_chat("spam %d" % i, false)
	await run(0.5)
	check(_chat_has(client, "Slow down"), "chat flood not limited")
	for i in 80:
		client.net._match_ready.rpc_id(1, 999)
	ok = await _wait_for(func(): return "too many" in client.hud.message, 2.0)
	note("client after flooding: %s" % client.hud.message)
	check(ok, "flooding client not dropped")
	check(host.net.peers.size() <= 1, "flooder still listed")
	_stop()
