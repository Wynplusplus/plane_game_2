class_name LegacyInstructorAssist
extends FlightAssist
## Plane Game 2's own mouse-aim instructor (before the wt-mouse-aim port; switchable with N).
## A virtual pilot that flies the aircraft toward an aim direction.
##
## Built on the addon's FlightAssist target-direction autopilot (pitch/yaw/roll PIDs that
## point the nose at a world direction and roll into the turn) and its rate-tracking,
## G-limiter and dynamic-pressure scaling. This class adds what a mouse-aim instructor needs:
##  - per-axis manual override: any key/stick input takes that axis over, and the autopilot
##    fades back in after release (the addon leaves this as a TODO);
##  - ground avoidance: the aim is bent upward when the pull-out would not clear the ground;
##  - an angle-of-attack limiter that only eases the pull (pitch) instead of scaling all axes.
## Kept separate from the rest of the game so it can be replaced (see docs/legal.md).

@export var override_threshold: float = 0.05
## Seconds for the autopilot to take an axis back after the override is released.
@export var override_release_time: float = 0.5
## Body angle of attack (deg) where the pull starts to be reduced, and the band to zero.
@export var alpha_limit_deg: float = 13.0
@export var alpha_limit_band_deg: float = 3.0
## Pilot reaction time used for the ground-avoidance prediction, and the minimum clearance.
@export var ground_reaction_time: float = 0.8
@export var ground_clearance: float = 60.0
## Feed-forward of the aim's own rotation rate (1 = full), so a moving aim is tracked
## without lag, and the low-pass time constant that smooths per-frame mouse steps.
@export var aim_rate_feed_forward: float = 1.0
@export var aim_rate_filter_time: float = 0.06
@export var aim_rate_release_time: float = 0.015
## Upper bound for the gap between aim updates that still counts as a moving aim; the
## actual hold is ~1.6 measured frame intervals.
@export var aim_hold_time: float = 0.05
## Aim offsets (deg) below this are flown with yaw and pitch only, without banking.
@export var yaw_zone_deg: float = 6.0
## Smoothing (s) of the aim turn rate used for banking, and the aim rate (deg/s) below
## which the aim's motion is followed with yaw only.
@export var bank_filter_time: float = 0.5
@export var bank_rate_zone_dps: float = 1.5
## How quickly (s) that turn-rate bank is released once the aim slows or stops.
@export var bank_release_time: float = 0.1

## Set every tick by the aircraft.
var instructor_enabled: bool = false
## false: keys fly the aircraft; only rate assist and limits, no steering toward the aim.
var aim_active: bool = true
var _aim_was_active: bool = true
var sideslip: float = 0.0
var aim_direction: Vector3 = Vector3.FORWARD
var ground_height: float = 0.0

## Outputs for HUD/tests.
var avoiding_ground: float = 0.0
var override_weight: Vector3 = Vector3.ZERO
var aim_rate: Vector3 = Vector3.ZERO
## Integral (trim) part of the rate loop, in control-surface units.
var rate_trim: Vector3 = Vector3.ZERO
var _last_target: Vector3 = Vector3.ZERO
var _since_aim_change: float = 0.0
var _aim_interval: float = 1.0 / 60.0
var _raw_aim_rate_world: Vector3 = Vector3.ZERO
var _aim_rate_slow: Vector3 = Vector3.ZERO
var _yaw_integral: float = 0.0
var _slip_slow: float = 0.0
var _sustained: float = 0.0
var _last_off: float = -1.0
var _closing_rate: float = 0.0
## Last steering-law internals, for diagnostics.
var debug := {}
var _ff_pitch: float = 0.0

func update(delta: float) -> void:
	enable_flight_assist = instructor_enabled
	enable_target_direction = instructor_enabled and aim_active
	# Steering resumes after key flying: the aim has been reset to the nose, so start the
	# aim-rate measurement and the steering terms fresh (no feed-forward spike from the jump).
	if aim_active and not _aim_was_active:
		_reset_steering()
	_aim_was_active = aim_active
	enable_aoa_limiter = false
	if instructor_enabled:
		direction_target = _ground_safe_direction(aim_direction.normalized())
	super.update(delta)

func _reset_steering() -> void:
	_last_target = Vector3.ZERO
	_since_aim_change = 0.0
	_raw_aim_rate_world = Vector3.ZERO
	aim_rate = Vector3.ZERO
	_aim_rate_slow = Vector3.ZERO
	_yaw_integral = 0.0
	_last_off = -1.0
	_closing_rate = 0.0
	override_weight = Vector3.ZERO
	for pid: aero_PID in [direction_pitch_pid, direction_yaw_pid, direction_roll_pid]:
		pid._integral_error = 0.0
		pid._last_error = 0.0

func _init() -> void:
	# Outer loop: angle error (rad) -> rate demand (fraction of max_angular_rates).
	# Roll error is an angle here, not the addon's lateral acceleration.
	direction_roll_pid = aero_PID.new(2.0, 0.0, 0.35)
	direction_pitch_pid = aero_PID.new(4.5, 0.0, 0.05)
	direction_yaw_pid = aero_PID.new(10.0, 0.0, 0.0)
	# Inner loop: body-rate error (rad/s) -> control surface command, see flight_assist().

## Inner rate loop (see flight_assist): proportional gains per axis (pitch, yaw, roll),
## trim integration rates, the rate-error window (rad/s) inside which trim integrates,
## and the trim authority.
const RATE_P := Vector3(1.4, 2.0, 0.3)
const RATE_I := Vector3(15.0, 2.0, 0.3)
const TRIM_WINDOW := Vector3(0.25, 0.2, 0.3)
const TRIM_LIMIT := 0.6
const RUDDER_TRIM_BLEED := 0.3
const YAW_ANGLE_I := 15.0
const PITCH_RATE_DAMPING := 0.3
## Elevator per rad/s of pitch rate at the tuning speed (manoeuvre feed-forward).
const ELEVATOR_PER_RATE := 0.0
## Smoothing (s) of that feed-forward, so a stopping aim ramps the pull out instead of
## stepping it (a step slams the elevator and the nose swings past and dips back).
const ELEVATOR_FF_TIME := 0.05
## Max sideways acceleration (m/s^2, ~6 deg of bank) used to bring the flight path round.
const PATH_BANK_ACCEL := 1.0
## Gain (1/s) of the acceleration that swings the nose onto the aim (bank-to-turn).
const SWING_GAIN := 1.4
## Cap (in g) of that acceleration in the bank calculation: lower keeps gravity in the
## picture, so the aircraft does not lie at 90+ deg of bank when the aim is only slightly
## off level (and then has to roll out at the end, losing the nose). The pull itself is not
## limited by this - the pitch loop flies the full G.
const SWING_CAP_G := 6.5
## How much the pull is eased (0..1) while a big roll is in progress.
const ROLL_PRIORITY := 0.6
## Look-ahead (s) on the closing rate when sizing the bank (time to roll out).
const ROLL_LEAD := 0.3

## Body-frame rotation rate of the aim direction itself, low-pass filtered.
## Mouse input moves the aim once per rendered frame, not every physics tick, so the rate is
## measured between actual aim changes; the aim counts as stopped only when no change has
## arrived for longer than a frame (aim_hold_time).
func _update_aim_rate(target_world: Vector3, delta: float) -> void:
	_since_aim_change += delta
	if _last_target == Vector3.ZERO:
		_last_target = target_world
		return
	var angle := _last_target.angle_to(target_world)
	if angle > 1e-7:
		# Typical time between aim updates (= frame time), so a stop is noticed after ~1.5
		# frames whatever the frame rate.
		_aim_interval = lerpf(_aim_interval, maxf(_since_aim_change, delta), 0.2)
		var axis := _last_target.cross(target_world)
		if axis.length() > 1e-12:
			_raw_aim_rate_world = axis.normalized() * minf(angle / maxf(_since_aim_change, delta), 3.0)
		_last_target = target_world
		_since_aim_change = 0.0
	elif _since_aim_change > clampf(_aim_interval * 1.6, delta * 1.5, aim_hold_time):
		_raw_aim_rate_world = Vector3.ZERO
	var raw := _raw_aim_rate_world * global_transform.basis
	var tau := aim_rate_filter_time if raw.length() >= aim_rate.length() * 0.5 else aim_rate_release_time
	aim_rate = aim_rate.lerp(raw, minf(1.0, delta / tau))

## Steering law. Replaces the addon's target_direction(), which steers pitch/yaw by the nose
## but rolls by the velocity vector; when those disagree it settles banked and slipping a
## few degrees off the aim. Here everything is referenced to the nose:
##  - pitch: angle to the aim in the aircraft's vertical plane;
##  - roll: turns the lift vector toward the acceleration needed to swing the nose onto
##    the aim (plus gravity compensation), so wings level once the nose is on target;
##  - yaw: only for fine corrections when the aim is within a few degrees of the nose.
func _autopilot(delta: float) -> Vector3:
	var basis := global_transform.basis
	_update_aim_rate(direction_target.normalized(), delta)
	var target := direction_target.normalized() * basis
	var off_angle := target.angle_to(Vector3.FORWARD)
	var pitch_error := atan2(target.y, -target.z)
	# Small offsets are corrected with yaw (rudder) and pitch; banking for them makes the
	# aircraft rock with every small mouse movement. Bank-to-turn takes over for larger ones.
	var yaw_error := atan2(-target.x, -target.z) * (1.0 - smoothstep(deg_to_rad(yaw_zone_deg), deg_to_rad(yaw_zone_deg * 3.0), off_angle))
	if disable_yaw_on_immelmann and absf(pitch_error) >= PI * 0.5:
		yaw_error = 0.0
	var speed := maxf(linear_velocity.length(), 1.0)
	# Acceleration that swings the nose onto the aim: its sideways part only beyond the yaw
	# zone. Plus the turn acceleration the aim's own motion asks for (aim_rate x velocity),
	# smoothed more than the rate feed-forward so per-frame mouse steps don't twitch the
	# wings; without it the bank in a steady turn could only come from a steady lag.
	# Capped at what the airframe can pull: beyond that a larger swing term only drowns out
	# gravity, so a steep bank is held until the last degrees and the roll-out comes too
	# late (recorded: 100 deg of bank, nose dropped 5 deg below the aim).
	# Lead: the roll-out takes time, so size the swing on the offset that will remain after
	# ~ROLL_LEAD seconds at the current closing rate. Without it a steep bank is held until
	# the last degrees and the nose, still swinging, overshoots past the aim (recorded at
	# ~95 deg of bank: 3 deg below the aim).
	var closing := 0.0
	if delta > 0.0 and _last_off >= 0.0:
		closing = (_last_off - off_angle) / delta
	_last_off = off_angle
	_closing_rate = lerpf(_closing_rate, closing, minf(1.0, delta / 0.1))
	# Only matters when there is a big roll-out ahead (steep bank); elsewhere it would just
	# slow the closing on the aim.
	var up_lead := Vector3.UP * basis
	var lead := ROLL_LEAD * smoothstep(deg_to_rad(30.0), deg_to_rad(70.0), absf(atan2(-up_lead.x, up_lead.y)))
	var predicted_off := maxf(off_angle - maxf(_closing_rate, 0.0) * lead, 0.0)
	var lead_scale := predicted_off / maxf(off_angle, 1e-4)
	var swing := (target - Vector3.FORWARD) * speed * SWING_GAIN * lead_scale
	swing = swing.limit_length(SWING_CAP_G * 9.81)
	swing.x *= smoothstep(deg_to_rad(yaw_zone_deg * 0.6), deg_to_rad(yaw_zone_deg * 2.0), off_angle)
	# Slowly filtered and with a dead zone, so it only answers sustained aim movement:
	# flicks and hand tremor stay with yaw/pitch.
	# Asymmetric: slow to build up (rejects tremor and single flicks), quick to drop when
	# the aim stops, so the aircraft does not keep turning past it.
	var rising := aim_rate.length() > _aim_rate_slow.length()
	var tau := bank_filter_time if rising else bank_release_time
	_aim_rate_slow = _aim_rate_slow.lerp(aim_rate, minf(1.0, delta / tau))
	var sustained := smoothstep(deg_to_rad(bank_rate_zone_dps), deg_to_rad(bank_rate_zone_dps * 3.0), _aim_rate_slow.length())
	_sustained = sustained
	var turn_accel := _aim_rate_slow.cross(linear_velocity * basis) * aim_rate_feed_forward * sustained
	# When the nose is on the aim but the flight path is not (a large sideslip held on the
	# rudder, e.g. after a reversal), bank toward the aim relative to the flight path so the
	# path comes round and the rudder can centre. Sideslip is a smooth physical state, so
	# this does not react to mouse jitter.
	# Gentle: filtered slip, a threshold above what flicks produce, and a capped bank.
	var path_dir := linear_velocity.normalized() * basis
	_slip_slow = lerpf(_slip_slow, sideslip, minf(1.0, delta / 0.8))
	var slip_weight := smoothstep(deg_to_rad(1.0), deg_to_rad(4.0), absf(_slip_slow))
	var path_turn := Vector3(clampf((target - path_dir).x * speed * 1.5, -PATH_BANK_ACCEL, PATH_BANK_ACCEL) * slip_weight, 0.0, 0.0)
	var wanted := swing + Vector3.UP * 9.81 * basis + turn_accel + path_turn
	var bank_error := 0.0
	if Vector2(wanted.x, wanted.y).length() > 0.5:
		bank_error = atan2(-wanted.x, wanted.y)
	# Small aim offsets straight below: don't roll inverted for them, just push.
	if wanted.y < 0.0 and off_angle < deg_to_rad(20.0):
		bank_error = atan2(-wanted.x, -wanted.y)
	# Close to the aim and not turning: wings level, so rudder moves the nose purely sideways
	# on screen and elevator purely up/down. (Corrections made while still banked move the
	# nose diagonally - with a bank, "sideways" for the rudder is partly "down" on screen.)
	# Bank-to-turn only for big offsets, a sustained aim turn, or a persistent sideslip.
	var up_body := Vector3.UP * basis
	# Not in steep climbs/dives: rolling round a nose pointing nearly straight up or down
	# does nothing for the aim and only disturbs it (recorded: 70 deg dive, slow roll from
	# inverted, nose drifted 1.4 deg below the aim).
	var nose_pitch := absf(asin(clampf((-basis.z).y, -1.0, 1.0)))
	var level_error := atan2(-up_body.x, up_body.y) * (1.0 - smoothstep(deg_to_rad(45.0), deg_to_rad(65.0), nose_pitch))
	var bank_weight := maxf(smoothstep(deg_to_rad(yaw_zone_deg * 0.6), deg_to_rad(yaw_zone_deg * 2.0), off_angle), maxf(sustained, slip_weight))
	var roll_error := lerpf(level_error, bank_error, bank_weight)
	# The airframe answers more slowly at low speed: soften the pitch loop there.
	debug = {"off": rad_to_deg(off_angle), "pitch_err": rad_to_deg(pitch_error), "yaw_err": rad_to_deg(yaw_error), "roll_err": rad_to_deg(roll_error), "bank_err": rad_to_deg(bank_error), "level_err": rad_to_deg(level_error), "bank_w": bank_weight, "sustained": sustained, "slip_w": slip_weight}
	# Roll first, then pull: near the stall the down-going aileron stalls its wing section and
	# the roll reverses (recorded: full aileron, aircraft kept rolling the other way while the
	# nose dropped). When a big roll is needed, ease the pull to keep the ailerons working.
	var unload := 1.0 - ROLL_PRIORITY * smoothstep(deg_to_rad(15.0), deg_to_rad(45.0), absf(roll_error))
	direction_pitch_pid.update(delta, pitch_error * clampf(air_speed / tuned_airspeed, 0.6, 1.0) * unload)
	direction_yaw_pid.update(delta, yaw_error)
	# Small integral on the yaw angle so the nose ends exactly on the aim (proportional yaw
	# alone leaves a droop against the airframe's weathervane stability). Only integrates
	# while the aim is settled and the error small, so turns and flicks cannot wind it up.
	if _aim_rate_slow.length() < deg_to_rad(bank_rate_zone_dps) and absf(yaw_error) < deg_to_rad(1.5):
		_yaw_integral = clampf(_yaw_integral + yaw_error * delta, -0.02, 0.02)
	else:
		_yaw_integral *= exp(-delta / 0.3)
	direction_roll_pid.update(delta, roll_error)
	var ff := Vector3(aim_rate.x / max_angular_rates.x, aim_rate.y / max_angular_rates.y, 0.0) * aim_rate_feed_forward
	var yaw_i := Vector3(0.0, YAW_ANGLE_I * _yaw_integral, 0.0)
	# Brake anticipation on pitch: zero while the nose turns with the aim; when the aim
	# stops, the nose's remaining pitch rate asks for an early slow-down, so it does not
	# swing past the aim.
	ff.x += PITCH_RATE_DAMPING * (aim_rate.x - local_angular_velocity.x) / max_angular_rates.x
	return (Vector3(direction_pitch_pid.output, direction_yaw_pid.output, direction_roll_pid.output) + ff + yaw_i).clamp(-Vector3.ONE, Vector3.ONE)

func target_direction(delta: float) -> void:
	if not enable_target_direction:
		return
	var manual := control_input
	var auto := _autopilot(delta)
	for i in 3:
		if absf(manual[i]) > override_threshold:
			override_weight[i] = 1.0
		else:
			override_weight[i] = move_toward(override_weight[i], 0.0, delta / override_release_time)
	if override_weight.x > 0.5:
		direction_pitch_pid._integral_error = 0.0
	if override_weight.y > 0.5:
		direction_yaw_pid._integral_error = 0.0
	if override_weight.z > 0.5:
		direction_roll_pid._integral_error = 0.0
	control_input = Vector3(
		lerpf(auto.x, manual.x, override_weight.x),
		lerpf(auto.y, manual.y, override_weight.y),
		lerpf(auto.z, manual.z, override_weight.z)).clamp(-Vector3.ONE, Vector3.ONE)

## Rate loop. Replaces the addon's flight_assist(): there the G limiter rescales the whole
## pitch-rate range (at low speed max rate 1.3 -> ~0.6 rad/s), which silently halves every
## pitch demand. Here the G limit only caps the demand. Also an AoA limiter that eases the
## pull only, instead of scaling all axes.
func flight_assist(delta: float) -> void:
	var demand := control_input * max_angular_rates
	if enable_g_limiter and air_speed > 1.0:
		var zero_effort_g := global_transform.basis.y.dot(Vector3.DOWN)
		var pos_rate := maxf(0.0, (g_limit + zero_effort_g) * 9.81 / air_speed)
		var neg_rate := maxf(0.0, (negative_g_limit - zero_effort_g) * 9.81 / air_speed)
		demand.x = clampf(demand.x, -neg_rate, pos_rate)
	# Coordinated yaw rate: with no sideslip the nose yaws with the flight path, which gravity
	# curves sideways in a bank (r = g * up_body.x / V). Holding body yaw rate at zero instead
	# pinned full top rudder in steep banks, and the sideslip that made then fought the
	# roll-out (recorded: 100 deg of bank, roll-out at 0.3 rad/s, nose dropped 5 deg).
	var up_body := Vector3.UP * global_transform.basis
	# Only in steep banks and while the aim is not turning: when the aim turns, its rate
	# feed-forward already carries the turn's yaw rate and adding this double-counts it.
	var steep_bank := smoothstep(deg_to_rad(35.0), deg_to_rad(65.0), absf(atan2(-up_body.x, up_body.y)))
	demand.y += 9.81 * up_body.x / maxf(air_speed, 30.0) * steep_bank * (1.0 - _sustained)
	# Roll about the flight path, not the fuselage: at angle of attack a body-axis roll turns
	# AoA into sideslip (recorded: 13 deg of slip after a fast roll-out, held on full
	# rudder). The matching yaw rate is roll rate * tan(AoA).
	# Only for real rolls: small aileron kicks during fine aim don't build slip worth chasing.
	demand.y += demand.z * tan(clampf(angle_of_attack, -0.4, 0.4)) * smoothstep(0.5, 1.5, absf(demand.z))
	angular_rate_error = demand - local_angular_velocity
	# Proportional part scaled with dynamic pressure; the trim (integral) part is in surface
	# units and only integrates near the demanded rate and when not saturated, so it can
	# hold large trim offsets (high speed) without winding up during manoeuvres.
	var adjust := 1.0
	if enable_control_adjustment:
		adjust = FlightAssist.get_control_adjustment_factor(air_speed, air_density, tuned_airspeed, tuned_density, min_accounted_airspeed, min_accounted_air_density)
	var proportional := Vector3(RATE_P.x * angular_rate_error.x, RATE_P.y * angular_rate_error.y, RATE_P.z * angular_rate_error.z) * adjust
	# Manoeuvre feed-forward: the elevator a pitch rate needs (~ rate / V). Without it the
	# trim term takes over the steady pull and, frozen once the pull ends, keeps the elevator
	# back so the nose swings past the aim.
	var speed_ratio := clampf(air_speed / tuned_airspeed, 0.5, 2.0)
	# Driven by the aim's own pitch rate (the reference), not by the feedback demand: it
	# carries a steady pull without adding loop gain, and drops out as soon as the aim stops.
	_ff_pitch = lerpf(_ff_pitch, local_angular_velocity.x, minf(1.0, delta / ELEVATOR_FF_TIME))
	var manoeuvre := Vector3(ELEVATOR_PER_RATE * _ff_pitch * adjust * speed_ratio, 0.0, 0.0)
	control_command = (proportional + manoeuvre + rate_trim).clamp(-Vector3.ONE, Vector3.ONE)
	# Rudder trim built up in a turn is not needed once the aim stops moving (straight flight
	# needs none); bleed it off so it does not hold the nose past the aim afterwards.
	if _aim_rate_slow.length() < deg_to_rad(bank_rate_zone_dps):
		rate_trim.y *= exp(-delta / RUDDER_TRIM_BLEED)
	for axis in 3:
		var near := absf(angular_rate_error[axis]) < TRIM_WINDOW[axis]
		var saturated := absf(control_command[axis]) > 0.98
		if near and not saturated:
			rate_trim[axis] = clampf(rate_trim[axis] + RATE_I[axis] * angular_rate_error[axis] * delta, -TRIM_LIMIT, TRIM_LIMIT)
	var alpha_deg := rad_to_deg(angle_of_attack)
	if control_command.x > 0.0 and alpha_deg > alpha_limit_deg:
		control_command.x *= clampf(1.0 - (alpha_deg - alpha_limit_deg) / alpha_limit_band_deg, 0.0, 1.0)

## Altitude lost while pulling out of the current dive at the G limit, plus margins.
func pull_out_height(velocity: Vector3) -> float:
	var speed := velocity.length()
	if speed < 1.0:
		return ground_clearance
	var dive := asin(clampf(-velocity.y / speed, -1.0, 1.0))
	if dive <= 0.0:
		return ground_clearance
	var load := maxf(g_limit * 0.8, 2.0)
	var radius := speed * speed / (9.81 * (load - 1.0))
	return radius * (1.0 - cos(dive)) + speed * sin(dive) * ground_reaction_time + ground_clearance

func _ground_safe_direction(aim: Vector3) -> Vector3:
	var height := altitude - ground_height
	var needed := pull_out_height(linear_velocity)
	avoiding_ground = clampf((needed * 1.5 - height) / (needed * 0.5), 0.0, 1.0)
	if avoiding_ground <= 0.0:
		return aim
	var horizontal := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	if horizontal.length() < 1.0:
		horizontal = Vector3(aim.x, 0.0, aim.z)
	if horizontal.length() < 0.01:
		horizontal = Vector3.FORWARD
	var climb := deg_to_rad(10.0)
	var safe := horizontal.normalized() * cos(climb) + Vector3.UP * sin(climb)
	if aim.y >= safe.y:
		return aim
	return aim.slerp(safe, avoiding_ground).normalized()
