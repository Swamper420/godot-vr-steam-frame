extends Area3D
class_name Projectile

## Fast swept player plasma bolts and interceptable enemy orbs.

signal hit_player(bolt: Projectile)
signal intercepted(bolt: Projectile, pos: Vector3)

var is_enemy: bool = false
var _direction: Vector3 = Vector3.FORWARD
var _speed: float = 38.0
var _age: float = 0.0
var _max_lifetime: float = 1.6
var _player_target_pos: Vector3 = Vector3(0.0, 1.6, 0.0)
var _done: bool = false


func setup_player_bolt(origin: Vector3, direction: Vector3, color: Color = Color(0.25, 0.9, 1.0)) -> void:
	is_enemy = false
	_direction = direction.normalized()
	_speed = 38.0
	_max_lifetime = 1.4
	collision_layer = 0
	collision_mask = 0
	monitoring = false
	monitorable = false

	global_position = origin
	if _direction.length_squared() > 0.0001:
		look_at(origin + _direction, Vector3.UP)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.045, 0.045, 0.42)
	mesh.material = mat

	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	add_child(inst)


func setup_enemy_bolt(origin: Vector3, target_pos: Vector3) -> void:
	is_enemy = true
	_player_target_pos = target_pos
	var to_target: Vector3 = target_pos - origin
	_direction = to_target.normalized() if to_target.length_squared() > 0.0001 else Vector3.BACK
	_speed = 4.2
	_max_lifetime = 5.0

	# Put enemy bolt on layer 1 so player bolts can shoot it out of the air.
	collision_layer = 1
	collision_mask = 0
	monitoring = false
	monitorable = true

	global_position = origin

	var shape_node := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.24
	shape_node.shape = sphere
	add_child(shape_node)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.22, 0.16)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.28, 0.12)
	mat.emission_energy_multiplier = 2.8

	var mesh := SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	mesh.radial_segments = 12
	mesh.rings = 8
	mesh.material = mat

	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	add_child(inst)


func intercept(pos: Vector3) -> void:
	if _done or not is_enemy:
		return
	_done = true
	intercepted.emit(self, pos)
	queue_free()


func _physics_process(delta: float) -> void:
	if _done:
		return

	_age += delta
	if _age >= _max_lifetime:
		queue_free()
		return

	var prev_pos: Vector3 = global_position
	var next_pos: Vector3 = prev_pos + _direction * _speed * delta

	if is_enemy:
		global_position = next_pos
		if global_position.distance_to(_player_target_pos) <= 0.55:
			_done = true
			hit_player.emit(self)
			queue_free()
		return

	# Swept raycast for player bolt against layer 1 (targets & enemy bolts)
	var world: World3D = get_world_3d()
	if world != null:
		var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos, 1)
		query.collide_with_areas = true
		query.collide_with_bodies = false
		var hit: Dictionary = world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var collider: Object = hit.get("collider") as Object
			var hit_pos: Vector3 = hit.get("position", next_pos) as Vector3
			if collider is TargetEntity:
				var target := collider as TargetEntity
				target.apply_hit(1, hit_pos)
				_done = true
				queue_free()
				return
			elif collider is Projectile:
				var other := collider as Projectile
				if other.is_enemy:
					other.intercept(hit_pos)
					_done = true
					queue_free()
					return

	global_position = next_pos
