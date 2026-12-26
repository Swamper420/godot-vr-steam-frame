class_name UiKeyboard
extends UiWidget
## On-screen keyboard: one control, drawn keys, works with laser, fingertip, mouse and gamepad.

signal done(s: String)

const PAGES := [
	["1234567890", "qwertyuiop", "asdfghjkl-", "zxcvbnm.:_"],
	["1234567890", "åäöøæüßéèê", "àáâãçñíìîï", "óòôõúùûýÿž"],
	["1234567890", "!?@#%&*()+", "=/\\\"',;<>[]", "{}|~^€£$§°"],
]

var title := ""
var text := ""
var max_len := 0
var numeric := false
var live := Callable()
var shift := false
var layer := 0
var cur := Vector2i(0, 1)
var keys: Array = []          # [{rect, id, label, icon, row, col}]
var _hover := -1


func setup(t: String, s: String, n: int, num: bool, cb: Callable) -> void:
	title = t
	text = s
	max_len = n
	numeric = num
	live = cb


func place(area: Vector2) -> void:
	size = Vector2(560 if numeric else 1080, 520)
	position = Vector2((area.x - size.x) * 0.5, area.y - size.y - 24)
	mouse_exited.connect(func() -> void: _hover = -1)
	_layout()


func _layout() -> void:
	keys.clear()
	var top := 118.0
	var pad := 24.0
	var g := 8.0
	var rows: Array = ["123", "456", "789", "-0."] if numeric else PAGES[layer]
	var h := (size.y - top - pad - g * rows.size()) / (rows.size() + 1)
	for r in rows.size():
		var line: String = rows[r]
		var w := (size.x - pad * 2 - g * (line.length() - 1)) / line.length()
		for c in line.length():
			var ch := line[c].to_upper() if shift and layer < 2 and line[c] != "ß" else line[c]
			keys.append({rect = Rect2(pad + c * (w + g), top + r * (h + g), w, h), id = ch, label = ch, icon = "", row = r})
	var spec: Array = [["back", 1.0, "", "backspace"], ["ok", 1.6, "Done", ""]] if numeric else \
		[["shift", 1.2, "", "shift"], ["layer", 1.4, ["åäö", "#+=", "abc"][layer], ""], [" ", 4.0, "Space", ""], ["back", 1.3, "", "backspace"], ["ok", 2.0, "Done", ""]]
	var total := 0.0
	for s in spec: total += s[1]
	var x := pad
	var unit := (size.x - pad * 2 - g * (spec.size() - 1)) / total
	for s in spec:
		keys.append({rect = Rect2(x, top + rows.size() * (h + g), s[1] * unit, h), id = s[0], label = s[2], icon = s[3], row = rows.size()})
		x += s[1] * unit + g
	queue_redraw()


func _press(i: int) -> void:
	if i < 0:
		return
	var id: String = keys[i].id
	UiKit.sound("click")
	match id:
		"back": text = text.left(-1)
		"ok":
			done.emit(text)
			return
		"shift":
			shift = not shift
			_layout()
		"layer":
			layer = (layer + 1) % PAGES.size()
			_layout()
		_:
			if max_len <= 0 or text.length() < max_len:
				text += id
				if shift:
					shift = false
					_layout()
	if live.is_valid():
		live.call(text)
	queue_redraw()
	UiMenu.touch(self)


func _at(p: Vector2) -> int:
	for i in keys.size():
		if keys[i].rect.grow(4).has_point(p):
			return i
	return -1


func click(p: Vector2) -> void:
	_press(_at(p))


## Hardware typing still works while the keyboard is up.
func handle(e: InputEvent) -> bool:
	if e is InputEventKey and e.pressed:
		if e.keycode == KEY_BACKSPACE:
			text = text.left(-1)
		elif e.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			done.emit(text)
			return true
		elif e.unicode >= 32 and (max_len <= 0 or text.length() < max_len):
			text += char(e.unicode)
		else:
			return false
		if live.is_valid():
			live.call(text)
		queue_redraw()
		return true
	return false


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var i := _at(e.position)
		if i != _hover:
			_hover = i
			if i >= 0: UiKit.sound("hover")
			queue_redraw()
			UiMenu.touch(self)
		return
	for d in [["ui_left", Vector2(-1, 0)], ["ui_right", Vector2(1, 0)], ["ui_up", Vector2(0, -1)], ["ui_down", Vector2(0, 1)]]:
		if e.is_action_pressed(d[0], true):
			_move(d[1])
			accept_event()
			return
	if e.is_action_pressed("ui_accept"):
		_press(maxi(_hover, 0))
		accept_event()
		return
	if e is InputEventMouseButton:
		super(e)


func _move(d: Vector2) -> void:
	if _hover < 0:
		_hover = 10
		queue_redraw()
		return
	var from: Vector2 = keys[_hover].rect.get_center()
	var best := -1
	var bd := INF
	for i in keys.size():
		var v: Vector2 = keys[i].rect.get_center() - from
		var along := v.dot(d)
		if i == _hover or along < 4.0 or (d.y == 0 and absf(v.y) > 4.0):
			continue
		var q := along + absf(v.dot(Vector2(-d.y, d.x))) * 2.0
		if q < bd:
			bd = q
			best = i
	if best >= 0:
		_hover = best
		UiKit.sound("hover")
		queue_redraw()
		UiMenu.touch(self)


func _draw() -> void:
	draw_style_box(UiPlateBox.new(UiLook.TEX_PANE, Vector4.ZERO, Color(1.25, 1.25, 1.25)), Rect2(Vector2.ZERO, size))
	var f := Rect2(24, 48, size.x - 48, 60)
	_label()
	draw_style_box(UiLook.box(UiLook.NIGHT, UiLook.LAMP, 2), f)
	_field(f)
	for i in keys.size():
		var k: Dictionary = keys[i]
		var on: bool = (k.id == "shift" and shift)
		var bg := UiLook.LAMP if k.id == "ok" else (UiLook.ENAMEL if on else (UiLook.RAISED_HI if i == _hover else UiLook.RAISED))
		draw_style_box(UiLook.box(bg, UiLook.LAMP if i == _hover else UiLook.LINE, 3 if i == _hover else 1, Vector4.ZERO, 6), k.rect)
		var col := UiLook.LAMP_DARK if k.id == "ok" else UiLook.SNOW
		if k.icon != "":
			UiLook.draw_icon(self, k.icon, Rect2(k.rect.get_center() - Vector2(18, 18), Vector2(36, 36)), col)
		else:
			_key_text(k.label, k.rect, col)


func _label() -> void:
	draw_string(UiLook.font(550), Vector2(34, 38), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 68, 24, UiLook.MIST)


func _field(r: Rect2) -> void:
	var f := UiLook.font(600)
	var w := minf(f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x, r.size.x - 44)
	draw_string(f, Vector2(r.position.x + 18, r.position.y + 41), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 40, 32, UiLook.SNOW)
	draw_rect(Rect2(r.position.x + 21 + w, r.position.y + 13, 3, 34), UiLook.LAMP)


func _key_text(s: String, r: Rect2, col: Color) -> void:
	var f := UiLook.font(600)
	draw_string(f, Vector2(r.position.x, r.get_center().y + 11), s, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 32, col)
