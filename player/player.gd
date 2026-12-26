extends CharacterBody3D
## One player of any kind, local or remote. Holds the truth (health, effects, balls in hand, pouch)
## and the world-space pose (head, two hands, feet) that a rig or the network writes every frame.
## Rigs: vr_rig.gd / flat_rig.gd (keyboard, gamepad, bot). Looks: avatar.gd, hand_model.gd, shield.gd.

const Kit := preload("res://player/kit.gd")
const Hand := preload("res://player/hand_model.gd")
const Avatar := preload("res://player/avatar.gd")
const Shield := preload("res://player/shield.gd")
const Pouch := preload("res://player/pouch.gd")
const Codec := preload("res://player/pose_codec.gd")

const RADIUS := 0.24
const STEP := 0.38
const JUMP := 4.2
const HEADSHOT := 1.5
const SPAWN_GRACE := 1.2
const TEAM_PALETTES := [   # access/colorblind -> [red side, blue side]
	[Color(0.80, 0.085, 0.065), Color(0.06, 0.22, 0.75)], [Color(0.95, 0.36, 0.03), Color(0.05, 0.25, 0.80)],
	[Color(0.95, 0.72, 0.04), Color(0.34, 0.09, 0.60)], [Color(0.90, 0.90, 0.92), Color(0.03, 0.03, 0.035)]]

signal died(killer: int)
signal respawned

# --- contract
var pid := 0
var team := 0
var kind := Defs.Kind.KEYBOARD
var is_local := false
var display_name := "Player"
var color := Color(0.16, 0.55, 0.85)
var health := Defs.MAX_HEALTH
var alive := true
# --- pose, world space. head: -Z is where the eyes look, origin between the eyes
var head_xf := Transform3D(Basis.IDENTITY, Vector3(0, 1.66, 0))
var hand_xf: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var curls := [PackedFloat32Array([0.15, 0.15, 0.15, 0.15, 0.15]), PackedFloat32Array([0.15, 0.15, 0.15, 0.15, 0.15])]
var ball_pose := [0.0, 0.0]
var body_yaw := 0.0
var crouching := false
var sprinting := false
var frozen := false
var on_ground := true
var in_menu := false
var ko_blend := 0.0
# --- snow in the hands: type -1 = empty
var held_type := [-1, -1]
var held_q := [0.0, 0.0]
var held_grow := [0.0, 0.0]
var shield_hand := 0
var shield_up := false             # raised (flat) / between hand and enemy (VR, informational)
var shield_velocity := Vector3.ZERO

var slot := -1                     # local slot index, -1 = remote
var device := 0
var hat := 1
var rig: Node = null
var players: Node = null
var hands: Array = []
var shield: Node3D
var avatar: Node3D
var pouch: Node3D
var hud_anchor_wrist: Node3D
var hud_anchor_head: Node3D

var _ball_nodes: Array[MeshInstance3D] = []
var _ball_block: Array[AnimatableBody3D] = []
var _hit_body: AnimatableBody3D
var _hit_head: AnimatableBody3D
var _body_shape := CapsuleShape3D.new()
var _move_shape := CapsuleShape3D.new()
var _hit_debug: Array[MeshInstance3D] = []
var _fx := {}                      # Defs.Power -> seconds left
var _slush := 0.0
var _special := -1                 # special ammo from powerups
var _special_n := 0
var _stock: Array = []             # pouch: [type, quality] per ball
var _grace := 0.0
var _respawn_in := -1.0
var _snow_t := 0.0
var _on_snow := true
var _safe := Vector3.ZERO
var _last_spawn := {xf = Transform3D.IDENTITY, t = -10.0}
# remote interpolation
var _snaps: Array = []             # [t, dict] oldest first
var _lag := 0.0


func setup(info: Dictionary, local: bool, p_slot: int) -> void:
	pid = info.pid; is_local = local; slot = p_slot; kind = info.get("kind", Defs.Kind.KEYBOARD); device = info.get("device", 0)
	name = "P%d" % pid
	collision_layer = 0
	collision_mask = Defs.L_WORLD | Defs.L_DYNAMIC
	floor_max_angle = deg_to_rad(50); floor_snap_length = 0.25; floor_block_on_wall = false
	up_direction = Vector3.UP
	_move_shape.radius = RADIUS; _move_shape.height = 1.7
	var cs := CollisionShape3D.new(); cs.shape = _move_shape; cs.position.y = 0.85; cs.name = "Move"; add_child(cs)
	var self_layer := 1 << (Kit.LAYER_SELF + slot) if local and slot >= 0 and kind != Defs.Kind.BOT else 1
	avatar = Avatar.new(); avatar.name = "Avatar"; avatar.player = self; avatar.layers = self_layer; add_child(avatar); avatar.top_level = true
	for i in 2:
		var h := Hand.create(i, color)
		h.name = "Hand%d" % i; add_child(h); h.top_level = true; hands.append(h)
		var b := MeshInstance3D.new(); b.mesh = Kit.mesh("ball"); b.material_override = Kit.ball_mat(); b.visible = false; b.name = "Snow%d" % i
		add_child(b); b.top_level = true; _ball_nodes.append(b)
		_ball_block.append(_make_block(i))
	shield = Shield.new(); shield.name = "Shield"; shield.player = self; add_child(shield); shield.top_level = true
	pouch = Pouch.new(); pouch.name = "Pouch"; pouch.player = self; add_child(pouch); pouch.top_level = true
	_body_shape.radius = 0.215; _body_shape.height = 1.4
	_hit_body = _hitbox("body", _body_shape)
	var sph := SphereShape3D.new(); sph.radius = 0.145; _hit_head = _hitbox("head", sph)
	hud_anchor_wrist = Node3D.new(); hud_anchor_wrist.name = "WristAnchor"; add_child(hud_anchor_wrist); hud_anchor_wrist.top_level = true
	hud_anchor_head = Node3D.new(); hud_anchor_head.name = "HeadAnchor"; add_child(hud_anchor_head); hud_anchor_head.top_level = true
	refresh(info)
	if Game.atmosphere and Game.atmosphere.has_method("register_warmup"):
		Game.atmosphere.register_warmup(Kit.ball_mat())
	Settings.watch("adv/show_hitboxes", self, _show_hitboxes)
	Settings.watch("access/colorblind", self, func(_v): _recolor())
	Settings.watch("access/outline", self, func(_v): _recolor())


func _hitbox(zone: String, shape: Shape3D) -> AnimatableBody3D:
	var b := AnimatableBody3D.new(); b.sync_to_physics = false; b.name = "Hit_" + zone
	b.collision_layer = Defs.L_PLAYER; b.collision_mask = 0
	b.set_meta("zone", zone); b.set_meta("hit_owner", self); b.set_meta("pid", pid)
	var c := CollisionShape3D.new(); c.shape = shape; b.add_child(c)
	add_child(b); b.top_level = true
	return b


## A packed snowball held up in front of you stops an incoming one (both burst).
func _make_block(i: int) -> AnimatableBody3D:
	var b := AnimatableBody3D.new(); b.sync_to_physics = false; b.name = "HeldBlock%d" % i; b.collision_layer = 0; b.collision_mask = 0
	b.set_script(load("res://player/held_block.gd")); b.player = self; b.hand = i
	var c := CollisionShape3D.new(); var s := SphereShape3D.new(); s.radius = 0.085; c.shape = s; b.add_child(c)
	b.set_meta("zone", "ball"); add_child(b); b.top_level = true
	return b


## Roster data changed (name, colour, hat, team ...)
func refresh(info: Dictionary) -> void:
	display_name = info.get("name", display_name); team = info.get("team", 0); hat = info.get("hat", hat)
	color = info.get("color", color); device = info.get("device", device)
	_recolor()
	avatar.set_hat(hat)


func jacket_color() -> Color:
	if team == Defs.Team.RED or team == Defs.Team.BLUE:
		return TEAM_PALETTES[Settings.value("access/colorblind")][team - 1]
	return color


func _recolor() -> void:
	var c := jacket_color()
	for h in hands: h.set_tint(c)
	var rim := Color(0, 0, 0, 0)
	if Settings.value("access/outline") and not is_local and players:
		var me: Node = players.first_local()
		if me == null or me.team == 0 or me.team != team: rim = Color(1.0, 0.45, 0.2, 1.0)
	avatar.set_tint(c, rim)
	if rig and rig.has_method("set_tint"): rig.set_tint(c)


# ---------------------------------------------------------------- contract getters
func head_position() -> Vector3: return head_xf * Vector3(0, 0.0, 0.07)
func chest_position() -> Vector3: return global_position.lerp(head_xf.origin, 0.74)
func feet_position() -> Vector3: return global_position
func look_dir() -> Vector3: return -head_xf.basis.z
func hand_transform(i: int) -> Transform3D: return hand_xf[i]
func effects() -> Dictionary: return _fx.duplicate()
func has_effect(power: int) -> bool: return _fx.has(power)
func ball_type() -> int: return _special if _special_n > 0 else Defs.Ball.NORMAL
func special_count() -> int: return _special_n
func pouch_count() -> int: return _stock.size()
func shield_health() -> float: return shield.health
func camera() -> Camera3D: return rig.camera() if rig and rig.has_method("camera") else null
func is_vr() -> bool: return kind == Defs.Kind.VR


func haptic(hand: int, strength: float, seconds: float) -> void:
	if rig and rig.has_method("haptic"): rig.haptic(hand, strength, seconds)


func set_frozen(v: bool) -> void:
	frozen = v


# ---------------------------------------------------------------- health
func can_be_hurt_by(attacker: int, attacker_team: int) -> bool:
	if Game.state != Game.State.PLAYING and Game.match_ctl and Game.match_ctl.has_method("host_start"):
		return false
	if Game.match_ctl and Game.match_ctl.has_method("can_hurt"):
		return Game.match_ctl.can_hurt(attacker, attacker_team, pid)
	return attacker != pid and (team == 0 or attacker_team != team)


func on_ball_hit(hit: Dictionary) -> String:
	var b: Dictionary = hit.ball
	if b.owner == pid or not alive:
		return "pass"
	if not is_local:
		return "stop"
	if not can_be_hurt_by(b.owner, b.team):
		return "stop"
	var head: bool = hit.get("zone", "") == "head"
	var dir: Vector3 = hit.vel.normalized() if hit.vel.length_squared() > 0.01 else -look_dir()
	if b.type == Defs.Ball.SLUSH: _slush = 2.5
	apply_damage(b.damage * (HEADSHOT if head else 1.0), b.owner, {pos = hit.pos, dir = dir, headshot = head, vel = hit.vel, type = b.type})
	return "stop"


func apply_damage(amount: float, source_id: int = 0, info: Dictionary = {}) -> void:
	if not is_local or not alive or amount <= 0.0 or _grace > 0.0:
		return
	var mult: float = players.rule("player_damage", "match/player_damage")
	health = maxf(0.0, health - amount * mult)
	var d := {pid = pid, amount = amount * mult, source = source_id, pos = info.get("pos", chest_position()),
		dir = info.get("dir", Vector3.ZERO), health = health, headshot = info.get("headshot", false)}
	for i in 2: haptic(i, clampf(0.45 + amount * 0.02, 0.0, 1.0), 0.12)
	if rig and rig.has_method("on_damaged"): rig.on_damaged(d, info.get("vel", d.dir * 8.0))
	Events.player_damaged.emit(d)
	players.broadcast("damaged", d)
	if health <= 0.0:
		_knock_out(source_id)


func _knock_out(killer: int) -> void:
	alive = false
	for i in 2: drop(i)
	Events.player_ko.emit(pid, killer); died.emit(killer)
	players.broadcast("ko", {pid = pid, killer = killer})
	# Match brings players back. Without a match module (tests, sandbox stubs) we do it ourselves.
	if not (Game.match_ctl and Game.match_ctl.has_method("host_start")):
		_respawn_in = float(Settings.value("match/respawn"))


func heal(amount: float) -> void:
	if alive: health = minf(Defs.MAX_HEALTH, health + amount)


func add_effect(power: int, duration: float) -> void:
	_fx[power] = maxf(_fx.get(power, 0.0), duration)


func clear_effects() -> void:
	_fx.clear(); _slush = 0.0


func give_balls(type: int, n: int) -> void:
	if _special != type: _special_n = 0
	_special = type; _special_n += n


func spawn_at(xf: Transform3D) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _last_spawn.t < 0.6 and _last_spawn.xf.is_equal_approx(xf) and alive:
		return    # host RPC and local call for the same spawn
	_last_spawn = {xf = xf, t = now}
	global_position = xf.origin + Vector3(0, 0.03, 0)
	_safe = global_position
	velocity = Vector3.ZERO
	body_yaw = xf.basis.get_euler().y
	health = Defs.MAX_HEALTH; alive = true; ko_blend = 0.0; _respawn_in = -1.0; _slush = 0.0
	_grace = SPAWN_GRACE if Game.state == Game.State.PLAYING else 0.0
	for i in 2: held_type[i] = -1
	if is_local and Game.state == Game.State.PLAYING: pouch_fill(maxi(0, 3 - _stock.size()))
	shield.restore()
	avatar.snap()
	if rig: rig.on_spawn(xf)
	respawned.emit(); Events.player_respawned.emit(pid)
	if is_local: players.broadcast("respawned", {pid = pid, xf = xf})


# ---------------------------------------------------------------- snowballs
## Snow within reach of `pos`? Returns the surface point, or Vector3.INF. reach = extra distance allowed.
func find_snow(pos: Vector3, reach: float, ground := true) -> Vector3:
	var w := Game.world
	if w == null or not w.has_method("ground_height") or (w.has_method("is_generated") and not w.is_generated()):
		return Vector3(pos.x, global_position.y, pos.z) if pos.y - global_position.y < 0.20 + reach else Vector3.INF
	var has_is_snow: bool = w.has_method("is_snow")
	for off: Vector2 in [Vector2.ZERO, Vector2(0.28, 0), Vector2(-0.28, 0), Vector2(0, 0.28), Vector2(0, -0.28)]:
		var sx: float = pos.x + off.x
		var sz: float = pos.z + off.y
		var h: float = w.ground_height(sx, sz)
		var p := Vector3(sx, h, sz)
		if pos.y - h < 0.18 + reach and pos.y - h > -0.9 and (ground or h > global_position.y + 0.18):
			if not has_is_snow or w.is_snow(p): return p
	if has_is_snow and w.is_snow(pos): return pos
	# ledges, car roofs, barrels: whatever is snowed over right under the hand
	if w.has_method("surface_at"):
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.18, pos + Vector3.DOWN * (0.20 + reach), Defs.L_WORLD | Defs.L_DYNAMIC)
		var r := get_world_3d().direct_space_state.intersect_ray(q)
		if r and r.normal.y > 0.5 and w.surface_at(r.collider, r.position) == "snow" and (ground or r.position.y > global_position.y + 0.18):
			return r.position
	return Vector3.INF


func scoop(hand: int, pos: Vector3, quality := 0.12) -> void:
	held_type[hand] = _next_type(); held_grow[hand] = 0.0
	held_q[hand] = 1.0 if has_effect(Defs.Power.RAPID_PACK) or Settings.value("throw/packing") == 0 else quality
	Events.snowball_scooped.emit(pid, hand, pos)
	if Game.balls and Game.balls.has_method("burst"): Game.balls.burst(pos, Vector3.UP, 0.055)
	players.broadcast("scooped", {pid = pid, hand = hand, pos = pos})
	if held_q[hand] >= 1.0: _packed(hand)


func _next_type() -> int:
	var used := 0
	for i in 2: if held_type[i] == _special and _special_n > 0: used += 1
	return _special if _special_n - used > 0 else Defs.Ball.NORMAL


## Squeeze: raises density. Emits snowball_packed on every firm squeeze and once when solid.
func pack(hand: int, amount: float, step := false) -> void:
	if held_type[hand] < 0 or held_q[hand] >= 1.0: return
	held_q[hand] = minf(1.0, held_q[hand] + amount)
	if step or held_q[hand] >= 1.0: _packed(hand)


func _packed(hand: int) -> void:
	Events.snowball_packed.emit(pid, hand, held_q[hand])
	players.broadcast("packed", {pid = pid, hand = hand, q = held_q[hand]})


func held_radius(hand: int) -> float:
	return Kit.PACKED_RADIUS * Kit.BALL_TONE[maxi(held_type[hand], 0)][1]


## Launch what is in `hand`. vel is final (power, trim and assist already applied by the rig).
func throw_ball(hand: int, pos: Vector3, vel: Vector3, spin := Vector3.ZERO, target := 0) -> void:
	var t: int = held_type[hand]
	if t < 0: return
	var q: float = held_q[hand]; var def: Dictionary = Defs.BALL_DEFS[t]
	held_type[hand] = -1
	if t == _special and t != Defs.Ball.NORMAL and _special_n > 0: _special_n -= 1
	var p := {owner = pid, team = team, pos = pos, vel = vel * lerpf(0.84, 1.06, q), type = t, radius = def.radius * lerpf(1.22, 1.0, q),
		damage = def.damage * lerpf(0.55, 1.1, q), spin = spin}
	if target != 0: p.target = target
	if Game.balls and Game.balls.has_method("throw_ball"): Game.balls.throw_ball(p)


## Let it fall: a dropped ball is just a very slow throw.
func drop(hand: int) -> void:
	if held_type[hand] < 0: return
	throw_ball(hand, _ball_nodes[hand].global_position, Vector3(0, -0.3, 0) + velocity)


func pouch_store(hand: int) -> bool:
	if held_type[hand] < 0 or _stock.size() >= int(Settings.value("throw/pouch_size")): return false
	_stock.append([held_type[hand], maxf(held_q[hand], 0.45)]); held_type[hand] = -1
	return true


func pouch_take(hand: int) -> bool:
	if _stock.is_empty() or held_type[hand] >= 0: return false
	var b: Array = _stock.pop_back()
	held_type[hand] = b[0] if b[0] == Defs.Ball.NORMAL or _special_n > 0 else Defs.Ball.NORMAL
	held_q[hand] = b[1]; held_grow[hand] = 1.0
	return true


func pouch_fill(n := 99, quality := 1.0) -> void:
	while n > 0 and _stock.size() < int(Settings.value("throw/pouch_size")):
		_stock.append([Defs.Ball.NORMAL, quality]); n -= 1


## Balls bias toward what you were aiming at, but never lock on: only inside a cone, only partly.
## Returns [velocity, target id (for seekers)].
func aim_assist(from: Vector3, vel: Vector3, strength_mul := 1.0) -> Array:
	var level: int = Settings.value("throw/assist")
	var speed := vel.length()
	if speed < 3.0: return [vel, 0]
	var cone: float = deg_to_rad([0.0, 6.0, 10.0, 15.0][level]); var pull: float = [0.0, 0.38, 0.6, 0.82][level] * strength_mul
	var best := Vector3.ZERO; var best_ang := deg_to_rad(22.0); var best_id := 0
	for c in players.targets_for(self):
		var to: Vector3 = c.pos + c.vel * (from.distance_to(c.pos) / speed) - from
		var d := to.length()
		if d < 1.0 or d > 45.0: continue
		var aim := Vector3.ZERO
		if Game.balls and Game.balls.has_method("solve_launch"): aim = Game.balls.solve_launch(from, from + to, speed, ball_type())
		else: aim = _ballistic(to, speed)
		if aim == Vector3.ZERO: continue
		var a := vel.angle_to(aim)
		if a < best_ang: best_ang = a; best = aim; best_id = c.id
	if best_id == 0: return [vel, 0]
	if best_ang < cone and pull > 0.0:
		var k := pull * smoothstep(1.0, 0.45, best_ang / cone)
		vel = vel.normalized().slerp(best.normalized(), k) * speed
	return [vel, best_id]


static func _ballistic(to: Vector3, speed: float) -> Vector3:
	var flat := Vector3(to.x, 0, to.z); var x := flat.length(); var g := Defs.GRAVITY; var v2 := speed * speed
	var disc := v2 * v2 - g * (g * x * x + 2.0 * to.y * v2)
	if disc < 0.0 or x < 0.01: return Vector3.ZERO
	var a := atan2(v2 - sqrt(disc), g * x)
	return (flat / x * cos(a) + Vector3.UP * sin(a)) * speed


# ---------------------------------------------------------------- movement (rigs call this from _process)
func speed_limit() -> float:
	var lim: float = Game.match_ctl.speed_limit() if Game.match_ctl and Game.match_ctl.has_method("speed_limit") else float(Settings.value("match/speed_limit"))
	return lim * (1.35 if has_effect(Defs.Power.SPEED_SKATES) else 1.0)


## wish: horizontal direction * 0..1. base: walk speed in m/s before limits.
func locomote(wish: Vector3, base: float, sprint: bool, jump: bool, delta: float) -> void:
	if frozen or not alive or in_menu:
		wish = Vector3.ZERO; jump = false; sprint = false
	if has_effect(Defs.Power.SLOW_TIME) and Engine.time_scale < 0.99:   # the world slows, you do not
		delta *= clampf(float(Settings.value("access/game_speed")) / Engine.time_scale, 1.0, 3.0)
	sprinting = sprint and wish.length() > 0.5 and not crouching
	var lim := speed_limit()
	var sp := base * (1.6 if sprinting else 1.0) * (1.35 if has_effect(Defs.Power.SPEED_SKATES) else 1.0)
	_snow_t -= delta
	if _snow_t <= 0.0:
		_snow_t = 0.12
		_on_snow = Game.world == null or not Game.world.has_method("is_snow") or Game.world.is_snow(global_position)
	if _on_snow: sp *= 0.94
	if crouching: sp *= 0.55
	if shield_up and kind != Defs.Kind.VR: sp *= 0.8
	if _slush > 0.0: sp *= 0.6
	sp = minf(sp, lim)
	var goal := wish.limit_length(1.0) * sp
	var hv := Vector3(velocity.x, 0, velocity.z)
	var acc := 24.0 if on_ground else 5.0
	if has_effect(Defs.Power.SPEED_SKATES) and on_ground: acc = 8.0
	hv = hv.move_toward(goal, acc * delta)
	velocity.x = hv.x; velocity.z = hv.z
	if not _world_ready():
		velocity.y = 0.0
		if Game.world == null or not Game.world.has_method("is_generated"):   # stubbed world: endless flat floor
			global_position += velocity * delta; global_position.y = move_toward(global_position.y, 0.0, 6.0 * delta)
		on_ground = true; return
	if on_ground and jump:
		velocity.y = JUMP; on_ground = false; floor_snap_length = 0.0
	else:
		velocity.y -= Defs.GRAVITY * 1.2 * delta
		if velocity.y <= 0.0: floor_snap_length = 0.25
	velocity.y = maxf(velocity.y, -25.0)
	_step_up(delta)
	move_and_slide()
	on_ground = is_on_floor()
	if on_ground: velocity.y = 0.0
	# the snow surface is the floor even where collision is only the street below it
	var gh: float = Game.world.ground_height(global_position.x, global_position.z) if Game.world.has_method("ground_height") else -INF
	if global_position.y < gh and global_position.y > gh - 0.6 and velocity.y <= 0.0:
		global_position.y = minf(gh, global_position.y + 4.0 * delta); on_ground = true; velocity.y = 0.0
	if on_ground: _safe = _safe.lerp(global_position, 0.02) if _safe.distance_to(global_position) < 4.0 else global_position
	elif global_position.y < gh - 6.0 or global_position.y < -60.0:
		global_position = _safe + Vector3.UP; velocity = Vector3.ZERO


func _world_ready() -> bool:
	return Game.world != null and Game.world.has_method("is_generated") and Game.world.is_generated()


## Walk up kerbs and stairs: lift, advance, drop, if the way is blocked at foot height only.
func _step_up(delta: float) -> void:
	var m := Vector3(velocity.x, 0, velocity.z) * delta
	if not on_ground or m.length_squared() < 1e-7: return
	var probe := m + m.normalized() * 0.04
	var col := KinematicCollision3D.new()
	if not test_move(global_transform, probe, col) or col.get_normal().y > 0.64: return
	var up := Vector3(0, STEP, 0)
	if test_move(global_transform, up): return
	var t := global_transform.translated(up)
	var fwd := m + m.normalized() * 0.07
	if test_move(t, fwd): return
	t = t.translated(fwd)
	if not test_move(t, -up, col) or col.get_normal().y < 0.64: return
	global_position.y += STEP + col.get_travel().y + 0.004


func set_body_height(h: float) -> void:
	h = clampf(h, 0.8, 1.95)
	if absf(_move_shape.height - h) < 0.03: return
	_move_shape.height = h
	(get_node("Move") as Node3D).position.y = h * 0.5


# ---------------------------------------------------------------- per frame
func _process(delta: float) -> void:
	in_menu = Game.state == Game.State.MENU or Game.state == Game.State.LOBBY
	_grace = maxf(0.0, _grace - delta); _slush = maxf(0.0, _slush - delta)
	for p in _fx.keys():
		_fx[p] -= delta
		if _fx[p] <= 0.0: _fx.erase(p)
	if is_local:
		if _respawn_in >= 0.0:
			_respawn_in -= delta
			if _respawn_in < 0.0: spawn_at(players.pick_spawn(self))
		if rig: rig.update(delta)
	else:
		_interpolate()
	ko_blend = move_toward(ko_blend, 0.0 if alive else 1.0, delta * 1.8)
	_present(delta)


func _present(delta: float) -> void:
	var show_hands := (alive or not is_local) and visible
	for i in 2:
		var h: Node3D = hands[i]
		var full: bool = held_type[i] >= 0
		h.visible = show_hands and (rig == null or not rig.has_method("hand_visible") or rig.hand_visible(i))
		h.global_transform = hand_xf[i] if ko_blend < 0.01 else avatar.ko_hand(i, hand_xf[i], ko_blend)
		h.curls = curls[i]; h.ball_pose = move_toward(h.ball_pose, 1.0 if full else ball_pose[i], delta * 10.0)
		h.animate(delta)
		var b := _ball_nodes[i]
		if full:
			held_grow[i] = minf(1.0, held_grow[i] + delta * 6.0)
			var tone: Array = Kit.BALL_TONE[held_type[i]]
			var r := held_radius(i)
			if not b.visible:
				b.visible = true
				b.set_instance_shader_parameter("tone", tone[0])
			b.set_instance_shader_parameter("pack", held_q[i]); b.set_instance_shader_parameter("grow", held_grow[i])
			b.global_transform = Transform3D(hand_xf[i].basis.orthonormalized().scaled_local(Vector3.ONE * r), hand_xf[i] * h.ball_center(r * 0.9))
		else:
			b.visible = false
		var blk := _ball_block[i]
		var on: bool = full and is_local and float(held_q[i]) > 0.3 and not in_menu
		var blk_layer := Defs.L_SHIELD if on else 0
		if blk.collision_layer != blk_layer: blk.collision_layer = blk_layer
		if on: blk.global_position = b.global_position
	avatar.update_pose(delta)
	pouch.update(delta)
	shield.update(delta)
	var eye := head_xf.origin
	var feet := global_position
	var top := eye - Vector3.UP * 0.16
	var len := maxf(top.distance_to(feet), 0.45)
	if absf(_body_shape.height - len) > 0.03: _body_shape.height = len
	var axis := (top - feet).normalized() if top.distance_to(feet) > 0.2 else Vector3.UP
	var bx := Basis(Quaternion(Vector3.UP, axis))
	_hit_body.global_transform = Transform3D(bx, feet + axis * len * 0.5)
	_hit_head.global_position = head_position() + Vector3(0, 0.02, 0)
	var layer := Defs.L_PLAYER if alive and not in_menu else 0
	if _hit_body.collision_layer != layer:
		_hit_body.collision_layer = layer; _hit_head.collision_layer = layer
	hud_anchor_head.global_transform = head_xf
	var wh: int = (shield_hand if Settings.value("hud/wrist_hand") == 0 else 1 - shield_hand)
	hud_anchor_wrist.global_transform = wrist_transform(wh)
	for i in _hit_debug.size():
		var m := _hit_debug[i]
		if i == 0: m.global_transform = _hit_body.global_transform; (m.mesh as CapsuleMesh).height = _body_shape.height
		elif i == 1: m.global_position = _hit_head.global_position


## Watch face frame on the back of the wrist: +Z out of the wrist (toward the reader), +Y toward the thumb side,
## i.e. text drawn on a quad here reads upright when you lift the forearm across your chest.
func wrist_transform(hand: int) -> Transform3D:
	var s := 1.0 if hand == 1 else -1.0
	var b := Basis(Vector3(0, 0, -s), Vector3(0, 1, 0), Vector3(s, 0, 0))
	return hand_xf[hand] * Transform3D(b, Vector3(0.045 * s, 0.0, 0.078))


func _show_hitboxes(on: bool) -> void:
	for m in _hit_debug: m.queue_free()
	_hit_debug.clear()
	if not on: return
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color = Color(1, 0.3, 0.1, 0.25)
	var cm := CapsuleMesh.new(); cm.radius = _body_shape.radius; cm.height = _body_shape.height
	var sm := SphereMesh.new(); sm.radius = 0.145; sm.height = 0.29
	for mesh in [cm, sm]:
		var m := MeshInstance3D.new(); m.mesh = mesh; m.material_override = mat; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if is_local and slot >= 0: m.layers = 1 << (Kit.LAYER_SELF + slot)
		add_child(m); m.top_level = true; _hit_debug.append(m)


# ---------------------------------------------------------------- network
func snapshot() -> Dictionary:
	var feet := global_position; var inv := Transform3D(Basis.IDENTITY, -feet)
	var f := (Codec.F_ALIVE if alive else 0) | (Codec.F_FLOOR if on_ground else 0) | (Codec.F_CROUCH if crouching else 0) | (Codec.F_SPRINT if sprinting else 0) \
		| (Codec.F_FROZEN if frozen else 0) | (Codec.F_VR if kind == Defs.Kind.VR else 0) | (Codec.F_MENU if in_menu else 0) | (Codec.F_SHIELD_UP if shield_up else 0)
	var c := PackedFloat32Array(); c.append_array(curls[0]); c.append_array(curls[1])
	var fx := 0
	for p in _fx: fx |= 1 << int(p)
	return {flags = f, feet = feet, vel = velocity, yaw = body_yaw, head = inv * head_xf, hands = [inv * hand_xf[0], inv * hand_xf[1]], curls = c,
		held = held_type, packed = held_q, shield = shield.health, shield_style = shield.style, shield_mount = shield.state, shield_tilt = shield.tilt_deg,
		health = health / Defs.MAX_HEALTH, effects = fx, pouch = _stock.size(), serial = shield_hand}


func push_snapshot(bytes: PackedByteArray, t: float) -> void:
	var s := Codec.decode(bytes)
	if s.is_empty() or (not _snaps.is_empty() and t <= _snaps[-1][0]): return   # late or duplicate
	_snaps.append([t, s])
	if _snaps.size() > 16: _snaps.pop_front()
	var lag: float = Net.time() - t      # how old packets are when they arrive; grows fast, shrinks slowly
	_lag = lag if _lag == 0.0 else lerpf(_lag, lag, 0.25 if lag > _lag else 0.01)
	# discrete state applies at once
	if s.health > 0.0 and s.flags & Codec.F_ALIVE and not alive: alive = true
	health = s.health * Defs.MAX_HEALTH
	if not (s.flags & Codec.F_ALIVE): alive = false
	kind = Defs.Kind.VR if s.flags & Codec.F_VR else kind
	crouching = s.flags & Codec.F_CROUCH != 0; sprinting = s.flags & Codec.F_SPRINT != 0; frozen = s.flags & Codec.F_FROZEN != 0
	on_ground = s.flags & Codec.F_FLOOR != 0; shield_up = s.flags & Codec.F_SHIELD_UP != 0
	for i in 2:
		held_type[i] = s.held[i]; held_q[i] = s.packed[i]
	shield_hand = s.serial & 1
	shield.set_remote(s.shield, s.shield_style, s.shield_mount, s.shield_tilt)
	for p in 14:
		if s.effects & (1 << p): _fx[p] = maxf(_fx.get(p, 0.0), 0.5)
		else: _fx.erase(p)
	while _stock.size() > s.pouch: _stock.pop_back()
	while _stock.size() < s.pouch: _stock.append([0, 1.0])


func _interpolate() -> void:
	if _snaps.is_empty(): return
	var want: float = Net.time() - maxf(float(Settings.value("net/interpolation")) * 0.001, 0.0) - clampf(_lag, 0.0, 0.25)
	while _snaps.size() > 2 and _snaps[1][0] <= want: _snaps.pop_front()
	var a: Dictionary = _snaps[0][1]
	if _snaps.size() == 1 or want <= _snaps[0][0]:
		_from_pair(a, a, 0.0, clampf(want - _snaps[0][0], 0.0, 0.12)); return
	var b: Dictionary = _snaps[1][1]; var dt: float = _snaps[1][0] - _snaps[0][0]
	var k: float = (want - _snaps[0][0]) / maxf(dt, 0.001)
	if a.feet.distance_to(b.feet) > 4.0: _from_pair(b, b, 0.0, 0.0)              # teleport / respawn
	elif k <= 1.0: _from_pair(a, b, k, 0.0, dt)
	else: _from_pair(b, b, 0.0, clampf(want - _snaps[1][0], 0.0, 0.12))          # starved: coast briefly


func _from_pair(a: Dictionary, b: Dictionary, k: float, ahead: float, dt := 0.0) -> void:
	var feet: Vector3 = a.feet.lerp(b.feet, k) + a.vel * ahead
	if dt > 0.0:   # hermite: velocities make sparse updates look continuous
		var k2 := k * k; var k3 := k2 * k
		var h: Vector3 = a.feet * (2 * k3 - 3 * k2 + 1) + a.vel * dt * (k3 - 2 * k2 + k) + b.feet * (3 * k2 - 2 * k3) + b.vel * dt * (k3 - k2)
		if h.distance_to(feet) < 0.4: feet = h
	global_position = feet
	velocity = a.vel.lerp(b.vel, k); body_yaw = lerp_angle(a.yaw, b.yaw, k)
	var o := Transform3D(Basis.IDENTITY, feet)
	head_xf = o * (a.head as Transform3D).interpolate_with(b.head, k)
	for i in 2:
		hand_xf[i] = o * (a.hands[i] as Transform3D).interpolate_with(b.hands[i], k)
		for f in 5: curls[i][f] = lerpf(a.curls[i * 5 + f], b.curls[i * 5 + f], k)
