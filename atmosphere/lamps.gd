extends Node3D
## Street lamps. The ground, flakes and any material given to Atmosphere.bind_material() are lit by all
## lamps through one baked top-down irradiance map. Buildings and characters near the cameras get real
## (pooled, shadowless) OmniLights, crossfaded as you move. Shafts + halos are a single draw call.

const MAP_SHADER := preload("res://atmosphere/shaders/lampmap.glsl")
const FX_SHADER := preload("res://atmosphere/shaders/lamp_fx.gdshader")
const RANGE := 15.0
const DECAY := 1.8
const GROUND_LAYER := 1 << 18               # visual layer 19: already lit by the map, so skipped by the pool
const MAX_LIGHTS := 16

var cameras: Callable
var on_map_changed: Callable                # (texture, rect)
var count := 4
var color := Color(1.0, 0.56, 0.24)
var energy := 0.0

var _pos := PackedVector3Array()
var _height := PackedFloat32Array()
var _str := PackedFloat32Array()
var _lights: Array[OmniLight3D] = []
var _owner_of := PackedInt32Array()         # light -> lamp or -1
var _level := PackedFloat32Array()
var _want := {}
var _scan := 0.0
var fx: MultiMeshInstance3D
var fx_mat: ShaderMaterial
var _tex: Texture2DRD
var _rd_tex: RID
var _flash: Array[OmniLight3D] = []
var _flash_t: Array[Vector3] = []           # remaining, duration, energy
var _flashing := 0


func _ready() -> void:
	for i in MAX_LIGHTS:
		var l := OmniLight3D.new()
		l.omni_range = RANGE
		l.omni_attenuation = DECAY
		l.light_specular = 0.6
		l.light_bake_mode = Light3D.BAKE_DISABLED
		l.light_cull_mask = 0xFFFFFFFF & ~GROUND_LAYER
		l.visible = false
		add_child(l)
		_lights.append(l)
		_owner_of.append(-1)
		_level.append(0.0)
	for i in 4:
		var l := OmniLight3D.new()
		l.light_bake_mode = Light3D.BAKE_DISABLED
		l.visible = false
		add_child(l)
		_flash.append(l)
		_flash_t.append(Vector3.ZERO)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in 2:
		for v: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			st.set_uv(v)
			st.set_uv2(Vector2(part, 0))
			st.add_vertex(Vector3(v.x - 0.5, -v.y, part * 0.01))
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.add_index(part * 4 + i)
	fx_mat = ShaderMaterial.new()
	fx_mat.shader = FX_SHADER
	fx_mat.set_shader_parameter("noise_tex", load("res://atmosphere/textures/snow_macro.png"))
	fx_mat.set_shader_parameter("crystal_tex", load("res://atmosphere/textures/snow_crystals.png"))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = st.commit()
	fx = MultiMeshInstance3D.new()
	fx.name = "LampFx"
	fx.multimesh = mm
	fx.material_override = fx_mat
	fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	fx.visible = false
	add_child(fx)


func set_lamps(p: PackedVector3Array, bounds: AABB, ground: Callable) -> void:
	_pos = p
	_height.resize(p.size())
	_str.resize(p.size())
	for i in MAX_LIGHTS:
		_owner_of[i] = -1
		_level[i] = 0.0
	_scan = 0.0
	var mm := fx.multimesh
	mm.instance_count = 0
	mm.instance_count = p.size()
	var buf := PackedFloat32Array()
	var box := AABB(p[0] if p.size() else Vector3.ZERO, Vector3.ZERO)
	for i in p.size():
		_height[i] = clampf(p[i].y - float(ground.call(p[i].x, p[i].z)), 1.5, 12.0)
		_str[i] = 0.82 + 0.36 * fposmod(p[i].x * 0.713 + p[i].z * 1.117, 1.0)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p[i]))
		mm.set_instance_custom_data(i, Color(_height[i], _str[i], 0, 0))
		buf.append_array([p[i].x, _height[i], p[i].z, _str[i]])
		box = box.expand(p[i])
	fx.custom_aabb = box.grow(6.0)
	fx.visible = p.size() > 0 and energy > 0.0
	var b := bounds.merge(box) if bounds.size.length() > 1.0 else box.grow(RANGE)
	var rect := Rect2(b.position.x, b.position.z, maxf(b.size.x, 1.0), maxf(b.size.z, 1.0)).grow(2.0)
	if RenderingServer.get_rendering_device():
		if buf.is_empty():
			buf = PackedFloat32Array([0, 0, 0, 0])
		if _tex == null:
			_tex = Texture2DRD.new()
		RenderingServer.call_on_render_thread(_bake.bind(buf, rect))
		on_map_changed.call(_tex, Vector4(rect.position.x, rect.position.y, 1.0 / rect.size.x, 1.0 / rect.size.y))


func _bake(buf: PackedFloat32Array, rect: Rect2) -> void:
	var rd := RenderingServer.get_rendering_device()
	var n := 512
	var old := _rd_tex
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.width = n
	f.height = n
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_rd_tex = rd.texture_create(f, RDTextureView.new())
	var shader := rd.shader_create_from_spirv(MAP_SHADER.get_spirv())
	var pipe := rd.compute_pipeline_create(shader)
	var bytes := buf.to_byte_array()
	var ssbo := rd.storage_buffer_create(bytes.size(), bytes)
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = 0
	u.add_id(_rd_tex)
	var u2 := RDUniform.new()
	u2.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u2.binding = 1
	u2.add_id(ssbo)
	var us := rd.uniform_set_create([u, u2], shader, 0)
	var pc := PackedFloat32Array([rect.position.x, rect.position.y, rect.size.x, rect.size.y]).to_byte_array()
	pc.append_array(PackedInt32Array([buf.size() / 4]).to_byte_array())
	pc.append_array(PackedFloat32Array([RANGE, DECAY, 0]).to_byte_array())
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, pipe)
	rd.compute_list_bind_uniform_set(cl, us, 0)
	rd.compute_list_set_push_constant(cl, pc, pc.size())
	rd.compute_list_dispatch(cl, n / 8, n / 8, 1)
	rd.compute_list_end()
	_tex.texture_rd_rid = _rd_tex
	rd.free_rid(ssbo)
	rd.free_rid(pipe)
	rd.free_rid(shader)
	if old.is_valid():
		rd.free_rid(old)


func set_energy(c: Color, e: float) -> void:
	color = c
	energy = e
	fx.visible = _pos.size() > 0 and e > 0.0
	for l in _lights:
		l.light_color = c
	if e <= 0.0:
		for i in MAX_LIGHTS:
			_owner_of[i] = -1
			_level[i] = 0.0
			_lights[i].visible = false


func flash(pos: Vector3, c: Color, e: float, duration: float) -> void:
	var best := 0
	for i in _flash.size():
		if _flash_t[i].x < _flash_t[best].x:
			best = i
	var l := _flash[best]
	l.position = pos
	l.light_color = c
	l.light_energy = e
	l.omni_range = clampf(4.0 + e * 2.0, 4.0, 18.0)
	l.visible = true
	_flash_t[best] = Vector3(duration, duration, e)
	_flashing = maxi(_flashing, 1)


func _process(delta: float) -> void:
	if _flashing > 0:
		_flashing = 0
		for i in _flash.size():
			var f := _flash_t[i]
			if f.x > 0.0:
				f.x -= delta
				_flash_t[i] = f
				_flash[i].light_energy = f.z * pow(maxf(f.x / f.y, 0.0), 2.0)
				_flash[i].visible = f.x > 0.0
				_flashing += 1
	if energy <= 0.0 or _pos.is_empty():
		return
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.25
		_assign()
	for i in MAX_LIGHTS:
		var o := _owner_of[i]
		if o < 0:
			continue
		var goal := 1.0 if _want.has(o) else 0.0
		var lv := move_toward(_level[i], goal, delta * 1.6)
		if lv == _level[i] and goal == 1.0:
			_lights[i].light_energy = energy * _str[o]
			continue
		_level[i] = lv
		_lights[i].light_energy = energy * _str[o] * lv * lv * (3.0 - 2.0 * lv)
		if lv <= 0.0:
			_owner_of[i] = -1
			_lights[i].visible = false


func _assign() -> void:
	var cams: Array = cameras.call()
	_want.clear()
	if count == 0 or cams.is_empty():
		return
	var best: Array[Vector2] = []           # (distance, lamp), sorted, at most count long
	for i in _pos.size():
		var d := INF
		for c: Vector3 in cams:
			d = minf(d, c.distance_squared_to(_pos[i]))
		if d > 1600.0 or (best.size() >= count and d >= best[-1].x):
			continue
		var k := best.size()
		while k > 0 and best[k - 1].x > d:
			k -= 1
		best.insert(k, Vector2(d, i))
		if best.size() > count:
			best.pop_back()
	for b in best:
		_want[int(b.y)] = true
	for o: int in _want:
		if o in _owner_of:
			continue
		var free := _owner_of.find(-1)
		if free < 0:
			return
		_owner_of[free] = o
		_level[free] = 0.0
		_lights[free].position = _pos[o]
		_lights[free].light_energy = 0.0
		_lights[free].visible = true


func _exit_tree() -> void:
	if _tex:
		_tex.texture_rd_rid = RID()
	if _rd_tex.is_valid():
		var r := _rd_tex
		RenderingServer.call_on_render_thread(func() -> void: RenderingServer.get_rendering_device().free_rid(r))
