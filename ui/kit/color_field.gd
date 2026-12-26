class_name UiColorField
extends UiWidget
## Swatch with its hex value; opens the colour dialog.

var color := Color.WHITE
var title := ""


func set_value(v: Variant) -> void:
	color = v
	queue_redraw()


func accept() -> bool:
	var m := UiMenu.of(self)
	if m:
		m.pick_color(title, color, func(c: Color) -> void:
			color = c
			queue_redraw()
			value_changed.emit(c))
	return true


func click(_p: Vector2) -> void:
	accept()


func _draw() -> void:
	draw_style_box(UiLook.box(UiLook.RAISED_HI if hovered else UiLook.NIGHT, UiLook.ICE if hovered else UiLook.LINE, 2), Rect2(Vector2.ZERO, size))
	draw_style_box(UiLook.box(color, UiLook.SNOW, 2, Vector4.ZERO, 4), Rect2(10, 9, size.x * 0.42, size.y - 18))
	put_text("#" + color.to_html(false).to_upper(), Rect2(size.x * 0.42 + 22, 0, size.x * 0.58 - 74, size.y), UiLook.SNOW, 26, 550, HORIZONTAL_ALIGNMENT_LEFT)
	UiLook.draw_icon(self, "edit", Rect2(size.x - 44, size.y * 0.5 - 14, 28, 28), UiLook.MIST)
	draw_focus()
