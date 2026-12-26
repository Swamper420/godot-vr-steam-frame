extends Node3D
## Stand-in for world/: a street, a square, drifts, posts and boxes. Same API subset as the contract.
signal generated
var _done := false
var _lamps := PackedVector3Array()
var noise := FastNoiseLite.new()

func is_generated() -> bool: return _done
func bounds() -> AABB: return AABB(Vector3(-40, -1, -40), Vector3(80, 20, 80))
func lamp_positions() -> PackedVector3Array: return _lamps
func is_snow(_p: Vector3) -> bool: return true
func spawn_points(k: String) -> Array[Transform3D]:
	return [Transform3D(Basis.IDENTITY, Vector3(0, 0, 0))] if k in ["player", "hill"] else ([] as Array[Transform3D])

func street(x: float, z: float) -> float:   # 1 in the middle of the trodden street
	return 1.0 - smoothstep(1.6, 3.4, absf(x + sin(z * 0.12) * 0.5))

func ground_height(x: float, z: float) -> float:
	var h := noise.get_noise_2d(x, z) * 0.22 + 0.10
	var wall := minf(absf(x + 9.0), absf(x - 9.0))
	h += 0.65 * exp(-wall * wall * 0.9) * (0.7 + noise.get_noise_2d(z * 3.0, x) * 0.8)
	h += 0.42 * exp(-pow(absf(x) - 4.1, 2.0) * 1.6) * (0.75 + noise.get_noise_2d(z * 2.2, 40.0))
	return lerpf(h, 0.02, street(x, z))

func mat(c: Color, rough := 0.85, emit := Color.BLACK) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c; m.roughness = rough
	if emit != Color.BLACK:
		m.emission_enabled = true; m.emission = emit
	return m

func box(size: Vector3, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new(); var b := BoxMesh.new(); b.size = size
	mi.mesh = b; mi.position = pos; mi.material_override = m; add_child(mi)

func ball(r: float, pos: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new(); var b := SphereMesh.new(); b.radius = r; b.height = r * 2.0
	mi.mesh = b; mi.position = pos; mi.material_override = m; add_child(mi)

func build(snow: Material) -> void:
	noise.frequency = 0.11; noise.seed = 3
	var n := 160; var s := 80.0 / n
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in n + 1:
		for i in n + 1:
			var x := -40.0 + i * s; var z := -40.0 + j * s
			var t := street(x, z)
			var e := 0.25
			st.set_normal(Vector3(ground_height(x - e, z) - ground_height(x + e, z), 2 * e, ground_height(x, z - e) - ground_height(x, z + e)).normalized())
			var wear := 0.5 + 0.5 * sin(z * 0.35)
			st.set_color(Color(lerpf(1.0, 0.03 + 0.4 * wear, t), t * 0.95, 1.0 - 0.45 * exp(-minf(absf(x + 9), absf(x - 9)) * 1.5)))
			st.add_vertex(Vector3(x, ground_height(x, z), z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			for k: int in [a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1]: st.add_index(k)
	var g := MeshInstance3D.new(); g.mesh = st.commit(); g.material_override = snow; add_child(g)
	var brick := mat(Color(0.42, 0.25, 0.19)); var plaster := mat(Color(0.62, 0.55, 0.42)); var snowy := mat(Color(0.9, 0.92, 0.95))
	var win := mat(Color(0.02, 0.02, 0.02), 0.2, Color(1.0, 0.62, 0.28) * 1.3); var dark := mat(Color(0.03, 0.04, 0.05), 0.08)
	var iron := mat(Color(0.05, 0.05, 0.055), 0.45); var lampm := mat(Color(1, 0.8, 0.5), 0.5, Color(2.0, 1.4, 0.8))
	for side: float in [-1.0, 1.0]:
		for b in 5:
			var z := -34.0 + b * 15.0; var h := 9.0 + fmod(b * 3.7, 4.0)
			box(Vector3(8, h, 13.5), Vector3(side * 13.0, h * 0.5, z), brick if (b + int(side)) % 2 == 0 else plaster)
			box(Vector3(8.6, 0.3, 14), Vector3(side * 13.0, h + 0.1, z), snowy)
			for f in 3:
				for w in 4:
					var p := Vector3(side * 8.98, 1.9 + f * 2.8, z - 4.8 + w * 3.2)
					box(Vector3(0.06, 1.5, 0.95), p, win if (b * 7 + f * 3 + w * 5) % 3 == 0 else dark)
					box(Vector3(0.24, 0.09, 1.15), p + Vector3(-side * 0.08, -0.75, 0), snowy)
	for i in 7:
		var side := -1.0 if i % 2 == 0 else 1.0
		var p := Vector3(side * 4.6, 0, -33.0 + i * 11.0); p.y = ground_height(p.x, p.z)
		box(Vector3(0.10, 4.2, 0.10), p + Vector3(0, 2.1, 0), iron)
		box(Vector3(0.30, 0.42, 0.30), p + Vector3(0, 4.4, 0), lampm)
		box(Vector3(0.42, 0.10, 0.42), p + Vector3(0, 4.66, 0), snowy)
		_lamps.append(p + Vector3(0, 4.4, 0))
	var y := ground_height(5.5, -5)
	ball(0.55, Vector3(5.5, y + 0.4, -5), snowy); ball(0.38, Vector3(5.5, y + 1.15, -5), snowy); ball(0.26, Vector3(5.5, y + 1.68, -5), snowy)
	ball(0.5, Vector3(-2.5, 0.5, -6), mat(Color(0.8, 0.8, 0.8), 0.05)); box(Vector3(1.7, 1.3, 3.8), Vector3(-6.2, 0.75, -9), mat(Color(0.25, 0.03, 0.03), 0.15))
	_done = true
	generated.emit()
