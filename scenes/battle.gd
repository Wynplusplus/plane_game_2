extends Node
## A full battle against bots: two teams on the terrain map, match rules, ground targets.
## Options (after --): --aircraft=<id>, --enemy=<id>, --bots=<per team>, --runway (start on
## the runway instead of in the air), --skill=<0..1>, --spectate (player is a bot too).
## Settings from the menu (M7) arrive through `config`.

const AIRCRAFT := ["spitfire_mk5", "bf109_f4", "p51d"]
const AIR_START_ALT := 2200.0
const NAMES := ["Ace", "Baker", "Charlie", "Dog", "Easy", "Fox", "George", "How", "Item", "Jig", "King", "Love"]

## Overrides from the menu: aircraft, enemy_aircraft, bots, runway_start, skill.
static var config: Dictionary = {}

var world: TerrainWorld
var rules: MatchRules
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var bots: Array[BotController] = []
var _opts := {}

static func load_spec(id: String) -> AircraftSpec:
	return load("res://aircraft/data/%s.gd" % id).make()

func _options() -> Dictionary:
	var o := {"aircraft": "spitfire_mk5", "enemy_aircraft": "", "bots": 4, "runway_start": false, "skill": 0.55, "spectate": false}
	o.merge(config, true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--aircraft="):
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
	return o

func _ready() -> void:
	_opts = _options()
	world = TerrainWorld.new()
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
	_spawn_teams()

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
				id = AIRCRAFT[(AIRCRAFT.find(own_id) + 2) % AIRCRAFT.size()] if enemy_id != AIRCRAFT[(AIRCRAFT.find(own_id) + 2) % AIRCRAFT.size()] else own_id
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
				var start: Vector3 = af.center + toward * 5500.0 + side + Vector3(0, AIR_START_ALT + k * 60.0, 0)
				ac.start_in_air(start, toward, 120.0)
			ac.reset_physics_interpolation()
			var pname: String = "You" if is_player else ("%s (%s)" % [NAMES[(team * 6 + k) % NAMES.size()], ac.spec.display_name])
			rules.register_aircraft(ac, pname, is_player)
			if is_player:
				aircraft = ac
				controller.attach(ac, rig)
				hud.aircraft = ac
				ac.shot_down.connect(func(_a, _att, cause): hud.message = "Shot down (%s)" % cause)
				ac.crashed_into_ground.connect(func(_a, s): hud.message = "Crashed at %d km/h" % roundi(s * 3.6))
			else:
				var bot := BotController.new()
				bot.aircraft = ac
				bot.world = world
				bot.skill = clampf(_opts.skill + randf_range(-0.15, 0.15), 0.1, 1.0)
				ac.add_child(bot)
				bots.append(bot)
	if aircraft == null:
		# Spectating: follow the first bot.
		aircraft = bots[0].aircraft
		hud.aircraft = aircraft
		controller.attach(aircraft, rig)
		controller.set_physics_process(false)
		controller.set_process_unhandled_input(false)

## Columns of trucks and tanks plus pillboxes on each side of the front.
func _spawn_ground_units() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for team in [0, 1]:
		var af: Dictionary = world.airfield_for_team(team)
		var enemy_af: Dictionary = world.airfield_for_team(1 - team)
		var front: Vector3 = (af.center as Vector3).lerp(enemy_af.center, 0.35)
		for g in 3:
			var base := front + Vector3(rng.randf_range(-1500, 1500), 0, rng.randf_range(-3000, 3000))
			for k in 4:
				var u := GroundUnit.new()
				u.setup(team, ["truck", "truck", "tank", "pillbox"][k])
				var at := base + Vector3(k * 14.0, 0, k * 9.0)
				at.y = world.ground_height(at)
				u.position = at
				if at.y <= TerrainWorld.SEA_LEVEL + 0.5:
					continue
				world.add_child(u)
				rules.register_ground_unit(u)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_flight") and rules.over:
		get_tree().reload_current_scene()
	elif event.is_action_pressed("ui_cancel") and rules.over:
		if ResourceLoader.exists("res://scenes/menu.tscn"):
			get_tree().change_scene_to_file("res://scenes/menu.tscn")

func _process(_delta: float) -> void:
	# --demo: an autonomous player for screenshots (the player's aircraft flown by a bot).
	if "--demo" in OS.get_cmdline_user_args() and aircraft and is_instance_valid(aircraft) and not aircraft.has_node("DemoBot"):
		var bot := BotController.new()
		bot.name = "DemoBot"
		bot.aircraft = aircraft
		bot.world = world
		aircraft.add_child(bot)
		controller.set_physics_process(false)
