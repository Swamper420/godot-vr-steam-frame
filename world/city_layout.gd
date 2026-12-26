class_name WorldLayout
extends RefCounted
## Pure data plan of the old town, derived only from (seed, size). No nodes, safe on a worker thread.
## 2D points are (x, z). Building polygons run so that each edge points to the right as seen from outside.

const M := preload("res://world/mesh_builder.gd")
const FACES := [[0, 0], [1, 0], [1, 1], [0, 1]]

var rng := RandomNumberGenerator.new()
var size := 1
var half := 55.0                     # play area half extent (boundary facade line)
var square_r := 19.5                 # clear half extent of the main square
var lines := PackedFloat32Array()
var nodes: Array = []                # [j][i] -> Vector2
var streets: Array[Dictionary] = []  # {a, b, hw, rh (0 = pedestrian), gaps_l, gaps_r, open_a, open_b}
var buildings: Array[Dictionary] = []
var far_buildings: Array[Dictionary] = []
var props: Array[Dictionary] = []    # {n, p: Vector2, yaw, s, dy, tint}
var wall_props: Array[Dictionary] = [] # {n, p: Vector3 (y above ground), yaw}
var structures: Array[Dictionary] = []  # {kind, p, yaw, ...}
var lamps: Array[Dictionary] = []    # {p: Vector2, h: height above ground, wall: bool}
var glows: Array[Dictionary] = []    # {p: Vector2, h, e, r}
var stamps: Array[Dictionary] = []   # snow heaps: {a, b, r, h, g}
var flats: Array[Dictionary] = []    # smooth fresh snow: {p, r, d}
var courts: Array[Dictionary] = []   # {poly, c, r}
var strings: Array[Dictionary] = []  # light strings {a: Vector3, b: Vector3, sag}
var exits: Array[Dictionary] = []
var park := {}
var yard := {}
var menu := Vector2.ZERO
var menu_yaw := 0.0
var street_pts: Array[Vector2] = []
var market: Array[Vector2] = []
var _occ := {}


static func perp(d: Vector2) -> Vector2:      # outward normal of an edge direction
	return Vector2(-d.y, d.x)


static func offset_poly(p: PackedVector2Array, d: PackedFloat32Array) -> PackedVector2Array:
	## moves every edge inwards by d[i] (negative = outwards) and intersects neighbours
	var c := p.size()
	var out := PackedVector2Array()
	for i in c:
		var h := (i + c - 1) % c
		var d0 := (p[i] - p[h]).normalized()
		var d1 := (p[(i + 1) % c] - p[i]).normalized()
		var a := p[h] - perp(d0) * d[h]
		var b := p[i] - perp(d1) * d[i]
		var cr := d0.cross(d1)
		if absf(cr) < 0.02:
			out.append(b)
		else:
			out.append(a + d0 * ((b - a).cross(d1) / cr))
	return out


static func hashf(a: int, b: int, c: int) -> float:
	var h := (a * 73856093) ^ (b * 19349663) ^ (c * 83492791)
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float((h ^ (h >> 16)) & 0xffff) / 65535.0


func build(seed_: int, size_: int) -> void:
	size = clampi(size_, 0, 2)
	rng.seed = hash([seed_, size, "old-town"])
	half = [35.0, 55.0, 80.0][size]
	_grid()
	_cells()
	_boundary()
	_street_details()
	_square()
	_park()
	if not yard.is_empty():
		_yard()
	_courts()
	_dress_streets()
	_skyline()
	for s in streets:
		if s.get("exit", false):
			continue
		var c := maxi(1, int(s.a.distance_to(s.b) / 4.0))
		for i in c + 1:
			street_pts.append((s.a as Vector2).lerp(s.b, float(i) / c))


# --- street grid -----------------------------------------------------------------------------------

func _grid() -> void:
	var ring_hw: float = [4.0, 4.6, 4.8][size]
	var ln := half - ring_hw
	match size:
		0: lines = [-ln, -12.0, 12.0, ln]
		1: lines = [-ln, -15.5, 15.5, ln]
		2: lines = [-ln, -46.0, -15.5, 15.5, 46.0, ln]
	var c := lines.size()
	var hwx := PackedFloat32Array()
	var hwz := PackedFloat32Array()
	for i in c:
		var edge := i == 0 or i == c - 1
		hwx.append(ring_hw if edge else (3.5 if size == 0 else [5.0, 3.6, 4.6, 3.3][i % 4]))
		hwz.append(ring_hw if edge else (3.5 if size == 0 else [5.0, 4.8, 3.4, 4.6][i % 4]))
	var jit := 0.9 if size == 0 else 2.0
	var corner := [Vector2(-ln, -ln), Vector2(ln, -ln), Vector2(ln, ln), Vector2(-ln, ln)]
	for i in 4:
		corner[i] += Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * jit * 0.7
	for j in c:
		var row: Array[Vector2] = []
		for i in c:
			var u := (lines[i] + ln) / (2.0 * ln)
			var w := (lines[j] + ln) / (2.0 * ln)
			var p: Vector2 = corner[0].lerp(corner[1], u).lerp(corner[3].lerp(corner[2], u), w)
			var ex := i == 0 or i == c - 1
			var ez := j == 0 or j == c - 1
			var around_square := absf(lines[i]) < 20.0 and absf(lines[j]) < 20.0
			var jj := jit * (0.45 if around_square else 1.0)
			if not ex and not ez:
				p += Vector2(rng.randf_range(-jj, jj), rng.randf_range(-jj, jj))
			elif ex and not ez:
				p = _slide(p, corner[0] if i == 0 else corner[1], corner[3] if i == 0 else corner[2], rng.randf_range(-jj, jj))
			elif ez and not ex:
				p = _slide(p, corner[0] if j == 0 else corner[3], corner[1] if j == 0 else corner[2], rng.randf_range(-jj, jj))
			row.append(p)
		nodes.append(row)
	for j in c:
		for i in c - 1:
			_street(nodes[j][i], nodes[j][i + 1], hwz[j], Vector2i(i, j), true)
	for i in c:
		for j in c - 1:
			_street(nodes[j][i], nodes[j + 1][i], hwx[i], Vector2i(i, j), false)


static func _slide(p: Vector2, a: Vector2, b: Vector2, t: float) -> Vector2:
	return p + (b - a).normalized() * t


func _mid() -> int:
	return (lines.size() - 1) / 2


func _street(a: Vector2, b: Vector2, hw: float, id: Vector2i, horiz: bool) -> void:
	var m := _mid()
	var on_square := (horiz and id.x == m and (id.y == m or id.y == m + 1)) or (not horiz and id.y == m and (id.x == m or id.x == m + 1))
	var rh := hw - 2.55 if hw > 3.8 and not on_square else 0.0
	streets.append({a = a, b = b, hw = hw, rh = rh, id = id, horiz = horiz, square = on_square, gaps_l = PackedFloat32Array(), gaps_r = PackedFloat32Array(),
		open_a = false, open_b = false, exit = false})


func _find_street(id: Vector2i, horiz: bool) -> Dictionary:
	for s in streets:
		if s.id == id and s.horiz == horiz and not s.exit:
			return s
	return {}


func _cell_poly(i: int, j: int) -> PackedVector2Array:
	var p := PackedVector2Array([nodes[j + 1][i], nodes[j + 1][i + 1], nodes[j][i + 1], nodes[j][i]])
	return offset_poly(p, PackedFloat32Array([_find_street(Vector2i(i, j + 1), true).hw, _find_street(Vector2i(i + 1, j), false).hw,
		_find_street(Vector2i(i, j), true).hw, _find_street(Vector2i(i, j), false).hw]))


# --- blocks and lots -------------------------------------------------------------------------------

func _cells() -> void:
	var c := lines.size() - 1
	var m := c / 2
	var west := rng.randf() < 0.5
	var park_cell := Vector2i(0 if west else 2, 1) if size < 2 else Vector2i(m + (-1 if west else 1), m)
	var yard_cell := Vector2i(-1, -1)
	if size == 2:
		yard_cell = Vector2i(m + (1 if west else -1), m + 1 + (rng.randi() % 2))
	square_r = absf(lines[m]) + 3.3
	for j in c:
		for i in c:
			var cell := Vector2i(i, j)
			var poly := _cell_poly(i, j)
			if cell == Vector2i(m, m):
				continue
			if cell == park_cell:
				park = {poly = poly}
			elif cell == yard_cell:
				yard = {poly = poly}
			else:
				_block(poly, cell == Vector2i(m, m - 1))


func _block(p: PackedVector2Array, tower_block: bool) -> void:
	var w := minf(p[0].distance_to(p[1]), p[2].distance_to(p[3]))
	var h := minf(p[1].distance_to(p[2]), p[3].distance_to(p[0]))
	if minf(w, h) < 14.5:
		_thin_block(p, w >= h, tower_block)
		return
	var depth := clampf((minf(w, h) - rng.randf_range(4.5, 7.0)) * 0.5, 6.0, 9.5)
	var q := offset_poly(p, PackedFloat32Array([depth, depth, depth, depth]))
	var pass_a := rng.randi() % 2
	var pass_edges := [pass_a, pass_a + 2]
	if minf(w, h) > 20.0 and rng.randf() < 0.6:
		pass_edges.append(1 - pass_a)
	for i in 4:
		var a := p[i]
		var d := (p[(i + 1) % 4] - a).normalized()
		var tl := p[(i + 1) % 4].distance_to(a)
		var ta := (q[i] - a).dot(d)
		var tb := (q[(i + 1) % 4] - a).dot(d)
		var pd := (a - p[(i + 3) % 4]).normalized()
		var fa := a - pd * (a - q[i]).dot(pd)
		_building(PackedVector2Array([fa, a, a + d * ta, q[i]]), ["street", "street", "party", "party"], {corner = true})
		var nn := perp(d)
		var spans: Array = [[ta, tb]]
		if i in pass_edges:
			var pw := rng.randf_range(2.9, 3.5)
			var room := tb - ta - pw
			var x := ta + (0.0 if room < 7.0 else rng.randf_range(room * 0.35, room * 0.65))
			if room < 7.0 and rng.randf() < 0.5:
				x = tb - pw
			if room - (x - ta) < 5.2 and room > 7.0:
				x = ta + room * 0.5 if room > 11.0 else tb - pw
			spans = []
			if x - ta > 0.5: spans.append([ta, x])
			if tb - x - pw > 0.5: spans.append([x + pw, tb])
			var mid := x + pw * 0.5
			streets.append({a = a + d * mid + nn * 0.5, b = a + d * mid - nn * (depth + 1.0), hw = pw * 0.5, rh = 0.0, id = Vector2i(-9, -9), horiz = false, square = false,
				gaps_l = PackedFloat32Array(), gaps_r = PackedFloat32Array(), open_a = false, open_b = false, exit = false, alley = true})
			keep(a + d * mid + nn * 1.6, 2.2)
			if rng.randf() < 0.55:
				_building(PackedVector2Array([a + d * x, a + d * (x + pw), a + d * (x + pw) - nn * depth, a + d * x - nn * depth]), ["street", "party", "court", "party"], {lift = 3.5})
		for s: Array in spans:
			var ln: float = s[1] - s[0]
			var cnt := maxi(1, roundi(ln / rng.randf_range(7.5, 10.5)))
			var t: float = s[0]
			var tower_at := cnt / 2 if tower_block and i == 0 and s == spans[0] else -1
			for l in cnt:
				var t1: float = s[1] if l == cnt - 1 else t + ln / cnt * rng.randf_range(0.88, 1.12)
				if l < cnt - 1:
					t1 = minf(t1, s[1] - 4.0)
				var dd := depth - rng.randf_range(0.0, 1.3)
				var kinds := ["street", "alley" if l == cnt - 1 and s[1] < tb - 0.4 else "party", "court", "alley" if l == 0 and s[0] > ta + 0.4 else "party"]
				_building(PackedVector2Array([a + d * t, a + d * t1, a + d * t1 - nn * dd, a + d * t - nn * dd]), kinds, {tower = l == tower_at})
				t = t1
	courts.append({poly = q, c = (q[0] + q[1] + q[2] + q[3]) * 0.25, r = minf(w, h) * 0.5 - depth})


func _thin_block(p: PackedVector2Array, wide: bool, tower_block: bool) -> void:
	var o := 0 if wide else 1
	var a := p[o]
	var b := p[(o + 1) % 4]
	var c := p[(o + 2) % 4]
	var d := p[(o + 3) % 4]
	var ln := a.distance_to(b)
	var gap := 3.0 if ln > 17.0 else 0.0
	var parts := [[0.0, 1.0]]
	if gap > 0.0:
		var x := rng.randf_range(0.42, 0.58) if not tower_block else 0.3
		parts = [[0.0, x - gap * 0.5 / ln], [x + gap * 0.5 / ln, 1.0]]
		streets.append({a = a.lerp(b, x) + perp((b - a) / ln) * 0.6, b = d.lerp(c, x) - perp((b - a) / ln) * 0.6, hw = gap * 0.5, rh = 0.0, id = Vector2i(-9, -9), horiz = false, square = false,
			gaps_l = PackedFloat32Array(), gaps_r = PackedFloat32Array(), open_a = false, open_b = false, exit = false, alley = true})
		keep(streets[-1].a + perp((b - a) / ln) * 1.2, 2.0)
		keep(streets[-1].b - perp((b - a) / ln) * 1.2, 2.0)
	for s: Array in parts:
		var l: float = (s[1] - s[0]) * ln
		var cnt := maxi(1, roundi(l / rng.randf_range(7.5, 10.0)))
		for i in cnt:
			var t0: float = lerpf(s[0], s[1], float(i) / cnt)
			var t1: float = lerpf(s[0], s[1], float(i + 1) / cnt)
			var k1 := "party" if i < cnt - 1 else ("street" if s[1] > 0.99 else "alley")
			var k3 := "party" if i > 0 else ("street" if s[0] < 0.01 else "alley")
			_building(PackedVector2Array([a.lerp(b, t0), a.lerp(b, t1), d.lerp(c, t1), d.lerp(c, t0)]), ["street", k1, "street", k3],
				{tower = tower_block and s == parts[-1] and i == 0, thin = true})


func _building(p: PackedVector2Array, kinds: Array, opt := {}) -> void:
	var b := {poly = p, kinds = kinds, seed = rng.randi() & 0xffffff, lift = opt.get("lift", 0.0), tower = opt.get("tower", false), far = opt.get("far", false)}
	var corner: bool = opt.get("corner", false)
	var w := p[0].distance_to(p[1])
	b.c = (p[0] + p[1] + p[2] + p[3]) * 0.25
	var style := rng.randf()
	b.style = "plaster" if style < 0.50 else ("brick" if style < 0.70 else ("timber" if style < 0.85 else "stone"))
	if corner and b.style == "timber":
		b.style = "plaster"
	b.floors = [2, 3, 3, 3, 4][rng.randi() % 5] if size > 0 else [2, 2, 3, 3][rng.randi() % 4]
	b.gf_h = rng.randf_range(3.3, 3.8)
	b.fl_h = rng.randf_range(2.75, 3.1)
	if b.lift > 0.0:
		b.gf_h = b.lift
		b.floors = 2
	b.wall_h = b.gf_h + b.fl_h * (b.floors - 1) + 0.25
	var hues := [Color("d9b98a"), Color("c98f6b"), Color("d8c7a4"), Color("b9b48f"), Color("a7b0ae"), Color("c57f63"), Color("cfa95f"), Color("e0d6c4"), Color("93a08c"), Color("b7685a"), Color("d9c0b0"), Color("8f9fb0")]
	b.paint = (hues[rng.randi() % hues.size()] as Color).srgb_to_linear() * rng.randf_range(0.85, 1.1)
	b.paint.a = 1.0
	b.trim = (Color("cfc6b4") if rng.randf() < 0.7 else Color("9c9488")).srgb_to_linear()
	b.wood = ([Color("3d5a4a"), Color("5a2f28"), Color("2f3f55"), Color("4a3a2c"), Color("6b5a45"), Color("7a2a22")][rng.randi() % 6] as Color).srgb_to_linear()
	b.clay = rng.randf() < 0.55
	if corner:
		b.roof = "mansard"
	elif b.lift > 0.0:
		b.roof = "gable"
	elif kinds[0] == "street" and w < 9.2 and kinds[1] != "street" and kinds[3] != "street" and rng.randf() < 0.42:
		b.roof = "front"
	else:
		b.roof = "gable" if rng.randf() < 0.7 else "mansard"
	if opt.get("thin", false) and (kinds[1] == "street" or kinds[3] == "street"):
		b.roof = "hip" if rng.randf() < 0.6 else "mansard"
	if b.tower:
		b.style = "stone"
		b.lift = 0.0
		b.wall_h = 24.0
		b.roof = "spire"
		_occupy(b.c, 2.0)
	# ground floor plan per facade
	b.plan = {}
	for e in 4:
		if kinds[e] == "party" or b.lift > 0.0 or b.far:
			continue
		var a := p[e]
		var z := p[(e + 1) % 4]
		var ln := a.distance_to(z)
		var d := (z - a) / ln
		var nn := perp(d)
		var bays := maxi(1, roundi(ln / 2.7)) if ln > 2.2 else 0
		var plan: Array[String] = []
		for i in bays:
			plan.append("win")
		if b.tower:
			if e == 0:
				plan = ["portal"]
		elif bays > 0 and kinds[e] == "street":
			var near_square := (a + z).length() * 0.5 < square_r + 6.0
			if rng.randf() < (0.8 if near_square else 0.38) and bays >= 2:
				b.style = "plaster" if b.style == "timber" and rng.randf() < 0.3 else b.style
				var door := rng.randi() % bays
				for i in bays:
					plan[i] = "door" if i == door else "shop"
				b.sign = rng.randi() % 8
			else:
				plan[rng.randi() % bays] = "gate" if rng.randf() < 0.14 and ln > 5.0 and b.gf_h > 3.35 else "door"
		elif bays > 0 and kinds[e] == "court" and rng.randf() < 0.6:
			plan[rng.randi() % bays] = "door"
		b.plan[e] = plan
		for i in bays if not b.tower else 1:
			var m := a + d * (ln * (i + 0.5) / plan.size())
			if plan[i] == "shop":
				glows.append({p = m + nn * 0.7, h = 1.5, e = 1.5, r = 7.0, d = nn})
				keep(m + nn * 0.8, 0.9)
			elif plan[i] in ["door", "gate", "portal"]:
				keep(m + nn * 1.0, 1.3)
				if plan[i] != "door" or rng.randf() < 0.5:
					wall_props.append({n = "bulkhead", p = Vector3(m.x + nn.x * 0.02, 2.75 if plan[i] == "door" else 3.25, m.y + nn.y * 0.02) + Vector3(d.x, 0, d.y) * (0.85 if plan[i] == "door" else 0.0), yaw = atan2(nn.x, nn.y)})
					glows.append({p = m + nn * 0.45, h = 2.6, e = 0.8, r = 5.0, d = nn})
	(far_buildings if b.far else buildings).append(b)


## Rows of houses closing the district, street ends blocked by plough heaps.
func _boundary() -> void:
	var c := lines.size() - 1
	var ring := PackedVector2Array([nodes[0][0], nodes[0][c], nodes[c][c], nodes[c][0]])   # facades look inwards
	var hw: float = streets[0].hw
	var inner := offset_poly(PackedVector2Array([ring[3], ring[2], ring[1], ring[0]]), PackedFloat32Array([-hw, -hw, -hw, -hw]))
	inner = PackedVector2Array([inner[3], inner[2], inner[1], inner[0]])
	for i in 4:
		var a := inner[(i + 1) % 4]      # right edge direction seen from inside
		var z := inner[i]
		# seen from the inside the wall must run left to right: outward (towards the player) normal = inwards
		var d := (z - a).normalized()
		if perp(d).dot(-a - z) < 0.0:
			var tmp := a
			a = z
			z = tmp
			d = -d
		var nn := perp(d)
		var ln := a.distance_to(z)
		# exits where inner streets meet the ring
		var cand: Array = []
		for k in range(1, c):
			var np: Vector2 = [nodes[0][k], nodes[k][c], nodes[c][k], nodes[k][0]][i]
			var shw: float = (_find_street(Vector2i(k, 0), false) if i % 2 == 0 else _find_street(Vector2i(0, k), true)).hw
			cand.append([(np - a).dot(d), shw])
		var keep_n := 1 if size == 0 else 2
		while cand.size() > keep_n:
			cand.remove_at(rng.randi() % cand.size())
		cand.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		var spans: Array = []
		var t := 0.0
		for e: Array in cand:
			spans.append([t, e[0] - e[1]])
			t = e[0] + e[1]
			var ep := a + d * float(e[0])
			exits.append({p = ep, n = nn, hw = e[1], d = d})
			stamps.append({a = ep - nn * 2.6 - d * (e[1] + 1.0), b = ep - nn * 2.6 + d * (e[1] + 1.0), r = 3.1, h = 2.35, g = 0.0})
			structures.append({kind = "barrier", p = ep - nn * 3.6, yaw = atan2(nn.x, nn.y), w = e[1] * 2.0, dy = 0.55})
			for s: float in [-1.0, 1.0]:
				var q := ep + d * s * float(e[1])
				for u in 2:
					var b0 := q - nn * (9.0 + u * 10.5)
					var b1 := q - nn * (9.0 + (u + 1) * 10.5)
					var o := d * s * 9.0
					var poly := PackedVector2Array([b0, b1, b1 + o, b0 + o]) if s < 0.0 else PackedVector2Array([b1, b0, b0 + o, b1 + o])
					_building(poly, ["street", "alley", "party", "alley"], {far = true})
			var e0 := ep - nn * 32.0
			_building(PackedVector2Array([e0 - d * 6.0, e0 + d * 6.0, e0 + d * 6.0 - nn * 8.0, e0 - d * 6.0 - nn * 8.0]), ["street", "alley", "party", "alley"], {far = true})
		spans.append([t, ln])
		for si in spans.size():
			var s: Array = spans[si]
			var l: float = s[1] - s[0]
			var cnt := maxi(1, roundi(l / rng.randf_range(8.0, 10.5)))
			var x: float = s[0]
			for j in cnt:
				var x1: float = s[1] if j == cnt - 1 else x + l / cnt * rng.randf_range(0.9, 1.1)
				var k1 := "street" if j == cnt - 1 and si < spans.size() - 1 else "party"
				var k3 := "street" if j == 0 and si > 0 else "party"
				_building(PackedVector2Array([a + d * x, a + d * x1, a + d * x1 - nn * 9.0, a + d * x - nn * 9.0]), ["street", k1, "party", k3], {})
				# keep doors off the walls beyond the barricade
				var b: Dictionary = buildings[-1]
				for e in [1, 3]:
					if b.plan.has(e):
						for m in (b.plan[e] as Array).size():
							b.plan[e][m] = "win"
				x = x1


func _street_details() -> void:
	for s in streets:
		if s.rh <= 0.0 or s.exit:
			continue
		var ln: float = s.a.distance_to(s.b)
		for side in 2:
			var g := PackedFloat32Array([5.2, ln - 5.2])
			var x := 5.2 + rng.randf_range(7.0, 10.0)
			while x < ln - 10.0:
				g.append(x)
				x += rng.randf_range(8.0, 12.0)
			s["gaps_l" if side == 0 else "gaps_r"] = g
	var m := _mid()
	# roads end at the pedestrian square
	for s in streets:
		if s.rh <= 0.0:
			continue
		for t in streets:
			if t.square:
				if (t.a as Vector2).distance_to(s.a) < 0.1 or (t.b as Vector2).distance_to(s.a) < 0.1:
					s.open_a = true
				if (t.a as Vector2).distance_to(s.b) < 0.1 or (t.b as Vector2).distance_to(s.b) < 0.1:
					s.open_b = true
	if m < 0:
		return


# --- placement helpers -----------------------------------------------------------------------------

func _occupy(p: Vector2, r: float) -> void:
	var key := Vector2i((p / 6.0).floor())
	if not _occ.has(key):
		_occ[key] = []
	_occ[key].append(Vector3(p.x, p.y, r))


func keep(p: Vector2, r: float) -> void:
	_occupy(p, r)


func is_free(p: Vector2, r: float) -> bool:
	var key := Vector2i((p / 6.0).floor())
	for j in range(-1, 2):
		for i in range(-1, 2):
			for o: Vector3 in _occ.get(key + Vector2i(i, j), []):
				if Vector2(o.x, o.y).distance_to(p) < o.z + r:
					return false
	return true


func place(name: String, p: Vector2, yaw: float, r: float, opt := {}) -> bool:
	if not opt.get("force", false) and not is_free(p, r):
		return false
	_occupy(p, r)
	props.append({n = name, p = p, yaw = yaw, s = opt.get("s", 1.0), dy = opt.get("dy", 0.0), tint = opt.get("tint", Color.WHITE), y = opt.get("y", -1.0)})
	if opt.get("heap", 0.0) > 0.0:
		stamps.append({a = p, b = p, r = r + 0.45, h = opt.heap, g = 0.0})
	return true


func _lamp(p: Vector2, yaw: float) -> bool:
	if not place("lamp", p, yaw, 0.45, {heap = 0.16}):
		return false
	lamps.append({p = p, h = 3.32, wall = false})
	return true


func _wall_lamp(p: Vector2, nn: Vector2) -> void:
	wall_props.append({n = "wall_lamp", p = Vector3(p.x, 2.9, p.y), yaw = atan2(nn.x, nn.y)})
	lamps.append({p = p + nn * 0.62, h = 2.9 + 0.7, wall = true})


# --- main square -----------------------------------------------------------------------------------

func _square() -> void:
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var tree := Vector2(side * -1.2, -1.0)
	menu = Vector2(side * 2.4, square_r - 3.4)
	menu_yaw = atan2(-(tree.x - menu.x), -(tree.y - menu.y))
	var fwd := (tree - menu).normalized()
	keep(menu, 2.6)
	keep(menu + fwd * 3.0, 3.6)
	keep(menu + fwd * 5.4, 2.6)
	flats.append({p = menu + fwd * 2.6, r = 6.0, d = 0.9})
	structures.append({kind = "xmas", p = tree, yaw = rng.randf() * TAU})
	_occupy(tree, 3.4)
	for i in 6:
		var a := TAU * i / 6.0
		glows.append({p = tree + Vector2(cos(a), sin(a)) * 3.7, h = 2.2, e = 1.1, r = 9.0})
	# fountain with the horse
	var fp := Vector2(side * (square_r - 7.2), square_r * 0.28 if size > 0 else 6.0) if size > 0 else Vector2(side * 9.6, 1.5)
	structures.append({kind = "fountain", p = fp, yaw = rng.randf() * TAU})
	_occupy(fp, 3.0)
	stamps.append({a = fp, b = fp, r = 4.0, h = 0.22, g = 0.0})
	# market stalls ring the tree, leaving the view from the menu open
	var ring := 9.3 if size == 0 else 11.0
	var n := 7 if size == 0 else 9
	var ma := atan2(menu.y - tree.y, menu.x - tree.x)
	for i in n:
		var a := ma + deg_to_rad(52.0) + (TAU - deg_to_rad(104.0)) * float(i) / (n - 1) + rng.randf_range(-0.05, 0.05)
		var p := tree + Vector2(cos(a), sin(a)) * (ring + rng.randf_range(-0.4, 0.6))
		if absf(p.x) > square_r - 2.6 or absf(p.y) > square_r - 2.6 or not is_free(p, 1.9):
			continue
		var dir := (tree - p).normalized().rotated(rng.randf_range(-0.12, 0.12))
		structures.append({kind = "stall", p = p, yaw = atan2(dir.x, dir.y), hue = rng.randi() % 4, seed = rng.randi() & 0xffff})
		_occupy(p, 1.9)
		market.append(p)
		glows.append({p = p + dir * 1.35, h = 1.6, e = 1.6, r = 6.5, d = dir})
		var q := p + dir.rotated(PI * 0.5) * 2.25
		if rng.randf() < 0.6:
			place(["barrel", "crate", "barrel", "chalkboard"][rng.randi() % 4], q, rng.randf() * TAU, 0.42, {heap = 0.08})
	# lamps around the edge
	var lc := 8 if size > 0 else 6
	for i in lc:
		var a := TAU * (i + 0.5) / lc + 0.2
		var p := Vector2(cos(a), sin(a))
		p *= (square_r - 2.6) / maxf(absf(p.x), absf(p.y)) * (0.86 if size > 0 else 0.93)
		for tries in 5:
			if _lamp(p, rng.randf() * TAU):
				break
			p = p.rotated(0.09)
	# standing tables, benches, fire barrels, snow forts
	for i in (10 if size > 0 else 6):
		var a := rng.randf() * TAU
		var p := tree + Vector2(cos(a), sin(a)) * rng.randf_range(ring * 0.52, ring * 0.72)
		match i % 5:
			0, 1: place("bench", p, atan2(cos(a), sin(a)) + PI, 1.2, {heap = 0.10})
			2: 
				if place("fire_barrel", p, a, 0.6, {heap = 0.05}):
					glows.append({p = p, h = 1.15, e = 1.5, r = 6.0})
					structures.append({kind = "fire", p = p, yaw = 0.0})
			3: place("cafe_set", p, a, 1.1, {heap = 0.08})
			4: place("barrel", p, a, 0.5, {heap = 0.08})
	for i in (5 if size > 0 else 3):
		for tries in 12:
			var p := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * (square_r - 3.5)
			if p.distance_to(tree) > 5.2 and is_free(p, 2.3) and p.distance_to(menu) > 8.0:
				_snow_wall(p, rng.randf() * TAU, rng.randf_range(2.4, 3.6))
				break
	# strings of bulbs from the tree top to the lamps / facades
	for i in (6 if size > 0 else 5):
		var a := TAU * i / (6.0 if size > 0 else 5.0) + 0.35
		var p := Vector2(cos(a), sin(a))
		p *= square_r / maxf(absf(p.x), absf(p.y)) * 0.98
		strings.append({a = Vector3(tree.x, 9.6, tree.y), b = Vector3(p.x, 6.2, p.y), sag = 1.7})


## Chest-high packed snow wall, the natural cover of any snowball fight.
func _snow_wall(p: Vector2, yaw: float, ln: float, h := 1.0) -> void:
	var d := Vector2(cos(yaw), sin(yaw)) * ln * 0.5
	stamps.append({a = p - d, b = p + d, r = 0.95, h = h, g = 1.0})
	_occupy(p, 0.9)
	_occupy(p - d * 0.8, 0.9)
	_occupy(p + d * 0.8, 0.9)


func _park() -> void:
	var p: PackedVector2Array = park.poly
	var c := (p[0] + p[1] + p[2] + p[3]) * 0.25
	var w := minf(p[0].distance_to(p[1]), p[1].distance_to(p[2]))
	park.c = c
	var mr := clampf(w * 0.5 - 0.3, 5.2, 7.0)
	park.mound_r = mr
	park.top_r = 3.1
	park.h = 1.35
	keep(c, 3.4)
	structures.append({kind = "bandstand", p = c, yaw = rng.randf() * TAU})
	for i in 4:
		var a := TAU * i / 4.0
		glows.append({p = c + Vector2(cos(a), sin(a)) * 1.6, h = 3.4, e = 1.0, r = 8.0})
	# low stone wall with openings, firs just inside
	for i in 4:
		var a := p[i]
		var b := p[(i + 1) % 4]
		var ln := a.distance_to(b)
		var d := (b - a) / ln
		var nn := perp(d)
		var t := 1.6
		var g := rng.randf_range(0.4, 0.6) * ln
		for seg: Array in [[1.4, g - 1.7], [g + 1.7, ln - 1.4]]:
			if seg[1] - seg[0] > 1.5:
				structures.append({kind = "wall", a = a + d * float(seg[0]) - nn * 0.4, b = a + d * float(seg[1]) - nn * 0.4, h = 0.95})
				var q: float = seg[0]
				while q < seg[1]:
					_occupy(a + d * q - nn * 0.4, 0.7)
					q += 1.0
		keep(a + d * g, 1.8)
		while t < ln - 1.0:
			var q := a + d * t - nn * rng.randf_range(1.5, 3.0)
			if q.distance_to(c) > mr - 0.8:
				var fk: String = ["fir_a", "fir_b", "fir_b", "fir_c"][rng.randi() % 4]
				place(fk, q, rng.randf() * TAU, 0.9, {s = rng.randf_range(0.85, 1.15), heap = 0.30})
			t += rng.randf_range(2.6, 4.2)
	for i in 4:
		var a := rng.randf() * TAU
		place("bench", c + Vector2(cos(a), sin(a)) * (mr + 1.4), atan2(cos(a), sin(a)), 1.1, {heap = 0.1})
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		_lamp(c + Vector2(cos(a), sin(a)) * (mr + 0.6), 0.0)


func _yard() -> void:
	var p: PackedVector2Array = yard.poly
	var c := (p[0] + p[1] + p[2] + p[3]) * 0.25
	yard.c = c
	var w := minf(p[0].distance_to(p[1]), p[1].distance_to(p[2])) * 0.5
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.2, 0.2)
		place(["tree_a", "tree_b", "tree_c", "fir_b"][rng.randi() % 4], c + Vector2(cos(a), sin(a)) * w * rng.randf_range(0.55, 0.8), rng.randf() * TAU, 0.8, {heap = 0.3})
	for i in 5:
		var a := rng.randf() * TAU
		var q := c + Vector2(cos(a), sin(a)) * w * rng.randf_range(0.15, 0.7)
		if is_free(q, 1.8):
			_snow_wall(q, rng.randf() * TAU, 3.2)
	for i in 3:
		var a := TAU * i / 3.0
		_lamp(c + Vector2(cos(a), sin(a)) * w * 0.9, 0.0)
	place("picnic_table", c, rng.randf() * TAU, 1.6, {heap = 0.12})


func _courts() -> void:
	for ct in courts:
		var c: Vector2 = ct.c
		var r: float = ct.r
		if r < 1.0:
			continue
		var kind := rng.randi() % 3
		if r > 3.0 and kind == 0:
			place(["tree_b", "tree_c"][rng.randi() % 2], c, rng.randf() * TAU, 0.9, {heap = 0.3})
		elif r > 3.0:
			_snow_wall(c, rng.randf() * TAU, 2.6)
		for i in 6:
			var a := rng.randf() * TAU
			var q := c + Vector2(cos(a), sin(a)) * maxf(r - 0.5, 0.8) * rng.randf_range(0.75, 1.0)
			place(["barrel", "crate", "trash_can", "cardboard", "hand_truck", "trashbag"][rng.randi() % 6], q, rng.randf() * TAU, 0.45, {heap = 0.12})
		glows.append({p = c, h = 2.6, e = 0.35, r = 6.0})


func _dress_streets() -> void:
	# along every street facade: wall lamps in lanes, clutter near the walls
	var tints := [Color(1, 1, 1), Color(0.75, 0.85, 1.25), Color(1.5, 1.25, 0.95), Color(1.35, 0.62, 0.55), Color(1.5, 1.5, 1.5)]
	for s in streets:
		if s.exit:
			continue
		var ln: float = s.a.distance_to(s.b)
		var d: Vector2 = (s.b - s.a) / ln
		var nn := perp(d)
		if s.get("alley", false):
			if ln > 6.0:
				_wall_lamp(s.a + d * (ln * 0.55) + nn * (s.hw - 0.02), -nn)
			continue
		if s.rh > 0.0:
			var side := 1.0
			var x := 6.8
			while x < ln - 6.0:
				_lamp(s.a + d * x + nn * side * (s.rh + 1.35), atan2(d.x, d.y))
				x += rng.randf_range(9.0, 11.5)
				side = -side
			# parked cars in the plough lane
			for sd: float in [-1.0, 1.0]:
				var gaps: PackedFloat32Array = s.gaps_r if sd > 0 else s.gaps_l
				for i in gaps.size():
					for j in gaps.size():
						var g0 := gaps[i]
						var g1 := gaps[j]
						if g1 - g0 > 6.6 and g1 - g0 < 13.0 and rng.randf() < 0.42:
							var q: Vector2 = s.a + d * ((g0 + g1) * 0.5) + nn * sd * (s.rh + 0.55)
							if place("car", q, atan2(d.x, d.y) + rng.randf_range(-0.05, 0.05) + (PI if rng.randf() < 0.5 else 0.0), 2.35, {tint = tints[rng.randi() % 5], dy = -0.06}):
								stamps.append({a = q - d * 2.0, b = q + d * 2.0, r = 1.45, h = 0.34, g = 2.0})
		elif not s.square:
			var x := 4.0
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			while x < ln - 3.0:
				var q: Vector2 = s.a + d * x + nn * side * s.hw
				if _on_facade(q, -nn * side):
					_wall_lamp(q, -nn * side)
				x += rng.randf_range(9.0, 12.0)
				side = -side
			if ln > 14.0:
				for i in 2:
					var y := ln * (0.33 + 0.33 * i)
					strings.append({a = _v3(s.a + d * y + nn * s.hw, 5.0), b = _v3(s.a + d * (y + 1.5) - nn * s.hw, 5.2), sag = 0.7})
			# snow walls in the lane, alternating sides, never closing it
			var t := 6.5
			while t < ln - 6.0:
				var sd := 1.0 if rng.randf() < 0.5 else -1.0
				var q: Vector2 = s.a + d * t + nn * sd * (s.hw - 1.35)
				if is_free(q, 1.3):
					_snow_wall(q, nn.angle(), 1.7)
				t += rng.randf_range(8.0, 12.0)
		var x2 := 3.5
		while x2 < ln - 3.0:
			for sd: float in [-1.0, 1.0]:
				if rng.randf() < 0.42:
					var kind: String = ["bench", "planter", "utility_a", "utility_b", "trash_can", "trash_can", "trashbag", "crate", "hydrant", "chalkboard", "barrel", "planter"][rng.randi() % 12]
					var off := {bench = 0.55, planter = 0.35, utility_a = 0.32, utility_b = 0.32}.get(kind, 0.5) as float
					if s.square:
						continue
					var q: Vector2 = s.a + d * (x2 + rng.randf_range(-1, 1)) + nn * sd * (s.hw - off)
					if _on_facade(s.a + d * x2 + nn * sd * s.hw, -nn * sd):
						var ft := -nn * sd
						var yaw := atan2(ft.x, ft.y) + rng.randf_range(-0.06, 0.06)
						if place(kind, q, yaw, 1.15 if kind == "bench" else 0.5, {heap = 0.1}) and kind == "trashbag":
							place("trashbag", q + d * 0.55, yaw + 2.0, 0.2, {force = true, s = 0.85})
			x2 += rng.randf_range(3.2, 4.6)


## Is there a building wall right behind p (n points into the street)?
func _on_facade(p: Vector2, nn: Vector2) -> bool:
	var q := p - nn * 0.7
	for b in buildings:
		if (b.c as Vector2).distance_squared_to(q) < 170.0 and b.lift == 0.0 and Geometry2D.is_point_in_polygon(q, b.poly):
			return true
	return false


static func _v3(p: Vector2, y: float) -> Vector3:
	return Vector3(p.x, y, p.y)


## Silhouettes beyond the boundary rows.
func _skyline() -> void:
	for ring in 2:
		var dist := half + 24.0 + ring * 26.0
		var n := int(TAU * dist / 13.0)
		for i in n:
			var a := TAU * (i + rng.randf_range(-0.25, 0.25)) / n
			var p := Vector2(cos(a), sin(a))
			p *= dist / maxf(absf(p.x), absf(p.y)) * (0.80 + 0.2 * maxf(absf(p.x), absf(p.y)))
			var ok := true
			for e in exits:
				var rel: Vector2 = p - e.p
				if absf(rel.dot(e.d)) < 17.0 and rel.dot(-e.n) > -2.0 and rel.dot(-e.n) < 46.0:
					ok = false
			if ok:
				structures.append({kind = "far_house", p = p, yaw = a + rng.randf_range(-0.2, 0.2), w = rng.randf_range(9, 15), dd = rng.randf_range(8, 11), h = rng.randf_range(9, 14) + ring * 3.0, seed = rng.randi() & 0xffff})
	for i in 3:
		var a := TAU * (i + rng.randf_range(0.1, 0.6)) / 3.0
		structures.append({kind = "far_tower", p = Vector2(cos(a), sin(a)) * (half + 62.0), yaw = a, h = rng.randf_range(30, 42), seed = rng.randi() & 0xffff})
