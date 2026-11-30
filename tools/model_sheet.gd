extends Node3D
## Renders each aircraft's visual (imported model or placeholder) one per frame, for checking:
##   godot --path . --write-movie movie/x/f.png --fixed-fps 2 --quit-after N res://tools/model_sheet.tscn -- [--from=K]
var ids: Array = []
var _i := 0
var _current: Node3D
var _cam: Camera3D
var _label: Label

func _ready() -> void:
	ids = Array(Content.aircraft_ids())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--from="):
			_i = int(a.trim_prefix("--from="))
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
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 28)
	layer.add_child(_label)

func _process(_d: float) -> void:
	if _current:
		_current.queue_free()
	if _i >= ids.size():
		return
	var spec := Content.aircraft(ids[_i])
	_current = ModelBuilder.build(spec)
	add_child(_current)
	var d := maxf(spec.wingspan, spec.length) * 1.6
	_cam.position = Vector3(d * 0.7, d * 0.35, d * 0.7)
	_cam.look_at(Vector3.ZERO)
	_label.text = "%d %s (%s) %s" % [_i, ids[_i], spec.il2_class, "imported" if _current.get_meta("imported", false) else "PLACEHOLDER"]
	_i += 1
