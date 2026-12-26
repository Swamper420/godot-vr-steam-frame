class_name UiColorDialog
extends VBoxContainer
## Jacket-friendly presets plus hue, saturation, brightness and hex.

const PRESETS := ["e23b3b", "f0762b", "f5c33b", "8ec63f", "2f9e58", "2bb3a3", "298cd9", "3557c9", "7a4bc4", "c84a9e", "7b4a2d", "f2f2f2", "9aa3ad", "22262e"]

var color := Color.WHITE
var cb: Callable
var sample: Panel
var sliders: Array[UiSlider] = []
var hex: UiTextField


func setup(c: Color, on_change: Callable) -> void:
	color = c
	cb = on_change
	add_theme_constant_override("separation", 16)
	sample = Panel.new()
	sample.custom_minimum_size = Vector2(0, 64)
	add_child(sample)
	var g := HFlowContainer.new()
	for p in PRESETS:
		var pc := Color(p)
		var b := UiKit.button("", func() -> void: _apply(pc))
		b.custom_minimum_size = Vector2(66, 54)
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, UiLook.box(pc, UiLook.SNOW if st != "normal" else UiLook.LINE, 2, Vector4.ZERO, 5))
		b.accessibility_name = "#" + p
		g.add_child(b)
	add_child(g)
	for i in 3:
		var s := UiSlider.new().setup(0, 360 if i == 0 else 100, 5 if i == 0 else 2, 0)
		s.title = ["Hue", "Strength", "Brightness"][i]
		s.format = func(v: float) -> String: return "%d%s" % [roundi(v), "°" if i == 0 else "%"]
		s.value_changed.connect(func(_v: Variant) -> void:
			_apply(Color.from_hsv(minf(sliders[0].value / 360.0, 0.9999), sliders[1].value / 100.0, sliders[2].value / 100.0), false))
		sliders.append(s)
		var l := UiKit.label(s.title)
		l.custom_minimum_size.x = UiLook.fs(140)
		add_child(UiKit.hbox([l, UiKit.fill(s)], 12))
	hex = UiTextField.new()
	hex.title = "Colour code"
	hex.max_length = 7
	hex.custom_minimum_size.x = 200
	hex.committed.connect(func(t: String) -> void:
		if Color.html_is_valid(t): _apply(Color.html(t)))
	var hl := UiKit.label("Code")
	hl.custom_minimum_size.x = UiLook.fs(140)
	add_child(UiKit.hbox([hl, hex], 12))
	_apply(c, true, true)


func _apply(c: Color, move := true, quiet := false) -> void:
	c.a = 1.0
	color = c
	sample.add_theme_stylebox_override("panel", UiLook.box(c, UiLook.SNOW, 2))
	if move:
		sliders[0].set_value(roundi(c.h * 360.0))
		sliders[1].set_value(roundi(c.s * 100.0))
		sliders[2].set_value(roundi(c.v * 100.0))
	hex.text = "#" + c.to_html(false).to_upper()
	UiMenu.touch(self)
	if not quiet:
		cb.call(c)
