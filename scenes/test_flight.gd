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
	hud.aircraft = aircraft
	hud.message = ""

func _on_hit(_body: Node) -> void:
	if aircraft.linear_velocity.length() > 15.0 and hud.message == "":
		hud.message = "Crashed at %d km/h - R to restart" % roundi(aircraft.linear_velocity.length() * 3.6)
		aircraft.pilot.throttle = 0.0
		controller.throttle = 0.0

## --demo (after --): swings the aim around for screenshots and smoke tests.
func _process(delta: float) -> void:
	if "--demo" in OS.get_cmdline_user_args() and Engine.get_frames_drawn() > 60:
		rig.apply_mouse(Vector2(120.0 * delta, -10.0 * delta))

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_flight"):
		_spawn()
	elif event is InputEventKey and event.pressed and not event.echo:
		var index: int = event.physical_keycode - KEY_1
		if index >= 0 and index < AIRCRAFT.size():
			spec = load_spec(AIRCRAFT[index])
			_spawn()
