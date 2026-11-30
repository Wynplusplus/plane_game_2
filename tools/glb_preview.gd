extends Node3D
## Renders an imported aircraft model (.glb) from four sides, for checking the importer:
##   godot --path . --write-movie movie/x/f.png --fixed-fps 4 --quit-after 4 res://tools/glb_preview.tscn -- --glb=<path>

var _model: Node3D
var _cam: Camera3D

func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--glb="):
			path = a.trim_prefix("--glb=")
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		push_error("cannot load " + path)
		return
	_model = doc.generate_scene(state)
	add_child(_model)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.65, 0.78)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	add_child(sun)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	add_child(_cam)
	# A marker for our forward axis (-Z): a red bar ahead of the origin.
	var bar := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 0.1, 3.0)
	bar.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0, 0)
	bar.material_override = mat
	bar.position = Vector3(0, 0, -6.5)
	add_child(bar)

var _frame := 0
func _process(_d: float) -> void:
	var views := [Vector3(18, 4, 0), Vector3(0, 4, -18), Vector3(12, 8, 12), Vector3(0, 20, 0.01)]
	var p: Vector3 = views[_frame % views.size()]
	_cam.position = p
	_cam.look_at(Vector3.ZERO, Vector3.UP if p.y < 19.0 else Vector3.FORWARD)
	_frame += 1
