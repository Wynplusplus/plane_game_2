class_name SoundBank
## Procedurally synthesised sounds (no audio assets): built once on first use and cached.
## Engine: a looping firing-pulse waveform (pitch-shifted by RPM at runtime); guns: noise
## bursts with a body thump; explosion: decaying rumble; wind: filtered noise loop.

const RATE := 22050
static var _cache: Dictionary = {}

static func get_sound(id: String) -> AudioStreamWAV:
	if not _cache.has(id):
		_cache[id] = _make(id)
	return _cache[id]

static func _make(id: String) -> AudioStreamWAV:
	match id:
		"engine":
			return _engine()
		"mg":
			return _shot(0.045, 900.0, 0.55, 11)
		"cannon":
			return _shot(0.11, 260.0, 0.9, 12)
		"explosion":
			return _explosion()
		"hit":
			return _hit()
		"wind":
			return _wind()
	return _hit()

static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w

## One second loop of a 12-cylinder-ish engine at the reference RPM: firing pulses at
## 120 Hz (an integer number per loop, so it loops seamlessly) with harmonics and roughness.
static func _engine() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var n := RATE
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var ph := fmod(t * 120.0, 1.0)
		var pulse := exp(-ph * 9.0) - 0.15
		var v := pulse * 0.55 + sin(TAU * 60.0 * t) * 0.18 + sin(TAU * 240.0 * t) * 0.08
		lp += (rng.randf_range(-1, 1) - lp) * 0.25
		v += lp * 0.12
		s[i] = v * 0.7
	return _wav(s, true)

static func _shot(length: float, body_hz: float, gain: float, seed_: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var n := int(length * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t / (length * 0.3))
		lp += (rng.randf_range(-1, 1) - lp) * 0.45
		s[i] = (lp * 0.8 + sin(TAU * body_hz * t * (1.0 - t * 3.0)) * 0.6) * env * gain
	return _wav(s, false)

static func _explosion() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n := int(1.8 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := minf(1.0, t * 80.0) * exp(-t * 2.2)
		lp += (rng.randf_range(-1, 1) - lp) * 0.08
		lp2 += (lp - lp2) * 0.2
		s[i] = (lp2 * 3.5 + sin(TAU * 45.0 * t) * 0.3 * exp(-t * 4.0)) * env
	return _wav(s, false)

static func _hit() -> AudioStreamWAV:
	var n := int(0.06 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = sin(TAU * 1400.0 * t) * exp(-t * 70.0) * 0.6 + sin(TAU * 300.0 * t) * exp(-t * 40.0) * 0.4
	return _wav(s, false)

static func _wind() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var n := RATE * 2
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		lp += (rng.randf_range(-1, 1) - lp) * 0.06
		lp2 += (lp - lp2) * 0.3
		s[i] = lp2 * 2.5
	# Cross-fade the ends so the loop has no click.
	var fade := 2000
	for i in fade:
		var f := float(i) / fade
		s[i] = s[i] * f + s[n - fade + i] * (1.0 - f)
	s.resize(n - fade)
	return _wav(s, true)
