class_name UiWrist
extends Node3D
## VR status display: a wrist watch on the player's arm, or the same numbers floating low in the view.
## The display is redrawn only when a value changes, and never while nobody can see it.

const PX := 384
const STRIP := Vector2i(640, 200)

var player: Node
var floating := false
var state := {}
var body: MeshInstance3D
var screen: MeshInstance3D
var vp: SubViewport
var painter: Control
var mat: ShaderMaterial
var layers_ := 1
var _sig := -1
var _light := 0.0
var _seen := true
var _scale := 1.0

static var _mesh: ArrayMesh


func setup(p: Node, layer_bits: int, as_floating: bool) -> void:
	player = p
	layers_ = layer_bits
	floating = as_floating
	vp = SubViewport.new()
	vp.disable_3d = true
	vp.size = STRIP * 2 if floating else Vector2i(PX, PX)
	vp.transparent_bg = floating
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	painter = Control.new()
	painter.size = vp.size
	painter.draw.connect(_paint)
	vp.add_child(painter)
	screen = MeshInstance3D.new()
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.layers = layers_
	mat = ShaderMaterial.new()
	if floating:
		var q := QuadMesh.new()
		q.size = Vector2(0.34, 0.34 * STRIP.y / STRIP.x)
		screen.mesh = q
		mat.shader = preload("res://ui/vr/panel.gdshader")
		mat.set_shader_parameter("tex", vp.get_texture())
		mat.render_priority = 30
	else:
		if _mesh == null:
			_mesh = UiWatchMesh.build()
		body = MeshInstance3D.new()
		body.mesh = _mesh
		var bm := ShaderMaterial.new()
		bm.shader = preload("res://ui/hud/watch.gdshader")
		body.material_override = bm
		body.layers = layers_
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(body)
		screen.mesh = _disc(UiWatchMesh.FACE_R + 0.0004, 48)
		screen.position.z = 0.0112
		mat.shader = preload("res://ui/hud/watch_glass.gdshader")
		mat.set_shader_parameter("face", vp.get_texture())
	screen.material_override = mat
	add_child(screen)


static func _disc(r: float, n: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		for k in [-1, i + 1, i]:
			var a: float = TAU * k / n
			var p := Vector3.ZERO if k < 0 else Vector3(cos(a), sin(a), 0)
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(0.5 + p.x * 0.5, 0.5 - p.y * 0.5))
			st.add_vertex(p * r + (Vector3(0, 0, 0.0006) if k < 0 else Vector3.ZERO)) # slightly domed
	return st.commit()


func set_scale_factor(k: float) -> void:
	_scale = k
	if not floating:
		scale = Vector3.ONE * clampf(k, 0.75, 1.5)


func _paint() -> void:
	if state.is_empty():
		return
	if floating:
		UiHudDraw.strip(painter, Rect2(Vector2(6, 6), Vector2(vp.size) - Vector2(12, 12)), state)
	else:
		UiHudDraw.watch_face(painter, Vector2(PX, PX) * 0.5, PX * 0.5, state)


## Called at 10 Hz with fresh values.
func refresh(s: Dictionary, sig: int) -> void:
	state = s
	if sig == _sig or not _seen:
		return
	_sig = sig
	painter.queue_redraw()
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func force() -> void:
	_sig = -1


## Every frame: follow the view (floating), light up when looked at (watch).
func tick(delta: float, cam: Camera3D, opacity: float) -> void:
	if cam == null:
		return
	if floating:
		var c := cam.global_transform
		var fwd := -c.basis.z
		var flat := Vector3(fwd.x, 0, fwd.z)
		if flat.length() < 0.15:
			flat = Vector3(c.basis.y.x, 0, c.basis.y.z)
		var yaw := Basis.looking_at(flat.normalized(), Vector3.UP)
		var goal := Transform3D(yaw * Basis(Vector3.RIGHT, -0.42), c.origin + yaw * (Vector3(0, -0.36, -0.86) * _scale_dist()))
		global_transform = global_transform.interpolate_with(goal, 1.0 - exp(-6.0 * delta)) if global_position.distance_to(goal.origin) < 1.0 else goal
		screen.scale = Vector3.ONE * _scale
		mat.set_shader_parameter("fade", opacity)
		return
	var to := cam.global_position - global_position
	var d := to.length()
	var facing := global_transform.basis.z.normalized().dot(to / maxf(d, 0.01))
	_seen = facing > 0.05 and -cam.global_transform.basis.z.dot(-to / maxf(d, 0.01)) > 0.4
	var want := (1.0 if facing > 0.72 and d < 0.62 else 0.42) * lerpf(0.55, 1.0, opacity)
	if absf(want - _light) > 0.01:
		_light = move_toward(_light, want, delta * 5.0)
		mat.set_shader_parameter("light", _light)


func _scale_dist() -> float:
	return 1.0
