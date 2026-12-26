class_name UiFooter
extends Control
## Button hints for the current device, drawn as one item.

const KEYS := {accept = "Enter", cancel = "Esc", reset = "Delete", search = "/", section = "Page down", step = "<>", ready = "R"}
const PAD := {accept = "A", cancel = "B", reset = "Y", search = "X", section = "RB", step = "<>", ready = "Y"}
const VR := {accept = "Trigger", section = "", reset = "", search = "", step = "", cancel = "B / Y"}


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE


func _draw() -> void:
	var m := UiMenu.of(self)
	if m == null or m.page == null:
		return
	var map: Dictionary = {"keys": KEYS, "pad": PAD, "vr": VR}[m.device]
	var f := UiLook.font(650)
	var g := UiLook.font(450)
	var fs := mini(UiLook.fs(24), 32)
	var x := 58.0
	var y := size.y - 40.0
	for h in m.page.hints():
		var cap: String = map.get(h[0], "")
		if cap == "":
			continue
		var w := (f.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if cap != "<>" else fs * 1.5) + 22.0
		var lw := g.get_string_size(h[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if x + w + lw + 10 > size.x - 40:
			break
		var r := Rect2(x, y - fs * 0.72, w, fs * 1.44)
		draw_style_box(UiLook.box(Color(UiLook.NIGHT, 0.7), UiLook.MIST, 2, Vector4.ZERO, 6), r)
		var by := y + (f.get_ascent(fs) - f.get_descent(fs)) * 0.5
		if cap == "<>":
			for i in 2:
				UiLook.draw_icon(self, "left" if i == 0 else "right", Rect2(x + 9 + i * fs * 0.8, y - fs * 0.5, fs, fs), UiLook.SNOW)
		else:
			draw_string(f, Vector2(x, by), cap, HORIZONTAL_ALIGNMENT_CENTER, w, fs, UiLook.SNOW)
		draw_string(g, Vector2(r.end.x + 10, by), h[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiLook.MIST)
		x = r.end.x + 10 + lw + 30.0
