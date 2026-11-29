class_name FlightRecorder
extends Node
## Keeps the last RECORD_SECONDS of the player's flight (aim, attitude, controls, camera)
## at physics rate and writes them to a CSV on demand (F8). Used to reproduce handling
## problems exactly: tests/replay can feed the recorded aim back into the simulation.

const RECORD_SECONDS := 15.0
const FIELDS := [
	"t", "aim_x", "aim_y", "aim_z", "nose_x", "nose_y", "nose_z", "up_x", "up_y", "up_z",
	"vel_x", "vel_y", "vel_z", "alt", "ias_kmh", "cam_up_x", "cam_up_y", "cam_up_z",
	"cmd_pitch", "cmd_yaw", "cmd_roll", "key_pitch", "key_yaw", "key_roll", "throttle",
	"mouse_aim", "aircraft", "angvel_x", "angvel_y", "angvel_z",
]

var aircraft: Aircraft
var rig: MouseAimRig
var _rows: Array[PackedStringArray] = []
var _max_rows: int

func _ready() -> void:
	_max_rows = int(RECORD_SECONDS * Engine.physics_ticks_per_second)

func _physics_process(_delta: float) -> void:
	if aircraft == null or not is_instance_valid(aircraft) or rig == null:
		return
	var p := aircraft.pilot
	var b := aircraft.global_basis
	var v := aircraft.linear_velocity
	var cam_up := rig.aim_basis.y
	var row := PackedStringArray([
		"%.4f" % (Time.get_ticks_usec() / 1e6),
		"%.6f" % p.aim_dir.x, "%.6f" % p.aim_dir.y, "%.6f" % p.aim_dir.z,
		"%.6f" % -b.z.x, "%.6f" % -b.z.y, "%.6f" % -b.z.z,
		"%.6f" % b.y.x, "%.6f" % b.y.y, "%.6f" % b.y.z,
		"%.3f" % v.x, "%.3f" % v.y, "%.3f" % v.z,
		"%.1f" % aircraft.altitude, "%.1f" % (aircraft.ias() * 3.6),
		"%.5f" % cam_up.x, "%.5f" % cam_up.y, "%.5f" % cam_up.z,
		"%.4f" % aircraft.get_control_command("pitch"), "%.4f" % aircraft.get_control_command("yaw"), "%.4f" % aircraft.get_control_command("roll"),
		"%.2f" % p.pitch, "%.2f" % p.yaw, "%.2f" % p.roll, "%.2f" % p.throttle,
		"1" if p.mouse_aim else "0", aircraft.spec.id,
		"%.5f" % aircraft.angular_velocity.x, "%.5f" % aircraft.angular_velocity.y, "%.5f" % aircraft.angular_velocity.z,
	])
	_rows.append(row)
	if _rows.size() > _max_rows:
		_rows.pop_front()

## Writes the buffer; returns the file path (empty on failure).
func save() -> String:
	var dir := ProjectSettings.globalize_path("res://recordings")
	DirAccess.make_dir_recursive_absolute(dir)
	# Keep Godot from importing the CSVs as translation tables.
	if not FileAccess.file_exists(dir.path_join(".gdignore")):
		FileAccess.open(dir.path_join(".gdignore"), FileAccess.WRITE).close()
	var path := "res://recordings/flight_%s.csv" % Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_line(",".join(PackedStringArray(FIELDS)))
	for row in _rows:
		f.store_line(",".join(row))
	f.close()
	return ProjectSettings.globalize_path(path)
