extends UiPage
## Results: who took the street, everyone's numbers and a few small honours.

const AWARD_ICONS := {"best_throw": "ruler", "blocks": "shield", "deflects": "refresh", "headshots": "hat_top", "snowmen": "snowman", "assists": "people",
	"best_streak": "star", "hill_time": "mode_hill", "accuracy": "target"}

var head: Label
var sub: Label
var board: UiScoreboard
var awards: VBoxContainer
var again: Button
var out: Button
var info: Label


func build() -> void:
	var v := frame("Results", false)
	head = UiKit.label("", "Big", true)
	sub = UiKit.label("", "Dim", true)
	board = UiScoreboard.new()
	awards = UiKit.vbox([], 10)
	again = UiKit.button("Play again", func() -> void: Game.match_ctl.rematch(), "Lamp")
	out = UiKit.button("Main menu", func() -> void: Game.ui.end_match())
	info = UiKit.label("", "Small", true)
	var left := UiKit.vbox([UiKit.panel(UiKit.scroll(board))], 0)
	left.get_child(0).size_flags_vertical = SIZE_EXPAND_FILL
	var right := UiKit.vbox([UiKit.panel(UiKit.vbox([UiKit.label("Honours", "Head"), UiKit.scroll(awards)], 12)), UiKit.gap(4), info, again, out], 14)
	right.get_child(0).size_flags_vertical = SIZE_EXPAND_FILL
	v.add_child(UiKit.vbox([head, sub], 2))
	body = UiKit.hbox([UiKit.ratio(left, 1.55), UiKit.ratio(right, 0.8)], 24)
	UiKit.fill(body, true, true)
	v.add_child(body)


func enter(_a: Dictionary) -> void:
	var m := Game.match_ctl
	var r: Dictionary = m.results() if m.has_method("results") else {}
	var scores: Array = r.get("scores", m.scores() if m.has_method("scores") else [])
	var ts: Dictionary = r.get("team_scores", {})
	var teams: bool = int(r.get("winner_team", 0)) > 0 or (m.get("cfg") is Dictionary and m.cfg.get("teams", false))
	head.text = headline(r, scores)
	var bits := PackedStringArray()
	if r.has("mode"): bits.append(Defs.MODE_NAMES[clampi(int(r.mode), 0, 5)])
	if int(r.get("wave", 0)) > 0: bits.append("wave %d" % int(r.wave))
	if float(r.get("duration", 0.0)) > 0: bits.append("%s on the clock" % UiFormat.clock(r.duration))
	sub.text = ", ".join(bits)
	board.refresh(scores, ts if teams else {})
	UiKit.clear(awards)
	var list: Array = r.get("awards", [])
	for a in list:
		var row := UiKit.hbox([UiKit.glyph(AWARD_ICONS.get(a.get("stat", ""), "trophy"), 46, UiLook.LAMP),
			UiKit.fill(UiKit.vbox([UiKit.label(a.get("title", ""), "Strong", true), UiKit.label("%s, %s" % [a.get("name", ""), award_value(a)], "Small", true)], 0))], 16)
		awards.add_child(row)
	if list.is_empty():
		awards.add_child(UiKit.label("Nobody stood out this time. Throw a few more.", "Dim", true))
	var host := Net.is_host()
	again.text = "Play again" if host else "Ask for another round"
	out.text = "Back to lobby" if Net.is_online() and host else ("Leave game" if Net.is_online() else "Main menu")
	info.text = "" if host else "The host starts the next match."


static func headline(r: Dictionary, scores: Array) -> String:
	match r.get("reason", ""):
		"overrun": return "The snowmen have the street"
		"victory": return "The Snow King is a puddle"
	if r.get("draw", false):
		return "Dead level"
	if int(r.get("winner_team", 0)) > 0:
		return "%s take the street" % UiScoreboard.team_name(int(r.winner_team))
	for s in scores:
		if s.get("pid", -1) == int(r.get("winner_pid", 0)):
			return "%s takes the street" % s.get("name", "Somebody")
	return "That is that"


static func award_value(a: Dictionary) -> String:
	var v: float = float(a.get("value", 0))
	match a.get("stat", ""):
		"best_throw": return UiFormat.distance(v)
		"accuracy": return "%d%% of throws landed" % roundi(v * 100)
		"hill_time": return "%d seconds in the ring" % roundi(v)
		"blocks": return "%d blocks" % int(v)
		"deflects": return "%d sent back" % int(v)
		"headshots": return "%d hits to the head" % int(v)
		"snowmen": return "%d snowmen" % int(v)
		"assists": return "%d assists" % int(v)
		"best_streak": return "%d in a row" % int(v)
	return str(roundi(v))


func first_focus() -> Control:
	return again


func on_back() -> bool:
	return true


func hints() -> Array:
	return [["accept", "Select"]]
