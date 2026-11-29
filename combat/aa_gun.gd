class_name AAGun
extends Node3D
## Light anti-aircraft gun defending an airfield: tracks the nearest enemy aircraft within
## range, leads it and fires bursts with dispersion. Gun crews are not perfect: the lead is
## computed from the target's current velocity only, plus a random aiming error.

const RANGE := 2200.0
const TRAVERSE_RATE := deg_to_rad(60.0)
const DISPERSION := 0.006        # rad, per round
const AIM_ERROR := 0.012         # rad, per burst
const BURST := 1.6               # s firing
const PAUSE := 1.2               # s between bursts

@export var team: int = 0
var preset: Dictionary = Guns.get_preset("light_aa")
var target: Node3D = null
var _aim := Vector3.UP
var _timer := 0.0
var _burst_left := 0.0
var _fire_timer := 0.0
var _burst_error := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _barrel: Node3D
var _projectiles: ProjectileSystem

func _ready() -> void:
	add_to_group("aa_guns")
	_rng.seed = hash(str(global_position))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.32, 0.28)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.2
	cyl.bottom_radius = 1.6
	cyl.height = 1.2
	base.mesh = cyl
	base.material_override = mat
	base.position.y = 0.6
	add_child(base)
	_barrel = Node3D.new()
	_barrel.position.y = 1.4
	add_child(_barrel)
	var b := MeshInstance3D.new()
	var bb := BoxMesh.new()
	bb.size = Vector3(0.18, 0.18, 2.6)
	b.mesh = bb
	b.material_override = mat
	b.position = Vector3(0, 0, -1.3)
	_barrel.add_child(b)

func _physics_process(delta: float) -> void:
	if _projectiles == null or not is_instance_valid(_projectiles):
		_projectiles = get_tree().get_first_node_in_group("projectile_system") as ProjectileSystem
		if _projectiles == null:
			return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.5
		target = _pick_target()
	if target == null or not is_instance_valid(target):
		return
	var muzzle := _barrel.global_position
	var lead := Weapons.intercept(muzzle, Vector3.ZERO, target.global_position, (target as RigidBody3D).linear_velocity, preset, true)
	var want := (lead - muzzle).normalized()
	_aim = _aim.slerp(want, minf(1.0, TRAVERSE_RATE * delta / maxf(_aim.angle_to(want), 1e-4))) if _aim.angle_to(want) > 1e-4 else want
	if absf(_aim.y) < 0.999:
		_barrel.look_at(muzzle + _aim, Vector3.UP)
	var on_target := _aim.angle_to(want) < deg_to_rad(3.0)
	if _burst_left > 0.0:
		_burst_left -= delta
		_fire_timer -= delta
		var interval := 60.0 / float(preset.rpm)
		while _fire_timer <= 0.0:
			_fire_timer += interval
			var dir := (_aim + _burst_error + Vector3(_rng.randfn(0, DISPERSION), _rng.randfn(0, DISPERSION), _rng.randfn(0, DISPERSION))).normalized()
			_projectiles.spawn(muzzle + dir * 2.0, dir * float(preset.muzzle_velocity), preset, self, true)
		if _burst_left <= 0.0:
			_fire_timer = -PAUSE
	elif on_target:
		_fire_timer += delta
		if _fire_timer >= 0.0:
			_burst_left = BURST
			_fire_timer = 0.0
			_burst_error = Vector3(_rng.randfn(0, AIM_ERROR), _rng.randfn(0, AIM_ERROR), _rng.randfn(0, AIM_ERROR))

func _pick_target() -> Node3D:
	var best: Node3D = null
	var best_d := RANGE
	for a in get_tree().get_nodes_in_group("aircraft"):
		if a.team == team or a.destroyed or a.crashed:
			continue
		var d := global_position.distance_to(a.global_position)
		if d < best_d:
			best_d = d
			best = a
	return best
