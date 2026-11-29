class_name Effects
extends RefCounted
## Small procedural visual effects (CPU particles, so they also work headless).

static func _material(color: Color, unshaded := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

static func make_smoke(color: Color) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 60
	p.lifetime = 3.0
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(1.6, 1.6)
	quad.material = _material(color, false)
	p.mesh = quad
	p.gravity = Vector3(0, 0.5, 0)
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 2.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 3.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.5))
	curve.add_point(Vector2(1, 2.5))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, color)
	grad.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = grad
	return p

static func make_fire() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 50
	p.lifetime = 0.6
	p.local_coords = false
	var quad := QuadMesh.new()
	quad.size = Vector2(1.2, 1.2)
	quad.material = _material(Color(1, 0.5, 0.1))
	p.mesh = quad
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.3, 1.0))
	grad.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	p.color_ramp = grad
	return p

## A one-shot explosion: flash + debris smoke. Frees itself.
static func spawn_explosion(parent: Node, at: Vector3, scale := 1.0) -> void:
	if DisplayServer.get_name() != "headless":
		var snd := AudioStreamPlayer3D.new()
		snd.stream = SoundBank.get_sound("explosion")
		snd.unit_size = 60.0 * scale
		snd.max_distance = 6000.0
		snd.position = at
		snd.autoplay = true
		snd.finished.connect(snd.queue_free)
		parent.add_child(snd)
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = 40
	p.lifetime = 1.6
	var quad := QuadMesh.new()
	quad.size = Vector2(3.0, 3.0) * scale
	quad.material = _material(Color(1, 0.6, 0.2))
	p.mesh = quad
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 4.0 * scale
	p.initial_velocity_max = 14.0 * scale
	p.gravity = Vector3(0, -4, 0)
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.9, 0.5, 1.0))
	grad.add_point(0.3, Color(0.9, 0.35, 0.05, 0.9))
	grad.set_color(grad.get_point_count() - 1, Color(0.1, 0.1, 0.1, 0.0))
	p.color_ramp = grad
	parent.add_child(p)
	p.global_position = at
	p.emitting = true
	p.get_tree().create_timer(2.5).timeout.connect(p.queue_free)
