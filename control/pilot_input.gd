class_name PilotInput
extends RefCounted
## Everything a pilot (human, bot or network peer) can tell an aircraft in one tick.
## Aircraft read only this, so every controller goes through the same code path.

## true: the instructor flies toward aim_dir and pitch/yaw/roll are overrides.
## false: pitch/yaw/roll drive the control surfaces directly.
var mouse_aim: bool = true
## World-space direction the pilot wants the nose to point (mouse-aim mode).
var aim_dir: Vector3 = Vector3.FORWARD
var pitch: float = 0.0
var yaw: float = 0.0
var roll: float = 0.0
## 0..1 normal range, up to 1.1 = war emergency power.
var throttle: float = 1.0
var flaps: float = 0.0
var fire_primary: bool = false
var fire_secondary: bool = false

func copy_from(other: PilotInput) -> void:
	mouse_aim = other.mouse_aim
	aim_dir = other.aim_dir
	pitch = other.pitch
	yaw = other.yaw
	roll = other.roll
	throttle = other.throttle
	flaps = other.flaps
	fire_primary = other.fire_primary
	fire_secondary = other.fire_secondary
