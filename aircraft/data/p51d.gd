extends RefCounted
## North American P-51D Mustang (Packard V-1650-7).
##
## Confidence: A = published figure, B = derived, C = engineering estimate, T = tuned.
## Public references: general histories and the Wikipedia article "North American P-51
## Mustang" (dimensions, weights, performance). TODO-verify against flight test reports.

static func make() -> AircraftSpec:
	var s := AircraftSpec.new()
	s.id = "p51d"
	s.display_name = "P-51D Mustang"

	s.mass = 4175.0             # A: 9,200 lb gross
	s.length = 9.83             # A
	s.wingspan = 11.28          # A
	s.wing_area = 21.83         # A: 235 sq ft

	s.wing_incidence_deg = 1.0  # C
	s.wing_dihedral_deg = 5.0   # C
	s.wing_ac_z = 0.0
	s.wing_y = -0.5
	s.wing_cl0 = 0.12           # C: laminar-flow section
	s.wing_cl_max = 1.3         # C
	s.wing_cd0 = 0.0065         # C: laminar-flow wing
	s.oswald = 0.8
	s.flap_span_fraction = 0.45
	s.flap_cl = 0.75            # C: plain flaps
	s.flap_cd = 0.09
	s.aileron_alpha_deg = 6.0

	s.htail_area = 3.9          # C
	s.htail_span = 4.0          # C
	s.htail_z = 5.4
	s.htail_y = 0.25
	s.htail_incidence_deg = -0.5
	s.elevator_alpha_deg = 14.0
	s.vtail_area = 1.9          # C
	s.vtail_height = 1.6
	s.vtail_z = 5.7
	s.vtail_y = 0.9
	s.rudder_alpha_deg = 12.0

	s.fuselage_cda = 0.138      # T: tools/tune_drag.gd vs the reference top speed
	s.mach_crit = 0.72
	s.control_rate = 10.0       # C: full deflection in ~0.1 s (pilot stick speed)
	s.control_lock_ias_kmh = 700.0  # C: well-balanced controls

	# V-1650-7, two-stage two-speed supercharger. WEP 1,720 hp at 6,200 ft low blower and
	# ~1,505 hp at 19,300 ft high blower (A, widely published). Military table and the
	# gear-change dip between them are estimates (C). TODO-verify against a power chart.
	s.power_mil = PackedVector2Array([Vector2(0, 1400), Vector2(2600, 1590), Vector2(4200, 1380), Vector2(7000, 1370)])
	s.power_wep = PackedVector2Array([Vector2(0, 1500), Vector2(1900, 1720), Vector2(3800, 1480), Vector2(5900, 1505)])
	s.prop_efficiency = 0.84
	s.prop_static_speed = 40.0  # C: static thrust ~eta*P/40 m/s
	s.prop_diameter = 3.4       # A: 11 ft 2 in
	s.engine_z = -2.9

	s.g_limit = 8.0
	s.negative_g_limit = 4.0
	s.max_rates = Vector3(1.2, 0.8, 2.8)
	s.alpha_limit_deg = 12.0
	s.tuned_airspeed = 130.0

	s.wing_taper = 0.45
	s.elliptical_wing = false
	s.fuselage_radius = 0.6
	s.fuselage_height_ratio = 1.35
	s.canopy_z = 0.3
	s.prop_blades = 4
	s.paint = Color(0.62, 0.64, 0.66)

	# Armament (A): 6x M2 .50 in the wings, 400 rounds inboard, 270 middle and outboard.
	s.guns = [
		["m2_50", Vector3(-2.0, -0.45, -0.2), 400], ["m2_50", Vector3(2.0, -0.45, -0.2), 400],
		["m2_50", Vector3(-2.3, -0.43, -0.2), 270], ["m2_50", Vector3(2.3, -0.43, -0.2), 270],
		["m2_50", Vector3(-2.6, -0.41, -0.2), 270], ["m2_50", Vector3(2.6, -0.41, -0.2), 270],
	]
	s.convergence = 300.0

	s.ref_top_speed_kmh = 703.0     # A: 437 mph
	s.ref_top_speed_alt_m = 7620.0  # A: 25,000 ft
	s.ref_top_speed_throttle = 1.1   # A: 67 in Hg WEP
	s.ref_climb_ms = 16.3           # A: 3,200 ft/min
	s.ref_sources = "Public references; see file header."
	return s
