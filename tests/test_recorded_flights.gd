extends TestCase
## Regression on real mouse input recorded in the game (F8): quick small aim bursts.
## User feedback that produced these: the nose "ruddered down" just before reaching the
## aim (hard rudder rolled the aircraft through dihedral; banked rudder moves the nose
## diagonally). Fixtures in tests/fixtures/.

const FIXTURES := ["res://tests/fixtures/fine_aim_bursts_1.csv", "res://tests/fixtures/fine_aim_bursts_2.csv"]

func test_fine_aim_bursts() -> void:
	for path: String in FIXTURES:
		var s: Dictionary = await FlightReplay.score(tree, ProjectSettings.globalize_path(path))
		note(FlightReplay.describe(path, s))
		if not check(s.ok, "%s did not load" % path):
			continue
		check(s.dropping < 0.002, "nose drops below the aim %.1f%% of fine aim" % (100.0 * s.dropping))
		check(s.rudder_sat < 0.06, "rudder at the stops %.0f%% of fine aim" % (100.0 * s.rudder_sat))
		check(s.err_rms < 3.0, "nose error rms %.2f deg" % s.err_rms)
