extends Node3D
## Simulation cost with N balls in the air among real colliders. Args: --n=256 --secs=6
var balls: Node
var n := 256
var us := PackedFloat32Array()
var pr := PackedFloat32Array()
var movers := []

func _ready() -> void:
	n = int(Game.arg("n", "256"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var ground := StaticBody3D.new()     # rolling trimesh terrain, 32k triangles
	var pm := PlaneMesh.new()
	pm.size = Vector2(120, 120)
	pm.subdivide_width = 127
	pm.subdivide_depth = 127
	var st := SurfaceTool.new()
	st.create_from(pm, 0)
	var arr := st.commit_to_arrays()
	var noise := FastNoiseLite.new()
	for i in arr[Mesh.ARRAY_VERTEX].size():
		var v: Vector3 = arr[Mesh.ARRAY_VERTEX][i]
		v.y = noise.get_noise_2d(v.x * 3, v.z * 3) * 1.2
		arr[Mesh.ARRAY_VERTEX][i] = v
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var cs := CollisionShape3D.new()
	cs.shape = am.create_trimesh_shape()
	ground.add_child(cs)
	ground.set_meta("surface", "snow")
	add_child(ground)
	var gm := MeshInstance3D.new()
	gm.mesh = am
	add_child(gm)
	for i in 150:
		var b := StaticBody3D.new()
		var c := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = Vector3(rng.randf_range(2, 9), rng.randf_range(3, 14), rng.randf_range(2, 9))
		c.shape = s
		b.add_child(c)
		b.position = Vector3(rng.randf_range(-55, 55), 2, rng.randf_range(-55, 55))
		b.set_meta("surface", "brick")
		add_child(b)
	for i in 30:                         # 30 snowmen of 3 zones, 6 shields
		for z in 3:
			var a := Area3D.new()
			var c := CollisionShape3D.new()
			var s := SphereShape3D.new()
			s.radius = [0.5, 0.35, 0.22][z]
			c.shape = s
			a.add_child(c)
			a.collision_layer = Defs.L_SNOWMAN
			a.position = Vector3(rng.randf_range(-25, 25), 1.6 + z * 0.6, rng.randf_range(-25, 25))
			add_child(a)
			movers.append(a)
	for i in 6:
		var a := AnimatableBody3D.new()
		a.sync_to_physics = false
		var c := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = Vector3(0.6, 0.6, 0.02)
		c.shape = s
		a.add_child(c)
		a.collision_layer = Defs.L_SHIELD
		a.position = Vector3(rng.randf_range(-15, 15), 2.0, rng.randf_range(-15, 15))
		add_child(a)
		movers.append(a)
	var cam := Camera3D.new()
	add_child(cam)
	cam.look_at_from_position(Vector3(0, 9, 34), Vector3(0, 3, 0))
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	balls = load("res://combat/balls.tscn").instantiate()
	Game.balls = balls
	add_child(balls)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for i in 5: await get_tree().physics_frame
	var secs := float(Game.arg("secs", "6"))
	var gpu := PackedFloat32Array()
	var draws := 0
	var prims := 0
	var thrown := 0
	for t in int(secs * 90):
		for m: Node3D in movers: m.position.x += sin(t * 0.05 + m.position.z) * 0.03
		var spawn_us := Time.get_ticks_usec()
		var k := 0
		var alive: int = balls.alive_count()
		while alive + k < n and k < 12:
			balls.throw_ball({owner = 1000 + k, team = 3, pos = Vector3(rng.randf_range(-25, 25), 6, rng.randf_range(-25, 25)),
				vel = Vector3(rng.randf_range(-14, 14), rng.randf_range(6, 16), rng.randf_range(-14, 14)), type = 0})
			k += 1
			thrown += 1
		if k: pr.append(float(Time.get_ticks_usec() - spawn_us) / k)
		balls.stats.max_us = 0
		await get_tree().physics_frame
		await get_tree().process_frame
		if t > 90 and alive > n * 0.8:
			us.append(balls.stats.max_us)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
			draws = maxi(draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
			prims = maxi(prims, int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
	us.sort(); gpu.sort(); pr.sort()
	var sum := 0.0
	for u in us: sum += u
	print("STRESS n=%d samples=%d  tick mean %.0f us  p50 %.0f  p99 %.0f  | throw %.1f us | gpu p50 %.2f ms  max draws %d prims %d | thrown %d" % [n, us.size(), sum / maxf(us.size(), 1), us[us.size() / 2], us[int(us.size() * 0.99)], pr[pr.size() / 2], gpu[gpu.size() / 2], draws, prims, thrown])
	if Game.has_arg("out"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(Game.arg("out"))
	get_tree().quit()
