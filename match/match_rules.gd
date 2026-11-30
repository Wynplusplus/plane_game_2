class_name MatchRules
extends Node
## Realistic-battles style match: two teams, one life per pilot, ticket bars, a time limit,
## battle-area bounds, enemy markers only at close range, and land-to-repair on the own
## airfield. Emits events for the kill feed and the result when the match ends.

signal event(text: String)
signal match_over(result: Dictionary)
signal repair_started(aircraft: Aircraft)
signal repaired(aircraft: Aircraft)

const TICKETS := 1000
const KILL_COST := 100            # tickets an aircraft loss costs its team
const GROUND_COST := 50           # per destroyed ground unit
const DURATION := 25.0 * 60.0     # s
const ENEMY_MARKER_RANGE := 2000.0
const OUT_OF_BOUNDS_LIMIT := 10.0 # s outside before the aircraft is lost
const REPAIR_TIME := 15.0         # s stopped on the own airfield
const AIRFIELD_RADIUS := 900.0

var world: TerrainWorld
# Per-match values (server config); the constants above are the defaults.
var start_tickets := TICKETS
var kill_cost := KILL_COST
var ground_cost := GROUND_COST
var duration := DURATION
var marker_range := ENEMY_MARKER_RANGE
var tickets := {0: TICKETS, 1: TICKETS}
var time_left := DURATION
var pilots: Dictionary = {}        # Aircraft -> {name, team, kills, ground_kills, alive, score, is_player}
var ground_units: Array[GroundUnit] = []
var over: bool = false
## Network client copy: the server decides; this only mirrors (no events, no end checks).
var mirror: bool = false
var result: Dictionary = {}
var _outside: Dictionary = {}      # Aircraft -> seconds outside the battle area
var _repair: Dictionary = {}       # Aircraft -> seconds stopped on the own airfield

func setup(battle_world: TerrainWorld) -> void:
	world = battle_world

## Rule values from a server config: tickets, kill_cost, ground_cost, duration_min,
## marker_range (missing keys keep the defaults).
func configure(cfg: Dictionary) -> void:
	start_tickets = int(cfg.get("tickets", TICKETS))
	kill_cost = int(cfg.get("kill_cost", KILL_COST))
	ground_cost = int(cfg.get("ground_cost", GROUND_COST))
	duration = float(cfg.get("duration_min", DURATION / 60.0)) * 60.0
	marker_range = float(cfg.get("marker_range", ENEMY_MARKER_RANGE))
	tickets = {0: start_tickets, 1: start_tickets}
	time_left = duration

func to_config() -> Dictionary:
	return {"tickets": start_tickets, "kill_cost": kill_cost, "ground_cost": ground_cost,
		"duration_min": duration / 60.0, "marker_range": marker_range}

## Takes an aircraft out of the match without it counting as a loss (a bot making room
## for a joining player).
func unregister_aircraft(ac: Aircraft) -> void:
	pilots.erase(ac)
	_outside.erase(ac)
	_repair.erase(ac)

func register_aircraft(ac: Aircraft, pilot_name: String, is_player := false) -> void:
	pilots[ac] = {"name": pilot_name, "team": ac.team, "kills": 0, "ground_kills": 0, "alive": true, "score": 0, "is_player": is_player}
	ac.shot_down.connect(_on_shot_down)
	ac.crashed_into_ground.connect(func(a, _s): _on_lost(a))

func register_ground_unit(unit: GroundUnit) -> void:
	ground_units.append(unit)
	unit.destroyed.connect(_on_ground_destroyed)

func pilot_name(n: Node) -> String:
	if n is Aircraft and pilots.has(n):
		return pilots[n].name
	if n is AAGun:
		return "AA"
	return "?"

func alive_count(team: int) -> int:
	var n := 0
	for ac: Aircraft in pilots:
		if pilots[ac].team == team and pilots[ac].alive:
			n += 1
	return n

## Enemy markers are shown only within marker_range; friends always.
func marker_visible(viewer: Aircraft, other: Aircraft) -> bool:
	if other.team == viewer.team:
		return true
	return viewer.global_position.distance_to(other.global_position) <= marker_range

func _on_shot_down(ac: Aircraft, attacker: Node, cause: String) -> void:
	if not pilots.has(ac) or not pilots[ac].alive:
		return
	if mirror:
		pilots[ac].alive = false
		return
	var victim: String = pilots[ac].name
	if attacker is Aircraft and pilots.has(attacker) and attacker.team != ac.team:
		pilots[attacker].kills += 1
		pilots[attacker].score += 100
		event.emit("%s shot down %s" % [pilots[attacker].name, victim])
	elif attacker is AAGun:
		event.emit("AA shot down %s" % victim)
	else:
		event.emit("%s lost (%s)" % [victim, cause])
	_on_lost(ac)

func _on_lost(ac: Aircraft) -> void:
	if not pilots.has(ac) or not pilots[ac].alive:
		return
	if mirror:
		pilots[ac].alive = false
		return
	pilots[ac].alive = false
	_take_tickets(ac.team, kill_cost)

func _on_ground_destroyed(unit: GroundUnit, attacker: Node) -> void:
	if mirror:
		return
	if attacker is Aircraft and pilots.has(attacker):
		pilots[attacker].ground_kills += 1
		pilots[attacker].score += 40
		event.emit("%s destroyed a %s" % [pilots[attacker].name, unit.kind])
	_take_tickets(unit.team, ground_cost)

func _take_tickets(team: int, amount: int) -> void:
	tickets[team] = maxi(0, tickets[team] - amount)

func _physics_process(delta: float) -> void:
	if over or mirror:
		return
	time_left -= delta
	for ac: Aircraft in pilots:
		if not is_instance_valid(ac) or not pilots[ac].alive:
			continue
		_check_bounds(ac, delta)
		_check_repair(ac, delta)
	_check_end()

func _check_bounds(ac: Aircraft, delta: float) -> void:
	if world == null or world.in_bounds(ac.global_position):
		_outside.erase(ac)
		return
	_outside[ac] = _outside.get(ac, 0.0) + delta
	if _outside[ac] > OUT_OF_BOUNDS_LIMIT and not ac.destroyed:
		ac.damage.mark_destroyed("left the battle area")

func out_of_bounds_time(ac: Aircraft) -> float:
	return _outside.get(ac, 0.0)

## On the own airfield, on the wheels and stopped: repair, rearm and refuel after a while.
func _check_repair(ac: Aircraft, delta: float) -> void:
	if world == null or ac.destroyed:
		return
	var af: Dictionary = world.airfield_for_team(ac.team)
	var on_field := ac.global_position.distance_to(af.center) < AIRFIELD_RADIUS
	if on_field and ac.gear.down and ac.gear.on_ground() and ac.linear_velocity.length() < 3.0:
		if not _repair.has(ac):
			_repair[ac] = 0.0
			repair_started.emit(ac)
		_repair[ac] += delta
		if _repair[ac] >= REPAIR_TIME:
			ac.damage.repair()
			ac.weapons.rearm()
			ac.fuel = 1.0
			for e in ac.engines:
				e.wear = 0.0
				e.running = true
				e.temperature = 80.0
				e.power_scale = 1.0
			_repair[ac] = -INF  # done until the aircraft leaves
			repaired.emit(ac)
	else:
		_repair.erase(ac)

func _has_pilots(team: int) -> bool:
	for ac: Aircraft in pilots:
		if pilots[ac].team == team:
			return true
	return false

func repair_progress(ac: Aircraft) -> float:
	var t: float = _repair.get(ac, -1.0)
	return clampf(t / REPAIR_TIME, 0.0, 1.0) if t >= 0.0 else -1.0

func _check_end() -> void:
	# Not before both teams have pilots (the match is still being set up).
	if not (_has_pilots(0) and _has_pilots(1)):
		return
	var reason := ""
	var winner := -1
	for team in [0, 1]:
		if tickets[team] <= 0:
			winner = 1 - team
			reason = "tickets"
		elif alive_count(team) == 0:
			winner = 1 - team
			reason = "no aircraft left"
	if reason == "" and time_left <= 0.0:
		reason = "time"
		winner = -1 if tickets[0] == tickets[1] else (0 if tickets[0] > tickets[1] else 1)
	if reason != "":
		over = true
		result = {"winner": winner, "reason": reason, "tickets": tickets.duplicate()}
		match_over.emit(result)
