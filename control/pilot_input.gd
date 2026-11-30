class_name PilotInput
extends RefCounted
## Everything a pilot (human, bot or network peer) can tell an aircraft in one tick.
## Aircraft read only this, so every controller goes through the same code path.

## true: the instructor flies toward aim_dir and pitch/yaw/roll are overrides.
## false: pitch/yaw/roll drive the control surfaces directly.
var mouse_aim: bool = true
## World-space direction the pilot wants the nose to point (mouse-aim mode).
var aim_dir: Vector3 = Vector3.FORWARD
## Mouse-aim mode only: false while the pilot flies with the keys. The instructor then stops
## steering toward aim_dir and only assists (rate damping, G/AoA limits) the key inputs -
## like the reference game, where holding flight keys frees the mouse to look around.
var aim_active: bool = true
var pitch: float = 0.0
var yaw: float = 0.0
var roll: float = 0.0
## 0..1 normal range, up to 1.1 = war emergency power.
var throttle: float = 1.0
var flaps: float = 0.0
var gear_down: bool = false
var brake: float = 0.0
var fire_primary: bool = false
var fire_secondary: bool = false
## Mouse aim: the instructor uses a stronger rudder (the player's "stronger rudder" setting).
var rudder_boost: bool = false
## Mouse aim: fly with the trained neural network law instead of the chase law.
var neural_aim: bool = false
## Mouse aim: instructor response, 0 smooth .. 0.5 normal .. 1 sharp (player setting).
var response: float = 0.5
## Mouse aim: the instructor may push harder (always on for players, off for bots).
var push_boost: bool = false

func copy_from(other: PilotInput) -> void:
	mouse_aim = other.mouse_aim
	aim_dir = other.aim_dir
	aim_active = other.aim_active
	pitch = other.pitch
	yaw = other.yaw
	roll = other.roll
	throttle = other.throttle
	flaps = other.flaps
	gear_down = other.gear_down
	brake = other.brake
	fire_primary = other.fire_primary
	fire_secondary = other.fire_secondary
