class_name DamageModel
extends Node3D
## Per-part hit points and their effect on the physics.
##
## Parts map to the aircraft's hit-zone collision shapes. Damage acts on the flight model:
## wing and tail sections lose lift and gain drag (and are lost at 0 hp), control surfaces
## can jam, the engine loses power, can leak oil (overheats), catch fire or seize. Fires
## burn the part and spread. The aircraft is destroyed (kill credit to the last attacker)
## when the pilot is killed, the tail or a whole wing is lost, or a fire burns through the
## fuselage. All randomness is seeded per aircraft, so a replayed fight is reproducible.

signal destroyed(aircraft: Aircraft, attacker: Node, cause: String)
signal damaged(part: String, amount: float, attacker: Node)

const PARTS := {
	"engine": 90.0, "pilot": 30.0, "fuel": 60.0, "fuselage": 140.0,
	"wing_l_in": 110.0, "wing_l_out": 80.0, "wing_r_in": 110.0, "wing_r_out": 80.0,
	"htail": 60.0, "vtail": 50.0,
}
const FIRE_DPS := 6.0

var aircraft: Aircraft
var hp: Dictionary = {}
var max_hp: Dictionary = {}
var shape_parts: Array[String] = []   # collision shape index -> part
var part_positions: Dictionary = {}   # part -> local position (for effects)
var on_fire: bool = false
var oil_leak: bool = false
var is_destroyed: bool = false
var last_attacker: Node = null
var _fire_time: float = 0.0
var _rng := RandomNumberGenerator.new()
var _smoke: CPUParticles3D
var _fire: CPUParticles3D

func setup(owner_aircraft: Aircraft) -> void:
	aircraft = owner_aircraft
	for p: String in PARTS:
		hp[p] = PARTS[p]
		max_hp[p] = PARTS[p]
	_rng.seed = hash(aircraft.name) ^ 0x5eed

func register_shape(part: String, local_pos: Vector3) -> void:
	shape_parts.append(part)
	if not part_positions.has(part):
		part_positions[part] = local_pos

func fraction(part: String) -> float:
	return clampf(hp[part] / max_hp[part], 0.0, 1.0)

func repair() -> void:
	for p: String in PARTS:
		hp[p] = max_hp[p]
	on_fire = false
	oil_leak = false
	_apply_effects()
	if _smoke:
		_smoke.emitting = false
	if _fire:
		_fire.emitting = false

## Called by the projectile system for each round that hits this aircraft.
func apply_hit(shape_index: int, preset: Dictionary, impact_speed: float, attacker: Node) -> void:
	if shape_index < 0 or shape_index >= shape_parts.size():
		return
	var part := shape_parts[shape_index]
	var kinetic: float = preset.damage * pow(impact_speed / float(preset.muzzle_velocity), 2)
	apply_damage(part, kinetic + float(preset.he), attacker)
	# Secondary effects of a hit (C: chances are game-design estimates).
	var big: bool = preset.caliber >= 12.0
	if part == "engine":
		if not oil_leak and _rng.randf() < (0.25 if big else 0.1):
			oil_leak = true
		if not on_fire and _rng.randf() < (0.08 if big else 0.03):
			_ignite()
	elif part == "fuel":
		if not on_fire and _rng.randf() < (0.2 if big else 0.06):
			_ignite()
	elif part in ["wing_l_out", "wing_r_out"] and fraction(part) < 0.5 and _rng.randf() < 0.15:
		_surface(part).control_jammed = true
	elif part == "htail" and fraction(part) < 0.5 and _rng.randf() < 0.15:
		_surface("htail_l").control_jammed = true
		_surface("htail_r").control_jammed = true
	elif part == "vtail" and fraction(part) < 0.5 and _rng.randf() < 0.15:
		_surface("vtail").control_jammed = true

func apply_damage(part: String, amount: float, attacker: Node) -> void:
	if not hp.has(part) or amount <= 0.0:
		return
	if attacker != null:
		last_attacker = attacker
	hp[part] = maxf(0.0, hp[part] - amount)
	damaged.emit(part, amount, attacker)
	_apply_effects()
	_check_destroyed()

func _surface(name_: String) -> LiftSurface3D:
	return aircraft.surfaces[name_]

func _apply_effects() -> void:
	for part: String in ["wing_l_in", "wing_l_out", "wing_r_in", "wing_r_out"]:
		_section_effect(_surface(part), fraction(part))
	var h := fraction("htail")
	_section_effect(_surface("htail_l"), h)
	_section_effect(_surface("htail_r"), h)
	_section_effect(_surface("vtail"), fraction("vtail"))
	var e := fraction("engine")
	for eng in aircraft.engines:
		eng.power_scale = 0.0 if e <= 0.0 else 0.35 + 0.65 * e
		if e <= 0.0:
			eng.running = false


## Holes cost lift and add drag; a section at 0 hp is gone.
static func _section_effect(s: LiftSurface3D, f: float) -> void:
	if f <= 0.0:
		s.lift_scale = 0.0
		s.extra_cd = 0.0
	else:
		s.lift_scale = 0.55 + 0.45 * f
		s.extra_cd = 0.03 * (1.0 - f)

func _check_destroyed() -> void:
	if is_destroyed:
		return
	var cause := ""
	if hp.pilot <= 0.0:
		cause = "pilot killed"
	elif hp.fuselage <= 0.0:
		cause = "fuselage destroyed"
	elif hp.htail <= 0.0 and hp.vtail <= 0.0:
		cause = "tail shot off"
	elif (hp.wing_l_in <= 0.0) or (hp.wing_r_in <= 0.0):
		cause = "wing shot off"
	elif hp.fuel <= 0.0 and on_fire:
		cause = "fuel tank exploded"
	if cause != "":
		mark_destroyed(cause)

func mark_destroyed(cause: String) -> void:
	if is_destroyed:
		return
	is_destroyed = true
	aircraft.on_destroyed(cause)
	destroyed.emit(aircraft, last_attacker, cause)

func _ignite() -> void:
	on_fire = true
	_fire_time = 0.0
	_ensure_effects()
	_fire.emitting = true

func _physics_process(delta: float) -> void:
	if aircraft == null or aircraft.replica:
		if aircraft and oil_leak and _smoke:
			_smoke.emitting = true
		return
	if oil_leak and aircraft.engine.running and aircraft.engine.kind == "piston":
		aircraft.engine.temperature += 1.5 * delta
		_ensure_effects()
		_smoke.emitting = true
	if on_fire:
		_fire_time += delta
		apply_damage("fuel", FIRE_DPS * delta, null)
		apply_damage("engine", FIRE_DPS * 0.6 * delta, null)
		apply_damage("fuselage", FIRE_DPS * 0.8 * delta, null)
		# Chance to burn out (C): ~1/3 of fires go out within 10 s at speed.
		if _rng.randf() < 0.04 * delta and aircraft.ias() > 60.0:
			on_fire = false
			_fire.emitting = false
	if _smoke and _smoke.emitting and not oil_leak and not on_fire and not is_destroyed:
		_smoke.emitting = false

func _ensure_effects() -> void:
	if _smoke != null:
		return
	var at: Vector3 = part_positions.get("engine", Vector3.ZERO)
	_smoke = Effects.make_smoke(Color(0.15, 0.15, 0.15, 0.6))
	_smoke.position = at
	add_child(_smoke)
	_fire = Effects.make_fire()
	_fire.position = part_positions.get("fuel", at)
	add_child(_fire)

func show_destroyed_smoke() -> void:
	_ensure_effects()
	_smoke.emitting = true

## Network state: hit points per part (fixed order) and fire/oil flags.
func export_state() -> Array:
	var out := []
	for part: String in PARTS:
		out.append(snappedf(hp[part], 0.1))
	return [out, on_fire, oil_leak]

func import_state(state: Array) -> void:
	var values: Array = state[0]
	var k := 0
	for part: String in PARTS:
		hp[part] = values[k]
		k += 1
	var fire: bool = state[1]
	oil_leak = state[2]
	if fire and not on_fire:
		_ignite()
	elif not fire and on_fire:
		on_fire = false
		_fire.emitting = false
	_apply_effects()
