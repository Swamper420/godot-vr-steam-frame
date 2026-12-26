class_name UiGlyph
extends Control
## One icon from the set, tinted, scaled with text size.

var icon := "info":
	set(v):
		icon = v
		queue_redraw()
var tint := Color.WHITE:
	set(v):
		tint = v
		queue_redraw()
var px := 32.0:
	set(v):
		px = v
		update_minimum_size()


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_vertical = SIZE_SHRINK_CENTER


func _get_minimum_size() -> Vector2:
	return Vector2.ONE * px * UiLook.text_scale


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		update_minimum_size()


func _draw() -> void:
	var s := minf(size.x, size.y)
	UiLook.draw_icon(self, icon, Rect2((size - Vector2(s, s)) * 0.5, Vector2(s, s)), tint)
