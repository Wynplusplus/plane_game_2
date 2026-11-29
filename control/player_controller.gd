class_name PlayerController
extends Node
## Turns keyboard/mouse into the player's aircraft PilotInput each physics tick.
## Mouse-aim mode: mouse moves the aim (MouseAimRig), keys override single axes.
## Direct mode: the mouse is a virtual stick (no centring spring), keys add to it.

const THROTTLE_RATE := 0.5
const FLAP_RATE := 0.5
const MOUSE_STICK_GAIN := 0.004

var aircraft: Aircraft
var rig: MouseAimRig
var mouse_aim: bool = true
var throttle: float = 1.0
var flaps: float = 0.0
var stick := Vector2.ZERO

func attach(new_aircraft: Aircraft, new_rig: MouseAimRig) -> void:
	aircraft = new_aircraft
	rig = new_rig
	rig.target = aircraft
	rig.reset_to(-aircraft.global_basis.z)
	throttle = aircraft.pilot.throttle
	flaps = 0.0
	stick = Vector2.ZERO

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if mouse_aim or rig.free_look:
			rig.apply_mouse(event.relative)
		else:
			stick += Vector2(event.relative.x, event.relative.y) * MOUSE_STICK_GAIN
			stick = stick.clamp(-Vector2.ONE, Vector2.ONE)
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("control_mode"):
		mouse_aim = not mouse_aim
		stick = Vector2.ZERO
		if aircraft:
			rig.reset_to(-aircraft.global_basis.z)
	elif event.is_action_pressed("camera_next"):
		rig.cockpit = not rig.cockpit

func _physics_process(delta: float) -> void:
	if aircraft == null or not is_instance_valid(aircraft):
		return
	if Input.is_action_pressed("throttle_up"):
		throttle = minf(throttle + THROTTLE_RATE * delta, 1.1)
	if Input.is_action_pressed("throttle_down"):
		throttle = maxf(throttle - THROTTLE_RATE * delta, 0.0)
	if Input.is_action_pressed("flaps_down"):
		flaps = minf(flaps + FLAP_RATE * delta, 1.0)
	if Input.is_action_pressed("flaps_up"):
		flaps = maxf(flaps - FLAP_RATE * delta, 0.0)

	var p := aircraft.pilot
	p.mouse_aim = mouse_aim
	p.aim_dir = rig.aim_direction()
	var key_pitch := Input.get_axis("pitch_down", "pitch_up")
	var key_roll := Input.get_axis("roll_right", "roll_left")
	var key_yaw := Input.get_axis("yaw_right", "yaw_left")
	if mouse_aim:
		p.pitch = key_pitch
		p.roll = key_roll
	else:
		# Mouse forward (up the screen) pushes the stick forward = nose down.
		p.pitch = clampf(stick.y + key_pitch, -1.0, 1.0)
		p.roll = clampf(-stick.x + key_roll, -1.0, 1.0)
	p.yaw = key_yaw
	p.throttle = throttle
	p.flaps = flaps
	p.fire_primary = Input.is_action_pressed("fire_primary")
	p.fire_secondary = Input.is_action_pressed("fire_secondary")
