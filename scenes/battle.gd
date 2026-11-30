extends Node
## A battle: two teams on a map, match rules, ground targets. Offline against bots, as a
## host or dedicated server (bots fill the teams; maps rotate after each match), as a
## network client, or replaying a recording.
## Options (after --): --map=<id>, --aircraft=<id>, --enemy=<id>, --bots=<aircraft per team>,
## --runway (start on the runway), --skill=<0..1>, --spectate (the player is a bot too),
## --host[=port], --dedicated[=port], --config=<server.cfg>, --join=<addr>[:port],
## --password=<pw>, --name=<pilot>, --replay[=path].
## Settings from the menu arrive through `config`.

const NAMES := ["Ace", "Baker", "Charlie", "Dog", "Easy", "Fox", "George", "How", "Item", "Jig", "King", "Love",
	"Mike", "Nan", "Oboe", "Peter"]

## Overrides from the menu: map, aircraft, enemy_aircraft, bots, runway_start, skill, net, ...
static var config: Dictionary = {}

var world: TerrainWorld
var rules: MatchRules
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var spawn_screen: SpawnScreen
var pause: PauseMenu
var bots: Array[BotController] = []
var net: NetSession
## Server/offline settings (offline: built from the options).
var server_cfg: ServerConfig
var match_index := 0
var _opts := {}
var _next_match_in := -1.0             # server: seconds until the next map starts
## Server console: the next map (set by "map <id>"), instead of the rotation.
var next_map_override := ""
## After the own aircraft is lost, the camera follows team mates (click for the next).
var spectating := false
var player_team := 0
var status: ServerStatus
## Official battle server: matches come from the matchmaker (one at a time, no rotation).
var match_client: MatchClient
var _assignment: Dictionary = {}
var _no_show_in := -1.0
const NO_SHOW_TIMEOUT := 90.0          # s for invited players to arrive before the match is dropped
const MATCHMADE_RESULTS_TIME := 12.0
var _announce: HTTPRequest
var _announce_in := 0.0
static var _console_thread: Thread
static var _console_lines: Array[String] = []
static var _console_mutex := Mutex.new()

static func load_spec(id: String) -> AircraftSpec:
	return Content.aircraft(id)

func _options() -> Dictionary:
	var o := {"map": "coast", "aircraft": "spitfire_mk5", "enemy_aircraft": "", "bots": 4, "runway_start": false, "skill": 0.55, "spectate": false,
		"net": "offline", "address": "127.0.0.1", "port": NetSession.DEFAULT_PORT, "port_set": false, "player_name": "Pilot",
		"config_path": "", "password": "", "spawn_delay": -1.0, "allow_downloads": true,
		"matchmaker": "", "secret_file": "", "join_token": "", "official": false}
	o.merge(config, true)
	if config.has("port"):
		o.port_set = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--map="):
			o.map = arg.trim_prefix("--map=")
		elif arg.begins_with("--aircraft="):
			o.aircraft = arg.trim_prefix("--aircraft=")
		elif arg.begins_with("--enemy="):
			o.enemy_aircraft = arg.trim_prefix("--enemy=")
		elif arg.begins_with("--bots="):
			o.bots = int(arg.trim_prefix("--bots="))
		elif arg.begins_with("--skill="):
			o.skill = float(arg.trim_prefix("--skill="))
		elif arg == "--runway":
			o.runway_start = true
		elif arg == "--spectate":
			o.spectate = true
		elif arg == "--host" or arg.begins_with("--host="):
			o.net = "host"
			if "=" in arg:
				o.port = int(arg.get_slice("=", 1))
				o.port_set = true
		elif arg == "--dedicated" or arg.begins_with("--dedicated="):
			o.net = "dedicated"
			o.spectate = true
			if "=" in arg:
				o.port = int(arg.get_slice("=", 1))
				o.port_set = true
		elif arg.begins_with("--config="):
			o.config_path = arg.trim_prefix("--config=")
		elif arg.begins_with("--join="):
			o.net = "client"
			var target := arg.trim_prefix("--join=")
			o.address = target.get_slice(":", 0)
			if ":" in target:
				o.port = int(target.get_slice(":", 1))
		elif arg.begins_with("--matchmaker="):
			o.matchmaker = arg.trim_prefix("--matchmaker=")
		elif arg.begins_with("--secret-file="):
			o.secret_file = arg.trim_prefix("--secret-file=")
		elif arg.begins_with("--password="):
			o.password = arg.trim_prefix("--password=")
		elif arg == "--replay" or arg.begins_with("--replay="):
			o.net = "replay"
			o.replay_path = arg.get_slice("=", 1) if "=" in arg else ""
		elif arg.begins_with("--name="):
			o.player_name = arg.trim_prefix("--name=")
	if o.net == "dedicated":
		o.spectate = true
	return o

func _ready() -> void:
	_opts = _options()
	rig = MouseAimRig.new()
	add_child(rig)
	controller = PlayerController.new()
	add_child(controller)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.rig = rig
	hud.controller = controller
	layer.add_child(hud)
	spawn_screen = SpawnScreen.new()
	layer.add_child(spawn_screen)
	pause = PauseMenu.new()
	pause.rig = rig
	pause.pauses_game = _opts.net == "offline"
	pause.leave_requested.connect(func():
		get_tree().paused = false
		_leave())
	layer.add_child(pause)
	net = NetSession.new()
	net.name = "Net"
	net.battle = self
	net.player_name = _opts.player_name
	add_child(net)
	spawn_screen.chosen.connect(func(id: String): _opts.aircraft = id; net.request_spawn(id))
	if _opts.net in ["host", "client", "dedicated"]:
		hud.chat_submitted.connect(net.send_chat)
		hud.results_hint = "The next battle starts shortly    Esc: leave"
	if _opts.net == "replay":
		hud.allow_scoreboard = false
	match _opts.net:
		"replay":
			_start_replay()
		"client":
			_start_client()
		_:
			_start_authoritative()

# ---- setup per mode ------------------------------------------------------------------

## Offline, host or dedicated: this side simulates the battle.
func _start_authoritative() -> void:
	if _opts.config_path != "":
		server_cfg = ServerConfig.load_file(_opts.config_path)
		if _opts.port_set:
			server_cfg.port = _opts.port
	else:
		server_cfg = ServerConfig.new()
		server_cfg.maps = [_opts.map]
		server_cfg.team_size = maxi(1, _opts.bots)
		server_cfg.bot_skill = _opts.skill
		server_cfg.port = _opts.port
		if _opts.spawn_delay >= 0.0:
			server_cfg.spawn_delay = _opts.spawn_delay
	Content.restore_local()
	if server_cfg.content_dir != "":
		Content.load_dir(server_cfg.content_dir)
	Content.restrict_to(server_cfg.packs)
	server_cfg.validate_content()
	for w in server_cfg.warnings:
		push_warning("server config: " + w)
	if _opts.matchmaker != "":
		_start_matchmade()
		return
	start_match(server_cfg.maps[0])
	if _opts.net in ["host", "dedicated"]:
		var err := net.host(server_cfg.port, server_cfg.max_players)
		var text := "Hosting \"%s\" on port %d" % [server_cfg.name, server_cfg.port] if err == OK else "Could not host: %s" % error_string(err)
		hud.flash(text)
		print("net: " + text)
		if err == OK and _opts.matchmaker == "":
			status = ServerStatus.new()
			if status.start(ServerStatus.status_port(server_cfg.port), status_info) != OK:
				push_warning("server: status port %d busy; the server won't show in browsers" % ServerStatus.status_port(server_cfg.port))
			if server_cfg.public and server_cfg.master_url != "":
				_announce = HTTPRequest.new()
				_announce.timeout = 10.0
				add_child(_announce)
		if _opts.net == "dedicated" and err == OK:
			_start_console()

## Official battle server: host, then wait for matches from the matchmaker.
func _start_matchmade() -> void:
	var secret := FileAccess.get_file_as_string(_opts.secret_file).strip_edges()
	if secret.length() < 16:
		push_error("matchmade server: --secret-file must hold a secret of at least 16 characters")
		get_tree().quit(1)
		return
	net.matchmade = true
	var err := net.host(server_cfg.port, server_cfg.max_players)
	if err != OK:
		push_error("matchmade server: cannot host on port %d (%s)" % [server_cfg.port, error_string(err)])
		get_tree().quit(1)
		return
	match_client = MatchClient.new()
	match_client.url = _opts.matchmaker
	match_client.secret = secret.to_utf8_buffer()
	match_client.port = server_cfg.port
	add_child(match_client)
	match_client.assigned.connect(_on_assigned)
	match_client.start_polling()
	print("matchmade: battle server on port %d, waiting for matches from %s" % [server_cfg.port, _opts.matchmaker])
	if _opts.net == "dedicated":
		_start_console()

func _on_assigned(a: Dictionary) -> void:
	var allowed: Array[String] = []
	for id: Variant in a.get("allowed", []):
		if id is String and Content.has_aircraft(id):
			allowed.append(id)
	var map_id: String = a.get("map", "")
	if allowed.is_empty() or not Content.has_map(map_id):
		push_warning("matchmade: unusable assignment %s" % [a])
		match_client.start_polling()
		return
	_assignment = a
	server_cfg.aircraft_team0 = allowed
	server_cfg.aircraft_team1 = allowed.duplicate()
	server_cfg.team_size = clampi(int(a.get("team_size", 8)), 1, 16)
	server_cfg.bot_skill = clampf(float(a.get("bot_skill", 0.55)), 0.05, 1.0)
	server_cfg.rules = {"duration_min": clampf(float(a.get("duration_min", 25.0)), 0.5, 60.0)}
	net.match_tokens.clear()
	for p: Variant in a.get("players", []):
		if p is Dictionary and p.get("join_token") is String and p.get("aircraft") in allowed:
			net.match_tokens[p.join_token] = {"team": clampi(int(p.get("team", 0)), 0, 1), "aircraft": p.aircraft,
				"name": NetSession.clean_text(str(p.get("name", "Pilot")), 24), "used_by": ""}
	match_index += 1
	start_match(map_id)
	_no_show_in = NO_SHOW_TIMEOUT
	match_client.ready_for(str(a.match_id))
	print("matchmade: match %s on %s, plane elo %d, %d invited players" % [a.match_id, map_id, int(a.get("elo", 0)), net.match_tokens.size()])

## The result for the matchmaker: every pilot's aircraft, team and performance.
func match_result(abandoned := false) -> Dictionary:
	var pilots := []
	if not abandoned and rules:
		for ac: Aircraft in rules.pilots:
			var p: Dictionary = rules.pilots[ac]
			pilots.append({"aircraft": ac.spec.id, "team": p.team, "human": String(ac.name).begins_with("peer_"),
				"kills": p.kills, "ground_kills": p.ground_kills, "alive": p.alive})
	var res: Dictionary = rules.result if rules and not abandoned else {}
	return {"match_id": str(_assignment.get("match_id", "")), "winner": int(res.get("winner", -1)),
		"reason": "abandoned" if abandoned else str(res.get("reason", "")), "pilots": pilots}

func _end_matchmade(abandoned: bool) -> void:
	match_client.report(match_result(abandoned))
	net.close_match("The battle is over." if not abandoned else "The battle was cancelled: the players did not arrive.")
	_assignment = {}
	_no_show_in = -1.0
	await get_tree().create_timer(1.0).timeout
	_clear_match()
	match_client.start_polling()

## What server browsers see (status port replies).
func status_info() -> Dictionary:
	var humans := net.peers.size() + (0 if _opts.spectate else 1)
	var bots_alive := bots.filter(func(b): return is_instance_valid(b) and b.aircraft.can_fight()).size()
	return {"name": server_cfg.name, "map": world.spec.display_name if world else "", "map_id": world.spec.id if world else "",
		"players": humans, "bots": bots_alive, "max": server_cfg.max_players, "password": server_cfg.password != "",
		"protocol": NetSession.PROTOCOL, "port": server_cfg.port, "version": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"time_left": int(rules.time_left) if rules else 0}

## Tells the master server we exist (every 30 s); it checks the status port itself.
func _announce_tick(delta: float) -> void:
	if _announce == null:
		return
	_announce_in -= delta
	if _announce_in > 0.0:
		return
	_announce_in = 30.0
	if _announce.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		_announce.cancel_request()
	var body := JSON.stringify({"port": server_cfg.port, "status_port": ServerStatus.status_port(server_cfg.port)})
	_announce.request(server_cfg.master_url.trim_suffix("/") + "/announce", ["Content-Type: application/json"], HTTPClient.METHOD_POST, body)

## Dedicated server: read commands from standard input on a thread (blocking reads), run
## them on the main thread. Without a terminal (EOF) the thread just ends.
func _start_console() -> void:
	var args := OS.get_cmdline_user_args()
	if _console_thread != null or DisplayServer.get_name() != "headless" or not Array(args).any(func(a): return a.begins_with("--dedicated")) or "--no-console" in args:
		return
	_console_thread = Thread.new()
	_console_thread.start(func():
		while true:
			var line := OS.read_string_from_stdin(1024)
			if line == "":
				break
			_console_mutex.lock()
			_console_lines.append(line.strip_edges())
			_console_mutex.unlock())
	print("console: type \"help\" for commands")

func _poll_console() -> void:
	if _console_thread == null:
		return
	_console_mutex.lock()
	var lines := _console_lines.duplicate()
	_console_lines.clear()
	_console_mutex.unlock()
	for line in lines:
		if line != "" and net.is_server and world != null:
			print(net.console_command(line))

func _start_client() -> void:
	hud.message = "Connecting to %s:%d ..." % [_opts.address, _opts.port]
	net.connection_failed.connect(func(): hud.message = "Connection failed")
	net.disconnected.connect(func(): hud.message = "Disconnected from the server" if hud.message == "" else hud.message)
	net.password = _opts.password
	net.join_token = _opts.join_token
	if _opts.official:
		# Official battles: back to the queue page when the server sends us home.
		var back := func(_r = ""):
			get_tree().create_timer(4.0).timeout.connect(func():
				Content.restore_local()
				load("res://ui/menu.gd").return_page = "official"
				get_tree().change_scene_to_file("res://scenes/menu.tscn"))
		net.refused.connect(back)
		net.disconnected.connect(back)
	net.allow_downloads = _opts.allow_downloads
	var err := net.join(_opts.address, _opts.port)
	if err != OK:
		hud.message = "Could not connect (%s)" % error_string(err)

func _start_replay() -> void:
	var path: String = _opts.get("replay_path", "")
	if path == "":
		path = NetSession.latest_replay()
	var data := NetSession.load_replay(path) if path != "" else {}
	start_match(data.get("map", "coast"), {}, true)
	if data.is_empty():
		hud.message = "No replay found" if path == "" else "Could not read %s" % path
		return
	controller.set_physics_process(false)
	net.start_playback(data)
	_replay_target = 0
	_follow_replay_target()
	hud.flash("Replay: Tab next aircraft, P pause, Shift/Ctrl speed")

# ---- matches -------------------------------------------------------------------------

## Builds the map and the rules for a new match (any previous match is removed first).
## `mirror`: a network client or replay, which only shows what the server decides.
func start_match(map_id: String, rules_cfg := {}, mirror := false) -> void:
	_clear_match()
	world = TerrainWorld.new(Content.map(map_id))
	world.name = "World"
	add_child(world)
	rules = MatchRules.new()
	rules.name = "Rules"
	rules.setup(world)
	rules.configure(rules_cfg if mirror or server_cfg == null else server_cfg.rules)
	world.add_child(rules)
	hud.rules = rules
	hud.message = ""
	rules.event.connect(hud.feed)
	rules.repaired.connect(func(ac): if ac == aircraft: hud.flash("Repaired, rearmed and refuelled"))
	rules.match_over.connect(func(_r): Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	world.get_node("Projectiles").hit.connect(func(target, attacker, _at): if attacker == aircraft and (target is Aircraft or target is GroundUnit): hud.show_hit())
	_spawn_ground_units()
	if mirror:
		_setup_mirror()
		return
	_spawn_teams()
	net.start_recording()
	rules.match_over.connect(_on_match_over)
	if net.is_server:
		net.server_match_started()

## Removes the current match's world, aircraft and bots.
func _clear_match() -> void:
	if world == null:
		return
	hud.message = ""
	net.recording = false
	spectating = false
	aircraft = null
	hud.aircraft = null
	hud.rules = null
	rig.target = null
	controller.aircraft = null
	bots.clear()
	remove_child(world)
	world.free()
	world = null
	rules = null

func _on_match_over(_result: Dictionary) -> void:
	print("replay saved: ", net.save_replay())
	if match_client:
		get_tree().create_timer(MATCHMADE_RESULTS_TIME).timeout.connect(func(): if not _assignment.is_empty(): _end_matchmade(false))
	elif net.is_server:
		_next_match_in = server_cfg.results_time

func _next_match() -> void:
	match_index += 1
	var next := next_map_override if next_map_override != "" else server_cfg.map_after(world.spec.id)
	next_map_override = ""
	start_match(next)

func _spawn_teams() -> void:
	var player_team := 0
	var own_id: String = _opts.aircraft if Content.has_aircraft(_opts.aircraft) else Content.aircraft_ids()[0]
	var enemy_id: String = _opts.enemy_aircraft
	if enemy_id == "" or not Content.has_aircraft(enemy_id):
		enemy_id = "bf109_f4" if own_id != "bf109_f4" and Content.has_aircraft("bf109_f4") else Content.aircraft_ids()[-1]
	var n: int = server_cfg.team_size
	var networked: bool = _opts.net != "offline"
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(world.spec.id) + match_index
	# Offline: player + (n - 1) allied bots against n enemy bots. Server: bots fill both
	# teams (the host flies on team 0); joining players take bots' places.
	for team in [0, 1]:
		var allowed := server_cfg.allowed_aircraft(team)
		for k in n:
			var is_player: bool = team == player_team and k == 0 and not _opts.spectate
			var id := own_id if team == player_team else enemy_id
			if networked and not (is_player and own_id in allowed):
				id = allowed[rng.randi() % allowed.size()]
			elif team == player_team and k > 0 and k % 2 == 0:
				# Some variety on the player's side: every other wingman flies another type.
				var ids := Content.aircraft_ids()
				var other: String = ids[(ids.find(own_id) + 2) % ids.size()]
				id = other if other != enemy_id else own_id
			var ac := Aircraft.create(load_spec(id), "chase", is_player and _opts.runway_start)
			ac.team = team
			ac.name = "player" if is_player else "%s_%d_%d" % [id, team, k]
			ac.ground_height_func = world.ground_height
			world.add_child(ac)
			var af: Dictionary = world.airfield_for_team(team)
			var toward := _toward_enemy(team)
			if is_player and _opts.runway_start:
				ac.start_on_ground(af.center - (af.heading as Vector3) * (af.length * 0.42), af.heading)
			else:
				var side := toward.cross(Vector3.UP) * (k - n * 0.5) * 220.0
				var start: Vector3 = af.center + toward * world.spec.air_spawn_distance + side + Vector3(0, world.spec.air_spawn_altitude + k * 60.0, 0)
				ac.start_in_air(start, toward, 120.0)
			ac.reset_physics_interpolation()
			var pname: String = (_opts.player_name if networked else "You") if is_player else ("%s (%s)" % [NAMES[(team * 8 + k) % NAMES.size()], ac.spec.display_name])
			rules.register_aircraft(ac, pname, is_player)
			if is_player:
				attach_player(ac)
			else:
				add_bot(ac)
	if aircraft == null and not bots.is_empty():
		# Spectating: follow the first bot.
		aircraft = bots[0].aircraft
		hud.aircraft = aircraft
		controller.attach(aircraft, rig)
		controller.set_physics_process(false)
		controller.set_process_unhandled_input(false)

func _toward_enemy(team: int) -> Vector3:
	var toward: Vector3 = world.airfield_for_team(1 - team).center - world.airfield_for_team(team).center
	toward.y = 0.0
	return toward.normalized()

## The server (or a replay) decides everything; this side only shows it.
func _setup_mirror() -> void:
	rules.mirror = true
	world.get_node("Projectiles").cosmetic = true
	for aa in WorldQuery.in_world(world, "aa_guns"):
		aa.set_physics_process(false)

var _replay_target := 0

func _follow_replay_target() -> void:
	var planes: Array = rules.pilots.keys().filter(func(a): return is_instance_valid(a))
	if planes.is_empty():
		return
	_replay_target = posmod(_replay_target, planes.size())
	var ac: Aircraft = planes[_replay_target]
	aircraft = ac
	hud.aircraft = ac
	rig.target = ac
	rig.reset_to(-ac.global_basis.z, true)
	hud.flash(rules.pilots[ac].name)

func attach_player(ac: Aircraft) -> void:
	aircraft = ac
	player_team = ac.team
	spectating = false
	controller.attach(ac, rig)
	controller.set_physics_process(true)
	controller.set_process_unhandled_input(true)
	hud.aircraft = ac
	ac.shot_down.connect(func(_a, _att, cause):
		hud.message = "Shot down" + (" (%s)" % cause if cause != "" else "")
		_spectate_later(ac))
	ac.crashed_into_ground.connect(func(_a, s):
		hud.message = "Crashed" if s <= 0.0 else "Crashed at %d km/h" % roundi(s * 3.6)
		_spectate_later(ac))

func _spectate_later(own: Aircraft) -> void:
	get_tree().create_timer(4.0).timeout.connect(func():
		if is_instance_valid(own) and own == aircraft and rules != null and not rules.over and not spectating:
			spectate_next())

## Camera to the next team mate still flying (anyone, if the team has none left).
func spectate_next() -> void:
	if rules == null:
		return
	var alive: Array = rules.pilots.keys().filter(func(a): return is_instance_valid(a) and a.can_fight())
	var mates: Array = alive.filter(func(a): return a.team == player_team)
	var pool: Array = mates if not mates.is_empty() else alive
	if pool.is_empty():
		return
	var current: Variant = hud.aircraft
	var i := pool.find(current)
	var ac: Aircraft = pool[(i + 1) % pool.size()]
	spectating = true
	controller.set_physics_process(false)
	hud.aircraft = ac
	rig.target = ac
	rig.reset_to(-ac.global_basis.z, true)
	hud.message = "Watching %s - click for the next aircraft" % rules.pilots[ac].name

func add_bot(ac: Aircraft) -> BotController:
	var bot := BotController.new()
	bot.aircraft = ac
	bot.world = world
	var skill: float = server_cfg.bot_skill if server_cfg else _opts.skill
	bot.skill = clampf(skill + randf_range(-0.15, 0.15), 0.1, 1.0)
	ac.add_child(bot)
	bots.append(bot)
	return bot

## Server: an aircraft for a network player on `team`, in the air toward the enemy. A bot
## of that team makes room if the team is full.
func spawn_network_player(peer_id: int, pname: String, spec_id: String, team: int) -> Aircraft:
	_make_room(team)
	var ac := Aircraft.create(load_spec(spec_id), "chase")
	ac.team = team
	ac.name = "peer_%d" % peer_id
	ac.ground_height_func = world.ground_height
	world.add_child(ac)
	var af: Dictionary = world.airfield_for_team(team)
	var toward := _toward_enemy(team)
	ac.start_in_air(af.center + toward * world.spec.air_spawn_distance + Vector3(0, world.spec.air_spawn_altitude, 0) + toward.cross(Vector3.UP) * randf_range(-800, 800), toward, 120.0)
	ac.reset_physics_interpolation()
	rules.register_aircraft(ac, pname)
	return ac

## Removes the team's bot that is farthest from any enemy, if the team has no free place.
func _make_room(team: int) -> void:
	var count := 0
	for a: Aircraft in rules.pilots:
		if a.team == team and rules.pilots[a].alive:
			count += 1
	if count < server_cfg.team_size:
		return
	var best: BotController = null
	var best_d := -1.0
	for b in bots:
		if not is_instance_valid(b) or b.aircraft.team != team or not b.aircraft.can_fight() or String(b.aircraft.name).begins_with("peer_"):
			continue
		var d := INF
		for a: Aircraft in rules.pilots:
			if a.team != team and is_instance_valid(a):
				d = minf(d, a.global_position.distance_to(b.aircraft.global_position))
		if d > best_d:
			best_d = d
			best = b
	if best == null:
		return
	var ac := best.aircraft
	bots.erase(best)
	rules.unregister_aircraft(ac)
	net.aircraft_removed(ac)
	ac.queue_free()

## Columns of trucks and tanks plus pillboxes on each side of the front (the map says how
## many groups and where), plus any units the map places by hand.
func _spawn_ground_units() -> void:
	var m := world.spec
	var rng := RandomNumberGenerator.new()
	rng.seed = m.unit_seed
	for team in [0, 1]:
		var af: Dictionary = world.airfield_for_team(team)
		var enemy_af: Dictionary = world.airfield_for_team(1 - team)
		var front: Vector3 = (af.center as Vector3).lerp(enemy_af.center, m.front)
		for g in m.groups_per_team:
			var base := front + Vector3(rng.randf_range(-m.group_spread.x, m.group_spread.x), 0, rng.randf_range(-m.group_spread.y, m.group_spread.y))
			for k in 4:
				_add_ground_unit(team, ["truck", "truck", "tank", "pillbox"][k], base + Vector3(k * 14.0, 0, k * 9.0))
	for u: Dictionary in m.placed_units:
		_add_ground_unit(u.team, u.type, Vector3(u.x, 0, u.z))

func _add_ground_unit(team: int, type: String, at: Vector3) -> void:
	at.y = world.ground_height(at)
	if at.y <= TerrainWorld.SEA_LEVEL + 0.5:
		return
	var u := GroundUnit.new()
	u.setup(team, type)
	u.position = at
	world.add_child(u)
	rules.register_ground_unit(u)

## Client: the server told us which aircraft we may fly; show the choice.
func choose_aircraft(team: int, allowed: Array, delay: float, motd: String) -> void:
	var d: float = _opts.spawn_delay if _opts.spawn_delay >= 0.0 else delay
	spawn_screen.open(world.spec.display_name, team, allowed, _opts.aircraft, d, motd)

func _leave() -> void:
	net.close()
	Content.restore_local()
	if ResourceLoader.exists("res://scenes/menu.tscn"):
		get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _unhandled_input(event: InputEvent) -> void:
	if not net.playback.is_empty():
		if event.is_action_pressed("next_target"):
			_replay_target += 1
			_follow_replay_target()
		elif event.is_action_pressed("replay_pause"):
			net.playback_paused = not net.playback_paused
		elif event.is_action_pressed("ui_cancel"):
			_leave()
		return
	if event.is_action_pressed("save_replay") and net.recording:
		var path := net.save_replay()
		hud.flash("Replay saved" if path != "" else "Replay not saved")
		print("replay saved: ", path)
	if spectating and event.is_action_pressed("fire_primary"):
		spectate_next()
		return
	var over: bool = rules == null or rules.over
	if event.is_action_pressed("reset_flight") and over and _opts.net == "offline":
		get_tree().reload_current_scene()
	elif event.is_action_pressed("ui_cancel") and not pause.visible and not hud.is_typing():
		if over:
			_leave()
		elif not spawn_screen.visible:
			pause.open()
		get_viewport().set_input_as_handled()

var _perf_t := 0.0

func _process(delta: float) -> void:
	_poll_console()
	if _no_show_in > 0.0:
		_no_show_in -= delta
		if not net.peer_aircraft.is_empty():
			_no_show_in = -1.0
		elif _no_show_in <= 0.0 and not _assignment.is_empty():
			print("matchmade: nobody arrived for match %s" % _assignment.match_id)
			_end_matchmade(true)
	if "--perf-log" in OS.get_cmdline_user_args():
		_perf_t += delta
		if _perf_t > 5.0:
			_perf_t = 0.0
			print("perf: %d fps, process %.1f ms, physics %.1f ms, %d aircraft, draw calls %d, objects %d" % [
				Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
				Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, rules.pilots.size() if rules else 0,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.OBJECT_COUNT)])
	if status:
		status.poll()
	_announce_tick(delta)
	if _next_match_in > 0.0:
		_next_match_in -= delta
		if _next_match_in <= 0.0:
			_next_match.call_deferred()
	if not net.playback.is_empty():
		if Input.is_action_pressed("throttle_up"):
			net.playback_speed = minf(net.playback_speed + delta * 2.0, 8.0)
		if Input.is_action_pressed("throttle_down"):
			net.playback_speed = maxf(net.playback_speed - delta * 2.0, 0.25)
	# --demo: an autonomous player for screenshots (the player's aircraft flown by a bot).
	if "--demo" in OS.get_cmdline_user_args() and aircraft and is_instance_valid(aircraft) and not aircraft.has_node("DemoBot"):
		var bot := BotController.new()
		bot.name = "DemoBot"
		bot.aircraft = aircraft
		bot.world = world
		aircraft.add_child(bot)
		controller.set_physics_process(false)

func _exit_tree() -> void:
	if status:
		status.stop()
