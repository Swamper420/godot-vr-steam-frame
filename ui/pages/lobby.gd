extends UiPage
## Lobby: who is here, which side they take, what will be played and how to reach the host.

var list: VBoxContainer
var rows := {}                 # pid -> {root, ping, ready, team}
var sig := ""
var count: Label
var addr: Label
var addr_box: Control
var rules_t: Label
var rules: Label
var change: Button
var start: Button
var ready_b: Button
var info: Label


func build() -> void:
	var v := frame("Lobby")
	back_button.visible = false
	list = UiKit.vbox([], 8)
	count = UiKit.label("", "Head")
	var left := UiKit.panel(UiKit.vbox([count, UiKit.scroll(list)], 12))
	addr = UiKit.label("", "Title", true, HORIZONTAL_ALIGNMENT_CENTER)
	addr.size_flags_horizontal = SIZE_EXPAND_FILL
	addr.add_theme_font_override("font", UiLook.font(700)) # dots must be readable
	addr_box = UiKit.vbox([UiKit.label("Friends can join at", "Dim"), UiKit.panel(addr, "Plate"),
		UiKit.hbox([UiKit.button("Copy address", _copy, "Ghost", "copy")], 0)], 10)
	rules_t = UiKit.label("", "Head", true)
	rules = UiKit.label("", "Dim", true)
	change = UiKit.button("Change rules", func() -> void: menu.open("play", {lobby = true}), "", "sliders")
	info = UiKit.label("", "Small", true)
	start = UiKit.button("Start match", _start, "Lamp")
	ready_b = UiKit.button("Ready", _toggle_ready, "Lamp")
	for b in [start, ready_b]:
		b.size_flags_horizontal = SIZE_FILL
	var right := UiKit.vbox([addr_box, UiKit.vbox([UiKit.label("Next match", "Dim"), rules_t, rules, UiKit.hbox([change], 0)], 8), UiKit.spring(), info, ready_b, start], 18)
	body = UiKit.hbox([UiKit.ratio(left, 1.35), UiKit.ratio(UiKit.panel(right), 0.8)], 24)
	UiKit.fill(body, true, true)
	v.add_child(body)
	tools.add_child(UiKit.button("Your look", func() -> void: menu.open("settings", {section = "Multiplayer"}), "", "hat_bobble"))
	tools.add_child(UiKit.button("Same-screen players", func() -> void: menu.open("couch"), "", "couch"))
	tools.add_child(UiKit.button("Leave", _ask_leave, "", "door"))
	Net.roster_changed.connect(_sync)
	Settings.changed.connect(func(k: String, _v: Variant) -> void:
		if k.begins_with("match/") or k == "access/colorblind":
			sig = ""
			_sync())


func enter(_a: Dictionary) -> void:
	sig = ""
	_sync()


func _teams() -> bool:
	return int(_rule("mode")) == Defs.Mode.TEAM_BATTLE or (int(_rule("mode")) == Defs.Mode.KING_OF_THE_HILL and _host_cfg().get("teams", false))


func _rule(k: String) -> Variant:
	return Settings.value("match/" + k)


func _host_cfg() -> Dictionary:
	return menu.pages["play"].config() if menu.pages.has("play") else {}


func _mine(e: Dictionary) -> bool:
	return e.get("peer", 1) == Net.my_peer() and e.get("kind", 0) != Defs.Kind.BOT


func _sync() -> void:
	if not visible:
		return
	var host := Net.is_host()
	var r: Dictionary = Net.roster
	var s := str(host)
	for pid in r:
		var e: Dictionary = r[pid]
		s += "|%s,%s,%s,%s,%s,%s,%s" % [pid, e.get("name"), e.get("color"), e.get("hat"), e.get("team"), e.get("kind"), e.get("ready")]
	if s != sig:
		sig = s
		_rebuild(r, host)
	_ping()
	var n := r.size()
	count.text = "%d %s here" % [n, "player" if n == 1 else "players"]
	var ips: Array = Net.local_addresses() if Net.has_method("local_addresses") else []
	addr_box.visible = host
	addr.text = ips[0] if ips.size() else "No network"
	if ips.size() and int(Settings.value("net/port")) != 24565:
		addr.text += ":%d" % int(Settings.value("net/port"))
	if host:
		var m := int(_rule("mode"))
		rules_t.text = Defs.MODE_NAMES[m]
		var city: Dictionary = Settings.by_key["match/time_of_day"]
		rules.text = "%s, %s, %s." % [UiModes.difficulty_name(int(_rule("difficulty"))), str(city.options[int(_rule("time_of_day"))]).to_lower(),
			str(Settings.by_key["match/weather"].options[int(_rule("weather"))]).to_lower()]
	else:
		rules_t.text = "The host is choosing"
		rules.text = "The match starts when the host is ready."
	change.visible = host
	start.visible = host
	ready_b.visible = not host
	var waiting := 0
	var me_ready := true
	for pid in r:
		var e: Dictionary = r[pid]
		if _mine(e):
			me_ready = me_ready and e.get("ready", false)
		elif e.get("kind", 0) != Defs.Kind.BOT and not e.get("ready", false):
			waiting += 1
	ready_b.text = "Not ready" if me_ready else "Ready"
	info.text = ("Waiting for %d %s to get ready. You can start anyway." % [waiting, "player" if waiting == 1 else "players"] if waiting else ("Everyone is ready." if n > 1 else "You can start alone, and friends can join later.")) if host else ""
	UiMenu.touch(self)


func _rebuild(r: Dictionary, host: bool) -> void:
	var f := get_viewport().gui_get_focus_owner()
	var keep := ""
	if f and list.is_ancestor_of(f):
		keep = f.name
		keep = str(f.get_meta("fid", ""))
	UiKit.clear(list)
	rows.clear()
	var pids: Array = r.keys()
	pids.sort_custom(func(a: int, b: int) -> bool: return [r[a].get("peer", 1), r[a].get("slot", 0), a] < [r[b].get("peer", 1), r[b].get("slot", 0), b])
	for pid in pids:
		var e: Dictionary = r[pid]
		var mine := _mine(e)
		var can := mine or host
		var sw := UiKit.glyph(["hat_none", "hat_bobble", "hat_ushanka", "hat_top", "hat_phones"][clampi(int(e.get("hat", 0)), 0, 4)], 46, (e.get("color", Color.WHITE) as Color).lightened(0.2))
		var kind: String = ["headset", "mouse", "gamepad", "bot"][clampi(int(e.get("kind", 0)), 0, 3)]
		var name_l := UiKit.label(e.get("name", "Player"), "Strong")
		name_l.clip_text = true
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		UiKit.fill(name_l)
		var sub := "Computer" if kind == "bot" else ("Host" if e.get("peer", 1) == 1 else ("You" if mine else ""))
		var ping := UiKit.label(sub, "Small")
		ping.custom_minimum_size.x = 100 * UiLook.text_scale
		ping.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var h := UiKit.hbox([sw, UiKit.glyph(kind, 32, UiLook.MIST), name_l, ping], 14)
		if _teams():
			var t := int(e.get("team", 0))
			var tb := UiKit.button(UiScoreboard.team_name(t), func() -> void: Net.set_team(pid, 2 if int(Net.roster[pid].get("team", 0)) == 1 else 1), "Ghost", UiLook.TEAM_ICONS[clampi(t, 0, 3)])
			for c in ["icon_normal_color", "icon_hover_color", "icon_focus_color", "icon_pressed_color", "icon_disabled_color"]:
				tb.add_theme_color_override(c, UiScoreboard.team_ink(t))
			tb.disabled = not can
			tb.set_meta("fid", "team%d" % pid)
			tb.custom_minimum_size = Vector2(170 * UiLook.text_scale, 56)
			tb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			h.add_child(tb)
		if kind != "bot":
			var rd: bool = e.get("ready", false)
			if mine:
				var rb := UiKit.button("Ready" if rd else "Not ready", func() -> void: Net.set_ready(pid, not Net.roster[pid].get("ready", false)), "Ghost", "check" if rd else "close")
				rb.set_meta("fid", "ready%d" % pid)
				rb.custom_minimum_size = Vector2(190 * UiLook.text_scale, 56)
				rb.alignment = HORIZONTAL_ALIGNMENT_LEFT
				for c in ["icon_normal_color", "icon_hover_color", "icon_focus_color", "icon_pressed_color"]:
					rb.add_theme_color_override(c, UiLook.PINE if rd else UiLook.MIST)
				h.add_child(rb)
			else:
				var st := UiKit.hbox([UiKit.gap(0, 8), UiKit.glyph("check" if rd else "close", 34, UiLook.PINE if rd else UiLook.MIST), UiKit.label("Ready" if rd else "Not ready", "Dim")], 12)
				st.custom_minimum_size.x = (190 if not host else 122) * UiLook.text_scale
				h.add_child(st)
				if host and Net.has_method("kick"):
					var kb := UiKit.icon_button("door", "Remove", func() -> void: menu.confirm("Remove %s?" % e.get("name", "this player"), "They can join again unless you stop hosting.", "Remove", func() -> void: Net.kick(pid)))
					kb.set_meta("fid", "kick%d" % pid)
					h.add_child(kb)
		else:
			h.add_child(UiKit.gap(0, 190 * UiLook.text_scale))
		var p := UiKit.panel(h, "Row")
		p.custom_minimum_size.y = 68
		list.add_child(p)
		rows[pid] = {ping = ping, sub = sub}
	if keep != "":
		for c in list.find_children("*", "Button", true, false):
			if c.get_meta("fid", "") == keep:
				c.grab_focus()


func _ping() -> void:
	for pid in rows:
		var e: Dictionary = Net.roster.get(pid, {})
		if rows[pid].sub == "" and is_instance_valid(rows[pid].ping):
			rows[pid].ping.text = "%d ms" % roundi(float(e.get("ping", 0)))


func tick() -> void:
	_ping()
	UiMenu.touch(self)


func _toggle_ready() -> void:
	var on := ready_b.text == "Ready"
	for pid in Net.roster:
		if _mine(Net.roster[pid]):
			Net.set_ready(pid, on)


func _start() -> void:
	Game.ui.start_match(menu.pages["play"].config() if menu.pages.has("play") else {})


func _copy() -> void:
	DisplayServer.clipboard_set(addr.text)
	menu.toast("Address copied")


func _ask_leave() -> void:
	var host := Net.is_host()
	menu.confirm("Stop hosting?" if host else "Leave this game?", "Everyone else is sent back to their own menu." if host and Net.roster.size() > 1 else "You go back to the main menu.",
		"Stop hosting" if host else "Leave", func() -> void: Game.ui.leave_game())


func on_back() -> bool:
	_ask_leave()
	return true


func handle(e: InputEvent) -> bool:
	if (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R) or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_Y):
		# the pressed device readies its own player
		for pid in Net.roster:
			var p: Dictionary = Net.roster[pid]
			if _mine(p) and ((e is InputEventKey and p.get("kind", 0) != Defs.Kind.GAMEPAD) or (e is InputEventJoypadButton and p.get("kind", 0) == Defs.Kind.GAMEPAD and p.get("device", 0) == e.device)):
				Net.set_ready(pid, not p.get("ready", false))
		return true
	return false


func first_focus() -> Control:
	return start if Net.is_host() else ready_b


func hints() -> Array:
	return [["accept", "Select"], ["ready", "Ready"], ["cancel", "Leave"]]
