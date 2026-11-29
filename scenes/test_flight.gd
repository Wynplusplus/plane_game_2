extends Node
## Free flight test: one aircraft in the air over flat ground.
## 1-3 pick the aircraft, R resets, M toggles mouse aim / direct, V toggles camera, F3 debug.

const SPAWN_ALT := 1500.0
const SPAWN_SPEED := 110.0

var world: FlatWorld
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var spec: AircraftSpec
var recorder: FlightRecorder

const AIRCRAFT := ["spitfire_mk5", "bf109_f4", "p51d"]

static func load_spec(id: String) -> AircraftSpec:
	return load("res://aircraft/data/%s.gd" % id).make()

func _ready() -> void:
	var id: String = AIRCRAFT[0]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--aircraft="):
			id = arg.trim_prefix("--aircraft=")
	spec = load_spec(id)
	world = FlatWorld.new()
	add_child(world)
	rig = MouseAimRig.new()
	add_child(rig)
	controller = PlayerController.new()
	add_child(controller)
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Hud.new()
	hud.rig = rig
	hud.controller = controller
	layer.add_child(hud)
	recorder = FlightRecorder.new()
	recorder.rig = rig
	add_child(recorder)
	_spawn()

func _spawn() -> void:
	if aircraft and is_instance_valid(aircraft):
		aircraft.queue_free()
	aircraft = Aircraft.create(spec)
	aircraft.ground_height_func = world.ground_height
	aircraft.body_entered.connect(_on_hit)
	world.add_child(aircraft)
	aircraft.start_in_air(Vector3(0, SPAWN_ALT, 0), Vector3.FORWARD, SPAWN_SPEED)
	aircraft.reset_physics_interpolation()
	controller.attach(aircraft, rig)
	recorder.aircraft = aircraft
	hud.aircraft = aircraft
	hud.message = ""

func _on_hit(_body: Node) -> void:
	if aircraft.linear_velocity.length() > 15.0 and hud.message == "":
		hud.message = "Crashed at %d km/h - R to restart" % roundi(aircraft.linear_velocity.length() * 3.6)
		aircraft.pilot.throttle = 0.0
		controller.throttle = 0.0

## --demo (after --): swings the aim around for screenshots and smoke tests.
## --log-aim: prints nose-vs-aim error (angle and screen pixels) once per second.
func _process(delta: float) -> void:
	var args := OS.get_cmdline_user_args()
	if "--demo" in args and Engine.get_frames_drawn() > 60:
		rig.apply_mouse(Vector2(120.0 * delta, -10.0 * delta))
	for arg in args:
		if arg.begins_with("--aim-pitch=") and Engine.get_frames_drawn() == 60:
			var pitch := deg_to_rad(float(arg.trim_prefix("--aim-pitch=")))
			rig.reset_to(Vector3(0, sin(pitch), -cos(pitch)))
	if "--autosave" in args and Engine.get_frames_drawn() == 420:
		print("flight recording saved: ", recorder.save())
	if "--log-aim" in args and Engine.get_frames_drawn() % 60 == 0 and is_instance_valid(aircraft):
		var t := aircraft.get_global_transform_interpolated()
		var nose := -t.basis.z
		var aim := rig.aim_direction()
		var cam := rig.camera
		var p_nose := cam.unproject_position(t.origin + nose * Hud.FAR)
		var p_aim := cam.unproject_position(t.origin + aim * Hud.FAR)
		var up_err := rad_to_deg(asin(clampf(nose.dot(aim.cross(Vector3.UP).cross(aim).normalized() * -1.0), -1.0, 1.0)))
		print("t %.1f nose-aim %.2f deg (vertical %+.2f) px %s ias %d alt %d thr %.2f aoa %.1f" % [Time.get_ticks_msec() / 1000.0, rad_to_deg(nose.angle_to(aim)), up_err, p_nose - p_aim, roundi(aircraft.ias() * 3.6), roundi(aircraft.altitude), aircraft.pilot.throttle, rad_to_deg(aircraft.angle_of_attack)])

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_flight"):
		_spawn()
	elif event.is_action_pressed("save_recording"):
		var path := recorder.save()
		print("flight recording saved: ", path)
		hud.flash("Recording saved" if path != "" else "Recording FAILED")
	elif event is InputEventKey and event.pressed and not event.echo:
		var index: int = event.physical_keycode - KEY_1
		if index >= 0 and index < AIRCRAFT.size():
			spec = load_spec(AIRCRAFT[index])
			_spawn()
