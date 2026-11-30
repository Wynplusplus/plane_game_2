extends TestCase
## R2: server config, per-server content download, map rotation, password, transfer safety.
## Server and client run in one process (separate SubViewport worlds and multiplayer APIs).

const PORT := 24793
const SERVER_CONTENT := "user://test_server_content"
const CFG := "user://test_server.cfg"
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

func _stop() -> void:
	for vp: SubViewport in sides:
		if is_instance_valid(vp):
			tree.set_multiplayer(null, vp.get_path())
			vp.free()
	sides.clear()
	ContentTransfer._remove_dir(SERVER_CONTENT)
	DirAccess.remove_absolute(CFG)
	Content.reload_packs()

func _wait_for(cond: Callable, seconds: float) -> bool:
	for i in int(seconds * TICKS_PER_SECOND):
		if cond.call():
			return true
		await tree.physics_frame
	return cond.call()

func _write_server_pack() -> String:
	var spec := Content.aircraft("bf109_f4").to_dict()
	spec.id = "srv_fighter"
	spec.display_name = "Server Fighter"
	var dir := SERVER_CONTENT.path_join("srvpack")
	DirAccess.make_dir_recursive_absolute(dir.path_join("aircraft"))
	var f := FileAccess.open(dir.path_join("pack.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"id": "srvpack", "name": "Server pack", "version": "3"}))
	f.close()
	f = FileAccess.open(dir.path_join("aircraft/srv_fighter.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(spec))
	f.close()
	return dir

func _write_cfg(extra := "") -> void:
	var f := FileAccess.open(CFG, FileAccess.WRITE)
	f.store_string("""[server]
name="Test server"
port=%d
motd="Be nice"
%s
[content]
dir="%s"
[match]
maps=["coast", "valley"]
team_size=2
results_time=3.0
spawn_delay=0.0
[aircraft]
team0=["srv_fighter"]
""" % [PORT, extra, SERVER_CONTENT])
	f.close()

func test_download_spawn_and_rotation() -> void:
	ContentTransfer._remove_dir(Content.CACHE_DIR)
	var pack_dir := _write_server_pack()
	_write_cfg()
	var server := _side("Server", {"net": "dedicated", "config_path": CFG})
	check(Content.has_aircraft("srv_fighter"), "server did not load its content folder: %s" % [Content.errors])
	var hash: String = Content.pack_hash(pack_dir)
	var client := _side("Client", {"net": "client", "address": "127.0.0.1", "port": PORT, "aircraft": "p51d", "player_name": "Joiner", "spawn_delay": 0.0})
	client.controller.set_physics_process(false)
	var flying: bool = await _wait_for(func(): return client.aircraft != null and is_instance_valid(client.aircraft) and client.aircraft.name == "peer_" + str(client.multiplayer.get_unique_id()), 15.0)
	check(flying, "client never got its aircraft (hud: %s)" % client.hud.message)
	if not flying:
		_stop()
		return
	var cached := DirAccess.dir_exists_absolute(Content.CACHE_DIR.path_join(hash))
	note("downloaded pack cached: %s; client flies %s on team %d; map %s" % [cached, client.aircraft.spec.id, client.aircraft.team, client.world.spec.id])
	check(cached, "pack not in the client's cache")
	check(client.aircraft.spec.id == "srv_fighter" and client.aircraft.team == 0, "server's aircraft rules not applied")
	check(server.rules.alive_count(0) == 2, "bot did not make room (team 0 has %d)" % server.rules.alive_count(0))
	check(client.rules.pilots.size() == server.rules.pilots.size(), "client sees %d aircraft, server has %d" % [client.rules.pilots.size(), server.rules.pilots.size()])
	# End the match: results, then the next map in the rotation, and the client flies again.
	server.rules.tickets[0] = 0
	var over: bool = await _wait_for(func(): return client.rules != null and client.rules.over, 3.0)
	check(over, "client did not get the results")
	var rotated: bool = await _wait_for(func(): return server.world.spec.id == "valley" and client.world != null and client.world.spec.id == "valley" and client.aircraft != null and is_instance_valid(client.aircraft), 12.0)
	note("after rotation: server map %s, client map %s, match %d, client aircraft %s" % [server.world.spec.id, client.world.spec.id if client.world else "-", server.match_index, client.aircraft.name if client.aircraft else "none"])
	check(rotated, "no rotation to the next map with the client back in the air")
	_stop()

func test_wrong_password_is_refused() -> void:
	_write_cfg("password=\"secret\"")
	_write_server_pack()
	var _server := _side("Server", {"net": "dedicated", "config_path": CFG})
	var client := _side("Client", {"net": "client", "address": "127.0.0.1", "port": PORT, "password": "guess", "spawn_delay": 0.0})
	var refused: bool = await _wait_for(func(): return client.hud.message == "Wrong password.", 5.0)
	note("client message: %s" % client.hud.message)
	check(refused, "wrong password accepted or not reported")
	check(client.aircraft == null, "refused client got an aircraft")
	_stop()

func test_transfer_rejects_bad_data() -> void:
	for bad in ["../x.json", "aircraft/../../x.json", "scripts/x.gd", "aircraft/x.gd", "maps/a.png.gd", "aircraft/.hidden.json", "a/b/c.json"]:
		check(not ContentTransfer.is_safe_path(bad), "unsafe path accepted: " + bad)
	for good in ["pack.json", "aircraft/a.json", "maps/m.png", "guns/g.json"]:
		check(ContentTransfer.is_safe_path(good), "safe path refused: " + good)
	# A pack whose content does not match the announced hash is not stored.
	var t := ContentTransfer.new()
	var fake := "ab".repeat(32)
	check(t.begin({"id": "core", "hash": fake, "bytes": Content.packs.core.bytes}) == "", "begin failed")
	for f: Array in ContentTransfer.read_pack("res://content/core"):
		check(t.add_chunk(f[0], 0, f[1]) == "", "chunk refused")
	var err := t.finish()
	note("finish with a wrong hash: %s" % err)
	check(err != "" and not DirAccess.dir_exists_absolute(Content.CACHE_DIR.path_join(fake)), "pack with the wrong hash was stored")
	# More data than announced is refused.
	var t2 := ContentTransfer.new()
	t2.begin({"id": "x", "hash": fake, "bytes": 10})
	check(t2.add_chunk("pack.json", 0, PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])) != "", "oversized pack accepted")
	ContentTransfer._remove_dir(Content.CACHE_DIR.path_join("incoming_" + fake))
	# Out-of-order chunks are refused.
	var t3 := ContentTransfer.new()
	t3.begin({"id": "x", "hash": fake, "bytes": 100})
	check(t3.add_chunk("pack.json", 5, PackedByteArray([1])) != "", "out-of-order chunk accepted")
	ContentTransfer._remove_dir(Content.CACHE_DIR.path_join("incoming_" + fake))

func test_server_config_validation() -> void:
	var f := FileAccess.open(CFG, FileAccess.WRITE)
	f.store_string("[server]\nport=99\nname=5\n[match]\nmaps=[\"coast\", \"nowhere\", \"../x\"]\nteam_size=40\ntickets=500\n")
	f.close()
	var c := ServerConfig.load_file(CFG)
	c.validate_content()
	note("warnings: %s" % [c.warnings])
	check(c.port == 24680 and c.name == "Plane Game 2 server" and c.team_size == 4, "bad values not replaced by defaults")
	check(c.maps == ["coast"], "unknown maps not dropped: %s" % [c.maps])
	check(c.rules.get("tickets") == 500.0, "tickets not read")
	check(c.warnings.size() >= 5, "problems not reported")
	DirAccess.remove_absolute(CFG)
