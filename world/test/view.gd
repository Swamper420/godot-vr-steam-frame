extends Node3D
## Visual test rig: --size=0..2 --seed=N --at=menu|x,z,yaw,pitch;x,z,yaw,pitch --shot=/abs/prefix --rig=blue|day|night
## Uses a temporary light rig unless --atmo loads the real Atmosphere.
var world: Node3D
var cam: Camera3D

func _ready() -> void:
	Game.main = self
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if Game.has_arg("atmo") and ResourceLoader.exists("res://atmosphere/atmosphere.tscn"):
		Game.atmosphere = load("res://atmosphere/atmosphere.tscn").instantiate()
		add_child(Game.atmosphere)
	else:
		_rig(Game.arg("rig", "blue"))
	world = load("res://world/world.tscn").instantiate()
	Game.world = world
	add_child(world)
	cam = Camera3D.new()
	cam.fov = 70
	cam.far = 600
	add_child(cam)
	cam.make_current()
	var worst := [0.0]
	var last := [Time.get_ticks_usec()]
	var mon := func() -> void:
		var n := Time.get_ticks_usec()
		worst[0] = maxf(worst[0], (n - last[0]) / 1000.0)
		last[0] = n
	get_tree().process_frame.connect(mon)
	var t0 := Time.get_ticks_msec()
	await world.generate({seed = int(Game.arg("seed", "7")), city_size = int(Game.arg("size", "1"))})
	get_tree().process_frame.disconnect(mon)
	print("generated in ", Time.get_ticks_msec() - t0, " ms, worst frame ", worst[0], " ms ", world.stats)
	if Game.atmosphere and Game.atmosphere.has_method("apply_environment"):
		Game.atmosphere.apply_environment(int(Game.arg("tod", "2")), int(Game.arg("weather", "1")), 0.2)
	if Game.has_arg("map"):
		world.minimap().get_image().save_png(Game.arg("map"))
	var views := Game.arg("at", "menu").split(";", false)
	var i := 0
	for v in views:
		if v in ["menu", "hill", "red", "blue", "boss", "player", "snowman", "powerup"] or ":" in v:
			var k := v.split(":")
			var x: Transform3D = world.spawn_points(k[0])[int(k[1]) if k.size() > 1 else 0]
			cam.global_transform = x.translated(Vector3(0, 1.7, 0))
			if k.size() > 2: cam.rotate_y(deg_to_rad(float(k[2])))
			if k.size() > 3: cam.rotate_object_local(Vector3.RIGHT, deg_to_rad(float(k[3])))
		else:
			var f := v.split_floats(",")
			var y: float = world.ground_height(f[0], f[1]) + (f[4] if f.size() > 4 else 1.7)
			cam.position = Vector3(f[0], y, f[1])
			cam.rotation_degrees = Vector3(f[3] if f.size() > 3 else 0.0, f[2] if f.size() > 2 else 0.0, 0)
		for q in 12:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var rid := get_viewport().get_viewport_rid()
		print("view ", v, " pos ", cam.position.snapped(Vector3.ONE * 0.1), " yaw ", snappedf(cam.rotation_degrees.y, 1), " draws ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " tris ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			" gpu ", snappedf(RenderingServer.viewport_get_measured_render_time_gpu(rid), 0.1), " vram ", int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
		if Game.has_arg("shot"):
			get_viewport().get_texture().get_image().save_png(Game.arg("shot") + "_%d.png" % i)
		i += 1
	get_tree().quit()


func _rig(kind: String) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sm := ProceduralSkyMaterial.new()
	var cfg: Array = {
		blue = [Color(0.05, 0.10, 0.28), Color(0.30, 0.38, 0.62), 1.0, Color(0.5, 0.62, 1.0), 0.25, -35.0],
		night = [Color(0.01, 0.015, 0.04), Color(0.03, 0.04, 0.08), 1.0, Color(0.55, 0.68, 1.0), 0.3, -40.0],
		day = [Color(0.25, 0.42, 0.75), Color(0.70, 0.78, 0.88), 1.0, Color(1.0, 0.94, 0.85), 2.2, -30.0]}[kind]
	sm.sky_top_color = cfg[0]
	sm.sky_horizon_color = cfg[1]
	sm.ground_horizon_color = cfg[1]
	sm.ground_bottom_color = (cfg[1] as Color) * 0.8
	sm.sun_angle_max = 1.0
	env.sky = Sky.new()
	env.sky.sky_material = sm
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.15
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.02
	env.fog_enabled = true
	env.fog_light_color = cfg[1]
	env.fog_density = 0.006
	env.fog_sky_affect = 0.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(cfg[5], 38, 0)
	sun.light_color = cfg[3]
	sun.light_energy = cfg[4]
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35
	add_child(sun)
	if kind == "day":
		(func() -> void: world.set_lamp_color(Color(0.0001, 0.0001, 0.0001))).call_deferred()
