extends Node3D
## Headless: predict vs simulated path, solve_launch error table, tunnelling, dedupe, hit rules.
##   tools/run.sh --headless --scene res://combat/test/accuracy.tscn

var balls: Node
var fails := 0
var wind := Vector3.ZERO

class Wind extends Node3D:
	var amp := Vector3.ZERO
	func wind_at(p: Vector3, t: float) -> Vector3:
		return amp * (0.75 + 0.25 * sin(t * 0.9 + p.x * 0.05))

class Target extends StaticBody3D:
	var hits := []
	var answer := "stop"
	var fn := Callable()
	func on_ball_hit(h: Dictionary) -> Variant:
		hits.append(h)
		if fn.is_valid():
			return fn.call(h)
		return answer

class FakeSnowmen extends Node3D:
	var node: Node3D
	func positions() -> Array: return [{id = 1005, kind = 0, pos = node.global_position - Vector3(0, 1.1, 0), health = 1.0, team = 3}]
	func get_snowman(id: int) -> Node: return node if id == 1005 else null

class FakePlayer extends Node3D:
	var pid := 7
	var team := 0
	var is_local := true
	var alive := true
	var velocity := Vector3.ZERO
	var dmg := 0
	func head_position() -> Vector3: return global_position + Vector3(0, 1.65, 0)
	func chest_position() -> Vector3: return global_position + Vector3(0, 1.2, 0)
	func on_ball_hit(_h: Dictionary) -> String:
		dmg += 1
		return "stop"

class FakePlayers extends Node3D:
	var list := []
	func local_players() -> Array: return list
	func all() -> Array: return list
	func get_player(p: int) -> Node:
		for x in list:
			if x.pid == p: return x
		return null


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1


func body(layer: int, size: Vector3, pos: Vector3, node: CollisionObject3D = null) -> CollisionObject3D:
	var b := node if node else Target.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.collision_layer = layer
	b.collision_mask = 0
	b.position = pos
	add_child(b)
	return b


func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _ready() -> void:
	var atm := Wind.new()
	add_child(atm)
	Game.atmosphere = atm
	balls = load("res://combat/balls.tscn").instantiate()
	Game.balls = balls
	add_child(balls)
	await ticks(3)
	await test_predict(atm)
	test_solver(atm)
	await test_solver_sim(atm)
	atm.amp = Vector3.ZERO
	await test_tunnel()
	await test_static_thin()
	await test_rules()
	await test_types()
	await test_homing()
	await test_near_miss()
	print("RESULT ", "PASS" if fails == 0 else "FAIL %d" % fails)
	get_tree().quit(1 if fails else 0)


func test_predict(atm: Wind) -> void:
	for amp: Vector3 in [Vector3.ZERO, Vector3(5, 0, 3)]:
		atm.amp = amp
		for type: int in [0, 1, 2]:
			var pos := Vector3(0, 200, 0)
			var vel := Vector3(12, 14, 18)
			var t0: float = balls._t
			var path: PackedVector3Array = balls.predict(pos, vel, type, 200, 0.01)
			var id: int = balls.throw_ball({owner = 1, team = 0, pos = pos, vel = vel, type = type, spin = Vector3.ZERO})
			var worst := 0.0
			for k in 150:
				await get_tree().physics_frame
				var a: Array = balls.active_near(pos, 1e6)
				for b: Dictionary in a:
					if b.id == id:
						var s: float = (balls._t - t0) / 0.01
						if s < 198:
							worst = maxf(worst, path[int(s)].lerp(path[int(s) + 1], s - int(s)).distance_to(b.pos))
			check(worst < 0.02, "predict type %d wind %s: worst gap to simulation %.4f m" % [type, amp, worst])
			balls.clear()


func test_solver(atm: Wind) -> void:
	print("dist  dh  speed wind arc   miss_m  us")
	var worst30 := 0.0
	var worst_all := 0.0
	var total := 0
	var count := 0
	for amp: Vector3 in [Vector3.ZERO, Vector3(4, 0, -3), Vector3(-7, 0, 5)]:
		atm.amp = amp
		for d: float in [3, 8, 15, 22, 30, 40]:
			for dh: float in [-6.0, 0.0, 5.0]:
				for sp: float in [12, 18, 25, 34]:
					for high: bool in [false, true]:
						var from := Vector3(3, 1.5, -2)
						var to := from + Vector3(d * 0.6, dh, d * 0.8)
						var us := Time.get_ticks_usec()
						var v: Vector3 = balls.solve_launch(from, to, sp, 0, high)
						us = Time.get_ticks_usec() - us
						total += us
						count += 1
						if v == Vector3.ZERO:
							continue
						var path: PackedVector3Array = balls.predict(from, v, 0, 1400, 0.005)
						var miss := 1e9
						for k in range(1, path.size()):
							miss = minf(miss, Geometry3D.get_closest_point_to_segment(to, path[k - 1], path[k]).distance_to(to))
						worst_all = maxf(worst_all, miss)
						if d <= 30: worst30 = maxf(worst30, miss)
						if miss > 0.1 or (d in [15.0, 30.0] and sp == 25.0 and dh == 0.0):
							print("%4.0f %4.0f %5.0f  %4.1f %s  %.3f  %d" % [d, dh, sp, amp.length(), "high" if high else "low ", miss, us])
	check(worst30 < 0.3, "solve_launch worst miss up to 30 m: %.3f m (40 m: %.3f)" % [worst30, worst_all])
	print("solve_launch mean %.0f us over %d calls" % [float(total) / count, count])
	# is ZERO only returned when nothing works?
	atm.amp = Vector3.ZERO
	var wrong := 0
	for d in range(10, 60, 2):
		for sp: float in [12, 16, 20, 26, 32]:
			var v: Vector3 = balls.solve_launch(Vector3.ZERO, Vector3(d, 0, 0), sp)
			var reach := false
			for deg in range(1, 85, 2):
				var p: PackedVector3Array = balls.predict(Vector3.ZERO, Vector3(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)), 0) * sp, 0, 90, 0.08)
				for q in p:
					reach = reach or (q.x >= d + 0.5 and q.y >= 0.1)
			if reach and v == Vector3.ZERO:
				wrong += 1
	check(wrong == 0, "unreachable verdicts wrong: %d" % wrong)


func test_solver_sim(atm: Wind) -> void:
	atm.amp = Vector3(4, 0, -3)
	var wall := body(Defs.L_WORLD, Vector3(6, 6, 0.4), Vector3(0, 3, -30.2)) as Target
	await ticks(2)
	var from := Vector3(0, 1.6, 0)
	var to := Vector3(0.5, 2.0, -30.0)
	balls.throw_ball({owner = 1, team = 0, pos = from, vel = balls.solve_launch(from, to, 26.0), type = 0, spin = Vector3.ZERO})
	await ticks(200)
	check(wall.hits.size() == 1, "aimed ball reached the wall")
	if wall.hits:
		var e: float = wall.hits[0].pos.distance_to(to)
		check(e < 0.3, "landing error at 30 m through real collision: %.3f m; normal %s" % [e, wall.hits[0].normal])
	wall.queue_free()
	balls.clear()


## 1 cm plate moving at 8 m/s against 30 m/s balls, every phase, three body kinds, plus rotation.
func test_tunnel() -> void:
	for mode in 4:
		var node: CollisionObject3D = [Target.new(), AnimatableBody3D.new(), Area3D.new(), Target.new()][mode]
		if node is AnimatableBody3D: node.sync_to_physics = false
		var plate := body(Defs.L_SHIELD, Vector3(1.2, 1.2, 0.01), Vector3(0, 50, 0), node)
		var sink := Target.new() if not node is Target else node as Target
		if sink != node: node.set_meta("hit_owner", sink)
		var thrown := 0
		var worst := 0.0
		for shot in 120:
			var phase := shot / 120.0
			plate.global_transform = Transform3D(Basis.IDENTITY, Vector3(0, 50, -0.6))
			await ticks(1)
			var before := sink.hits.size()
			var toward := -1.0 if shot % 2 else 1.0      # plate comes at the ball, or swings after it
			var v := Vector3(0, 0, -30)
			var start := Vector3(0.2, 50.05, 1.4 + phase)
			if toward < 0.0: start.z -= 0.9
			balls.throw_ball({owner = 1, team = 0, pos = start, vel = v, type = 0, spin = Vector3.ZERO})
			thrown += 1
			for k in 14:
				var dt := 1.0 / 90.0
				if mode == 3:                             # swung like a bat: 8 m/s at the hit point
					plate.global_transform = Transform3D(Basis(Vector3.UP, (k - 5) * dt * 6.0), Vector3(-1.0, 50, -0.6 + k * dt * 2.0)) * Transform3D(Basis.IDENTITY, Vector3(1.0, 0, 0))
				else:
					plate.global_position.z += 8.0 * dt * toward
				await ticks(1)
			if sink.hits.size() != before + 1:
				print("  shot %d toward %s: %d hits, plate at %s" % [shot, toward, sink.hits.size() - before, plate.global_position])
			else:
				var h: Dictionary = sink.hits[-1]
				var local := plate.global_transform.affine_inverse() * (h.pos as Vector3)
				worst = maxf(worst, absf(local.z) if absf(local.z) < 1.0 else 0.0)
			balls.clear()
		check(sink.hits.size() == thrown, "plate mode %s: %d of %d balls registered exactly one hit" % [["static", "animatable", "area", "rotating"][mode], sink.hits.size(), thrown])
		if sink != node: sink.free()
		plate.queue_free()
		await ticks(2)


func test_static_thin() -> void:
	var wall := body(Defs.L_WORLD, Vector3(40, 40, 0.005), Vector3(0, 100, -5)) as Target
	await ticks(2)
	for k in 200:
		balls.throw_ball({owner = 1, team = 0, pos = Vector3(randf_range(-9, 9), 100 + randf_range(-9, 9), randf()), vel = Vector3(randf_range(-9, 9), 0, -randf_range(20, 60)), type = [0, 1, 6][k % 3]})
	await ticks(60)
	check(wall.hits.size() == 200, "5 mm wall stopped %d of 200 balls at up to 60 m/s" % wall.hits.size())
	wall.queue_free()
	balls.clear()


func test_rules() -> void:
	var players := FakePlayers.new()
	add_child(players)
	Game.players = players
	var pl := FakePlayer.new()
	pl.position = Vector3(0, 50, 0)
	players.add_child(pl)
	players.list = [pl]
	var bodyc := StaticBody3D.new()
	bodyc.set_meta("hit_owner", pl)
	bodyc.set_meta("zone", "torso")
	body(Defs.L_PLAYER, Vector3(0.6, 1.8, 0.4), Vector3(0, 50.9, 0), bodyc)
	await ticks(2)
	balls.throw_ball({owner = 7, pos = Vector3(0, 51.2, 0), vel = Vector3(0, 0, -20)})
	await ticks(20)
	check(pl.dmg == 0, "a ball released inside its thrower does not hit them")
	balls.throw_ball({owner = 3, pos = Vector3(0, 51.2, 6), vel = Vector3(0, 0, -20)})
	await ticks(5)
	var th: Array = balls.threats(7)
	check(th.size() == 1 and absf(th[0].time - 0.24) < 0.08, "threat predicted: %s" % [th[0].time if th else -1])
	await ticks(55)
	check(pl.dmg == 1, "a hit is dispatched once (got %d)" % pl.dmg)
	pl.is_local = false
	balls.clear()
	balls.throw_ball({owner = 3, pos = Vector3(0, 51.2, 6), vel = Vector3(0, 0, -20)})
	await ticks(50)
	check(pl.dmg == 1 and balls.alive_count() == 0, "remote player: burst here, no dispatch")
	pl.is_local = true
	# a pass-through plate, then a reflecting one
	var ghost := body(Defs.L_SHIELD, Vector3(2, 2, 0.02), Vector3(0, 51, 2)) as Target
	ghost.answer = "pass"
	await ticks(2)
	balls.throw_ball({owner = 3, pos = Vector3(0, 51.2, 6), vel = Vector3(0, 0, -20)})
	await ticks(50)
	check(pl.dmg == 2 and ghost.hits.size() == 1, "\"pass\" is asked once and lets the ball through (asked %d, damage %d)" % [ghost.hits.size(), pl.dmg])
	ghost.fn = func(h: Dictionary) -> String:
		balls.deflect(h.ball.id, h.pos + h.normal * 0.1, (h.vel as Vector3).bounce(h.normal), 7, 0)
		return "handled"
	ghost.hits.clear()
	var back := body(Defs.L_WORLD, Vector3(9, 9, 0.2), Vector3(0, 51, 9)) as Target
	await ticks(2)
	balls.throw_ball({owner = 3, pos = Vector3(0, 51.2, 6), vel = Vector3(0, 0, -20)})
	await ticks(80)
	check(ghost.hits.size() == 1 and pl.dmg == 2 and back.hits.size() == 1 and back.hits[0].ball.owner == 7, "deflected ball flies back with its new owner")
	ghost.queue_free()
	back.queue_free()
	# explosion: near victim hurt, hidden victim not
	var near := body(Defs.L_SNOWMAN, Vector3(0.5, 1, 0.5), Vector3(1.5, 60, 0)) as Target
	var hidden := body(Defs.L_SNOWMAN, Vector3(0.5, 1, 0.5), Vector3(-1.8, 60, 0)) as Target
	var cover := body(Defs.L_WORLD, Vector3(0.1, 2, 2), Vector3(-0.8, 60, 0))
	var ground := body(Defs.L_WORLD, Vector3(9, 0.2, 9), Vector3(0, 59.4, 0))
	await ticks(2)
	balls.throw_ball({owner = 3, pos = Vector3(0, 62, 0), vel = Vector3(0, -15, 0), type = Defs.Ball.EXPLOSIVE})
	await ticks(40)
	check(near.hits.size() == 1 and near.hits[0].ball.damage > 10 and hidden.hits.is_empty(), "explosion falls off (%.1f) and respects cover" % (near.hits[0].ball.damage if near.hits else -1.0))
	for n in [near, hidden, cover, ground, bodyc]: n.queue_free()
	balls.clear()


func test_types() -> void:
	var a := []
	for run in 2:
		balls._counter = 41
		var id: int = balls.throw_ball({owner = 3, pos = Vector3(0, 300, 0), vel = Vector3(0, 8, -10), type = Defs.Ball.CLUSTER})
		await ticks(110)
		var kids: Array = balls.active_near(Vector3(0, 300, 0), 200)
		var s := []
		for k: Dictionary in kids: s.append([k.id - id, k.vel.snappedf(0.05)])
		s.sort()
		a.append(s)
		balls.clear()
	check(a[0].size() == 6, "cluster became %d balls" % a[0].size())
	check(a[0].map(func(x): return x[0]) == [1, 2, 3, 4, 5, 6], "children have derived ids")
	var g := body(Defs.L_WORLD, Vector3(60, 0.4, 60), Vector3(0, 80, 0)) as Target
	var m1 := body(Defs.L_SNOWMAN, Vector3(0.6, 1.6, 0.6), Vector3(0, 81.4, -6)) as Target
	m1.set_meta("entity_id", 1001)
	await ticks(2)
	balls.throw_ball({owner = 3, pos = Vector3(0, 81.6, 0), vel = Vector3(0, 3, -16), type = Defs.Ball.GIANT})
	await ticks(200)
	check(m1.hits.size() == 1 and g.hits.size() == 2, "boulder went through the snowman (%d) and bounced once (%d ground contacts)" % [m1.hits.size(), g.hits.size()])
	g.queue_free()
	m1.queue_free()
	balls.clear()


func test_homing() -> void:
	var sm := FakeSnowmen.new()
	add_child(sm)
	Game.snowmen = sm
	var t := body(Defs.L_SNOWMAN, Vector3(0.6, 1.6, 0.6), Vector3(0, 501.1, -22)) as Target
	var mark := Node3D.new()             # get_snowman(): a node whose origin is the feet
	mark.position = Vector3(0, 500, -22)
	sm.node = mark
	add_child(mark)
	await ticks(2)
	var hits := {0: 0, 4: 0}
	for type: int in hits:
		for deg: float in [-12, -6, 6, 12]:
			t.hits.clear()
			var v: Vector3 = balls.solve_launch(Vector3(0, 501.5, 0), Vector3(0, 501.1, -22), 20.0, type)
			balls.throw_ball({owner = 7, pos = Vector3(0, 501.5, 0), vel = v.rotated(Vector3.UP, deg_to_rad(deg)), type = type})
			await ticks(150)
			hits[type] += t.hits.size()
			balls.clear()
	check(hits[4] == 4 and hits[0] == 0, "seeker corrects a throw up to 12 degrees off at 22 m (%d of 4; plain ball %d)" % [hits[4], hits[0]])
	Game.snowmen = null
	t.queue_free()


func test_near_miss() -> void:
	var pl: FakePlayer = Game.players.list[0]
	var got := []
	balls.near_miss.connect(func(pid: int, p: Vector3, sp: float) -> void: got.append([pid, p, sp]))
	for off: float in [0.3, 0.5, 0.9, 2.0]:
		balls.throw_ball({owner = 3, pos = pl.head_position() + Vector3(off, 0.55, 8), vel = Vector3(0, 0, -25)})
	await ticks(60)
	check(got.size() == 2, "near misses reported: %d of the 2 that came within 0.6 m" % got.size())
