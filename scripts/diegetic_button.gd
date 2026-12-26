extends Area3D
class_name DiegeticButton

## Interactive 3D panel button for VR laser pointers and desktop center-ray clicking.
## Placed on physics collision layer 2 (UI layer).

signal activated

@export var label_text: String = "Button"
@export var button_size: Vector2 = Vector2(0.75, 0.22)
@export var accent_color: Color = Color(0.18, 0.72, 1.0)

var _hovered: bool = false
var _panel_mat: StandardMaterial3D
var _border_mat: StandardMaterial3D
var _label: Label3D
var _target_scale: Vector3 = Vector3.ONE
var _built: bool = false


func _ready() -> void:
	collision_layer = 2
	collision_mask = 0
	monitoring = false
	monitorable = true
	_build_visuals()


func _build_visuals() -> void:
	if _built:
		return
	_built = true

	var depth: float = 0.04

	# Collision shape
	var shape_node := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(button_size.x, button_size.y, depth * 1.8)
	shape_node.shape = box_shape
	add_child(shape_node)

	# Outer border glow frame
	_border_mat = StandardMaterial3D.new()
	_border_mat.albedo_color = accent_color
	_border_mat.emission_enabled = true
	_border_mat.emission = accent_color
	_border_mat.emission_energy_multiplier = 0.85
	_border_mat.roughness = 0.3

	var border_mesh := BoxMesh.new()
	border_mesh.size = Vector3(button_size.x + 0.032, button_size.y + 0.032, depth * 0.75)
	border_mesh.material = _border_mat

	var border_inst := MeshInstance3D.new()
	border_inst.mesh = border_mesh
	border_inst.position = Vector3(0.0, 0.0, -0.008)
	add_child(border_inst)

	# Main dark panel face
	_panel_mat = StandardMaterial3D.new()
	_panel_mat.albedo_color = Color(0.08, 0.11, 0.17)
	_panel_mat.emission_enabled = true
	_panel_mat.emission = accent_color * 0.25
	_panel_mat.emission_energy_multiplier = 0.25
	_panel_mat.roughness = 0.45
	_panel_mat.metallic = 0.35

	var panel_mesh := BoxMesh.new()
	panel_mesh.size = Vector3(button_size.x, button_size.y, depth)
	panel_mesh.material = _panel_mat

	var panel_inst := MeshInstance3D.new()
	panel_inst.mesh = panel_mesh
	add_child(panel_inst)

	# Crisp foreground label
	_label = Label3D.new()
	_label.text = label_text
	_label.pixel_size = 0.0022
	_label.font_size = 42
	_label.outline_size = 6
	_label.modulate = Color(0.95, 0.98, 1.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.position = Vector3(0.0, 0.0, depth * 0.5 + 0.008)
	add_child(_label)


func _process(delta: float) -> void:
	var speed: float = minf(delta * 14.0, 1.0)
	scale = scale.lerp(_target_scale, speed)
	if _border_mat and _panel_mat:
		var target_border: float = 2.6 if _hovered else 0.85
		var target_panel: float = 0.75 if _hovered else 0.25
		_border_mat.emission_energy_multiplier = lerpf(_border_mat.emission_energy_multiplier, target_border, speed)
		_panel_mat.emission_energy_multiplier = lerpf(_panel_mat.emission_energy_multiplier, target_panel, speed)


func set_hovered(hovered: bool) -> void:
	_hovered = hovered
	_target_scale = Vector3(1.07, 1.07, 1.07) if hovered else Vector3.ONE
	if _label:
		_label.modulate = Color(1.0, 1.0, 1.0) if hovered else Color(0.9, 0.95, 1.0)


func set_label(text: String) -> void:
	label_text = text
	if _label:
		_label.text = text


func set_accent(color: Color) -> void:
	accent_color = color
	if _border_mat:
		_border_mat.albedo_color = color
		_border_mat.emission = color
	if _panel_mat:
		_panel_mat.emission = color * 0.25


func trigger() -> void:
	scale = Vector3(0.95, 0.95, 0.95)
	activated.emit()
