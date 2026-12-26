class_name UiVr
extends Node3D
## VR host of the menu: curved panel, laser pointers, fingertip poke, stick scrolling, hover haptics.
## Reads poses and buttons straight from the XR trackers, so it works with any player rig.

const PX := Vector2i(1600, 900)
const DENSITY := 1.5
const BASE_WIDTH := 2.15        # metres at 1.8 m and size 1.0
const CURVE := 2.4              # panel radius relative to its distance
const HANDS: Array[StringName] = [&"left_hand", &"right_hand"]
const LASER_LEN := 0.0

static var _simulated := {}     # hand -> {pose: Transform3D, trigger: float, stick: Vector2}, for tests

var menu: UiMenu
var vp: SubViewport
var panel: MeshInstance3D
var body: StaticBody3D
var shape: CollisionShape3D
var mat: ShaderMaterial
var width := 2.0
var height := 1.1
var radius := 4.0
var active := 1
var open := false
var hands: Array = []           # per hand state
var _away := 0.0
var _goal := Transform3D()
var _gliding := false
var _press_px := Vector2.ZERO
var _last_px := Vector2(-1, -1)
var _down := false
var _hover: Control
var _alpha := 0.0


static func tracker(hand: int) -> XRPositionalTracker:
	return XRServer.get_tracker(HANDS[hand]) as XRPositionalTracker


static func pulse(hand: int, strength: float, secs: float) -> void:
	if not Game.xr_active or not Settings.value("ctl/haptics"):
		return
	var vrp: Node = Game.players.vr_player() if Game.players and Game.players.has_method("vr_player") else null
	if vrp and vrp.has_method("haptic"):
		vrp.haptic(hand, strength, secs)
		return
	var xr := XRServer.primary_interface
	if xr:
		xr.trigger_haptic_pulse("haptic", HANDS[hand], 0.0, strength * float(Settings.value("ctl/haptics_strength")), secs, 0.0)


func setup(m: UiMenu, viewport: SubViewport) -> void:
	menu = m
	vp = viewport
	top_level = true
	panel = MeshInstance3D.new()
	mat = ShaderMaterial.new()
	mat.shader = preload("res://ui/vr/panel.gdshader")
	mat.set_shader_parameter("tex", vp.get_texture())
	mat.render_priority = 20
	panel.material_override = mat
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(panel)
	body = StaticBody3D.new()
	body.name = "PanelBody"
	body.collision_layer = Defs.L_UI
	body.collision_mask = 0
	shape = CollisionShape3D.new()
	body.add_child(shape)
	panel.add_child(body)
	for i in 2:
		var laser := MeshInstance3D.new()
		var im := ArrayMesh.new()
		laser.mesh = im
		_laser_mesh(im)
		var lm := ShaderMaterial.new()
		lm.shader = preload("res://ui/vr/laser.gdshader")
		lm.render_priority = 21
		laser.material_override = lm
		laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var dot := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2.ONE * 0.024
		dot.mesh = q
		var dm := ShaderMaterial.new()
		dm.shader = preload("res://ui/vr/dot.gdshader")
		dm.render_priority = 22
		dot.material_override = dm
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(laser)
		add_child(dot)
		hands.append({laser = laser, dot = dot, pose = Transform3D(), valid = false, trigger = false, poke = false, poke_ready = false, by = false})
	active = int(Settings.value("vr/dominant_hand"))
	for k in ["ui/menu_distance", "ui/menu_scale"]:
		Settings.watch(k, self, func(_v: Variant) -> void:
			if open: recenter(false))
	Events.player_respawned.connect(func(pid: int) -> void:
		if open:
			var vrp: Node = Game.players.vr_player() if Game.players and Game.players.has_method("vr_player") else null
			if vrp and vrp.pid == pid:
				recenter(true))
	_rebuild(1.0, 1.0)
	visible = false
	set_process(false)


## Two crossed ribbons, 1 m long along -Z.
func _laser_mesh(m: ArrayMesh) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 2:
		var s := Vector3(0.0026, 0, 0) if k == 0 else Vector3(0, 0.0026, 0)
		var v := [-s, s, s * 0.45 + Vector3(0, 0, -1), -s * 0.45 + Vector3(0, 0, -1)]
		var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_uv(uv[i])
			st.add_vertex(v[i])
	st.commit(m)


func _rebuild(dist: float, scale_: float) -> void:
	width = BASE_WIDTH * scale_
	height = width * PX.y / PX.x
	radius = maxf(dist * CURVE, width * 0.7)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 28
	for i in n:
		var u0 := float(i) / n
		var u1 := float(i + 1) / n
		var a0 := (u0 - 0.5) * width / radius
		var a1 := (u1 - 0.5) * width / radius
		var n0 := Vector3(-sin(a0), 0, cos(a0))
		var n1 := Vector3(-sin(a1), 0, cos(a1))
		var tl := Vector3(sin(a0) * radius, 0.5 * height, radius * (1.0 - cos(a0)))
		var tr := Vector3(sin(a1) * radius, 0.5 * height, radius * (1.0 - cos(a1)))
		var br := Vector3(sin(a1) * radius, -0.5 * height, radius * (1.0 - cos(a1)))
		var bl := Vector3(sin(a0) * radius, -0.5 * height, radius * (1.0 - cos(a0)))
		# Clockwise from +Z (viewer side) so FRONT_FACING is true in panel.gdshader.
		for vert in [[tl, n0, Vector2(u0, 0)], [tr, n1, Vector2(u1, 0)], [br, n1, Vector2(u1, 1)],
				[tl, n0, Vector2(u0, 0)], [br, n1, Vector2(u1, 1)], [bl, n0, Vector2(u0, 1)]]:
			st.set_normal(vert[1])
			st.set_uv(vert[2])
			st.add_vertex(vert[0])
	panel.mesh = st.commit()
	shape.shape = panel.mesh.create_trimesh_shape()
	shape.shape.backface_collision = true


func camera() -> Camera3D:
	var p: Node = Game.players.vr_player() if Game.players and Game.players.has_method("vr_player") else null
	var c: Camera3D = p.camera() if p and p.has_method("camera") else null
	if c == null:
		c = get_viewport().get_camera_3d()
	return c


func show_panel() -> void:
	if open:
		return
	open = true
	visible = true
	shape.disabled = false
	_alpha = 0.0
	set_process(true)
	recenter(true)
	for h in hands: # do not click or go back with a button that was already held
		h.trigger = true
		h.by = true


func hide_panel() -> void:
	open = false
	visible = false
	shape.disabled = true
	_release()
	set_process(false)


func recenter(instant := true) -> void:
	var cam := camera()
	if cam == null:
		return
	var t := cam.global_transform
	var fwd := -t.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.1:
		fwd = t.basis.y * signf(-t.basis.z.y) * -1.0
		fwd.y = 0.0
	fwd = fwd.normalized()
	var ws := XRServer.world_scale
	var want: float = float(Settings.value("ui/menu_distance")) * ws
	var from := t.origin
	var dist := want
	var space := get_world_3d().direct_space_state
	if space: # never inside a wall: come closer and shrink to match
		for off in [0.0, -0.42, 0.42]:
			var d := fwd.rotated(Vector3.UP, off)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + d * (want + 0.4), Defs.L_WORLD))
			if hit:
				dist = minf(dist, maxf(0.65 * ws, from.distance_to(hit.position) * cos(off) - 0.15))
	_rebuild(dist, float(Settings.value("ui/menu_scale")) * dist / 1.8)
	var pos := from + fwd * dist + Vector3.DOWN * 0.10 * dist
	var bas := Basis.looking_at(fwd, Vector3.UP)
	bas = bas * Basis(Vector3.RIGHT, deg_to_rad(-4.0))
	_goal = Transform3D(bas, pos)
	_away = 0.0
	if instant or UiLook.reduce_motion:
		panel.global_transform = _goal
		_gliding = false
	else:
		_gliding = true


func _follow(delta: float) -> void:
	var cam := camera()
	if cam == null:
		return
	var c := cam.global_transform
	var to := _goal.origin - c.origin
	var far := absf(Vector2(to.x, to.z).length() - float(Settings.value("ui/menu_distance")))
	if far > 6.0: # teleported or respawned
		recenter(true)
	elif Settings.value("ui/menu_follow"):
		var f := -c.basis.z
		var ang := Vector2(f.x, f.z).angle_to(Vector2(to.x, to.z))
		if absf(ang) > 0.96 or far > 1.1:
			_away += delta
			if _away > 0.45 and not _down:
				recenter(false)
		else:
			_away = 0.0
	if _gliding:
		var k := 1.0 - exp(-7.0 * delta)
		panel.global_transform = panel.global_transform.interpolate_with(_goal, k)
		if panel.global_position.distance_to(_goal.origin) < 0.004:
			_gliding = false


# ---------------------------------------------------------------- pointers

func _read(hand: int, d: Dictionary, delta: float) -> void:
	if _simulated.has(hand):
		var s: Dictionary = _simulated[hand]
		d.pose = s.pose
		d.valid = true
		d.value = s.get("trigger", 0.0)
		d.stick = s.get("stick", Vector2.ZERO)
		d.back = s.get("back", false)
		return
	d.valid = false
	var t := tracker(hand)
	if t == null:
		return
	var rig: Node = Game.players.vr_player() if Game.players and Game.players.has_method("vr_player") else null
	var raw := Transform3D()
	if rig and rig.has_method("aim_transform"):
		raw = rig.aim_transform(hand)
		d.valid = true
	else:
		var p := t.get_pose("aim") if t.has_pose("aim") else t.get_pose("default")
		if p == null or not p.has_tracking_data:
			return
		raw = XRServer.world_origin * p.get_adjusted_transform()
		d.valid = true
	# steady aim: heavy smoothing for tremor, none for real movement
	var q := raw.basis.get_rotation_quaternion()
	if d.has("q"):
		var ang: float = d.q.angle_to(q)
		var k := clampf(ang / 0.05, 0.12, 1.0)
		q = d.q.slerp(q, 1.0 - pow(1.0 - k, delta * 90.0))
	d.q = q
	d.pose = Transform3D(Basis(q), raw.origin)
	var v: Variant = t.get_input("trigger")
	d.value = float(v) if v is float else (1.0 if v is bool and v else 0.0)
	var s: Variant = t.get_input("primary")
	d.stick = s if s is Vector2 else Vector2.ZERO
	var b: Variant = t.get_input("by_button")
	d.back = b is bool and b


## Ray against the curved panel, in its local space. Returns {uv, dist} or {}.
func ray_uv(xf: Transform3D) -> Dictionary:
	var inv := panel.global_transform.affine_inverse()
	var o := inv * xf.origin
	var d := (inv.basis * -xf.basis.z).normalized()
	var p := Vector2(o.x, o.z - radius)
	var v := Vector2(d.x, d.z)
	var a := v.length_squared()
	if a < 1e-6:
		return {}
	var b := p.dot(v)
	var c := p.length_squared() - radius * radius
	var disc := b * b - a * c
	if disc < 0.0:
		return {}
	for t: float in [(-b - sqrt(disc)) / a, (-b + sqrt(disc)) / a]:
		if t <= 0.0:
			continue
		var h := o + d * t
		if h.z > radius:
			continue
		var uv := Vector2(atan2(h.x, radius - h.z) * radius / width + 0.5, 0.5 - h.y / height)
		if uv.x >= -0.01 and uv.x <= 1.01 and uv.y >= -0.01 and uv.y <= 1.01:
			return {uv = uv, dist = t, pos = panel.global_transform * h, normal = panel.global_transform.basis * Vector3(-h.x, 0, radius - h.z).normalized()}
	return {}


## Fingertip against the panel: {uv, depth} with depth > 0 in front of the glass.
func poke_uv(tip: Vector3) -> Dictionary:
	var l := panel.global_transform.affine_inverse() * tip
	var p := Vector2(l.x, radius - l.z)
	var uv := Vector2(atan2(p.x, p.y) * radius / width + 0.5, 0.5 - l.y / height)
	if uv.x < 0.0 or uv.x > 1.0 or uv.y < 0.0 or uv.y > 1.0:
		return {}
	return {uv = uv, depth = radius - p.length()}


func fingertip(hand: int) -> Vector3:
	var rig: Node = Game.players.vr_player() if Game.players and Game.players.has_method("vr_player") else null
	if rig and rig.has_method("fingertip"):
		return rig.fingertip(hand)
	var x: Transform3D = hands[hand].pose
	return x.origin - x.basis.z * 0.05


func _process(delta: float) -> void:
	_alpha = move_toward(_alpha, 1.0, delta * 6.0)
	mat.set_shader_parameter("fade", _alpha)
	_follow(delta)
	for i in 2:
		_read(i, hands[i], delta)
	if menu.capture.is_valid():
		_capture()
		return
	# the other hand takes over by pulling its trigger or reaching for the panel
	for i in 2:
		if i != active and hands[i].valid and not _down and (hands[i].value > 0.6 or not hands[active].valid):
			active = i
	var used := false
	for i in 2:
		used = _poke(i) or used
	for i in 2:
		var h: Dictionary = hands[i]
		var on: bool = h.valid and i == active and not used
		var hit := ray_uv(h.pose) if on else {}
		if hit.is_empty():
			h.laser.visible = false
			h.dot.visible = false
			if i == active and not used and _down and h.value < 0.35:
				_release()
			h.trigger = h.get("value", 0.0) > (0.4 if h.trigger else 0.65)
			continue
		h.laser.visible = true
		h.dot.visible = true
		h.laser.global_transform = Transform3D(h.pose.basis.scaled_local(Vector3(1, 1, hit.dist)), h.pose.origin)
		_place_dot(h, hit)
		var pressed: bool = h.value > (0.4 if h.trigger else 0.65)
		_point(hit.uv, pressed, h.trigger, i)
		h.trigger = pressed
	for i in 2:
		var h: Dictionary = hands[i]
		if not h.valid:
			continue
		var y: float = h.stick.y
		if absf(y) > 0.25:
			menu.scroll_by(-signf(y) * pow(absf(y), 2.0) * 1500.0 * delta, _last_px)
		if h.back and not h.by:
			menu.set_device("vr")
			menu.back()
		h.by = h.back


func _place_dot(h: Dictionary, hit: Dictionary) -> void:
	var n: Vector3 = hit.normal
	h.dot.global_transform = Transform3D(Basis.looking_at(-n, Vector3.UP), hit.pos + n * 0.004)
	(h.dot.material_override as ShaderMaterial).set_shader_parameter("press", 1.0 if _down else 0.0)


func _point(uv: Vector2, pressed: bool, was: bool, hand: int) -> void:
	menu.set_device("vr")
	var px := uv.clamp(Vector2.ZERO, Vector2.ONE) * Vector2(PX)
	if pressed and not was:
		_down = true
		_press_px = px
		_move(px)
		_button(px, true)
		pulse(hand, 0.45, 0.02)
	elif _down and not pressed:
		_button(_press_px if px.distance_to(_press_px) < 26.0 else px, false)
		_down = false
	elif _down:
		if px.distance_to(_press_px) > 16.0 or _last_px != _press_px: # small tremor does not turn a click into a drag
			_move(px)
	elif px.distance_to(_last_px) > 0.6:
		_move(px)
	var c := vp.gui_get_hovered_control()
	if c != _hover:
		_hover = c
		UiMenu.touch()
		if c is BaseButton or c is UiWidget or c is LineEdit:
			pulse(hand, 0.18, 0.012)


func _move(px: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = px
	e.global_position = px
	e.relative = px - _last_px if _last_px.x >= 0 else Vector2.ZERO
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if _down else 0
	_last_px = px
	if _down:
		UiMenu.touch()
	vp.push_input(e, true)


func _button(px: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = px
	e.global_position = px
	e.button_index = MOUSE_BUTTON_LEFT
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.pressed = down
	UiMenu.touch()
	if menu._peeking:
		if down: menu._unpeek()
		return
	vp.push_input(e, true)


func _release() -> void:
	if _down:
		_button(_last_px, false)
		_down = false


func _poke(i: int) -> bool:
	var h: Dictionary = hands[i]
	if not h.valid:
		return false
	var p := poke_uv(fingertip(i))
	if p.is_empty() or p.depth > 0.07 or p.depth < -0.10:
		if h.poke:
			_release()
			h.poke = false
		h.poke_ready = not p.is_empty() and p.depth > 0.0
		return false
	if p.depth > 0.012:
		h.poke_ready = true
	var on: bool = h.poke_ready and p.depth < (0.014 if h.poke else 0.0)
	active = i
	_point(p.uv, on, h.poke, i)
	h.poke = on
	return true


func _capture() -> void:
	for i in 2:
		var t := tracker(i)
		if t == null:
			continue
		for b in ["ax_button", "by_button", "menu_button", "primary_click", "trigger_click", "grip_click"]:
			var v: Variant = t.get_input(b)
			var on: bool = v is bool and v
			var k: String = "c_" + b
			if on and not hands[i].get(k, true):
				hands[i][k] = on
				menu.vr_captured(i, b)
				return
			hands[i][k] = on
	if not menu.capture.is_valid():
		for h in hands:
			h.trigger = true
