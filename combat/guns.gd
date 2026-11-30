class_name Guns
extends RefCounted
## Gun and ammunition presets. Public figures (A) where widely published, otherwise
## estimates (C). Ballistic drag uses a = -k * |v| * v with k = rho * Cd * A / (2 m) at sea
## level, scaled with air density in flight.
##   damage   - hit points removed by a hit at muzzle velocity (kinetic, scales with v^2)
##   he       - extra hit points from the explosive filler (does not scale with speed)

const PRESETS := {
	# Hispano Mk II 20 mm: 880 m/s, ~650 rpm, 130 g projectile (A); HE share (C).
	"hispano_20": {"name": "Hispano 20 mm", "caliber": 20.0, "muzzle_velocity": 880.0, "rpm": 650.0,
		"mass": 0.130, "cd": 0.35, "damage": 28.0, "he": 22.0, "tracer_every": 3, "group": "cannon"},
	# Browning .303 Mk II: 745 m/s, ~1150 rpm, 11.3 g (A).
	"browning_303": {"name": "Browning .303", "caliber": 7.7, "muzzle_velocity": 745.0, "rpm": 1150.0,
		"mass": 0.0113, "cd": 0.30, "damage": 5.0, "he": 0.0, "tracer_every": 5, "group": "mg"},
	# MG 151/20 (Minengeschoss): ~805 m/s, ~700 rpm, 92 g, large HE fill (A/C).
	"mg151_20": {"name": "MG 151/20", "caliber": 20.0, "muzzle_velocity": 805.0, "rpm": 700.0,
		"mass": 0.092, "cd": 0.38, "damage": 18.0, "he": 38.0, "tracer_every": 3, "group": "cannon"},
	# MG 17 7.92 mm: ~855 m/s, ~1100 rpm synchronised, 11.5 g (A/C).
	"mg17": {"name": "MG 17", "caliber": 7.92, "muzzle_velocity": 855.0, "rpm": 1100.0,
		"mass": 0.0115, "cd": 0.30, "damage": 5.0, "he": 0.0, "tracer_every": 5, "group": "mg"},
	# M2 .50 (AN/M2): ~870 m/s, ~800 rpm, 45.8 g (A).
	"m2_50": {"name": "M2 .50", "caliber": 12.7, "muzzle_velocity": 870.0, "rpm": 800.0,
		"mass": 0.0458, "cd": 0.30, "damage": 14.0, "he": 0.0, "tracer_every": 5, "group": "mg"},
	# Light AA (generic 20 mm flak): ~900 m/s, ~420 rpm effective, HE (C).
	"light_aa": {"name": "20 mm flak", "caliber": 20.0, "muzzle_velocity": 900.0, "rpm": 420.0,
		"mass": 0.12, "cd": 0.35, "damage": 16.0, "he": 22.0, "tracer_every": 2, "group": "aa"},
}

## Drag constant k (1/m) at sea level for a preset.
static func drag_k(p: Dictionary) -> float:
	var area := PI * pow(p.caliber * 0.001 * 0.5, 2)
	return 1.225 * p.cd * area / (2.0 * p.mass)

## Gun types added by content packs (content/<pack>/guns/<id>.json), validated on load.
static var extra: Dictionary = {}

static func has_preset(id: String) -> bool:
	return PRESETS.has(id) or extra.has(id)

static func get_preset(id: String) -> Dictionary:
	return extra[id] if extra.has(id) else PRESETS[id]

## Allowed ranges for pack-defined guns: [min, max] per field.
const FIELD_LIMITS := {
	"caliber": [5.0, 80.0], "muzzle_velocity": [300.0, 1200.0], "rpm": [20.0, 2000.0],
	"mass": [0.003, 4.0], "cd": [0.1, 1.0], "damage": [0.0, 400.0], "he": [0.0, 400.0],
	"tracer_every": [0, 20],
}

## Builds a gun preset from a data file; problems go to `errors`, returns {} if any.
static func parse_preset(d: Dictionary, errors: Array[String]) -> Dictionary:
	var n0 := errors.size()
	var p := {}
	var gname: Variant = d.get("name")
	if not (gname is String and gname.length() > 0 and gname.length() <= 40):
		errors.append("name: 1-40 characters")
	p.name = gname
	var group: Variant = d.get("group")
	if not group in ["mg", "cannon"]:
		errors.append("group: \"mg\" or \"cannon\"")
	p.group = group
	for f: String in FIELD_LIMITS:
		var v: Variant = d.get(f)
		var lim: Array = FIELD_LIMITS[f]
		if not (v is float or v is int) or float(v) < float(lim[0]) or float(v) > float(lim[1]):
			errors.append("%s: expected a number in %s..%s" % [f, lim[0], lim[1]])
			continue
		p[f] = int(v) if f == "tracer_every" else float(v)
	for k: Variant in d:
		if k is String and not (k as String).begins_with("_") and not (k in FIELD_LIMITS or k in ["name", "group"]):
			errors.append("%s: unknown field" % k)
	return p if errors.size() == n0 else {}
