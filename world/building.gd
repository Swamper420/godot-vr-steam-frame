class_name WorldBuilding
extends RefCounted
## Turns a building plan (city_layout.gd) into real facade depth: reveals, sills, surrounds, shutters, shopfronts,
## doors, timber frames, cornices, balconies, pitched roofs with dormers, chimneys, snow blankets and icicles.

const M := preload("res://world/mesh_builder.gd")
const WHITE := Color.WHITE
const IRON := Color(0.035, 0.037, 0.04)
const ICE := Color(0.62, 0.74, 0.86)

var m: WorldMeshBuilder
var g: WorldWindowBuilder
var props: Dictionary
var rng := RandomNumberGenerator.new()
var b: Dictionary
var y0 := 0.0                 # street level at the building
var windows: Array = []       # [origin, right, normal, w, h] for surface_at


func emit(b_: Dictionary, base: float, mesh: WorldMeshBuilder, glass: WorldWindowBuilder, lib: Dictionary) -> void:
	b = b_
	m = mesh
	g = glass
	props = lib
	y0 = base
	windows = []
	rng.seed = b.seed
	if b.tower:
		_tower()
		return
	for e in 4:
		_edge(e)
	_roof()
	b.windows = windows


func _wall_mat(kind: String) -> void:
	if kind == "party" or b.far:
		m.mat(M.PLASTER_ROUGH, (b.paint as Color).lerp(Color(0.45, 0.43, 0.4), 0.5), 0.8)
		return
	match b.style:
		"brick":
			var l: int = [M.BRICK, M.BRICK_OLD, M.BRICK_PALE, M.BRICK_DARK][int(b.seed) % 4]
			m.mat(l, Color(0.92, 0.9, 0.88), 0.9)
		"stone":
			m.mat(M.SANDSTONE if int(b.seed) % 2 == 0 else M.ASHLAR, Color(0.80, 0.74, 0.64), 0.9)
		"timber":
			m.mat(M.PLASTER_WORN, Color(0.80, 0.74, 0.62), 0.9)
		_:
			m.mat(M.PLASTER_WORN if int(b.seed) % 3 else M.PLASTER, b.paint, 0.9)


func _edge(e: int) -> void:
	var p: PackedVector2Array = b.poly
	var a := p[e]
	var z := p[(e + 1) % 4]
	var ln := a.distance_to(z)
	if ln < 0.05:
		return
	var d := (z - a) / ln
	var nn := WorldLayout.perp(d)
	var kind: String = b.kinds[e]
	m.frame(Vector3(a.x, y0, a.y), Vector3(d.x, 0, d.y), Vector3(nn.x, 0, nn.y))
	m.det = 0
	_wall_mat(kind)
	var lift: float = b.lift
	var top: float = b.wall_h
	if kind == "party" or ln < 2.2:
		m.wall(0, ln, lift - 0.8 if lift == 0.0 else lift, top)
		return
	if b.far:
		_far_facade(ln, top)
		return
	if lift > 0.0:
		_soffit(p, lift)
		m.frame(Vector3(a.x, y0, a.y), Vector3(d.x, 0, d.y), Vector3(nn.x, 0, nn.y))
		_wall_mat(kind)
	_facade(e, kind, ln, top)


func _soffit(p: PackedVector2Array, lift: float) -> void:
	# underside of the house over a passage
	m.mat(M.PLANKS, Color(0.7, 0.65, 0.6), 0.0)
	m.quad(_p(p[3], lift), _p(p[2], lift), _p(p[1], lift), _p(p[0], lift), Vector3.DOWN, 0, 0, 2, 4)
	_wall_mat("street")


func _p(v: Vector2, y: float) -> Vector3:
	return Vector3(v.x, y0 + y, v.y)


func _far_facade(ln: float, top: float) -> void:
	m.wall(0, ln, -0.8, top)
	var bays := maxi(1, int(ln / 2.8))
	for f in b.floors:
		for i in bays:
			var x := ln * (i + 0.5) / bays
			var y: float = (0.9 if f == 0 else b.gf_h + b.fl_h * (f - 1) + 0.85)
			g.pane(m.o + m.r * (x - 0.5) + m.n * 0.02 + Vector3(0, y, 0), m.r, m.n, 1.0, 1.5, rng.randi() % 4096, 2, WorldWindowBuilder.light(rng.randf(), 0.5))


func _facade(e: int, kind: String, ln: float, top: float) -> void:
	var street := kind == "street"
	var plan: Array = b.plan.get(e, [])
	var bays := plan.size() if plan.size() > 0 else maxi(1, roundi(ln / 2.7))
	var bw := ln / bays
	var ww := clampf(bw * 0.42, 0.8, 1.2)
	var wh := clampf(b.fl_h - 1.35, 1.35, 1.75)
	var fancy: bool = street and b.style != "timber"
	var shutters: bool = street and b.style in ["plaster", "timber"] and int(b.seed) % 5 < 2 and bw > ww * 2.1
	var ground := int(b.lift == 0.0)
	# --- openings per floor
	var prev_top: float = -0.8 if ground else b.lift
	for f in range(1 - ground, b.floors):
		var fy: float = 0.0 if f == 0 else b.gf_h + b.fl_h * (f - 1)
		var sill := fy + (0.95 if f == 0 else 0.82)
		var h := wh + (0.15 if f == 0 else 0.0)
		if f == 0 and _has_big(plan):
			_ground(e, plan, bw, ln, prev_top)
			prev_top = b.gf_h
			_wall_mat(kind)
			continue
		m.det = 0
		_wall_mat(kind)
		m.wall(0, ln, prev_top, sill)
		var x := 0.0
		for i in bays:
			var cx := bw * (i + 0.5)
			var skip := not street and WorldLayout.hashf(b.seed, e * 16 + f, i) > 0.62
			if skip:
				continue
			_wall_mat(kind)
			m.det = 0
			m.wall(x, cx - ww * 0.5, sill, sill + h)
			x = cx + ww * 0.5
			_window(cx - ww * 0.5, cx + ww * 0.5, sill, sill + h, f, fancy, shutters and f > 0, street)
		_wall_mat(kind)
		m.det = 0
		m.wall(x, ln, sill, sill + h)
		prev_top = sill + h
	_wall_mat(kind)
	m.det = 0
	m.wall(0, ln, prev_top, top)
	if not street:
		if rng.randf() < 0.6:
			_downpipe(0.25 if rng.randf() < 0.5 else ln - 0.25, top)
		return
	# --- dressings
	m.det = 1
	if b.style == "timber":
		_timber(ln, bays, bw, top)
	else:
		if ground:
			m.mat(M.TRIM, b.trim, 1.0)
			m.fbox(0, ln, b.gf_h - 0.10, b.gf_h + 0.08, 0, 0.09)
			m.det = 2
			m.snow_ledge(0, ln, b.gf_h + 0.08, 0, 0.09, 0.07, false)
			m.det = 1
		if b.style != "plaster" or int(b.seed) % 3 == 0:
			m.det = 2
			m.mat(M.TRIM, b.trim, 1.0)
			var y := 0.2
			var i := 0
			while y < top - 0.7 and ground:
				var q := 0.42 if i % 2 == 0 else 0.26
				m.fbox(0, q, y, y + 0.36, 0, 0.035, 1 | 4 | 8)
				m.fbox(ln - q, ln, y, y + 0.36, 0, 0.035, 1 | 2 | 8)
				y += 0.40
				i += 1
			m.det = 1
	if ground and not _has_big(plan):
		m.mat(M.ASHLAR, Color(0.75, 0.72, 0.68), 1.0)
		m.fbox(0, ln, -0.8, 0.52, 0, 0.06, 9)
	# cornice
	if b.roof != "front":
		m.mat(M.TRIM if b.style != "timber" else M.PLANKS, b.trim if b.style != "timber" else Color(0.5, 0.42, 0.36), 1.0)
		m.fbox(-0.02, ln + 0.02, top - 0.34, top - 0.16, 0, 0.13, 1 | 16 | 2 | 4)
		m.fbox(-0.02, ln + 0.02, top - 0.16, top + 0.02, 0, 0.26, 1 | 16 | 2 | 4)
	_downpipe(0.16 if rng.randf() < 0.5 else ln - 0.16, top)
	if fancy and b.floors > 2 and bays > 1 and ground and rng.randf() < 0.42:
		_balcony(bw * (rng.randi() % bays + 0.5), b.gf_h)
	_icicles(0.1, ln - 0.1, top - 0.16 if b.roof != "front" else b.gf_h - 0.1, 0.24 if b.roof != "front" else 0.07, int(ln * 1.3))


static func _has_big(plan: Array) -> bool:
	for p in plan:
		if p != "win":
			return true
	return false


func _window(x0: float, x1: float, a: float, z: float, f: int, fancy: bool, shutters: bool, street: bool) -> void:
	var dp := 0.17
	var w := x1 - x0
	var o := m.o
	var r := m.r
	var n := m.n
	var up0 := Vector3(0, a, 0)
	var up1 := Vector3(0, z, 0)
	var p0 := o + r * x0
	var p1 := o + r * x1
	var i0 := p0 - n * dp
	var i1 := p1 - n * dp
	# reveals, darkened towards the glass
	m.det = 0
	var keep := m.col
	m.col = Color(keep.r * 0.85, keep.g * 0.85, keep.b * 0.85, 0.72)
	var hh := (z - a) * m.sc
	var dd := dp * m.sc
	m.quad(p0 + up0, i0 + up0, i0 + up1, p0 + up1, r, 0, 0, dd, -hh)
	m.quad(i1 + up0, p1 + up0, p1 + up1, i1 + up1, -r, 0, 0, dd, -hh)
	m.quad(i0 + up1, i1 + up1, p1 + up1, p0 + up1, Vector3.DOWN, 0, 0, w * m.sc, dd)
	m.quad(p0 + up0, p1 + up0, i1 + up0, i0 + up0, Vector3.UP, 0, 0, w * m.sc, dd)
	m.col = keep
	var seed_: int = (b.seed % 61) * 64 + rng.randi() % 64
	var lit := WorldWindowBuilder.light(rng.randf(), 0.56 if street else 0.4)
	g.pane(i0 + up0, r, n, w, z - a, seed_, 0, lit)
	windows.append([i0 + up0, r, n, w, z - a])
	# modelled casement in front of the painted one
	m.det = 2
	var paint := Color(0.70, 0.68, 0.63) if WorldLayout.hashf(b.seed % 61, 0, 0) < 2.0 else WHITE
	m.mat(M.WOOD, paint, 0.35)
	var q0 := -dp
	var q1 := -dp + 0.045
	var cx := (x0 + x1) * 0.5
	m.fbox(x0, x0 + 0.055, a, z, q0, q1, 1 | 4)
	m.fbox(x1 - 0.055, x1, a, z, q0, q1, 1 | 2)
	m.fbox(x0, x1, a, a + 0.06, q0, q1, 1 | 8)
	m.fbox(cx - 0.035, cx + 0.035, a, z, q0, q1 + 0.01, 7)
	if z - a > 1.3:
		var ty := a + (z - a) * 0.70
		m.fbox(x0, x1, ty - 0.028, ty + 0.028, q0, q1 + 0.005, 25)
	# sill with its own little drift
	m.det = 1
	m.mat(M.TRIM, b.trim, 1.0)
	m.fbox(x0 - 0.08, x1 + 0.08, a - 0.10, a, -0.02, 0.12, 31)
	m.snow_ledge(x0 - 0.07, x1 + 0.07, a, -dp + 0.05, 0.12, 0.085 + 0.05 * rng.randf())
	if fancy:
		m.mat(M.TRIM, b.trim, 1.0)
		if b.style == "brick":
			m.fbox(x0 - 0.12, x1 + 0.12, z, z + 0.2, 0, 0.04, 31)
		else:
			m.fbox(x0 - 0.13, x0, a, z, 0, 0.045, 7)
			m.fbox(x1, x1 + 0.13, a, z, 0, 0.045, 7)
			m.fbox(x0 - 0.13, x1 + 0.13, z, z + 0.15, 0, 0.055, 31)
			if f == 1 and int(b.seed) % 2 == 0:
				m.fbox(x0 - 0.2, x1 + 0.2, z + 0.21, z + 0.29, 0, 0.17, 31)
				m.snow_ledge(x0 - 0.2, x1 + 0.2, z + 0.29, 0, 0.17, 0.09)
	if shutters:
		var sw := w * 0.5 + 0.02
		m.mat(M.SHUTTER, (b.wood as Color) * 2.0, 0.8)
		m.fbox(x0 - 0.05 - sw, x0 - 0.05, a, z, 0.0, 0.05, 15)
		m.fbox(x1 + 0.05, x1 + 0.05 + sw, a, z, 0.0, 0.05, 15)
	if street and rng.randf() < 0.22:
		_icicles(x0, x1, a - 0.1, 0.1, 5, 0.22)


func _ground(e: int, plan: Array, bw: float, ln: float, from: float) -> void:
	var gh: float = b.gf_h
	var shop := "shop" in plan
	var wall_layer := M.TRIM if shop or b.style == "plaster" else -1
	var tint: Color = b.trim if not shop else (b.trim as Color) * 0.9
	var base_mat := func() -> void:
		if wall_layer >= 0:
			m.mat(wall_layer, tint, 0.9)
		else:
			_wall_mat("street")
	var x := 0.0
	var i := -1
	for k: String in plan:
		i += 1
		var cx := bw * (i + 0.5)
		var w := 0.0
		var a := 0.0
		var z := 0.0
		match k:
			"shop": w = bw - 0.42; a = 0.5; z = 2.72
			"door": w = 1.08; a = 0.12; z = 2.72
			"gate": w = 1.96; a = -0.8; z = 2.90
			_: w = clampf(bw * 0.42, 0.8, 1.2); a = 0.95; z = 2.55
		var x0 := cx - w * 0.5
		var x1 := cx + w * 0.5
		base_mat.call()
		m.det = 0
		m.wall(x, x0, from, gh)
		m.wall(x0, x1, from, a)
		m.wall(x0, x1, z, gh)
		x = x1
		match k:
			"win":
				_window(x0, x1, a, z, 0, b.style != "timber", false, true)
			"shop":
				_shopfront(x0, x1, a, z)
			"door":
				_door(x0, x1, a, z)
			"gate":
				_reveal(x0, x1, 0.0, z, 0.22)
				m.prop(props.gate, Transform3D(Basis(m.r, Vector3.UP, m.n), m.o + m.r * (cx + 0.045) - m.n * 0.16 + Vector3(0, 0.02, 0)))
				m.det = 1
				m.mat(M.ASHLAR, Color(0.8, 0.76, 0.7), 1.0)
				m.fbox(x0 - 0.24, x0, -0.8, z, 0, 0.08, 7)
				m.fbox(x1, x1 + 0.24, -0.8, z, 0, 0.08, 7)
				m.fbox(x0 - 0.34, x1 + 0.34, z, z + 0.3, 0, 0.14, 31)
				m.snow_ledge(x0 - 0.34, x1 + 0.34, z + 0.3, 0, 0.14, 0.13)
	base_mat.call()
	m.det = 0
	m.wall(x, ln, from, gh)
	if shop:
		_fascia(plan, bw, ln)


func _reveal(x0: float, x1: float, a: float, z: float, dp: float) -> void:
	var up0 := Vector3(0, a, 0)
	var up1 := Vector3(0, z, 0)
	var p0 := m.o + m.r * x0
	var p1 := m.o + m.r * x1
	var i0 := p0 - m.n * dp
	var i1 := p1 - m.n * dp
	m.det = 0
	var keep := m.col
	m.col = Color(keep.r, keep.g, keep.b, 0.7)
	m.mquad(p0 + up0, i0 + up0, i0 + up1, p0 + up1, m.r)
	m.mquad(i1 + up0, p1 + up0, p1 + up1, i1 + up1, -m.r)
	m.mquad(i0 + up1, i1 + up1, p1 + up1, p0 + up1, Vector3.DOWN)
	m.mquad(p0 + up0, p1 + up0, i1 + up0, i0 + up0, Vector3.UP)
	m.col = keep


func _door(x0: float, x1: float, a: float, z: float) -> void:
	_reveal(x0, x1, a, z, 0.26)
	var q := -0.26
	var dt := a + 2.08
	# leaf, panels, fanlight
	m.det = 0
	m.mat(M.WOOD, b.wood, 0.2)
	m.wall(x0, x1, a, dt, q)
	g.pane(m.o + m.r * (x0 + 0.06) + m.n * (q + 0.01) + Vector3(0, dt + 0.06, 0), m.r, m.n, x1 - x0 - 0.12, z - dt - 0.1, 7 + (b.seed % 61) * 64, 0, WorldWindowBuilder.light(0.2, 0.5))
	m.det = 1
	m.fbox(x0, x1, dt, dt + 0.06, q, q + 0.07, 25)
	m.fbox(x0, x1, z - 0.05, z, q, q + 0.05, 17)
	m.det = 2
	m.col = Color((b.wood as Color).r * 1.25, (b.wood as Color).g * 1.25, (b.wood as Color).b * 1.25, 1)
	var w := x1 - x0
	for s in 2:
		var u := x0 + w * (0.09 + 0.46 * s)
		m.fbox(u, u + w * 0.36, a + 0.18, a + 0.78, q, q + 0.025)
		m.fbox(u, u + w * 0.36, a + 0.98, a + 1.92, q, q + 0.025)
	m.mat(M.METAL, Color(0.45, 0.33, 0.14), 0.0)
	m.fbox(x1 - 0.13, x1 - 0.09, a + 0.86, a + 1.06, q, q + 0.07)
	# stone surround and step
	m.det = 1
	m.mat(M.TRIM, b.trim, 1.0)
	m.fbox(x0 - 0.17, x0, -0.4, z, 0, 0.07, 7)
	m.fbox(x1, x1 + 0.17, -0.4, z, 0, 0.07, 7)
	m.fbox(x0 - 0.25, x1 + 0.25, z, z + 0.18, 0, 0.12, 31)
	m.fbox(x0 - 0.32, x1 + 0.32, z + 0.18, z + 0.27, 0, 0.24, 31)
	m.snow_ledge(x0 - 0.32, x1 + 0.32, z + 0.27, 0, 0.24, 0.14)
	m.mat(M.ASHLAR, Color(0.75, 0.73, 0.7), 1.0)
	m.fbox(x0 - 0.15, x1 + 0.15, -0.5, a, -0.05, 0.34, 15)


func _shopfront(x0: float, x1: float, a: float, z: float) -> void:
	m.mat(M.WOOD, b.wood, 0.3)
	_reveal(x0, x1, a, z, 0.14)
	var p := m.o + m.r * x0 - m.n * 0.14 + Vector3(0, a, 0)
	var c := Color(1.0, 0.80, 0.56, 1.15)
	g.pane(p, m.r, m.n, x1 - x0, z - a, int(b.seed) % 4096, 1, c)
	windows.append([p, m.r, m.n, x1 - x0, z - a])
	m.det = 1
	# stall riser, pilasters, sill
	m.fbox(x0 - 0.02, x1 + 0.02, -0.6, a - 0.05, 0, 0.05, 15)
	m.fbox(x0 - 0.19, x0 - 0.01, -0.6, z + 0.1, 0, 0.10, 7)
	m.fbox(x1 + 0.01, x1 + 0.19, -0.6, z + 0.1, 0, 0.10, 7)
	m.fbox(x0 - 0.05, x1 + 0.05, a - 0.07, a, -0.02, 0.11, 25)
	m.snow_ledge(x0, x1, a, -0.12, 0.11, 0.07)
	m.det = 2
	m.mat(M.WOOD, b.wood, 0.3)
	var n := maxi(1, roundi((x1 - x0) / 1.25))
	for i in n + 1:
		var x := clampf(x0 + (x1 - x0) * i / n, x0 + 0.03, x1 - 0.03)
		m.fbox(x - 0.03, x + 0.03, a, z, -0.14, -0.08, 7)
	var ty := a + (z - a) * 0.80
	m.fbox(x0, x1, ty - 0.022, ty + 0.022, -0.14, -0.085, 25)


func _fascia(plan: Array, bw: float, ln: float) -> void:
	var y := 2.80
	m.det = 1
	m.mat(M.WOOD, b.wood, 0.5)
	m.fbox(0.08, ln - 0.08, y, y + 0.44, 0, 0.12, 23)
	m.fbox(0.02, ln - 0.02, y + 0.44, y + 0.52, 0, 0.24, 31)
	m.snow_ledge(0.02, ln - 0.02, y + 0.52, 0, 0.24, 0.15)
	var w := minf(ln - 0.5, 4.2)
	var s: int = b.sign
	m.mat(M.SIGNS, Color(1.15, 1.15, 1.15), 0.12)
	var c := m.o + m.r * (ln * 0.5) + m.n * 0.13
	m.quad(c - m.r * w * 0.5 + Vector3(0, y + 0.02, 0), c + m.r * w * 0.5 + Vector3(0, y + 0.02, 0), c + m.r * w * 0.5 + Vector3(0, y + 0.42, 0), c - m.r * w * 0.5 + Vector3(0, y + 0.42, 0),
		m.n, 0.0, (s * 96 + 95) / 1024.0, 1.0, (s * 96 + 1) / 1024.0)
	if rng.randf() < 0.45:
		# canvas awnings carrying a slab of snow
		var tint: Color = [Color(0.32, 0.05, 0.05), Color(0.06, 0.16, 0.10), Color(0.08, 0.10, 0.2)][rng.randi() % 3]
		var i := -1
		for k: String in plan:
			i += 1
			if k != "shop":
				continue
			var x0 := bw * i + 0.15
			var x1 := bw * (i + 1) - 0.15
			var t0 := m.o + m.r * x0 + m.n * 0.12 + Vector3(0, y - 0.04, 0)
			var t1 := m.o + m.r * x1 + m.n * 0.12 + Vector3(0, y - 0.04, 0)
			var dn := m.n * 0.95 - Vector3(0, 0.42, 0)
			var nn := (m.n * 0.42 + Vector3(0, 0.95, 0)).normalized()
			var st := 6
			for q in st:
				m.mat(M.FABRIC, tint if q % 2 == 0 else Color(0.72, 0.68, 0.60), 0.6)
				var a0 := t0.lerp(t1, float(q) / st)
				var a1 := t0.lerp(t1, float(q + 1) / st)
				m.mquad(a0 + dn, a1 + dn, a1, a0, nn)
				m.mquad(a0, a1, a1 + dn, a0 + dn, -nn)
				m.mquad(a0 + dn - Vector3(0, 0.2, 0), a1 + dn - Vector3(0, 0.2, 0), a1 + dn, a0 + dn, m.n)
			var g_ := PackedVector3Array()
			m.mat(M.SNOW)
			for v: Array in [[0.0, 0.10], [0.45, 0.13], [0.85, 0.11], [0.97, 0.06], [1.0, 0.0]]:
				for q in 5:
					var f := q / 4.0
					var ed := 0.15 if q == 0 or q == 4 else 1.0
					g_.append(t0.lerp(t1, 0.02 + 0.96 * f) + dn * float(v[0]) + nn * (float(v[1]) * ed + 0.005))
			m.grid(g_, 5)


func _timber(ln: float, bays: int, bw: float, top: float) -> void:
	m.mat(M.PLANKS, Color(0.42, 0.33, 0.27), 0.5)
	var t := 0.09
	var z := 0.035
	var rows: Array = []
	for f in range(1, b.floors):
		rows.append(b.gf_h + b.fl_h * (f - 1))
	rows.append(top - 0.36)
	for y: float in rows:
		m.fbox(0, ln, y - t, y + t, 0, z + 0.02, 25)
	for f in range(1, b.floors):
		var fy: float = rows[f - 1]
		var y1: float = rows[f]
		var sill := fy + 0.82
		m.fbox(0, ln, sill - 0.20, sill - 0.09, 0, z, 25)
		for i in bays + 1:
			var x := clampf(bw * i, t, ln - t)
			m.fbox(x - t, x + t, fy + t, y1 - t, 0, z, 7)
		# braces
		m.det = 2
		for i in bays:
			if (i + f) % 2 == 0 or i == 0 or i == bays - 1:
				var s := 1.0 if (i + f) % 2 == 0 else -1.0
				var xa := bw * i + (t if s > 0 else bw - t)
				var xb := xa + s * minf(bw * 0.24, 0.6)
				_brace(Vector2(xa, fy + t), Vector2(xb, sill - 0.2), 0.07, z * 0.8)
				_brace(Vector2(xb, y1 - t), Vector2(xa, y1 - 0.95), 0.07, z * 0.8)
		m.det = 1


func _brace(a: Vector2, z: Vector2, t: float, out: float) -> void:
	var d := (z - a).normalized()
	var q := Vector2(-d.y, d.x) * t
	var f := func(v: Vector2) -> Vector3: return m.o + m.r * v.x + m.n * out + Vector3(0, v.y, 0)
	if d.x > 0.0 or true:
		var p := [a - q, a + q, z + q, z - q]
		var ar := (Vector2(p[1]) - Vector2(p[0])).cross(Vector2(p[2]) - Vector2(p[1]))
		if ar < 0.0:
			p.reverse()
		m.quad(f.call(p[0]), f.call(p[1]), f.call(p[2]), f.call(p[3]), m.n, 0, 0, 0.1, 0.6)


func _downpipe(x: float, top: float) -> void:
	m.det = 1
	m.mat(M.METAL, Color(0.16, 0.17, 0.17), 0.6)
	var p := m.o + m.r * x + m.n * 0.09
	var lo: float = -0.2 if b.lift == 0.0 else b.lift
	m.strut(p + Vector3(0, lo, 0), p + Vector3(0, top - 0.3, 0), 0.05, 0.05, 6)


func _balcony(x: float, y: float) -> void:
	var w := 0.95
	var dp := 0.85
	m.det = 1
	m.mat(M.TRIM, b.trim, 1.0)
	m.fbox(x - w - 0.05, x + w + 0.05, y - 0.02, y + 0.13, 0, dp + 0.05, 23)
	m.fbox(x - w + 0.1, x - w + 0.3, y - 0.40, y - 0.02, 0, dp * 0.6, 23)
	m.fbox(x + w - 0.3, x + w - 0.1, y - 0.40, y - 0.02, 0, dp * 0.6, 23)
	m.snow_ledge(x - w - 0.03, x + w + 0.03, y + 0.13, 0, dp + 0.05, 0.16, false)
	m.mat(M.METAL, IRON, 0.7)
	var h := y + 1.08
	m.fbox(x - w, x + w, h - 0.035, h, dp - 0.04, dp, 31)
	m.fbox(x - w, x - w + 0.035, h - 0.035, h, 0, dp, 31)
	m.fbox(x + w - 0.035, x + w, h - 0.035, h, 0, dp, 31)
	m.snow_ledge(x - w, x + w, h, dp - 0.05, dp + 0.01, 0.055)
	m.fbox(x - w, x + w, y + 0.24, y + 0.27, dp - 0.03, dp - 0.01, 9)
	m.det = 2
	var c := 15
	for i in c + 1:
		var u := x - w + 0.01 + (w * 2.0 - 0.03) * i / c
		m.fbox(u, u + 0.016, y + 0.13, h - 0.03, dp - 0.028, dp - 0.012, 7)
	for i in 6:
		var u := dp * (i + 0.5) / 6.0
		m.fbox(x - w + 0.01, x - w + 0.026, y + 0.13, h - 0.03, u, u + 0.016, 7)
		m.fbox(x + w - 0.026, x + w - 0.01, y + 0.13, h - 0.03, u, u + 0.016, 7)
	_icicles(x - w, x + w, y - 0.02, dp, 9, 0.3)


func _icicles(x0: float, x1: float, y: float, z: float, c: int, l := 0.5) -> void:
	if rng.randf() < 0.3:
		return
	m.det = 2
	m.mat(M.METAL, ICE, 0.0)
	var u := x0
	for i in c:
		u += (x1 - x0) / c * rng.randf_range(0.4, 1.6)
		if u > x1:
			break
		var h := l * pow(rng.randf(), 1.8) + 0.06
		var p := m.o + m.r * u + m.n * (z - 0.02) + Vector3(0, y + 0.01, 0)
		m.strut(p - Vector3(0, h, 0), p, 0.0025, 0.008 + h * 0.035, 3, u)
	m.det = 1


# --- roofs -----------------------------------------------------------------------------------------

func _roof() -> void:
	var p: PackedVector2Array = b.poly
	var e: float = b.wall_h
	var lay := M.ROOF_CLAY if b.clay else M.ROOF_SLATE
	var tint := Color(0.85, 0.8, 0.78) if b.clay else Color(0.8, 0.82, 0.88)
	var w02 := _gap(p, 0)
	var w13 := _gap(p, 1)
	var slope := PackedByteArray([1, 0, 1, 0])
	var half := w02 * 0.5
	var pitch := 0.92 + 0.22 * WorldLayout.hashf(b.seed, 5, 5)
	match b.roof:
		"front":
			slope = PackedByteArray([0, 1, 0, 1])
			half = w13 * 0.5
			pitch = 1.15
		"hip":
			for i in 4:
				slope[i] = 0 if b.kinds[i] == "party" else 1
			half = minf(w02 * (0.5 if slope[0] and slope[2] else 1.0), w13 * (0.5 if slope[1] and slope[3] else 1.0))
			pitch = 0.95
		"mansard":
			for i in 4:
				slope[i] = 0 if b.kinds[i] == "party" else 1
			half = minf(w02 * (0.5 if slope[0] and slope[2] else 1.0), w13 * (0.5 if slope[1] and slope[3] else 1.0))
	var rings: Array = []       # [insets, y]
	var ins := func(v: float) -> PackedFloat32Array:
		var o := PackedFloat32Array()
		for i in 4:
			o.append(v if slope[i] else 0.0)
		return o
	half = maxf(half - 0.03, 0.4)
	if b.roof == "mansard":
		var k := minf(1.0, half * 0.4)
		rings = [[ins.call(-0.30), e - 0.02], [ins.call(k), e + 2.35], [ins.call(minf(half, 4.5)), e + 2.35 + minf(half, 4.5) * 0.28]]
	else:
		var rise := minf(half * pitch, 5.2)
		pitch = rise / half
		rings = [[ins.call(-0.36), e - 0.36 * pitch * 0.55], [ins.call(half), e + rise]]
	var pts: Array = []
	for r: Array in rings:
		pts.append(WorldLayout.offset_poly(p, r[0]))
	b.roof_top = rings[-1][1]
	for i in 4:
		var j := (i + 1) % 4
		if slope[i]:
			for k in rings.size() - 1:
				var a := _p(pts[k][i], rings[k][1])
				var z := _p(pts[k][j], rings[k][1])
				var c := _p(pts[k + 1][j], rings[k + 1][1])
				var d := _p(pts[k + 1][i], rings[k + 1][1])
				var nn := (d - a).cross(z - a).normalized() * -1.0
				if nn.y < 0.0:
					nn = -nn
				m.det = 0
				m.mat(lay, tint, 1.0)
				var u0 := 0.0
				var ln := a.distance_to(z)
				var dir := (z - a) / maxf(ln, 0.01)
				var off := (d - a).dot(dir)
				var sl := ((d - a) - dir * off).length() * m.sc
				var i0 := m.V.size()
				m.quad(a, z, c, d, nn, 0, 0, ln * m.sc, -sl)
				m.UV[i0 + 3] = Vector2(off * m.sc, -sl)
				m.UV[i0 + 2] = Vector2((off + d.distance_to(c)) * m.sc, -sl)
				u0 += 0.0
				if not b.far:
					var steep := nn.y < 0.55
					if not steep:
						_blanket(a, z, c, d, nn, k == 0)
			if not b.far:
				# soffit and gutter
				m.det = 1
				m.mat(M.PLANKS, Color(0.6, 0.55, 0.5), 0.0)
				var ea := _p(pts[0][i], rings[0][1] - 0.02)
				var eb := _p(pts[0][j], rings[0][1] - 0.02)
				m.mquad(_p(p[i], e - 0.1), _p(p[j], e - 0.1), eb, ea, Vector3.DOWN)
				m.mat(M.METAL, Color(0.20, 0.21, 0.21), 0.9)
				var out := WorldLayout.perp((p[j] - p[i]).normalized())
				var oo := Vector3(out.x, 0, out.y) * 0.05
				m.strut(ea + oo - Vector3(0, 0.02, 0), eb + oo - Vector3(0, 0.02, 0), 0.065, 0.065, 5)
				if b.kinds[i] != "party" and rng.randf() < 0.7:
					var dd := (p[j] - p[i]).normalized()
					m.frame(ea, Vector3(dd.x, 0, dd.y), Vector3(out.x, 0, out.y))
					_icicles(0.2, ea.distance_to(eb) - 0.2, -0.06, 0.07, int(ea.distance_to(eb) * 1.6), 0.75)
		else:
			# gable wall
			var gk: String = b.kinds[i]
			m.det = 0
			_wall_mat(gk)
			var d := (p[j] - p[i]).normalized()
			var nn2 := WorldLayout.perp(d)
			var n3 := Vector3(nn2.x, 0, nn2.y)
			m.frame(_p(p[i], 0), Vector3(d.x, 0, d.y), n3)
			var lo_a := _p(p[i], e)
			var lo_b := _p(p[j], e)
			for k in range(1, rings.size()):
				var hi_a := _p(pts[k][i], rings[k][1])
				var hi_b := _p(pts[k][j], rings[k][1])
				var i0 := m.V.size()
				m.quad(lo_a, lo_b, hi_b, hi_a, n3, 0, 0, 1, 1)
				for q in 4:
					var rel := m.V[i0 + q] - m.o
					m.UV[i0 + q] = Vector2(rel.dot(m.r), -rel.y) * m.sc
				lo_a = hi_a
				lo_b = hi_b
			if not b.far and (gk == "street" or (b.roof == "front" and gk != "party")):
				_gable(p[i].distance_to(p[j]), e, rings[-1][1], half, gk == "street")
	# flat top
	var tp: PackedVector2Array = pts[-1]
	if _gap(tp, 0) > 0.3 and _gap(tp, 1) > 0.3:
		var y: float = rings[-1][1]
		m.det = 0
		m.mat(M.SNOW)
		m.quad(_p(tp[0], y + 0.12), _p(tp[1], y + 0.12), _p(tp[2], y + 0.12), _p(tp[3], y + 0.12), Vector3.UP, 0, 0, 3, 3)
	if b.far:
		return
	_chimneys(p, rings[-1][1], slope)
	if b.roof in ["gable", "mansard"] and slope[0] and p[0].distance_to(p[1]) > 5.0 and half > 2.2:
		_dormers(p, e, rings, pitch)


static func _gap(p: PackedVector2Array, i: int) -> float:
	var d := (p[i + 1] - p[i]).normalized()
	var n := WorldLayout.perp(d)
	return minf(absf((p[(i + 2) % 4] - p[i]).dot(n)), absf((p[(i + 3) % 4] - p[i]).dot(n)))


## Thick snow on a roof plane a-z (eave) to d-c (ridge) with a rounded, slightly overhanging lip.
func _blanket(a: Vector3, z: Vector3, c: Vector3, d: Vector3, nn: Vector3, eave: bool) -> void:
	var ln := a.distance_to(z)
	if ln < 0.6 or a.distance_to(d) < 0.6:
		return
	var cols := clampi(int(ln / 1.35), 3, 9) + 2
	var slid := eave and rng.randf() < 0.30
	var t := rng.randf_range(0.20, 0.32)
	m.det = 1
	m.mat(M.SNOW)
	var rows: Array = [[-0.015, -0.02], [-0.035, 0.45], [0.01, 0.95], [0.10, 1.12], [0.45, 1.0], [0.985, 1.0]]
	var pts := PackedVector3Array()
	var start := PackedFloat32Array()
	var ph := rng.randf() * 10.0
	for i in cols:
		start.append((0.16 + 0.13 * sin(i * 1.7 + ph) + rng.randf() * 0.10) if slid else 0.0)
	for r in range(rows.size() - 1, -1, -1):
		for i in cols:
			var f := clampf((i - 1.0) / (cols - 3.0), 0.0, 1.0)
			var endc := i == 0 or i == cols - 1
			var v: float = rows[r][0]
			v = start[i] + v * (1.0 - start[i])
			var p := a.lerp(z, f).lerp(d.lerp(c, f), v)
			var th: float = t * float(rows[r][1]) * (1.0 + 0.22 * sin(p.x * 1.3 + p.z * 1.1 + ph + v * 4.0))
			pts.append(p + nn * (0.0 if endc else th))
	m.grid(pts, cols, 0.5)


func _gable(ln: float, e: float, top: float, half: float, street: bool) -> void:
	var cx := ln * 0.5
	# attic window, set proud with its own surround
	var hh := top - e
	if hh > 2.4:
		var x0 := cx - 0.42
		var y := e + 0.55
		g.pane(m.o + m.r * x0 + m.n * 0.015 + Vector3(0, y, 0), m.r, m.n, 0.84, 1.15, rng.randi() % 4096, 0, WorldWindowBuilder.light(rng.randf(), 0.6))
		m.det = 1
		m.mat(M.TRIM, b.trim, 1.0)
		m.fbox(x0 - 0.12, x0, y, y + 1.15, 0, 0.09, 7)
		m.fbox(x0 + 0.84, x0 + 0.96, y, y + 1.15, 0, 0.09, 7)
		m.fbox(x0 - 0.12, x0 + 0.96, y + 1.15, y + 1.28, 0, 0.10, 31)
		m.fbox(x0 - 0.16, x0 + 1.0, y - 0.1, y, 0, 0.15, 31)
		m.snow_ledge(x0 - 0.16, x0 + 1.0, y, 0.02, 0.15, 0.1)
	if b.roof != "front" or not street:
		return
	m.det = 1
	if b.style == "brick" or b.style == "stone":
		# stepped parapet with a cap of snow on every step
		var st := 5
		for i in st * 2 + 1:
			var u0 := ln * i / (st * 2 + 1.0)
			var u1 := ln * (i + 1) / (st * 2 + 1.0)
			var k := 1.0 - absf(i - st) / (st + 0.5)
			var y1 := e + hh * k + 0.55
			var y2 := e + hh * maxf(k - 1.4 / (st + 0.5), 0.0) - 0.1
			_wall_mat("street")
			m.fbox(u0, u1, y2, y1, -0.28, 0.03, 1 | 2 | 4 | 32)
			m.mat(M.TRIM, b.trim, 1.0)
			m.fbox(u0 - 0.04, u1 + 0.04, y1, y1 + 0.08, -0.33, 0.09, 31)
			m.snow_ledge(u0 - 0.03, u1 + 0.03, y1 + 0.08, -0.32, 0.09, 0.16)
	else:
		m.mat(M.TRIM if b.style != "timber" else M.PLANKS, b.trim if b.style != "timber" else Color(0.42, 0.33, 0.27), 1.0)
		for s: float in [-1.0, 1.0]:
			var a := m.o + m.r * (cx + s * (half + 0.3)) + Vector3(0, e - 0.3, 0)
			var z := m.o + m.r * cx + Vector3(0, top + 0.02, 0)
			var o := m.n * 0.16
			var dn := Vector3(0, -0.26, 0)
			if s < 0:
				m.mquad(a + o + dn, z + o + dn, z + o, a + o, m.n)
			else:
				m.mquad(z + o + dn, a + o + dn, a + o, z + o, m.n)
			m.mquad(z + dn, z + o + dn, a + o + dn, a + dn, Vector3.DOWN)
		m.fbox(0, ln, e - 0.12, e + 0.06, 0, 0.12, 25)


func _chimneys(p: PackedVector2Array, y: float, slope: PackedByteArray) -> void:
	var c := 1 + int(rng.randf() < 0.45)
	for i in c:
		var s := 0.08 if i == 0 else 0.92
		var q := p[0].lerp(p[1], s).lerp(p[3].lerp(p[2], s), rng.randf_range(0.36, 0.64))
		if b.roof == "front":
			q = p[0].lerp(p[3], rng.randf_range(0.5, 0.8)).lerp(p[1].lerp(p[2], rng.randf_range(0.5, 0.8)), rng.randf_range(0.35, 0.65))
		var d := (p[1] - p[0]).normalized()
		var rr := Vector3(d.x, 0, d.y)
		var ff := Vector3(-d.y, 0, d.x)
		var h := rng.randf_range(0.7, 1.3)
		m.det = 0
		m.mat(M.BRICK_OLD, Color(0.8, 0.75, 0.72), 1.0)
		var o := _p(q, y - 2.2)
		m.box(o, rr, ff, 0.75, 2.2 + h, 0.55, 47)
		m.det = 1
		m.mat(M.TRIM, b.trim, 1.0)
		m.box(o + Vector3(0, 2.2 + h, 0), rr, ff, 0.9, 0.1, 0.7, 63)
		m.frame(o + Vector3(0, 2.3 + h, 0), rr, ff)
		m.snow_ledge(-0.44, 0.44, 0, -0.34, 0.34, 0.17)
		m.mat(M.ROOF_CLAY, Color(0.8, 0.6, 0.5), 0.6)
		for k: float in [-0.18, 0.18]:
			m.strut(o + rr * k + Vector3(0, 2.3 + h, 0), o + rr * k + Vector3(0, 2.75 + h, 0), 0.11, 0.09, 6)


func _dormers(p: PackedVector2Array, e: float, rings: Array, pitch: float) -> void:
	var ln := p[0].distance_to(p[1])
	var c := clampi(int(ln / 3.2), 1, 3)
	if rng.randf() < 0.25:
		return
	var d := (p[1] - p[0]).normalized()
	var nn := WorldLayout.perp(d)
	var mans: bool = b.roof == "mansard"
	var w := 0.62
	for i in c:
		var x := ln * (i + 0.5) / c
		m.frame(_p(p[0], e), Vector3(d.x, 0, d.y), Vector3(nn.x, 0, nn.y))
		var z := -0.15 if mans else -0.55
		var y := 0.45 if mans else 0.55 * pitch + 0.1
		var back := -1.6 if mans else -(0.55 + 1.6 / pitch)
		var h := 1.35
		m.det = 1
		m.mat(M.WOOD, b.trim, 0.6)
		m.fbox(x - w, x - w + 0.13, y - 0.4, y + h, z - 0.05, z, 1)
		m.fbox(x + w - 0.13, x + w, y - 0.4, y + h, z - 0.05, z, 1)
		m.fbox(x - w, x + w, y - 0.4, y + 0.12, z - 0.05, z, 1)
		m.fbox(x - w, x + w, y + h - 0.12, y + h, z - 0.05, z, 1)
		m.mat(M.ROOF_SLATE, Color(0.7, 0.72, 0.78), 0.9)
		m.fbox(x - w, x + w, y - 0.5, y + h, back, z, 6)
		g.pane(m.o + m.r * (x - w + 0.13) + m.n * (z - 0.05) + Vector3(0, y + 0.12, 0), m.r, m.n, w * 2.0 - 0.26, h - 0.24, rng.randi() % 4096, 0, WorldWindowBuilder.light(rng.randf(), 0.6))
		# little gabled roof
		var ov := 0.16
		var a0 := m.o + m.r * (x - w - ov) + m.n * (z + 0.18) + Vector3(0, y + h - 0.12, 0)
		var a1 := m.o + m.r * (x + w + ov) + m.n * (z + 0.18) + Vector3(0, y + h - 0.12, 0)
		var rf := m.o + m.r * x + m.n * (z + 0.18) + Vector3(0, y + h + 0.55, 0)
		var bk := m.n * (back - z - 0.5)
		m.mat(M.SNOW)
		var tk := Vector3(0, 0.16, 0)
		var nl := (rf - a0).cross(bk).normalized()
		nl = nl if nl.y > 0 else -nl
		var nr := (rf - a1).cross(bk).normalized()
		nr = nr if nr.y > 0 else -nr
		m.mquad(a0 + bk + tk, a0 + tk, rf + tk, rf + bk + tk, nl)
		m.mquad(a1 + tk, a1 + bk + tk, rf + bk + tk, rf + tk, nr)
		m.mquad(a0, a1, a1 + tk * 0.4, a0 + tk * 0.4, m.n)
		m.quad(a0 + tk * 0.1, rf, rf + tk, a0 + tk, m.n, 0, 0, 0.5, 0.1)
		m.quad(rf, a1 + tk * 0.1, a1 + tk, rf + tk, m.n, 0, 0, 0.5, 0.1)
		m.mquad(a0 + bk, a0, a0 + tk, a0 + bk + tk, -m.r)
		m.mquad(a1, a1 + bk, a1 + bk + tk, a1 + tk, m.r)
		m.mat(M.WOOD, b.trim, 0.3)
		m.tri(a0, a1, rf, m.n, Vector2.ZERO, Vector2(1, 0), Vector2(0.5, 1))
		m.snow_ledge(x - w - 0.05, x + w + 0.05, y - 0.02, z - 0.03, z + 0.14, 0.12)


# --- church tower ----------------------------------------------------------------------------------

func _tower() -> void:
	var p: PackedVector2Array = b.poly
	var top: float = b.wall_h
	var stone := Color(0.78, 0.72, 0.62)
	b.roof_top = 41.0
	for e in 4:
		var a := p[e]
		var z := p[(e + 1) % 4]
		var ln := a.distance_to(z)
		var d := (z - a) / ln
		var nn := WorldLayout.perp(d)
		m.frame(Vector3(a.x, y0, a.y), Vector3(d.x, 0, d.y), Vector3(nn.x, 0, nn.y))
		var cx := ln * 0.5
		m.det = 0
		m.mat(M.ASHLAR, stone, 1.0)
		if e == 0:
			m.wall(0, cx - 1.0, -0.8, 2.92)
			m.wall(cx + 1.0, ln, -0.8, 2.92)
			_reveal(cx - 1.0, cx + 1.0, 0, 2.92, 0.35)
			m.prop(props.gate, Transform3D(Basis(m.r, Vector3.UP, m.n), m.o + m.r * (cx + 0.045) - m.n * 0.28 + Vector3(0, 0.02, 0)))
			m.mat(M.ASHLAR, stone, 1.0)
			m.wall(0, ln, 2.92, 18.0)
		else:
			m.wall(0, ln, -0.8, 18.0)
		# belfry openings
		m.wall(0, cx - 1.7, 18.0, 21.6)
		m.wall(cx - 0.5, cx + 0.5, 18.0, 21.6)
		m.wall(cx + 1.7, ln, 18.0, 21.6)
		m.wall(0, ln, 21.6, top)
		for s: float in [-1.1, 1.1]:
			m.mat(M.ASHLAR, stone, 1.0)
			_reveal(cx + s - 0.6, cx + s + 0.6, 18.0, 21.6, 0.5)
			m.mat(M.PLANKS, Color(0.12, 0.1, 0.09), 0.3)
			m.wall(cx + s - 0.6, cx + s + 0.6, 18.0, 21.6, -0.5)
			m.det = 1
			for k in 7:
				m.fbox(cx + s - 0.6, cx + s + 0.6, 18.2 + k * 0.48, 18.27 + k * 0.48, -0.45, -0.1, 25)
			m.mat(M.TRIM, b.trim, 1.0)
			m.fbox(cx + s - 0.75, cx + s + 0.75, 17.8, 18.0, 0, 0.2, 31)
			m.snow_ledge(cx + s - 0.75, cx + s + 0.75, 18.0, -0.2, 0.2, 0.2)
			m.fbox(cx + s - 0.75, cx + s + 0.75, 21.6, 21.8, 0, 0.12, 31)
			m.det = 0
		m.mat(M.TRIM, b.trim, 1.0)
		for y: float in [0.6, 8.5, 17.0, top - 0.5]:
			m.fbox(-0.1, ln + 0.1, y, y + (0.28 if y < 20.0 else 0.5), 0, 0.22, 31)
			m.det = 1
			m.snow_ledge(-0.1, ln + 0.1, y + (0.28 if y < 20.0 else 0.5), 0, 0.22, 0.18, false)
			m.det = 0
			m.mat(M.TRIM, b.trim, 1.0)
		# corner buttresses
		m.mat(M.ASHLAR, stone * 0.95, 1.0)
		m.fbox(-0.35, 0.7, -0.8, 16.0, 0, 0.45, 15)
		m.fbox(ln - 0.7, ln + 0.35, -0.8, 16.0, 0, 0.45, 15)
		m.det = 1
		m.snow_ledge(-0.35, 0.7, 16.0, 0, 0.45, 0.3)
		m.snow_ledge(ln - 0.7, ln + 0.35, 16.0, 0, 0.45, 0.3)
		m.det = 0
		# clock
		var c := m.o + m.r * cx + m.n * 0.10 + Vector3(0, 14.3, 0)
		m.mat(M.SIGNS, Color(1.0, 0.9, 0.68), 0.0, 0.42)
		for k in 16:
			var a0 := TAU * k / 16.0
			var a1 := TAU * (k + 1) / 16.0
			var u0 := Vector2(sin(a0), cos(a0))
			var u1 := Vector2(sin(a1), cos(a1))
			var uv := func(v: Vector2) -> Vector2: return Vector2(128.0 + v.x * 121.0, 896.0 - v.y * 121.0) / 1024.0
			m.tri(c, c + (m.r * u1.x + Vector3(0, u1.y, 0)) * 1.35, c + (m.r * u0.x + Vector3(0, u0.y, 0)) * 1.35, m.n, uv.call(Vector2.ZERO), uv.call(u1), uv.call(u0))
		m.mat(M.TRIM, b.trim, 1.0)
		for k in 16:
			var a0 := TAU * k / 16.0
			var a1 := TAU * (k + 1) / 16.0
			var q0 := c + (m.r * sin(a0) + Vector3(0, cos(a0), 0)) * 1.35
			var q1 := c + (m.r * sin(a1) + Vector3(0, cos(a1), 0)) * 1.35
			m.strut(q0 + m.n * 0.03, q1 + m.n * 0.03, 0.1, 0.1, 4, PI * 0.25)
		if e == 0:
			m.fbox(cx - 1.35, cx - 1.0, -0.8, 3.0, 0, 0.25, 7)
			m.fbox(cx + 1.0, cx + 1.35, -0.8, 3.0, 0, 0.25, 7)
			m.fbox(cx - 1.6, cx + 1.6, 3.0, 3.4, 0, 0.4, 31)
			m.snow_ledge(cx - 1.6, cx + 1.6, 3.4, 0, 0.4, 0.25)
		for f in 2:
			var y := 5.0 + f * 5.2
			g.pane(m.o + m.r * (cx - 0.35) + m.n * 0.02 + Vector3(0, y, 0), m.r, m.n, 0.7, 2.0, 40 + f, 0, Color(1, 0.7, 0.4, 0.7))
			m.fbox(cx - 0.55, cx - 0.35, y, y + 2.0, 0, 0.1, 7)
			m.fbox(cx + 0.35, cx + 0.55, y, y + 2.0, 0, 0.1, 7)
			m.fbox(cx - 0.6, cx + 0.6, y + 2.0, y + 2.2, 0, 0.14, 31)
			m.snow_ledge(cx - 0.6, cx + 0.6, y, 0.02, 0.2, 0.12)
	# spire: square base flowing into an octagon
	var c2: Vector2 = b.c
	var r0 := minf(_gap(p, 0), _gap(p, 1)) * 0.5 + 0.35
	var prof := [[r0, top], [r0 * 0.72, top + 1.6], [r0 * 0.55, top + 3.6], [0.06, 41.0]]
	for k in 3:
		for s in 8:
			var q := func(ring: Array, i: int) -> Vector3:
				var an := TAU * (i + 0.5) / 8.0
				var v := Vector2(cos(an), sin(an))
				var rr: float = ring[0]
				if ring[1] == top:
					v = v / maxf(absf(v.x), absf(v.y))
				return Vector3(c2.x + v.x * rr, y0 + float(ring[1]), c2.y + v.y * rr)
			var a: Vector3 = q.call(prof[k], s + 1)
			var z: Vector3 = q.call(prof[k], s)
			var u: Vector3 = q.call(prof[k + 1], s)
			var w: Vector3 = q.call(prof[k + 1], s + 1)
			var nn := (z - a).cross(w - a).normalized()
			if nn.dot(a - Vector3(c2.x, a.y, c2.y)) < 0.0:
				nn = -nn
			m.mat(M.ROOF_SLATE, Color(0.55, 0.68, 0.62), 1.0)
			m.mquad(a, z, u, w, nn)
	m.mat(M.METAL, Color(0.7, 0.5, 0.16), 0.2)
	var tip := Vector3(c2.x, y0 + 40.9, c2.y)
	m.strut(tip, tip + Vector3(0, 2.0, 0), 0.05, 0.03, 4)
	m.strut(tip + Vector3(-0.45, 1.35, 0), tip + Vector3(0.45, 1.35, 0), 0.04, 0.04, 4)
	b.windows = windows
