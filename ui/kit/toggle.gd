class_name UiToggle
extends UiWidget
## On/off switch whose knob is a snowball.

var on := false
var _t := 0.0


func set_value(v: Variant) -> void:
	if on == bool(v):
		return
	on = bool(v)
	_animate()


func _animate() -> void:
	if UiLook.reduce_motion or not is_visible_in_tree():
		_t = 1.0 if on else 0.0
		queue_redraw()
		return
	var tw := create_tween()
	tw.tween_method(func(x: float) -> void:
		_t = x
		UiMenu.touch(self)
		queue_redraw(), _t, 1.0 if on else 0.0, 0.12)


func _enter_tree() -> void:
	_t = 1.0 if on else 0.0


func flip() -> void:
	on = not on
	UiKit.sound("toggle")
	_animate()
	value_changed.emit(on)


func step(dir: int) -> bool:
	if (dir > 0) != on:
		flip()
	return true


func accept() -> bool:
	flip()
	return true


func click(_p: Vector2) -> void:
	flip()


func _draw() -> void:
	var h := minf(size.y - 8.0, 44.0)
	var w := h * 1.9
	var r := Rect2(4, (size.y - h) * 0.5, w, h)
	var bg := UiLook.NIGHT.lerp(UiLook.ENAMEL.lightened(0.12), _t)
	var sb := UiLook.box(bg, UiLook.SNOW if on else (UiLook.ICE if hovered else UiLook.LINE), 2, Vector4.ZERO, int(h * 0.5))
	draw_style_box(sb, r)
	var kr := h * 0.5 - 6.0
	var c := Vector2(lerpf(r.position.x + h * 0.5, r.end.x - h * 0.5, _t), r.get_center().y)
	var kc := UiLook.MIST.darkened(0.25).lerp(UiLook.SNOW, _t)
	draw_circle(c, kr, kc, true, -1.0, true)
	draw_circle(c + Vector2(-kr, -kr) * 0.28, kr * 0.42, Color(1, 1, 1, 0.35 * _t + 0.12), true, -1.0, true)
	put_text("On" if on else "Off", Rect2(r.end.x + 14, 0, size.x - r.end.x - 14, size.y), UiLook.SNOW if on else UiLook.MIST, 26, 600, HORIZONTAL_ALIGNMENT_LEFT)
	draw_focus(r)
