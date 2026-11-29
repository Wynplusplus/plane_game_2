extends TestCase
## Scorecard for stopping aim moves (screen terms: + y = nose above the circle).

static func screen_err(aim: Vector3, nose: Vector3) -> Vector2:
	var cam := Basis.looking_at(aim, Vector3.UP)
	var n := nose * cam
	return Vector2(rad_to_deg(atan2(n.x, -n.z)), rad_to_deg(atan2(n.y, -n.z)))

var _best_so_far := -INF

func score(up_dps: float, side_dps: float, dur: float, speed: float) -> String:
	var ac := spawn(preload("res://aircraft/data/spitfire_mk5.gd").make(), 2000.0, speed)
	_best_so_far = -INF
	await run(1.0)
	var aim := Vector3.FORWARD
	var above := 0.0
	var below_after := 0.0
	var at_half := 0.0
	var at_one := 0.0
	var max_elev_swing := 0.0
	var lowest_before := 0.0
	var reversal := 0.0
	var crossed := false
	var last_elev := 0.0
	for i in int((dur + 1.5) * TICKS_PER_SECOND):
		if i < dur * TICKS_PER_SECOND and i % 2 == 0:
			var right := aim.cross(Vector3.UP).normalized()
			aim = aim.rotated(right, deg_to_rad(up_dps) * 2.0 / TICKS_PER_SECOND)
			aim = aim.rotated(Vector3.UP, -deg_to_rad(side_dps) * 2.0 / TICKS_PER_SECOND).normalized()
			ac.pilot.aim_dir = aim
		await tree.physics_frame
		var t := i / float(TICKS_PER_SECOND) - dur
		if t >= 0.0:
			var e := screen_err(aim, -ac.global_basis.z)
			if e.y >= 0.0:
				crossed = true
			if not crossed:
				# Approaching from below: does the nose move away (down) before arriving?
				if e.y < lowest_before:
					if lowest_before < 0.0 and t > 0.05:
						reversal = maxf(reversal, lowest_before - e.y)
				lowest_before = minf(lowest_before, e.y) if t < 0.05 else lowest_before
				if t >= 0.05:
					reversal = maxf(reversal, _best_so_far - e.y if _best_so_far > -INF else 0.0)
					_best_so_far = maxf(_best_so_far, e.y)
			above = maxf(above, e.y)
			if above > 0.2:
				below_after = maxf(below_after, -e.y)
			if absf(t - 0.5) < 0.005:
				at_half = e.length()
			if absf(t - 1.0) < 0.005:
				at_one = e.length()
			var elev: float = ac.instructor().control_command.x
			max_elev_swing = maxf(max_elev_swing, absf(elev - last_elev))
			last_elev = elev
	cleanup()
	return "up %2.0f side %2.0f: reversal-before %.2f, above %.2f, dip after %.2f, err@0.5s %.2f, err@1s %.2f" % [up_dps, side_dps, reversal, above, below_after, at_half, at_one]

## Run via a throwaway tests/test_zz_*.gd that extends this file and calls diag().
func diag() -> void:
	var lines := []
	for c: Array in [[20.0, 0.0, 0.6, 110.0], [30.0, 6.0, 1.5, 120.0], [30.0, 15.0, 1.5, 120.0], [10.0, 0.0, 1.0, 110.0], [60.0, 0.0, 0.5, 120.0], [60.0, 10.0, 0.8, 120.0], [45.0, 0.0, 1.0, 90.0]]:
		lines.append(await score(c[0], c[1], c[2], c[3]))
	note(" | ".join(lines))
