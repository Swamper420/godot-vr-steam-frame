extends Node3D
## King of the Hill: a ring of storm lanterns round a band of trampled, dyed snow. Whoever stands in
## it alone earns points; it moves on after a while. The host decides, peers draw what they are told.

const SEGMENTS := 72
const LANTERNS := 8
const CLAIM_TIME := 2.5     # s alone in the ring before it counts
const NEUTRAL := Color(1.0, 0.72, 0.38)

var ctl: Node
var _active := false
var _site := 0
var _pos := Vector3.ZERO
var _radius := 5.0
var _holder_pid := 0
var _holder_team := 0
var _claim_pid := 0
var _claim_team := 0
var _progress := 0.0
var _contested := false
var _move_at := 0.0
var _point_acc := 0.0
var _warned := false
var _scan_at := 0.0

var _ring: MeshInstance3D
var _lanterns: MultiMeshInstance3D
var _flag: MeshInstance3D
var _ring_mat: ShaderMaterial
var _flag_mat: ShaderMaterial
var _lamp_mat: ShaderMaterial
var _tint := NEUTRAL
var _built := false


func _ready() -> void:
	visible = false
	set_process(false)


func info() -> Dictionary:
	return {active = _active, pos = _pos, radius = _radius, holder_pid = _holder_pid, holder_team = _holder_team,
		contested = _contested, progress = _progress, claim_pid = _claim_pid, claim_team = _claim_team,
		moves_in = maxf(_move_at - ctl.now(), 0.0) if _active else -1.0}


func state() -> Dictionary:
	return {active = _active, site = _site, hp = _holder_pid, ht = _holder_team, cp = _claim_pid, ct = _claim_team,
		p = _progress, c = _contested, m = _move_at - ctl.now()}


func apply_state(s: Dictionary) -> void:
	if not s.active:
		return
	var moved: bool = s.site != _site or not _active
	_holder_pid = s.hp
	_holder_team = s.ht
	_claim_pid = s.cp
	_claim_team = s.ct
	_progress = s.p
	_contested = s.c
	_move_at = ctl.now() + s.m
	_site = s.site
	if moved and _active:
		_show_site()


func prepare(cfg: Dictionary) -> void:
	_radius = float(cfg.hill_radius)
	if cfg.mode == Defs.Mode.KING_OF_THE_HILL:
		_build()


func start() -> void:
	if ctl.cfg.mode != Defs.Mode.KING_OF_THE_HILL:
		return
	_active = true
	if Net.is_host():
		_site = 0
		_clear_hold()
		_move_at = ctl.now() + float(ctl.cfg.hill_hold)
		_warned = false
		_point_acc = 0.0
	_show_site()
	ctl.mark_dirty()


func stop() -> void:
	_active = false
	visible = false
	set_process(false)


func _sites() -> Array:
	var list: Array = ctl.spawns.points("hill")
	return list if list.size() else ctl.spawns.points("player")


func _clear_hold() -> void:
	_holder_pid = 0
	_holder_team = 0
	_claim_pid = 0
	_claim_team = 0
	_progress = 0.0
	_contested = false


# ------------------------------------------------------------------ host

func host_tick(delta: float) -> void:
	if not _active:
		return
	var real := delta / maxf(Engine.time_scale, 0.01)
	var left: float = _move_at - ctl.now()
	var n := _sites().size()
	if n > 1:
		if left <= 10.0 and not _warned and float(ctl.cfg.hill_hold) > 20.0:
			_warned = true
			ctl.say("hill_soon", {}, 1)
		if left <= 0.0:
			_site = _next_site(n)
			_move_at = ctl.now() + float(ctl.cfg.hill_hold)
			_warned = false
			_clear_hold()
			_show_site()
			ctl.cast(&"_rpc_hill_moved", [state()])
			ctl.say("hill_moved", {}, 2)
	elif left <= 0.0:
		_move_at = ctl.now() + float(ctl.cfg.hill_hold)
	var inside := _inside()
	var sides := {}
	for p: Node in inside:
		sides[ctl.team_of(p.pid) if ctl.cfg.teams else p.pid] = p.pid
	var was := _contested
	_contested = sides.size() > 1
	if _contested != was:
		ctl.mark_dirty()
		if _contested and (_holder_pid or _holder_team):
			ctl.say("hill_contested", {}, 0)
	if _contested:
		return
	if sides.is_empty():
		if _progress > 0.0 and not (_holder_pid or _holder_team):
			_progress = maxf(_progress - real / CLAIM_TIME, 0.0)
			ctl.mark_dirty()
		return
	var key: int = sides.keys()[0]
	var pid: int = sides[key]
	var held: int = _holder_team if ctl.cfg.teams else _holder_pid
	if held != key:
		var claim: int = _claim_team if ctl.cfg.teams else _claim_pid
		if claim != key:
			_claim_pid = pid
			_claim_team = key if ctl.cfg.teams else 0
			_progress = 0.0
		_progress += real / CLAIM_TIME
		ctl.mark_dirty()
		if _progress >= 1.0:
			_progress = 1.0
			_holder_pid = pid if not ctl.cfg.teams else 0
			_holder_team = key if ctl.cfg.teams else 0
			_point_acc = 0.0
			if ctl.cfg.teams: ctl.say("hill_taken_team", {t = key}, 1)
			else: ctl.say("hill_taken", {n = ctl.pname(pid)}, 1)
		return
	for p: Node in inside:
		ctl.book.row(p.pid).hill_time += real
	_point_acc += real
	if _point_acc >= float(ctl.cfg.hill_point):
		_point_acc -= float(ctl.cfg.hill_point)
		# In teams the point goes to whoever has stood here longest, so the sum stays one per tick.
		var best: int = pid
		for p: Node in inside:
			if ctl.book.row(p.pid).hill_time > ctl.book.row(best).hill_time: best = p.pid
		ctl.scoring.add(best, 1, "hill")


func _next_site(n: int) -> int:
	var opts := []
	for i in n:
		if i != _site: opts.append(i)
	return opts.pick_random()


func _inside() -> Array:
	var out := []
	for p: Node in ctl.players():
		if ctl.alive(p):
			var d: Vector3 = p.feet_position() - _pos
			if Vector2(d.x, d.z).length() <= _radius and absf(d.y) < 3.0:
				out.append(p)
	return out


# ------------------------------------------------------------------ looks

func _show_site() -> void:
	var list := _sites()
	if list.is_empty():
		return
	_pos = list[_site % list.size()].origin
	_build()
	_drape()
	visible = true
	set_process(true)


func _process(delta: float) -> void:
	var want := NEUTRAL
	if _holder_team:
		want = ctl.targets.team_color(_holder_team)
	elif _holder_pid:
		want = ctl.book.rows.get(_holder_pid, {}).get("color", NEUTRAL)
	_tint = _tint.lerp(want, 1.0 - exp(-delta * 4.0))
	var claim := _tint
	if not (_holder_pid or _holder_team) or (_claim_pid != _holder_pid and _progress < 1.0):
		claim = ctl.targets.team_color(_claim_team) if _claim_team else ctl.book.rows.get(_claim_pid, {}).get("color", NEUTRAL)
	_ring_mat.set_shader_parameter(&"tint", _tint)
	_ring_mat.set_shader_parameter(&"claim_tint", claim)
	_ring_mat.set_shader_parameter(&"progress", 0.0 if _progress >= 1.0 else _progress)
	_ring_mat.set_shader_parameter(&"contested", 1.0 if _contested else 0.0)
	_flag_mat.set_shader_parameter(&"tint", _tint)
	_lamp_mat.set_shader_parameter(&"tint", _tint.lerp(NEUTRAL, 0.55))


func _height(x: float, z: float) -> float:
	return Game.world.ground_height(x, z) if Game.world.has_method("ground_height") else _pos.y


func _build() -> void:
	if _built:
		return
	_built = true
	_ring_mat = ShaderMaterial.new()
	_ring_mat.shader = load("res://match/shaders/hill_ring.gdshader")
	_ring = MeshInstance3D.new()
	_ring.mesh = ArrayMesh.new()
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	_lamp_mat = ShaderMaterial.new()
	_lamp_mat.shader = load("res://match/shaders/lantern.gdshader")
	_lanterns = MultiMeshInstance3D.new()
	_lanterns.multimesh = MultiMesh.new()
	_lanterns.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_lanterns.multimesh.mesh = load("res://match/models/lantern.res")
	_lanterns.multimesh.instance_count = LANTERNS
	_lanterns.material_override = _lamp_mat
	add_child(_lanterns)
	_flag_mat = ShaderMaterial.new()
	_flag_mat.shader = load("res://match/shaders/flag.gdshader")
	_flag = MeshInstance3D.new()
	_flag.mesh = load("res://match/models/flag.res")
	_flag.material_override = _flag_mat
	add_child(_flag)


## Lays the band over the real snow surface.
func _drape() -> void:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	# across the band: outer foot, outer lip, trough edge, trough edge, inner lip, inner foot
	var off := [0.62, 0.34, 0.14, -0.14, -0.34, -0.62]
	var lift := [-0.03, 0.055, 0.02, 0.02, 0.055, -0.03]
	var rows: int = off.size()
	for i in SEGMENTS + 1:
		var a := TAU * i / SEGMENTS
		var dir := Vector3(sin(a), 0, cos(a))
		for j in rows:
			var wob := 0.05 * sin(a * 7.0 + j) + 0.03 * sin(a * 17.0 + j * 2.0)
			var p: Vector3 = _pos + dir * (_radius + off[j] + wob * 0.6)
			p.y = _height(p.x, p.z) + lift[j] * (1.0 + wob * 6.0)
			v.append(p)
			uv.append(Vector2(float(i) / SEGMENTS, float(j) / (rows - 1)))
			nrm.append((Vector3.UP * 2.0 + dir * (float(rows - 1) * 0.5 - j) * -0.35).normalized())
	for i in SEGMENTS:
		for j in rows - 1:
			var a := i * rows + j
			idx.append_array([a, a + rows, a + 1, a + 1, a + rows, a + rows + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	var m: ArrayMesh = _ring.mesh
	m.clear_surfaces()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	m.surface_set_material(0, _ring_mat)
	for i in LANTERNS:
		var a := TAU * (i + 0.5) / LANTERNS
		var p := _pos + Vector3(sin(a), 0, cos(a)) * (_radius + 0.15)
		p.y = _height(p.x, p.z) - 0.02
		var b := Basis(Vector3.UP, a * 3.1).rotated(Vector3.RIGHT, 0.06 * sin(a * 5.0))
		_lanterns.multimesh.set_instance_transform(i, Transform3D(b, p))
	_flag.position = Vector3(_pos.x, _height(_pos.x, _pos.z), _pos.z)
