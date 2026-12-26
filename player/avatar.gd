extends Node3D
## Bundled-up human body driven by head + two hands + feet position: spine lean, IK arms, planted
## feet with procedural steps, breath. Same code for the local player (shadow, couch views) and remotes.

const Kit := preload("res://player/kit.gd")
const EYE := Vector3(0, 0.131, -0.095)        # eyes relative to the head bone
const UPPER := 0.285
const FORE := 0.262

var player: Node
var layers := 1
var skel: Skeleton3D
var body: MeshInstance3D
var hat_node: MeshInstance3D
var breath: GPUParticles3D
var chest_xf := Transform3D.IDENTITY
var hips_xf := Transform3D.IDENTITY

var _rest: PackedVector3Array = []            # joint positions in the bind pose
var _tint := Color.WHITE
var _rim := Color(0, 0, 0, 0)
var _bob := 0.0
# feet
var _plant := [Vector3.ZERO, Vector3.ZERO]
var _from := [Vector3.ZERO, Vector3.ZERO]
var _to := [Vector3.ZERO, Vector3.ZERO]
var _yaw := [0.0, 0.0]
var _yaw_from := [0.0, 0.0]
var _yaw_to := [0.0, 0.0]
var _swing := [1.0, 1.0]                      # 1 = planted
var _dur := [0.3, 0.3]
var _last_foot := 0
var _breath_t := 0.0
var _acc := 0.0
enum { HIPS, SPINE, CHEST, HEAD, ARM_L, FORE_L, ARM_R, FORE_R, THIGH_L, SHIN_L, FOOT_L, THIGH_R, SHIN_R, FOOT_R }


func _ready() -> void:
	var m := Kit.mesh("body")
	skel = Skeleton3D.new(); add_child(skel)
	for b in m.get_meta("bones"):
		var i := skel.add_bone(b.name); var p := Vector3(b.pos[0], b.pos[1], b.pos[2])
		skel.set_bone_rest(i, Transform3D(Basis.IDENTITY, p)); _rest.append(p)
	skel.reset_bone_poses()
	body = Kit.gear_node("body", _tint, layers); skel.add_child(body)
	body.skin = skel.create_skin_from_rest_transforms(); body.skeleton = NodePath("..")
	body.custom_aabb = AABB(Vector3(-1.3, -0.4, -1.3), Vector3(2.6, 2.8, 2.6))
	hat_node = Kit.gear_node("hat_bobble", _tint, layers); add_child(hat_node)
	hat_node.set_instance_shader_parameter("snow", 0.16)
	set_hat(player.hat); set_tint(_tint, _rim)
	_make_breath()
	if player.is_local and player.slot >= 0:
		Settings.watch("gfx/shadows", self, func(v): _own_visible(int(v)))
	snap()


## The local body is only ever seen as a shadow or by other couch players.
func _own_visible(shadows: int) -> void:
	var alone: bool = player.players == null or player.players.local_players().size() <= 1
	body.visible = not alone or shadows > 0 or Game.has_arg("cam"); hat_node.visible = body.visible and player.hat != 0


func set_hat(h: int) -> void:
	if hat_node == null: return
	hat_node.visible = h > 0
	if h > 0: hat_node.mesh = Kit.mesh(Kit.HATS[h])


func set_tint(c: Color, rim: Color) -> void:
	_tint = c; _rim = rim
	if body == null: return
	for n in [body, hat_node]:
		n.set_instance_shader_parameter("tint", c); n.set_instance_shader_parameter("rim", rim)
	for h in player.hands: h.mesh_node.set_instance_shader_parameter("rim", rim)


func snap() -> void:
	for i in 2:
		_plant[i] = _home(i); _yaw[i] = player.body_yaw; _swing[i] = 1.0


func _home(i: int) -> Vector3:
	var s := -1.0 if i == 0 else 1.0
	return player.global_position + Basis(Vector3.UP, player.body_yaw) * Vector3(0.125 * s, 0, 0.02 + 0.05 * s)


func _ground(p: Vector3) -> Vector3:
	var y: float = player.global_position.y
	if Game.world and Game.world.has_method("ground_height") and (not Game.world.has_method("is_generated") or Game.world.is_generated()):
		var h: float = Game.world.ground_height(p.x, p.z)
		if absf(h - y) < 0.45: y = h
	return Vector3(p.x, y, p.z)


func update_pose(delta: float) -> void:
	if not is_visible_in_tree(): return
	# far-away players animate at a third of the frame rate
	_acc += delta
	var cam := get_viewport().get_camera_3d()
	if not player.is_local and cam and cam.global_position.distance_squared_to(player.global_position) > 900.0 and _acc < 0.03: return
	delta = _acc; _acc = 0.0
	var ko: float = smoothstep(0.0, 1.0, player.ko_blend)
	var yaw: float = player.body_yaw
	var fwd := Basis(Vector3.UP, yaw)
	var feet: Vector3 = player.global_position
	var eye: Transform3D = player.head_xf
	if ko > 0.0:   # crumple to the knees, then onto the side
		var down := Transform3D(fwd * Basis.from_euler(Vector3(-0.5, 0.2, 1.25)), feet + fwd * Vector3(0.42, 0.24, -0.30))
		var knee := Transform3D(fwd * Basis.from_euler(Vector3(-0.7, 0, 0)), feet + fwd * Vector3(0, 1.0, -0.30))
		eye = eye.interpolate_with(knee, minf(ko * 2.0, 1.0)).interpolate_with(down, clampf(ko * 2.0 - 1.0, 0.0, 1.0))
	var hb := eye.basis.orthonormalized()
	var neck := eye.origin - hb * EYE
	var ph := neck.y - feet.y
	var stand: float = _rest[HEAD].y
	var stretch := clampf(ph / stand, 1.0, 1.12)          # taller people get a longer body
	var drop := clampf((stand - ph) / stand, 0.0, 0.8)
	var lean := clampf(drop * 1.5, 0.0, 0.85) + clampf(-eye.basis.z.y * -0.18, -0.1, 0.12)
	var spine_len: float = (stand - _rest[HIPS].y) * stretch
	var back := fwd * Vector3(0, cos(lean), sin(lean)) * -spine_len
	back.y = -cos(lean) * spine_len
	var hips := neck + Vector3(back.x, back.y, back.z)
	hips.y = maxf(hips.y, feet.y + 0.24)
	if ko > 0.0: hips = hips.lerp(feet + fwd * Vector3(-0.12, 0.17, 0.05), clampf(ko * 2.0 - 0.8, 0.0, 1.0))
	var up := (neck - hips).normalized()
	var hyaw := lerp_angle(yaw, hb.get_euler().y, 0.35)
	var hips_b := Kit.aim(Vector3.UP, Vector3.FORWARD, Vector3.UP.slerp(up, 0.35), fwd * Vector3.FORWARD) if ko < 0.5 else Kit.aim(Vector3.UP, Vector3.FORWARD, up, fwd * Vector3(0.3, 0, -1))
	var chest_b := Kit.aim(Vector3.UP, Vector3.FORWARD, up, Basis(Vector3.UP, lerp_angle(yaw, hyaw, 0.6)) * Vector3.FORWARD)
	var span: float = _rest[HEAD].y - _rest[HIPS].y
	hips_xf = Transform3D(hips_b, hips)
	_pose(HIPS, hips_b, hips)
	_pose(SPINE, hips_b.slerp(chest_b, 0.5), hips.lerp(neck, (_rest[SPINE].y - _rest[HIPS].y) / span))
	var chest := hips.lerp(neck, (_rest[CHEST].y - _rest[HIPS].y) / span)
	chest_xf = Transform3D(chest_b, chest)
	_pose(CHEST, chest_b, chest)
	_pose(HEAD, hb, neck)
	hat_node.global_transform = Transform3D(hb, neck)
	# arms
	for i in 2:
		var s := -1.0 if i == 0 else 1.0
		var hx: Transform3D = player.hands[i].global_transform
		var wrist := hx.origin + hx.basis.z * 0.030
		var sh := chest + chest_b * (_rest[ARM_L + i * 2] - _rest[CHEST])
		var reach := wrist - sh; var over := reach.length() - (UPPER + FORE) * 0.985
		if over > 0.0: sh += reach.normalized() * minf(over, 0.14)     # shoulder follows a long reach
		sh.y += clampf(reach.y, 0.0, 0.5) * 0.10
		var pole := (chest_b * Vector3(0.55 * s, -0.9, 0.55) + hx.basis.z * 0.5).normalized()
		var el := Kit.elbow(sh, wrist, UPPER, FORE, pole)
		var face := chest_b * Vector3.FORWARD
		var rest_u := (_rest[FORE_L + i * 2] - _rest[ARM_L + i * 2])
		_pose(ARM_L + i * 2, Kit.aim(rest_u, Vector3.FORWARD, el - sh, face), sh)
		_pose(FORE_L + i * 2, Kit.aim(rest_u, Vector3.FORWARD, wrist - el, face), el)
	_legs(delta, hips_b, hips, fwd, ko)
	_breathe(delta, eye)


func _pose(i: int, b: Basis, p: Vector3) -> void:
	skel.set_bone_pose_position(i, p - global_position); skel.set_bone_pose_rotation(i, b.get_rotation_quaternion())


func _legs(delta: float, hips_b: Basis, hips: Vector3, fwd: Basis, ko: float) -> void:
	var v := Vector3(player.velocity.x, 0, player.velocity.z)
	var sp := v.length()
	var grounded: bool = player.on_ground
	var dur := clampf(0.36 - sp * 0.034, 0.17, 0.34)
	global_position = player.global_position
	for i in 2:
		var home := _home(i)
		if not grounded:
			_swing[i] = 1.0; _plant[i] = home + Vector3(0, 0.03, 0) + fwd * Vector3(0, 0.10 * i, 0.12 - 0.22 * i); _yaw[i] = player.body_yaw
			continue
		if _swing[i] < 1.0:
			_swing[i] = minf(1.0, _swing[i] + delta / _dur[i])
			_to[i] = _to[i].lerp(_ground(home + v * (_dur[i] * (1.0 - _swing[i]) + dur * 0.55)), 0.35)
			var t: float = _swing[i]; var e := t * t * (3.0 - 2.0 * t)
			_plant[i] = _from[i].lerp(_to[i], e) + Vector3(0, sin(t * PI) * (0.055 + 0.028 * sp), 0)
			_yaw[i] = lerp_angle(_yaw_from[i], _yaw_to[i], e)
			if _swing[i] >= 1.0:
				_plant[i] = _ground(_to[i]); _last_foot = i
				_land(i, sp)
		else:
			var off: Vector3 = _plant[i] - home; off.y = 0.0
			var limit := 0.11 + 0.085 * sp
			var turned := absf(angle_difference(_yaw[i], player.body_yaw)) > 0.6
			var other_busy: bool = _swing[1 - i] < (0.75 if sp > 3.2 else 1.0)
			if off.length() > 1.6:
				_plant[i] = _ground(home)
			elif (off.length() > limit or turned) and not other_busy and not (_last_foot == i and (_plant[1 - i] - _home(1 - i)).length() > limit * 0.9):
				_swing[i] = 0.0; _dur[i] = dur; _from[i] = _plant[i]; _to[i] = _ground(home + v * dur * 1.55)
				_yaw_from[i] = _yaw[i]; _yaw_to[i] = player.body_yaw - (0.12 if i == 1 else -0.12)
		var s := -1.0 if i == 0 else 1.0
		var hip := hips + hips_b * (_rest[THIGH_L + i * 3] - _rest[HIPS])
		var pitch := 0.0
		if _swing[i] < 1.0: pitch = sin(_swing[i] * PI) * -0.45 * minf(sp * 0.4 + 0.4, 1.2) + (0.35 if _swing[i] < 0.3 else 0.0) * -0.5
		var fb := Basis(Vector3.UP, _yaw[i]) * Basis(Vector3.RIGHT, pitch)
		var sole: Vector3 = _plant[i]
		if ko > 0.3: sole = sole.lerp(hips + fwd * Vector3(0.10 * s, -0.10, 0.62 - 0.14 * i), clampf(ko * 2.0 - 0.8, 0.0, 1.0))
		var ankle: Vector3 = sole + fb * Vector3(0, _rest[FOOT_L].y, _rest[FOOT_L].z)
		var l1 := 0.405; var l2 := 0.396
		var d := ankle - hip
		if d.length() > (l1 + l2) * 0.995: ankle = hip + d.normalized() * (l1 + l2) * 0.995; fb = fb * Basis(Vector3.RIGHT, -0.35)
		var kn := Kit.elbow(hip, ankle, l1, l2, Basis(Vector3.UP, _yaw[i] - 0.18 * s) * Vector3(0, 0.1, -1))
		var face := Basis(Vector3.UP, _yaw[i]) * Vector3.FORWARD
		_pose(THIGH_L + i * 3, Kit.aim(_rest[SHIN_L + i * 3] - _rest[THIGH_L + i * 3], Vector3.FORWARD, kn - hip, face + Vector3(0, 0.01, 0)), hip)
		_pose(SHIN_L + i * 3, Kit.aim(_rest[FOOT_L + i * 3] - _rest[SHIN_L + i * 3], Vector3.FORWARD, ankle - kn, face + Vector3(0, 0.01, 0)), kn)
		_pose(FOOT_L + i * 3, fb, ankle)


func _land(i: int, sp: float) -> void:
	if sp < 0.25 or player.in_menu: return
	var p: Vector3 = _plant[i]
	Events.footstep.emit(player.pid, p, clampf(sp / 5.0, 0.15, 1.0))
	if Game.atmosphere and Game.atmosphere.has_method("stamp_snow"):
		Game.atmosphere.stamp_snow(p, 0.13, 0.05, Basis(Vector3.UP, _yaw[i]) * Vector3.FORWARD)


## Limp hands while knocked out.
func ko_hand(i: int, live: Transform3D, k: float) -> Transform3D:
	var s := -1.0 if i == 0 else 1.0
	var rest := chest_xf * Transform3D(Basis.from_euler(Vector3(-1.3, 0, 0.3 * s)), Vector3(0.30 * s, -0.34, -0.16))
	rest.origin.y = maxf(rest.origin.y, player.global_position.y + 0.09)
	return live.orthonormalized().interpolate_with(rest.orthonormalized(), smoothstep(0.0, 0.5, k))


static var _breath_mat: Array = []
func _make_breath() -> void:
	if _breath_mat.is_empty():
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, -0.12, -1); pm.spread = 9.0; pm.initial_velocity_min = 0.45; pm.initial_velocity_max = 0.8
		pm.gravity = Vector3(0, 0.10, 0); pm.damping_min = 0.5; pm.damping_max = 0.8
		pm.angle_min = -180; pm.angle_max = 180; pm.angular_velocity_min = -18; pm.angular_velocity_max = 18
		var c := CurveTexture.new(); c.curve = Curve.new(); c.curve.add_point(Vector2(0, 0.16)); c.curve.add_point(Vector2(1, 1)); pm.scale_curve = c
		pm.scale_min = 0.7; pm.scale_max = 1.2
		var g := GradientTexture1D.new(); g.gradient = Gradient.new()
		g.gradient.offsets = PackedFloat32Array([0, 0.12, 0.45, 1]); g.gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
		pm.color_ramp = g
		var q := QuadMesh.new(); q.size = Vector2(0.30, 0.30)
		var sm := ShaderMaterial.new(); sm.shader = Kit.res("shaders/breath.gdshader"); sm.set_shader_parameter("noise_tex", Kit.res("tex/detail.png")); q.material = sm
		_breath_mat = [pm, q]
	breath = GPUParticles3D.new(); breath.process_material = _breath_mat[0]; breath.draw_pass_1 = _breath_mat[1]
	breath.amount = 14; breath.lifetime = 1.5; breath.emitting = false; breath.local_coords = false; breath.explosiveness = 0.0
	breath.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; breath.visibility_range_end = 22.0
	breath.visibility_aabb = AABB(Vector3(-1.5, -1, -2), Vector3(3, 2.5, 4))
	add_child(breath)
	Settings.watch("gfx/particles", self, func(v): breath.amount_ratio = clampf(float(v), 0.15, 1.0))


func _breathe(delta: float, eye: Transform3D) -> void:
	_breath_t += delta * (1.0 + minf(player.velocity.length() * 0.28, 1.2))
	var phase := fmod(_breath_t + player.pid * 1.7, 3.6)
	var on: bool = phase < 0.75 and player.alive
	if breath.emitting != on: breath.emitting = on
	if on: breath.global_transform = Transform3D(eye.basis.orthonormalized(), eye * Vector3(0, -0.085, -0.07))
