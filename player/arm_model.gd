extends Node3D
## First-person jacket sleeve between a glove and an estimated shoulder. Two bones, one draw call.
const Kit := preload("res://player/kit.gd")
const L1 := 0.28               # shoulder-elbow
const L2 := 0.262              # elbow-wrist

var skel: Skeleton3D
var mesh_node: MeshInstance3D


static func create(tint: Color, layers: int) -> Node3D:
	var a: Node3D = (load("res://player/arm_model.gd") as GDScript).new()
	a.skel = Skeleton3D.new(); a.add_child(a.skel)
	a.skel.add_bone("fore"); a.skel.add_bone("upper")
	a.skel.set_bone_rest(1, Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.26)))
	a.skel.reset_bone_poses()
	a.mesh_node = Kit.gear_node("sleeve", tint, layers, false)
	a.mesh_node.set_instance_shader_parameter("snow", 0.06)
	a.skel.add_child(a.mesh_node)
	a.mesh_node.skin = a.skel.create_skin_from_rest_transforms(); a.mesh_node.skeleton = NodePath("..")
	a.mesh_node.custom_aabb = AABB(Vector3(-0.8, -0.8, -0.8), Vector3(1.6, 1.6, 1.6))
	return a


## wrist: hand transform (fingers -Z). shoulder, pole in world space.
func solve(shoulder: Vector3, wrist: Transform3D, pole: Vector3) -> void:
	var o := wrist.origin + wrist.basis.z * 0.055
	global_transform = Transform3D(Basis.IDENTITY, o)
	var to := o - shoulder; var over := to.length() - (L1 + L2) * 0.98
	if over > 0.0: shoulder += to.normalized() * over
	var el := Kit.elbow(shoulder, o, L1, L2, pole)
	var up := wrist.basis.y
	skel.set_bone_pose_rotation(0, Kit.aim(Vector3.BACK, Vector3.UP, el - o, up).get_rotation_quaternion())
	skel.set_bone_pose_position(1, el - o)
	skel.set_bone_pose_rotation(1, Kit.aim(Vector3.BACK, Vector3.UP, shoulder - el, up).get_rotation_quaternion())
