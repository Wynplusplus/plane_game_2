class_name VaporTrails
extends MeshInstance3D
## Wingtip vapour in hard turns (high g in the denser low air) and contrails at altitude,
## drawn as camera-facing ribbons from each wingtip's recent positions (sampled every
## physics tick, so the line is continuous at any speed), fading with age.

const G_ONSET := 4.0
const CONTRAIL_ALT := 7500.0
const VAPOR_LIFE := 1.4
const CONTRAIL_LIFE := 8.0

var aircraft: Aircraft
var _points: Array = [[], []]      # per tip: Array of [position, time, width]
var _mesh := ImmediateMesh.new()
var _time := 0.0

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	material_override = mat
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

func _tip(side: int) -> Vector3:
	var s := aircraft.spec
	return aircraft.global_transform * Vector3((-1.0 if side == 0 else 1.0) * s.wingspan * 0.49, s.wing_y, 0.2)

func _physics_process(delta: float) -> void:
	_time += delta
	if aircraft == null or not is_instance_valid(aircraft):
		return
	var on := false
	var width := 0.25
	if not aircraft.crashed:
		if aircraft.altitude > CONTRAIL_ALT and aircraft.engine.running:
			on = true
			width = 1.2
		elif aircraft.g_load > G_ONSET and aircraft.altitude < 4000.0 and aircraft.ias() > 90.0:
			on = true
			width = 0.07 + 0.03 * (aircraft.g_load - G_ONSET)
	for side in 2:
		var pts: Array = _points[side]
		if on:
			pts.append([_tip(side), _time, width])
		elif not pts.is_empty() and pts[pts.size() - 1][0] != null:
			pts.append([null, _time, 0.0])   # break in the ribbon
		var life := CONTRAIL_LIFE if aircraft.altitude > CONTRAIL_ALT else VAPOR_LIFE
		while not pts.is_empty() and _time - pts[0][1] > life:
			pts.pop_front()

func _process(_delta: float) -> void:
	_mesh.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null or aircraft == null:
		return
	var eye := cam.global_position
	var life := CONTRAIL_LIFE if is_instance_valid(aircraft) and aircraft.altitude > CONTRAIL_ALT else VAPOR_LIFE
	for pts: Array in _points:
		if pts.size() < 2:
			continue
		var open := false
		for i in range(1, pts.size()):
			var a: Array = pts[i - 1]
			var b: Array = pts[i]
			if a[0] == null or b[0] == null:
				if open:
					_mesh.surface_end()
					open = false
				continue
			if not open:
				_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
				open = true
				_strip_vertex(a, pts[i][0], eye, life)
			_strip_vertex(b, a[0], eye, life)
		if open:
			_mesh.surface_end()

## Two vertices across the ribbon at a point, facing the camera.
func _strip_vertex(p: Array, other: Vector3, eye: Vector3, life: float) -> void:
	var at: Vector3 = p[0]
	var along := (at - other).normalized()
	var side := along.cross((eye - at).normalized()).normalized()
	var age := clampf((_time - p[1]) / life, 0.0, 1.0)
	var w: float = p[2] * (1.0 + age * 2.0)
	var c := Color(1, 1, 1, 0.3 * (1.0 - age) * (1.0 - age))
	_mesh.surface_set_color(c)
	_mesh.surface_add_vertex(at + side * w)
	_mesh.surface_set_color(c)
	_mesh.surface_add_vertex(at - side * w)
