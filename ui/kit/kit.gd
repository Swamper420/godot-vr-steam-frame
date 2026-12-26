class_name UiKit
extends RefCounted
## Small constructors so pages read like layouts.


static func label(text: String, kind := "", wrap := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	if kind != "":
		l.theme_type_variation = kind + "Label"
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


static func button(text: String, cb: Callable, kind := "", icon := "") -> Button:
	var b := Button.new()
	if kind != "":
		b.theme_type_variation = kind + "Button"
	b.text = text
	if icon != "":
		b.icon = UiLook.icon(icon)
		b.expand_icon = false
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func() -> void:
		sound("back" if b.has_meta("back") else "click")
		cb.call())
	hover_sound(b)
	return b


static func icon_button(icon: String, tip: String, cb: Callable, size := 56.0) -> Button:
	var b := button("", cb, "Ghost", icon)
	b.custom_minimum_size = Vector2(size, size)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.accessibility_name = tip
	b.set_meta("tip", tip)
	return b


static func hover_sound(c: Control) -> void:
	c.mouse_entered.connect(func() -> void: sound("hover"))
	c.focus_entered.connect(func() -> void: sound("hover"))


static func sound(kind: String) -> void:
	Events.ui_sound.emit(kind)


static func hbox(children: Array = [], sep := 12, align := BoxContainer.ALIGNMENT_BEGIN) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align
	for c in children:
		b.add_child(c)
	return b


static func vbox(children: Array = [], sep := 12, align := BoxContainer.ALIGNMENT_BEGIN) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	b.alignment = align
	for c in children:
		b.add_child(c)
	return b


static func fill(c: Control, h := true, v := false) -> Control:
	if h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func ratio(c: Control, r: float) -> Control:
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_stretch_ratio = r
	return c


static func gap(h := 0.0, w := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func spring() -> Control:
	var c := gap()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func panel(child: Control, kind := "") -> PanelContainer:
	var p := PanelContainer.new()
	if kind != "":
		p.theme_type_variation = kind + "Panel"
	p.add_child(child)
	return p


static func margin(child: Control, l := 0, t := 0, r := 0, b := 0) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	m.add_child(child)
	return m


static func scroll(child: Control) -> UiScroll:
	var s := UiScroll.new()
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var m := margin(child, 6, 6, 14, 6) # room for focus rings
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(m)
	fill(s, true, true)
	return s


static func glyph(name: String, size := 32.0, col := UiLook.SNOW) -> UiGlyph:
	var g := UiGlyph.new()
	g.icon = name
	g.tint = col
	g.px = size
	return g


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()
