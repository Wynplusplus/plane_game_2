class_name LandingGear
extends Node
## Tail-wheel landing gear made of the addon body's own VehicleWheel3D wheels (AeroBody3D is
## a VehicleBody3D): two main wheels ahead of the CG and a steerable tail wheel. Retracting
## removes the wheels; extended gear adds drag. Brakes on the main wheels.

const WHEEL_RADIUS := 0.36
const GEAR_CDA := 0.06            # m^2 extra drag area with the gear down (C)
const BRAKE_FORCE := 18.0

var aircraft: Aircraft
var down: bool = true
var wheels: Array[VehicleWheel3D] = []
var brake: float = 0.0

## Called while the aircraft is being built (before it enters the tree).
func setup(owner_aircraft: Aircraft, extended: bool) -> void:
	aircraft = owner_aircraft
	down = false
	if extended:
		_extend()

## Positions in the aircraft frame (origin = CG): main gear ahead of the CG and below the
## wing, tail wheel under the tailplane; sits the aircraft ~11 deg nose-up on the ground.
func wheel_positions() -> Array[Vector3]:
	var s := aircraft.spec
	var drop := s.fuselage_radius * s.fuselage_height_ratio + 0.85
	var third := Vector3(0, -s.fuselage_radius * 0.6, s.htail_z - 0.2)
	if s.nose_gear:
		third = Vector3(0, -drop + 0.1, -s.length * 0.36)
	return [Vector3(-s.main_gear_track * 0.5, -drop, s.main_gear_z), Vector3(s.main_gear_track * 0.5, -drop, s.main_gear_z), third]

func _extend() -> void:
	var pos := wheel_positions()
	for i in pos.size():
		var w := VehicleWheel3D.new()
		w.name = ["GearL", "GearR", "NoseWheel" if aircraft.spec.nose_gear else "TailWheel"][i]
		w.position = pos[i]
		var tail := i == 2
		w.wheel_radius = WHEEL_RADIUS * (0.55 if tail else 1.0)
		w.wheel_rest_length = 0.3 if not tail else 0.2
		w.suspension_travel = 0.25
		w.suspension_stiffness = 45.0 if not tail else 30.0
		w.suspension_max_force = aircraft.mass * 9.81 * 2.5
		w.damping_compression = 3.0
		w.damping_relaxation = 3.5
		w.wheel_friction_slip = 2.2 if not tail else 1.2
		w.wheel_roll_influence = 0.2
		w.use_as_steering = tail
		w.use_as_traction = false
		aircraft.add_child(w)
		wheels.append(w)
	down = true
	aircraft.fuselage_drag.extra_cda = maxf(aircraft.fuselage_drag.extra_cda, 0.0)

func _retract() -> void:
	for w in wheels:
		w.queue_free()
	wheels.clear()
	down = false

func set_down(extended: bool) -> void:
	if extended == down:
		return
	if extended:
		_extend()
	else:
		_retract()

## Wheels touching the ground.
func on_ground() -> bool:
	for w in wheels:
		if is_instance_valid(w) and w.is_in_contact():
			return true
	return false

func drag_area() -> float:
	return GEAR_CDA if down else 0.0

func _physics_process(_delta: float) -> void:
	if aircraft == null or not down:
		return
	# Steer with the actual rudder command (instructor or keys). The tail wheel sits behind
	# the CG: nose left (+yaw) needs the wheel turned the other way.
	var steer := -clampf(aircraft.get_control_command("yaw"), -1.0, 1.0) * deg_to_rad(25.0)
	if aircraft.spec.nose_gear:
		steer = -steer   # a nose wheel ahead of the CG turns the same way as the nose
	# VehicleBody3D pushes its own `steering` to every steering wheel each tick.
	aircraft.steering = steer
	for w in wheels:
		if not w.use_as_steering:
			w.brake = brake * BRAKE_FORCE
