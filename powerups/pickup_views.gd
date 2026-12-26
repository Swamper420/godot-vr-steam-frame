extends Node3D
## Draws the pickups. One mesh per visible object plus three MultiMeshes for all of them together:
## the heaped snow, the ice blocks and the glints/steam.

const PowerInfo := preload("res://powerups/power_info.gd")
const CAPACITY := 8
const SPARKS := 7
const MODEL_SCALE := 1.3
const MOUND := 0.52
const SEAT := 0.05            # how high the object sits above the street snow
const FROZEN := [Defs.Power.SEEKER_BALLS, Defs.Power.SLOW_TIME]
const RISE := 0.7
const TAKE := 0.24
## light buried in the snow
const WARM := Color(1.0, 0.55, 0.2)
const COLD := Color(0.25, 0.55, 1.0)

var _slots: Array[Dictionary] = []    # {uid, power, pos, t, mode, node, yaw, target}
var _by_uid := {}
var _mounds: MultiMeshInstance3D
var _ice: MultiMeshInstance3D
var _sparks: MultiMeshInstance3D
var _spark_mat: ShaderMaterial
var _mat: ShaderMaterial
var _light: OmniLight3D
var _light_slot := -1
var _scan := 0.0
var _busy := 0


func _ready() -> void:
	_mounds = _multi("res://powerups/models/mound.res", "res://powerups/shaders/mound.gdshader", CAPACITY, false)
	_ice = _multi("res://powerups/models/ice_block.res", "res://powerups/shaders/ice.gdshader", CAPACITY, false)
	_ice.sorting_offset = 1.0
	_sparks = _multi("", "res://powerups/shaders/sparkle.gdshader", CAPACITY * SPARKS, true)
	_spark_mat = _sparks.material_override
	_sparks.sorting_offset = 2.0
	for i in CAPACITY:
		var m := MeshInstance3D.new()
		m.visible = false
		m.visibility_range_end = 70.0
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # the mound's occlusion grounds it
		add_child(m)
		_slots.append({uid = 0, power = 0, pos = Vector3.ZERO, t = 0.0, mode = "", node = m, yaw = 0.0, target = null})
		_write(i, 0.0)
	_light = OmniLight3D.new()
	_light.omni_range = 3.2
	_light.light_energy = 0.0
	_light.visible = false
	add_child(_light)


func _multi(mesh_path: String, shader: String, count: int, colors: bool) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = colors
	if mesh_path == "":
		mm.mesh = QuadMesh.new()
		mm.mesh.size = Vector2(1, 1)
	else:
		mm.mesh = load(mesh_path)
	mm.instance_count = count
	mi.multimesh = mm
	mi.material_override = _shader(shader)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-600, -50, -600), Vector3(1200, 150, 1200))
	mi.visible = false
	add_child(mi)
	return mi


func _shader(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	m.set_shader_parameter(&"tex_albedo", load("res://powerups/textures/props_albedo.png"))
	m.set_shader_parameter(&"tex_detail", load("res://powerups/textures/props_detail.png"))
	return m


func prop_material() -> ShaderMaterial:
	if _mat == null:
		_mat = _shader("res://powerups/shaders/prop.gdshader")
	return _mat


func model(power: int) -> Mesh:
	return load("res://powerups/models/%s.res" % PowerInfo.key(power))


func set_time_of_day(t: int) -> void:
	_spark_mat.set_shader_parameter(&"ambient", [0.95, 0.75, 0.42, 0.28][clampi(t, 0, 3)])


func clear() -> void:
	for i in CAPACITY:
		_free_slot(i)


func show_pickup(uid: int, power: int, pos: Vector3) -> void:
	for i in CAPACITY:
		var s := _slots[i]
		if s.mode != "":
			continue
		s.uid = uid
		s.power = power
		s.pos = pos
		s.t = 0.0
		s.mode = "rise"
		s.yaw = _facing(uid, pos)
		s.node.mesh = model(power)
		s.node.material_override = prop_material()
		s.node.visible = true
		_by_uid[uid] = i
		_busy += 1
		_set_sparks(i, 1.0)
		_write(i, 0.0)
		for m: Node3D in [_mounds, _ice, _sparks]: m.visible = true
		return


## Models have a best side (+Z). Turn it toward whoever is nearest on this machine, not quite head-on.
func _facing(uid: int, pos: Vector3) -> float:
	var off := (fposmod(uid * 0.618, 1.0) - 0.5) * 0.7
	var best := Vector3.INF
	for e: Vector3 in _eyes():
		if e.distance_to(pos) < best.distance_to(pos): best = e
	return atan2(best.x - pos.x, best.z - pos.z) + off if best.is_finite() else uid * 2.399


func _eyes() -> Array:
	var eyes := []
	if Game.players and Game.players.has_method("local_players"):
		for p: Node in Game.players.local_players(): eyes.append(p.head_position())
	if eyes.is_empty() and get_viewport().get_camera_3d():
		eyes.append(get_viewport().get_camera_3d().global_position)
	return eyes


func hide_pickup(uid: int) -> void:
	if _by_uid.has(uid):
		_free_slot(_by_uid[uid])


func collect(uid: int, player: Node) -> void:
	if not _by_uid.has(uid):
		return
	var i: int = _by_uid[uid]
	var s := _slots[i]
	if s.mode == "idle": _busy += 1
	s.mode = "take"
	s.t = 0.0
	s.target = player
	_set_sparks(i, 0.0)
	_by_uid.erase(uid)


func _free_slot(i: int) -> void:
	var s := _slots[i]
	if s.mode == "":
		return
	if s.mode != "idle": _busy -= 1
	_by_uid.erase(s.uid)
	s.mode = ""
	s.uid = 0
	s.target = null
	s.node.visible = false
	s.node.set_instance_shader_parameter(&"glow", 0.0)
	_set_sparks(i, 0.0)
	_write(i, 0.0)
	var any := false
	for q in _slots: any = any or q.mode != ""
	for m: Node3D in [_mounds, _ice, _sparks]: m.visible = any


## k: how far the object has come out of the snow, 0..1
func _write(i: int, k: float) -> void:
	var s := _slots[i]
	var none := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -80, 0))
	if s.mode == "":
		_mounds.multimesh.set_instance_transform(i, none)
		_ice.multimesh.set_instance_transform(i, none)
		return
	var basis := Basis(Vector3.UP, s.yaw)
	var seat: Vector3 = s.pos + Vector3(0, SEAT - (1.0 - k) * 0.5, 0)
	var body := Transform3D(basis.scaled(Vector3.ONE * MODEL_SCALE), seat)
	s.node.transform = body
	_mounds.multimesh.set_instance_transform(i, Transform3D(basis.scaled(Vector3(MOUND, MOUND * lerpf(0.25, 1.0, k), MOUND)), s.pos - Vector3(0, 0.012, 0)))
	var c: Color = WARM if s.power in [Defs.Power.COCOA, Defs.Power.DOUBLE_POINTS, Defs.Power.REFLECT_SHIELD, Defs.Power.SPEED_SKATES,
		Defs.Power.SNOWMAN_ALLY, Defs.Power.RAPID_PACK, Defs.Power.GIANT_BALLS] else COLD
	c = c.lerp(PowerInfo.TABLE[s.power].color, 0.3)
	c = c.srgb_to_linear() * 0.55 * k
	_mounds.multimesh.set_instance_custom_data(i, Color(c.r, c.g, c.b, fposmod(float(s.uid) * 0.37, 1.0)))
	if s.power in FROZEN and s.mode != "take":
		_ice.multimesh.set_instance_transform(i, body)
	else:
		_ice.multimesh.set_instance_transform(i, none)


func _set_sparks(i: int, on: float) -> void:
	var s := _slots[i]
	var tint: Color = PowerInfo.TABLE[s.power].color
	for j in SPARKS:
		var id := i * SPARKS + j
		var h := fposmod(float(id) * 0.618 + float(s.uid) * 0.271, 1.0)
		var a := TAU * fposmod(h * 7.0, 1.0)
		var steam: bool = s.power == Defs.Power.COCOA and j < 5
		var p: Vector3
		if steam:
			p = s.pos + Vector3(0.02 * cos(a), 0.05 + 0.2 * MODEL_SCALE, 0.02 * sin(a))
		else:
			p = s.pos + Vector3(cos(a) * 0.17, 0.16 + 0.36 * fposmod(h * 13.0, 1.0), sin(a) * 0.17)
		_sparks.multimesh.set_instance_transform(id, Transform3D(Basis(), p))
		_sparks.multimesh.set_instance_color(id, Color(0.9, 0.93, 1.0) if steam else tint.lerp(Color.WHITE, 0.55))
		_sparks.multimesh.set_instance_custom_data(id, Color(1.0 if steam else 0.0, float(j) / 5.0 if steam else h, 0.2 if steam else 0.15, on))


func _process(delta: float) -> void:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.4
		_pick_light()
	if _light_slot >= 0:
		_light.light_energy = move_toward(_light.light_energy, 0.9, delta * 2.0)
	if _busy <= 0:
		return
	for i in CAPACITY:
		var s := _slots[i]
		if s.mode == "rise":
			s.t += delta / RISE
			var k := clampf(s.t, 0.0, 1.0)
			_write(i, 1.0 - pow(1.0 - k, 3.0))
			if k >= 1.0:
				s.mode = "idle"
				_busy -= 1
		elif s.mode == "take":
			s.t += delta / TAKE
			var k := clampf(s.t, 0.0, 1.0)
			var to: Vector3 = s.pos + Vector3(0, 1.1, 0)
			if is_instance_valid(s.target) and s.target.has_method("chest_position"):
				to = s.target.chest_position()
			var p: Vector3 = (s.pos + Vector3(0, SEAT, 0)).lerp(to, k * k) + Vector3(0, sin(k * PI) * 0.25, 0)
			s.node.transform = Transform3D(Basis(Vector3.UP, s.yaw + k * 2.5).scaled(Vector3.ONE * MODEL_SCALE * (1.0 - k * 0.85)), p)
			s.node.set_instance_shader_parameter(&"glow", sin(k * PI) * 0.8)
			var flat := lerpf(1.0, 0.15, k)
			_mounds.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, s.yaw).scaled(Vector3(MOUND * (1.0 + 0.2 * k), MOUND * flat, MOUND * (1.0 + 0.2 * k))), s.pos - Vector3(0, 0.012 + 0.03 * k, 0)))
			if k >= 1.0:
				_free_slot(i)


## One real light, given to the pickup closest to somebody on this machine.
func _pick_light() -> void:
	var best := -1
	var best_d := 14.0
	if int(Settings.value("gfx/dynamic_lights")) > 0 and not _by_uid.is_empty():
		var eyes := _eyes()
		for uid: int in _by_uid:
			for e: Vector3 in eyes:
				var d: float = e.distance_to(_slots[_by_uid[uid]].pos)
				if d < best_d:
					best_d = d
					best = _by_uid[uid]
	if best == _light_slot:
		return
	_light_slot = best
	_light.visible = best >= 0
	_light.light_energy = 0.0
	if best >= 0:
		var s := _slots[best]
		_light.position = s.pos + Vector3(0.0, 0.75, 0.0)
		_light.light_color = PowerInfo.TABLE[s.power].color.lerp(Color(1.0, 0.8, 0.6), 0.6)
