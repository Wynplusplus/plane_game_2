extends SceneTree
## Suggests fuselage_cda for each aircraft so its level top speed matches the reference:
## the excess power at the reference speed is converted into the extra drag area that
## would cancel it, iterated a few times.
##   godot --headless --path . --fixed-fps 120 -s res://tools/tune_drag.gd -- [aircraft_id...]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = ["spitfire_mk5", "bf109_f4", "p51d"]
	for id: String in ids:
		var spec: AircraftSpec = load("res://aircraft/data/%s.gd" % id).make()
		var perf := PerfCase.new()
		perf.tree = self
		var v := spec.ref_top_speed_kmh / 3.6
		var alt := spec.ref_top_speed_alt_m
		var rho: float = root.get_node("AeroUnits").get_density_at_altitude(alt)
		var q := 0.5 * rho * v * v
		for i in 4:
			var ps: float = await perf.excess_power(spec, alt, v, spec.ref_top_speed_throttle)
			spec.fuselage_cda += ps * spec.mass * 9.81 / (v * q)
		print("%s: fuselage_cda = %.3f" % [id, spec.fuselage_cda])
	quit()
