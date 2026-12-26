extends Node
## Host-owned AI players (Defs.Kind.BOT). They live in the roster like everyone else and go through
## the same rules; only their hands and feet are ours.
##
## They drive the same controller as desktop players, through `player.rig.bot` (intents) and
## `player.rig.bot_throw_at()`: they scoop, pack, run and hide behind the shield like anyone else.
## If a player has no such rig (test stubs) the node is moved directly.

const NAMES := ["Agnes", "Birger", "Clemens", "Dagny", "Edda", "Fritz", "Greta", "Holger", "Inga", "Jorma", "Klara", "Lasse"]
const THINK := 0.35              # s between decisions, staggered
const WALK := 3.2
const RANGE := 30.0
## by difficulty: aim error (rad), pause between throws (s), throw speed (m/s), chance to raise the shield
const SKILL := [[0.085, 3.4, 13.0, 0.15], [0.055, 2.4, 15.0, 0.35], [0.038, 1.8, 17.0, 0.5], [0.026, 1.4, 19.0, 0.65], [0.017, 1.1, 21.0, 0.8]]

var ctl: Node
var _pids: Array[int] = []
var _mind := {}                  # pid -> Dictionary
var _on := false
var _ray := PhysicsRayQueryParameters3D.new()
var _turn := 0


func _ready() -> void:
	set_physics_process(false)
	_ray.collision_mask = Defs.L_WORLD


func count() -> int:
	return _pids.size()


## Makes the roster hold exactly n bots of ours. Needs Net.add_bot / remove_bot.
func set_count(n: int) -> void:
	if not Net.is_host() or not Net.has_method("add_bot"):
		return
	for pid in _pids.duplicate():
		if not Net.roster.has(pid): _pids.erase(pid)
	while _pids.size() > maxi(n, 0):
		Net.remove_bot(_pids.pop_back())
	while _pids.size() < n:
		var pid: int = Net.add_bot(NAMES[_pids.size() % NAMES.size()])
		if pid <= 0:
			break
		_pids.append(pid)


func start() -> void:
	_mind.clear()
	_on = Net.is_host()
	set_physics_process(_on)


func stop() -> void:
	_on = false
	set_physics_process(false)
	for pid in _pids:
		var p: Node = ctl.player(pid)
		if p: _steer(p, Vector3.ZERO, Vector3.ZERO, false, 0.0)


func _physics_process(delta: float) -> void:
	if _pids.is_empty() or not ctl.running():
		return
	var t: float = ctl.now()
	_turn = (_turn + 1) % _pids.size() # at most one bot thinks per tick
	for i in _pids.size():
		var pid := _pids[i]
		var p: Node = ctl.player(pid)
		if not ctl.alive(p):
			_mind.erase(pid)
			continue
		var m: Dictionary = _mind.get_or_add(pid, {think = t, next_throw = t + randf_range(0.8, 2.0), path = PackedVector3Array(),
			at = 0, target = {}, strafe = 1.0, shield = false, shield_until = 0.0, look = Vector3.FORWARD, goal = Vector3.INF, stuck = 0.0, last = p.feet_position()})
		if i == _turn and t >= m.think:
			m.think = t + THINK
			_think(p, m, t)
		_act(p, m, t, delta)


# ------------------------------------------------------------------ deciding

func _skill() -> Array:
	return SKILL[clampi(int(ctl.cfg.difficulty), 0, 4)]


func _think(p: Node, m: Dictionary, t: float) -> void:
	var here: Vector3 = p.feet_position()
	m.target = _choose_target(p, here)
	if here.distance_to(m.last) < 0.25 and m.path.size() > m.at:
		m.stuck += THINK
		if m.stuck > 1.4:
			m.strafe = -m.strafe
			m.path = PackedVector3Array()
			m.goal = Vector3.INF
			m.stuck = 0.0
	else:
		m.stuck = 0.0
	m.last = here
	var goal := _choose_goal(p, m, here)
	if goal.is_finite() and (not m.goal.is_finite() or goal.distance_to(m.goal) > 2.5 or m.at >= m.path.size()):
		m.goal = goal
		m.path = Game.world.nav_path(here, goal) if Game.world.has_method("nav_path") else PackedVector3Array([here, goal])
		m.at = 1 if m.path.size() > 1 else 0
	if randf() < 0.12:
		m.strafe = -m.strafe
	if t > m.shield_until and randf() < _skill()[3] and _incoming(p):
		m.shield_until = t + 0.7
	if Game.powerups.has_method("held") and Game.powerups.held(p.pid) >= 0 and not m.target.is_empty() and randf() < 0.25:
		Game.powerups.use_held(p.pid)


func _choose_target(p: Node, here: Vector3) -> Dictionary:
	var best := {}
	var best_d := 60.0
	for q: Node in ctl.players():
		if q.pid != p.pid and ctl.alive(q) and ctl.cfg.pvp and ctl.hostile(p.pid, ctl.team_of(p.pid), q.pid):
			var d: float = here.distance_to(q.feet_position())
			if d < best_d:
				best_d = d
				best = {id = q.pid, pos = q.chest_position(), vel = q.velocity, node = q}
	if Game.snowmen.has_method("positions"):
		for s: Dictionary in Game.snowmen.positions():
			if s.get("team", Defs.Team.SNOWMEN) != Defs.Team.SNOWMEN: continue
			var d: float = here.distance_to(s.pos) + (4.0 if ctl.cfg.pvp else 0.0)
			if d < best_d:
				best_d = d
				best = {id = s.id, pos = s.pos + Vector3(0, 1.1, 0), vel = Vector3.ZERO, node = null}
	return best


func _choose_goal(p: Node, m: Dictionary, here: Vector3) -> Vector3:
	var h: Dictionary = ctl.hill()
	if h.active:
		var a := float(p.pid) * 2.4
		return h.pos + Vector3(cos(a), 0, sin(a)) * h.radius * 0.45
	if Game.powerups.has_method("active"):
		for a: Dictionary in Game.powerups.active():
			if a.pos.distance_to(here) < 14.0 and Game.powerups.held(p.pid) < 0:
				return a.pos
	if m.target.is_empty():
		if m.at < m.path.size():
			return m.goal
		if Game.world.has_method("random_street_point"):
			return Game.world.random_street_point(here, 25.0)
		return Vector3.INF
	var to: Vector3 = m.target.pos - here
	to.y = 0.0
	var d := to.length()
	var dir := to / maxf(d, 0.01)
	var side: Vector3 = dir.cross(Vector3.UP) * m.strafe
	if d > 16.0 or not _clear(p.head_position(), m.target.pos):
		return m.target.pos - dir * 9.0
	if d < 6.0:
		return here - dir * 5.0 + side * 3.0
	return here + side * 4.0


func _incoming(p: Node) -> bool:
	if not Game.balls.has_method("active_near"):
		return false
	for b: Dictionary in Game.balls.active_near(p.chest_position(), 9.0):
		if b.owner != p.pid and (p.chest_position() - b.pos).dot(b.vel) > 0.0:
			return true
	return false


func _clear(from: Vector3, to: Vector3) -> bool:
	_ray.from = from
	_ray.to = to
	return ctl.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()


# ------------------------------------------------------------------ doing

func _act(p: Node, m: Dictionary, t: float, delta: float) -> void:
	var here: Vector3 = p.feet_position()
	var move := Vector3.ZERO
	var far := false
	if m.at < m.path.size():
		var to: Vector3 = m.path[m.at] - here
		to.y = 0.0
		if to.length() < 0.6:
			m.at += 1
		else:
			move = to.normalized()
			far = here.distance_to(m.goal) > 9.0
	var want := move if move != Vector3.ZERO else Vector3(m.look.x, 0, m.look.z)
	if not m.target.is_empty():
		if is_instance_valid(m.target.node):
			m.target.pos = m.target.node.chest_position()
			m.target.vel = m.target.node.velocity
		want = m.target.pos - p.head_position()
	if want.length() > 0.01:
		m.look = m.look.slerp(want.normalized(), 1.0 - exp(-delta * 7.0)) if m.look.dot(want.normalized()) > -0.99 else want.normalized()
	_steer(p, move, m.look, t < m.shield_until, delta, far)
	if t >= m.next_throw and not m.target.is_empty():
		var s := _skill()
		m.next_throw = t + s[1] * randf_range(0.7, 1.4)
		if t >= m.shield_until:
			_throw(p, m, s)


func _throw(p: Node, m: Dictionary, s: Array) -> void:
	if not Game.balls.has_method("throw_ball") or m.look.dot((m.target.pos - p.head_position()).normalized()) < 0.8:
		return
	var err: float = s[0]
	var to_go: float = p.head_position().distance_to(m.target.pos)
	var rig := _rig(p)
	if rig:
		if to_go > RANGE or not _clear(p.head_position(), m.target.pos):
			return
		var off := Vector3(randfn(0.0, err), randfn(0.0, err * 0.7), randfn(0.0, err)) * to_go
		if not rig.bot_throw_at(m.target.pos + m.target.vel * (to_go / s[2]) * 0.8 + off, s[2]):
			m.next_throw = ctl.now() + 0.15 # hand still empty
		return
	var from: Vector3 = p.head_position() + m.look * 0.45 + Vector3(0, 0.05, 0) + m.look.cross(Vector3.UP).normalized() * 0.25
	var to: Vector3 = m.target.pos
	var d := from.distance_to(to)
	if d > RANGE or not _clear(from, to):
		return
	to += m.target.vel * (d / s[2]) * 0.8
	var vel := Vector3.ZERO
	if Game.balls.has_method("solve_launch"):
		vel = Game.balls.solve_launch(from, to, s[2])
	if vel == Vector3.ZERO:
		vel = ((to - from).normalized() + Vector3(0, 0.12, 0)) * s[2]
	vel = vel.rotated(Vector3.UP, randfn(0.0, err)).rotated(vel.cross(Vector3.UP).normalized(), randfn(0.0, err * 0.7))
	Game.balls.throw_ball({owner = p.pid, team = p.team, pos = from, vel = vel})


func _rig(p: Node) -> Object:
	var rig: Object = p.get("rig")
	return rig if rig and rig.get("bot") is Dictionary and rig.has_method("bot_throw_at") else null


func _steer(p: Node, move: Vector3, look: Vector3, shield: bool, delta: float, sprint := false) -> void:
	var rig := _rig(p)
	if rig:
		var yaw: float = rig.bot.yaw
		if Vector2(look.x, look.z).length() > 0.02:
			yaw = atan2(-look.x, -look.z)
			rig.bot.pitch = clampf(asin(clampf(look.y, -1.0, 1.0)), -1.2, 1.2)
		var l := Basis(Vector3.UP, yaw).inverse() * move
		rig.bot.yaw = yaw
		rig.bot.move = Vector2(l.x, -l.z)
		rig.bot.sprint = sprint
		rig.bot.shield = shield
		rig.bot.scoop = p.held_type[1] < 0 and p.pouch_count() == 0
		return
	if not p is Node3D or delta <= 0.0:
		return
	var speed := minf(WALK, ctl.speed_limit(p.pid))
	var next: Vector3 = p.global_position + move * speed * delta
	if move != Vector3.ZERO and _clear(p.global_position + Vector3(0, 0.9, 0), next + move * 0.35 + Vector3(0, 0.9, 0)):
		if Game.world.has_method("ground_height"):
			next.y = Game.world.ground_height(next.x, next.z)
		p.global_position = next
	if "velocity" in p:
		p.velocity = move * speed
	var flat := Vector3(look.x, 0, look.z)
	if flat.length() > 0.05:
		p.global_basis = Basis.looking_at(flat.normalized(), Vector3.UP)
