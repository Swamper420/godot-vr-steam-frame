extends Node3D
## A gloved hand. Local frame: fingers -Z, thumb +Y, palm toward -X (right) / +X (left), origin in
## the wrist's middle. Finger curls 0 (relaxed open) .. 1 (fist), plus a "hold ball" pose blend.

const Kit := preload("res://player/kit.gd")
const FINGERS := 5             # thumb, index, middle, ring, little

var side := 1                  # 0 left, 1 right
var curls := PackedFloat32Array([0, 0, 0, 0, 0])     # targets
var ball_pose := 0.0           # target: fingers wrapped around a snowball
var splay := 0.0               # target: stretched flat (reaching)
var mesh_node: MeshInstance3D
var skeleton: Skeleton3D

var _cur := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0])
var _set := PackedFloat32Array([-1, -1, -1, -1, -1, -1, -1])
var _open: Array[Quaternion] = []
var _fist: Array[Quaternion] = []
var _ball: Array[Quaternion] = []
var _flat: Array[Quaternion] = []
var _finger := PackedInt32Array()


static func create(p_side: int, tint: Color, layers := 1, shadow := true) -> Node3D:
	var h: Node3D = (load("res://player/hand_model.gd") as GDScript).new()
	h.side = p_side
	h._build(tint, layers, shadow)
	return h


func _build(tint: Color, layers: int, shadow: bool) -> void:
	var m := Kit.mesh("glove_r" if side == 1 else "glove_l")
	skeleton = Skeleton3D.new(); add_child(skeleton)
	var bones: Array = m.get_meta("bones"); var poses: Dictionary = m.get_meta("poses")
	for b in bones:
		var i := skeleton.add_bone(b.name); skeleton.set_bone_parent(i, int(b.parent))
		var r: Array = b.rest
		skeleton.set_bone_rest(i, Transform3D(Basis(Quaternion(r[3], r[4], r[5], r[6]).normalized()), Vector3(r[0], r[1], r[2])))
		_finger.append(["Thumb", "Index", "Middle", "Ring", "Little"].find(String(b.name).get_slice("_", 0)))
	skeleton.reset_bone_poses()
	_open = _quats(poses["Default pose"]); _fist = _quats(poses["Grip"]); _ball = _quats(poses["Cup"]); _flat = _quats(poses["Straight"])
	mesh_node = Kit.gear_node("glove_r" if side == 1 else "glove_l", tint, layers, shadow)
	mesh_node.set_instance_shader_parameter("snow", 0.03)
	skeleton.add_child(mesh_node)
	mesh_node.skin = skeleton.create_skin_from_rest_transforms()
	mesh_node.skeleton = NodePath("..")


func _quats(a: Array) -> Array[Quaternion]:
	var o: Array[Quaternion] = []
	for q in a: o.append(Quaternion(q[0], q[1], q[2], q[3]).normalized())
	return o


func set_tint(c: Color) -> void:
	mesh_node.set_instance_shader_parameter("tint", c)


func set_snow(v: float) -> void:
	mesh_node.set_instance_shader_parameter("snow", v)


## Eases the fingers toward their targets and writes only bones that moved.
func animate(delta: float) -> void:
	var k := 1.0 - exp(-delta * 22.0)
	for i in 5: _cur[i] += (curls[i] - _cur[i]) * k
	_cur[5] += (ball_pose - _cur[5]) * k; _cur[6] += (splay - _cur[6]) * k
	var shared := absf(_cur[5] - _set[5]) > 0.004 or absf(_cur[6] - _set[6]) > 0.004
	for i in range(1, _finger.size()):
		var f := _finger[i]
		if not shared and absf(_cur[f] - _set[f]) < 0.004:
			continue
		var q := _open[i].slerp(_fist[i], _cur[f])
		if _cur[6] > 0.004: q = q.slerp(_flat[i], _cur[6])
		if _cur[5] > 0.004: q = q.slerp(_ball[i], _cur[5])
		skeleton.set_bone_pose_rotation(i, q)
	for i in 7:
		if absf(_cur[i] - _set[i]) >= 0.004 or shared: _set[i] = _cur[i]


## Centre of a ball held in this hand, hand-local.
func ball_center(radius: float) -> Vector3:
	return Vector3((-0.022 - radius) * (1.0 if side == 1 else -1.0), 0.004, -0.088)
