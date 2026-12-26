extends MeshInstance3D
## Everything that may cover a VR player's view, in one cheap mesh glued to the head:
## movement tunnel, black blink (walls, teleport, snap turn) and the frosted knock-out look.
## A ring of triangles whose inner edge opens and closes, so nothing is drawn over the clear centre.
const RINGS := 6
const SEGS := 48
var mat := ShaderMaterial.new()
var vignette := 0.0       # target 0..1
var fade := 0.0           # target 0..1
var ko := 0.0
var _v := 0.0
var _f := 0.0


func _init() -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in RINGS + 1:
		for s in SEGS + 1: st.set_uv(Vector2(float(r) / RINGS, float(s) / SEGS)); st.add_vertex(Vector3.ZERO)
	for r in RINGS:
		for s in SEGS:
			var a := r * (SEGS + 1) + s; var b := a + SEGS + 1
			for i in [a, b, a + 1, a + 1, b, b + 1]: st.add_index(i)
	mesh = st.commit()
	mat.shader = load("res://player/shaders/comfort.gdshader"); mat.render_priority = 120
	mat.set_shader_parameter("noise_tex", load("res://player/tex/detail.png"))
	material_override = mat; cast_shadow = SHADOW_CASTING_SETTING_OFF; custom_aabb = AABB(Vector3.ONE * -3, Vector3.ONE * 6)
	visible = false


func blink() -> void: _f = 1.0


func update(delta: float) -> void:
	_v = lerpf(_v, vignette, 1.0 - exp(-delta * (9.0 if vignette > _v else 5.0)))
	_f = move_toward(_f, fade, delta * 7.0)
	var on := _v > 0.01 or _f > 0.005 or ko > 0.005
	if visible != on: visible = on
	if on:
		mat.set_shader_parameter("vig", _v); mat.set_shader_parameter("fade", _f); mat.set_shader_parameter("ko", ko)
