class_name ProjectileSystem
extends Node3D
## All bullets in a world: ballistic flight (gravity + quadratic drag scaled with air
## density), hit detection by ray-casting each tick's path segment against aircraft and
## ground, and tracer rendering through one MultiMesh. One per world, found via the
## "projectile_system" group.

const MAX_ROUNDS := 4096
const LIFETIME := 3.5
const TRACER_LENGTH := 7.0

signal hit(target: Node, attacker: Node, position: Vector3)

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _age := PackedFloat32Array()
var _k := PackedFloat32Array()
var _preset: Array[Dictionary] = []
var _owner: Array = []
var _tracer := PackedByteArray()
var _tracers: MultiMeshInstance3D
var _units: Node

## Network clients: rounds fly and hit visually, but damage is decided by the server.
var cosmetic: bool = false

func _ready() -> void:
	add_to_group("projectile_system")
	_units = get_node_or_null("/root/AeroUnits")
	_tracers = MultiMeshInstance3D.new()
	_tracers.name = "Tracers"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var box := BoxMesh.new()
	box.size = Vector3(0.09, 0.09, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1)
	box.material = mat
	mm.mesh = box
	mm.instance_count = 512
	mm.visible_instance_count = 0
	_tracers.multimesh = mm
	_tracers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Positioned every rendered frame from the current state already.
	_tracers.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_tracers)

func round_count() -> int:
	return _pos.size()

## Fires one round. `velocity` already includes the shooter's own velocity.
func spawn(origin: Vector3, velocity: Vector3, preset: Dictionary, shooter: Node, tracer: bool) -> void:
	if _pos.size() >= MAX_ROUNDS:
		return
	_pos.append(origin)
	_vel.append(velocity)
	_age.append(0.0)
	_k.append(Guns.drag_k(preset))
	_preset.append(preset)
	_owner.append(shooter)
	_tracer.append(1 if tracer else 0)

## Pure ballistic step (no collision): used by the projectile loop and by tests.
static func step_ballistic(pos: Vector3, vel: Vector3, k: float, density_ratio: float, dt: float) -> Array:
	var speed := vel.length()
	var acc := Vector3(0, -9.81, 0) - vel * (k * density_ratio * speed)
	var new_vel := vel + acc * dt
	return [pos + (vel + new_vel) * 0.5 * dt, new_vel]

func _physics_process(delta: float) -> void:
	if _pos.is_empty():
		return
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1 | 2
	query.hit_from_inside = false
	var i := 0
	while i < _pos.size():
		var p := _pos[i]
		var density_ratio := 1.0
		if _units:
			density_ratio = _units.get_density_at_altitude(p.y) / 1.225
		var step := step_ballistic(p, _vel[i], _k[i], density_ratio, delta)
		var next: Vector3 = step[0]
		query.from = p
		query.to = next
		var shooter = _owner[i]
		if is_instance_valid(shooter) and shooter is CollisionObject3D:
			query.exclude = [shooter.get_rid()]
		else:
			query.exclude = []
		var result := space.intersect_ray(query)
		if not result.is_empty():
			var target: Object = result.collider
			var impact_speed := (_vel[i] as Vector3).length()
			if target.has_method("on_bullet_hit") and not cosmetic:
				target.on_bullet_hit(result.shape, _preset[i], impact_speed, shooter if is_instance_valid(shooter) else null, result.position)
				hit.emit(target, shooter, result.position)
			_remove(i)
			continue
		_pos[i] = next
		_vel[i] = step[1]
		_age[i] += delta
		if _age[i] > LIFETIME or next.y < -50.0:
			_remove(i)
			continue
		i += 1

func _remove(i: int) -> void:
	var last := _pos.size() - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_age[i] = _age[last]
		_k[i] = _k[last]
		_preset[i] = _preset[last]
		_owner[i] = _owner[last]
		_tracer[i] = _tracer[last]
	_pos.resize(last)
	_vel.resize(last)
	_age.resize(last)
	_k.resize(last)
	_preset.resize(last)
	_owner.resize(last)
	_tracer.resize(last)

func _process(_delta: float) -> void:
	var mm := _tracers.multimesh
	var n := 0
	for i in _pos.size():
		if _tracer[i] == 0:
			continue
		if n >= mm.instance_count:
			mm.instance_count = mini(mm.instance_count * 2, MAX_ROUNDS)
			if n >= mm.instance_count:
				break
		var v := _vel[i]
		if v.length_squared() < 1.0:
			continue
		var dir := v.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
		var basis := Basis.looking_at(dir, up).scaled(Vector3(1, 1, TRACER_LENGTH))
		mm.set_instance_transform(n, Transform3D(basis, _pos[i] - dir * TRACER_LENGTH * 0.5))
		var cal: float = _preset[i].caliber
		mm.set_instance_color(n, Color(1.0, 0.55, 0.2) if cal >= 15.0 else Color(1.0, 0.9, 0.5))
		n += 1
	mm.visible_instance_count = n
