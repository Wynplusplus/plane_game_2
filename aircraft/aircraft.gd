class_name Aircraft
extends AeroBody3D
## One aircraft, built at runtime from an [AircraftSpec] out of addon nodes:
## LiftSurface3D wing/tail sections, a ParasiteDrag3D, a PistonEngine3D and an
## AeroControlComponent whose FlightAssist is our [InstructorAssist].
## Driven only through [member pilot].

const SURFACE_PARTS := ["wing_l_in", "wing_l_out", "wing_r_in", "wing_r_out", "htail_l", "htail_r", "vtail"]

var spec: AircraftSpec
var pilot := PilotInput.new()
var team: int = 0
var control: AeroControlComponent
var engine: PistonEngine3D
var fuselage_drag: ParasiteDrag3D
var surfaces: Dictionary = {}
var visual: Node3D
var _prop_visual: Node3D

## Ground height under the aircraft, provided by the world (flat 0 until terrain exists).
var ground_height_func: Callable = func(_pos: Vector3) -> float: return 0.0
## Felt load factor along the aircraft's up axis, smoothed.
var g_load: float = 1.0

static func create(aircraft_spec: AircraftSpec) -> Aircraft:
	var aircraft := Aircraft.new()
	aircraft.spec = aircraft_spec
	aircraft._build()
	return aircraft

func instructor() -> InstructorAssist:
	return control.flight_assist as InstructorAssist

## Indicated airspeed in m/s.
func ias() -> float:
	return air_speed * sqrt(air_density / 1.225)

## Places the aircraft in flight. Call after it has been added to the tree.
func start_in_air(pos: Vector3, heading_dir: Vector3, speed: float) -> void:
	var fwd := Vector3(heading_dir.x, 0.0, heading_dir.z).normalized()
	global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), pos)
	linear_velocity = fwd * speed
	angular_velocity = Vector3.ZERO
	pilot.aim_dir = fwd
	pilot.throttle = 1.0
	uncommitted_last_linear_velocity = linear_velocity
	g_load = 1.0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	var assist := instructor()
	assist.instructor_enabled = pilot.mouse_aim
	assist.aim_direction = pilot.aim_dir
	assist.ground_height = ground_height_func.call(global_position)
	control.set_control_input("pitch", pilot.pitch)
	control.set_control_input("yaw", pilot.yaw)
	control.set_control_input("roll", pilot.roll)
	control.set_control_input("throttle", pilot.throttle)
	control.set_control_input("flaps", pilot.flaps)
	var felt := (linear_acceleration - current_gravity).dot(global_basis.y) / 9.81
	if is_finite(felt):
		g_load = lerpf(g_load, felt, 0.15)
	if _prop_visual:
		_prop_visual.rotate_object_local(Vector3.FORWARD, minf(engine.throttle, 1.0) * 60.0 * delta + 5.0 * delta)

# --- construction -----------------------------------------------------------------------

func _build() -> void:
	name = spec.id
	mass = spec.mass
	inertia = spec.inertia()
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3.ZERO
	can_sleep = false
	collision_layer = 2
	collision_mask = 1 | 2
	contact_monitor = true
	max_contacts_reported = 4

	control = AeroControlComponent.new()
	control.name = "Controls"
	control.control_config = _make_control_config()
	control.flight_assist = _make_instructor()
	add_child(control)

	_build_surfaces()

	fuselage_drag = ParasiteDrag3D.new()
	fuselage_drag.name = "FuselageDrag"
	fuselage_drag.cda = spec.fuselage_cda
	fuselage_drag.mach_crit = spec.mach_crit
	add_child(fuselage_drag)

	engine = PistonEngine3D.new()
	engine.name = "Engine"
	engine.position = Vector3(0, 0, spec.engine_z)
	engine.power_mil = spec.power_mil
	engine.power_wep = spec.power_wep
	engine.efficiency = spec.prop_efficiency
	engine.static_speed = spec.prop_static_speed
	engine.torque_factor = spec.prop_torque_factor
	add_child(engine)

	_build_collision()
	_build_visual()

func _make_control_config() -> AeroControlConfig:
	var config := AeroControlConfig.new()
	var axes: Array[AeroControlConfigAxis] = []
	for def: Array in [["pitch", -1.0, 1.0], ["yaw", -1.0, 1.0], ["roll", -1.0, 1.0], ["throttle", 0.0, 1.1], ["flaps", 0.0, 1.0]]:
		var axis := AeroControlConfigAxis.new(def[0], def[1], def[2])
		axis.use_bindings = false
		axes.append(axis)
	config.axis_configs = axes
	return config

func _make_instructor() -> InstructorAssist:
	var assist := InstructorAssist.new()
	assist.max_angular_rates = spec.max_rates
	assist.g_limit = spec.g_limit
	assist.negative_g_limit = spec.negative_g_limit
	assist.alpha_limit_deg = spec.alpha_limit_deg
	assist.tuned_airspeed = spec.tuned_airspeed
	assist.min_accounted_airspeed = spec.tuned_airspeed * 0.6
	return assist

func _section(part: String, chord: float, span: float, ar: float, pos: Vector3, basis_: Basis) -> LiftSurface3D:
	var s := LiftSurface3D.new()
	s.name = part
	s.system_aspect_ratio = ar
	s.configure(chord, span)
	s.oswald = spec.oswald
	s.mach_crit = spec.mach_crit
	s.control_rate = spec.control_rate
	var q_lock := 0.5 * 1.225 * pow(spec.control_lock_ias_kmh / 3.6, 2)
	s.control_lock_q = q_lock
	s.transform = Transform3D(basis_, pos)
	surfaces[part] = s
	return s

func _build_surfaces() -> void:
	var chord := spec.mean_chord()
	var semi := spec.wingspan * 0.5
	var ar := spec.aspect_ratio()
	var inner_span := semi * spec.flap_span_fraction
	var outer_span := semi - inner_span
	var dih := deg_to_rad(spec.wing_dihedral_deg)
	var inc := deg_to_rad(spec.wing_incidence_deg)
	var aileron := deg_to_rad(spec.aileron_alpha_deg)
	for side: float in [-1.0, 1.0]:
		var tag := "r" if side > 0.0 else "l"
		var b := Basis(Vector3.BACK, side * dih) * Basis(Vector3.RIGHT, inc)
		for seg: Array in [["in", inner_span * 0.5, inner_span], ["out", inner_span + outer_span * 0.5, outer_span]]:
			var x: float = side * seg[1]
			var pos := Vector3(x, spec.wing_y + absf(x) * tan(dih), spec.wing_ac_z)
			var s := _section("wing_%s_%s" % [tag, seg[0]], chord, seg[2], ar, pos, b)
			s.cl0 = spec.wing_cl0
			s.cl_max = spec.wing_cl_max
			s.cl_min = -spec.wing_cl_max * 0.75
			s.cd0 = spec.wing_cd0
			if seg[0] == "in":
				s.flap_cl = spec.flap_cl
				s.flap_cd = spec.flap_cd
			else:
				# Roll left (+) raises the right wing: more lift on the right, less on the left.
				s.control_axes = {"roll": side * aileron}
			add_child(s)

	var h_chord := spec.htail_area / spec.htail_span
	var h_ar := spec.htail_span * spec.htail_span / spec.htail_area
	var h_inc := Basis(Vector3.RIGHT, deg_to_rad(spec.htail_incidence_deg))
	for side: float in [-1.0, 1.0]:
		var tag := "r" if side > 0.0 else "l"
		var s := _section("htail_" + tag, h_chord, spec.htail_span * 0.5, h_ar, Vector3(side * spec.htail_span * 0.25, spec.htail_y, spec.htail_z), h_inc)
		s.cl_max = 1.2
		s.cl_min = -1.2
		s.cd0 = 0.008
		s.alpha_scale = spec.tail_downwash_factor
		# Nose up (+) needs tail down-force.
		s.control_axes = {"pitch": -deg_to_rad(spec.elevator_alpha_deg)}
		add_child(s)

	# Fin: local Y (lift normal) turned to +X, span vertical. End-plate effect of the
	# fuselage and tailplane raises its effective aspect ratio (factor 1.5, estimate).
	var v_chord := spec.vtail_area / spec.vtail_height
	var v_ar := 1.5 * spec.vtail_height * spec.vtail_height / spec.vtail_area
	var fin := _section("vtail", v_chord, spec.vtail_height, v_ar, Vector3(0, spec.vtail_y, spec.vtail_z), Basis(Vector3.BACK, -PI * 0.5))
	fin.cl_max = 1.2
	fin.cl_min = -1.2
	fin.cd0 = 0.008
	# Nose left (+) needs the tail pushed right (+X).
	fin.control_axes = {"yaw": deg_to_rad(spec.rudder_alpha_deg)}
	add_child(fin)

func _build_collision() -> void:
	var fus := CollisionShape3D.new()
	fus.name = "FuselageShape"
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.4, spec.length)
	fus.shape = box
	fus.position = Vector3(0, 0, (spec.htail_z + spec.engine_z) * 0.5)
	add_child(fus)
	var wing := CollisionShape3D.new()
	wing.name = "WingShape"
	var wbox := BoxShape3D.new()
	wbox.size = Vector3(spec.wingspan, 0.3, spec.mean_chord())
	wing.shape = wbox
	wing.position = Vector3(0, spec.wing_y, spec.wing_ac_z)
	add_child(wing)

## Placeholder low-poly model from primitives (original; replaced by real models in M2).
func _build_visual() -> void:
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.45, 0.5, 0.38)
	body_mat.roughness = 0.7
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.12, 0.12)
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.5, 0.7, 0.9, 0.6)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var nose_z := spec.engine_z - 0.4
	var tail_z := spec.htail_z + 0.6
	var fus := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.18
	cyl.bottom_radius = 0.6
	cyl.height = tail_z - nose_z
	fus.mesh = cyl
	fus.material_override = body_mat
	# Cylinder axis is Y; turn it so the wide end is at the nose (-Z).
	fus.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0, (nose_z + tail_z) * 0.5))
	visual.add_child(fus)

	var chord := spec.mean_chord()
	for side: float in [-1.0, 1.0]:
		var w := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(spec.wingspan * 0.5, 0.14, chord)
		w.mesh = box
		w.material_override = body_mat
		var dih := deg_to_rad(spec.wing_dihedral_deg)
		var x := side * spec.wingspan * 0.25
		w.transform = Transform3D(Basis(Vector3.BACK, side * dih), Vector3(x, spec.wing_y + absf(x) * tan(dih), spec.wing_ac_z + chord * 0.25))
		visual.add_child(w)

	var ht := MeshInstance3D.new()
	var htb := BoxMesh.new()
	htb.size = Vector3(spec.htail_span, 0.08, spec.htail_area / spec.htail_span)
	ht.mesh = htb
	ht.material_override = body_mat
	ht.position = Vector3(0, spec.htail_y, spec.htail_z)
	visual.add_child(ht)

	var vt := MeshInstance3D.new()
	var vtb := BoxMesh.new()
	vtb.size = Vector3(0.08, spec.vtail_height, spec.vtail_area / spec.vtail_height)
	vt.mesh = vtb
	vt.material_override = body_mat
	vt.position = Vector3(0, spec.vtail_y, spec.vtail_z)
	visual.add_child(vt)

	var canopy := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.35
	sph.height = 0.5
	canopy.mesh = sph
	canopy.material_override = glass
	canopy.transform = Transform3D(Basis().scaled(Vector3(1.0, 1.0, 2.2)), Vector3(0, 0.5, 0.2))
	visual.add_child(canopy)

	_prop_visual = Node3D.new()
	_prop_visual.position = Vector3(0, 0, nose_z - 0.1)
	visual.add_child(_prop_visual)
	for i in 3:
		var blade := MeshInstance3D.new()
		var bb := BoxMesh.new()
		bb.size = Vector3(0.18, spec.prop_diameter * 0.5, 0.05)
		blade.mesh = bb
		blade.material_override = dark
		var holder := Node3D.new()
		holder.rotation.z = TAU * i / 3.0
		blade.position = Vector3(0, spec.prop_diameter * 0.25, 0)
		holder.add_child(blade)
		_prop_visual.add_child(holder)
