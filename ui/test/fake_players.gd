extends Node3D
## Pretend player module for HUD screenshots without the rest of the game.
## --ui-couch=N flat players, --ui-vr one VR-style player with a wrist anchor in front of the camera.

class Dummy extends Node3D:
	var pid := 1
	var team := 1
	var kind := Defs.Kind.KEYBOARD
	var is_local := true
	var display_name := "Terry"
	var color := Color("298cd9")
	var health := 72.0
	var alive := true
	var velocity := Vector3.ZERO
	var device := 0
	var rig = null
	var cam: Camera3D
	func head_position() -> Vector3: return cam.global_position if cam else global_position + Vector3(0, 1.65, 0)
	func chest_position() -> Vector3: return head_position() - Vector3(0, 0.4, 0)
	func feet_position() -> Vector3: return Vector3(head_position().x, 0, head_position().z)
	func look_dir() -> Vector3: return -cam.global_transform.basis.z if cam else Vector3.FORWARD
	func camera() -> Camera3D: return cam
	func hand_transform(_i: int) -> Transform3D: return Transform3D(Basis(), head_position() + Vector3(0, -0.6, -0.4))
	func pouch_count() -> int: return 4
	func ball_type() -> int: return Defs.Ball.ICE if pid == 2 else 0
	func special_count() -> int: return 5 if pid == 2 else 0
	func shield_health() -> float: return 0.7
	func effects() -> Dictionary: return {Defs.Power.DOUBLE_POINTS: 11.0, Defs.Power.SPEED_SKATES: 17.0}
	func charge() -> float: return 0.6

var list: Array = []
var roots := {}
var anchor: Node3D

class Balls extends Node:
	func threats(_pid: int) -> Array: return [{pos = Vector3(9, 2, 9), time = 0.5}, {pos = Vector3(-9, 2, 1), time = 0.8}]

func _ready() -> void:
	var vr := Game.has_arg("ui-vr")
	var n := 1 if vr else int(Game.arg("ui-couch", "1"))
	var layer := CanvasLayer.new()
	add_child(layer)
	var sz := Vector2(get_window().size)
	var cols := 2 if n > 1 else 1
	var rows := 2 if n > 2 else 1
	for i in n:
		var d := Dummy.new()
		d.pid = i + 1
		d.kind = Defs.Kind.VR if vr else (Defs.Kind.KEYBOARD if i == 0 else Defs.Kind.GAMEPAD)
		d.health = [72.0, 41.0, 18.0, 100.0][i]
		d.cam = get_viewport().get_camera_3d()
		add_child(d)
		list.append(d)
		var c := Control.new()
		c.position = Vector2(i % cols, i / cols) * sz / Vector2(cols, rows)
		c.size = sz / Vector2(cols, rows)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(c)
		roots[d.pid] = c
	for i in 3:
		var r := Dummy.new()
		r.is_local = false
		r.kind = Defs.Kind.VR
		r.pid = i + 2 + n - 1
		r.team = 1 + i % 2
		r.health = 60.0 if i == 1 else 100.0
		r.position = Vector3(-2.5 + i * 2.4, 0, 2 - i * 5.0)
		add_child(r)
		var m := MeshInstance3D.new()
		m.mesh = CapsuleMesh.new()
		m.mesh.height = 1.75
		m.mesh.radius = 0.25
		m.position.y = 0.88
		r.add_child(m)
		list.append(r)
		Net.roster[r.pid] = {pid = r.pid, peer = 9, slot = 0, name = ["Maximiliane", "Ötzi", "Wren"][i], color = Color.RED, hat = 1, team = r.team, kind = 0, ready = true, ping = 12}
	if vr:
		anchor = Node3D.new()
		add_child(anchor)
		var cam := get_viewport().get_camera_3d()
		anchor.global_transform = cam.global_transform * Transform3D(Basis(Vector3(0, 0, 1), 0.10) * Basis(Vector3(1, 0, 0), float(Game.arg("ui-tilt", "-0.35"))), Vector3(0.0, -0.02, -float(Game.arg("ui-dist", "0.17"))))
		var arm := MeshInstance3D.new()
		var cy := CylinderMesh.new()
		cy.top_radius = 0.045
		cy.bottom_radius = 0.048
		cy.height = 0.3
		arm.mesh = cy
		arm.rotation.z = PI * 0.5
		arm.position.z = -0.045
		var am := StandardMaterial3D.new()
		am.albedo_color = Color("26364f")
		am.roughness = 0.9
		arm.material_override = am
		anchor.add_child(arm)
	var li := DirectionalLight3D.new()
	li.rotation_degrees = Vector3(-45, 35, 0)
	li.light_energy = 1.2
	li.light_color = Color("cfe0ff")
	add_child(li)
	var om := OmniLight3D.new()
	om.light_color = Color("ffb060")
	om.position = Vector3(-1.2, 2.4, 8.2)
	om.light_energy = 1.5
	add_child(om)
	if not Game.balls.has_method("threats"):
		var b := Balls.new()
		add_child(b)
		Game.balls = b
	_stage()

func _stage() -> void:
	Game.players = self
	Game.set_state(Game.State.PLAYING)
	await get_tree().create_timer(0.8).timeout
	Events.announce.emit("Wave 3. 8 coming up the street.", 2 if not Game.has_arg("ui-low") else 1)
	Events.toast.emit("Maximiliane wandered in from the cold.")
	Settings.put("access/captions", true)
	Settings.put("hud/damage_numbers", true)
	var hud: Node = Game.ui.hud
	hud.msgs.add_caption("Church bell", Vector3(30, 5, 0))
	hud.msgs.hint = "Hold Left mouse to charge, let go to throw"
	hud.msgs._hint_t = 9.0
	hud.msgs.changed.emit()
	await get_tree().create_timer(0.45).timeout
	Events.snowman_hit.emit({id = 1001, kind = 0, zone = "head", amount = 24.0, health = 36.0, pos = Vector3(1.6, 1.4, 3), source = 1})
	Events.snowman_hit.emit({id = 1002, kind = 0, zone = "torso", amount = 12.0, health = 28.0, pos = Vector3(-1.2, 1.2, 1), source = 1})
	for i in list.size():
		if list[i].is_local and not Game.has_arg("ui-clean"):
			Events.player_damaged.emit({pid = list[i].pid, amount = 18.0, source = 0, pos = Vector3.ZERO, dir = Vector3(-1, 0, 0.2), health = 50.0, headshot = true})

func local_players() -> Array: return list.filter(func(p) -> bool: return p.is_local)
func all() -> Array: return list
func hud_root(pid: int) -> Control: return roots.get(pid)
func vr_player() -> Node: return null
func get_player(_p: int) -> Node: return null
func wrist_anchor(_pid: int) -> Node3D: return anchor
