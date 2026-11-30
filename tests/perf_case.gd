class_name PerfCase
extends TestCase
## Flight-test primitives built on specific excess power Ps = d/dt (h + V^2 / 2g):
## Ps(V) = 0 gives the level top speed, max Ps over V gives the best climb rate.
## Each sample flies the aircraft level for a few seconds with an altitude hold on the aim.

const SETTLE := 3.0
const MEASURE := 1.0

static func energy_height(ac: Aircraft) -> float:
	return ac.altitude + ac.linear_velocity.length_squared() / 19.62

## Aims to hold `alt` in a level flight path (PI on altitude, D on vertical speed).
func _hold_altitude(ac: Aircraft, alt: float, state: Dictionary) -> void:
	var err := alt - ac.altitude
	state.i = clampf(state.get("i", 0.0) + err / TICKS_PER_SECOND, -200.0, 200.0)
	var angle := clampf(0.004 * err + 0.0008 * state.i - 0.03 * ac.linear_velocity.y, -0.15, 0.15)
	# Fixed heading: an aim derived from the aircraft's own velocity would close a positive
	# feedback loop through the instructor's aim-rate feed-forward.
	if not state.has("heading"):
		state.heading = Vector3(ac.linear_velocity.x, 0, ac.linear_velocity.z).normalized()
	var h: Vector3 = state.heading
	ac.pilot.aim_dir = h * cos(angle) + Vector3.UP * sin(angle)

## Specific excess power (m/s) at true airspeed `tas` (m/s), altitude `alt`, throttle.
func excess_power(spec: AircraftSpec, alt: float, tas: float, throttle: float) -> float:
	var ac := spawn(spec, alt, tas)
	ac.pilot.throttle = throttle
	var state := {}
	var hold := func() -> void: _hold_altitude(ac, alt, state)
	# Start trimmed-ish: put the nose at the 1 g angle of attack straight away.
	await run(SETTLE, hold)
	var e0 := energy_height(ac)
	await run(MEASURE, hold)
	var ps := (energy_height(ac) - e0) / MEASURE
	cleanup()
	return ps

## Level top speed (TAS m/s): secant search on Ps(V) = 0.
func top_speed(spec: AircraftSpec, alt: float, throttle: float, guess: float) -> float:
	var v0 := guess * 0.95
	var v1 := guess * 1.03
	var p0: float = await excess_power(spec, alt, v0, throttle)
	var p1: float = await excess_power(spec, alt, v1, throttle)
	for i in 6:
		if absf(p1 - p0) < 1e-4:
			break
		var v2 := clampf(v1 - p1 * (v1 - v0) / (p1 - p0), v1 * 0.85, v1 * 1.15)
		v0 = v1
		p0 = p1
		v1 = v2
		p1 = await excess_power(spec, alt, v1, throttle)
		if absf(p1) < 0.05:
			break
	return v1

## Best climb rate (m/s) and its IAS (km/h) at altitude, scanning IAS.
func best_climb(spec: AircraftSpec, alt: float, throttle: float) -> Vector2:
	var best := Vector2(-INF, 0)
	var sigma: float = tree.root.get_node("AeroUnits").get_density_at_altitude(alt) / 1.225
	# Scan from ~1.3x the stall speed to 85 % of the top speed (as IAS), 12 points.
	var stall := sqrt(2.0 * spec.mass * 9.81 / (1.225 * spec.wing_area * spec.wing_cl_max))
	var lo_kmh := maxf(100.0, stall * 1.25 * 3.6)
	var hi_kmh := maxf(lo_kmh + 40.0, minf(spec.ref_top_speed_kmh * 0.85 * sqrt(sigma), 750.0))
	for k in 12:
		var ias_kmh := lerpf(lo_kmh, hi_kmh, k / 11.0)
		var tas := ias_kmh / 3.6 / sqrt(sigma)
		var ps: float = await excess_power(spec, alt, tas, throttle)
		if ps > best.x:
			best = Vector2(ps, ias_kmh)
	return best
