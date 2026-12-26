extends Node3D
## Snowmen module root (/root/Main/Snowmen). Host decides, everyone draws. See docs/ARCHITECTURE.md.
##
## Extra API beyond the contract: warm_up(), debug_stats(), freeze(bool), time_scale (var).
## spawn() opts: team, owner, seed, yaw, ambush (stand still until nobody looks), lifetime (s), instant, hp_scale.
## Getters on get_snowman(id): id, kind, team, owner_id, health, max_health, alive, velocity, head_position(),
## chest_position(), feet_position(), look_dir().

const Act := SnowmenAgent.Act
const G := SnowmenRender.G
const HARD_MAX := 60
const NET_HZ := 15.0
const INTERP := 0.105
const HEAR := {throw = 11.0, impact = 15.0, step = 6.0}

var difficulty := 1
var time_scale := 1.0
var now := 0.0
var speed_mul := 1.0
var render: SnowmenRender
var debris: SnowmenDebris
var fx: SnowmenFx
var list: Array[SnowmenAgent] = []              # alive
var targets: Array[SnowmenTarget] = []
var balls_active := true

var _pool: Array[SnowmenAgent] = []
var _by_id := {}
var _next_id := Defs.SNOWMAN_ID_BASE
var _target_pool: Array[SnowmenTarget] = []
var _targets_at := 0.0
var _tokens := {}                                # pid -> count
var _last_throw := {}                            # pid -> time
var _think_i := 0
var _think_credit := 0.0
var _path_q: Array[SnowmenBrain] = []
var _frame := 0
var _net_acc := 0.0
var _ray := PhysicsRayQueryParameters3D.new()
var _space: PhysicsDirectSpaceState3D
var _noise_p := PackedVector3Array()
var _noise_r := PackedFloat32Array()
var _noise_t := PackedFloat64Array()
var _noise_i := 0
var _judged := {}                                # ball id * 4096 + slot -> time
var _balls_cache: Array = []
var _balls_at := -1.0
var _cams: Array[Camera3D] = []
var _cam_p := PackedVector3Array()
var _cam_f := PackedVector3Array()
var _cams_at := 0.0
var _show_nav := false
var _nav_mesh: ImmediateMesh
var _nav_mi: MeshInstance3D
var _shields: Array[SnowmenShield] = []
var _shield_mm: Array[MultiMeshInstance3D] = []
var _warm := 0
var _asked_full := -10.0
var _frozen := false
var _us_ai := 0.0
var _us_total := 0.0
var _rays := 0


func _ready() -> void:
	render = SnowmenRender.new()
	render.name = "Render"
	add_child(render)
	debris = SnowmenDebris.new()
	debris.name = "Debris"
	add_child(debris)
	debris.setup(render, ground_at)
	fx = SnowmenFx.new()
	fx.name = "Fx"
	add_child(fx)
	fx.setup(self)
	_shield_mm = [render.prop_mmi("shield_lid_0", 24), render.prop_mmi("shield_door_0", 24)]
	_ray.collide_with_areas = false
	_noise_p.resize(16); _noise_r.resize(16); _noise_t.resize(16)
	_noise_t.fill(-100.0)
	process_priority = 50                       # after players, before balls
	Settings.watch("gfx/debris", self, func(v: int) -> void: debris.cap = mini(v, SnowmenDebris.MAX))
	Settings.watch("gfx/lod_bias", self, func(v: float) -> void: render.lod_bias = v)
	Settings.watch("gfx/snow_sparkle", self, func(v: bool) -> void: render.set_param("sparkle", 1.0 if v else 0.0))
	Settings.watch("gfx/textures", self, func(v: int) -> void: render.set_param("detail_dist", [0.0, 6.0, 9.0][v]))
	Settings.watch("access/outline", self, func(v: bool) -> void: render.set_param("rim_color", Color(0.35, 0.95, 1.0, 1.1) if v else Color(0, 0, 0, 0)))
	Settings.watch("adv/show_nav", self, _set_show_nav)
	Settings.watch("match/difficulty", self, func(v: int) -> void:
		if Game.state != Game.State.PLAYING:
			set_difficulty(v))
	Events.ball_thrown.connect(func(b: Dictionary) -> void: _noise(b.pos, HEAR.throw))
	Events.ball_impact.connect(func(i: Dictionary) -> void: _noise(i.pos, HEAR.impact))
	Events.footstep.connect(func(_p: int, p: Vector3, s: float) -> void: _noise(p, HEAR.step * clampf(s, 0.0, 1.5)))
	Game.state_changed.connect(func(s: int, _p: int) -> void:
		if s == Game.State.LOADING:
			warm_up())
	if Net.has_signal("connected"):
		Net.connected.connect(func() -> void:
			_clear_local()
			_ask_full())
	if Net.has_signal("disconnected"):
		Net.disconnected.connect(func(_r: Variant) -> void: _clear_local())
	if Game.atmosphere and Game.atmosphere.has_method("bind_material"):
		render.each_material(func(m: ShaderMaterial) -> void: Game.atmosphere.bind_material(m))
	add_to_group("warmup")
	warm_up()


# ==================================================================================================
# Contract API
# ==================================================================================================

func spawn(kind: int, pos: Vector3, opts := {}) -> int:
	if not Net.is_host() or list.size() >= HARD_MAX or not pos.is_finite():
		return -1
	kind = clampi(kind, 0, SnowmenKinds.TABLE.size() - 1)
	var id := _next_id
	_next_id = _next_id + 1 if _next_id < 60000 else Defs.SNOWMAN_ID_BASE
	var hp: float = SnowmenKinds.TABLE[kind].hp * SnowmenKinds.HP[difficulty] * float(opts.get("hp_scale", 1.0))
	if kind == Defs.Snowman.KING:
		hp *= 0.6 + 0.4 * maxi(_player_count(), 1)
	var ambush: bool = opts.get("ambush", false)
	if not opts.has("ambush") and opts.get("roam", false) and not opts.has("lifetime"):
		ambush = randf() < 0.45
	var instant: bool = opts.get("instant", false) or ambush
	pos.y = ground_at(pos.x, pos.z, pos.y)
	var d := {id = id, kind = kind, seed = int(opts.get("seed", randi() & 0xFFFFFF)), team = int(opts.get("team", Defs.Team.SNOWMEN)), owner = int(opts.get("owner", 0)),
		pos = pos, yaw = float(opts.get("yaw", randf() * TAU)), hp = hp, max_hp = hp,
		act = Act.DORMANT if ambush else (Act.IDLE if instant else Act.EMERGE), act_dur = 1.7 if kind != Defs.Snowman.KING else 3.2}
	if opts.has("lifetime"):
		d.expires = Net.time() + float(opts.lifetime)
	var a := _spawn_local(d)
	a.brain = SnowmenBrain.new()
	a.brain.start(a, self, {ambush = ambush})
	if Net.is_online():
		_rx_spawn.rpc(d)
	return id


func clear() -> void:
	_clear_local()
	if Net.is_host() and Net.is_online():
		_rx_clear.rpc()


func alive_count(team_filter := -1) -> int:
	if team_filter < 0:
		return list.size()
	var n := 0
	for a in list:
		if a.team == team_filter:
			n += 1
	return n


func get_snowman(id: int) -> Node:
	return _by_id.get(id)


func positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for a in list:
		out.append({id = a.id, kind = a.kind, pos = a.pos, health = a.health, team = a.team})
	return out


func report_hit(id: int, zone: String, damage: float, impulse: Vector3, ball: Dictionary) -> void:
	if Net.is_host():
		_apply_hit(id, zone, damage, impulse, ball)
	else:
		var slim := {owner = int(ball.get("owner", 0)), team = int(ball.get("team", 0)), type = int(ball.get("type", 0)), radius = float(ball.get("radius", 0.05))}
		for k: String in ["rest", "pos", "splash"]:
			if ball.has(k):
				slim[k] = ball[k]
		_rx_report.rpc_id(1, id, zone, damage, impulse, slim)


func set_difficulty(d: int) -> void:
	difficulty = clampi(d, 0, 4)
	speed_mul = SnowmenKinds.SPEED[difficulty]


# ---- extras ------------------------------------------------------------------------------------------

func warm_up() -> void:
	_warm = 5


func freeze(on: bool) -> void:
	_frozen = on


func debug_stats() -> Dictionary:
	return {alive = list.size(), ai_us = _us_ai, total_us = _us_total, debris = debris._n, rays = _rays, tokens = _tokens.duplicate()}


# ==================================================================================================
# Frame
# ==================================================================================================

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	now = Net.time()
	var ts := time_scale
	if Game.match_ctl and Game.match_ctl.has_method("snowman_time_scale"):
		ts *= Game.match_ctl.snowman_time_scale()
	var dt := minf(delta, 0.1) * ts
	_frame += 1
	_space = get_world_3d().direct_space_state
	_find_cameras()
	if _warm > 0:
		_warm_frame()
	var host: bool = Net.is_host()
	if host and not _frozen:
		_think(dt)
	var ai := Time.get_ticks_usec()
	var i := list.size() - 1
	while i >= 0:
		var a := list[i]
		i -= 1
		a._acc += dt
		# far away or unseen snowmen are animated less often; nobody can tell
		var every := 1
		if a.cam_d > 34.0 * render.lod_bias: every = 4
		elif a.cam_d > 15.0 * render.lod_bias: every = 2
		if a.brain == null and not host or every == 1 or (_frame + a.slot) % every == 0:
			var step := a._acc
			a._acc = 0.0
			if _frozen:
				step = 0.0
			_step(a, step, host)
	debris.tick(delta * ts)
	fx.tick(delta * ts)
	_draw_shields()
	render.flush()
	if host and Net.is_online():
		_net_acc += delta
		if _net_acc >= 1.0 / NET_HZ:
			_net_acc = fmod(_net_acc, 1.0 / NET_HZ)
			_send_state()
	if _show_nav:
		_draw_nav()
	var t1 := Time.get_ticks_usec()
	_us_ai = lerpf(_us_ai, ai - t0, 0.05)
	_us_total = lerpf(_us_total, t1 - t0, 0.05)


func _step(a: SnowmenAgent, dt: float, host: bool) -> void:
	if host:
		if a.brain:
			a.brain.steer()
			_track(a)
		_advance_act(a)
		if not a.alive:
			return
		a.move_host(dt)
		if now > a.expires:
			_die(a, 0, Vector3.ZERO)
			return
	else:
		a.move_client(now - INTERP, dt)
		_track(a)
	a.animate(dt)
	a._sync_body()
	_view(a)
	# dragging a heavy base through the snow
	if a.cam_d < 40.0 and a.act != Act.EMERGE and a._stamp.distance_squared_to(a.pos) > 0.07:
		var dir := a.pos - a._stamp
		a._stamp = a.pos
		if Game.atmosphere and Game.atmosphere.has_method("stamp_snow") and dir.length_squared() < 4.0:
			Game.atmosphere.stamp_snow(a.pos, a.radius() * 0.92, 0.10)


## Head tracking + how threatening it looks.
func _track(a: SnowmenAgent) -> void:
	var fighting := a.brain != null and a.brain.mode == SnowmenBrain.Mode.FIGHT or a.brain == null and a.s_alert
	if a.act == Act.DORMANT:
		fighting = false
	a.alert = move_toward(a.alert, 1.0 if fighting else 0.0, 0.05)
	if a.look_id != 0:
		var t := target_by_id(a.look_id)
		if t:
			a.look = t.head
			a.look_w = minf(a.look_w + 0.08, 1.0)
			return
	a.look_w = maxf(a.look_w - 0.03, 0.0)


func _find_cameras() -> void:
	_cam_p.clear()
	_cam_f.clear()
	if now > _cams_at or _cams.is_empty():
		_cams_at = now + 0.5
		_cams.clear()
		var c := get_viewport().get_camera_3d()
		if c:
			_cams.append(c)
		if Game.players and Game.players.has_method("local_players"):
			for p: Node in Game.players.local_players():
				var pc: Camera3D = p.camera() if p.has_method("camera") else null
				if pc and not pc in _cams:
					_cams.append(pc)
	else:
		var c := get_viewport().get_camera_3d()
		if c and not c in _cams:
			_cams_at = 0.0
	for c in _cams:
		if is_instance_valid(c) and c.is_inside_tree():
			_cam_p.append(c.global_position)
			_cam_f.append(-c.global_basis.z)


func _view(a: SnowmenAgent) -> void:
	var best := INF
	var vis := false
	var c := a.pos
	c.y += 1.0
	var near := Vector3.ZERO
	for i in _cam_p.size():
		var v := c - _cam_p[i]
		var d := v.length()
		if d < best:
			best = d
			near = _cam_p[i]
		if d < 9.0 or v.dot(_cam_f[i]) > d * 0.22:
			vis = true
	a.cam_d = best if best < INF else 1000.0
	if vis and best > 16.0 and _cam_p.size() == 1:
		# cheap occlusion: rotate through head, left and right edge; hidden only when all are blocked
		if (_frame + a.slot) % 12 < 4 or a._occl == 7:
			a._occl_i = (a._occl_i + 1) % 3
			var side := Vector3(-(c.z - near.z), 0, c.x - near.x).normalized() * (a.radius() + 0.5)
			var q := a.head_position() + Vector3(0, 0.35, 0) if a._occl_i == 0 else (c + side if a._occl_i == 1 else c - side)
			var bit := 1 << a._occl_i
			a._occl = a._occl & ~bit if sight_clear(near, q) else a._occl | bit
		vis = a._occl != 7
	else:
		a._occl = 0
	render.set_view(a.slot, a.cam_d, maxf(a.info.torso_r / 0.36, 0.8) * a.scale_f, vis)


# ==================================================================================================
# Host: thinking, attacks
# ==================================================================================================

func _think(dt: float) -> void:
	if now >= _targets_at:
		_targets_at = now + 0.08
		refresh_targets()
		if _judged.size() > 400:
			_judged.clear()
	if not _path_q.is_empty():
		var b: SnowmenBrain = _path_q.pop_front()
		if b.a and b.a.alive and b.a.brain == b and b.goal != Vector3.INF:
			b.set_path(nav_path(b.a.pos, b.goal))
	var n := list.size()
	if n == 0:
		return
	_think_credit = minf(_think_credit + n * dt * 7.0, 6.0)
	var t0 := Time.get_ticks_usec()
	while _think_credit >= 1.0:
		_think_credit -= 1.0
		_think_i = (_think_i + 1) % n
		var a := list[_think_i]
		if a.brain:
			a.brain.think()
			n = list.size()
			if n == 0:
				return
		if Time.get_ticks_usec() - t0 > 900:
			break


func refresh_targets() -> void:
	targets.clear()
	var used := 0
	if Game.players and Game.players.has_method("all"):
		for p: Node in Game.players.all():
			if not is_instance_valid(p) or ("alive" in p and not p.alive):
				continue
			var t := _target(used); used += 1
			t.is_player = true
			_fill(t, p, p.pid, p.team if "team" in p else 0)
	var mixed := false
	for a in list:
		if a.team != Defs.Team.SNOWMEN:
			mixed = true
			break
	if mixed:                                     # allies about: snowmen can be targets too
		for a in list:
			if a.act == Act.DORMANT or a.act == Act.EMERGE:
				continue
			var t := _target(used); used += 1
			t.is_player = false
			_fill(t, a, a.id, a.team)
	for i in range(used, _target_pool.size()):
		_target_pool[i].valid = false
		_target_pool[i].id = 0


## Target objects are reused, but one object always stands for the same entity while it lives.
func _target(i: int) -> SnowmenTarget:
	while _target_pool.size() <= i:
		_target_pool.append(SnowmenTarget.new())
	return _target_pool[i]


func _fill(t: SnowmenTarget, p: Object, id: int, team: int) -> void:
	if t.id != id:
		# keep identity: swap with the pooled object that already represents this id
		for o in _target_pool:
			if o.id == id and o != t:
				var i := _target_pool.find(t)
				var j := _target_pool.find(o)
				_target_pool[i] = o
				_target_pool[j] = t
				o.is_player = t.is_player
				t = o
				break
	t.id = id
	t.node = p
	t.team = team
	t.valid = true
	t.head = p.head_position() if p.has_method("head_position") else p.global_position + Vector3(0, 1.6, 0)
	t.chest = p.chest_position() if p.has_method("chest_position") else t.head - Vector3(0, 0.4, 0)
	t.feet = p.feet_position() if p.has_method("feet_position") else p.global_position
	t.vel = p.velocity if "velocity" in p else Vector3.ZERO
	t.look = p.look_dir() if p.has_method("look_dir") else Vector3.FORWARD
	targets.append(t)


func target_by_id(id: int) -> SnowmenTarget:
	for t in targets:
		if t.id == id and t.valid:
			return t
	return null


func hostile(a: SnowmenAgent, t: SnowmenTarget) -> bool:
	if t.id == a.id or t.id == a.owner_id:
		return false
	if not t.is_player:
		var o := t.node as SnowmenAgent
		return o != null and o.alive and o.team != a.team or (o != null and a.team == Defs.Team.NONE and o.owner_id != a.owner_id)
	if a.team == Defs.Team.SNOWMEN:
		return true
	if a.team != Defs.Team.NONE and t.team == a.team:
		return false
	if Game.match_ctl and Game.match_ctl.has_method("can_hurt"):
		return Game.match_ctl.can_hurt(a.owner_id if a.owner_id else a.id, a.team, t.id)
	return a.owner_id == 0


func nearest_hostile(a: SnowmenAgent, r: float) -> SnowmenTarget:
	var best: SnowmenTarget = null
	var bd := r * r
	for t in targets:
		var d := t.feet.distance_squared_to(a.pos)
		if d < bd and hostile(a, t):
			bd = d
			best = t
	return best


func friendly_ball(a: SnowmenAgent, b: Dictionary) -> bool:
	return int(b.team) == a.team and a.team != Defs.Team.NONE or int(b.owner) == a.owner_id and a.owner_id != 0


func token_free(pid: int) -> bool:
	return int(_tokens.get(pid, 0)) < SnowmenKinds.TOKENS[difficulty] and now - float(_last_throw.get(pid, -100.0)) >= SnowmenKinds.GAP[difficulty]


func take_token(b: SnowmenBrain, id: int) -> bool:
	if b.token != 0:
		free_token(b)
	if id >= Defs.SNOWMAN_ID_BASE:
		return true
	if not token_free(id) and b.a.kind != Defs.Snowman.KING:
		return false
	_tokens[id] = int(_tokens.get(id, 0)) + 1
	b.token = id
	return true


func free_token(b: SnowmenBrain) -> void:
	if b.token != 0:
		_tokens[b.token] = maxi(int(_tokens.get(b.token, 0)) - 1, 0)
		b.token = 0


## Scoop up snow, wind up where everyone can see it, throw.
func begin_attack(a: SnowmenAgent, b: SnowmenBrain) -> void:
	var hand := 1 if a.has_arm(1) else (-1 if a.has_arm(-1) else 0)
	if hand == 0:                                 # no arms left: it comes for you with its whole body
		free_token(b)
		b.attack_at = now + 1.0
		b.goal = b.target.feet
		b.goal_until = now + 2.0
		if b.target.feet.distance_to(a.pos) < a.radius() + 2.0 and now > b.slam_at:
			b.slam_at = now + 3.0
			begin_slam(a, a.radius() + 2.2)
		return
	var ball: int = a.stats.ball
	if a.kind == Defs.Snowman.KING:
		ball = Defs.Ball.GIANT if b.phase == 2 and randf() < 0.3 else (Defs.Ball.ICE if b.phase >= 1 and randf() < 0.3 else Defs.Ball.NORMAL)
	elif a.kind == Defs.Snowman.GRUNT and difficulty >= 2 and randf() < 0.12:
		ball = Defs.Ball.SLUSH
	net_act(a, Act.SCOOP, 0.55 * SnowmenKinds.WINDUP[difficulty], hand, ball)


func windup_time(a: SnowmenAgent) -> float:
	return maxf(a.stats.windup * SnowmenKinds.WINDUP[difficulty], SnowmenKinds.MIN_WINDUP)


func _advance_act(a: SnowmenAgent) -> void:
	if a.act_t < a.act_dur or a.act == Act.IDLE or a.act == Act.DORMANT:
		if a.act == Act.SLAM and a.act_t >= a.act_dur * 0.62 and not a.slammed:
			a.slammed = true
			_slam_lands(a)
		return
	var b := a.brain
	match a.act:
		Act.SCOOP:
			if _can_throw(a):
				_windup(a)
			else:
				_cancel(a)
		Act.WINDUP:
			if _can_throw(a):
				_fire(a, b)
				net_act(a, Act.THROW, 0.32)
			else:
				_cancel(a)
		Act.THROW:
			b.burst_left -= 1
			if b.burst_left > 0 and b.target and b.target.valid:
				_windup(a)
			else:
				free_token(b)
				b.attack_at = now + a.stats.cool * SnowmenKinds.COOL[difficulty] * randf_range(0.75, 1.35)
				a.set_act(Act.IDLE, 1.0)
		Act.EMERGE, Act.ROAR, Act.SLAM, Act.FLAIL:
			a.set_act(Act.IDLE, 1.0)


func _can_throw(a: SnowmenAgent) -> bool:
	var b := a.brain
	return b and b.target and b.target.valid and a.has_arm(a.act_hand) and a.headless_until <= 0.0 and Game.state != Game.State.RESULTS


func _cancel(a: SnowmenAgent) -> void:
	free_token(a.brain)
	a.brain.attack_at = now + 0.8
	net_act(a, Act.IDLE, 1.0)


func _windup(a: SnowmenAgent) -> void:
	net_act(a, Act.WINDUP, windup_time(a) if a.brain.burst_left == int(a.stats.burst) else SnowmenKinds.MIN_WINDUP, a.act_hand, a.ball_type)


func _fire(a: SnowmenAgent, b: SnowmenBrain) -> void:
	var t := b.target
	if t.node == null or not is_instance_valid(t.node):
		return
	_fill_live(t)
	if Game.balls == null or not Game.balls.has_method("throw_ball"):
		return
	var from := a.hand_position(a.act_hand)
	var type := a.ball_type
	var at := t.chest if randf() < 0.75 else t.head
	var dist := from.distance_to(at)
	var high := type == Defs.Ball.EXPLOSIVE
	var speed: float = a.stats.throw * [0.88, 1.0, 1.05, 1.1, 1.15][difficulty]
	if type == Defs.Ball.GIANT and a.kind == Defs.Snowman.KING:
		speed = 15.0
	if high:                                      # a lob over the snowbank, not a mortar round into orbit
		at = t.feet + Vector3(0, 0.2, 0)
		speed = maxf(sqrt(dist * 9.81) * 1.12, 8.0)
	if Game.match_ctl and Game.match_ctl.has_method("speed_limit"):
		speed = minf(speed, Game.match_ctl.speed_limit())
	var lead: float = SnowmenKinds.LEAD[difficulty]
	var v := Vector3.ZERO
	var tof := dist / speed * 1.1
	for i in 2:
		v = _solve(from, at + Vector3(t.vel.x, 0, t.vel.z) * tof * lead, speed, type, high)
		if v != Vector3.ZERO and Game.balls.has_method("last_flight_time"):
			tof = clampf(Game.balls.last_flight_time(), 0.0, 4.0)
	if v == Vector3.ZERO:                         # out of reach: put more arm into it
		v = _solve(from, at, speed * 1.4, type, false)
		if v == Vector3.ZERO:
			v = ((at - from) * Vector3(1, 0, 1)).normalized() * speed * 0.75 + Vector3.UP * speed * 0.6
	var err := deg_to_rad(maxf(SnowmenKinds.ERR[difficulty] + a.stats.err, 0.35)) * b.aim_err_mul
	# Never hit someone who had no chance to see it coming, unless by luck.
	if t.is_player and not t.sees(a.head_position(), 0.35):
		err = maxf(err * 2.3, deg_to_rad(4.5))
	b.aim_err_mul = lerpf(b.aim_err_mul, 1.0, 0.5)
	var right := v.cross(Vector3.UP).normalized()
	var spread: float = deg_to_rad(5.0) * (float(b.burst_left) - (a.stats.burst + 1) * 0.5) if a.stats.burst > 1 else 0.0
	v = v.rotated(Vector3.UP, randfn(0.0, err) + spread).rotated(right, randfn(0.0, err * 0.6))
	Game.balls.throw_ball({owner = a.id, team = a.team, pos = from, vel = v, type = type, target = t.id})
	if t.is_player:
		_last_throw[t.id] = now
	a.kick(-v * 0.10, 2.0)


func _solve(from: Vector3, to: Vector3, speed: float, type: int, high: bool) -> Vector3:
	if Game.balls.has_method("solve_launch"):
		return Game.balls.solve_launch(from, to, speed, type, high)
	return Vector3.ZERO


func _fill_live(t: SnowmenTarget) -> void:
	var p := t.node
	if p.has_method("chest_position"):
		t.chest = p.chest_position()
		t.head = p.head_position()
		t.feet = p.feet_position() if p.has_method("feet_position") else t.feet
	if "velocity" in p:
		t.vel = p.velocity
	if p.has_method("look_dir"):
		t.look = p.look_dir()


func begin_slam(a: SnowmenAgent, reach: float) -> void:
	a.slammed = false
	a.slam_reach = reach
	free_token(a.brain)
	net_act(a, Act.SLAM, 1.45)
	Events.snowman_windup.emit(a.id, a.pos)


func _slam_lands(a: SnowmenAgent) -> void:
	var king := a.kind == Defs.Snowman.KING
	var args := [a.id, a.team, a.owner_id, a.pos, a.radius(), a.slam_reach, 24.0 if king else 16.0, 0.55 if king else 0.36]
	fx.wave(args)
	if Net.is_online():
		_rx_wave.rpc(args)


func summon(a: SnowmenAgent, n: int) -> void:
	if alive_count(a.team) > 14 + difficulty * 2:
		return
	for i in n:
		var ang := randf() * TAU
		var p := a.pos + Vector3(sin(ang), 0, cos(ang)) * randf_range(4.0, 8.0)
		if not sight_clear(a.pos + Vector3(0, 0.8, 0), p + Vector3(0, 0.8, 0)):
			p = street_point(a.pos, 12.0)
		var id := spawn(Defs.Snowman.GRUNT if randf() < 0.75 else Defs.Snowman.PITCHER, p, {team = a.team, summoned = true})
		var s: SnowmenAgent = _by_id.get(id)
		if s and a.brain and a.brain.target:
			s.brain.set_target(a.brain.target)
			s.brain.last_seen = a.brain.target.chest
			s.brain.last_seen_t = now
			s.brain.mode = SnowmenBrain.Mode.HUNT


func regrow(a: SnowmenAgent) -> void:
	_do_regrow(a)
	if Net.is_online():
		_rx_regrow.rpc(a.id)


func _do_regrow(a: SnowmenAgent) -> void:
	a.headless_until = 0.0
	a.grow_head()
	a.set_act(Act.IDLE, 1.0)
	burst_at(a.head_position(), 0.10)


func alert_neighbours(a: SnowmenAgent, t: SnowmenTarget) -> void:
	taunt(a)
	for o in list:
		if o != a and o.team == a.team and o.brain and o.brain.target == null and o.brain.mode != SnowmenBrain.Mode.DORMANT and o.pos.distance_squared_to(a.pos) < 260.0:
			o.brain.last_seen = t.chest
			o.brain.last_seen_t = now
			o.brain.goal_until = 0.0
			if o.brain.mode == SnowmenBrain.Mode.ROAM:
				o.brain.mode = SnowmenBrain.Mode.HUNT
				o.brain.attack_at = now + randf_range(0.8, 1.8)


func taunt(a: SnowmenAgent) -> void:
	Events.snowman_taunt.emit(a.id, a.head_position())
	if Net.is_online():
		_rx_taunt.rpc(a.id)


# ---- services for brains -----------------------------------------------------------------------------

func sight_clear(a: Vector3, b: Vector3) -> bool:
	_rays += 1
	_ray.from = a
	_ray.to = b
	_ray.collision_mask = Defs.L_WORLD
	return _space.intersect_ray(_ray).is_empty()


func ground_at(x: float, z: float, fallback: float) -> float:
	if Game.world and Game.world.has_method("ground_height"):
		var h: float = Game.world.ground_height(x, z)
		return h if is_finite(h) else fallback
	return fallback


func street_point(near: Vector3, r: float) -> Vector3:
	if Game.world and Game.world.has_method("random_street_point"):
		return Game.world.random_street_point(near, r)
	var a := randf() * TAU
	return near + Vector3(sin(a), 0, cos(a)) * randf_range(3.0, r)


func nav_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if Game.world and Game.world.has_method("nav_path"):
		return Game.world.nav_path(from, to)
	return PackedVector3Array([from, to])


func want_path(b: SnowmenBrain) -> void:
	if not b in _path_q:
		_path_q.append(b)


func crowding(p: Vector3, me: SnowmenAgent) -> float:
	var n := 0.0
	for o in list:
		if o != me and o.pos.distance_squared_to(p) < 9.0:
			n += 1.0
	return n


func balls_near(p: Vector3, r: float) -> Array:
	if Game.balls == null or not Game.balls.has_method("active_near"):
		return []
	if Game.balls.has_method("alive_count"):
		balls_active = true
		if Game.balls.alive_count() == 0:
			return []
	return Game.balls.active_near(p, r)


## One dodge roll per ball and snowman.
func already_judged(id: int, ball: int) -> bool:
	var k := Vector2i(id, ball)
	if _judged.has(k):
		return true
	_judged[k] = true
	return false


func _noise(p: Vector3, r: float) -> void:
	_noise_i = (_noise_i + 1) % 16
	_noise_p[_noise_i] = p
	_noise_r[_noise_i] = r
	_noise_t[_noise_i] = now


func heard(p: Vector3, _team: int, t: float) -> Vector3:
	for i in 16:
		if t - _noise_t[i] < 0.4 and _noise_p[i].distance_squared_to(p) < _noise_r[i] * _noise_r[i]:
			return _noise_p[i]
	return Vector3.INF


func burst_at(p: Vector3, size: float) -> void:
	if Game.balls and Game.balls.has_method("burst"):
		Game.balls.burst(p, Vector3.UP, size)


func ball_radius(type: int) -> float:
	return Defs.BALL_DEFS[type].radius * 1.15


func _player_count() -> int:
	return Game.players.all().size() if Game.players and Game.players.has_method("all") else 1


# ==================================================================================================
# Local effects shared by host and clients
# ==================================================================================================

func _spawn_local(d: Dictionary) -> SnowmenAgent:
	if _by_id.has(d.id):
		_drop(_by_id[d.id])
	var a: SnowmenAgent = null
	for p in _pool:
		if not p.in_use:
			a = p
			break
	if a == null:
		a = SnowmenAgent.new()
		a.slot = _pool.size()
		a.name = "S%d" % a.slot
		_pool.append(a)
		add_child(a)
	a.setup(self, render, d)
	_by_id[a.id] = a
	list.append(a)
	if a.kind == Defs.Snowman.SHIELDBEARER:
		a.shield = _take_shield(a)
	if a.act == Act.EMERGE:
		fx.emerge(a)
	Events.snowman_spawned.emit(a.id, a.kind, a.pos)
	return a


func _take_shield(a: SnowmenAgent) -> SnowmenShield:
	var s: SnowmenShield = null
	for q in _shields:
		if q.agent == null:
			s = q
			break
	if s == null:
		s = SnowmenShield.new()
		s.name = "Shield%d" % _shields.size()
		_shields.append(s)
		add_child(s)
	s.equip(a, a.seed_ % 5 < 2)
	return s


func release_shield(s: SnowmenShield) -> void:
	s.drop()


func _draw_shields() -> void:
	var c := [0, 0]
	for s in _shields:
		if s.agent == null or render.lod_of(s.agent.slot) < 0:
			continue
		var k := 1 if s.door else 0
		if c[k] >= 24:
			continue
		var e: float = clampf(s.agent.act_t / s.agent.act_dur * 2.0 - 1.0, 0.02, 1.0) if s.agent.act == Act.EMERGE else 1.0
		_shield_mm[k].multimesh.set_instance_transform(c[k], s.xf.scaled_local(Vector3(e, e, e)))
		_shield_mm[k].multimesh.set_instance_custom_data(c[k], Color(1, 1, 1, s.agent.slot * 0.13))
		c[k] += 1
	for k in 2:
		_shield_mm[k].multimesh.visible_instance_count = c[k]
		_shield_mm[k].visible = c[k] > 0


func _drop(a: SnowmenAgent) -> void:
	if a.brain:
		free_token(a.brain)
	list.erase(a)
	_by_id.erase(a.id)
	a.retire()


func _clear_local() -> void:
	while not list.is_empty():
		_drop(list[-1])
	_tokens.clear()
	_last_throw.clear()
	_path_q.clear()
	_judged.clear()
	if debris:
		debris.clear()
	if fx:
		fx.clear()


## Host: decide what a reported hit does, then tell everyone.
func _apply_hit(id: int, zone: String, dmg: float, impulse: Vector3, ball: Dictionary) -> void:
	var a: SnowmenAgent = _by_id.get(id)
	if a == null or not a.alive or not is_finite(dmg) or not impulse.is_finite():
		return
	var src := int(ball.get("owner", 0))
	var type := int(ball.get("type", 0))
	if a.brain and a.brain.mode == SnowmenBrain.Mode.DORMANT:
		dmg *= 1.5                                # surprised
	if src == a.id or a.owner_id != 0 and src == a.owner_id or a.team != Defs.Team.NONE and int(ball.get("team", 0)) == a.team:
		dmg = 0.0
	dmg = clampf(dmg, 0.0, 500.0)
	impulse = impulse.limit_length(30.0)
	var rest: Vector3
	if ball.has("rest"):
		rest = ball.rest
	elif ball.has("pos"):
		rest = a.to_rest(ball.pos)
	else:
		var c: Vector3 = a.info.head if zone == "head" else (a.info.base if zone == "base" else a.info.torso)
		rest = c - impulse.rotated(Vector3.UP, -a.yaw).normalized() * a.info.torso_r
	if not rest.is_finite():
		return
	if zone == "arm":
		zone = "arm_r" if rest.x > 0.0 else "arm_l"
	var broken := 0
	if zone == "shield":
		a.shield_hp -= dmg * (2.2 if type == Defs.Ball.GIANT or type == Defs.Ball.EXPLOSIVE else 1.0)
		if a.shield_hp <= 0.0 and a.shield:
			broken |= 8
		dmg = 0.0
		if a.brain:
			a.brain.hurt_by(src)
	else:
		var plate := a.plate_at(rest)
		if plate >= 0 and dmg > 0.0:              # armour takes it
			a.plates[plate] -= dmg * (1.6 if type == Defs.Ball.ICE else 1.0)
			if a.plates[plate] <= 0.0:
				broken |= 16 << plate
			dmg *= 0.12
			zone = "plate"
		var side := 1 if zone == "arm_r" else (-1 if zone == "arm_l" else 0)
		dmg *= SnowmenKinds.ZONE_MULT.get("arm" if side else zone, 1.0)
		if side != 0:
			var k := 0 if side > 0 else 1
			a.arm_dmg[k] += dmg / SnowmenKinds.ZONE_MULT.arm
			if a.arm_dmg[k] >= a.stats.arm * a.max_health * 0.8 and a.has_arm(side):
				broken |= 1 if side > 0 else 2
		elif zone == "head":
			a.head_dmg += dmg
			if a.head_dmg >= a.stats.head * a.max_health and a.has_head() and a.kind != Defs.Snowman.KING:
				broken |= 4
		a.health -= dmg
	var args := [id, zone, dmg, a.health, rest, float(ball.get("radius", 0.05)), impulse, src, broken, type]
	_show_hit(args)
	if Net.is_online():
		_rx_hit.rpc(args)
	if a.health <= 0.0:
		_die(a, src, impulse)
		return
	if a.brain:
		if dmg > 0.0:
			a.brain.hurt_by(src)
		if broken & 4:
			a.headless_until = now + randf_range(4.0, 6.0)
			free_token(a.brain)
			net_act(a, Act.FLAIL, a.headless_until - now + 0.1)
		elif (a.act == Act.SCOOP or a.act == Act.WINDUP) and (not a.has_arm(a.act_hand) or zone == "head" and dmg > a.max_health * 0.25):
			_cancel(a)                            # a good hit interrupts the throw


func _show_hit(h: Array) -> void:
	var a: SnowmenAgent = _by_id.get(h[0])
	if a == null:
		return
	var zone: String = h[1]
	var rest: Vector3 = h[4]
	var imp: Vector3 = h[6]
	a.health = h[3]
	var world := a.pos + a._root_basis() * (rest * a.scale_f)
	var dir := -imp.normalized() if imp.length_squared() > 0.01 else Vector3.UP
	a.kick(imp, rest.y)
	if h[2] > 0.0 and zone != "shield" and zone != "plate" and not zone.begins_with("arm"):
		var rr := clampf(float(h[5]) * 1.7 + 0.035, 0.09, 0.36)
		if int(h[9]) == Defs.Ball.EXPLOSIVE:
			rr = 0.26
		SnowmenPose.add_hit(render, a.slot, a.crater_point(rest, zone), minf(rr / a.scale_f, a.info.torso_r * 0.75))
		if a.cam_d < 30.0:
			debris.spray(world, dir, 3 if rr < 0.2 else 6, rr * 0.30)
	if zone == "plate" and a.cam_d < 40.0:
		debris.ice(world, dir, 2, 0.05)
	var b: int = h[8]
	if b & 1:
		debris.arm(a, 1, imp)
		a.set_group(G.ARM_R, false)
	if b & 2:
		debris.arm(a, -1, imp)
		a.set_group(G.ARM_L, false)
	if b & 4:
		var hr: float = a.info.head_r * a.scale_f
		debris.emit(SnowmenDebris.T.CHUNK, a.head_position(), imp * 0.6 + Vector3(0, 2.0, 0), hr * 0.95, 20.0)
		debris.spray(a.head_position(), dir, 5, hr * 0.35)
		debris._face(a, a.head_position(), imp)
		burst_at(a.head_position(), 0.14)
		a.drop_head()
	if b & 8 and a.shield:
		var s := a.shield
		debris.emit(SnowmenDebris.T.DOOR if s.door else SnowmenDebris.T.LID, s.xf.origin, imp * 0.8 + Vector3(0, 2.2, 0), 1.0, 40.0, Color.WHITE, s.xf.basis.get_rotation_quaternion())
		release_shield(s)
		a.shield = null
		a.shield_hp = 0.0
	for i in 6:
		if b & (16 << i):
			a.set_group(G.PLATE0 + i, false)
			if i < a.plates.size():
				a.plates[i] = 0.0
			debris.ice(world, dir, 9, 0.17)
			burst_at(world, 0.12)
	Events.snowman_hit.emit({id = a.id, kind = a.kind, zone = "arm" if zone.begins_with("arm") else ("torso" if zone == "plate" else zone), amount = h[2], health = maxf(h[3], 0.0), pos = world, source = h[7]})


func _die(a: SnowmenAgent, killer: int, impulse: Vector3) -> void:
	if not a.alive:
		return
	var args := [a.id, killer, impulse, a.pos, a.yaw]
	if Net.is_online():
		_rx_die.rpc(args)
	_show_death(args)


func _show_death(d: Array) -> void:
	var a: SnowmenAgent = _by_id.get(d[0])
	if a == null:
		return
	a.pos = d[3]
	a.yaw = d[4]
	if a.shield:
		debris.emit(SnowmenDebris.T.DOOR if a.shield.door else SnowmenDebris.T.LID, a.shield.xf.origin, (d[2] as Vector3) * 0.4 + Vector3(0, 1.0, 0), 1.0, 40.0, Color.WHITE, a.shield.xf.basis.get_rotation_quaternion())
	debris.collapse(a, d[2])
	var big: float = a.info.torso_r * a.scale_f
	burst_at(a.chest_position(), 0.10 + big * 0.28)
	burst_at(a.pos + Vector3(0, 0.3, 0), 0.10 + big * 0.30)
	var info := {id = a.id, kind = a.kind, pos = a.pos, killer = d[1], team = a.team, owner = a.owner_id}
	_drop(a)
	Events.snowman_died.emit(info)


# ==================================================================================================
# Network
# ==================================================================================================

## Host: change what a snowman is doing, on every machine.
func net_act(a: SnowmenAgent, act: int, dur: float, hand := 0, ball := -1) -> void:
	_do_act(a, act, dur, hand, ball)
	if Net.is_online():
		_rx_act.rpc(a.id, act, dur, a.act_hand, a.ball_type)


func _do_act(a: SnowmenAgent, act: int, dur: float, hand: int, ball: int) -> void:
	a.set_act(act, dur, hand, ball)
	if act == Act.WINDUP:
		Events.snowman_windup.emit(a.id, a.hand_position(a.act_hand))
		if a.kind == Defs.Snowman.SNIPER:
			fx.glint(a, dur)


## id u16, x z i16 (2 cm), y i16 (1 cm), yaw u8, act|alert u8, look id u16 -> 12 bytes each, after an f64 time.
func _send_state() -> void:
	var n := list.size()
	if n == 0:
		return
	var b := PackedByteArray()
	b.resize(9 + n * 12)
	b.encode_double(0, now)
	b[8] = n
	var o := 9
	for a in list:
		b.encode_u16(o, a.id)
		b.encode_s16(o + 2, clampi(roundi(a.pos.x * 50.0), -32768, 32767))
		b.encode_s16(o + 4, clampi(roundi(a.pos.z * 50.0), -32768, 32767))
		b.encode_s16(o + 6, clampi(roundi(a.pos.y * 100.0), -32768, 32767))
		b[o + 8] = roundi(wrapf(a.yaw, 0.0, TAU) / TAU * 256.0) & 255
		b[o + 9] = a.act | (128 if a.brain and a.brain.mode == SnowmenBrain.Mode.FIGHT else 0)
		b.encode_u16(o + 10, a.look_id)
		o += 12
	_rx_state.rpc(b)


@rpc("authority", "unreliable", "call_remote", 3)
func _rx_state(b: PackedByteArray) -> void:
	if b.size() < 9 or b.size() != 9 + b[8] * 12:
		return
	var t := b.decode_double(0)
	var missing := b[8] != list.size()
	for i in b[8]:
		var o := 9 + i * 12
		var a: SnowmenAgent = _by_id.get(b.decode_u16(o))
		if a == null:
			missing = true
			continue
		a.push_snapshot(t, Vector3(b.decode_s16(o + 2) * 0.02, b.decode_s16(o + 6) * 0.01, b.decode_s16(o + 4) * 0.02), b[o + 8] / 256.0 * TAU)
		a.s_alert = b[o + 9] & 128 != 0
		var act := b[o + 9] & 127
		if act == Act.IDLE and a.act != Act.IDLE and a.act_t > a.act_dur + 0.25 or act == Act.DORMANT and a.act != act:
			a.set_act(act, 1.0)
		a.look_id = b.decode_u16(o + 10)
	if missing and now - _asked_full > 2.0:        # reliable traffic may still be on its way; ask only if it stays wrong
		if _asked_full > 0.0 or now > 1.0:
			_ask_full()


func _ask_full() -> void:
	_asked_full = now
	if not Net.is_host():
		_rq_full.rpc_id(1)


@rpc("any_peer", "reliable", "call_remote", 2)
func _rq_full() -> void:
	if not Net.is_host():
		return
	var out := []
	for a in list:
		var o := a.slot * SnowmenRender.STRIDE
		out.append([{id = a.id, kind = a.kind, seed = a.seed_, team = a.team, owner = a.owner_id, pos = a.pos, yaw = a.yaw, hp = a.health, max_hp = a.max_health,
			act = a.act, act_dur = a.act_dur, expires = a.expires}, int(render.pose[o + 7]), int(render.pose[o + 51]) >> 4,
			render.pose.slice(o + 56, o + 88), a.act_t, a.shield != null, a.plates])
	_rx_full.rpc_id(multiplayer.get_remote_sender_id(), out)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_full(all: Array) -> void:
	var keep := {}
	for e: Array in all:
		keep[e[0].id] = true
		var a: SnowmenAgent = _by_id.get(e[0].id)
		if a == null:
			a = _spawn_local(e[0])
		var o := a.slot * SnowmenRender.STRIDE
		var mask: int = e[1]
		render.pose[o + 7] = mask
		render.pose[o + 51] = a.kind | (int(e[2]) << 4)
		var c: PackedFloat32Array = e[3]
		for i in mini(c.size(), 32):
			render.pose[o + 56 + i] = c[i]
		a.act_t = e[4]
		a.health = e[0].hp
		a._arm_r.disabled = mask & (1 << G.ARM_R) == 0
		a._arm_l.disabled = mask & (1 << G.ARM_L) == 0
		a._head_shape.disabled = mask & (1 << G.HEAD) == 0
		if a.shield and not e[5]:
			release_shield(a.shield)
			a.shield = null
		if not a.plates.is_empty():
			a.plates = e[6]
	for a: SnowmenAgent in list.duplicate():
		if not keep.has(a.id):
			_drop(a)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_spawn(d: Dictionary) -> void:
	_spawn_local(d)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_clear() -> void:
	_clear_local()


@rpc("any_peer", "reliable", "call_remote", 2)
func _rx_report(id: int, zone: String, damage: float, impulse: Vector3, ball: Dictionary) -> void:
	if not Net.is_host():
		return
	# a peer may only report balls thrown by its own players
	var src := int(ball.get("owner", 0))
	if "roster" in Net and Net.roster.has(src) and int(Net.roster[src].get("peer", 0)) != multiplayer.get_remote_sender_id():
		return
	_apply_hit(id, zone, minf(damage, 150.0), impulse, ball)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_hit(args: Array) -> void:
	_show_hit(args)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_die(args: Array) -> void:
	_show_death(args)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_act(id: int, act: int, dur: float, hand: int, ball: int) -> void:
	var a: SnowmenAgent = _by_id.get(id)
	if a:
		_do_act(a, act, dur, hand, ball)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_regrow(id: int) -> void:
	var a: SnowmenAgent = _by_id.get(id)
	if a:
		_do_regrow(a)


@rpc("authority", "reliable", "call_remote", 2)
func _rx_taunt(id: int) -> void:
	var a: SnowmenAgent = _by_id.get(id)
	if a:
		Events.snowman_taunt.emit(id, a.head_position())


@rpc("authority", "reliable", "call_remote", 2)
func _rx_wave(args: Array) -> void:
	fx.wave(args)


# ==================================================================================================
# Warm-up and debug drawing
# ==================================================================================================

## Draws every mesh once, tiny and in front of the camera, so pipelines exist before the first encounter.
func _warm_frame() -> void:
	_warm -= 1
	if _cam_p.is_empty():
		return
	render.warm(_warm > 0, _cam_p[0] + _cam_f[0] * 3.0)
	debris.warm(_warm > 0, _cam_p[0] + _cam_f[0] * 3.0)
	fx.warm(_warm > 0, _cam_p[0] + _cam_f[0] * 3.0)


func _set_show_nav(on: bool) -> void:
	_show_nav = on
	if on and _nav_mi == null:
		_nav_mesh = ImmediateMesh.new()
		_nav_mi = MeshInstance3D.new()
		_nav_mi.mesh = _nav_mesh
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		_nav_mi.material_override = m
		_nav_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_nav_mi)
	if _nav_mi:
		_nav_mi.visible = on


func _draw_nav() -> void:
	_nav_mesh.clear_surfaces()
	if list.is_empty():
		return
	_nav_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var up := Vector3(0, 0.25, 0)
	for a in list:
		var b := a.brain
		if b == null:
			continue
		var c: Color = [Color(0.5, 0.5, 0.6), Color(0.3, 0.9, 0.4), Color(1.0, 0.8, 0.2), Color(1.0, 0.25, 0.2)][b.mode]
		_nav_mesh.surface_set_color(c)
		_nav_mesh.surface_add_vertex(a.pos + up)
		_nav_mesh.surface_add_vertex(a.head_position())
		var prev := a.pos + up
		for i in range(b.path_i, b.path.size()):
			_nav_mesh.surface_set_color(c)
			_nav_mesh.surface_add_vertex(prev)
			prev = b.path[i] + up
			_nav_mesh.surface_add_vertex(prev)
		if b.goal != Vector3.INF:
			_nav_mesh.surface_set_color(c)
			_nav_mesh.surface_add_vertex(prev)
			_nav_mesh.surface_add_vertex(b.goal + up)
	_nav_mesh.surface_end()
