extends "res://player/test/gallery.gd"
const Hand := preload("res://player/hand_model.gd")
const Kit := preload("res://player/kit.gd")
func _ready() -> void:
	super()
	var x := 0.0
	for spec in [[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1], [0.5, 0, 0]]:
		for s in 2:
			var h := Hand.create(s, Color(0.16, 0.55, 0.85)); add_child(h); h.position = Vector3(x, -0.25 * s, 0); h.rotation_degrees = Vector3(0, float(Game.arg("hy", "70")) * (1 if s == 1 else -1), 0)
			h.curls = PackedFloat32Array([spec[0], spec[0], spec[0], spec[0], spec[0]]); h.ball_pose = spec[1]; h.splay = spec[2]
			for i in 60: h.animate(0.02)
			if spec[1] > 0:
				var b := MeshInstance3D.new(); b.mesh = Kit.mesh("ball"); b.material_override = Kit.ball_mat(); b.scale = Vector3.ONE * Kit.PACKED_RADIUS; h.add_child(b); b.position = h.ball_center(Kit.PACKED_RADIUS); b.set_instance_shader_parameter("pack", 1.0)
		x += 0.24
