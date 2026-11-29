class_name TargetDrone
extends Node
## A simple practice target: flies its aircraft through the instructor on a gently weaving
## heading at constant altitude. Real bots come with M6.

var aircraft: Aircraft
var base_heading := Vector3.FORWARD
var altitude := 1500.0
var weave_deg := 25.0
var period := 14.0
var _t := 0.0

func _physics_process(delta: float) -> void:
	if aircraft == null or not is_instance_valid(aircraft) or aircraft.destroyed:
		return
	_t += delta
	var yaw := deg_to_rad(weave_deg) * sin(TAU * _t / period)
	var heading := base_heading.rotated(Vector3.UP, yaw)
	var climb := clampf((altitude - aircraft.altitude) * 0.003, -0.15, 0.15)
	aircraft.pilot.aim_dir = (heading * cos(climb) + Vector3.UP * sin(climb)).normalized()
	aircraft.pilot.throttle = 0.85
