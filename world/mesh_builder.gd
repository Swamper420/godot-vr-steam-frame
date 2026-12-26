class_name WorldMeshBuilder
extends RefCounted
## Accumulates the merged geometry of one chunk. Quads carry a detail class (0 always, 1 dropped far away,
## 2 only near) from which three index lists over the same vertices are made, so Godot's per-instance mesh
## LOD works on procedural geometry without extra draw calls.

enum { PLASTER, PLASTER_WORN, PLASTER_ROUGH, BRICK, BRICK_OLD, BRICK_DARK, BRICK_PALE, ASHLAR, SANDSTONE, TRIM,
	RUBBLE, ROOF_CLAY, ROOF_SLATE, WOOD, PLANKS, METAL, SHUTTER, COBBLE, SNOW, SNOW_ROUGH, BARK, FIR, SIGNS, FABRIC }
const TILE := [2.0, 2.4, 2.2, 1.7, 1.4, 2.4, 2.0, 2.0, 2.6, 2.0, 2.0, 2.6, 1.7, 1.0, 1.6, 2.5, 2.0, 2.0, 2.0, 2.0, 1.0, 1.0, 1.0, 1.0]

var V := PackedVector3Array()
var N := PackedVector3Array()
var UV := PackedVector2Array()
var C := PackedColorArray()
var K := PackedFloat32Array()
var E: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]  # detail 0, 1, 2
var P: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]  # prop lod 0, 1, 2
# state
var det := 0
var col := Color.WHITE
var k := 0.0
var sc := 0.5      # 1 / tile size
# facade frame
var o := Vector3.ZERO
var r := Vector3.RIGHT
var n := Vector3.BACK


func mat(layer: int, tint := Color.WHITE, snow := 0.8, emi := 0.0, flags := 0) -> void:
	k = float(layer | roundi(snow * 15.0) << 6 | roundi(emi * 31.0) << 10 | flags << 15)
	sc = 1.0 / TILE[layer]
	col = tint


func frame(origin: Vector3, right: Vector3, normal: Vector3) -> void:
	o = origin
	r = right
	n = normal


## Corners as seen from the front: bottom left, bottom right, top right, top left. uv rect in tiles.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, nn: Vector3, u0: float, v0: float, u1: float, v1: float) -> void:
	var i := V.size()
	V.append(a); V.append(b); V.append(c); V.append(d)
	N.append(nn); N.append(nn); N.append(nn); N.append(nn)
	UV.append(Vector2(u0, v0)); UV.append(Vector2(u1, v0)); UV.append(Vector2(u1, v1)); UV.append(Vector2(u0, v1))
	C.append(col); C.append(col); C.append(col); C.append(col)
	K.append(k); K.append(k); K.append(k); K.append(k)
	var e := E[det]
	e.append(i); e.append(i + 2); e.append(i + 1); e.append(i); e.append(i + 3); e.append(i + 2)


## Quad with metric UVs (u along a->b, v down from a->d).
func mquad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, nn: Vector3) -> void:
	quad(a, b, c, d, nn, 0.0, 0.0, a.distance_to(b) * sc, -a.distance_to(d) * sc)


func tri(a: Vector3, b: Vector3, c: Vector3, nn: Vector3, ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	var i := V.size()
	V.append(a); V.append(b); V.append(c)
	N.append(nn); N.append(nn); N.append(nn)
	UV.append(ua); UV.append(ub); UV.append(uc)
	C.append(col); C.append(col); C.append(col)
	K.append(k); K.append(k); K.append(k)
	var e := E[det]
	e.append(i); e.append(i + 2); e.append(i + 1)


## Vertical rectangle on the current facade frame, z metres in front of the wall. UVs continue across the wall.
func wall(x0: float, x1: float, y0: float, y1: float, z := 0.0) -> void:
	if x1 - x0 < 0.005 or y1 - y0 < 0.005:
		return
	var p := o + n * z
	var a := p + r * x0
	var b := p + r * x1
	quad(Vector3(a.x, p.y + y0, a.z), Vector3(b.x, p.y + y0, b.z), Vector3(b.x, p.y + y1, b.z), Vector3(a.x, p.y + y1, a.z),
		n, x0 * sc, -y0 * sc, x1 * sc, -y1 * sc)


## Box on the facade frame: x along the wall, y up, z out of the wall. sides: 1 front 2 left 4 right 8 top 16 bottom 32 back
func fbox(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, sides := 31) -> void:
	var up0 := Vector3(0, y0, 0)
	var up1 := Vector3(0, y1, 0)
	var a0 := o + r * x0 + n * z0
	var b0 := o + r * x1 + n * z0
	var a1 := o + r * x0 + n * z1
	var b1 := o + r * x1 + n * z1
	var w := (x1 - x0) * sc
	var h := (y1 - y0) * sc
	var dp := (z1 - z0) * sc
	if sides & 1:
		quad(a1 + up0, b1 + up0, b1 + up1, a1 + up1, n, x0 * sc, -y0 * sc, x1 * sc, -y1 * sc)
	if sides & 2:
		quad(a0 + up0, a1 + up0, a1 + up1, a0 + up1, -r, 0, 0, dp, -h)
	if sides & 4:
		quad(b1 + up0, b0 + up0, b0 + up1, b1 + up1, r, 0, 0, dp, -h)
	if sides & 8:
		quad(a1 + up1, b1 + up1, b0 + up1, a0 + up1, Vector3.UP, 0, 0, w, -dp)
	if sides & 16:
		quad(a0 + up0, b0 + up0, b1 + up0, a1 + up0, Vector3.DOWN, 0, 0, w, -dp)
	if sides & 32:
		quad(b0 + up0, a0 + up0, a0 + up1, b0 + up1, -n, 0, 0, w, -h)


## Free box: centre of the bottom face, yaw frame given by r/n.
func box(c: Vector3, right: Vector3, fwd: Vector3, sx: float, sy: float, sz: float, sides := 47) -> void:
	var so := o
	var sr := r
	var sn := n
	o = c
	r = right
	n = fwd
	fbox(-sx * 0.5, sx * 0.5, 0, sy, -sz * 0.5, sz * 0.5, sides)
	o = so
	r = sr
	n = sn


## Rounded snow lying on a ledge of the facade frame: a pillow with a soft front lip.
func snow_ledge(x0: float, x1: float, y: float, z0: float, z1: float, t: float, ends := true) -> void:
	var sk := k
	var sco := col
	var ssc := sc
	mat(SNOW)
	var d := z1 - z0
	var i := V.size()
	var w := x1 - x0
	var prof := [[z1 + 0.015, 0.0, 0.35, 0.94], [z1 + 0.01, t * 0.6, 0.75, 0.66], [z1 - minf(d * 0.35, 0.07), t * 0.97, 0.25, 0.97], [z0, t * 1.08, 0.05, 1.0]]
	var cols := 2 if w < 1.6 else 4
	for c in cols + 1:
		var f := float(c) / cols
		var x := x0 + w * f
		var endk := 0.55 if ends and (c == 0 or c == cols) else 1.0 + 0.25 * sin(x * 5.1 + o.x * 3.0 + y)
		var tilt := (-0.6 if c == 0 else 0.6) if ends and (c == 0 or c == cols) else 0.0
		for q: Array in prof:
			V.append(o + r * x + n * float(q[0]) + Vector3(0, y + float(q[1]) * endk, 0))
			N.append((n * float(q[2]) + Vector3(0, q[3], 0) + r * tilt).normalized())
			UV.append(Vector2(x, float(q[0])) * 0.5)
			C.append(col)
			K.append(k)
	var e := E[det]
	for c in cols:
		for q in 3:
			var a := i + c * 4 + q
			e.append(a); e.append(a + 1); e.append(a + 5); e.append(a); e.append(a + 5); e.append(a + 4)
	k = sk
	col = sco
	sc = ssc


## Tapered prism between two points (posts, beams, wires, icicles when r1 = 0).
func strut(a: Vector3, b: Vector3, r0: float, r1: float, sides := 4, spin := 0.0) -> void:
	var d := (b - a)
	var l := d.length()
	if l < 0.001:
		return
	d /= l
	var x := d.cross(Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT).normalized()
	var y := d.cross(x)
	var i := V.size()
	for s in sides + 1:
		var an := TAU * s / sides + spin
		var q := x * cos(an) + y * sin(an)
		V.append(a + q * r0); V.append(b + q * r1)
		N.append(q); N.append(q)
		var u := float(s) / sides * TAU * r0 * sc
		UV.append(Vector2(u, 0)); UV.append(Vector2(u, l * sc))
		C.append(col); C.append(col)
		K.append(k); K.append(k)
	var e := E[det]
	for s in sides:
		var q := i + s * 2
		e.append(q); e.append(q + 1); e.append(q + 3)
		if r0 > 0.0:
			e.append(q); e.append(q + 3); e.append(q + 2)


## Smooth grid surface. pts is rows * cols, front face = clockwise when u runs right and v runs down.
func grid(pts: PackedVector3Array, cols: int, uvs := 0.5, flip := false) -> void:
	var rows := pts.size() / cols
	var i := V.size()
	V.append_array(pts)
	var f := -1.0 if flip else 1.0
	for y in rows:
		for x in cols:
			var j := y * cols + x
			var du := pts[j + 1 if x < cols - 1 else j] - pts[j - 1 if x > 0 else j]
			var dv := pts[j + cols if y < rows - 1 else j] - pts[j - cols if y > 0 else j]
			var nn := dv.cross(du).normalized() * f
			N.append(nn if nn != Vector3.ZERO else Vector3.UP)
			var p := pts[j]
			UV.append(Vector2(p.x, p.z) * uvs)
			C.append(col)
			K.append(k)
	var e := E[det]
	for y in rows - 1:
		for x in cols - 1:
			var a := i + y * cols + x
			if flip:
				e.append(a); e.append(a + cols + 1); e.append(a + 1); e.append(a); e.append(a + cols); e.append(a + cols + 1)
			else:
				e.append(a); e.append(a + 1); e.append(a + cols + 1); e.append(a); e.append(a + cols + 1); e.append(a + cols)


## Stamps a prop from the library (see assets/pipeline). lod_shift 1 skips the most detailed version.
func prop(p: Dictionary, x: Transform3D, lod_shift := 0, tint := Color.WHITE) -> void:
	var b := V.size()
	V.append_array(x * (p.v as PackedVector3Array))
	N.append_array(Transform3D(x.basis.orthonormalized(), Vector3.ZERO) * (p.n as PackedVector3Array))
	UV.append_array(p.uv)
	if tint == Color.WHITE:
		C.append_array(p.c)
	else:
		for c: Color in p.c as PackedColorArray:
			C.append(c * tint)
	K.append_array(p.k)
	for l in 3:
		var src: PackedInt32Array = p.lods[mini(l + lod_shift, 2)]
		var dst := P[l]
		var at := dst.size()
		dst.resize(at + src.size())
		for i in src:
			dst[at] = i + b
			at += 1


## Heavy: call from a worker thread. Returns null when empty.
func commit(edge1: float, edge2: float) -> ArrayMesh:
	if V.is_empty():
		return null
	var l0 := E[0] + E[1] + E[2] + P[0]
	var l1 := E[0] + E[1] + P[1]
	var l2 := E[0] + P[2]
	if l0.is_empty():
		return null
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_TEX_UV] = UV
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_CUSTOM0] = K
	a[Mesh.ARRAY_INDEX] = l0
	var lods := {}
	if l1.size() > 0 and l1.size() < l0.size():
		lods[edge1] = l1
	if l2.size() > 0 and l2.size() < l1.size():
		lods[edge2] = l2
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods, Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return m
