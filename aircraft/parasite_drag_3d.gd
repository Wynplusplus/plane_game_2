class_name ParasiteDrag3D
extends AeroInfluencer3D
## Drag of everything that isn't a lifting surface (fuselage, canopy, radiators...),
## expressed as a drag area C_D*S. The addon's AeroDragInfluencer3D ignores its
## drag_coefficient, so this replaces it.

@export var cda: float = 0.25
@export var mach_crit: float = 0.68
var extra_cda: float = 0.0

func _calculate_forces(substep_delta: float = 0.0) -> PackedVector3Array:
	var force_and_torque: PackedVector3Array = super._calculate_forces(substep_delta)
	var mach_factor := 1.0 + 8.0 * pow(maxf(0.0, mach - mach_crit), 2)
	_current_force = drag_direction * dynamic_pressure * (cda + extra_cda) * mach_factor
	_current_torque = relative_position.cross(_current_force)
	force_and_torque[0] += _current_force
	force_and_torque[1] += _current_torque
	return force_and_torque
