class_name UiRowLabel
extends Control
## Wrapping option name that can highlight search matches.

var text_value := ""
var sub := ""                 # second line: where a search result lives
var needle: PackedStringArray = []
var _p := TextParagraph.new()
var _w := -1.0


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_horizontal = SIZE_EXPAND_FILL
	size_flags_vertical = SIZE_SHRINK_CENTER


func setup(t: String, s := "", words: PackedStringArray = []) -> void:
	text_value = t
	sub = s
	needle = words
	accessibility_name = t
	_shape()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or (what == NOTIFICATION_RESIZED and absf(size.x - _w) > 0.5):
		_shape()


func _shape() -> void:
	_w = size.x
	_p.clear()
	_p.width = maxf(size.x, 60.0)
	_p.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	_p.add_string(text_value, UiLook.font(550), UiLook.fs(27))
	update_minimum_size()
	queue_redraw()


func _get_minimum_size() -> Vector2:
	return Vector2(120, _p.get_size().y + (UiLook.fs(24) * 1.3 if sub != "" else 0.0))


func _draw() -> void:
	var y := maxf(0.0, (size.y - _get_minimum_size().y) * 0.5)
	if sub != "":
		var f := UiLook.font(450)
		draw_string(f, Vector2(0, y + f.get_ascent(UiLook.fs(24)) - 2.0), sub, HORIZONTAL_ALIGNMENT_LEFT, size.x, UiLook.fs(24), UiLook.ICE)
		y += UiLook.fs(24) * 1.3
	var ts := TextServerManager.get_primary_interface()
	var low := text_value.to_lower()
	for w in needle:
		var at := low.find(w)
		while w != "" and at >= 0:
			var ly := y
			for i in _p.get_line_count():
				for seg in ts.shaped_text_get_selection(_p.get_line_rid(i), at, at + w.length()):
					draw_rect(Rect2(seg.x - 2, ly + 1, seg.y - seg.x + 4, _p.get_line_size(i).y - 2), Color(UiLook.LAMP, 0.42))
				ly += _p.get_line_size(i).y
			at = low.find(w, at + w.length())
	_p.draw(get_canvas_item(), Vector2(0, y), UiLook.SNOW)
