extends Node3D
## Powerups: what lies in the snow, who gets it, and what it does.
##
## The host decides what appears and who collected it. Player-side effects (health, ammo, timers) are
## applied on the machine the player sits at; world-side effects (fort, ally, slow time) by everyone.
##
## Extra public API besides the contract:
##   effects(pid) -> Array[Dictionary]   [{power, left, duration, name, icon, color}], longest left first
##   has_effect(pid, power) -> bool, effect_left(pid, power) -> float
##   speed_multiplier(pid) -> float      < 1 while a rival's slow time runs in a networked match (Match.speed_limit
##                                       applies it; the skates' boost is Players' own has_effect check)
##   slow_time_active() -> bool, slow_time_left() -> float, slow_time_owner() -> int
##   supply_drop(near)                   host: one useful pickup a short walk from `near`
##   give(pid, power)                    host: hand a powerup to a player without a pickup
##   prop_material() -> Material, model(power) -> Mesh   to show a held item elsewhere
##   forts() -> Array[Dictionary]        [{id, owner, pos, left, health 0..1}]

const PowerInfo := preload("res://powerups/power_info.gd")
const PickupViews := preload("res://powerups/pickup_views.gd")
const Fort := preload("res://powerups/fort.gd")

const SLOW_WORLD := 0.4          # one machine: Engine.time_scale while slow time runs
const SLOW_SNOWMEN := 0.45       # networked: snowmen run at this speed
const SLOW_RIVALS := 0.4         # networked: rivals' movement limit

const MAX_ACTIVE := 7
const MAX_FORTS := 6
const FORT_LIFE := 80.0
const TOUCH_HAND := 0.42         # m from the object's middle
const TOUCH_FEET := 0.85         # m, walking over it
const SUPPLY := [Defs.Power.COCOA, Defs.Power.RAPID_PACK, Defs.Power.SNOW_FORT, Defs.Power.SNOWMAN_ALLY,
	Defs.Power.CLUSTER_BALLS, Defs.Power.BLIZZARD_BOMB, Defs.Power.GIANT_BALLS]

var _cfg := {}
var _running := false
var _clock := 0.0
var _uid := 0
var _active := {}        # uid -> {uid, power, pos, point, asked}
var _held := {}          # pid -> power
var _fx := {}            # pid -> {power -> [until, duration]}
var _slow := {}          # {pid, until}
var _forts := {}         # id -> Fort
var _fort_pool: Array[Node3D] = []
var _points: Array = []
var _point_free_at := {} # index -> clock
var _next_spawn := 0.0
var _full_told := {}     # pid -> uid already mentioned
var _views: Node3D
var _ally_list := {}     # host: pid -> [snowman ids]


func _ready() -> void:
	_views = PickupViews.new()
	_views.name = "Views"
	add_child(_views)
	for i in MAX_FORTS:
		var f: Node3D = Fort.new()
		f.name = "Fort%d" % i
		f.manager = self
		add_child(f)
		_fort_pool.append(f)
	Events.player_ko.connect(_on_player_ko)


# ------------------------------------------------------------------ contract

func start(cfg: Dictionary) -> void:
	stop()
	_cfg = cfg
	_running = true
	_points = Game.world.spawn_points("powerup") if Game.world and Game.world.has_method("spawn_points") else []
	_views.set_time_of_day(int(cfg.get("time_of_day", 2)))
	_next_spawn = _clock + 2.0
	if not Net.is_host():
		_rpc_hello.rpc_id(1)


func stop() -> void:
	_running = false
	for pid: int in _fx:
		for p: int in _fx[pid]:
			_expire_on_player(pid, p)
	for d: Dictionary in [_active, _held, _fx, _slow, _point_free_at, _full_told, _ally_list]:
		d.clear()
	_views.clear()
	for id: int in _forts:
		_forts[id].reset()
	_forts.clear()


func active() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for uid: int in _active:
		var a: Dictionary = _active[uid]
		out.append({uid = uid, power = a.power, pos = a.pos})
	return out


## {name, description, icon, color, duration, held, amount}
func info(power: int) -> Dictionary:
	return PowerInfo.of(power)


func held(pid: int) -> int:
	return _held.get(pid, -1)


## "Use powerup" button. Call on the machine the player sits at.
func use_held(pid: int) -> void:
	if not _held.has(pid) or not _running:
		return
	var p := _player(pid)
	if p == null or not p.get("alive"):
		return
	var feet: Vector3 = p.feet_position() if p.has_method("feet_position") else p.global_position
	var look: Vector3 = p.look_dir() if p.has_method("look_dir") else Vector3.FORWARD
	look.y = 0.0
	look = look.normalized() if look.length() > 0.01 else Vector3.FORWARD
	_to_host(&"_rpc_use", [pid, feet, look])


# ------------------------------------------------------------------ queries

func effects(pid: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: int in _fx.get(pid, {}):
		var left: float = _fx[pid][p][0] - _clock
		if left > 0.0:
			var i := info(p)
			out.append({power = p, left = left, duration = _fx[pid][p][1], name = i.name, icon = i.icon, color = i.color})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.left > b.left)
	return out


func effect_left(pid: int, power: int) -> float:
	return maxf(_fx[pid][power][0] - _clock, 0.0) if _fx.has(pid) and _fx[pid].has(power) else 0.0


func has_effect(pid: int, power: int) -> bool:
	return effect_left(pid, power) > 0.0


func slow_time_active() -> bool:
	return slow_time_left() > 0.0


func slow_time_left() -> float:
	return maxf(_slow.until - _clock, 0.0) if not _slow.is_empty() else 0.0


func slow_time_owner() -> int:
	return _slow.pid if slow_time_active() else 0


func speed_multiplier(pid: int) -> float:
	if Net.is_online() and slow_time_active() and _slow.pid != pid and _rivals(_slow.pid, pid):
		return SLOW_RIVALS
	return 1.0


func forts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: int in _forts:
		out.append(_forts[id].summary())
	return out


func prop_material() -> Material:
	return _views.prop_material()


func model(power: int) -> Mesh:
	return _views.model(power)


# ------------------------------------------------------------------ frame

func _process(delta: float) -> void:
	_clock += delta / maxf(Engine.time_scale, 0.01)
	if not _running:
		return
	_tick_effects()
	_tick_touch()
	if Net.is_host():
		_tick_spawns()
		for id: int in _forts.keys():
			if _forts[id].left() <= 0.0:
				_cast(&"_rpc_fort_end", [id])


func _tick_effects() -> void:
	for pid: int in _fx:
		for p: int in _fx[pid].keys():
			if _fx[pid][p][0] <= _clock:
				_fx[pid].erase(p)
				_expire_on_player(pid, p)
				Events.powerup_expired.emit(pid, p)


func _tick_touch() -> void:
	if _active.is_empty() or not Game.players.has_method("local_players"):
		return
	for p: Node in Game.players.local_players():
		if not p.get("alive") or not Net.roster.has(p.pid):
			continue
		var feet: Vector3 = p.feet_position()
		for uid: int in _active:
			var a: Dictionary = _active[uid]
			var d: Vector3 = a.pos - feet
			if absf(d.x) > 3.0 or absf(d.z) > 3.0 or absf(d.y) > 3.0:
				continue
			var touch := Vector2(d.x, d.z).length() < TOUCH_FEET and absf(d.y) < 1.2
			if not touch and p.has_method("hand_transform"):
				var mid: Vector3 = a.pos + Vector3(0, 0.32, 0)
				touch = p.hand_transform(0).origin.distance_to(mid) < TOUCH_HAND or p.hand_transform(1).origin.distance_to(mid) < TOUCH_HAND
			if not touch or a.asked > _clock:
				continue
			if _held.has(p.pid) and info(a.power).held:
				if _full_told.get(p.pid, 0) != uid:
					_full_told[p.pid] = uid
					Events.toast.emit("Use your %s first." % info(_held[p.pid]).name.to_lower())
				continue
			a.asked = _clock + 0.6
			_to_host(&"_rpc_claim", [uid, p.pid])
			break


# ------------------------------------------------------------------ spawning (host)

func _target_count() -> int:
	var n: float = 2.0 + 0.5 * Net.roster.size() + float(_cfg.get("city_size", 1))
	return clampi(roundi(n * sqrt(_rate())), 1, MAX_ACTIVE)


func _rate() -> float:
	return maxf(float(_cfg.get("powerup_rate", Settings.value("match/powerup_rate"))), 0.05)


func _tick_spawns() -> void:
	if not _cfg.get("powerups", Settings.value("match/powerups")) or _clock < _next_spawn or _points.is_empty():
		return
	if _active.size() >= _target_count():
		_next_spawn = _clock + 1.0
		return
	# The first few arrive quickly so a match does not open empty-handed.
	_next_spawn = _clock + (randf_range(0.6, 1.4) if _uid < 3 else randf_range(7.0, 13.0) / _rate())
	var best := -1
	var best_score := -INF
	for i in _points.size():
		if _point_free_at.get(i, 0.0) > _clock:
			continue
		var pos: Vector3 = _points[i].origin
		var near := 60.0
		for uid: int in _active:
			near = minf(near, pos.distance_to(_active[uid].pos))
		var score := near + randf() * 18.0
		if Game.players.has_method("all"):
			for p: Node in Game.players.all():
				if p.has_method("feet_position") and p.feet_position().distance_to(pos) < 5.0: score -= 100.0
		if near > 3.0 and score > best_score:
			best_score = score
			best = i
	if best >= 0:
		_spawn(_pick_power(), _points[best].origin, best)


func _pick_power() -> int:
	var weights := PackedFloat32Array()
	var pvp: bool = _cfg.get("pvp", false)
	for p in Defs.Power.size():
		var w: float = PowerInfo.TABLE[p].weight
		if p == Defs.Power.DOUBLE_POINTS and not pvp: w *= 0.6
		if p == Defs.Power.COCOA and not pvp: w *= 1.5
		if p == Defs.Power.SLOW_TIME and pvp and not Net.is_online() and Net.roster.size() > 1: w = 0.0 # shared clock, no advantage
		for uid: int in _active:
			if _active[uid].power == p: w *= 0.15
		weights.append(w)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.rand_weighted(weights)


func _spawn(power: int, pos: Vector3, point := -1) -> int:
	if _active.size() >= PickupViews.CAPACITY:
		return 0
	_uid += 1
	if point >= 0:
		_point_free_at[point] = INF
	_cast(&"_rpc_spawned", [_uid, power, _ground(pos), point])
	return _uid


func supply_drop(near: Vector3) -> void:
	if not Net.is_host() or not _running:
		return
	var pos := Vector3.INF
	var best := INF
	for t: Transform3D in _points:
		var d := t.origin.distance_to(near)
		var used := false
		for uid: int in _active:
			if _active[uid].pos.distance_to(t.origin) < 2.0: used = true
		if not used and absf(d - 9.0) < best:
			best = absf(d - 9.0)
			pos = t.origin
	if best > 14.0 and Game.world.has_method("random_street_point"):
		pos = Game.world.random_street_point(near, 10.0)
	if not pos.is_finite():
		pos = near + Vector3(3, 0, 0)
	while _active.size() >= PickupViews.CAPACITY:
		_cast(&"_rpc_removed", [_active.keys()[0]])
	_spawn(SUPPLY.pick_random(), pos)


func give(pid: int, power: int) -> void:
	if Net.is_host() and Net.roster.has(pid):
		_cast(&"_rpc_collected", [0, pid, power])


func _ground(p: Vector3) -> Vector3:
	if Game.world and Game.world.has_method("ground_height"):
		p.y = Game.world.ground_height(p.x, p.z)
	return p


# ------------------------------------------------------------------ replication

func _cast(method: StringName, args: Array) -> void:
	if Net.is_online():
		callv(&"rpc", [method] + args)
	callv(method, args)


func _to_host(method: StringName, args: Array) -> void:
	if Net.is_host():
		callv(method, args)
	else:
		callv(&"rpc_id", [1, method] + args)


## The peer that sent the running RPC; this machine when it was a direct call.
func _sender() -> int:
	var s := multiplayer.get_remote_sender_id()
	return s if s else Net.my_peer()


func _owned(pid: int) -> bool:
	return Net.roster.has(pid) and int(Net.roster[pid].get("peer", 1)) == _sender()


@rpc("any_peer", "reliable")
func _rpc_hello() -> void:
	if not Net.is_host() or not _running:
		return
	var act := []
	for uid: int in _active:
		act.append([uid, _active[uid].power, _active[uid].pos])
	var fx := []
	for pid: int in _fx:
		for p: int in _fx[pid]:
			fx.append([pid, p, _fx[pid][p][0] - _clock, _fx[pid][p][1]])
	var walls := []
	for id: int in _forts:
		walls.append(_forts[id].pack())
	_rpc_state.rpc_id(multiplayer.get_remote_sender_id(), act, _held, fx, walls, [_slow.pid, slow_time_left()] if slow_time_active() else [])


@rpc("authority", "reliable")
func _rpc_state(act: Array, holding: Dictionary, fx: Array, walls: Array, slow: Array) -> void:
	if not _running:
		return
	for a: Array in act:
		_rpc_spawned(a[0], a[1], a[2], -1)
	_held = holding
	for f: Array in fx:
		if not _fx.has(f[0]): _fx[f[0]] = {}
		_fx[f[0]][f[1]] = [_clock + f[2], f[3]]
	for w: Dictionary in walls:
		_raise_fort(w.id, w.xform, w.owner, w.left, w)
	if slow.size():
		_slow = {pid = slow[0], until = _clock + slow[1]}


@rpc("authority", "reliable")
func _rpc_spawned(uid: int, power: int, pos: Vector3, point: int) -> void:
	if not _running or _active.has(uid):
		return
	_active[uid] = {uid = uid, power = power, pos = pos, point = point, asked = 0.0}
	_views.show_pickup(uid, power, pos)
	Events.powerup_spawned.emit(uid, power, pos)


@rpc("authority", "reliable")
func _rpc_removed(uid: int) -> void:
	if _active.has(uid):
		_free_point(uid)
		_active.erase(uid)
		_views.hide_pickup(uid)


func _free_point(uid: int) -> void:
	var i: int = _active[uid].point
	if i >= 0:
		_point_free_at[i] = _clock + 20.0 / _rate()


## First come, first served: the pickup is gone from the host's list the moment one claim is accepted.
@rpc("any_peer", "reliable")
func _rpc_claim(uid: int, pid: int) -> void:
	if not Net.is_host() or not _running or not _active.has(uid) or not _owned(pid):
		return
	var a: Dictionary = _active[uid]
	if info(a.power).held and _held.has(pid):
		return
	var p := _player(pid)
	if p:
		if not p.get("alive"):
			return
		# The host's picture of a remote player lags a little; anything beyond this is not a touch.
		if p.has_method("feet_position") and p.feet_position().distance_to(a.pos) > 5.0:
			return
	_cast(&"_rpc_collected", [uid, pid, a.power])


@rpc("authority", "reliable")
func _rpc_collected(uid: int, pid: int, power: int) -> void:
	if not _running:
		return
	var p := _player(pid)
	var pos: Vector3 = p.chest_position() if p and p.has_method("chest_position") else Vector3.ZERO
	if _active.has(uid):
		pos = _active[uid].pos
		_free_point(uid)
		_active.erase(uid)
		_views.collect(uid, p)
		if Game.balls and Game.balls.has_method("burst"):
			Game.balls.burst(pos + Vector3(0, 0.15, 0), Vector3.UP, 0.22)
	Events.powerup_collected.emit(pid, power, pos)
	if p and p.get("is_local") and p.has_method("haptic"):
		p.haptic(0, 0.5, 0.08)
		p.haptic(1, 0.5, 0.08)
	if info(power).held:
		_held[pid] = power
	else:
		_activate(pid, power, {})


@rpc("any_peer", "reliable")
func _rpc_use(pid: int, feet: Vector3, look: Vector3) -> void:
	if not Net.is_host() or not _running or not _held.has(pid) or not _owned(pid) or not feet.is_finite() or not look.is_finite():
		return
	var power: int = _held[pid]
	var data := {}
	match power:
		Defs.Power.SNOW_FORT:
			data = {id = _uid + 1, xform = _fort_site(feet, look)}
			_uid += 1
		Defs.Power.SNOWMAN_ALLY:
			data = {pos = _ground(feet + look * 1.8)}
	_cast(&"_rpc_used", [pid, power, data])


@rpc("authority", "reliable")
func _rpc_used(pid: int, power: int, data: Dictionary) -> void:
	_held.erase(pid)
	_full_told.erase(pid)
	if _running:
		_activate(pid, power, data)


# ------------------------------------------------------------------ effects

func _player(pid: int) -> Node:
	return Game.players.get_player(pid) if Game.players and Game.players.has_method("get_player") else null


func _rivals(a: int, b: int) -> bool:
	if Game.match_ctl and Game.match_ctl.has_method("hostile"):
		return Game.match_ctl.hostile(a, 0, b)
	return false


func _activate(pid: int, power: int, data: Dictionary) -> void:
	var p := _player(pid)
	var mine: bool = p != null and bool(p.get("is_local"))
	var i := info(power)
	if i.duration > 0.0:
		_start_effect(pid, power, i.duration, p if mine else null)
	match power:
		Defs.Power.COCOA:
			if mine and p.has_method("heal"):
				p.heal(i.amount)
		Defs.Power.ICE_BALLS, Defs.Power.GIANT_BALLS, Defs.Power.CLUSTER_BALLS, Defs.Power.SEEKER_BALLS, \
		Defs.Power.BLIZZARD_BOMB, Defs.Power.SLUSH_BALLS:
			if mine and p.has_method("give_balls"):
				p.give_balls(PowerInfo.TABLE[power].ball, int(i.amount))
		Defs.Power.SLOW_TIME:
			_slow = {pid = pid, until = _clock + i.duration}
		Defs.Power.SNOW_FORT:
			_raise_fort(data.id, data.xform, pid, FORT_LIFE)
		Defs.Power.SNOWMAN_ALLY:
			if Net.is_host():
				_spawn_ally(pid, data.get("pos", Vector3.ZERO))


func _start_effect(pid: int, power: int, seconds: float, local_player: Node) -> void:
	if not _fx.has(pid):
		_fx[pid] = {}
	_fx[pid][power] = [_clock + seconds, seconds]
	if local_player and local_player.has_method("add_effect"):
		# Players counts in game time, this module in real time. They differ while the world is slowed.
		var scaled := power == Defs.Power.SLOW_TIME and not Net.is_online()
		local_player.add_effect(power, seconds * (SLOW_WORLD if scaled else 1.0))


## Players keeps its own countdown; end it with ours if it offers a way.
func _expire_on_player(pid: int, power: int) -> void:
	var p := _player(pid)
	if p and p.get("is_local") and p.has_method("remove_effect"):
		p.remove_effect(power)


func _on_player_ko(pid: int, _killer: int) -> void:
	# A knock-out ends what was running but not what is still in the pocket.
	if _fx.has(pid):
		for p: int in _fx[pid].keys():
			if p != Defs.Power.DOUBLE_POINTS:
				_fx[pid][p][0] = _clock


func _spawn_ally(pid: int, pos: Vector3) -> void:
	if not Game.snowmen or not Game.snowmen.has_method("spawn"):
		return
	var team := Defs.Team.NONE
	if Game.match_ctl and Game.match_ctl.has_method("team_of"):
		team = Game.match_ctl.team_of(pid)
	var id: int = Game.snowmen.spawn(Defs.Snowman.PITCHER, pos, {team = team, owner = pid, lifetime = info(Defs.Power.SNOWMAN_ALLY).amount})
	if id <= 0:
		return
	_cast(&"_rpc_ally", [id, pid])


@rpc("authority", "reliable")
func _rpc_ally(id: int, pid: int) -> void:
	if Game.match_ctl and Game.match_ctl.has_method("register_ally"):
		Game.match_ctl.register_ally(id, pid)


# ------------------------------------------------------------------ forts

## In front of the player, turned to face away from them, nudged clear of walls.
func _fort_site(feet: Vector3, look: Vector3) -> Transform3D:
	var gap := 1.25
	var ray := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.8, 0), feet + Vector3(0, 0.8, 0) + look * 3.0, Defs.L_WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit:
		gap = clampf(feet.distance_to(hit.position) - 0.5, 0.7, gap)
	return Transform3D(Basis.looking_at(look, Vector3.UP), _ground(feet + look * gap))


func _raise_fort(id: int, xform: Transform3D, pid: int, life: float, packed := {}) -> void:
	if _forts.has(id):
		return
	var f: Node3D = null
	for c in _fort_pool:
		if not c.in_use:
			f = c
			break
	if f == null: # oldest makes way; ids grow, so this is the same one on every peer
		var oldest: int = _forts.keys().min()
		f = _forts[oldest]
		f.reset()
		_forts.erase(oldest)
	_forts[id] = f
	f.raise(id, xform, pid, life, packed)


## Called by a fort when a ball strikes it. Only the thrower's machine reports.
func fort_hit(id: int, pos: Vector3, damage: float, radius: float) -> void:
	_to_host(&"_rpc_fort_hit", [id, pos, damage, radius])


@rpc("any_peer", "reliable")
func _rpc_fort_hit(id: int, pos: Vector3, damage: float, radius: float) -> void:
	if not Net.is_host() or not _forts.has(id) or not pos.is_finite():
		return
	var changes: Dictionary = _forts[id].damage_at(pos, clampf(damage, 0.0, 200.0), clampf(radius, 0.0, 1.5))
	if not changes.is_empty():
		_cast(&"_rpc_fort_cells", [id, changes])


@rpc("authority", "reliable")
func _rpc_fort_cells(id: int, changes: Dictionary) -> void:
	if _forts.has(id):
		_forts[id].apply_cells(changes)
		if Net.is_host() and _forts[id].health() < 0.12:
			_cast(&"_rpc_fort_end", [id])


@rpc("authority", "reliable")
func _rpc_fort_end(id: int) -> void:
	if _forts.has(id):
		_forts[id].crumble()
		_forts.erase(id)


# ------------------------------------------------------------------ tests and screenshots

func debug_pickup(power: int, pos: Vector3) -> int:
	_running = true
	_uid += 1
	_rpc_spawned(_uid, power, pos, -1)
	return _uid


func debug_fort(xform: Transform3D) -> Node3D:
	_running = true
	_uid += 1
	_raise_fort(_uid, xform, 0, 600.0)
	return _forts[_uid]
