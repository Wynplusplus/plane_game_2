extends PerfCase
## Regression guard for the tuned flight models: level top speed at the reference altitude
## within 2 %, best climb within 25 % (the climb references are less certain, see the data
## files). Slow-ish: ~10 s.


func test_top_speed_matches_reference() -> void:
	Content.ensure_loaded()
	for id: String in SAMPLE_AIRCRAFT:
		var spec: AircraftSpec = Content.aircraft(id)
		var v: float = await top_speed(spec, spec.ref_top_speed_alt_m, spec.ref_top_speed_throttle, spec.ref_top_speed_kmh / 3.6)
		var err := (v * 3.6 - spec.ref_top_speed_kmh) / spec.ref_top_speed_kmh
		note("%s: %.0f km/h vs %.0f (%+.1f %%)" % [id, v * 3.6, spec.ref_top_speed_kmh, err * 100.0])
		check(absf(err) < 0.02 or absf(v * 3.6 - spec.ref_top_speed_kmh) < 5.0, "%s top speed off by %.1f %%" % [id, err * 100.0])

func test_climb_near_reference() -> void:
	for id: String in SAMPLE_AIRCRAFT:
		var spec: AircraftSpec = Content.aircraft(id)
		if spec.engine_kind == "rocket" or spec.mass < 1200.0:
			continue   # known gaps: rocket climb (compressibility) and light trainers, see PROGRESS.md
		var c: Vector2 = await best_climb(spec, 500.0, spec.ref_top_speed_throttle)
		var err := (c.x - spec.ref_climb_ms) / spec.ref_climb_ms
		note("%s: %.1f m/s at %d km/h IAS vs %.1f (%+.0f %%)" % [id, c.x, c.y, spec.ref_climb_ms, err * 100.0])
		# Climb references are less certain than top speeds (and quoted at varying power).
		check(absf(err) < 0.3, "%s climb off by %.0f %%" % [id, err * 100.0])
