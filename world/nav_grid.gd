class_name WorldNav
extends RefCounted
## Walkability grid derived from the finished heightfield + obstacles, searched with AStarGrid2D (C++),
## then straightened with grid line-of-sight.

const CELL := 0.625

var g := AStarGrid2D.new()
var n := 0
var org := 0.0
var solid := PackedByteArray()
var ter: WorldTerrain
var region := PackedByteArray()      # 1 = connected to the main square


func build(t: WorldTerrain, obstacles: Array, start: Vector2) -> void:
	ter = t
	n = (t.n - 1) / 2 + 1
	org = t.org
	solid.resize(n * n)
	var lim: float = t.lay.half + 0.6
	for z in n:
		for x in n:
			var i := (z * 2) * t.n + x * 2
			var px := org + x * CELL
			var pz := org + z * CELL
			var bad := absf(px) > lim or absf(pz) > lim or t.S[i] > 0.0 or x < 2 or z < 2 or x > n - 3 or z > n - 3
			if not bad:
				var h := t.H[i]
				# too steep or a bank edge
				if absf(t.H[i + 2] - h) > 0.40 or absf(t.H[i - 2] - h) > 0.40 or absf(t.H[i + 2 * t.n] - h) > 0.40 or absf(t.H[i - 2 * t.n] - h) > 0.40:
					bad = true
				# body clearance to walls
				elif t.S[i + 1] > 0.0 or t.S[i - 1] > 0.0 or t.S[i + t.n] > 0.0 or t.S[i - t.n] > 0.0:
					bad = true
			solid[z * n + x] = 1 if bad else 0
	for o: Array in obstacles:             # [Vector2 a, Vector2 b, radius]
		var a: Vector2 = o[0]
		var b: Vector2 = o[1]
		var r: float = o[2] + 0.28
		var ln := a.distance_to(b)
		var d := (b - a) / ln if ln > 0.01 else Vector2.RIGHT
		for z in range(maxi(0, ceili((minf(a.y, b.y) - r - org) / CELL)), mini(n, floori((maxf(a.y, b.y) + r - org) / CELL) + 1)):
			for x in range(maxi(0, ceili((minf(a.x, b.x) - r - org) / CELL)), mini(n, floori((maxf(a.x, b.x) + r - org) / CELL) + 1)):
				var p := Vector2(org + x * CELL, org + z * CELL) - a
				if (p - d * clampf(p.dot(d), 0.0, ln)).length() < r:
					solid[z * n + x] = 1
	# flood fill: everything reachable from the square
	region.resize(n * n)
	var s := _nearest_free(start)
	var stack := PackedInt32Array([s])
	region[s] = 1
	while stack.size() > 0:
		var c := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		for q: int in [c + 1, c - 1, c + n, c - n]:
			if solid[q] == 0 and region[q] == 0:
				region[q] = 1
				stack.append(q)
	g.region = Rect2i(0, 0, n, n)
	g.cell_size = Vector2(CELL, CELL)
	g.offset = Vector2(org, org)
	g.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	g.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	g.jumping_enabled = true
	g.update()
	for z in n:
		for x in n:
			if region[z * n + x] == 0:
				g.set_point_solid(Vector2i(x, z))


func _nearest_free(p: Vector2) -> int:
	var cx := clampi(roundi((p.x - org) / CELL), 2, n - 3)
	var cz := clampi(roundi((p.y - org) / CELL), 2, n - 3)
	for r in 40:
		for z in range(maxi(2, cz - r), mini(n - 3, cz + r) + 1):
			for x in range(maxi(2, cx - r), mini(n - 3, cx + r) + 1):
				if (absi(z - cz) == r or absi(x - cx) == r) and solid[z * n + x] == 0:
					return z * n + x
	return cz * n + cx


func cell(p: Vector2) -> Vector2i:
	## nearest reachable cell
	var cx := clampi(roundi((p.x - org) / CELL), 0, n - 1)
	var cz := clampi(roundi((p.y - org) / CELL), 0, n - 1)
	if region[cz * n + cx]:
		return Vector2i(cx, cz)
	var best := Vector2i(-1, -1)
	for r in range(1, 24):
		var bd := INF
		for z in range(maxi(0, cz - r), mini(n - 1, cz + r) + 1):
			var step := 1 if absi(z - cz) == r else 2 * r
			for x in range(cx - r, cx + r + 1, step):
				if x >= 0 and x < n and region[z * n + x]:
					var d := Vector2(x - cx, z - cz).length_squared()
					if d < bd:
						bd = d
						best = Vector2i(x, z)
		if best.x >= 0:
			return best
	return best


func is_open(p: Vector2) -> bool:
	var x := roundi((p.x - org) / CELL)
	var z := roundi((p.y - org) / CELL)
	return x >= 0 and z >= 0 and x < n and z < n and region[z * n + x] == 1


func clear_line(a: Vector2i, b: Vector2i) -> bool:
	## supercover walk
	var dx := absi(b.x - a.x)
	var dz := absi(b.y - a.y)
	var x := a.x
	var z := a.y
	var sx := 1 if b.x > a.x else -1
	var sz := 1 if b.y > a.y else -1
	var e := dx - dz
	dx *= 2
	dz *= 2
	for i in 1 + (dx + dz) / 2:
		if region[z * n + x] == 0:
			return false
		if e > 0:
			x += sx
			e -= dz
		elif e < 0:
			z += sz
			e += dx
		else:
			if region[z * n + clampi(x + sx, 0, n - 1)] == 0 or region[clampi(z + sz, 0, n - 1) * n + x] == 0:
				return i >= (dx + dz) / 2 - 1
			x += sx
			z += sz
			e += dx - dz
			if x == b.x + sx or z == b.y + sz:
				return true
	return true


func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var a := cell(Vector2(from.x, from.z))
	var b := cell(Vector2(to.x, to.z))
	var out := PackedVector3Array()
	if a.x < 0 or b.x < 0:
		return out
	var ids: Array[Vector2i] = [a, b]
	if not clear_line(a, b):
		ids = _straighten(g.get_id_path(a, b))
	for c in ids:
		var x := org + c.x * CELL
		var z := org + c.y * CELL
		out.append(Vector3(x, ter.height(x, z), z))
	if out.size() == 0:
		return out
	# exact ends when they are walkable themselves
	if is_open(Vector2(to.x, to.z)):
		out[out.size() - 1] = Vector3(to.x, ter.height(to.x, to.z), to.z)
	return out


func _straighten(ids: Array[Vector2i]) -> Array[Vector2i]:
	# keep only corners, then drop every corner that can be skipped
	var c: Array[Vector2i] = []
	for i in ids.size():
		if i == 0 or i == ids.size() - 1 or (ids[i + 1] - ids[i]).sign() != (ids[i] - ids[i - 1]).sign():
			c.append(ids[i])
	if c.size() < 3:
		return c
	var out: Array[Vector2i] = [c[0]]
	var i := 0
	while i < c.size() - 1:
		var j := mini(c.size() - 1, i + 6)
		while j > i + 1 and not clear_line(c[i], c[j]):
			j -= 1
		out.append(c[j])
		i = j
	return out
