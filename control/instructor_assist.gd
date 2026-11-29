class_name InstructorAssist
extends FlightAssist
## Mouse-aim "instructor": a virtual pilot that flies the aircraft toward an aim direction.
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

## Set every tick by the aircraft.
var instructor_enabled: bool = false
var aim_direction: Vector3 = Vector3.FORWARD
var ground_height: float = 0.0

## Outputs for HUD/tests.
var avoiding_ground: float = 0.0
var override_weight: Vector3 = Vector3.ZERO

func update(delta: float) -> void:
	enable_flight_assist = instructor_enabled
	enable_target_direction = instructor_enabled
	enable_aoa_limiter = false
	if instructor_enabled:
		direction_target = _ground_safe_direction(aim_direction.normalized())
	super.update(delta)

func _init() -> void:
	# Roll error below is an angle (rad), not the addon's lateral acceleration.
	direction_roll_pid = aero_PID.new(2.5, 0.0, 0.15)
	direction_pitch_pid = aero_PID.new(6.0, 0.4, 0.6, true, -0.5, 0.5)
	direction_yaw_pid = aero_PID.new(8.0, 0.5, 0.0, true, -0.3, 0.3)

## Steering law. Replaces the addon's target_direction(), which steers pitch/yaw by the nose
## but rolls by the velocity vector; when those disagree it settles banked and slipping a
## few degrees off the aim. Here everything is referenced to the nose:
##  - pitch: angle to the aim in the aircraft's vertical plane;
##  - roll: turns the lift vector toward the acceleration needed to swing the nose onto
##    the aim (plus gravity compensation), so wings level once the nose is on target;
##  - yaw: only for fine corrections when the aim is within a few degrees of the nose.
func _autopilot(delta: float) -> Vector3:
	var basis := global_transform.basis
	var target := direction_target.normalized() * basis
	var off_angle := target.angle_to(Vector3.FORWARD)
	var pitch_error := atan2(target.y, -target.z)
	var yaw_error := atan2(-target.x, -target.z) * (1.0 - smoothstep(deg_to_rad(4.0), deg_to_rad(15.0), off_angle))
	if disable_yaw_on_immelmann and absf(pitch_error) >= PI * 0.5:
		yaw_error = 0.0
	var speed := maxf(linear_velocity.length(), 1.0)
	var wanted := (target - Vector3.FORWARD) * speed * 2.0 + Vector3.UP * 9.81 * basis
	var roll_error := 0.0
	if Vector2(wanted.x, wanted.y).length() > 0.5:
		roll_error = atan2(-wanted.x, wanted.y)
	# Small aim offsets straight below: don't roll inverted for them, just push.
	if wanted.y < 0.0 and off_angle < deg_to_rad(20.0):
		roll_error = atan2(-wanted.x, -wanted.y)
	direction_pitch_pid.update(delta, pitch_error)
	direction_yaw_pid.update(delta, yaw_error)
	direction_roll_pid.update(delta, roll_error)
	return Vector3(direction_pitch_pid.output, direction_yaw_pid.output, direction_roll_pid.output).clamp(-Vector3.ONE, Vector3.ONE)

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

func flight_assist(delta: float) -> void:
	super.flight_assist(delta)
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
