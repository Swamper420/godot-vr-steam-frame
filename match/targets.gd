extends Node3D
## Sandbox practice targets: painted boards on rope that swing and creak when hit. All boards are one
## MultiMesh. A hit is judged on the thrower's machine and scored by the host.

const COUNT := 6
const DISTANCES := [7.0, 11.0, 15.0, 20.0, 27.0, 36.0]
const GRAVITY_FREQ := 3.4   # rad/s, a board on 0.6 m of rope
const DAMPING := 0.55
const RADIUS := 0.43

var ctl: Node
var _mm: MultiMeshInstance3D
var _frames: MultiMeshInstance3D
var _bodies: Array[StaticBody3D] = []
var _hinge: Array[Transform3D] = []
var _swing := PackedVector2Array()  # angle, velocity
var _built := false
var _ready_sites := false


func _ready() -> void:
	set_process(false)
	visible = false


## Team colour as configured for colour-blind players.
func team_color(t: int) -> Color:
	match int(Settings.value("access/colorblind")):
		1: if t == Defs.Team.RED: return Color(1.0, 0.55, 0.1)
		2:
			if t == Defs.Team.RED: return Color(1.0, 0.85, 0.15)
			if t == Defs.Team.BLUE: return Color(0.62, 0.3, 0.95)
		3:
			if t == Defs.Team.RED: return Color(0.97, 0.97, 0.97)
			if t == Defs.Team.BLUE: return Color(0.08, 0.08, 0.1)
	return Defs.TEAM_COLORS[clampi(t, 0, 3)]


func prepare(cfg: Dictionary) -> void:
	_ready_sites = false
	if cfg.mode == Defs.Mode.SANDBOX:
		_build()
		_place()


func start() -> void:
	if ctl.cfg.mode != Defs.Mode.SANDBOX or not _ready_sites:
		return
	visible = true
	set_process(true)
	for b in _bodies: b.collision_layer = Defs.L_DYNAMIC


func stop() -> void:
	visible = false
	set_process(false)
	for b in _bodies: b.collision_layer = 0


func _build() -> void:
	if _built:
		return
	_built = true
	var mat: Material = Game.powerups.prop_material() if Game.powerups.has_method("prop_material") else null
	_mm = _multi("res://match/models/target.res", mat)
	_frames = _multi("res://match/models/target_frame.res", mat)
	for i in COUNT:
		var b := StaticBody3D.new()
		b.set_script(preload("res://match/target_body.gd"))
		b.board = self
		b.index = i
		b.collision_layer = 0
		b.collision_mask = 0
		b.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = RADIUS
		cyl.height = 0.06
		cs.shape = cyl
		cs.rotation.x = PI * 0.5
		cs.position.y = -0.5
		b.add_child(cs)
		add_child(b)
		_bodies.append(b)
	_swing.resize(COUNT)
	_hinge.resize(COUNT)


func _multi(path: String, mat: Material) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = MultiMesh.new()
	mi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	mi.multimesh.mesh = load(path)
	mi.multimesh.instance_count = COUNT
	mi.material_override = mat
	add_child(mi)
	return mi


## Deterministic from the city, so every peer puts them in the same place.
func _place() -> void:
	var list: Array = ctl.spawns.points("player")
	var origin: Transform3D = list[0] if list.size() else Transform3D()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(ctl.cfg.seed)
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = Defs.L_WORLD
	var space := get_world_3d().direct_space_state
	var eye := origin.origin + Vector3(0, 1.5, 0)
	var open := [] # [angle, clear distance]
	for k in 48:
		var a := TAU * k / 48.0
		var dir := Vector3(sin(a), 0, cos(a))
		ray.from = eye
		ray.to = eye + dir * 45.0
		var hit := space.intersect_ray(ray)
		open.append([a, eye.distance_to(hit.position) if hit else 45.0])
	open.sort_custom(func(x: Array, y: Array) -> bool: return x[1] > y[1])
	var used := []
	for i in range(COUNT - 1, -1, -1): # far ones choose first
		var want: float = DISTANCES[i]
		var pick: Array = open[0]
		for o: Array in open:
			var clash := false
			for u: float in used:
				if absf(angle_difference(u, o[0])) < 0.2: clash = true
			if not clash and o[1] > want + 1.5:
				pick = o
				break
		used.append(pick[0])
		var d := minf(want, pick[1] - 1.5) * rng.randf_range(0.93, 1.0)
		var pos := origin.origin + Vector3(sin(pick[0]), 0, cos(pick[0])) * maxf(d, 3.0)
		if Game.world.has_method("ground_height"):
			pos.y = Game.world.ground_height(pos.x, pos.z)
		var face := Basis(Vector3.UP, pick[0] + PI)
		_hinge[i] = Transform3D(face, pos + Vector3(0, 1.72, 0))
		_frames.multimesh.set_instance_transform(i, Transform3D(face, pos))
		_swing[i] = Vector2.ZERO
		_pose(i)
	_ready_sites = true


func _pose(i: int) -> void:
	var x := _hinge[i] * Transform3D(Basis(Vector3.RIGHT, _swing[i].x), Vector3.ZERO)
	_mm.multimesh.set_instance_transform(i, x)
	_bodies[i].global_transform = x


func _process(delta: float) -> void:
	for i in COUNT:
		var s := _swing[i]
		if absf(s.x) < 0.002 and absf(s.y) < 0.004:
			continue
		s.y += (-GRAVITY_FREQ * GRAVITY_FREQ * sin(s.x) - DAMPING * s.y) * delta
		s.x = clampf(s.x + s.y * delta, -1.3, 1.3)
		_swing[i] = s
		_pose(i)


func ball_hit(index: int, hit: Dictionary) -> void:
	if not hit.get("local", false):
		return
	var ball: Dictionary = hit.get("ball", {})
	var pid: int = ball.get("owner", 0)
	var from: Node = ctl.player(pid)
	var dist: float = from.feet_position().distance_to(hit.pos) if from and from.has_method("feet_position") else 0.0
	var local: Vector3 = _hinge[index].affine_inverse() * hit.pos
	var off := Vector2(local.x, local.y + 0.5).length()
	var data := {pid = pid, index = index, dir = hit.get("vel", Vector3.ZERO) * float(ball.get("radius", 0.05)) * 2.0, dist = dist, off = off}
	if Net.is_host():
		host_hit(data)
	else:
		ctl._rpc_target_report.rpc_id(1, data)


func host_hit(d: Dictionary) -> void:
	if d.index < 0 or d.index >= COUNT or not Net.roster.has(d.pid):
		return
	var r: Dictionary = ctl.book.row(d.pid)
	r.hits += 1
	r.best_throw = maxf(r.best_throw, snappedf(d.dist, 0.1))
	ctl.scoring.add(d.pid, 3 if d.off < 0.08 else (2 if d.off < 0.25 else 1), "bullseye" if d.off < 0.08 else "target")
	ctl.cast(&"_rpc_target_hit", [d.index, d.dir, d.dist, d.pid])


func show_hit(index: int, dir: Vector3, _dist: float, _pid: int) -> void:
	if not visible:
		return
	var push := _hinge[index].basis.z.dot(dir)
	_swing[index].y += clampf(-push, -6.0, 6.0)
