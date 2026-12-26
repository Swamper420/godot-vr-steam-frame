class_name UiWidget
extends Control
## Base of the custom-drawn value widgets: focus ring, hover state, left/right stepping, read-only.

signal value_changed(v: Variant)

var hovered := false
var read_only := false:
	set(v):
		read_only = v
		queue_redraw()


func _init() -> void:
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	size_flags_vertical = SIZE_SHRINK_CENTER
	mouse_entered.connect(func() -> void:
		hovered = true
		UiKit.sound("hover")
		queue_redraw())
	mouse_exited.connect(func() -> void:
		hovered = false
		queue_redraw())
	focus_entered.connect(func() -> void:
		if not hovered: UiKit.sound("hover")
		queue_redraw())
	focus_exited.connect(queue_redraw)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		update_minimum_size()
		queue_redraw()


func _get_minimum_size() -> Vector2:
	return Vector2(380, 52.0 * maxf(1.0, UiLook.text_scale))


func set_value(_v: Variant) -> void:
	pass


## Left / right. Return true when handled.
func step(_dir: int) -> bool:
	return false


func accept() -> bool:
	return false


func click(_p: Vector2) -> void:
	pass


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed:
		accept_event()
		if not read_only:
			click(e.position)
		return
	var used := false
	if e.is_action_pressed("ui_left", true):
		used = read_only or step(-1)
	elif e.is_action_pressed("ui_right", true):
		used = read_only or step(1)
	elif e.is_action_pressed("ui_accept"):
		used = read_only or accept()
	if used:
		accept_event()


func draw_focus(r := Rect2()) -> void:
	if has_focus(true):
		draw_style_box(UiLook.focus_box(), r if r.has_area() else Rect2(Vector2.ZERO, size))


func put_text(s: String, r: Rect2, col: Color, px := 26.0, weight := 600, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var f := UiLook.font(weight)
	var fs := UiLook.fs(px)
	while fs > 14 and f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > r.size.x:
		fs -= 1
	var y := r.position.y + (r.size.y + f.get_ascent(fs) - f.get_descent(fs)) * 0.5
	draw_string(f, Vector2(r.position.x, y), s, align, r.size.x, fs, col)
