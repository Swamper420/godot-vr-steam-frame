extends Node
## Persistent snow deformation. One layer of an RGBA16F texture array per local player, addressed
## toroidally in world space: moving only clears and replays the strip that came into view, and nothing
## at all runs on the GPU while no stamp is queued. Every stamp is also kept in a CPU history, so tracks
## are still there when you walk back.

signal layers_changed(count: int)

const SHADER := preload("res://atmosphere/shaders/deform.glsl")
const SIZES := [0, 512, 1024, 2048]
const EXTENT := [0.0, 14.0, 18.0, 28.0]     # m covered by one window
const HISTORY := 6000
const CELL := 4.0
const PER_FRAME := 40                       # compute dispatch pairs per frame

var material: ShaderMaterial
var refill := 0.0                           # fraction of depth lost per second
var cameras: Callable                       # -> Array[Vector3]

var _quality := 0
var _rd: RenderingDevice
var _shader: RID
var _pipe: RID
var _tex: RID
var _set: RID
var _multi := false
var _res: Texture2DArrayRD
var _res1: Texture2DRD
var _layers := 0
var _size := 0
var _texel := 0.0
var _center: Array[Vector2] = []
var _win := PackedVector4Array()
var _queue: Array[PackedFloat32Array] = []  # [layer, x, z, radius, depth, dx, dz, rim, seed]
var _hist := PackedFloat32Array()           # stride 8: x z radius depth dx dz rim time
var _hist_n := 0
var _cells := {}                            # Vector2i -> PackedInt32Array of history indices
var _decay_t := 0.0
var _dirty := false                         # any relief in the texture
var gpu_jobs := 0                           # total dispatches, for tests


func _ready() -> void:
	_hist.resize(HISTORY * 8)


func available() -> bool:
	return RenderingServer.get_rendering_device() != null


func set_quality(q: int) -> void:
	if q == _quality and (q == 0 or _layers > 0):
		return
	_quality = q
	_rebuild(maxi(_layers, 1) if q > 0 else 0)


func clear() -> void:
	_hist_n = 0
	_cells.clear()
	_queue.clear()
	for l in _layers:
		_clear_rect(l, Vector2i(floori(_center[l].x / _texel) - _size / 2, floori(_center[l].y / _texel) - _size / 2), Vector2i(_size, _size))
	_dirty = false


func stamp(pos: Vector3, radius: float, depth: float, dir := Vector3.ZERO, rim := 0.35) -> void:
	radius = clampf(radius, 0.02, 1.5)
	depth = clampf(depth, 0.004, 0.14)
	var d := Vector2(dir.x, dir.z)
	d = d.normalized() if d.length() > 0.05 else Vector2.ZERO
	var i := _hist_n % HISTORY
	if _hist_n >= HISTORY:
		var old := Vector2i(floori(_hist[i * 8] / CELL), floori(_hist[i * 8 + 1] / CELL))
		if _cells.has(old):
			var arr: PackedInt32Array = _cells[old]
			arr.remove_at(maxi(arr.find(i), 0))
			_cells[old] = arr
	_hist_n += 1
	var o := i * 8
	_hist[o] = pos.x; _hist[o + 1] = pos.z; _hist[o + 2] = radius; _hist[o + 3] = depth
	_hist[o + 4] = d.x; _hist[o + 5] = d.y; _hist[o + 6] = rim; _hist[o + 7] = _now()
	var c := Vector2i(floori(pos.x / CELL), floori(pos.z / CELL))
	var list: PackedInt32Array = _cells.get(c, PackedInt32Array())
	list.append(i)
	_cells[c] = list
	if _quality == 0:
		return
	for l in _layers:
		_enqueue(l, i, 1.0)


func _now() -> float:
	return Time.get_ticks_msec() * 0.001


func _enqueue(l: int, i: int, scale: float) -> void:
	var o := i * 8
	var r := _hist[o + 2]
	var half: float = EXTENT[_quality] * 0.5
	if absf(_hist[o] - _center[l].x) > half - r * 1.8 or absf(_hist[o + 1] - _center[l].y) > half - r * 1.8:
		return
	_queue.append(PackedFloat32Array([l, _hist[o], _hist[o + 1], r, _hist[o + 3] * scale, _hist[o + 4], _hist[o + 5], _hist[o + 6], fmod(i * 1.37, 50.0)]))


func _process(delta: float) -> void:
	if _quality == 0 or material == null:
		return
	var cams: Array = cameras.call() if cameras.is_valid() else []
	if cams.size() > 0 and mini(cams.size(), 4) != _layers:
		_rebuild(mini(cams.size(), 4))
	if not _tex.is_valid():
		return
	for l in mini(cams.size(), _layers):
		_follow(l, Vector2(cams[l].x, cams[l].z))
	if not _queue.is_empty():
		var n := mini(_queue.size(), PER_FRAME)
		RenderingServer.call_on_render_thread(_run_stamps.bind(_queue.slice(0, n)))
		_queue = _queue.slice(n)
		_dirty = true
	if _dirty and refill > 0.0:
		_decay_t += delta
		if _decay_t > 2.5:
			RenderingServer.call_on_render_thread(_run_decay.bind(exp(-refill * _decay_t)))
			_decay_t = 0.0


func _follow(l: int, at: Vector2) -> void:
	var ext: float = EXTENT[_quality]
	var step := ext / 8.0
	var c := _center[l]
	if absf(at.x - c.x) < step and absf(at.y - c.y) < step:
		return
	var n := (at / step).round() * step
	_center[l] = n
	_win[l] = Vector4(n.x, n.y, 2.0 / ext, 1.0 / _texel)
	material.set_shader_parameter("deform_win", _win)
	var a := Vector2i(roundi((n.x - ext * 0.5) / _texel), roundi((n.y - ext * 0.5) / _texel))
	var b := Vector2i(roundi((c.x - ext * 0.5) / _texel), roundi((c.y - ext * 0.5) / _texel))
	var d := a - b
	var strips: Array[Rect2i] = []
	if absi(d.x) >= _size or absi(d.y) >= _size:
		strips.append(Rect2i(a, Vector2i(_size, _size)))
	else:
		if d.x != 0:
			strips.append(Rect2i(Vector2i(b.x + _size if d.x > 0 else a.x, a.y), Vector2i(absi(d.x), _size)))
		if d.y != 0:
			strips.append(Rect2i(Vector2i(a.x, b.y + _size if d.y > 0 else a.y), Vector2i(_size, absi(d.y))))
	var now := _now()
	for s in strips:
		_clear_rect(l, s.position, s.size)
		var r := Rect2(Vector2(s.position) * _texel, Vector2(s.size) * _texel).grow(0.3)
		for cx in range(floori(r.position.x / CELL), floori(r.end.x / CELL) + 1):
			for cz in range(floori(r.position.y / CELL), floori(r.end.y / CELL) + 1):
				for i: int in _cells.get(Vector2i(cx, cz), PackedInt32Array()):
					if r.has_point(Vector2(_hist[i * 8], _hist[i * 8 + 1])):
						var k := exp(-refill * (now - _hist[i * 8 + 7]))
						if k > 0.12:
							_enqueue(l, i, k)


func _clear_rect(l: int, first: Vector2i, size: Vector2i) -> void:
	if _tex.is_valid():
		RenderingServer.call_on_render_thread(_run_clear.bind(l, first, size))


func _rebuild(layers: int) -> void:
	_queue.clear()
	_layers = layers
	_size = SIZES[_quality]
	_texel = EXTENT[_quality] / maxf(_size, 1.0)
	_center.clear()
	_win.resize(4)
	for l in 4:
		_center.append(Vector2(1e6, 1e6))
		_win[l] = Vector4(1e6, 1e6, 1.0, 1.0)
	if not available():
		_layers = 0
		return
	if _res == null:
		_res = Texture2DArrayRD.new()
		_res1 = Texture2DRD.new()
	RenderingServer.call_on_render_thread(_create)
	if material:
		material.set_shader_parameter("deform_win", _win)
		material.set_shader_parameter("deform_inv", 1.0 / EXTENT[_quality] if _quality > 0 else 0.0)
		material.set_shader_parameter("deform_count", _layers)
		material.set_shader_parameter("deform_map", _res if _layers > 1 else null)
		material.set_shader_parameter("deform_one", _res1 if _layers == 1 else null)
	layers_changed.emit(_layers)


# ---- render thread -------------------------------------------------------------------------------

func _create() -> void:
	_free_tex()
	if _layers == 0:
		return
	_rd = RenderingServer.get_rendering_device()
	if not _shader.is_valid() or _multi != (_layers > 1):
		_free_pipe()
		_multi = _layers > 1
		_shader = _rd.shader_create_from_spirv(SHADER.get_spirv("multi" if _multi else "single"))
		_pipe = _rd.compute_pipeline_create(_shader)
	var f := RDTextureFormat.new()
	f.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY if _multi else RenderingDevice.TEXTURE_TYPE_2D
	f.width = _size
	f.height = _size
	f.array_layers = _layers
	f.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
	_tex = _rd.texture_create(f, RDTextureView.new())
	_rd.texture_clear(_tex, Color(0, 0, 0, 0), 0, 1, 0, _layers)
	if _layers > 1:
		_res.texture_rd_rid = _tex
	else:
		_res1.texture_rd_rid = _tex
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = 0
	u.add_id(_tex)
	_set = _rd.uniform_set_create([u], _shader, 0)


func _free_pipe() -> void:
	if _rd and _shader.is_valid():
		_rd.free_rid(_pipe)
		_rd.free_rid(_shader)
	_shader = RID()
	_pipe = RID()


func _free_tex() -> void:
	if _res:
		_res.texture_rd_rid = RID()
		_res1.texture_rd_rid = RID()
	if _rd and _tex.is_valid():
		_rd.free_rid(_tex)  # frees the dependent uniform set too
	_tex = RID()


func _push(a: Array, first: Vector2i, size: Vector2i, mode: int, layer: int, decay := 1.0) -> PackedByteArray:
	var f := PackedFloat32Array(a)
	f.resize(8)
	var b := f.to_byte_array()
	b.append_array(PackedInt32Array([first.x, first.y, size.x, size.y, mode, layer, _size, 0]).to_byte_array())
	b.append_array(PackedFloat32Array([_texel, decay, 0, 0]).to_byte_array())
	return b


func _dispatch(cl: int, pc: PackedByteArray, size: Vector2i) -> void:
	_rd.compute_list_set_push_constant(cl, pc, pc.size())
	_rd.compute_list_dispatch(cl, (size.x + 7) / 8, (size.y + 7) / 8, 1)
	gpu_jobs += 1


func _run_stamps(list: Array) -> void:
	if not _tex.is_valid():
		return
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipe)
	_rd.compute_list_bind_uniform_set(cl, _set, 0)
	for pass_i in 2:
		for s: PackedFloat32Array in list:
			var r := s[3] * 1.85 + _texel * (1 + pass_i)
			var first := Vector2i(floori((s[1] - r) / _texel), floori((s[2] - r) / _texel))
			var n := ceili(r * 2.0 / _texel) + 1
			_dispatch(cl, _push([s[1], s[2], s[3], s[4], s[5], s[6], s[7], s[8]], first, Vector2i(n, n), pass_i, int(s[0])), Vector2i(n, n))
			if pass_i == 0:
				_rd.compute_list_add_barrier(cl)  # overlapping stamps read each other
	_rd.compute_list_end()


func _run_clear(l: int, first: Vector2i, size: Vector2i) -> void:
	if not _tex.is_valid():
		return
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipe)
	_rd.compute_list_bind_uniform_set(cl, _set, 0)
	_dispatch(cl, _push([], first, size, 2, l), size)
	_rd.compute_list_end()


func _run_decay(k: float) -> void:
	if not _tex.is_valid():
		return
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipe)
	_rd.compute_list_bind_uniform_set(cl, _set, 0)
	for l in _layers:
		_dispatch(cl, _push([], Vector2i.ZERO, Vector2i(_size, _size), 3, l, k), Vector2i(_size, _size))
	_rd.compute_list_end()


func _exit_tree() -> void:
	if material:
		material.set_shader_parameter("deform_map", null)
		material.set_shader_parameter("deform_one", null)
	RenderingServer.call_on_render_thread(func() -> void:
		_free_tex()
		_free_pipe())


func layer_count() -> int:
	return _layers
