extends Node3D
## World module: deterministic snowed-in old town. See docs/ARCHITECTURE.md for the contract.
## Pipeline: layout (plan) -> terrain strips -> sky + lamp bake -> chunk meshes + nav, all on WorkerThreadPool,
## then nodes are attached a few per frame.

signal generated

const PROPS_PATH := "res://assets/props.res"
const CHUNK := 28.0
const STATIC_LAYER := 1 << 18     # visual layer 19: baked lamp light, so Atmosphere's lamp pool skips it
const EDGE1 := 0.022
const EDGE2 := 0.075

## name -> [surface, [[centre, size], ...] boxes in prop space, nav radius]
const COLLIDERS := {
	car = ["metal", [[Vector3(0.03, 0.55, 0), Vector3(1.75, 0.9, 4.3)], [Vector3(0.03, 1.15, -0.2), Vector3(1.4, 0.6, 2.3)]], 0.95],
	lamp = ["metal", [[Vector3(0, 1.9, 0), Vector3(0.18, 3.8, 0.18)]], 0.12],
	trash_can = ["metal", [[Vector3(0, 0.46, 0), Vector3(0.56, 0.95, 0.56)]], 0.28],
	bench = ["wood", [[Vector3(0, 0.27, 0), Vector3(2.36, 0.54, 0.62)], [Vector3(0, 0.62, -0.32), Vector3(2.3, 0.5, 0.12)]], 0.55],
	picnic_table = ["wood", [[Vector3(0, 0.40, 0), Vector3(1.3, 0.85, 2.95)], [Vector3(0, 0.25, 0), Vector3(2.24, 0.5, 2.95)]], 1.2],
	barrel = ["wood", [[Vector3(0, 0.46, 0), Vector3(0.66, 0.92, 0.66)]], 0.34],
	crate = ["wood", [[Vector3(0, 0.2, 0), Vector3(0.8, 0.44, 0.42)]], 0.36],
	utility_a = ["metal", [[Vector3(0, 0.6, 0), Vector3(0.52, 1.22, 0.42)]], 0.3],
	utility_b = ["metal", [[Vector3(0, 0.6, 0), Vector3(0.92, 1.22, 0.42)]], 0.42],
	trashbag = ["snow", [[Vector3(0, 0.25, 0), Vector3(0.45, 0.5, 0.42)]], 0.26],
	planter = ["wood", [[Vector3(0, 0.22, 0), Vector3(0.92, 0.44, 0.42)]], 0.42],
	cafe_set = ["wood", [[Vector3(-0.08, 0.38, 0.07), Vector3(0.7, 0.76, 0.7)]], 0.7],
	chalkboard = ["wood", [[Vector3(0, 0.75, 0), Vector3(0.85, 1.5, 0.4)]], 0.4],
	cardboard = ["wood", [[Vector3(0, 0.17, 0.03), Vector3(0.36, 0.34, 0.5)]], 0.26],
	coffee_cart = ["metal", [[Vector3(0, 0.6, 0.1), Vector3(1.4, 1.2, 0.8)]], 0.8],
	hand_truck = ["metal", [[Vector3(0, 0.6, 0.1), Vector3(0.5, 1.2, 0.35)]], 0.3],
	fire_barrel = ["metal", [[Vector3(0, 0.42, 0), Vector3(0.54, 0.85, 0.54)]], 0.34],
	hydrant = ["metal", [[Vector3(0, 0.38, 0), Vector3(0.26, 0.78, 0.26)]], 0.18],
	fir_a = ["wood", [[Vector3(0, 1.6, 0), Vector3(0.34, 3.4, 0.34)]], 0.5],
	fir_b = ["wood", [[Vector3(0, 1.3, 0), Vector3(0.28, 2.8, 0.28)]], 0.45],
	fir_c = ["wood", [[Vector3(0, 1.0, 0), Vector3(0.22, 2.2, 0.22)]], 0.4],
	tree_a = ["wood", [[Vector3(0, 1.5, 0), Vector3(0.36, 3.2, 0.36)]], 0.25],
	tree_b = ["wood", [[Vector3(0, 1.3, 0), Vector3(0.32, 2.8, 0.32)]], 0.25],
	tree_c = ["wood", [[Vector3(0, 1.1, 0), Vector3(0.28, 2.4, 0.28)]], 0.25],
}

var lay: WorldLayout
var ter: WorldTerrain
var bake: WorldLightBake
var nav: WorldNav
var stats := {}                   # timings and counts of the last generation

var _city: Node3D
var _ready_flag := false
var _token := 0
var _busy := false
var _spawns := {}
var _lamp_pos := PackedVector3Array()
var _bounds := AABB()
var _minimap: ImageTexture
var _cfg := {}
var _lib := {}
var _mat_city: ShaderMaterial
var _mat_leaf: ShaderMaterial
var _mat_glass: ShaderMaterial
var _mat_ground: ShaderMaterial
var _bound_to: Object
var _geo: Array[GeometryInstance3D] = []       # subject to view distance + LOD bias
var _occluder: OccluderInstance3D
var _lamp_override := Color.BLACK


func _ready() -> void:
	for p: String in ["res://assets/tex/city_albedo.webp", "res://assets/tex/city_surface.webp", "res://assets/tex/interiors.webp", PROPS_PATH]:
		ResourceLoader.load_threaded_request(p)
	Settings.watch("gfx/view_distance", self, func(_v: float) -> void: _apply_ranges())
	Settings.watch("gfx/lod_bias", self, func(_v: float) -> void: _apply_ranges())
	Settings.watch("gfx/interiors", self, func(v: bool) -> void:
		if _mat_glass: _mat_glass.set_shader_parameter("interiors", v))
	Settings.watch("gfx/occlusion", self, func(v: bool) -> void:
		if is_instance_valid(_occluder): _occluder.visible = v
		get_viewport().use_occlusion_culling = v)


# --- generation ------------------------------------------------------------------------------------

func generate(cfg: Dictionary) -> void:
	var c := {seed = int(cfg.get("seed", 1)), city_size = clampi(int(cfg.get("city_size", 1)), 0, 2)}
	if _ready_flag and not _busy and c == _cfg:
		await get_tree().process_frame     # same city: keep it, callers still await the signal
		generated.emit()
		return
	_token += 1
	var my := _token
	while _busy:
		await get_tree().process_frame
		if my != _token:
			await generated
			return
	_busy = true
	_ready_flag = false
	var ok: bool = await _run(c, my)
	_busy = false
	if ok:
		_cfg = c
		_ready_flag = true
		generated.emit()


func _tasks(count: int, fn: Callable) -> Array:
	## runs fn(i) -> Variant for i in count on worker threads without blocking the frame loop
	var out := []
	out.resize(count)
	var id := WorkerThreadPool.add_group_task(func(i: int) -> void: out[i] = fn.call(i), count, maxi(2, OS.get_processor_count() - 2), false, "world")
	while not WorkerThreadPool.is_group_task_completed(id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_group_task_completion(id)
	return out


func _run(c: Dictionary, my: int) -> bool:
	var t0 := Time.get_ticks_usec()
	var clock := {}
	var tick := func(k: String) -> void: clock[k] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	await _load_assets()
	tick.call("assets")
	var l := WorldLayout.new()
	var t := WorldTerrain.new()
	await _tasks(1, func(_i: int) -> int:
		l.build(c.seed, c.city_size)
		t.setup(l, c.seed)
		return 0)
	tick.call("layout")
	var strips: Array = await _tasks(t.strip_count(), t.run_strip)
	await _tasks(1, func(_i: int) -> int:
		t.join(strips)
		return 0)
	tick.call("terrain")
	if my != _token:
		return false
	var lb := WorldLightBake.new()
	lb.setup(t, l)
	var nv := WorldNav.new()
	var nav_id := WorkerThreadPool.add_task(func() -> void: nv.build(t, _obstacles(l), l.menu), false, "world nav")
	var sky: Array = await _tasks(lb.sky_tasks(), lb.run_sky)
	var lit: Array = await _tasks(lb.light_tasks(), lb.run_light)
	await _tasks(1, func(_i: int) -> int:
		lb.join_sky(sky)
		lb.join_light(lit)
		return 0)
	lb.join_encode(await _tasks(WorldLightBake.LEVELS, lb.run_encode))
	tick.call("bake")
	if my != _token:
		WorkerThreadPool.wait_for_task_completion(nav_id)
		return false
	# meshes
	var bins := _bin(l)
	var keys: Array = bins.keys()
	var cc := t.chunks()
	var ground: Array = await _tasks(cc * cc, func(i: int) -> ArrayMesh: return t.chunk_mesh(i % cc, i / cc, lb))
	tick.call("ground")
	var meshes: Array = await _tasks(keys.size(), func(i: int) -> Array: return _chunk(bins[keys[i]], t, i))
	tick.call("chunks")
	while not WorkerThreadPool.is_task_completed(nav_id):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(nav_id)
	var jobs: Array[Callable] = [_make_spawns.bind(l, t, nv), _make_minimap.bind(l, t), _make_occluder.bind(l)]
	var extra: Array = await _tasks(3, func(i: int) -> Variant: return jobs[i].call())
	tick.call("data")
	if my != _token:
		return false
	# --- swap: old city out, new one in, spread over frames
	if is_instance_valid(_city):
		_city.queue_free()
		_city = null
		_geo.clear()
	lay = l
	ter = t
	bake = lb
	nav = nv
	_spawns = extra[0]
	_minimap = ImageTexture.create_from_image(extra[1])
	_lamp_pos = PackedVector3Array()
	for q in l.lamps:
		_lamp_pos.append(Vector3(q.p.x, q.y, q.p.y))
	_bounds = AABB(Vector3(-l.half - 1.0, -2.0, -l.half - 1.0), Vector3(l.half * 2.0 + 2.0, 40.0, l.half * 2.0 + 2.0))
	_setup_materials()
	_city = Node3D.new()
	_city.name = "City"
	add_child(_city)
	await _attach(l, t, ground, keys, meshes, extra[2])
	tick.call("attach")
	stats = {ms = clock, chunks = keys.size(), buildings = l.buildings.size(), props = l.props.size(), lamps = l.lamps.size(), glows = l.glows.size(), total_ms = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 1.0)}
	if Game.has_arg("world-stats"):
		print("WORLD ", JSON.stringify(stats))
	return my == _token


func _load_assets() -> void:
	if not _lib.is_empty():
		return
	var need := [PROPS_PATH, "res://assets/tex/city_albedo.webp", "res://assets/tex/city_surface.webp", "res://assets/tex/interiors.webp"]
	for p: String in need:
		while ResourceLoader.load_threaded_get_status(p) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
	_lib = (ResourceLoader.load_threaded_get(need[0]) as Resource).get_meta("props")
	var al: Resource = ResourceLoader.load_threaded_get(need[1])
	var su: Resource = ResourceLoader.load_threaded_get(need[2])
	var rooms: Resource = ResourceLoader.load_threaded_get(need[3])
	_mat_city = _material("city")
	_mat_leaf = _material("foliage")
	_mat_glass = _material("window")
	_mat_ground = _material("ground_fallback")
	for m: ShaderMaterial in [_mat_city, _mat_leaf, _mat_ground]:
		m.set_shader_parameter("albedo_tex", al)
		m.set_shader_parameter("surface_tex", su)
	_mat_glass.set_shader_parameter("rooms", rooms)
	_mat_glass.set_shader_parameter("interiors", Settings.value("gfx/interiors"))


func _material(n: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://world/shaders/%s.gdshader" % n)
	return m


func _setup_materials() -> void:
	var a := bake.texture(bake.bytes_a)
	var b := bake.texture(bake.bytes_b)
	bake.bytes_a.clear()
	bake.bytes_b.clear()
	var mats: Array = [_mat_city, _mat_leaf, _mat_glass, _mat_ground]
	var gm := _ground_material()
	if gm is ShaderMaterial and gm != _mat_ground:
		mats.append(gm)               # harmless when its shader has no such uniforms
	for m: ShaderMaterial in mats:
		m.set_shader_parameter("vol_a", a)
		m.set_shader_parameter("vol_b", b)
		m.set_shader_parameter("vol_origin", bake.origin())
		m.set_shader_parameter("vol_inv", bake.inv_size())
	_bind_atmosphere()


## Atmosphere feeds lamp_color (and its lamp map) into any material passed to bind_material().
func _bind_atmosphere() -> void:
	var at: Object = Game.atmosphere
	if at and at.has_method("bind_material") and at != _bound_to and _mat_city:
		_bound_to = at
		for m: ShaderMaterial in [_mat_city, _mat_leaf, _mat_glass, _mat_ground]:
			at.bind_material(m)
	elif _bound_to == null and _mat_city:
		var c := _lamp_override if _lamp_override != Color.BLACK else Color(1.0, 0.56, 0.24) * 3.0
		for m: ShaderMaterial in [_mat_city, _mat_leaf, _mat_glass, _mat_ground]:
			m.set_shader_parameter("lamp_color", Vector3(c.r, c.g, c.b))


## For test rigs without Atmosphere: colour * energy of lamps and windows.
func set_lamp_color(c: Color) -> void:
	_lamp_override = c
	if _bound_to == null:
		_bind_atmosphere()


func _ground_material() -> Material:
	if Game.atmosphere and Game.atmosphere.has_method("snow_material"):
		var m: Material = Game.atmosphere.snow_material()
		if m:
			return m
	return _mat_ground


# --- chunk assembly (worker threads) ---------------------------------------------------------------

func _bin(l: WorldLayout) -> Dictionary:
	var bins := {}
	var put := func(p: Vector2, kind: String, v: Variant) -> void:
		var k := Vector2i((p / CHUNK + Vector2(0.5, 0.5)).floor())
		if not bins.has(k):
			bins[k] = {b = [], p = [], w = [], s = [], l = []}
		bins[k][kind].append(v)
	for b in l.buildings:
		put.call(b.c, "b", b)
	for p in l.props:
		put.call(p.p, "p", p)
	for p in l.wall_props:
		put.call(Vector2(p.p.x, p.p.z), "w", p)
	for s in l.structures:
		if s.kind.begins_with("far"):
			continue
		put.call(s.get("p", (s.get("a", Vector2.ZERO) + s.get("b", Vector2.ZERO)) * 0.5), "s", s)
	for s in l.strings:
		put.call(Vector2(s.a.x + s.b.x, s.a.z + s.b.z) * 0.5, "l", s)
	bins["far"] = {far = l.far_buildings, s = l.structures.filter(func(s: Dictionary) -> bool: return s.kind.begins_with("far")), exits = l.exits}
	return bins


func _chunk(bin: Dictionary, t: WorldTerrain, _i: int) -> Array:
	var m := WorldMeshBuilder.new()
	var g := WorldWindowBuilder.new()
	var leaf := WorldMeshBuilder.new()
	var st := WorldStructures.new()
	st.ter = t
	st.props = _lib
	var wb := WorldBuilding.new()
	if bin.has("far"):
		for b: Dictionary in bin.far:
			wb.emit(b, 0.1, m, g, _lib)
		for s: Dictionary in bin.s:
			if s.kind == "far_house":
				st.far_house(s, m, g)
			else:
				st.far_tower(s, m)
		for e: Dictionary in bin.exits:
			_exit_street(e, m)
		return [m.commit(EDGE1 * 4.0, EDGE2 * 4.0), g.commit(), null]
	for b: Dictionary in bin.b:
		var f: Vector2 = (b.poly[0] + b.poly[1]) * 0.5
		b.y = WorldTerrain.base(f.x, f.y) + 0.18
		wb.emit(b, b.y, m, g, _lib)
	for p: Dictionary in bin.p:
		var pos := Vector3(p.p.x, t.height(p.p.x, p.p.y) + p.dy - 0.10, p.p.y)
		if p.n == "car":
			pos.y = WorldTerrain.base(p.p.x, p.p.y) + 0.12
		var x := Transform3D(Basis(Vector3.UP, p.yaw).scaled(Vector3.ONE * float(p.s)), pos)
		p.x = x
		if _lib.has(p.n + "_leaf"):
			m.prop(_lib[p.n + "_wood"], x)
			leaf.prop(_lib[p.n + "_leaf"], x)
		else:
			m.prop(_lib[p.n], x, 0, p.tint)
	for p: Dictionary in bin.w:
		var pos: Vector3 = p.p
		pos.y += WorldTerrain.base(pos.x, pos.z) + 0.2
		m.prop(_lib[p.n], Transform3D(Basis(Vector3.UP, p.yaw), pos))
	for s: Dictionary in bin.s:
		st.emit(s, m, leaf, g)
	for s: Dictionary in bin.l:
		st.string_lights(s, m)
	return [m.commit(EDGE1, EDGE2), g.commit(), leaf.commit(EDGE1, EDGE2)]


## The snowed-under street beyond a barricade.
func _exit_street(e: Dictionary, m: WorldMeshBuilder) -> void:
	m.det = 0
	m.mat(WorldMeshBuilder.SNOW)
	var pts := PackedVector3Array()
	var hw: float = e.hw
	for r in range(12, -1, -1):
		for i in 9:
			var u := (i / 8.0 * 2.0 - 1.0)
			var p: Vector2 = e.p + (e.d as Vector2) * u * (hw + 0.4) - (e.n as Vector2) * (4.5 + r * 2.6)
			var h := 0.32 + 0.55 * exp(-pow((absf(u) - 0.62) / 0.16, 2.0)) * (0.8 + 0.4 * sin(r * 1.9)) + 0.45 * pow(absf(u), 8.0) + 1.2 * exp(-r * 1.3)
			pts.append(Vector3(p.x, WorldTerrain.base(p.x, p.y) + h, p.y))
	m.grid(pts, 9)


func _obstacles(l: WorldLayout) -> Array:
	var o: Array = []
	for p in l.props:
		var c: Array = COLLIDERS.get(p.n, [])
		if c.is_empty():
			continue
		var r: float = c[2] * p.s
		if p.n in ["car", "bench", "picnic_table"]:
			var d := Vector2(sin(p.yaw), cos(p.yaw)) if p.n != "bench" else Vector2(cos(p.yaw), -sin(p.yaw))
			var h: float = {car = 1.4, bench = 0.8, picnic_table = 0.5}[p.n]
			o.append([p.p - d * h, p.p + d * h, {car = 0.95, bench = 0.4, picnic_table = 1.15}[p.n]])
		else:
			o.append([p.p, p.p, r])
	for s in l.structures:
		match s.kind:
			"xmas": o.append([s.p, s.p, 1.7])
			"fountain": o.append([s.p, s.p, 2.5])
			"stall":
				var d := Vector2(cos(s.yaw), -sin(s.yaw))
				o.append([s.p - d * 0.7, s.p + d * 0.7, 1.05])
			"wall": o.append([s.a, s.b, 0.25])
			"bandstand":
				for i in 8:
					var a := TAU * i / 8.0 + float(s.yaw)
					var b := TAU * (i + 1) / 8.0 + float(s.yaw)
					var p: Vector2 = s.p + Vector2(cos(a), sin(a)) * 2.55
					o.append([p, s.p + Vector2(cos(b), sin(b)) * 2.55 if i % 2 == 0 else p, 0.1])
	return o


func _make_occluder(l: WorldLayout) -> ArrayOccluder3D:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	for b in l.buildings:
		if b.lift > 0.0:
			continue
		var p := WorldLayout.offset_poly(b.poly, PackedFloat32Array([0.35, 0.02, 0.35, 0.02]))
		var s := v.size()
		for q in p:
			v.append(Vector3(q.x, -0.5, q.y))
			v.append(Vector3(q.x, b.wall_h + 0.2, q.y))
		for i in 4:
			var a := s + i * 2
			var z := s + ((i + 1) % 4) * 2
			idx.append_array([a, z, z + 1, a, z + 1, a + 1])
		idx.append_array([s + 1, s + 3, s + 5, s + 1, s + 5, s + 7])
	var o := ArrayOccluder3D.new()
	o.set_arrays(v, idx)
	return o


# --- node attachment (main thread, sliced) ---------------------------------------------------------

func _slice(t0: int) -> bool:
	return Time.get_ticks_usec() - t0 > 3500


func _attach(l: WorldLayout, t: WorldTerrain, ground: Array, keys: Array, meshes: Array, occ: ArrayOccluder3D) -> void:
	var ts := Time.get_ticks_usec()
	_occluder = OccluderInstance3D.new()
	_occluder.occluder = occ
	_occluder.visible = Settings.value("gfx/occlusion")
	_city.add_child(_occluder)
	var gm := _ground_material()
	# ground collision first so nothing ever falls through
	var gb := _body("ground", "snow")
	var hs := HeightMapShape3D.new()
	hs.map_width = t.n
	hs.map_depth = t.n
	var scaled := PackedFloat32Array()
	scaled.resize(t.H.size())
	var hd: PackedFloat32Array = (await _tasks(1, func(_i: int) -> PackedFloat32Array:
		for i in t.H.size():
			scaled[i] = t.H[i] / WorldTerrain.STEP
		return scaled))[0]
	hs.map_data = hd
	var cs := CollisionShape3D.new()
	cs.shape = hs
	cs.scale = Vector3.ONE * WorldTerrain.STEP
	gb.add_child(cs)
	_city.add_child(gb)
	await get_tree().process_frame
	ts = Time.get_ticks_usec()
	for m: ArrayMesh in ground:
		if m:
			_inst(m, gm, false, "Ground")
	for i in meshes.size():
		var far: bool = keys[i] is String
		var trio: Array = meshes[i]
		if trio[0]: _inst(trio[0], _mat_city, not far, "Far" if far else "Solid")
		if trio[1]: _inst(trio[1], _mat_glass, false, "FarGlass" if far else "Glass")
		if trio[2]: _inst(trio[2], _mat_leaf, true, "Leaf")
		if _slice(ts):
			await get_tree().process_frame
			ts = Time.get_ticks_usec()
	_apply_ranges()
	for b in l.buildings:
		_building_body(b)
		if _slice(ts):
			await get_tree().process_frame
			ts = Time.get_ticks_usec()
	var bodies := {}
	for p in l.props:
		var c: Array = COLLIDERS.get(p.n, [])
		if c.is_empty():
			continue
		var k := "%s_%d_%d" % [c[0], int(p.p.x / 30.0 + 50.0), int(p.p.y / 30.0 + 50.0)]
		if not bodies.has(k):
			bodies[k] = _body(k, c[0])
		for q: Array in c[1]:
			_box(bodies[k], (p.x as Transform3D).orthonormalized() * Transform3D(Basis(), q[0] * p.s), q[1] * p.s)
	for s in l.structures:
		_structure_body(s, t)
	for k: String in bodies:
		_city.add_child(bodies[k])
		if _slice(ts):
			await get_tree().process_frame
			ts = Time.get_ticks_usec()
	await get_tree().process_frame


func _inst(m: ArrayMesh, mat: Material, shadow: bool, n: String) -> void:
	var i := MeshInstance3D.new()
	i.mesh = m
	i.material_override = mat
	i.name = n
	i.layers = STATIC_LAYER
	i.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	i.set_meta("r", m.get_aabb().size.length() * 0.5)
	_city.add_child(i, true)
	_geo.append(i)


func _apply_ranges() -> void:
	var vd: float = Settings.value("gfx/view_distance")
	var lb: float = Settings.value("gfx/lod_bias")
	for i in _geo:
		if not is_instance_valid(i):
			continue
		i.lod_bias = lb
		if not String(i.name).begins_with("Far"):
			i.visibility_range_end = vd + float(i.get_meta("r"))


func _body(n: String, surface: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = n
	b.collision_layer = Defs.L_WORLD
	b.collision_mask = 0
	b.set_meta("surface", surface)
	return b


func _box(b: StaticBody3D, x: Transform3D, size: Vector3) -> void:
	var s := BoxShape3D.new()
	s.size = size
	var c := CollisionShape3D.new()
	c.shape = s
	c.transform = x
	b.add_child(c)


func _hull(b: StaticBody3D, pts: PackedVector3Array) -> void:
	var s := ConvexPolygonShape3D.new()
	s.points = pts
	var c := CollisionShape3D.new()
	c.shape = s
	b.add_child(c)


func _building_body(b: Dictionary) -> void:
	var body := _body("House", "wood" if b.style == "timber" else "brick")
	var lo: float = b.y + (b.lift if b.lift > 0.0 else -1.2)
	var hi: float = b.y + b.wall_h
	var pts := PackedVector3Array()
	for q: Vector2 in b.poly:
		pts.append(Vector3(q.x, lo, q.y))
		pts.append(Vector3(q.x, hi, q.y))
	var e0 := (b.poly[0] + b.poly[1]) * 0.5 as Vector2
	var e2 := (b.poly[2] + b.poly[3]) * 0.5 as Vector2
	if b.roof in ["gable", "front", "hip"]:       # ridge line
		var r0: Vector2 = e0.lerp(e2, 0.5) - (b.poly[1] - b.poly[0]) * (0.48 if b.roof == "gable" else 0.0)
		var r1: Vector2 = e0.lerp(e2, 0.5) + (b.poly[1] - b.poly[0]) * (0.48 if b.roof == "gable" else 0.0)
		if b.roof == "front":
			r0 = e0
			r1 = e2
		pts.append(Vector3(r0.x, b.y + b.roof_top, r0.y))
		pts.append(Vector3(r1.x, b.y + b.roof_top, r1.y))
	elif b.roof == "spire":
		pts.append(Vector3(b.c.x, b.y + b.roof_top, b.c.y))
	else:
		for q in WorldLayout.offset_poly(b.poly, PackedFloat32Array([1.2, 1.2, 1.2, 1.2])):
			pts.append(Vector3(q.x, b.y + b.wall_h + 2.6, q.y))
	_hull(body, pts)
	body.set_meta("windows", b.windows)
	body.set_meta("eave", hi)
	_city.add_child(body)


func _structure_body(s: Dictionary, t: WorldTerrain) -> void:
	if s.kind.begins_with("far"):
		return
	var p2: Vector2 = s.get("p", Vector2.ZERO)
	var y := t.height(p2.x, p2.y) if s.has("p") else 0.0
	var x := Transform3D(Basis(Vector3.UP, s.get("yaw", 0.0)), Vector3(p2.x, y, p2.y))
	match s.kind:
		"xmas":
			var b := _body("Tree", "wood")
			var c := CylinderShape3D.new()
			c.radius = 0.25
			c.height = 11.0
			var n := CollisionShape3D.new()
			n.shape = c
			n.position = x.origin + Vector3(0, 5.4, 0)
			b.add_child(n)
			_box(b, x.translated(Vector3(0, 0.2, 0)), Vector3(2.4, 0.7, 2.4))
			_city.add_child(b)
		"fountain":
			var b := _body("Fountain", "ice")
			var o := Vector3(p2.x, WorldTerrain.base(p2.x, p2.y) + 0.2, p2.y)
			for q: Array in [[2.45, 0.70, 0.15], [0.86, 2.2, 1.0]]:
				var c := CylinderShape3D.new()
				c.radius = q[0]
				c.height = q[1] + 0.6
				var n := CollisionShape3D.new()
				n.shape = c
				n.position = o + Vector3(0, (float(q[1]) - 0.6) * 0.5, 0)
				b.add_child(n)
			_box(b, Transform3D(x.basis, o + Vector3(0, 3.2, 0)), Vector3(1.5, 2.1, 0.7))
			_city.add_child(b)
		"stall":
			var b := _body("Stall", "wood")
			x.origin.y -= 0.1
			_box(b, x * Transform3D(Basis(), Vector3(0, 0.45, 0.65)), Vector3(3.0, 1.06, 0.62))
			_box(b, x * Transform3D(Basis(), Vector3(0, 1.1, -0.82)), Vector3(2.9, 2.6, 0.08))
			_box(b, x * Transform3D(Basis(), Vector3(-1.42, 1.1, -0.34)), Vector3(0.08, 2.6, 1.05))
			_box(b, x * Transform3D(Basis(), Vector3(1.42, 1.1, -0.34)), Vector3(0.08, 2.6, 1.05))
			var pts := PackedVector3Array()
			for sx: float in [-1.67, 1.67]:
				for v: Vector3 in [Vector3(sx, 2.2, 1.27), Vector3(sx, 2.36, 1.27), Vector3(sx, 3.25, 0), Vector3(sx, 2.36, -1.27), Vector3(sx, 2.2, -1.27)]:
					pts.append(x * v)
			_hull(b, pts)
			_city.add_child(b)
		"wall":
			var a: Vector2 = s.a
			var z: Vector2 = s.b
			var d := (z - a).normalized()
			var m := (a + z) * 0.5
			var b := _body("Wall", "brick")
			_box(b, Transform3D(Basis(Vector3(d.x, 0, d.y), Vector3.UP, Vector3(-d.y, 0, d.x)), Vector3(m.x, WorldTerrain.base(m.x, m.y) + 0.42, m.y)), Vector3(a.distance_to(z), 1.75, 0.46))
			_city.add_child(b)
		"barrier":
			var b := _body("Barrier", "wood")
			_box(b, Transform3D(x.basis, Vector3(p2.x, WorldTerrain.base(p2.x, p2.y) + 1.6, p2.y)), Vector3(s.w, 3.4, 0.16))
			_city.add_child(b)
		"bandstand":
			var b := _body("Bandstand", "metal")
			y -= 0.1
			for i in 8:
				var a := TAU * i / 8.0 + float(s.yaw)
				var a2 := TAU * (i + 1) / 8.0 + float(s.yaw)
				var p := Vector3(p2.x + cos(a) * 2.55, y, p2.y + sin(a) * 2.55)
				var q := Vector3(p2.x + cos(a2) * 2.55, y, p2.y + sin(a2) * 2.55)
				_box(b, Transform3D(Basis(), p + Vector3(0, 1.4, 0)), Vector3(0.16, 3.1, 0.16))
				if i % 2 == 0:
					var d := (q - p).normalized()
					_box(b, Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), (p + q) * 0.5 + Vector3(0, 0.5, 0)), Vector3(p.distance_to(q), 1.05, 0.08))
			var pts := PackedVector3Array()
			for i in 8:
				var a := TAU * i / 8.0 + float(s.yaw)
				pts.append(Vector3(p2.x + cos(a) * 2.97, y + 2.9, p2.y + sin(a) * 2.97))
				pts.append(Vector3(p2.x + cos(a) * 2.97, y + 3.15, p2.y + sin(a) * 2.97))
			pts.append(Vector3(p2.x, y + 4.6, p2.y))
			_hull(b, pts)
			_city.add_child(b)


# --- gameplay data ---------------------------------------------------------------------------------

func _make_spawns(l: WorldLayout, t: WorldTerrain, nv: WorldNav) -> Dictionary:
	var cand: Array[Vector2] = []
	var roomy := func(p: Vector2, r: float) -> bool:
		for i in 8:
			var a := TAU * i / 8.0
			if not nv.is_open(p + Vector2(cos(a), sin(a)) * r):
				return false
		return nv.is_open(p)
	for p in l.street_pts:
		cand.append(p)
	for ct in l.courts:
		if ct.r > 1.2:
			for o: Vector2 in [Vector2(1.3, 0), Vector2(-1.3, 0), Vector2(0, 1.3), Vector2(0, -1.3), Vector2.ZERO]:
				cand.append(ct.c + o)
	for i in 28:
		var a := TAU * i / 28.0
		for r: float in [0.45, 0.8]:
			cand.append(Vector2(cos(a), sin(a)) * l.square_r * r)
		cand.append(l.park.c + Vector2(cos(a), sin(a)) * (l.park.mound_r + 0.9))
		if not l.yard.is_empty():
			cand.append(l.yard.c + Vector2(cos(a), sin(a)) * 5.0)
	var ok: Array[Vector2] = []
	for p in cand:
		if roomy.call(p, 0.65) and p.distance_to(l.menu) > 1.0:
			ok.append(p)
	var look := func(p: Vector2, at: Vector2) -> Transform3D:
		var d := at - p
		return Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), Vector3(p.x, t.height(p.x, p.y), p.y))
	# farthest-point sampling keeps every kind evenly spread
	var spread := func(pool: Array[Vector2], n: int, first: Vector2) -> Array[Vector2]:
		var out: Array[Vector2] = []
		if pool.is_empty():
			return out
		var dist := PackedFloat32Array()
		for p in pool:
			dist.append(p.distance_to(first))
		while out.size() < n:
			var bi := 0
			for i in dist.size():
				if dist[i] > dist[bi]:
					bi = i
			if dist[bi] < 2.5:
				break
			out.append(pool[bi])
			for i in dist.size():
				dist[i] = minf(dist[i], pool[bi].distance_to(pool[i]))
		return out
	var near := func(pool: Array[Vector2], c: Vector2, n: int) -> Array[Vector2]:
		var s := pool.duplicate()
		s.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.distance_squared_to(c) < y.distance_squared_to(c))
		var out: Array[Vector2] = []
		for p: Vector2 in s:
			var far := true
			for q in out:
				far = far and q.distance_to(p) > 1.9
			if far:
				out.append(p)
			if out.size() >= n:
				break
		return out
	var sp := {}
	var to_x := func(list: Array[Vector2], at: Vector2) -> Array[Transform3D]:
		var r: Array[Transform3D] = []
		for p in list:
			r.append(look.call(p, at if p.distance_to(at) > 0.5 else at + Vector2(0, -5)))
		return r
	var n_sm: int = [16, 24, 36][l.size]
	sp.player = to_x.call(spread.call(ok, 16, Vector2.ZERO), Vector2.ZERO)
	var west := ok[0]
	var east := ok[0]
	for p in ok:
		if p.x * 1.0 + p.y * 0.35 < west.x + west.y * 0.35: west = p
		if p.x * 1.0 + p.y * 0.35 > east.x + east.y * 0.35: east = p
	# dense local candidates so a team can start shoulder to shoulder
	var local := func(c: Vector2) -> Array[Vector2]:
		var r: Array[Vector2] = []
		for z in range(-7, 8):
			for x in range(-7, 8):
				var p := c + Vector2(x, z)
				if roomy.call(p, 0.65):
					r.append(p)
		return r
	sp.red = to_x.call(near.call(local.call(west), west, 8), Vector2.ZERO)
	sp.blue = to_x.call(near.call(local.call(east), east, 8), Vector2.ZERO)
	var outer: Array[Vector2] = ok.filter(func(p: Vector2) -> bool: return maxf(absf(p.x), absf(p.y)) > l.square_r + 3.0)
	sp.snowman = to_x.call(spread.call(outer, n_sm, Vector2.ZERO), Vector2.ZERO)
	sp.powerup = to_x.call(spread.call(ok, [12, 20, 30][l.size], l.menu), Vector2.ZERO)
	sp.hill = to_x.call([l.park.c] as Array[Vector2], Vector2.ZERO)
	var mb := Basis(Vector3.UP, l.menu_yaw)
	var ms: Array[Transform3D] = []
	for o: float in [0.0, 1.2, -1.2, 2.3, -2.3]:
		var q := Vector3(l.menu.x, 0, l.menu.y) + mb.x * o + mb.z * absf(o) * 0.12
		if o == 0.0 or nv.is_open(Vector2(q.x, q.z)):
			ms.append(Transform3D(mb, Vector3(q.x, t.height(q.x, q.z), q.z)))
	sp.menu = ms
	var open: Array[Vector2] = []
	for r: float in [3.0, 2.4, 1.8, 1.3]:
		for p in ok:
			if maxf(absf(p.x), absf(p.y)) < l.square_r + 1.0 and roomy.call(p, r) and roomy.call(p, r * 0.5):
				open.append(p)
		if open.size() >= 2:
			break
	sp.boss = to_x.call(spread.call(open, 3, l.menu), l.menu)
	if sp.boss.is_empty():
		sp.boss = [sp.player[0]] as Array[Transform3D]
	return sp


func _make_minimap(l: WorldLayout, t: WorldTerrain) -> Image:
	var n := 512
	var im := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var half: float = l.half + 4.0
	var st := 2.0 * half / n
	var data := PackedByteArray()
	data.resize(n * n * 4)
	var i := 0
	for z in n:
		var wz := -half + (z + 0.5) * st
		for x in n:
			var wx := -half + (x + 0.5) * st
			var ix := clampi(roundi((wx - t.org) / WorldTerrain.STEP), 1, t.n - 2)
			var iz := clampi(roundi((wz - t.org) / WorldTerrain.STEP), 1, t.n - 2)
			var j := iz * t.n + ix
			var r := 0.0
			var g := 0.0
			var b := 0.0
			if t.S[j] > 0.0:
				var edge := t.S[j - 1] <= 0.0 or t.S[j + 1] <= 0.0 or t.S[j - t.n] <= 0.0 or t.S[j + t.n] <= 0.0
				var k := 1.0 if edge else 0.62
				r = 0.30 * k; g = 0.34 * k; b = 0.44 * k
			else:
				var sh := clampf(0.80 + (t.H[j - 1] - t.H[j + 1] + t.H[j - t.n] - t.H[j + t.n]) * 0.9 - t.T[j] / 255.0 * 0.22, 0.35, 1.0)
				r = sh * 0.90; g = sh * 0.95; b = sh
			data[i] = int(r * 255.0); data[i + 1] = int(g * 255.0); data[i + 2] = int(b * 255.0); data[i + 3] = 255
			i += 4
	im.set_data(n, n, false, Image.FORMAT_RGBA8, data)
	var dot := func(p: Vector2, rad: float, c: Color) -> void:
		var cx := (p.x + half) / st
		var cy := (p.y + half) / st
		var rr := rad / st
		for y in range(maxi(0, int(cy - rr)), mini(n, int(cy + rr) + 2)):
			for x in range(maxi(0, int(cx - rr)), mini(n, int(cx + rr) + 2)):
				if Vector2(x - cx, y - cy).length() <= rr:
					im.set_pixel(x, y, c)
	for p in l.props:
		if p.n.begins_with("fir"): dot.call(p.p, 1.6, Color(0.20, 0.38, 0.28))
		elif p.n.begins_with("tree"): dot.call(p.p, 1.1, Color(0.42, 0.40, 0.36))
		elif p.n == "car": dot.call(p.p, 1.1, Color(0.42, 0.47, 0.56))
	for s in l.structures:
		match s.kind:
			"xmas":
				dot.call(s.p, 2.6, Color(0.14, 0.42, 0.24))
				dot.call(s.p, 0.8, Color(1.0, 0.8, 0.35))
			"stall": dot.call(s.p, 1.3, Color(0.62, 0.36, 0.22))
			"fountain": dot.call(s.p, 2.3, Color(0.45, 0.66, 0.85))
			"bandstand": dot.call(s.p, 2.8, Color(0.85, 0.66, 0.30))
	for q in l.lamps:
		dot.call(q.p, 0.5, Color(1.0, 0.78, 0.42))
	return im


# --- contract API ----------------------------------------------------------------------------------

func is_generated() -> bool:
	return _ready_flag


func bounds() -> AABB:
	return _bounds


func ground_height(x: float, z: float) -> float:
	return ter.height(x, z) if ter else 0.0


func is_snow(pos: Vector3) -> bool:
	if ter == null or not _bounds.has_point(pos) or ter.solid(pos.x, pos.z) > 0.0:
		return false
	return absf(pos.y - ter.height(pos.x, pos.z)) < 0.5 and ter.sample(ter.D, pos.x, pos.z) > 0.16


func spawn_points(kind: String) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.assign(_spawns.get(kind, []))
	return out


func nav_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	return nav.path(from, to) if nav and _ready_flag else PackedVector3Array([from, to])


func random_street_point(near := Vector3.INF, radius := 0.0) -> Vector3:
	if nav == null:
		return Vector3.ZERO
	for i in 48:
		var p: Vector2
		if near.is_finite() and radius > 0.0:
			var a := randf() * TAU
			p = Vector2(near.x, near.z) + Vector2(cos(a), sin(a)) * sqrt(randf()) * radius
		else:
			p = lay.street_pts[randi() % lay.street_pts.size()] + Vector2(randf_range(-2, 2), randf_range(-2, 2))
		if nav.is_open(p):
			return Vector3(p.x, ter.height(p.x, p.y), p.y)
	var f := Vector2(near.x, near.z) if near.is_finite() else Vector2.ZERO
	var c := nav.cell(f)
	var q := Vector2(nav.org + c.x * WorldNav.CELL, nav.org + c.y * WorldNav.CELL)
	return Vector3(q.x, ter.height(q.x, q.y), q.y)


func surface_at(collider: Object, pos: Vector3) -> String:
	if collider == null or not is_instance_valid(collider):
		return "snow"
	if collider.has_meta("windows"):
		if pos.y > float(collider.get_meta("eave")) - 0.05:
			return "snow"
		for w: Array in collider.get_meta("windows"):
			var d: Vector3 = pos - w[0]
			if d.y > 0.0 and d.y < w[4] and absf(d.dot(w[2])) < 0.4:
				var u := d.dot(w[1])
				if u > 0.0 and u < w[3]:
					return "glass"
	return collider.get_meta("surface", "snow")


func lamp_positions() -> PackedVector3Array:
	return _lamp_pos


func enclosure(pos: Vector3) -> float:
	if bake == null or bake.sky0.is_empty():
		return 0.0
	return 1.0 - smoothstep(0.22, 0.78, bake.sky_at(pos.x, pos.z))


func minimap() -> Texture2D:
	return _minimap


## Extra: world rectangle covered by minimap(), x/z.
func minimap_rect() -> Rect2:
	var h: float = lay.half + 4.0 if lay else 1.0
	return Rect2(-h, -h, h * 2.0, h * 2.0)


## Extra: how trodden the snow is at a point (0 fresh .. 1 street), for footstep sounds.
func trampled_at(x: float, z: float) -> float:
	return ter.sample(ter.T, x, z) if ter else 0.0


## Extra: digest of everything simulation relevant, for tests and desync checks.
func layout_hash() -> int:
	if ter == null:
		return 0
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(ter.H.to_byte_array())
	ctx.update(ter.S.to_byte_array())
	ctx.update(nav.region)
	ctx.update(_lamp_pos.to_byte_array())
	ctx.update(var_to_bytes([lay.props.map(func(p: Dictionary) -> Array: return [p.n, p.p, p.yaw]), _spawns]))
	return ctx.finish().decode_u32(0)


func _process(_d: float) -> void:
	if _bound_to == null and _mat_city and Game.atmosphere and Game.atmosphere.has_method("bind_material"):
		_bind_atmosphere()
