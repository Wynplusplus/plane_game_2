extends "res://tests/diag_jitter.gd"
## Mouse-aim feel (user feedback: rocking back and forth). Small aim movements are flown
## with yaw, not by banking; hand tremor must not move the wings.

const Spit := preload("res://aircraft/data/spitfire_mk5.gd")

func _metric(line: String, key: String) -> float:
	var i := line.find(key)
	return float(line.substr(i + key.length()).split(" ")[0])

func test_holding_still_does_not_rock() -> void:
	var r: String = await sweep(Spit.make(), 0.0, 0.15)
	note(r)
	check(_metric(r, "bank wobble rms ") < 0.5, "wings rock with hand tremor: " + r)

func test_small_flicks_use_yaw() -> void:
	var r1: String = await flicks(Spit.make(), 1.0)
	var r3: String = await flicks(Spit.make(), 3.0)
	note(r1)
	note(r3)
	check(_metric(r1, "max bank ") < 2.0, "1 deg flick banks: " + r1)
	check(_metric(r3, "max bank ") < 6.0, "3 deg flick banks: " + r3)

func test_fast_sweep_is_smooth() -> void:
	var r: String = await sweep(Spit.make(), 10.0, 0.05)
	note(r)
	check(_metric(r, "bank wobble rms ") < 1.5 and _metric(r, "nose err rms ") < 0.6, "10 deg/s sweep: " + r)
