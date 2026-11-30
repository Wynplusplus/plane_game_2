class_name PlayerController
extends Node
## Turns keyboard/mouse into the player's aircraft PilotInput each physics tick.
## Mouse-aim mode: the mouse moves the aim (MouseAimRig) and the instructor flies there.
## Holding any flight key (W/S A/D Q/E) hands the aircraft to the keys - the instructor only
## assists them (rate damping, G/AoA limits) - and the mouse becomes a free camera; on
## release the aim is reset to where the nose points. (Matches the reference game's mouse
## and keyboard setup.)
## Direct mode: the mouse is a virtual stick (no centring spring), keys add to it.

const THROTTLE_RATE := 0.5
## Flap positions: up, combat, take-off, landing (mouse wheel steps, F cycles).
const FLAP_STEPS := [0.0, 0.33, 0.66, 1.0]
const MOUSE_STICK_GAIN := 0.004
## Right stick aiming speed (equivalent mouse pixels per second at full deflection).
const AIM_STICK_RATE := 900.0
var _last_throttle_axis := INF

var aircraft: Aircraft
var rig: MouseAimRig
var mouse_aim: bool = true
var throttle: float = 1.0
var flaps: float = 0.0
var stick := Vector2.ZERO
var flap_step: int = 0
var keys_active: bool = false
## Keys override mouse aim on their own axis (true, default) instead of handing the whole
## aircraft to the keys and freeing the mouse (false, the earlier behaviour).
var keys_override: bool = true
## A flight key is held while mouse aim stays on (override mode), for the HUD.
var overriding: bool = false
## Scripted fire (demo / tests).
var demo_fire: bool = false
## While typing (chat), keys don't fly the aircraft; the aim and throttle hold.
var blocked: bool = false
## Seconds the instructor stays off after the last flight-key input (original: ManualHandoffTime).
const MANUAL_HOLD := 1.0
var _manual_hold: float = 0.0

func attach(new_aircraft: Aircraft, new_rig: MouseAimRig) -> void:
	aircraft = new_aircraft
	rig = new_rig
	rig.target = aircraft
	rig.reset_to(-aircraft.global_basis.z, true)
	throttle = aircraft.pilot.throttle
	flaps = 0.0
	flap_step = 0
	stick = Vector2.ZERO
	keys_active = false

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
	elif event.is_action_pressed("instructor_law") and aircraft:
		var laws: Array = Aircraft.LAWS
		aircraft.set_law(laws[(laws.find(aircraft.law) + 1) % laws.size()])
	elif event.is_action_pressed("camera_next"):
		rig.cockpit = not rig.cockpit
	elif event.is_action_pressed("flaps_down"):
		flap_step = mini(flap_step + 1, FLAP_STEPS.size() - 1)
	elif event.is_action_pressed("flaps_up"):
		flap_step = maxi(flap_step - 1, 0)
	elif event.is_action_pressed("gear") and aircraft:
		aircraft.pilot.gear_down = not aircraft.pilot.gear_down
	elif event.is_action_pressed("flaps_cycle"):
		flap_step = (flap_step + 1) % FLAP_STEPS.size()

func _physics_process(delta: float) -> void:
	if aircraft == null or not is_instance_valid(aircraft):
		return
	if Input.is_action_pressed("throttle_up") and not blocked:
		throttle = minf(throttle + THROTTLE_RATE * delta, 1.1)
	if Input.is_action_pressed("throttle_down") and not blocked:
		throttle = maxf(throttle - THROTTLE_RATE * delta, 0.0)
	flaps = FLAP_STEPS[flap_step]

	_throttle_axis()
	var p := aircraft.pilot
	var key_pitch := curve(Input.get_axis("pitch_down", "pitch_up"))
	var key_roll := curve(Input.get_axis("roll_right", "roll_left"))
	var key_yaw := curve(Input.get_axis("yaw_right", "yaw_left"))
	if blocked:
		key_pitch = 0.0
		key_roll = 0.0
		key_yaw = 0.0
	# Right stick moves the aim like the mouse.
	var aim_stick := Input.get_vector("aim_left", "aim_right", "aim_up", "aim_down")
	if aim_stick != Vector2.ZERO:
		rig.apply_mouse(aim_stick * absf(aim_stick.length()) * AIM_STICK_RATE * delta)
	var any_key := key_pitch != 0.0 or key_roll != 0.0 or key_yaw != 0.0
	# Manual handoff (wt-mouse-aim's global "my controls / your controls"): any flight key
	# switches the instructor off on every axis; it stays off until MANUAL_HOLD after the last
	# key input (a quick stir doesn't let it grab back between nudges), then the aim continues
	# from where the nose points and the instructor eases back in.
	if any_key:
		_manual_hold = MANUAL_HOLD
	else:
		_manual_hold = maxf(0.0, _manual_hold - delta)
	var settings: Node = get_node_or_null("/root/Settings")
	if settings:
		keys_override = settings.key_mode != "handoff"
		p.rudder_boost = settings.stronger_rudder
		p.response = settings.instructor_response
		p.neural_aim = settings.aim_law == "neural"
		p.push_boost = true   # players always get the stronger push; bots keep the normal limit
	overriding = mouse_aim and keys_override and any_key
	var manual := mouse_aim and not keys_override and (any_key or _manual_hold > 0.0)
	if keys_active and not manual:
		rig.reset_to(-aircraft.global_basis.z)
	keys_active = manual
	rig.keys_free_look = keys_active
	p.mouse_aim = mouse_aim
	p.aim_active = not keys_active
	p.aim_dir = rig.aim_direction()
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
	p.brake = 1.0 if Input.is_action_pressed("brake") and not blocked else 0.0
	p.fire_primary = (Input.is_action_pressed("fire_primary") and not blocked) or demo_fire
	p.fire_secondary = Input.is_action_pressed("fire_secondary") and not blocked

## Response curve for analog inputs (keys are +-1 and unaffected): blends linear with cubic.
static func curve(v: float) -> float:
	var settings = Engine.get_main_loop().root.get_node_or_null("Settings") if Engine.get_main_loop() else null
	var expo: float = settings.joy_curve if settings else 0.4
	return v * (1.0 - expo) + v * v * v * expo

## HOTAS throttle lever: absolute position (only when it moves, so keys still work).
func _throttle_axis() -> void:
	var settings = get_node_or_null("/root/Settings")
	if settings == null or settings.joy_throttle_axis < 0 or Input.get_connected_joypads().is_empty():
		return
	var raw := Input.get_joy_axis(Input.get_connected_joypads()[0], settings.joy_throttle_axis)
	if settings.joy_throttle_invert:
		raw = -raw
	if absf(raw - _last_throttle_axis) > 0.01:
		_last_throttle_axis = raw
		throttle = remap(raw, -1.0, 1.0, 0.0, 1.1)
