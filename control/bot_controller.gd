class_name BotController
extends Node
## AI pilot. Flies only through the aircraft's PilotInput like a human with mouse aim: it
## picks an aim direction for the instructor, a throttle and the trigger.
##
## Behaviour, highest priority first:
##   ground  - too low for the sink rate: aim up, and never point below the safe floor
##   bounds  - near the map edge: turn back toward the centre
##   defend  - an enemy behind us and pointing at us: hard break across its line of fire
##   attack  - lead pursuit with a drag-correct intercept point; fire inside range and cone
##   extend  - slow and below the target: unload and gain speed before re-engaging
##   patrol  - no target: climb toward the front at the patrol altitude
## Aim never derives from the bot's own velocity vector (that feeds back on itself);
## everything is computed from positions and the targets' velocities.

const FIRE_RANGE := 450.0
const FIRE_CONE := deg_to_rad(2.2)
const DEFEND_RANGE := 900.0
const PATROL_ALT := 2500.0
const MIN_AGL := 250.0

var aircraft: Aircraft
var world: Node                     # anything with ground_height(); bounds from TerrainWorld
## 0..1: aim noise, reaction time and how hard it pulls.
var skill: float = 0.6
var state: String = "patrol"
var target: Aircraft = null
var _retarget := 0.0
var _rng := RandomNumberGenerator.new()
var _noise := Vector3.ZERO
var _noise_target := Vector3.ZERO
var _noise_timer := 0.0
var _break_side := 1.0
var _last_lead_dir := Vector3.ZERO
var _lead_rate := Vector3.ZERO   # rotation of the lead direction (rad/s, axis-angle)
var _defend_time := 0.0       # s spent breaking in the current defence
var _fight_back := 0.0        # s left in which the bot fights instead of breaking

func _ready() -> void:
	_rng.seed = hash(aircraft.name) ^ 0xb07

func _physics_process(delta: float) -> void:
	if aircraft == null or not is_instance_valid(aircraft) or not aircraft.can_fight():
		if aircraft and is_instance_valid(aircraft):
			aircraft.pilot.fire_primary = false
		return
	var p := aircraft.pilot
	p.mouse_aim = true
	p.aim_active = true
	_retarget -= delta
	if _retarget <= 0.0 or target == null or not is_instance_valid(target) or not target.can_fight():
		_retarget = lerpf(2.5, 1.0, skill)
		target = _pick_target()
	_update_noise(delta)

	var pos := aircraft.global_position
	var fwd := -aircraft.global_basis.z
	var aim := fwd
	var fire := false
	var threat := _threat()
	p.throttle = 1.0
	# A break buys time; after a few seconds turn back into the fight for a while (otherwise
	# two good bots break at each other forever).
	_fight_back = maxf(0.0, _fight_back - delta)
	if threat != null and _fight_back <= 0.0:
		_defend_time += delta
		if _defend_time > lerpf(3.0, 6.0, skill):
			_defend_time = 0.0
			_fight_back = lerpf(4.0, 6.0, skill)
			target = threat
			threat = null
	elif threat == null:
		_defend_time = maxf(0.0, _defend_time - delta * 0.5)
	if _fight_back > 0.0:
		threat = null

	if threat != null:
		# Break across the attacker's line of fire: turn toward the side it is on, hard.
		var to_threat := threat.global_position - pos
		# Horizontal frame (the body axes roll with the aircraft and would feed back).
		var flat_fwd := Vector3(fwd.x, 0, fwd.z).normalized()
		var flat_right := flat_fwd.cross(Vector3.UP)
		var side := flat_right.dot(to_threat)
		if state != "defend" or absf(side) > 60.0:
			_break_side = signf(side) if absf(side) > 1.0 else _break_side
		var right := flat_right * _break_side
		fwd = flat_fwd
		var agl: float = pos.y - (world.ground_height(pos) if world and world.has_method("ground_height") else 0.0)
		aim = (fwd * 0.2 + right * 1.0 + Vector3.DOWN * (0.15 if agl > 1500.0 else 0.0)).normalized()
		state = "defend"
		p.throttle = 1.1
	elif target != null:
		var tpos := target.global_position
		var preset: Dictionary = aircraft.weapons.guns[0].preset if not aircraft.weapons.guns.is_empty() else Guns.get_preset("m2_50")
		var lead := Weapons.intercept(pos, aircraft.linear_velocity, tpos, target.linear_velocity, preset)
		var dist := pos.distance_to(tpos)
		var below := tpos.y - pos.y
		if aircraft.ias() < aircraft.instructor().corner_speed * 0.55 and below > 200.0 and dist > 900.0:
			state = "extend"
			var flat := Vector3(tpos.x - pos.x, 0, tpos.z - pos.z).normalized()
			aim = (flat + Vector3.DOWN * 0.08).normalized()
		else:
			state = "attack"
			var lead_dir := (lead - pos).normalized()
			# The lead direction swings round in a turning fight and the instructor lags it:
			# aim where it will be ~0.35 s from now (from the targets' motion, not ours).
			if _last_lead_dir != Vector3.ZERO and delta > 0.0:
				var axis := _last_lead_dir.cross(lead_dir)
				var rate := axis / delta
				_lead_rate = _lead_rate.lerp(rate, minf(1.0, delta * 6.0))
			_last_lead_dir = lead_dir
			var ahead := lead_dir
			var spin := _lead_rate * lerpf(0.15, 0.4, skill)
			if spin.length() > 1e-4 and dist < 1200.0:
				ahead = lead_dir.rotated(spin.normalized(), minf(spin.length(), 0.35))
			aim = ahead if dist < 1500.0 else (tpos - pos).normalized()
			if dist < 1500.0:
				aim = (aim + _noise * (1.0 - skill * 0.8)).normalized()
			# Fire when the stream passes within about a wingspan of the target.
			var miss := fwd.angle_to(lead_dir) * dist
			fire = dist < FIRE_RANGE and (miss < lerpf(5.0, 8.0, skill) or fwd.angle_to(lead_dir) < FIRE_CONE)
			# Don't overshoot slow: throttle back when closing fast at short range.
			var closing := (aircraft.linear_velocity - target.linear_velocity).dot((tpos - pos).normalized())
			if aircraft.ias() > 170.0:
				p.throttle = 0.6   # don't overspeed in a dive
			elif dist < 250.0 and closing > 40.0:
				p.throttle = 0.5
			elif dist > 500.0 and closing < 15.0 and aircraft.engine.temperature < 110.0:
				p.throttle = 1.1
	else:
		state = "patrol"
		var goal := _patrol_point()
		var to := goal - pos
		var climb := clampf((PATROL_ALT - pos.y) / 1500.0, -0.15, 0.25)
		# Underpowered types (bombers, attackers) would trade all their speed for height:
		# climb only as steeply as the margin above the stall allows.
		var spec := aircraft.spec
		var stall := sqrt(2.0 * spec.mass * 9.81 / (1.225 * spec.wing_area * spec.wing_cl_max))
		climb = minf(climb, clampf((aircraft.ias() - 1.35 * stall) / (0.8 * stall), -0.05, 0.25))
		aim = (Vector3(to.x, 0, to.z).normalized() + Vector3.UP * climb).normalized()

	aim = _bounds_guard(pos, aim)
	aim = _ground_guard(pos, aim)
	p.aim_dir = aim
	p.fire_primary = fire

func _update_noise(delta: float) -> void:
	_noise_timer -= delta
	if _noise_timer <= 0.0:
		_noise_timer = _rng.randf_range(0.6, 1.4)
		_noise_target = Vector3(_rng.randfn(0, 1), _rng.randfn(0, 1), _rng.randfn(0, 1)) * 0.02
	_noise = _noise.lerp(_noise_target, minf(1.0, delta * 2.0))

func _enemies() -> Array:
	var out := []
	for a in WorldQuery.in_world(aircraft, "aircraft"):
		if a != aircraft and a.team != aircraft.team and a.can_fight():
			out.append(a)
	return out

## Nearest enemy, preferring ones in front (an enemy dead ahead counts as ~half as far).
func _pick_target() -> Aircraft:
	var best: Aircraft = null
	var best_score := INF
	var fwd := -aircraft.global_basis.z
	for e: Aircraft in _enemies():
		var to := e.global_position - aircraft.global_position
		var score := to.length() * (1.5 - 0.5 * fwd.dot(to.normalized()))
		if score < best_score:
			best_score = score
			best = e
	return best

## An enemy behind us, close, pointing its nose at us.
func _threat() -> Aircraft:
	var fwd := -aircraft.global_basis.z
	for e: Aircraft in _enemies():
		var to_me := aircraft.global_position - e.global_position
		var d := to_me.length()
		if d > DEFEND_RANGE or d < 1.0:
			continue
		var behind := fwd.dot(-to_me / d) < -0.3
		var pointing := (-e.global_basis.z).angle_to(to_me / d) < deg_to_rad(15.0)
		if behind and pointing:
			return e
	return null

func _patrol_point() -> Vector3:
	if world is TerrainWorld:
		var enemy_field: Dictionary = world.airfield_for_team(1 - aircraft.team)
		var own_field: Dictionary = world.airfield_for_team(aircraft.team)
		return (own_field.center as Vector3).lerp(enemy_field.center, 0.55) + Vector3(0, PATROL_ALT, 0)
	return Vector3(0, PATROL_ALT, 0)

func _bounds_guard(pos: Vector3, aim: Vector3) -> Vector3:
	if not (world is TerrainWorld):
		return aim
	var b: Rect2 = world.bounds.grow(-1500.0)
	if b.has_point(Vector2(pos.x, pos.z)):
		return aim
	var home := Vector3(-pos.x, 0, -pos.z).normalized()
	return (Vector3(home.x, aim.y, home.z)).normalized()

## Keep the aim above the terrain: the lower and faster sinking, the more it pulls up.
func _ground_guard(pos: Vector3, aim: Vector3) -> Vector3:
	if world == null or not world.has_method("ground_height"):
		return aim
	var ground: float = world.ground_height(pos)
	var ahead := pos + Vector3(aircraft.linear_velocity.x, 0, aircraft.linear_velocity.z) * 4.0
	ground = maxf(ground, world.ground_height(ahead))
	var agl := pos.y - ground
	# Steepest dive it can still pull out of above MIN_AGL at ~4 g: height lost in a pull-out
	# from dive angle g at speed V is R(1 - cos g), R = V^2 / (3 g0).
	var floor_pitch: float
	# Height lost while rolling upright before the pull (~3 s at high speed, heavy ailerons).
	var spare := agl - MIN_AGL - maxf(0.0, -aircraft.linear_velocity.y) * 3.0
	if spare <= 0.0:
		floor_pitch = clampf(-spare / MIN_AGL, 0.0, 1.0) * deg_to_rad(25.0)
	else:
		var v := aircraft.linear_velocity.length()
		var radius := v * v / (9.81 * 3.0)
		floor_pitch = -acos(clampf(1.0 - 0.45 * spare / maxf(radius, 1.0), -1.0, 1.0))
		floor_pitch = maxf(floor_pitch, deg_to_rad(-75.0))
	var pitch := asin(clampf(aim.y, -1.0, 1.0))
	var v_dir := aircraft.linear_velocity.normalized()
	var path_pitch := asin(clampf(v_dir.y, -1.0, 1.0))
	var fwd := -aircraft.global_basis.z
	var along := Vector3(fwd.x, 0, fwd.z)
	if along.length() < 0.2:
		along = Vector3(v_dir.x, 0, v_dir.z)
	along = along.normalized()
	# The flight path itself is too steep for the height left: pull out straight ahead,
	# whatever the tactical aim wants (threshold on the path only - the aim itself is fixed).
	if path_pitch < floor_pitch:
		state = "recover"
		var p := maxf(floor_pitch, 0.0) + deg_to_rad(12.0)
		return (along * cos(p) + Vector3.UP * sin(p)).normalized()
	if pitch >= floor_pitch:
		return aim
	# The aim is below the floor: raise it, keeping its heading if it is roughly ahead.
	var flat := Vector3(aim.x, 0, aim.z)
	if flat.length() < 0.01 or flat.normalized().dot(along) < 0.5:
		flat = along
	flat = flat.normalized()
	return (flat * cos(floor_pitch) + Vector3.UP * sin(floor_pitch)).normalized()
