class_name AircraftSpec
extends Resource
## Everything needed to build one aircraft type. SI units unless a name says otherwise.
## Geometry axes follow Godot: -Z forward, +Y up, +X right; origin = centre of gravity.
## Every value should say where it came from in the data file that fills it in
## (public reference, estimate, or tuned against a reference target).

@export var id: String = ""
@export var display_name: String = ""
## For lists and filters: the country that flew it and the year it entered service.
@export var nation: String = ""
@export var year: int = 1940

@export_group("Mass")
## Combat weight in kg (aircraft + pilot + ammo + typical fuel).
@export var mass: float = 3000.0
## Nondimensional radii of gyration (Raymer), in Godot axis order: X = pitch (about the
## wing axis, uses length), Y = yaw (uses (span+length)/2), Z = roll (uses span).
@export var gyration_radii: Vector3 = Vector3(0.38, 0.39, 0.25)

@export_group("Dimensions")
@export var length: float = 9.0
@export var wingspan: float = 11.0
@export var wing_area: float = 22.0

@export_group("Wing")
@export var wing_incidence_deg: float = 1.0
@export var wing_dihedral_deg: float = 6.0
## Z of the wing's aerodynamic centre relative to the CG (positive = aft).
@export var wing_ac_z: float = 0.1
@export var wing_y: float = -0.4
## Lift coefficient at zero angle of attack (camber).
@export var wing_cl0: float = 0.15
## Maximum clean lift coefficient.
@export var wing_cl_max: float = 1.4
@export var wing_cd0: float = 0.008
@export var oswald: float = 0.8
## Fraction of the semi-span (from the root) covered by flaps; ailerons cover the rest.
@export var flap_span_fraction: float = 0.45
## Extra lift coefficient on the flapped section at full flaps, and its extra drag.
@export var flap_cl: float = 0.7
@export var flap_cd: float = 0.08
## Effective angle-of-attack change (degrees) on the aileron section at full roll command.
@export var aileron_alpha_deg: float = 7.0

@export_group("Tail")
@export var htail_area: float = 3.0
@export var htail_span: float = 3.2
@export var htail_z: float = 5.0
@export var htail_y: float = 0.2
@export var htail_incidence_deg: float = -1.0
## 1 - d(epsilon)/d(alpha): share of the angle-of-attack change the tail sees through the
## wing's downwash. Typical 0.5-0.7.
@export var tail_downwash_factor: float = 0.6
@export var elevator_alpha_deg: float = 14.0
@export var vtail_area: float = 1.6
@export var vtail_height: float = 1.5
@export var vtail_z: float = 5.2
@export var vtail_y: float = 0.8
@export var rudder_alpha_deg: float = 12.0

@export_group("Drag")
## Fuselage, canopy, radiator, gear fairings etc. as a drag area C_D*S in m^2.
@export var fuselage_cda: float = 0.25
## Mach number where compressibility drag starts to rise.
@export var mach_crit: float = 0.68

@export_group("Controls")
## Indicated airspeed (km/h) at which stick forces halve the achievable control deflection.
## Models the heavy controls of WWII fighters at high speed.
@export var control_lock_ias_kmh: float = 650.0
## Control surface deflection rate, full scale per second.
@export var control_rate: float = 5.0

@export_group("Engine")
## Military power: (altitude m, horsepower) points, linearly interpolated.
## Above the last point the power falls with density (Gagg-Ferrar).
@export var power_mil: PackedVector2Array = PackedVector2Array([Vector2(0, 1000), Vector2(3000, 1100)])
## War emergency power (throttle above 100 %).
@export var power_wep: PackedVector2Array = PackedVector2Array()
@export var prop_efficiency: float = 0.82
## Speed (m/s) that sets the static thrust: T_static = eta * P / prop_static_speed.
@export var prop_static_speed: float = 40.0
@export var prop_diameter: float = 3.0
## Fraction of the propeller's reaction torque applied to the airframe (0 = none).
@export var prop_torque_factor: float = 0.0
@export var engine_z: float = -3.0
## Number of engines (1-6), spread evenly across `engine_span` (m, centre to centre of the
## outermost pair; 0 = all on the centre line). Each engine has the power table above.
@export var engine_count: int = 1
@export var engine_span: float = 0.0
## "piston" (power tables in hp, propeller), "jet" or "rocket" (power tables hold static
## thrust in kgf per engine instead; no propeller).
@export var engine_kind: String = "piston"

@export_group("Instructor")
@export var g_limit: float = 8.0
@export var negative_g_limit: float = 3.0
## Max commanded body rates (rad/s): x pitch, y yaw, z roll.
@export var max_rates: Vector3 = Vector3(1.4, 0.4, 3.5)
## Body angle of attack (deg) where the instructor starts easing off the pull.
@export var alpha_limit_deg: float = 13.0
@export var tuned_airspeed: float = 110.0

@export_group("Landing gear")
## Main wheel track (m) and the main wheels' z (ahead of the CG = negative).
@export var main_gear_track: float = 1.9
@export var main_gear_z: float = -0.7
## Tricycle gear: a nose wheel ahead instead of a tail wheel (main wheels then sit behind the
## CG, set by main_gear_z > 0), and the aircraft sits level.
@export var nose_gear: bool = false

@export_group("Weapons")
## Guns: [preset id (Guns.PRESETS), local position, rounds].
@export var guns: Array = []
## Convergence / harmonisation distance of the guns (m).
@export var convergence: float = 300.0

@export_group("Look")
## Tip chord / root chord of the wing (visual only; the physics uses the mean chord).
@export var wing_taper: float = 0.5
@export var elliptical_wing: bool = false
@export var fuselage_radius: float = 0.6
@export var fuselage_height_ratio: float = 1.2
@export var canopy_z: float = 0.0
@export var prop_blades: int = 3
@export var paint: Color = Color(0.42, 0.47, 0.36)

@export_group("Matchmaking")
## Plane elo, 0-100: official battles only mix aircraft within 10 points of the highest plane
## elo in them. The official matchmaker adjusts it from battle results; this is the seed.
## Rough scale: biplanes 5-15, early war 15-35, mid war 35-60, late war 60-85, jets 85-100.
@export var plane_elo: int = 40

@export_group("Look")
## Class name of the matching aircraft in an IL-2 Sturmovik 1946 install (for example
## "air.BF_109F4"). Only a name: when the player has imported models from their own install,
## this aircraft shows that model; otherwise it uses the built-in placeholder.
@export var il2_class: String = ""

@export_group("Reference performance (public data, used by flight tests)")
@export var ref_top_speed_kmh: float = 0.0
@export var ref_top_speed_alt_m: float = 0.0
## Throttle the top-speed reference was flown at (1.0 military, 1.1 WEP).
@export var ref_top_speed_throttle: float = 1.0
@export var ref_climb_ms: float = 0.0
@export var ref_sources: String = ""

## Engine positions (aircraft frame): spread across `engine_span` at `engine_z`.
func engine_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in engine_count:
		var x := 0.0
		if engine_count > 1:
			x = lerpf(-engine_span * 0.5, engine_span * 0.5, float(i) / (engine_count - 1))
		out.append(Vector3(x, 0.0 if engine_count == 1 else wing_y + 0.1, engine_z))
	return out

func mean_chord() -> float:
	return wing_area / wingspan

func aspect_ratio() -> float:
	return wingspan * wingspan / wing_area

func inertia() -> Vector3:
	var b := wingspan
	var l := length
	return Vector3(
		mass * pow(gyration_radii.x * l, 2) / 4.0,
		mass * pow(gyration_radii.y * (b + l) * 0.5, 2) / 4.0,
		mass * pow(gyration_radii.z * b, 2) / 4.0)

# ---- data files (content packs) ---------------------------------------------------------
# Aircraft live in content packs as JSON (content/<pack>/aircraft/<id>.json), so a server
# can send new aircraft to clients without sending code. Keys are the exported fields
# above; "_"-prefixed keys are documentation ("_about", "_notes" = per-field confidence
# tags) and are ignored. Every value is range-checked; unknown keys are errors.

const MAX_GUNS := 16
## Allowed range per numeric field. Fields not listed must be finite and within ±1e5.
const LIMITS := {
	"mass": [150.0, 80000.0], "length": [2.0, 60.0], "wingspan": [2.0, 70.0], "wing_area": [3.0, 400.0],
	"wing_incidence_deg": [-5.0, 8.0], "wing_dihedral_deg": [-15.0, 15.0], "wing_ac_z": [-5.0, 5.0],
	"wing_y": [-3.0, 3.0], "wing_cl0": [-0.5, 1.0], "wing_cl_max": [0.5, 3.0], "wing_cd0": [0.002, 0.1],
	"oswald": [0.4, 1.0], "flap_span_fraction": [0.0, 0.9], "flap_cl": [0.0, 2.0], "flap_cd": [0.0, 0.5],
	"aileron_alpha_deg": [0.0, 25.0], "htail_area": [0.2, 60.0], "htail_span": [0.5, 25.0],
	"htail_z": [0.5, 30.0], "htail_y": [-3.0, 5.0], "htail_incidence_deg": [-8.0, 8.0],
	"tail_downwash_factor": [0.0, 1.0], "elevator_alpha_deg": [0.0, 30.0], "vtail_area": [0.2, 40.0],
	"vtail_height": [0.3, 10.0], "vtail_z": [0.5, 30.0], "vtail_y": [-3.0, 6.0], "rudder_alpha_deg": [0.0, 30.0],
	"fuselage_cda": [0.01, 15.0], "mach_crit": [0.4, 0.95], "control_lock_ias_kmh": [200.0, 1200.0],
	"control_rate": [0.5, 50.0], "prop_efficiency": [0.3, 0.95], "prop_static_speed": [5.0, 100.0],
	"prop_diameter": [1.0, 6.0], "prop_torque_factor": [0.0, 2.0], "engine_z": [-15.0, 15.0],
	"g_limit": [2.0, 15.0], "negative_g_limit": [0.5, 10.0], "alpha_limit_deg": [4.0, 30.0],
	"tuned_airspeed": [30.0, 300.0], "main_gear_track": [0.5, 15.0], "main_gear_z": [-6.0, 6.0],
	"convergence": [50.0, 1500.0], "wing_taper": [0.1, 1.0], "fuselage_radius": [0.2, 3.0],
	"fuselage_height_ratio": [0.5, 2.5], "canopy_z": [-10.0, 10.0], "prop_blades": [0, 8],
	"ref_top_speed_kmh": [0.0, 1200.0], "ref_top_speed_alt_m": [0.0, 15000.0],
	"ref_top_speed_throttle": [0.0, 1.2], "ref_climb_ms": [0.0, 100.0],
	"plane_elo": [0, 100], "year": [1910, 1960], "engine_count": [1, 6], "engine_span": [0.0, 40.0],
}

## Fields stored in data files: every script-exported property, in declaration order.
static func data_fields() -> Array[String]:
	var out: Array[String] = []
	for p in AircraftSpec.new().get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_STORAGE:
			out.append(p.name)
	return out

func to_dict() -> Dictionary:
	var d := {}
	for f in data_fields():
		var v: Variant = get(f)
		match typeof(v):
			TYPE_VECTOR3:
				d[f] = [v.x, v.y, v.z]
			TYPE_COLOR:
				d[f] = "#" + (v as Color).to_html(false)
			TYPE_PACKED_VECTOR2_ARRAY:
				d[f] = Array(v).map(func(p: Vector2): return [p.x, p.y])
			TYPE_ARRAY:
				if f == "guns":
					d[f] = (v as Array).map(func(g): return {"gun": g[0], "pos": [g[1].x, g[1].y, g[1].z], "rounds": g[2]})
			_:
				d[f] = v
	return d

## Builds a spec from a data-file dictionary. Problems are appended to `errors`
## (prefixed with the field); returns null if there were any.
static func from_dict(d: Dictionary, errors: Array[String], gun_exists := Callable()) -> AircraftSpec:
	var s := AircraftSpec.new()
	var fields := data_fields()
	var n0 := errors.size()
	for key: Variant in d:
		if not key is String:
			errors.append("non-text key %s" % key)
			continue
		var k: String = key
		if k.begins_with("_"):
			continue
		if not k in fields:
			errors.append("%s: unknown field" % k)
			continue
		var v: Variant = _parse_value(k, d[k], s.get(k), errors, gun_exists)
		if v != null:
			s.set(k, v)
	if s.id == "" or not s.id.is_valid_identifier() or s.id.length() > 48:
		errors.append("id: must be a short identifier (letters, digits, _)")
	if s.display_name.strip_edges() == "" or s.display_name.length() > 48:
		errors.append("display_name: 1-48 characters")
	if s.il2_class != "" and not s.il2_class.begins_with("air.") or s.il2_class.length() > 64:
		errors.append("il2_class: a class name like \"air.BF_109F4\"")
	if s.nation.length() > 24:
		errors.append("nation: up to 24 characters")
	if not s.engine_kind in ["piston", "jet", "rocket"]:
		errors.append("engine_kind: \"piston\", \"jet\" or \"rocket\"")
	if s.engine_count > 1 and s.engine_span <= 0.0 and s.engine_count % 2 == 0:
		errors.append("engine_span: an even number of engines needs a span")
	if s.power_mil.is_empty():
		errors.append("power_mil: needs at least one [altitude_m, hp] point")
	for g: Array in s.guns:
		var pos: Vector3 = g[1]
		if absf(pos.x) > s.wingspan * 0.55 or absf(pos.z) > s.length or absf(pos.y) > 5.0:
			errors.append("guns: position %s is outside the aircraft" % pos)
	return s if errors.size() == n0 else null

static func _num(k: String, v: Variant, errors: Array[String]) -> Variant:
	if not (v is float or v is int) or is_nan(float(v)) or is_inf(float(v)):
		errors.append("%s: expected a number" % k)
		return null
	var lim: Array = LIMITS.get(k, [-1e5, 1e5])
	if float(v) < float(lim[0]) or float(v) > float(lim[1]):
		errors.append("%s: %s is outside %s..%s" % [k, v, lim[0], lim[1]])
		return null
	return v

static func _vec3(k: String, v: Variant, errors: Array[String], lim := 1e3) -> Variant:
	if not (v is Array and v.size() == 3 and v.all(func(x): return (x is float or x is int) and absf(float(x)) <= lim)):
		errors.append("%s: expected [x, y, z] within ±%s" % [k, lim])
		return null
	return Vector3(v[0], v[1], v[2])

static func _parse_value(k: String, v: Variant, default: Variant, errors: Array[String], gun_exists: Callable) -> Variant:
	match typeof(default):
		TYPE_FLOAT:
			var n: Variant = _num(k, v, errors)
			return null if n == null else float(n)
		TYPE_INT:
			var n: Variant = _num(k, v, errors)
			if n != null and float(n) != floorf(float(n)):
				errors.append("%s: expected a whole number" % k)
				return null
			return null if n == null else int(n)
		TYPE_BOOL:
			if not v is bool:
				errors.append("%s: expected true or false" % k)
				return null
			return v
		TYPE_STRING:
			if not v is String or (v as String).length() > 2000:
				errors.append("%s: expected text" % k)
				return null
			return v
		TYPE_VECTOR3:
			return _vec3(k, v, errors, 100.0)
		TYPE_COLOR:
			if not (v is String and Color.html_is_valid(v)):
				errors.append("%s: expected a colour like \"#6b7a5c\"" % k)
				return null
			return Color.html(v)
		TYPE_PACKED_VECTOR2_ARRAY:
			# Engine power table: [[altitude_m, hp], ...] with rising altitude.
			if not (v is Array and v.size() <= 16):
				errors.append("%s: expected up to 16 [altitude_m, hp] points" % k)
				return null
			var out := PackedVector2Array()
			for p: Variant in v:
				if not (p is Array and p.size() == 2 and (p[0] is float or p[0] is int) and (p[1] is float or p[1] is int)):
					errors.append("%s: points must be [altitude_m, hp]" % k)
					return null
				var pt := Vector2(p[0], p[1])
				if pt.x < 0.0 or pt.x > 15000.0 or pt.y < 0.0 or pt.y > 6000.0 or (not out.is_empty() and pt.x <= out[out.size() - 1].x):
					errors.append("%s: point %s out of range or not rising in altitude" % [k, pt])
					return null
				out.append(pt)
			return out
		TYPE_ARRAY:
			if k != "guns":
				errors.append("%s: unsupported" % k)
				return null
			if not (v is Array and v.size() <= MAX_GUNS):
				errors.append("guns: expected up to %d guns" % MAX_GUNS)
				return null
			var guns := []
			for g: Variant in v:
				if not (g is Dictionary and g.get("gun") is String and g.has("pos") and g.has("rounds")):
					errors.append("guns: each gun needs \"gun\", \"pos\" and \"rounds\"")
					return null
				var exists: bool = gun_exists.call(g.gun) if gun_exists.is_valid() else Guns.has_preset(g.gun)
				if not exists:
					errors.append("guns: unknown gun type \"%s\"" % g.gun)
					return null
				var pos: Variant = _vec3("guns.pos", g.pos, errors, 40.0)
				var r: Variant = g.rounds
				if pos == null or not (r is float or r is int) or float(r) < 0.0 or float(r) > 5000.0 or float(r) != floorf(float(r)):
					errors.append("guns: rounds must be a whole number 0..5000")
					return null
				guns.append([g.gun, pos, int(r)])
			return guns
	errors.append("%s: unsupported field type" % k)
	return null
