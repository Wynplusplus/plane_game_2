extends TestCase
## Regression on real mouse input recorded in the game (F8). Each case replays the window
## around a moment the user reported (2.5 s before to 1.0 s after) - long replays drift
## chaotically from the recorded flight, so whole-recording metrics are too noisy to test.
## Symptom checked: "the nose drops just before reaching the aim". Checked against the legacy
## law (Plane Game 2's own, which these fixes went into); the wt-mouse-aim port's numbers are in
## its scorecard (tests/chase_scorecard.gd).

const CASES := [
	# Quick small aim bursts: hard rudder rolled the aircraft, banked rudder moved the nose
	# diagonally (fixed by softer rudder gains).
	["fine_aim_bursts_1.csv", 8.7],
	["fine_aim_bursts_2.csv", 14.5],
	# ~100 deg of bank closing on a still aim: swing term drowned out gravity, yaw loop
	# pinned top rudder, ailerons reversed near the stall (coordinated yaw, roll priority).
	["steep_turn_rudder_drop.csv", 3.8],
	# ~95 deg of bank, roll-out came too late and the nose overshot below (roll lead).
	["steep_turn_rollout.csv", 3.6],
	# Same at ~90 deg of bank, flown after the roll lead: ailerons reversed near the stall
	# (control surfaces were modelled as angle of attack) and a fast body-axis roll-out
	# turned AoA into 13 deg of sideslip (camber control model, stability-axis roll).
	["steep_turn_rollout_2.csv", 3.3],
	# 70 deg dive, aim nearly on the nose: the instructor slowly rolled the aircraft from
	# inverted toward "wings level", which only disturbed the nose (no levelling in steep
	# climbs/dives).
	["steep_dive_roll.csv", 6.2],
]

func test_reported_moments() -> void:
	for c: Array in CASES:
		var path := ProjectSettings.globalize_path("res://tests/fixtures/" + c[0])
		var t: float = c[1]
		var s: Dictionary = await FlightReplay.score(tree, path, maxf(0.0, t - 2.5), t + 1.0, "legacy")
		note(FlightReplay.describe("%s@%.1f" % [c[0], t], s))
		if not check(s.ok and s.ticks > 0, "%s@%.1f: no fine-aim data" % [c[0], t]):
			continue
		check(s.worst_drop < 1.0, "%s@%.1f: nose dropped %.1f deg below the aim" % [c[0], t, s.worst_drop])
		# 20 %: with effective ailerons, quick flicks make real rolls and the rudder follows
		# briefly (open item: jitter). Steep banks need top rudder at the stop for moments.
		check(s.rudder_sat < 0.2, "%s@%.1f: rudder at the stops %.0f%%" % [c[0], t, 100.0 * s.rudder_sat])
