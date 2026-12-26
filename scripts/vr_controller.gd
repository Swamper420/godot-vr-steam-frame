extends XRController3D

## Sci-fi VR blaster controller with procedural geometry, dynamic laser sight,
## 3D UI button raycast interaction, analog/digital trigger support, recoil, and haptics.

signal blaster_fired(origin: Vector3, direction: Vector3, controller: XRController3D)

const MAX_RAY_LENGTH: float = 30.0
const FIRE_COOLDOWN: float = 0.16
const ANALOG_PRESS_THRESHOLD: float = 0.72
const ANALOG_RELEASE_THRESHOLD: float = 0.35

@export var accent_color: Color = Color(0.18, 0.78, 1.0)
@export var pulse_frequency: float = 120.0
@export var pulse_amplitude: float = 0.42
@export var pulse_duration: float = 0.055

var _blaster_root: Node3D
var _muzzle: Marker3D
var _ray: RayCast3D
var _laser_mesh: MeshInstance3D
var _laser_dot: MeshInstance3D
var _muzzle_flash: MeshInstance3D
var _flash_timer: float = 0.0
var _fire_timer: float = 0.0
var _recoil_offset: float = 0.0
var _recoil_pitch: float = 0.0
var _analog_trigger_down: bool = false
var _hovered_button: DiegeticButton = null


func _ready() -> void:
	_build_blaster()
	_build_ray_and_laser()
	button_pressed.connect(_on_button_pressed)


func _build_blaster() -> void:
	_blaster_root = Node3D.new()
	_blaster_root.name = "BlasterModel"
	add_child(_blaster_root)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.15, 0.18, 0.24)
	body_mat.roughness = 0.38
	body_mat.metallic = 0.65

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = accent_color
	rail_mat.emission_enabled = true
	rail_mat.emission = accent_color
	rail_mat.emission_energy_multiplier = 2.0
	rail_mat.roughness = 0.2

	# Grip
	var grip_mesh := BoxMesh.new()
	grip_mesh.size = Vector3(0.036, 0.11, 0.048)
	grip_mesh.material = body_mat
	var grip := MeshInstance3D.new()
	grip.mesh = grip_mesh
	grip.position = Vector3(0.0, -0.055, 0.045)
	grip.rotation.x = deg_to_rad(18.0)
	_blaster_root.add_child(grip)

	# Upper receiver / body
	var body_mesh := BoxMesh.new()
	body_mesh.size = Vector3(0.052, 0.054, 0.22)
	body_mesh.material = body_mat
	var body := MeshInstance3D.new()
	body.mesh = body_mesh
	body.position = Vector3(0.0, 0.006, -0.04)
	_blaster_root.add_child(body)

	# Barrel shroud
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.018
	barrel_mesh.bottom_radius = 0.022
	barrel_mesh.height = 0.14
	barrel_mesh.radial_segments = 12
	barrel_mesh.material = body_mat
	var barrel := MeshInstance3D.new()
	barrel.mesh = barrel_mesh
	barrel.position = Vector3(0.0, 0.012, -0.18)
	barrel.rotation.x = PI * 0.5
	_blaster_root.add_child(barrel)

	# Glowing energy rail
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.016, 0.012, 0.20)
	rail_mesh.material = rail_mat
	var rail := MeshInstance3D.new()
	rail.mesh = rail_mesh
	rail.position = Vector3(0.0, 0.038, -0.06)
	_blaster_root.add_child(rail)

	# Muzzle marker
	_muzzle = Marker3D.new()
	_muzzle.name = "Muzzle"
	_muzzle.position = Vector3(0.0, 0.012, -0.255)
	_blaster_root.add_child(_muzzle)

	# Muzzle flash sphere
	var flash_mat := StandardMaterial3D.new()
	flash_mat.albedo_color = accent_color
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.96, 0.85)
	flash_mat.emission_energy_multiplier = 4.2
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.042
	flash_mesh.height = 0.084
	flash_mesh.radial_segments = 10
	flash_mesh.rings = 6
	flash_mesh.material = flash_mat
	_muzzle_flash = MeshInstance3D.new()
	_muzzle_flash.mesh = flash_mesh
	_muzzle_flash.position = _muzzle.position
	_muzzle_flash.visible = false
	_blaster_root.add_child(_muzzle_flash)


func _build_ray_and_laser() -> void:
	_ray = RayCast3D.new()
	_ray.name = "AimRay"
	_ray.position = _muzzle.position
	_ray.target_position = Vector3(0.0, 0.0, -MAX_RAY_LENGTH)
	_ray.collision_mask = 3 # Layers 1 (targets/enemy bolts) and 2 (UI buttons)
	_ray.collide_with_areas = true
	_ray.collide_with_bodies = false
	add_child(_ray)

	var laser_mat := StandardMaterial3D.new()
	laser_mat.albedo_color = accent_color
	laser_mat.emission_enabled = true
	laser_mat.emission = accent_color
	laser_mat.emission_energy_multiplier = 2.6
	laser_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var beam := BoxMesh.new()
	beam.size = Vector3(0.005, 0.005, 1.0)
	beam.material = laser_mat
	_laser_mesh = MeshInstance3D.new()
	_laser_mesh.mesh = beam
	add_child(_laser_mesh)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.022
	dot_mesh.height = 0.044
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 6
	dot_mesh.material = laser_mat
	_laser_dot = MeshInstance3D.new()
	_laser_dot.mesh = dot_mesh
	_laser_dot.visible = false
	add_child(_laser_dot)


func _process(delta: float) -> void:
	if _fire_timer > 0.0:
		_fire_timer = maxf(0.0, _fire_timer - delta)

	# Analog trigger edge detection for controllers that only report analog pull
	var trigger_val: float = get_float("trigger")
	if not _analog_trigger_down and trigger_val >= ANALOG_PRESS_THRESHOLD:
		_analog_trigger_down = true
		_try_trigger()
	elif _analog_trigger_down and trigger_val <= ANALOG_RELEASE_THRESHOLD:
		_analog_trigger_down = false

	# Update raycast hover state & dynamic laser beam
	_update_laser_and_hover()

	# Smooth recoil recovery
	var recover: float = minf(delta * 16.0, 1.0)
	_recoil_offset = lerpf(_recoil_offset, 0.0, recover)
	_recoil_pitch = lerpf(_recoil_pitch, 0.0, recover)
	if _blaster_root:
		_blaster_root.position = Vector3(0.0, 0.0, _recoil_offset)
		_blaster_root.rotation = Vector3(_recoil_pitch, 0.0, 0.0)

	# Muzzle flash decay
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		if _muzzle_flash:
			_muzzle_flash.visible = _flash_timer > 0.0
			var s: float = 0.6 + (_flash_timer / 0.045) * 0.9
			_muzzle_flash.scale = Vector3.ONE * s


func _update_laser_and_hover() -> void:
	if _ray == null or _laser_mesh == null:
		return

	var hit_dist: float = MAX_RAY_LENGTH
	var next_hovered: DiegeticButton = null

	if _ray.is_colliding():
		var hit_point: Vector3 = _ray.get_collision_point()
		hit_dist = clampf(_ray.global_position.distance_to(hit_point), 0.1, MAX_RAY_LENGTH)
		var collider: Object = _ray.get_collider()
		if collider is DiegeticButton:
			next_hovered = collider as DiegeticButton
		if _laser_dot:
			_laser_dot.visible = true
			_laser_dot.position = _muzzle.position + Vector3(0.0, 0.0, -hit_dist)
	else:
		if _laser_dot:
			_laser_dot.visible = false

	if next_hovered != _hovered_button:
		if _hovered_button != null and is_instance_valid(_hovered_button):
			_hovered_button.set_hovered(false)
		_hovered_button = next_hovered
		if _hovered_button != null:
			_hovered_button.set_hovered(true)

	var beam_len: float = maxf(hit_dist, 0.15)
	_laser_mesh.scale = Vector3(1.0, 1.0, beam_len)
	_laser_mesh.position = _muzzle.position + Vector3(0.0, 0.0, -beam_len * 0.5)


func _on_button_pressed(button_name: String) -> void:
	if button_name == "trigger_click":
		_try_trigger()
	elif button_name == "grip_click":
		pulse_haptic(pulse_frequency, 0.25, 0.035)


func _try_trigger() -> void:
	if _hovered_button != null and is_instance_valid(_hovered_button):
		pulse_haptic(180.0, 0.25, 0.03)
		_hovered_button.trigger()
		return

	if _fire_timer > 0.0:
		return

	_fire_timer = FIRE_COOLDOWN
	_recoil_offset = 0.036
	_recoil_pitch = deg_to_rad(6.5)
	_flash_timer = 0.045
	if _muzzle_flash:
		_muzzle_flash.visible = true

	pulse_haptic(pulse_frequency, pulse_amplitude, pulse_duration)

	var origin: Vector3 = _muzzle.global_position
	var direction: Vector3 = -global_transform.basis.z.normalized()
	blaster_fired.emit(origin, direction, self)


func pulse_haptic(freq: float, amp: float, duration: float) -> void:
	trigger_haptic_pulse("haptic", freq, amp, duration, 0.0)


func set_laser_visible(is_shown: bool) -> void:
	if _laser_mesh:
		_laser_mesh.visible = is_shown
	if _laser_dot and not is_shown:
		_laser_dot.visible = false
