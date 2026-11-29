class_name FlatWorld
extends Node3D
## Test world: flat ground at y = 0, sky, sun, haze and scattered reference blocks.

const SIZE := 60000.0

func _ready() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.5, 0.78)
	sky_mat.sky_horizon_color = Color(0.72, 0.8, 0.88)
	sky_mat.ground_horizon_color = Color(0.6, 0.66, 0.68)
	sky_mat.ground_bottom_color = Color(0.25, 0.3, 0.22)
	sky.sky_material = sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = Color(0.7, 0.77, 0.85)
	e.fog_density = 0.00004
	e.fog_aerial_perspective = 0.6
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 600.0
	add_child(sun)

	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE, SIZE)
	mesh.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/ground.gdshader")
	mesh.material_override = mat
	ground.add_child(mesh)
	add_child(ground)

	var rng := RandomNumberGenerator.new()
	rng.seed = 1946
	var block_mat := StandardMaterial3D.new()
	block_mat.albedo_color = Color(0.55, 0.5, 0.45)
	var blocks := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	box.material = block_mat
	mm.mesh = box
	mm.instance_count = 1500
	for i in mm.instance_count:
		var s := Vector3(rng.randf_range(8, 30), rng.randf_range(5, 40), rng.randf_range(8, 30))
		var p := Vector3(rng.randf_range(-20000, 20000), s.y * 0.5, rng.randf_range(-20000, 20000))
		mm.set_instance_transform(i, Transform3D(Basis().scaled(s), p))
	blocks.multimesh = mm
	add_child(blocks)

func _enter_tree() -> void:
	if get_node_or_null("Projectiles") == null:
		var proj := ProjectileSystem.new()
		proj.name = "Projectiles"
		add_child(proj)

func ground_height(_pos: Vector3) -> float:
	return 0.0
