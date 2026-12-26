class_name BallsFx
extends Node3D
## Everything you see of a snowball. Four MultiMeshes, all animated on the GPU:
##   balls + trails (one MultiMesh, two surfaces), bursts (pieces + powder), splats, aim dots.
## CPU work happens only when something starts, never per particle and never per frame.

const MAX_BURSTS := 40
const BURST_LIFE := 3.3
const ARC_KEYS := 6
const ARC_WINDOWS := 28
const ARC_DOTS := 4
const HUGE := AABB(Vector3(-4000, -500, -4000), Vector3(8000, 2000, 8000))
const FOREVER := 1.0e9
const TINT := [Color(0.93, 0.95, 0.97), Color(0.8, 0.9, 0.95), Color(0.9, 0.92, 0.94), Color(0.9, 0.93, 0.98),
	Color(0.86, 0.95, 0.95), Color(0.93, 0.95, 0.98), Color(0.42, 0.46, 0.49)]

var ball_mat: ShaderMaterial
var held_mat: ShaderMaterial
var trail_mat: ShaderMaterial
var solid_mat: ShaderMaterial
var powder_mat: ShaderMaterial
var splat_mat: ShaderMaterial
var arc_mat: ShaderMaterial

var _held_mesh: ArrayMesh
var _balls: MultiMeshInstance3D
var _balls_rid: RID
var _meshes: Array[ArrayMesh] = []   # fine+trail, fine, coarse+trail, coarse
var _trails := true
var _coarse := false
var _ball_top := 0

var _bursts: MultiMeshInstance3D
var _bursts_rid: RID
var _burst_end := PackedFloat64Array()
var _burst_count := 0           # highest slot in use + 1
var particles := 1.0

var _splats: MultiMeshInstance3D
var _splats_rid: RID
var splat_cap := 0
var _splat_next := 0
var _splat_used := 0
var _splat_node: Array = []     # collider the splat rides on, null for the static city
var _splat_local: Array[Transform3D] = []
var _splat_custom: Array[Color] = []
var _splat_moving := PackedInt32Array()

var _arcs: MultiMeshInstance3D
var _arcs_rid: RID
var _arc_keys: Array = []
var _ray := PhysicsRayQueryParameters3D.new()
var _rng := RandomNumberGenerator.new()
var now := 0.0                  # shader clock


func _init() -> void:
	name = "Fx"


func setup(max_balls: int) -> void:
	var dir := "res://combat/"
	var detail: Texture2D = load(dir + "tex/snow_detail.png")
	var powder: Texture2D = load(dir + "tex/powder_atlas.png")
	var atlas: Texture2D = load(dir + "tex/splat_atlas.png")
	ball_mat = _material("ball", {detail = detail})
	held_mat = _material("ball_held", {detail = detail})
	trail_mat = _material("trail", {powder = powder})
	solid_mat = _material("burst_solid", {detail = detail})
	powder_mat = _material("burst_powder", {powder = powder})
	splat_mat = _material("splat", {atlas = atlas, detail = detail})
	arc_mat = _material("arc", {})
	powder_mat.render_priority = 1
	arc_mat.render_priority = 3
	_held_mesh = BallsMeshGen.ball_mesh(4, held_mat)
	_meshes = [BallsMeshGen.ball_mesh(3, ball_mat, trail_mat), BallsMeshGen.ball_mesh(3, ball_mat),
		BallsMeshGen.ball_mesh(2, ball_mat, trail_mat), BallsMeshGen.ball_mesh(2, ball_mat)]
	_balls = _multi("Balls", _meshes[0], max_balls)
	_balls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_balls_rid = _balls.multimesh.get_rid()
	_bursts = _multi("Bursts", BallsMeshGen.burst_mesh(solid_mat, powder_mat), MAX_BURSTS)
	_bursts_rid = _bursts.multimesh.get_rid()
	_burst_end.resize(MAX_BURSTS)
	_splats = _multi("Splats", BallsMeshGen.splat_mesh(splat_mat), 1)
	_splats_rid = _splats.multimesh.get_rid()
	_arcs = _multi("Arcs", BallsMeshGen.arc_mesh(arc_mat, ARC_DOTS), ARC_KEYS * (ARC_WINDOWS + 1))
	_arcs_rid = _arcs.multimesh.get_rid()
	_arc_keys.resize(ARC_KEYS)
	for i in max_balls:
		hide_ball(i)
	_ray.collision_mask = Defs.L_WORLD


func _material(shader: String, params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://combat/shaders/%s.gdshader" % shader)
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	return m


func _multi(n: String, mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.custom_aabb = HUGE
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.name = n
	mi.multimesh = mm
	mi.custom_aabb = HUGE
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.ignore_occlusion_culling = true
	mi.visible = false
	add_child(mi)
	return mi


func tick(t: float, wind: Vector3) -> void:
	now = t
	if _balls.visible:
		ball_mat.set_shader_parameter("now", t)
		trail_mat.set_shader_parameter("now", t)
	if _burst_count > 0:
		while _burst_count > 0 and _burst_end[_burst_count - 1] < t:
			_burst_count -= 1
		_bursts.multimesh.visible_instance_count = _burst_count
		_bursts.visible = _burst_count > 0
		solid_mat.set_shader_parameter("now", t)
		powder_mat.set_shader_parameter("now", t)
		solid_mat.set_shader_parameter("wind", wind)
		powder_mat.set_shader_parameter("wind", wind)
	if _splat_used > 0:
		splat_mat.set_shader_parameter("now", t)
		_follow_movers()
	if _arcs.visible:
		arc_mat.set_shader_parameter("now", t)


# --- balls ------------------------------------------------------------------------------------

func set_trails(on: bool) -> void:
	_trails = on
	_balls.multimesh.mesh = _meshes[(2 if _coarse else 0) + (0 if on else 1)]


## 1280 triangles each while there are few, 320 when the air is full of them.
func _pick_mesh(coarse: bool) -> void:
	if coarse != _coarse:
		_coarse = coarse
		set_trails(_trails)


func show_ball(i: int, p0: Vector3, v0: Vector3, p1: Vector3, v1: Vector3, radius: float, kind: float, tw: float, t_end: float, spin: Vector3, t_path: float) -> void:
	RenderingServer.multimesh_instance_set_transform(_balls_rid, i, Transform3D(Basis(v0, v1, p1 - p0), p0))
	RenderingServer.multimesh_instance_set_color(_balls_rid, i, Color(radius, kind, tw, t_end))
	RenderingServer.multimesh_instance_set_custom_data(_balls_rid, i, Color(spin.x, spin.y, spin.z, t_path))


func end_ball(i: int, radius: float, kind: float, tw: float, t_end: float) -> void:   # stops at t_end, the trail runs out
	RenderingServer.multimesh_instance_set_color(_balls_rid, i, Color(radius, kind, tw, t_end))


func hide_ball(i: int) -> void:
	RenderingServer.multimesh_instance_set_color(_balls_rid, i, Color(0, 0, 0, 0))


func set_ball_range(top: int) -> void:
	if top != _ball_top:
		_ball_top = top
		_pick_mesh(top > (40 if _coarse else 64))
		_balls.multimesh.visible_instance_count = top
		_balls.visible = top > 0


# --- bursts -----------------------------------------------------------------------------------

## vel is the incoming velocity; energy scales how much of it goes into the spray.
func burst(pos: Vector3, normal: Vector3, vel: Vector3, size: float, type: int, tint: Color, pieces := 1.0, puff := 1.0, energy := 1.0, life := BURST_LIFE) -> void:
	var slot := -1
	var oldest := 1e18
	var pick := 0
	for i in MAX_BURSTS:
		if _burst_end[i] < now:
			slot = i
			break
		if _burst_end[i] < oldest:
			oldest = _burst_end[i]
			pick = i
	if slot < 0:
		slot = pick
	_burst_end[slot] = now + life
	_burst_count = maxi(_burst_count, slot + 1)
	var floor_y := _floor_below(pos + normal * 0.08)
	tint.a = type
	RenderingServer.multimesh_instance_set_transform(_bursts_rid, slot,
		Transform3D(Basis(normal, vel, Vector3(size, now, _rng.randf())), pos))
	RenderingServer.multimesh_instance_set_color(_bursts_rid, slot, tint)
	RenderingServer.multimesh_instance_set_custom_data(_bursts_rid, slot,
		Color(floor_y, minf(pieces * particles, 1.0), energy, minf(puff * lerpf(0.4, 1.0, minf(particles, 1.0)), 1.0)))
	_bursts.multimesh.visible_instance_count = _burst_count
	_bursts.visible = true


func _floor_below(p: Vector3) -> float:
	_ray.from = p
	_ray.to = p + Vector3(0, -12, 0)
	var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
	return hit.position.y if hit else p.y - 12.0


# --- splats -----------------------------------------------------------------------------------

func set_splat_cap(n: int) -> void:
	if n == splat_cap:
		return
	splat_cap = n
	_splats.multimesh.instance_count = 0
	_splats.multimesh.instance_count = maxi(n, 1)
	_splat_node.clear()
	_splat_node.resize(n)
	_splat_local.resize(n)
	_splat_custom.resize(n)
	clear_splats()


func clear_splats() -> void:
	_splat_moving.clear()
	_splat_next = 0
	_splat_used = 0
	_splat_node.fill(null)
	for i in splat_cap:
		RenderingServer.multimesh_instance_set_transform(_splats_rid, i, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))
	_splats.multimesh.visible_instance_count = 0
	_splats.visible = false


## along = direction the ball travelled, used to smear oblique hits.
func splat(pos: Vector3, normal: Vector3, radius: float, type: int, collider: Object, along := Vector3.ZERO, glass := false, thickness := 0.30) -> void:
	if splat_cap == 0 or radius < 0.005:
		return
	normal = normal.normalized()
	var tang := along - normal * along.dot(normal)
	var stretch := 1.0
	var x: Vector3
	if tang.length_squared() > 0.09:
		x = tang.normalized()
		stretch = 1.0 + 0.75 * clampf((along.normalized().dot(x) - 0.35) * 1.5, 0.0, 1.0)
	else:
		x = normal.cross(Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT).normalized().rotated(normal, _rng.randf() * TAU)
	if stretch < 1.02:
		x = x.rotated(normal, _rng.randf() * TAU)
	var y := normal.cross(x)
	x *= radius * stretch
	y *= radius
	# follow the curve of the surface, and shrink where it ends
	var sag := Color(0, 0, 0, 0)
	var ss := get_world_3d().direct_space_state
	_ray.collision_mask = Defs.MASK_BALL
	_ray.collide_with_areas = true
	for i in 4:
		var side := (x if i < 2 else y) * (0.85 if i % 2 == 0 else -0.85)
		_ray.from = pos + side + normal * radius * 0.7
		_ray.to = _ray.from - normal * radius * 2.0
		var h := ss.intersect_ray(_ray)
		if h:
			sag[i] = clampf((pos - h.position).dot(normal), -radius * 0.35, radius) * 1.38
		else:
			sag[i] = radius * 0.9
	_ray.collision_mask = Defs.L_WORLD
	_ray.collide_with_areas = false
	var i := _splat_next
	_splat_next = (_splat_next + 1) % splat_cap
	_splat_used = maxi(_splat_used, i + 1)
	var xf := Transform3D(Basis(x, y, normal * radius * thickness), pos)
	var custom := Color(now, _rng.randi() % 4 + 4 * type + (64 if glass else 0), FOREVER, _rng.randf_range(0.25, 0.8))
	var gone := _splat_moving.find(i)
	if gone >= 0:
		_splat_moving.remove_at(gone)
	_splat_node[i] = null
	var node := collider as Node3D
	if node and (not node is CollisionObject3D or (node as CollisionObject3D).collision_layer & Defs.L_WORLD == 0):
		_splat_node[i] = node
		_splat_local[i] = node.global_transform.affine_inverse() * xf
		_splat_moving.append(i)
	_splat_custom[i] = custom
	RenderingServer.multimesh_instance_set_transform(_splats_rid, i, xf)
	RenderingServer.multimesh_instance_set_color(_splats_rid, i, sag)
	RenderingServer.multimesh_instance_set_custom_data(_splats_rid, i, custom)
	# the next one to be recycled melts away first instead of popping
	if _splat_used == splat_cap:
		var n := (i + 1) % splat_cap
		if _splat_custom[n].b >= FOREVER:
			_splat_custom[n].b = now + 0.6
			RenderingServer.multimesh_instance_set_custom_data(_splats_rid, n, _splat_custom[n])
	_splats.multimesh.visible_instance_count = _splat_used
	_splats.visible = true


func _follow_movers() -> void:
	for k in range(_splat_moving.size() - 1, -1, -1):
		var i := _splat_moving[k]
		var n: Variant = _splat_node[i]
		if is_instance_valid(n) and (n as Node3D).is_visible_in_tree():
			RenderingServer.multimesh_instance_set_transform(_splats_rid, i, (n as Node3D).global_transform * _splat_local[i])
		else:
			RenderingServer.multimesh_instance_set_transform(_splats_rid, i, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))
			_splat_node[i] = null
			_splat_moving.remove_at(k)


## Knocks the snow off a collider (shield shaken clean, snowman part destroyed).
func shed(collider: Object) -> void:
	for i in _splat_moving:
		if is_same(_splat_node[i], collider) and _splat_custom[i].b >= FOREVER:
			_splat_custom[i].b = now + 0.35
			RenderingServer.multimesh_instance_set_custom_data(_splats_rid, i, _splat_custom[i])


# --- aim arc ----------------------------------------------------------------------------------

## w holds p0 v0 p1 v1 per window.
func arc(key: Variant, w: PackedVector3Array, frac_end: float, land: Vector3, land_n: Vector3, ring: float, tint: Color) -> void:
	var k := _arc_keys.find(key)
	if k < 0:
		k = _arc_keys.find(null)
		if k < 0:
			return
		_arc_keys[k] = key
	var base := k * (ARC_WINDOWS + 1)
	var n := mini(w.size() / 4, ARC_WINDOWS)
	for i in ARC_WINDOWS:
		var id := base + i
		if i < n:
			var p := w[i * 4]
			RenderingServer.multimesh_instance_set_transform(_arcs_rid, id, Transform3D(Basis(w[i * 4 + 1], w[i * 4 + 3], w[i * 4 + 2] - p), p))
			RenderingServer.multimesh_instance_set_color(_arcs_rid, id, Color(0, i / frac_end, 1.0 / frac_end, 0))
			RenderingServer.multimesh_instance_set_custom_data(_arcs_rid, id, tint)
		else:
			RenderingServer.multimesh_instance_set_color(_arcs_rid, id, Color(0, 2, 0, 0))
	if land_n != Vector3.ZERO:
		RenderingServer.multimesh_instance_set_transform(_arcs_rid, base + ARC_WINDOWS, Transform3D(Basis(land_n, Vector3.ZERO, Vector3.ZERO), land))
		RenderingServer.multimesh_instance_set_color(_arcs_rid, base + ARC_WINDOWS, Color(1, 0, 0, ring))
		RenderingServer.multimesh_instance_set_custom_data(_arcs_rid, base + ARC_WINDOWS, tint)
	else:
		RenderingServer.multimesh_instance_set_color(_arcs_rid, base + ARC_WINDOWS, Color(0, 2, 0, 0))
	_arc_range()


func hide_arc(key: Variant) -> void:
	var k := _arc_keys.find(key)
	if k < 0:
		return
	_arc_keys[k] = null
	for i in ARC_WINDOWS + 1:
		RenderingServer.multimesh_instance_set_color(_arcs_rid, k * (ARC_WINDOWS + 1) + i, Color(0, 2, 0, 0))
	_arc_range()


func _arc_range() -> void:
	var top := 0
	for k in ARC_KEYS:
		if _arc_keys[k] != null:
			top = k + 1
	_arcs.multimesh.visible_instance_count = top * (ARC_WINDOWS + 1)
	_arcs.visible = top > 0


# --- shared -----------------------------------------------------------------------------------

func held_ball(type: int, radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _held_mesh
	mi.scale = Vector3.ONE * radius
	mi.set_instance_shader_parameter("held_type", float(type))
	return mi


func clear() -> void:
	for i in MAX_BURSTS:
		_burst_end[i] = -1.0
	_burst_count = 0
	_bursts.visible = false
	_bursts.multimesh.visible_instance_count = 0
	clear_splats()
