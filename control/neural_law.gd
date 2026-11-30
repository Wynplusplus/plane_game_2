class_name NeuralLaw
extends RefCounted
## Alternative mouse-aim law: a small neural network (multi-layer perceptron) trained to bring
## the nose onto the aim and settle there in the least time. It is residual: it sees the aim,
## the aircraft's state and the hand-tuned chase law's command, and adds a correction to that
## command (an untrained network adds nothing, so training starts from the chase law and only
## keeps what flies better). Everything after it is shared with the chase law: the g and AoA
## limiters, ground avoidance, the key override.
##
## Trained by tools/nn/train.py with evolution strategies in this game's physics, scored on
## reaching the aim quickly and settling without overshoot or wobble. The weights are data:
## control/neural_law.json.

const WEIGHTS_PATH := "res://control/neural_law.json"
const N_IN := 25

static var _default_params := PackedFloat32Array()
static var _default_layers: Array = []

var params := PackedFloat32Array()   # all weights and biases, layer by layer: W (out x in), b
var layers: Array = []                # sizes, e.g. [25, 32, 32, 3]
var _prev_aim := Vector3.ZERO
var _prev_out := Vector3.ZERO
var _has_prev := false
var _x := PackedFloat32Array()
var _h := PackedFloat32Array()

static func load_default() -> void:
	if not _default_params.is_empty():
		return
	var f := FileAccess.open(WEIGHTS_PATH, FileAccess.READ)
	if f == null:
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary) or not d.has("params") or not d.has("layers"):
		return
	_default_layers = d.layers.map(func(v): return int(v))
	_default_params = PackedFloat32Array(d.params)

func _init() -> void:
	load_default()
	params = _default_params
	layers = _default_layers

func ready() -> bool:
	return not layers.is_empty() and params.size() == param_count(layers)

static func param_count(sizes: Array) -> int:
	var n := 0
	for i in sizes.size() - 1:
		n += int(sizes[i]) * int(sizes[i + 1]) + int(sizes[i + 1])
	return n

func reset() -> void:
	_has_prev = false
	_prev_out = Vector3.ZERO

## The network's inputs: the aim in the body frame and how it moves, body rates, attitude,
## speed and the aircraft's capabilities (so one network serves every aircraft).
func features(a: InstructorAssist, aim: Vector3, dt: float, base: Vector3) -> PackedFloat32Array:
	var b := a.global_transform.basis
	var right := b.x
	var up := b.y
	var fwd := -b.z
	var aim_rate := Vector3.ZERO
	if _has_prev and dt > 1e-5:
		aim_rate = (aim - _prev_aim) / dt
	_prev_aim = aim
	_has_prev = true
	var v := a.linear_velocity.length()
	var vc := maxf(a.corner_speed, 1.0)
	var q_ratio := v * v * a.air_density / (vc * vc * 1.225)
	var w: Vector3 = a.local_angular_velocity
	_x.resize(N_IN)
	_x[0] = aim.dot(right)
	_x[1] = aim.dot(up)
	_x[2] = aim.dot(fwd)
	_x[3] = fwd.angle_to(aim) / PI
	_x[4] = clampf(aim_rate.dot(right), -2.0, 2.0)
	_x[5] = clampf(aim_rate.dot(up), -2.0, 2.0)
	_x[6] = w.x * 0.5
	_x[7] = w.y * 0.5
	_x[8] = w.z * 0.5
	_x[9] = Vector3.UP.dot(right)
	_x[10] = Vector3.UP.dot(up)
	_x[11] = Vector3.UP.dot(fwd)
	_x[12] = v / vc - 1.0
	_x[13] = clampf(q_ratio, 0.0, 3.0) - 1.0
	_x[14] = clampf(rad_to_deg(a.angle_of_attack) / maxf(a.alpha_limit_deg, 1.0), -2.0, 2.0)
	_x[15] = clampf(a.sideslip * 5.0, -2.0, 2.0)
	_x[16] = _prev_out.x
	_x[17] = _prev_out.y
	_x[18] = _prev_out.z
	_x[19] = a.fbw_pitch_rate()
	_x[20] = a.max_angular_rates.z * 0.2
	_x[21] = a.max_angular_rates.y * 0.5
	_x[22] = base.x
	_x[23] = base.y
	_x[24] = base.z
	return _x

## Forward pass: tanh hidden layers, tanh output. Returns (pitch, yaw, roll) in this project's
## convention (+pitch nose up, +yaw nose left, +roll left), each -1..1.
func forward(x: PackedFloat32Array) -> Vector3:
	var inp := x
	var o := 0
	for li in layers.size() - 1:
		var n_in: int = layers[li]
		var n_out: int = layers[li + 1]
		var out := PackedFloat32Array()
		out.resize(n_out)
		for j in n_out:
			var s := 0.0
			var row := o + j * n_in
			for i in n_in:
				s += params[row + i] * inp[i]
			out[j] = tanh(s + params[o + n_in * n_out + j])
		o += n_in * n_out + n_out
		inp = out
	return Vector3(inp[0], inp[1], inp[2])

## Within this many degrees of the aim the network's correction fades out, so the chase law's
## integrator does the final hold exactly (the network shapes the approach and the arrival).
const HOLD_FADE_DEG := 2.0

## One tick: the chase law's command `base` plus the network's correction, clamped.
func step(a: InstructorAssist, aim: Vector3, dt: float, base: Vector3) -> Vector3:
	var x := features(a, aim, dt, base)
	var gate := clampf(rad_to_deg(x[3] * PI) / HOLD_FADE_DEG, 0.0, 1.0)
	var out := (base + forward(x) * gate).clamp(-Vector3.ONE, Vector3.ONE)
	_prev_out = out
	return out
