class_name WorldWindowBuilder
extends RefCounted
## Merged glass of one chunk (window.gdshader). Four vertices per pane, whatever is behind it.

var V := PackedVector3Array()
var N := PackedVector3Array()
var UV := PackedVector2Array()
var C := PackedColorArray()
var K := PackedFloat32Array()
var I := PackedInt32Array()

const WARM := [Color(1.0, 0.74, 0.46), Color(1.0, 0.66, 0.36), Color(1.0, 0.82, 0.60), Color(1.0, 0.70, 0.40), Color(0.80, 0.90, 1.0)]


static func light(h: float, lit_share: float) -> Color:
	## h uniform 0..1 -> tint + brightness in alpha
	if h > lit_share:
		return Color(1, 0.8, 0.6, 0.0)
	var q := h / lit_share
	var c: Color = WARM[int(q * 24.99) % 5 if fmod(q * 97.0, 1.0) > 0.12 else 4]
	c.a = 0.55 + 0.6 * fmod(q * 31.0, 1.0)
	return c


func pane(a: Vector3, r: Vector3, n: Vector3, w: float, h: float, seed_: float, kind: int, light_: Color) -> void:
	## a = lower left corner seen from outside
	var i := V.size()
	var up := Vector3(0, h, 0)
	V.append(a); V.append(a + r * w); V.append(a + r * w + up); V.append(a + up)
	UV.append(Vector2(0, 0)); UV.append(Vector2(w, 0)); UV.append(Vector2(w, h)); UV.append(Vector2(0, h))
	for q in 4:
		N.append(n)
		C.append(light_)
		K.append(w); K.append(h); K.append(seed_); K.append(kind)
	I.append(i); I.append(i + 2); I.append(i + 1); I.append(i); I.append(i + 3); I.append(i + 2)


func commit() -> ArrayMesh:
	if V.is_empty():
		return null
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = V
	a[Mesh.ARRAY_NORMAL] = N
	a[Mesh.ARRAY_TEX_UV] = UV
	a[Mesh.ARRAY_COLOR] = C
	a[Mesh.ARRAY_CUSTOM0] = K
	a[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return m
