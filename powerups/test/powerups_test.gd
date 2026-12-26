extends Node3D
## Headless: tools/run.sh --headless --scene res://powerups/test/powerups_test.tscn --
## Every powerup's effect, claims, forts under fire from the real ball simulation, spawning rules.

const P := Defs.Power

var failures := 0
var checks := 0
var pw: Node
var ctl: Node
var bot := 0


func _ready() -> void:
	var stubs: GDScript = load("res://match/test/stubs.gd")
	var real := ["match_ctl", "powerups"]
	if ResourceLoader.exists("res://combat/balls.tscn"): real.append("balls")
	stubs.boot(self, real)
	pw = Game.powerups
	ctl = Game.match_ctl
	await get_tree().process_frame
	bot = Net.add_bot("Rival")
	for m: Dictionary in get_method_list():
		if m.name.begins_with("test_") and (Game.arg("only") == "" or Game.arg("only") in m.name):
			print("-- ", m.name)
			ctl.host_start({mode = Defs.Mode.FREE_FOR_ALL, countdown = 0.1, seed = 3, snowmen = false, powerups = false, score_limit = 0, protection = 0.0})
			await _until(func() -> bool: return ctl.phase() == "playing")
			await get_tree().process_frame
			_park()
			await call(m.name)
			ctl.abort_to_menu()
	print("RESULT %d checks, %d failures" % [checks, failures])
	get_tree().quit(mini(failures, 100))


func ok(cond: bool, what: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		print("   FAIL ", what)


func eq(a: Variant, b: Variant, what: String) -> void:
	ok(a == b, "%s: got %s, want %s" % [what, a, b])


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(cond: Callable, limit := 5.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > limit * 1000.0: return false
		await get_tree().process_frame
	return true


func _me() -> Node:
	return Game.players.get_player(Net.local_human_pids()[0])


func _foe() -> Node:
	return Game.players.get_player(bot)


func _park() -> void:
	_me().global_transform = Transform3D(Basis(), Vector3(0, 0, 0))
	_foe().global_transform = Transform3D(Basis(), Vector3(60, 0, 0))


## Puts the thing at the player's feet and waits until it is theirs.
func _collect(power: int, who: Node) -> bool:
	var uid: int = pw._spawn(power, who.global_position + Vector3(0.4, 0, 0))
	return await _until(func() -> bool: return not pw._active.has(uid), 2.0)


# ------------------------------------------------------------------

func test_info() -> void:
	for p in P.size():
		var i: Dictionary = pw.info(p)
		ok(i.name != "" and i.description != "" and i.icon is Texture2D and i.color is Color, "info of %d" % p)
		ok(i.icon.get_width() >= 128, "icon resolution")
		ok(pw.model(p) is Mesh, "model of %s" % i.name)


func test_instant_effects() -> void:
	var me := _me()
	me.health = 30.0
	ok(await _collect(P.COCOA, me), "cocoa taken by walking over it")
	eq(me.health, 90.0, "cocoa heals")
	for d: Array in [[P.ICE_BALLS, Defs.Ball.ICE, 8], [P.GIANT_BALLS, Defs.Ball.GIANT, 3], [P.CLUSTER_BALLS, Defs.Ball.CLUSTER, 5],
			[P.SEEKER_BALLS, Defs.Ball.HOMING, 5], [P.BLIZZARD_BOMB, Defs.Ball.EXPLOSIVE, 2], [P.SLUSH_BALLS, Defs.Ball.SLUSH, 6]]:
		me.ammo.clear()
		ok(await _collect(d[0], me), "taken")
		eq(me.ammo, {d[1]: d[2]}, pw.info(d[0]).name)
	for p: int in [P.RAPID_PACK, P.SPEED_SKATES, P.DOUBLE_POINTS]:
		ok(await _collect(p, me), "taken")
		ok(me.has_effect(p) and pw.has_effect(me.pid, p), "%s runs" % pw.info(p).name)
	eq(pw.effects(me.pid).size(), 3, "three timers for the HUD")
	ok(pw.effects(me.pid)[0].left > 20.0, "seconds left")
	_foe().apply_damage(100.0, me.pid)
	await get_tree().process_frame
	eq(ctl.scores()[0].score, 4, "double points")


func test_hand_touch() -> void:
	var me := _me()
	var uid: int = pw._spawn(P.COCOA, Vector3(2.0, 0, 0))
	await _wait(0.2)
	ok(pw._active.has(uid), "two metres away is not a touch")
	me.hands[1] = Vector3(1.85, 0.4, 0)
	ok(await _until(func() -> bool: return not pw._active.has(uid), 1.0), "a hand is")


func test_held() -> void:
	var me := _me()
	var used := []
	ok(await _collect(P.REFLECT_SHIELD, me), "taken")
	eq(pw.held(me.pid), P.REFLECT_SHIELD, "held")
	ok(not pw.has_effect(me.pid, P.REFLECT_SHIELD), "not active yet")
	var uid: int = pw._spawn(P.SNOW_FORT, me.global_position)
	await _wait(0.3)
	ok(pw._active.has(uid), "one held item at a time")
	pw.use_held(me.pid)
	eq(pw.held(me.pid), -1, "used")
	ok(me.has_effect(P.REFLECT_SHIELD), "shield reflects")
	ok(await _until(func() -> bool: return pw.held(me.pid) == P.SNOW_FORT, 2.0), "now the fort fits")
	Events.powerup_expired.connect(func(pid: int, p: int) -> void: used.append([pid, p]))
	pw._fx[me.pid][P.REFLECT_SHIELD][0] = pw._clock + 0.1
	await _wait(0.2)
	eq(used, [[me.pid, P.REFLECT_SHIELD]], "expiry is announced once")
	ok(not me.has_effect(P.REFLECT_SHIELD), "and ends on the player")


func test_slow_time() -> void:
	var me := _me()
	await _collect(P.SLOW_TIME, me)
	pw.use_held(me.pid)
	await _wait(0.05)
	ok(is_equal_approx(Engine.time_scale, pw.SLOW_WORLD), "one machine: the world slows")
	eq(Engine.physics_ticks_per_second, 225, "hands keep their tracking rate")
	eq(ctl.snowman_time_scale(), 1.0, "snowmen are not slowed twice")
	pw._slow.until = pw._clock + 0.1
	await _wait(0.25)
	ok(is_equal_approx(Engine.time_scale, 1.0), "and recovers")
	eq(Engine.physics_ticks_per_second, 90, "physics rate restored")


func test_ally() -> void:
	var me := _me()
	await _collect(P.SNOWMAN_ALLY, me)
	pw.use_held(me.pid)
	eq(Game.snowmen.men.size(), 1, "built")
	eq(Game.snowmen.last_opts.owner, me.pid, "belongs to its builder")
	var id: int = Game.snowmen.men.keys()[0]
	ok(not ctl.can_hurt(id, 0, me.pid), "never hits its builder")
	ok(ctl.can_hurt(id, 0, bot), "but anyone else")
	_foe().apply_damage(100.0, id)
	await get_tree().process_frame
	eq(ctl.scores()[0].kos, 1, "its knock-outs count for the builder")


func test_claim_race() -> void:
	var got := []
	var f := func(pid: int, p: int, _pos: Vector3) -> void: got.append([pid, p])
	Events.powerup_collected.connect(f)
	for i in 20:
		_foe().global_position = Vector3(0.5, 0, 0)
		var uid: int = pw._spawn(P.COCOA, Vector3(0.25, 0, 0))
		# both ask in the same frame, twice, in alternating order
		var a := [_me().pid, bot] if i % 2 else [bot, _me().pid]
		for pid: int in a + a: pw._rpc_claim(uid, pid)
		eq(got.size(), i + 1, "exactly one winner")
		eq(got[-1][0], a[0], "first come, first served")
		await get_tree().process_frame
	pw._rpc_claim(9999, bot)
	eq(got.size(), 20, "unknown pickups are refused")
	_foe().global_position = Vector3(60, 0, 0)
	var far: int = pw._spawn(P.COCOA, Vector3(20, 0, 0))
	pw._rpc_claim(far, bot)
	ok(pw._active.has(far), "claims from across the map are refused")
	Events.powerup_collected.disconnect(f)


func test_fort() -> void:
	var me := _me()
	await _collect(P.SNOW_FORT, me)
	pw.use_held(me.pid)
	eq(pw.forts().size(), 1, "raised")
	var f: Node = pw._forts.values()[0]
	await _wait(1.3)
	var space := get_world_3d().direct_space_state
	var ray := func(from: Vector3, to: Vector3) -> bool:
		return not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, Defs.L_WORLD)).is_empty()
	ok(ray.call(Vector3(0, 0.5, 0), Vector3(0, 0.5, -4)), "solid in front")
	ok(not ray.call(Vector3(0, 1.6, 0), Vector3(0, 1.6, -4)), "a standing player sees over it")
	var centre: Vector3 = f.global_transform * Vector3(0, 0, f.RADIUS - 0.25)
	var hole: float = (6.0 + 0.5 - f.COLS * 0.5) * deg_to_rad(f.SPAN) / f.COLS
	var out := Vector3(sin(hole), 0, -cos(hole))
	var h := Vector3(0, f.HEIGHT * 2.5 - 0.06, 0)
	ok(not ray.call(centre + h, centre + h + out * 5.0), "loophole is open")
	ok(ray.call(centre + h * 0.5, centre + h * 0.5 + out * 5.0), "but not below it")
	eq(f.health(), 1.0, "intact")
	# arithmetic of damage
	var brick := -1
	for i in f._row.size():
		if f._row[i] == 0 and f._col[i] == 6.0: brick = i
	var at: Vector3 = f._pos[brick]
	for i in 4: pw._rpc_fort_hit(f._id, at, 12.0, 0.0)
	ok(f._hp[brick] <= 0.0, "four plain snowballs knock out a brick")
	eq(f._falling.size(), 0, "the bond carries the rest")
	pw._rpc_fort_hit(f._id, at, 40.0, 1.0)
	ok(f.health() < 0.95 and f.health() > 0.4, "a blizzard bomb tears a breach: %.2f" % f.health())
	ok(not ray.call(Vector3(0, 0.45, 0), Vector3(0, 0.45, -4)), "which can be shot through")
	for i in 30:
		if pw.forts().is_empty(): break
		pw._rpc_fort_hit(f._id, f._pos[randi() % f._pos.size()], 60.0, 1.0)
	eq(pw.forts().size(), 0, "a ruin collapses")
	await _wait(0.1)
	ok(not ray.call(Vector3(0, 0.5, 0), Vector3(0, 0.5, -4)), "and leaves nothing solid")
	# pool: more walls than slots
	for i in pw.MAX_FORTS + 2: pw._raise_fort(1000 + i, Transform3D(Basis(), Vector3(i * 8, 0, 20)), me.pid, 50.0)
	eq(pw.forts().size(), pw.MAX_FORTS, "oldest walls make way")
	pw._forts.values()[0]._life = 0.0
	await _wait(0.1)
	eq(pw.forts().size(), pw.MAX_FORTS - 1, "walls melt in time")


func test_fort_stops_balls() -> void:
	if not Game.balls.has_method("throw_ball"):
		print("   skipped, no ball simulation")
		return
	var me := _me()
	pw._raise_fort(1, Transform3D(Basis(), Vector3(0, 0, -1.2)), me.pid, 50.0)
	var f: Node = pw._forts[1]
	await _wait(1.0)
	var hits := []
	Events.ball_impact.connect(func(i: Dictionary) -> void: hits.append(i))
	for i in 5:
		Game.balls.throw_ball({owner = bot, team = 0, pos = Vector3(0.05, 1.0, -9), vel = Vector3(0, 0.6, 16), type = Defs.Ball.NORMAL})
		await _wait(0.25)
	await _wait(0.8)
	ok(f.health() < 1.0, "real snowballs wear it down: %.3f" % f.health())
	ok(hits.size() > 0 and hits.all(func(i: Dictionary) -> bool: return i.surface == "snow" and i.pos.z < -0.5), "and stop at the wall: %s" % [hits.map(func(i: Dictionary) -> String: return "%s %.2v" % [i.surface, i.pos])])


func test_spawning_rules() -> void:
	ctl.host_start({mode = Defs.Mode.FREE_FOR_ALL, countdown = 0.1, seed = 3, snowmen = false, powerup_rate = 3.0})
	_me().global_position = Vector3(0, 50, 0)
	await _until(func() -> bool: return ctl.phase() == "playing" and pw._running)
	var most := 0
	var kinds := {}
	for i in 220:
		pw._next_spawn = 0.0
		await get_tree().process_frame
		_me().global_position = Vector3(0, 50, 0)
		_foe().global_position = Vector3(0, 80, 0)
		most = maxi(most, pw.active().size())
		if i % 8 == 7:
			for a: Dictionary in pw.active():
				kinds[a.power] = true
				pw._rpc_removed(a.uid)
			pw._point_free_at.clear()
	ok(most <= pw.MAX_ACTIVE and most >= 3, "at most %d at once (%d)" % [pw.MAX_ACTIVE, most])
	ok(kinds.size() >= 10, "variety: %d kinds" % kinds.size())
	var spots := {}
	for a: Dictionary in pw.active(): spots[a.pos] = true
	eq(spots.size(), pw.active().size(), "one per place")
	pw.supply_drop(Vector3.ZERO)
	ok(pw.active()[-1].power in pw.SUPPLY, "supply drop")
	ok(pw.active()[-1].pos.length() < 25.0, "within reach")
	pw.stop()
	eq(pw.active().size(), 0, "stop clears")
