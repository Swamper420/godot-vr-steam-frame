extends UiPage
## Title page: a street sign and the way in.

var nav: VBoxContainer
var plate: UiSign
var who: Label
var who_mark: UiGlyph


func build() -> void:
	plate = UiSign.make("Snowball\nScuffle", 100)
	plate.label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.label.add_theme_constant_override("line_spacing", -26)
	plate.size_flags_horizontal = SIZE_SHRINK_BEGIN
	nav = UiKit.vbox([], 4)
	for i in [["Play", "play", "play"], ["Multiplayer", "multiplayer", "people"], ["Same-screen players", "couch", "couch"], ["Settings", "settings", "sliders"],
			["How to play", "help", "book"], ["Credits", "credits", "list"]]:
		_item(i[0], i[2], func() -> void: menu.open(i[1]))
	_item("Quit", "door", func() -> void: menu.confirm("Leave the snow?", "The game will close.", "Quit", func() -> void:
		Settings.save()
		get_tree().quit()))
	nav.size_flags_horizontal = SIZE_SHRINK_BEGIN
	who_mark = UiKit.glyph("hat_bobble", 38)
	who = UiKit.label("", "Small")
	var me := UiKit.hbox([who_mark, who], 12)
	body = UiKit.vbox([plate, UiKit.gap(6), nav, UiKit.spring()], 14)
	var m := UiKit.margin(body, 64, 48, 40, 76)
	m.set_anchors_preset(PRESET_FULL_RECT)
	add_child(m)
	var corner := UiKit.panel(me)
	corner.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT, PRESET_MODE_MINSIZE, 48)
	corner.grow_horizontal = GROW_DIRECTION_BEGIN
	add_child(corner)
	_fit()


func _item(text: String, icon: String, cb: Callable) -> void:
	var b := UiKit.button(text, cb, "Nav", icon)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.x = 520
	nav.add_child(b)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and plate:
		_fit()


func _fit() -> void:
	var big := UiLook.text_scale > 1.2
	plate.label.text = "Snowball Scuffle" if big else "Snowball\nScuffle"
	plate.label.add_theme_font_size_override("font_size", 76 if big else 100)
	nav.add_theme_constant_override("separation", 0 if big else 3)


func enter(_a: Dictionary) -> void:
	tick()


func tick() -> void:
	who.text = "Playing as %s" % Settings.value("net/name")
	who_mark.icon = ["hat_none", "hat_bobble", "hat_ushanka", "hat_top", "hat_phones"][int(Settings.value("net/hat"))]
	var c: Color = Settings.value("net/color")
	who_mark.tint = c.lightened(0.25)


func first_focus() -> Control:
	return nav.get_child(0)


func hints() -> Array:
	return [["accept", "Select"]]


func backdrop() -> int:
	return 1
