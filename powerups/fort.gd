extends Node3D
## A curved wall of packed snow bricks with loopholes. Pooled: raise() / reset().
## Each brick has health; what loses its support falls. One draw call, one body.

const ROWS := 4
const COLS := 13
const HEIGHT := 0.33               # one course
const RADIUS := 2.15               # the wall curves round the defender
const SPAN := 112.0                # degrees
const THICK := 0.42
const LOOPHOLES := [3, 6, 9]       # columns open in the third course
const HOLE_ROW := 2
const BRICK_HP := 38.0
const GROW := 0.95                 # s
const SKIRT := COLS                 # loose snow heaped against the foot, one lump per column

var manager: Node
var in_use := false

var _id := 0
var _owner := 0
var _life := 0.0
var _born := 0.0
var _clock := 0.0
var _hp := PackedFloat32Array()     # per brick; <= 0 means gone
var _pos := PackedVector3Array()    # world
var _size := PackedVector3Array()
var _yaw := PackedFloat32Array()
var _row := PackedInt32Array()
var _col := PackedFloat32Array()    # position along the course, half steps in odd rows
var _shape_owner := PackedInt32Array()
var _mm: MultiMeshInstance3D
var _body: StaticBody3D
var _growing := false
var _falling := {}                  # brick -> seconds since it lost its support

static var _mat: ShaderMaterial


func _ready() -> void:
	if _mat == null:
		_mat = ShaderMaterial.new()
		_mat.shader = load("res://powerups/shaders/fort.gdshader")
		_mat.set_shader_parameter(&"tex_detail", load("res://powerups/textures/props_detail.png"))
	for r in ROWS:
		var n := COLS + (r % 2)
		for c in n:
			if r == HOLE_ROW and c in LOOPHOLES:
				continue
			_row.append(r)
			_col.append(c - (0.5 if r % 2 else 0.0))
	_hp.resize(_row.size())
	_pos.resize(_row.size())
	_size.resize(_row.size())
	_yaw.resize(_row.size())
	_mm = MultiMeshInstance3D.new()
	_mm.top_level = true
	_mm.multimesh = MultiMesh.new()
	_mm.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_mm.multimesh.use_custom_data = true
	_mm.multimesh.mesh = load("res://powerups/models/fort_brick.res")
	_mm.multimesh.instance_count = _row.size() + SKIRT
	_mm.material_override = _mat
	_mm.visibility_range_end = 120.0
	add_child(_mm)
	_body = StaticBody3D.new()
	_body.set_script(preload("res://powerups/fort_body.gd"))
	_body.fort = self
	_body.top_level = true
	_body.collision_layer = 0
	_body.collision_mask = 0
	_body.set_meta("surface", "snow")
	add_child(_body)
	for i in _row.size():
		var o := _body.create_shape_owner(_body)
		_body.shape_owner_add_shape(o, BoxShape3D.new())
		_body.shape_owner_set_disabled(o, true)
		_shape_owner.append(o)
	visible = false
	_mm.visible = false
	set_process(false)


func raise(id: int, xform: Transform3D, pid: int, life: float, packed := {}) -> void:
	_id = id
	_owner = pid
	_life = life
	_clock = 0.0
	in_use = true
	global_transform = xform
	_falling.clear()
	var step := deg_to_rad(SPAN) / COLS
	# The circle's centre is behind the anchor, so the wall bows away from the defender.
	var centre := xform * Vector3(0, 0, RADIUS - 0.25)
	var box := AABB(xform.origin, Vector3.ZERO)
	for i in _row.size():
		var a := (_col[i] + 0.5 - COLS * 0.5) * step
		var r := _row[i]
		var dir := xform.basis * Vector3(sin(a), 0, -cos(a))
		var h1 := _hash(i * 3 + 1)
		var h2 := _hash(i * 3 + 2)
		var p := centre + dir * (RADIUS - 0.012 * r + (h1 - 0.5) * 0.06)
		p.y = _ground(p) + HEIGHT * (r + 0.5) - 0.06 + (h2 - 0.5) * 0.02
		_pos[i] = p
		var w := RADIUS * step * (1.10 + 0.07 * h2)
		if r == HOLE_ROW: # bricks beside a loophole stop short of it
			w = RADIUS * step * 1.02
		_size[i] = Vector3(w, HEIGHT * (1.14 if r < ROWS - 1 else 1.0 + 0.22 * h1), THICK * (1.0 - 0.1 * r) * (0.95 + 0.12 * h2))
		_yaw[i] = atan2(-dir.x, -dir.z) + (h1 - 0.5) * 0.14
		_hp[i] = 1.0
		box = box.expand(p)
	if packed.has("hp"):
		_hp = packed.hp
	for i in _row.size():
		var o := _shape_owner[i]
		(_body.shape_owner_get_shape(o, 0) as BoxShape3D).size = _size[i] * Vector3(0.98, 0.98, 0.94)
		_body.shape_owner_set_transform(o, Transform3D(Basis(Vector3.UP, _yaw[i]), _pos[i]))
		_body.shape_owner_set_disabled(o, _hp[i] <= 0.0)
	_mm.custom_aabb = box.grow(0.6)
	_body.collision_layer = Defs.L_WORLD
	_growing = not packed.has("hp")
	visible = true
	_mm.visible = true
	set_process(true)
	for i in _row.size():
		_draw(i, 0.0 if _growing else 1.0)
	if _growing and Game.balls and Game.balls.has_method("burst"):
		for i in range(1, COLS, 3):
			Game.balls.burst(_pos[i] - Vector3(0, 0.1, 0), Vector3.UP, 0.3)


func reset() -> void:
	in_use = false
	visible = false
	_mm.visible = false
	_body.collision_layer = 0
	for o in _shape_owner: _body.shape_owner_set_disabled(o, true)
	_falling.clear()
	set_process(false)


func left() -> float:
	return _life - _clock


func health() -> float:
	var s := 0.0
	for h in _hp: s += maxf(h, 0.0)
	return s / _hp.size()


func summary() -> Dictionary:
	return {id = _id, owner = _owner, pos = global_position, left = left(), health = health()}


func pack() -> Dictionary:
	return {id = _id, owner = _owner, xform = global_transform, left = left(), hp = _hp}


static func _hash(i: int) -> float:
	return fposmod(sin(float(i) * 127.1) * 43758.5453, 1.0)


func _ground(p: Vector3) -> float:
	if Game.world and Game.world.has_method("ground_height"):
		return Game.world.ground_height(p.x, p.z)
	return global_position.y


func _draw(i: int, k: float) -> void:
	if _hp[i] <= 0.0 and not _falling.has(i):
		_mm.multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), _pos[i]))
		if _row[i] == 0:
			_draw_skirt(i, 1.0)
		return
	var s := _size[i] * lerpf(0.55, 1.0, k)
	s.y *= lerpf(0.4, 1.0, k)
	var p := _pos[i] - Vector3(0, (1.0 - k) * (HEIGHT * (_row[i] + 1.3)), 0)
	var b := Basis(Vector3.UP, _yaw[i]) * Basis(Vector3.BACK, (_hash(i * 5) - 0.5) * 0.11)
	if _row[i] == 0:
		_draw_skirt(i, k)
	if _falling.has(i):
		var t: float = _falling[i]
		p.y -= 4.9 * t * t
		b = b * Basis(Vector3.RIGHT, t * 2.2 * (1.0 if i % 2 else -1.0))
		s *= 1.0 - 0.3 * t
	_mm.multimesh.set_instance_transform(i, Transform3D(b.scaled_local(s), p))
	_mm.multimesh.set_instance_custom_data(i, Color(clampf(_hp[i], 0.0, 1.0), _hash(i), [0.9, 0.45, 0.35, 0.2][_row[i]], 1.0 if _row[i] == ROWS - 1 else 0.0))


func _draw_skirt(i: int, k: float) -> void:
	var h := _hash(i * 7 + 3)
	var b := Basis(Vector3.UP, _yaw[i] + (h - 0.5) * 0.5)
	var s := Vector3(_size[i].x * 1.45, 0.2 + 0.12 * h, THICK * (1.75 + 0.5 * _hash(i * 9))) * lerpf(0.3, 1.0, k)
	var p := _pos[i] - Vector3(0, HEIGHT * 0.5 - 0.02, 0)
	_mm.multimesh.set_instance_transform(_row.size() + i, Transform3D(b.scaled_local(s), p))
	_mm.multimesh.set_instance_custom_data(_row.size() + i, Color(1.0, h, 0.25, 1.0))


func _process(delta: float) -> void:
	_clock += delta / maxf(Engine.time_scale, 0.01)
	if _growing:
		var done := true
		for i in _row.size():
			# Courses push up one after another, from the middle outwards.
			var wait := 0.13 * _row[i] + 0.03 * absf(_col[i] - COLS * 0.5)
			var t := clampf((_clock - wait) / (GROW - 0.5), 0.0, 1.0)
			if t < 1.0: done = false
			var k := 1.0 - pow(1.0 - t, 3.0)
			_draw(i, k + 0.05 * sin(t * PI))
		_growing = not done
	for i: int in _falling.keys():
		_falling[i] += delta
		if _falling[i] > 0.34:
			_falling.erase(i)
			_burst(i, 0.28)
		_draw(i, 1.0)


func _burst(i: int, size: float) -> void:
	if Game.balls and Game.balls.has_method("burst"):
		var p := _pos[i]
		if size < 0.3: p.y = _ground(p) + 0.08
		Game.balls.burst(p, Vector3.UP, size)


# ------------------------------------------------------------------ damage

func ball_hit(hit: Dictionary) -> void:
	if not hit.get("local", false):
		return
	var ball: Dictionary = hit.get("ball", {})
	var radius := 0.0
	match int(ball.get("type", 0)):
		Defs.Ball.GIANT: radius = 0.42
		Defs.Ball.EXPLOSIVE: radius = 1.0
	manager.fort_hit(_id, hit.pos - hit.get("normal", Vector3.ZERO) * 0.08, float(ball.get("damage", 10.0)), radius)


## Host: works out what a blow does. Returns {brick: new health}; 0 = knocked out, -1 = lost its support.
func damage_at(pos: Vector3, amount: float, radius: float) -> Dictionary:
	var out := {}
	var best := -1
	var best_d := 0.6
	for i in _hp.size():
		if _hp[i] > 0.0:
			var d := _pos[i].distance_to(pos)
			if radius > 0.0 and d < radius:
				out[i] = maxf(_hp[i] - amount * 1.4 * (1.0 - 0.6 * d / radius) / BRICK_HP, 0.0)
			if d < best_d:
				best_d = d
				best = i
	if best >= 0:
		out[best] = maxf(minf(out.get(best, 1.0), _hp[best] - amount / BRICK_HP), 0.0)
	var after := _hp.duplicate()
	for i: int in out: after[i] = out[i]
	for i: int in _unsupported(after): out[i] = -1.0
	return out


## Bricks stand on the course below (half a brick of overlap is enough) or bridge from a neighbour
## that does.
func _unsupported(hp: PackedFloat32Array) -> Array:
	var held := {}
	var out := []
	for r in ROWS:
		var row := []
		for i in _row.size():
			if _row[i] == r and hp[i] > 0.0: row.append(i)
		for i: int in row:
			if r == 0:
				held[i] = true
				continue
			for j in _row.size():
				if _row[j] == r - 1 and held.has(j) and absf(_col[j] - _col[i]) <= 0.51: held[i] = true
		var bridged := []
		for i: int in row:
			if held.has(i): continue
			for j: int in row:
				if held.has(j) and absf(_col[j] - _col[i]) <= 1.01:
					bridged.append(i)
					break
		for i: int in bridged: held[i] = true
		for i: int in row:
			if not held.has(i): out.append(i)
	return out


func apply_cells(changes: Dictionary) -> void:
	for i: int in changes:
		if i < 0 or i >= _hp.size() or _hp[i] <= 0.0:
			continue
		var v: float = changes[i]
		_hp[i] = v
		if v <= 0.0:
			_body.shape_owner_set_disabled(_shape_owner[i], true)
			if v < 0.0: _falling[i] = 0.0
			else: _burst(i, 0.36)
		if not _growing:
			_draw(i, 1.0)


func crumble() -> void:
	for i in _hp.size():
		if _hp[i] > 0.0 and i % 2 == 0:
			_burst(i, 0.4)
	reset()
