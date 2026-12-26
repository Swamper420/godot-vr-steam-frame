extends Node3D
## Snowballs: simulation, collision, hit dispatch, replication. Visuals live in BallsFx.
##
## Every ball is a slot in packed arrays. Its path is a chain of 1/16 s windows (BallsBallistics);
## when a window starts we integrate it once, sweep it against the static city once, and ask the
## broadphase whether anything that moves is close. Only balls near movers do per-tick sweeps, and
## balls near shields sweep in the shield's own moving frame, so neither can skip through the other.
##
## Who decides: a hit on a player or shield belongs to the defender's machine, any other hit to the
## machine that launched (or last deflected) the ball. Everyone else only draws a burst.

signal near_miss(pid: int, pos: Vector3, speed: float)
signal ball_ended(id: int, pos: Vector3)      # vanished for any reason, on this machine

const MAX_BALLS := 512          # slots; includes balls that just died (their trail and id linger)
const H := BallsBallistics.H
const LIFE := 12.0
const NEVER := 1.0e12
const MASK_MOVING := Defs.L_DYNAMIC | Defs.L_PLAYER | Defs.L_SHIELD | Defs.L_SNOWMAN
const SELF_GRACE := 0.35        # a fresh ball ignores its thrower
const LINGER := 1.5
const MOVER_MARGIN := 0.8       # how far a mover may travel within one window (12.8 m/s)
const NEAR_MISS := 0.6
const BLAST_RADIUS := 3.5
const NET_CHANNEL := 1          # Net.CH_EVENTS
const CLUSTER_N := 6

enum { FREE, ALIVE, DEAD }
const F_MINE := 1               # launched / last deflected by this machine
const F_CHILD := 2
const F_BOUNCED := 4
const F_BLASTED := 8            # its explosion has been applied here
const F_GHOST := 16             # burst here against a remote player, still flying for its explosion
const F_SPLIT := 32

const SURFACES := ["snow", "brick", "metal", "glass", "wood", "shield", "player", "snowman", "ice"]

var fx: BallsFx
var ballistics := BallsBallistics.new()
var time_source := Callable()   # tests may replace the shared clock
var stats := {thrown = 0, dyn_queries = 0, static_queries = 0, max_us = 0}

# --- slots ---
var _state := PackedByteArray()
var _flags := PackedByteArray()
var _type := PackedByteArray()
var _team := PackedByteArray()
var _gen := PackedByteArray()
var _near := PackedByteArray()
var _nm_watch := PackedByteArray()
var _nm_done := PackedByteArray()
var _split := PackedByteArray()
var _n := PackedInt32Array()          # window index
var _id := PackedInt64Array()
var _owner := PackedInt32Array()
var _target := PackedInt32Array()
var _radius := PackedFloat32Array()
var _damage := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _kind := PackedFloat32Array()     # type + per-ball random fraction, for the shader
var _t0 := PackedFloat64Array()       # start of the current path
var _tw := PackedFloat64Array()       # start of the current window
var _tc := PackedFloat64Array()       # collision checked up to here
var _th := PackedFloat64Array()       # static hit time, NEVER if none in this window
var _tfree := PackedFloat64Array()
var _p0 := PackedVector3Array()
var _v0 := PackedVector3Array()
var _p1 := PackedVector3Array()
var _v1 := PackedVector3Array()
var _prev := PackedVector3Array()     # position at _tc
var _spin := PackedVector3Array()
var _end_pos := PackedVector3Array()
var _hit: Array[Dictionary] = []      # static hit found ahead of time
var _shields: Array[Array] = []       # movers to sweep against in their own frame
var _ignore: Array[Array] = []        # RIDs
var _passed: Array[PackedInt64Array] = []   # entity ids a boulder already went through

var _active := PackedInt32Array()
var _by_id := {}
var _verdicts := {}                   # ball id -> [gen, time]: verdicts that arrived before the launch
var _counter := 0

# --- time ---
var _t := 0.0                         # ball clock: physics time, slaved to the shared clock
var _t_prev := 0.0
var _epoch := 0.0                     # shader clock zero
var _tick_no := 0
var _started := false

# --- queries ---
var _ss: PhysicsDirectSpaceState3D
var _q := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _spheres := {}                    # radius in 5 mm (balls) or 25 cm (wide) steps -> SphereShape3D
var _no_exclude: Array[RID] = []
var _movers := {}                     # instance id -> [node, xf at last tick, xf now, last used tick]

# --- local players ---
var _lp: Array = []
var _lp_pid := PackedInt32Array()
var _lp_head := PackedVector3Array()
var _threat_cache := {}

# --- remote launch smoothing: slot -> [received, lag, blend, offset] ---
var _warp := {}
var _warm := 0


func _enter_tree() -> void:
	if fx == null:
		_alloc()
		fx = BallsFx.new()
		add_child(fx)
		fx.setup(MAX_BALLS)


func _ready() -> void:
	process_physics_priority = 500          # after players and snowmen have moved
	process_priority = 500
	ballistics.wind = wind_at
	Settings.watch("gfx/splats", self, func(v: int) -> void: fx.set_splat_cap(v))
	Settings.watch("gfx/particles", self, func(v: float) -> void: fx.particles = v)
	Settings.watch("access/ball_trails", self, func(v: bool) -> void: fx.set_trails(v))
	Game.state_changed.connect(func(s: int, _p: int) -> void:
		if s == Game.State.LOADING:
			clear()
			warm_up())
	if Game.atmosphere and Game.atmosphere.has_method("bind_material"):     # street lamps are a baked map
		for m: ShaderMaterial in [fx.ball_mat, fx.held_mat, fx.trail_mat, fx.solid_mat, fx.powder_mat, fx.splat_mat]:
			Game.atmosphere.bind_material(m)
	warm_up()


func _alloc() -> void:
	for a: Variant in [_state, _flags, _type, _team, _gen, _near, _nm_watch, _nm_done, _split, _n, _id, _owner, _target,
			_radius, _damage, _drag, _kind, _t0, _tw, _tc, _th, _tfree, _p0, _v0, _p1, _v1, _prev, _spin, _end_pos]:
		a.resize(MAX_BALLS)
	_hit.resize(MAX_BALLS)
	_shields.resize(MAX_BALLS)
	_ignore.resize(MAX_BALLS)
	_passed.resize(MAX_BALLS)


# ==================================================================================================
# Public API
# ==================================================================================================

## Call on the machine that owns the thrower. Returns the ball id, or -1.
func throw_ball(p: Dictionary) -> int:
	_sync_clock()
	var type := int(p.get("type", Defs.Ball.NORMAL))
	if not Defs.BALL_DEFS.has(type):
		type = Defs.Ball.NORMAL
	var def: Dictionary = Defs.BALL_DEFS[type]
	var pos: Vector3 = p.pos
	var vel: Vector3 = p.get("vel", Vector3.ZERO)
	if not (pos.is_finite() and vel.is_finite()):
		return -1
	vel = vel.limit_length(90.0)
	var owner_id := int(p.get("owner", 0))
	var team := int(p.get("team", 0))
	var target := int(p.get("target", 0))
	if type == Defs.Ball.HOMING and target == 0:
		target = _best_target(pos, vel, owner_id, team)
	var id := _new_id(owner_id)
	var spin: Vector3
	if p.has("spin"):
		spin = (p.spin as Vector3).limit_length(BallsBallistics.MAX_SPIN)
	else:                  # backspin rolling off the fingers, slow enough to barely lift
		var side := vel.cross(Vector3.UP).normalized()
		spin = side.rotated(Vector3.UP, sin(id * 1.7) * 0.7) * (3.0 + 0.25 * vel.length())
	var split := 0
	if type == Defs.Ball.CLUSTER:
		split = _split_window(pos, vel, target, owner_id, team)
	var pkt := _pack(id, type, team, 0, split, owner_id, target, _t, pos, vel, spin,
		float(p.get("radius", def.radius)), float(p.get("damage", def.damage)), 0)
	_launch(pkt, true, 0.0)
	if _networked():
		_rx_launch.rpc(pkt)
	return id


## Sends a ball back. Usually called by a shield from inside on_ball_hit, on the defender's machine.
func deflect(ball_id: int, pos: Vector3, vel: Vector3, new_owner: int, new_team: int) -> void:
	var i := int(_by_id.get(ball_id, -1))
	if i < 0 or not (pos.is_finite() and vel.is_finite()):
		return
	_relaunch(i, pos, vel.limit_length(90.0), new_owner, new_team, _flags[i] & F_BOUNCED, -vel.cross(Vector3.UP).limit_length(20.0))


func predict(pos: Vector3, vel: Vector3, type: int, steps: int, dt: float) -> PackedVector3Array:
	return ballistics.predict(pos, vel, type, steps, dt, _t)


func solve_launch(from: Vector3, to: Vector3, speed: float, type := 0, high := false) -> Vector3:
	return ballistics.solve(from, to, speed, type, high, _t)


## Seconds the last successful solve_launch needs to arrive (for leading a moving target).
func last_flight_time() -> float:
	return ballistics._flight


func active_near(pos: Vector3, radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r2 := radius * radius
	for i in _active:
		if _state[i] == ALIVE and _flags[i] & F_GHOST == 0 and _prev[i].distance_squared_to(pos) <= r2:
			out.append({id = _id[i], owner = _owner[i], team = _team[i], pos = _prev[i],
				vel = _velocity(i, _t), type = _type[i]})
	return out


func alive_count() -> int:
	var n := 0
	for i in _active:
		if _state[i] == ALIVE:
			n += 1
	return n


## Balls predicted to hit this local player within 1.2 s, soonest first:
## {id, owner, team, type, pos, vel, time, point, miss}. Cheap to call every frame.
func threats(pid: int) -> Array:
	var c: Array = _threat_cache.get(pid, [-1, []])
	if c[0] == _tick_no:
		return c[1]
	var out := []
	var k := _lp_pid.find(pid)
	if k >= 0 and k < _lp.size() and is_instance_valid(_lp[k]):
		var pl: Node = _lp[k]
		var head := _lp_head[k]
		var chest: Vector3 = pl.chest_position() if pl.has_method("chest_position") else head - Vector3(0, 0.4, 0)
		var pv: Vector3 = pl.velocity if "velocity" in pl else Vector3.ZERO
		var team := int(pl.team) if "team" in pl else 0
		for i in _active:
			if _state[i] != ALIVE or _owner[i] == pid or _flags[i] & F_GHOST:
				continue
			if team != 0 and _team[i] == team and not Settings.value("match/friendly_fire"):
				continue
			var p := _prev[i]
			var v := _velocity(i, _t)
			var to := chest - p
			var d := to.length()
			if d > (v - pv).length() * 1.2 + 0.6 or v.dot(to) < 0.0:
				continue
			var s := 0.0
			var kd := _drag[i]
			while s < 1.2:
				var dt := 0.1
				var a := BallsBallistics.G - v * (kd * v.length())
				var p2 := p + v * dt + a * (0.5 * dt * dt)
				var off := pv * (s + dt * 0.5)
				var pair := Geometry3D.get_closest_points_between_segments(p, p2, head + Vector3(0, 0.1, 0) + off, chest - Vector3(0, 0.55, 0) + off)
				var miss := pair[0].distance_to(pair[1]) - _radius[i]
				if miss < 0.34:
					out.append({id = _id[i], owner = _owner[i], team = _team[i], type = _type[i], pos = _prev[i], vel = _velocity(i, _t),
						time = s + dt * p.distance_to(pair[0]) / maxf(p.distance_to(p2), 1e-3), point = pair[0], miss = maxf(miss, 0.0)})
					break
				p = p2
				v += a * dt
				s += dt
	if out.size() > 1:
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	_threat_cache[pid] = [_tick_no, out]
	return out


## Cosmetic, local. size = radius of the snow that burst (a normal ball is 0.05).
func burst(pos: Vector3, normal: Vector3, size: float, color := Color.WHITE) -> void:
	var n := normal.normalized() if normal.length_squared() > 1e-6 else Vector3.UP
	var c := color * Color(0.93, 0.95, 0.97)
	fx.burst(pos, n, -n * 9.0, size, 0, c, 1.0, 1.0)


func splat(pos: Vector3, normal: Vector3, size: float, collider: Object) -> void:
	fx.splat(pos, normal, size, 0, collider, Vector3.ZERO, collider != null and _surface(collider, pos) == "glass")


## Dotted arc for a ball that would leave pos with vel. Call every frame while aiming; key = pid * 2 + hand.
func draw_prediction(key: Variant, pos: Vector3, vel: Vector3, type: int, tint := Color(0.55, 0.88, 1.0, 0.95)) -> void:
	var w := PackedVector3Array()
	var k := BallsBallistics.drag_of(type)
	var p0 := pos
	var v0 := vel
	var n := 0.0
	var land := Vector3.ZERO
	var land_n := Vector3.ZERO
	_ray.collision_mask = Defs.L_WORLD | Defs.L_DYNAMIC | Defs.L_SNOWMAN
	var ss := get_world_3d().direct_space_state
	for i in BallsFx.ARC_WINDOWS:
		var wnd := wind_at(p0, _t + i * H)
		var r := v0 - wnd
		var vm := v0 + (BallsBallistics.G - r * (k * r.length())) * (H * 0.5)
		r = vm - wnd
		var p1 := p0 + vm * H
		var v1 := v0 + (BallsBallistics.G - r * (k * r.length())) * H
		w.append(p0); w.append(v0); w.append(p1); w.append(v1)
		_ray.from = p0
		_ray.to = p1
		var hit := ss.intersect_ray(_ray)
		if hit:
			land = hit.position
			land_n = hit.normal
			n += p0.distance_to(land) / maxf(p0.distance_to(p1), 1e-4)
			break
		n += 1.0
		p0 = p1
		v0 = v1
	fx.arc(key, w, maxf(n, 0.01), land, land_n, clampf(0.05 + pos.distance_to(land) * 0.006, 0.06, 0.25), tint)


func hide_prediction(key: Variant) -> void:
	fx.hide_arc(key)


## A MeshInstance3D that looks exactly like a ball in flight, for hands, pouches and snowmen.
func make_ball_visual(type: int, radius := 0.0) -> MeshInstance3D:
	return fx.held_ball(type, radius if radius > 0.0 else float(Defs.BALL_DEFS[type].radius))


## Drops every splat sitting on this collider (shaken shield, destroyed snowman part).
func shed_splats(collider: Object) -> void:
	fx.shed(collider)


func clear() -> void:
	for i in _active:
		fx.hide_ball(i)
		_state[i] = FREE
		_hit[i] = {}
		_shields[i] = []
	_active.clear()
	_by_id.clear()
	_verdicts.clear()
	_movers.clear()
	_warp.clear()
	_threat_cache.clear()
	fx.clear()
	_epoch = _t


## Draws one of everything for a few frames so pipelines exist before the first throw.
func warm_up() -> void:
	_warm = 4


func wind_at(pos: Vector3, t: float) -> Vector3:
	var a := Game.atmosphere
	if a and a.has_method("wind_at"):        # already scaled by match/wind through apply_environment
		return a.wind_at(pos, t)
	return Vector3.ZERO


# ==================================================================================================
# Clock
# ==================================================================================================

func _shared_time() -> float:
	return float(time_source.call()) if time_source.is_valid() else Net.time()


func _networked() -> bool:
	return multiplayer.has_multiplayer_peer() and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer \
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
		and not multiplayer.get_peers().is_empty()


func _sync_clock() -> void:
	if not _started:
		_started = true
		_t = _shared_time()
		_epoch = _t


# ==================================================================================================
# Simulation
# ==================================================================================================

func _physics_process(delta: float) -> void:
	var us := Time.get_ticks_usec()
	_sync_clock()
	_t_prev = _t
	_t += delta
	if _networked():                      # offline the clock follows pause and slow motion instead
		var err := _shared_time() - _t
		if absf(err) > 0.25:
			_t += err
		else:
			_t += clampf(err * 0.1, -0.002, 0.002)
	_tick_no += 1
	if _active.is_empty() and _movers.is_empty():
		return
	_ss = get_world_3d().direct_space_state
	_read_locals()
	for m: Array in _movers.values():
		if is_instance_valid(m[0]):
			m[2] = (m[0] as Node3D).global_transform
	for k in range(_active.size() - 1, -1, -1):
		var i := _active[k]
		if _state[i] == ALIVE:
			_advance(i)
		elif _t > _tfree[i]:
			_release(k)
	for id: int in _movers.keys():
		var m: Array = _movers[id]
		if m[3] < _tick_no - 12 or not is_instance_valid(m[0]):
			_movers.erase(id)
		else:
			m[1] = m[2]
	if _tick_no % 512 == 0:
		for id: int in _verdicts.keys():
			if _verdicts[id][1] < _t - 3.0:
				_verdicts.erase(id)
	stats.max_us = maxi(stats.max_us, Time.get_ticks_usec() - us)


func _read_locals() -> void:
	_lp_pid.clear()
	_lp_head.clear()
	_lp = []
	var ps := Game.players
	if ps and ps.has_method("local_players"):
		for p: Node in ps.local_players():
			if p.has_method("head_position") and (not "alive" in p or p.alive):
				_lp.append(p)
				_lp_pid.append(int(p.pid))
				_lp_head.append(p.head_position())


## Brings one ball up to the present, however far behind it is.
func _advance(i: int) -> void:
	for guard in 256:
		var te := minf(_t, _tw[i] + H)
		var at_wall := _th[i] <= te
		if at_wall:
			te = _th[i]
		if te > _tc[i] or at_wall:
			var s := (te - _tw[i]) / H      # Hermite, inlined: this is the hot path
			var s2 := s * s
			var s3 := s2 * s
			var b := _p0[i] * (2.0 * s3 - 3.0 * s2 + 1.0) + _v0[i] * ((s3 - 2.0 * s2 + s) * H) \
				+ _p1[i] * (3.0 * s2 - 2.0 * s3) + _v1[i] * ((s3 - s2) * H)
			if _near[i]:
				var gen := _gen[i]
				if _sweep_movers(i, _prev[i], b, te):
					return
				if _gen[i] != gen:           # thrown back: a new path started
					continue
			if _nm_watch[i]:
				_check_near_miss(i, _prev[i], b)
			_prev[i] = b
			_tc[i] = te
		if at_wall:
			var gen := _gen[i]
			var n := _n[i]
			_static_hit(i)
			if _state[i] != ALIVE:
				return
			if _gen[i] == gen and _n[i] == n and _th[i] <= te:
				_end(i, _prev[i])            # cannot happen; never loop on a stuck ball
				return
		elif te >= _tw[i] + H:
			_n[i] += 1
			_tw[i] += H
			_p0[i] = _p1[i]
			_v0[i] = _v1[i]
			if _split[i] and _n[i] >= _split[i]:
				_split_ball(i)
				return
			if _p0[i].y < -30.0 or _n[i] * H > LIFE:
				_end(i, _p0[i])
				return
			_start_window(i)
		else:
			return


## Integrates one window and does everything that only has to happen once per window.
func _start_window(i: int) -> void:
	var p := _p0[i]
	var v := _v0[i]
	var k := _drag[i]
	var spin := _spin[i] * BallsBallistics.MAGNUS
	var w := wind_at(p, _tw[i])
	var g := BallsBallistics.G
	if _target[i] != 0 and _type[i] == Defs.Ball.HOMING and _n[i] >= 2:
		g += _steer(i, p, v)
	var r := v - w
	var vm := v + (g - r * (k * r.length()) + spin.cross(v)) * (H * 0.5)
	r = vm - w
	var p1 := p + vm * H
	_p1[i] = p1
	_v1[i] = v + (g - r * (k * r.length()) + spin.cross(vm)) * H
	_sweep_static(i, p, p1, 0.0)
	# movers that could reach the ball during this window
	var reach := _radius[i] + MOVER_MARGIN + p.distance_to(p1) * 0.5
	_q.shape = _sphere(ceilf(reach * 4.0) * 0.25)
	_q.transform = Transform3D(Basis.IDENTITY, (p + p1) * 0.5)
	_q.collision_mask = MASK_MOVING
	_q.collide_with_areas = true
	var found := _ss.intersect_shape(_q, 16)
	_near[i] = 0 if found.is_empty() else 1
	if _near[i]:
		var list := []
		for f in found:
			var c := f.collider as CollisionObject3D
			if c and c.collision_layer & Defs.L_SHIELD:
				var cid := c.get_instance_id()
				if not _movers.has(cid):
					var xf := c.global_transform
					_movers[cid] = [c, xf, xf, _tick_no]
				_movers[cid][3] = _tick_no
				if not cid in list:
					list.append(cid)
		_shields[i] = list
	# local heads worth watching
	var watch := 0
	for h in _lp_head.size():
		if _owner[i] != _lp_pid[h] and _nm_done[i] & (1 << h) == 0:
			var c := Geometry3D.get_closest_point_to_segment(_lp_head[h], p, p1)
			if c.distance_squared_to(_lp_head[h]) < 1.44:
				watch |= 1 << h
	_nm_watch[i] = watch
	if not _warp.has(i) and _flags[i] & F_GHOST == 0:
		fx.show_ball(i, p, v, p1, _v1[i], _radius[i], _kind[i], _tw[i] - _epoch, _th[i] - _epoch, _spin[i], _t0[i] - _epoch)


func _sweep_static(i: int, a: Vector3, b: Vector3, from_s: float) -> void:
	_th[i] = NEVER
	_q.shape = _sphere(_radius[i])
	_q.transform = Transform3D(Basis.IDENTITY, a)
	_q.motion = b - a
	_q.collision_mask = Defs.L_WORLD
	_q.collide_with_areas = false
	if _ignore[i]:
		_q.exclude = _typed(_ignore[i])
	var f := _ss.cast_motion(_q)
	if f[1] < 1.0:
		var h := _rest(a, b - a, f[1])
		if h:
			_hit[i] = h
			_th[i] = maxf(_tw[i] + H * (from_s + (1.0 - from_s) * f[0]), _tc[i])
	if _ignore[i]:
		_q.exclude = _no_exclude


## Contact details at a fraction along the current query. Leaves _q.transform moved.
func _rest(a: Vector3, motion: Vector3, frac: float) -> Dictionary:
	_q.transform = Transform3D(Basis.IDENTITY, a + motion * frac)
	var h := _ss.get_rest_info(_q)
	if h.is_empty():
		_q.transform = Transform3D(Basis.IDENTITY, a + motion * frac + motion.normalized() * 0.004)
		h = _ss.get_rest_info(_q)
	return h


## True when the ball is finished.
func _sweep_movers(i: int, a: Vector3, b: Vector3, te: float) -> bool:
	var skip := []                # colliders that let this ball through, this tick only
	for tries in 10:
		var best := 2.0
		var hit := {}
		var hit_shield := 0
		var mover_vel := Vector3.ZERO
		_q.shape = _sphere(_radius[i])
		_q.collide_with_areas = true
		var ex: Array = _ignore[i] + skip
		if ex:
			_q.exclude = _typed(ex)
		stats.dyn_queries += 1
		# slow things: sweep the ball past them where they stand
		_q.collision_mask = MASK_MOVING if _shields[i].is_empty() else MASK_MOVING & ~Defs.L_SHIELD
		_q.transform = Transform3D(Basis.IDENTITY, a)
		_q.motion = b - a
		var f := _ss.cast_motion(_q)
		if f[1] < 1.0:
			hit = _rest(a, b - a, f[1])
			best = f[1]
		else:                      # cast_motion ignores what already overlaps
			_q.transform = Transform3D(Basis.IDENTITY, b)
			hit = _ss.get_rest_info(_q)
			best = 1.0
		if hit.is_empty():
			best = 2.0
		# shields: carry the ball into the shield's frame at both ends of the tick
		for cid: int in _shields[i]:
			var m: Array = _movers.get(cid, [])
			if m.is_empty() or not is_instance_valid(m[0]):
				continue
			var body: CollisionObject3D = m[0]
			if body.get_rid() in ex:
				continue
			var srv: Transform3D = PhysicsServer3D.area_get_transform(body.get_rid()) if body is Area3D \
				else PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM)
			# a window can end in the middle of a tick: use the shield's pose at exactly those moments
			var span := maxf(_t - _t_prev, 1e-6)
			var fa := clampf((_tc[i] - _t_prev) / span, 0.0, 1.0)
			var fb := clampf((te - _t_prev) / span, 0.0, 1.0)
			var xa: Transform3D = m[1] if fa < 0.001 else (m[1] as Transform3D).interpolate_with(m[2], fa)
			var xb: Transform3D = m[2] if fb > 0.999 else (m[1] as Transform3D).interpolate_with(m[2], fb)
			var to_srv: Transform3D = srv * xb.affine_inverse()
			var sa: Vector3 = srv * (xa.affine_inverse() * a)
			var sb: Vector3 = to_srv * b
			_q.collision_mask = Defs.L_SHIELD
			_q.transform = Transform3D(Basis.IDENTITY, sa)
			_q.motion = sb - sa
			f = _ss.cast_motion(_q)
			var h := {}
			var fr := f[1]
			if fr < 1.0:
				h = _rest(sa, sb - sa, fr)
			else:
				_q.transform = Transform3D(Basis.IDENTITY, sb)
				h = _ss.get_rest_info(_q)
				fr = 1.0
			if h and h.collider_id == cid and fr < best:
				var back := to_srv.affine_inverse()
				h.point = back * (h.point as Vector3)
				h.normal = (back.basis * (h.normal as Vector3)).normalized()
				best = fr
				hit = h
				hit_shield = cid
				var dt := maxf(get_physics_process_delta_time(), 1e-4)
				mover_vel = (h.point - (m[1] as Transform3D) * ((m[2] as Transform3D).affine_inverse() * (h.point as Vector3))) / dt
		if ex:
			_q.exclude = _no_exclude
		if best > 1.5:
			return false
		var c := instance_from_id(hit.collider_id)
		var was := _tc[i]
		if hit_shield == 0 and "linear_velocity" in hit:
			mover_vel = hit.linear_velocity
		_prev[i] = a.lerp(b, best)
		var gen := _gen[i]
		var res := _touch(i, c, hit.point, hit.normal, minf(lerpf(was, te, best), te), mover_vel)
		if _state[i] != ALIVE:
			return true
		if _gen[i] == gen:
			_tc[i] = was                     # still flying: sweep the whole step again without it
		if _gen[i] != gen:
			return false
		if res == 1:
			_ignore[i].append(hit.rid)
		skip.append(hit.rid)
	return false


func _static_hit(i: int) -> void:
	var h := _hit[i]
	var c := instance_from_id(h.collider_id)
	var gen := _gen[i]
	var res := _touch(i, c, h.point, h.normal, _th[i], Vector3.ZERO)
	if _state[i] == ALIVE and _gen[i] == gen and res >= 0:       # let through: look behind it
		_ignore[i].append(h.rid)
		var s := (_th[i] - _tw[i]) / H
		_sweep_static(i, _prev[i], _p1[i], s)
		if _warp.has(i) or _flags[i] & F_GHOST:
			return
		fx.show_ball(i, _p0[i], _v0[i], _p1[i], _v1[i], _radius[i], _kind[i], _tw[i] - _epoch, _th[i] - _epoch, _spin[i], _t0[i] - _epoch)


# ==================================================================================================
# Hits
# ==================================================================================================

## Decides what touching a collider means. Returns 1 = ignore it from now on, 0 = ignore for this
## tick, -1 = dealt with (ball stopped or has a new path).
func _touch(i: int, collider: Object, pos: Vector3, normal: Vector3, t: float, mover_vel: Vector3) -> int:
	if collider == null:
		return 0
	_tc[i] = t
	var target: Object = collider
	if not collider.has_method("on_ball_hit"):
		target = collider.get_meta("hit_owner") if collider.has_meta("hit_owner") else null
		if target != null and not (is_instance_valid(target) and target.has_method("on_ball_hit")):
			target = null
	var layer: int = (collider as CollisionObject3D).collision_layer if collider is CollisionObject3D else Defs.L_WORLD
	var is_static := layer & Defs.L_WORLD != 0
	var player: Object = null
	var eid := 0
	if not is_static or target:
		player = _player_of(target if target else collider)
		eid = _entity_id(player if player else (target if target else collider))
	if eid != 0:
		if eid == _owner[i] and t - _t0[i] < SELF_GRACE:
			return 0
		if eid in _passed[i]:
			return 0
	var mine := _flags[i] & F_MINE != 0
	var vel := _velocity(i, t)
	var shield := layer & Defs.L_SHIELD != 0
	var decides := mine
	if player:
		decides = bool(player.get("is_local"))
		if _flags[i] & F_GHOST:
			return 0
		if not decides:                          # their machine will tell us what really happened
			if _type[i] == Defs.Ball.GIANT and not shield:
				_passed[i].append(eid)
				_impact_fx(i, pos, normal, vel, collider, "player", 0.5)
				return 0
			_impact_fx(i, pos, normal, vel, collider, "shield" if shield else "player", 1.0)
			if _type[i] == Defs.Ball.EXPLOSIVE:  # if it really missed, it still blows up further on
				_flags[i] |= F_GHOST
				fx.hide_ball(i)
				return 0
			_end(i, pos)
			return -1
	if _flags[i] & F_GHOST and not is_static:
		return 0
	if target:
		var gen := _gen[i]
		var hit := _hit_dict(i, pos, normal, vel, collider, mine)
		hit.mover_vel = mover_vel
		var res: Variant = target.on_ball_hit(hit)
		if _state[i] != ALIVE or _gen[i] != gen:
			return -1
		if res is String or res is StringName:
			if res == "pass":
				return 1
			if res == "handled":
				_end(i, pos)
				if decides and _networked():
					_send_verdict(i, pos, normal, "", 0.0)
				return -1
	var surface := "shield" if shield else ("player" if player else ("snowman" if layer & Defs.L_SNOWMAN else _surface(collider, pos)))
	if _type[i] == Defs.Ball.GIANT and not shield:
		var gen := _gen[i]
		if _boulder(i, pos, normal, vel, collider, surface, eid, is_static, decides):
			return -1 if _gen[i] != gen else 0
	_impact(i, pos, normal, vel, collider, surface, eid)
	if decides and not (is_static and target == null) and _networked():
		_send_verdict(i, pos, normal, surface, vel.length())
	return -1


func _hit_dict(i: int, pos: Vector3, normal: Vector3, vel: Vector3, collider: Object, mine: bool) -> Dictionary:
	return {ball = _ball_dict(i), pos = pos, normal = normal, vel = vel, speed = vel.length(),
		collider = collider, zone = collider.get_meta("zone", "") if collider else "", local = mine}


func _ball_dict(i: int) -> Dictionary:
	return {id = _id[i], owner = _owner[i], team = _team[i], type = _type[i], radius = _radius[i], damage = _damage[i]}


## The player node behind a hit target: has pid and is_local.
func _player_of(o: Object) -> Object:
	var n := o
	for depth in 6:
		if n == null:
			return null
		if "pid" in n:
			if "is_local" in n:
				return n
			var ps := Game.players
			return ps.get_player(int(n.pid)) if ps and ps.has_method("get_player") else null
		if n.has_meta("hit_owner") and is_instance_valid(n.get_meta("hit_owner")) and n.get_meta("hit_owner") != n:
			n = n.get_meta("hit_owner")
		else:
			n = (n as Node).get_parent() if n is Node else null
	return null


func _entity_id(o: Object) -> int:
	if o == null:
		return 0
	if "pid" in o:
		return int(o.pid)
	if "id" in o and (o.id is int):
		return int(o.id)
	return int(o.get_meta("entity_id", 0))


## The ball is spent here. Purely local consequences plus splash damage.
func _impact(i: int, pos: Vector3, normal: Vector3, vel: Vector3, collider: Object, surface: String, direct := 0) -> void:
	_end(i, pos)
	if _type[i] == Defs.Ball.EXPLOSIVE:
		_explode(i, pos, normal, direct)
		_emit_impact(i, pos, normal, surface, vel.length())
	else:
		_impact_fx(i, pos, normal, vel, collider, surface, 1.0)


func _emit_impact(i: int, pos: Vector3, normal: Vector3, surface: String, speed: float) -> void:
	Events.ball_impact.emit({ball = _ball_dict(i), pos = pos, normal = normal, surface = surface, speed = speed})


func _impact_fx(i: int, pos: Vector3, normal: Vector3, vel: Vector3, collider: Object, surface: String, amount: float) -> void:
	var type := _type[i]
	var r := _radius[i]
	var speed := vel.length()
	var force := clampf(speed / 18.0, 0.25, 1.5)
	var puff := clampf(force * 0.8, 0.2, 1.0) * amount
	var pieces := amount
	var fx_type := 1 if type == Defs.Ball.ICE else 0
	if type == Defs.Ball.ICE:
		puff *= 0.35
		pieces *= 0.6
	elif type == Defs.Ball.SLUSH:
		fx_type = 6
		puff *= 0.12
	var in_vel := vel if speed > 5.0 else vel.normalized() * 5.0
	fx.burst(pos, normal, in_vel, r, fx_type, BallsFx.TINT[type], pieces, puff)
	var up := normal.y > 0.45
	if surface == "snow" and up:
		if type != Defs.Ball.SLUSH:           # loose snow jumps out of the crater
			fx.burst(pos, normal, -normal * (6.0 + speed * 0.5), r * 1.25, 0, BallsFx.TINT[0], amount * 0.5, minf(force, 1.0) * amount, 1.3)
		# Atmosphere presses an ordinary crater for every ball_impact on snow; only boulders need more
		if type == Defs.Ball.GIANT and Game.atmosphere and Game.atmosphere.has_method("stamp_snow"):
			Game.atmosphere.stamp_snow(pos, r * 2.6, 0.14)
	elif not (surface == "player" and _is_local_body(collider)):
		var size := r * lerpf(1.7, 2.5, clampf(force, 0.0, 1.0)) * (0.8 if surface in ["snowman", "player"] else 1.0)
		var thick := 0.46
		if type == Defs.Ball.ICE:
			size *= 0.75
			thick = 0.14
		elif type == Defs.Ball.SLUSH:
			size *= 1.25
			thick = 0.13
		if type != Defs.Ball.GIANT or amount >= 1.0:
			fx.splat(pos, normal, minf(size, 0.42), 1 if type == Defs.Ball.ICE else (6 if type == Defs.Ball.SLUSH else 0),
				collider, vel, surface == "glass" or type == Defs.Ball.SLUSH, thick)
	_emit_impact(i, pos, normal, surface, speed)


func _is_local_body(collider: Object) -> bool:
	var p := _player_of(collider)
	return p != null and bool(p.get("is_local"))


func _surface(collider: Object, pos: Vector3) -> String:
	if collider == null:
		return "snow"
	if collider.has_meta("surface"):
		return str(collider.get_meta("surface"))
	if collider is CollisionObject3D and (collider as CollisionObject3D).collision_layer & Defs.L_SNOWMAN:
		return "snowman"
	if Game.world and Game.world.has_method("surface_at"):
		return str(Game.world.surface_at(collider, pos))
	return "snow"


## A boulder ploughs through bodies and bounces once off the city. True if it survived.
func _boulder(i: int, pos: Vector3, normal: Vector3, vel: Vector3, collider: Object, surface: String, eid: int, is_static: bool, decides: bool) -> bool:
	if not is_static and eid != 0:
		if _passed[i].size() >= 3 or vel.length() < 4.0:
			return false
		_passed[i].append(eid)
		_impact_fx(i, pos, normal, vel, collider, surface, 0.5)
		if decides:
			_relaunch(i, _prev[i], vel * 0.7, _owner[i], _team[i], _flags[i] & F_BOUNCED, _spin[i], _passed[i].size())
		return true                             # others keep it rolling until the verdict arrives
	if is_static and _flags[i] & F_BOUNCED == 0:
		var vn := vel.dot(normal)
		var out := (vel - normal * vn) * 0.72 - normal * vn * 0.34
		if out.length() < 2.5:
			return false
		_impact_fx(i, pos, normal, vel, collider, surface, 0.6)
		# same maths on every machine, so no message is needed
		var t := _th[i]
		var keep := _passed[i].duplicate()
		var pkt := _pack(_id[i], _type[i], _team[i], _gen[i] + 1, 0, _owner[i], 0, t, _prev[i] + normal * 0.01, out,
			normal.cross(out) / maxf(_radius[i], 0.05) * 0.7, _radius[i], _damage[i] * 0.7, F_BOUNCED)
		_launch(pkt, _flags[i] & F_MINE != 0, 0.0)
		_passed[i] = keep
		return true
	return false


func _explode(i: int, pos: Vector3, normal: Vector3, direct: int) -> void:
	if _flags[i] & F_BLASTED:
		return
	_flags[i] |= F_BLASTED
	var r := _radius[i]
	fx.burst(pos + normal * 0.05, normal, -normal * 7.5, 0.30, 5, BallsFx.TINT[5], 1.0, 1.0, 1.0, 3.6)
	fx.burst(pos + normal * 0.02, normal, -normal * 9.0, 0.13, 5, BallsFx.TINT[5], 1.0, 0.3)
	fx.burst(pos, normal, -normal * 22.0, 0.07, 5, BallsFx.TINT[5], 1.0, 0.0)
	if Game.atmosphere:
		if Game.atmosphere.has_method("flash_light"):
			Game.atmosphere.flash_light(pos + normal * 0.4, Color(0.72, 0.86, 1.0), 6.0, 0.22)
		if Game.atmosphere.has_method("stamp_snow"):
			Game.atmosphere.stamp_snow(pos, 1.1, 0.22)
	# who was near? each machine answers for its own players, the owner's machine for the rest
	var mine := _flags[i] & F_MINE != 0
	var best := {}          # entity -> [distance, collider, target]
	_ss = get_world_3d().direct_space_state
	_q.shape = _sphere(BLAST_RADIUS)
	_q.transform = Transform3D(Basis.IDENTITY, pos)
	_q.collision_mask = Defs.L_PLAYER | Defs.L_SNOWMAN | Defs.L_DYNAMIC
	_q.collide_with_areas = true
	for f in _ss.intersect_shape(_q, 64):
		var c: Object = f.collider
		if c == null:
			continue
		var target: Object = c
		if not c.has_method("on_ball_hit"):
			target = c.get_meta("hit_owner") if c.has_meta("hit_owner") else null
		if target == null or not is_instance_valid(target) or not target.has_method("on_ball_hit"):
			continue
		var player := _player_of(target)
		if player and not bool(player.get("is_local")):
			continue
		var eid := _entity_id(player if player else target)
		if eid != 0 and eid == direct:
			continue
		var centre := _centre_of(c)
		var d := centre.distance_to(pos)
		var key: Variant = eid if eid != 0 else target.get_instance_id()
		if not best.has(key) or d < best[key][0]:
			best[key] = [d, c, target, centre, eid]
	var from := pos + normal * 0.12
	for key: Variant in best:
		var b: Array = best[key]
		var c: CollisionObject3D = b[1]
		_ray.from = from
		_ray.to = b[3]
		_ray.collision_mask = Defs.L_WORLD | Defs.L_SHIELD
		_ray.collide_with_areas = true
		var block := _ss.intersect_ray(_ray)
		_ray.collide_with_areas = false
		if block and (block.position as Vector3).distance_to(b[3]) > 0.3:
			continue
		var fall := 1.0 - clampf((b[0] - 0.4) / (BLAST_RADIUS - 0.4), 0.0, 1.0)
		if fall <= 0.02:
			continue
		var dir: Vector3 = (b[3] - pos).normalized()
		var hit := _hit_dict(i, b[3] - dir * 0.15, -dir, dir * 12.0 * fall, c, mine)
		hit.ball.damage = _damage[i] * fall * (0.5 if b[4] == _owner[i] and b[4] != 0 else 1.0)
		hit.splash = true
		hit.mover_vel = Vector3.ZERO
		b[2].on_ball_hit(hit)


func _centre_of(c: Object) -> Vector3:
	var co := c as CollisionObject3D
	if co == null:
		return (c as Node3D).global_position
	for o in co.get_shape_owners():
		if co.shape_owner_get_shape_count(o) > 0:
			return co.global_transform * co.shape_owner_get_transform(o).origin
	return co.global_position


func _check_near_miss(i: int, a: Vector3, b: Vector3) -> void:
	for h in _lp_head.size():
		var bit := 1 << h
		if _nm_watch[i] & bit == 0:
			continue
		var head := _lp_head[h]
		var c := Geometry3D.get_closest_point_to_segment(head, a, b)
		if c.distance_squared_to(b) < 1e-8 or c.distance_to(head) > NEAR_MISS + _radius[i]:
			continue                    # still approaching, or too far
		if _nm_done[i] & bit == 0:
			_nm_done[i] |= bit
			_nm_watch[i] &= ~bit
			near_miss.emit(_lp_pid[h], c, _velocity(i, _t).length())


# ==================================================================================================
# Special balls
# ==================================================================================================

func _entity_pos(id: int) -> Vector3:
	if id >= Defs.SNOWMAN_ID_BASE:
		if Game.snowmen and Game.snowmen.has_method("get_snowman"):
			var s: Node3D = Game.snowmen.get_snowman(id)
			if s and is_instance_valid(s):
				return s.chest_position() if s.has_method("chest_position") else s.global_position + Vector3(0, 1.1, 0)
	elif id > 0 and Game.players and Game.players.has_method("get_player"):
		var p: Node = Game.players.get_player(id)
		if p and is_instance_valid(p) and p.has_method("chest_position") and (not "alive" in p or p.alive):
			return p.chest_position()
	return Vector3.INF


## Enemies as [id, position].
func _enemies(owner_id: int, team: int) -> Array:
	var out := []
	if Game.players and Game.players.has_method("all"):
		for p: Node in Game.players.all():
			if int(p.pid) != owner_id and (not "alive" in p or p.alive) and (team == 0 or int(p.team) != team) and p.has_method("chest_position"):
				out.append([int(p.pid), p.chest_position()])
	if team != Defs.Team.SNOWMEN and Game.snowmen and Game.snowmen.has_method("positions"):
		for s: Dictionary in Game.snowmen.positions():
			if int(s.id) != owner_id and (team == 0 or int(s.get("team", Defs.Team.SNOWMEN)) != team):
				out.append([int(s.id), (s.pos as Vector3) + Vector3(0, 1.1, 0)])
	return out


func _best_target(pos: Vector3, vel: Vector3, owner_id: int, team: int) -> int:
	var dir := vel.normalized()
	var best := 0
	var score := 1e9
	for e: Array in _enemies(owner_id, team):
		var to: Vector3 = e[1] - pos
		var d := to.length()
		if d < 0.5 or d > 45.0:
			continue
		var flat := Vector3(to.x, 0, to.z).angle_to(Vector3(dir.x, 0, dir.z))   # arcs are aimed high
		if flat < 0.5 and flat * 40.0 + d < score:
			score = flat * 40.0 + d
			best = e[0]
	return best


## Sideways push that would bring the ball onto the target, never more than a gentle 14 m/s².
func _steer(i: int, p: Vector3, v: Vector3) -> Vector3:
	var tp := _entity_pos(_target[i])
	if tp == Vector3.INF:
		return Vector3.ZERO
	var to := tp - p
	var speed := maxf(v.length(), 4.0)
	var dir := v / speed
	if to.dot(dir) < 0.3:
		return Vector3.ZERO
	var tau := clampf(to.length() / speed, H * 1.5, 1.2)
	var a := (to - v * tau) * (2.0 / (tau * tau)) - BallsBallistics.G
	a -= dir * a.dot(dir)
	return a.limit_length(14.0)


## Window at which a cluster breaks up. Decided once by the thrower and sent along.
func _split_window(pos: Vector3, vel: Vector3, target: int, owner_id: int, team: int) -> int:
	var path := predict(pos, vel, Defs.Ball.CLUSTER, 64, H)
	var goals := []
	if target:
		goals.append(_entity_pos(target))
	else:
		for e: Array in _enemies(owner_id, team):
			goals.append(e[1])
	_ray.collision_mask = Defs.L_WORLD
	var ss := get_world_3d().direct_space_state
	var apex := 255
	for n in range(1, 64):
		if apex == 255 and vel.y > 2.0 and path[n].y < path[n - 1].y:
			apex = n
		_ray.from = path[n - 1]
		_ray.to = path[n]
		var blocked := not ss.intersect_ray(_ray).is_empty()
		var close := false
		for g: Vector3 in goals:
			close = close or (g != Vector3.INF and g.distance_to(path[n]) < 2.0)
		if blocked or close:
			return clampi(mini(apex, n - 5), 2, 250)
	return clampi(apex, 2, 40)


func _split_ball(i: int) -> void:
	var p := _p0[i]
	var v := _v0[i]
	var id := _id[i]
	var mine := _flags[i] & F_MINE != 0
	var dir := v.normalized()
	var a := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var b := dir.cross(a)
	var rng := RandomNumberGenerator.new()
	rng.seed = id
	var off := rng.randf() * TAU
	fx.burst(p, -dir, v * 0.35, _radius[i] * 0.8, 0, BallsFx.TINT[3], 0.5, 0.6)
	for c in CLUSTER_N:
		var ang := off + c * TAU / CLUSTER_N + rng.randf_range(-0.25, 0.25)
		var out := a * cos(ang) + b * sin(ang)
		var spread := rng.randf_range(0.9, 2.3)
		var pkt := _pack(id | (c + 1), Defs.Ball.CLUSTER, _team[i], _gen[i], 0, _owner[i], 0, _tw[i], p + out * _radius[i] * 0.6,
			v * rng.randf_range(0.94, 1.06) + out * spread, out * 18.0, _radius[i] * 0.6, _damage[i], F_CHILD)
		_launch(pkt, mine, 0.0, false)
	_end(i, p)


# ==================================================================================================
# Slots
# ==================================================================================================

## 31 bit: owner tag (10) | counter (18) | cluster child (3). Tags never collide between machines
## because a player sits at exactly one machine and snowmen belong to the host.
func _new_id(owner_id: int) -> int:
	_counter = (_counter + 1) & 0x3FFFF
	var tag := owner_id
	if owner_id <= 0 or owner_id >= 1000:
		tag = 0 if multiplayer.is_server() else 1000 + multiplayer.get_unique_id() % 24
	return (tag << 21) | (_counter << 3)


func _take_slot() -> int:
	var i := _state.find(FREE)                 # lowest first keeps the drawn range short
	if i < 0:                                  # full: sacrifice the slot that ends first
		var pick := 0
		var best := 1e18
		for k in _active.size():
			var j := _active[k]
			var w := _tfree[j] if _state[j] == DEAD else _t0[j] + 1e6
			if w < best:
				best = w
				pick = k
		i = _active[pick]
		_release(pick)
	_active.append(i)
	return i


func _release(k: int) -> void:
	var i := _active[k]
	_active[k] = _active[_active.size() - 1]
	_active.resize(_active.size() - 1)
	_state[i] = FREE
	_by_id.erase(_id[i])
	_warp.erase(i)
	fx.hide_ball(i)
	_hit[i] = {}
	_shields[i] = []


func _end(i: int, pos: Vector3) -> void:
	if _state[i] != ALIVE:
		return
	_state[i] = DEAD
	_tfree[i] = _t + LINGER
	_end_pos[i] = pos
	_warp.erase(i)
	if _flags[i] & F_GHOST == 0:
		# the head stops where it is, the trail runs out by itself
		fx.end_ball(i, _radius[i], _kind[i], _tw[i] - _epoch, minf(_tc[i], _th[i]) - _epoch)
	ball_ended.emit(_id[i], pos)


func _velocity(i: int, t: float) -> Vector3:
	return _v0[i].lerp(_v1[i], clampf((t - _tw[i]) / H, 0.0, 1.0))


## Starts (or restarts, for a higher generation) a ball from a packet. Owner and receivers run
## exactly this on exactly the same bytes.
func _launch(b: PackedByteArray, mine: bool, lag: float, announce := true) -> int:
	var id := b.decode_u32(4)
	var gen := b.decode_u8(2)
	var i := int(_by_id.get(id, -1))
	if i >= 0:
		if gen <= _gen[i]:
			return -1
		if _state[i] == DEAD:                  # burst here too early; it was thrown back after all
			_state[i] = ALIVE
	else:
		i = _take_slot()
		_state[i] = ALIVE
		_by_id[id] = i
		_id[i] = id
		_flags[i] = 0
		_nm_done[i] = 0
		_passed[i] = PackedInt64Array()
	var type := b.decode_u8(0)
	_type[i] = type
	_team[i] = b.decode_u8(1)
	_gen[i] = gen
	_split[i] = b.decode_u8(3)
	_owner[i] = b.decode_u16(8)
	_target[i] = b.decode_u16(10)
	_t0[i] = b.decode_double(12)
	_p0[i] = Vector3(b.decode_float(20), b.decode_float(24), b.decode_float(28))
	_v0[i] = Vector3(b.decode_float(32), b.decode_float(36), b.decode_float(40))
	_spin[i] = Vector3(b.decode_half(44), b.decode_half(46), b.decode_half(48))
	_radius[i] = b.decode_half(50)
	_damage[i] = b.decode_half(52)
	_flags[i] = (_flags[i] & F_BLASTED) | b.decode_u8(54) | (F_MINE if mine else 0)
	_drag[i] = BallsBallistics.drag_of(type)
	_kind[i] = type + 0.02 + 0.96 * fposmod(id * 0.6180339887, 1.0)
	_tw[i] = _t0[i]
	_tc[i] = _t0[i]
	_prev[i] = _p0[i]
	_n[i] = 0
	_near[i] = 0
	_nm_watch[i] = 0
	_nm_done[i] = 0
	_shields[i] = []
	_ignore[i] = []
	_hit[i] = {}
	_warp.erase(i)
	if lag > 0.012:
		var blend := clampf(lag * 3.0, 0.1, 0.35)
		_warp[i] = [_t, minf(lag, 0.4), blend, _hand_offset(_owner[i], _p0[i]) if gen == 0 else Vector3.ZERO]
	fx.set_ball_range(maxi(_top(), i + 1))
	_ss = get_world_3d().direct_space_state
	_start_window(i)
	_check_start_overlap(i)
	if _warp.has(i):
		_draw_warped(i, _t)
	if announce:
		stats.thrown += 1
		Events.ball_thrown.emit({id = id, owner = _owner[i], team = _team[i], pos = _p0[i], vel = _v0[i], radius = _radius[i], type = type})
	return i


var _top_cache := 0
func _top() -> int:
	return _top_cache


## A sweep ignores what it starts inside of, so a ball released with the hand in a wall needs this.
func _check_start_overlap(i: int) -> void:
	if _th[i] < NEVER:
		return
	_q.shape = _sphere(_radius[i])
	_q.transform = Transform3D(Basis.IDENTITY, _p0[i])
	_q.collision_mask = Defs.L_WORLD
	_q.collide_with_areas = false
	var h := _ss.get_rest_info(_q)
	if h and (h.normal as Vector3).dot(_v0[i]) < 0.0:
		_hit[i] = h
		_th[i] = _t0[i]


func _sphere(r: float) -> SphereShape3D:
	var key := int(r * 1000.0 + 0.5)
	var s: SphereShape3D = _spheres.get(key)
	if s == null:
		s = SphereShape3D.new()
		s.radius = maxf(key * 0.001, 0.005)
		_spheres[key] = s
	return s


func _typed(a: Array) -> Array[RID]:
	var out: Array[RID] = []
	out.assign(a)
	return out


# ==================================================================================================
# Network
# ==================================================================================================

func _pack(id: int, type: int, team: int, gen: int, split: int, owner_id: int, target: int, t0: float, pos: Vector3, vel: Vector3,
		spin: Vector3, radius: float, damage: float, flags: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(55)
	b.encode_u8(0, type)
	b.encode_u8(1, team)
	b.encode_u8(2, mini(gen, 255))
	b.encode_u8(3, split)
	b.encode_u32(4, id)
	b.encode_u16(8, owner_id)
	b.encode_u16(10, target)
	b.encode_double(12, t0)
	b.encode_float(20, pos.x)
	b.encode_float(24, pos.y)
	b.encode_float(28, pos.z)
	b.encode_float(32, vel.x)
	b.encode_float(36, vel.y)
	b.encode_float(40, vel.z)
	b.encode_half(44, spin.x)
	b.encode_half(46, spin.y)
	b.encode_half(48, spin.z)
	b.encode_half(50, radius)
	b.encode_half(52, damage)
	b.encode_u8(54, flags)
	return b


## +2: a new path outranks the bounce (+1) other machines may have worked out by themselves.
func _relaunch(i: int, pos: Vector3, vel: Vector3, owner_id: int, team: int, flags: int, spin: Vector3, passed := 0) -> void:
	var keep := _passed[i].duplicate()
	var target := 0
	if _type[i] == Defs.Ball.HOMING and owner_id != _owner[i]:
		target = _best_target(pos, vel, owner_id, team)       # a returned seeker seeks its sender
	var pkt := _pack(_id[i], _type[i], team, _gen[i] + 2, 0, owner_id, target, _t, pos, vel, spin, _radius[i], _damage[i], flags)
	_launch(pkt, true, 0.0)
	if passed:
		_passed[i] = keep
	if _networked():
		_rx_launch.rpc(pkt)


@rpc("any_peer", "call_remote", "reliable", NET_CHANNEL)
func _rx_launch(b: PackedByteArray) -> void:
	if b.size() != 55 or not Defs.BALL_DEFS.has(b.decode_u8(0)):
		return
	_sync_clock()
	var id := b.decode_u32(4)
	var v: Array = _verdicts.get(id, [])
	if v and v[0] >= b.decode_u8(2):
		_verdicts.erase(id)
		return                                 # already over, and drawn when the verdict came
	var lag := _t - b.decode_double(12)
	if lag > 3.0:
		return
	if lag < 0.0:                              # our clock runs behind: never simulate the future
		b.encode_double(12, _t)
	_launch(b, false, lag)


func _send_verdict(i: int, pos: Vector3, normal: Vector3, surface: String, speed: float) -> void:
	var b := PackedByteArray()
	b.resize(28)
	b.encode_u32(0, _id[i])
	b.encode_u8(4, _gen[i])
	b.encode_u8(5, SURFACES.find(surface) + 1)
	b.encode_half(6, speed)
	b.encode_float(8, pos.x)
	b.encode_float(12, pos.y)
	b.encode_float(16, pos.z)
	b.encode_half(20, normal.x)
	b.encode_half(22, normal.y)
	b.encode_half(24, normal.z)
	b.encode_u8(26, _type[i])
	_rx_verdict.rpc(b)


## Whoever had the say about a hit tells the rest: the ball ended here.
@rpc("any_peer", "call_remote", "reliable", NET_CHANNEL)
func _rx_verdict(b: PackedByteArray) -> void:
	if b.size() != 28:
		return
	var id := b.decode_u32(0)
	var gen := b.decode_u8(4)
	var surface: String = SURFACES[b.decode_u8(5) - 1] if b.decode_u8(5) > 0 else ""
	var speed := b.decode_half(6)
	var pos := Vector3(b.decode_float(8), b.decode_float(12), b.decode_float(16))
	var normal := Vector3(b.decode_half(20), b.decode_half(22), b.decode_half(24))
	var i := int(_by_id.get(id, -1))
	if i < 0:
		_verdicts[id] = [gen, _t]
		if surface != "":
			fx.burst(pos, normal, -normal * maxf(speed, 5.0), Defs.BALL_DEFS[b.decode_u8(26)].radius, 0, BallsFx.TINT[0])
		return
	if gen < _gen[i]:
		return                                 # about a path that was already superseded
	if gen > _gen[i]:
		_verdicts[id] = [gen, _t]
	var type := _type[i]
	if _state[i] == ALIVE and _flags[i] & F_GHOST == 0:
		_end(i, pos)
		fx.end_ball(i, 0.0, 0.0, 0.0, 0.0)
	elif type != Defs.Ball.EXPLOSIVE:
		_end(i, pos)
		if _end_pos[i].distance_to(pos) < 1.5:
			return                             # we already drew this one
	else:
		_end(i, pos)
	if surface == "":
		return
	var vel := -normal * speed
	if type == Defs.Ball.EXPLOSIVE:
		_explode(i, pos, normal, 0)
		_emit_impact(i, pos, normal, surface, speed)
	else:
		_impact_fx(i, pos, normal, vel, _collider_at(pos, normal), surface, 1.0)


func _collider_at(pos: Vector3, normal: Vector3) -> Object:
	_ray.collision_mask = Defs.MASK_BALL
	_ray.collide_with_areas = true
	_ray.from = pos + normal * 0.25
	_ray.to = pos - normal * 0.25
	var h := get_world_3d().direct_space_state.intersect_ray(_ray)
	_ray.collide_with_areas = false
	return h.collider if h else null


# ==================================================================================================
# Drawing
# ==================================================================================================

func _process(_delta: float) -> void:
	# one tick behind the simulation: never shows a ball beyond what has been collision-checked
	var dt := 1.0 / Engine.physics_ticks_per_second
	var now := _t - dt * (1.0 - clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
	var top := 0
	for i in _active:
		if i >= top:
			top = i + 1
	_top_cache = top
	fx.set_ball_range(top)
	if _warm > 0:
		_run_warm_up(now)
	for i: int in _warp.keys():
		_draw_warped(i, now)
	fx.tick(now - _epoch, wind_at(Vector3(0, 3, 0), now) if fx._burst_count > 0 else Vector3.ZERO)


## A remote ball leaves the thrower's visible hand and hurries along its path until it has caught
## up with where the simulation says it is.
func _draw_warped(i: int, now: float) -> void:
	var w: Array = _warp[i]
	var x := clampf((now - w[0]) / w[2], 0.0, 1.0)
	if x >= 1.0 or _state[i] != ALIVE:
		_warp.erase(i)
		if _state[i] == ALIVE and _flags[i] & F_GHOST == 0:
			fx.show_ball(i, _p0[i], _v0[i], _p1[i], _v1[i], _radius[i], _kind[i], _tw[i] - _epoch, _th[i] - _epoch, _spin[i], _t0[i] - _epoch)
		return
	var e := x * x * (3.0 - 2.0 * x)
	var shown := maxf(now - float(w[1]) * (1.0 - e), _t0[i])
	var s := shown - _tw[i]
	var a := (_v1[i] - _v0[i]) / H
	var v := _v0[i] + a * s
	var p := _p0[i] + _v0[i] * s + a * (0.5 * s * s) if s < 0.0 else BallsBallistics.hermite(_p0[i], _v0[i], _p1[i], _v1[i], minf(s, H))
	p += (w[3] as Vector3) * (1.0 - e)
	# the trail must not reach back before the hand: age on screen, not real age
	fx.show_ball(i, p, v, p + v * H, v, _radius[i], _kind[i], now - _epoch, NEVER, _spin[i], now - _epoch - (shown - _t0[i]))


func _hand_offset(owner_id: int, pos: Vector3) -> Vector3:
	if Game.players and Game.players.has_method("get_player"):
		var p: Node = Game.players.get_player(owner_id)
		if p and p.has_method("hand_transform"):
			var best := Vector3.ZERO
			var d := 0.8
			for h in 2:
				var off: Vector3 = (p.hand_transform(h) as Transform3D).origin - pos
				if off.length() < d:
					d = off.length()
					best = off
			return best
	return Vector3.ZERO


func _run_warm_up(now: float) -> void:
	_warm -= 1
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_warm = mini(_warm + 1, 4)
		return
	var last := MAX_BALLS - 1
	var p := cam.global_transform * Vector3(0, 0, -2.0)
	if _warm > 0:
		var t := now - _epoch
		fx.set_ball_range(MAX_BALLS)
		fx.show_ball(last, p, Vector3(0, 0, -5), p, Vector3(0, 0, -5), 0.0005, 0.5, t, t + 1.0, Vector3.ZERO, t - 0.2)
		if _warm == 3:
			fx.burst(p, Vector3.UP, Vector3(0, -1, 0), 0.0005, 0, Color.WHITE, 1.0, 1.0, 1.0, 0.1)
			fx._splats.visible = true
			fx._splats.multimesh.visible_instance_count = 1
			fx.arc(&"_warm", PackedVector3Array([p, Vector3.ZERO, p, Vector3.ZERO]), 1.0, p, Vector3.UP, 0.0005, Color(1, 1, 1, 0.02))
	else:
		fx.hide_ball(last)
		fx.hide_arc(&"_warm")
		if fx._splat_used == 0:
			fx._splats.visible = false
			fx._splats.multimesh.visible_instance_count = 0
