class_name MouseAimRig
extends Node3D
## Camera rig for mouse aim. The mouse turns an aim frame that is independent of the
## aircraft's attitude; the camera sits behind the aircraft looking along the aim, and the
## instructor flies the nose to it. Loops work: the aim frame pitches through the vertical
## and re-levels itself afterwards. Hold free look to look around without moving the aim.

@export var sensitivity: float = 0.0022
@export var distance: float = 15.0
@export var height: float = 3.2
@export var relevel_rate: float = 1.5

var target: Aircraft
var camera: Camera3D
var aim_basis := Basis()
var look_offset := Vector2.ZERO
var free_look: bool = false
## Set by the controller while the flight keys are held: the mouse then moves the camera
## only (free look), as in the reference game.
var keys_free_look: bool = false
var cockpit: bool = false
var zoomed: bool = false
const FOV := 70.0
const ZOOM_FOV := 38.0
const VIEW_FOLLOW_RATE := 18.0
var _view_q := Quaternion.IDENTITY
var snap_view: bool = false
var invert_y: bool = false
var base_fov: float = FOV

func _ready() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings:
		sensitivity *= settings.mouse_sensitivity
		invert_y = settings.invert_y
		base_fov = settings.fov
	camera = Camera3D.new()
	camera.fov = base_fov
	camera.near = 0.2
	camera.far = 40000.0
	# Placed every rendered frame from the aircraft's interpolated transform already.
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	camera.current = true

func reset_to(direction: Vector3, snap := false) -> void:
	aim_basis = Basis.looking_at(direction.normalized(), Vector3.UP)
	look_offset = Vector2.ZERO
	snap_view = snap_view or snap

func aim_direction() -> Vector3:
	return -aim_basis.z

func apply_mouse(relative: Vector2) -> void:
	if invert_y:
		relative.y = -relative.y
	# Zooming magnifies the view: turn the aim proportionally less, so the circle moves as far
	# on screen per mouse movement as without zoom.
	var s := sensitivity * zoom_factor()
	if free_look:
		look_offset -= relative * s
		look_offset.y = clampf(look_offset.y, -1.4, 1.4)
		return
	aim_basis = Basis(Vector3.UP, -relative.x * s) * aim_basis
	aim_basis = (aim_basis * Basis(Vector3.RIGHT, -relative.y * s)).orthonormalized()

## Screen magnification relative to the normal field of view (1 unzoomed, < 1 zoomed).
func zoom_factor() -> float:
	if camera == null or base_fov <= 0.0:
		return 1.0
	return tan(deg_to_rad(camera.fov) * 0.5) / tan(deg_to_rad(base_fov) * 0.5)

func _process(delta: float) -> void:
	free_look = Input.is_action_pressed("free_look") or keys_free_look
	zoomed = Input.is_action_pressed("zoom")
	camera.fov = lerpf(camera.fov, ZOOM_FOV * base_fov / FOV if zoomed else base_fov, minf(1.0, delta * 10.0))
	if not free_look:
		look_offset = look_offset.lerp(Vector2.ZERO, minf(1.0, delta * 6.0))
	_relevel(delta)
	if target == null or not is_instance_valid(target):
		return
	var t := target.get_global_transform_interpolated()
	var wanted := (aim_basis * Basis(Vector3.UP, look_offset.x) * Basis(Vector3.RIGHT, look_offset.y)).get_rotation_quaternion()
	# Light smoothing so the camera swings (rather than jumps) back behind the aircraft when
	# the aim is reset after flying on the keys; fast enough not to be felt as lag.
	if _view_q == Quaternion.IDENTITY or snap_view:
		_view_q = wanted
		snap_view = false
	_view_q = _view_q.slerp(wanted, 1.0 - exp(-delta * VIEW_FOLLOW_RATE))
	var view := Basis(_view_q)
	if cockpit:
		camera.global_transform = Transform3D(view, t.origin + t.basis * Vector3(0, 0.75, 0.3))
	else:
		camera.global_transform = Transform3D(view, t.origin + view * Vector3(0, height, distance))

## Rolls the aim frame back to world-up after it has gone over the top, so the horizon
## ends up level again (unless the aim is near vertical, where "up" is undefined).
func _relevel(delta: float) -> void:
	var fwd := -aim_basis.z
	if absf(fwd.y) > 0.95:
		return
	var wanted_up := (Vector3.UP - fwd * fwd.dot(Vector3.UP)).normalized()
	var angle := aim_basis.y.signed_angle_to(wanted_up, fwd)
	aim_basis = (Basis(fwd, angle * minf(1.0, relevel_rate * delta)) * aim_basis).orthonormalized()
