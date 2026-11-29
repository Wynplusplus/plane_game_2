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
		# 8 %: steep banks legitimately need top rudder at the stop for moments.
		check(s.rudder_sat < 0.08, "rudder at the stops %.0f%% of fine aim" % (100.0 * s.rudder_sat))
		check(s.err_rms < 3.0, "nose error rms %.2f deg" % s.err_rms)

func test_steep_turn_no_nose_drop() -> void:
	# Recorded: at ~100 deg of bank closing on the aim, the nose dropped 5 deg below it.
	# Causes: the swing term drowned out gravity until the last degrees, the yaw loop pinned
	# full top rudder against the turn's natural yaw, and near the stall the ailerons
	# reversed while pulling. Replays the 4 s around that moment.
	var path := ProjectSettings.globalize_path("res://tests/fixtures/steep_turn_rudder_drop.csv")
	var s: Dictionary = await FlightReplay.score(tree, path, 1.3, 5.3)
	note(FlightReplay.describe("steep_turn_rudder_drop.csv@3.8", s))
	if check(s.ok, "fixture did not load"):
		check(s.worst_drop < 1.0, "nose dropped %.1f deg below the aim" % s.worst_drop)
