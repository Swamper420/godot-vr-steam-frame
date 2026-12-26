extends Node3D
## tools/run.sh --scene res://atmosphere/test/test.tscn -- --shot=... --tod= --weather= --cam=
## extra: --walk (footprints), --layers=2 (second viewport)

func _ready() -> void:
	Game.main = self
	var world: Node3D = load("res://atmosphere/test/fake_world.gd").new()
	world.name = "World"
	add_child(world)
	Game.world = world
	if Game.has_arg("vr"):
		_vr()
	var a: Node = load("res://atmosphere/atmosphere.tscn").instantiate()
	Game.atmosphere = a
	add_child(a)
	world.build(a.snow_material())
	var dev: Node = load("res://core/dev_harness.gd").new()
	dev.name = "Dev"
	add_child(dev)
	Game.set_state(Game.State.MENU)
	if not Game.has_arg("nowalk"):
		await get_tree().create_timer(0.5).timeout
		_marks()
	if Game.has_arg("stereo"):
		var cap: CompositorEffect = load("res://atmosphere/test/stereo_capture.gd").new()
		cap.path = Game.arg("stereo")
		var comp := Compositor.new()
		comp.compositor_effects = [cap]
		get_viewport().get_camera_3d().compositor = comp
		await get_tree().create_timer(4.0).timeout
		cap.want = true
		await get_tree().create_timer(1.0).timeout
		get_tree().quit()
	if Game.has_arg("tour"):
		_tour()
	if Game.has_arg("xrscale"):
		_xrscale()
	if Game.has_arg("selftest"):
		_selftest()
	if Game.has_arg("cost"):
		_cost()


func _marks() -> void:
	var w := Game.world
	for k in 3:
		for i in 26:
			var z := 9.0 - i * 0.72
			var x: float = [4.9, -5.6, 1.0][k] + sin(z * 0.4 + k) * 0.6
			Events.footstep.emit(k + 1, Vector3(x, w.ground_height(x, z), z), 0.7)
	for i in 14:
		var p := Vector3(6.6 + sin(i * 2.1) * 1.4, 0, 2.0 - i * 0.55)
		Events.ball_impact.emit({ball = {radius = 0.05}, pos = p, normal = Vector3.UP, surface = "snow", speed = 12.0})
	Events.snowball_scooped.emit(1, 0, Vector3(5.6, 0, 2.0))


func _vr() -> void:
	var xr := XRServer.find_interface("OpenXR")
	if xr and (xr.is_initialized() or xr.initialize()):
		Game.xr_active = true
		get_viewport().use_xr = true
		var o := XROrigin3D.new()
		var at := Game.arg("at", "4.2,0.35,5.0,0").split_floats(",")
		o.position = Vector3(at[0], at[1], at[2])
		o.rotation_degrees.y = at[3]
		o.add_child(XRCamera3D.new())
		add_child(o)


## --tour=/abs/prefix --views=tod,weather,x,y,z,yaw,pitch;...  many looks from one process
func _tour() -> void:
	var cam := Camera3D.new()
	cam.fov = 72.0
	add_child(cam)
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	var i := 0
	for v in Game.arg("views").split(";", false):
		var p := v.split_floats(",")
		if i == 0 or p[0] != Game.atmosphere.time_of_day or p[1] != Game.atmosphere.weather:
			Game.atmosphere.apply_environment(int(p[0]), int(p[1]), 0.5)
		cam.position = Vector3(p[2], p[3], p[4])
		cam.rotation_degrees = Vector3(p[6], p[5], 0)
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(Game.arg("tour") + "%d.png" % i)
		print("TOUR %d gpu %.2f ms" % [i, Game.atmosphere.render.gpu_ms])
		i += 1
	get_tree().quit()


## --cost  GPU cost of each feature: toggles one option at a time against an interleaved baseline.
func _cost() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await get_tree().create_timer(2.0).timeout
	var a: Node = Game.atmosphere
	var tests := {
		"no snow material": [func() -> void: _ground_mat(StandardMaterial3D.new()), func() -> void: _ground_mat(a.snow_material())],
	}
	for s: Array in [["gfx/snow_deform", 0], ["gfx/snow_deform", 3], ["gfx/snow_sparkle", false], ["gfx/snowfall_density", 0.0], ["gfx/light_cones", false],
			["gfx/dynamic_lights", 0], ["gfx/shadows", 0], ["gfx/shadows", 1], ["gfx/shadows", 3], ["gfx/glow", false], ["gfx/fog_quality", 0], ["gfx/reflections", 0], ["gfx/msaa", 0], ["gfx/msaa", 2], ["gfx/anisotropy", 0], ["gfx/render_scale", 0.7]]:
		var was: Variant = Settings.value(s[0])
		tests["%s=%s" % s] = [Settings.put.bind(s[0], s[1]), Settings.put.bind(s[0], was)]
	var rid := get_viewport().get_viewport_rid()
	var sample := func(secs: float) -> float:
		await get_tree().create_timer(0.5).timeout
		var v := PackedFloat32Array()
		var t := 0.0
		while t < secs:
			await get_tree().process_frame
			t += get_process_delta_time()
			v.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		v.sort()
		return v[v.size() / 4]     # lower quartile: robust against other GPU users
	for k: String in tests:
		if Game.has_arg("only") and not Game.arg("only") in k:
			continue
		var b0: float = await sample.call(1.0)
		tests[k][0].call()
		var x: float = await sample.call(1.0)
		var d := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		tests[k][1].call()
		var b1: float = await sample.call(1.0)
		print("COST %-28s %6.2f ms vs %5.2f / %5.2f  -> %+.2f   draws %d" % [k, x, b0, b1, x - (b0 + b1) * 0.5, d])
	get_tree().quit()


func _ground_mat(m: Material) -> void:
	for c in Game.world.get_children():
		if c is MeshInstance3D and c.layers != 1:
			c.material_override = m


## --xrscale (with --vr)  do render scale, dynamic resolution and foveation act on a running session?
func _xrscale() -> void:
	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var r: Node = Game.atmosphere.render
	print("XRSCALE rates %s hz %.0f foveation supported %s" % [xr.get_available_display_refresh_rates(), r.refresh_hz(), xr.is_foveation_supported()])
	for step: Array in [["base", {}], ["render_scale 1.5", {"gfx/render_scale": 1.5}], ["render_scale 1.0", {"gfx/render_scale": 1.0}], ["dyn 0.7", "dyn"],
			["foveation off", {"perf/foveation": 0}], ["foveation high static", {"perf/foveation": 3, "perf/foveation_dynamic": false}]]:
		if step[1] is String:
			r.dyn = 0.7
			r._rescale()
		else:
			r.dyn = 1.0
			for k: String in step[1]:
				Settings.put(k, step[1][k])
			r._rescale()
		await get_tree().create_timer(2.0).timeout
		print("XRSCALE %-22s target %s scale3d %.2f vrs %d strength %.2f gpu %.2f ms" % [step[0], xr.get_render_target_size(), get_viewport().scaling_3d_scale,
				get_viewport().vrs_mode, xr.vrs_strength, r.gpu_ms])
	get_tree().quit()


## --selftest  every option at every value, all presets, split screen, scrolling, governor, warm-up
func _selftest() -> void:
	var a: Node = Game.atmosphere
	var check := func(ok: bool, what: String) -> void:
		if not ok:
			print("FAIL ", what)
	var cam := get_viewport().get_camera_3d()
	# footprints survive walking away and back; nothing is dispatched while idle
	cam.position = Vector3(4.9, 1.7, 5)
	await _frames(30)
	var jobs: int = a.deform.gpu_jobs
	await _frames(60)
	check.call(a.deform.gpu_jobs - jobs <= 1, "deform idle: %d jobs" % (a.deform.gpu_jobs - jobs))
	await _shot("st_before")
	cam.position = Vector3(4.9, 1.7, 35)
	await _frames(20)
	cam.position = Vector3(4.9, 1.7, 5)
	await _frames(40)
	await _shot("st_after")
	# wind must be a pure function
	check.call(a.wind_at(Vector3(3, 1, 4), 12.5) == a.wind_at(Vector3(3, 1, 4), 12.5), "wind_at pure")
	# every option, every value
	for e: Dictionary in Settings.schema:
		if not (e.key.begins_with("gfx/") or e.key.begins_with("perf/")) or e.key in ["perf/window_mode", "gfx/preset"]:
			continue
		var vals := []
		match e.type:
			"bool": vals = [not e.default]
			"enum": vals = range(e.options.size())
			_: vals = [e.min, e.max]
		for v: Variant in vals:
			Settings.put(e.key, v)
			await _frames(2)
		Settings.put(e.key, e.default)
	for t in 4:
		for w in 4:
			a.apply_environment(t, w, 1.0)
			await _frames(2)
	a.apply_environment(2, 1, 0.5)
	# flash lights and warm-up
	Settings.put("access/reduce_flashes", true)
	a.flash_light(Vector3(4, 1, 2), Color.ORANGE, 4.0, 0.2)
	Settings.put("access/reduce_flashes", false)
	var warm := GPUParticles3D.new()
	warm.process_material = ParticleProcessMaterial.new()
	warm.draw_pass_1 = QuadMesh.new()
	warm.visible = false
	warm.position = Vector3(1, 2, 3)
	warm.add_to_group("warmup")
	add_child(warm)
	await a.warm_up()
	check.call(not warm.visible and warm.position.is_equal_approx(Vector3(1, 2, 3)), "warm-up restores nodes")
	# couch: two SubViewports, each with its own deformation window and snowfall
	Settings.put("gfx/snow_deform", 2)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	for i in 2:
		var c := SubViewportContainer.new()
		c.stretch = true
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(c)
		var vp := SubViewport.new()
		vp.add_to_group("game_viewports")
		c.add_child(vp)
		var cc := Camera3D.new()
		vp.add_child(cc)
		cc.position = Vector3(5.3, 1.5, 4.2) if i == 0 else Vector3(-5.2, 1.5, -22.0)
		cc.rotation_degrees.x = -35
		cc.fov = 60
	cam.current = false
	get_viewport().disable_3d = true
	Events.footstep.emit(9, Vector3(-5.2, 0, -23.2), 1.0)
	for i in 6:
		Events.footstep.emit(9, Vector3(-5.2, 0, -23.8 - i * 0.7), 1.0)
	await _frames(90)
	check.call(a.deform.layer_count() == 2, "two deformation windows")
	check.call(a.render.viewports().size() == 3, "couch viewports found")
	await _shot("st_couch")
	# governor against a synthetic GPU: cost = 14 ms * scale^2 on a 60 Hz budget
	Settings.put("perf/dynamic_res", true)
	var r: Node = a.render
	r.set_process(false)
	r.budget_ms = 1000.0 / 90.0
	r.dyn = 1.0
	var changes := 0
	for i in 60 * 40:
		var was: float = r.dyn
		r.govern(14.0 * r.dyn * r.dyn * (1.0 + 0.04 * sin(i * 0.7)), 1.0 / 60.0)
		changes += int(was != r.dyn)
	print("GOVERNOR settles at %.2f after %d changes, cost %.1f of %.1f ms" % [r.dyn, changes, 14.0 * r.dyn * r.dyn, r.budget_ms * 0.85])
	check.call(14.0 * r.dyn * r.dyn < r.budget_ms * 0.86 and changes < 8, "governor stable")
	for i in 60 * 40:
		r.govern(4.0 * r.dyn * r.dyn, 1.0 / 60.0)
	check.call(is_equal_approx(r.dyn, 1.0), "governor recovers")
	print("SELFTEST done")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(Game.arg("selftest") + n + ".png")
