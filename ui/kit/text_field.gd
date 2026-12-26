class_name UiTextField
extends LineEdit
## LineEdit that hands over to the on-screen keyboard in VR and with a gamepad.

signal committed(s: String)

var title := ""
var live := false          # report every keystroke
var _opening := false


func _init() -> void:
	custom_minimum_size = Vector2(320, 0)
	select_all_on_focus = true
	size_flags_vertical = SIZE_SHRINK_CENTER
	keep_editing_on_text_submit = false
	text_submitted.connect(func(s: String) -> void: committed.emit(s))
	focus_exited.connect(func() -> void: if not live and not _opening: committed.emit(text))
	text_changed.connect(func(s: String) -> void: if live: committed.emit(s))


func set_value(v: Variant) -> void:
	if not has_focus():
		text = str(v)


func _gui_input(e: InputEvent) -> void:
	var m := UiMenu.of(self)
	if m == null or not m.wants_keyboard() or not editable:
		return
	if e.is_action_pressed("ui_accept") or (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		accept_event()
		_opening = true
		unedit()
		m.ask_text(title if title != "" else placeholder_text, text, max_length, func(s: String) -> void:
			text = s
			_opening = false
			committed.emit(s), {live = live})
