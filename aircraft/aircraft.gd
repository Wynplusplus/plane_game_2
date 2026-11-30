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
## The first engine (instruments, sound) and all engines (thrust, damage, repair).
var engine: PistonEngine3D
var engines: Array[PistonEngine3D] = []
## Instructor rudder gain with the player's "stronger rudder" setting (C: doubles the yaw
## response to small aim offsets without oscillating, see tests/test_instructor.gd).
const RUDDER_BOOST := 2.0
const PUSH_BOOST := 0.6
## Instructor response 0 / 0.5 / 1 -> gain scale 1/RESPONSE_RANGE / 1 / RESPONSE_RANGE.
const RESPONSE_RANGE := 1.6
var fuselage_drag: ParasiteDrag3D
var surfaces: Dictionary = {}
var visual: Node3D
var _propellers: Array[Node3D] = []
var _prop_discs: Array[Node3D] = []
var _prop_axis := Vector3.FORWARD
var weapons: Weapons
var damage: DamageModel
var gear: LandingGear
## Fuel (0..1 of the tank); burned at a rate proportional to power.
var fuel: float = 1.0
## Set when the aircraft is shot down (or crashes): pilot input is ignored from then on.
var destroyed: bool = false
var crashed: bool = false
var _gear_start_down := false
## Network client copy of an aircraft the server simulates: no local damage or crash
## decisions (they arrive from the server). Other players' replicas are also kinematic.
var replica: bool = false
var _pre_contact_velocity := Vector3.ZERO

## Destroyed (shot down) and crashed (hit the ground) notifications for the game rules.
signal shot_down(aircraft: Aircraft, attacker: Node, cause: String)
signal crashed_into_ground(aircraft: Aircraft, speed: float)

## Ground height under the aircraft, provided by the world (flat 0 until terrain exists).
var ground_height_func: Callable = func(_pos: Vector3) -> float: return 0.0
## Felt load factor along the aircraft's up axis, smoothed.
var g_load: float = 1.0

static func create(aircraft_spec: AircraftSpec, instructor_law := "chase", gear_down := false) -> Aircraft:
	var aircraft := Aircraft.new()
	aircraft.spec = aircraft_spec
	aircraft.law = instructor_law
	aircraft._gear_start_down = gear_down
	aircraft._build()
	return aircraft

## Instructor laws: "chase" = port of wt-mouse-aim (default), "legacy" = Plane Game 2's own.
const LAWS := ["chase", "legacy"]
var law: String = "chase"

## The active instructor (InstructorAssist or LegacyInstructorAssist; same interface, so
## untyped on purpose).
func instructor():
	return control.flight_assist

## Switches the instructor law in flight.
func set_law(new_law: String) -> void:
	law = new_law
	control.flight_assist = _make_instructor()

## Indicated airspeed in m/s.
func ias() -> float:
	return air_speed * sqrt(air_density / 1.225)

## Places the aircraft at rest on a runway (gear down, engine running, brakes off).
func start_on_ground(pos: Vector3, heading_dir: Vector3) -> void:
	var fwd := Vector3(heading_dir.x, 0.0, heading_dir.z).normalized()
	# Sit on the wheels: main gear on the ground, tail wheel down.
	var b := Basis.looking_at(fwd, Vector3.UP).rotated(Vector3.UP.cross(fwd).normalized(), deg_to_rad(-10.0))
	var lift := spec.fuselage_radius * spec.fuselage_height_ratio + 0.85 + LandingGear.WHEEL_RADIUS + 0.05
	global_transform = Transform3D(b, pos + Vector3(0, lift, 0))
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	pilot.aim_dir = fwd
	pilot.throttle = 0.0
	pilot.gear_down = true
	pilot.brake = 1.0  # parked; idle power would creep forward
	gear.set_down(true)
	uncommitted_last_linear_velocity = Vector3.ZERO
	g_load = 1.0

## Places the aircraft in flight. Call after it has been added to the tree.
func start_in_air(pos: Vector3, heading_dir: Vector3, speed: float) -> void:
	var fwd := Vector3(heading_dir.x, 0.0, heading_dir.z).normalized()
	global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), pos)
	linear_velocity = fwd * speed
	angular_velocity = Vector3.ZERO
	pilot.aim_dir = fwd
	pilot.throttle = 1.0
	pilot.gear_down = false
	gear.set_down(false)
	uncommitted_last_linear_velocity = linear_velocity
	g_load = 1.0

func can_fight() -> bool:
	return not destroyed and not crashed

## Projectile-system hook.
func on_bullet_hit(shape_index: int, preset: Dictionary, impact_speed: float, attacker: Node, _at: Vector3) -> void:
	if crashed or replica:
		return
	damage.apply_hit(shape_index, preset, impact_speed, attacker)

## Called by the damage model when the aircraft is shot down.
func on_destroyed(cause: String) -> void:
	destroyed = true
	damage.show_destroyed_smoke()
	shot_down.emit(self, damage.last_attacker, cause)

func _on_body_entered(body: Node) -> void:
	if crashed or replica or not (body is StaticBody3D):
		return
	# The contact arrives after the collision was resolved: judge it by the velocity of the
	# tick before.
	var speed := maxf(linear_velocity.length(), _pre_contact_velocity.length())
	# Touching down gently is handled by the landing rules (M5); anything harder is a crash.
	if speed > 25.0 or destroyed or absf(rad_to_deg(bank_angle)) > 30.0:
		if not destroyed:
			damage.mark_destroyed("crashed")
		apply_crash(speed)

## The crash itself (also replayed on network clients from the server's state).
func apply_crash(speed: float) -> void:
	if crashed:
		return
	crashed = true
	Effects.spawn_explosion(get_parent(), global_position, 1.6)
	visual.visible = false
	freeze = true
	crashed_into_ground.emit(self, speed)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_pre_contact_velocity = linear_velocity
	if destroyed:
		# Nobody is flying it any more.
		pilot.mouse_aim = false
		pilot.pitch = 0.0
		pilot.roll = 0.0
		pilot.yaw = 0.0
		pilot.throttle = 0.0
		pilot.fire_primary = false
	var assist = instructor()
	assist.instructor_enabled = pilot.mouse_aim
	assist.aim_direction = pilot.aim_dir
	assist.aim_active = pilot.aim_active
	if "yaw_gain_scale" in assist:
		assist.yaw_gain_scale = RUDDER_BOOST if pilot.rudder_boost else 1.0
	if "law_mode" in assist:
		assist.law_mode = "neural" if pilot.neural_aim else "chase"
	if "response_scale" in assist:
		assist.response_scale = pow(RESPONSE_RANGE, (clampf(pilot.response, 0.0, 1.0) - 0.5) * 2.0)
	# Stronger push: the instructor may use more of the negative-g range (C: 60 % of the
	# positive limit; real pilots and engines tolerated less, but it keeps nose-down control).
	assist.negative_g_limit = maxf(spec.negative_g_limit, PUSH_BOOST * spec.g_limit) if pilot.push_boost else spec.negative_g_limit
	# Highest ground along the next few seconds of flight path (terrain ahead, not just below).
	var ground := -INF
	for t: float in [0.0, 1.0, 2.0, 3.0, 4.5]:
		var at := global_position + Vector3(linear_velocity.x, 0.0, linear_velocity.z) * t
		ground = maxf(ground, ground_height_func.call(at))
	assist.ground_height = ground
	assist.sideslip = sideslip_angle
	control.set_control_input("pitch", pilot.pitch)
	control.set_control_input("yaw", pilot.yaw)
	control.set_control_input("roll", pilot.roll)
	# The addon's control chain clamps commands to 0..1 (ease()), so WEP travels on its own axis.
	control.set_control_input("throttle", minf(pilot.throttle, 1.0))
	control.set_control_input("boost", clampf((pilot.throttle - 1.0) / 0.1, 0.0, 1.0))
	control.set_control_input("flaps", pilot.flaps)
	gear.set_down(pilot.gear_down)
	gear.brake = pilot.brake
	fuselage_drag.extra_cda = 0.05 * (1.0 - damage.fraction("fuselage")) + gear.drag_area()
	var felt := (linear_acceleration - current_gravity).dot(global_basis.y) / 9.81
	if is_finite(felt):
		g_load = lerpf(g_load, felt, 0.15)
	var spin := minf(engine.throttle, 1.0) * 60.0 * delta + 5.0 * delta
	# At speed the blades would strobe: imported models swap in their blurred disc.
	var fast := not _prop_discs.is_empty() and engine.running and engine.throttle > 0.3
	for p in _propellers:
		if is_instance_valid(p):
			# Only the blades' own geometry fades: the disc is the blades' child node.
			if p is GeometryInstance3D and not _prop_discs.is_empty():
				(p as GeometryInstance3D).transparency = 1.0 if fast else 0.0
			p.rotate_object_local(p.get_meta("spin_axis", _prop_axis), spin)
	for d in _prop_discs:
		if is_instance_valid(d):
			d.visible = fast

# --- construction -----------------------------------------------------------------------

func _build() -> void:
	name = spec.id
	add_to_group("aircraft")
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

	var positions := spec.engine_positions()
	for i in positions.size():
		var e := PistonEngine3D.new()
		e.name = "Engine" if i == 0 else "Engine%d" % (i + 1)
		e.position = positions[i]
		e.kind = spec.engine_kind
		e.power_mil = spec.power_mil
		e.power_wep = spec.power_wep
		e.efficiency = spec.prop_efficiency
		e.static_speed = spec.prop_static_speed
		# Multi-engine aircraft mostly had handed or opposite torque effects: none (C).
		e.torque_factor = spec.prop_torque_factor if positions.size() == 1 else 0.0
		add_child(e)
		engines.append(e)
	engine = engines[0]

	damage = DamageModel.new()
	damage.name = "Damage"
	damage.setup(self)
	add_child(damage)
	_build_collision()
	_build_visual()
	weapons = Weapons.new()
	weapons.name = "Weapons"
	weapons.setup(self, spec)
	add_child(weapons)
	# Effects and sound (not in headless runs).
	if DisplayServer.get_name() != "headless":
		var vapor := VaporTrails.new()
		vapor.name = "Vapor"
		vapor.aircraft = self
		add_child(vapor)
		var audio := AircraftAudio.new()
		audio.name = "Audio"
		audio.aircraft = self
		add_child(audio)
	gear = LandingGear.new()
	gear.name = "Gear"
	gear.setup(self, _gear_start_down)
	add_child(gear)
	body_entered.connect(_on_body_entered)

func _make_control_config() -> AeroControlConfig:
	var config := AeroControlConfig.new()
	var axes: Array[AeroControlConfigAxis] = []
	for def: Array in [["pitch", -1.0, 1.0], ["yaw", -1.0, 1.0], ["roll", -1.0, 1.0], ["throttle", 0.0, 1.0], ["boost", 0.0, 1.0], ["flaps", 0.0, 1.0]]:
		var axis := AeroControlConfigAxis.new(def[0], def[1], def[2])
		axis.use_bindings = false
		axes.append(axis)
	config.axis_configs = axes
	return config

func _make_instructor() -> FlightAssist:
	if law == "legacy":
		var legacy := LegacyInstructorAssist.new()
		legacy.max_angular_rates = Vector3(spec.max_rates.x, 0.4, spec.max_rates.z)  # its tuning
		legacy.g_limit = spec.g_limit
		legacy.negative_g_limit = spec.negative_g_limit
		legacy.alpha_limit_deg = spec.alpha_limit_deg
		legacy.tuned_airspeed = spec.tuned_airspeed
		legacy.min_accounted_airspeed = spec.tuned_airspeed * 0.85
		return legacy
	var assist := InstructorAssist.new()
	assist.max_angular_rates = spec.max_rates
	assist.g_limit = spec.g_limit
	assist.negative_g_limit = spec.negative_g_limit
	assist.alpha_limit_deg = spec.alpha_limit_deg
	assist.tuned_airspeed = spec.tuned_airspeed
	# Below the tuning speed the dynamic-pressure scaling would raise the rate-loop gains.
	assist.min_accounted_airspeed = spec.tuned_airspeed * 0.85
	# Corner speed (lowest speed reaching the G limit) = clean stall speed * sqrt(g_limit),
	# stall speed from weight, wing area and clean CLmax at sea level.
	var stall_speed := sqrt(2.0 * spec.mass * 9.81 / (1.225 * spec.wing_area * spec.wing_cl_max))
	assist.corner_speed = stall_speed * sqrt(spec.g_limit)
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

## Hit zones: one collision shape per damageable part (also used for ground contact).
## The shape index order is registered with the damage model.
func _build_collision() -> void:
	var r := spec.fuselage_radius
	var hr := r * spec.fuselage_height_ratio
	var tail_z := maxf(spec.htail_z, spec.vtail_z) + 0.9
	_zone("engine", Vector3(2.0 * r, 2.0 * hr, 1.8), Vector3(0, 0, spec.engine_z + 0.6))
	_zone("fuel", Vector3(2.0 * r, 2.0 * hr, maxf(0.6, spec.canopy_z - 0.45 - (spec.engine_z + 1.5))), Vector3(0, 0, (spec.engine_z + 1.5 + spec.canopy_z - 0.45) * 0.5))
	_zone("pilot", Vector3(0.6, 0.8, 0.9), Vector3(0, 0.45, spec.canopy_z))
	# Rear fuselage tapers: a full-size forward half and a slimmer, higher aft half (so the
	# tail wheel, not the fuselage, carries the tail on the ground).
	var rear_start := spec.canopy_z + 0.45
	var mid := (rear_start + tail_z) * 0.5
	_zone("fuselage", Vector3(2.0 * r * 0.85, 2.0 * hr * 0.9, mid - rear_start), Vector3(0, 0.1, (rear_start + mid) * 0.5))
	_zone("fuselage", Vector3(2.0 * r * 0.55, hr * 0.8, tail_z - mid), Vector3(0, 0.3, (mid + tail_z) * 0.5))
	for part: String in ["wing_l_in", "wing_l_out", "wing_r_in", "wing_r_out"]:
		var s: LiftSurface3D = surfaces[part]
		_zone(part, Vector3(s.wing_config.span, 0.3, s.wing_config.chord), s.position)
	var h_chord := spec.htail_area / spec.htail_span
	_zone("htail", Vector3(spec.htail_span, 0.15, h_chord), Vector3(0, spec.htail_y, spec.htail_z))
	var v_chord := spec.vtail_area / spec.vtail_height
	_zone("vtail", Vector3(0.15, spec.vtail_height, v_chord), Vector3(0, spec.vtail_y, spec.vtail_z))

func _zone(part: String, size: Vector3, pos: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.name = "Hit_" + part
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = pos
	add_child(shape)
	damage.register_shape(part, pos)

func _build_visual() -> void:
	visual = ModelBuilder.build(spec)
	add_child(visual)
	_propellers.assign(visual.get_meta("propellers", []))
	_prop_discs.assign(visual.get_meta("prop_discs", []))
	_prop_axis = visual.get_meta("prop_axis", Vector3.FORWARD)
