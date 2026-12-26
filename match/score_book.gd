extends RefCounted
## Per-player statistics. The host writes them; every peer holds a synced copy.

const BLANK := {
	pid = 0, name = "", color = Color.WHITE, team = 0, score = 0, kos = 0, deaths = 0, blocks = 0,
	thrown = 0, hits = 0, best_throw = 0.0, assists = 0, headshots = 0, long_throws = 0, deflects = 0,
	snowmen = 0, damage = 0.0, streak = 0, best_streak = 0, hill_time = 0.0, left = false,
}

var rows := {}   # pid -> row
var team := {}   # team -> score


func clear() -> void:
	rows.clear()
	team.clear()


func row(pid: int) -> Dictionary:
	if not rows.has(pid):
		var r := BLANK.duplicate()
		r.pid = pid
		rows[pid] = r
	return rows[pid]


## Follows the roster: new players get a row, departed ones keep theirs but are marked.
func refresh(roster: Dictionary, use_teams: bool) -> void:
	for pid: int in roster:
		var e: Dictionary = roster[pid]
		var known: bool = rows.has(pid)
		if known and rows[pid].left and rows[pid].name != str(e.get("name", "")):
			rows.erase(pid) # the id was handed to somebody else
		var r := row(pid)
		r.left = false
		r.name = str(e.get("name", "Player %d" % pid))
		r.color = e.get("color", Color.WHITE)
		r.team = int(e.get("team", 0)) if use_teams else 0
	for pid: int in rows:
		if not roster.has(pid):
			rows[pid].left = true


func sorted() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid: int in rows:
		out.append(rows[pid])
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.left != b.left: return b.left
		if a.score != b.score: return a.score > b.score
		if a.kos != b.kos: return a.kos > b.kos
		if a.deaths != b.deaths: return a.deaths < b.deaths
		return a.pid < b.pid)
	return out


## The top entry of the ranking that decides the match, or {} on a tie.
## {pid, team, score}
func leader(use_teams: bool) -> Dictionary:
	var best := {}
	var tied := false
	if use_teams:
		for t: int in [Defs.Team.RED, Defs.Team.BLUE]:
			var s: int = team.get(t, 0)
			if best.is_empty() or s > best.score:
				best = {pid = 0, team = t, score = s}
				tied = false
			elif s == best.score:
				tied = true
	else:
		for pid: int in rows:
			var r: Dictionary = rows[pid]
			if r.left:
				continue
			if best.is_empty() or r.score > best.score:
				best = {pid = pid, team = 0, score = r.score}
				tied = false
			elif r.score == best.score:
				tied = true
	return {} if tied else best


func best_score(use_teams: bool) -> int:
	var m := 0
	if use_teams:
		for t: int in team: m = maxi(m, team[t])
	else:
		for pid: int in rows:
			if not rows[pid].left: m = maxi(m, rows[pid].score)
	return m


## Small superlatives for the results screen: [{pid, name, title, detail_key, value}]
func awards() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_award(out, "best_throw", "Longest arm", 12.0)
	_award(out, "blocks", "Safest pair of hands", 4)
	_award(out, "deflects", "Return to sender", 1)
	_award(out, "headshots", "Hat collector", 2)
	_award(out, "snowmen", "Garden clearance", 5)
	_award(out, "assists", "Good company", 2)
	_award(out, "best_streak", "Dry gloves", 4)
	_award(out, "hill_time", "King of the cobbles", 10.0)
	var acc_pid := 0
	var acc := 0.0
	for pid: int in rows:
		var r: Dictionary = rows[pid]
		if r.thrown >= 12 and float(r.hits) / r.thrown > acc:
			acc = float(r.hits) / r.thrown
			acc_pid = pid
	if acc_pid and acc >= 0.3:
		out.append({pid = acc_pid, name = rows[acc_pid].name, title = "Steady hand", stat = "accuracy", value = acc})
	return out


func _award(out: Array[Dictionary], stat: String, title: String, minimum: float) -> void:
	var who := 0
	var best := 0.0
	for pid: int in rows:
		if float(rows[pid][stat]) > best:
			best = rows[pid][stat]
			who = pid
	if who and best >= minimum:
		out.append({pid = who, name = rows[who].name, title = title, stat = stat, value = best})
