extends Node
## A full battle against bots: two teams on the terrain map, match rules, ground targets.
## Options (after --): --map=<id>, --aircraft=<id>, --enemy=<id>, --bots=<per team>, --runway (start on
## the runway instead of in the air), --skill=<0..1>, --spectate (player is a bot too).
## Settings from the menu (M7) arrive through `config`.

const NAMES := ["Ace", "Baker", "Charlie", "Dog", "Easy", "Fox", "George", "How", "Item", "Jig", "King", "Love"]

## Overrides from the menu: map, aircraft, enemy_aircraft, bots, runway_start, skill.
static var config: Dictionary = {}

var world: TerrainWorld
var rules: MatchRules
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var bots: Array[BotController] = []
var _opts := {}
var net: NetSession

static func load_spec(id: String) -> AircraftSpec:
	return Content.aircraft(id)

func _options() -> Dictionary:
	var o := {"map": "coast", "aircraft": "spitfire_mk5", "enemy_aircraft": "", "bots": 4, "runway_start": false, "skill": 0.55, "spectate": false,
		"net": "offline", "address": "127.0.0.1", "port": NetSession.DEFAULT_PORT, "player_name": "Pilot"}
	o.merge(config, true)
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
		elif arg == "--dedicated" or arg.begins_with("--dedicated="):
			o.net = "dedicated"
			o.spectate = true
			if "=" in arg:
				o.port = int(arg.get_slice("=", 1))
		elif arg.begins_with("--join="):
			o.net = "client"
			var target := arg.trim_prefix("--join=")
			o.address = target.get_slice(":", 0)
			if ":" in target:
				o.port = int(target.get_slice(":", 1))
		elif arg == "--replay" or arg.begins_with("--replay="):
			o.net = "replay"
			o.replay_path = arg.get_slice("=", 1) if "=" in arg else ""
		elif arg.begins_with("--name="):
			o.player_name = arg.trim_prefix("--name=")
	return o

func _ready() -> void:
	_opts = _options()
	var replay := {}
	if _opts.net == "replay":
		var path: String = _opts.get("replay_path", "")
		if path == "":
			path = NetSession.latest_replay()
		_opts.replay_path = path
		replay = NetSession.load_replay(path) if path != "" else {}
		_opts.map = replay.get("map", "coast")
	world = TerrainWorld.new(Content.map(_opts.map))
	add_child(world)
	rules = MatchRules.new()
	rules.name = "Rules"
	rules.setup(world)
	world.add_child(rules)
	rig = MouseAimRig.new()
	add_child(rig)
	controller = PlayerController.new()
	add_child(controller)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.rig = rig
	hud.controller = controller
	hud.rules = rules
	layer.add_child(hud)
	rules.event.connect(hud.feed)
	rules.repaired.connect(func(ac): if ac == aircraft: hud.flash("Repaired, rearmed and refuelled"))
	rules.match_over.connect(func(_r): Input.mouse_mode = Input.MOUSE_MODE_VISIBLE)
	world.get_node("Projectiles").hit.connect(func(target, attacker, _at): if attacker == aircraft and (target is Aircraft or target is GroundUnit): hud.show_hit())
	_spawn_ground_units()
	net = NetSession.new()
	net.name = "Net"
	net.battle = self
	net.player_name = _opts.player_name
	add_child(net)
	if _opts.net == "replay":
		_setup_mirror()
		var path: String = _opts.replay_path
		var data := replay
		if data.is_empty():
			hud.message = "No replay found" if path == "" else "Could not read %s" % path
			return
		controller.set_physics_process(false)
		net.start_playback(data)
		_replay_target = 0
		_follow_replay_target()
		hud.flash("Replay: Tab next aircraft, P pause, Shift/Ctrl speed")
		return
	if _opts.net == "client":
		_setup_mirror()
		hud.message = "Connecting to %s:%d ..." % [_opts.address, _opts.port]
		net.connected.connect(func(): hud.message = "")
		net.connection_failed.connect(func(): hud.message = "Connection failed")
		net.disconnected.connect(func(): hud.message = "Disconnected from the server")
		var err := net.join(_opts.address, _opts.port)
		if err != OK:
			hud.message = "Could not connect (%s)" % error_string(err)
		return
	_spawn_teams()
	net.start_recording()
	rules.match_over.connect(func(_r): print("replay saved: ", net.save_replay()))
	if _opts.net in ["host", "dedicated"]:
		var err := net.host(_opts.port)
		hud.flash("Hosting on port %d" % _opts.port if err == OK else "Could not host: %s" % error_string(err))

func _spawn_teams() -> void:
	var player_team := 0
	var own_id: String = _opts.aircraft
	var enemy_id: String = _opts.enemy_aircraft
	if enemy_id == "":
		enemy_id = "bf109_f4" if own_id != "bf109_f4" else "spitfire_mk5"
	var n: int = maxi(1, _opts.bots)
	# Player + (n - 1) allied bots against n enemy bots.
	for team in [0, 1]:
		for k in n:
			var is_player: bool = team == player_team and k == 0 and not _opts.spectate
			var id := own_id if team == player_team else enemy_id
			if team == player_team and k > 0 and k % 2 == 0:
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
			var enemy_af: Dictionary = world.airfield_for_team(1 - team)
			var toward: Vector3 = (enemy_af.center - af.center)
			toward.y = 0.0
			toward = toward.normalized()
			if is_player and _opts.runway_start:
				ac.start_on_ground(af.center - (af.heading as Vector3) * (af.length * 0.42), af.heading)
			else:
				var side := toward.cross(Vector3.UP) * (k - n * 0.5) * 220.0
				var start: Vector3 = af.center + toward * world.spec.air_spawn_distance + side + Vector3(0, world.spec.air_spawn_altitude + k * 60.0, 0)
				ac.start_in_air(start, toward, 120.0)
			ac.reset_physics_interpolation()
			var pname: String = "You" if is_player else ("%s (%s)" % [NAMES[(team * 6 + k) % NAMES.size()], ac.spec.display_name])
			rules.register_aircraft(ac, pname, is_player)
			if is_player:
				attach_player(ac)
			else:
				add_bot(ac)
	if aircraft == null:
		# Spectating: follow the first bot.
		aircraft = bots[0].aircraft
		hud.aircraft = aircraft
		controller.attach(aircraft, rig)
		controller.set_physics_process(false)
		controller.set_process_unhandled_input(false)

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
	controller.attach(ac, rig)
	controller.set_physics_process(true)
	controller.set_process_unhandled_input(true)
	hud.aircraft = ac
	ac.shot_down.connect(func(_a, _att, cause): hud.message = "Shot down" + (" (%s)" % cause if cause != "" else ""))
	ac.crashed_into_ground.connect(func(_a, s): hud.message = "Crashed" if s <= 0.0 else "Crashed at %d km/h" % roundi(s * 3.6))

func add_bot(ac: Aircraft) -> BotController:
	var bot := BotController.new()
	bot.aircraft = ac
	bot.world = world
	bot.skill = clampf(_opts.skill + randf_range(-0.15, 0.15), 0.1, 1.0)
	ac.add_child(bot)
	bots.append(bot)
	return bot

## Server: an aircraft for a player who joined over the network, on the team with fewer
## human players, in the air near that team's airfield.
func spawn_network_player(peer_id: int, pname: String, spec_id: String) -> Aircraft:
	var humans := [0, 0]
	for a: Aircraft in rules.pilots:
		if rules.pilots[a].is_player or String(a.name).begins_with("peer_"):
			humans[a.team] += 1
	var team := 0 if humans[0] <= humans[1] else 1
	var ac := Aircraft.create(load_spec(spec_id), "chase")
	ac.team = team
	ac.name = "peer_%d" % peer_id
	ac.ground_height_func = world.ground_height
	world.add_child(ac)
	var af: Dictionary = world.airfield_for_team(team)
	var enemy_af: Dictionary = world.airfield_for_team(1 - team)
	var toward: Vector3 = enemy_af.center - af.center
	toward.y = 0.0
	toward = toward.normalized()
	ac.start_in_air(af.center + toward * world.spec.air_spawn_distance + Vector3(0, world.spec.air_spawn_altitude, 0) + toward.cross(Vector3.UP) * randf_range(-800, 800), toward, 120.0)
	ac.reset_physics_interpolation()
	rules.register_aircraft(ac, pname)
	return ac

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

func _unhandled_input(event: InputEvent) -> void:
	if not net.playback.is_empty():
		if event.is_action_pressed("next_target"):
			_replay_target += 1
			_follow_replay_target()
		elif event.is_action_pressed("replay_pause"):
			net.playback_paused = not net.playback_paused
		elif event.is_action_pressed("ui_cancel"):
			get_tree().change_scene_to_file("res://scenes/menu.tscn")
		return
	if event.is_action_pressed("save_replay") and net.recording:
		var path := net.save_replay()
		hud.flash("Replay saved" if path != "" else "Replay not saved")
		print("replay saved: ", path)
	if event.is_action_pressed("reset_flight") and rules.over:
		get_tree().reload_current_scene()
	elif event.is_action_pressed("ui_cancel") and rules.over:
		if ResourceLoader.exists("res://scenes/menu.tscn"):
			get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _process(delta: float) -> void:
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
