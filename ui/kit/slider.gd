class_name UiSlider
extends UiWidget
## Stepped slider with an exact value box. Very wide ranges become a plain number field.

var lo := 0.0
var hi := 1.0
var inc := 0.1
var value := 0.0
var default_value := NAN
var whole := false
var format := func(v: float) -> String: return str(v)
var parse := func(s: String) -> float: return s.to_float()
var title := ""
var field_mode := false       # no track, just - value +
var commit_on_release := false
var _drag := false
var _edit: LineEdit


func setup(min_v: float, max_v: float, step_v: float, v: float) -> UiSlider:
	lo = min_v
	hi = max_v
	inc = step_v
	value = v
	field_mode = (hi - lo) / inc > 400.0
	return self


func set_value(v: Variant) -> void:
	value = float(v)
	queue_redraw()


func _box_w() -> float:
	return 128.0 * maxf(1.0, lerpf(1.0, UiLook.text_scale, 0.7))


func _put(v: float, quiet := false) -> void:
	v = clampf(snappedf(v - lo, inc) + lo, lo, hi)
	if absf(v - hi) < inc * 0.01: v = hi
	v = snappedf(v, 0.0001)
	if is_equal_approx(v, value):
		return
	value = v
	UiKit.sound("slider")
	queue_redraw()
	if not quiet:
		value_changed.emit(value)


func step(dir: int) -> bool:
	_put(value + dir * inc * (10.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0))
	return true


func _value_rect() -> Rect2:
	if field_mode:
		return Rect2(size.y + 6.0, 0, size.x - size.y * 2.0 - 12.0, size.y)
	return Rect2(size.x - _box_w(), 0, _box_w(), size.y)


func _track() -> Vector2: # x from, x to
	return Vector2(16.0, size.x - _box_w() - 28.0)


func accept() -> bool:
	edit()
	return true


## Type an exact value.
func edit() -> void:
	var m := UiMenu.of(self)
	if m and m.wants_keyboard():
		m.ask_text(title, _plain(), 12, func(s: String) -> void: _typed(s), {numeric = true})
		return
	if _edit:
		return
	_edit = LineEdit.new()
	_edit.text = _plain()
	_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var r := _value_rect()
	add_child(_edit)
	_edit.position = r.position
	_edit.size = r.size
	_edit.text_submitted.connect(func(s: String) -> void:
		_typed(s)
		_end_edit(true))
	_edit.focus_exited.connect(func() -> void:
		if _edit:
			_typed(_edit.text)
			_end_edit(false))
	_edit.gui_input.connect(func(e: InputEvent) -> void:
		if e.is_action_pressed("ui_cancel"):
			_edit.accept_event()
			_end_edit(true))
	_edit.grab_focus()
	_edit.edit()
	_edit.select_all()


func _end_edit(refocus: bool) -> void:
	var e := _edit
	_edit = null
	if e:
		e.queue_free()
	if refocus:
		grab_focus()
	queue_redraw()


func _plain() -> String:
	var s: String = format.call(value)
	var out := ""
	for ch in s:
		if ch in "0123456789.-":
			out += ch
	return out if out != "" else str(int(value) if whole else value)


func _typed(s: String) -> void:
	s = s.strip_edges().replace(",", ".")
	if s == "" or not (s.rstrip("%x×°msfpHkzni/ ").is_valid_float()):
		return
	_put(parse.call(s))


func click(p: Vector2) -> void:
	if field_mode:
		if p.x < size.y + 3: step(-1)
		elif p.x > size.x - size.y - 3: step(1)
		else: edit()
		return
	if _value_rect().has_point(p):
		edit()
		return
	_drag = true
	_slide(p.x)


func _slide(x: float) -> void:
	var t := _track()
	_put(lerpf(lo, hi, clampf((x - t.x) / (t.y - t.x), 0.0, 1.0)), commit_on_release)


func _gui_input(e: InputEvent) -> void:
	if _drag:
		if e is InputEventMouseMotion:
			_slide(e.position.x)
			accept_event()
			return
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
			_drag = false
			if commit_on_release:
				value_changed.emit(value)
			accept_event()
			queue_redraw()
			return
	super(e)


func _draw() -> void:
	var vr := _value_rect()
	if field_mode:
		for s in 2:
			var br := Rect2(0.0 if s == 0 else size.x - size.y, 0, size.y, size.y)
			draw_style_box(UiLook.box(UiLook.RAISED_HI if hovered else UiLook.RAISED, UiLook.LINE, 2), br)
			UiLook.draw_icon(self, "minus" if s == 0 else "plus", br.grow(-size.y * 0.24), UiLook.SNOW)
	else:
		var t := _track()
		var y := size.y * 0.5
		var f := inverse_lerp(lo, hi, value)
		var x := lerpf(t.x, t.y, f)
		var n := roundi((hi - lo) / inc)
		draw_style_box(UiLook.box(UiLook.NIGHT, UiLook.ICE if hovered or _drag else UiLook.LINE, 2, Vector4.ZERO, 7), Rect2(t.x - 7, y - 7, t.y - t.x + 14, 14))
		if n <= 24:
			for i in range(1, n):
				draw_circle(Vector2(lerpf(t.x, t.y, float(i) / n), y), 1.8, Color(UiLook.MIST, 0.6))
		if x > t.x + 2:
			draw_style_box(UiLook.box(UiLook.ICE.darkened(0.25), Color.TRANSPARENT, 0, Vector4.ZERO, 4), Rect2(t.x - 3, y - 3.5, x - t.x + 3, 7))
		if not is_nan(default_value): # small notch where the default sits
			var dx := lerpf(t.x, t.y, inverse_lerp(lo, hi, default_value))
			draw_line(Vector2(dx, y + 11), Vector2(dx, y + 18), Color(UiLook.MIST, 0.8), 2.5)
		var kr := 15.0 if hovered or _drag else 13.0
		draw_circle(Vector2(x, y + 1.5), kr, Color(0, 0, 0, 0.35), true, -1.0, true)
		draw_circle(Vector2(x, y), kr, UiLook.MIST if read_only else UiLook.SNOW, true, -1.0, true)
	if _edit == null:
		draw_style_box(UiLook.box(UiLook.NIGHT, UiLook.LINE, 2), vr)
		put_text(format.call(value), vr.grow_individual(-8, 0, -8, 0), UiLook.SNOW)
	draw_focus()
