extends Node
## Training: a guided first flight in five steps - mouse aim, throttle and WEP, flying with
## the keys, gunnery on a drone, landing to repair. Each step has a goal the game checks;
## after a crash the step starts again.

const RING_RADIUS := 300.0

var world: TerrainWorld
var aircraft: Aircraft
var rig: MouseAimRig
var controller: PlayerController
var hud: Hud
var pause: PauseMenu
var step := -1
var _start: Dictionary = {}          # where the current step starts: position, heading, speed, gear
var _target: Aircraft
var _wep_seen := false
var _done_at := -1.0
var _ring: MeshInstance3D

func _ready() -> void:
	world = TerrainWorld.new(Content.map("coast"))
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
	layer.add_child(pause)
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = RING_RADIUS * 0.82
	torus.outer_radius = RING_RADIUS
	torus.rings = 48
	_ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.85, 0.3, 0.75)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring.material_override = mat
	_ring.visible = false
	world.add_child(_ring)
	world.get_node("Projectiles").hit.connect(func(target, attacker, _at): if attacker == aircraft and target is Aircraft: hud.show_hit())
	var af: Dictionary = world.airfield_for_team(0)
	_start = {"pos": af.center + Vector3(2500, 1500, 0), "heading": Vector3(1, 0, 0), "speed": 110.0}
	_next_step()

func _home() -> Dictionary:
	return world.airfield_for_team(0)

func _spawn() -> void:
	if aircraft and is_instance_valid(aircraft):
		aircraft.queue_free()
	aircraft = Aircraft.create(Content.aircraft("spitfire_mk5"))
	aircraft.name = "player"
	aircraft.ground_height_func = world.ground_height
	world.add_child(aircraft)
	aircraft.start_in_air(_start.pos, _start.heading, _start.speed)
	aircraft.reset_physics_interpolation()
	aircraft.shot_down.connect(func(_a, _b, _c): _failed())
	aircraft.crashed_into_ground.connect(func(_a, _s): _failed())
	controller.attach(aircraft, rig)
	controller.set_physics_process(true)
	hud.aircraft = aircraft

func _failed() -> void:
	if _done_at < 0.0:
		hud.message = "Crashed - R to try this step again"

## Waypoint for a ring `dist` ahead along `dir` (horizontal), `up` metres above the start.
func _ring_at(from: Vector3, dir: Vector3, dist: float, up: float) -> Vector3:
	return from + dir.normalized() * dist + Vector3(0, up, 0)

func _show_ring(at: Vector3, facing: Vector3) -> void:
	hud.waypoint = at
	_ring.visible = true
	_ring.global_transform = Transform3D(Basis.looking_at(facing, Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5), at)

func _next_step() -> void:
	step += 1
	_done_at = -1.0
	hud.message = ""
	_ring.visible = false
	hud.waypoint = Vector3.INF
	if step > 0 and aircraft and is_instance_valid(aircraft) and aircraft.can_fight():
		_start = {"pos": aircraft.global_position, "heading": _flat(-aircraft.global_basis.z), "speed": maxf(aircraft.linear_velocity.length(), 90.0)}
	if aircraft == null or not is_instance_valid(aircraft):
		_spawn()
	_setup_step()

func _flat(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0, v.z)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD

func _setup_step() -> void:
	var p: Vector3 = _start.pos
	var h: Vector3 = _start.heading
	match step:
		0:
			hud.objective = "1/5  Mouse aim. Move the mouse: the circle is where you want to go and the instructor flies the aircraft there. Fly through the ring."
			_show_ring(_ring_at(p, h.rotated(Vector3.UP, 0.5), 3000.0, 200.0), h.rotated(Vector3.UP, 0.5))
		1:
			_wep_seen = false
			hud.objective = "2/5  Throttle. Shift and Ctrl change the power. Hold Shift past 100 % for WEP (emergency power - it heats the engine), then fly through the ring."
			_show_ring(_ring_at(p, h.rotated(Vector3.UP, -0.6), 3500.0, -300.0), h.rotated(Vector3.UP, -0.6))
		2:
			hud.objective = "3/5  Keys. Hold W/S, A/D or Q/E: a key overrides the mouse aim on its own axis, and when you let go the aircraft flies back to where the mouse points. Fly through the ring behind you."
			_show_ring(_ring_at(p, -h, 2200.0, 300.0), -h)
		3:
			hud.objective = "4/5  Gunnery. Shoot down the target ahead: put the circle slightly in front of it so the rounds meet it, and hold the left mouse button in short bursts."
			_spawn_target()
		4:
			var af := _home()
			hud.objective = "5/5  Landing. Fly to your airfield. Throttle back, lower the gear (G), add flaps (mouse wheel), touch down and brake (B) to a stop. In a battle this repairs and rearms you."
			hud.waypoint = af.center + Vector3(0, 5, 0)
		_:
			hud.objective = "Training complete! You are ready for a battle. Esc for the menu."
			hud.waypoint = Vector3.INF

func _spawn_target() -> void:
	_target = Aircraft.create(Content.aircraft("bf109_f4"))
	_target.name = "target"
	_target.team = 1
	_target.ground_height_func = world.ground_height
	world.add_child(_target)
	var fwd := _flat(-aircraft.global_basis.z)
	_target.start_in_air(aircraft.global_position + fwd * 700.0 + Vector3(0, 50, 0), fwd, 95.0)
	_target.reset_physics_interpolation()
	var drone := TargetDrone.new()
	drone.aircraft = _target
	drone.base_heading = fwd
	drone.altitude = aircraft.global_position.y + 50.0
	drone.weave_deg = 15.0
	_target.add_child(drone)
	_target.shot_down.connect(func(a, attacker, cause): if attacker == aircraft: hud.show_kill("%s destroyed (%s)" % [a.spec.display_name, cause]))

## The goal of the current step is met.
func step_done() -> bool:
	if aircraft == null or not is_instance_valid(aircraft) or not aircraft.can_fight() and step != 4:
		return false
	var pos := aircraft.global_position
	match step:
		0, 2:
			return pos.distance_to(hud.waypoint) < RING_RADIUS
		1:
			if aircraft.pilot.throttle > 1.0:
				_wep_seen = true
			return _wep_seen and pos.distance_to(hud.waypoint) < RING_RADIUS
		3:
			return _target != null and is_instance_valid(_target) and _target.destroyed
		4:
			var af := _home()
			return not aircraft.crashed and aircraft.gear.down and aircraft.gear.on_ground() \
				and aircraft.linear_velocity.length() < 3.0 and pos.distance_to(af.center) < MatchRules.AIRFIELD_RADIUS
	return false

var _time := 0.0

func _physics_process(delta: float) -> void:
	_time += delta
	if step > 4:
		return
	if _done_at < 0.0 and step_done():
		_done_at = _time
		hud.flash("Well done!")
		_ring.visible = false
	if _done_at >= 0.0 and _time - _done_at > 1.5:
		if _target and is_instance_valid(_target):
			_target.queue_free()
			_target = null
		_next_step()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("reset_flight") and aircraft and (not is_instance_valid(aircraft) or not aircraft.can_fight() or aircraft.crashed):
		if _target and is_instance_valid(_target):
			_target.queue_free()
			_target = null
		_spawn()
		hud.message = ""
		_setup_step()
	elif event.is_action_pressed("ui_cancel") and not pause.visible:
		if step > 4:
			get_tree().change_scene_to_file("res://scenes/menu.tscn")
		else:
			pause.open()
		get_viewport().set_input_as_handled()
