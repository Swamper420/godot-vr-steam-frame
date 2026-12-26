class_name UiPresetStrip
extends PanelContainer
## Graphics presets as five plates. Applies at once, so the city behind the menu is the preview.

signal hovered

var entry: Dictionary
var widget: Control            # first button, for tests and focus
var buttons: Array[Button] = []
var status: Label


func setup(e: Dictionary, notes: Array) -> void:
	entry = e
	theme_type_variation = "RowPanel"
	var h := UiKit.hbox([], 8)
	for i in notes.size():
		var b := UiKit.button(e.options[i], func() -> void: Settings.put(e.key, i))
		b.toggle_mode = true
		b.accessibility_description = notes[i]
		b.focus_entered.connect(func() -> void: hovered.emit())
		b.mouse_entered.connect(func() -> void: hovered.emit())
		b.clip_text = true
		b.custom_minimum_size.y = 58
		b.set_meta("note", notes[i])
		UiKit.fill(b)
		h.add_child(b)
		buttons.append(b)
	widget = buttons[0]
	status = UiKit.label("", "Small", true)
	add_child(UiKit.margin(UiKit.vbox([h, status], 8), 0, 8, 6, 8))
	refresh()


func refresh() -> void:
	var v := int(Settings.value(entry.key))
	for i in buttons.size():
		buttons[i].set_pressed_no_signal(i == v)
	status.text = "Good for %s." % str(buttons[v].get_meta("note")).to_lower() if v < buttons.size() else "Custom: you have changed some options below. Pick a preset to start over."
