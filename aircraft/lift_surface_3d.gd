class_name LiftSurface3D
extends AeroSurface3D
## A wing, tail or fin section with an analytic lift/drag model.
##
## Replaces ManualAeroSurface3D for fighters because:
##  - lift must be linear up to a real stall angle (~15 deg), not to 32 deg;
##  - induced drag must use the aspect ratio of the whole lifting system: a wing split into
##    several sections would otherwise get the induced drag of a much smaller wing;
##  - control surfaces are modelled as an effective angle-of-attack change on the section
##    they belong to (no separate rotating node), which loses authority at high dynamic
##    pressure like real stick forces do.
## Axes: local X = span, local Y = lift normal, -Z = leading edge.

## Lift-curve slope in 1/rad; set from the system aspect ratio by [method configure].
@export var cl_alpha: float = 4.5
@export var cl0: float = 0.0
## Multiplies the geometric angle of attack. Used on the tailplane as 1 - d(eps)/d(alpha),
## the wing downwash it sits in (not modelled as a flow field).
@export var alpha_scale: float = 1.0
@export var cl_max: float = 1.4
@export var cl_min: float = -1.1
@export var cd0: float = 0.008
@export var oswald: float = 0.8
## Aspect ratio of the whole lifting system this section belongs to.
@export var system_aspect_ratio: float = 6.0
@export var mach_crit: float = 0.68
## axis name -> effective angle-of-attack change (rad) at full command.
@export var control_axes: Dictionary = {}
@export var flap_cl: float = 0.0
@export var flap_cd: float = 0.0
## Dynamic pressure (Pa) at which control deflection is halved. 0 = no stiffening.
@export var control_lock_q: float = 0.0
@export var control_rate: float = 5.0

## Damage multipliers (M3): lift_scale 0 = section shot away; extra_cd = holes.
var lift_scale: float = 1.0
var extra_cd: float = 0.0
var control_jammed: bool = false

var cl: float = 0.0
var cd: float = 0.0
var stalled: float = 0.0
var _commands: Dictionary = {}

const STALL_BLEND := deg_to_rad(8.0)
## Share of a control surface's lift increment lost when its section is fully stalled.
const CONTROL_STALL_LOSS := 0.6

func configure(chord: float, span: float) -> void:
	wing_config = AeroSurfaceConfig.new(chord, span)
	# Helmbold: finite-wing lift slope from the system aspect ratio.
	var ar := system_aspect_ratio
	cl_alpha = TAU * ar / (2.0 + sqrt(ar * ar + 4.0))

func lift_coefficient(alpha: float) -> float:
	var linear := cl0 + cl_alpha * alpha
	var flat_plate := 1.1 * sin(2.0 * alpha)
	if linear > cl_max:
		var alpha_stall := (cl_max - cl0) / cl_alpha
		stalled = smoothstep(0.0, STALL_BLEND, alpha - alpha_stall)
		return lerpf(cl_max, flat_plate, stalled)
	if linear < cl_min:
		var alpha_stall_neg := (cl_min - cl0) / cl_alpha
		stalled = smoothstep(0.0, STALL_BLEND, alpha_stall_neg - alpha)
		return lerpf(cl_min, flat_plate, stalled)
	stalled = 0.0
	return linear

func control_effectiveness() -> float:
	if control_lock_q <= 0.0:
		return 1.0
	var r := dynamic_pressure / control_lock_q
	return 1.0 / (1.0 + r * r)

func _calculate_forces(substep_delta: float = 0.0) -> PackedVector3Array:
	var force_and_torque: PackedVector3Array = super._calculate_forces(substep_delta)
	if air_speed < 0.5 or lift_scale <= 0.0 and extra_cd <= 0.0:
		return force_and_torque

	var control_alpha := 0.0
	var flaps := 0.0
	for axis: String in control_axes:
		var target := 0.0 if control_jammed else get_control_command(axis)
		var current: float = _commands.get(axis, 0.0)
		current = move_toward(current, target, control_rate * substep_delta)
		_commands[axis] = current
		control_alpha += control_axes[axis] * current
	control_alpha *= control_effectiveness()
	if flap_cl > 0.0:
		flaps = clampf(get_control_command("flaps"), 0.0, 1.0)

	# A control surface works like a plain flap: it changes the section's camber, adding lift
	# on top of the clean lift curve (and raising its maximum), fading as the section stalls.
	# Treating it as extra angle of attack instead pushed a near-stalled section over the
	# stall, so a down-going aileron lost lift and the roll reversed at moderate AoA.
	var alpha := angle_of_attack * alpha_scale
	var clean := lift_coefficient(alpha)
	var control_cl := cl_alpha * control_alpha * (1.0 - CONTROL_STALL_LOSS * stalled)
	cl = (clean + control_cl + flap_cl * flaps * (1.0 - stalled)) * lift_scale
	var induced := cl * cl / (PI * oswald * system_aspect_ratio)
	var separated := 1.2 * pow(sin(alpha), 2) * stalled
	var compressibility := 5.0 * pow(maxf(0.0, mach - mach_crit), 2)
	cd = cd0 + flap_cd * flaps + induced + separated + compressibility + extra_cd

	lift_force = aero_reference * cl
	drag_force = aero_reference * cd
	_current_force = lift_direction * lift_force + drag_direction * drag_force
	_current_torque = relative_position.cross(_current_force)
	force_and_torque[0] += _current_force
	force_and_torque[1] += _current_torque
	return force_and_torque
