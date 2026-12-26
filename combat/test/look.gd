extends Node3D
## Close-up photo booth. tools/run.sh --fixed-fps 90 --scene res://combat/test/look.tscn -- --out=/abs/dir [--only=ball,impact] [--day]

var balls: Node
var cam: Camera3D
var out := "/tmp"
var sun: DirectionalLight3D
var _grab: CompositorEffect
var _origin: Node3D


func mat(c: Color, rough := 0.9, metal := 0.0, noise := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	if noise > 0.0:
		var n := FastNoiseLite.new()
		n.frequency = 0.03
		n.fractal_octaves = 5
		var t := NoiseTexture2D.new()
		t.noise = n
		t.seamless = true
		t.as_normal_map = true
		t.bump_strength = noise
		m.normal_enabled = true
		m.normal_texture = t
		m.uv1_triplanar = true
		m.uv1_scale = Vector3.ONE * 0.8
	return m


func box(size: Vector3, pos: Vector3, m: Material, surface: String, layer := Defs.L_WORLD) -> StaticBody3D:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	b.add_child(mi)
	b.collision_layer = layer
	b.set_meta("surface", surface)
	b.position = pos
	add_child(b)
	return b


func _ready() -> void:
	out = Game.arg("out", "/tmp")
	var day := Game.has_arg("day")
	if Game.has_arg("vr"):                  # simulated headset: checks every shader under multiview
		_stereo.call_deferred()
	var atmo := Game.has_arg("atmo")
	if atmo:                                # the real sky, sun, fog and post
		Game.atmosphere = load("res://atmosphere/atmosphere.tscn").instantiate()
		add_child(Game.atmosphere)
		Game.atmosphere.apply_environment(int(Game.arg("tod", "2")), int(Game.arg("weather", "1")), 0.5)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.17, 0.34) if not day else Color(0.5, 0.65, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.56, 0.95) if not day else Color(0.7, 0.8, 1.0)
	env.ambient_light_energy = 0.32 if not day else 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	var we := WorldEnvironment.new()
	we.environment = env
	if not atmo: add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 40, 0)
	sun.light_color = Color(0.6, 0.72, 1.0) if not day else Color(1.0, 0.94, 0.85)
	sun.light_energy = 0.35 if not day else 1.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 12.0
	if not atmo: add_child(sun)
	if not day:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(-1.8, 3.0, 0.6)
		lamp.light_color = Color(1.0, 0.68, 0.36)
		lamp.light_energy = 5.0
		lamp.omni_range = 9.0
		add_child(lamp)
	box(Vector3(30, 0.4, 30), Vector3(0, -0.2, 0), mat(Color(0.86, 0.89, 0.93), 0.95, 0.0, 6.0), "snow")
	box(Vector3(8, 4, 0.3), Vector3(0, 2, -2.15), mat(Color(0.30, 0.17, 0.13), 0.9, 0.0, 14.0), "brick")
	box(Vector3(1.4, 1.6, 0.05), Vector3(2.4, 1.5, -1.95), mat(Color(0.03, 0.05, 0.07), 0.05), "glass")
	var ball := StaticBody3D.new()           # snowman-sized sphere
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.32
	cs.shape = sp
	ball.add_child(cs)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	mi.mesh = sm
	mi.material_override = mat(Color(0.86, 0.89, 0.93), 0.95, 0.0, 6.0)
	ball.add_child(mi)
	ball.collision_layer = Defs.L_SNOWMAN
	ball.position = Vector3(-2.6, 1.0, -0.9)
	add_child(ball)
	cam = Camera3D.new()
	cam.near = 0.02
	add_child(cam)
	cam.make_current()
	balls = load("res://combat/balls.tscn").instantiate()
	Game.balls = balls
	add_child(balls)
	for i in 12: await get_tree().process_frame
	var only := Game.arg("only").split(",", false)
	for v in ["held", "flight", "impact", "ice", "slush", "ground", "graze", "glass", "sphere", "bomb", "arc", "giant"]:
		if only.is_empty() or v in only:
			balls.clear()
			await call(v)
	get_tree().quit()


func _stereo() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr and (xr.is_initialized() or xr.initialize()):
		var o := XROrigin3D.new()
		add_child(o)
		var c := XRCamera3D.new()
		o.add_child(c)
		c.make_current()
		get_viewport().use_xr = true
		o.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.2, 0, 0.9))
		cam = Camera3D.new()                # look() keeps steering a camera nobody renders
		add_child(cam)
		_grab = load("res://combat/test/eye_grab.gd").new()
		c.compositor = Compositor.new()
		c.compositor.compositor_effects = [_grab]
		_origin = o
		print("XR on, views ", xr.get_view_count())
	else:
		print("XR unavailable")


func look(from: Vector3, at: Vector3, fov := 50.0) -> void:
	cam.look_at_from_position(from, at)
	if _origin:       # put the head there: the simulated headset hovers around 1.6 m
		var head: Node3D = _origin.get_child(0)
		_origin.global_transform = cam.global_transform * head.transform.affine_inverse()
	cam.fov = fov


func shot(n: String) -> void:
	if _grab:
		_grab.path = "%s/%s.png" % [out, n]
		await get_tree().process_frame
		await get_tree().process_frame
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])


func wait(s: float) -> void:
	for i in roundi(s * 90.0): await get_tree().process_frame


func throw(type: int, from: Vector3, to: Vector3, speed := 20.0) -> void:
	balls.throw_ball({owner = 1, team = 0, pos = from, vel = balls.solve_launch(from, to, speed, type), type = type})


func held() -> void:
	var l := []
	for t in 7:
		var b: MeshInstance3D = balls.make_ball_visual(t, 0.05 if t != 2 else 0.075)
		b.position = Vector3((t - 3) * 0.13, 1.5, 0)
		b.rotation = Vector3(t, t * 2, 0)
		add_child(b)
		l.append(b)
	look(Vector3(0, 1.55, 0.75), Vector3(0, 1.5, 0), 38)
	await wait(0.1)
	await shot("held_all")
	look(Vector3(-0.39, 1.53, 0.28), Vector3(-0.39, 1.5, 0), 34)
	await wait(0.05)
	await shot("held_close")
	for b in l: b.queue_free()


func flight() -> void:
	look(Vector3(0.0, 1.6, 1.1), Vector3(0.0, 1.62, 0), 60)
	for t in 7:
		balls.throw_ball({owner = 1, pos = Vector3(-3.0, 1.15 + t * 0.15, 0), vel = Vector3(20, 0.4, 0), type = t, target = 0})
	await wait(0.156)
	await shot("flight")
	look(Vector3(0.3, 1.6, 3.0), Vector3(0.0, 1.6, -3), 60)
	balls.clear()
	throw(0, Vector3(0.1, 1.5, 2.6), Vector3(0, 1.7, -2), 20)
	throw(0, Vector3(-1.1, 1.5, 0.6), Vector3(-1.4, 1.7, -2), 20)
	await wait(0.09)
	await shot("flight_away")


func impact() -> void:
	look(Vector3(0.75, 1.62, -0.95), Vector3(0, 1.45, -2.0), 55)
	throw(0, Vector3(0.0, 1.6, 2.0), Vector3(0, 1.5, -2.0), 20)
	await wait(0.2)
	while balls.alive_count() > 0: await get_tree().process_frame
	for k: float in [0.022, 0.045, 0.09, 0.15, 0.3, 0.5, 0.8]:
		await wait(k)
		await shot("impact_%d" % roundi(k * 1000))


func ice() -> void:
	look(Vector3(0.6, 1.6, -1.1), Vector3(0, 1.45, -2.0), 55)
	throw(1, Vector3(0.0, 1.6, 2.0), Vector3(0, 1.5, -2.0), 22)
	await wait(0.2)
	while balls.alive_count() > 0: await get_tree().process_frame
	await wait(0.06)
	await shot("ice_60")
	await wait(0.3)
	await shot("ice_360")


func slush() -> void:
	look(Vector3(0.6, 1.6, -1.1), Vector3(0, 1.45, -2.0), 55)
	throw(6, Vector3(0.0, 1.6, 2.0), Vector3(0, 1.5, -2.0), 20)
	await wait(0.2)
	while balls.alive_count() > 0: await get_tree().process_frame
	await wait(0.06)
	await shot("slush_60")
	await wait(5)
	await shot("slush_5s")


func ground() -> void:
	look(Vector3(0.7, 0.75, 1.4), Vector3(0, 0.05, 0.2), 55)
	throw(0, Vector3(0.0, 1.6, 4.0), Vector3(0, 0.0, 0.2), 16)
	await wait(0.2)
	while balls.alive_count() > 0: await get_tree().process_frame
	for k: float in [0.045, 0.12, 0.4]:
		await wait(k)
		await shot("ground_%d" % roundi(k * 1000))


func graze() -> void:
	for k in 7:
		throw(0, Vector3(k * 0.35 - 1.0, 1.6, 1.0), Vector3(-0.9 + k * 0.33, 1.3 + 0.17 * (k % 3), -2.0), 14 + k * 2)
	for k in 2:
		throw(0, Vector3(-3.0, 1.6, -1.2 + k * 0.2), Vector3(0.1 + k * 0.4, 1.85, -2.0), 22)
	await wait(4.0)
	look(Vector3(-0.35, 1.5, -1.25), Vector3(-0.2, 1.45, -2.0), 50)
	await wait(0.05)
	await shot("splat_front")
	look(Vector3(1.55, 1.5, -1.82), Vector3(-0.6, 1.45, -2.0), 45)
	await wait(0.05)
	await shot("splat_graze")
	look(Vector3(0.55, 1.62, -1.72), Vector3(0.1, 1.45, -2.0), 45)
	await wait(0.05)
	await shot("splat_close")


func glass() -> void:
	throw(0, Vector3(2.4, 1.6, 1.0), Vector3(2.2, 1.9, -1.92), 18)
	throw(0, Vector3(2.4, 1.6, 1.0), Vector3(2.65, 1.75, -1.92), 18)
	look(Vector3(2.8, 1.6, -0.6), Vector3(2.4, 1.55, -1.95), 55)
	await wait(1.0)
	await shot("glass_1s")
	await wait(8.0)
	await shot("glass_9s")


func sphere() -> void:
	throw(0, Vector3(-2.4, 1.3, 2.0), Vector3(-2.65, 1.1, -0.6), 18)
	await wait(0.8)
	throw(0, Vector3(-2.0, 1.3, 2.0), Vector3(-2.42, 0.95, -0.65), 18)
	look(Vector3(-2.1, 1.3, 0.1), Vector3(-2.6, 1.0, -0.9), 45)
	await wait(1.6)
	await shot("sphere")


func bomb() -> void:
	look(Vector3(1.6, 1.6, 4.4), Vector3(0, 0.7, 0), 65)
	throw(5, Vector3(0.0, 1.6, 6.0), Vector3(0, 0.0, 0.4), 16)
	await wait(0.2)
	while balls.alive_count() > 0: await get_tree().process_frame
	for k: float in [0.03, 0.09, 0.25, 0.7]:
		await wait(k)
		await shot("bomb_%d" % roundi(k * 1000))


func arc() -> void:
	var from := Vector3(0.35, 1.3, 5.0)
	look(Vector3(0.0, 1.65, 5.4), Vector3(0, 1.2, 0), 75)
	for k in 30:
		balls.draw_prediction(1, from, Vector3(-0.5, 4.5, -8.0), 0)
		balls.draw_prediction(2, from - Vector3(0.7, 0, 0), Vector3(-0.8, 3.0, -10.0), 0, Color(1.0, 0.62, 0.3, 0.95))
		await get_tree().process_frame
	await shot("arc")
	balls.hide_prediction(1)
	balls.hide_prediction(2)


func giant() -> void:
	look(Vector3(1.5, 1.3, 3.2), Vector3(0, 0.3, 0.4), 60)
	throw(2, Vector3(0.0, 1.6, 5.0), Vector3(0, 0.0, 0.8), 12)
	await wait(0.33)
	await shot("giant_fly")
	await wait(0.18)
	await shot("giant_hit")
