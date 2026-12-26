class_name SnowmenRender
extends Node3D
## Draws every snowman through MultiMeshes: one instance per snowman per LOD mesh, posed in the vertex shader
## from one RGBAF texture (a row per slot). Shields, debris and melt piles use ordinary instance transforms.
##
## Pose row (texel: rgba). Texels marked * change only on events.
##  0 pos.xyz yaw | 1 lean pitch, lean roll, scale, part mask* | 2 growth base torso head arms
##  3 base xz,y torso xz,y* | 4 head xz,y* stretch, crumble | 5 torso offset x z, pitch roll
##  6 head yaw pitch roll, torso twist | 7 R upper-arm dir, R ball radius | 8 R forearm dir, ember
##  9 L upper dir, L ball radius | 10 L forearm dir, mouth curve* | 11 scarf rgb*, seed* | 12 hat rgb*, kind|hits<<4*
## 13 hat pitch roll scale, - * | 14..21 crater xyz r (rest pose)*

const SLOTS := 64
const TEXELS := 24
const STRIDE := TEXELS * 4
const MAX_HITS := 8
const LODS := 4
const KIND_NAMES := ["grunt", "pitcher", "brute", "sniper", "bomber", "shieldbearer", "king"]
const HATS := ["tophat", "bucket", "bobble", "cone", "crown"]
const LOD_DIST := [5.5, 14.0, 32.0]
# part groups = bits of the mask
enum G { BODY, HEAD, ARM_R, ARM_L, NOSE, BROW, MOUTH, BUTTON, SCARF, XA, XB, BALL_R, BALL_L, PLATE0 }
const HAT_BIT := 1 << 20

var info: Array[Dictionary] = []       # per kind, from models/kinds.json, in metres (rest pose)
var pose := PackedFloat32Array()
var lod_bias := 1.0
var kind_mats: Array[ShaderMaterial] = []
var hat_mat: ShaderMaterial
var prop_mat: ShaderMaterial

var _img: Image
var _tex: ImageTexture
var _body: Array = []                  # [kind][lod] MultiMeshInstance3D
var _hat: Array = []                   # [hat][lod]
var _slot_kind := PackedInt32Array()   # -1 = free
var _slot_hat := PackedInt32Array()
var _slot_lod := PackedInt32Array()    # -1 = hidden
var _dirty := true
var _warming := false
var _shadow: Array = []                # [kind] shadow-only LOD 1 stand-ins for LOD 0


func _init() -> void:
	pose.resize(SLOTS * STRIDE)
	_slot_kind.resize(SLOTS); _slot_kind.fill(-1)
	_slot_hat.resize(SLOTS); _slot_hat.fill(-1)
	_slot_lod.resize(SLOTS); _slot_lod.fill(-1)


func _ready() -> void:
	var kinds: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://snowmen/models/kinds.json"))
	_img = Image.create_from_data(TEXELS, SLOTS, false, Image.FORMAT_RGBAF, pose.to_byte_array())
	_tex = ImageTexture.create_from_image(_img)
	var ki := PackedVector4Array()
	for k in KIND_NAMES:
		var d: Dictionary = kinds[k]
		info.append(_digest(d))
		var i: Dictionary = info[-1]
		ki.append_array([Vector4(i.waist.y, i.neck.y, i.arm_r, i.arm_l), Vector4(i.shoulder.x, i.shoulder.y, i.shoulder.z, i.head_r),
			Vector4(i.waist.x, i.waist.z, i.neck.x, i.neck.z), Vector4(i.crown.x, i.crown.y, i.crown.z, i.head_r / 0.232)])
	var body_shader: Shader = load("res://snowmen/shaders/snowman.gdshader")
	var hat_shader: Shader = load("res://snowmen/shaders/snowman_hat.gdshader")
	prop_mat = _mat(load("res://snowmen/shaders/snow_prop.gdshader"))
	hat_mat = _mat(hat_shader)
	hat_mat.set_shader_parameter("pose_tex", _tex)
	hat_mat.set_shader_parameter("kinfo", ki)
	hat_mat.set_shader_parameter("is_hat", true)
	for k in KIND_NAMES.size():
		var m := _mat(body_shader)
		m.set_shader_parameter("pose_tex", _tex)
		m.set_shader_parameter("kinfo", ki)
		m.set_shader_parameter("tex_n", load("res://snowmen/textures/%s_n.png" % KIND_NAMES[k]))
		m.set_shader_parameter("tex_c", load("res://snowmen/textures/%s_c.png" % KIND_NAMES[k]))
		kind_mats.append(m)
		var row := []
		for l in LODS:
			row.append(_posed_mmi("%s_%d" % [KIND_NAMES[k], l], m))
		_body.append(row)
		row[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		row[3].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sh := _posed_mmi("%s_1" % KIND_NAMES[k], m)
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		_shadow.append(sh)
	for h in HATS:
		var row := []
		for l in 3:
			row.append(_posed_mmi("hat_%s_%d" % [h, l], hat_mat))
		_hat.append(row)


func _digest(d: Dictionary) -> Dictionary:
	var s: Array = d.secs
	var n := s.size()
	var wi := 0 if n < 4 else 0
	var mid := func(a: int) -> Vector2: return Vector2(s[a][3] + s[a + 1][3], s[a][4] + s[a + 1][4]) * 0.5
	var w: Vector2 = mid.call(wi)
	var k: Vector2 = mid.call(n - 2)
	var h: Array = s[n - 1]
	return {
		waist = Vector3(w.x, d.waist, w.y), neck = Vector3(k.x, d.neck, k.y),
		shoulder = Vector3(d.shoulder[0], d.shoulder[1], d.shoulder[2]), arm_r = float(d.armR), arm_l = float(d.armL),
		head = Vector3(h[3], h[0], h[4]), head_r = float(h[1]), crown = Vector3(h[3], h[0] + h[2] * 0.78, h[4]),
		torso = Vector3(d.torso[0], d.torso[1], d.torso[2]), torso_r = float(d.torso_r),
		base = Vector3(0, d.base[1], d.base[2]), base_r = float(d.base_r), top = float(d.top), secs = s,
		nose = Vector3(d.nose[0], d.nose[1], d.nose[2]),
	}


func _mat(s: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = s
	m.set_shader_parameter("props_c", load("res://snowmen/textures/props_c.png"))
	m.set_shader_parameter("props_n", load("res://snowmen/textures/props_n.png"))
	m.set_shader_parameter("detail_n", load("res://snowmen/textures/snow_detail.png"))
	return m


func _posed_mmi(mesh: String, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = load("res://snowmen/models/%s.res" % mesh)
	mm.instance_count = SLOTS
	mm.visible_instance_count = 0
	for i in SLOTS:
		mm.set_instance_transform(i, Transform3D.IDENTITY)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	mi.custom_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 500, 4000))
	mi.visible = false
	mi.layers = 1 << 18              # lit by Atmosphere's baked lamp map, so its pooled lamps skip us
	add_child(mi)
	return mi


## Real-transform MultiMesh for shields, debris and piles. Instance custom data: tint rgb, seed.
func prop_mmi(mesh: String, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = load("res://snowmen/models/%s.res" % mesh)
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = prop_mat
	mi.custom_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 500, 4000))
	mi.visible = false
	mi.layers = 1 << 18              # lit by Atmosphere's baked lamp map, so its pooled lamps skip us
	add_child(mi)
	return mi


func each_material(cb: Callable) -> void:
	for m in kind_mats:
		cb.call(m)
	cb.call(hat_mat)
	cb.call(prop_mat)


func set_param(key: String, v: Variant) -> void:
	for m in kind_mats:
		m.set_shader_parameter(key, v)
	hat_mat.set_shader_parameter(key, v)
	prop_mat.set_shader_parameter(key, v)


## Shows one microscopic snowman per mesh at p (behind the loading screen) so its pipeline gets compiled.
func warm(on: bool, p: Vector3) -> void:
	var s := SLOTS - 1
	var o := s * STRIDE
	pose[o] = p.x; pose[o + 1] = p.y; pose[o + 2] = p.z
	pose[o + 6] = 0.002; pose[o + 7] = 0xFFFFFF
	for i in range(8, 19):
		pose[o + i] = 1.0
	pose[o + 28] = 1.0; pose[o + 32] = 1.0; pose[o + 36] = -1.0; pose[o + 40] = -1.0
	_dirty = true
	_warming = on


func alloc(slot: int, kind: int, hat: int) -> void:
	_slot_kind[slot] = kind
	_slot_hat[slot] = hat
	_slot_lod[slot] = -1
	_dirty = true


func free_slot(slot: int) -> void:
	_slot_kind[slot] = -1
	_slot_hat[slot] = -1
	_dirty = true


func set_hat(slot: int, hat: int) -> void:
	_slot_hat[slot] = hat
	_dirty = true


## Chooses the mesh for a slot. d = distance to the nearest local camera, vis = could be on screen.
func set_view(slot: int, d: float, size: float, vis: bool) -> void:
	var l := -1
	if vis:
		d /= lod_bias * size
		var cur := _slot_lod[slot]
		l = 0
		while l < LODS - 1 and d > LOD_DIST[l] * (1.06 if cur <= l else 0.94):
			l += 1
	if l != _slot_lod[slot]:
		_slot_lod[slot] = l
		_dirty = true


func lod_of(slot: int) -> int:
	return _slot_lod[slot]


func flush() -> void:
	if _dirty:
		_dirty = false
		_rebuild()
	_img.set_data(TEXELS, SLOTS, false, Image.FORMAT_RGBAF, pose.to_byte_array())
	_tex.update(_img)


var _counts := PackedInt32Array()

func _rebuild() -> void:
	var nb := KIND_NAMES.size() * LODS
	_counts.resize(nb + HATS.size() * 3)
	_counts.fill(0)
	var c := Color(0, 0, 0, 0)
	for s in SLOTS:
		var k := _slot_kind[s]
		var l := _slot_lod[s]
		if k < 0 or l < 0:
			continue
		c.r = s
		var i := k * LODS + l
		(_body[k][l] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[i], c)
		_counts[i] += 1
		if l == 0:
			(_shadow[k] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[i] - 1, c)
		var h := _slot_hat[s]
		if h >= 0:
			l = mini(l, 2)
			i = nb + h * 3 + l
			(_hat[h][l] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[i], c)
			_counts[i] += 1
	if _warming:
		c.r = SLOTS - 1
		for k in KIND_NAMES.size():
			for l in LODS:
				(_body[k][l] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[k * LODS + l], c)
				_counts[k * LODS + l] += 1
			(_shadow[k] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[k * LODS] - 1, c)
		for h in HATS.size():
			for l in 3:
				(_hat[h][l] as MultiMeshInstance3D).multimesh.set_instance_custom_data(_counts[nb + h * 3 + l], c)
				_counts[nb + h * 3 + l] += 1
	for k in KIND_NAMES.size():
		_show(_shadow[k], _counts[k * LODS])
		for l in LODS:
			_show(_body[k][l], _counts[k * LODS + l])
	for h in HATS.size():
		for l in 3:
			_show(_hat[h][l], _counts[nb + h * 3 + l])


func _show(mi: MultiMeshInstance3D, n: int) -> void:
	mi.multimesh.visible_instance_count = n
	mi.visible = n > 0
