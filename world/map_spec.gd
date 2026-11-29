class_name MapSpec
extends RefCounted
## One battle map as data (content/<pack>/maps/<id>.json): terrain recipe, sea, airfields,
## ground targets, sky and spawn settings. TerrainWorld builds the map from it. The defaults
## are the original "coast" map. All values are range-checked when read from a file.

var id := "coast"
var display_name := "Channel Coast"
var description := ""
var pack_dir := ""                 # folder of the pack (for the heightmap image)

# Size and grid: the render mesh, collision and ground_height() share the grid.
var size := 32000.0                # m, square map centred on the origin
var grid := 256                    # cells per side

# Terrain from noise (C: chosen for looks and flyable valleys).
var seed_value := 1946
var frequency := 0.00012
var octaves := 5
var hill_height := 1300.0          # m, height of the highest hills above base_offset
var hill_exponent := 1.8           # >1 flattens lowlands and sharpens peaks
var base_offset := -120.0          # m, added to all terrain (below 0 = lakes and sea)
var detail_frequency := 0.0011
var detail_height := 25.0
# Optional valley: a band along an axis where the hills are scaled down.
var valley_axis := ""              # "", "x" (band along x, centred on z=0) or "z"
var valley_width := 6000.0         # m, half width of the flat floor
var valley_floor := 0.25           # hill scale on the valley floor
# Optional heightmap image (grey PNG in the pack): replaces the noise hills.
var heightmap := ""
var heightmap_min := 0.0
var heightmap_max := 1500.0

# Sea: a coast running across the map; the sea lies toward `coast`.
var coast := "north"               # none, north (-z), south (+z), west (-x), east (+x)
var coast_from := -0.5             # fractions of the size along the coast axis: all sea before
var coast_to := -0.18              # ... and all land after
var sea_depth := -80.0

## {team, center: Vector3, heading: Vector3, length, width, aa_guns, aa_radius}
var airfields: Array[Dictionary] = [
	{"team": 0, "center": Vector3(-11000, 60, 2000), "heading": Vector3(0, 0, -1), "length": 1400.0, "width": 45.0, "aa_guns": 4, "aa_radius": 650.0},
	{"team": 1, "center": Vector3(11000, 60, -2000), "heading": Vector3(0, 0, 1), "length": 1400.0, "width": 45.0, "aa_guns": 4, "aa_radius": 650.0},
]

# Ground targets: groups near each side's front line, plus any placed by hand.
var unit_seed := 77
var groups_per_team := 3
var front := 0.35                  # fraction of the way from own field to the enemy field
var group_spread := Vector2(1500, 3000)
var placed_units: Array[Dictionary] = []   # {team, type, x, z}

# Sky.
var clouds := 160
var cloud_base := 1600.0
var cloud_top := 2600.0
var sun_elevation := 48.0
var sun_azimuth := 35.0
var fog_density := 0.000035

# Air start: distance from the own field toward the enemy, altitude.
var air_spawn_distance := 5500.0
var air_spawn_altitude := 2200.0
var bounds_margin := 1000.0

const UNIT_TYPES := ["truck", "tank", "pillbox"]

static func heading_from_deg(deg: float) -> Vector3:
	return Vector3(sin(deg_to_rad(deg)), 0.0, -cos(deg_to_rad(deg)))

static func heading_to_deg(v: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(v.x, -v.z)), 360.0)

func to_dict() -> Dictionary:
	return {
		"id": id, "display_name": display_name, "description": description,
		"size": size, "grid": grid,
		"terrain": {"seed": seed_value, "frequency": frequency, "octaves": octaves, "hill_height": hill_height,
			"hill_exponent": hill_exponent, "base_offset": base_offset, "detail_frequency": detail_frequency,
			"detail_height": detail_height, "valley_axis": valley_axis, "valley_width": valley_width,
			"valley_floor": valley_floor, "heightmap": heightmap, "heightmap_min": heightmap_min,
			"heightmap_max": heightmap_max},
		"sea": {"coast": coast, "from": coast_from, "to": coast_to, "depth": sea_depth},
		"airfields": airfields.map(func(a): return {"team": a.team, "x": a.center.x, "z": a.center.z,
			"height": a.center.y, "heading_deg": heading_to_deg(a.heading), "length": a.length,
			"width": a.width, "aa_guns": a.aa_guns, "aa_radius": a.aa_radius}),
		"ground_units": {"seed": unit_seed, "groups_per_team": groups_per_team, "front": front,
			"spread": [group_spread.x, group_spread.y], "placed": placed_units.duplicate(true)},
		"sky": {"clouds": clouds, "cloud_base": cloud_base, "cloud_top": cloud_top,
			"sun_elevation_deg": sun_elevation, "sun_azimuth_deg": sun_azimuth, "fog_density": fog_density},
		"spawn": {"air_distance": air_spawn_distance, "air_altitude": air_spawn_altitude, "bounds_margin": bounds_margin},
	}

## Builds a map from a data-file dictionary. Problems go to `errors`; returns null if any.
static func from_dict(d: Dictionary, errors: Array[String]) -> MapSpec:
	var m := MapSpec.new()
	var r := _Reader.new(errors)
	var n0 := errors.size()
	r.only(d, "", ["id", "display_name", "description", "size", "grid", "terrain", "sea", "airfields", "ground_units", "sky", "spawn"])
	m.id = r.text(d, "id", m.id, 48)
	if not m.id.is_valid_identifier():
		errors.append("id: must be an identifier (letters, digits, _)")
	m.display_name = r.text(d, "display_name", m.display_name, 48)
	m.description = r.text(d, "description", "", 600)
	m.size = r.num(d, "size", m.size, 8000.0, 48000.0)
	m.grid = int(r.num(d, "grid", m.grid, 64, 512, true))

	var t: Dictionary = r.section(d, "terrain")
	r.only(t, "terrain.", ["seed", "frequency", "octaves", "hill_height", "hill_exponent", "base_offset", "detail_frequency",
		"detail_height", "valley_axis", "valley_width", "valley_floor", "heightmap", "heightmap_min", "heightmap_max"])
	m.seed_value = int(r.num(t, "seed", m.seed_value, 0, 2147483647, true))
	m.frequency = r.num(t, "frequency", m.frequency, 0.00001, 0.01)
	m.octaves = int(r.num(t, "octaves", m.octaves, 1, 8, true))
	m.hill_height = r.num(t, "hill_height", m.hill_height, 0.0, 4000.0)
	m.hill_exponent = r.num(t, "hill_exponent", m.hill_exponent, 0.3, 4.0)
	m.base_offset = r.num(t, "base_offset", m.base_offset, -1000.0, 2000.0)
	m.detail_frequency = r.num(t, "detail_frequency", m.detail_frequency, 0.0001, 0.05)
	m.detail_height = r.num(t, "detail_height", m.detail_height, 0.0, 200.0)
	m.valley_axis = r.choice(t, "valley_axis", "", ["", "x", "z"])
	m.valley_width = r.num(t, "valley_width", m.valley_width, 0.0, 24000.0)
	m.valley_floor = r.num(t, "valley_floor", m.valley_floor, 0.0, 1.0)
	m.heightmap = r.text(t, "heightmap", "", 64)
	if m.heightmap != "" and (not m.heightmap.is_valid_filename() or not m.heightmap.to_lower().ends_with(".png")):
		errors.append("terrain.heightmap: a .png file name in the pack's maps folder")
	m.heightmap_min = r.num(t, "heightmap_min", m.heightmap_min, -1000.0, 5000.0)
	m.heightmap_max = r.num(t, "heightmap_max", m.heightmap_max, -1000.0, 5000.0)

	var s: Dictionary = r.section(d, "sea")
	r.only(s, "sea.", ["coast", "from", "to", "depth"])
	m.coast = r.choice(s, "coast", m.coast, ["none", "north", "south", "west", "east"])
	m.coast_from = r.num(s, "from", m.coast_from, -0.5, 0.5)
	m.coast_to = r.num(s, "to", m.coast_to, -0.5, 0.5)
	m.sea_depth = r.num(s, "depth", m.sea_depth, -1000.0, -1.0)
	if m.coast_to <= m.coast_from:
		errors.append("sea: \"to\" must be greater than \"from\"")

	var half := m.size * 0.5
	if d.has("airfields"):
		var list: Variant = d.airfields
		if not (list is Array and list.size() >= 2 and list.size() <= 8):
			errors.append("airfields: 2 to 8 airfields")
		else:
			m.airfields = []
			for a: Variant in list:
				if not a is Dictionary:
					errors.append("airfields: each must be an object")
					continue
				r.only(a, "airfields.", ["team", "x", "z", "height", "heading_deg", "length", "width", "aa_guns", "aa_radius"])
				var length := r.num(a, "length", 1400.0, 500.0, 4000.0)
				var x := r.num(a, "x", 0.0, -half + length, half - length)
				var z := r.num(a, "z", 0.0, -half + length, half - length)
				m.airfields.append({"team": int(r.num(a, "team", 0, 0, 1, true)),
					"center": Vector3(x, r.num(a, "height", 60.0, 1.0, 3000.0), z),
					"heading": heading_from_deg(r.num(a, "heading_deg", 0.0, -360.0, 360.0)),
					"length": length, "width": r.num(a, "width", 45.0, 15.0, 150.0),
					"aa_guns": int(r.num(a, "aa_guns", 4, 0, 16, true)), "aa_radius": r.num(a, "aa_radius", 650.0, 100.0, 3000.0)})
			for team in 2:
				if not m.airfields.any(func(af): return af.team == team):
					errors.append("airfields: team %d has no airfield" % team)

	var g: Dictionary = r.section(d, "ground_units")
	r.only(g, "ground_units.", ["seed", "groups_per_team", "front", "spread", "placed"])
	m.unit_seed = int(r.num(g, "seed", m.unit_seed, 0, 2147483647, true))
	m.groups_per_team = int(r.num(g, "groups_per_team", m.groups_per_team, 0, 12, true))
	m.front = r.num(g, "front", m.front, 0.05, 0.95)
	if g.has("spread"):
		var sp: Variant = g.spread
		if sp is Array and sp.size() == 2 and sp.all(func(v): return (v is float or v is int) and float(v) >= 0.0 and float(v) <= 10000.0):
			m.group_spread = Vector2(sp[0], sp[1])
		else:
			errors.append("ground_units.spread: [x, z] in 0..10000 m")
	if g.has("placed"):
		var pl: Variant = g.placed
		if not (pl is Array and pl.size() <= 200):
			errors.append("ground_units.placed: up to 200 units")
		else:
			for u: Variant in pl:
				if not u is Dictionary:
					errors.append("ground_units.placed: each must be an object")
					continue
				r.only(u, "ground_units.placed.", ["team", "type", "x", "z"])
				m.placed_units.append({"team": int(r.num(u, "team", 0, 0, 1, true)), "type": r.choice(u, "type", "truck", UNIT_TYPES),
					"x": r.num(u, "x", 0.0, -half, half), "z": r.num(u, "z", 0.0, -half, half)})

	var k: Dictionary = r.section(d, "sky")
	r.only(k, "sky.", ["clouds", "cloud_base", "cloud_top", "sun_elevation_deg", "sun_azimuth_deg", "fog_density"])
	m.clouds = int(r.num(k, "clouds", m.clouds, 0, 600, true))
	m.cloud_base = r.num(k, "cloud_base", m.cloud_base, 300.0, 9000.0)
	m.cloud_top = r.num(k, "cloud_top", m.cloud_top, 300.0, 10000.0)
	m.sun_elevation = r.num(k, "sun_elevation_deg", m.sun_elevation, 5.0, 90.0)
	m.sun_azimuth = r.num(k, "sun_azimuth_deg", m.sun_azimuth, -360.0, 360.0)
	m.fog_density = r.num(k, "fog_density", m.fog_density, 0.0, 0.001)

	var sp2: Dictionary = r.section(d, "spawn")
	r.only(sp2, "spawn.", ["air_distance", "air_altitude", "bounds_margin"])
	m.air_spawn_distance = r.num(sp2, "air_distance", m.air_spawn_distance, 0.0, 20000.0)
	m.air_spawn_altitude = r.num(sp2, "air_altitude", m.air_spawn_altitude, 300.0, 8000.0)
	m.bounds_margin = r.num(sp2, "bounds_margin", m.bounds_margin, 0.0, 5000.0)
	return m if errors.size() == n0 else null

## Small helper that reads typed, range-checked values and records problems.
class _Reader:
	var errors: Array[String]
	func _init(errs: Array[String]) -> void:
		errors = errs
	func only(d: Dictionary, prefix: String, keys: Array) -> void:
		for key: Variant in d:
			if not (key is String and ((key as String).begins_with("_") or key in keys)):
				errors.append("%s%s: unknown field" % [prefix, key])
	func section(d: Dictionary, key: String) -> Dictionary:
		var v: Variant = d.get(key, {})
		if not v is Dictionary:
			errors.append("%s: expected an object" % key)
			return {}
		return v
	func num(d: Dictionary, key: String, default: float, lo: float, hi: float, whole := false) -> float:
		if not d.has(key):
			return default
		var v: Variant = d[key]
		if not (v is float or v is int) or is_nan(float(v)) or float(v) < lo or float(v) > hi or (whole and float(v) != floorf(float(v))):
			errors.append("%s: expected a %s in %s..%s" % [key, "whole number" if whole else "number", lo, hi])
			return default
		return float(v)
	func text(d: Dictionary, key: String, default: String, max_len: int) -> String:
		if not d.has(key):
			return default
		var v: Variant = d[key]
		if not (v is String and (v as String).length() <= max_len):
			errors.append("%s: expected text up to %d characters" % [key, max_len])
			return default
		return v
	func choice(d: Dictionary, key: String, default: String, options: Array) -> String:
		if not d.has(key):
			return default
		if not d[key] in options:
			errors.append("%s: one of %s" % [key, options])
			return default
		return d[key]
