class_name PistonEngine3D
extends AeroInfluencer3D
## Piston engine + constant-speed propeller as a power-based thrust source.
##
## Power comes from (altitude, hp) tables for military and emergency power. Above the
## last table point the engine is past its full-throttle height and power falls with air
## density (Gagg-Ferrar: P/P1 = 1.132*sigma - 0.132, sigma relative to that point).
## Thrust = eta * P / sqrt(V^2 + Vs^2): eta*P/V at speed, a finite static thrust eta*P/Vs
## at standstill, and an effective efficiency of ~0.9*eta at typical climb speeds.

const HP_TO_W := 745.7
const IDLE_FRACTION := 0.05
const KGF := 9.80665

## "piston" (power tables in hp, propeller thrust), "jet" or "rocket" (tables hold static
## thrust in kgf). Jet thrust falls with air density (~sigma^0.8, C) and rises a little with
## ram (C); rocket thrust is independent of altitude and speed.
@export var kind: String = "piston"

@export var power_mil: PackedVector2Array
@export var power_wep: PackedVector2Array
@export var efficiency: float = 0.82
@export var static_speed: float = 40.0
@export var torque_factor: float = 0.0
## Propeller speed in rad/s, only used for the reaction torque and visuals.
@export var prop_omega: float = 140.0

## Coolant temperature model (simplified, C): settles toward a target set by power, WEP
## and airspeed (cooling) with a time constant; above the limit the engine takes damage,
## which reduces power and finally seizes it.
@export var temp_limit: float = 120.0
@export var temp_time_constant: float = 40.0
var temperature: float = 85.0
var wear: float = 0.0

var running: bool = true
## Damage multiplier on power (M3).
var power_scale: float = 1.0
var throttle: float = 0.0
var power_w: float = 0.0
var thrust_n: float = 0.0

static func sample_table(points: PackedVector2Array, x: float) -> float:
	if points.is_empty():
		return 0.0
	if x <= points[0].x:
		return points[0].y
	for i in range(1, points.size()):
		if x <= points[i].x:
			var a := points[i - 1]
			var b := points[i]
			return lerpf(a.y, b.y, (x - a.x) / (b.x - a.x))
	return points[points.size() - 1].y

## Horsepower at altitude for a throttle setting (1.0 = military, 1.1 = WEP).
func power_hp(alt: float, throttle_setting: float) -> float:
	var fraction := clampf(throttle_setting, 0.0, 1.0)
	var hp := _table_power(power_mil, alt)
	if throttle_setting > 1.0 and not power_wep.is_empty():
		hp = lerpf(hp, maxf(hp, _table_power(power_wep, alt)), clampf((throttle_setting - 1.0) / 0.1, 0.0, 1.0))
		fraction = 1.0
	return hp * lerpf(IDLE_FRACTION, 1.0, fraction)

func _table_power(table: PackedVector2Array, alt: float) -> float:
	var last := table[table.size() - 1]
	if alt <= last.x:
		return sample_table(table, alt)
	var units := get_node_or_null("/root/AeroUnits")
	if units == null:
		return last.y
	var sigma: float = units.get_density_at_altitude(alt) / units.get_density_at_altitude(last.x)
	return last.y * maxf(0.0, 1.132 * sigma - 0.132)

## Jet or rocket thrust (N) for a throttle setting at altitude and forward speed.
func reaction_thrust(alt: float, throttle_setting: float, forward_speed: float) -> float:
	var table := power_wep if throttle_setting > 1.0 and not power_wep.is_empty() else power_mil
	var kgf := sample_table(table, 0.0 if kind == "rocket" else alt)
	var t := kgf * KGF * lerpf(IDLE_FRACTION, 1.0, clampf(throttle_setting, 0.0, 1.0))
	if kind == "jet":
		var units := get_node_or_null("/root/AeroUnits")
		if units != null and table.size() < 2:
			t *= pow(units.get_density_at_altitude(alt) / 1.225, 0.8)
		t *= 1.0 + 0.0005 * maxf(forward_speed, 0.0)   # ram recovery (C)
	return t

func thrust_at(power: float, forward_speed: float) -> float:
	var v := maxf(forward_speed, 0.0)
	return efficiency * power / sqrt(v * v + static_speed * static_speed)

func _calculate_forces(substep_delta: float = 0.0) -> PackedVector3Array:
	var force_and_torque: PackedVector3Array = super._calculate_forces(substep_delta)
	throttle = get_control_command("throttle") + 0.1 * get_control_command("boost")
	power_w = 0.0
	if running:
		power_w = power_hp(altitude, throttle) * HP_TO_W * power_scale
	var forward := -global_basis.z
	var forward_speed := (-world_air_velocity).dot(forward)
	if kind == "piston":
		thrust_n = thrust_at(power_w, forward_speed)
	else:
		thrust_n = reaction_thrust(altitude, throttle, forward_speed) * power_scale if running else 0.0
		power_w = thrust_n * maxf(forward_speed, 0.0)
	_current_force = forward * thrust_n
	_current_torque = relative_position.cross(_current_force)
	# Reaction to a clockwise (seen from the cockpit) propeller rolls the aircraft left.
	_current_torque += global_basis.z * (power_w / prop_omega) * torque_factor
	force_and_torque[0] += _current_force
	force_and_torque[1] += _current_torque
	return force_and_torque

func temperature_target(power_fraction: float, boost: float, ias_kmh: float, alt: float) -> float:
	var ambient := 15.0 - 6.5 * minf(alt, 11000.0) / 1000.0
	var cooling := 15.0 * clampf((ias_kmh - 300.0) / 200.0, -1.0, 1.0)
	return 70.0 + 40.0 * power_fraction * power_fraction + 22.0 * boost - cooling + 0.3 * (ambient - 15.0)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if Engine.is_editor_hint() or aero_body == null:
		return
	var boost := clampf((throttle - 1.0) / 0.1, 0.0, 1.0)
	var ias_kmh := aero_body.air_speed * sqrt(aero_body.air_density / 1.225) * 3.6
	var target := 25.0
	if running:
		target = temperature_target(clampf(throttle, 0.0, 1.0), boost, ias_kmh, aero_body.altitude)
	temperature += (target - temperature) * minf(1.0, delta / temp_time_constant)
	if running and temperature > temp_limit:
		wear = minf(1.0, wear + (temperature - temp_limit) * 0.002 * delta)
		power_scale = 1.0 - 0.6 * wear
		if wear >= 1.0:
			running = false

func is_overriding_body_sleep() -> bool:
	return running and throttle > 0.0
