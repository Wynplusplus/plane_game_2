class_name AircraftSpec
extends Resource
## Everything needed to build one aircraft type. SI units unless a name says otherwise.
## Geometry axes follow Godot: -Z forward, +Y up, +X right; origin = centre of gravity.
## Every value should say where it came from in the data file that fills it in
## (public reference, estimate, or tuned against a reference target).

@export var id: String = ""
@export var display_name: String = ""

@export_group("Mass")
## Combat weight in kg (aircraft + pilot + ammo + typical fuel).
@export var mass: float = 3000.0
## Nondimensional radii of gyration (Raymer), in Godot axis order: X = pitch (about the
## wing axis, uses length), Y = yaw (uses (span+length)/2), Z = roll (uses span).
@export var gyration_radii: Vector3 = Vector3(0.38, 0.39, 0.25)

@export_group("Dimensions")
@export var length: float = 9.0
@export var wingspan: float = 11.0
@export var wing_area: float = 22.0

@export_group("Wing")
@export var wing_incidence_deg: float = 1.0
@export var wing_dihedral_deg: float = 6.0
## Z of the wing's aerodynamic centre relative to the CG (positive = aft).
@export var wing_ac_z: float = 0.1
@export var wing_y: float = -0.4
## Lift coefficient at zero angle of attack (camber).
@export var wing_cl0: float = 0.15
## Maximum clean lift coefficient.
@export var wing_cl_max: float = 1.4
@export var wing_cd0: float = 0.008
@export var oswald: float = 0.8
## Fraction of the semi-span (from the root) covered by flaps; ailerons cover the rest.
@export var flap_span_fraction: float = 0.45
## Extra lift coefficient on the flapped section at full flaps, and its extra drag.
@export var flap_cl: float = 0.7
@export var flap_cd: float = 0.08
## Effective angle-of-attack change (degrees) on the aileron section at full roll command.
@export var aileron_alpha_deg: float = 7.0

@export_group("Tail")
@export var htail_area: float = 3.0
@export var htail_span: float = 3.2
@export var htail_z: float = 5.0
@export var htail_y: float = 0.2
@export var htail_incidence_deg: float = -1.0
## 1 - d(epsilon)/d(alpha): share of the angle-of-attack change the tail sees through the
## wing's downwash. Typical 0.5-0.7.
@export var tail_downwash_factor: float = 0.6
@export var elevator_alpha_deg: float = 14.0
@export var vtail_area: float = 1.6
@export var vtail_height: float = 1.5
@export var vtail_z: float = 5.2
@export var vtail_y: float = 0.8
@export var rudder_alpha_deg: float = 12.0

@export_group("Drag")
## Fuselage, canopy, radiator, gear fairings etc. as a drag area C_D*S in m^2.
@export var fuselage_cda: float = 0.25
## Mach number where compressibility drag starts to rise.
@export var mach_crit: float = 0.68

@export_group("Controls")
## Indicated airspeed (km/h) at which stick forces halve the achievable control deflection.
## Models the heavy controls of WWII fighters at high speed.
@export var control_lock_ias_kmh: float = 650.0
## Control surface deflection rate, full scale per second.
@export var control_rate: float = 5.0

@export_group("Engine")
## Military power: (altitude m, horsepower) points, linearly interpolated.
## Above the last point the power falls with density (Gagg-Ferrar).
@export var power_mil: PackedVector2Array = PackedVector2Array([Vector2(0, 1000), Vector2(3000, 1100)])
## War emergency power (throttle above 100 %).
@export var power_wep: PackedVector2Array = PackedVector2Array()
@export var prop_efficiency: float = 0.82
## Speed (m/s) that sets the static thrust: T_static = eta * P / prop_static_speed.
@export var prop_static_speed: float = 40.0
@export var prop_diameter: float = 3.0
## Fraction of the propeller's reaction torque applied to the airframe (0 = none).
@export var prop_torque_factor: float = 0.0
@export var engine_z: float = -3.0

@export_group("Instructor")
@export var g_limit: float = 8.0
@export var negative_g_limit: float = 3.0
## Max commanded body rates (rad/s): x pitch, y yaw, z roll.
@export var max_rates: Vector3 = Vector3(1.4, 0.4, 3.5)
## Body angle of attack (deg) where the instructor starts easing off the pull.
@export var alpha_limit_deg: float = 13.0
@export var tuned_airspeed: float = 110.0

@export_group("Landing gear")
## Main wheel track (m) and the main wheels' z (ahead of the CG = negative).
@export var main_gear_track: float = 1.9
@export var main_gear_z: float = -0.7

@export_group("Weapons")
## Guns: [preset id (Guns.PRESETS), local position, rounds].
@export var guns: Array = []
## Convergence / harmonisation distance of the guns (m).
@export var convergence: float = 300.0

@export_group("Look")
## Tip chord / root chord of the wing (visual only; the physics uses the mean chord).
@export var wing_taper: float = 0.5
@export var elliptical_wing: bool = false
@export var fuselage_radius: float = 0.6
@export var fuselage_height_ratio: float = 1.2
@export var canopy_z: float = 0.0
@export var prop_blades: int = 3
@export var paint: Color = Color(0.42, 0.47, 0.36)

@export_group("Reference performance (public data, used by flight tests)")
@export var ref_top_speed_kmh: float = 0.0
@export var ref_top_speed_alt_m: float = 0.0
## Throttle the top-speed reference was flown at (1.0 military, 1.1 WEP).
@export var ref_top_speed_throttle: float = 1.0
@export var ref_climb_ms: float = 0.0
@export var ref_sources: String = ""

func mean_chord() -> float:
	return wing_area / wingspan

func aspect_ratio() -> float:
	return wingspan * wingspan / wing_area

func inertia() -> Vector3:
	var b := wingspan
	var l := length
	return Vector3(
		mass * pow(gyration_radii.x * l, 2) / 4.0,
		mass * pow(gyration_radii.y * (b + l) * 0.5, 2) / 4.0,
		mass * pow(gyration_radii.z * b, 2) / 4.0)
