extends Node
## Balls in the real city: boots core/main.tscn, throws around a spawn point, saves shots to --out.
func _ready() -> void:
	var out := Game.arg("out", "/tmp")
	var main: Node = load("res://core/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	await get_tree().process_frame
	var w: Node = Game.world
	if w.has_method("is_generated"):
		if not w.is_generated(): w.generate({seed = 1234, city_size = 1})
		for i in 3000:
			if w.is_generated(): break
			await get_tree().process_frame
	for i in 90: await get_tree().process_frame
	var cam := Camera3D.new()
	cam.near = 0.03
	get_tree().root.add_child(cam)
	var b: Node = Game.balls
	var ss := cam.get_world_3d().direct_space_state
	var shots := 0
	for sp: Transform3D in w.spawn_points("player"):
		var eye := sp.origin + Vector3(0, 1.65, 0)
		# nearest wall around this spawn
		var best := {}
		var bd := 14.0
		for k in 24:
			var d := Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 24)
			var h := ss.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + d * 14.0, Defs.L_WORLD))
			if h and absf(h.normal.y) < 0.2 and eye.distance_to(h.position) < bd and eye.distance_to(h.position) > 2.0:
				bd = eye.distance_to(h.position)
				best = h
		if best.is_empty(): continue
		var p: Vector3 = best.position
		var n: Vector3 = best.normal
		var side := n.cross(Vector3.UP)
		print("wall ", w.surface_at(best.collider, p), " at ", p)
		cam.look_at_from_position(p + n * 1.9 + side * 0.9 + Vector3(0, 0.1, 0), p + side * 0.1)
		cam.fov = 60
		cam.make_current()
		for k in 5:
			var to := p + side * (k * 0.33 - 0.6) + Vector3(0, 0.3 * sin(k * 2.3), 0)
			b.throw_ball({owner = 1, pos = p + n * 6.0 + side, vel = b.solve_launch(p + n * 6.0 + side, to, 16.0 + k * 2), type = 0})
			for i in 20: await get_tree().process_frame
		for i in 60: await get_tree().process_frame
		b.throw_ball({owner = 1, pos = p + n * 6.0, vel = b.solve_launch(p + n * 6.0, p + Vector3(0, 0.1, 0), 18.0), type = 0})
		while b.alive_count() > 0: await get_tree().process_frame
		for i in 6: await get_tree().process_frame
		await _shot("%s/street_%d_hit" % [out, shots])
		for i in 90: await get_tree().process_frame
		await _shot("%s/street_%d_after" % [out, shots])
		# one into the snow at our feet, and a view along the street with balls coming in
		cam.look_at_from_position(eye + n * 0.4, sp.origin + n * 3.0)
		for t in [0, 2]:
			b.throw_ball({owner = 1, pos = eye + side * 2 + n * (t * 0.4), vel = b.solve_launch(eye + side * 2, w_ground(w, sp.origin + n * (2.6 + t * 0.4) + side * (0.3 - t * 0.5)), 13.0, t), type = t})
		while b.alive_count() > 0: await get_tree().process_frame
		await _shot("%s/street_%d_ground" % [out, shots])
		for i in 40: await get_tree().process_frame
		await _shot("%s/street_%d_crater" % [out, shots])
		shots += 1
		if shots >= int(Game.arg("n", "2")): break
	get_tree().quit()

func w_ground(w: Node, p: Vector3) -> Vector3:
	p.y = w.ground_height(p.x, p.z)
	return p

func _shot(f: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(f + ".png")
