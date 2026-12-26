extends UiPage
## Host, find or join a game on the local network.

var games_box: VBoxContainer
var status: Label
var address: UiTextField
var rows := {}
var shown := ""


func build() -> void:
	var v := frame("Multiplayer")
	status = UiKit.label("", "Dim", true)
	games_box = UiKit.vbox([], 10)
	var sc := UiKit.scroll(games_box)
	var left := UiKit.panel(UiKit.vbox([UiKit.label("Games near you", "Head"), status, sc], 12))
	address = UiTextField.new()
	address.name = "Address"
	address.placeholder_text = "192.168.1.20"
	address.title = "Address of the host"
	address.max_length = 64
	address.text = Settings.value("net/last_address")
	address.text_submitted.connect(func(_s: String) -> void: _join_typed())
	UiKit.fill(address)
	var host := UiKit.panel(UiKit.vbox([UiKit.label("Host a game", "Head"),
		UiKit.label("Friends on your network will see it in this list.", "Dim", true),
		UiKit.button("Host a game", func() -> void: Game.ui.host_game(), "Lamp")], 12))
	var join := UiKit.panel(UiKit.vbox([UiKit.label("Join by address", "Head"), UiKit.hbox([address, UiKit.button("Join", _join_typed)], 12)], 12))
	var me := UiKit.vbox([UiKit.label("You", "Head")], 6)
	for k in ["net/name", "net/color", "net/hat"]:
		var r := UiSettingRow.make(Settings.by_key[k])
		r.widget.custom_minimum_size.x = 340
		rows[k] = r
		me.add_child(r)
	var right := UiKit.vbox([host, join, UiKit.panel(me)], 18)
	body = UiKit.hbox([UiKit.ratio(left, 0.95), UiKit.ratio(UiKit.scroll(right), 1.0)], 24)
	UiKit.fill(body, true, true)
	v.add_child(body)
	tools.add_child(UiKit.button("Same-screen players", func() -> void: menu.open("couch"), "", "couch"))
	tools.add_child(UiKit.button("Network options", func() -> void: menu.open("settings", {section = "Multiplayer"}), "", "sliders"))
	Net.games_found.connect(_show_games)
	Settings.changed.connect(func(k: String, _v: Variant) -> void:
		if rows.has(k): rows[k].refresh()
		if k == "net/last_address" and not address.has_focus(): address.text = Settings.value(k))


func enter(_a: Dictionary) -> void:
	if Net.has_method("start_search"):
		Net.start_search()
	_show_games(Net.games() if Net.has_method("games") else [])


func leave() -> void:
	if Net.has_method("stop_search"):
		Net.stop_search()


func _show_games(list: Array) -> void:
	if not visible:
		return
	status.text = "%d %s found. The list updates by itself." % [list.size(), "game" if list.size() == 1 else "games"] if list.size() else \
		"Looking for games on your network. Ask a friend to choose Host a game, then wait here for a moment."
	list = list.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.get("ping", 0) < b.get("ping", 0) if a.get("joinable", true) == b.get("joinable", true) else a.get("joinable", true))
	var sig := ""
	for g in list:
		sig += "%s|%s|%s|%s|%s|%s;" % [g.get("id", g.get("address")), g.get("players"), g.get("max_players"), g.get("mode"), g.get("joinable"), g.get("in_match")]
	if sig == shown and games_box.get_child_count() == list.size():
		for i in list.size():
			games_box.get_child(i).get_meta("ping").text = "%d ms" % roundi(list[i].get("ping", 0.0))
		UiMenu.touch(self)
		return
	shown = sig
	var had := -1
	var f := get_viewport().gui_get_focus_owner()
	if f and games_box.is_ancestor_of(f):
		had = f.get_index()
	UiKit.clear(games_box)
	for g in list:
		var ok: bool = g.get("joinable", true)
		var b := UiKit.button("", func() -> void: Game.ui.join_game(g.get("address", ""), int(g.get("port", 0))))
		b.disabled = not ok
		var note := "Newer or older version" if not g.get("compatible", true) else ("In a match" if g.get("in_match", false) else ("Full" if not ok else "In the lobby"))
		var ping := UiKit.label("%d ms" % roundi(g.get("ping", 0.0)), "Small", false, HORIZONTAL_ALIGNMENT_RIGHT)
		var name_v := UiKit.vbox([UiKit.label(g.get("name", g.get("host", "Game")), "Strong"), UiKit.label("%s, %s" % [g.get("mode_name", Defs.MODE_NAMES[int(g.get("mode", 0))]), note.to_lower()], "Small")], 0)
		var cnt := UiKit.vbox([UiKit.label("%d of %d" % [g.get("players", 0), g.get("max_players", 0)], "Num", false, HORIZONTAL_ALIGNMENT_RIGHT), ping], 0)
		var h := UiKit.hbox([UiKit.glyph(UiModes.ICONS[clampi(int(g.get("mode", 0)), 0, 5)], 48, UiLook.ICE), UiKit.fill(name_v), cnt], 18)
		var m := UiKit.margin(h, 20, 8, 20, 8)
		m.set_anchors_preset(PRESET_FULL_RECT)
		_ignore(m)
		b.add_child(m)
		b.custom_minimum_size.y = 40 + 62 * UiLook.text_scale
		b.set_meta("ping", ping)
		games_box.add_child(b)
	if had >= 0 and games_box.get_child_count():
		games_box.get_child(mini(had, games_box.get_child_count() - 1)).grab_focus()
	UiMenu.touch(self)


func _ignore(n: Node) -> void:
	if n is Control:
		n.mouse_filter = MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore(c)


func _join_typed() -> void:
	var a := address.text.strip_edges()
	if a == "":
		menu.error("No address yet", "Type the address shown on the host's lobby screen, for example 192.168.1.20.")
		return
	Game.ui.join_game(a, 0)


func first_focus() -> Control:
	return body.find_next_valid_focus()
