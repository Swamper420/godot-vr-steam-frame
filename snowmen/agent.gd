class_name SnowmenAgent
extends AnimatableBody3D
## One snowman on one machine: kinematics, spring animation, hit zones, damage state. The host drives it
## through SnowmenBrain, clients through snapshots. No per-frame allocations.

const S := SnowmenRender.STRIDE
const G := SnowmenRender.G
enum Act { IDLE, SCOOP, WINDUP, THROW, FLAIL, SLAM, ROAR, EMERGE, DORMANT, GUARD }

var mgr: Node                 # Snowmen
var r: SnowmenRender
var in_use := false
var id := 0
var kind := 0
var team := 0
var owner_id := 0
var health := 0.0
var max_health := 1.0
var alive := false
var velocity := Vector3.ZERO
var stats: Dictionary
var slot := 0
var scale_f := 1.0
var seed_ := 0
var info: Dictionary          # rest-pose geometry from SnowmenRender.info[kind]
var brain: SnowmenBrain       # host only
var expires := INF            # Net time; allies melt then

# motion
var pos := Vector3.ZERO
var yaw := 0.0
var speed_goal := Vector3.ZERO    # host: wanted planar velocity
var face := 0.0                   # host: wanted yaw
var ground_y := 0.0
var _ground_t := 0.0
var _lurch := 0.0
var _vel_prev := Vector3.ZERO
var dash := Vector3.ZERO
# action
var act: int = Act.IDLE
var act_t := 0.0
var act_dur := 1.0
var act_hand := 1                 # 1 right, -1 left
var ball_type := 0
var look := Vector3.ZERO          # world point the head tracks
var look_w := 0.0
var alert := 0.0                  # 0 calm .. 1 fighting (embers)
var headless_until := 0.0
var regrow := 1.0
var shield_hp := 0.0
var plates := PackedFloat32Array()
var arm_dmg := [0.0, 0.0]         # right, left
var head_dmg := 0.0
# springs: torso x z, head pitch roll, squash
var _tx := 0.0; var _tz := 0.0; var _tvx := 0.0; var _tvz := 0.0
var _hp := 0.0; var _hr := 0.0; var _hvp := 0.0; var _hvr := 0.0
var _sq := 1.0; var _sqv := 0.0
var _lp := 0.0; var _lr := 0.0
var _hy := 0.0; var _hpitch := 0.0
var _twist := 0.0; var _bend := 0.0
var _ar := Vector3.RIGHT; var _af := Vector3.RIGHT; var _al := Vector3.LEFT; var _alf := Vector3.LEFT
var _rest: Dictionary
var _ph := 0.0
var _stamp := Vector3.INF
var _acc := 0.0                   # accumulated dt for reduced animation rate
var cam_d := 0.0
var _occl := 0
var _occl_i := 0
# client snapshots
var s0_t := -1.0; var s1_t := -1.0
var s0_p := Vector3.ZERO; var s1_p := Vector3.ZERO
var s0_y := 0.0; var s1_y := 0.0
var s2_t := -1.0; var s2_p := Vector3.ZERO; var s2_y := 0.0     # oldest of three
var look_id := 0
var s_alert := false
var slammed := false
var slam_reach := 6.0
var shield: SnowmenShield

var _shapes: Array[CollisionShape3D] = []
var _arm_r: CollisionShape3D
var _arm_l: CollisionShape3D
var _head_shape: CollisionShape3D


func _init() -> void:
	sync_to_physics = false
	collision_layer = 0
	collision_mask = 0
	set_meta("surface", "snowman")
	# order matters: Balls measures explosions from the first shape
	for i in 5:
		var c := CollisionShape3D.new()
		c.shape = SphereShape3D.new()
		c.disabled = true
		_shapes.append(c)
		add_child(c)
	_head_shape = CollisionShape3D.new()
	_head_shape.shape = SphereShape3D.new()
	_arm_r = CollisionShape3D.new()
	_arm_l = CollisionShape3D.new()
	_arm_r.shape = CapsuleShape3D.new()
	_arm_l.shape = CapsuleShape3D.new()
	for c: CollisionShape3D in [_head_shape, _arm_r, _arm_l]:
		c.disabled = true
		add_child(c)


## d: {id, kind, seed, team, owner, pos, yaw, hp, max_hp, act}
func setup(manager: Node, render: SnowmenRender, d: Dictionary) -> void:
	mgr = manager
	r = render
	in_use = true
	alive = true
	id = d.id; kind = d.kind; team = d.team; owner_id = d.owner; seed_ = d.seed
	max_health = d.max_hp; health = d.hp
	expires = d.get("expires", INF)
	stats = SnowmenKinds.TABLE[kind]
	info = r.info[kind]
	pos = d.pos; yaw = d.yaw; face = yaw
	ground_y = pos.y
	_rest = SnowmenPose.dress(r, slot, kind, seed_)
	scale_f = _rest.scale
	_ar = _rest.rest_r[0]; _af = _rest.rest_r[1]; _al = _rest.rest_l[0]; _alf = _rest.rest_l[1]
	velocity = Vector3.ZERO; speed_goal = Vector3.ZERO; _vel_prev = Vector3.ZERO; dash = Vector3.ZERO
	_tx = 0; _tz = 0; _tvx = 0; _tvz = 0; _hp = 0; _hr = 0; _hvp = 0; _hvr = 0; _sq = 1; _sqv = 0
	_lp = 0; _lr = 0; _hy = 0; _hpitch = 0; _twist = 0; _bend = 0; look_w = 0; look_id = 0; alert = 0
	regrow = 1.0; headless_until = 0.0; head_dmg = 0.0; arm_dmg[0] = 0.0; arm_dmg[1] = 0.0
	_ph = fmod(seed_ * 0.618, 1.0) * TAU
	_stamp = Vector3.INF
	s0_t = -1.0; s1_t = -1.0; s2_t = -1.0
	s_alert = false; slammed = false
	_ground_t = 0.0; _acc = 0.0; _occl = 0
	plates.resize(6 if kind == Defs.Snowman.KING else 0)
	plates.fill(SnowmenKinds.PLATE_HP)
	shield_hp = SnowmenKinds.SHIELD_HP if kind == Defs.Snowman.SHIELDBEARER else 0.0
	_place_shapes()
	collision_layer = Defs.L_SNOWMAN
	set_act(d.get("act", Act.EMERGE), d.get("act_dur", 1.6))
	_write(0.0)
	_sync_body()


func retire() -> void:
	in_use = false
	alive = false
	collision_layer = 0
	for c in get_children():
		if c is CollisionShape3D:
			c.disabled = true
	r.free_slot(slot)
	if shield:
		mgr.release_shield(shield)
		shield = null
	brain = null
	id = 0


func _place_shapes() -> void:
	var o := slot * S
	var p := r.pose
	var secs: Array = info.secs
	var n := secs.size()
	var used := 0
	# torso first, then the rest, head separately
	for q in n - 1:
		var i := n - 2 - q
		var c := _shapes[used]
		var sx := p[o + 12] if i == 0 else p[o + 14]
		(c.shape as SphereShape3D).radius = float(secs[i][1]) * sx * scale_f * (0.97 if i else 0.94)
		c.position = _sec_center(i) * scale_f
		c.disabled = false
		used += 1
	for i in range(used, 5):
		_shapes[i].disabled = true
	(_head_shape.shape as SphereShape3D).radius = info.head_r * p[o + 16] * scale_f
	_head_shape.position = _sec_center(n - 1) * scale_f
	_head_shape.disabled = false
	_place_arms()
	_arm_r.disabled = false
	_arm_l.disabled = false


func _place_arms() -> void:
	for side: int in [1, -1]:
		var c := _arm_r if side > 0 else _arm_l
		var u := _ar if side > 0 else _al
		var f := _af if side > 0 else _alf
		var l: float = info.arm_r if side > 0 else info.arm_l
		var a := shoulder(side)
		var b := a + (u * 0.48 + f * 0.5) * l
		var d := b - a
		var cap := c.shape as CapsuleShape3D
		cap.radius = maxf(0.045, l * 0.05) * scale_f
		cap.height = maxf(d.length() * scale_f, cap.radius * 2.1)
		var y := d.normalized()
		var x := y.cross(Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
		c.transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5 * scale_f)


## Rest-pose section centre with this individual's proportions (unscaled metres, root space).
func _sec_center(i: int) -> Vector3:
	var o := slot * S
	var p := r.pose
	var s: Array = info.secs[i]
	var c := Vector3(s[3], s[0], s[4])
	var w: Vector3 = info.waist
	if i == 0:
		return c * Vector3(p[o + 12], p[o + 13], p[o + 12])
	var w1 := w * Vector3(p[o + 12], p[o + 13], p[o + 12])
	if i < info.secs.size() - 1:
		return w1 + (c - w) * Vector3(p[o + 14], p[o + 15], p[o + 14])
	var k: Vector3 = info.neck
	return w1 + (k - w) * Vector3(p[o + 14], p[o + 15], p[o + 14]) + (c - k) * Vector3(p[o + 16], p[o + 17], p[o + 16])


func shoulder(side: int) -> Vector3:
	var o := slot * S
	var p := r.pose
	var w: Vector3 = info.waist
	var s: Vector3 = info.shoulder
	return w * Vector3(p[o + 12], p[o + 13], p[o + 12]) + (Vector3(s.x * side, s.y, s.z) - w) * Vector3(p[o + 14], p[o + 15], p[o + 14])


# ---- queries (duck-typed like a player) -------------------------------------------------------

func head_position() -> Vector3:
	return pos + _root_basis() * (_sec_center(info.secs.size() - 1) * scale_f)

func chest_position() -> Vector3:
	return pos + Vector3(0, info.torso.y * scale_f, 0)

func feet_position() -> Vector3:
	return pos

func look_dir() -> Vector3:
	return -_root_basis().z

func _root_basis() -> Basis:
	return Basis.from_euler(Vector3(_lp, yaw, _lr))

func radius() -> float:
	return info.base_r * scale_f

func has_arm(side: int) -> bool:
	return SnowmenPose.has_part(r, slot, G.ARM_R if side > 0 else G.ARM_L)

func has_head() -> bool:
	return SnowmenPose.has_part(r, slot, G.HEAD)

func hand_position(side: int) -> Vector3:
	var l: float = info.arm_r if side > 0 else info.arm_l
	var u := _ar if side > 0 else _al
	var f := _af if side > 0 else _alf
	var p := shoulder(side) + (u * 0.48 + f * 0.54) * l
	var w: Vector3 = info.waist
	p = w + Basis(Vector3.UP, _twist) * Basis(Vector3.RIGHT, _bend) * (p - w)
	return pos + _root_basis() * ((p + Vector3(_tx, 0, _tz)) * scale_f)


# ---- actions ------------------------------------------------------------------------------------

func set_act(a: int, dur: float, hand := 0, ball := -1) -> void:
	act = a
	act_t = 0.0
	act_dur = maxf(dur, 0.05)
	if hand != 0:
		act_hand = hand
	if ball >= 0:
		ball_type = ball


func kick(world_impulse: Vector3, h: float) -> void:
	var l := world_impulse.rotated(Vector3.UP, -yaw)
	var m := 1.0 / maxf(info.torso_r / 0.335, 0.5)
	_tvx += clampf(l.x * 0.9 * m, -3.5, 3.5)
	_tvz += clampf(l.z * 0.9 * m, -3.5, 3.5)
	_hvp += clampf(-l.z * (3.0 if h > info.neck.y else -1.4) * m, -14.0, 14.0)
	_hvr += clampf(-l.x * (3.0 if h > info.neck.y else -1.4) * m, -14.0, 14.0)
	_sqv -= clampf(l.length() * 0.25 * m, 0.0, 1.2)


# ---- per-frame ----------------------------------------------------------------------------------

## Host movement: glide in lurches towards speed_goal, turn towards face.
func move_host(dt: float) -> void:
	var k := 1.0 - exp(-dt * 4.5)
	var goal := speed_goal
	var sp := goal.length()
	if sp > 0.05:
		_lurch = fmod(_lurch + dt * (1.5 + sp * 0.35), 1.0)
		var pulse := maxf(0.0, sin(_lurch * TAU))
		goal *= lerpf(1.0, 0.30 + 2.2 * pulse, stats.lurch)
	velocity = velocity.lerp(goal, k)
	if dash != Vector3.ZERO:
		velocity = velocity.lerp(dash, 1.0 - exp(-dt * 14.0))
		dash = dash.move_toward(Vector3.ZERO, dt * 9.0)
	pos.x += velocity.x * dt
	pos.z += velocity.z * dt
	yaw += clampf(wrapf(face - yaw, -PI, PI) * minf(dt * 6.0, 1.0), -stats.turn * dt, stats.turn * dt)
	_ground(dt)


func _ground(dt: float) -> void:
	_ground_t -= dt
	if _ground_t <= 0.0:
		_ground_t = 0.12 if velocity.length_squared() > 0.02 else 0.8
		ground_y = mgr.ground_at(pos.x, pos.z, ground_y)
	pos.y = lerpf(pos.y, ground_y, minf(dt * 10.0, 1.0))


## Client movement: interpolate between the two snapshots around t (three are kept to absorb jitter).
func move_client(t: float, dt: float) -> void:
	if s1_t < 0.0:
		return
	var old := pos
	var ta := s0_t; var pa := s0_p; var ya := s0_y
	var tb := s1_t; var pb := s1_p; var yb := s1_y
	if t < s0_t and s2_t >= 0.0:
		tb = ta; pb = pa; yb = ya
		ta = s2_t; pa = s2_p; ya = s2_y
	if ta < 0.0 or tb <= ta:
		pos = pb
		yaw = yb
	else:
		var f := clampf((t - ta) / (tb - ta), 0.0, 1.8)
		pos = pa.lerp(pb, f)
		yaw = lerp_angle(ya, yb, minf(f, 1.2))
	if old.distance_squared_to(pos) > 9.0:
		old = pos
	if dt > 0.0:
		velocity = velocity.lerp((pos - old) / dt, minf(dt * 12.0, 1.0))


func push_snapshot(t: float, p: Vector3, y: float) -> void:
	if t <= s1_t:
		return
	if s1_t < 0.0:
		pos = p; yaw = y
	s2_t = s0_t; s2_p = s0_p; s2_y = s0_y
	s0_t = s1_t; s0_p = s1_p; s0_y = s1_y
	s1_t = t; s1_p = p; s1_y = y


const _UP_R := Vector3(0.50, 0.66, 0.56)
const _UP_F := Vector3(0.16, 0.90, 0.40)

## Springs, arms, head and the pose row. dt may cover several frames for distant snowmen.
func animate(dt: float) -> void:
	act_t += dt
	var still := act == Act.DORMANT
	var cy := cos(yaw)
	var sy := sin(yaw)
	# acceleration in root space drives every loose mass
	var ax := (velocity.x - _vel_prev.x) / maxf(dt, 1e-3)
	var az := (velocity.z - _vel_prev.z) / maxf(dt, 1e-3)
	_vel_prev = velocity
	var alx := clampf(cy * ax - sy * az, -9.0, 9.0)
	var alz := clampf(sy * ax + cy * az, -9.0, 9.0)
	var vlx := cy * velocity.x - sy * velocity.z
	var vlz := sy * velocity.x + cy * velocity.z
	var sp := sqrt(vlx * vlx + vlz * vlz)
	_ph = fmod(_ph + dt * (1.1 + sp * 1.4), TAU * 8.0)
	var h := dt
	var steps := 1
	if h > 0.025:
		steps = mini(ceili(h / 0.022), 8)
		h /= steps
	for i in steps:
		_tvx += (-150.0 * _tx - 11.0 * _tvx - alx * 1.5) * h
		_tvz += (-150.0 * _tz - 11.0 * _tvz - alz * 1.5) * h
		_tx = clampf(_tx + _tvx * h, -0.13, 0.13)
		_tz = clampf(_tz + _tvz * h, -0.13, 0.13)
		_hvp += (-95.0 * _hp - 7.5 * _hvp + alz * 1.7) * h
		_hvr += (-95.0 * _hr - 7.5 * _hvr - alx * 1.7) * h
		_hp = clampf(_hp + _hvp * h, -0.7, 0.7)
		_hr = clampf(_hr + _hvr * h, -0.7, 0.7)
		_sqv += (-170.0 * (_sq - 1.0) - 12.0 * _sqv - absf(alz) * 0.45 + sp * 0.4) * h
		_sq = clampf(_sq + _sqv * h, 0.80, 1.16)
	# the whole figure leans into its motion like something being pulled
	var k := 1.0 - exp(-dt * 6.0)
	_lp = lerpf(_lp, clampf(vlz * 0.055 + alz * 0.012, -0.24, 0.24), k)
	_lr = lerpf(_lr, clampf(-vlx * 0.055, -0.22, 0.22), k)
	var pose_k := 1.0 - exp(-dt * 7.0)
	var twist := 0.0
	var bend := 0.0
	var ur: Vector3 = _rest.rest_r[0]
	var fr: Vector3 = _rest.rest_r[1]
	var ul: Vector3 = _rest.rest_l[0]
	var fl: Vector3 = _rest.rest_l[1]
	var ball_r := 0.0
	var gb := 1.0; var gt := 1.0; var gh := regrow; var ga := 1.0
	var crumb := 0.0
	var ember := alert * (0.55 + 0.25 * sin(_ph * 1.7))
	if still:
		ember = 0.0
	else:
		var br := sin(_ph) * 0.05
		ur = ur + Vector3(0, br + sp * 0.06, sin(_ph * 0.7) * 0.05 + vlz * 0.10)
		fr = fr + Vector3(0, br * 1.6, vlz * 0.16)
		ul = ul + Vector3(0, -br + sp * 0.06, sin(_ph * 0.6 + 2.0) * 0.05 + vlz * 0.10)
		fl = fl + Vector3(0, -br * 1.6, vlz * 0.16)
	if act == Act.IDLE and alert > 0.5 and kind == Defs.Snowman.SHIELDBEARER and shield_hp > 0.0:
		ul = Vector3(-0.62, 0.02, -0.78); fl = Vector3(0.42, 0.10, -0.90)
	var f := clampf(act_t / act_dur, 0.0, 1.0)
	var hu := ur
	var hf := fr
	match act:
		Act.SCOOP:
			hu = Vector3(0.42, -0.72, -0.55); hf = Vector3(0.10, -0.85, -0.52)
			bend = -0.42 * sin(f * PI); twist = -0.25 * sin(f * PI)
			ball_r = smoothstep(0.45, 0.95, f)
			pose_k = 1.0 - exp(-dt * 11.0)
		Act.WINDUP:
			hu = _UP_R; hf = _UP_F
			var tremble := sin(act_t * 47.0) * 0.02 * f
			hu.y += tremble; hf.x += tremble * 2.0
			twist = 0.55 * smoothstep(0.0, 0.7, f); bend = 0.20 * f
			ball_r = 1.0
			ember = maxf(ember, 0.5 + 0.7 * f)
			pose_k = 1.0 - exp(-dt * 10.0)
		Act.THROW:
			hu = Vector3(0.40, 0.30, -0.86); hf = Vector3(0.0, -0.16, -1.0)
			twist = -0.50; bend = -0.34
			ball_r = 1.0 if act_t < 0.06 and act_t < act_dur * 0.4 else 0.0
			pose_k = 1.0 - exp(-dt * 30.0)
		Act.FLAIL:
			hu = Vector3(0.8, sin(act_t * 9.0), cos(act_t * 11.0)); hf = Vector3(0.4, sin(act_t * 13.0 + 1.0), cos(act_t * 9.0))
			ul = Vector3(-0.8, sin(act_t * 10.0 + 2.0), cos(act_t * 8.0)); fl = Vector3(-0.4, cos(act_t * 12.0), sin(act_t * 9.0))
			twist = sin(act_t * 5.0) * 0.5; bend = cos(act_t * 6.1) * 0.22
			pose_k = 1.0 - exp(-dt * 14.0)
		Act.SLAM:
			if f < 0.62:
				hu = Vector3(0.45, 0.9, 0.1); hf = Vector3(-0.1, 1.0, 0.0); ul = Vector3(-0.45, 0.9, 0.1); fl = Vector3(0.1, 1.0, 0.0)
				bend = 0.24 * f
				_sqv += dt * 5.0
			else:
				hu = Vector3(0.5, -0.7, -0.6); hf = Vector3(0.1, -0.9, -0.4); ul = Vector3(-0.5, -0.7, -0.6); fl = Vector3(-0.1, -0.9, -0.4)
				bend = -0.45
				_sqv -= dt * 22.0 * (1.0 - f)
				pose_k = 1.0 - exp(-dt * 24.0)
			ember = 1.2
		Act.ROAR:
			hu = Vector3(0.9, 0.55 + 0.1 * sin(act_t * 31.0), -0.2); hf = Vector3(0.6, 0.9, -0.2); ul = Vector3(-0.9, 0.55 - 0.1 * sin(act_t * 29.0), -0.2); fl = Vector3(-0.6, 0.9, -0.2)
			_hvp += sin(act_t * 40.0) * dt * 30.0
			bend = 0.18; ember = 1.3
		Act.EMERGE:
			# base swells out of the drift, then torso, head, and last the sticks push through
			gb = _pop(f, 0.0, 0.45); gt = _pop(f, 0.22, 0.65); gh *= _pop(f, 0.48, 0.85); ga = _pop(f, 0.70, 1.0)
			crumb = 1.0 - smoothstep(0.35, 1.0, f)
			ember = 0.0
			if f >= 1.0:
				set_act(Act.IDLE, 1.0)
	if act == Act.SCOOP or act == Act.WINDUP or act == Act.THROW:
		if act_hand > 0:
			ur = hu; fr = hf
		else:
			ul = Vector3(-hu.x, hu.y, hu.z); fl = Vector3(-hf.x, hf.y, hf.z); twist = -twist
	elif act == Act.FLAIL or act == Act.SLAM or act == Act.ROAR:
		ur = hu; fr = hf
	if not still:
		_ar = _ar.lerp(ur, pose_k); _af = _af.lerp(fr, pose_k * 0.85); _al = _al.lerp(ul, pose_k); _alf = _alf.lerp(fl, pose_k * 0.85)
	_twist = lerpf(_twist, twist, pose_k)
	_bend = lerpf(_bend, bend, pose_k)
	# head tracks its target further round than a neck should allow
	var wy := 0.0
	var wp := 0.0
	if look_w > 0.0:
		var hx := look.x - pos.x
		var hz := look.z - pos.z
		var dh := sqrt(hx * hx + hz * hz)
		if dh > 0.3:
			wy = clampf(wrapf(atan2(-hx, -hz) - yaw - _twist, -PI, PI), -2.3, 2.3) * look_w
			wp = clampf(atan2(look.y - pos.y - info.head.y * scale_f, dh), -0.5, 0.6) * look_w
	elif not still:
		wy = sin(_ph * 0.21) * 0.6
	var hk := 1.0 - exp(-dt * (1.6 if alert < 0.5 else 7.0))
	_hy = lerpf(_hy, wy, hk)
	_hpitch = lerpf(_hpitch, wp, hk)
	if regrow < 1.0 and has_head():
		regrow = minf(regrow + dt * 0.8, 1.0)
	# ---- write the row
	var o := slot * S
	var p := r.pose
	p[o] = pos.x; p[o + 1] = pos.y; p[o + 2] = pos.z; p[o + 3] = yaw
	p[o + 4] = _lp; p[o + 5] = _lr
	p[o + 8] = gb; p[o + 9] = gt; p[o + 10] = gh; p[o + 11] = ga
	p[o + 18] = _sq; p[o + 19] = crumb
	p[o + 20] = _tx; p[o + 21] = _tz; p[o + 22] = _bend; p[o + 23] = _tx * 0.5
	p[o + 24] = _hy; p[o + 25] = _hp + _hpitch; p[o + 26] = _hr + _rest.roll; p[o + 27] = _twist
	p[o + 28] = _ar.x; p[o + 29] = _ar.y; p[o + 30] = _ar.z
	p[o + 32] = _af.x; p[o + 33] = _af.y; p[o + 34] = _af.z; p[o + 35] = ember
	p[o + 36] = _al.x; p[o + 37] = _al.y; p[o + 38] = _al.z
	p[o + 40] = _alf.x; p[o + 41] = _alf.y; p[o + 42] = _alf.z
	var br: float = ball_r * mgr.ball_radius(ball_type) / scale_f
	p[o + 31] = br if act_hand > 0 else 0.0
	p[o + 39] = br if act_hand < 0 else 0.0


func _write(dt: float) -> void:
	animate(dt)


static func _pop(f: float, a: float, b: float) -> float:
	var t := clampf((f - a) / (b - a), 0.0, 1.0)
	return maxf(t * t * (3.0 - 2.0 * t) + sin(t * PI) * 0.10 * t, 0.001)


func _sync_body() -> void:
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	if shield:
		shield.follow(self)


# ---- damage -------------------------------------------------------------------------------------

## Called by Balls on every machine; only the thrower's reports.
func on_ball_hit(hit: Dictionary) -> String:
	if not alive or act == Act.EMERGE and act_t < act_dur * 0.25:
		return "pass"
	var b: Dictionary = hit.ball
	if int(b.owner) == id:
		return "pass"
	if hit.get("local", false):
		var rest := to_rest(hit.pos)
		var z := zone_at(rest)
		var dmg: float = b.damage * (1.0 if hit.get("splash", false) else clampf(hit.speed / 10.0, 0.4, 1.0))
		var imp: Vector3 = hit.vel * clampf(b.radius * b.radius * 90.0, 0.15, 1.6) * 0.35
		mgr.report_hit(id, z, dmg, imp, {id = b.id, owner = b.owner, team = b.team, type = b.type, radius = b.radius, damage = b.damage,
			rest = rest, pos = hit.pos, splash = hit.get("splash", false)})
	return "stop"


## World position -> undeformed model space (metres, before individual proportions are undone).
func to_rest(p: Vector3) -> Vector3:
	return _root_basis().inverse() * (p - pos) / scale_f


func zone_at(q: Vector3) -> String:
	var n: int = info.secs.size()
	var best := "torso"
	var bd := INF
	for i in n:
		var s: Array = info.secs[i]
		if i == n - 1 and not has_head():
			continue
		var c := _sec_center(i)
		var d := ((q - c) / Vector3(s[1], s[2], s[1])).length()
		if d < bd:
			bd = d
			best = "head" if i == n - 1 else ("base" if i == 0 else "torso")
	if bd > 1.12:
		for side: int in [1, -1]:
			if not has_arm(side):
				continue
			var l: float = info.arm_r if side > 0 else info.arm_l
			var a := shoulder(side)
			var e := a + (_ar if side > 0 else _al) * l * 0.48
			var w := e + (_af if side > 0 else _alf) * l * 0.54
			var d := minf(q.distance_to(Geometry3D.get_closest_point_to_segment(q, a, e)), q.distance_to(Geometry3D.get_closest_point_to_segment(q, e, w)))
			if d < maxf(0.14, l * 0.14):
				return "arm_r" if side > 0 else "arm_l"
	return best


## Point on the sculpted surface nearest to q, in the shader's crater space (before proportions).
func crater_point(q: Vector3, zone: String) -> Vector3:
	var n: int = info.secs.size()
	var i := n - 1 if zone == "head" else 0
	if zone != "head" and zone != "base":
		var bd := INF
		for k in range(1, n - 1):
			var dd := absf(q.y - _sec_center(k).y)
			if dd < bd:
				bd = dd; i = k
	var s: Array = info.secs[i]
	var d := (q - _sec_center(i)) / Vector3(s[1], s[2], s[1])
	if d.length_squared() < 1e-4:
		d = Vector3(0, 0, -1)
	return Vector3(s[3], s[0], s[4]) + d.normalized() * Vector3(s[1], s[2], s[1]) * 1.03


## Which ice plate covers rest-space point q, or -1.
func plate_at(q: Vector3) -> int:
	if plates.is_empty():
		return -1
	var a := atan2(q.x, -q.z)
	for i in plates.size():
		if plates[i] > 0.0:
			var pl: Array = SnowmenKinds.PLATES[i]
			if absf(wrapf(a - pl[0], -PI, PI)) < 0.52 and absf(q.y - pl[1]) < 0.42:
				return i
	return -1


func set_group(g: int, on: bool) -> void:
	SnowmenPose.set_part(r, slot, g, on)
	if g == G.ARM_R:
		_arm_r.disabled = not on
	elif g == G.ARM_L:
		_arm_l.disabled = not on


func drop_head() -> void:
	for g: int in [G.HEAD, G.NOSE, G.BROW, G.MOUTH, 20]:
		set_group(g, false)
	_head_shape.disabled = true


func grow_head() -> void:
	SnowmenPose.set_part(r, slot, G.HEAD, true)
	SnowmenPose.set_part(r, slot, G.MOUTH, true)
	_head_shape.disabled = false
	regrow = 0.02
	head_dmg = 0.0
