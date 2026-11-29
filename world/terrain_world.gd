class_name TerrainWorld
extends Node3D
## Battle map: procedural heightmap terrain with sea, two airfields (one per team) with
## runways, hangars and AA, a cloud layer, sky and map bounds.
##
## The height field is a grid sampled from seeded noise; the render mesh, the collision
## HeightMapShape3D and ground_height() all use the same grid (bilinear), so what you see,
## what you hit and what the instructor avoids agree.

const SIZE := 32000.0            # m, square map centred on the origin
const GRID := 256                # cells per side (125 m spacing)
const SEA_LEVEL := 0.0
const AIRFIELD_X := 11000.0      # team 0 at -x, team 1 at +x
const RUNWAY_LENGTH := 1400.0
const RUNWAY_WIDTH := 45.0
const AIRFIELD_HEIGHT := 60.0

@export var seed_value: int = 1946

var heights := PackedFloat32Array()
var spacing := SIZE / GRID
var airfields: Array[Dictionary] = []   # {team, center, heading, length, width}
var bounds := Rect2(-SIZE * 0.5 + 1000.0, -SIZE * 0.5 + 1000.0, SIZE - 2000.0, SIZE - 2000.0)
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()

func _init() -> void:
	airfields = [
		{"team": 0, "center": Vector3(-AIRFIELD_X, AIRFIELD_HEIGHT, 2000.0), "heading": Vector3(0, 0, -1), "length": RUNWAY_LENGTH, "width": RUNWAY_WIDTH},
		{"team": 1, "center": Vector3(AIRFIELD_X, AIRFIELD_HEIGHT, -2000.0), "heading": Vector3(0, 0, 1), "length": RUNWAY_LENGTH, "width": RUNWAY_WIDTH},
	]
	_noise.seed = seed_value
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.00012
	_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise.fractal_octaves = 5
	_detail.seed = seed_value + 7
	_detail.frequency = 0.0011
	_build_heights()

func _ready() -> void:
	_build_environment()
	_build_terrain()
	_build_water()
	for af in airfields:
		_build_airfield(af)
	var settings := get_node_or_null("/root/Settings")
	if settings == null or settings.clouds:
		_build_clouds()
	if settings and not settings.shadows:
		for c in get_children():
			if c is DirectionalLight3D:
				c.shadow_enabled = false
	var proj := ProjectileSystem.new()
	proj.name = "Projectiles"
	add_child(proj)

## Raw terrain function (before the grid): hills inland, sea toward the north edge, valleys.
func _raw_height(x: float, z: float) -> float:
	var n := _noise.get_noise_2d(x, z)               # -1..1
	var hills := (n * 0.5 + 0.5)
	var h := pow(hills, 1.8) * 1300.0 - 120.0
	h += _detail.get_noise_2d(x, z) * 25.0
	# Sea toward the north (-z), coast running east-west.
	var coast := smoothstep(-SIZE * 0.5, -SIZE * 0.18, z)
	h = lerpf(-80.0, h, coast)
	# Flatten the airfields (and a margin around them).
	for af in airfields:
		var c: Vector3 = af.center
		var d := Vector2(x - c.x, z - c.z).length()
		var w := smoothstep(RUNWAY_LENGTH * 0.75, RUNWAY_LENGTH * 1.6, d)
		h = lerpf(c.y, h, w)
	return h

func _build_heights() -> void:
	heights.resize((GRID + 1) * (GRID + 1))
	for j in GRID + 1:
		for i in GRID + 1:
			var x := -SIZE * 0.5 + i * spacing
			var z := -SIZE * 0.5 + j * spacing
			heights[j * (GRID + 1) + i] = _raw_height(x, z)

## Ground height (terrain, or sea surface where the terrain is below it), bilinear on the grid.
func ground_height(pos: Vector3) -> float:
	return maxf(terrain_height(pos.x, pos.z), SEA_LEVEL)

func terrain_height(x: float, z: float) -> float:
	var fx := clampf((x + SIZE * 0.5) / spacing, 0.0, GRID - 0.001)
	var fz := clampf((z + SIZE * 0.5) / spacing, 0.0, GRID - 0.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var w := GRID + 1
	var h00 := heights[j * w + i]
	var h10 := heights[j * w + i + 1]
	var h01 := heights[(j + 1) * w + i]
	var h11 := heights[(j + 1) * w + i + 1]
	# Same triangle split as the mesh and HeightMapShape3D (diagonal from (i+1,j) to (i,j+1)).
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)

func in_bounds(pos: Vector3) -> bool:
	return bounds.has_point(Vector2(pos.x, pos.z))

func airfield_for_team(team: int) -> Dictionary:
	for af in airfields:
		if af.team == team:
			return af
	return airfields[0]

# ---- construction -----------------------------------------------------------------------

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.46, 0.76)
	sky_mat.sky_horizon_color = Color(0.7, 0.78, 0.87)
	sky_mat.ground_horizon_color = Color(0.6, 0.66, 0.7)
	sky_mat.ground_bottom_color = Color(0.25, 0.3, 0.25)
	sky.sky_material = sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.fog_enabled = true
	e.fog_light_color = Color(0.68, 0.75, 0.84)
	e.fog_density = 0.000035
	e.fog_aerial_perspective = 0.7
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, 35, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 800.0
	add_child(sun)

func _build_terrain() -> void:
	var body := StaticBody3D.new()
	body.name = "Terrain"
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var hm := HeightMapShape3D.new()
	hm.map_width = GRID + 1
	hm.map_depth = GRID + 1
	hm.map_data = heights
	shape.shape = hm
	shape.scale = Vector3(spacing, 1.0, spacing)
	body.add_child(shape)
	add_child(body)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := GRID + 1
	for j in w:
		for i in w:
			var x := -SIZE * 0.5 + i * spacing
			var z := -SIZE * 0.5 + j * spacing
			st.set_uv(Vector2(i, j) / GRID)
			st.add_vertex(Vector3(x, heights[j * w + i], z))
	for j in GRID:
		for i in GRID:
			var a := j * w + i
			# Diagonal (i+1,j)-(i,j+1), matching terrain_height() and HeightMapShape3D.
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(a + w)
			st.add_index(a + 1)
			st.add_index(a + w + 1)
			st.add_index(a + w)
	st.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.name = "TerrainMesh"
	mesh.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://world/terrain.gdshader")
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)

func _build_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "Sea"
	var plane := PlaneMesh.new()
	plane.size = Vector2(SIZE * 1.6, SIZE * 1.6)
	water.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.24, 0.33)
	mat.metallic = 0.1
	mat.roughness = 0.15
	water.material_override = mat
	water.position.y = SEA_LEVEL
	add_child(water)
	# The sea is solid for crashes (ditching at speed is a crash).
	var body := StaticBody3D.new()
	body.name = "SeaSurface"
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	add_child(body)

func _build_airfield(af: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Airfield_%d" % af.team
	add_child(root)
	var c: Vector3 = af.center
	var heading: Vector3 = af.heading
	var basis := Basis.looking_at(heading, Vector3.UP)
	var runway := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(af.width, 0.2, af.length)
	runway.mesh = box
	var asphalt := StandardMaterial3D.new()
	asphalt.albedo_color = Color(0.22, 0.22, 0.23)
	asphalt.roughness = 0.9
	runway.material_override = asphalt
	runway.transform = Transform3D(basis, c + Vector3(0, 0.1, 0))
	root.add_child(runway)
	# Centre-line marks.
	var mark_mat := StandardMaterial3D.new()
	mark_mat.albedo_color = Color(0.85, 0.85, 0.8)
	for k in 14:
		var m := MeshInstance3D.new()
		var mb := BoxMesh.new()
		mb.size = Vector3(1.0, 0.05, 30.0)
		m.mesh = mb
		m.material_override = mark_mat
		var along: float = -float(af.length) * 0.45 + k * float(af.length) * 0.9 / 13.0
		m.transform = Transform3D(basis, c + basis * Vector3(0, 0.22, along))
		root.add_child(m)
	# Hangars and a tower beside the runway.
	var hangar_mat := StandardMaterial3D.new()
	hangar_mat.albedo_color = Color(0.45, 0.42, 0.36) if af.team == 0 else Color(0.4, 0.4, 0.42)
	for k in 4:
		var h := MeshInstance3D.new()
		var hb := BoxMesh.new()
		hb.size = Vector3(28, 12, 34)
		h.mesh = hb
		h.material_override = hangar_mat
		h.transform = Transform3D(basis, c + basis * Vector3(90.0, 6.0, -250.0 + k * 60.0))
		root.add_child(h)
	# Airfield AA (light flak) around the field.
	for k in 4:
		var aa := AAGun.new()
		aa.team = af.team
		var ang := TAU * k / 4.0 + 0.4
		aa.position = c + Vector3(cos(ang), 0, sin(ang)) * 650.0
		aa.position.y = terrain_height(aa.position.x, aa.position.z)
		root.add_child(aa)

## Cumulus layer: billboard puffs in clusters, seeded.
func _build_clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 11
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _puff_texture()
	mat.disable_receive_shadows = true
	quad.material = mat
	mm.mesh = quad
	var clusters := 160
	var puffs := 9
	mm.instance_count = clusters * puffs
	var n := 0
	for c in clusters:
		var center := Vector3(rng.randf_range(-SIZE * 0.45, SIZE * 0.45), rng.randf_range(1600.0, 2600.0), rng.randf_range(-SIZE * 0.45, SIZE * 0.45))
		for p in puffs:
			var size := rng.randf_range(260.0, 520.0)
			var offset := Vector3(rng.randf_range(-380, 380), rng.randf_range(-60, 140), rng.randf_range(-380, 380))
			mm.set_instance_transform(n, Transform3D(Basis().scaled(Vector3(size, size * 0.7, size)), center + offset))
			var shade := rng.randf_range(0.86, 1.0)
			mm.set_instance_color(n, Color(shade, shade, shade * 1.02, 0.82))
			n += 1
	var clouds := MultiMeshInstance3D.new()
	clouds.name = "Clouds"
	clouds.multimesh = mm
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)

static func _puff_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(0.55, Color(1, 1, 1, 0.75))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	return tex
