extends TestCase
## R3: server status replies, favourites/LAN discovery through ServerBrowser.

const PORT := 24797

func test_status_query_and_lan_discovery() -> void:
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	tree.root.add_child(vp)
	tree.set_multiplayer(SceneMultiplayer.new(), vp.get_path())
	var battle_script := load("res://scenes/battle.gd")
	battle_script.config = {"net": "dedicated", "port": PORT, "bots": 2}
	var server: Node = load("res://scenes/battle.tscn").instantiate()
	vp.add_child(server)
	battle_script.config = {}
	var browser := ServerBrowser.new()
	tree.root.add_child(browser)
	var found := []
	browser.found.connect(func(e): found.append(e))
	var done := [false]
	browser.finished.connect(func(): done[0] = true)
	browser.refresh("", ["127.0.0.1:%d" % PORT], ServerStatus.status_port(PORT))
	var until := Time.get_ticks_msec() + 4000
	while not done[0] and Time.get_ticks_msec() < until:
		await tree.process_frame
	note("found: %s" % [found.map(func(e): return "%s %s:%d %d ms %s" % [e.source, e.address, e.port, e.ping_ms, e.info.get("name")])])
	check(done[0], "browser never finished")
	check(found.size() >= 1, "server not found")
	if not found.is_empty():
		var e: Dictionary = found[0]
		check(e.port == PORT and e.info.get("players") == 0 and e.info.get("bots") == 4 and e.info.get("protocol") == NetSession.PROTOCOL, "wrong info: %s" % [e.info])
		check(e.info.get("map") == "Channel Coast", "map name missing")
	check(ServerBrowser.parse_address("example.org:1234") == ["example.org", 1234], "address parse")
	check(ServerBrowser.parse_address("10.0.0.1") == ["10.0.0.1", NetSession.DEFAULT_PORT], "default port")
	check(ServerBrowser.parse_address("x:99999").is_empty(), "bad port accepted")
	browser.queue_free()
	tree.set_multiplayer(null, vp.get_path())
	vp.free()
