extends SceneTree
## Suggests fuselage_cda for each aircraft so its level top speed matches the reference:
## the excess power at the reference speed is converted into the extra drag area that
## would cancel it, iterated a few times.
##   godot --headless --path . --fixed-fps 120 -s res://tools/tune_drag.gd -- [--write] [aircraft_id...]
## --write stores the result in content/core/aircraft/<id>.json (and marks it "_tuned").
## "SHORT" means the engine can't reach the reference speed even with a small drag area:
## the power or reference data of that aircraft needs a look.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	var write := "--write" in ids
	ids.erase("--write")
	if ids.is_empty():
		ids = Array(Content.aircraft_ids())
	for id: String in ids:
		var spec: AircraftSpec = Content.aircraft(id)
		var perf := PerfCase.new()
		perf.tree = self
		var v := spec.ref_top_speed_kmh / 3.6
		var alt := spec.ref_top_speed_alt_m
		var rho: float = root.get_node("AeroUnits").get_density_at_altitude(alt)
		var q := 0.5 * rho * v * v
		var short := false
		for i in 5:
			var ps: float = await perf.excess_power(spec, alt, v, spec.ref_top_speed_throttle)
			spec.fuselage_cda += ps * spec.mass * 9.81 / (v * q)
			if spec.fuselage_cda < 0.03:
				spec.fuselage_cda = 0.03
				short = true
		print("%s: fuselage_cda = %.3f%s" % [id, spec.fuselage_cda, "  SHORT" if short else ""])
		if write:
			var path := "res://content/core/aircraft/%s.json" % id
			var text := FileAccess.get_file_as_string(path)
			var re := RegEx.create_from_string("\"fuselage_cda\": [0-9.eE+-]+,")
			text = re.sub(text, "\"fuselage_cda\": %.3f,%s" % [spec.fuselage_cda, "" if text.contains("\"_tuned\"") else " \"_tuned\": true,"])
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_string(text)
			f.close()
	quit()
