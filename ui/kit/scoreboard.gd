class_name UiScoreboard
extends VBoxContainer
## Table of scores, drawn row by row; used by pause, results and the in-match scoreboard.

const COLS := [["Score", "score"], ["KOs", "kos"], ["Falls", "deaths"], ["Blocks", "blocks"], ["Aim", "aim"], ["Best throw", "best_throw"]]

var wide := true
var rows: Array = []
var show_header := true
var _sig := 0


func _init() -> void:
	add_theme_constant_override("separation", 6)
	size_flags_horizontal = SIZE_EXPAND_FILL


func refresh(list: Variant = null, teams := {}) -> void:
	var m := Game.match_ctl
	if list == null:
		list = m.scores() if m and m.has_method("scores") else []
		teams = m.team_scores() if m and m.has_method("team_scores") and m.get("cfg") is Dictionary and m.cfg.get("teams", false) else {}
	var h: int = str(list).hash() ^ str(teams).hash() ^ hash(UiLook.text_scale)
	if h == _sig:
		return
	_sig = h
	UiKit.clear(self)
	rows = list
	if list.is_empty():
		add_child(UiKit.label("No scores yet.", "Dim"))
		return
	if teams.size():
		var th := UiKit.hbox([], 18)
		for t in [Defs.Team.RED, Defs.Team.BLUE]:
			th.add_child(UiKit.fill(UiKit.panel(UiKit.hbox([UiKit.glyph(UiLook.TEAM_ICONS[t], 34, team_ink(t)), UiKit.fill(UiKit.label(team_name(t), "Strong")),
				UiKit.label(str(teams.get(t, 0)), "Head")], 12), "Row")))
		add_child(th)
	if show_header:
		add_child(_Row.new({}, 0, teams.size() > 0))
	for i in list.size():
		add_child(_Row.new(list[i], i + 1, teams.size() > 0))
	UiMenu.touch(self)


static func team_name(t: int) -> String:
	return UiLook.TEAM_NAMES[int(Settings.value("access/colorblind"))][clampi(t, 0, 3)]


## Team colour made readable on the dark glass.
static func team_ink(t: int) -> Color:
	var c: Color = UiLook.TEAM_SETS[int(Settings.value("access/colorblind"))][clampi(t, 0, 3)]
	return c.lerp(Color.WHITE, 0.45) if c.get_luminance() < 0.12 else c


static func cell(r: Dictionary, k: String) -> String:
	if k == "aim":
		return UiFormat.percent(r.get("hits", 0), r.get("thrown", 0)) if r.get("thrown", 0) > 0 else "–"
	if k == "best_throw":
		return UiFormat.distance(r.get(k, 0.0)) if r.get(k, 0.0) > 0.0 else "–"
	return str(r.get(k, 0))


class _Row extends Control:
	var d: Dictionary
	var rank := 0
	var teams := false

	func _init(data: Dictionary, n: int, t: bool) -> void:
		d = data
		rank = n
		teams = t
		mouse_filter = MOUSE_FILTER_IGNORE
		custom_minimum_size.y = (34.0 if data.is_empty() else 50.0) * maxf(1.0, UiLook.text_scale * 0.95)

	func _draw() -> void:
		var head := d.is_empty()
		var f := UiLook.font(450 if head else 600)
		var fs := UiLook.fs(24 if head else 27)
		var mine: bool = not head and Net.roster.has(d.pid) and Net.roster[d.pid].get("peer", 0) == Net.my_peer() and Net.roster[d.pid].get("kind", 0) != Defs.Kind.BOT
		if not head:
			draw_style_box(UiLook.box(Color(UiLook.ENAMEL, 0.75) if mine else Color(UiLook.RAISED, 0.6), Color.TRANSPARENT, 0, Vector4.ZERO, 5), Rect2(Vector2.ZERO, size))
		var by := (size.y + f.get_ascent(fs) - f.get_descent(fs)) * 0.5
		var ink := UiLook.MIST if head else UiLook.SNOW
		var name_w := size.x * 0.27
		var x := 16.0
		if not head:
			draw_string(f, Vector2(x, by), str(rank), HORIZONTAL_ALIGNMENT_LEFT, 40, fs, UiLook.MIST)
			x += 40.0
			if teams:
				UiLook.draw_icon(self, UiLook.TEAM_ICONS[clampi(d.get("team", 0), 0, 3)], Rect2(x, size.y * 0.5 - 13, 26, 26), UiScoreboard.team_ink(d.get("team", 0)))
			else:
				draw_circle(Vector2(x + 13, size.y * 0.5), 11, UiLook.SNOW, true, -1, true)
				draw_circle(Vector2(x + 13, size.y * 0.5), 9, d.get("color", Color.WHITE), true, -1, true)
			x += 40.0
			draw_string(f, Vector2(x, by), d.get("name", "") + ("  (left)" if d.get("left", false) else ""), HORIZONTAL_ALIGNMENT_LEFT, name_w - 6, fs, ink)
		x = 96.0 + name_w
		# as many columns as fit, most important first
		var need := 92.0 * maxf(1.0, UiLook.text_scale)
		var n := clampi(int((size.x - x - 10.0) / need), 1, UiScoreboard.COLS.size())
		var w := (size.x - x - 10.0) / n
		for i in n:
			var c: Array = UiScoreboard.COLS[i]
			var s: String = c[0] if head else UiScoreboard.cell(d, c[1])
			var z := fs
			while z > 15 and f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, z).x > w - 8.0:
				z -= 1
			draw_string(f, Vector2(x + w * i, by), s, HORIZONTAL_ALIGNMENT_RIGHT, w - 8.0, z, UiLook.LAMP if i == 0 and not head else ink)
