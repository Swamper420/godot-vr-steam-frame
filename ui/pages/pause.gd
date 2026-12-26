extends UiPage
## Pause: a short list on the left, the score so far on the right.

var nav: VBoxContainer
var board: UiScoreboard
var note: Label
var end_b: Button
var restart_b: Button
var leave_b: Button


func build() -> void:
	var v := frame("Paused", false)
	nav = UiKit.vbox([], 4)
	_item("Resume", "play", func() -> void: menu.closed.emit())
	_item("Settings", "sliders", func() -> void: menu.open("settings"))
	_item("How to play", "book", func() -> void: menu.open("help"))
	restart_b = _item("Start over", "refresh", func() -> void: menu.confirm("Start over?", "The match begins again with the same rules.", "Start over", func() -> void:
		menu.closed.emit()
		Game.match_ctl.rematch()))
	end_b = _item("End match", "door", func() -> void: menu.confirm("End the match?", "Everyone goes back to the lobby." if Net.is_online() else "You go back to the main menu. This score is not kept.", "End match", func() -> void:
		menu.closed.emit()
		Game.ui.end_match()))
	leave_b = _item("Leave game", "door", func() -> void: menu.confirm("Leave this game?", "The others keep playing without you.", "Leave", func() -> void:
		menu.closed.emit()
		Game.ui.leave_game()))
	board = UiScoreboard.new()
	note = UiKit.label("", "Dim", true)
	body = UiKit.hbox([UiKit.ratio(UiKit.vbox([nav, UiKit.spring(), note]), 0.5), UiKit.ratio(UiKit.panel(UiKit.scroll(board)), 1.0)], 28)
	UiKit.fill(body, true, true)
	v.add_child(body)


func _item(text: String, icon: String, cb: Callable) -> Button:
	var b := UiKit.button(text, cb, "Nav", icon)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	nav.add_child(b)
	return b


func enter(_a: Dictionary) -> void:
	var on := Net.is_online()
	note.text = "The others are still playing. You can be hit while this is open." if on else "Everything has stopped until you come back."
	restart_b.visible = Net.is_host()
	end_b.visible = Net.is_host()
	leave_b.visible = on and not Net.is_host()
	sign_.label.text = "Menu" if on else "Paused"
	board.refresh()


func tick() -> void:
	if Net.is_online():
		board.refresh()


func first_focus() -> Control:
	return nav.get_child(0)


func hints() -> Array:
	return [["accept", "Select"], ["cancel", "Resume"]]
