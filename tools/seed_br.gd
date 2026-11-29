extends SceneTree
## Suggests a starting battle rating per aircraft from measured performance: level speed at
## 4 km, best climb near the ground, wing loading (turning) and burst damage per second.
## The suggestion is a starting point; the value in the aircraft file is set by hand (C) and
## the official matchmaker then adjusts it from match statistics.
##   godot --headless --path . --fixed-fps 120 -s res://tools/seed_br.gd -- [aircraft_id...]

## Weights (C): BR steps per unit, around a reference fighter of BR 3.7.
const REF := {"speed": 600.0, "climb": 15.5, "wing_load": 170.0, "dps": 1200.0}
const W := {"speed": 0.012, "climb": 0.1, "wing_load": -0.004, "dps": 0.0002}
const REF_BR := 3.7

func _initialize() -> void:
	_run.call_deferred()

static func burst_dps(spec: AircraftSpec) -> float:
	var dps := 0.0
	for g: Array in spec.guns:
		var p := Guns.get_preset(g[0])
		dps += (float(p.damage) + float(p.he)) * float(p.rpm) / 60.0
	return dps

func _run() -> void:
	var ids: Array = OS.get_cmdline_user_args()
	if ids.is_empty():
		ids = Array(Content.aircraft_ids())
	for id: String in ids:
		var spec: AircraftSpec = Content.aircraft(id)
		var perf := PerfCase.new()
		perf.tree = self
		var v: float = await perf.top_speed(spec, 4000.0, 1.0, spec.ref_top_speed_kmh / 3.6) * 3.6
		var c: Vector2 = await perf.best_climb(spec, 500.0, 1.0)
		var m := {"speed": v, "climb": c.x, "wing_load": spec.mass / spec.wing_area, "dps": burst_dps(spec)}
		var br := REF_BR
		for k: String in W:
			br += W[k] * (m[k] - REF[k])
		var suggested := AircraftSpec.round_br(br)
		print("%-14s speed %4.0f km/h  climb %4.1f m/s  wing load %3.0f kg/m2  dps %4.0f  -> BR %.1f (suggested %.1f, file %.1f)" % [
			id, m.speed, m.climb, m.wing_load, m.dps, br, suggested, spec.battle_rating])
	quit()
