extends RefCounted
## Turns what happened into points. Observations are taken where they are authoritative (the
## defender's machine for hits, blocks and knock-outs; the thrower's machine for throws; the host
## for snowmen) and reported to the host, which is the only one that changes the book.

const KO := 2
const ASSIST := 1
const HEADSHOT_BONUS := 1
const LONG_BONUS := 1
const DEFLECT_BONUS := 2
const TEAM_KO := -1
const BLOCKS_PER_POINT := 4
const SNOWMAN_POINTS := [1, 1, 2, 2, 2, 2, 5]  # by Defs.Snowman
const HEADSHOT_SNOWMAN := 1
const LONG_THROW := 25.0       # m
const ASSIST_WINDOW := 8.0     # s
const ASSIST_DAMAGE := 15.0
const MULTI_WINDOW := 4.0
const LAUNCHES := 128

var ctl: Node

# this machine's view of recent balls
var _launch := {}          # ball id -> {pos, vel, time, owner}
var _launch_order := []
var _impact := {}          # owner id -> its latest {ball, dist, time, pos}
var _throws := {}          # local pid -> throws not yet reported
var _throws_at := 0.0
var _seen: Array[Callable] = []   # hits wait until the ball that made them has reported its impact

# host only
var _hurt := {}            # victim -> {attacker pid -> {amount, time}}
var _deflected := {}       # ball id -> pid who sent it back
var _recent_kos := {}      # pid -> [clock, ...]
var _block_acc := {}       # pid -> blocks since the last point
var _snow_hits := {}       # snowman id -> {head: pid, long: metres, ball, hits: {pid: time}}
var _leader := {}
var _near_said := {}


func _init(controller: Node) -> void:
	ctl = controller
	Events.ball_thrown.connect(_on_thrown)
	Events.ball_impact.connect(_on_impact)
	Events.shield_blocked.connect(_on_blocked)
	Events.player_damaged.connect(_on_player_damaged)
	Events.player_ko.connect(_on_player_ko)
	Events.snowman_hit.connect(_on_snowman_hit)
	Events.snowman_died.connect(_on_snowman_died)


func reset() -> void:
	for d: Dictionary in [_launch, _impact, _throws, _hurt, _deflected, _recent_kos, _block_acc, _snow_hits, _leader, _near_said]:
		d.clear()
	_launch_order.clear()
	_seen.clear()


# ------------------------------------------------------------------ observing

func _is_mine(pid: int) -> bool:
	return pid > 0 and pid < Defs.SNOWMAN_ID_BASE and pid in Net.local_pids()


func _report(kind: String, data: Dictionary) -> void:
	if not ctl.running():
		return
	if Net.is_host():
		ingest(kind, data, Net.my_peer())
	else:
		ctl._rpc_report.rpc_id(1, kind, data)


func _on_thrown(ball: Dictionary) -> void:
	var id: int = ball.get("id", 0)
	if not _launch.has(id):
		_launch_order.append(id)
		if _launch_order.size() > LAUNCHES:
			_launch.erase(_launch_order.pop_front())
	var owner: int = ball.get("owner", 0)
	_launch[id] = {pos = ball.get("pos", Vector3.ZERO), vel = ball.get("vel", Vector3.ZERO), time = ctl.now(), owner = owner}
	if _is_mine(owner):
		_throws[owner] = _throws.get(owner, 0) + 1


func tick() -> void:
	if not _throws.is_empty() and ctl.now() >= _throws_at:
		_throws_at = ctl.now() + 0.5
		_report("throws", {by = _throws.duplicate()})
		_throws.clear()


func _on_impact(info: Dictionary) -> void:
	var ball: Dictionary = info.get("ball", {})
	var id: int = ball.get("id", 0)
	if info.get("surface", "") in ["player", "snowman"]:
		_impact[int(ball.get("owner", 0))] = {ball = id, time = ctl.now(), pos = info.pos, dist = _flight(id, info.pos)}


func _flight(ball_id: int, to: Vector3) -> float:
	if not _launch.has(ball_id):
		return 0.0
	var d: Vector3 = to - _launch[ball_id].pos
	return Vector2(d.x, d.z).length()


## Which ball did it, and how far did it fly? Damage events do not carry the ball, so match them to
## its impact, or failing that (reports that crossed the network) to the throw that fits best.
func _trace(source: int, pos: Vector3) -> Dictionary:
	var i: Dictionary = _impact.get(source, {})
	if not i.is_empty() and ctl.now() - i.time < 0.3 and i.pos.distance_to(pos) < 2.5:
		return {ball = i.ball, dist = i.dist}
	for k in range(_launch_order.size() - 1, -1, -1):
		var l: Dictionary = _launch[_launch_order[k]]
		var age: float = ctl.now() - l.time
		if age > 5.0:
			break
		var d: Vector3 = pos - l.pos
		var flat := Vector2(d.x, d.z)
		var v := Vector2(l.vel.x, l.vel.z)
		if l.owner == source and flat.normalized().dot(v.normalized()) > 0.9 and v.length() * age > flat.length() * 0.7 \
				and v.length() * age < flat.length() * 2.0 + 4.0:
			return {ball = _launch_order[k], dist = flat.length()}
	return {ball = 0, dist = 0.0}


func _soon(c: Callable) -> void:
	if _seen.is_empty():
		_flush.call_deferred()
	_seen.append(c)


func _flush() -> void:
	var list := _seen.duplicate()
	_seen.clear()
	for c in list: c.call()


func _on_blocked(info: Dictionary) -> void:
	if _is_mine(info.get("pid", 0)):
		var ball: Dictionary = info.get("ball", {})
		if info.get("deflected", false):
			_launch[int(ball.get("id", 0))] = {pos = info.pos, vel = Vector3.ZERO, time = ctl.now(), owner = info.pid}
		_report("block", {pid = info.pid, ball = ball.get("id", 0), deflected = info.get("deflected", false)})


func _on_player_damaged(info: Dictionary) -> void:
	if _is_mine(info.get("pid", 0)):
		_soon(func() -> void:
			var t := _trace(info.get("source", 0), info.get("pos", Vector3.ZERO))
			_report("hurt", {pid = info.pid, source = info.get("source", 0), amount = info.get("amount", 0.0),
				headshot = info.get("headshot", false), ball = t.ball, dist = t.dist}))


func _on_player_ko(pid: int, killer: int) -> void:
	if _is_mine(pid):
		_soon(func() -> void: _report("ko", {pid = pid, killer = killer}))


func _on_snowman_hit(info: Dictionary) -> void:
	if Net.is_host():
		_soon(func() -> void:
			var src: int = info.get("source", 0)
			var t := _trace(src, info.get("pos", Vector3.ZERO))
			_report("snowman_hit", {id = info.id, source = src, zone = str(info.get("zone", "")),
				amount = info.get("amount", 0.0), ball = t.ball, dist = t.dist}))


func _on_snowman_died(info: Dictionary) -> void:
	if Net.is_host():
		_soon(func() -> void: _report("snowman_ko", {id = info.id, kind = info.get("kind", 0), killer = info.get("killer", 0)}))
		ctl.director.on_snowman_died(int(info.id))


# ------------------------------------------------------------------ host

func ingest(kind: String, d: Dictionary, peer: int) -> void:
	# A peer may only speak for the players sitting at it.
	if kind != "throws" and not kind.begins_with("snowman") and not _owned(d.get("pid", 0), peer):
		return
	match kind:
		"throws":
			for pid: int in d.by:
				if _owned(pid, peer):
					ctl.book.row(pid).thrown += int(d.by[pid])
			ctl.mark_dirty()
		"block": _block(d)
		"hurt": _hurt_player(d)
		"ko": _knock_out(d)
		"snowman_hit" when peer == Net.my_peer(): _hurt_snowman(d)
		"snowman_ko" when peer == Net.my_peer(): _smash_snowman(d)


func _owned(pid: int, peer: int) -> bool:
	return Net.roster.has(pid) and int(Net.roster[pid].get("peer", 1)) == peer


func is_player(id: int) -> bool:
	return id > 0 and id < Defs.SNOWMAN_ID_BASE and Net.roster.has(id)


## Allied snowmen work for their owner.
func _credit(id: int) -> int:
	return ctl.ally_owner(id) if id >= Defs.SNOWMAN_ID_BASE else id


func add(pid: int, points: int, reason: String) -> void:
	if points == 0 or not is_player(pid):
		return
	if points > 0 and _doubled(pid):
		points *= 2
	var r: Dictionary = ctl.book.row(pid)
	r.score = maxi(r.score + points, 0)
	if ctl.cfg.teams:
		var t: int = ctl.team_of(pid)
		ctl.book.team[t] = maxi(int(ctl.book.team.get(t, 0)) + points, 0)
	ctl.mark_dirty()
	ctl.cast(&"_rpc_score", [pid, r.score, reason])
	_check_lead()


func _doubled(pid: int) -> bool:
	return Game.powerups.has_method("has_effect") and Game.powerups.has_effect(pid, Defs.Power.DOUBLE_POINTS)


## Hill holding replaces frags as the way to win King of the Hill, so everything else pays less there.
func _ko_points() -> int:
	return 1 if ctl.cfg.mode == Defs.Mode.KING_OF_THE_HILL else KO


func _bonus(n: int) -> int:
	return 0 if ctl.cfg.mode == Defs.Mode.KING_OF_THE_HILL else n


func _block(d: Dictionary) -> void:
	var r: Dictionary = ctl.book.row(d.pid)
	r.blocks += 1
	if d.deflected:
		r.deflects += 1
		_deflected[int(d.ball)] = d.pid
		if _deflected.size() > 64:
			_deflected.erase(_deflected.keys()[0])
	_block_acc[d.pid] = _block_acc.get(d.pid, 0) + 1
	if _block_acc[d.pid] >= BLOCKS_PER_POINT:
		_block_acc[d.pid] = 0
		add(d.pid, _bonus(1), "blocks")
	ctl.mark_dirty()


func _landed(pid: int, amount: float, dist: float) -> void:
	var r: Dictionary = ctl.book.row(pid)
	r.hits += 1
	r.damage += amount
	r.best_throw = maxf(r.best_throw, snappedf(dist, 0.1))
	ctl.mark_dirty()


func _hurt_player(d: Dictionary) -> void:
	var src := _credit(d.source)
	if not is_player(src) or src == d.pid:
		return
	if src == d.source:
		_landed(src, d.amount, d.dist)
	var by: Dictionary = _hurt.get_or_add(d.pid, {})
	var e: Dictionary = by.get(src, {amount = 0.0, time = 0.0})
	if ctl.now() - e.time > ASSIST_WINDOW:
		e.amount = 0.0
	by[src] = {amount = e.amount + float(d.amount), time = ctl.now(), headshot = d.headshot, dist = d.dist, ball = d.ball}


func _knock_out(d: Dictionary) -> void:
	var pid: int = d.pid
	var killer := _credit(d.killer)
	var victim: Dictionary = ctl.book.row(pid)
	victim.deaths += 1
	var run: int = victim.streak
	victim.streak = 0
	var by: Dictionary = _hurt.get(pid, {})
	_hurt.erase(pid)
	if is_player(killer) and killer != pid:
		var r: Dictionary = ctl.book.row(killer)
		if ctl.cfg.teams and ctl.team_of(killer) == ctl.team_of(pid) or not ctl.cfg.pvp:
			add(killer, TEAM_KO, "teammate")
		else:
			var shot: Dictionary = by.get(killer, {})
			var fresh: bool = killer == d.killer and not shot.is_empty() and ctl.now() - shot.time < 1.0
			var points := _ko_points()
			var said := false
			r.kos += 1
			if fresh and _deflected.get(shot.ball, 0) == killer:
				points += _bonus(DEFLECT_BONUS)
				ctl.say("deflect", {n = r.name, v = victim.name}, 2)
				said = true
			if fresh and shot.dist >= LONG_THROW:
				points += _bonus(LONG_BONUS)
				r.long_throws += 1
				if not said: ctl.say("long", {n = r.name, v = victim.name, d = shot.dist}, 2)
				said = true
			if fresh and shot.headshot:
				points += _bonus(HEADSHOT_BONUS)
				r.headshots += 1
				if not said: ctl.say("headshot", {n = r.name, v = victim.name}, 0)
				said = true
			if run >= 5:
				ctl.say("streak_end", {n = r.name, v = victim.name, k = run}, 1)
				said = true
			_run_of(killer, r, said)
			add(killer, points, "ko")
	for helper: int in by:
		if helper != killer and is_player(helper) and ctl.now() - by[helper].time <= ASSIST_WINDOW \
				and by[helper].amount >= ASSIST_DAMAGE:
			ctl.book.row(helper).assists += 1
			add(helper, _bonus(ASSIST), "assist")
	ctl.mark_dirty()
	ctl.player_down(pid)


## Streaks (without being knocked out) and several at once.
func _run_of(pid: int, r: Dictionary, said: bool) -> void:
	r.streak += 1
	r.best_streak = maxi(r.best_streak, r.streak)
	var times: Array = _recent_kos.get_or_add(pid, [])
	times.append(ctl.now())
	while times.size() and ctl.now() - times[0] > MULTI_WINDOW:
		times.pop_front()
	if said:
		return
	var a := {n = r.name}
	if times.size() == 3: ctl.say("multi3", a, 2)
	elif times.size() == 2: ctl.say("multi2", a, 1)
	elif r.streak == 12 or r.streak == 20: ctl.say("streak12", a, 2)
	elif r.streak == 8: ctl.say("streak8", a, 2)
	elif r.streak == 5: ctl.say("streak5", a, 1)
	elif r.streak == 3: ctl.say("streak3", a, 0)
	elif ctl.cfg.pvp: ctl.say_once("first", a, 1)


func _hurt_snowman(d: Dictionary) -> void:
	var src := _credit(d.source)
	if not is_player(src):
		return
	if src == d.source:
		_landed(src, d.amount, d.dist)
	var e: Dictionary = _snow_hits.get_or_add(d.id, {by = {}})
	e.last = {pid = src, own = src == d.source, head = d.zone == "head", dist = d.dist, ball = d.ball, time = ctl.now()}
	e.by[src] = ctl.now()


func _smash_snowman(d: Dictionary) -> void:
	var killer := _credit(d.killer)
	var e: Dictionary = _snow_hits.get(d.id, {})
	_snow_hits.erase(d.id)
	var was_ally: bool = ctl._allies.erase(d.id)
	if was_ally and killer == 0:
		return
	if not is_player(killer):
		return
	var r: Dictionary = ctl.book.row(killer)
	r.snowmen += 1
	var points: int = SNOWMAN_POINTS[clampi(d.kind, 0, SNOWMAN_POINTS.size() - 1)]
	var last: Dictionary = e.get("last", {})
	if last.get("pid", 0) == killer and last.own and ctl.now() - last.time < 1.0:
		if last.head:
			r.headshots += 1
			points += HEADSHOT_SNOWMAN
		if last.dist >= LONG_THROW:
			r.long_throws += 1
			points += LONG_BONUS
			ctl.say("long", {n = r.name, v = "one", d = last.dist}, 0)
		if _deflected.get(last.ball, 0) == killer:
			points += DEFLECT_BONUS
			ctl.say("deflect", {n = r.name, v = "A snowman"}, 0)
	add(killer, _bonus(points), "snowman")
	for helper: int in e.get("by", {}):
		if helper != killer and ctl.now() - e.by[helper] <= ASSIST_WINDOW:
			ctl.book.row(helper).assists += 1
			if d.kind in [Defs.Snowman.BRUTE, Defs.Snowman.KING]:
				add(helper, _bonus(ASSIST), "assist")
	if not ctl.cfg.pvp:
		_run_of(killer, r, d.kind == Defs.Snowman.KING)
	ctl.mark_dirty()


func _check_lead() -> void:
	if not ctl.cfg.pvp:
		return
	var use_teams: bool = ctl.cfg.teams
	var limit := int(ctl.cfg.score_limit)
	var top: Dictionary = ctl.book.leader(use_teams)
	if top.is_empty():
		return
	var key: int = top.team if use_teams else top.pid
	if key != _leader.get("key", 0):
		if _leader.has("key") and top.score >= 4:
			if use_teams: ctl.say("lead_team", {t = key}, 0)
			else: ctl.say("lead_player", {n = ctl.pname(key)}, 0)
		_leader.key = key
	if limit >= 10 and top.score >= limit - 3 and top.score < limit and not _near_said.has(key):
		_near_said[key] = true
		if use_teams: ctl.say("near_limit_team", {t = key}, 2)
		else: ctl.say("near_limit", {n = ctl.pname(key)}, 2)
