class_name UiSettingsPage
extends UiPage
## The complete settings page, generated from Settings.schema.

const SECTION_ICONS := {"Graphics": "image", "Performance": "gauge", "VR Comfort": "headset", "Throwing & Shield": "throw", "Controls": "gamepad",
	"Audio": "sound", "Interface": "layout", "Match Rules": "scroll", "Multiplayer": "network", "Accessibility": "person", "Advanced": "wrench"}
const PRESET_NOTES := ["Old laptops", "Standalone headsets", "Most computers", "Gaming computers", "The best cards"]

var sections: PackedStringArray = []
var section := ""
var rows := {}                 # key -> Array of UiSettingRow (or the preset strip)
var rail: VBoxContainer
var rail_buttons := {}
var rail_scroll: UiScroll
var search: UiTextField
var scroll: UiScroll
var stack: VBoxContainer
var section_boxes := {}
var section_scroll := {}
var results: VBoxContainer
var details: UiSettingDetails
var details_box: Control
var current: UiSettingRow
var query := ""


# ---------------------------------------------------------------- rules shared with rows

static func needs_met(e: Dictionary) -> bool:
	var need: String = e.get("needs", "")
	if need == "":
		return true
	var want := true
	if need.begins_with("!"):
		want = false
		need = need.substr(1)
	var v: Variant = Settings.value(need)
	var on := (v as bool) if v is bool else float(v) != 0.0
	return on == want and needs_met(Settings.by_key[need])


## Match rules belong to the host while you are a guest in their game.
static func is_locked(e: Dictionary) -> bool:
	return e.key.begins_with("match/") and Net.is_online() and not Net.is_host()


static func host_value(key: String) -> Variant:
	var cfg: Variant = Game.match_ctl.get("cfg") if Game.match_ctl else null
	var v: Variant = cfg.get(key.trim_prefix("match/")) if cfg is Dictionary else null
	return v if v != null else Settings.value(key)


static func _bind_parts(key: String) -> PackedStringArray:
	var b := str(Settings.value(key))
	var p := b.split(":", true, 1)
	if p.size() < 2 or p[1] == "":
		return []
	if key.begins_with("ctl/vr_"):
		return [p[0], UiFormat.hand_name(p[1])]
	return [p[0], p[1]]


## Other binding options in the same device group that use the same button.
static func conflicts(key: String) -> Array:
	var out := []
	var mine := _bind_parts(key)
	if mine.is_empty():
		return out
	var group := key.get_slice("_", 0)
	for e in Settings.schema:
		if e.type != "binding" or e.key == key or e.key.get_slice("_", 0) != group:
			continue
		var o := _bind_parts(e.key)
		if o.size() == 2 and o[0] == mine[0] and (o[1] == mine[1] or (group == "ctl/vr" and (o[1] == "" or mine[1] == ""))):
			out.append(e.label)
	return out


# ---------------------------------------------------------------- build

func build() -> void:
	var v := frame("Settings")
	search = UiTextField.new()
	search.name = "Search"
	search.placeholder_text = "Search all settings"
	search.title = "Search settings"
	search.live = true
	search.clear_button_enabled = false
	search.custom_minimum_size.x = 380
	search.draw.connect(func() -> void:
		UiLook.draw_icon(search, "search", Rect2(search.size.x - 46, search.size.y * 0.5 - 17, 34, 34), UiLook.MIST))
	search.committed.connect(set_query)
	tools.add_child(search)
	tools.add_child(UiKit.button("Preview", func() -> void: menu.peek(), "", "eye"))
	tools.add_child(UiKit.button("Reset", _reset_menu, "", "reset"))
	for e in Settings.schema:
		if not e.section in sections:
			sections.append(e.section)
	rail = UiKit.vbox([], 3)
	for s in sections:
		var b := UiKit.button(s, show_section.bind(s), "Rail", SECTION_ICONS.get(s, "sliders"))
		b.toggle_mode = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 50
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.draw.connect(_draw_rail_dot.bind(b, s))
		rail_buttons[s] = b
		rail.add_child(b)
	rail_scroll = UiKit.scroll(rail)
	rail_scroll.size_flags_horizontal = SIZE_FILL
	stack = UiKit.vbox([], 0)
	scroll = UiKit.scroll(stack)
	results = UiKit.vbox([], 6)
	results.visible = false
	stack.add_child(results)
	details = UiSettingDetails.new()
	details.page = self
	details_box = UiKit.panel(details)
	details_box.size_flags_vertical = SIZE_FILL
	body = UiKit.hbox([rail_scroll, scroll, details_box], 16)
	UiKit.fill(body, true, true)
	v.add_child(body)
	Settings.changed.connect(_on_changed)
	Net.roster_changed.connect(_refresh_all)
	_fit()
	show_section(sections[0])


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and rail:
		_fit()


func compact() -> bool:
	return UiLook.text_scale > 1.2


func _fit() -> void:
	var c := compact()
	rail_scroll.custom_minimum_size.x = 92 if c else 326
	for s in rail_buttons:
		rail_buttons[s].text = "" if c else s
		rail_buttons[s].accessibility_name = s
	details_box.custom_minimum_size.x = 400 if c else 336
	search.custom_minimum_size.x = 380


func _draw_rail_dot(b: Button, s: String) -> void:
	if section_modified(s):
		b.draw_circle(Vector2(b.size.x - 12, 12) if compact() else Vector2(b.size.x - 16, b.size.y * 0.5), 4.5, UiLook.LAMP, true, -1.0, true)


func section_modified(s: String) -> bool:
	for e in Settings.schema:
		if e.section == s and not Settings.is_default(e.key):
			return true
	return false


func _track(key: String, r: Control) -> void:
	if not rows.has(key):
		rows[key] = []
	rows[key].append(r)
	if r is UiSettingRow:
		r.focused.connect(_on_focused)


## Builds (once) the list for a section; also used by the tests.
func ensure_section(s: String) -> VBoxContainer:
	if section_boxes.has(s):
		return section_boxes[s]
	var box := UiKit.vbox([], 6)
	var note := ""
	if s == "Match Rules":
		note = "These rules apply when you host or play alone."
	var head := UiKit.hbox([UiKit.fill(UiKit.label(s, "Head"))], 12)
	box.add_child(head)
	if note != "":
		box.add_child(UiKit.label(note, "Dim", true))
	var grp := ""
	for e in Settings.schema:
		if e.section != s:
			continue
		if e.group != grp:
			grp = e.group
			var g := UiKit.label(grp, "Group")
			box.add_child(UiKit.margin(g, 4, 0 if box.get_child_count() < 2 else 14, 0, 2))
		if e.key == "gfx/preset":
			var strip := UiPresetStrip.new()
			strip.setup(e, PRESET_NOTES)
			strip.hovered.connect(func() -> void: details.show_entry(e))
			box.add_child(strip)
			_track(e.key, strip)
			continue
		var r := UiSettingRow.make(e)
		box.add_child(r)
		_track(e.key, r)
	box.visible = false
	stack.add_child(box)
	section_boxes[s] = box
	return box


func show_section(s: String) -> void:
	if not s in sections:
		for q in sections: # forgiving match for --ui-section
			if q.to_lower().begins_with(s.to_lower()):
				s = q
		if not s in sections:
			return
	_remember_scroll()
	if query != "":
		query = ""
		search.text = ""
		results.visible = false
	for k in section_boxes:
		section_boxes[k].visible = false
	section = s
	ensure_section(s).visible = true
	for k in rail_buttons:
		rail_buttons[k].set_pressed_no_signal(k == s)
	details.show_section(s)
	_restore_scroll.call_deferred()
	UiMenu.touch(self)


func _remember_scroll() -> void:
	if section != "" and query == "":
		section_scroll[section] = scroll.scroll_vertical


func _restore_scroll() -> void:
	await get_tree().process_frame
	scroll.scroll_vertical = section_scroll.get(section, 0)
	UiMenu.touch(self)


# ---------------------------------------------------------------- search

static func find(q: String) -> Array:
	var words := q.to_lower().split(" ", false)
	var best := []
	var rest := []
	if words.is_empty():
		return best
	for e in Settings.schema:
		var hay := "%s %s %s %s %s" % [e.label, e.tip, e.section, e.group, " ".join(PackedStringArray(e.get("options", [])))]
		hay = hay.to_lower()
		var all := true
		var in_label := true
		for w in words:
			all = all and hay.contains(w)
			in_label = in_label and e.label.to_lower().contains(w)
		if all:
			(best if in_label else rest).append(e)
	return best + rest


func set_query(q: String) -> void:
	q = q.strip_edges()
	if q == query:
		return
	if query == "":
		_remember_scroll()
	query = q
	for r in results.get_children():
		if r is UiSettingRow:
			rows[r.entry.key].erase(r)
	UiKit.clear(results)
	if q == "":
		show_section(section)
		return
	for k in section_boxes:
		section_boxes[k].visible = false
	for k in rail_buttons:
		rail_buttons[k].set_pressed_no_signal(false)
	results.visible = true
	scroll.scroll_vertical = 0
	var hits := find(q)
	results.add_child(UiKit.label("%d %s for “%s”" % [hits.size(), "result" if hits.size() == 1 else "results", q] if hits.size() else "Nothing matches “%s”" % q, "Head", true))
	if hits.is_empty():
		results.add_child(UiKit.label("Try a shorter word, such as “snow”, “sound” or “stick”.", "Dim", true))
	var words := q.to_lower().split(" ", false)
	for e in hits.slice(0, 40):
		var r := UiSettingRow.make(e, "%s, %s" % [e.section, e.group.to_lower()], words)
		results.add_child(r)
		_track(e.key, r)
	if hits.size() > 40:
		results.add_child(UiKit.label("Showing the first 40. Type more to narrow it down.", "Dim", true))
	UiMenu.touch(self)


# ---------------------------------------------------------------- live updates

func _on_changed(key: String, _v: Variant) -> void:
	_refresh_key(key)
	var e: Dictionary = Settings.by_key[key]
	for o in Settings.schema:
		if rows.has(o.key) and (o.get("needs", "").trim_prefix("!") == key or (e.type == "binding" and o.type == "binding") or (key == "ctl/move_hand" and o.type == "binding")):
			_refresh_key(o.key)
	for s in rail_buttons:
		rail_buttons[s].queue_redraw()
	details.refresh(key)
	UiMenu.touch(self)


func _refresh_key(key: String) -> void:
	for r in rows.get(key, []):
		r.refresh()


func _refresh_all() -> void:
	for k in rows:
		_refresh_key(k)


func _on_focused(r: UiSettingRow) -> void:
	if current != r:
		current = r
		details.show_entry(r.entry)
		UiMenu.touch(self)


func _reset_menu() -> void:
	var n := 0
	for e in Settings.schema:
		n += 0 if Settings.is_default(e.key) else 1
	menu.pick_list(tools.get_child(2), ["Reset %s" % section, "Reset everything"], -1, func(i: int) -> void:
		if i == 0:
			menu.confirm("Reset %s?" % section, "Every option in this section goes back to its original value.", "Reset section", reset_section.bind(section))
		else:
			menu.confirm("Reset everything?", "%d changed %s back to the original value. Your name and key bindings are included." % [n, "option goes" if n == 1 else "options go"],
				"Reset everything", reset_section.bind("")))


func reset_section(s: String) -> void:
	for e in Settings.schema:
		if (s == "" or e.section == s) and not is_locked(e):
			Settings.put(e.key, e.default, true)


# ---------------------------------------------------------------- navigation

func enter(args: Dictionary) -> void:
	if args.has("section"):
		show_section(args.section)
	else:
		_restore_scroll.call_deferred()


func leave() -> void:
	_remember_scroll()


func first_focus() -> Control:
	return rail_buttons.get(section, rail_buttons[sections[0]])


func hints() -> Array:
	return [["accept", "Change"], ["step", "Adjust"], ["reset", "Reset option"], ["section", "Next section"], ["search", "Search"], ["cancel", "Back"]]


func on_back() -> bool:
	if query != "":
		search.text = ""
		set_query("")
		first_focus().grab_focus()
		return true
	return false


func handle(e: InputEvent) -> bool:
	var f := get_viewport().gui_get_focus_owner()
	var typing := f is LineEdit and (f as LineEdit).is_editing()
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_F and e.ctrl_pressed or (e.keycode == KEY_SLASH and not typing):
			search.grab_focus()
			return true
		if e.keycode == KEY_DELETE and not typing:
			return _reset_focused(f)
		if e.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
			_cycle(1 if e.keycode == KEY_PAGEDOWN else -1)
			return true
	if e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
				_cycle(1 if e.button_index == JOY_BUTTON_RIGHT_SHOULDER else -1)
				return true
			JOY_BUTTON_Y: return _reset_focused(f)
			JOY_BUTTON_X:
				search.grab_focus()
				menu.ask_text(search.title, search.text, 0, func(s: String) -> void:
					search.text = s
					set_query(s), {live = true})
				return true
	return false


func _reset_focused(f: Control) -> bool:
	while f and not f is UiSettingRow:
		f = f.get_parent() as Control
	if f:
		UiKit.sound("click")
		f.reset()
	return f != null


func _cycle(d: int) -> void:
	show_section(sections[wrapi(sections.find(section) + d, 0, sections.size())])
	UiKit.sound("click")
	rail_buttons[section].grab_focus()
