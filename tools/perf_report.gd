extends SceneTree
## Prints a performance report for one or all aircraft:
##   godot --headless --path . --fixed-fps 120 -s res://tools/perf_report.gd -- [aircraft_id]

const AIRCRAFT := ["spitfire_mk5", "bf109_f4", "p51d"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var ids: Array = args if args.size() > 0 else AIRCRAFT
	for id: String in ids:
		var path := "res://aircraft/data/%s.gd" % id
		if not ResourceLoader.exists(path):
			continue
		var spec: AircraftSpec = load(path).make()
		var perf := PerfCase.new()
		perf.tree = self
		print("== %s (%s)" % [spec.display_name, id])
		var ref_alt := spec.ref_top_speed_alt_m
		for alt: float in [0.0, 2000.0, ref_alt, 8000.0]:
			var v_mil: float = await perf.top_speed(spec, alt, 1.0, spec.ref_top_speed_kmh / 3.6)
			var v_wep: float = await perf.top_speed(spec, alt, 1.1, spec.ref_top_speed_kmh / 3.6)
			print("  top speed @ %5.0f m: %4.0f km/h (mil)  %4.0f km/h (WEP)" % [alt, v_mil * 3.6, v_wep * 3.6])
		print("  reference: %.0f km/h @ %.0f m" % [spec.ref_top_speed_kmh, ref_alt])
		for alt: float in [500.0, 3000.0, 6000.0]:
			var c: Vector2 = await perf.best_climb(spec, alt, 1.0)
			print("  best climb @ %4.0f m: %4.1f m/s at %3.0f km/h IAS (mil)" % [alt, c.x, c.y])
		print("  reference climb: %.1f m/s" % spec.ref_climb_ms)
	quit()
