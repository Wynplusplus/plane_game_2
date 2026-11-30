class_name InstructorAssist
extends FlightAssist
## Mouse-aim instructor: flies the nose onto a world-locked aim direction.
##
## The steering law is a port of the "EvolvedLegacy" chase law from wt-mouse-aim by Cosmin
## Istrate (https://github.com/cosistra/wt-mouse-aim, MIT, ChaseController.cs v0.68):
## roll the lift vector onto the target, then pull ("roll-then-pull"); a speed-aware bank
## target atan(omega*V/g) with an anticipatory heading-rate lead (brake-only, floored); a
## coordinating pull sized off the commanded bank; a fine-capture gain boost and leaky
## integrator so the nose lands on the marker; a sub-degree fine-settle micro-bank; AoA
## ceiling gates with a predictive lead, an AoA-utilisation demand schedule and a recovery
## bias; a measured yaw-weakness and pitch-effectiveness estimate; output slew limiting.
## Helicopter / VTOL / canard paths of the original are not ported (no such airframes here).
##
## The original writes stick values that Nuclear Option's fly-by-wire reads as commanded
## body rates. Here the same role is played by this class's rate loop (flight_assist(): G
## limit, AoA limiter, dynamic-pressure scaling, conditional-integration trim), so the
## ported law's outputs are its rate demands. The "probes" of the game FBW (g limit, alpha
## limit, corner speed) come from the AircraftSpec instead.
##
## Conventions inside the law follow the original (Unity): local = (right, up, forward)
## components of the aim; stick pitch nose-up NEGATIVE, roll right POSITIVE, yaw right
## POSITIVE. They are converted to this project's conventions (+pitch nose up, +roll roll
## left, +yaw nose left) only where the commands leave the law.

# ---- Tuning (defaults of the original's Cfg.cs; vars so tools/tests can try values) ------
var SENS := 4.5                  # PitchYawSensitivity (original 3.0; retuned for this project's aircraft)
var DAMP := 0.25                 # ChaseDamping
var FINE_ANGLE := 6.0            # deg
var ALIGN_ANGLE := 25.0          # deg
var FINE_GAIN_BOOST := 2.5
var FINE_BANK_DEADZONE := 2.5    # deg
var YAW_ASSIST_RESPONSE := 0.8   # s
var YAW_ASSIST_STRENGTH := 0.7
var ASSIST_TURN_RATE_GAIN := 1.8  # original 0.9; retuned (slower prop fighters)
var BANK_SPEED_FLOOR := 50.0     # m/s
var MAX_BANK_ANGLE := 72.0       # deg
var PITCH_BRAKE := 0.35
var FINE_INTEGRAL_GAIN := 0.8
var FINE_INTEGRAL_CAP := 0.12
var FINE_INTEGRAL_LEAK := 0.5
var ROLL_PITCH_COORDINATION := 0.9
var BANK_SLEW_RATE := 60.0       # deg/s
var COORD_PULL_RELEASE_ANGLE := 2.0
var COORD_PULL_GAIN := 0.8
var COORD_PULL_CAP := 0.85
var PITCH_GAIN := 1.0
var TURN_YAW_SCALE := 0.35
var YAW_WEAK_FADE := 1.0
var YAW_GAIN := 1.0
## Multiplies the rudder command (the player's "stronger rudder" setting; 1 = as tuned).
var yaw_gain_scale := 1.0
## Player's "instructor response": scales how firmly and quickly the nose is flown to the aim
## (pitch/yaw/roll gains, bank and output slew). 1 = the tuned law.
var response_scale := 1.0
## "chase" (the hand-tuned law) or "neural" (NeuralLaw, a trained network).
var law_mode := "chase"
var neural: NeuralLaw

var EVOLVED_ALIGN_HOLD_DEG := 5.0
var ROLL_RATE_SMOOTHING := 0.06  # s
var ROLL_DAMPING := 0.1
var ROLL_GAIN := 1.0
var TURN_LEAD_TIME := 0.65       # s
var OUTPUT_SLEW := 6.0           # stick units / s
var MANUAL_RETURN_TIME := 0.25   # s, chase eases back in after manual flying
var P_EFF_REV_THRESH := 0.15

## Body angle of attack (deg) where this class's own pull limiter starts easing off (the
## FBW-level protection); the ported law's AoA ceiling sits around it (see _aoa_limit()).
@export var alpha_limit_deg: float = 13.0
@export var alpha_limit_band_deg: float = 3.0
## Pilot reaction time used for the ground-avoidance prediction, and the minimum clearance.
@export var ground_reaction_time: float = 0.8
@export var ground_clearance: float = 60.0
## Speed (m/s) treated as the airframe's corner speed by the ported FBW probe.
@export var corner_speed: float = 120.0

## Set every tick by the aircraft.
var instructor_enabled: bool = false
## false while the pilot flies on the keys: the law stands down (manual handoff).
var aim_active: bool = true
var aim_direction: Vector3 = Vector3.FORWARD
var ground_height: float = 0.0
var sideslip: float = 0.0

## Outputs for the HUD / tests / tools.
var avoiding_ground: float = 0.0
var rate_trim: Vector3 = Vector3.ZERO
var debug := {}

# ---- Law state (names follow the original) -------------------------------------------------
var _prev_fwd := Vector3.ZERO
var _prev_up := Vector3.ZERO
var _prev_fwd_valid := false
var _prev_aim := Vector3.ZERO
var _prev_aim_valid := false
var _aim_rate_filt := 0.0
var _settle_ok := false
var _heading_rate_filt := 0.0
var _close_rate_filt := 0.0
var _prev_az_err := 0.0
var _prev_az_err_valid := false
var _yaw_weak := 0.0
var _i_pitch := 0.0
var _i_yaw := 0.0
var _pitch_eff := 1.0
var _aoa_prev := 0.0
var _aoa_rate_filt := 0.0
var _alpha_sched_filt := 1.0
var _t_bank_slewed := 0.0
var _e_align_slew := 0.0
var _roll_rate_filt := 0.0
var _out := Vector3.ZERO           # x pitch, y yaw, z roll - original convention
var _engage := 1.0                 # 0 right after manual flying, eases to 1
## Per-axis override (x pitch, y yaw, z roll): 0 while that axis is on the keys, easing back
## to 1 after release; the other axes stay with the chase law and the aim is kept.
var _axis_engage := Vector3.ONE
const OVERRIDE_DEADZONE := 0.02
var _aim_was_active := true
var _last_pitch_demand := 0.0      # rad/s, the rate loop's pitch demand last tick (for _pitch_eff)

func update(delta: float) -> void:
	enable_flight_assist = instructor_enabled
	enable_target_direction = false
	enable_aoa_limiter = false
	if not instructor_enabled:
		super.update(delta)
		return
	if aim_active:
		if not _aim_was_active:
			_reset_law()
			_engage = 0.0
		_engage = move_toward(_engage, 1.0, delta / MANUAL_RETURN_TIME)
		var safe_aim := _ground_safe_direction(aim_direction.normalized())
		var stick := _chase(safe_aim, delta)
		# Original convention -> this project: +pitch nose up, +roll left, +yaw nose left.
		var chase := Vector3(-stick.x, -stick.y, -stick.z)
		if law_mode == "neural" and _neural_ready():
			chase = neural.step(self, safe_aim, delta, chase)
		# Manual keys (neutral on release) blend out as the chase eases back in.
		# Keys override their own axis while the aim stays active (and the integrators of an
		# overridden axis don't wind up against the pilot).
		var manual := control_input
		for a in 3:
			if absf(manual[a]) > OVERRIDE_DEADZONE:
				_axis_engage[a] = 0.0
				if a == 0:
					_i_pitch = 0.0
				elif a == 1:
					_i_yaw = 0.0
			else:
				_axis_engage[a] = move_toward(_axis_engage[a], 1.0, delta / MANUAL_RETURN_TIME)
		var w := _axis_engage * _engage
		control_input = Vector3(lerpf(manual.x, chase.x, w.x), lerpf(manual.y, chase.y, w.y), lerpf(manual.z, chase.z, w.z))
	_aim_was_active = aim_active
	flight_assist(delta)

func _neural_ready() -> bool:
	if neural == null:
		neural = NeuralLaw.new()
	return neural.ready()

func _reset_law() -> void:
	if neural != null:
		neural.reset()
	_prev_fwd_valid = false
	_prev_aim_valid = false
	_prev_az_err_valid = false
	_aim_rate_filt = 0.0
	_heading_rate_filt = 0.0
	_close_rate_filt = 0.0
	_i_pitch = 0.0
	_i_yaw = 0.0
	_t_bank_slewed = 0.0
	_e_align_slew = 0.0
	_out = Vector3.ZERO

func _aoa_limit() -> float:
	# The original reads the game's alphaLimiter; here the limiter of this rate loop.
	return alpha_limit_deg + alpha_limit_band_deg * 0.5

static func _signed_heading_deg(from: Vector3, to: Vector3) -> float:
	# Signed angle in the horizontal plane, + = `to` is right of `from`.
	var c := from.cross(to)
	return -rad_to_deg(atan2(c.y, from.dot(to)))

## One tick of the chase law. Returns (pitch, yaw, roll) sticks in the ORIGINAL convention.
func _chase(aim_dir: Vector3, dt: float) -> Vector3:
	var b := global_transform.basis
	var fwd := -b.z
	var up := b.y
	var right := b.x
	var local := Vector3(aim_dir.dot(right), aim_dir.dot(up), aim_dir.dot(fwd))
	var off := rad_to_deg(fwd.angle_to(aim_dir))

	# Nose rates from the change of the body axes (plane's own motion, never the mouse).
	var pitch_rate := 0.0
	var yaw_rate := 0.0
	var roll_rate := 0.0
	var prev_fwd_hdg := _prev_fwd
	var had_prev := _prev_fwd_valid
	if _prev_fwd_valid and dt > 1e-5:
		var nose_rate := (fwd - _prev_fwd) / dt
		pitch_rate = nose_rate.dot(up)
		yaw_rate = nose_rate.dot(right)
		roll_rate = ((up - _prev_up) / dt).dot(right)
	_prev_fwd = fwd
	_prev_up = up
	_prev_fwd_valid = true

	# B2 marker-stationary gate.
	if _prev_aim_valid and dt > 1e-5:
		var aim_rate := rad_to_deg(_prev_aim.angle_to(aim_dir)) / dt
		_aim_rate_filt += (dt / (0.15 + dt)) * (aim_rate - _aim_rate_filt)
	_prev_aim = aim_dir
	_prev_aim_valid = true
	_settle_ok = _aim_rate_filt < 3.0

	var fine_blend := clampf(1.0 - off / maxf(1.0, FINE_ANGLE), 0.0, 1.0)
	var phi := rad_to_deg(atan2(local.x, local.y))
	var lateral := sqrt(local.x * local.x + local.y * local.y)
	var align_frac := local.y / lateral if lateral > 1e-4 else 1.0
	var big_turn := clampf((off - FINE_ANGLE) / maxf(1.0, ALIGN_ANGLE - FINE_ANGLE), 0.0, 1.0)

	# World-frame azimuth error (+ = marker right of the nose heading), heading deprojection.
	var aim_hw := Vector3(aim_dir.x, 0.0, aim_dir.z)
	var nose_hw := Vector3(fwd.x, 0.0, fwd.z)
	var az_err := 0.0
	if aim_hw.length_squared() > 1e-6 and nose_hw.length_squared() > 1e-6:
		az_err = _signed_heading_deg(nose_hw, aim_hw)
	var hdg_conf := nose_hw.length()

	# Nose heading rate (deg/s), low-passed.
	if had_prev and dt > 1e-5:
		var prev_nose_hw := Vector3(prev_fwd_hdg.x, 0.0, prev_fwd_hdg.z)
		if prev_nose_hw.length_squared() > 1e-6 and nose_hw.length_squared() > 1e-6:
			var raw_hr := _signed_heading_deg(prev_nose_hw, nose_hw) / dt
			_heading_rate_filt += (dt / (0.35 + dt)) * (raw_hr - _heading_rate_filt)

	# Measured yaw weakness: is the rudder actually closing the heading?
	var close_raw := (absf(_prev_az_err) - absf(az_err)) / maxf(dt, 1e-4) if _prev_az_err_valid else 0.0
	_close_rate_filt += (dt / (0.2 + dt)) * (close_raw - _close_rate_filt)
	var weak_inst := 0.0
	if absf(az_err) > 1.5:
		weak_inst = 1.0 - clampf(_close_rate_filt / 6.0, 0.0, 1.0)
	var w_tau := YAW_ASSIST_RESPONSE if weak_inst > _yaw_weak else YAW_ASSIST_RESPONSE * 4.0
	_yaw_weak = clampf(_yaw_weak + (dt / (w_tau + dt)) * (weak_inst - _yaw_weak), 0.0, 1.0)
	_prev_az_err = az_err
	_prev_az_err_valid = true
	var assist := _yaw_weak * (1.0 - big_turn) * YAW_ASSIST_STRENGTH

	var v_mag := linear_velocity.length()

	# Live AoA (deg, + = nose above the flight path).
	var aoa_now := rad_to_deg(angle_of_attack)

	# FBW probe: achievable pitch rate and low-q schedule (corner speed, g limit from the spec).
	var q_ratio := v_mag * v_mag * air_density / (corner_speed * corner_speed * 1.225)
	var omega_max := g_limit * 9.81 / maxf(v_mag, 0.75 * corner_speed)
	if q_ratio < 1.0:
		omega_max *= clampf(q_ratio, 0.3, 1.0)
	var q_sched := clampf(q_ratio, 0.3, 1.0)

	# Measured pitch effectiveness: achieved / commanded pitch rate of the rate loop (signed).
	var p_eff_inst := _pitch_eff
	if absf(_last_pitch_demand) > 0.05:
		p_eff_inst = clampf(local_angular_velocity.x / _last_pitch_demand, 0.0, 1.0)
	else:
		p_eff_inst = maxf(_pitch_eff, P_EFF_REV_THRESH)
	var p_tau := 0.10 if p_eff_inst < _pitch_eff else 1.0
	_pitch_eff = clampf(_pitch_eff + (dt / (p_tau + dt)) * (p_eff_inst - _pitch_eff), 0.0, 1.0)

	# AoA ceiling gates, utilisation schedule, recovery bias.
	var lim := _aoa_limit()
	var aoa_margin := minf(4.0, 0.15 * lim)
	var aoa_fade := maxf(4.0, minf(6.0, 0.25 * lim))
	var aoa_ceil := lim - aoa_margin
	var aoa_rate := (aoa_now - _aoa_prev) / dt if dt > 1e-4 else 0.0
	_aoa_prev = aoa_now
	_aoa_rate_filt += (dt / (0.15 + dt)) * (aoa_rate - _aoa_rate_filt)
	var aoa_pred_up := aoa_now + maxf(0.0, _aoa_rate_filt) * 0.30
	var aoa_pred_dn := aoa_now + minf(0.0, _aoa_rate_filt) * 0.30
	var aoa_gate_up := clampf((aoa_ceil - aoa_pred_up) / aoa_fade, 0.0, 1.0)
	var aoa_gate_dn := clampf((aoa_ceil + aoa_pred_dn) / aoa_fade, 0.0, 1.0)
	var aoa_util := maxf(aoa_pred_up, -aoa_pred_dn) / maxf(1.0, aoa_ceil)
	var sched_raw := lerpf(1.0, 0.3, clampf((aoa_util - 0.6) / 0.4, 0.0, 1.0))
	var sched_tau := 0.05 if sched_raw < _alpha_sched_filt else 1.0
	_alpha_sched_filt += (dt / (sched_tau + dt)) * (sched_raw - _alpha_sched_filt)
	q_sched = minf(q_sched, _alpha_sched_filt)
	var aoa_pred_sym := aoa_now + _aoa_rate_filt * 0.30
	var aoa_recover := (maxf(0.0, aoa_pred_sym - aoa_ceil) - maxf(0.0, -aoa_pred_sym - aoa_ceil)) / aoa_fade
	omega_max *= maxf(0.3, aoa_gate_up)

	var fine_gain := 1.0 + FINE_GAIN_BOOST * fine_blend * _alpha_sched_filt

	# Anticipatory lead: brake-only, proportionally floored, deprojected; settle-exit ramp.
	var az_err_pred := az_err - _heading_rate_filt * TURN_LEAD_TIME
	if az_err >= 0.0:
		az_err_pred = clampf(az_err_pred, az_err * 0.30, az_err)
	else:
		az_err_pred = clampf(az_err_pred, az_err, az_err * 0.30)
	az_err_pred *= hdg_conf

	# Pitch anti-overshoot brake.
	var pitch_damp := DAMP + PITCH_BRAKE * clampf(1.0 - off / 25.0, 0.0, 1.0)

	# Fine-regime leaky integrators (frozen while the AoA ceiling bites / demand is capped).
	var az_tr := az_err_pred * clampf((absf(az_err) - 0.5) / 1.5, 0.0, 1.0)
	var yaw_capped := absf(az_tr * deg_to_rad(1.0) * ASSIST_TURN_RATE_GAIN) > omega_max
	if aoa_gate_up >= 1.0 and aoa_gate_dn >= 1.0:
		_i_pitch = clampf(_i_pitch + (-local.y * FINE_INTEGRAL_GAIN * fine_blend - _i_pitch * FINE_INTEGRAL_LEAK) * dt, -FINE_INTEGRAL_CAP, FINE_INTEGRAL_CAP)
	if not yaw_capped:
		_i_yaw = clampf(_i_yaw + (local.x * FINE_INTEGRAL_GAIN * fine_blend - _i_yaw * FINE_INTEGRAL_LEAK) * dt, -FINE_INTEGRAL_CAP, FINE_INTEGRAL_CAP)

	# ---- EvolvedLegacy law -------------------------------------------------------------
	var pull_gate := lerpf(1.0, clampf(align_frac, 0.0, 1.0), ROLL_PITCH_COORDINATION * big_turn)
	var omega := clampf(az_tr * deg_to_rad(1.0) * ASSIST_TURN_RATE_GAIN, -omega_max, omega_max)
	var vb := maxf(BANK_SPEED_FLOOR, v_mag)
	var t_bank := clampf(rad_to_deg(atan(omega * vb / 9.81)), -MAX_BANK_ANGLE, MAX_BANK_ANGLE)
	# B2 fine-settle micro-bank for the last half degree.
	var settle_on := false
	if _settle_ok and absf(az_err) < 0.5 and absf(t_bank) < 1e-3:
		t_bank = clampf(8.0 * az_err, -4.0, 4.0) * hdg_conf
		settle_on = true
	t_bank = move_toward(_t_bank_slewed, t_bank, BANK_SLEW_RATE * response_scale * dt)
	_t_bank_slewed = t_bank

	var pull_taper := clampf(absf(az_err) / maxf(0.5, COORD_PULL_RELEASE_ANGLE), 0.0, 1.0)
	var coord_pull := clampf(COORD_PULL_GAIN * absf(sin(deg_to_rad(t_bank))) * pull_taper * assist, 0.0, COORD_PULL_CAP)

	var p_err := -local.y * SENS * response_scale * fine_gain * pull_gate
	p_err *= maxf(0.3, _pitch_eff) if _pitch_eff >= P_EFF_REV_THRESH else _pitch_eff
	var tgt_p := clampf(((p_err - coord_pull) * q_sched + _i_pitch + pitch_rate * pitch_damp) * PITCH_GAIN, -1.0, 1.0)

	var yaw_scale := lerpf(1.0, TURN_YAW_SCALE, big_turn)
	var yaw_weak_fade := 1.0 - YAW_WEAK_FADE * assist
	var y_err := local.x * SENS * response_scale * fine_gain * yaw_scale * yaw_weak_fade
	var tgt_y := clampf((y_err + _i_yaw - yaw_rate * DAMP) * YAW_GAIN * yaw_gain_scale, -1.0, 1.0)

	var e_fine := right.y + sin(deg_to_rad(t_bank))
	var e_align_tgt := clampf(phi / 90.0, -1.5, 1.5) if lateral > 0.10 else 0.0
	var e_align_rate := 3.0 if absf(phi) > 135.0 else 30.0
	_e_align_slew = move_toward(_e_align_slew, e_align_tgt, e_align_rate * dt)
	var az_al := maxf(0.0, absf(az_err) - FINE_BANK_DEADZONE)
	var lateral_hold := clampf(az_al / maxf(0.01, EVOLVED_ALIGN_HOLD_DEG), 0.0, 1.0)
	var blend_weight := maxf(big_turn, lateral_hold)
	var below_suppress := clampf(-align_frac, 0.0, 1.0) * (1.0 - lateral_hold) * clampf((1.0 - big_turn) / 0.3, 0.0, 1.0)
	blend_weight *= (1.0 - below_suppress)
	var roll_err := lerpf(e_fine, _e_align_slew, blend_weight)
	_roll_rate_filt += (dt / (ROLL_RATE_SMOOTHING + dt)) * (roll_rate - _roll_rate_filt)
	var tgt_r := clampf((roll_err - _roll_rate_filt * ROLL_DAMPING) * ROLL_GAIN * maxf(response_scale, 1.0), -1.0, 1.0)

	# ---- Condition: AoA gates (cut only the command driving AoA outward), recovery bias ---
	tgt_p *= aoa_gate_up if tgt_p < 0.0 else aoa_gate_dn
	aoa_recover *= _pitch_eff
	if aoa_recover != 0.0:
		tgt_p = clampf(tgt_p + 0.5 * tanh(aoa_recover * 0.5), -1.0, 1.0)

	# Output slew limit.
	var slew := OUTPUT_SLEW * response_scale * dt
	_out.x = move_toward(_out.x, tgt_p, slew)
	_out.y = move_toward(_out.y, tgt_y, slew)
	_out.z = move_toward(_out.z, tgt_r, slew)

	debug = {"off": off, "phi": phi, "az_err": az_err, "az_pred": az_err_pred, "big_turn": big_turn,
		"t_bank": t_bank, "settle": settle_on, "yaw_weak": _yaw_weak, "p_eff": _pitch_eff,
		"aoa_gate_up": aoa_gate_up, "q_sched": q_sched, "i_pitch": _i_pitch, "i_yaw": _i_yaw}
	return _out

# ---- Rate loop: the "fly-by-wire" the ported law commands --------------------------------

## Proportional gains per axis (pitch, yaw, roll), trim integration rates, the rate-error
## window (rad/s) inside which trim integrates, and the trim authority.
const RATE_P := Vector3(1.4, 2.0, 0.3)
const RATE_I := Vector3(15.0, 2.0, 0.3)
const TRIM_WINDOW := Vector3(0.25, 0.2, 0.3)
const TRIM_LIMIT := 0.6

## Commands are body-rate demands (fractions of max_angular_rates). The G limit caps the
## pitch demand; the trim (integral) part is in surface units with conditional integration
## so it holds trim without winding up during manoeuvres; a pull-only AoA limiter.
func flight_assist(delta: float) -> void:
	var demand := control_input * max_angular_rates
	# Pitch scaled like the original's target game FBW ("protected law"): full stick commands
	# the G-limited pitch rate g*9.81/max(V, 0.75*Vc), reduced by q_ratio below corner speed.
	# The ported law's gains assume this scaling; a fixed max rate makes the loop ~3x hotter
	# at speed.
	demand.x = control_input.x * fbw_pitch_rate()
	if enable_g_limiter and air_speed > 1.0:
		var zero_effort_g := global_transform.basis.y.dot(Vector3.DOWN)
		var pos_rate := maxf(0.0, (g_limit + zero_effort_g) * 9.81 / air_speed)
		var neg_rate := maxf(0.0, (negative_g_limit - zero_effort_g) * 9.81 / air_speed)
		demand.x = clampf(demand.x, -neg_rate, pos_rate)
	_last_pitch_demand = demand.x
	angular_rate_error = demand - local_angular_velocity
	var adjust := 1.0
	if enable_control_adjustment:
		adjust = FlightAssist.get_control_adjustment_factor(air_speed, air_density, tuned_airspeed, tuned_density, min_accounted_airspeed, min_accounted_air_density)
	var proportional := Vector3(RATE_P.x * angular_rate_error.x, RATE_P.y * angular_rate_error.y, RATE_P.z * angular_rate_error.z) * adjust
	control_command = (proportional + rate_trim).clamp(-Vector3.ONE, Vector3.ONE)
	for axis in 3:
		var near := absf(angular_rate_error[axis]) < TRIM_WINDOW[axis]
		var saturated := absf(control_command[axis]) > 0.98
		if near and not saturated:
			rate_trim[axis] = clampf(rate_trim[axis] + RATE_I[axis] * angular_rate_error[axis] * delta, -TRIM_LIMIT, TRIM_LIMIT)
	var alpha_deg := rad_to_deg(angle_of_attack)
	if control_command.x > 0.0 and alpha_deg > alpha_limit_deg:
		control_command.x *= clampf(1.0 - (alpha_deg - alpha_limit_deg) / alpha_limit_band_deg, 0.0, 1.0)

## Full-stick pitch rate (rad/s) of the emulated FBW, also the law's achievable-rate probe.
func fbw_pitch_rate() -> float:
	var v := maxf(air_speed, 1.0)
	var q_ratio := v * v * air_density / (corner_speed * corner_speed * 1.225)
	var rps := g_limit * 9.81 / maxf(v, 0.75 * corner_speed)
	if q_ratio < 1.0:
		rps *= clampf(q_ratio, 0.3, 1.0)
	return rps

# ---- Ground avoidance (this project's addition, applied to the aim before the law) -------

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
