extends UiPage
## How to play: the idea in a minute, then the controls with your own bindings.

const TABS := [["The basics", "snowflake"], ["In VR", "headset"], ["Mouse and keyboard", "keyboard"], ["Gamepad", "gamepad"]]
const PAD := [["Move", "Left stick"], ["Look", "Right stick"], ["Throw (hold to charge)", "Right trigger"], ["Raise shield", "Left trigger"], ["Scoop snow", "X"], ["Jump", "A"],
	["Crouch", "B"], ["Use powerup", "Y"], ["Sprint", "Left stick click"], ["Scoreboard", "View"], ["Menu", "Menu"]]

var tabs: Array[Button] = []
var list: VBoxContainer
var scroll: UiScroll
var tab := 0


func build() -> void:
	var v := frame("How to play")
	var rail := UiKit.vbox([], 4)
	for i in TABS.size():
		var b := UiKit.button(TABS[i][0], _show_tab.bind(i), "Rail", TABS[i][1])
		b.toggle_mode = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(330, 60)
		tabs.append(b)
		rail.add_child(b)
	list = UiKit.vbox([], 8)
	scroll = UiKit.scroll(list)
	body = UiKit.hbox([rail, UiKit.fill(UiKit.panel(scroll))], 28)
	UiKit.fill(body, true, true)
	v.add_child(body)
	tools.add_child(UiKit.button("Change controls", func() -> void: menu.open("settings", {section = "Controls"}), "", "sliders"))


func enter(a: Dictionary) -> void:
	_show_tab(int(a.get("tab", tab)))


func _show_tab(i: int) -> void:
	tab = i
	for t in tabs.size():
		tabs[t].set_pressed_no_signal(t == i)
	UiKit.clear(list)
	scroll.scroll_vertical = 0
	match i:
		0:
			for x in [["snowball", "Scoop", "Grab snow from the ground, a ledge or a car roof. Squeeze it for a moment: a tight ball flies faster and hits harder."],
					["throw", "Throw", "A real throw, with your real arm. On a gamepad or mouse, hold to charge and let go."],
					["shield_line", "Block", "Keep the shield between you and the snow. Swing it into a snowball to send it back."],
					["heart", "Stay standing", "Hits to the head hurt most. Cocoa warms you up again."],
					["gift", "Pick things up", "Powerups glow around the city. Some work at once, others wait until you use them."],
					["snowman", "Watch the snowmen", "They lean back before they throw. Knock the head off to finish one quickly."]]:
				_basic(x[0], x[1], x[2])
		1:
			_control("Scoop snow", ["Grip", "Trigger", "Grip or trigger"][int(Settings.value("throw/grab_button"))])
			_control("Throw", "Swing and let go" if int(Settings.value("throw/grab_mode")) == 0 else "Swing and press again")
			_control("Block", "Move your shield arm")
			_control("Take a stored ball", "Grab at your " + ["throwing hip", "shield hip", "chest"][int(Settings.value("throw/pouch_side"))])
			var left := int(Settings.value("ctl/move_hand")) == 0
			_control("Move", ["%s stick", "%s stick, point and release", "Swing both arms", "Walk in your own room"][int(Settings.value("vr/locomotion"))].replace("%s", "Left" if left else "Right"))
			if int(Settings.value("vr/turn_mode")) != 2:
				_control("Turn", ("Right" if left else "Left") + " stick")
			_binds("ctl/vr_")
			_control("Check your watch", "Turn your wrist")
			_control("Use this menu", "Point and pull the trigger, or poke it")
		2:
			_control("Look", "Mouse")
			_binds("ctl/key_")
			_control("Menu", "Escape")
		3:
			var rows: Array = Game.players.pad_controls() if Game.players and Game.players.has_method("pad_controls") else PAD
			for r in rows:
				_control(r[0], r[1])
	UiMenu.touch(self)


func _basic(icon: String, title: String, text: String) -> void:
	var h := UiKit.hbox([UiKit.glyph(icon, 56, UiLook.ICE), UiKit.fill(UiKit.vbox([UiKit.label(title, "Head"), UiKit.label(text, "Dim", true)], 2))], 26)
	list.add_child(UiKit.margin(h, 8, 6, 8, 8))


func _binds(prefix: String) -> void:
	for e in Settings.schema:
		if e.type == "binding" and e.key.begins_with(prefix):
			_control(e.label, UiFormat.binding(Settings.value(e.key)))


func _control(what: String, how: String) -> void:
	var cap := PanelContainer.new()
	cap.add_theme_stylebox_override("panel", UiLook.box(UiLook.SNOW, UiLook.MIST.darkened(0.35), 0, Vector4(16, 5, 16, 6), 6))
	var l := UiKit.label(how, "Num")
	l.add_theme_color_override("font_color", UiLook.NIGHT)
	cap.add_child(l)
	cap.size_flags_vertical = SIZE_SHRINK_CENTER
	var p := UiKit.panel(UiKit.hbox([UiKit.fill(UiKit.label(what, "Strong", true)), cap], 16), "Row")
	p.custom_minimum_size.y = 62
	list.add_child(p)


func first_focus() -> Control:
	return tabs[tab]


func handle(e: InputEvent) -> bool:
	if e is InputEventJoypadButton and e.pressed and e.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		_show_tab(wrapi(tab + (1 if e.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1), 0, tabs.size()))
		tabs[tab].grab_focus()
		return true
	return false
