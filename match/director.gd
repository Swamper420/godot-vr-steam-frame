extends RefCounted
## Host only: which snowmen appear, when and where. Waves for the co-op modes, a roaming third
## faction for player-versus-player, an endless trickle for the sandbox.

const K := Defs.Snowman
## kind -> [budget cost, first wave, weight]
const CATALOGUE := {
	K.GRUNT: [1.0, 1, 10.0],
	K.PITCHER: [1.5, 2, 6.0],
	K.SHIELDBEARER: [2.5, 3, 3.5],
	K.BOMBER: [2.0, 4, 3.0],
	K.BRUTE: [4.0, 6, 2.0],
	K.SNIPER: [3.0, 7, 2.0],
}
const NEWCOMERS := {2: "wave_new_pitcher", 3: "wave_new_shieldbearer", 4: "wave_new_bomber", 6: "wave_new_brute", 7: "wave_new_sniper"}
const DIFFICULTY := [0.6, 1.0, 1.35, 1.7, 2.1]
const MAX_ALIVE := 14            # at once, whatever the wave size
const PATIENCE := 100.0          # s after the last spawn before the next wave stops waiting

var ctl: Node
var _on := false
var _queue: Array[int] = []      # kinds still to come this wave
var _alive := {}                 # id -> kind, spawned by this director
var _next_spawn := 0.0
var _next_wave := -1.0
var _last_spawn := 0.0
var _wave_live := false
var _hinted := false
var _check_at := 0.0


func _init(controller: Node) -> void:
	ctl = controller


func begin() -> void:
	stop()
	_on = true
	match ctl.cfg.mode:
		Defs.Mode.SURVIVAL, Defs.Mode.BOSS_RUSH:
			_next_wave = ctl.now() + 3.0
		_:
			_next_spawn = ctl.now() + 4.0


func stop() -> void:
	_on = false
	_queue.clear()
	_alive.clear()
	_wave_live = false
	_next_wave = -1.0


func on_snowman_died(id: int) -> void:
	if _alive.erase(id):
		_count()


func _count() -> void:
	if _wave_live:
		ctl.set_remaining(_queue.size() + _alive.size())


func tick(_delta: float) -> void:
	if not _on or not Game.snowmen.has_method("spawn"):
		return
	if ctl.now() >= _check_at:
		_check_at = ctl.now() + 1.0
		_reconcile()
	match ctl.cfg.mode:
		Defs.Mode.SURVIVAL, Defs.Mode.BOSS_RUSH: _tick_waves()
		_: _tick_roamers()


## Deaths normally arrive as events; anything the snowmen module dropped silently is caught here.
func _reconcile() -> void:
	if not Game.snowmen.has_method("positions"):
		return
	var present := {}
	for s: Dictionary in Game.snowmen.positions():
		present[int(s.id)] = true
	for id: int in _alive.keys():
		if not present.has(id):
			_alive.erase(id)
	_count()


func _spawn(kind: int, pos: Vector3, opts := {}) -> void:
	opts.team = Defs.Team.SNOWMEN
	var id: int = Game.snowmen.spawn(kind, pos, opts)
	if id > 0:
		_alive[id] = kind
	_last_spawn = ctl.now()


# ------------------------------------------------------------------ waves

func _tick_waves() -> void:
	var t: float = ctl.now()
	if not _wave_live:
		if _next_wave >= 0.0 and t >= _next_wave:
			_start_wave(ctl.wave() + 1)
		return
	var cap := MAX_ALIVE if ctl.cfg.mode == Defs.Mode.SURVIVAL else 10
	if not _queue.is_empty():
		if t >= _next_spawn and _alive.size() < cap:
			var kind: int = _queue.pop_front()
			_spawn(kind, _boss_point() if kind == K.KING else ctl.spawns.snowman_point(), {wave = ctl.wave()})
			# They come in clumps with short gaps, not on a metronome.
			_next_spawn = t + (0.35 if randf() < 0.55 else randf_range(1.5, 3.5))
			_count()
		return
	if _alive.is_empty():
		_wave_done()
		return
	var waited := t - _last_spawn
	if not _hinted and waited > 35.0 and _alive.size() <= 3:
		_hinted = true
		ctl.say("stragglers", {c = _alive.size()}, 1)
	# A snowman stuck behind a parked car must not hold up the evening.
	if waited > PATIENCE and _alive.size() <= 3 and not _alive.values().has(K.KING):
		_wave_done()


func _players() -> int:
	return maxi(Net.roster.size(), 1)


func wave_list(n: int, players: int, difficulty: int, density: float, bosses: bool) -> Array[int]:
	var out: Array[int] = []
	var budget: float = (3.5 + 2.3 * n + 0.12 * n * n) * DIFFICULTY[clampi(difficulty, 0, 4)] \
		* (0.55 + 0.45 * players) * density
	var boss := bosses and n % 5 == 0
	if boss:
		budget *= 0.55 # the King fills most of the street himself
	budget = clampf(budget, 2.0, 90.0)
	var newest: int = -1
	for k: int in CATALOGUE:
		if CATALOGUE[k][1] == n: newest = k
	if newest >= 0:
		for i in 1 + int(players > 2):
			out.append(newest)
			budget -= CATALOGUE[newest][0]
	while budget >= 1.0:
		var weights := PackedFloat32Array()
		var kinds: Array[int] = []
		for k: int in CATALOGUE:
			var c: Array = CATALOGUE[k]
			if n >= c[1] and c[0] <= budget:
				kinds.append(k)
				# Grunts thin out as better snowmen arrive.
				weights.append(c[2] * (maxf(0.35, 1.0 - 0.06 * n) if k == K.GRUNT else 1.0))
		var rng_pick := _weighted(weights)
		out.append(kinds[rng_pick])
		budget -= CATALOGUE[kinds[rng_pick]][0]
	out.shuffle()
	if boss:
		out.insert(mini(2, out.size()), K.KING)
	return out


func _weighted(w: PackedFloat32Array) -> int:
	var sum := 0.0
	for v in w: sum += v
	var x := randf() * sum
	for i in w.size():
		x -= w[i]
		if x <= 0.0: return i
	return w.size() - 1


func boss_list(n: int, players: int, difficulty: int, density: float) -> Array[int]:
	var out: Array[int] = [K.KING]
	if n >= 4:
		out.append(K.KING)
	var guards := roundi((2.0 + 1.5 * n) * DIFFICULTY[clampi(difficulty, 0, 4)] * (0.6 + 0.4 * players) * density)
	var pool := [K.GRUNT, K.PITCHER, K.SHIELDBEARER, K.BOMBER, K.BRUTE]
	for i in mini(guards, 24):
		out.append(pool[mini(randi() % (n + 1), pool.size() - 1)])
	return out


func _start_wave(n: int) -> void:
	var c: Dictionary = ctl.cfg
	var rush: bool = c.mode == Defs.Mode.BOSS_RUSH
	_queue = boss_list(n, _players(), int(c.difficulty), float(c.snowman_density)) if rush \
		else wave_list(n, _players(), int(c.difficulty), float(c.snowman_density), bool(c.bosses))
	_alive.clear()
	_wave_live = true
	_hinted = false
	_next_wave = -1.0
	_next_spawn = ctl.now() + 0.5
	_last_spawn = ctl.now()
	var count := _queue.size()
	ctl.cast(&"_rpc_wave", [n, count])
	if rush:
		ctl.say("boss_round", {k = n, c = int(c.boss_rounds)}, 3)
	elif _queue.has(K.KING):
		ctl.say("wave_boss", {k = n, c = count}, 3)
	elif NEWCOMERS.has(n):
		ctl.say(NEWCOMERS[n], {k = n, c = count}, 2)
	else:
		ctl.say("wave", {k = n, c = count}, 2)


func _wave_done() -> void:
	var c: Dictionary = ctl.cfg
	var n: int = ctl.wave()
	_wave_live = false
	_alive.clear()
	ctl.set_remaining(0)
	ctl.cast(&"_rpc_wave_cleared", [n])
	if c.mode == Defs.Mode.BOSS_RUSH and n >= int(c.boss_rounds):
		ctl.finish("victory", {})
		return
	if c.mode == Defs.Mode.BOSS_RUSH or (c.bosses and n % 5 == 0):
		ctl.say("boss_down", {}, 2)
	var pause := float(c.intermission)
	ctl.set_intermission(pause)
	ctl.revive_everyone()
	_next_wave = ctl.now() + pause
	ctl.say("cleared", {k = roundi(pause)}, 1)
	_supply()


## One useful thing within a short walk of the team.
func _supply() -> void:
	if not ctl.cfg.powerups or not Game.powerups.has_method("supply_drop"):
		return
	var centre := Vector3.ZERO
	var n := 0
	for p: Node in ctl.players():
		if ctl.alive(p):
			centre += p.feet_position()
			n += 1
	if n:
		Game.powerups.supply_drop(centre / n)


func _boss_point() -> Vector3:
	var list: Array = ctl.spawns.points("boss")
	return list.pick_random().origin if list.size() else ctl.spawns.snowman_point(20.0, 80.0)


# ------------------------------------------------------------------ roaming

func roamer_target() -> int:
	var c: Dictionary = ctl.cfg
	if c.mode == Defs.Mode.SANDBOX:
		return clampi(roundi(4.0 * float(c.snowman_density)), 1, MAX_ALIVE)
	if not c.snowmen:
		return 0
	var base: float = 3.0 + 1.5 * int(c.city_size) + 0.4 * _players()
	return clampi(roundi(base * float(c.snowman_density)), 1, MAX_ALIVE)


func _tick_roamers() -> void:
	if ctl.now() < _next_spawn:
		return
	_next_spawn = ctl.now() + randf_range(2.5, 6.0)
	if _alive.size() >= roamer_target():
		return
	var minutes: float = (ctl.now() - ctl._started_at) / 60.0
	var kinds := [K.GRUNT, K.GRUNT, K.PITCHER, K.PITCHER, K.SHIELDBEARER, K.BOMBER]
	if minutes > 3.0 or int(ctl.cfg.difficulty) >= 3:
		kinds += [K.BRUTE, K.SNIPER]
	_spawn(kinds.pick_random(), ctl.spawns.snowman_point(18.0, 80.0), {roam = true})
