class_name SnowmenBrain
extends RefCounted
## Host-only decisions for one snowman. think() runs a few times a second, time-sliced by the manager;
## steer() runs with the movement step. Everything it needs from the world goes through the manager.

const Act := SnowmenAgent.Act
enum Mode { DORMANT, ROAM, HUNT, FIGHT }

var a: SnowmenAgent
var m: Node                        # Snowmen manager
var mode: int = Mode.ROAM
var target: SnowmenTarget
var last_seen := Vector3.INF
var last_seen_t := -100.0
var visible_now := false
var attack_at := 0.0
var react_at := 0.0
var goal := Vector3.INF            # where it wants to stand
var goal_until := 0.0
var path := PackedVector3Array()
var path_i := 0
var path_at := -10.0
var sep := Vector3.ZERO
var last_think := 0.0
var burst_left := 0
var token := 0                     # pid whose attack token we hold
var phase := 0
var slam_at := 0.0
var summon_at := 0.0
var unwatched := 0.0
var close_for := 0.0
var blocked := 0
var strafe := 1.0
var hold_until := 0.0
var _scan := 0
var _hurt_by := 0
var _shots := 0
var _wander_pause := 0.0
var aim_err_mul := 1.6             # the first shot after waking is wild


func start(agent: SnowmenAgent, manager: Node, opts: Dictionary) -> void:
	a = agent
	m = manager
	var now: float = m.now
	mode = Mode.DORMANT if opts.get("ambush", false) else Mode.ROAM
	target = null
	last_seen = Vector3.INF
	last_seen_t = -100.0
	visible_now = false
	attack_at = now + randf_range(0.8, 2.0)
	goal = Vector3.INF
	path = PackedVector3Array()
	path_at = -10.0
	sep = Vector3.ZERO
	last_think = now
	token = 0
	phase = 0
	burst_left = 0
	slam_at = now + 6.0
	summon_at = now + 10.0
	strafe = 1.0 if randf() < 0.5 else -1.0
	aim_err_mul = 1.6
	_shots = 0
	hold_until = 0.0
	unwatched = 0.0
	close_for = 0.0


func busy() -> bool:
	return a.act != Act.IDLE and a.act != Act.DORMANT


func hurt_by(source: int) -> void:
	_hurt_by = source
	if mode == Mode.DORMANT:
		wake(true)
	var t: SnowmenTarget = m.target_by_id(source)
	if t and m.hostile(a, t):
		last_seen = t.chest
		last_seen_t = m.now
		if target == null or randf() < 0.5:
			set_target(t)
			enter_fight()
	aim_err_mul = maxf(aim_err_mul, 1.3)


func wake(angry: bool) -> void:
	if mode != Mode.DORMANT:
		return
	mode = Mode.HUNT
	m.net_act(a, Act.ROAR if angry else Act.IDLE, 0.7)
	attack_at = m.now + 0.75
	aim_err_mul = 1.5
	m.taunt(a)
	m.burst_at(a.pos + Vector3(0, 0.1, 0), 0.16)


func set_target(t: SnowmenTarget) -> void:
	if t == target:
		return
	target = t
	a.look_id = t.id if t else 0
	visible_now = false


func enter_fight() -> void:
	if mode == Mode.FIGHT:
		return
	mode = Mode.FIGHT
	react_at = m.now + SnowmenKinds.REACT[m.difficulty] * randf_range(0.7, 1.4)
	attack_at = maxf(attack_at, react_at)
	goal_until = 0.0
	if target:
		m.alert_neighbours(a, target)


# ==================================================================================================

func think() -> void:
	var now: float = m.now
	var dt := now - last_think
	last_think = now
	if a.act == Act.EMERGE:
		return
	if mode == Mode.DORMANT:
		_think_dormant(dt)
		return
	_senses(now)
	_separation()
	if a.headless_until > 0.0:
		_think_headless(now)
		return
	if a.kind == Defs.Snowman.KING and mode == Mode.FIGHT and _think_king(now):
		return
	match mode:
		Mode.ROAM: _think_roam(now)
		Mode.HUNT: _think_hunt(now)
		Mode.FIGHT: _think_fight(now)
	if m.difficulty > 0 and a.stats.dodge > 0.0 and mode != Mode.ROAM:
		_dodge()


## Perfectly still until nobody is looking. Unwatched, it turns its head, then creeps, then strikes.
func _think_dormant(dt: float) -> void:
	var t: SnowmenTarget = m.nearest_hostile(a, 26.0)
	if t == null:
		unwatched = 0.0
		a.speed_goal = Vector3.ZERO
		return
	var d := t.feet.distance_to(a.pos)
	var watched := false
	for o: SnowmenTarget in m.targets:
		if o.is_player and o.feet.distance_squared_to(a.pos) < 1600.0 and o.sees(a.chest_position(), 0.60) and m.sight_clear(o.head, a.head_position()):
			watched = true
			break
	if watched:
		unwatched = 0.0
		a.speed_goal = Vector3.ZERO
		close_for = close_for + dt if d < 3.2 else 0.0
		if close_for > 0.8:            # you walked right up to it
			set_target(t)
			wake(true)
		return
	unwatched += dt
	if unwatched > 0.6 and d < 20.0:
		a.look_id = t.id
		a.face = atan2(a.pos.x - t.feet.x, a.pos.z - t.feet.z)
		if d > 6.0 and unwatched > 1.1:
			a.speed_goal = (t.feet - a.pos).normalized() * 1.5 * m.speed_mul
			if not m.sight_clear(a.pos + Vector3(0, 0.6, 0), a.pos + Vector3(0, 0.6, 0) + a.speed_goal * 0.9):
				a.speed_goal = Vector3.ZERO
		else:
			a.speed_goal = Vector3.ZERO
	if d < 6.5 and unwatched > 1.0:
		set_target(t)
		last_seen = t.chest
		last_seen_t = m.now
		wake(false)
		enter_fight()


func _senses(now: float) -> void:
	# one sight ray per think, cycling through candidates; the current target gets every other one
	var n: int = m.targets.size()
	if target and (not target.valid or not m.hostile(a, target)):
		_release()
		set_target(null)
	if n == 0:
		visible_now = false
		return
	_scan += 1
	var t: SnowmenTarget = target if target and _scan & 1 else m.targets[(_scan >> 1) % n]
	if t.valid and m.hostile(a, t):
		var d := t.chest.distance_to(a.pos)
		var sight: float = a.stats.sight * (1.0 if mode != Mode.ROAM else 0.8)
		var ok := d < sight
		if ok and t != target and d > 5.0:         # peripheral vision only counts up close
			var fwd := a.look_dir()
			ok = fwd.dot((t.chest - a.pos).normalized()) > (-0.1 if mode != Mode.ROAM else 0.25)
		var saw: bool = ok and m.sight_clear(a.head_position(), t.chest if _scan & 2 else t.head)
		if t == target:
			visible_now = saw
			if saw:
				last_seen = t.chest
				last_seen_t = now
		elif saw:
			if target == null or _score(t) < _score(target) - 3.0:
				_release()
				set_target(t)
				visible_now = true
				last_seen = t.chest
				last_seen_t = now
				enter_fight()
	if mode == Mode.ROAM and a.headless_until <= 0.0:
		var noise: Vector3 = m.heard(a.pos, a.team, now)
		if noise != Vector3.INF:
			mode = Mode.HUNT
			last_seen = noise + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
			last_seen_t = now - 2.0
			goal_until = 0.0


func _score(t: SnowmenTarget) -> float:
	var s := t.chest.distance_to(a.pos)
	if t.id == _hurt_by:
		s -= 6.0
	if not m.token_free(t.id) and token != t.id:
		s += 9.0
	if t != target:
		s += 2.0
	return s


func _separation() -> void:
	var p := a.pos
	var push := Vector3.ZERO
	var r := a.radius()
	for o: SnowmenAgent in m.list:
		if o == a:
			continue
		var dx := p.x - o.pos.x
		var dz := p.z - o.pos.z
		var d2 := dx * dx + dz * dz
		var want: float = r + o.radius() + 0.9
		if d2 < want * want:
			var d := maxf(sqrt(d2), 0.05)
			var f := (want - d) / want * 2.6 / d
			if d < 0.06:
				push += Vector3(randf() - 0.5, 0, randf() - 0.5)
			push.x += dx * f
			push.z += dz * f
	for t: SnowmenTarget in m.targets:       # do not climb into a player
		if t.is_player:
			var dx := p.x - t.feet.x
			var dz := p.z - t.feet.z
			var d2 := dx * dx + dz * dz
			var want := r + 1.1
			if d2 < want * want and d2 > 1e-4:
				var d := sqrt(d2)
				push.x += dx / d * (want - d) * 2.5
				push.z += dz / d * (want - d) * 2.5
	sep = push


# ---- roaming ---------------------------------------------------------------------------------------

func _think_roam(now: float) -> void:
	a.look_id = 0
	if now < _wander_pause:
		goal = Vector3.INF
		return
	if goal == Vector3.INF or now > goal_until or _arrived(1.6):
		if randf() < 0.45 and goal != Vector3.INF:
			_wander_pause = now + randf_range(1.5, 5.0)
			goal = Vector3.INF
			return
		var near: Vector3 = a.pos
		var t: SnowmenTarget = m.nearest_hostile(a, 400.0)
		if t and randf() < 0.65:                    # the patrol drifts towards the fight
			near = a.pos.lerp(t.feet, 0.5)
		go(m.street_point(near, 26.0), now, 30.0)


func _think_hunt(now: float) -> void:
	if visible_now and target:
		enter_fight()
		return
	if last_seen == Vector3.INF or now - last_seen_t > 16.0:
		mode = Mode.ROAM
		goal = Vector3.INF
		return
	if goal == Vector3.INF or now > goal_until:
		go(last_seen, now, 9.0)
	if _arrived(2.0):                                # look around the corner, then give up sooner
		last_seen_t -= 1.2
		a.face += randf_range(-0.8, 0.8)


# ---- fighting --------------------------------------------------------------------------------------

func _think_fight(now: float) -> void:
	if target == null or now - last_seen_t > 5.0:
		_release()
		mode = Mode.HUNT
		goal_until = 0.0
		return
	if a.act == Act.SCOOP or a.act == Act.WINDUP:
		return
	var d := target.feet.distance_to(a.pos)
	if now > goal_until or goal == Vector3.INF:
		_pick_spot(now, d)
	if visible_now and now >= attack_at and now >= react_at and a.act == Act.IDLE:
		if a.kind == Defs.Snowman.BRUTE and d < 4.2 and now > slam_at and target.is_player:
			slam_at = now + 5.0
			m.begin_slam(a, 5.5)
			return
		if d < a.stats.sight and m.take_token(self, target.id):
			burst_left = int(a.stats.burst)
			m.begin_attack(a, self)


## Samples a few places and keeps the best: right range, off the target's line of sight, near cover, near me.
func _pick_spot(now: float, d: float) -> void:
	var tp := target.feet
	var to_me := (a.pos - tp) * Vector3(1, 0, 1)
	var base := atan2(to_me.x, to_me.z)
	var tl := target.look
	var best := INF
	var pick := Vector3.INF
	var bold: bool = m.difficulty >= 2 or a.kind == Defs.Snowman.SHIELDBEARER
	for i in 3:
		var ang := base + strafe * randf_range(0.12, 0.75) * (1.0 if i else 0.4)
		if i == 2:
			ang = base - strafe * randf_range(0.2, 0.7)
		var rr := clampf(d + randf_range(-3.0, 2.0), a.stats.rmin, a.stats.rmax)
		if a.kind == Defs.Snowman.SHIELDBEARER:
			rr = maxf(minf(d - 1.5, rr), a.stats.rmin)
		var q := tp + Vector3(sin(ang), 0, cos(ang)) * rr
		q.y = m.ground_at(q.x, q.z, a.pos.y)
		var h := Vector3(0, 0.55, 0)
		if not m.sight_clear(a.pos + h, q + h):
			continue
		var s := q.distance_to(a.pos) * 0.5
		var low: bool = m.sight_clear(q + h, tp + h)             # legs hidden...
		var high: bool = m.sight_clear(q + Vector3(0, a.info.head.y, 0), target.head)  # ...eyes clear = a snowbank to throw over
		if not high:
			s += 5.0
		elif not low:
			s -= 4.0
		if bold and tl.dot((q - tp).normalized()) < 0.4:
			s -= 3.0
		s += m.crowding(q, a) * 3.0
		if s < best:
			best = s
			pick = q
	strafe = -strafe if randf() < 0.45 else strafe
	if pick == Vector3.INF:
		if visible_now:
			goal = a.pos
			goal_until = now + 0.8
		else:
			go(last_seen, now, 3.0)
		return
	goal = pick
	path = PackedVector3Array()
	goal_until = now + randf_range(1.6, 4.0) / m.speed_mul


func _dodge() -> void:
	if not m.balls_active or a.dash != Vector3.ZERO or a.act == Act.WINDUP:
		return
	for b: Dictionary in m.balls_near(a.pos + Vector3(0, 1, 0), 8.5):
		if int(b.owner) == a.id or m.friendly_ball(a, b):
			continue
		var rel: Vector3 = a.pos - b.pos
		var v: Vector3 = b.vel
		var v2 := v.x * v.x + v.z * v.z
		if v2 < 16.0:
			continue
		var t := (rel.x * v.x + rel.z * v.z) / v2
		if t < 0.08 or t > 0.8:
			continue
		var mx := v.x * t - rel.x
		var mz := v.z * t - rel.z
		if mx * mx + mz * mz > pow(a.radius() + 0.35, 2.0) or m.already_judged(a.id, int(b.id)):
			continue
		if randf() > SnowmenKinds.DODGE[m.difficulty] * a.stats.dodge:
			continue
		var side := Vector3(-v.z, 0, v.x).normalized()
		if side.x * -mx + side.z * -mz < 0.0:       # step away from the side it passes on
			side = -side
		if not m.sight_clear(a.pos + Vector3(0, 0.6, 0), a.pos + Vector3(0, 0.6, 0) + side * 1.8):
			side = -side
		a.dash = side * 3.6 * m.speed_mul
		return


func _think_headless(now: float) -> void:
	_release()
	if now > a.headless_until:
		m.regrow(a)
		mode = Mode.HUNT if last_seen != Vector3.INF else Mode.ROAM
		last_seen_t = now
		return
	if a.act == Act.IDLE:
		m.net_act(a, Act.FLAIL, a.headless_until - now + 0.1)
	if now > goal_until:
		goal_until = now + randf_range(0.4, 0.9)
		goal = a.pos + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3))
		a.face = randf() * TAU
		path = PackedVector3Array()


## Phases by health: volley, then slams and summons, then all of it faster. True = this think is used up.
func _think_king(now: float) -> bool:
	var h := a.health / a.max_health
	var want := 0 if h > 0.66 else (1 if h > 0.33 else 2)
	if want > phase and a.act == Act.IDLE:
		phase = want
		m.net_act(a, Act.ROAR, 1.5)
		m.taunt(a)
		slam_at = now + 2.2
		summon_at = now + 1.4
		attack_at = now + 3.0
		return true
	if a.act != Act.IDLE:
		return false
	if phase >= 1 and now > summon_at:
		summon_at = now + (16.0 if phase == 1 else 11.0)
		m.net_act(a, Act.ROAR, 1.3)
		m.taunt(a)
		m.summon(a, 2 + phase)
		return true
	var d := target.feet.distance_to(a.pos) if target else INF
	if now > slam_at and d < (16.0 if phase else 6.0):
		slam_at = now + [9.0, 6.5, 4.6][phase]
		m.begin_slam(a, 18.0 if phase else 9.0)
		return true
	return false


func _release() -> void:
	if token != 0:
		m.free_token(self)


# ---- moving ----------------------------------------------------------------------------------------

func go(p: Vector3, now: float, seconds: float) -> void:
	if p == Vector3.INF:
		return
	goal = p
	goal_until = now + seconds
	path = PackedVector3Array()
	m.want_path(self)


func set_path(p: PackedVector3Array) -> void:
	path = p
	path_i = 1 if p.size() > 1 else 0
	path_at = m.now


func _arrived(r: float) -> bool:
	return goal != Vector3.INF and Vector2(goal.x - a.pos.x, goal.z - a.pos.z).length() < r


## Turns goal/path/separation into a wanted velocity and heading. Called with every movement step.
func steer() -> void:
	if mode == Mode.DORMANT:
		return
	var v := Vector3.ZERO
	var sp: float = a.stats.speed * m.speed_mul
	if a.act == Act.WINDUP or a.act == Act.SLAM or a.act == Act.ROAR or a.act == Act.EMERGE:
		sp = 0.0
	elif a.act == Act.SCOOP or a.act == Act.THROW:
		sp *= 0.25
	elif a.act == Act.FLAIL:
		sp *= 1.3
	if mode == Mode.ROAM:
		sp *= 0.62
	if goal != Vector3.INF and sp > 0.0:
		var to := goal
		if path_i < path.size():
			to = path[path_i]
			if Vector2(to.x - a.pos.x, to.z - a.pos.z).length_squared() < 0.8:
				path_i += 1
		var dx := to.x - a.pos.x
		var dz := to.z - a.pos.z
		var d := sqrt(dx * dx + dz * dz)
		if d > 0.35:
			var k := sp * minf(d, 1.0) / d
			v.x = dx * k
			v.z = dz * k
	if sp > 0.0 or sep.length_squared() > 1.0:
		v.x += sep.x
		v.z += sep.z
	v = v.limit_length(maxf(sp * 1.35, 0.9))
	a.speed_goal = v
	if a.act == Act.FLAIL:
		return
	if mode == Mode.FIGHT and target:
		a.face = atan2(a.pos.x - target.feet.x, a.pos.z - target.feet.z)
	elif v.length_squared() > 0.09:
		a.face = atan2(-v.x, -v.z)
