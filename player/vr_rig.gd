extends Node
## Headset + two controllers. Turns tracked poses into the player's body, moves the play space,
## and runs the snow handling: reach, scoop, squeeze, throw, pouch, shield grabbing.

const Bind := preload("res://player/binding.gd")
const Arm := preload("res://player/arm_model.gd")
const Est := preload("res://player/throw_estimator.gd")
const Comfort := preload("res://player/comfort.gd")
const Arc := preload("res://player/arc.gd")
const Kit := preload("res://player/kit.gd")

const EYE_TARGET := 1.64
const CROUCH_DROP := 0.55
const THROW_BASE_LIFT_DEG := 11.0  # compensates natural downward follow-through on VR grip release
## Pitch from the OpenXR grip pose to "fingers forward" for controllers whose handle leans differently.
const GRIP_PITCH := {
	"/interaction_profiles/oculus/touch_controller": -60.0, "/interaction_profiles/facebook/touch_controller_pro": -60.0,
	"/interaction_profiles/meta/touch_controller_plus": -60.0, "/interaction_profiles/meta/touch_plus_controller": -60.0, "/interaction_profiles/meta/touch_pro_controller": -60.0,
	"/interaction_profiles/bytedance/pico4_controller": -40.0, "/interaction_profiles/bytedance/pico4s_controller": -40.0,
	"/interaction_profiles/valve/index_controller": -62.0, "/interaction_profiles/valve/frame_controller_valve": -60.0,
}

class HandState:
	var i := 0
	var ctl: XRController3D
	var est := Est.new()
	var grip := 0.0
	var trig := 0.0
	var src := 0                  # 1 = grip started the grab, 2 = trigger
	var down := false             # grab control pressed
	var peak := 0.0
	var valley := 0.0             # lowest since the last release, so half-open hands can re-grab
	var toggled := false          # toggle mode: ball stays until the second press ends
	var arm_release := false
	var auto_ball := false        # access/auto_scoop: ball is there without a button
	var auto_peak := 0.0
	var other_prev := 0.0         # packing squeeze edge
	var since_throw := 9.0
	var swing_v := Vector3.ZERO
	var palm := Vector3.ZERO      # world
	var hand_off := Transform3D.IDENTITY   # controller -> hand model
	var has_touch := false
	var profile := ""
	var pulses: Array = []        # [delay, amp, dur]
	var crunch_t := 0.0

var player: Node
var view: Node
var origin: XROrigin3D
var cam: XRCamera3D
var h: Array[HandState] = []
var arms: Array = []
var comfort: MeshInstance3D

var _xr: XRInterface
var _clock := 0.0
var _seat := 0.0                 # extra height from seated posture
var _seat_wait := 0.6
var _seat_sum := 0.0
var _seat_n := 0
var _crouch_k := 0.0
var _crouch_on := false
var _btn := {}                   # binding -> was pressed
var _turn_ready := true
var _turn_v := 0.0
var _y := 0.0                    # smoothed floor height under the play space
var _wall_t := 0.0
var _in_wall := false
var _swing := 0.0
var _tele_on := false
var _tele_ok := false
var _tele_to := Vector3.ZERO
var _tele_cd := 0.0
var _beam: MultiMeshInstance3D
var _marker: MeshInstance3D
var _path: MultiMeshInstance3D
var _off_pose := Transform3D.IDENTITY
var _off_up := 0.0
var _vig_moving := 0.0
var _ax_hold := 0.0


func _ready() -> void:
	_xr = XRServer.primary_interface if XRServer.primary_interface else XRServer.find_interface("OpenXR")
	origin = XROrigin3D.new(); origin.name = "XROrigin"; view.add_child(origin); origin.current = true
	cam = XRCamera3D.new(); cam.name = "XRCamera"; cam.near = 0.05; cam.far = 700.0; origin.add_child(cam); cam.make_current()
	cam.cull_mask = 0xFFFFF
	for i in 5:
		if i != player.slot: cam.set_cull_mask_value(Kit.LAYER_VIEWMODEL + i + 1, false)
	cam.set_cull_mask_value(Kit.LAYER_SELF + player.slot + 1, false)
	for i in 2:
		var s := HandState.new(); s.i = i
		s.ctl = XRController3D.new(); s.ctl.name = "Left" if i == 0 else "Right"
		s.ctl.tracker = &"left_hand" if i == 0 else &"right_hand"; s.ctl.pose = &"grip"; s.ctl.show_when_tracked = false
		origin.add_child(s.ctl); h.append(s)
		_set_offset(s)
		var a := Arm.create(player.jacket_color(), 1 << (Kit.LAYER_VIEWMODEL + player.slot)); a.name = "Arm%d" % i
		add_child(a); a.top_level = true; arms.append(a)
	comfort = Comfort.new(); comfort.layers = 1 << (Kit.LAYER_VIEWMODEL + player.slot); cam.add_child(comfort)
	Settings.watch("vr/world_scale", self, func(v): origin.world_scale = v)
	Settings.watch("vr/posture", self, func(_v): _calibrate())
	Settings.watch("vr/dominant_hand", self, func(_v): _assign_hands())
	Settings.watch("access/one_handed", self, func(_v): _assign_hands())
	if _xr and _xr.has_signal("pose_recentered"): _xr.connect("pose_recentered", _on_recentered)
	if _xr and _xr.has_signal("session_focussed"): _xr.connect("session_focussed", _calibrate)


func _exit_tree() -> void:
	if is_instance_valid(origin): origin.queue_free()


func move_view(v: Node) -> void:
	view = v; origin.get_parent().remove_child(origin); v.add_child(origin); origin.current = true; cam.make_current()


func camera() -> Camera3D: return cam
func set_tint(c: Color) -> void: for a in arms: a.mesh_node.set_instance_shader_parameter("tint", c)
func solo() -> int: return int(Settings.value("access/one_handed")) - 1      # -1 both hands, else the only one
func main_hand() -> int: return solo() if solo() >= 0 else int(Settings.value("vr/dominant_hand"))
func hand_visible(i: int) -> bool: return player.alive and (solo() < 0 or solo() == i or not player.in_menu)


func _assign_hands() -> void:
	player.shield_hand = 1 - main_hand()


func _role(r: String) -> Array:
	if solo() >= 0: return [solo()]
	var mv := int(Settings.value("ctl/move_hand"))
	match r:
		"move": return [mv]
		"turn": return [1 - mv]
		"left": return [0]
		"right": return [1]
	return [0, 1]


func _set_offset(s: HandState) -> void:
	var tr := XRServer.get_tracker(s.ctl.tracker) as XRControllerTracker
	var prof: String = tr.profile if tr else ""
	if prof == s.profile and prof != "": return
	s.profile = prof
	var side := 1.0 if s.i == 1 else -1.0
	s.hand_off = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(GRIP_PITCH.get(prof, -50.0))), Vector3.ZERO) * Transform3D(Basis.IDENTITY, Vector3(0.020 * side, 0.0, 0.066))


# ---------------------------------------------------------------- placing the play space
func on_spawn(xf: Transform3D) -> void:
	_y = xf.origin.y; _crouch_on = false
	var want := xf.basis.get_euler().y; var have := (origin.global_basis * cam.basis).get_euler().y
	origin.global_basis = Basis(Vector3.UP, wrapf(origin.global_rotation.y + angle_difference(have, want), -PI, PI))
	var head := origin.global_basis * cam.position
	origin.global_position = Vector3(xf.origin.x - head.x, xf.origin.y + _lift(), xf.origin.z - head.z)
	comfort.blink()


func _on_recentered() -> void:
	_calibrate()
	XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)


func _calibrate() -> void:
	_seat_wait = 0.5; _seat_sum = 0.0; _seat_n = 0


func _lift() -> float:
	return _seat + float(Settings.value("vr/height_offset")) - CROUCH_DROP * _crouch_k


func _measure(delta: float) -> void:
	var posture: int = int(Settings.value("vr/posture"))
	var cy: float = cam.position.y
	var tracked: bool = cam.position.length_squared() > 0.0001
	# In standing mode, a floor-referenced runtime (STAGE / LOCAL_FLOOR) already places the eyes
	# at real height above the floor. Never keep a no-floor lift once a real floor height is seen.
	if posture == 0 and cy > 0.70:
		_seat = 0.0
		_seat_wait = -1.0
		return
	# In seated mode, re-calibrate if tracking settled after an early near-zero sample.
	if posture == 1 and _seat_wait < 0.0 and tracked and cy + _seat > 2.25:
		_seat = clampf(EYE_TARGET - cy, 0.0, 1.65)
		return
	if _seat_wait < 0.0:
		return
	_seat_wait -= delta
	if tracked:
		_seat_sum += cy
		_seat_n += 1
	if _seat_wait < 0.0 and _seat_n > 0:
		var y := _seat_sum / _seat_n
		if posture == 1:
			_seat = clampf(EYE_TARGET - y, 0.0, 1.65)
		elif absf(y) < 0.30:
			# Only lift in standing mode when the runtime has no floor (LOCAL origin at head).
			_seat = EYE_TARGET - y
		else:
			_seat = 0.0


# ---------------------------------------------------------------- frame
func update(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.05)
	var hz: float = _xr.get_display_refresh_rate() if _xr and _xr.has_method("get_display_refresh_rate") else 0.0
	_clock += maxf(1.0, roundf(real * hz)) / hz if hz > 30.0 else real
	_measure(real)
	for s in h: _read(s, real)
	_locomotion(real, delta)
	_present()
	for s in h: _hand(s, real)
	_fingers()
	_buttons(real)
	_comfort(real)
	_play_pulses(real)
	_aim_arc()


func _read(s: HandState, delta: float) -> void:
	_set_offset(s)
	s.grip = maxf(s.ctl.get_float("grip"), 1.0 if s.ctl.is_button_pressed("grip_click") and s.ctl.get_float("grip") < 0.05 else 0.0)
	s.trig = s.ctl.get_float("trigger")
	s.since_throw += delta
	if s.ctl.get_has_tracking_data(): s.est.add(s.ctl.position, s.ctl.quaternion, _clock)
	s.swing_v = origin.global_basis * s.est.current(Vector3.ZERO, 4)


func _present() -> void:
	var p := player
	var head := cam.global_transform.orthonormalized()
	p.head_xf = head
	var only := solo()
	for i in 2:
		if only >= 0 and i != only: continue
		var s := h[i]
		p.hand_xf[i] = s.ctl.global_transform.orthonormalized() * s.hand_off
		s.palm = p.hand_xf[i] * Vector3(-0.030 if i == 1 else 0.030, 0, -0.085)
	# torso yaw: follows the head lazily, the hands a little
	var hy := head.basis.get_euler().y
	if absf(head.basis.z.y) > 0.92: hy = p.body_yaw          # looking straight down/up: yaw is meaningless
	var hv: Vector3 = p.velocity; var moving := Vector2(hv.x, hv.z).length() > 0.4
	var d := angle_difference(p.body_yaw, hy); var free := 0.12 if moving else 0.45
	if absf(d) > free: p.body_yaw = wrapf(p.body_yaw + (d - signf(d) * free) * (1.0 - exp(-get_process_delta_time() * 10.0)), -PI, PI)
	if only >= 0: _virtual_arm(1 - only)
	var bs := Basis(Vector3.UP, p.body_yaw)
	var show_arms: bool = p.alive and not p.in_menu
	for i in 2:
		arms[i].visible = show_arms
		if show_arms:
			var sd := -1.0 if i == 0 else 1.0
			var neck := head.origin + head.basis * Vector3(0, -0.10, 0.09)
			var sh := neck + bs * Vector3(0.185 * sd, -0.13, 0.03)
			arms[i].solve(sh, p.hand_xf[i], bs * Vector3(0.75 * sd, -1.0, 0.35))
	p.shield_up = p.shield.active() and p.shield.normal().dot(-head.basis.z) > 0.3 and absf(p.shield.global_position.y - head.origin.y) < 0.55


## One-handed play: the other arm carries the shield by itself and lifts it when something comes.
func _virtual_arm(i: int) -> void:
	var p := player; var sd := -1.0 if i == 0 else 1.0
	var th: Dictionary = p.shield.incoming()
	_off_up = move_toward(_off_up, 1.0 if th else 0.0, get_process_delta_time() * (7.0 if th else 1.6))
	var body := Transform3D(Basis(Vector3.UP, p.body_yaw), Vector3(p.head_xf.origin.x, p.head_xf.origin.y, p.head_xf.origin.z))
	var low := Transform3D(Basis.from_euler(Vector3(0.1, -0.9 * sd * -1.0, 0)), Vector3(0.24 * sd, -0.55, -0.24))
	var up := Transform3D(Basis.from_euler(Vector3(0.05, 1.50 * sd, 0)), Vector3(-0.11 * sd, -0.24, -0.42))
	p.hand_xf[i] = body * low.interpolate_with(up, smoothstep(0.0, 1.0, _off_up))
	for q in 5: p.curls[i][q] = 0.9


# ---------------------------------------------------------------- hands and snow
func _grab_value(s: HandState) -> float:
	match s.src:
		1: return s.grip
		2: return s.trig
	match int(Settings.value("throw/grab_button")):
		0: return s.grip
		1: return s.trig
	return maxf(s.grip, s.trig)


func _hand(s: HandState, delta: float) -> void:
	var p := player
	if solo() >= 0 and s.i != solo(): return
	if not p.alive or Game.menu_open or p.in_menu:
		s.down = false; s.src = 0; return
	var val := _grab_value(s)
	var pressed := false; var released := false
	if not s.down:
		s.valley = minf(s.valley, val)
		if val > maxf(0.42, s.valley + 0.28):
			s.down = true; pressed = true; s.peak = val
			if s.src == 0: s.src = 1 if s.grip >= s.trig else 2
			if int(Settings.value("throw/grab_button")) < 2: s.src = int(Settings.value("throw/grab_button")) + 1
	else:
		s.peak = maxf(s.peak, val)
		if val < s.peak * (1.0 - float(Settings.value("throw/release_threshold"))) or val < 0.06:
			s.down = false; released = true; s.valley = val; s.src = 0
	var full: bool = p.held_type[s.i] >= 0
	var toggle: bool = Settings.value("throw/grab_mode") == 1
	var holds_shield: bool = p.shield.state == p.shield.HELD and p.shield_hand == s.i and not p.shield.broken
	if holds_shield:
		if released and Settings.value("shield/mount") == 2 and solo() < 0:
			p.shield.state = p.shield.BACK; haptic(s.i, 0.5, 0.05)
		return
	if pressed and not full: _try_grab(s)
	elif pressed and full and toggle: s.arm_release = true
	elif s.down and not full and not pressed: _dig(s)
	if released and full:
		if not toggle or s.arm_release or s.auto_ball: _let_go(s)
	full = p.held_type[s.i] >= 0
	if full: _squeeze(s, delta)
	# automatic snowballs: refill, and let the ball go at the fastest point of a swing without any button
	if Settings.value("access/auto_scoop") and not p.frozen:
		if not full and s.since_throw > 0.7 and (s.i == main_hand()) and not s.down:
			p.scoop(s.i, s.palm, 0.8); s.auto_ball = true; s.auto_peak = 0.0; crunch(s, 0.5, 4)
		elif full and s.auto_ball and not s.down:
			var v := s.swing_v.length(); s.auto_peak = maxf(s.auto_peak, v)
			if s.auto_peak > 3.6 and v < s.auto_peak * 0.86: _let_go(s)
			elif v < 1.0: s.auto_peak = 0.0


func _try_grab(s: HandState) -> void:
	var p := player; var o := h[1 - s.i]
	s.arm_release = false; s.auto_ball = false
	if p.frozen: return
	if p.pouch.near(s.palm) and p.pouch_take(s.i):
		haptic(s.i, 0.5, 0.05); return
	if p.held_type[o.i] >= 0 and s.palm.distance_to(o.palm) < 0.13 and solo() < 0:      # hand over
		p.held_type[s.i] = p.held_type[o.i]; p.held_q[s.i] = p.held_q[o.i]; p.held_grow[s.i] = 1.0; p.held_type[o.i] = -1
		haptic(s.i, 0.4, 0.04); return
	if p.shield.state == p.shield.BACK and s.i == p.shield_hand and not p.shield.broken:
		var l: Vector3 = p.head_xf.affine_inverse() * s.palm
		if l.z > 0.0 and l.y > -0.5 and s.palm.distance_to(p.shield.global_position) < 0.55:
			p.shield.state = p.shield.HELD; haptic(s.i, 0.8, 0.08); return
	var at: Vector3 = p.find_snow(s.palm, float(Settings.value("throw/reach_assist")), Settings.value("throw/ground_scoop"))
	if at != Vector3.INF: _scoop(s, at)


## Fist already closed when it plunges into snow: that scoops too.
func _dig(s: HandState) -> void:
	if player.frozen or s.since_throw < 0.25: return
	s.crunch_t -= get_process_delta_time()
	if s.crunch_t > 0.0: return
	s.crunch_t = 0.05
	var reach := maxf(float(Settings.value("throw/reach_assist")) * 0.6, 0.12)
	var at: Vector3 = player.find_snow(s.palm, reach, Settings.value("throw/ground_scoop"))
	if at != Vector3.INF: _scoop(s, at)


func _scoop(s: HandState, at: Vector3) -> void:
	player.scoop(s.i, at); s.other_prev = 1.0; s.arm_release = false
	crunch(s, 0.75, 6)


## Packing. The control that is not holding the ball squeezes it; or press and rub both hands together.
func _squeeze(s: HandState, delta: float) -> void:
	var p := player; var q: float = p.held_q[s.i]
	if q >= 1.0: return
	var mode := int(Settings.value("throw/packing"))
	if mode == 0 or p.has_effect(Defs.Power.RAPID_PACK):
		p.pack(s.i, 1.0); crunch(s, 0.7, 4); return
	if mode == 1 or solo() >= 0:
		var v := s.trig if s.src != 2 else s.grip
		if s.src == 0: v = maxf(s.trig, s.grip)
		var rise := v - s.other_prev
		if rise > 0.0: p.pack(s.i, rise * 0.42)
		if v > 0.6 and s.other_prev <= 0.6: p.pack(s.i, 0.06, true); crunch(s, 0.45 + 0.5 * q, 4)
		if v > 0.6: p.pack(s.i, delta * 0.35)
		s.other_prev = v
	if solo() < 0:
		var o := h[1 - s.i]
		var ball: Vector3 = p.hand_xf[s.i] * p.hands[s.i].ball_center(0.05)
		if o.palm.distance_to(ball) < 0.125:
			var rub := (o.swing_v - s.swing_v).length()
			p.pack(s.i, delta * (0.55 + clampf(rub, 0.0, 1.5) * 1.3))
			s.crunch_t -= delta
			if s.crunch_t <= 0.0:
				s.crunch_t = randf_range(0.05, 0.11); var a: float = 0.25 + 0.45 * float(p.held_q[s.i])
				s.pulses.append([0.0, a, 0.02]); o.pulses.append([0.0, a, 0.02])
				if randf() < 0.25: p.pack(s.i, 0.0, true)
	if p.held_q[s.i] >= 1.0:       # solid: one crisp knock tells the hand it is done
		s.pulses.append([0.03, 1.0, 0.035])


func _let_go(s: HandState) -> void:
	var p := player
	var ball_local: Vector3 = s.hand_off * p.hands[s.i].ball_center(p.held_radius(s.i))
	var frames := int(Settings.value("throw/smoothing"))
	var v := origin.global_basis * s.est.estimate(ball_local, frames, _clock)
	s.auto_ball = false; s.arm_release = false; s.since_throw = 0.0
	var pos: Vector3 = p.hand_xf[s.i] * p.hands[s.i].ball_center(p.held_radius(s.i))
	if v.length() < 1.6 and p.pouch.near(s.palm) and p.pouch_store(s.i):
		haptic(s.i, 0.6, 0.06); return
	if v.length() < 1.1:
		p.throw_ball(s.i, pos, v + p.velocity); return
	var out: Vector3 = shape_throw(v) + p.velocity * 0.6
	var a: Array = p.aim_assist(pos, out)
	# Negate controller pitch angular velocity so an overhand flick imparts backspin (lift) instead of topspin (dive).
	p.throw_ball(s.i, pos, a[0], -(origin.global_basis * s.est.angular) * 0.45, a[1])
	haptic(s.i, clampf(0.25 + v.length() * 0.05, 0.0, 0.9), 0.045)


## throw/power and throw/angle_offset
static func shape_throw(v: Vector3) -> Vector3:
	v *= float(Settings.value("throw/power"))
	var flat := Vector3(v.x, 0, v.z)
	if flat.length() > 0.3:
		v = v.rotated(flat.normalized().cross(Vector3.UP), deg_to_rad(THROW_BASE_LIFT_DEG + float(Settings.value("throw/angle_offset"))))
	return v.limit_length(34.0)


func _fingers() -> void:
	var p := player
	for s in h:
		if solo() >= 0 and s.i != solo(): continue
		var c: PackedFloat32Array = p.curls[s.i]
		var tt := s.ctl.is_button_pressed("trigger_touch"); var th := s.ctl.is_button_pressed("primary_touch") or s.ctl.is_button_pressed("ax_touch") or s.ctl.is_button_pressed("by_touch")
		if tt or th: s.has_touch = true
		if not s.has_touch: tt = true; th = s.grip > 0.4
		var reach := 0.0
		if p.held_type[s.i] >= 0:
			var sq := maxf(s.trig if s.src != 2 else s.grip, 0.0)
			for q in 5: c[q] = 0.0
			p.ball_pose[s.i] = 1.0
			p.hands[s.i].splay = 0.0
			# fingertips press in while squeezing
			if sq > 0.1: p.ball_pose[s.i] = 1.0
			continue
		p.ball_pose[s.i] = 0.0
		c[0] = 0.55 + 0.45 * s.grip if th else 0.10 + 0.25 * s.grip
		c[1] = maxf(s.trig, 0.22 if tt else 0.0)
		for q in range(2, 5): c[q] = maxf(s.grip, 0.14 + 0.03 * q)
		# an open hand close to snow stretches out, ready to scoop
		if s.grip < 0.15 and s.trig < 0.15 and not p.in_menu and s.palm.y - p.global_position.y < 0.35: reach = 0.8
		if p.shield.active() and p.shield.state == p.shield.HELD and p.shield_hand == s.i:
			for q in 5: c[q] = 0.95
		p.hands[s.i].splay = reach


# ---------------------------------------------------------------- locomotion
func _stick(i: int) -> Vector2:
	var v := h[i].ctl.get_vector2("primary"); var dz: float = Settings.value("ctl/deadzone"); var l := v.length()
	if l < 0.01:   # Vive wands and some WMR report the pad as "secondary"
		v = h[i].ctl.get_vector2("secondary"); l = v.length()
	return Vector2.ZERO if l < dz else v / l * clampf((l - dz) / (0.95 - dz), 0.0, 1.0)


func _pivot(angle: float) -> void:
	var c := cam.global_position
	var x := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
	origin.global_transform = Transform3D(x.basis * origin.global_basis, c + x.basis * (origin.global_position - c))
	player.body_yaw = wrapf(player.body_yaw + angle, -PI, PI)


func _turn(delta: float, x: float) -> void:
	_turn_v = 0.0
	match int(Settings.value("vr/turn_mode")):
		0:
			if absf(x) < 0.35: _turn_ready = true
			elif absf(x) > 0.65 and _turn_ready:
				_turn_ready = false
				_pivot(-signf(x) * deg_to_rad([22.5, 30.0, 45.0, 60.0, 90.0][int(Settings.value("vr/snap_angle"))]))
				if Settings.value("vr/fade_on_teleport"): comfort.blink()
		1:
			_turn_v = x * absf(x) * deg_to_rad(float(Settings.value("vr/smooth_turn_speed")))
			if _turn_v != 0.0: _pivot(-_turn_v * delta)


func _locomotion(real: float, delta: float) -> void:
	var p := player
	var blocked: bool = Game.menu_open or p.in_menu or not p.alive
	var mv: int = _role("move")[0]; var tn: int = _role("turn")[0]
	var stick := Vector2.ZERO if blocked else _stick(mv)
	var tx := 0.0 if Game.menu_open else _stick(tn).x
	if solo() >= 0:       # one stick: push sideways to turn, forward/back to walk
		tx = tx if absf(tx) > absf(_stick(tn).y) * 1.2 else 0.0; stick.x = 0.0
	_turn(real, tx)
	# 1. the body follows the real head (room-scale steps)
	var before: Vector3 = p.global_position
	var head := cam.global_position
	var to := Vector3(head.x - before.x, 0, head.z - before.z)
	if to.length() > 0.003 and not blocked or p.in_menu and to.length() > 0.003:
		var col: KinematicCollision3D = p.move_and_collide(to.limit_length(0.5)) if p._world_ready() else null
		if col: p.move_and_collide(col.get_remainder().slide(col.get_normal()) * Vector3(1, 0, 1))
		elif not p._world_ready(): p.global_position += to
	# 2. artificial movement carries body and play space together
	var mode := int(Settings.value("vr/locomotion"))
	var wish := Vector3.ZERO; var sprint := false
	var ref := cam.global_basis if Settings.value("vr/move_direction") == 0 else h[mv].ctl.global_basis * Basis(Vector3.RIGHT, deg_to_rad(-60.0))
	var fwd := Vector3(-ref.z.x, 0, -ref.z.z)
	if fwd.length() < 0.15: fwd = Basis(Vector3.UP, p.body_yaw) * Vector3.FORWARD
	fwd = fwd.normalized(); var right := fwd.cross(Vector3.UP)
	match mode:
		0:
			wish = right * stick.x + fwd * stick.y
			if Settings.value("vr/sprint"):
				if h[mv].ctl.is_button_pressed("primary_click"): _btn["run"] = true
				if stick.y < 0.5: _btn["run"] = false
				sprint = _btn.get("run", false)
		1: _teleport(real, stick, mv, blocked)
		2:
			wish = Basis(Vector3.UP, p.body_yaw) * Vector3.FORWARD * _arm_swing(real, blocked); sprint = _swing > 0.85 and Settings.value("vr/sprint")
	if mode != 1 and _tele_on: _tele_end()
	var a: Vector3 = p.global_position
	p.locomote(wish, float(Settings.value("vr/move_speed")), sprint, _take("jump_now"), delta)
	var moved: Vector3 = p.global_position - a
	origin.global_position += Vector3(moved.x, 0, moved.z)
	# 3. height: glide over steps, but stay exact in the air
	var py: float = p.global_position.y
	_y = lerpf(_y, py, 1.0 - exp(-real * 16.0)) if p.on_ground and absf(_y - py) < 0.6 else py
	_crouch_k = move_toward(_crouch_k, 1.0 if _crouch_on and Settings.value("vr/crouch_button") and p.alive else 0.0, real * 5.0)
	origin.global_position.y = _y + _lift()
	var eye: float = cam.global_position.y - py
	p.crouching = eye < 1.18
	p.set_body_height(eye + 0.10)
	# pushed far off the body (head through a wall, or the player walked away through one): bring the space along
	var gap := Vector2(cam.global_position.x - p.global_position.x, cam.global_position.z - p.global_position.z)
	if gap.length() > 1.2: origin.global_position -= Vector3(gap.x, 0, gap.y); comfort.blink()
	_vig_moving = clampf(Vector2(moved.x, moved.z).length() / maxf(delta, 0.001) / 3.0, 0.0, 1.0) if mode != 1 else 0.0


func _take(k: String) -> bool:
	var v: bool = _btn.get(k, false); _btn[k] = false; return v


## Both hands pumping in opposition = walking pace.
func _arm_swing(delta: float, blocked: bool) -> float:
	var l := h[0].swing_v; var r := h[1].swing_v; var goal := 0.0
	if not blocked and not h[0].down and not h[1].down and l.length() < 5.0 and r.length() < 5.0:
		var f := Basis(Vector3.UP, player.body_yaw) * Vector3.FORWARD
		var a := l.dot(f) + l.y * 0.6; var b := r.dot(f) + r.y * 0.6
		if a * b < 0.0: goal = clampf((absf(a) + absf(b)) * 0.36 - 0.12, 0.0, 1.0)
	_swing = lerpf(_swing, goal, 1.0 - exp(-delta * (6.0 if goal > _swing else 2.2)))
	return _swing if _swing > 0.08 else 0.0


func _teleport(delta: float, stick: Vector2, hand: int, blocked: bool) -> void:
	_tele_cd -= delta
	if _beam == null:
		var bits: int = 1 << (Kit.LAYER_VIEWMODEL + int(player.slot))
		_beam = Arc.new(); _beam.setup(bits, Color(0.7, 0.88, 1.0, 0.8)); add_child(_beam)
		_marker = MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(0.9, 0.9); pm.subdivide_width = 6; pm.subdivide_depth = 6; _marker.mesh = pm
		var m := ShaderMaterial.new(); m.shader = Kit.res("shaders/marker.gdshader"); _marker.material_override = m
		_marker.layers = bits; _marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _marker.top_level = true; _marker.visible = false; add_child(_marker)
	if blocked or player.frozen: _tele_end(); return
	if stick.y > 0.6: _tele_on = true
	elif _tele_on and stick.length() < 0.35:
		if _tele_ok and _tele_cd <= 0.0:
			var d: Vector3 = _tele_to - player.global_position
			player.global_position = _tele_to + Vector3(0, 0.02, 0); player.velocity = Vector3.ZERO
			origin.global_position += Vector3(d.x, 0, d.z); _y = _tele_to.y; player.avatar.snap()
			_tele_cd = d.length() / player.speed_limit() * 0.8     # no faster than running there
			if Settings.value("vr/fade_on_teleport"): comfort.blink()
			Events.footstep.emit(player.pid, _tele_to, 0.8)
		_tele_end(); return
	if not _tele_on: return
	var b := h[hand].ctl.global_transform.orthonormalized() * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-45.0)), Vector3.ZERO)
	var pts := PackedVector3Array(); var p := b.origin; var v := -b.basis.z * 7.5
	_tele_ok = false
	var space := player.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	for k in 26:
		pts.append(p); v += Vector3.DOWN * 9.8 * 0.055; var n := p + v * 0.055
		var r := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, n, Defs.L_WORLD | Defs.L_DYNAMIC))
		if r:
			pts.append(r.position); _tele_to = r.position; _tele_ok = r.normal.y > 0.72; break
		var gy: float = Game.world.ground_height(n.x, n.z) if Game.world.has_method("ground_height") else 0.0
		if n.y < gy: _tele_to = Vector3(n.x, gy, n.z); pts.append(_tele_to); _tele_ok = true; break
		p = n
	if _tele_ok:   # room for a body there?
		var q := PhysicsShapeQueryParameters3D.new(); var c := CapsuleShape3D.new(); c.radius = 0.22; c.height = 1.2; q.shape = c
		q.transform.origin = _tele_to + Vector3(0, 0.62 + 0.30, 0); q.collision_mask = Defs.L_WORLD | Defs.L_DYNAMIC
		_tele_ok = space.intersect_shape(q, 1).is_empty() and _tele_to.y - player.global_position.y < 1.6
	var col := Color(0.72, 0.90, 1.0, 0.85) if _tele_ok and _tele_cd <= 0.0 else Color(1.0, 0.42, 0.32, 0.7)
	_beam.set_color(col); _beam.draw(pts, 0.008)
	_marker.visible = _tele_ok; (_marker.material_override as ShaderMaterial).set_shader_parameter("col", col)
	_marker.global_transform = Transform3D(Basis(Vector3.UP, player.body_yaw), _tele_to + Vector3(0, 0.05, 0))


func _tele_end() -> void:
	_tele_on = false; _tele_ok = false
	if _beam: _beam.visible = false; _marker.visible = false


# ---------------------------------------------------------------- buttons
func _bound(key: String) -> bool:
	var b := Bind.vr(Settings.value(key))
	for i in _role(b[1]):
		if h[i].ctl.is_button_pressed(b[0]): return true
	return false


func _edge(key: String) -> bool:
	var now := _bound(key); var was: bool = _btn.get(key, false); _btn[key] = now
	return now and not was


func _buttons(delta: float) -> void:
	var p := player
	if Game.menu_open or p.in_menu or not p.alive: return
	var same := solo() >= 0 and Bind.vr(Settings.value("ctl/vr_jump"))[0] == Bind.vr(Settings.value("ctl/vr_power"))[0]
	var jump := false; var power := false
	if same:       # one controller: tap = jump, hold = powerup
		if _bound("ctl/vr_jump"):
			_ax_hold += delta
			if _ax_hold > 0.45 and _ax_hold - delta <= 0.45: power = true
		else:
			jump = _ax_hold > 0.0 and _ax_hold <= 0.45; _ax_hold = 0.0
	else: jump = _edge("ctl/vr_jump"); power = _edge("ctl/vr_power")
	if jump and Settings.value("vr/jump") and p.on_ground: _btn["jump_now"] = true
	if power and not p.frozen and Game.powerups and Game.powerups.has_method("use_held"): Game.powerups.use_held(p.pid)
	if _edge("ctl/vr_crouch") and Settings.value("vr/crouch_button"): _crouch_on = not _crouch_on


# ---------------------------------------------------------------- comfort
func _comfort(delta: float) -> void:
	var p := player
	var level: float = [0.0, 0.42, 0.68, 0.92][int(Settings.value("vr/vignette"))]
	var k := _vig_moving
	if Settings.value("vr/vignette_turn"): k = maxf(k, clampf(absf(_turn_v) / 1.6, 0.0, 1.0))
	comfort.vignette = level * k
	_wall_t -= delta
	if _wall_t <= 0.0:
		_wall_t = 0.05; _in_wall = false
		if Settings.value("vr/boundary_fade") and p._world_ready():
			var q := PhysicsShapeQueryParameters3D.new(); var s := SphereShape3D.new(); s.radius = 0.07; q.shape = s
			q.transform.origin = cam.global_position; q.collision_mask = Defs.L_WORLD
			_in_wall = not p.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
			if not _in_wall:    # head beyond a thin wall: no line of sight back to the body
				var chest: Vector3 = p.global_position + Vector3(0, clampf(cam.global_position.y - p.global_position.y, 0.5, 1.6), 0)
				if chest.distance_to(cam.global_position) > 0.12:
					_in_wall = not p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(chest, cam.global_position, Defs.L_WORLD)).is_empty()
	comfort.fade = 1.0 if _in_wall else 0.0
	comfort.ko = p.ko_blend * (0.0 if p.alive else 1.0) if not p.alive else p.ko_blend
	comfort.update(delta)


func on_damaged(d: Dictionary, vel: Vector3) -> void:
	for s in h: s.pulses.append([0.05, 0.6 if d.headshot else 0.35, 0.10])
	if not Settings.value("vr/horizon_lock"):       # opt-in: a real shove
		player.velocity += Vector3(vel.x, 0, vel.z).normalized() * clampf(vel.length() * 0.12, 0.0, 2.2)


func on_blocked(info: Dictionary) -> void:
	var s := h[player.shield_hand] if solo() < 0 else h[solo()]
	s.pulses.append([0.0, clampf(0.5 + info.speed * 0.03, 0.0, 1.0), 0.07]); s.pulses.append([0.08, 0.35, 0.05]); s.pulses.append([0.15, 0.15, 0.05])


# ---------------------------------------------------------------- haptics
func haptic(hand: int, strength: float, seconds: float) -> void:
	if solo() >= 0: hand = solo()
	h[hand].pulses.append([0.0, strength, seconds])


## Snow grains giving way: a burst of tiny uneven ticks.
func crunch(s: HandState, strength: float, n: int) -> void:
	var t := 0.0
	for k in n:
		s.pulses.append([t, strength * randf_range(0.45, 1.0) * (1.0 - 0.5 * k / n), randf_range(0.010, 0.022)]); t += randf_range(0.018, 0.034)


func _play_pulses(delta: float) -> void:
	var gain: float = Settings.value("ctl/haptics_strength") if Settings.value("ctl/haptics") else 0.0
	for s in h:
		var best := 0.0; var dur := 0.0
		for k in range(s.pulses.size() - 1, -1, -1):
			var u: Array = s.pulses[k]; u[0] -= delta
			if u[0] <= 0.0:
				if u[1] > best: best = u[1]; dur = u[2]
				s.pulses.remove_at(k)
		if best * gain > 0.01: s.ctl.trigger_haptic_pulse("haptic", 0.0, clampf(best * gain, 0.0, 1.0), maxf(dur, 0.01), 0.0)


# ---------------------------------------------------------------- aim arc
func _aim_arc() -> void:
	var i := main_hand(); var on: bool = Settings.value("throw/trajectory") and player.held_type[i] >= 0 and player.alive and not Game.menu_open
	if not on:
		if _path: _path.visible = false
		return
	if _path == null:
		_path = Arc.new(); _path.setup(1 << (Kit.LAYER_VIEWMODEL + player.slot)); add_child(_path)
	var s := h[i]; var v := s.swing_v
	# swinging: what a release right now would do; still: a typical throw along the forearm
	v = shape_throw(v) if v.length() > 2.0 else (player.hand_xf[i].basis * Vector3(0, 0.25, -1)).normalized() * 10.0
	_path.show_path(player.hand_xf[i] * player.hands[i].ball_center(0.05), v, player.held_type[i], player)
