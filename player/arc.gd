extends MultiMeshInstance3D
## Dotted flight path of the ball in your hand (throw/trajectory) and the teleport beam.
const DOTS := 34
var _pts := PackedVector3Array()


func setup(layer_bits: int, col := Color(0.85, 0.94, 1.0, 0.75)) -> void:
	top_level = true; layers = layer_bits; cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var s := SphereMesh.new(); s.radius = 1.0; s.height = 2.0; s.radial_segments = 8; s.rings = 4
	mm.mesh = s; mm.instance_count = DOTS; multimesh = mm
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; material_override = m
	custom_aabb = AABB(Vector3.ONE * -60, Vector3.ONE * 120); visible = false


func set_color(c: Color) -> void: (material_override as StandardMaterial3D).albedo_color = c


func show_path(from: Vector3, vel: Vector3, type: int, player: Node) -> void:
	if Game.balls and Game.balls.has_method("predict"): _pts = Game.balls.predict(from, vel, type, 60, 0.03)
	else: _pts = ballistic(from, vel, 60, 0.03)
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	for i in range(3, _pts.size(), 3):   # cut the path where it lands
		var q := PhysicsRayQueryParameters3D.create(_pts[i - 3], _pts[i], Defs.L_WORLD | Defs.L_DYNAMIC | Defs.L_SNOWMAN)
		var r := space.intersect_ray(q)
		if r: _pts.resize(i); _pts[i - 1] = r.position; break
	draw(_pts, 0.007)


static func ballistic(from: Vector3, vel: Vector3, n: int, dt: float) -> PackedVector3Array:
	var o := PackedVector3Array(); var p := from; var v := vel
	for i in n:
		o.append(p); v += (Vector3.DOWN * Defs.GRAVITY - v * v.length() * Defs.AIR_DRAG) * dt; p += v * dt
	return o


## Dots at even spacing along a polyline.
func draw(pts: PackedVector3Array, size: float) -> void:
	visible = pts.size() > 1
	if not visible: return
	var total := 0.0
	for i in range(1, pts.size()): total += pts[i].distance_to(pts[i - 1])
	var gap := maxf(total / DOTS, 0.12); var acc := 0.0; var next := gap; var n := 0
	for i in range(1, pts.size()):
		var a := pts[i - 1]; var b := pts[i]; var l := a.distance_to(b)
		while next <= acc + l and n < DOTS:
			var p := a.lerp(b, (next - acc) / maxf(l, 1e-5))
			multimesh.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * size * (1.0 + next * 0.10)), p)); n += 1; next += gap
		acc += l
	multimesh.visible_instance_count = n
