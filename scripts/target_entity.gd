extends Area3D
class_name TargetEntity

## Shootable VR target/drone entity supporting 4 archetypes:
## - ORB: classic floating ring target (1 HP, 100 pts)
## - DART: crimson weaving drone that fires slow plasma bolts in Survival mode (1 HP, 200 pts)
## - HEAVY: violet/gold armored sphere requiring 3 hits (3 HP, 350 pts)
## - FOCUS: emerald eye-gaze bonus crystal (1 HP, 150 pts, 2x when gazed at)

enum TargetType { ORB, DART, HEAVY, FOCUS }

signal damaged(target: TargetEntity, remaining_hp: int, hit_pos: Vector3)
signal destroyed(target: TargetEntity, points_awarded: int, was_gazed: bool, hit_pos: Vector3)
signal escaped(target: TargetEntity)
signal fired_bolt(origin: Vector3, target_pos: Vector3)

var target_type: TargetType = TargetType.ORB
var max_hp: int = 1
var hp: int = 1
var points: int = 100
var accent_color: Color = Color(0.2, 0.85, 1.0)

var _survival_mode: bool = true
var _player_pos: Vector3 = Vector3(0.0, 1.6, 0.0)
var _base_pos: Vector3 = Vector3.ZERO
var _drift_dir: Vector3 = Vector3.ZERO
var _drift_speed: float = 0.0
var _age: float = 0.0
var _lifetime: float = 12.0
var _weave_phase: float = 0.0
var _weave_amp: float = 0.0
var _fire_timer: float = 3.2
var _gazed: bool = false
var _hit_flash: float = 0.0
var _dead: bool = false

var _visual_root: Node3D
var _core_mat: StandardMaterial3D
var _ring_node: Node3D


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	monitoring = false
	monitorable = true


func setup(
	type: TargetType,
	spawn_pos: Vector3,
	player_pos: Vector3,
	wave: int,
	survival_mode: bool
) -> void:
	target_type = type
	_survival_mode = survival_mode
	_player_pos = player_pos
	_base_pos = spawn_pos
	if is_inside_tree():
		global_position = spawn_pos
	else:
		position = spawn_pos

	_weave_phase = randf() * TAU
	var wave_scale: float = 1.0 + float(maxi(wave - 1, 0)) * 0.12

	match target_type:
		TargetType.ORB:
			max_hp = 1
			points = 100
			accent_color = Color(0.18, 0.86, 1.0)
			_lifetime = 11.0 if survival_mode else 9.0
			_drift_speed = (0.35 if survival_mode else 0.25) * wave_scale
			_weave_amp = 0.45
		TargetType.DART:
			max_hp = 1
			points = 200
			accent_color = Color(1.0, 0.25, 0.3)
			_lifetime = 13.0 if survival_mode else 8.5
			_drift_speed = (0.45 if survival_mode else 0.35) * wave_scale
			_weave_amp = 1.35
			_fire_timer = randf_range(2.6, 4.4)
		TargetType.HEAVY:
			max_hp = 3
			points = 350
			accent_color = Color(0.75, 0.38, 1.0)
			_lifetime = 15.0 if survival_mode else 12.0
			_drift_speed = (0.28 if survival_mode else 0.15) * wave_scale
			_weave_amp = 0.28
		TargetType.FOCUS:
			max_hp = 1
			points = 150
			accent_color = Color(0.2, 0.96, 0.56)
			_lifetime = 10.0 if survival_mode else 8.0
			_drift_speed = 0.18 * wave_scale
			_weave_amp = 0.35

	hp = max_hp
	var to_player: Vector3 = _player_pos - spawn_pos
	to_player.y = 0.0
	if to_player.length_squared() > 0.001:
		_drift_dir = to_player.normalized()
	else:
		_drift_dir = Vector3(0.0, 0.0, 1.0)

	_build_visuals()
	look_at(_player_pos, Vector3.UP)


func _make_mat(color: Color, energy: float, metallic: float = 0.25) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.25
	mat.metallic = metallic
	return mat


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	add_child(_visual_root)

	var shape_node := CollisionShape3D.new()
	var sphere_shape := SphereShape3D.new()

	match target_type:
		TargetType.ORB:
			sphere_shape.radius = 0.42
			_core_mat = _make_mat(accent_color, 1.5)
			var core := SphereMesh.new()
			core.radius = 0.22
			core.height = 0.44
			core.radial_segments = 16
			core.rings = 10
			core.material = _core_mat

			var core_inst := MeshInstance3D.new()
			core_inst.mesh = core
			_visual_root.add_child(core_inst)

			var ring := TorusMesh.new()
			ring.inner_radius = 0.30
			ring.outer_radius = 0.39
			ring.rings = 24
			ring.ring_segments = 8
			ring.material = _make_mat(Color(1.0, 0.62, 0.18), 1.4)

			var ring_inst := MeshInstance3D.new()
			ring_inst.mesh = ring
			ring_inst.rotation.x = PI * 0.5
			_visual_root.add_child(ring_inst)
			_ring_node = ring_inst

		TargetType.DART:
			sphere_shape.radius = 0.40
			_core_mat = _make_mat(accent_color, 1.8)
			var body := BoxMesh.new()
			body.size = Vector3(0.46, 0.46, 0.18)
			body.material = _core_mat

			var body_inst := MeshInstance3D.new()
			body_inst.mesh = body
			body_inst.rotation.z = PI * 0.25
			_visual_root.add_child(body_inst)

			var nose := SphereMesh.new()
			nose.radius = 0.14
			nose.height = 0.28
			nose.material = _make_mat(Color(1.0, 0.85, 0.35), 2.3)

			var nose_inst := MeshInstance3D.new()
			nose_inst.mesh = nose
			nose_inst.position = Vector3(0.0, 0.0, -0.14)
			_visual_root.add_child(nose_inst)

		TargetType.HEAVY:
			sphere_shape.radius = 0.56
			_core_mat = _make_mat(accent_color, 1.3, 0.55)
			var shell := SphereMesh.new()
			shell.radius = 0.38
			shell.height = 0.76
			shell.radial_segments = 18
			shell.rings = 12
			shell.material = _core_mat

			var shell_inst := MeshInstance3D.new()
			shell_inst.mesh = shell
			_visual_root.add_child(shell_inst)

			var armor := TorusMesh.new()
			armor.inner_radius = 0.44
			armor.outer_radius = 0.54
			armor.rings = 24
			armor.ring_segments = 8
			armor.material = _make_mat(Color(1.0, 0.8, 0.2), 1.5, 0.6)

			var armor_inst := MeshInstance3D.new()
			armor_inst.mesh = armor
			_visual_root.add_child(armor_inst)
			_ring_node = armor_inst

		TargetType.FOCUS:
			sphere_shape.radius = 0.42
			_core_mat = _make_mat(accent_color, 1.6)
			var crystal := BoxMesh.new()
			crystal.size = Vector3(0.38, 0.38, 0.38)
			crystal.material = _core_mat

			var crystal_inst := MeshInstance3D.new()
			crystal_inst.mesh = crystal
			crystal_inst.rotation = Vector3(PI * 0.25, PI * 0.25, 0.0)
			_visual_root.add_child(crystal_inst)

			var halo := TorusMesh.new()
			halo.inner_radius = 0.34
			halo.outer_radius = 0.40
			halo.rings = 20
			halo.ring_segments = 6
			halo.material = _make_mat(Color(0.65, 1.0, 0.78), 1.9)

			var halo_inst := MeshInstance3D.new()
			halo_inst.mesh = halo
			halo_inst.rotation.x = PI * 0.5
			_visual_root.add_child(halo_inst)
			_ring_node = halo_inst

	shape_node.shape = sphere_shape
	add_child(shape_node)


func _process(delta: float) -> void:
	if _dead:
		return

	_age += delta
	var spawn_pop: float = minf(_age * 5.0, 1.0)

	# Forward drift toward player + lateral weave
	var lateral := Vector3(-_drift_dir.z, 0.0, _drift_dir.x)
	var weave_offset: float = sin(_age * (2.4 if target_type == TargetType.DART else 1.2) + _weave_phase) * _weave_amp
	var bob_offset: float = sin(_age * 1.9 + _weave_phase * 0.7) * 0.16

	var forward_dist: float = _drift_speed * _age if _survival_mode else minf(_drift_speed * _age, 1.2)
	var next_pos: Vector3 = _base_pos + _drift_dir * forward_dist + lateral * weave_offset
	next_pos.y = _base_pos.y + bob_offset
	global_position = next_pos
	look_at(_player_pos, Vector3.UP)

	# Visual rotation & gaze pulse
	var gaze_scale: float = 1.18 if (_gazed and target_type == TargetType.FOCUS) else 1.0
	_visual_root.scale = Vector3.ONE * (spawn_pop * gaze_scale)

	if _ring_node:
		_ring_node.rotate_z(delta * (2.4 if target_type == TargetType.HEAVY else 1.5))
		if target_type == TargetType.HEAVY:
			_ring_node.rotate_x(delta * 1.1)

	if target_type == TargetType.FOCUS:
		_visual_root.rotate_y(delta * (3.2 if _gazed else 1.1))

	# Hit flash & gaze emission update
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 6.0)
	if _core_mat:
		var base_energy: float = 1.5
		if _gazed and target_type == TargetType.FOCUS:
			base_energy = 3.4
		elif target_type == TargetType.HEAVY and hp < max_hp:
			base_energy = 2.0 + float(max_hp - hp) * 0.5
		_core_mat.emission_energy_multiplier = base_energy + _hit_flash * 4.0

	# Dart fires enemy plasma bolts in Survival mode
	if _survival_mode and target_type == TargetType.DART:
		_fire_timer -= delta
		if _fire_timer <= 0.0:
			_fire_timer = randf_range(4.2, 5.6)
			fired_bolt.emit(global_position, _player_pos)

	# Check escape / reaching player
	var dist_xz: float = Vector2(global_position.x - _player_pos.x, global_position.z - _player_pos.z).length()
	if (_survival_mode and dist_xz < 1.35) or _age >= _lifetime:
		_dead = true
		escaped.emit(self)
		queue_free()


func apply_hit(damage: int, hit_pos: Vector3) -> bool:
	if _dead:
		return false
	hp -= maxi(damage, 1)
	_hit_flash = 1.0
	if hp <= 0:
		_dead = true
		var was_gazed: bool = _gazed and target_type == TargetType.FOCUS
		var awarded: int = points * 2 if was_gazed else points
		destroyed.emit(self, awarded, was_gazed, hit_pos)
		queue_free()
		return true

	damaged.emit(self, hp, hit_pos)
	return false


func set_gazed(gazed: bool) -> void:
	_gazed = gazed


func is_gazed() -> bool:
	return _gazed


func get_accent_color() -> Color:
	return accent_color
