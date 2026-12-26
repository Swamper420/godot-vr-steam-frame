class_name UiOption
extends UiWidget
## Option selector: arrows step, the middle opens the full list. Pips show the position.

var options: Array = []
var index := 0
var title := ""


func setup(opts: Array, i: int, name_ := "") -> UiOption:
	options = opts
	index = i
	title = name_
	queue_redraw()
	return self


func set_value(v: Variant) -> void:
	index = clampi(int(v), 0, options.size() - 1)
	queue_redraw()


func _pick(i: int) -> void:
	if i == index:
		return
	index = i
	UiKit.sound("click")
	queue_redraw()
	value_changed.emit(index)


func step(dir: int) -> bool:
	_pick(clampi(index + dir, 0, options.size() - 1))
	return true


func accept() -> bool:
	var m := UiMenu.of(self)
	if m:
		m.pick_list(self, options, index, _pick)
	return true


func click(p: Vector2) -> void:
	var a := size.y + 6.0
	if p.x < a:
		step(-1)
	elif p.x > size.x - a:
		step(1)
	else:
		accept()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(UiLook.box(UiLook.RAISED_HI if hovered else UiLook.NIGHT, UiLook.ICE if hovered else UiLook.LINE, 2), r)
	var a := size.y
	var ic := minf(a * 0.5, 30.0)
	for s in 2:
		var ok := index > 0 if s == 0 else index < options.size() - 1
		var cx := a * 0.5 if s == 0 else size.x - a * 0.5
		UiLook.draw_icon(self, "left" if s == 0 else "right", Rect2(Vector2(cx, size.y * 0.5) - Vector2(ic, ic) * 0.5, Vector2(ic, ic)),
			UiLook.SNOW if ok and not read_only else Color(UiLook.MIST, 0.28))
	var pips := options.size() <= 8
	put_text(str(options[index]) if index < options.size() else "", Rect2(a, 0, size.x - a * 2.0, size.y - (8.0 if pips else 0.0)), UiLook.SNOW)
	if pips:
		var n := options.size()
		var w := 14.0
		for i in n:
			draw_circle(Vector2(size.x * 0.5 + (i - (n - 1) * 0.5) * w, size.y - 9.0), 3.4 if i == index else 2.4,
				UiLook.SNOW if i == index else Color(UiLook.MIST, 0.45), true, -1.0, true)
	draw_focus()
