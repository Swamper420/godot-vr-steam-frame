extends Node3D
## Every pickup side by side under dusk light. --only=<power> close-up, --fort for the wall.

func _ready() -> void:
	for m: String in ["world", "atmosphere", "balls", "snowmen", "players", "match_ctl"]:
		var n := Node3D.new()
		add_child(n)
		Game.set(m, n)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	var e := env.environment
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.17, 0.34)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.42, 0.55, 0.9)
	e.ambient_light_energy = 0.28
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.sky = Sky.new()
	e.sky.sky_material = ProceduralSkyMaterial.new()
	e.sky.sky_material.sky_top_color = Color(0.05, 0.1, 0.3)
	e.sky.sky_material.sky_horizon_color = Color(0.5, 0.45, 0.5)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 40, 0)
	sun.light_color = Color(0.7, 0.8, 1.0)
	sun.light_energy = 0.25
	sun.shadow_enabled = true
	add_child(sun)
	for p: Vector3 in [Vector3(-3, 3.4, 2.5), Vector3(3.2, 3.4, 1.0)]:
		var l := OmniLight3D.new()
		l.position = p
		l.omni_range = 9.0
		l.light_energy = 1.7
		l.light_color = Color(1.0, 0.72, 0.42)
		add_child(l)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(400, 400)
	var gm := ShaderMaterial.new()
	gm.shader = load("res://powerups/shaders/mound.gdshader")
	ground.material_override = StandardMaterial3D.new()
	ground.material_override.albedo_color = Color(0.82, 0.87, 0.95)
	ground.material_override.roughness = 0.95
	add_child(ground)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	body.add_child(cs)
	add_child(body)
	add_child(load("res://core/dev_harness.gd").new()) # its camera decides which way pickups face
	var pw: Node = load("res://powerups/powerups.tscn").instantiate()
	pw.name = "Powerups"
	add_child(pw)
	Game.powerups = pw
	await get_tree().process_frame
	if Game.has_arg("one"):
		pw.debug_pickup(int(Game.arg("one")), Vector3.ZERO)
	elif Game.has_arg("fort"):
		pw.debug_fort(Transform3D(Basis(), Vector3(0, 0, 1.6)))
	else:
		var first := int(Game.arg("from", "0"))
		for i in mini(7, Defs.Power.size() - first):
			pw.debug_pickup(first + i, Vector3((i % 4 - 1.5) * 0.95 + (0.475 if i > 3 else 0.0), 0, -(i / 4) * 0.95))
