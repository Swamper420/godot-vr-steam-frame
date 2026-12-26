extends Node3D
## Falling flakes and blown powder: two MultiMeshes whose vertex shaders do all the work.

const CAPACITY := 28000
const CURTAINS := 32

var flakes: MultiMeshInstance3D
var gusts: MultiMeshInstance3D
var mat: ShaderMaterial
var gust_mat: ShaderMaterial
var density := 0.8
var particles := 0.8
var base_count := 0
var base_curtains := 0
var fall := 1.0
var _drift := Vector3.ZERO
var _scroll := 0.0
var _t := 0.0


func _ready() -> void:
	mat = _material("res://atmosphere/shaders/snowfall.gdshader")
	mat.set_shader_parameter("flake_tex", load("res://atmosphere/textures/flakes.png"))
	mat.render_priority = 2
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	flakes = _multi("Flakes", q, CAPACITY, mat)
	gust_mat = _material("res://atmosphere/shaders/gust.gdshader")
	gust_mat.set_shader_parameter("noise_tex", load("res://atmosphere/textures/snow_macro.png"))
	gust_mat.render_priority = 1
	var strip := PlaneMesh.new()
	strip.orientation = PlaneMesh.FACE_Z
	strip.size = Vector2.ONE
	strip.subdivide_width = 7
	gusts = _multi("Gusts", strip, CURTAINS, gust_mat)


func _material(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	return m


func _multi(n: String, mesh: Mesh, count: int, m: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var i := MultiMeshInstance3D.new()
	i.name = n
	i.multimesh = mm
	i.material_override = m
	i.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	i.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	i.ignore_occlusion_culling = true
	i.visible = false
	add_child(i)
	return i


func refresh() -> void:
	var n := mini(int(base_count * density), CAPACITY)
	flakes.multimesh.visible_instance_count = n
	flakes.visible = n > 0
	var c := mini(int(ceilf(base_curtains * particles)), CURTAINS)
	gusts.multimesh.visible_instance_count = c
	gusts.visible = c > 0


func step(delta: float, wind: Vector3, ground_y: float) -> void:
	if not flakes.visible and not gusts.visible:
		return
	_t = fmod(_t + delta, 3600.0)
	var v := wind + Vector3(0, -fall, 0)
	_drift += v * delta
	if _drift.length_squared() > 4e7:
		_drift = Vector3.ZERO
	mat.set_shader_parameter("drift", _drift)
	mat.set_shader_parameter("velocity", v)
	mat.set_shader_parameter("t", _t)
	if gusts.visible:
		_scroll += wind.length() * delta
		gust_mat.set_shader_parameter("scroll", _scroll)
		gust_mat.set_shader_parameter("wind_dir", Vector3(wind.x, 0, wind.z).normalized())
		gust_mat.set_shader_parameter("ground_y", ground_y)
		gust_mat.set_shader_parameter("t", _t)
