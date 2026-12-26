class_name WorldStructures
extends RefCounted
## Free-standing set pieces: Christmas tree, fountain, market stalls, bandstand, walls, barriers, light strings.

const M := preload("res://world/mesh_builder.gd")
const BULB := Color(1.0, 0.62, 0.26)

var ter: WorldTerrain
var props: Dictionary
var wb := WorldBuilding.new()
var rng := RandomNumberGenerator.new()


func _frame(m: WorldMeshBuilder, p: Vector2, y: float, yaw: float) -> void:
	m.frame(Vector3(p.x, y, p.y), Vector3(cos(yaw), 0, -sin(yaw)), Vector3(sin(yaw), 0, cos(yaw)))


func emit(s: Dictionary, m: WorldMeshBuilder, leaf: WorldMeshBuilder, g: WorldWindowBuilder) -> void:
	wb.m = m
	wb.g = g
	wb.props = props
	rng.seed = hash(s.get("p", s.get("a", Vector2.ZERO)))
	wb.rng.seed = rng.seed
	match s.kind:
		"xmas":
			var y := ter.height(s.p.x, s.p.y)
			var x := Transform3D(Basis(Vector3.UP, s.yaw), Vector3(s.p.x, y - 0.1, s.p.y))
			m.prop(props.xmas_wood, x)
			leaf.prop(props.xmas_leaf, x)
			# stand of rough planks with presents half buried around it
			for i in 9:
				var a := TAU * i / 9.0
				var q := Vector3(s.p.x + cos(a) * 1.25, y - 0.15, s.p.y + sin(a) * 1.25)
				var c: Color = [Color(0.45, 0.03, 0.03), Color(0.04, 0.22, 0.08), Color(0.55, 0.38, 0.08), Color(0.5, 0.52, 0.56)][i % 4]
				m.det = 0
				m.mat(M.FABRIC, c, 0.9)
				var sz := rng.randf_range(0.3, 0.55)
				var r := Vector3(cos(a * 2.0), 0, sin(a * 2.0))
				var f := Vector3(-r.z, 0, r.x)
				m.box(q, r, f, sz, sz * 0.8, sz, 47)
				m.det = 2
				m.mat(M.FABRIC, Color(0.8, 0.7, 0.4), 0.9)
				m.box(q, r, f, sz * 0.18, sz * 0.81, sz * 1.02, 47)
				m.det = 1
				m.frame(q + Vector3(0, sz * 0.8, 0), r, f)
				m.snow_ledge(-sz * 0.5, sz * 0.5, 0, -sz * 0.5, sz * 0.5, 0.09)
		"fountain": _fountain(s, m)
		"stall": _stall(s, m)
		"bandstand": _bandstand(s, m)
		"wall": _wall(s, m)
		"barrier": _barrier(s, m)
		"fire": _fire(s, m)


func _bulb(m: WorldMeshBuilder, p: Vector3, r := 0.032) -> void:
	var i := m.V.size()
	for v: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD, Vector3.DOWN * 1.3]:
		m.V.append(p + v * r)
		m.N.append(v)
		m.UV.append(Vector2.ZERO)
		m.C.append(m.col)
		m.K.append(m.k)
	var e := m.E[m.det]
	for t in [0, 2, 1, 0, 3, 2, 0, 4, 3, 0, 1, 4, 5, 1, 2, 5, 2, 3, 5, 3, 4, 5, 4, 1]:
		e.append(i + t)


func string_lights(s: Dictionary, m: WorldMeshBuilder) -> void:
	var a: Vector3 = s.a
	var b: Vector3 = s.b
	var ln := a.distance_to(b)
	var c := maxi(4, int(ln / 1.4))
	var at := func(t: float) -> Vector3: return a.lerp(b, t) - Vector3(0, float(s.sag) * 4.0 * t * (1.0 - t), 0)
	m.mat(M.METAL, Color(0.03, 0.03, 0.03), 0.0)
	m.det = 1
	for i in c:
		m.strut(at.call(float(i) / c), at.call(float(i + 1) / c), 0.009, 0.009, 3)
	m.mat(0, BULB, 0.0, 1.0, 1)
	var n := int(ln / 0.62)
	for i in range(1, n):
		m.det = 0 if i % 2 == 0 else 1
		_bulb(m, (at.call(float(i) / n) as Vector3) - Vector3(0, 0.045, 0), 0.04)


func _ring(m: WorldMeshBuilder, c: Vector3, r0: float, y0: float, r1: float, y1: float, sides: int, spin := 0.0) -> void:
	## conical band, outward facing
	for i in sides:
		var a0 := TAU * i / sides + spin
		var a1 := TAU * (i + 1) / sides + spin
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var up := Vector3.UP
		var a := c + d1 * r0 + up * y0
		var b := c + d0 * r0 + up * y0
		var e := c + d0 * r1 + up * y1
		var f := c + d1 * r1 + up * y1
		var nn := (d0 + d1).normalized() * (y1 - y0) + up * (r0 - r1)
		m.quad(a, b, e, f, nn.normalized(), 0, 0, a.distance_to(b) * m.sc, -Vector2(r1 - r0, y1 - y0).length() * m.sc)


## Surface of revolution with smooth normals (snow pillows, domes). prof: [r, y] from the outer rim inwards.
func _lathe(m: WorldMeshBuilder, c: Vector3, prof: Array, sides: int, wob := 0.0) -> void:
	var pts := PackedVector3Array()
	for r in range(prof.size() - 1, -1, -1):
		for i in sides + 1:
			var a := -TAU * i / sides
			var w := 1.0 + wob * sin(a * 3.0 + prof[r][0] * 2.0)
			pts.append(c + Vector3(cos(a) * prof[r][0], float(prof[r][1]) * w, sin(a) * prof[r][0]))
	m.grid(pts, sides + 1)


func _fountain(s: Dictionary, m: WorldMeshBuilder) -> void:
	var c := Vector3(s.p.x, WorldTerrain.base(s.p.x, s.p.y) + 0.2, s.p.y)
	m.det = 0
	m.mat(M.TRIM, Color(0.62, 0.60, 0.56), 1.0)
	_ring(m, c, 2.45, -0.4, 2.45, 0.12, 16)
	_ring(m, c, 2.45, 0.12, 2.30, 0.18, 16)
	_ring(m, c, 2.28, 0.18, 2.32, 0.55, 16)
	_ring(m, c, 2.44, 0.55, 2.44, 0.68, 16)
	_ring(m, c, 2.44, 0.68, 2.05, 0.68, 16)
	_ring(m, c, 2.05, 0.68, 2.05, 0.30, 16)     # inner side is hidden by the snow filling the bowl
	m.mat(M.SNOW)
	_lathe(m, c, [[2.50, 0.66], [2.50, 0.76], [2.38, 0.86], [2.20, 0.87], [2.02, 0.76], [1.85, 0.58], [1.2, 0.52], [0.7, 0.60], [0.5, 0.72]], 20, 0.04)
	m.mat(M.TRIM, Color(0.62, 0.60, 0.56), 1.0)
	_ring(m, c, 0.85, 0.3, 0.85, 0.75, 8)
	_ring(m, c, 0.85, 0.75, 0.70, 0.85, 8)
	_ring(m, c, 0.62, 0.85, 0.58, 1.85, 8)
	_ring(m, c, 0.58, 1.85, 0.86, 2.02, 8)
	_ring(m, c, 0.90, 2.02, 0.90, 2.16, 8)
	m.quad(c + Vector3(-0.64, 2.16, 0.64), c + Vector3(0.64, 2.16, 0.64), c + Vector3(0.64, 2.16, -0.64), c + Vector3(-0.64, 2.16, -0.64), Vector3.UP, 0, 0, 1, 1)
	m.det = 1
	m.mat(M.SNOW)
	_lathe(m, c, [[0.92, 2.15], [0.92, 2.22], [0.82, 2.28], [0.5, 2.29], [0.05, 2.30]], 12, 0.03)
	m.prop(props.statue, Transform3D(Basis(Vector3.UP, s.yaw), c + Vector3(0, 2.14, 0)))
	# frozen spouts and icicles under the lip
	m.det = 2
	m.mat(M.METAL, WorldBuilding.ICE, 0.0)
	for i in 34:
		var a := rng.randf() * TAU
		var d := Vector3(cos(a), 0, sin(a))
		var h := 0.08 + 0.55 * pow(rng.randf(), 1.6)
		m.strut(c + d * 0.86 + Vector3(0, 2.03 - h, 0), c + d * 0.86 + Vector3(0, 2.05, 0), 0.004, 0.018 + h * 0.03, 4, a)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		var d := Vector3(cos(a), 0, sin(a))
		m.strut(c + d * 1.15 + Vector3(0, 0.45, 0), c + d * 0.62 + Vector3(0, 1.55, 0), 0.09, 0.03, 5)


func _stall(s: Dictionary, m: WorldMeshBuilder) -> void:
	rng.seed = s.seed
	wb.rng.seed = s.seed
	var y := ter.height(s.p.x, s.p.y) - 0.10
	_frame(m, s.p, y, s.yaw)
	var w := 1.45
	var d := 0.85
	var wood := Color(1.0, 0.86, 0.72)
	m.det = 0
	m.mat(M.PLANKS, wood, 0.7)
	# posts, half-height sides, back, counter
	for px: float in [-w, w - 0.1]:
		m.fbox(px, px + 0.1, -0.3, 2.35, d - 0.1, d, 15)
		m.fbox(px, px + 0.1, -0.3, 2.35, -d, -d + 0.1, 15)
	m.fbox(-w, w, -0.3, 2.35, -d, -d + 0.05, 1 | 32)
	m.fbox(-w, -w + 0.05, -0.3, 2.35, -d, d * 0.2, 1 | 2 | 4)
	m.fbox(w - 0.05, w, -0.3, 2.35, -d, d * 0.2, 1 | 2 | 4)
	m.fbox(-w, w, -0.3, 0.92, d - 0.08, d - 0.02, 1 | 32 | 8)
	m.fbox(-w, -w + 0.05, -0.3, 0.92, d * 0.2, d, 1 | 2 | 4 | 8)
	m.fbox(w - 0.05, w, -0.3, 0.92, d * 0.2, d, 1 | 2 | 4 | 8)
	m.mat(M.PLANKS, wood * 1.3, 0.35)
	m.fbox(-w - 0.08, w + 0.08, 0.92, 0.98, d - 0.55, d + 0.18, 31)
	# roof
	var e := 2.32
	var ridge := 3.05
	var f := func(x: float, yy: float, z: float) -> Vector3: return m.o + m.r * x + m.n * z + Vector3(0, yy, 0)
	var ov := 0.22
	var a0: Vector3 = f.call(-w - ov, e - 0.12, d + 0.42)
	var a1: Vector3 = f.call(w + ov, e - 0.12, d + 0.42)
	var r0: Vector3 = f.call(-w - ov, ridge, 0)
	var r1: Vector3 = f.call(w + ov, ridge, 0)
	var b0: Vector3 = f.call(-w - ov, e - 0.12, -d - 0.42)
	var b1: Vector3 = f.call(w + ov, e - 0.12, -d - 0.42)
	var nf := (r0 - a0).cross(a1 - a0).normalized() * -1.0
	nf = nf if nf.y > 0 else -nf
	var nb := (r1 - b1).cross(b0 - b1).normalized()
	nb = nb if nb.y > 0 else -nb
	m.mat(M.PLANKS, wood * 0.8, 0.9)
	m.mquad(a0, a1, r1, r0, nf)
	m.mquad(b1, b0, r0, r1, nb)
	m.mat(M.PLANKS, wood, 0.0)
	m.mquad(r0, r1, a1, a0, -nf)
	m.mquad(r1, r0, b0, b1, -nb)
	m.det = 1
	for q: float in [-w, w - 0.05]:
		var g0: Vector3 = f.call(q, e, d)
		var g1: Vector3 = f.call(q, e, -d)
		var g2: Vector3 = f.call(q, ridge - 0.05, 0)
		m.tri(g1, g0, g2, -m.r, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, -0.5))
		m.tri(g0, g1, g2, m.r, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, -0.5))
	var fr := [m.o, m.r, m.n]
	wb._blanket(a0, a1, r1, r0, nf, false)
	wb._blanket(b1, b0, r0, r1, nb, false)
	m.frame(fr[0], fr[1], fr[2])
	# valance + sign
	m.det = 1
	var cloth: Color = [Color(0.36, 0.04, 0.04), Color(0.05, 0.18, 0.09), Color(0.36, 0.22, 0.05), Color(0.07, 0.10, 0.22)][s.hue]
	for i in 10:
		m.mat(M.FABRIC, cloth if i % 2 == 0 else Color(0.75, 0.70, 0.62), 0.2)
		var x0 := -w - ov + (2.0 * (w + ov)) * i / 10.0
		var x1 := x0 + 2.0 * (w + ov) / 10.0
		var q0: Vector3 = f.call(x0, e - 0.34, d + 0.41)
		var q1: Vector3 = f.call(x1, e - 0.34, d + 0.41)
		m.mquad(q0, q1, q1 + Vector3(0, 0.22, 0), q0 + Vector3(0, 0.22, 0), m.n)
		m.mquad(q1, q0, q0 + Vector3(0, 0.22, 0), q1 + Vector3(0, 0.22, 0), -m.n)
	# poster on the counter front
	m.mat(M.SIGNS, Color(1.2, 1.2, 1.2), 0.1)
	var pi := 1 + rng.randi() % 3
	var c: Vector3 = f.call(rng.randf_range(-0.7, 0.7), 0.15, d - 0.015)
	m.quad(c - m.r * 0.3, c + m.r * 0.3, c + m.r * 0.3 + Vector3(0, 0.62, 0), c - m.r * 0.3 + Vector3(0, 0.62, 0), m.n, pi * 0.25 + 0.002, 0.998, pi * 0.25 + 0.248, 0.752)
	# shelves and goods
	m.mat(M.PLANKS, wood * 1.2, 0.0)
	m.fbox(-w + 0.06, w - 0.06, 1.35, 1.39, -d + 0.05, -d + 0.32, 25)
	m.fbox(-w + 0.06, w - 0.06, 1.80, 1.84, -d + 0.05, -d + 0.32, 25)
	m.det = 2
	var pal := [Color(0.6, 0.06, 0.05), Color(0.75, 0.5, 0.14), Color(0.85, 0.8, 0.7), Color(0.08, 0.3, 0.14), Color(0.35, 0.17, 0.07), Color(0.12, 0.2, 0.42)]
	for row: Array in [[0.98, d - 0.38, 0.0], [1.39, -d + 0.2, 0.3], [1.84, -d + 0.2, 0.3]]:
		var x := -w + 0.2
		while x < w - 0.2:
			var cl: Color = pal[rng.randi() % 6]
			m.mat([M.FABRIC, M.WOOD, M.TRIM][rng.randi() % 3], cl, 0.0)
			var bs := rng.randf_range(0.08, 0.17)
			var p: Vector3 = f.call(x, row[0], row[1])
			if rng.randf() < 0.45:
				m.strut(p, p + Vector3(0, bs * 1.5, 0), bs * 0.5, bs * 0.42, 6)
				m.quad(p + m.r * bs * 0.3 + Vector3(0, bs * 1.5, 0) + m.n * bs * 0.3, p + m.r * bs * 0.3 + Vector3(0, bs * 1.5, 0) - m.n * bs * 0.3, p - m.r * bs * 0.3 + Vector3(0, bs * 1.5, 0) - m.n * bs * 0.3, p - m.r * bs * 0.3 + Vector3(0, bs * 1.5, 0) + m.n * bs * 0.3, Vector3.UP, 0, 0, 0.1, 0.1)
			else:
				m.box(p, m.r, m.n, bs, bs * rng.randf_range(0.7, 1.4), bs, 47)
			x += bs + rng.randf_range(0.03, 0.12)
	# bulbs along the eave, lantern inside
	m.det = 1
	m.mat(0, BULB, 0.0, 1.0, 1)
	for i in 13:
		_bulb(m, f.call(lerpf(-w - ov, w + ov, i / 12.0), e - 0.10 - 0.035 * (i % 2), d + 0.45), 0.034)
	m.det = 0
	m.mat(0, Color(1.0, 0.64, 0.30), 0.0, 0.85)
	m.box(f.call(0.0, 1.98, 0.12), m.r, m.n, 0.15, 0.2, 0.15, 63)


func _bandstand(s: Dictionary, m: WorldMeshBuilder) -> void:
	var y := ter.height(s.p.x, s.p.y) - 0.1
	var c := Vector3(s.p.x, y, s.p.y)
	var R := 2.55
	var iron := Color(0.10, 0.17, 0.14)
	var pt := func(i: float, r: float, h: float) -> Vector3:
		var a := TAU * i / 8.0 + float(s.yaw)
		return c + Vector3(cos(a) * r, h, sin(a) * r)
	m.det = 0
	for i in 8:
		m.mat(M.METAL, iron, 0.5)
		m.strut(pt.call(i, R, -0.3), pt.call(i, R, 0.5), 0.12, 0.10, 6)
		m.strut(pt.call(i, R, 0.5), pt.call(i, R, 2.95), 0.065, 0.055, 6)
		m.strut(pt.call(i, R, 2.95), pt.call(i + 1, R, 2.95), 0.09, 0.09, 4, PI * 0.25)
		m.det = 1
		# filigree brackets
		m.strut(pt.call(i, R, 2.45), pt.call(i + 0.16, R * 0.985, 2.88), 0.03, 0.03, 4)
		m.strut(pt.call(i, R, 2.45), pt.call(i - 0.16, R * 0.985, 2.88), 0.03, 0.03, 4)
		if i % 2 == 0:
			m.strut(pt.call(i, R, 0.98), pt.call(i + 1, R, 0.98), 0.045, 0.045, 5)
			m.strut(pt.call(i, R, 0.28), pt.call(i + 1, R, 0.28), 0.03, 0.03, 4)
			var a: Vector3 = pt.call(i, R, 1.02)
			var b: Vector3 = pt.call(i + 1, R, 1.02)
			var d := (b - a).normalized()
			m.frame(a, d if true else d, Vector3(d.z, 0, -d.x) * -1.0)
			m.snow_ledge(0.05, a.distance_to(b) - 0.05, 0, -0.06, 0.06, 0.10)
			m.det = 2
			m.mat(M.METAL, iron, 0.5)
			for k in 11:
				var t := (k + 0.5) / 11.0
				m.strut((pt.call(i, R, 0.28) as Vector3).lerp(pt.call(i + 1, R, 0.28), t), (pt.call(i, R, 0.97) as Vector3).lerp(pt.call(i + 1, R, 0.97), t), 0.011, 0.011, 3)
		m.det = 0
	# roof
	m.mat(M.METAL, iron * 1.2, 1.0)
	_ring(m, c, R + 0.42, 2.92, R + 0.42, 3.06, 8, s.yaw)
	_ring(m, c, R + 0.42, 3.06, 0.9, 4.0, 8, s.yaw)
	_ring(m, c, 0.55, 4.0, 0.55, 4.45, 8, s.yaw)
	_ring(m, c, 0.75, 4.45, 0.04, 5.1, 8, s.yaw)
	m.mat(M.PLANKS, Color(0.9, 0.8, 0.7), 0.0)
	for i in 8:
		var a: Vector3 = pt.call(i, R + 0.42, 2.92)
		var b: Vector3 = pt.call(i + 1, R + 0.42, 2.92)
		m.tri(a, b, c + Vector3(0, 3.5, 0), Vector3.DOWN, Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1.6))
	m.mat(M.SNOW)
	_lathe(m, c, [[R + 0.47, 3.02], [R + 0.50, 3.12], [R + 0.40, 3.27], [R, 3.40], [1.9, 3.76], [1.0, 4.16], [0.62, 4.30], [0.5, 4.3]], 24, 0.02)
	_lathe(m, c, [[0.80, 4.44], [0.80, 4.52], [0.66, 4.66], [0.3, 4.98], [0.02, 5.18]], 10, 0.02)
	m.mat(M.METAL, Color(0.6, 0.42, 0.14), 0.3)
	m.strut(c + Vector3(0, 5.1, 0), c + Vector3(0, 5.9, 0), 0.04, 0.01, 5)
	m.det = 1
	m.mat(0, BULB, 0.0, 1.0, 1)
	for i in 8:
		for k in 6:
			var t := k / 6.0
			_bulb(m, (pt.call(i, R + 0.44, 2.90) as Vector3).lerp(pt.call(i + 1, R + 0.44, 2.90), t) - Vector3(0, 0.10 * sin(t * PI), 0), 0.035)
	m.prop(props.lantern, Transform3D(Basis().scaled(Vector3.ONE * 1.6), c + Vector3(0, 2.45, 0)))
	m.mat(M.METAL, iron, 0.0)
	m.strut(c + Vector3(0, 2.95, 0), c + Vector3(0, 3.5, 0), 0.01, 0.01, 3)


func _wall(s: Dictionary, m: WorldMeshBuilder) -> void:
	var a: Vector2 = s.a
	var b: Vector2 = s.b
	var ln := a.distance_to(b)
	var d := (b - a) / ln
	var n := WorldLayout.perp(d)
	var y := WorldTerrain.base((a.x + b.x) * 0.5, (a.y + b.y) * 0.5) + 0.2
	m.frame(Vector3(a.x, y, a.y), Vector3(d.x, 0, d.y), Vector3(n.x, 0, n.y))
	m.det = 0
	m.mat(M.RUBBLE, Color(0.95, 0.93, 0.9), 1.0)
	m.fbox(0, ln, -0.6, s.h, -0.2, 0.2, 39)
	m.mat(M.TRIM, Color(0.6, 0.58, 0.54), 1.0)
	m.fbox(-0.05, ln + 0.05, s.h, s.h + 0.09, -0.26, 0.26, 63)
	var pts := PackedVector3Array()
	m.mat(M.SNOW)
	var c := maxi(3, int(ln / 0.8)) + 2
	for r: Array in [[-0.27, 0.0], [-0.29, 0.10], [-0.16, 0.22], [0.0, 0.26], [0.16, 0.22], [0.29, 0.10], [0.27, 0.0]]:
		for i in c:
			var f := clampf((i - 1.0) / (c - 3.0), 0.0, 1.0)
			var x := -0.06 + (ln + 0.12) * f
			var k := 0.1 if i == 0 or i == c - 1 else 1.0 + 0.2 * sin(x * 2.3 + a.x)
			pts.append(m.o + m.r * x + m.n * float(r[0]) * (0.92 if k < 0.5 else 1.0) + Vector3(0, s.h + 0.09 + float(r[1]) * k, 0))
	m.grid(pts, c)


func _barrier(s: Dictionary, m: WorldMeshBuilder) -> void:
	var y := WorldTerrain.base(s.p.x, s.p.y) + 1.5
	_frame(m, s.p, y, s.yaw)
	var w: float = s.w * 0.5
	var st := int(s.w / 0.5)
	m.det = 0
	for row: float in [0.55, 1.05]:
		for i in st:
			m.mat(M.WOOD, Color(0.55, 0.05, 0.04) if i % 2 == 0 else Color(0.85, 0.83, 0.8), 0.6)
			m.fbox(-w + s.w * i / st, -w + s.w * (i + 1) / st, row, row + 0.24, -0.03, 0.03, 57 if row > 1.0 else 33)
	m.mat(M.PLANKS, Color(0.8, 0.75, 0.7), 0.8)
	var x := -w + 0.2
	while x < w:
		m.fbox(x, x + 0.1, -1.5, 1.4, -0.13, -0.03, 47)
		x += 1.6
	m.det = 1
	m.snow_ledge(-w, w, 1.29, -0.05, 0.05, 0.12)


func _fire(s: Dictionary, m: WorldMeshBuilder) -> void:
	var c := Vector3(s.p.x, ter.height(s.p.x, s.p.y) - 0.1, s.p.y)
	m.det = 0
	m.mat(0, Color(1.0, 0.36, 0.08), 0.0, 0.95, 1)
	_ring(m, c, 0.24, 0.72, 0.02, 0.80, 7)
	for i in 6:
		var a := TAU * i / 6.0
		var p := c + Vector3(cos(a), 0, sin(a)) * 0.13
		m.col = Color(1.0, 0.45, 0.12)
		m.strut(p + Vector3(0, 0.74, 0), p + Vector3(rng.randf_range(-0.06, 0.06), 0.98 + rng.randf() * 0.18, rng.randf_range(-0.06, 0.06)), 0.055, 0.0, 4, a)
	m.col = Color(1.0, 0.62, 0.22)
	m.strut(c + Vector3(0, 0.74, 0), c + Vector3(0.02, 1.26, 0.01), 0.075, 0.0, 5)


func far_house(s: Dictionary, m: WorldMeshBuilder, g: WorldWindowBuilder) -> void:
	wb.props = props
	var c: Vector2 = s.p
	var r := Vector2(cos(s.yaw), sin(s.yaw))
	var f := Vector2(-r.y, r.x)
	var w: float = s.w * 0.5
	var d: float = s.dd * 0.5
	var fl := maxi(2, int(s.h / 3.2))
	var q: int = s.seed
	var b := {poly = PackedVector2Array([c - r * w + f * d, c + r * w + f * d, c + r * w - f * d, c - r * w - f * d]), kinds = ["alley", "alley", "alley", "alley"], seed = q,
		lift = 0.0, tower = false, far = true, style = "plaster", floors = fl, gf_h = 3.4, fl_h = 3.0, wall_h = s.h, paint = Color(0.5, 0.45, 0.38), trim = Color(0.6, 0.55, 0.5),
		wood = Color(0.2, 0.1, 0.1), clay = q % 2 == 0, roof = "gable", plan = {}, c = c}
	wb.emit(b, 0.0, m, g, props)


func far_tower(s: Dictionary, m: WorldMeshBuilder) -> void:
	var c := Vector3(s.p.x, 0, s.p.y)
	var h: float = s.h
	m.det = 0
	m.mat(M.ASHLAR, Color(0.5, 0.48, 0.45), 0.8)
	_ring(m, c, 5.0, 0, 5.0, h * 0.62, 4, 0.6)
	m.mat(M.ROOF_SLATE, Color(0.5, 0.55, 0.55), 1.0)
	if s.seed % 2 == 0:
		_ring(m, c, 5.4, h * 0.62, 0.1, h, 4, 0.6)
	else:      # onion dome
		var pr := [[3.6, 0.62], [4.4, 0.68], [4.3, 0.74], [2.6, 0.82], [0.9, 0.88], [0.5, 0.93], [0.05, 1.05]]
		for i in pr.size() - 1:
			_ring(m, c, pr[i][0], pr[i][1] * h, pr[i + 1][0], pr[i + 1][1] * h, 10)
