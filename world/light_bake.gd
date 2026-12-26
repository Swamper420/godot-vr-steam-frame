class_name WorldLightBake
extends RefCounted
## Bakes street lamps, shop windows, strings and sky visibility into two small 3D textures.
## Texture axes: x = world x, y = world z, depth = height.

const CELL := 1.25
const LEVEL := 1.4
const LEVELS := 10
const RANGE := 17.0        # same falloff as Atmosphere's lamp map and omni lights
const DECAY := 1.15
const EMAX := 4.0

var ter: WorldTerrain
var n := 0
var org := 0.0             # world position of texel centre 0
var lights: Array = []     # [x, y, z, strength, range, is_lamp, dir: Vector2]
var sky := PackedFloat32Array()    # coarse (every 2nd cell) sky visibility, per level: [lv * cn * cn + z * cn + x]
var cn := 0
var glow0 := PackedFloat32Array()  # ground level irradiance from windows etc
var sky0 := PackedFloat32Array()
var bytes_a: Array[PackedByteArray] = []
var bytes_b: Array[PackedByteArray] = []
const DIRS := 8
const DIST := [1.3, 2.6, 4.5, 7.0, 11.0, 17.0, 26.0]


func setup(t: WorldTerrain, lay: WorldLayout) -> void:
	ter = t
	n = ceili((t.n - 1) * WorldTerrain.STEP / CELL)
	n += n & 1
	org = -(n - 1) * CELL * 0.5
	cn = n / 2
	for l in lay.lamps:
		var p: Vector2 = l.p
		var y: float = t.height(p.x, p.y) + l.h
		l.y = y
		lights.append([p.x, y, p.y, 0.82 + 0.36 * fposmod(p.x * 0.713 + p.y * 1.117, 1.0), RANGE, true, Vector2.ZERO])
	for g in lay.glows:
		var p: Vector2 = g.p
		lights.append([p.x, WorldTerrain.base(p.x, p.y) + 0.25 + g.h, p.y, g.e, g.r, false, g.get("d", Vector2.ZERO)])


func sky_tasks() -> int:
	return 12


func run_sky(i: int) -> PackedFloat32Array:
	## rows [cn*i/12, cn*(i+1)/12), result ordered row, col, level
	var out := PackedFloat32Array()
	var dx := PackedFloat32Array()
	var dz := PackedFloat32Array()
	for d in DIRS:
		dx.append(cos(TAU * (d + 0.5) / DIRS))
		dz.append(sin(TAU * (d + 0.5) / DIRS))
	var acc := PackedFloat32Array()
	acc.resize(LEVELS)
	for z in range(cn * i / sky_tasks(), cn * (i + 1) / sky_tasks()):
		var pz := org + (z * 2 + 0.5) * CELL
		for x in cn:
			var px := org + (x * 2 + 0.5) * CELL
			var here := ter.solid(px, pz)
			acc.fill(0.0)
			for d in DIRS:
				var hz := PackedFloat32Array()
				var ds := PackedFloat32Array()
				var last := 0.0
				for r: float in DIST:
					var s := ter.solid(px + dx[d] * r, pz + dz[d] * r)
					if s > last:          # only rising edges matter
						hz.append(s)
						ds.append(r)
						last = s
				for lv in LEVELS:
					var y := lv * LEVEL + 0.35
					if here > y:
						continue
					var tn := 0.0
					for q in hz.size():
						tn = maxf(tn, (hz[q] - y) / ds[q])
					acc[lv] += 1.0 - 0.92 * tn / sqrt(1.0 + tn * tn)
			for lv in LEVELS:
				out.append(-1.0 if here > lv * LEVEL + 0.35 else acc[lv] / DIRS)
	return out


func join_sky(parts: Array) -> void:
	var raw := PackedFloat32Array()
	for p: PackedFloat32Array in parts:
		raw.append_array(p)
	# grow outdoor values into walls so filtering never pulls indoor darkness onto facades
	sky = raw.duplicate()
	for z in cn:
		for x in cn:
			var i := (z * cn + x) * LEVELS
			for lv in LEVELS:
				if raw[i + lv] >= 0.0:
					break
				var s := 0.0
				var c := 0
				for q: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var xx := x + q.x
					var zz := z + q.y
					if xx >= 0 and zz >= 0 and xx < cn and zz < cn:
						var v := raw[(zz * cn + xx) * LEVELS + lv]
						if v >= 0.0:
							s += v
							c += 1
				sky[i + lv] = s / c if c else 0.35


func light_tasks() -> int:
	return 14


func run_light(ti: int) -> Array:
	var z0 := n * ti / light_tasks()
	var z1 := n * (ti + 1) / light_tasks()
	var rows := z1 - z0
	var lay := rows * n
	var el := PackedFloat32Array()
	var eg := PackedFloat32Array()
	var ex := PackedFloat32Array()
	var ey := PackedFloat32Array()
	var ez := PackedFloat32Array()
	for a: PackedFloat32Array in [el, eg, ex, ey, ez]:
		a.resize(lay * LEVELS)
	var inside := PackedFloat32Array()
	inside.resize(lay)
	for z in rows:
		for x in n:
			inside[z * n + x] = ter.solid(org + x * CELL, org + (z + z0) * CELL)
	for l: Array in lights:
		var lx: float = l[0]
		var ly: float = l[1]
		var lz: float = l[2]
		var st: float = l[3]
		var rg: float = l[4]
		var lamp: bool = l[5]
		var fd: Vector2 = l[6]
		var reach := 14.0 if lamp else rg
		var cz0 := maxi(z0, ceili((lz - reach - org) / CELL))
		var cz1 := mini(z1 - 1, floori((lz + reach - org) / CELL))
		var cx0 := maxi(0, ceili((lx - reach - org) / CELL))
		var cx1 := mini(n - 1, floori((lx + reach - org) / CELL))
		for z in range(cz0, cz1 + 1):
			var dz := lz - (org + z * CELL)
			for x in range(cx0, cx1 + 1):
				var c := (z - z0) * n + x
				var ins := inside[c]
				if ins > (LEVELS - 1) * LEVEL:
					continue
				var dx := lx - (org + x * CELL)
				var hd2 := dx * dx + dz * dz
				if hd2 > reach * reach:
					continue
				var hd := sqrt(hd2)
				var face := 1.0
				if fd != Vector2.ZERO:
					face = 0.35 + 0.65 * clampf(-(dx * fd.x + dz * fd.y) / maxf(hd, 0.3) + 0.35, 0.0, 1.0)
				var ymin := -99.0        # lowest height this column sees the lamp at
				if lamp and hd > 1.5:
					var steps := int(hd / 1.1)
					for s in range(1, steps + 1):
						var t := (s - 0.4) / steps
						if t > 0.94:
							break
						var b := ter.solid(lx - dx * t, lz - dz * t)
						if b > 0.0:
							ymin = maxf(ymin, ly + (b - ly) / t)
							if ymin > 30.0:
								break
				if ymin > LEVELS * LEVEL:
					continue
				for lv in LEVELS:
					var y := lv * LEVEL + 0.35
					if y < ins or y < ymin:
						continue
					var dy := ly - y
					var d := sqrt(hd2 + dy * dy)
					if d >= rg:
						continue
					var nd := d / rg
					nd *= nd
					nd = 1.0 - nd * nd
					var e := nd * nd * pow(maxf(d, 0.45), -DECAY) * st * face
					var i := c * LEVELS + lv
					if lamp:
						el[i] += e
					else:
						eg[i] += e
					e /= maxf(d, 0.1)
					ex[i] += dx * e
					ey[i] += dy * e
					ez[i] += dz * e
	return [z0, rows, el, eg, ex, ey, ez, inside]


func join_light(parts: Array) -> void:
	var el := PackedFloat32Array()
	var eg := PackedFloat32Array()
	var ex := PackedFloat32Array()
	var ey := PackedFloat32Array()
	var ez := PackedFloat32Array()
	var ins := PackedFloat32Array()
	for p: Array in parts:
		el.append_array(p[2]); eg.append_array(p[3]); ex.append_array(p[4]); ey.append_array(p[5]); ez.append_array(p[6]); ins.append_array(p[7])
	_el = el; _eg = eg; _ex = ex; _ey = ey; _ez = ez; _ins = ins


var _el: PackedFloat32Array
var _eg: PackedFloat32Array
var _ex: PackedFloat32Array
var _ey: PackedFloat32Array
var _ez: PackedFloat32Array
var _ins: PackedFloat32Array


## One task per level: dilate into walls and encode.
func run_encode(lv: int) -> Array:
	var a := PackedByteArray()
	var b := PackedByteArray()
	a.resize(n * n * 4)
	b.resize(n * n * 4)
	var g0 := PackedFloat32Array()
	var s0 := PackedFloat32Array()
	if lv == 0:
		g0.resize(n * n)
		s0.resize(n * n)
	var y := lv * LEVEL + 0.35
	var nb := PackedInt32Array([1, -1, n, -n, n + 1, n - 1, -n + 1, -n - 1])
	for z in n:
		var fz := clampf((z - 0.5) * 0.5, 0.0, cn - 1.001)
		var iz := int(fz)
		fz -= iz
		for x in n:
			var c := z * n + x
			var i := c * LEVELS + lv
			var l := _el[i]
			var g := _eg[i]
			var dx := _ex[i]
			var dy := _ey[i]
			var dz := _ez[i]
			if y < _ins[c] and x > 0 and z > 0 and x < n - 1 and z < n - 1:
				var cnt := 0
				for q in nb:
					if y >= _ins[c + q]:
						var j := (c + q) * LEVELS + lv
						l += _el[j]; g += _eg[j]; dx += _ex[j]; dy += _ey[j]; dz += _ez[j]
						cnt += 1
				if cnt > 1:
					var k := 1.0 / cnt
					l *= k; g *= k; dx *= k; dy *= k; dz *= k
			var fx := clampf((x - 0.5) * 0.5, 0.0, cn - 1.001)
			var ix := int(fx)
			fx -= ix
			var q := (iz * cn + ix) * LEVELS + lv
			var s := lerpf(lerpf(sky[q], sky[q + LEVELS], fx), lerpf(sky[q + cn * LEVELS], sky[q + (cn + 1) * LEVELS], fx), fz)
			var o := c * 4
			a[o] = int(sqrt(clampf(l / EMAX, 0.0, 1.0)) * 255.0)
			a[o + 1] = int(sqrt(clampf(g / EMAX, 0.0, 1.0)) * 255.0)
			a[o + 2] = 0
			a[o + 3] = int(clampf(s, 0.0, 1.0) * 255.0)
			var inv := 1.0 / maxf(l + g, 0.0001)
			b[o] = int(clampf(dx * inv * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			b[o + 1] = int(clampf(dy * inv * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			b[o + 2] = int(clampf(dz * inv * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			b[o + 3] = 255
			if lv == 0:
				g0[c] = g
				s0[c] = s
	return [a, b, g0, s0]


func join_encode(parts: Array) -> void:
	glow0 = parts[0][2]
	sky0 = parts[0][3]
	for p: Array in parts:
		bytes_a.append(p[0])
		bytes_b.append(p[1])
	_el = PackedFloat32Array(); _eg = _el; _ex = _el; _ey = _el; _ez = _el; _ins = _el
	sky = _el


func texture(b: Array[PackedByteArray]) -> ImageTexture3D:
	var imgs: Array[Image] = []
	for p in b:
		imgs.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, p))
	var t := ImageTexture3D.new()
	t.create(Image.FORMAT_RGBA8, n, n, LEVELS, false, imgs)
	return t


func origin() -> Vector3:
	return Vector3(org - CELL * 0.5, 0.35 - LEVEL * 0.5, org - CELL * 0.5)


func inv_size() -> Vector3:
	return Vector3(1.0 / (n * CELL), 1.0 / (LEVELS * LEVEL), 1.0 / (n * CELL))


func _bil(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x - org) / CELL, 0.0, n - 1.001)
	var fz := clampf((z - org) / CELL, 0.0, n - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	fx -= ix
	fz -= iz
	var i := iz * n + ix
	return lerpf(lerpf(arr[i], arr[i + 1], fx), lerpf(arr[i + n], arr[i + n + 1], fx), fz)


func sky_at(x: float, z: float) -> float:
	return _bil(sky0, x, z)


func glow_at(x: float, z: float) -> float:
	return clampf(_bil(glow0, x, z), 0.0, 1.0)
