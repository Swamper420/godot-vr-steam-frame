class_name SnowmenFx
extends Node3D
## Ground-slam waves, sniper glints and the puffs of a snowman pulling itself out of a drift.
## Waves are judged on the machine of the player they reach, so jumping over one is always fair.

const WAVE_SPEED := 7.5
const WAVES := 4
const GLINTS := 8

var m: Node
var _wave_mm: MultiMeshInstance3D
var _wave_fallback := false
var _waves: Array[Dictionary] = []
var _glint_mm: MultiMeshInstance3D
var _glints: Array[Dictionary] = []
var _emerging: Array[Dictionary] = []


func setup(manager: Node) -> void:
	m = manager
	if ResourceLoader.exists("res://snowmen/models/wave_0.res"):
		_wave_mm = m.render.prop_mmi("wave_0", WAVES)
	else:
		_wave_fallback = true
		var wmm := MultiMesh.new()
		wmm.transform_format = MultiMesh.TRANSFORM_3D
		wmm.use_custom_data = true
		var torus := TorusMesh.new()
		torus.inner_radius = 0.85
		torus.outer_radius = 1.0
		torus.rings = 24
		torus.ring_segments = 8
		wmm.mesh = torus
		wmm.instance_count = WAVES
		wmm.visible_instance_count = 0
		_wave_mm = MultiMeshInstance3D.new()
		_wave_mm.multimesh = wmm
		_wave_mm.custom_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 500, 4000))
		_wave_mm.visible = false
		_wave_mm.layers = 1 << 18
		m.render.add_child(_wave_mm)
	_wave_mm.material_override = m.render.prop_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = GLINTS
	mm.visible_instance_count = 0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://snowmen/shaders/glint.gdshader")
	_glint_mm = MultiMeshInstance3D.new()
	_glint_mm.multimesh = mm
	_glint_mm.material_override = mat
	_glint_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glint_mm.custom_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 500, 4000))
	_glint_mm.visible = false
	add_child(_glint_mm)


func clear() -> void:
	_waves.clear()
	_glints.clear()
	_emerging.clear()


func warm(on: bool, p: Vector3) -> void:
	for mi: MultiMeshInstance3D in [_wave_mm, _glint_mm]:
		mi.multimesh.set_instance_transform(0, Transform3D(Basis().scaled(Vector3.ONE * 0.002), p))
		mi.multimesh.set_instance_custom_data(0, Color(0.001, 0.001, 0, 0))
		mi.multimesh.visible_instance_count = 1 if on else 0
		mi.visible = on


## [id, team, owner, pos, start radius, reach, damage, height]
func wave(w: Array) -> void:
	if _waves.size() >= WAVES:
		_waves.pop_front()
	_waves.append({id = w[0], team = w[1], owner = w[2], pos = w[3], r = w[4], r0 = w[4], reach = w[5], dmg = w[6], h = w[7], done = [], puff = 0.0, turn = randf()})
	for k in 7:
		var a := k / 7.0 * TAU
		m.burst_at((w[3] as Vector3) + Vector3(sin(a), 0.15 / maxf(w[4], 0.1), cos(a)) * float(w[4]), 0.17)
	if Game.atmosphere and Game.atmosphere.has_method("stamp_snow"):
		Game.atmosphere.stamp_snow(w[3], w[4] * 1.3, 0.25)


func glint(a: SnowmenAgent, dur: float) -> void:
	if _glints.size() < GLINTS:
		_glints.append({a = a, id = a.id, t = 0.0, dur = dur})


func emerge(a: SnowmenAgent) -> void:
	_emerging.append({a = a, id = a.id, next = 0.0})


func tick(dt: float) -> void:
	_tick_waves(dt)
	_tick_glints(dt)
	var i := _emerging.size() - 1
	while i >= 0:
		var e := _emerging[i]
		var a: SnowmenAgent = e.a
		if a.id != e.id or a.act != SnowmenAgent.Act.EMERGE:
			_emerging.remove_at(i)
		else:
			e.next -= dt
			if e.next <= 0.0 and a.cam_d < 60.0:
				e.next = 0.16
				var f := a.act_t / a.act_dur
				var g := randf() * TAU
				var r := a.radius() * (1.1 - f * 0.7)
				m.burst_at(a.pos + Vector3(sin(g) * r, a.info.top * a.scale_f * f * 0.8 + 0.05, cos(g) * r), 0.09 * a.radius() / 0.45)
		i -= 1


func _tick_waves(dt: float) -> void:
	var n := 0
	var i := 0
	while i < _waves.size():
		var w := _waves[i]
		w.r += WAVE_SPEED * dt
		if w.r > w.reach:
			_waves.remove_at(i)
			continue
		var fade := 1.0 - pow((w.r - w.r0) / maxf(w.reach - w.r0, 0.1), 3.0)
		var h: float = w.h * fade * minf((w.r - w.r0) * 1.2 + 0.25, 1.0)
		var mm := _wave_mm.multimesh
		if _wave_fallback:
			mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, w.turn * TAU).scaled(Vector3(maxf(w.r, 0.05), maxf(h, 0.05), maxf(w.r, 0.05))), w.pos))
		else:
			mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, w.turn * TAU), w.pos))
		mm.set_instance_custom_data(n, Color(w.r, h, 0.0, w.turn))
		w.puff -= dt
		if w.puff <= 0.0:
			w.puff = 0.07
			var g := randf() * TAU
			m.burst_at((w.pos as Vector3) + Vector3(sin(g) * w.r, h * 0.8, cos(g) * w.r), 0.07 + h * 0.10)
		_judge(w, h)
		n += 1
		i += 1
	if n or _wave_mm.visible and m._warm <= 0:
		_wave_mm.multimesh.visible_instance_count = n
		_wave_mm.visible = n > 0


func _judge(w: Dictionary, h: float) -> void:
	if h < 0.12 or Game.players == null or not Game.players.has_method("local_players"):
		return
	for p: Node in Game.players.local_players():
		if p.pid in w.done or not p.alive:
			continue
		var feet: Vector3 = p.feet_position() if p.has_method("feet_position") else p.global_position
		var d := Vector2(feet.x - w.pos.x, feet.z - w.pos.z).length()
		if absf(d - w.r) > 0.45:
			continue
		if feet.y - m.ground_at(feet.x, feet.z, w.pos.y) > h * 0.45:
			continue                             # over it
		w.done.append(p.pid)
		if w.team != Defs.Team.SNOWMEN and (p.pid == w.owner or p.team == w.team and w.team != Defs.Team.NONE):
			continue
		if not m.sight_clear((w.pos as Vector3) + Vector3(0, 0.45, 0), feet + Vector3(0, 0.45, 0)):
			continue                             # a wall or fort broke it
		if p.has_method("apply_damage"):
			p.apply_damage(w.dmg * lerpf(1.0, 0.6, w.r / w.reach), w.id, {kind = "wave", pos = feet, dir = (feet - (w.pos as Vector3)).normalized()})


func _tick_glints(dt: float) -> void:
	var n := 0
	var i := 0
	var calm: bool = Settings.value("access/reduce_flashes")
	while i < _glints.size():
		var g := _glints[i]
		g.t += dt
		var a: SnowmenAgent = g.a
		if a.id != g.id or a.act != SnowmenAgent.Act.WINDUP or g.t > g.dur + 0.3:
			_glints.remove_at(i)
			continue
		var f: float = clampf(g.t / g.dur, 0.0, 1.0)
		var tw := 1.0 if calm else 0.75 + 0.25 * sin(g.t * 26.0)
		# grows with distance so it stays readable across the square
		var s := clampf(a.cam_d * 0.050, 0.35, 2.6) * (0.35 + 0.65 * f) * tw
		var p: Vector3 = a.head_position() + a.look_dir() * (a.info.head_r * a.scale_f + 0.06) + Vector3(0, 0.04, 0)
		_glint_mm.multimesh.set_instance_transform(n, Transform3D(Basis().scaled(Vector3(s, s, s)), p))
		_glint_mm.multimesh.set_instance_custom_data(n, Color((0.4 if calm else 1.0) * (0.3 + 0.7 * f), f, 0, 0))
		n += 1
		i += 1
	if n or _glint_mm.visible and m._warm <= 0:
		_glint_mm.multimesh.visible_instance_count = n
		_glint_mm.visible = n > 0
