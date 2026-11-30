class_name Wire
extends RefCounted
## Compact binary encoding of what goes over the network every tick: snapshots (server ->
## clients) and pilot input (client -> server). Fixed layouts with quantised values keep a
## 16-aircraft snapshot well under one UDP packet, and decoding never trusts the sender:
## a short or malformed buffer decodes to an empty result.
##
## Snapshot: header, then per aircraft
##   id u16, flags u8, throttle u8, position 3 x f32, rotation 4 x s16, velocity 3 x s16
##   (0.05 m/s), angular velocity 3 x s16 (0.002 rad/s) [, damage: hp per part u16 (0.1)]
## Flags: 1 destroyed, 2 crashed, 4 firing, 8 gear down, 16 damage follows, 32 on fire,
## 64 oil leak.

const VEL_STEP := 0.05
const ANG_STEP := 0.002
const HP_STEP := 0.1
const HEADER := 4 + 4 + 4 + 4 + 2 + 1
const PER_AIRCRAFT := 2 + 1 + 1 + 12 + 8 + 6 + 6

static func _s16(v: float) -> int:
	return clampi(roundi(v), -32767, 32767)

static func parts() -> Array:
	return DamageModel.PARTS.keys()

## state = [position, rotation, velocity, angular velocity, throttle, flags] (as before);
## damage = DamageModel.export_state() or null.
static func encode_snapshot(time: float, time_left: float, tickets0: int, tickets1: int, match_index: int, planes: Array) -> PackedByteArray:
	var n_parts := parts().size()
	var b := PackedByteArray()
	b.resize(HEADER + planes.size() * (PER_AIRCRAFT + n_parts * 2))
	b.encode_float(0, time)
	b.encode_float(4, time_left)
	b.encode_s32(8, tickets0)
	b.encode_s32(12, tickets1)
	b.encode_s16(16, clampi(match_index, -32768, 32767))
	b.encode_u8(18, mini(planes.size(), 255))
	var o := HEADER
	for p: Array in planes:
		var id: int = p[0]
		var s: Array = p[1]
		var dmg: Variant = p[2] if p.size() > 2 else null
		var flags: int = int(s[5]) & 15
		if dmg != null:
			flags |= 16 | (32 if dmg[1] else 0) | (64 if dmg[2] else 0)
		b.encode_u16(o, id)
		b.encode_u8(o + 2, flags)
		b.encode_u8(o + 3, clampi(roundi(float(s[4]) * 200.0), 0, 255))
		var pos: Vector3 = s[0]
		b.encode_float(o + 4, pos.x)
		b.encode_float(o + 8, pos.y)
		b.encode_float(o + 12, pos.z)
		var q: Quaternion = (s[1] as Quaternion).normalized()
		b.encode_s16(o + 16, _s16(q.x * 32767.0))
		b.encode_s16(o + 18, _s16(q.y * 32767.0))
		b.encode_s16(o + 20, _s16(q.z * 32767.0))
		b.encode_s16(o + 22, _s16(q.w * 32767.0))
		var v: Vector3 = s[2]
		var w: Vector3 = s[3]
		for k in 3:
			b.encode_s16(o + 24 + k * 2, _s16(v[k] / VEL_STEP))
			b.encode_s16(o + 30 + k * 2, _s16(w[k] / ANG_STEP))
		o += PER_AIRCRAFT
		if dmg != null:
			var values: Array = dmg[0]
			for k in n_parts:
				b.encode_u16(o, clampi(roundi(float(values[k]) / HP_STEP), 0, 65535))
				o += 2
	b.resize(o)
	return b

## [time, time_left, tickets0, tickets1, planes, match_index] with planes as
## [id, state(, damage)] - the same shapes encode_snapshot takes. [] if malformed.
static func decode_snapshot(b: PackedByteArray) -> Array:
	if b.size() < HEADER:
		return []
	var n_parts := parts().size()
	var count := b.decode_u8(18)
	var planes := []
	var o := HEADER
	for i in count:
		if o + PER_AIRCRAFT > b.size():
			return []
		var id := b.decode_u16(o)
		var flags := b.decode_u8(o + 2)
		var throttle := b.decode_u8(o + 3) / 200.0
		var pos := Vector3(b.decode_float(o + 4), b.decode_float(o + 8), b.decode_float(o + 12))
		var q := Quaternion(b.decode_s16(o + 16) / 32767.0, b.decode_s16(o + 18) / 32767.0,
			b.decode_s16(o + 20) / 32767.0, b.decode_s16(o + 22) / 32767.0)
		q = q.normalized() if q.length_squared() > 0.25 else Quaternion.IDENTITY
		var v := Vector3.ZERO
		var w := Vector3.ZERO
		for k in 3:
			v[k] = b.decode_s16(o + 24 + k * 2) * VEL_STEP
			w[k] = b.decode_s16(o + 30 + k * 2) * ANG_STEP
		if not pos.is_finite():
			return []
		o += PER_AIRCRAFT
		var entry := [id, [pos, q, v, w, throttle, flags & 15]]
		if flags & 16:
			if o + n_parts * 2 > b.size():
				return []
			var values := []
			for k in n_parts:
				values.append(b.decode_u16(o) * HP_STEP)
				o += 2
			entry.append([values, flags & 32 != 0, flags & 64 != 0])
		planes.append(entry)
	return [b.decode_float(0), b.decode_float(4), b.decode_s32(8), b.decode_s32(12), planes, b.decode_s16(16)]

## Pilot input: seq u32, flags u8 (1 mouse aim, 2 aim active, 4 gear down, 8 fire 1,
## 16 fire 2, 32 stronger rudder, 64 stronger push, 128 neural mouse-aim law), aim 3 x s16, pitch/yaw/roll 3 x s16, throttle u8, flaps u8, brake u8,
## instructor response u8.
const INPUT_SIZE := 4 + 1 + 6 + 6 + 3 + 1

static func encode_input(seq: int, p: PilotInput) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(INPUT_SIZE)
	b.encode_u32(0, seq)
	var flags := (1 if p.mouse_aim else 0) | (2 if p.aim_active else 0) | (4 if p.gear_down else 0) \
		| (8 if p.fire_primary else 0) | (16 if p.fire_secondary else 0) | (32 if p.rudder_boost else 0) | (64 if p.push_boost else 0) | (128 if p.neural_aim else 0)
	b.encode_u8(4, flags)
	var aim := p.aim_dir.normalized()
	for k in 3:
		b.encode_s16(5 + k * 2, _s16(aim[k] * 32767.0))
	b.encode_s16(11, _s16(clampf(p.pitch, -1, 1) * 32767.0))
	b.encode_s16(13, _s16(clampf(p.yaw, -1, 1) * 32767.0))
	b.encode_s16(15, _s16(clampf(p.roll, -1, 1) * 32767.0))
	b.encode_u8(17, clampi(roundi(p.throttle * 200.0), 0, 255))
	b.encode_u8(18, clampi(roundi(p.flaps * 255.0), 0, 255))
	b.encode_u8(19, clampi(roundi(p.brake * 255.0), 0, 255))
	b.encode_u8(20, clampi(roundi(p.response * 255.0), 0, 255))
	return b

## Applies a received input to `p` (values clamped to their legal ranges). Returns the
## sequence number, or -1 if the buffer is malformed.
static func decode_input(b: PackedByteArray, p: PilotInput) -> int:
	if b.size() != INPUT_SIZE:
		return -1
	var flags := b.decode_u8(4)
	var aim := Vector3(b.decode_s16(5), b.decode_s16(7), b.decode_s16(9)) / 32767.0
	p.mouse_aim = flags & 1 != 0
	p.aim_active = flags & 2 != 0
	p.gear_down = flags & 4 != 0
	p.fire_primary = flags & 8 != 0
	p.fire_secondary = flags & 16 != 0
	p.rudder_boost = flags & 32 != 0
	p.push_boost = flags & 64 != 0
	p.neural_aim = flags & 128 != 0
	if aim.length() > 0.5:
		p.aim_dir = aim.normalized()
	p.pitch = b.decode_s16(11) / 32767.0
	p.yaw = b.decode_s16(13) / 32767.0
	p.roll = b.decode_s16(15) / 32767.0
	p.throttle = minf(b.decode_u8(17) / 200.0, 1.1)
	p.flaps = b.decode_u8(18) / 255.0
	p.brake = b.decode_u8(19) / 255.0
	p.response = b.decode_u8(20) / 255.0
	return b.decode_u32(0)
