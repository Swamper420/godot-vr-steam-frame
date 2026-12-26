class_name UiSettingRow
extends PanelContainer
## One option: modified dot, name, value widget, reset. Works from a schema entry alone.

signal focused(row: UiSettingRow)

var entry: Dictionary
var label: UiRowLabel
var widget: Control
var reset_button: Button
var modified := false
var dimmed := false
var locked := false
var lit := false


static func make(e: Dictionary, sub := "", needle: PackedStringArray = []) -> UiSettingRow:
	var r := UiSettingRow.new()
	r._build(e, sub, needle)
	return r


func _build(e: Dictionary, sub: String, needle: PackedStringArray) -> void:
	entry = e
	name = "Row_" + e.key.replace("/", "_")
	theme_type_variation = "RowPanel"
	mouse_filter = MOUSE_FILTER_PASS
	label = UiRowLabel.new()
	label.setup(e.label, sub, needle)
	widget = make_widget(e)
	widget.name = "Widget"
	reset_button = UiKit.icon_button("reset", "Reset this option", reset, 44)
	reset_button.focus_mode = FOCUS_CLICK
	reset_button.modulate.a = 0.0
	var h := UiKit.hbox([label, reset_button, widget], 10)
	add_child(h)
	widget.focus_entered.connect(_set_lit.bind(true))
	widget.focus_exited.connect(_set_lit.bind(false))
	mouse_entered.connect(func() -> void: focused.emit(self))
	widget.mouse_entered.connect(func() -> void: focused.emit(self))
	refresh()


## The widget for any schema type, already showing the live value and writing it back.
static func make_widget(e: Dictionary) -> Control:
	var key: String = e.key
	var put := func(v: Variant) -> void: Settings.put(key, v)
	var w: Control
	match e.type:
		"bool": w = UiToggle.new()
		"enum": w = UiOption.new().setup(e.options, int(Settings.value(key)), e.label)
		"range", "int":
			var s := UiSlider.new().setup(e.min, e.max, e.step, float(Settings.value(key)))
			s.whole = e.type == "int"
			s.default_value = float(e.default)
			s.title = e.label
			s.format = func(v: float) -> String: return UiFormat.number(e, v)
			s.parse = func(t: String) -> float: return UiFormat.parse(e, t)
			s.commit_on_release = key in ["access/text_scale", "ui/menu_scale", "ui/menu_distance"] # these move the slider itself
			w = s
		"color":
			var c := UiColorField.new()
			c.title = e.label
			w = c
		"binding":
			var b := UiBindField.new()
			b.title = e.label
			w = b
		_:
			var t := UiTextField.new()
			t.title = e.label
			t.max_length = e.get("max_length", 32)
			t.committed.connect(put)
			t.custom_minimum_size.x = 380
			w = t
	w.accessibility_name = e.label
	w.accessibility_description = e.tip
	if w is UiWidget:
		w.value_changed.connect(put)
	w.set_value(Settings.value(key))
	return w


func reset() -> void:
	if not locked:
		Settings.put(entry.key, entry.default)
		if widget.is_inside_tree():
			widget.grab_focus()


func shown_value() -> Variant:
	return UiSettingsPage.host_value(entry.key) if locked else Settings.value(entry.key)


func refresh() -> void:
	locked = UiSettingsPage.is_locked(entry)
	if not (widget is LineEdit and widget.has_focus()):
		widget.set_value(shown_value())
	modified = not Settings.is_default(entry.key) and not locked
	dimmed = not UiSettingsPage.needs_met(entry)
	if widget is UiWidget:
		widget.read_only = locked
	elif widget is LineEdit:
		widget.editable = not locked
	if widget is UiBindField:
		widget.conflict = not UiSettingsPage.conflicts(entry.key).is_empty()
	label.modulate.a = 0.5 if dimmed else 1.0
	widget.modulate.a = 0.55 if dimmed or locked else 1.0
	reset_button.modulate.a = 1.0 if modified else 0.0
	reset_button.mouse_filter = MOUSE_FILTER_STOP if modified else MOUSE_FILTER_IGNORE
	reset_button.focus_mode = FOCUS_ALL if modified else FOCUS_NONE
	queue_redraw()


func _set_lit(on: bool) -> void:
	lit = on
	if on:
		focused.emit(self)
	queue_redraw()


func _draw() -> void:
	if lit:
		draw_style_box(UiLook.box(Color(UiLook.RAISED_HI, 0.75), Color.TRANSPARENT, 0, Vector4.ZERO, 5), Rect2(Vector2.ZERO, size))
	if modified:
		draw_circle(Vector2(9, size.y * 0.5), 4.5, UiLook.LAMP, true, -1.0, true)
	if locked:
		UiLook.draw_icon(self, "lock", Rect2(reset_button.position.x + 24, size.y * 0.5 - 14, 28, 28), UiLook.MIST)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and widget and widget is LineEdit:
		widget.custom_minimum_size.x = 380
