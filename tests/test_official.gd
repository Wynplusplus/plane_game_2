extends TestCase
## Official battles: matchmade battle server with invited players (join tokens), the result
## it reports, and the request signature (must match matchmaker/matchmaker.py).

const PORT := 24799
const SECRET := "user://test_mm_secret.txt"
var sides: Array = []

func _side(name_: String, cfg: Dictionary) -> Node:
	var vp := SubViewport.new()
	vp.name = name_
	vp.own_world_3d = true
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

func _stop() -> void:
	for vp: SubViewport in sides:
		if is_instance_valid(vp):
			tree.set_multiplayer(null, vp.get_path())
			vp.free()
	sides.clear()
	DirAccess.remove_absolute(SECRET)

func _wait_for(cond: Callable, seconds: float) -> bool:
	for i in int(seconds * TICKS_PER_SECOND):
		if cond.call():
			return true
		await tree.physics_frame
	return cond.call()

func test_signature_matches_the_matchmaker() -> void:
	# python3: hmac.new(b"0123456789abcdef-secret", b'{"a":1}', hashlib.sha256).hexdigest()
	var sig := MatchClient.hmac_hex("0123456789abcdef-secret".to_utf8_buffer(), '{"a":1}'.to_utf8_buffer())
	check(sig == "f1de0b1f536cd482111880e061b09812d21bc2ba2051cee7add407db82395ae9", "HMAC differs: " + sig)

func test_invited_players_only() -> void:
	var f := FileAccess.open(SECRET, FileAccess.WRITE)
	f.store_string("0123456789abcdef-secret")
	f.close()
	# The matchmaker URL points nowhere: the test hands the assignment over directly.
	var server := _side("Server", {"net": "dedicated", "port": PORT, "matchmaker": "http://127.0.0.1:9", "secret_file": SECRET})
	await run(0.2)
	check(server.world == null and server.match_client != null, "matchmade server should wait idle")
	var token := "ab".repeat(16)
	server._on_assigned({"match_id": "m1", "map": "valley", "elo": 50, "allowed": ["p51d", "fw190_a4", "spitfire_mk5"],
		"team_size": 2, "bot_skill": 0.5, "players": [{"join_token": token, "team": 1, "aircraft": "fw190_a4", "name": "Invited"}]})
	check(server.world != null and server.world.spec.id == "valley", "assignment did not build the match")
	var intruder := _side("Intruder", {"net": "client", "address": "127.0.0.1", "port": PORT, "join_token": "cd".repeat(16), "spawn_delay": 0.0})
	var refused: bool = await _wait_for(func(): return "official matchmaking" in intruder.hud.message, 5.0)
	check(refused, "player without an invitation was let in (%s)" % intruder.hud.message)
	var guest := _side("Guest", {"net": "client", "address": "127.0.0.1", "port": PORT, "join_token": token, "aircraft": "p51d", "player_name": "Spoof", "spawn_delay": 0.0})
	guest.controller.set_physics_process(false)
	var flying: bool = await _wait_for(func(): return guest.aircraft != null, 8.0)
	check(flying, "invited player did not get an aircraft (%s)" % guest.hud.message)
	if flying:
		note("invited player flies %s on team %d" % [guest.aircraft.spec.id, guest.aircraft.team])
		check(guest.aircraft.spec.id == "fw190_a4" and guest.aircraft.team == 1, "token did not decide aircraft and team")
		var server_ac: Aircraft = server.world.get_node(NodePath(guest.aircraft.name))
		check(server.rules.pilots[server_ac].name == "Invited", "name not taken from the matchmaker")
		for a: Aircraft in server.rules.pilots:
			check(a.spec.id in ["p51d", "fw190_a4", "spitfire_mk5"], "aircraft outside the plane elo window: " + a.spec.id)
		server.rules.pilots[server_ac].kills = 2
		server.rules.tickets[0] = 0
		await run(0.5)
		var res: Dictionary = server.match_result()
		note("result: winner %d, %d pilots, human %s" % [res.winner, res.pilots.size(), res.pilots.filter(func(p): return p.human)])
		check(res.match_id == "m1" and res.winner == 1, "result header wrong")
		var humans: Array = res.pilots.filter(func(p): return p.human)
		check(humans.size() == 1 and humans[0].aircraft == "fw190_a4" and humans[0].kills == 2, "human pilot missing from the result")
		check(res.pilots.size() == 4, "expected two full teams (bots fill), got %d" % res.pilots.size())
	_stop()
