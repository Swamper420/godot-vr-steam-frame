class_name UiBindField
extends UiWidget
## Shows a binding as a key cap; press to capture a new one.

var binding := ""
var title := ""
var conflict := false:
	set(v):
		conflict = v
		queue_redraw()


func set_value(v: Variant) -> void:
	binding = str(v)
	queue_redraw()


func accept() -> bool:
	var m := UiMenu.of(self)
	if m:
		m.capture_binding(title, binding, func(b: String) -> void:
			binding = b
			queue_redraw()
			value_changed.emit(b))
	return true


func click(_p: Vector2) -> void:
	accept()


func _draw() -> void:
	draw_style_box(UiLook.box(UiLook.RAISED_HI if hovered else UiLook.NIGHT, UiLook.EMBER if conflict else (UiLook.ICE if hovered else UiLook.LINE), 2), Rect2(Vector2.ZERO, size))
	var s := UiFormat.binding(binding)
	var f := UiLook.font(650)
	var w := clampf(f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, UiLook.fs(26)).x + 36.0, 54.0, size.x - 84.0)
	var cap := Rect2(10, 7, w, size.y - 16)
	draw_style_box(UiLook.box(UiLook.LINE.darkened(0.45), Color.TRANSPARENT, 0, Vector4.ZERO, 6), Rect2(cap.position + Vector2(0, 4), cap.size))
	draw_style_box(UiLook.box(UiLook.SNOW, Color.TRANSPARENT, 0, Vector4.ZERO, 6), cap)
	put_text(s, cap.grow_individual(-8, 0, -8, 0), UiLook.NIGHT, 26, 650)
	UiLook.draw_icon(self, "warning" if conflict else "edit", Rect2(size.x - 48, size.y * 0.5 - 15, 30, 30), UiLook.EMBER if conflict else UiLook.MIST)
	draw_focus()
