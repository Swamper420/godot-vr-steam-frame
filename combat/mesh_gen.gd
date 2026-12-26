class_name BallsMeshGen
extends RefCounted
## Procedural geometry: packed-snow ball, trail ribbon, burst particles, splat patch, aim dots.


static func icosphere(sub: int) -> Array:   # [PackedVector3Array unit verts, PackedInt32Array indices]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v := PackedVector3Array([Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
	for i in v.size():
		v[i] = v[i].normalized()
	var idx := PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6, 7, 1, 8,
		3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
	for s in sub:
		var mid := {}
		var out := PackedInt32Array()
		for f in range(0, idx.size(), 3):
			var m := [0, 0, 0]
			for e in 3:
				var a := idx[f + e]
				var b := idx[f + (e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mid.has(key):
					mid[key] = v.size()
					v.append((v[a] + v[b]).normalized())
				m[e] = mid[key]
			out.append_array([idx[f], m[0], m[2], idx[f + 1], m[1], m[0], idx[f + 2], m[2], m[1], m[0], m[1], m[2]])
		idx = out
	for f in range(0, idx.size(), 3):      # clockwise = front in Godot
		var a := idx[f]
		idx[f] = idx[f + 1]
		idx[f + 1] = a
	return [v, idx]


static func smooth_normals(v: PackedVector3Array, idx: PackedInt32Array) -> PackedVector3Array:
	var n := PackedVector3Array()
	n.resize(v.size())
	for f in range(0, idx.size(), 3):
		var c := (v[idx[f + 2]] - v[idx[f]]).cross(v[idx[f + 1]] - v[idx[f]])   # Godot front faces are clockwise
		if c.dot(v[idx[f]] + v[idx[f + 1]] + v[idx[f + 2]]) < 0.0:
			c = -c
		for e in 3:
			n[idx[f + e]] += c
	for i in n.size():
		n[i] = n[i].normalized()
	return n


## A hand-packed ball: palm-flattened sides, lumps, a few pits. Mean radius 1.
static func snowball(sub: int, seed_ := 7, lump := 1.0) -> Array:
	var ico := icosphere(sub)
	var v: PackedVector3Array = ico[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var noise := FastNoiseLite.new()
	noise.seed = seed_
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	var flats: Array[Vector4] = []
	for i in 7:
		var d := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		flats.append(Vector4(d.x, d.y, d.z, rng.randf_range(0.86, 0.95)))
	for i in v.size():
		var u := v[i]
		var r := 1.0 + lump * (0.085 * noise.get_noise_3dv(u * 1.3) + 0.055 * noise.get_noise_3dv(u * 3.1 + Vector3(9, 2, 4)) \
			+ 0.028 * noise.get_noise_3dv(u * 6.5 + Vector3(3, 7, 1)) \
			+ (0.02 * noise.get_noise_3dv(u * 13.0) + 0.012 * noise.get_noise_3dv(u * 27.0) if sub >= 3 else 0.0))
		var p := u * r
		for f in flats:       # soft press marks
			var n := Vector3(f.x, f.y, f.z)
			var over := p.dot(n) - lerpf(1.0, f.w, lump)
			if over > 0.0:
				p -= n * over * 0.8
		v[i] = p
	return [v, ico[1]]


static func _surface(mesh: ArrayMesh, v: PackedVector3Array, n: PackedVector3Array, uv: PackedVector2Array, uv2: PackedVector2Array, idx: PackedInt32Array, mat: Material) -> void:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	if n.size(): a[Mesh.ARRAY_NORMAL] = n
	if uv.size(): a[Mesh.ARRAY_TEX_UV] = uv
	if uv2.size(): a[Mesh.ARRAY_TEX_UV2] = uv2
	a[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


static func ball_mesh(sub: int, ball_mat: Material, trail_mat: Material = null) -> ArrayMesh:
	var m := ArrayMesh.new()
	var b := snowball(sub)
	_surface(m, b[0], smooth_normals(b[0], b[1]), PackedVector2Array(), PackedVector2Array(), b[1], ball_mat)
	if trail_mat:             # ribbon: UV.x = -1..1 across, UV.y = 0 head .. 1 tail
		var v := PackedVector3Array()
		var uv := PackedVector2Array()
		var idx := PackedInt32Array()
		const SEG := 10
		for i in SEG + 1:
			for s: float in [-1.0, 1.0]:
				v.append(Vector3(s, 0, float(i) / SEG))
				uv.append(Vector2(s, float(i) / SEG))
			if i < SEG:
				var o := i * 2
				idx.append_array([o, o + 1, o + 2, o + 1, o + 3, o + 2])
		_surface(m, v, PackedVector3Array(), uv, PackedVector2Array(), idx, trail_mat)
	return m


## One burst = one instance. Surface 0: solid pieces, surface 1: powder billboards.
## UV = (particle index, class 0 clump / 1 chunk / 2 crumb), UV2 = (0..1 rank in class, unused)
static func burst_mesh(solid: Material, powder: Material) -> ArrayMesh:
	var m := ArrayMesh.new()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var id := 0
	for c: Array in [[9, 1, 0], [40, 0, 1], [130, -1, 2]]:
		for i in c[0]:
			var g := snowball(c[1], 100 + i, 2.6) if c[1] >= 0 else _octa()
			var o := v.size()
			v.append_array(g[0])
			n.append_array(smooth_normals(g[0], g[1]))
			for k in g[0].size():
				uv.append(Vector2(id, c[2]))
				uv2.append(Vector2((i + 0.5) / c[0], 0))
			for k: int in g[1]:
				idx.append(o + k)
			id += 1
	_surface(m, v, n, uv, uv2, idx, solid)
	v = PackedVector3Array()
	uv = PackedVector2Array()
	uv2 = PackedVector2Array()
	idx = PackedInt32Array()
	const QUADS := 17          # the last 5 are sheets of fine grains
	for i in QUADS:
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			v.append(Vector3(c.x, c.y, 0))
			uv.append(c)
			uv2.append(Vector2(i, 1.0 if i >= 12 else 0.0))
		var o := i * 4
		idx.append_array([o, o + 2, o + 1, o + 1, o + 2, o + 3])
	_surface(m, v, PackedVector3Array(), uv, uv2, idx, powder)
	return m


static func _octa() -> Array:
	return [PackedVector3Array([Vector3(1.1, 0, 0), Vector3(-0.9, 0.1, 0), Vector3(0, 0.8, 0.1), Vector3(0.1, -1, 0), Vector3(0, 0.1, 1), Vector3(0, 0, -0.85)]),
		PackedInt32Array([0, 4, 2, 4, 1, 2, 1, 5, 2, 5, 0, 2, 4, 0, 3, 1, 4, 3, 5, 1, 3, 0, 5, 3])]


## Disc grid in XY, facing +Z, radius 1. The shader lifts it by the splat height map.
static func splat_mesh(mat: Material) -> ArrayMesh:
	var v := PackedVector3Array([Vector3.ZERO])
	var idx := PackedInt32Array()
	var radii := [0.1, 0.22, 0.36, 0.52, 0.72, 1.0]
	const SEG := 20
	for r in radii.size():
		for s in SEG:
			var a := (s + (r % 2) * 0.5) * TAU / SEG
			v.append(Vector3(cos(a), sin(a), 0) * radii[r])
	for s in SEG:
		idx.append_array([0, 1 + (s + 1) % SEG, 1 + s])
	for r in radii.size() - 1:
		var a := 1 + r * SEG
		var b := a + SEG
		for s in SEG:
			var s1 := (s + 1) % SEG
			if r % 2 == 0:
				idx.append_array([a + s, b + s, b + (s + SEG - 1) % SEG, a + s, a + s1, b + s])
			else:
				idx.append_array([a + s, b + s1, b + s, a + s, a + s1, b + s1])
	var m := ArrayMesh.new()
	_surface(m, v, PackedVector3Array(), PackedVector2Array(), PackedVector2Array(), idx, mat)
	return m


## Aim arc piece: DOTS billboards spread over one flight window; UV2.x = position in the window.
static func arc_mesh(mat: Material, dots: int) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	for i in dots:
		var o := v.size()
		for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
			v.append(Vector3(c.x, c.y, 0))
			uv.append(c)
			uv2.append(Vector2(float(i) / dots, i))
		idx.append_array([o, o + 2, o + 1, o + 1, o + 2, o + 3])
	var m := ArrayMesh.new()
	_surface(m, v, PackedVector3Array(), uv, uv2, idx, mat)
	return m
