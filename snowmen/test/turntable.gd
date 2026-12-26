extends Node3D
## Static close-ups. Args: --kinds=0,1,2 --dist=2 --light=day|blue|lamp --turn=deg --lod=n --hits=n --spread=1.6 --shot=...
const R = preload("res://snowmen/render.gd")

func _ready() -> void:
	var r := R.new()
	add_child(r)
	var kinds := Game.arg("kinds", "0").split(",")
	var spread := float(Game.arg("spread", "1.5"))
	var turn := deg_to_rad(float(Game.arg("turn", "0")))
	for i in kinds.size():
		SnowmenPose.dress(r, i, int(kinds[i]), int(Game.arg("vseed", "1")) + i * 7)
		var o := i * R.STRIDE
		r.pose[o] = (i - (kinds.size() - 1) * 0.5) * spread
		r.pose[o + 3] = PI + turn
		if Game.has_arg("lod"): r._slot_lod[i] = int(Game.arg("lod"))
		else: r.set_view(i, 1.0, 1.0, true)
		if Game.has_arg("nohead"): SnowmenPose.set_part(r, i, 1, false)
		if Game.has_arg("ember"): r.pose[o + 35] = float(Game.arg("ember"))
		var h := int(Game.arg("hits", "0"))
		var rng := RandomNumberGenerator.new(); rng.seed = 5
		for k in h:
			var inf: Dictionary = r.info[int(kinds[i])]
			var a := rng.randf_range(-1.0, 1.0)
			var c: Vector3 = inf.torso if k % 3 == 1 else (inf.base if k % 3 == 0 else inf.head)
			var rr: float = inf.torso_r if k % 3 == 1 else (inf.base_r if k % 3 == 0 else inf.head_r)
			SnowmenPose.add_hit(r, i, c + Vector3(sin(a), rng.randf_range(-0.3, 0.5), -cos(a)).normalized() * rr * 1.05, rng.randf_range(0.09, 0.15))
		r._dirty = true
	r.flush()
	_stage(Game.arg("light", "blue"))
	var cam := Camera3D.new()
	add_child(cam)
	var d := float(Game.arg("dist", "2"))
	var y := float(Game.arg("ty", "0.95"))
	cam.position = Vector3(float(Game.arg("cx", "0")), float(Game.arg("cy", "1.6")), d)
	cam.look_at(Vector3(float(Game.arg("cx", "0")), y, 0))
	cam.fov = float(Game.arg("fov", "60"))
	cam.make_current()
	add_child(load("res://core/dev_harness.gd").new())

func _stage(mode: String) -> void:
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new(); pm.size = Vector2(80, 80)
	g.mesh = pm
	var m := StandardMaterial3D.new(); m.albedo_color = Color(0.8, 0.82, 0.86); m.roughness = 0.95
	m.normal_enabled = true; m.normal_texture = load("res://snowmen/textures/snow_detail.png") if false else null
	g.material_override = m
	add_child(g)
	var we := WorldEnvironment.new(); var e := Environment.new(); we.environment = e
	var sky := Sky.new(); var sm := ProceduralSkyMaterial.new(); sky.sky_material = sm
	e.background_mode = Environment.BG_SKY; e.sky = sky; e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	var sun := DirectionalLight3D.new(); sun.shadow_enabled = true; sun.directional_shadow_max_distance = 30.0
	add_child(sun)
	if mode == "day":
		sm.sky_top_color = Color(0.42, 0.55, 0.75); sm.sky_horizon_color = Color(0.78, 0.82, 0.88); sm.ground_bottom_color = Color(0.6, 0.62, 0.66); sm.ground_horizon_color = Color(0.78, 0.82, 0.88)
		sun.rotation_degrees = Vector3(-28, 55, 0); sun.light_color = Color(1.0, 0.93, 0.82); sun.light_energy = 1.3
		e.ambient_light_energy = 0.75; e.tonemap_exposure = 1.0
	else:
		sm.sky_top_color = Color(0.05, 0.10, 0.28); sm.sky_horizon_color = Color(0.22, 0.30, 0.50); sm.ground_bottom_color = Color(0.10, 0.14, 0.24); sm.ground_horizon_color = Color(0.22, 0.30, 0.50)
		sun.rotation_degrees = Vector3(-35, -60, 0); sun.light_color = Color(0.55, 0.68, 1.0); sun.light_energy = 0.22
		e.ambient_light_energy = 1.0; e.tonemap_exposure = 1.7
		for p: Vector3 in [Vector3(2.6, 3.4, 1.8), Vector3(-7, 4, -6)]:
			var l := OmniLight3D.new(); l.position = p; l.light_color = Color(1.0, 0.62, 0.30); l.light_energy = 3.2; l.omni_range = 11.0; l.omni_attenuation = 1.4
			add_child(l)
	add_child(we)
