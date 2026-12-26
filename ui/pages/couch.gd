extends UiPage
## Same-screen players: press a button on a free device to join, B to leave.
## Slot 0 is this device's main player (headset, or keyboard / first gamepad on a flat screen).

const HATS := ["hat_none", "hat_bobble", "hat_ushanka", "hat_top", "hat_phones"]
const NAMES := ["Robin", "Wren", "Finch", "Magpie", "Starling"]

var slots: Array = []            # [{kind, device, name, color, hat}]
var grid: HBoxContainer
var note: Label
var go: Button
var layout: UiSettingRow


func build() -> void:
	var v := frame("Same-screen players")
	grid = UiKit.hbox([], 18)
	UiKit.fill(grid, true, true)
	note = UiKit.label("", "Body", true)
	layout = UiSettingRow.make(Settings.by_key["net/couch_layout"])
	Settings.changed.connect(func(k: String, _v: Variant) -> void:
		if k == "net/couch_layout": layout.refresh()
		if visible and k in ["net/name", "net/color", "net/hat"]:
			_load()
			_show_slots())
	go = UiKit.button("Choose a match", func() -> void:
		if Net.is_online(): menu.back()
		else: menu.open("play"), "Lamp")
	body = UiKit.vbox([note, grid, UiKit.hbox([UiKit.fill(layout), go], 24)], 18)
	UiKit.fill(body, true, true)
	v.add_child(body)


func enter(_a: Dictionary) -> void:
	_load()
	go.text = "Done" if Net.is_online() else "Choose a match"
	_show_slots()


func _load() -> void:
	slots = Net.local_slots() if Net.has_method("local_slots") else []
	if slots.is_empty():
		slots = [{kind = Defs.Kind.VR if Game.xr_active else Defs.Kind.KEYBOARD, device = 0, name = Settings.value("net/name"), color = Settings.value("net/color"), hat = Settings.value("net/hat")}]


func max_slots() -> int:
	return 5 if slots.size() and slots[0].kind == Defs.Kind.VR else 4


func _find(kind: int, device: int) -> int:
	for i in slots.size():
		if slots[i].kind == kind and (kind != Defs.Kind.GAMEPAD or slots[i].device == device):
			return i
	return -1


func add_player(kind: int, device: int) -> bool:
	if _find(kind, device) >= 0 or slots.size() >= max_slots():
		return false
	var i := slots.size()
	var base: Color = Settings.value("net/color")
	slots.append({kind = kind, device = device, name = NAMES[i % NAMES.size()], color = Color.from_hsv(fposmod(base.h + 0.21 * i, 1.0), 0.7, 0.88), hat = 1 + i % 4})
	UiKit.sound("toggle")
	_apply()
	return true


func remove_player(i: int) -> void:
	if i > 0 and i < slots.size():
		slots.remove_at(i)
		UiKit.sound("back")
		_apply()


func _apply() -> void:
	Settings.put("net/couch_players", slots.size() - 1)
	if Net.has_method("set_local_slots"):
		var a: Array[Dictionary] = []
		for s in slots:
			a.append(s.duplicate())
		Net.set_local_slots(a)
	_show_slots()


func _show_slots() -> void:
	var f := get_viewport().gui_get_focus_owner()
	var keep: String = f.get_meta("fid", "") if f and grid.is_ancestor_of(f) else ""
	UiKit.clear(grid)
	for i in max_slots():
		grid.add_child(_card(i))
	note.text = "Press A on a gamepad%s to join. Press B on that gamepad to leave again." % (", or Enter on the keyboard," if _find(Defs.Kind.KEYBOARD, 0) < 0 else "")
	if not Input.get_connected_joypads().size():
		note.text = "Connect a gamepad for each extra player, then press A on it to join."
	if keep != "":
		for c in grid.find_children("*", "Button", true, false):
			if c.get_meta("fid", "") == keep:
				c.grab_focus()
	UiMenu.touch(self)


func _card(i: int) -> Control:
	var p := PanelContainer.new()
	UiKit.fill(p, true, true)
	if i >= slots.size():
		p.add_theme_stylebox_override("panel", UiPlateBox.new(UiLook.TEX_PANE, Vector4(20, 24, 20, 24), Color(1, 1, 1, 0.8)))
		p.add_child(UiKit.vbox([UiKit.glyph("plus", 54, Color(UiLook.MIST, 0.6)), UiKit.label("Free seat", "Head", false, HORIZONTAL_ALIGNMENT_CENTER),
			UiKit.label("Press A to join", "Dim", true, HORIZONTAL_ALIGNMENT_CENTER)], 14, BoxContainer.ALIGNMENT_CENTER))
		return p
	var s: Dictionary = slots[i]
	p.add_theme_stylebox_override("panel", UiPlateBox.new(UiLook.TEX_CARD, Vector4(24, 26, 24, 22)))
	var kind: String = ["headset", "keyboard", "gamepad", "bot"][s.kind]
	var dev: String = ["Headset", "Keyboard and mouse", "Gamepad %d" % (int(s.device) + 1), ""][s.kind]
	var nm := UiKit.label(s.name, "Head", false, HORIZONTAL_ALIGNMENT_CENTER)
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var v := UiKit.vbox([UiKit.glyph(HATS[clampi(int(s.hat), 0, 4)], 96, (s.color as Color).lightened(0.2)), nm,
		UiKit.hbox([UiKit.glyph(kind, 30, UiLook.MIST), UiKit.label(dev, "Small")], 10, BoxContainer.ALIGNMENT_CENTER), UiKit.spring()], 12)
	var row1 := UiKit.hbox([_small("Name", "edit", i, func() -> void: menu.ask_text("Player name", s.name, 16, func(t: String) -> void: _edit(i, "name", t if t.strip_edges() != "" else s.name))),
		_small("Colour", "", i, func() -> void: menu.pick_color("Jacket colour", s.color, func(c: Color) -> void: _edit(i, "color", c)), s.color),
		_small("Hat", HATS[clampi(int(s.hat), 0, 4)], i, func() -> void: _edit(i, "hat", (int(slots[i].hat) + 1) % 5))], 8, BoxContainer.ALIGNMENT_CENTER)
	v.add_child(row1)
	if i > 0:
		var lb := UiKit.button("Leave", remove_player.bind(i), "Ghost", "close")
		lb.set_meta("fid", "leave%d" % i)
		v.add_child(lb)
	p.add_child(v)
	return p


func _small(tip: String, icon: String, i: int, cb: Callable, fill_c := Color.TRANSPARENT) -> Button:
	var b := UiKit.button("", cb, "", icon)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.accessibility_name = tip
	b.custom_minimum_size = Vector2(64, 58)
	b.set_meta("fid", "%s%d" % [tip, i])
	if fill_c.a > 0:
		for st in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(st, UiLook.box(fill_c, UiLook.SNOW if st != "normal" else UiLook.MIST, 2))
	return b


func _edit(i: int, k: String, v: Variant) -> void:
	if i >= slots.size():
		return
	slots[i][k] = v
	if i == 0: # the main player's look is a setting
		Settings.put("net/" + k, v)
	_apply()


func handle(e: InputEvent) -> bool:
	if e is InputEventJoypadButton and e.pressed:
		var at := _find(Defs.Kind.GAMEPAD, e.device)
		if at < 0 and e.button_index in [JOY_BUTTON_A, JOY_BUTTON_START]:
			if slots.size() == 1 and slots[0].kind == Defs.Kind.KEYBOARD and not Settings.value("net/couch_keyboard"):
				slots[0].kind = Defs.Kind.GAMEPAD
				slots[0].device = e.device
				_apply()
				return true
			return add_player(Defs.Kind.GAMEPAD, e.device)
	if e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ENTER, KEY_SPACE] and _find(Defs.Kind.KEYBOARD, 0) < 0 \
			and Settings.value("net/couch_keyboard"):
		return add_player(Defs.Kind.KEYBOARD, 0)
	return false


## B: the pressing pad leaves its seat before it leaves the page. The menu asks through this hook.
func pad_cancel(device: int) -> bool:
	var at := _find(Defs.Kind.GAMEPAD, device)
	if at > 0:
		remove_player(at)
		return true
	return false


func first_focus() -> Control:
	return go


func hints() -> Array:
	return [["accept", "Select"], ["cancel", "Back"]]
