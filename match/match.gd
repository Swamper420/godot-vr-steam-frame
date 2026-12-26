extends Node3D
## Match: flow, rules, scoring and replication. The host decides, every peer runs the same
## presentation. See docs/ARCHITECTURE.md for the contract.
##
## Extra public API besides the contract:
##   rule(key) -> Variant            host's value of a match/* setting (falls back to Settings)
##   hostile(id, team, victim_pid)   could this attacker ever hurt the victim (ignores protection/phase)
##   damage_scale(pid) -> float      match/player_damage
##   is_protected(pid), respawn_in(pid), is_out(pid), remaining() (snowmen left in the wave)
##   phase_left() -> float           countdown / intermission / overtime seconds, -1 when not timed
##   results() -> Dictionary         {reason, draw, winner_pid, winner_team, wave, duration, scores, team_scores, awards}
##   hill() -> Dictionary            {active, pos, radius, holder_pid, holder_team, contested, progress, moves_in}
##   snowman_time_scale() -> float   < 1 while slow time runs in a networked match
##   register_ally(id, owner_pid), ally_owner(id)
##   now() -> float                  match clock: real seconds, stops while the tree is paused

const Config := preload("res://match/match_config.gd")
const ScoreBook := preload("res://match/score_book.gd")
const Scoring := preload("res://match/scoring.gd")
const Director := preload("res://match/director.gd")
const Hill := preload("res://match/hill.gd")
const Bots := preload("res://match/bots.gd")
const Targets := preload("res://match/targets.gd")
const Spawns := preload("res://match/spawns.gd")
const Lines := preload("res://match/lines.gd")

signal scores_changed

const SYNC_INTERVAL := 0.25

var cfg := {}
var book := ScoreBook.new()

var _request := {}
var _phase := "menu"
var _phase_end := -1.0
var _match_end := -1.0
var _overtime := false
var _epoch := 0
var _clock := 0.0
var _started_at := 0.0
var _generating := false
var _results := {}

var _wave := 0
var _remaining := 0
var _lives := {}         # pid -> lives left (only in modes with lives)
var _out := {}           # pid -> true, waiting for the wave to clear
var _respawn_at := {}    # pid -> clock
var _protected := {}     # pid -> clock
var _allies := {}        # snowman id -> owner pid
var _placed := {}        # host: pid -> has been spawned in this match

var _waiting := {}       # host: peers still loading
var _loaded := {}        # host: peers that finished loading this epoch
var _load_deadline := -1.0
var _dirty := false
var _sync_at := 0.0
var _count_shown := 0
var _said := {}          # one-shot announcements this match
var _quiet_until := 0.0

var scoring: RefCounted
var director: RefCounted
var spawns: RefCounted
var hill_node: Node3D
var bots: Node
var targets: Node3D


func _ready() -> void:
	scoring = Scoring.new(self)
	director = Director.new(self)
	spawns = Spawns.new(self)
	hill_node = Hill.new()
	hill_node.name = "Hill"
	hill_node.ctl = self
	add_child(hill_node)
	bots = Bots.new()
	bots.name = "Bots"
	bots.ctl = self
	add_child(bots)
	targets = Targets.new()
	targets.name = "Targets"
	targets.ctl = self
	add_child(targets)
	Events.ball_thrown.connect(_on_ball_thrown)
	Net.roster_changed.connect(_on_roster_changed)
	Net.connected.connect(_on_net_connected)
	Net.disconnected.connect(_on_net_disconnected)
	multiplayer.peer_disconnected.connect(_on_peer_left)
	Settings.watch("access/game_speed", self, func(_v: Variant) -> void: _apply_time_scale())


func _exit_tree() -> void:
	Engine.time_scale = 1.0


# ------------------------------------------------------------------ public: flow

func host_start(request := {}) -> void:
	if not Net.is_host():
		push_warning("match: only the host can start a match")
		return
	_request = request.duplicate()
	if not _request.has("bots") and Game.has_arg("bots"):
		_request.bots = int(Game.arg("bots"))
	var c: Dictionary = Config.resolve(_request)
	bots.set_count(int(c.bots))
	_assign_teams(c)
	c.epoch = _epoch + 1
	_waiting.clear()
	_loaded.clear()
	_waiting[Net.my_peer()] = true
	if Net.is_online():
		for p in multiplayer.get_peers():
			_waiting[p] = true
	_load_deadline = -1.0
	cast(&"_rpc_load", [c])


func rematch() -> void:
	if Net.is_host():
		if _phase != "loading":
			host_start(_request)
	else:
		_rpc_want_rematch.rpc_id(1)


func abort_to_menu() -> void:
	if Net.is_host():
		cast(&"_rpc_menu", [""])
	else:
		if Net.has_method("leave"):
			Net.leave()
		_to_menu("")


# ------------------------------------------------------------------ public: queries

func phase() -> String:
	return _phase


func now() -> float:
	return _clock


## Seconds left on the match clock (countdown and breaks report their own). -1: no limit.
func time_left() -> float:
	if _phase == "playing" and not _overtime:
		return maxf(_match_end - _clock, 0.0) if _match_end >= 0.0 else -1.0
	return phase_left()


func phase_left() -> float:
	return maxf(_phase_end - _clock, 0.0) if _phase_end >= 0.0 else -1.0


func in_overtime() -> bool:
	return _overtime


func scores() -> Array[Dictionary]:
	return book.sorted()


func team_scores() -> Dictionary:
	return book.team.duplicate()


func wave() -> int:
	return _wave


func remaining() -> int:
	return _remaining


func results() -> Dictionary:
	return _results


## Lives left; -1 when the mode has none or they are unlimited.
func lives(pid: int) -> int:
	return _lives.get(pid, -1)


func is_out(pid: int) -> bool:
	return _out.has(pid)


## Seconds until this player is back; -1 when not waiting.
func respawn_in(pid: int) -> float:
	return maxf(_respawn_at[pid] - _clock, 0.0) if _respawn_at.has(pid) else -1.0


func is_protected(pid: int) -> bool:
	return _protected.has(pid) and _protected[pid] > _clock


func hill() -> Dictionary:
	return hill_node.info()


func running() -> bool:
	return _phase == "playing" or _phase == "intermission"


func rule(key: String) -> Variant:
	var k := key.trim_prefix(Config.PREFIX)
	if cfg.has(k):
		return cfg[k]
	return Settings.value(Config.PREFIX + k)


## The host's movement limit in m/s, the same for everybody. Lower while a rival's slow time runs over
## the network; without a pid that applies when it is aimed at everyone on this machine.
func speed_limit(pid := 0) -> float:
	var v := float(rule("match/speed_limit"))
	if _slow_time() and Game.powerups.has_method("speed_multiplier"):
		var k := 0.0
		for p: int in ([pid] if pid else Net.local_pids()):
			k = maxf(k, Game.powerups.speed_multiplier(p))
		v *= k if k > 0.0 else 1.0
	return v


func damage_scale(_pid := 0) -> float:
	return float(rule("match/player_damage"))


func can_hurt(attacker_id: int, attacker_team: int, victim_pid: int) -> bool:
	if not running() or is_protected(victim_pid):
		return false
	return hostile(attacker_id, attacker_team, victim_pid)


func hostile(attacker_id: int, attacker_team: int, victim_pid: int) -> bool:
	if cfg.get("mode", -1) == Defs.Mode.SANDBOX or attacker_id == victim_pid:
		return false
	if attacker_id >= Defs.SNOWMAN_ID_BASE:
		if attacker_team == Defs.Team.SNOWMEN:
			return true
		attacker_id = ally_owner(attacker_id)
		if attacker_id == victim_pid:
			return false
	elif attacker_id <= 0:
		return true # the city itself, or a snowman ball that lost its owner
	if not cfg.get("pvp", false):
		return bool(rule("match/friendly_fire"))
	if cfg.get("teams", false):
		if attacker_team == Defs.Team.NONE:
			attacker_team = team_of(attacker_id)
		return attacker_team != team_of(victim_pid) or bool(rule("match/friendly_fire"))
	return true


func team_of(pid: int) -> int:
	if not cfg.get("teams", false):
		return Defs.Team.NONE
	return int(Net.roster[pid].get("team", 0)) if Net.roster.has(pid) else int(book.rows.get(pid, {}).get("team", 0))


func register_ally(id: int, owner_pid: int) -> void:
	_allies[id] = owner_pid


func ally_owner(id: int) -> int:
	return _allies.get(id, 0)


## Slow time bends the whole world when everyone shares one machine. Over the network nobody's
## clock may change, so the snowmen (and rivals' feet, see powerups.speed_multiplier) slow down instead.
func snowman_time_scale() -> float:
	if Net.is_online() and _slow_time():
		return Game.powerups.SLOW_SNOWMEN
	return 1.0


# ------------------------------------------------------------------ helpers used by the parts

## Runs an "authority" RPC on every peer including this one.
func cast(method: StringName, args: Array) -> void:
	if Net.is_online():
		callv(&"rpc", [method] + args)
	callv(method, args)


func mark_dirty() -> void:
	_dirty = true


func player(pid: int) -> Node:
	return Game.players.get_player(pid) if Game.players.has_method("get_player") else null


func players() -> Array:
	return Game.players.all() if Game.players.has_method("all") else []


func alive(p: Node) -> bool:
	return is_instance_valid(p) and bool(p.get("alive"))


func pids() -> Array:
	return Net.roster.keys()


## only_pid > 0: heard only on the machine where that player sits.
func say(key: String, args := {}, priority := 1, only_pid := 0) -> void:
	if priority <= 0:
		if _clock < _quiet_until:
			return
	_quiet_until = _clock + 2.5
	cast(&"_rpc_say", [key, randi() % Lines.variants(key), args, priority, only_pid])


func say_once(key: String, args := {}, priority := 1) -> void:
	if not _said.has(key):
		_said[key] = true
		say(key, args, priority)


func pname(id: int) -> String:
	if id >= Defs.SNOWMAN_ID_BASE:
		var o := ally_owner(id)
		return "%s's snowman" % pname(o) if o else "A snowman"
	if book.rows.has(id):
		return book.rows[id].name
	return str(Net.roster[id].get("name", "Somebody")) if Net.roster.has(id) else "Somebody"


# ------------------------------------------------------------------ loading

func _assign_teams(c: Dictionary) -> void:
	if not c.teams:
		return
	# Keep the sides people picked, place the undecided, then move bots first and the most
	# recent arrivals second until the sides differ by at most one.
	var sides := {Defs.Team.RED: [], Defs.Team.BLUE: []}
	var free := []
	var ids: Array = Net.roster.keys()
	ids.sort()
	for pid: int in ids:
		var t: int = Net.roster[pid].get("team", 0)
		if sides.has(t): sides[t].append(pid)
		else: free.append(pid)
	for pid: int in free:
		(sides[1] if sides[1].size() <= sides[2].size() else sides[2]).append(pid)
	while absi(sides[1].size() - sides[2].size()) > 1:
		var from: Array = sides[1] if sides[1].size() > sides[2].size() else sides[2]
		var to: Array = sides[2] if from == sides[1] else sides[1]
		var pick: int = from.size() - 1
		for i in from.size():
			if int(Net.roster[from[i]].get("kind", 0)) == Defs.Kind.BOT:
				pick = i
		to.append(from[pick])
		from.remove_at(pick)
	for t: int in sides:
		for pid: int in sides[t]:
			_set_team(pid, t)


func _set_team(pid: int, t: int) -> void:
	if int(Net.roster[pid].get("team", 0)) == t:
		return
	if Net.has_method("set_team"):
		Net.set_team(pid, t)
	else:
		Net.roster[pid].team = t


@rpc("authority", "reliable")
func _rpc_load(c: Dictionary) -> void:
	_epoch = c.epoch
	cfg = c
	_reset_round()
	_set_phase("loading", -1.0, cfg)
	Game.set_state(Game.State.LOADING)
	_apply_time_scale()
	_clear_field()
	_load_here(_epoch)


func _load_here(e: int) -> void:
	# A second start may arrive while the previous city is still being built.
	while _generating:
		await get_tree().process_frame
	if e != _epoch:
		return
	_generating = true
	await get_tree().process_frame # let the loading view show
	if Game.world.has_method("generate"):
		await Game.world.generate(cfg)
	if e == _epoch:
		if Game.atmosphere.has_method("apply_environment"):
			Game.atmosphere.apply_environment(int(cfg.time_of_day), int(cfg.weather), float(cfg.wind))
		if Game.atmosphere.has_method("warm_up"):
			await Game.atmosphere.warm_up()
	_generating = false
	if e != _epoch:
		return
	if Game.snowmen.has_method("set_difficulty"):
		Game.snowmen.set_difficulty(int(cfg.difficulty))
	spawns.refresh()
	hill_node.prepare(cfg)
	targets.prepare(cfg)
	if Net.is_host():
		_load_deadline = _clock + float(cfg.load_timeout)
		_peer_loaded(Net.my_peer())
	else:
		_rpc_ready.rpc_id(1, e)


@rpc("any_peer", "reliable")
func _rpc_ready(e: int) -> void:
	if Net.is_host() and e == _epoch:
		_peer_loaded(multiplayer.get_remote_sender_id())


func _peer_loaded(peer: int) -> void:
	_loaded[peer] = true
	_waiting.erase(peer)
	if _phase == "loading":
		return # _process starts the countdown once everybody is here
	if _phase == "countdown" or running():
		_admit(peer)


## Brings a peer that finished loading after the start into the running match.
func _admit(peer: int) -> void:
	var e := _epoch
	var deadline := _clock + 8.0
	while _pids_of(peer).is_empty() and _clock < deadline:
		await get_tree().process_frame
	if e != _epoch or not _loaded.has(peer) or not (running() or _phase == "countdown"):
		return
	_enlist()
	_rpc_join.rpc_id(peer, _state())
	for pid: int in _pids_of(peer):
		_placed[pid] = true
		if _phase != "countdown":
			say("joined", {n = pname(pid)}, 0)
		cast(&"_rpc_respawn", [pid, spawns.pick(pid), float(cfg.protection), _phase == "countdown"])


func _pids_of(peer: int) -> Array:
	return Net.roster.keys().filter(func(p: int) -> bool: return int(Net.roster[p].get("peer", 1)) == peer)


## Rows, lives and sides for everybody in the roster (host).
func _enlist() -> void:
	if cfg.teams:
		for pid: int in Net.roster:
			if int(Net.roster[pid].get("team", 0)) not in [Defs.Team.RED, Defs.Team.BLUE]:
				var n := [0, 0, 0]
				for q: int in Net.roster:
					n[clampi(int(Net.roster[q].get("team", 0)), 0, 2)] += 1
				_set_team(pid, Defs.Team.RED if n[1] <= n[2] else Defs.Team.BLUE)
	book.refresh(Net.roster, cfg.teams)
	if cfg.has_lives and int(cfg.lives) > 0:
		for pid: int in Net.roster:
			if not _lives.has(pid):
				_lives[pid] = int(cfg.lives)
	mark_dirty()


# ------------------------------------------------------------------ countdown, play, results

func _begin_countdown() -> void:
	_enlist()
	var where := {}
	for pid: int in Net.roster:
		if _loaded.has(int(Net.roster[pid].get("peer", 1))):
			where[pid] = spawns.pick(pid, true)
			_placed[pid] = true
	cast(&"_rpc_countdown", [where, float(cfg.countdown), _state()])


@rpc("authority", "reliable")
func _rpc_countdown(where: Dictionary, seconds: float, state: Dictionary) -> void:
	if _phase != "loading" or _generating:
		return # this peer is still loading; the host admits it later
	_apply_state(state)
	if Game.players.has_method("spawn_all"):
		Game.players.spawn_all()
	for pid: int in where:
		_place(pid, where[pid])
		_freeze(pid, true)
	_count_shown = 0
	_set_phase("countdown", seconds, {left = ceili(seconds)})
	Game.set_state(Game.State.PLAYING)


@rpc("authority", "reliable")
func _rpc_play() -> void:
	if _phase != "countdown":
		return
	_started_at = _clock
	if cfg.pvp and float(cfg.time_limit) > 0.0:
		_match_end = _clock + float(cfg.time_limit) * 60.0
	_start_play()
	_set_phase("playing", -1.0, cfg)


func _start_play() -> void:
	for pid: int in Net.roster:
		_freeze(pid, false)
	if Game.powerups.has_method("start"):
		Game.powerups.start(cfg)
	hill_node.start()
	targets.start()
	bots.start()


func _host_play() -> void:
	cast(&"_rpc_play", [])
	say(["go_survival", "go_ffa", "go_team", "go_hill", "go_boss", "go_sandbox"][cfg.mode]
		+ ("_open" if cfg.pvp and int(cfg.score_limit) <= 0 else ""), {k = cfg.score_limit}, 2)
	director.begin()


func finish(reason: String, info := {}) -> void:
	if not Net.is_host() or not running():
		return
	var r := {
		reason = reason, draw = false, winner_pid = 0, winner_team = 0, mode = cfg.mode, wave = _wave,
		duration = _clock - _started_at, scores = book.sorted().duplicate(true), team_scores = team_scores(),
		awards = book.awards(),
	}
	r.merge(info, true)
	cast(&"_rpc_results", [r, _state()])
	match reason:
		"overrun": say("overrun", {k = _wave}, 3)
		"victory": say("victory", {}, 3)
		_:
			if r.draw: say("draw", {}, 3)
			elif r.winner_team:
				say("win_team", {t = r.winner_team, k = book.team.get(r.winner_team, 0), c = book.team.get(3 - r.winner_team, 0)}, 3)
			elif r.winner_pid: say("win_player", {n = pname(r.winner_pid), k = book.row(r.winner_pid).score}, 3)


@rpc("authority", "reliable")
func _rpc_results(r: Dictionary, state: Dictionary) -> void:
	if _phase in ["menu", "loading"]:
		return
	_apply_state(state)
	_results = r
	_stop_play()
	_respawn_at.clear()
	_set_phase("results", -1.0, r)
	Game.set_state(Game.State.RESULTS)


func _stop_play() -> void:
	director.stop()
	hill_node.stop()
	targets.stop()
	bots.stop()
	if Game.powerups.has_method("stop"):
		Game.powerups.stop()
	if Net.is_host() and Game.snowmen.has_method("clear"):
		Game.snowmen.clear()
	_apply_time_scale()


@rpc("any_peer", "reliable")
func _rpc_want_rematch() -> void:
	if Net.is_host() and _phase == "results":
		for pid: int in _pids_of(multiplayer.get_remote_sender_id()):
			Events.toast.emit("%s wants another round." % pname(pid))
			break


@rpc("authority", "reliable")
func _rpc_menu(why: String) -> void:
	_to_menu(why)


func _to_menu(why: String) -> void:
	if why != "":
		Events.toast.emit(why)
	if _phase == "menu" and Game.state in [Game.State.MENU, Game.State.LOBBY, Game.State.BOOT]:
		return
	_epoch += 1
	_stop_play()
	bots.set_count(0)
	_reset_round()
	_clear_field()
	hill_node.stop()
	cfg = {}
	_set_phase("menu", -1.0, {})
	_apply_time_scale()
	for pid: int in Net.roster:
		_freeze(pid, false)
	Game.set_state(Game.State.MENU)


func _reset_round() -> void:
	book.clear()
	_results = {}
	_wave = 0
	_remaining = 0
	_overtime = false
	_match_end = -1.0
	for d: Dictionary in [_lives, _out, _respawn_at, _protected, _allies, _placed, _said]:
		d.clear()
	scoring.reset()
	director.stop()


func _clear_field() -> void:
	for m: Node in [Game.balls, Game.snowmen]:
		if m.has_method("clear"):
			m.clear()
	if Game.powerups.has_method("stop"):
		Game.powerups.stop()


func _set_phase(p: String, seconds: float, info: Dictionary) -> void:
	_phase = p
	_phase_end = _clock + seconds if seconds >= 0.0 else -1.0
	Events.match_state.emit(p, info)


## Host: breathing space between waves.
func set_intermission(seconds: float) -> void:
	cast(&"_rpc_phase", ["intermission", seconds, {wave = _wave, seconds = seconds}])


@rpc("authority", "reliable")
func _rpc_phase(p: String, seconds: float, info: Dictionary) -> void:
	if running():
		_set_phase(p, seconds, info)


@rpc("authority", "reliable")
func _rpc_wave(n: int, count: int) -> void:
	if not running():
		return
	_wave = n
	_remaining = count
	if _phase == "intermission":
		_set_phase("playing", -1.0, cfg)
	Events.wave_started.emit(n, count)


@rpc("authority", "reliable")
func _rpc_wave_cleared(n: int) -> void:
	if not running():
		return
	_remaining = 0
	Events.wave_cleared.emit(n)


func set_remaining(n: int) -> void:
	if n != _remaining:
		_remaining = n
		mark_dirty()


# ------------------------------------------------------------------ frame

func _process(delta: float) -> void:
	_clock += delta / maxf(Engine.time_scale, 0.01)
	if _phase == "menu":
		return
	if _phase == "countdown":
		var n := ceili(phase_left())
		if n != _count_shown and n > 0:
			_count_shown = n
			Events.match_state.emit("countdown", {left = n})
	_apply_time_scale()
	scoring.tick()
	if not Net.is_host():
		return
	match _phase:
		"loading":
			if _load_deadline >= 0.0 and (_waiting.is_empty() or _clock > _load_deadline):
				_load_deadline = -1.0
				_begin_countdown()
		"countdown":
			if phase_left() <= 0.0:
				_host_play()
		"playing", "intermission":
			director.tick(delta)
			hill_node.host_tick(delta)
			_tick_respawns()
			_tick_limits()
	if _dirty and _clock >= _sync_at:
		_dirty = false
		_sync_at = _clock + SYNC_INTERVAL
		scores_changed.emit()
		if Net.is_online():
			_rpc_sync.rpc(_state())


func _tick_limits() -> void:
	if not cfg.pvp:
		return
	var limit := int(cfg.score_limit)
	var best := book.best_score(cfg.teams)
	if limit > 0 and best >= limit:
		var top: Dictionary = book.leader(cfg.teams)
		if not top.is_empty(): # two players may cross the line together: play on until one leads
			finish("score", {winner_pid = top.pid, winner_team = top.team})
			return
	if _overtime:
		var top: Dictionary = book.leader(cfg.teams)
		if not top.is_empty():
			finish("overtime", {winner_pid = top.pid, winner_team = top.team})
		elif phase_left() <= 0.0:
			finish("time", {draw = true})
		return
	if _match_end < 0.0:
		return
	var left := _match_end - _clock
	if left <= 60.0 and float(cfg.time_limit) > 1.5:
		say_once("minute", {}, 2)
	if left <= 10.0 and float(cfg.time_limit) * 60.0 > 20.0:
		say_once("ten", {}, 2)
	if left <= 0.0:
		var top: Dictionary = book.leader(cfg.teams)
		if not top.is_empty():
			finish("time", {winner_pid = top.pid, winner_team = top.team})
		elif float(cfg.overtime) > 0.0 and _active_count() > 1:
			cast(&"_rpc_overtime", [float(cfg.overtime)])
			say("overtime", {}, 3)
		else:
			finish("time", {draw = true})


func _active_count() -> int:
	return Net.roster.size()


@rpc("authority", "reliable")
func _rpc_overtime(seconds: float) -> void:
	if not running():
		return
	_overtime = true
	_phase_end = _clock + seconds
	Events.match_state.emit("playing", {overtime = true, seconds = seconds})


# ------------------------------------------------------------------ knock-outs and respawns

## Host: called by scoring once a knock-out has been credited.
func player_down(pid: int) -> void:
	if not running():
		return
	if _lives.has(pid):
		_lives[pid] = maxi(_lives[pid] - 1, 0)
		if _lives[pid] == 0:
			_out[pid] = true
			mark_dirty()
			_check_overrun()
			if running():
				say("out", {n = pname(pid)}, 1)
			return
		if _lives[pid] == 1:
			say("last_life", {}, 2, pid)
	cast(&"_rpc_respawn_in", [pid, float(cfg.respawn)])
	mark_dirty()


func _check_overrun() -> void:
	var standing := 0
	var last := 0
	for pid: int in Net.roster:
		if _placed.has(pid) and not _out.has(pid):
			standing += 1
			last = pid
	if standing == 0 and not _out.is_empty():
		finish("overrun")
	elif standing == 1 and _out.size() > 0:
		say("last_standing", {n = pname(last)}, 2)


## Host: players who ran out of lives return with one when their team clears the wave.
func revive_everyone() -> void:
	for pid: int in _out.keys():
		_out.erase(pid)
		_lives[pid] = 1
		if Net.roster.has(pid):
			say("back", {n = pname(pid)}, 0)
			cast(&"_rpc_respawn", [pid, spawns.pick(pid), float(cfg.protection), false])
	mark_dirty()


@rpc("authority", "reliable")
func _rpc_respawn_in(pid: int, seconds: float) -> void:
	_respawn_at[pid] = _clock + seconds


func _tick_respawns() -> void:
	for pid: int in _respawn_at.keys():
		if _clock >= _respawn_at[pid]:
			_respawn_at.erase(pid)
			if Net.roster.has(pid) and not _out.has(pid):
				cast(&"_rpc_respawn", [pid, spawns.pick(pid), float(cfg.protection), false])


@rpc("authority", "reliable")
func _rpc_respawn(pid: int, xform: Transform3D, protection: float, frozen: bool) -> void:
	_respawn_at.erase(pid)
	_out.erase(pid)
	_protected[pid] = _clock + protection
	if _phase == "loading" or _phase == "menu":
		return
	_place(pid, xform)
	_freeze(pid, frozen)


func _place(pid: int, xform: Transform3D) -> void:
	if not Game.players.has_method("respawn"):
		return
	# The owner's machine moves the player; its pose stream tells the others.
	var p := player(pid)
	if p and p.get("is_local"):
		Game.players.respawn(pid, xform)


func _freeze(pid: int, on: bool) -> void:
	var p := player(pid)
	if p and p.get("is_local") and p.has_method("set_frozen"):
		p.set_frozen(on)


func _on_ball_thrown(ball: Dictionary) -> void:
	# Throwing gives up spawn protection. Everyone sees the launch, so everyone agrees.
	_protected.erase(ball.get("owner", 0))


# ------------------------------------------------------------------ roster and connection

func _on_roster_changed() -> void:
	if not Net.is_host() or _phase in ["menu", "results"] or cfg.is_empty():
		return
	for pid: int in book.rows:
		if not book.rows[pid].left and not Net.roster.has(pid):
			if running():
				say("left", {n = book.rows[pid].name}, 0)
			_out.erase(pid)
			_respawn_at.erase(pid)
			_placed.erase(pid)
	if _phase == "loading":
		return
	_enlist()
	if not running():
		return
	# Someone sat down at a machine that is already in the match (couch, bots).
	for pid: int in Net.roster:
		if not _placed.has(pid) and _loaded.has(int(Net.roster[pid].get("peer", 1))) and Net.roster[pid].get("peer", 1) == Net.my_peer():
			_placed[pid] = true
			_spawn_newcomer.call_deferred(pid)
	if cfg.has_lives and int(cfg.lives) > 0:
		_check_overrun()
	mark_dirty()


func _spawn_newcomer(pid: int) -> void:
	if running():
		cast(&"_rpc_respawn", [pid, spawns.pick(pid), float(cfg.protection), false])


func _on_peer_left(peer: int) -> void:
	_waiting.erase(peer)
	_loaded.erase(peer)


func _on_net_connected() -> void:
	if not Net.is_host():
		_rpc_hello.rpc_id(1)


@rpc("any_peer", "reliable")
func _rpc_hello() -> void:
	if not Net.is_host():
		return
	var peer := multiplayer.get_remote_sender_id()
	if _phase in ["menu", "results"] or cfg.is_empty() or _waiting.has(peer):
		return
	if _phase != "loading" and not Settings.value("net/late_join"):
		_rpc_refuse.rpc_id(peer)
		return
	if _phase == "loading":
		_waiting[peer] = true
	_rpc_load.rpc_id(peer, cfg)


@rpc("authority", "reliable")
func _rpc_refuse() -> void:
	Events.toast.emit("That match has already started and is not taking late arrivals.")
	if Net.has_method("leave"):
		Net.leave()


func _on_net_disconnected(reason: String) -> void:
	if _phase != "menu":
		_to_menu(reason if reason != "" else "The host has gone home.")


# ------------------------------------------------------------------ replication

## Everything a peer needs, with times as "seconds from now" so clocks never have to agree.
func _state() -> Dictionary:
	var rel := func(d: Dictionary) -> Dictionary:
		var o := {}
		for k: int in d: o[k] = d[k] - _clock
		return o
	return {
		phase = _phase, phase_left = _phase_end - _clock if _phase_end >= 0.0 else -1.0,
		match_left = _match_end - _clock if _match_end >= 0.0 else -1.0,
		overtime = _overtime, wave = _wave, remaining = _remaining, lives = _lives, out = _out,
		respawn = rel.call(_respawn_at), protected = rel.call(_protected), allies = _allies,
		rows = book.rows, team = book.team, hill = hill_node.state(), elapsed = _clock - _started_at,
	}


func _apply_state(s: Dictionary) -> void:
	if Net.is_host():
		scores_changed.emit()
		return
	_overtime = s.overtime
	_wave = s.wave
	_remaining = s.remaining
	_lives = s.lives
	_out = s.out
	_allies = s.allies
	book.rows = s.rows
	book.team = s.team
	_started_at = _clock - s.elapsed
	_match_end = _clock + s.match_left if s.match_left >= 0.0 else -1.0
	for pid: int in s.respawn: _respawn_at[pid] = _clock + s.respawn[pid]
	for pid: int in s.protected:
		if not _protected.has(pid): _protected[pid] = _clock + s.protected[pid]
	hill_node.apply_state(s.hill)
	scores_changed.emit()


@rpc("authority", "reliable")
func _rpc_sync(s: Dictionary) -> void:
	if s.phase == _phase and running():
		_apply_state(s)
		if s.phase_left >= 0.0:
			_phase_end = _clock + s.phase_left


## Late joiner: the city is loaded, drop into the running match.
@rpc("authority", "reliable")
func _rpc_join(s: Dictionary) -> void:
	_apply_state(s)
	_protected.clear()
	if Game.players.has_method("spawn_all"):
		Game.players.spawn_all()
	_count_shown = 0
	_set_phase(s.phase, s.phase_left, cfg)
	Game.set_state(Game.State.PLAYING)
	if running():
		_start_play()


@rpc("authority", "reliable")
func _rpc_say(key: String, variant: int, args: Dictionary, priority: int, only_pid: int) -> void:
	if _phase == "loading" or (only_pid and not only_pid in Net.local_pids()):
		return
	Events.announce.emit(Lines.text(key, variant, args), priority)


@rpc("authority", "reliable")
func _rpc_score(pid: int, score: int, reason: String) -> void:
	Events.score_changed.emit(pid, score, reason)


## Observations made on the machine that is in charge of them (see scoring.gd).
@rpc("any_peer", "reliable")
func _rpc_report(kind: String, data: Dictionary) -> void:
	if Net.is_host() and running():
		scoring.ingest(kind, data, multiplayer.get_remote_sender_id())


@rpc("any_peer", "reliable")
func _rpc_target_report(d: Dictionary) -> void:
	if Net.is_host() and running() and scoring._owned(d.get("pid", 0), multiplayer.get_remote_sender_id()):
		targets.host_hit(d)


@rpc("authority", "reliable")
func _rpc_hill_moved(s: Dictionary) -> void:
	if running():
		hill_node.apply_state(s)


@rpc("authority", "reliable")
func _rpc_target_hit(index: int, dir: Vector3, dist: float, pid: int) -> void:
	targets.show_hit(index, dir, dist, pid)


# ------------------------------------------------------------------ time

func _slow_time() -> bool:
	return Game.powerups != null and Game.powerups.has_method("slow_time_active") and Game.powerups.slow_time_active()


## One person at an offline machine: the accessibility speed applies.
func solo() -> bool:
	if Net.is_online():
		return false
	var humans := 0
	for pid: int in Net.roster:
		if int(Net.roster[pid].get("kind", 0)) != Defs.Kind.BOT:
			humans += 1
	return humans <= 1


var _ticks_base := 0

func _apply_time_scale() -> void:
	var s := 1.0
	if solo() and _phase != "menu":
		s *= float(Settings.value("access/game_speed"))
	if not Net.is_online() and running() and _slow_time():
		s *= Game.powerups.SLOW_WORLD
	if is_equal_approx(s, Engine.time_scale):
		return
	# Keep the physics step constant in real time, or tracked hands would feel coarse in slow motion.
	if is_equal_approx(Engine.time_scale, 1.0):
		_ticks_base = Engine.physics_ticks_per_second
	Engine.time_scale = s
	if _ticks_base > 0:
		Engine.physics_ticks_per_second = roundi(_ticks_base / s)
