extends Node3D
## Model viewer: godot ... --scene res://player/test/gallery.tscn -- --what=glove_r --shot=...
const Gear := preload("res://player/shaders/gear.gdshader")
func _ready() -> void:
	add_child(load("res://core/dev_harness.gd").new())
	var env := WorldEnvironment.new(); env.environment = Environment.new(); add_child(env)
	var e := env.environment
	e.background_mode = Environment.BG_SKY; e.sky = Sky.new(); var sm := ProceduralSkyMaterial.new(); e.sky.sky_material = sm
	sm.sky_top_color = Color(0.12, 0.22, 0.5); sm.sky_horizon_color = Color(0.45, 0.5, 0.65); sm.ground_bottom_color = Color(0.35, 0.4, 0.5); sm.ground_horizon_color = Color(0.5, 0.55, 0.65)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX; e.ambient_light_energy = 0.7
	var sun := DirectionalLight3D.new(); add_child(sun); sun.rotation_degrees = Vector3(-35, 40, 0); sun.light_color = Color(1.0, 0.78, 0.55); sun.light_energy = 1.6; sun.shadow_enabled = true
	var dir := DirectionalLight3D.new(); add_child(dir); dir.rotation_degrees = Vector3(-20, -140, 0); dir.light_color = Color(0.5, 0.65, 1.0); dir.light_energy = 0.7
	var gear := ShaderMaterial.new(); gear.shader = Gear; gear.set_shader_parameter("fabric", load("res://player/tex/gear.png"))
	var x := 0.0
	for w in Game.arg("what", "glove_r").split(","):
		var m: Mesh = load("res://player/mesh/%s.res" % w)
		var mi := MeshInstance3D.new(); mi.mesh = m; add_child(mi); mi.position.x = x; mi.lod_bias = 4.0
		mi.rotation_degrees = Vector3(float(Game.arg("rx", "0")), float(Game.arg("ry", "0")), 0)
		var mat: Material = gear
		if w.begins_with("shield") and not w.contains("straps"):
			var sty := w.get_slice("_", 1); mat = _shield(sty, w.contains("snow"))
			mi.set_instance_shader_parameter("damage", float(Game.arg("damage", "0")))
			if not w.contains("snow"):
				for q in ["_straps"] + (["_snow"] if Game.has_arg("snow") else []):
					var s := MeshInstance3D.new(); s.mesh = load("res://player/mesh/%s%s.res" % [w, q]); mi.add_child(s)
					s.material_override = gear if q == "_straps" else _shield(sty, true)
		elif w == "ball":
			mat = ShaderMaterial.new(); mat.shader = load("res://player/shaders/ball.gdshader"); mat.set_shader_parameter("snow_n", load("res://player/tex/snow_n.webp")); mi.scale = Vector3.ONE * 0.05
			mi.set_instance_shader_parameter("pack", float(Game.arg("pack", "1")))
		mi.material_override = mat
		x += float(Game.arg("dx", "0.25"))
func _shield(s: String, snow: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	if snow:
		m.shader = load("res://player/shaders/stuck_snow.gdshader"); m.set_shader_parameter("snow_n", load("res://player/tex/snow_n.webp"))
		var im := Image.create(64, 64, false, Image.FORMAT_R8); var r := RandomNumberGenerator.new(); r.seed = 3
		for k in 5:
			var c := Vector2(r.randf_range(18, 46), r.randf_range(18, 46)); var R := r.randf_range(4, 7)
			for y in 64: for xx in 64:
				var d := c.distance_to(Vector2(xx, y)) / R; var a := Vector2(xx - c.x, y - c.y).angle()
				d += 0.18 * sin(a * 5.0 + k) + 0.1 * sin(a * 11.0 + k * 2)
				im.set_pixel(xx, y, Color(clampf(maxf(im.get_pixel(xx, y).r, 1.15 - d), 0, 1), 0, 0))
		m.set_shader_parameter("snow_tex", ImageTexture.create_from_image(im)); return m
	m.shader = load("res://player/shaders/shield.gdshader")
	m.set_shader_parameter("tex_c", load("res://player/tex/%s_c.webp" % s)); m.set_shader_parameter("tex_n", load("res://player/tex/%s_n.webp" % s)); m.set_shader_parameter("detail", load("res://player/tex/detail.png"))
	m.set_shader_parameter("metal", 0.95 if s == "lid" else 0.0); m.set_shader_parameter("ice", 1.0 if s == "ice" else 0.0)
	m.set_shader_parameter("uv_scale", {lid = 1.2, round = 1.0, sled = 1.0, ice = 1.1}[s])
	return m
