extends RefCounted
## Offline modelling kit for bake_models.gd. Everything ends up in one surface that the shared prop
## shader can draw: COLOR.rgb = linear tint, COLOR.a = baked occlusion, UV2.x = texture layer,
## CUSTOM0 = (metallic, roughness scale, emission, special).

enum Layer { PLAIN, PINE, METAL, SNOW, FELT, LEATHER, HESSIAN }
const STD := 0.0
const SNOW := 0.2
const ICE := 0.4
const GLOBE := 0.6
const ENAMEL := 0.8

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var uv2 := PackedVector2Array()
var col := PackedColorArray()
var cus := PackedColorArray()
var idx := PackedInt32Array()

var xf := Transform3D()
var _layer := 0
var _tint := Color.WHITE
var _cus := Color(0, 0.5, 0, 0)
var _uvs := 1.0
var _stack := []


func mat(layer: int, tint: Color, metallic := 0.0, rough := 1.0, special := 0.0, uv_scale := 3.0, emission := 0.0) -> void:
	_layer = layer
	_tint = tint.srgb_to_linear()
	_cus = Color(metallic, rough * 0.5, emission, special)
	_uvs = uv_scale


func push(t: Transform3D) -> void:
	_stack.append(xf)
	xf = xf * t


func at(p: Vector3, euler_deg := Vector3.ZERO, s := Vector3.ONE) -> void:
	push(Transform3D(Basis.from_euler(euler_deg * PI / 180.0).scaled_local(s), p))


func pop() -> void:
	xf = _stack.pop_back()


func _vert(p: Vector3, nn: Vector3, t: Vector2) -> int:
	v.append(xf * p)
	n.append((xf.basis.inverse().transposed() * nn).normalized())
	uv.append(t * _uvs)
	uv2.append(Vector2(_layer, 0))
	col.append(Color(_tint.r, _tint.g, _tint.b, 1.0))
	cus.append(_cus)
	return v.size() - 1


func _quad(a: int, b: int, c: int, d: int) -> void: # a b / c d, front = clockwise in Godot
	_tri(a, b, c)
	_tri(b, d, c)


func _tri(a: int, b: int, c: int) -> void:
	var g := (v[b] - v[a]).cross(v[c] - v[a])
	if g.length_squared() < 1e-14:
		return
	# Godot's front faces wind clockwise: the geometric normal points against the shading normal.
	if g.dot(n[a] + n[b] + n[c]) > 0.0:
		idx.append_array([a, c, b])
	else:
		idx.append_array([a, b, c])


## Surface of revolution round Y. profile: (radius, y). Faces outward when the profile runs from the
## bottom up; set flip when it runs from the top down. Corners sharper than ~35 degrees stay crisp.
func lathe(profile: PackedVector2Array, segs := 24, flip := false, lump := 0.0) -> void:
	var out := -1.0 if flip else 1.0
	var row := []
	var along := 0.0
	for i in profile.size():
		var p := profile[i]
		var d0 := (p - profile[i - 1]).normalized() if i > 0 else Vector2.ZERO
		var d1 := (profile[i + 1] - p).normalized() if i < profile.size() - 1 else Vector2.ZERO
		if i > 0: along += p.distance_to(profile[i - 1])
		if d0 != Vector2.ZERO and d1 != Vector2.ZERO and d0.dot(d1) < 0.82:
			row.append([p, d0, along])
			row.append([p, d1, along])
		else:
			row.append([p, (d0 + d1).normalized(), along])
	var prev := -1
	var rmax := 0.0
	for p in profile: rmax = maxf(rmax, p.x)
	for r: Array in row:
		var first := v.size()
		var nn := Vector2(r[1].y, -r[1].x) * out
		for s in segs + 1:
			var a := TAU * s / segs
			var rad: float = r[0].x
			if lump > 0.0:
				rad *= 1.0 + lump * (sin(a * 3.0 + r[0].y * 20.0) + 0.6 * sin(a * 5.0 + 1.7 + r[0].y * 33.0))
			var dir := Vector3(cos(a), 0, sin(a))
			_vert(dir * rad + Vector3(0, r[0].y, 0), dir * nn.x + Vector3(0, nn.y, 0), Vector2(s * TAU * rmax / segs, r[2]))
		if prev >= 0:
			for s in segs:
				_quad(prev + s, prev + s + 1, first + s, first + s + 1)
		prev = first


## Box with rounded edges.
func box(size: Vector3, bevel := 0.006, wobble := 0.0) -> void:
	var h := size * 0.5
	bevel = minf(bevel, minf(h.x, minf(h.y, h.z)) * 0.95)
	var inner := h - Vector3.ONE * bevel
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var u := (axis + 1) % 3
			var w := (axis + 2) % 3
			var us := [-h[u], -inner[u], inner[u], h[u]]
			var ws := [-h[w], -inner[w], inner[w], h[w]]
			var first := v.size()
			for i in 4:
				for j in 4:
					var p := Vector3()
					p[axis] = side * h[axis]
					p[u] = us[i]
					p[w] = ws[j]
					var c := p.clamp(-inner, inner)
					var d := (p - c).normalized()
					var q := c + d * bevel
					if wobble > 0.0:
						q += Vector3(sin(q.y * 31.0 + q.z * 17.0), sin(q.x * 23.0 + q.z * 29.0), sin(q.x * 27.0 + q.y * 19.0)) * wobble
					var t := Vector2(p[w], p[u]) if size[w] >= size[u] else Vector2(p[u], p[w])
					_vert(q, d, t + Vector2(size.x * 7.13 + axis * 0.37, side * 0.21 + xf.origin.x * 3.1 + xf.origin.y * 5.7))
			for i in 3:
				for j in 3:
					_quad(first + i * 4 + j, first + i * 4 + j + 1, first + i * 4 + j + 4, first + i * 4 + j + 5)


## Ellipsoid; lump displaces it so packed snow does not look turned on a lathe.
func ball(r: Vector3, lat := 12, lon := 18, lump := 0.0, seed_v := 0.0, flat_bottom := -2.0) -> void:
	var first := v.size()
	for i in lat + 1:
		var t := PI * i / lat
		for j in lon + 1:
			var a := TAU * j / lon
			var d := Vector3(sin(t) * cos(a), cos(t), sin(t) * sin(a))
			var k := 1.0
			if lump > 0.0:
				k += lump * _lumps(d * 2.3 + Vector3.ONE * seed_v)
			var p := d * k
			p.y = maxf(p.y, flat_bottom)
			_vert(p * r, d / r, Vector2(a * maxf(r.x, r.z), t * r.y))
	if lump > 0.0: # real normals for the displaced shape
		var acc := PackedVector3Array()
		acc.resize((lat + 1) * (lon + 1))
		for i in lat:
			for j in lon:
				var a0 := i * (lon + 1) + j
				var q := [a0, a0 + 1, a0 + lon + 1, a0 + lon + 2]
				var g := (v[first + q[1]] - v[first + q[2]]).cross(v[first + q[0]] - v[first + q[3]])
				var mid: Vector3 = (v[first + q[0]] + v[first + q[3]]) * 0.5 - xf.origin
				if g.dot(mid) < 0.0: g = -g
				for e: int in q: acc[e] += g
		for i in lat + 1: # weld the seam
			var s := acc[i * (lon + 1)] + acc[i * (lon + 1) + lon]
			acc[i * (lon + 1)] = s
			acc[i * (lon + 1) + lon] = s
		for i in acc.size():
			if acc[i].length_squared() > 1e-16: n[first + i] = acc[i].normalized()
		for i: int in [0, lat]:
			for j in lon + 1: n[first + i * (lon + 1) + j] = (xf.basis * Vector3(0, 1 if i == 0 else -1, 0)).normalized()
	for i in lat:
		for j in lon:
			var a := first + i * (lon + 1) + j
			_quad(a, a + 1, a + lon + 1, a + lon + 2)


static func _lumps(p: Vector3) -> float:
	return (sin(p.x * 2.1 + p.y * 1.3) * cos(p.y * 1.9 - p.z * 1.1) + 0.5 * sin(p.z * 4.3 + p.x * 3.1) * cos(p.y * 3.7)
		+ 0.3 * sin(p.x * 7.9 + p.z * 6.1 + p.y * 8.3))


## Tube along points. radius: float or Array of floats per point.
func tube(path: PackedVector3Array, radius: Variant, sides := 8, caps := true, closed := false, flat := 1.0) -> void:
	var count := path.size()
	var first := v.size()
	var up := Vector3.UP
	var prev_side := Vector3.ZERO
	var along := 0.0
	var rings := count + (1 if closed else 0)
	for i in rings:
		var k := i % count
		var a := path[(k - 1 + count) % count] if (k > 0 or closed) else path[0]
		var b := path[(k + 1) % count] if (k < count - 1 or closed) else path[count - 1]
		var dir := (b - a).normalized()
		var side := prev_side - dir * prev_side.dot(dir)
		if side.length() < 0.05:
			side = dir.cross(up) if absf(dir.dot(up)) < 0.95 else dir.cross(Vector3.RIGHT)
		side = side.normalized()
		prev_side = side
		var bi := side.cross(dir).normalized()
		var r: float = radius[k] if radius is Array else radius
		if i > 0: along += path[k].distance_to(path[(k - 1 + count) % count])
		for s in sides + 1:
			var t := TAU * s / sides
			var d := side * cos(t) + bi * sin(t) * flat
			var nn := side * cos(t) * flat + bi * sin(t)
			_vert(path[k] + d * r, nn, Vector2(s * TAU * r / sides, along))
	for i in rings - 1:
		for s in sides:
			var q := first + i * (sides + 1) + s
			_quad(q, q + 1, q + sides + 1, q + sides + 2)
	if caps and not closed:
		for e: int in [0, count - 1]:
			var dir := (path[1] - path[0]).normalized() * -1.0 if e == 0 else (path[count - 1] - path[count - 2]).normalized()
			var ring := first + e * (sides + 1)
			var c := _vert(path[e], dir, Vector2.ZERO)
			var base := v.size()
			for s in sides + 1:
				var src := ring + s
				v.append(v[src]); n.append(n[c]); uv.append(uv[src]); uv2.append(uv2[src]); col.append(col[src]); cus.append(cus[src])
			for s in sides:
				_tri(c, base + s, base + s + 1)


## Skin through rings of equal size (each a closed loop of points).
func loft(rings: Array, cap_end := false) -> void:
	var m: int = rings[0].size()
	var first := v.size()
	var centre := Vector3.ZERO
	var climb := 0.0
	for i in rings.size():
		var len := 0.0
		if i > 0: climb += (rings[i][0] as Vector3).distance_to(rings[i - 1][0])
		for j in m + 1:
			var p: Vector3 = rings[i][j % m]
			var q: Vector3 = rings[i][(j + 1) % m]
			var o: Vector3 = rings[i][(j - 1 + m) % m]
			var up: Vector3 = rings[mini(i + 1, rings.size() - 1)][j % m] - rings[maxi(i - 1, 0)][j % m]
			var nn := (q - o).cross(up).normalized()
			var c := Vector3.ZERO
			for w: Vector3 in rings[i]: c += w / m
			if nn.dot(p - c) < 0.0: nn = -nn
			if j > 0: len += p.distance_to(o)
			_vert(p, nn, Vector2(len, climb))
	for i in rings.size() - 1:
		for j in m:
			var a := first + i * (m + 1) + j
			_quad(a, a + 1, a + m + 1, a + m + 2)
	if cap_end:
		var last: Array = Array(rings[rings.size() - 1])
		for w: Vector3 in last: centre += w / m
		var c := _vert(centre, (centre - rings[0][0]).normalized() if false else Vector3.UP, Vector2.ZERO)
		var base := v.size()
		for j in m + 1: _vert(last[j % m], Vector3.UP, Vector2.ZERO)
		for j in m: _tri(c, base + j, base + j + 1)


static func arc(centre: Vector3, r: float, from_deg: float, to_deg: float, steps: int, x := Vector3.RIGHT, y := Vector3.UP) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in steps + 1:
		var a := deg_to_rad(lerpf(from_deg, to_deg, float(i) / steps))
		out.append(centre + (x * cos(a) + y * sin(a)) * r)
	return out


## Hemisphere occlusion against the model itself and a ground plane.
func bake_ao(ground_y := -100.0, reach := 0.22, rays := 40) -> void:
	var tm := TriangleMesh.new()
	var faces := PackedVector3Array()
	for i in idx: faces.append(v[i])
	tm.create_from_faces(faces)
	var dirs := PackedVector3Array()
	for i in rays:
		var y := 1.0 - (i + 0.5) / rays * 2.0
		var a := i * 2.399963
		dirs.append(Vector3(cos(a) * sqrt(1 - y * y), y, sin(a) * sqrt(1 - y * y)))
	for i in v.size():
		var hit := 0.0
		var sum := 0.0
		for d in dirs:
			var w := d.dot(n[i])
			if w <= 0.05: continue
			sum += w
			var from := v[i] + n[i] * 0.0025
			if d.y < 0.0 and from.y > ground_y and (from.y - ground_y) / -d.y < reach:
				hit += w * 0.8
				continue
			var r := tm.intersect_ray(from, d)
			if not r.is_empty():
				hit += w * clampf(1.0 - from.distance_to(r.position) / reach, 0.0, 1.0) * 0.95
		col[i].a = clampf(1.0 - hit / maxf(sum, 0.001), 0.12, 1.0)


func commit(lods := true) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA8_UNORM)
	for i in v.size():
		st.set_normal(n[i]); st.set_uv(uv[i]); st.set_uv2(uv2[i]); st.set_color(col[i]); st.set_custom(0, cus[i])
		st.add_vertex(v[i])
	for i in idx: st.add_index(i)
	st.deindex()
	st.index()
	st.optimize_indices_for_cache()
	st.generate_tangents()
	var arr := st.commit_to_arrays()
	var fmt := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if lods:
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, null, "", fmt)
		im.generate_lods(60, 25, [])
		return im.get_mesh()
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, fmt)
	return m
