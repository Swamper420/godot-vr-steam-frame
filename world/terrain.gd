class_name WorldTerrain
extends RefCounted
## Snow heightfield: road with ruts, plough banks, trodden pavements, drifts, heaps. Computed in row strips on
## worker threads, then meshed per chunk with three shared-vertex LODs.

const STEP := 0.3125
const CHUNK := 64                 # cells per ground chunk edge (20 m)

var n := 0                        # samples per side
var org := 0.0                    # world coordinate of sample 0
var H := PackedFloat32Array()     # snow surface height
var D := PackedByteArray()        # snow depth 0..255
var T := PackedByteArray()        # trampled 0..255
var S := PackedFloat32Array()     # building height above ground, 0 = open air
var lay: WorldLayout
var _strips: Array = []
var _walls: Array = []            # [a, b, normal, doors: PackedVector2Array(t, halfwidth), seed]
var _segs: Array = []
var _noise := FastNoiseLite.new()
var _noise2 := FastNoiseLite.new()


func setup(l: WorldLayout, seed_: int) -> void:
	lay = l
	var ext := l.half + 11.0
	var chunks := ceili(ext * 2.0 / (CHUNK * STEP))
	n = chunks * CHUNK + 1
	org = -(n - 1) * STEP * 0.5
	_noise.seed = hash([seed_, 1]) & 0x7fffffff
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.045
	_noise.fractal_octaves = 2
	_noise2.seed = hash([seed_, 2]) & 0x7fffffff
	_noise2.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise2.frequency = 0.42
	_noise2.fractal_octaves = 2
	for s in l.streets:
		var ln: float = s.a.distance_to(s.b)
		_segs.append([s.a, (s.b - s.a) / ln, ln, s.rh, s.hw, s.gaps_l, s.gaps_r, s.open_a, s.open_b, s.get("alley", false), s.square])
	for b in l.buildings:
		if b.lift > 0.0:
			continue
		for e in 4:
			if b.kinds[e] == "party":
				continue
			var a: Vector2 = b.poly[e]
			var z: Vector2 = b.poly[(e + 1) % 4]
			var ln := a.distance_to(z)
			var doors := PackedVector2Array()
			var plan: Array = b.plan.get(e, [])
			for i in plan.size():
				if plan[i] != "win":
					doors.append(Vector2(ln * (i + 0.5) / plan.size(), ln / plan.size() * 0.5 if plan[i] in ["shop", "gate"] else 0.8))
			_walls.append([a, (z - a) / ln, ln, doors, float(b.seed % 997)])


static func base(x: float, z: float) -> float:
	return 0.22 * sin(x * 0.052 + 0.7) * cos(z * 0.047) + 0.10 * sin(z * 0.09 + x * 0.03)


func strip_count() -> int:
	return 24


func run_strip(i: int) -> Array:
	var z0 := n * i / strip_count()
	var z1 := n * (i + 1) / strip_count()
	return _region(0, z0, n, z1)


func join(strips: Array) -> void:
	for s: Array in strips:
		H.append_array(s[0])
		D.append_array(s[1])
		T.append_array(s[2])
		S.append_array(s[3])


func _region(ix0: int, iz0: int, ix1: int, iz1: int) -> Array:
	var w := ix1 - ix0
	var cnt := w * (iz1 - iz0)
	var fz0 := org + iz0 * STEP
	var fz1 := org + (iz1 - 1) * STEP
	var h := PackedFloat32Array()
	var dep := PackedFloat32Array()
	var tr := PackedFloat32Array()
	var sol := PackedFloat32Array()
	var re := PackedFloat32Array()     # distance beyond the road edge
	var rt := PackedFloat32Array()     # lateral offset inside the road
	var gp := PackedFloat32Array()     # bank factor
	h.resize(cnt); dep.resize(cnt); tr.resize(cnt); sol.resize(cnt); re.resize(cnt); rt.resize(cnt); gp.resize(cnt)
	re.fill(99.0)
	# buildings
	for b in lay.buildings:
		if b.lift > 0.0:
			continue
		_fill_poly(b.poly, b.wall_h + 2.0, sol, w, ix0, iz0, iz1)
	var fresh := PackedFloat32Array()  # trodden-ness from pedestrian lanes
	fresh.resize(cnt)
	# streets
	for s: Array in _segs:
		var a: Vector2 = s[0]
		var d: Vector2 = s[1]
		var ln: float = s[2]
		var rh: float = s[3]
		var b := a + d * ln
		var pad: float = rh + 1.7 if rh > 0.0 else s[4]
		if minf(a.y, b.y) - pad > fz1 or maxf(a.y, b.y) + pad < fz0:
			continue
		var x0 := clampi(int((minf(a.x, b.x) - pad - org) / STEP), ix0, ix1)
		var x1 := clampi(int((maxf(a.x, b.x) + pad - org) / STEP) + 2, ix0, ix1)
		var y0 := clampi(int((minf(a.y, b.y) - pad - org) / STEP), iz0, iz1)
		var y1 := clampi(int((maxf(a.y, b.y) + pad - org) / STEP) + 2, iz0, iz1)
		var gl: PackedFloat32Array = s[5]
		var gr: PackedFloat32Array = s[6]
		for iz in range(y0, y1):
			var pz := org + iz * STEP - a.y
			var idx := (iz - iz0) * w + x0 - ix0 - 1
			for ix in range(x0, x1):
				idx += 1
				var px := org + ix * STEP - a.x
				var u := px * d.x + pz * d.y
				var t := pz * d.x - px * d.y
				if rh > 0.0:
					var over := maxf(-u, u - ln)
					if (u < 0.0 and s[7]) or (u > ln and s[8]):
						continue
					var e := absf(t) - rh if over <= 0.0 else sqrt(over * over + t * t) - rh
					if e < re[idx] and e < 1.7:
						re[idx] = e
						rt[idx] = t
						if e > 0.0:
							var g := 1.0
							for q in (gr if t > 0.0 else gl):
								g = minf(g, smoothstep(0.75, 1.7, absf(u - q)))
							if s[7]: g *= smoothstep(1.0, 4.0, u)
							if s[8]: g *= smoothstep(1.0, 4.0, ln - u)
							gp[idx] = g if over <= 0.0 else 0.0
						else:
							gp[idx] = 0.0
				elif u > -0.5 and u < ln + 0.5 and absf(t) < pad:
					# a trodden path wanders down the middle of lanes
					var c := sin(u * 0.45 + a.x) * pad * 0.16
					var f := 1.0 - smoothstep(0.35, pad * 0.62, absf(t - c))
					fresh[idx] = maxf(fresh[idx], f * (0.62 if not s[10] else 0.42))
	# surface
	var i := -1
	for iz in range(iz0, iz1):
		var z := org + iz * STEP
		for ix in range(ix0, ix1):
			i += 1
			var x := org + ix * STEP
			var big := _noise.get_noise_2d(x, z)
			var sm := _noise2.get_noise_2d(x, z)
			var y := base(x, z)
			var e := re[i]
			if e < 98.0:
				if e <= 0.0:
					var t := absf(rt[i])
					var rut := 1.0 - smoothstep(0.10, 0.34, absf(t - 0.78 - big * 0.12))
					var edge := smoothstep(-0.7, 0.0, e)
					h[i] = y + 0.05 + 0.05 * (1.0 - rut) + sm * 0.022 + edge * 0.10
					dep[i] = 0.05 + 0.16 * (1.0 - rut) + edge * 0.2 + maxf(sm, 0.0) * 0.12
					tr[i] = 1.0 - edge * 0.25
				else:
					var g := gp[i]
					var k := clampf(e / 1.55, 0.0, 1.0)
					var prof := sin(PI * pow(k, 0.8))
					var bh := (0.74 + big * 0.30 + sm * 0.16) * g
					h[i] = y + 0.15 + 0.10 * k + prof * bh + sm * 0.03
					dep[i] = 0.35 + 0.65 * maxf(prof * g, 0.0)
					tr[i] = lerpf(0.75, 0.05, clampf(prof * g * 2.0, 0.0, 1.0)) * (1.0 - k * 0.35)
			else:
				var f := fresh[i]
				var path := clampf(f + (sm * 0.25 if f > 0.05 else 0.0) + maxf(big, 0.0) * 0.10, 0.0, 1.0)
				h[i] = y + 0.36 - path * 0.15 + big * 0.07 + sm * lerpf(0.035, 0.022, path)
				dep[i] = 0.9 - path * 0.45
				tr[i] = path * 0.9
	# drifts leaning on walls, dug out at doors and shop fronts
	for s: Array in _walls:
		var a: Vector2 = s[0]
		var d: Vector2 = s[1]
		var ln: float = s[2]
		var b := a + d * ln
		var pad := 1.5
		if minf(a.y, b.y) - pad > fz1 or maxf(a.y, b.y) + pad < fz0:
			continue
		var x0 := clampi(int((minf(a.x, b.x) - pad - org) / STEP), ix0, ix1)
		var x1 := clampi(int((maxf(a.x, b.x) + pad - org) / STEP) + 2, ix0, ix1)
		var y0 := clampi(int((minf(a.y, b.y) - pad - org) / STEP), iz0, iz1)
		var y1 := clampi(int((maxf(a.y, b.y) + pad - org) / STEP) + 2, iz0, iz1)
		var doors: PackedVector2Array = s[3]
		for iz in range(y0, y1):
			var pz := org + iz * STEP - a.y
			var idx := (iz - iz0) * w + x0 - ix0 - 1
			for ix in range(x0, x1):
				idx += 1
				var px := org + ix * STEP - a.x
				var u := px * d.x + pz * d.y
				var t := pz * d.x - px * d.y
				if t < -0.4 or t > pad or u < -0.35 or u > ln + 0.35:
					continue
				var g := 1.0
				for q in doors:
					g = minf(g, smoothstep(0.0, 0.7, absf(u - q.x) - q.y))
				var amp := 0.26 + 0.22 * sin(u * 0.8 + s[4]) + 0.10 * sin(u * 2.1 + s[4] * 2.0)
				var k := exp(-pow(maxf(t, 0.0) / 0.55, 1.6))
				var add := maxf(amp, 0.05) * k * g
				h[idx] = maxf(h[idx], h[idx] * (1.0 - k) + (h[idx] + add) * k)
				if k > 0.2 and g > 0.2:
					dep[idx] = maxf(dep[idx], 0.9 * k)
					tr[idx] *= 1.0 - 0.8 * k * g
				elif g < 0.5 and t < 1.2:
					tr[idx] = maxf(tr[idx], 0.55)
	for s in lay.stamps:
		var a: Vector2 = s.a
		var b: Vector2 = s.b
		var r: float = s.r
		if minf(a.y, b.y) - r > fz1 or maxf(a.y, b.y) + r < fz0:
			continue
		var ln := a.distance_to(b)
		var d := (b - a) / ln if ln > 0.01 else Vector2.RIGHT
		var x0 := clampi(int((minf(a.x, b.x) - r - org) / STEP), ix0, ix1)
		var x1 := clampi(int((maxf(a.x, b.x) + r - org) / STEP) + 2, ix0, ix1)
		var y0 := clampi(int((minf(a.y, b.y) - r - org) / STEP), iz0, iz1)
		var y1 := clampi(int((maxf(a.y, b.y) + r - org) / STEP) + 2, iz0, iz1)
		var steep: bool = s.g == 1.0
		for iz in range(y0, y1):
			for ix in range(x0, x1):
				var p := Vector2(org + ix * STEP, org + iz * STEP) - a
				var u := clampf(p.dot(d), 0.0, ln)
				var q := (p - d * u).length() / r
				if q >= 1.0:
					continue
				var idx := (iz - iz0) * w + ix - ix0
				var k := 1.0 - q * q
				k = smoothstep(0.0, 0.62, k) if steep else k * k * (3.0 - 2.0 * k)
				var y := base(p.x + a.x, p.y + a.y) + 0.2
				if s.h > 0.6:
					var hh: float = s.h * (1.0 + _noise2.get_noise_2d(p.x + a.x + 40.0, p.y + a.y) * 0.16)
					h[idx] = maxf(h[idx], lerpf(h[idx], y + hh, k))
				elif s.g == 2.0:     # around cars: snow ploughed against the sides, never over the wheels' height
					h[idx] = lerpf(h[idx], y + s.h, k)
				else:
					h[idx] += s.h * k
				dep[idx] = maxf(dep[idx], k)
				tr[idx] *= 1.0 - k * 0.9
	# park mound
	var pc: Vector2 = lay.park.c
	var pr: float = lay.park.mound_r
	if pc.y - pr < fz1 and pc.y + pr > fz0:
		for iz in range(clampi(int((pc.y - pr - org) / STEP), iz0, iz1), clampi(int((pc.y + pr - org) / STEP) + 2, iz0, iz1)):
			for ix in range(clampi(int((pc.x - pr - org) / STEP), ix0, ix1), clampi(int((pc.x + pr - org) / STEP) + 2, ix0, ix1)):
				var dd := Vector2(org + ix * STEP - pc.x, org + iz * STEP - pc.y).length()
				var k := 1.0 - smoothstep(lay.park.top_r, pr, dd)
				var idx := (iz - iz0) * w + ix - ix0
				h[idx] = lerpf(h[idx], base(pc.x, pc.y) + 0.3 + lay.park.h + _noise2.get_noise_2d(ix, iz) * 0.015, k)
				tr[idx] = lerpf(tr[idx], 0.35, k) if dd < 3.0 else tr[idx]
	for f in lay.flats:
		var p: Vector2 = f.p
		var r: float = f.r
		if p.y - r < fz1 and p.y + r > fz0:
			var y := base(p.x, p.y) + 0.36
			for iz in range(clampi(int((p.y - r - org) / STEP), iz0, iz1), clampi(int((p.y + r - org) / STEP) + 2, iz0, iz1)):
				for ix in range(clampi(int((p.x - r - org) / STEP), ix0, ix1), clampi(int((p.x + r - org) / STEP) + 2, ix0, ix1)):
					var dd := Vector2(org + ix * STEP - p.x, org + iz * STEP - p.y).length()
					var k := 1.0 - smoothstep(r * 0.72, r, dd)
					var idx := (iz - iz0) * w + ix - ix0
					h[idx] = lerpf(h[idx], y + _noise.get_noise_2d(ix * 0.9, iz * 0.9) * 0.025, k)
					dep[idx] = lerpf(dep[idx], 1.0, k)
					tr[idx] = lerpf(tr[idx], 0.02, k)
	var db := PackedByteArray()
	var tb := PackedByteArray()
	db.resize(cnt)
	tb.resize(cnt)
	for j in cnt:
		db[j] = int(clampf(dep[j], 0.0, 1.0) * 255.0)
		tb[j] = int(clampf(tr[j], 0.0, 1.0) * 255.0)
	return [h, db, tb, sol]


## Scanline fill of a convex polygon.
func _fill_poly(p: PackedVector2Array, v: float, out: PackedFloat32Array, w: int, ix0: int, iz0: int, iz1: int) -> void:
	var lo := INF
	var hi := -INF
	for q in p:
		lo = minf(lo, q.y)
		hi = maxf(hi, q.y)
	for iz in range(maxi(iz0, ceili((lo - org) / STEP)), mini(iz1, int((hi - org) / STEP) + 1)):
		var z := org + iz * STEP
		var a := INF
		var b := -INF
		for i in p.size():
			var u := p[i]
			var t := p[(i + 1) % p.size()]
			if (u.y <= z) != (t.y <= z):
				var x := u.x + (t.x - u.x) * (z - u.y) / (t.y - u.y)
				a = minf(a, x)
				b = maxf(b, x)
		for ix in range(maxi(ix0, ceili((a - org) / STEP)), mini(ix0 + w, int((b - org) / STEP) + 1)):
			out[(iz - iz0) * w + ix - ix0] = v


func height(x: float, z: float) -> float:
	var fx := clampf((x - org) / STEP, 0.0, n - 1.001)
	var fz := clampf((z - org) / STEP, 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	fx -= ix
	fz -= iz
	var i := iz * n + ix
	# same diagonal as the render mesh and Jolt's height field
	if fx + fz < 1.0:
		return H[i] + (H[i + 1] - H[i]) * fx + (H[i + n] - H[i]) * fz
	return H[i + n + 1] + (H[i + n] - H[i + n + 1]) * (1.0 - fx) + (H[i + 1] - H[i + n + 1]) * (1.0 - fz)


func sample(arr: PackedByteArray, x: float, z: float) -> float:
	var ix := clampi(roundi((x - org) / STEP), 0, n - 1)
	var iz := clampi(roundi((z - org) / STEP), 0, n - 1)
	return arr[iz * n + ix] / 255.0


func solid(x: float, z: float) -> float:
	var ix := roundi((x - org) / STEP)
	var iz := roundi((z - org) / STEP)
	if ix < 0 or iz < 0 or ix >= n or iz >= n:
		return 14.0
	return S[iz * n + ix]


func chunks() -> int:
	return (n - 1) / CHUNK


## Mesh for one ground chunk; null when everything is under buildings. ao: Callable-free baked sky data.
func chunk_mesh(cx: int, cz: int, bake: WorldLightBake) -> ArrayMesh:
	var m := CHUNK + 1
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	V.resize(m * m + 4 * m)
	N.resize(V.size())
	C.resize(V.size())
	var open := PackedByteArray()
	open.resize(m * m)
	var any := false
	var i := -1
	for z in m:
		var gz := z0 + z
		var row := gz * n
		var up := (gz - 1 if gz > 0 else gz) * n
		var dn := (gz + 1 if gz < n - 1 else gz) * n
		for x in m:
			i += 1
			var gx := x0 + x
			var j := row + gx
			var hh := H[j]
			var l := gx - 1 if gx > 0 else gx
			var rr := gx + 1 if gx < n - 1 else gx
			var hl := H[row + l]
			var hr := H[row + rr]
			var hu := H[up + gx]
			var hd := H[dn + gx]
			var px := org + gx * STEP
			var pz := org + gz * STEP
			V[i] = Vector3(px, hh, pz)
			N[i] = Vector3(hl - hr, 2.0 * STEP, hu - hd).normalized()
			var free := S[j] <= 0.0
			if free:
				open[i] = 1
				any = true
			# concave spots (foot of banks, drifts, heaps) receive less sky
			var curv := (hl + hr + hu + hd) * 0.25 - hh
			var ao := clampf(1.0 - maxf(curv, 0.0) * 3.2 + maxf(-curv, 0.0) * 0.6, 0.45, 1.0) * lerpf(0.35, 1.0, bake.sky_at(px, pz))
			C[i] = Color(D[j] / 255.0, T[j] / 255.0, ao, bake.glow_at(px, pz))
	if not any:
		return null
	var lods: Array[PackedInt32Array] = []
	for lv in 3:
		var st := 1 << (lv * 1 + (1 if lv == 2 else 0))   # 1, 2, 8
		var idx := PackedInt32Array()
		for z in range(0, CHUNK, st):
			for x in range(0, CHUNK, st):
				var a := z * m + x
				var b := a + st
				var c := a + st * m
				var d := c + st
				if st < 8:
					if open[a] + open[b] + open[c] + open[d] == 0:
						continue
				else:
					var ok := false
					for q in 5:
						for w in 5:
							if open[a + q * 2 * m + w * 2]:
								ok = true
					if not ok:
						continue
				idx.append(a); idx.append(b); idx.append(c)
				idx.append(b); idx.append(d); idx.append(c)
		lods.append(idx)
	# skirts hide cracks between neighbours at different LODs
	var s := m * m
	for side in 4:
		for t in m:
			var j: int = [t, (m - 1) * m + t, t * m, t * m + m - 1][side]
			V[s + t] = V[j] - Vector3(0, 0.25, 0)
			N[s + t] = N[j]
			C[s + t] = C[j]
		for lv in 3:
			var st: int = [1, 2, 8][lv]
			var idx: PackedInt32Array = lods[lv]
			for t in range(0, CHUNK, st):
				var a: int = [t, (m - 1) * m + t, t * m, t * m + m - 1][side]
				var b: int = [t + st, (m - 1) * m + t + st, (t + st) * m, (t + st) * m + m - 1][side]
				if open[a] + open[b] == 0:
					continue
				var fl := side == 1 or side == 2
				if fl:
					idx.append(a); idx.append(b); idx.append(s + t); idx.append(b); idx.append(s + t + st); idx.append(s + t)
				else:
					idx.append(b); idx.append(a); idx.append(s + t); idx.append(b); idx.append(s + t); idx.append(s + t + st)
			lods[lv] = idx
		s += m
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_INDEX] = lods[0]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {0.045: lods[1], 0.16: lods[2]})
	return mesh
