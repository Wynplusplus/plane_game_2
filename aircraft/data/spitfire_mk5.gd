extends RefCounted
## Supermarine Spitfire Mk Vb (Merlin 45).
##
## Confidence: A = published figure, B = derived from published figures,
## C = engineering estimate, T = tuned so the model meets an A/B reference.
## Public references: general histories and the Wikipedia article "Supermarine Spitfire
## (early Merlin-powered variants)" (dimensions, weights, performance). Values marked
## TODO-verify still need checking against period test reports.

static func make() -> AircraftSpec:
	var s := AircraftSpec.new()
	s.id = "spitfire_mk5"
	s.display_name = "Spitfire Mk Vb"

	s.mass = 2950.0             # B: normal loaded weight ~2,900-3,000 kg. TODO-verify
	s.length = 9.12             # A
	s.wingspan = 11.23          # A
	s.wing_area = 22.48         # A: 242 sq ft

	s.wing_incidence_deg = 2.0  # C
	s.wing_dihedral_deg = 6.0   # C
	s.wing_ac_z = 0.0           # C: CG near the wing's aerodynamic centre
	s.wing_y = -0.45            # C: low wing
	s.wing_cl0 = 0.15           # C: cambered NACA 2200-series section
	s.wing_cl_max = 1.35        # C: clean, gives ~140 km/h IAS stall at combat weight
	s.wing_cd0 = 0.0075         # C
	s.oswald = 0.85             # C: near-elliptical planform
	s.flap_span_fraction = 0.42 # C
	s.flap_cl = 0.6             # C: split flaps
	s.flap_cd = 0.1             # C
	s.aileron_alpha_deg = 6.0   # C

	s.htail_area = 2.9          # C: TODO-verify
	s.htail_span = 3.2          # C
	s.htail_z = 5.0             # C
	s.htail_y = 0.15
	s.htail_incidence_deg = -0.5
	s.elevator_alpha_deg = 14.0 # C
	s.vtail_area = 1.5          # C
	s.vtail_height = 1.5        # C
	s.vtail_z = 5.3
	s.vtail_y = 0.85
	s.rudder_alpha_deg = 12.0   # C

	s.fuselage_cda = 0.162      # T: tools/tune_drag.gd vs the reference top speed
	s.mach_crit = 0.70          # C: thin elliptical wing
	s.control_rate = 10.0       # C: full deflection in ~0.1 s (pilot stick speed)
	s.control_lock_ias_kmh = 620.0  # C: heavy ailerons at high speed are well documented

	# Merlin 45. +16 lb boost (WEP): 1,470 hp at 9,250 ft (A). Military table is an estimate
	# for the lower boost with a higher full-throttle height. TODO-verify against a power chart.
	s.power_mil = PackedVector2Array([Vector2(0, 1100), Vector2(4300, 1210)])
	s.power_wep = PackedVector2Array([Vector2(0, 1240), Vector2(2820, 1470)])
	s.prop_efficiency = 0.82    # C
	s.prop_static_speed = 40.0  # C: static thrust ~eta*P/40 m/s
	s.prop_diameter = 3.28      # A: Rotol 10 ft 9 in
	s.prop_torque_factor = 0.0  # off until M2
	s.engine_z = -2.6

	s.g_limit = 7.5
	s.negative_g_limit = 3.0
	s.max_rates = Vector3(1.3, 0.8, 3.0)
	s.alpha_limit_deg = 12.5    # body AoA; wing stalls ~14.5 deg incl. 2 deg incidence
	s.tuned_airspeed = 120.0

	s.elliptical_wing = true
	s.fuselage_radius = 0.55
	s.fuselage_height_ratio = 1.3
	s.canopy_z = 0.6
	s.prop_blades = 3
	s.paint = Color(0.40, 0.44, 0.33)

	# Armament (A): 2x Hispano Mk II 20 mm (60-round drums), 4x Browning .303 (350 rpg).
	# Gun positions in the wings (C).
	s.guns = [
		["hispano_20", Vector3(-1.75, -0.4, -0.3), 60], ["hispano_20", Vector3(1.75, -0.4, -0.3), 60],
		["browning_303", Vector3(-2.6, -0.35, -0.3), 350], ["browning_303", Vector3(2.6, -0.35, -0.3), 350],
		["browning_303", Vector3(-3.0, -0.33, -0.3), 350], ["browning_303", Vector3(3.0, -0.33, -0.3), 350],
	]
	s.convergence = 300.0

	s.ref_top_speed_kmh = 594.0     # A: 369-371 mph
	s.ref_top_speed_alt_m = 5940.0  # A: 19,500 ft
	s.ref_climb_ms = 13.5           # A: ~2,665 ft/min
	s.ref_sources = "Public references; see file header."
	return s
