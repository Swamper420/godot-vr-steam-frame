extends Node3D
class_name ArenaBuilder

## Lightweight procedural sci-fi VR shooting range.
## Tuned for low draw calls and crisp silhouettes on standalone ARM64 tiled GPUs.

const PILLAR_COUNT: int = 8
const ARENA_RADIUS: float = 9.5

var _beacons: Array[MeshInstance3D] = []
var _time: float = 0.0


func _ready() -> void:
	_build_floor_disc()
	_build_range_rings()
	_build_pillars()
	_build_overhead_halo()
	_build_beacons()


func _process(delta: float) -> void:
	_time += delta
	for i in range(_beacons.size()):
		var beacon: MeshInstance3D = _beacons[i]
		var base_y: float = 3.8 + float(i % 2) * 1.1
		beacon.position.y = base_y + sin(_time * 1.4 + float(i) * 1.2) * 0.25
		beacon.rotate_y(delta * (0.45 if i % 2 == 0 else -0.45))


func _make_emissive_mat(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.roughness = 0.25
	return mat


func _build_floor_disc() -> void:
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.09, 0.11, 0.15)
	floor_mat.roughness = 0.72
	floor_mat.metallic = 0.2

	var disc := CylinderMesh.new()
	disc.top_radius = 10.6
	disc.bottom_radius = 10.8
	disc.height = 0.08
	disc.radial_segments = 32
	disc.material = floor_mat

	var disc_inst := MeshInstance3D.new()
	disc_inst.name = "ArenaDisc"
	disc_inst.mesh = disc
	disc_inst.position = Vector3(0.0, -0.02, 0.0)
	add_child(disc_inst)

	# Play-area boundary center platform
	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.13, 0.16, 0.22)
	pad_mat.roughness = 0.55
	pad_mat.metallic = 0.35

	var pad := CylinderMesh.new()
	pad.top_radius = 4.25
	pad.bottom_radius = 4.4
	pad.height = 0.04
	pad.radial_segments = 24
	pad.material = pad_mat

	var pad_inst := MeshInstance3D.new()
	pad_inst.name = "PlayerPad"
	pad_inst.mesh = pad
	pad_inst.position = Vector3(0.0, 0.01, 0.0)
	add_child(pad_inst)


func _build_range_rings() -> void:
	var radii: Array[float] = [2.5, 5.5, 9.5]
	var colors: Array[Color] = [
		Color(0.12, 0.75, 1.0),
		Color(0.16, 0.58, 0.95),
		Color(0.32, 0.45, 0.95),
	]
	var energies: Array[float] = [1.4, 1.1, 1.8]

	for i in range(radii.size()):
		var r: float = radii[i]
		var mat := _make_emissive_mat(colors[i], energies[i])
		var torus := TorusMesh.new()
		torus.inner_radius = r - 0.045
		torus.outer_radius = r + 0.045
		torus.rings = 48
		torus.ring_segments = 6
		torus.material = mat

		var ring_inst := MeshInstance3D.new()
		ring_inst.name = "RangeRing_%d" % i
		ring_inst.mesh = torus
		ring_inst.position = Vector3(0.0, 0.035, 0.0)
		add_child(ring_inst)


func _build_pillars() -> void:
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.14, 0.17, 0.23)
	pillar_mat.roughness = 0.5
	pillar_mat.metallic = 0.55

	var strip_mat := _make_emissive_mat(Color(0.12, 0.78, 1.0), 1.9)

	var pillar_mesh := BoxMesh.new()
	pillar_mesh.size = Vector3(0.55, 6.2, 0.55)
	pillar_mesh.material = pillar_mesh_mat(pillar_mat)

	var strip_mesh := BoxMesh.new()
	strip_mesh.size = Vector3(0.11, 5.2, 0.06)
	strip_mesh.material = strip_mat

	for i in range(PILLAR_COUNT):
		var angle: float = (TAU / float(PILLAR_COUNT)) * float(i) + PI / 8.0
		var px: float = cos(angle) * ARENA_RADIUS
		var pz: float = sin(angle) * ARENA_RADIUS

		var pillar := Node3D.new()
		pillar.name = "Pillar_%d" % i
		pillar.position = Vector3(px, 0.0, pz)
		pillar.rotation.y = -angle + PI * 0.5

		var body := MeshInstance3D.new()
		body.mesh = pillar_mesh
		body.position = Vector3(0.0, 3.1, 0.0)
		pillar.add_child(body)

		var strip := MeshInstance3D.new()
		strip.mesh = strip_mesh
		strip.position = Vector3(0.0, 2.9, 0.285)
		pillar.add_child(strip)

		add_child(pillar)


func pillar_mesh_mat(mat: StandardMaterial3D) -> StandardMaterial3D:
	return mat


func _build_overhead_halo() -> void:
	var halo_mat := _make_emissive_mat(Color(0.22, 0.68, 1.0), 1.6)
	var halo := TorusMesh.new()
	halo.inner_radius = ARENA_RADIUS - 0.14
	halo.outer_radius = ARENA_RADIUS + 0.14
	halo.rings = 48
	halo.ring_segments = 8
	halo.material = halo_mat

	var halo_inst := MeshInstance3D.new()
	halo_inst.name = "OverheadHalo"
	halo_inst.mesh = halo
	halo_inst.position = Vector3(0.0, 5.8, 0.0)
	add_child(halo_inst)


func _build_beacons() -> void:
	var beacon_colors: Array[Color] = [
		Color(0.18, 0.85, 1.0),
		Color(0.98, 0.52, 0.18),
	]
	for i in range(6):
		var angle: float = (TAU / 6.0) * float(i)
		var dist: float = 12.6
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.32, 0.32, 0.32)
		mesh.material = _make_emissive_mat(beacon_colors[i % 2], 1.7)

		var inst := MeshInstance3D.new()
		inst.name = "Beacon_%d" % i
		inst.mesh = mesh
		inst.position = Vector3(cos(angle) * dist, 4.0, sin(angle) * dist)
		inst.rotation = Vector3(0.6, angle, 0.4)
		add_child(inst)
		_beacons.append(inst)
