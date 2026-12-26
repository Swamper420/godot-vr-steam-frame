extends Node3D
class_name HitBurst

## Lightweight particle-like shard explosion that self-frees after 0.45s.

const LIFETIME: float = 0.45
const GRAVITY: float = 9.2

var _shards: Array[MeshInstance3D] = []
var _velocities: Array[Vector3] = []
var _spins: Array[Vector3] = []
var _elapsed: float = 0.0


func setup(origin: Vector3, color: Color, shard_count: int = 12) -> void:
	global_position = origin

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.4
	mat.roughness = 0.25

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 0.08)
	mesh.material = mat

	for i in range(shard_count):
		var shard := MeshInstance3D.new()
		shard.mesh = mesh
		shard.scale = Vector3.ONE * randf_range(0.7, 1.35)
		add_child(shard)
		_shards.append(shard)

		var dir := Vector3(
			randf_range(-1.0, 1.0),
			randf_range(-0.2, 1.15),
			randf_range(-1.0, 1.0)
		).normalized()
		_velocities.append(dir * randf_range(2.6, 6.2))
		_spins.append(Vector3(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0), randf_range(-8.0, 8.0)))


func _process(delta: float) -> void:
	_elapsed += delta
	var t: float = clampf(_elapsed / LIFETIME, 0.0, 1.0)
	if t >= 1.0:
		queue_free()
		return

	var scale_factor: float = 1.0 - t * t
	var drag: float = maxf(0.0, 1.0 - delta * 2.4)
	for i in range(_shards.size()):
		var shard: MeshInstance3D = _shards[i]
		var vel: Vector3 = _velocities[i]
		vel.y -= GRAVITY * delta
		vel *= drag
		_velocities[i] = vel
		shard.position += vel * delta
		shard.rotation += _spins[i] * delta
		shard.scale = Vector3.ONE * scale_factor
