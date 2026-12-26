class_name UiSign
extends PanelContainer
## Enamel street-name plate with fresh snow lying on its top edge. The signature element.

var label: Label
var snow: Control
var seed_ := 3


static func make(t: String, px := 44, kind := "Plate") -> UiSign:
	var s := UiSign.new()
	s.theme_type_variation = kind + "Panel"
	s.label = UiKit.label(t, "Title")
	s.label.set_meta("px", px)
	s.add_child(s.label)
	s.snow = Control.new()
	s.snow.mouse_filter = MOUSE_FILTER_IGNORE
	s.snow.top_level = false
	s.add_child(s.snow)
	s.snow.draw.connect(s._draw_snow)
	s.size_flags_vertical = SIZE_SHRINK_CENTER
	s.mouse_filter = MOUSE_FILTER_IGNORE
	s._size_font()
	s.seed_ = t.hash() % 997
	return s


func _size_font() -> void:
	if label.get_meta("px") != 44:
		label.add_theme_font_size_override("font_size", UiLook.fs(label.get_meta("px")))


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and label:
		_size_font()


func _draw_snow() -> void:
	# snow is a child of the content box; undo the content margins
	var sb := get_theme_stylebox("panel")
	var o := -Vector2(sb.content_margin_left, sb.content_margin_top)
	draw_cap(snow, o.x + 15.0, o.x + size.x - 15.0, o.y, seed_)


## Lumpy strip of snow resting on the line y from x0 to x1.
static func draw_cap(c: CanvasItem, x0: float, x1: float, y: float, sd: int, depth := 1.0) -> void:
	var n := maxi(8, int((x1 - x0) / 7.0))
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	for i in n + 1:
		var t := float(i) / n
		var x := lerpf(x0, x1, t)
		var edge := smoothstep(0.0, 0.07, t) * smoothstep(0.0, 0.10, 1.0 - t)
		var h := 8.0 + 3.2 * sin(x * 0.031 + sd) + 2.4 * sin(x * 0.083 + sd * 2.1) + 1.2 * sin(x * 0.21 + sd * 0.7)
		var d := 2.5 + 2.6 * maxf(0.0, sin(x * 0.057 + sd * 1.7)) + 1.6 * maxf(0.0, sin(x * 0.17 + sd * 3.1))
		top.append(Vector2(x, y - h * edge * depth + 1.5))
		low.append(Vector2(x, y + d * (0.35 + 0.65 * edge) * depth + 1.0))
	var poly := top.duplicate()
	var rev := low.duplicate()
	rev.reverse()
	poly.append_array(rev)
	var sh := low.duplicate()
	for i in sh.size():
		sh[i].y += 2.0
	c.draw_polyline(sh, Color(0.02, 0.05, 0.12, 0.35), 3.0, true)
	c.draw_colored_polygon(poly, Color("eef4fb"))
	c.draw_polyline(low, Color("b7cbe6"), 2.0, true)
	c.draw_polyline(top, Color("ffffff"), 1.6, true)
