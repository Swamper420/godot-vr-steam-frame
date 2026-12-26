extends RefCounted
## Shared meshes and materials of the player module (one instance each, created on first use).

const LAYER_VIEWMODEL := 10    # render layer bits 10..14: first-person arms of local slot 0..4
const LAYER_SELF := 15         # bits 15..19: avatar of local slot 0..4, hidden from its own camera
const HATS := ["", "hat_bobble", "hat_ushanka", "hat_tophat", "hat_headphones"]
const STYLES := ["lid", "round", "sled", "ice"]
## look of each Defs.Ball in the hand: colour, a = glassiness, scale vs. the normal ball
const BALL_TONE := {
	Defs.Ball.NORMAL: [Color(1, 1, 1, 0), 1.0], Defs.Ball.ICE: [Color(0.55, 0.80, 0.98, 1.0), 0.92],
	Defs.Ball.GIANT: [Color(1, 1, 1, 0), 2.6], Defs.Ball.CLUSTER: [Color(0.92, 0.95, 1.0, 0.15), 1.2],
	Defs.Ball.HOMING: [Color(1.0, 0.72, 0.62, 0.35), 1.08], Defs.Ball.EXPLOSIVE: [Color(0.62, 0.66, 1.0, 0.45), 1.4],
	Defs.Ball.SLUSH: [Color(0.60, 0.68, 0.72, 0.8), 1.08],
}
const PACKED_RADIUS := 0.049

static var _gear: ShaderMaterial
static var _ball: ShaderMaterial
static var _cache := {}


static func res(path: String) -> Resource:
	if not _cache.has(path):
		_cache[path] = load("res://player/" + path)
	return _cache[path]


static func mesh(name: String) -> ArrayMesh:
	return res("mesh/%s.res" % name)


static func gear() -> ShaderMaterial:
	if _gear == null:
		_gear = ShaderMaterial.new(); _gear.shader = res("shaders/gear.gdshader")
		_gear.set_shader_parameter("fabric", res("tex/gear.png"))
	return _gear


static func ball_mat() -> ShaderMaterial:
	if _ball == null:
		_ball = ShaderMaterial.new(); _ball.shader = res("shaders/ball.gdshader")
		_ball.set_shader_parameter("snow_n", res("tex/snow_n.webp"))
	return _ball


## [opaque, faded] materials of a shield style; shared, per-shield state lives in instance uniforms
static func shield_mats(style: int) -> Array:
	var key := "shield%d" % style
	if not _cache.has(key):
		var n: String = STYLES[style]; var out := []
		for sh in ["shaders/shield.gdshader", "shaders/shield_fade.gdshader"]:
			var m := ShaderMaterial.new(); m.shader = res(sh)
			m.set_shader_parameter("tex_c", res("tex/%s_c.webp" % n)); m.set_shader_parameter("tex_n", res("tex/%s_n.webp" % n))
			m.set_shader_parameter("detail", res("tex/detail.png"))
			m.set_shader_parameter("metal", 0.95 if style == 0 else 0.0); m.set_shader_parameter("ice", 1.0 if style == 3 else 0.0)
			m.set_shader_parameter("uv_scale", [1.2, 1.0, 1.0, 1.1][style])
			out.append(m)
		_cache[key] = out
	return _cache[key]


static func gear_node(name: String, tint: Color, layers := 1, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh(name); mi.material_override = gear(); mi.layers = layers
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("tint", tint)
	return mi


## Two-bone IK: position of the middle joint. pole = direction the joint should bend toward.
static func elbow(a: Vector3, c: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var ac := c - a; var d := clampf(ac.length(), 0.02, (l1 + l2) * 0.999)
	var dir := ac.normalized() if ac.length_squared() > 1e-8 else Vector3.DOWN
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - x * x, 0.0))
	var side := pole - dir * pole.dot(dir)
	side = side.normalized() if side.length_squared() > 1e-8 else dir.cross(Vector3.RIGHT).normalized()
	return a + dir * x + side * h


## Rotation that takes rest direction `from` to `to`, keeping `ref` (rest-space) facing `face`.
static func aim(from: Vector3, ref: Vector3, to: Vector3, face: Vector3) -> Basis:
	var t := to.normalized(); var s := face - t * face.dot(t)
	s = s.normalized() if s.length_squared() > 1e-7 else t.cross(Vector3.RIGHT).normalized()
	var f := from.normalized(); var r := (ref - f * ref.dot(f)).normalized()
	return Basis(s, t, s.cross(t)) * Basis(r, f, r.cross(f)).transposed()
