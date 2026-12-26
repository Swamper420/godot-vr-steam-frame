extends Node3D
## Stand-in backdrop so menu screenshots have something behind the glass when World is absent.
func _ready() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2b4a7d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("7f9fd0")
	env.ambient_light_energy = 0.7
	we.environment = env
	add_child(we)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	_box(Vector3(0, -0.5, 0), Vector3(200, 1, 200), Color("c9d9ee"), 0.0)
	for i in 46:
		var side := -1.0 if i % 2 else 1.0
		var z := 6.0 - (i / 2) * 7.0
		var h := rng.randf_range(9, 17)
		_box(Vector3(side * rng.randf_range(11, 13), h * 0.5, z), Vector3(9, h, 6.6), Color.from_hsv(rng.randf_range(0.03, 0.12), 0.35, 0.35), 0.0)
		for k in 5:
			if rng.randf() < 0.6:
				_box(Vector3(side * 7.6, 2.0 + k * 2.6, z + rng.randf_range(-2, 2)), Vector3(1.6, 1.4, 0.9), Color("ffb25a"), 2.2)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.7, 8)
	add_child(cam)


func _box(p: Vector3, s: Vector3, c: Color, e: float) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = s
	m.mesh = b
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	if e > 0:
		mt.emission_enabled = true
		mt.emission = c
		mt.emission_energy_multiplier = e
	m.material_override = mt
	m.position = p
	add_child(m)
