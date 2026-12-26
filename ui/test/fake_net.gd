extends Node
## Fake match, roster and games for screenshots of pages that need company. Enabled by --ui-fake.
const N := ["Terry", "Maximiliane", "Ötzi", "Wren", "Bot Klaus", "Finch"]

class FakeMatch extends Node:
	var cfg := {mode = 2, teams = true, seed = 48213, difficulty = 1}
	func scores() -> Array:
		var out := []
		for i in 6:
			out.append({pid = i + 1, name = N[i], color = Color.from_hsv(i * 0.17, 0.7, 0.9), team = 1 + i % 2, score = 1240 - i * 173, kos = 18 - i * 3, deaths = i, blocks = 9 - i,
				thrown = 84, hits = 41 - i * 5, best_throw = 38.4 - i * 4.0, left = i == 5})
		return out
	func team_scores() -> Dictionary: return {1: 25, 2: 19}
	func results() -> Dictionary:
		return {reason = "score", winner_team = 1, winner_pid = 0, draw = false, mode = 2, wave = 0, duration = 412.0, scores = scores(), team_scores = team_scores(), awards = [
			{pid = 1, name = "Terry", title = "Longest arm", stat = "best_throw", value = 38.4}, {pid = 2, name = "Maximiliane", title = "Safest pair of hands", stat = "blocks", value = 9},
			{pid = 3, name = "Ötzi", title = "Hat collector", stat = "headshots", value = 6}, {pid = 4, name = "Wren", title = "Steady hand", stat = "accuracy", value = 0.49}]}
	func wave() -> int: return 3
	func time_left() -> float: return 251.0
	func lives(_p: int) -> int: return 2
	func phase() -> String: return "playing"
	func remaining() -> int: return 7
	func rematch() -> void: pass
	func abort_to_menu() -> void: Game.set_state(Game.State.MENU)

func _ready() -> void:
	if not Game.match_ctl.has_method("scores"):
		var m := FakeMatch.new()
		add_child(m)
		Game.match_ctl = m
	if Game.arg("ui") == "hud":
		await get_tree().process_frame
		add_child(load("res://ui/test/fake_players.gd").new())
	if Game.arg("ui") in ["lobby", "results", "pause"]:
		for i in range(1, 6):
			Net.roster[i + 1] = {pid = i + 1, peer = 1 if i == 4 else i + 1, slot = 0, name = N[i], color = Color.from_hsv(i * 0.17, 0.7, 0.9), hat = i % 5, team = 1 + i % 2, kind = [0, 0, 1, 2, 3, 0][i], ready = i % 2 == 0, ping = 8 + i * 7}
		Net.roster_changed.emit()
	if Game.arg("ui") == "multiplayer":
		await get_tree().create_timer(0.6).timeout
		Net.games_found.emit([
			{address = "192.168.1.20", port = 24565, name = "Terry's game", host = "Terry", mode = 0, mode_name = "Survival", players = 3, max_players = 8, compatible = true, in_match = false, joinable = true, ping = 4.0, id = "a"},
			{address = "192.168.1.31", port = 24565, name = "Living room", host = "Wren", mode = 2, mode_name = "Team Battle", players = 5, max_players = 8, compatible = true, in_match = true, joinable = true, ping = 11.0, id = "b"},
			{address = "192.168.1.44", port = 24565, name = "Old tower", host = "Finch", mode = 3, mode_name = "King of the Hill", players = 8, max_players = 8, compatible = true, in_match = false, joinable = false, ping = 23.0, id = "c"}])
