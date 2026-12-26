extends UiPage
## Choose a mode, the difficulty, the city and the rules, then start.

var cards: Array[Button] = []
var list: VBoxContainer
var scroll: UiScroll
var heading: Label
var about: Label
var rows := {}
var bots: UiSlider
var bots_row: Control
var teams_row: Control
var teams: UiToggle
var start: Button
var summary: Label
var lobby := false
var groups: Array = []


func build() -> void:
	var v := frame("Play")
	var grid := GridContainer.new()
	grid.columns = 2
	for i in Defs.MODE_NAMES.size():
		var b := UiKit.button("", _pick.bind(i), "Card")
		b.toggle_mode = true
		b.accessibility_name = Defs.MODE_NAMES[i]
		b.accessibility_description = UiModes.SHORT[i]
		var name_l := UiKit.label(Defs.MODE_NAMES[i], "Head", true)
		name_l.add_theme_font_size_override("font_size", UiLook.fs(32))
		var g := UiKit.glyph(UiModes.ICONS[i], 68, UiLook.ICE)
		g.size_flags_horizontal = SIZE_SHRINK_BEGIN
		var c := UiKit.vbox([g, name_l, UiKit.label(UiModes.SHORT[i], "Small", true)], 4, BoxContainer.ALIGNMENT_CENTER)
		var m := UiKit.margin(c, 26, 14, 20, 14)
		m.set_anchors_preset(PRESET_FULL_RECT)
		for n in [m, c, name_l, c.get_child(2)]:
			n.mouse_filter = MOUSE_FILTER_IGNORE
		b.add_child(m)
		b.custom_minimum_size = Vector2(320, 172)
		UiKit.fill(b, true, true)
		grid.add_child(b)
		cards.append(b)
	UiKit.fill(grid, true, true)
	heading = UiKit.label("", "Title", true)
	about = UiKit.label("", "Body", true)
	list = UiKit.vbox([], 6)
	_fill_rules()
	scroll = UiKit.scroll(list)
	start = UiKit.button("Start match", _start, "Lamp")
	summary = UiKit.label("", "Small", true)
	var right := UiKit.vbox([heading, about, scroll, UiKit.hbox([summary, start], 20)], 14)
	body = UiKit.hbox([UiKit.ratio(grid, 0.82), UiKit.ratio(UiKit.panel(right), 1.0)], 24)
	UiKit.fill(body, true, true)
	v.add_child(body)
	Settings.changed.connect(_on_changed)
	_sync()


func _fill_rules() -> void:
	bots = UiSlider.new().setup(0, 7, 1, 3)
	bots.whole = true
	bots.title = "Computer players"
	bots.format = func(x: float) -> String: return "None" if x == 0 else str(int(x))
	bots.value_changed.connect(func(_v: Variant) -> void: _sync())
	bots_row = _plain_row("Computer players", bots)
	teams = UiToggle.new()
	teams_row = _plain_row("Play in two teams", teams)
	var order := [["", ["match/difficulty"]], ["City", ["match/time_of_day", "match/weather", "match/wind", "match/city_size", "match/seed"]],
		["Rules", ["match/time_limit", "match/score_limit", "match/lives", "match/respawn", "match/friendly_fire", "match/player_damage", "match/speed_limit"]],
		["Snowmen", ["match/snowmen", "match/snowman_density", "match/bosses"]], ["Items", ["match/powerups", "match/powerup_rate", "match/shield_rules", "match/deflect"]]]
	for g in order:
		if g[0] != "":
			var gl := UiKit.margin(UiKit.label(g[0], "Group"), 4, 12, 0, 2)
			list.add_child(gl)
		for k in g[1]:
			var r := UiSettingRow.make(Settings.by_key[k])
			rows[k] = r
			list.add_child(r)
		if g[0] == "":
			list.add_child(bots_row)
			list.add_child(teams_row)


func _plain_row(text: String, w: Control) -> Control:
	var l := UiRowLabel.new()
	l.setup(text)
	return UiKit.panel(UiKit.hbox([l, w], 14), "Row")


func _pick(i: int) -> void:
	Settings.put("match/mode", i)
	_sync()


func _on_changed(k: String, _v: Variant) -> void:
	if rows.has(k):
		rows[k].refresh()
	if k.begins_with("match/"):
		_sync()


func _sync() -> void:
	var m := int(Settings.value("match/mode"))
	for i in cards.size():
		cards[i].set_pressed_no_signal(i == m)
	heading.text = Defs.MODE_NAMES[m]
	about.text = UiModes.LONG[m]
	for k in rows:
		rows[k].visible = UiModes.applies(k, m)
	bots_row.visible = m in UiModes.PVP
	teams_row.visible = m == Defs.Mode.KING_OF_THE_HILL
	var parts := PackedStringArray([UiModes.difficulty_name(int(Settings.value("match/difficulty")))])
	if m in UiModes.PVP and bots.value > 0:
		parts.append("%d computer %s" % [int(bots.value), "player" if bots.value == 1 else "players"])
	parts.append(str(Settings.by_key["match/time_of_day"].options[int(Settings.value("match/time_of_day"))]).to_lower())
	summary.text = ", ".join(parts)
	UiMenu.touch(self)


func config() -> Dictionary:
	var m := int(Settings.value("match/mode"))
	var c := {mode = m}
	if m in UiModes.PVP:
		c.bots = int(bots.value)
	if m == Defs.Mode.KING_OF_THE_HILL:
		c.teams = teams.on
	return c


func enter(a: Dictionary) -> void:
	lobby = a.get("lobby", false)
	start.text = "Use these rules" if lobby else "Start match"
	sign_.label.text = "Match rules" if lobby else "Play"
	if lobby and bots.value == 3 and not has_meta("seen"):
		bots.set_value(0) # friends are here
	set_meta("seen", true)
	_sync()


func _start() -> void:
	if lobby:
		menu.back()
		return
	Game.ui.start_match(config())


func first_focus() -> Control:
	return cards[int(Settings.value("match/mode"))]


func hints() -> Array:
	return [["accept", "Select"], ["step", "Adjust"], ["cancel", "Back"]]
