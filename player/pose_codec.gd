extends RefCounted
## Player pose <-> 59 bytes. Positions relative to the feet in mm, rotations smallest-three.
## Everything another machine needs to draw a player and test hits against him.

const SIZE := 59
const F_ALIVE := 1; const F_FLOOR := 2; const F_CROUCH := 4; const F_SPRINT := 8
const F_FROZEN := 16; const F_VR := 32; const F_MENU := 64; const F_SHIELD_UP := 128

## Snapshot keys: flags, feet, vel, yaw, head(Transform3D rel. feet), hands[2] (Transform3D rel. feet),
## curls PackedFloat32Array(10), held[2] type or -1, packed[2] 0..1, shield (0..1), shield_style, shield_mount,
## shield_tilt deg, health 0..1, effects bitmask, pouch
static func encode(s: Dictionary) -> PackedByteArray:
	var b := PackedByteArray(); b.resize(SIZE)
	b[0] = s.flags
	_put24(b, 1, s.feet.x); _put24(b, 4, s.feet.y); _put24(b, 7, s.feet.z)
	for i in 3: b.encode_s8(10 + i, clampi(roundi(s.vel[i] * 10.0), -127, 127))
	b.encode_u16(13, roundi(fposmod(s.yaw, TAU) / TAU * 65535.0) & 0xFFFF)
	_put_xf(b, 15, s.head); _put_xf(b, 25, s.hands[0]); _put_xf(b, 35, s.hands[1])
	for i in 5:
		b[45 + i] = roundi(clampf(s.curls[i * 2], 0, 1) * 15.0) << 4 | roundi(clampf(s.curls[i * 2 + 1], 0, 1) * 15.0)
	for i in 2:
		b[50 + i] = (int(s.held[i]) + 1) << 4 | roundi(clampf(s.packed[i], 0, 1) * 15.0)
	b[52] = roundi(clampf(s.shield, 0, 1) * 255.0)
	b[53] = int(s.shield_style) & 3 | (int(s.shield_mount) & 3) << 2 | (clampi(int(s.pouch), 0, 15) << 4)
	b.encode_s8(54, clampi(roundi(s.shield_tilt), -127, 127))
	b[55] = 0 if s.health <= 0.0 else maxi(1, roundi(clampf(s.health, 0, 1) * 255.0))
	b.encode_u16(56, int(s.effects) & 0xFFFF)
	b[58] = int(s.get("serial", 0)) & 0xFF
	return b


static func decode(b: PackedByteArray) -> Dictionary:
	if b.size() != SIZE:
		return {}
	var curls := PackedFloat32Array(); curls.resize(10)
	for i in 5:
		curls[i * 2] = (b[45 + i] >> 4) / 15.0; curls[i * 2 + 1] = (b[45 + i] & 15) / 15.0
	return {
		flags = b[0], feet = Vector3(_get24(b, 1), _get24(b, 4), _get24(b, 7)),
		vel = Vector3(b.decode_s8(10), b.decode_s8(11), b.decode_s8(12)) * 0.1,
		yaw = b.decode_u16(13) / 65535.0 * TAU,
		head = _get_xf(b, 15), hands = [_get_xf(b, 25), _get_xf(b, 35)], curls = curls,
		held = [(b[50] >> 4) - 1, (b[51] >> 4) - 1], packed = [(b[50] & 15) / 15.0, (b[51] & 15) / 15.0],
		shield = b[52] / 255.0, shield_style = b[53] & 3, shield_mount = (b[53] >> 2) & 3, pouch = b[53] >> 4,
		shield_tilt = float(b.decode_s8(54)), health = b[55] / 255.0, effects = b.decode_u16(56), serial = b[58],
	}


static func _put24(b: PackedByteArray, o: int, v: float) -> void:
	var i := clampi(roundi(v * 1000.0), -8388607, 8388607) + 8388608
	b[o] = i & 255; b[o + 1] = (i >> 8) & 255; b[o + 2] = (i >> 16) & 255


static func _get24(b: PackedByteArray, o: int) -> float:
	return float((b[o] | b[o + 1] << 8 | b[o + 2] << 16) - 8388608) / 1000.0


static func _put_xf(b: PackedByteArray, o: int, x: Transform3D) -> void:
	for i in 3: b.encode_s16(o + i * 2, clampi(roundi(x.origin[i] * 2000.0), -32767, 32767))   # 0.5 mm, +-16 m
	var q := x.basis.get_rotation_quaternion()
	var c := [q.x, q.y, q.z, q.w]; var m := 0
	for i in 4:
		if absf(c[i]) > absf(c[m]): m = i
	var sg := -1.0 if c[m] < 0.0 else 1.0
	var out := m; var sh := 2
	for i in 4:
		if i != m:
			out |= clampi(roundi((c[i] * sg * 0.70710678 * 2.0 * 0.5 + 0.5) * 1023.0), 0, 1023) << sh; sh += 10
	b.encode_u32(o + 6, out)


static func _get_xf(b: PackedByteArray, o: int) -> Transform3D:
	var p := Vector3(b.decode_s16(o), b.decode_s16(o + 2), b.decode_s16(o + 4)) / 2000.0
	var v := b.decode_u32(o + 6); var m := v & 3; var sh := 2; var sum := 0.0
	var c := [0.0, 0.0, 0.0, 0.0]
	for i in 4:
		if i != m:
			c[i] = (((v >> sh) & 1023) / 1023.0 - 0.5) * 1.41421356; sh += 10; sum += c[i] * c[i]
	c[m] = sqrt(maxf(0.0, 1.0 - sum))
	return Transform3D(Basis(Quaternion(c[0], c[1], c[2], c[3]).normalized()), p)
