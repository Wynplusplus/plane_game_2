extends RefCounted
## Messerschmitt Bf 109 F-4 (DB 601E).
##
## Confidence: A = published figure, B = derived, C = engineering estimate, T = tuned.
## Public references: general histories and the Wikipedia article "Messerschmitt Bf 109
## variants". Values marked TODO-verify need checking against period test reports.

static func make() -> AircraftSpec:
	var s := AircraftSpec.new()
	s.id = "bf109_f4"
	s.display_name = "Bf 109 F-4"

	s.mass = 2890.0             # B: loaded weight ~2,900 kg. TODO-verify
	s.length = 8.94             # A
	s.wingspan = 9.92           # A
	s.wing_area = 16.05         # A

	s.wing_incidence_deg = 1.5  # C
	s.wing_dihedral_deg = 6.5   # C
	s.wing_ac_z = 0.0
	s.wing_y = -0.5             # C: low wing
	s.wing_cl0 = 0.12           # C
	s.wing_cl_max = 1.55        # C: automatic leading-edge slats
	s.wing_cd0 = 0.0075         # C
	s.oswald = 0.8              # C: tapered planform
	s.flap_span_fraction = 0.45
	s.flap_cl = 0.65
	s.flap_cd = 0.09
	s.aileron_alpha_deg = 6.0

	s.htail_area = 2.6          # C
	s.htail_span = 3.0          # C
	s.htail_z = 4.6             # C
	s.htail_y = 0.55            # C: tailplane mounted on the fin
	s.htail_incidence_deg = -0.5
	s.elevator_alpha_deg = 13.0
	s.vtail_area = 1.35         # C
	s.vtail_height = 1.35
	s.vtail_z = 4.9
	s.vtail_y = 0.8
	s.rudder_alpha_deg = 11.0

	s.fuselage_cda = 0.160      # T: tools/tune_drag.gd vs the reference top speed
	s.mach_crit = 0.70
	s.control_rate = 10.0       # C: full deflection in ~0.1 s (pilot stick speed)
	s.control_lock_ias_kmh = 540.0  # C: stiff elevator at high speed is well documented

	# DB 601E: 1,350 PS (1,332 hp) take-off/emergency (A). Rated altitude of the climb and
	# combat rating ~5 km with the hydraulic supercharger coupling (C). TODO-verify.
	s.power_mil = PackedVector2Array([Vector2(0, 1100), Vector2(5000, 1180)])
	s.power_wep = PackedVector2Array([Vector2(0, 1330), Vector2(4500, 1330)])
	s.prop_efficiency = 0.82
	s.prop_static_speed = 40.0  # C: static thrust ~eta*P/40 m/s
	s.prop_diameter = 3.0       # A: VDM 3.0 m
	s.engine_z = -2.4

	s.g_limit = 7.5
	s.negative_g_limit = 3.5
	s.max_rates = Vector3(1.3, 0.8, 3.0)
	s.alpha_limit_deg = 15.0    # slats delay the stall
	s.tuned_airspeed = 120.0

	s.wing_taper = 0.55
	s.elliptical_wing = false
	s.fuselage_radius = 0.52
	s.fuselage_height_ratio = 1.35
	s.canopy_z = 0.4
	s.prop_blades = 3
	s.paint = Color(0.46, 0.5, 0.52)

	# Armament (A): 1x MG 151/20 engine cannon (200 rounds), 2x MG 17 cowling (500 rpg).
	s.guns = [
		["mg151_20", Vector3(0, 0.0, -2.9), 200],
		["mg17", Vector3(-0.22, 0.45, -1.8), 500], ["mg17", Vector3(0.22, 0.45, -1.8), 500],
	]
	s.convergence = 300.0

	s.ref_top_speed_kmh = 635.0     # A: ~635 km/h
	s.ref_top_speed_alt_m = 6200.0  # A
	s.ref_climb_ms = 19.0           # C: commonly quoted ~19-20 m/s initial. TODO-verify
	s.ref_sources = "Public references; see file header."
	return s
