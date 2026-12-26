extends Node3D
## The shield every player carries. Shield space: face normal -Z, up +Y, forearm along X on the +Z side.
## Blocking is decided on the wearer's machine only; proxies on other machines just stop the ball visually.

const Kit := preload("res://player/kit.gd")
enum { HIDDEN, STRAPPED, HELD, BACK }
const CAPACITY := 130.0           # snowball damage a shield soaks up before it breaks (~11 plain hits)
const RADIUS := 0.30
const DEFLECT_SPEED := 1.3        # m/s of shield motion into the ball that turns a block into a return
const N := 64                     # snow height map

var player: Node
var state := STRAPPED
var style := -1
var health := 1.0
var broken := false
var tilt_deg := 0.0
var angular := Vector3.ZERO
var velocity := Vector3.ZERO

var _face: MeshInstance3D
var _straps: MeshInstance3D
var _snow: MeshInstance3D
var _body: AnimatableBody3D
var _shape := CylinderShape3D.new()
var _debug: MeshInstance3D
var _img: Image
var _tex: ImageTexture
var _snow_mat: ShaderMaterial
var _has_snow := false
var _melt := 0.0
var _since_hit := 99.0
var _regen_wait := 0.0
var _prev := Transform3D.IDENTITY
var _bash_cd := 0.0
var _nudge := Quaternion.IDENTITY
var _nudge_to := Quaternion.IDENTITY
var _scan := 0.0
var _kick := 0.0                  # visual recoil
var _kick_dir := Vector3.ZERO


func _ready() -> void:
	_face = MeshInstance3D.new(); _straps = MeshInstance3D.new(); _snow = MeshInstance3D.new()
	for m in [_face, _straps, _snow]: add_child(m)
	_straps.material_override = Kit.gear(); _straps.set_instance_shader_parameter("snow", 0.0)
	_straps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_img = Image.create(N, N, false, Image.FORMAT_R8); _tex = ImageTexture.create_from_image(_img)
	_snow_mat = ShaderMaterial.new(); _snow_mat.shader = Kit.res("shaders/stuck_snow.gdshader")
	_snow_mat.set_shader_parameter("snow_n", Kit.res("tex/snow_n.webp")); _snow_mat.set_shader_parameter("snow_tex", _tex)
	_snow.material_override = _snow_mat; _snow.visible = false
	_shape.radius = RADIUS; _shape.height = 0.09
	_body = AnimatableBody3D.new(); _body.sync_to_physics = false; _body.name = "Hit_shield"
	_body.collision_layer = Defs.L_SHIELD; _body.collision_mask = 0
	_body.set_meta("hit_owner", self); _body.set_meta("zone", "shield"); _body.set_meta("pid", player.pid)
	var c := CollisionShape3D.new(); c.shape = _shape; c.rotation.x = PI / 2; _body.add_child(c)
	add_child(_body)
	if player.is_local:
		Settings.watch("shield/style", self, set_style)
		Settings.watch("shield/angle", self, func(v): tilt_deg = v)
		Settings.watch("shield/mount", self, func(_v): reset_mount())
		Settings.watch("access/one_handed", self, func(_v): reset_mount())
	else:
		set_style(0)
	Settings.watch("adv/show_hitboxes", self, _show_debug)


func set_style(s: int) -> void:
	if s == style: return
	style = s
	var n: String = Kit.STYLES[s]
	_face.mesh = Kit.mesh("shield_" + n); _straps.mesh = Kit.mesh("shield_%s_straps" % n); _snow.mesh = Kit.mesh("shield_%s_snow" % n)
	_face.material_override = Kit.shield_mats(s)[0]
	_face.set_instance_shader_parameter("damage", 1.0 - health)


## Where the shield lives when nobody is touching it.
func reset_mount() -> void:
	var m: int = Settings.value("shield/mount")
	if player.kind != Defs.Kind.VR or Settings.value("access/one_handed") > 0: state = STRAPPED
	else: state = [STRAPPED, HELD, BACK][m]


func restore() -> void:
	health = 1.0; broken = false; _regen_wait = 0.0; _img.fill(Color(0, 0, 0)); _tex.update(_img); _has_snow = false; _snow.visible = false
	_face.set_instance_shader_parameter("damage", 0.0)
	if player.is_local: reset_mount()


func set_remote(h: float, p_style: int, p_state: int, p_tilt: float) -> void:
	if absf(h - health) > 0.003: _face.set_instance_shader_parameter("damage", 1.0 - h)
	health = h; broken = h <= 0.002; state = p_state; tilt_deg = p_tilt; set_style(p_style)


func normal() -> Vector3: return -global_transform.basis.z


## Attachment to the arm in hand space (fingers -Z, back of the hand +-X).
func mount_xf(offset: float) -> Transform3D:
	var hand: int = player.shield_hand; var s := 1.0 if hand == 1 else -1.0
	var hx: Transform3D = player.hand_xf[hand].orthonormalized()
	match state:
		HELD:
			var b := Basis(Vector3.UP, 0.0) * Basis(Vector3.BACK, 0.0) * Basis(Vector3.RIGHT, deg_to_rad(tilt_deg))
			return hx * Transform3D(b, Vector3(-0.030 * s, 0.0, -0.088)) * Transform3D(Basis.IDENTITY, Vector3(-0.105, 0, -0.048 - offset * 0.5))
		BACK:
			var c: Transform3D = player.avatar.chest_xf
			return c * Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, -0.10), Vector3(0, 0.02, 0.265))
	var bs := Basis(Vector3(0, 0, -1), Vector3(0, -s, 0), Vector3(-s, 0, 0))
	var tilt := Basis(Vector3(0, 0, 1), deg_to_rad(tilt_deg) * s)
	return hx * Transform3D(tilt * bs, tilt * Vector3((0.052 + offset) * s, 0.0, 0.155))


func active() -> bool:
	return state != HIDDEN and not broken and player.alive and not player.in_menu


func update(delta: float) -> void:
	var on := active()
	if visible != on:
		visible = on; _body.collision_layer = Defs.L_SHIELD if on else 0
	_since_hit += delta; _bash_cd -= delta
	if player.is_local: _durability(delta)
	if not on: _prev = Transform3D.IDENTITY; return
	var x := mount_xf(float(Settings.value("shield/offset")) if player.is_local else 0.06)
	if player.is_local and Settings.value("access/auto_shield") and state != BACK: x = _help(x, delta)
	if _kick > 0.0:
		_kick = maxf(0.0, _kick - delta * 7.0); x.origin += _kick_dir * _kick * _kick * 0.05
	global_transform = x
	if _prev != Transform3D.IDENTITY and delta > 0.0001:
		var k := 1.0 - exp(-delta * 45.0)
		var v := (x.origin - _prev.origin) / delta
		if v.length() < 40.0: velocity = velocity.lerp(v, k)
		var dq := (x.basis.get_rotation_quaternion() * _prev.basis.get_rotation_quaternion().inverse()).normalized()
		if dq.w < 0.0: dq = -dq
		angular = angular.lerp(dq.get_axis() * dq.get_angle() / delta if dq.get_angle() > 0.0005 else Vector3.ZERO, k)
		player.shield_velocity = velocity
	_prev = x
	if player.is_local:
		_see_through(); _bash()
	if _has_snow:
		_melt += delta * (0.018 + (0.5 if velocity.length() > 5.0 else 0.0))
		_snow_mat.set_shader_parameter("melt", _melt)
		if _melt >= 1.0:
			_has_snow = false; _snow.visible = false; _img.fill(Color(0, 0, 0)); _melt = 0.0


func point_velocity(p: Vector3) -> Vector3:
	return velocity + angular.cross(p - global_position)


func _durability(delta: float) -> void:
	var rules: int = int(player.players.rule("shield_rules", "match/shield_rules"))
	if rules == 0:
		if health < 1.0: health = 1.0; broken = false; _face.set_instance_shader_parameter("damage", 0.0)
		return
	if rules == 2 or health >= 1.0: return
	if broken:
		_regen_wait -= delta
		if _regen_wait <= 0.0:
			broken = false; health = 0.5; _face.set_instance_shader_parameter("damage", 0.5)
	elif _since_hit > 3.0:
		health = minf(1.0, health + delta * 0.10); _face.set_instance_shader_parameter("damage", 1.0 - health)


func on_ball_hit(hit: Dictionary) -> String:
	if hit.ball.owner == player.pid: return "pass"
	if not active(): return "pass"
	add_snow(hit.pos, hit.ball.radius)
	if not player.is_local: return "stop"
	if hit.ball.owner != 0 and not player.can_be_hurt_by(hit.ball.owner, hit.ball.team) and Game.state == Game.State.PLAYING:
		return "stop"
	var n := normal()
	if n.dot(hit.vel) > 0.0 and n.dot(hit.vel.normalized()) > 0.25: n = -n      # caught it with the inside
	var swing := point_velocity(hit.pos)
	var info := {pid = player.pid, ball = hit.ball, pos = hit.pos, normal = n, speed = hit.speed, deflected = false}
	var out := deflection(hit, n, swing)
	_since_hit = 0.0
	_kick = 1.0; _kick_dir = hit.vel.normalized()
	if out != Vector3.ZERO and Game.balls and Game.balls.has_method("deflect"):
		info.deflected = true
		player.haptic(player.shield_hand, 1.0, 0.05)
		Game.balls.deflect(hit.ball.id, hit.pos + n * 0.10, out, player.pid, player.team)
	else:
		player.haptic(player.shield_hand, clampf(0.45 + hit.speed * 0.03, 0.0, 1.0), 0.09)
		_damage(hit.ball.damage)
	if player.rig and player.rig.has_method("on_blocked"): player.rig.on_blocked(info)
	Events.shield_blocked.emit(info)
	player.players.broadcast("blocked", info)
	return "handled" if info.deflected else "stop"


## Velocity of a returned ball, or ZERO for a plain block. The face acts as a moving bat.
func deflection(hit: Dictionary, n: Vector3, swing: Vector3) -> Vector3:
	var reflect: bool = player.has_effect(Defs.Power.REFLECT_SHIELD)
	var push := swing.dot(n)
	if not reflect and (not player.players.rule("deflect", "match/deflect") or push < DEFLECT_SPEED): return Vector3.ZERO
	var rel: Vector3 = hit.vel - swing
	var out: Vector3 = hit.vel - n * (1.45 * minf(rel.dot(n), 0.0))
	var along := out.dot(n)
	out = n * maxf(along, 5.0) + (out - n * along) * 0.35
	if reflect: out = out.normalized() * maxf(out.length(), hit.speed * 1.05)
	out = out.limit_length(27.0)
	if out.length() < 7.0: out = out.normalized() * 7.0
	return player.aim_assist(hit.pos, out, 1.8 if reflect else 1.0)[0]


func _damage(amount: float) -> void:
	if int(player.players.rule("shield_rules", "match/shield_rules")) == 0: return
	health = maxf(0.0, health - amount / CAPACITY)
	_face.set_instance_shader_parameter("damage", 1.0 - health)
	if health <= 0.0 and not broken:
		broken = true; _regen_wait = 9.0
		player.haptic(player.shield_hand, 1.0, 0.25)
		if Game.balls and Game.balls.has_method("burst"):
			for i in 3: Game.balls.burst(global_transform * Vector3(randf_range(-0.2, 0.2), randf_range(-0.2, 0.2), 0), normal(), 0.14)


## A flattened clump stays where the ball hit. Heights go into a small texture that bulges the snow mesh.
func add_snow(world_pos: Vector3, ball_radius: float) -> void:
	var l := global_transform.affine_inverse() * world_pos
	var c := Vector2((l.x / 0.9 + 0.5) * N, (0.5 - l.y / 0.9) * N)
	var r := clampf(ball_radius / 0.05, 0.6, 2.2) * randf_range(4.6, 6.0)
	if _melt > 0.0:   # freeze the melt level into the map so fresh snow starts thick
		for y in N: for x in N:
			var h := _img.get_pixel(x, y).r
			if h > 0.0: _img.set_pixel(x, y, Color(maxf(h - _melt, 0.0), 0, 0))
		_melt = 0.0; _snow_mat.set_shader_parameter("melt", 0.0)
	var a0 := randf() * TAU; var a1 := randf() * TAU
	for y in range(maxi(0, int(c.y - r * 1.5)), mini(N, int(c.y + r * 1.5) + 1)):
		for x in range(maxi(0, int(c.x - r * 1.5)), mini(N, int(c.x + r * 1.5) + 1)):
			var d := Vector2(x, y) - c; var a := d.angle()
			var q := d.length() / (r * (1.0 + 0.16 * sin(a * 3.0 + a0) + 0.10 * sin(a * 7.0 + a1)))
			var h := clampf(1.25 - q * q * 1.15, 0.0, 1.0) * (0.85 + 0.15 * sin(x * 1.9 + a1) * sin(y * 2.3 + a0))
			if h > 0.0: _img.set_pixel(x, y, Color(minf(1.0, maxf(_img.get_pixel(x, y).r, h * 0.8) + h * 0.12), 0, 0))
	_tex.update(_img); _has_snow = true; _snow.visible = true


func _see_through() -> void:
	var near := false
	if Settings.value("shield/see_through"):
		var l: Vector3 = global_transform.affine_inverse() * player.head_xf.origin
		near = absf(l.z) < 0.42 and Vector2(l.x, l.y).length() < 0.42
	var m: Material = Kit.shield_mats(style)[1 if near else 0]
	if _face.material_override != m: _face.material_override = m


## Shoving the shield into a snowman staggers it a little.
func _bash() -> void:
	if _bash_cd > 0.0 or velocity.length() < 2.6 or velocity.dot(normal()) < 1.8: return
	if Game.snowmen == null or not Game.snowmen.has_method("positions"): return
	for s in Game.snowmen.positions():
		var to: Vector3 = s.pos + Vector3.UP * 0.9 - global_position
		if to.length() < 1.15 and to.normalized().dot(normal()) > 0.3 and s.get("team", -1) != player.team:
			_bash_cd = 0.6
			Game.snowmen.report_hit(s.id, "bash", 6.0, normal() * minf(velocity.length(), 7.0) * 1.2,
				{owner = player.pid, team = player.team, type = Defs.Ball.NORMAL, damage = 6.0, id = 0, radius = 0.1})
			player.haptic(player.shield_hand, 1.0, 0.12)
			return


## access/auto_shield: turn and shift the shield a little toward the most dangerous ball.
func _help(x: Transform3D, delta: float) -> Transform3D:
	_scan -= delta
	if _scan <= 0.0:
		_scan = 0.05; _nudge_to = Quaternion.IDENTITY
		var threat := incoming()
		if threat:
			var to: Vector3 = (threat.pos - x.origin).normalized(); var n := -x.basis.z
			var a := n.angle_to(to)
			if a > 0.02 and a < 1.9: _nudge_to = Quaternion(n.cross(to).normalized(), minf(a, 0.75))
	_nudge = _nudge.slerp(_nudge_to, 1.0 - exp(-delta * 14.0))
	x.basis = Basis(_nudge) * x.basis
	return x


## Fastest-arriving enemy ball that would pass close to the body, {} if none.
func incoming() -> Dictionary:
	if Game.balls == null or not Game.balls.has_method("active_near"): return {}
	var chest: Vector3 = player.chest_position(); var best := {}; var best_t := 0.9
	for b in Game.balls.active_near(chest, 10.0):
		if b.owner == player.pid or (b.team != 0 and b.team == player.team): continue
		var rel: Vector3 = chest - b.pos; var sp2: float = b.vel.length_squared()
		if sp2 < 4.0: continue
		var t: float = rel.dot(b.vel) / sp2
		if t > 0.0 and t < best_t and (rel - b.vel * t).length() < 1.0:
			best_t = t; best = b
	return best


func _show_debug(on: bool) -> void:
	if _debug: _debug.queue_free(); _debug = null
	if on:
		_debug = MeshInstance3D.new(); var m := CylinderMesh.new(); m.top_radius = RADIUS; m.bottom_radius = RADIUS; m.height = _shape.height; _debug.mesh = m
		var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; mat.albedo_color = Color(0.2, 0.6, 1.0, 0.25)
		_debug.material_override = mat; _debug.rotation.x = PI / 2; add_child(_debug)
