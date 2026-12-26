extends Label3D
class_name ScorePopup

## Floating billboard score callout that rises and fades out over 0.75s.

const LIFETIME: float = 0.75

var _elapsed: float = 0.0
var _rise_speed: float = 1.15
var _base_color: Color = Color(1.0, 1.0, 1.0)


func setup(origin: Vector3, text_value: String, color: Color = Color(1.0, 0.95, 0.45)) -> void:
	global_position = origin
	text = text_value
	_base_color = color
	modulate = color
	billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pixel_size = 0.0028
	font_size = 44
	outline_size = 8
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	no_depth_test = true


func _process(delta: float) -> void:
	_elapsed += delta
	var t: float = clampf(_elapsed / LIFETIME, 0.0, 1.0)
	if t >= 1.0:
		queue_free()
		return
	global_position.y += _rise_speed * delta * (1.0 - t * 0.45)
	var col: Color = _base_color
	col.a = 1.0 - t * t
	modulate = col
