extends Node3D
## Two processes, one match. Start the host with --host, then the client with --join=127.0.0.1:
## match/test/net_test.sh does both and checks the exit codes.
## The client joins, plays, claims, is knocked out, leaves, joins again mid-match, and is still
## there when the host walks away.

const Stubs := preload("res://match/test/stubs.gd")
const P := Defs.Power

var failures := 0
var ctl: Node
var pw: Node
var hosting := false
var got := []
var lines := []
var states := []
var shared := {}      # what the other side told us


func _ready() -> void:
	hosting = Game.has_arg("host")
	Stubs.boot(self)
	ctl = Game.match_ctl
	pw = Game.powerups
	Events.powerup_collected.connect(func(pid: int, p: int, _q: Vector3) -> void: got.append([pid, p]))
	Events.announce.connect(func(t: String, _p: int) -> void: lines.append(t))
	Events.match_state.connect(func(s: String, _i: Dictionary) -> void: states.append(s))
	Net.disconnected.connect(func(r: String) -> void: states.append("disconnected: " + r))
	if hosting: await _host()
	else: await _client()
	print("%s RESULT %d failures" % ["HOST" if hosting else "CLIENT", failures])
	get_tree().quit(mini(failures, 100))


func ok(cond: bool, what: String) -> void:
	print("%s %s %s" % ["host  " if hosting else "client", "ok  " if cond else "FAIL", what])
	if not cond: failures += 1


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _until(cond: Callable, limit := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > limit * 1000.0: return false
		await get_tree().process_frame
	return true


@rpc("any_peer", "reliable")
func tell(key: String, v: Variant) -> void:
	shared[key] = v


func _heard(key: String, limit := 15.0) -> Variant:
	if not await _until(func() -> bool: return shared.has(key), limit):
		ok(false, "heard '%s'" % key)
	return shared.get(key)


func _mine() -> int: return Net.local_human_pids()[0]


func _theirs() -> int:
	for pid: int in Net.roster:
		if Net.roster[pid].peer != Net.my_peer(): return pid
	return 0


func _host() -> void:
	ok(await _until(func() -> bool: return Net.roster.size() == 2, 20.0), "client joined")
	await _wait(0.3)
	Game.world.slow_frames = 2
	Settings.put("match/shield_rules", 2)
	ctl.host_start({mode = Defs.Mode.FREE_FOR_ALL, seed = 0, time_of_day = 4, weather = 4, countdown = 0.6, snowmen = false, powerups = false,
		score_limit = 0, time_limit = 5, respawn = 0.5, protection = 0.1})
	ok(await _until(func() -> bool: return ctl.phase() == "playing", 20.0), "playing once the slower client is ready")
	tell.rpc("cfg", ctl.cfg)
	# a claim race over the wire: both stand on it, both ask
	var me: Node = Game.players.get_player(_mine())
	var you: Node = Game.players.get_player(_theirs())
	await _until(func() -> bool: return you.alive)
	for i in 10:
		me.global_position = Vector3(1, 0, 0)
		tell.rpc("stand", Vector3(1.2, 0, 0))
		you.global_position = Vector3(1.2, 0, 0)
		await _wait(0.05)
		pw._spawn(P.COCOA, Vector3(1.1, 0, 0))
		await _wait(0.12)
	await _wait(0.3)
	ok(got.size() == 10, "ten pickups, ten winners: %d" % got.size())
	tell.rpc("got", got)
	# powerups used by the client
	pw.give(_theirs(), P.SNOW_FORT)
	await _heard("fort_raised")
	ok(pw.forts().size() == 1, "client's fort stands here")
	var f: Node = pw._forts.values()[0]
	await _heard("fort_shot")
	await _wait(0.3)
	ok(f.health() < 1.0, "client's hits count: %.3f" % f.health())
	tell.rpc("fort_health", f.health())
	pw.give(_mine(), P.SLOW_TIME)
	pw.use_held(_mine())
	await _wait(0.4)
	ok(Engine.time_scale == 1.0, "nobody's clock changes online")
	ok(ctl.snowman_time_scale() < 1.0, "snowmen slow down instead")
	ok(ctl.speed_limit() == 5.0, "the caster does not")
	tell.rpc("slow", true)
	await _heard("slow_seen")
	# the client is knocked out by us, on its own machine
	tell.rpc("hit_me", _mine())
	ok(await _until(func() -> bool: return ctl.scores()[0].kos == 1), "KO credited on the host")
	ok(ctl.scores()[0].pid == _mine(), "to the right player")
	ok(await _until(func() -> bool: return you.alive, 4.0), "client respawned")
	await _heard("left_soon")
	ok(await _until(func() -> bool: return Net.roster.size() == 1, 10.0), "client left")
	await _wait(0.2)
	ok(ctl.phase() == "playing", "match goes on")
	ok(ctl.scores()[1].left, "row marked")
	pw._spawn(P.GIANT_BALLS, Vector3(9, 0, 0))
	ok(await _until(func() -> bool: return Net.roster.size() == 2, 15.0), "client is back")
	ok(await _until(func() -> bool: var q: Node = Game.players.get_player(_theirs()); return q != null and q.alive, 10.0), "late joiner spawned")
	await _heard("late_ok")
	ctl.finish("score", {winner_pid = _mine()})
	await _wait(0.5)
	ctl.rematch()
	ok(await _until(func() -> bool: return ctl.phase() == "playing", 20.0), "rematch with both")
	await _heard("rematch_ok")
	Net.leave()
	await _wait(0.5)


func _client() -> void:
	Game.world.slow_frames = 90
	ok(await _until(func() -> bool: return ctl.phase() == "loading", 25.0), "host's start reaches us")
	ok(await _until(func() -> bool: return ctl.phase() == "playing", 20.0), "playing")
	var c: Dictionary = await _heard("cfg")
	ok(c == ctl.cfg, "identical rules")
	ok(Game.world.last.seed == c.seed and c.seed > 0 and c.time_of_day < 4 and c.weather < 4, "random choices were settled by the host")
	ok(ctl.rule("match/shield_rules") == 2 and Settings.value("match/shield_rules") == 1, "the host's rules win")
	ok(states.slice(0, 2) == ["loading", "countdown"], "same phases: %s" % [states])
	ok(not Game.players.get_player(_mine()).frozen, "unfrozen")
	ok(absf(ctl.time_left() - 300.0) < 5.0, "match clock %.1f" % ctl.time_left())
	var me: Node = Game.players.get_player(_mine())
	await _heard("stand")
	me.global_position = shared.stand
	var host_got: Array = await _heard("got")
	ok(got.slice(0, 10) == host_got, "both agree who got what: %s" % [got])
	ok(await _until(func() -> bool: return pw.held(_mine()) == P.SNOW_FORT), "given a fort")
	pw.use_held(_mine())
	ok(await _until(func() -> bool: return pw.forts().size() == 1), "raised")
	tell.rpc("fort_raised", true)
	var f: Node = pw._forts.values()[0]
	for i in 5: f.ball_hit({local = true, pos = f._pos[5], normal = Vector3.ZERO, ball = {damage = 12.0, type = 0}})
	tell.rpc("fort_shot", true)
	ok(is_equal_approx(await _heard("fort_health"), f.health()), "same damage on both sides")
	await _heard("slow")
	ok(is_equal_approx(ctl.speed_limit(), 2.0), "a rival's slow time holds us back: %.1f" % ctl.speed_limit())
	tell.rpc("slow_seen", true)
	me.apply_damage(100.0, await _heard("hit_me"), {headshot = true})
	ok(await _until(func() -> bool: return ctl.scores()[0].kos == 1), "score arrives")
	ok(ctl.scores()[0].score == 3, "with the headshot bonus: %d" % ctl.scores()[0].score)
	ok(await _until(func() -> bool: return me.alive and me.spawns == 2, 4.0), "respawned by the host")
	tell.rpc("left_soon", true)
	await _wait(0.3)
	Net.leave()
	ctl.abort_to_menu()
	ok(ctl.phase() == "menu" and Game.state == Game.State.MENU, "back in the menu")
	await _wait(1.2)
	shared.clear()
	states.clear()
	Game.world.slow_frames = 10
	Net.join("127.0.0.1", int(Game.arg("join-port", "0")))
	ok(await _until(func() -> bool: return ctl.phase() == "playing", 20.0), "joined the running match: %s" % [states])
	ok(ctl.scores().any(func(r: Dictionary) -> bool: return r.kos == 1), "with its score")
	ok(ctl.time_left() > 250.0 and ctl.time_left() < 299.0, "and its clock: %.1f" % ctl.time_left())
	ok(await _until(func() -> bool: return pw.active().size() == 1), "pickups")
	ok(pw.forts().size() == 1 and pw.forts()[0].health < 1.0, "and the damaged fort")
	ok(await _until(func() -> bool: var q: Node = Game.players.get_player(_mine()); return q != null and q.alive), "spawned")
	tell.rpc("late_ok", true)
	ok(await _until(func() -> bool: return ctl.phase() == "results"), "results")
	ok(ctl.results().scores.size() >= 2, "with everybody's numbers")
	ok(await _until(func() -> bool: return ctl.phase() == "playing", 20.0), "rematch")
	tell.rpc("rematch_ok", true)
	ok(await _until(func() -> bool: return ctl.phase() == "menu"), "host gone: menu")
	ok(states[-1] == "menu" or states[-1].begins_with("disconnected"), "last word: %s" % states[-1])
	print("client heard: ", lines)
