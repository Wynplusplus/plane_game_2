class_name AircraftAudio
extends Node3D
## Sounds of one aircraft: engine (pitch and volume from power and speed), gunfire while
## the trigger is held and there is ammunition, wind rush by airspeed. 3D, so other
## aircraft are heard from where they are; the camera is the listener.

const MG_RATE := 16.0       # sounds per second while firing (not every round)
const CANNON_RATE := 9.0

var aircraft: Aircraft
var _engine: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D
var _mg: AudioStreamPlayer3D
var _cannon: AudioStreamPlayer3D
var _mg_t := 0.0
var _cannon_t := 0.0

func _ready() -> void:
	_engine = _player("engine", 0.0, 40.0)
	_engine.play()
	_wind = _player("wind", -12.0, 12.0)
	_wind.play()
	_mg = _player("mg", -2.0, 30.0)
	_mg.max_polyphony = 4
	_cannon = _player("cannon", 0.0, 40.0)
	_cannon.max_polyphony = 4
	aircraft.shot_down.connect(func(_a, _att, _c): _engine.volume_db = -12.0)
	aircraft.crashed_into_ground.connect(func(_a, _s): _engine.stop(); _wind.stop())

func _player(id: String, db: float, unit_size: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = SoundBank.get_sound(id)
	p.volume_db = db
	p.unit_size = unit_size
	p.max_distance = 4000.0
	p.attenuation_filter_cutoff_hz = 6000.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	add_child(p)
	return p

func _physics_process(delta: float) -> void:
	if aircraft == null or aircraft.crashed:
		return
	var e := aircraft.engine
	var power := clampf(e.power_w / 900000.0, 0.0, 1.4) if e.running else 0.0
	var ias := aircraft.ias()
	# RPM follows the prop: governor near constant in flight, windmilling with speed.
	var rpm_ratio := clampf(0.55 + 0.35 * power + ias / 900.0, 0.4, 1.35) if e.running else clampf(ias / 300.0, 0.0, 0.6)
	_engine.pitch_scale = rpm_ratio
	_engine.volume_db = linear_to_db(maxf(0.15 + 0.85 * minf(power, 1.0), 0.02)) if e.running else -30.0
	_wind.volume_db = linear_to_db(clampf(ias / 200.0, 0.01, 1.2)) - 8.0
	_wind.pitch_scale = clampf(0.6 + ias / 250.0, 0.6, 1.8)
	var firing := aircraft.pilot.fire_primary and aircraft.can_fight()
	if not firing:
		return
	_mg_t -= delta
	_cannon_t -= delta
	if _mg_t <= 0.0 and aircraft.weapons.total_ammo("mg").x > 0:
		_mg_t = 1.0 / MG_RATE
		_mg.pitch_scale = randf_range(0.92, 1.08)
		_mg.play()
	if _cannon_t <= 0.0 and aircraft.weapons.total_ammo("cannon").x > 0:
		_cannon_t = 1.0 / CANNON_RATE
		_cannon.pitch_scale = randf_range(0.92, 1.05)
		_cannon.play()
