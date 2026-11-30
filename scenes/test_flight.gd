extends Node
## Free flight test: one aircraft in the air over flat ground.
## The aircraft comes from the menu's free-flight page (Esc → Change aircraft); R resets (repaired, rearmed), T spawns a target drone 600 m
## ahead, M toggles mouse aim / direct, V toggles camera, F3 debug, Esc menu.

const SPAWN_ALT := 1500.0
const SPAWN_SPEED := 110.0

var world: Node3D
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var spec: AircraftSpec
var recorder: FlightRecorder
var targets: Array[Aircraft] = []
var pause: PauseMenu

static func load_spec(id: String) -> AircraftSpec:
	return Content.aircraft(id)

## Aircraft and map chosen on the menu's free-flight page.
static var config: Dictionary = {}

func _ready() -> void:
	var settings: Node = get_node_or_null("/root/Settings")
	var id: String = config.get("aircraft", settings.battle.get("aircraft", "") if settings else "")
	if not Content.has_aircraft(id):
		id = "spitfire_mk5" if Content.has_aircraft("spitfire_mk5") else Content.aircraft_ids()[0]
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--aircraft="):
			id = arg.trim_prefix("--aircraft=")
	spec = load_spec(id)
	# Terrain battle map by default; --flat for the old flat test world.
	if "--flat" in OS.get_cmdline_user_args():
		world = FlatWorld.new()
	else:
		var map_id: String = config.get("map", settings.battle.get("map", "coast") if settings else "coast")
		if not Content.has_map(map_id):
			map_id = "coast"
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--map="):
				map_id = arg.trim_prefix("--map=")
		world = TerrainWorld.new(Content.map(map_id))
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
	pause = PauseMenu.new()
	pause.rig = rig
	pause.leave_requested.connect(func():
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	pause.add_button("Change aircraft", func():
		get_tree().paused = false
		load("res://ui/menu.gd").return_page = "freeflight"
		get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	layer.add_child(pause)
	recorder = FlightRecorder.new()
	recorder.rig = rig
	add_child(recorder)
	_spawn()
	var proj := world.get_node("Projectiles") as ProjectileSystem
	proj.hit.connect(func(target, attacker, _at): if attacker == aircraft and target is Aircraft: hud.show_hit())

func _spawn() -> void:
	if aircraft and is_instance_valid(aircraft):
		aircraft.queue_free()
	aircraft = Aircraft.create(spec)
	aircraft.name = "player"
	aircraft.ground_height_func = world.ground_height
	aircraft.shot_down.connect(_on_player_down)
	aircraft.crashed_into_ground.connect(_on_player_crash)
	world.add_child(aircraft)
	var start := Vector3(0, SPAWN_ALT, 0)
	var heading := Vector3.FORWARD
	if world is TerrainWorld:
		var af: Dictionary = world.airfield_for_team(0)
		start = af.center + Vector3(0, SPAWN_ALT, 0)
		heading = Vector3(1, 0, 0)
	aircraft.start_in_air(start, heading, SPAWN_SPEED)
	aircraft.reset_physics_interpolation()
	controller.attach(aircraft, rig)
	recorder.aircraft = aircraft
	hud.aircraft = aircraft
	hud.message = ""

func _on_player_down(_a: Aircraft, _attacker: Node, cause: String) -> void:
	if hud.message == "":
		hud.message = "Shot down (%s) - R to restart" % cause

func _on_player_crash(_a: Aircraft, speed: float) -> void:
	hud.message = "Crashed at %d km/h - R to restart" % roundi(speed * 3.6)
	controller.throttle = 0.0

func _spawn_target(distance := 600.0) -> void:
	# A drone of the same type as the player's aircraft.
	var t := Aircraft.create(load_spec(spec.id))
	t.name = "target_%d" % targets.size()
	t.team = 1
	t.ground_height_func = world.ground_height
	world.add_child(t)
	var fwd := -aircraft.global_basis.z
	fwd = Vector3(fwd.x, 0, fwd.z).normalized()
	t.start_in_air(aircraft.global_position + fwd * distance, fwd, 100.0)
	t.reset_physics_interpolation()
	var drone := TargetDrone.new()
	drone.aircraft = t
	drone.base_heading = fwd
	drone.altitude = aircraft.global_position.y
	t.add_child(drone)
	t.shot_down.connect(func(a, attacker, cause): if attacker == aircraft: hud.show_kill("%s destroyed (%s)" % [a.spec.display_name, cause]))
	targets.append(t)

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
	# --gunnery-demo: spawns a target, aims at it and fires (screenshots / smoke tests).
	if "--gunnery-demo" in args and is_instance_valid(aircraft):
		var frame := Engine.get_frames_drawn()
		if frame == 20:
			_spawn_target(280.0)
		if not targets.is_empty() and is_instance_valid(targets[0]):
			var tg: Aircraft = targets[0]
			var to: Vector3 = tg.global_position - aircraft.global_position
			var lead := Weapons.lead_point(aircraft.global_position, aircraft.linear_velocity, tg.global_position, tg.linear_velocity, aircraft.weapons.main_muzzle_velocity())
			rig.reset_to((lead - aircraft.global_position).normalized())
			controller.demo_fire = frame > 150 and frame < 330 and to.length() < 450.0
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
	if event.is_action_pressed("ui_cancel") and not pause.visible:
		pause.open()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reset_flight"):
		_spawn()
	elif event.is_action_pressed("spawn_target"):
		_spawn_target()
	elif event.is_action_pressed("save_recording"):
		var path := recorder.save()
		print("flight recording saved: ", path)
		hud.flash("Recording saved" if path != "" else "Recording FAILED")
