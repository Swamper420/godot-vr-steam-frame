extends Node
## First person controller for keyboard+mouse, gamepad and bots. Fills the player's pose the same way
## a VR body does, so shield, balls, avatar and networking do not care who is playing.

const Bind := preload("res://player/binding.gd")
const Arm := preload("res://player/arm_model.gd")
const Kit := preload("res://player/kit.gd")

const EYE_STAND := 1.66
const EYE_CROUCH := 1.02
const CHARGE_TIME := 0.62
const SPEED_MIN := 8.5
const SPEED_MAX := 17.0
const ZERO_RANGE := 15.0       # crosshair is ballistically corrected up to here, beyond it you must loft

var player: Node
var view: Node                 # node the camera lives under (root or SubViewport)
var cam: Camera3D
var arms: Array = []
var ko_rect: ColorRect

var yaw := 0.0
var pitch := 0.0
# intents, filled per frame from devices or by a bot
var i_move := Vector2.ZERO     # x right, y forward
var i_sprint := false
var i_jump := false
var i_crouch := false
var i_throw := false
var i_shield := false
var i_scoop := false
var i_power := false
var bot := {move = Vector2.ZERO, yaw = 0.0, pitch = 0.0, sprint = false, jump = false, crouch = false, throw = false, shield = false, scoop = false}

var _mouse := Vector2.ZERO
var _was_power := false
var _pad_crouch := false
var _pad_crouch_was := false
var _pad_sprint := false
var _eye := EYE_STAND
var _bob := 0.0
var _dip := 0.0                # landing / scoop camera dip
var _was_ground := true
var _kick := Vector3.ZERO      # damage kick, decays
var _fov_add := 0.0
var _charge := -1.0            # <0 idle, 0..1 charging
var _throw_t := 9.0            # time since release
var _scoop_t := -1.0           # 0..1 while scooping
var _scoop_at := Vector3.INF
var _pack_t := -1.0
var _take_t := -1.0            # reaching to the pouch
var _shield_k := 0.0
var _pose := [Transform3D.IDENTITY, Transform3D.IDENTITY]   # smoothed, camera space
var _want := [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _auto_t := 0.0
var _auto_shield := 0.0
var _cam_xf := Transform3D.IDENTITY
var _ko_cam := 0.0
var _arc: MultiMeshInstance3D
var _queued := false           # throw button held while the hand was still empty


func _ready() -> void:
	if player.kind != Defs.Kind.BOT:
		cam = Camera3D.new(); cam.name = "Cam%d" % player.pid; cam.near = 0.045; cam.far = 700.0
		cam.cull_mask = 0xFFFFF
		for i in 5:
			if i != player.slot: cam.set_cull_mask_value(Kit.LAYER_VIEWMODEL + i + 1, false)
		cam.set_cull_mask_value(Kit.LAYER_SELF + player.slot + 1, false)
		view.add_child(cam); cam.make_current()
		for i in 2:
			var a := Arm.create(player.jacket_color(), 1 << (Kit.LAYER_VIEWMODEL + player.slot)); a.name = "Arm%d" % i
			add_child(a); a.top_level = true; arms.append(a)
		Settings.watch("ctl/fov", self, func(v): cam.fov = v)
	player.shield_hand = 0
	for i in 2: _pose[i] = _hand_pose(i); _want[i] = _pose[i]


func _exit_tree() -> void:
	if is_instance_valid(cam): cam.queue_free()


func move_view(v: Node) -> void:
	view = v
	if cam: cam.get_parent().remove_child(cam); v.add_child(cam); cam.make_current()


func camera() -> Camera3D: return cam
func set_tint(c: Color) -> void: for a in arms: a.mesh_node.set_instance_shader_parameter("tint", c)
func hand_visible(_i: int) -> bool: return not player.in_menu
func charge() -> float: return maxf(_charge, 0.0)      # for the HUD


func haptic(_hand: int, strength: float, seconds: float) -> void:
	if player.kind == Defs.Kind.GAMEPAD and Settings.value("ctl/haptics"):
		var s: float = strength * Settings.value("ctl/haptics_strength")
		Input.start_joy_vibration(player.device, s * 0.6, s, maxf(seconds, 0.05))


func on_spawn(xf: Transform3D) -> void:
	yaw = xf.basis.get_euler().y; pitch = 0.0; bot.yaw = yaw; bot.pitch = 0.0
	_charge = -1.0; _scoop_t = -1.0; _pack_t = -1.0; _eye = EYE_STAND; _ko_cam = 0.0


func on_damaged(d: Dictionary, vel: Vector3) -> void:
	player.velocity += Vector3(vel.x, 0, vel.z).normalized() * clampf(vel.length() * 0.09, 0.0, 1.8)
	if Settings.value("access/reduce_motion"): return
	var l: Vector3 = _cam_xf.basis.inverse() * Vector3(d.dir)
	_kick += Vector3(clampf(-l.z, -1, 1) * 0.05, l.x * 0.02, -l.x * 0.07) * (1.6 if d.headshot else 1.0)


func on_blocked(_info: Dictionary) -> void:
	if not Settings.value("access/reduce_motion"): _kick += Vector3(0.012, 0, 0)


func _unhandled_input(e: InputEvent) -> void:
	if player.kind == Defs.Kind.KEYBOARD and e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse += e.relative


# ---------------------------------------------------------------- input
func _read(delta: float) -> void:
	i_move = Vector2.ZERO; i_sprint = false; i_jump = false; i_crouch = false; i_throw = false; i_shield = false; i_scoop = false; i_power = false
	if Game.menu_open or player.in_menu:
		_mouse = Vector2.ZERO; return
	var S := Settings
	if player.kind == Defs.Kind.BOT:
		i_move = bot.move; i_sprint = bot.sprint; i_jump = bot.jump; i_crouch = bot.crouch; i_throw = bot.throw; i_shield = bot.shield; i_scoop = bot.scoop
		yaw = bot.yaw; pitch = bot.pitch
		return
	var pad := -1
	if player.kind == Defs.Kind.GAMEPAD: pad = player.device
	elif player.players.pad_free(0): pad = 0     # a lone keyboard player may simply pick up a controller
	if player.kind == Defs.Kind.KEYBOARD:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or Game.has_arg("autoplay"):
			i_move = Vector2(float(Bind.pressed(S.value("ctl/key_right"))) - float(Bind.pressed(S.value("ctl/key_left"))),
				float(Bind.pressed(S.value("ctl/key_forward"))) - float(Bind.pressed(S.value("ctl/key_back"))))
			i_sprint = Bind.pressed(S.value("ctl/key_sprint")); i_jump = Bind.pressed(S.value("ctl/key_jump")); i_crouch = Bind.pressed(S.value("ctl/key_crouch"))
			i_throw = Bind.pressed(S.value("ctl/key_throw")); i_shield = Bind.pressed(S.value("ctl/key_shield"))
			i_scoop = Bind.pressed(S.value("ctl/key_scoop")); i_power = Bind.pressed(S.value("ctl/key_power"))
		var m: float = 0.0021 * S.value("ctl/mouse_sens")
		yaw -= _mouse.x * m; pitch -= _mouse.y * m * (-1.0 if S.value("ctl/mouse_invert") else 1.0)
		_mouse = Vector2.ZERO
	if pad >= 0 and pad in Input.get_connected_joypads():
		var dz: float = S.value("ctl/deadzone")
		var l := _stick(pad, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, dz); var r := _stick(pad, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, dz)
		i_move += Vector2(l.x, -l.y)
		if Input.is_joy_button_pressed(pad, JOY_BUTTON_LEFT_STICK): _pad_sprint = true
		if l.length() < 0.5: _pad_sprint = false
		i_sprint = i_sprint or _pad_sprint
		var b := Input.is_joy_button_pressed(pad, JOY_BUTTON_B)
		if b and not _pad_crouch_was: _pad_crouch = not _pad_crouch
		_pad_crouch_was = b
		i_jump = i_jump or Input.is_joy_button_pressed(pad, JOY_BUTTON_A); i_crouch = i_crouch or _pad_crouch
		if i_jump: _pad_crouch = false
		i_throw = i_throw or Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) > 0.35
		i_shield = i_shield or Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT) > 0.35
		i_scoop = i_scoop or Input.is_joy_button_pressed(pad, JOY_BUTTON_X); i_power = i_power or Input.is_joy_button_pressed(pad, JOY_BUTTON_Y)
		# response curve: fine aim near the centre, quick turns at the edge, slower across a target
		var c := r * r.length() * (0.55 + 0.45 * r.length_squared())
		var speed: float = 3.6 * S.value("ctl/pad_sens")
		var help := _pad_help(delta, r)
		yaw -= c.x * speed * help.x * delta; pitch -= c.y * speed * 0.72 * help.x * delta * (-1.0 if S.value("ctl/pad_invert") else 1.0)
	pitch = clampf(pitch, -1.45, 1.45); yaw = wrapf(yaw, -PI, PI)


func _stick(pad: int, ax: JoyAxis, ay: JoyAxis, dz: float) -> Vector2:
	var v := Vector2(Input.get_joy_axis(pad, ax), Input.get_joy_axis(pad, ay)); var l := v.length()
	return Vector2.ZERO if l < dz else v / l * clampf((l - dz) / (0.98 - dz), 0.0, 1.0)


## Friction near targets plus a light pull that only acts while you are steering. Returns x = speed factor.
func _pad_help(delta: float, stick: Vector2) -> Vector2:
	var k: float = Settings.value("ctl/pad_aim_assist")
	if k <= 0.0 or not player.alive: return Vector2.ONE
	var eye: Vector3 = _cam_xf.origin; var f := -_cam_xf.basis.z; var best := 0.13; var bt := Vector3.ZERO
	for t in player.players.targets_for(player):
		var to: Vector3 = t.pos - eye; var d := to.length()
		if d < 1.5 or d > 30.0: continue
		var a := f.angle_to(to)
		if a < best: best = a; bt = to
	if bt == Vector3.ZERO: return Vector2.ONE
	if stick.length() > 0.05 or i_move.length() > 0.3:
		var ty := atan2(-bt.x, -bt.z); var tp := atan2(bt.y, Vector2(bt.x, bt.z).length())
		var pull := 1.6 * k * delta * (1.0 - best / 0.13)
		yaw += angle_difference(yaw, ty) * pull; pitch += (tp - pitch) * pull * 0.6
	return Vector2(1.0 - 0.62 * k * (1.0 - best / 0.13), 0)


# ---------------------------------------------------------------- frame
func update(delta: float) -> void:
	_read(delta)
	var p := player
	p.crouching = i_crouch and p.alive
	_eye = lerpf(_eye, EYE_CROUCH if p.crouching else EYE_STAND, 1.0 - exp(-delta * 11.0))
	p.set_body_height(_eye + 0.12)
	var look := Basis.from_euler(Vector3(pitch, yaw, 0))
	var f := Basis(Vector3.UP, yaw)
	var lim: float = Settings.value("match/speed_limit") if p.players == null else p.speed_limit() / (1.35 if p.has_effect(Defs.Power.SPEED_SKATES) else 1.0)
	if i_move.y < 0.3: i_sprint = false
	p.locomote(f * Vector3(i_move.x, 0, -i_move.y).limit_length(1.0), lim / 1.6, i_sprint and _charge < 0.0, i_jump, delta)
	p.body_yaw = yaw
	_actions(delta)
	_camera(delta, look)
	_animate(delta)
	if ko_rect:
		ko_rect.visible = p.ko_blend > 0.01
		if ko_rect.visible: (ko_rect.material as ShaderMaterial).set_shader_parameter("k", p.ko_blend)
	_show_arc()


func _actions(delta: float) -> void:
	var p := player
	if i_power and not _was_power and p.alive and not p.frozen and Game.powerups and Game.powerups.has_method("use_held"): Game.powerups.use_held(p.pid)
	_was_power = i_power
	_throw_t += delta
	if not p.alive or p.in_menu:
		_charge = -1.0; _scoop_t = -1.0; _pack_t = -1.0; _take_t = -1.0; p.shield_up = false; return
	# shield
	_auto_shield -= delta
	if Settings.value("access/auto_shield"):
		var t: Dictionary = p.shield.incoming()
		if t and t.vel.normalized().dot(-_cam_xf.basis.z) < 0.2: _auto_shield = 0.35
	p.shield_up = (i_shield or _auto_shield > 0.0) and not p.shield.broken
	var full: bool = p.held_type[1] >= 0
	# scoop -> pack -> ready
	if _scoop_t >= 0.0:
		var before := _scoop_t
		_scoop_t += delta / (0.30 if p.has_effect(Defs.Power.RAPID_PACK) else 0.52)
		if before < 0.5 and _scoop_t >= 0.5:
			if p.held_type[1] >= 0: p.pouch_store(1)
			p.scoop(1, _scoop_at); haptic(1, 0.5, 0.08)
		if _scoop_t >= 1.0:
			_scoop_t = -1.0
			if p.held_q[1] < 1.0: _pack_t = 0.0
	elif _pack_t >= 0.0:
		_pack_t += delta / (0.45 if Settings.value("throw/packing") == 1 else 0.6)
		p.pack(1, delta * 2.2)
		if _pack_t >= 1.0 or p.held_type[1] < 0:
			_pack_t = -1.0; p.pack(1, 1.0)
	elif _take_t >= 0.0:
		_take_t += delta / 0.24
		if _take_t >= 1.0:
			_take_t = -1.0; p.pouch_take(1)
	elif _charge < 0.0 and not p.frozen:
		var pouch_full: bool = p.pouch_count() >= int(Settings.value("throw/pouch_size"))
		if i_scoop and (not full or not pouch_full): _try_scoop()
		elif not full and (i_throw or _queued):
			_queued = true
			if p.pouch_count() > 0: _take_t = 0.0
			else: _try_scoop()
		elif not full and Settings.value("access/auto_scoop") and _throw_t > 0.7:
			_auto_t += delta
			if _auto_t > 0.25: _auto_t = 0.0; _try_scoop()
		elif not full and _throw_t > 0.35 and p.pouch_count() > 0:
			_take_t = 0.0          # keep a ball ready
	# throw
	if full and not p.frozen and _scoop_t < 0.0 and _take_t < 0.0:
		if i_throw: _charge = minf(1.0, maxf(_charge, 0.0) + delta / CHARGE_TIME)
		elif _charge >= 0.0: _launch()
		elif _queued and _pack_t < 0.0: _charge = 0.0       # tapped while empty: throw as soon as it is ready
	elif not full: _charge = -1.0
	if not i_throw: _queued = false


func _try_scoop() -> void:
	var p := player
	var at: Vector3 = p.global_position + Basis(Vector3.UP, yaw) * Vector3(0.12, 0.05, -0.55)
	var s: Vector3 = p.find_snow(at, 0.45, Settings.value("throw/ground_scoop"))
	if s == Vector3.INF: s = p.find_snow(p.head_xf.origin + -_cam_xf.basis.z * 0.9, 0.3, Settings.value("throw/ground_scoop"))
	if s == Vector3.INF or not p.on_ground: return
	_scoop_at = s; _scoop_t = 0.0


func launch_speed(c: float) -> float: return lerpf(SPEED_MIN, SPEED_MAX, ease(c, 0.7))


## Velocity that makes the ball pass through the crosshair point (within ZERO_RANGE).
func aim_velocity(from: Vector3, speed: float) -> Vector3:
	var eye := Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), player.head_xf.origin); var f := -eye.basis.z
	var dist := ZERO_RANGE
	var q := PhysicsRayQueryParameters3D.create(eye.origin + f * 0.6, eye.origin + f * 60.0, Defs.L_WORLD | Defs.L_DYNAMIC | Defs.L_SNOWMAN | Defs.L_PLAYER)
	q.exclude = [player._hit_body.get_rid(), player._hit_head.get_rid()]
	var r: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(q)
	if r: dist = minf(eye.origin.distance_to(r.position), ZERO_RANGE)
	var to := eye.origin + f * maxf(dist, 2.0)
	var v := Vector3.ZERO
	if Game.balls and Game.balls.has_method("solve_launch"): v = Game.balls.solve_launch(from, to, speed, player.ball_type())
	else: v = player._ballistic(to - from, speed)
	return v if v != Vector3.ZERO else (f + Vector3.UP * 0.35).normalized() * speed


func _launch() -> void:
	var p := player; var c := _charge
	_charge = -1.0; _throw_t = 0.0; _queued = false
	var from: Vector3 = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), p.head_xf.origin) * Vector3(0.17, 0.02, -0.42)
	var sp := launch_speed(c)
	var v := aim_velocity(from, sp)
	var a: Array = p.aim_assist(from, v, (0.25 + 0.75 * Settings.value("ctl/pad_aim_assist")) if p.kind == Defs.Kind.GAMEPAD else 0.45)
	p.throw_ball(1, from, a[0] + p.velocity * 0.35, _cam_xf.basis * Vector3(-14, 2, 0), a[1])
	haptic(1, 0.35 + 0.4 * c, 0.07)


func _show_arc() -> void:
	if cam == null: return
	var on: bool = Settings.value("throw/trajectory") and player.alive and not player.in_menu and player.held_type[1] >= 0 and (_charge >= 0.0 or player.kind != Defs.Kind.GAMEPAD)
	if _arc == null:
		if not on: return
		_arc = load("res://player/arc.gd").new(); _arc.setup(1 << (Kit.LAYER_VIEWMODEL + player.slot)); add_child(_arc)
	if not on: _arc.visible = false; return
	var from: Vector3 = Transform3D(Basis.from_euler(Vector3(pitch, yaw, 0)), player.head_xf.origin) * Vector3(0.17, 0.02, -0.42)
	_arc.show_path(from, aim_velocity(from, launch_speed(maxf(_charge, 0.0))) + player.velocity * 0.35, player.held_type[1], player)


func _camera(delta: float, look: Basis) -> void:
	var p := player
	var calm: bool = Settings.value("access/reduce_motion")
	var sp := Vector2(p.velocity.x, p.velocity.z).length()
	if p.on_ground: _bob += delta * sp * 1.55
	if p.on_ground and not _was_ground: _dip = -0.09
	_was_ground = p.on_ground
	_dip = lerpf(_dip, -0.16 * sin(PI * clampf(_scoop_t, 0, 1)) if _scoop_t >= 0.0 else 0.0, 1.0 - exp(-delta * 9.0))
	_kick = _kick.lerp(Vector3.ZERO, 1.0 - exp(-delta * 9.0))
	var amt := 0.0 if calm else clampf(sp / 5.0, 0.0, 1.0) * float(p.on_ground)
	var off := Vector3(cos(_bob) * 0.012, absf(sin(_bob)) * 0.028, 0) * amt + Vector3(0, 0.0 if calm else _dip, 0)
	var origin: Vector3 = p.global_position + Vector3(0, _eye, 0) + Basis(Vector3.UP, yaw) * (Vector3(0, 0, -0.07) + off)
	p.head_xf = Transform3D(look, p.global_position + Vector3(0, _eye + (0.0 if calm else _dip), 0) + Basis(Vector3.UP, yaw) * Vector3(0, 0, -0.07))
	_cam_xf = Transform3D(look * Basis.from_euler(_kick), origin)
	if cam == null: return
	_ko_cam = move_toward(_ko_cam, 0.0 if p.alive else 1.0, delta * 1.1)
	var x := _cam_xf
	if _ko_cam > 0.0:   # drift out over the shoulder and look down at yourself in the snow
		var k := smoothstep(0.0, 1.0, _ko_cam)
		var chest: Vector3 = p.global_position + Vector3(0, 0.45, 0)
		var back := chest + Basis(Vector3.UP, yaw + 0.35) * Vector3(0, 1.5, 2.5)
		var q := PhysicsRayQueryParameters3D.create(chest + Vector3.UP * 0.6, back, Defs.L_WORLD)
		var r: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
		if r: back = r.position.lerp(chest + Vector3.UP * 0.6, 0.12)
		var tgt := Transform3D(Basis.IDENTITY, back).looking_at(chest, Vector3.UP)
		x = Transform3D(x.basis.slerp(tgt.basis, k), x.origin.lerp(back, k))
	cam.set_cull_mask_value(Kit.LAYER_SELF + p.slot + 1, _ko_cam > 0.12)
	for a in arms: a.visible = _ko_cam < 0.05 and not p.in_menu and p.alive
	_fov_add = lerpf(_fov_add, 5.0 if p.sprinting and not calm else 0.0, 1.0 - exp(-delta * 6.0))
	cam.fov = float(Settings.value("ctl/fov")) + _fov_add
	cam.global_transform = x


# ---------------------------------------------------------------- arms (camera space, metres / degrees)
static func _x(px: float, py: float, pz: float, pi_: float, ya: float, ro: float) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(pi_), deg_to_rad(ya), deg_to_rad(ro))), Vector3(px, py, pz))


static var P := {
	r_idle = _x(0.235, -0.335, -0.36, 14, 14, -14), r_hold = _x(0.225, -0.275, -0.37, 26, 16, -48),
	r_charge = _x(0.315, 0.035, -0.20, 74, 6, -24), r_release = _x(0.13, 0.00, -0.60, 8, 6, 4), r_follow = _x(-0.10, -0.38, -0.50, -52, 30, 22),
	r_scoop = _x(0.10, -0.66, -0.46, -48, 16, -84), r_pack = _x(0.080, -0.235, -0.355, 24, 26, -34), r_pouch = _x(0.30, -0.62, -0.10, -62, 6, -10),
	r_run = _x(0.25, -0.36, -0.30, 32, 10, -10),
	l_idle = _x(-0.31, -0.43, -0.30, 6, -58, 6), l_up = _x(0.090, -0.225, -0.44, 4, -86, 3), l_pack = _x(-0.075, -0.235, -0.36, 24, -26, 34), l_run = _x(-0.33, -0.44, -0.26, 14, -40, 10),
}


func _hand_pose(i: int) -> Transform3D:
	var p := player
	if i == 0:
		if p.shield_up: return P.l_up
		if _pack_t >= 0.0: return P.l_pack
		return P.l_run if p.sprinting else P.l_idle
	if _charge >= 0.0: return (P.r_hold as Transform3D).interpolate_with(P.r_charge, smoothstep(0.0, 0.45, _charge))
	if _throw_t < 0.09: return P.r_release
	if _throw_t < 0.30: return P.r_follow
	if _scoop_t >= 0.0: return P.r_scoop if _scoop_t < 0.55 else P.r_hold
	if _pack_t >= 0.0: return P.r_pack
	if _take_t >= 0.0: return P.r_pouch if _take_t < 0.6 else P.r_hold
	if p.sprinting: return P.r_run
	return P.r_hold if p.held_type[1] >= 0 else P.r_idle


func _animate(delta: float) -> void:
	var p := player
	var calm: bool = Settings.value("access/reduce_motion")
	var t := Time.get_ticks_msec() * 0.001
	for i in 2:
		var w := _hand_pose(i); var s := -1.0 if i == 0 else 1.0
		var rate := 13.0
		if i == 1:
			if _throw_t < 0.09: rate = 60.0
			elif _throw_t < 0.30: rate = 20.0
			elif _charge >= 0.0: rate = 15.0
			elif _scoop_t >= 0.0: rate = 17.0
		elif p.shield_up: rate = 20.0
		_pose[i] = (_pose[i] as Transform3D).interpolate_with(w, 1.0 - exp(-delta * rate))
		var x: Transform3D = _pose[i]
		if not calm:
			var b := clampf(p.velocity.length() / 5.0, 0.0, 1.0)
			x.origin += Vector3(cos(_bob + (PI if i == 0 else 0.0)) * 0.014 * b, sin(_bob * 2.0) * 0.012 * b + sin(t * 1.6 + i) * 0.003, sin(_bob + (PI if i == 0 else 0.0)) * (0.05 if p.sprinting else 0.012) * b)
			if _charge > 0.7 and i == 1: x.origin += Vector3(sin(t * 47.0), cos(t * 53.0), 0) * 0.0012 * _charge
		if _pack_t >= 0.0 and i == 1 or _pack_t >= 0.0 and not p.shield_up:   # rub the ball between the palms
			x = x.rotated_local(Vector3.FORWARD, sin(t * 17.0) * 0.30 * s); x.origin.x -= s * 0.010 * absf(sin(t * 17.0))
		p.hand_xf[i] = _cam_xf * x
		var full: bool = p.held_type[i] >= 0
		var c: PackedFloat32Array = p.curls[i]
		var k := 0.22
		if i == 0: k = 0.95 if p.shield.active() else 0.3
		elif _throw_t < 0.25: k = 0.05
		for q in 5: c[q] = k
		if arms.size() > i and arms[i].visible:
			var sh := _cam_xf * Vector3(0.20 * s, -0.25, 0.10)
			arms[i].solve(sh, p.hand_xf[i], _cam_xf.basis * Vector3(0.7 * s, -1.0, 0.1))


# ---------------------------------------------------------------- bot API
## Bots write rig.bot directly; this is the convenient way to lob a ball at something.
func bot_throw_at(target: Vector3, speed := 13.0) -> bool:
	var p := player
	if p.held_type[1] < 0 or p.frozen or not p.alive: return false
	var from: Vector3 = p.head_xf * Vector3(0.17, 0.02, -0.42)
	var v := Vector3.ZERO
	if Game.balls and Game.balls.has_method("solve_launch"): v = Game.balls.solve_launch(from, target, speed, p.ball_type())
	else: v = p._ballistic(target - from, speed)
	if v == Vector3.ZERO: return false
	_charge = -1.0; _throw_t = 0.0
	p.throw_ball(1, from, v)
	return true
