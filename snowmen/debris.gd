class_name SnowmenDebris
extends Node3D
## Loose pieces: broken snow, carrots, coal, sticks, hats and the heaps they leave. A tiny ballistic
## simulation in flat arrays drawn with one MultiMesh per kind of piece. Purely cosmetic and local.

enum T { CHUNK, CRUMB, COAL, CARROT, STICK, SHARD, TOPHAT, BUCKET, BOBBLE, CONE, CROWN, LID, DOOR }
const MESH := ["chunk_a_1", "chunk_b_1", "coal_0", "carrot_0", "stick_0", "shard_0", "hat_tophat_1", "hat_bucket_1", "hat_bobble_1", "hat_cone_1", "hat_crown_1", "shield_lid_1", "shield_door_1"]
const REST := [0.55, 0.5, 0.6, 0.03, 0.03, 0.12, 0.10, 0.12, 0.10, 0.12, 0.10, 0.04, 0.06]   # resting height / size
const MAX := 256
const PILES := 20
const PILE_LIFE := 70.0

var cap := 48
var _n := 0
var _type := PackedByteArray()
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _rot: Array[Quaternion] = []
var _ang := PackedVector3Array()
var _size := PackedFloat32Array()
var _born := PackedFloat32Array()
var _life := PackedFloat32Array()
var _gy := PackedFloat32Array()
var _sleep := PackedByteArray()
var _tint := PackedColorArray()
var _mm: Array[MultiMeshInstance3D] = []
var _count := PackedInt32Array()
var _dirty := false
var _moving := 0
var _t := 0.0
var _melt_check := 0.0
var _ground: Callable
var _pile_mm: MultiMeshInstance3D
var _piles: Array[Dictionary] = []     # {pos, size, born, yaw, seed}
var _pile_busy := false


func setup(r: SnowmenRender, ground: Callable) -> void:
	_ground = ground
	for a: Variant in [_type, _pos, _vel, _ang, _size, _born, _life, _gy, _sleep, _tint]:
		a.resize(MAX)
	_rot.resize(MAX)
	_count.resize(MESH.size())
	for m: String in MESH:
		var mi := r.prop_mmi(m, MAX)
		_mm.append(mi)
	_pile_mm = r.prop_mmi("pile_0", PILES)


func clear() -> void:
	_n = 0
	_piles.clear()
	_dirty = true
	_pile_busy = true


func warm(on: bool, p: Vector3) -> void:
	for mi: MultiMeshInstance3D in _mm + [_pile_mm]:
		mi.multimesh.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ONE * 0.002), p))
		mi.multimesh.set_instance_custom_data(0, Color.WHITE)
		mi.multimesh.visible_instance_count = 1 if on else 0
		mi.visible = on
	_dirty = true
	_pile_busy = true


func emit(type: int, p: Vector3, v: Vector3, size: float, life := 18.0, tint := Color.WHITE, basis_ := Quaternion.IDENTITY) -> void:
	if cap <= 0:
		return
	var i := _n
	if _n >= cap:
		i = _oldest()
	else:
		_n += 1
	_type[i] = type
	_pos[i] = p
	_vel[i] = v
	_rot[i] = basis_
	_ang[i] = Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6)) * (0.35 if type >= T.TOPHAT else 1.0)
	_size[i] = size
	_born[i] = _t
	_life[i] = life * randf_range(0.8, 1.2)
	_gy[i] = _ground.call(p.x, p.z, p.y - 1.0)
	_sleep[i] = 0
	_tint[i] = tint
	_dirty = true


func _oldest() -> int:
	var b := 0
	for i in _n:
		if _born[i] < _born[b]:
			b = i
	return b


## Pile of loose snow that swells as the body comes down, then slowly melts away.
func pile(p: Vector3, size: float) -> void:
	if _piles.size() >= PILES:
		_piles.pop_front()
	_piles.append({pos = p, size = size, born = _t, yaw = randf() * TAU, seed = randf()})
	_pile_busy = true


func tick(dt: float) -> void:
	_t += dt
	if _n:
		_step(dt)
		_draw()
	elif _dirty:
		_draw()
	if _pile_busy or not _piles.is_empty():
		_draw_piles()


func _step(dt: float) -> void:
	var i := 0
	_moving = 0
	while i < _n:
		if _t - _born[i] > _life[i]:
			_remove(i)
			continue
		if _sleep[i]:
			i += 1
			continue
		_moving += 1
		var v := _vel[i]
		v.y -= 9.81 * dt
		v *= 1.0 - 0.25 * dt
		var p := _pos[i] + v * dt
		var h: float = _size[i] * REST[_type[i]]
		if p.y - h < _gy[i] and v.y < 0.0:
			_gy[i] = _ground.call(p.x, p.z, _gy[i])
			if p.y - h < _gy[i]:
				p.y = _gy[i] + h
				if v.y < -1.6 and _type[i] != T.CHUNK or v.y < -4.0:
					v = Vector3(v.x * 0.45, -v.y * 0.18, v.z * 0.45)
					_ang[i] *= 0.4
				else:
					v = Vector3(v.x, 0.0, v.z) * maxf(1.0 - dt * 9.0, 0.0)
					_ang[i] *= maxf(1.0 - dt * 8.0, 0.0)
					if v.length_squared() < 0.02:
						_sleep[i] = 1
		var w := _ang[i]
		var wl := w.length()
		if wl > 0.05:
			_rot[i] = (Quaternion(w / wl, wl * dt) * _rot[i]).normalized()
		_vel[i] = v
		_pos[i] = p
		i += 1


func _remove(i: int) -> void:
	_n -= 1
	_dirty = true
	if i == _n:
		return
	_type[i] = _type[_n]; _pos[i] = _pos[_n]; _vel[i] = _vel[_n]; _rot[i] = _rot[_n]; _ang[i] = _ang[_n]; _size[i] = _size[_n]
	_born[i] = _born[_n]; _life[i] = _life[_n]; _gy[i] = _gy[_n]; _sleep[i] = _sleep[_n]; _tint[i] = _tint[_n]


func _draw() -> void:
	if _moving == 0 and not _dirty and _t < _melt_check:
		return
	_dirty = false
	_melt_check = _t + 0.2
	_count.fill(0)
	for i in _n:
		var ty := _type[i]
		var c := _count[ty]
		var mm := _mm[ty].multimesh
		var left := _life[i] - (_t - _born[i])
		var s := _size[i] * clampf(left / 3.0, 0.0, 1.0)
		var p := _pos[i]
		if left < 3.0:
			p.y -= _size[i] * REST[ty] * (1.0 - left / 3.0)
		mm.set_instance_transform(c, Transform3D(Basis(_rot[i]).scaled(Vector3(s, s, s)), p))
		var t := _tint[i]
		mm.set_instance_custom_data(c, Color(t.r, t.g, t.b, _size[i]))
		_count[ty] = c + 1
	for k in _mm.size():
		_mm[k].multimesh.visible_instance_count = _count[k]
		_mm[k].visible = _count[k] > 0


func _draw_piles() -> void:
	_pile_busy = false
	var mm := _pile_mm.multimesh
	var i := 0
	var c := 0
	while i < _piles.size():
		var d := _piles[i]
		var age: float = _t - d.born
		if age > PILE_LIFE:
			_piles.remove_at(i)
			_pile_busy = true
			continue
		var g := smoothstep(0.0, 0.9, age)
		var m := 1.0 - smoothstep(PILE_LIFE * 0.35, PILE_LIFE, age)
		if age < 1.0 or age > PILE_LIFE * 0.35 or not d.has("i") or d.i != c:
			d.i = c
			var s: float = d.size * (0.55 + 0.45 * g) * (0.75 + 0.25 * m)
			mm.set_instance_transform(c, Transform3D(Basis(Vector3.UP, d.yaw).scaled(Vector3(s, d.size * g * (0.06 + 0.94 * m) + 0.001, s)), d.pos))
			mm.set_instance_custom_data(c, Color(1, 1, 1, d.seed))
		c += 1
		i += 1
	mm.visible_instance_count = c
	_pile_mm.visible = c > 0


## A whole snowman comes apart. c = section centres in the world, rad = their radii.
func collapse(a: SnowmenAgent, impulse: Vector3) -> void:
	var secs: Array = a.info.secs
	var big: float = a.info.torso_r * a.scale_f
	var budget := clampi(roundi(cap * (0.34 if a.kind != Defs.Snowman.KING else 0.8)), 4, 90)
	var per := maxi(budget * 6 / 10 / secs.size(), 1)
	for i in secs.size():
		if i == secs.size() - 1 and not a.has_head():
			continue
		var rr: float = float(secs[i][1]) * a.scale_f
		var c := a.pos + a._root_basis() * (a._sec_center(i) * a.scale_f)
		var up := float(i) / secs.size()
		for k in per:
			var d := Vector3(randf_range(-1, 1), randf_range(-0.6, 0.8), randf_range(-1, 1)).normalized()
			var sz := rr * randf_range(0.34, 0.62) if k < 2 else rr * randf_range(0.14, 0.32)
			emit(T.CHUNK if k < 2 else T.CRUMB, c + d * rr * 0.55, d * randf_range(0.4, 1.7) + impulse * (0.25 + up * 0.5) * randf_range(0.4, 1.0) + Vector3(0, randf_range(0.0, 1.3), 0), sz, 14.0)
	var hp := a.head_position()
	if a.has_head():
		_face(a, hp, impulse)
	for side: int in [1, -1]:
		if a.has_arm(side):
			arm(a, side, impulse)
	if SnowmenPose.has_part(a.r, a.slot, SnowmenRender.G.BUTTON):
		for k in 2:
			emit(T.COAL, a.chest_position() - a.look_dir() * -big, a.look_dir() * randf_range(0.5, 1.6) + impulse * 0.3, 0.026, 25.0, Color(7, 6.6, 6.2))
	pile(Vector3(a.pos.x, a.ground_y - 0.03, a.pos.z), a.info.base_r * a.scale_f * 1.75)


func _face(a: SnowmenAgent, hp: Vector3, impulse: Vector3) -> void:
	var fwd := a.look_dir()
	var hr: float = a.info.head_r * a.scale_f
	for k in 5:
		var side := a._root_basis().x * randf_range(-0.5, 0.5) * hr
		emit(T.COAL, hp + fwd * hr + side, fwd * randf_range(0.3, 1.5) + side * 4.0 + impulse * 0.4 + Vector3(0, randf_range(0, 1.5), 0), hr * randf_range(0.10, 0.17), 30.0)
	if a.kind == Defs.Snowman.SNIPER or a.kind == Defs.Snowman.KING:
		emit(T.SHARD, hp + fwd * (hr + 0.1), fwd + impulse * 0.4, hr * 0.5, 16.0)
	else:
		emit(T.CARROT, hp + fwd * (hr + 0.1), fwd * 1.2 + impulse * 0.4 + Vector3(0, 1.0, 0), hr / 0.232, 35.0, Color.WHITE, a._root_basis().get_rotation_quaternion())
	hat(a, impulse)


func hat(a: SnowmenAgent, impulse: Vector3) -> void:
	if a._rest.hat >= 0 and SnowmenPose.has_part(a.r, a.slot, 20):
		var o := a.slot * SnowmenRender.STRIDE
		var p := a.r.pose
		emit(T.TOPHAT + int(a._rest.hat), a.head_position() + Vector3(0, a.info.head_r * a.scale_f * 0.8, 0), impulse * 0.5 + Vector3(randf_range(-0.8, 0.8), 2.4, randf_range(-0.8, 0.8)),
			a.info.head_r / 0.232 * a.scale_f, 35.0, Color(p[o + 48], p[o + 49], p[o + 50]), a._root_basis().get_rotation_quaternion())


func arm(a: SnowmenAgent, side: int, impulse: Vector3) -> void:
	var l: float = a.info.arm_r if side > 0 else a.info.arm_l
	var s := a.pos + a._root_basis() * (a.shoulder(side) * a.scale_f)
	var h := a.hand_position(side)
	emit(T.STICK, (s + h) * 0.5, impulse * 0.45 + (h - s).normalized() * 0.8 + Vector3(0, 1.6, 0), l / 0.72 * a.scale_f, 30.0, Color.WHITE, Quaternion(Vector3.RIGHT, (h - s).normalized()))


func spray(p: Vector3, dir: Vector3, n: int, size: float) -> void:
	for k in n:
		emit(T.CRUMB, p, dir * randf_range(0.6, 2.4) + Vector3(randf_range(-0.9, 0.9), randf_range(0.2, 1.8), randf_range(-0.9, 0.9)), size * randf_range(0.5, 1.3), 6.0)


func ice(p: Vector3, dir: Vector3, n: int, size: float) -> void:
	for k in n:
		emit(T.SHARD, p + Vector3(randf_range(-0.3, 0.3), randf_range(-0.3, 0.3), randf_range(-0.3, 0.3)), dir * randf_range(0.6, 2.0) + Vector3(randf_range(-1.6, 1.6), randf_range(0.5, 2.6), randf_range(-1.6, 1.6)), size * randf_range(0.5, 1.2), 12.0)
