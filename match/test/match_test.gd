extends Node3D
## Headless rules and flow test: tools/run.sh --headless --scene res://match/test/match_test.tscn --
## --only=<substring> runs a subset. Exit code = failures.

const Stubs := preload("res://match/test/stubs.gd")
const M := Defs.Mode
const FAST := {countdown = 0.3, intermission = 0.4, respawn = 0.2, protection = 0.05, seed = 7, city_size = 0, powerups = false}

var failures := 0
var checks := 0
var lines: Array[String] = []
var states: Array[String] = []
var bots: Array[int] = []
var ctl: Node


func _ready() -> void:
	Stubs.boot(self)
	ctl = Game.match_ctl
	Events.announce.connect(func(t: String, _p: int) -> void: lines.append(t))
	Events.match_state.connect(func(s: String, _i: Dictionary) -> void: states.append(s))
	await get_tree().process_frame
	for m: Dictionary in get_method_list():
		if m.name.begins_with("test_") and (Game.arg("only") == "" or Game.arg("only") in m.name):
			lines.clear()
			states.clear()
			print("-- ", m.name)
			await call(m.name)
			ctl.abort_to_menu()
			_set_bots(0)
			for k: String in ["access/game_speed", "match/friendly_fire"]: Settings.put(k, Settings.by_key[k].default)
			await _wait(0.05)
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
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < s * 1000.0: await get_tree().process_frame


func _until(cond: Callable, limit := 6.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > limit * 1000.0: return false
		await get_tree().process_frame
	return true


func _set_bots(n: int) -> void:
	while bots.size() > n: Net.remove_bot(bots.pop_back())
	while bots.size() < n: bots.append(Net.add_bot("Rival %d" % (bots.size() + 1)))


func _me() -> int:
	return Net.local_human_pids()[0]


## Starts and waits until play begins.
func _play(cfg: Dictionary, others := 0) -> void:
	_set_bots(others)
	var c := FAST.duplicate()
	c.merge(cfg, true)
	ctl.host_start(c)
	ok(await _until(func() -> bool: return ctl.phase() == "playing"), "reaches playing")
	await _wait(0.1)


func _hit(victim: int, killer: int, amount := 100.0, info := {}) -> void:
	Game.players.get_player(victim).apply_damage(amount, killer, info)
	await get_tree().process_frame # scoring waits for the end of the frame


func _row(pid: int) -> Dictionary:
	for r: Dictionary in ctl.scores():
		if r.pid == pid: return r
	return {}


# ------------------------------------------------------------------

func test_config() -> void:
	Settings.put("match/time_of_day", 4)
	Settings.put("match/weather", 4)
	var c: Dictionary = ctl.Config.resolve({mode = M.FREE_FOR_ALL})
	ok(c.seed > 0, "seed 0 becomes concrete")
	ok(c.time_of_day in [0, 1, 2, 3] and c.weather in [0, 1, 2, 3], "surprise me is resolved")
	for k: String in ctl.Config.KEYS: ok(c.has(k.trim_prefix("match/")), "cfg has " + k)
	for k: String in Settings.by_key:
		if k.begins_with("match/"): ok(k in ctl.Config.KEYS, k + " is replicated")
	Settings.put("match/time_of_day", 2)
	Settings.put("match/weather", 1)
	eq(ctl.Config.resolve({"match/lives": 9}).lives, 9, "accepts full keys")


func test_flow() -> void:
	var before: int = Game.world.generated
	var game_states := []
	var f := func(s: int, _p: int) -> void: game_states.append(s)
	Game.state_changed.connect(f)
	await _play({mode = M.FREE_FOR_ALL, time_of_day = 3, weather = 2, wind = 1.5, snowmen = false}, 2)
	eq(Game.world.generated, before + 1, "city generated once")
	eq(Game.atmosphere.applied, [3, 2, 1.5], "environment applied")
	ok(Game.atmosphere.warmed > 0, "warm_up awaited")
	eq(states[0], "loading", "loading first")
	ok(states.has("countdown") and states[-1] == "playing", "countdown then playing: %s" % [states])
	eq(ctl.rule("match/wind"), 1.5, "rule() returns the match value")
	eq(ctl.rule("deflect"), Settings.value("match/deflect"), "rule() short key")
	for p: Node in Game.players.all():
		eq(p.spawns, 1, "spawned once")
		ok(not p.frozen, "unfrozen at play")
	ctl.finish("score", {winner_pid = _me()})
	eq(ctl.phase(), "results", "results")
	eq(ctl.results().winner_pid, _me(), "winner")
	ctl.rematch()
	ok(await _until(func() -> bool: return ctl.phase() == "playing"), "rematch")
	eq(_row(_me()).score, 0, "scores reset")
	ctl.abort_to_menu()
	eq(ctl.phase(), "menu", "menu")
	eq(game_states, [Game.State.LOADING, Game.State.PLAYING, Game.State.RESULTS, Game.State.LOADING, Game.State.PLAYING, Game.State.MENU], "Game.state order")
	Game.state_changed.disconnect(f)


func test_restart_while_loading() -> void:
	Game.world.slow_frames = 30
	ctl.host_start(FAST.merged({mode = M.FREE_FOR_ALL, seed = 1}, true))
	await _wait(0.02)
	ctl.host_start(FAST.merged({mode = M.SURVIVAL, seed = 2}, true))
	ok(await _until(func() -> bool: return ctl.phase() == "playing"), "second start wins")
	eq(ctl.cfg.mode, M.SURVIVAL, "mode of the second start")
	eq(Game.world.last.seed, 2, "city of the second start")
	ctl.host_start(FAST.merged({mode = M.FREE_FOR_ALL}, true))
	await _wait(0.02)
	ctl.abort_to_menu()
	await _wait(0.6)
	eq(ctl.phase(), "menu", "abort while loading stays in the menu")
	Game.world.slow_frames = 2


func test_ffa_scoring() -> void:
	await _play({mode = M.FREE_FOR_ALL, score_limit = 0, time_limit = 0, snowmen = false}, 2)
	var a := _me()
	var b := bots[0]
	var c := bots[1]
	eq(ctl.time_left(), -1.0, "no limit")
	await _hit(b, c, 40.0)
	await _hit(b, a, 80.0)
	eq(_row(a).score, 2, "KO")
	eq(_row(c).score, 1, "assist")
	eq(_row(c).assists, 1, "assist stat")
	eq(_row(b).deaths, 1, "death")
	ok(ctl.respawn_in(b) >= 0.0, "respawn pending")
	ok(await _until(func() -> bool: return Game.players.get_player(b).alive), "respawned")
	await _wait(0.1)
	await _hit(b, a, 100.0, {headshot = true})
	eq(_row(a).score, 5, "headshot bonus")
	eq(_row(a).headshots, 1, "headshot stat")
	# long throw: launch far away, impact on the player
	await _until(func() -> bool: return Game.players.get_player(b).alive)
	await _wait(0.1)
	var at: Vector3 = Game.players.get_player(b).head_position()
	Events.ball_thrown.emit({id = 55, owner = a, team = 0, pos = at + Vector3(31, 0, 0), vel = Vector3.ZERO, radius = 0.05, type = 0})
	Events.ball_impact.emit({ball = {id = 55, owner = a}, pos = at, normal = Vector3.UP, surface = "player", speed = 10.0})
	await _hit(b, a)
	eq(_row(a).score, 8, "long throw bonus")
	eq(_row(a).best_throw, 31.0, "best throw")
	await _wait(0.6)
	eq(_row(a).thrown, 1, "thrown")
	# deflect kill
	await _until(func() -> bool: return Game.players.get_player(b).alive)
	await _wait(0.1)
	at = Game.players.get_player(b).head_position()
	Events.shield_blocked.emit({pid = c, ball = {id = 77, owner = b}, pos = at + Vector3(5, 0, 0), normal = Vector3.UP, speed = 9.0, deflected = true})
	Events.ball_impact.emit({ball = {id = 77, owner = c}, pos = at, normal = Vector3.UP, surface = "player", speed = 10.0})
	await _hit(b, c)
	eq(_row(c).score, 1 + 2 + 2, "deflect bonus")
	eq(_row(c).deflects, 1, "deflect stat")
	for i in 3: Events.shield_blocked.emit({pid = c, ball = {id = 80 + i, owner = b}, pos = at, normal = Vector3.UP, speed = 9.0, deflected = false})
	eq(_row(c).blocks, 4, "blocks")
	eq(_row(c).score, 6, "every fourth block is a point")
	# own goal
	await _until(func() -> bool: return Game.players.get_player(b).alive)
	var s: int = _row(b).score
	await _wait(0.1)
	await _hit(b, b)
	eq(_row(b).score, s, "no points for hitting yourself")
	eq(ctl.scores()[0].pid, a, "sorted")
	print("   ", lines)


func test_ffa_score_limit() -> void:
	await _play({mode = M.FREE_FOR_ALL, score_limit = 5, snowmen = false, respawn = 0}, 1)
	for i in 3:
		await _until(func() -> bool: return Game.players.get_player(bots[0]).alive)
		await _wait(0.12)
		await _hit(bots[0], _me())
	ok(await _until(func() -> bool: return ctl.phase() == "results", 2.0), "ends at the limit")
	eq(ctl.results().reason, "score", "reason")
	eq(ctl.results().winner_pid, _me(), "winner")
	ok(ctl.results().scores.size() == 2, "scores in results")


func test_time_limit_and_tie() -> void:
	await _play({mode = M.FREE_FOR_ALL, time_limit = 0.02, score_limit = 0, overtime = 0.5, snowmen = false}, 1)
	ok(ctl.time_left() > 0.0 and ctl.time_left() < 1.3, "time left")
	ok(await _until(func() -> bool: return ctl.in_overtime(), 3.0), "tie goes to overtime")
	ok(await _until(func() -> bool: return ctl.phase() == "results", 2.0), "overtime ends")
	ok(ctl.results().draw, "draw")
	await _play({mode = M.FREE_FOR_ALL, time_limit = 0.02, score_limit = 0, overtime = 5.0, snowmen = false}, 1)
	await _until(func() -> bool: return ctl.in_overtime(), 3.0)
	await _hit(_me(), bots[0])
	ok(await _until(func() -> bool: return ctl.phase() == "results", 1.0), "next point decides")
	eq(ctl.results().winner_pid, bots[0], "winner of overtime")
	await _play({mode = M.FREE_FOR_ALL, time_limit = 0.02, score_limit = 0, snowmen = false}, 1)
	await _hit(bots[0], _me())
	ok(await _until(func() -> bool: return ctl.phase() == "results", 3.0), "time limit")
	eq([ctl.results().reason, ctl.results().winner_pid], ["time", _me()], "leader wins on time")


func test_teams() -> void:
	await _play({mode = M.TEAM_BATTLE, score_limit = 6, snowmen = false, respawn = 0}, 5)
	var sides := {1: [], 2: []}
	for pid: int in Net.roster: sides[int(Net.roster[pid].team)].append(pid)
	eq([sides[1].size(), sides[2].size()], [3, 3], "balanced")
	var red: int = sides[1][0]
	var red2: int = sides[1][1]
	var blue: int = sides[2][0]
	await _wait(0.1)
	ok(not ctl.can_hurt(red, 1, red2), "no friendly fire")
	ok(ctl.can_hurt(red, 1, blue), "enemies can be hurt")
	ok(ctl.can_hurt(1001, Defs.Team.SNOWMEN, red), "snowmen hurt everyone")
	ctl.register_ally(1002, red)
	ok(not ctl.can_hurt(1002, 1, red2), "ally spares the team")
	ok(ctl.can_hurt(1002, 1, blue), "ally hurts rivals")
	for i in 3:
		await _until(func() -> bool: return Game.players.get_player(blue).alive)
		await _wait(0.12)
		await _hit(blue, red, 100.0, {team = 1})
	ok(await _until(func() -> bool: return ctl.phase() == "results", 2.0), "team limit")
	eq(ctl.results().winner_team, 1, "winning team")
	eq(ctl.team_scores().get(1, 0), 6, "team score")
	await _play({mode = M.TEAM_BATTLE, friendly_fire = true, score_limit = 0, snowmen = false}, 3)
	var mates: Array = Net.roster.keys().filter(func(p: int) -> bool: return Net.roster[p].team == Net.roster[_me()].team and p != _me())
	await _wait(0.1)
	await _hit(mates[0], _me())
	eq(_row(mates[0]).deaths, 1, "friendly fire hurts")
	eq(_row(_me()).kos, 0, "and is not a KO")


func test_auto_balance_moves_bots() -> void:
	_set_bots(4)
	for b: int in bots: Net.set_team(b, Defs.Team.RED)
	Net.set_team(_me(), Defs.Team.RED)
	await _play({mode = M.TEAM_BATTLE, snowmen = false}, 4)
	var n := {1: 0, 2: 0}
	for pid: int in Net.roster: n[int(Net.roster[pid].team)] += 1
	ok(absi(n[1] - n[2]) <= 1, "balanced from 5-0: %s" % n)
	eq(int(Net.roster[_me()].team), Defs.Team.RED, "the person keeps their side")
	Net.set_team(_me(), 0)


func test_hill() -> void:
	await _play({mode = M.KING_OF_THE_HILL, score_limit = 3, hill_point = 0.2, hill_hold = 60, snowmen = false}, 1)
	var h: Dictionary = ctl.hill()
	ok(h.active, "ring is up")
	var me: Node = Game.players.get_player(_me())
	var foe: Node = Game.players.get_player(bots[0])
	foe.global_position = Vector3(200, 0, 0)
	me.global_position = h.pos
	await _wait(1.0)
	ok(ctl.hill().progress > 0.2 and ctl.hill().holder_pid == 0, "claiming takes a moment")
	foe.global_position = h.pos + Vector3(1, 0, 0)
	await _wait(0.1)
	var p0: float = ctl.hill().progress
	await _wait(0.3)
	ok(ctl.hill().contested and is_equal_approx(ctl.hill().progress, p0), "contested ring stops the clock")
	foe.global_position = Vector3(200, 0, 0)
	ok(await _until(func() -> bool: return ctl.hill().holder_pid == _me(), 4.0), "claimed")
	ok(await _until(func() -> bool: return ctl.phase() == "results", 3.0), "wins by holding")
	eq(ctl.results().winner_pid, _me(), "holder wins")
	await _play({mode = M.KING_OF_THE_HILL, hill_hold = 0.6, snowmen = false}, 1)
	var first: Vector3 = ctl.hill().pos
	ok(await _until(func() -> bool: return ctl.hill().pos != first, 2.0), "ring moves")
	await _play({mode = M.KING_OF_THE_HILL, teams = true, hill_point = 0.1, snowmen = false}, 3)
	Game.players.get_player(_me()).global_position = ctl.hill().pos
	ok(await _until(func() -> bool: return ctl.team_scores().get(ctl.team_of(_me()), 0) >= 2, 5.0), "team hill scores")


func test_survival_waves() -> void:
	await _play({mode = M.SURVIVAL, lives = 2, difficulty = 1})
	var kinds_seen := {}
	eq(ctl.lives(_me()), 2, "lives")
	for w in 6:
		ok(await _until(func() -> bool: return ctl.wave() == w + 1, 8.0), "wave %d starts" % (w + 1))
		var guard := Time.get_ticks_msec()
		while ctl.wave() == w + 1 and ctl.phase() == "playing" and Time.get_ticks_msec() - guard < 60000:
			ctl.director._next_spawn = 0.0
			for id: int in Game.snowmen.men.keys():
				kinds_seen[Game.snowmen.men[id].kind] = true
				Game.snowmen.kill(id, _me(), "head")
			await get_tree().process_frame
		eq(ctl.phase(), "intermission", "break after wave %d" % (w + 1))
	ok(kinds_seen.has(Defs.Snowman.KING), "King in wave 5")
	ok(kinds_seen.has(Defs.Snowman.BRUTE) and kinds_seen.has(Defs.Snowman.BOMBER), "composition escalates: %s" % [kinds_seen.keys()])
	ok(_row(_me()).snowmen > 20 and _row(_me()).score > 20, "snowman points")
	await _until(func() -> bool: return ctl.phase() == "playing", 4.0)
	await _hit(_me(), 1001, 100.0, {team = 3})
	eq(ctl.lives(_me()), 1, "life lost")
	await _until(func() -> bool: return Game.players.get_player(_me()).alive)
	await _wait(0.1)
	await _hit(_me(), 1001, 100.0, {team = 3})
	eq(ctl.phase(), "results", "out of lives ends the match")
	eq([ctl.results().reason, ctl.results().wave], ["overrun", 7], "overrun at wave 7")
	print("   ", lines.slice(0, 14))


func test_survival_coop_revive() -> void:
	await _play({mode = M.SURVIVAL, lives = 1}, 1)
	await _until(func() -> bool: return ctl.wave() == 1)
	ok(not ctl.can_hurt(_me(), 0, bots[0]), "co-op: no friendly fire")
	await _hit(bots[0], 1001, 100.0, {team = 3})
	ok(ctl.is_out(bots[0]), "out")
	eq(ctl.phase(), "playing", "team fights on")
	var t0 := Time.get_ticks_msec()
	while ctl.phase() == "playing" and Time.get_ticks_msec() - t0 < 15000:
		ctl.director._next_spawn = 0.0
		for id: int in Game.snowmen.men.keys(): Game.snowmen.kill(id, _me())
		await get_tree().process_frame
	ok(Game.players.get_player(bots[0]).alive, "back after the wave")
	eq(ctl.lives(bots[0]), 1, "with one life")


func test_waves_scale() -> void:
	var d: RefCounted = ctl.director
	var size := func(n: int, p: int, diff: int) -> float:
		var s := 0
		for i in 20: s += d.wave_list(n, p, diff, 1.0, true).size()
		return s / 20.0
	print("   wave sizes 1p normal: ", range(1, 13).map(func(n: int) -> float: return size.call(n, 1, 1)))
	print("   wave sizes 4p hard:   ", range(1, 13).map(func(n: int) -> float: return size.call(n, 4, 2)))
	ok(size.call(1, 1, 1) >= 3 and size.call(1, 1, 1) <= 8, "first wave is gentle")
	ok(size.call(8, 1, 1) > size.call(2, 1, 1), "waves grow")
	ok(size.call(3, 4, 1) > size.call(3, 1, 1), "more players, more snowmen")
	for i in 10:
		ok(d.wave_list(5, 1, 1, 1.0, true).has(Defs.Snowman.KING), "King every fifth wave")
		ok(not d.wave_list(5, 1, 1, 1.0, false).has(Defs.Snowman.KING), "bosses can be turned off")
		ok(not d.wave_list(1, 1, 4, 3.0, true).any(func(k: int) -> bool: return k != Defs.Snowman.GRUNT), "only grunts at first")


func test_boss_rush() -> void:
	await _play({mode = M.BOSS_RUSH, boss_rounds = 2, lives = 0})
	eq(ctl.lives(_me()), -1, "unlimited lives")
	var t0 := Time.get_ticks_msec()
	var kings := 0
	while ctl.phase() != "results" and Time.get_ticks_msec() - t0 < 30000:
		ctl.director._next_spawn = 0.0
		for id: int in Game.snowmen.men.keys():
			if Game.snowmen.men[id].kind == Defs.Snowman.KING: kings += 1
			Game.snowmen.kill(id, _me())
		await get_tree().process_frame
	eq(ctl.results().get("reason"), "victory", "victory")
	eq(kings, 2, "one King a round")


func test_sandbox() -> void:
	await _play({mode = M.SANDBOX})
	ok(not ctl.can_hurt(1001, Defs.Team.SNOWMEN, _me()), "nothing hurts")
	ctl.director._next_spawn = 0.0
	ok(await _until(func() -> bool: return Game.snowmen.men.size() > 0), "snowmen come")
	var n := 0
	for i in 12:
		ctl.director._next_spawn = 0.0
		for id: int in Game.snowmen.men.keys():
			Game.snowmen.kill(id, _me())
			n += 1
		await _wait(0.03)
	ok(n >= 5, "and keep coming")
	eq(ctl.phase(), "playing", "endless")
	var before: int = _row(_me()).score
	var body: Node = ctl.targets._bodies[2]
	var face: Vector3 = body.global_transform * Vector3(0, -0.5, 0.03)
	body.on_ball_hit({ball = {id = 5, owner = _me(), radius = 0.05}, pos = face, normal = body.global_basis.z, vel = -body.global_basis.z * 15.0, local = true})
	eq(_row(_me()).score, before + 3, "bullseye scores")
	await _wait(0.1)
	ok(absf(ctl.targets._swing[2].x) > 0.02, "target swings")


func test_roamers_and_powerups_in_pvp() -> void:
	await _play({mode = M.FREE_FOR_ALL, snowmen = true, powerups = true, powerup_rate = 3.0}, 1)
	ctl.director._next_spawn = 0.0
	ok(await _until(func() -> bool: ctl.director._next_spawn = 0.0; return Game.snowmen.men.size() >= 3, 3.0), "third faction roams")
	ok(await _until(func() -> bool: return Game.powerups.active().size() > 0, 5.0), "powerups appear")
	await _play({mode = M.FREE_FOR_ALL, snowmen = false}, 1)
	ctl.director._next_spawn = 0.0
	await _wait(0.3)
	eq(Game.snowmen.men.size(), 0, "snowmen can be turned off")


func test_protection_and_spawns() -> void:
	await _play({mode = M.FREE_FOR_ALL, protection = 5.0, snowmen = false, score_limit = 0}, 3)
	var foe: Node = Game.players.get_player(bots[0])
	foe.apply_damage(100.0, _me())
	ok(not foe.alive, "no protection at the opening bell")
	await _until(func() -> bool: return foe.alive)
	foe.apply_damage(100.0, _me())
	ok(foe.alive and ctl.is_protected(bots[0]), "protected after a respawn")
	Events.ball_thrown.emit({id = 1, owner = bots[0], pos = Vector3.ZERO})
	ok(not ctl.is_protected(bots[0]), "throwing ends protection")
	var min_d := INF
	for i in 12:
		var x: Transform3D = ctl.spawns.pick(bots[1])
		for p: Node in Game.players.all():
			if p.pid != bots[1]: min_d = minf(min_d, p.global_position.distance_to(x.origin))
	ok(min_d > 12.0, "spawns away from rivals (closest %.1f m)" % min_d)


func test_leaver_and_newcomer() -> void:
	await _play({mode = M.FREE_FOR_ALL, snowmen = false}, 2)
	Net.remove_bot(bots.pop_back())
	await _wait(0.1)
	eq(ctl.scores().filter(func(r: Dictionary) -> bool: return r.left).size(), 1, "row kept, marked left")
	bots.append(Net.add_bot("Late"))
	await _wait(0.2)
	ok(Game.players.get_player(bots[-1]).alive, "newcomer is spawned")


func test_game_speed() -> void:
	Settings.put("access/game_speed", 0.6)
	await _play({mode = M.SURVIVAL})
	ok(is_equal_approx(Engine.time_scale, 0.6), "solo speed applies: %s" % Engine.time_scale)
	eq(Engine.physics_ticks_per_second, 150, "physics rate compensated")
	ctl.abort_to_menu()
	ok(is_equal_approx(Engine.time_scale, 1.0), "normal in the menu")
	eq(Engine.physics_ticks_per_second, 90, "physics rate restored")
	await _play({mode = M.SURVIVAL}, 0)
	Net.set_local_slots([{kind = 1}, {kind = 2}])
	await _wait(0.1)
	ok(is_equal_approx(Engine.time_scale, 1.0), "not with a second person")
	Net.set_local_slots([{kind = 1}])


func test_lines() -> void:
	for k: String in ctl.Lines.L:
		for v in ctl.Lines.variants(k):
			var t: String = ctl.Lines.text(k, v, {n = "Ada", v = "Bo", k = 3, c = 4, t = 1, d = 30.0})
			ok(not "{" in t, "line %s formats: %s" % [k, t])
	ok("98 feet" in _imperial(), "units follow the setting")


func _imperial() -> String:
	Settings.put("ui/units", 1)
	var t: String = ctl.Lines.text("long", 0, {n = "Ada", v = "Bo", d = 30.0})
	Settings.put("ui/units", 0)
	return t
