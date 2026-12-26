class_name UiVisor
extends RefCounted
## Per-player state of everything that sticks to the view: snow, frost, incoming markers.
## Drawn by one MultiMesh in VR or one Control on a flat screen; both hidden while clean.

const CAP := 20

var player: Node
var blobs: Array = []    # {p: Vector2 (-1..1), s, rot, spr, age, life, v}
var hits: Array = []     # {dir: Vector3 world, t}
var marks: Array = []    # [angle, alpha] this frame
# drawing targets
var mmi: MultiMeshInstance3D
var canvas: Control
var _buf := PackedFloat32Array()
var _dirty := false
var _threat_t := 0.0


func _init(p: Node) -> void:
	player = p


func attach_3d(cam: Camera3D, layers: int) -> void:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = q
	mm.instance_count = CAP
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	mmi = MultiMeshInstance3D.new()
	mmi.name = "UiVisor"
	mmi.multimesh = mm
	mmi.material_override = _mat(preload("res://ui/hud/visor.gdshader"))
	mmi.material_override.render_priority = 90
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.layers = layers
	mmi.visible = false
	mmi.extra_cull_margin = 4.0
	cam.add_child(mmi)
	_buf.resize(CAP * 16)


func attach_2d(root: Control) -> void:
	canvas = Control.new()
	canvas.name = "Visor"
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.material = _mat(preload("res://ui/hud/visor2d.gdshader"))
	canvas.visible = false
	canvas.draw.connect(_draw_2d)
	root.add_child(canvas)


func _mat(s: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	m.set_shader_parameter("blobs", preload("res://ui/look/snow_blobs.png"))
	m.set_shader_parameter("frost", UiLook.TEX_FROST)
	return m


func free_nodes() -> void:
	for n in [mmi, canvas]:
		if is_instance_valid(n):
			n.queue_free()


func hit(dir_to_source: Vector3, headshot: bool) -> void:
	if Settings.value("hud/hit_direction"):
		if hits.size() > 3: hits.pop_front()
		hits.append({dir = dir_to_source, t = 0.0})
	if headshot:
		splat(3)


func splat(n: int) -> void:
	if not Settings.value("hud/visor_snow"):
		return
	for i in n:
		if blobs.size() >= 9:
			blobs.pop_front()
		var p := Vector2(randf_range(-0.55, 0.55), randf_range(-0.35, 0.6))
		if p.length() < 0.25: p = p.normalized() * 0.3
		blobs.append({p = p, s = randf_range(0.55, 0.95) * (1.0 if i == 0 else 0.6), rot = randf() * TAU, spr = randi() % 4, age = 0.0, life = randf_range(3.6, 5.6), v = 0.0})


func clear() -> void:
	blobs.clear()
	hits.clear()


func _angle(world_dir: Vector3) -> float: # 0 ahead, + right
	var l: Vector3 = player.look_dir()
	return Vector2(l.x, l.z).angle_to(Vector2(world_dir.x, world_dir.z))


func update(delta: float) -> void:
	marks.clear()
	if Settings.value("hud/threat") and Game.balls and Game.balls.has_method("threats") and player.alive:
		for t: Dictionary in Game.balls.threats(player.pid):
			var a := _angle(t.pos - player.head_position())
			if absf(a) > 0.52:
				marks.append([a, clampf(1.5 - float(t.get("time", 0.5)), 0.35, 1.0)])
				if marks.size() >= 4: break
	var i := 0
	while i < blobs.size():
		var b: Dictionary = blobs[i]
		b.age += delta * _wipe()
		if b.age > b.life:
			blobs.remove_at(i)
			continue
		if b.age > 0.7: # lets go, slides in little slips
			b.v = lerpf(b.v, 0.16 + 0.22 * maxf(0.0, sin(b.age * 5.0 + b.rot)), delta * 3.0)
			b.p.y -= b.v * delta
		i += 1
	i = 0
	while i < hits.size():
		hits[i].t += delta
		if hits[i].t > 1.4: hits.remove_at(i)
		else: i += 1
	var busy := marks.size() + blobs.size() + hits.size() > 0
	if canvas:
		canvas.visible = busy
		if busy: canvas.queue_redraw()
	if mmi:
		mmi.visible = busy
		if busy: _fill_3d()


## A hand rubbing across the goggles clears them faster.
func _wipe() -> float:
	if mmi == null or not player.has_method("hand_transform"):
		return 1.0
	for h in 2:
		if player.hand_transform(h).origin.distance_to(player.head_position()) < 0.17:
			return 6.0
	return 1.0


static func _dissolve(b: Dictionary) -> float:
	return smoothstep(0.35, 1.0, b.age / b.life) * 0.85


func _fill_3d() -> void:
	var n := 0
	for b: Dictionary in blobs:
		n = _put(n, Vector3(b.p.x * 0.62, b.p.y * 0.52, -0.62), b.s * 0.62, b.rot, b.spr * 0.1, _dissolve(b), minf(1.0, b.age * 14.0))
	for h: Dictionary in hits:
		var a := _angle(h.dir)
		var o := Vector2(sin(a), cos(a))
		n = _put(n, Vector3(o.x * 0.46, o.y * 0.40, -0.62), 0.78, _corner_rot(a), 0.4, 0.0, _hit_a(h))
	for m: Array in marks:
		var o := Vector2(sin(m[0]), cos(m[0]))
		n = _put(n, Vector3(o.x * 0.27, o.y * 0.24, -0.66), 0.10, -m[0], 0.5, 0.0, m[1])
	mmi.multimesh.buffer = _buf
	mmi.multimesh.visible_instance_count = n


static func _hit_a(h: Dictionary) -> float:
	return clampf(h.t * 12.0, 0.0, 1.0) * clampf((1.4 - h.t) * 1.4, 0.0, 1.0)


## The frost texture grows from its top-left corner; turn that corner outward at angle a.
static func _corner_rot(a: float) -> float:
	return -a - PI * 0.25


func _put(n: int, p: Vector3, s: float, rot: float, mode: float, dis: float, a: float) -> int:
	if n >= CAP:
		return n
	var c := cos(rot) * s
	var d := sin(rot) * s
	var i := n * 16
	_buf[i] = c; _buf[i + 1] = -d; _buf[i + 2] = 0; _buf[i + 3] = p.x
	_buf[i + 4] = d; _buf[i + 5] = c; _buf[i + 6] = 0; _buf[i + 7] = p.y
	_buf[i + 8] = 0; _buf[i + 9] = 0; _buf[i + 10] = 1; _buf[i + 11] = p.z
	_buf[i + 12] = mode; _buf[i + 13] = dis; _buf[i + 14] = 0; _buf[i + 15] = a
	return n + 1


func _draw_2d() -> void:
	var sz := canvas.size
	var c := sz * 0.5
	var k := minf(sz.x, sz.y)
	var tex: Texture2D = preload("res://ui/look/snow_blobs.png")
	for b: Dictionary in blobs:
		canvas.draw_set_transform(c + Vector2(b.p.x * sz.x * 0.55, -b.p.y * sz.y * 0.55), b.rot)
		var s: float = b.s * k * 0.62
		canvas.draw_texture_rect(tex, Rect2(-s * 0.5, -s * 0.5, s, s), false, Color(b.spr * 0.1, _dissolve(b), 0, minf(1.0, b.age * 14.0)))
	for h: Dictionary in hits:
		var a := _angle(h.dir)
		var s := k * 0.95
		canvas.draw_set_transform(c + Vector2(sin(a) * sz.x * 0.5, -cos(a) * sz.y * 0.5) * 0.98, a + PI * 0.25)
		canvas.draw_texture_rect(tex, Rect2(-s * 0.18, -s * 0.18, s, s), false, Color(0.4, 0, 0, _hit_a(h)))
	for m: Array in marks:
		canvas.draw_set_transform(c + Vector2(sin(m[0]), -cos(m[0])) * k * 0.27, m[0])
		var s := k * 0.075
		canvas.draw_texture_rect(tex, Rect2(-s * 0.5, -s * 0.5, s, s), false, Color(0.5, 0, 0, m[1]))
	canvas.draw_set_transform(Vector2.ZERO)
