extends UiPage
## Credits, read from every CREDITS.md in the project.

const FILES := [["The city", "res://assets/CREDITS.md"], ["The city", "res://world/CREDITS.md"], ["Sky and snow", "res://atmosphere/CREDITS.md"], ["Sound", "res://audio/CREDITS.md"],
	["Snowballs", "res://combat/CREDITS.md"], ["Snowmen", "res://snowmen/CREDITS.md"], ["People and hands", "res://player/CREDITS.md"], ["Powerups", "res://powerups/CREDITS.md"],
	["Matches", "res://match/CREDITS.md"], ["Network", "res://net/CREDITS.md"], ["Menus and HUD", "res://ui/CREDITS.md"]]

var list: VBoxContainer
var scroll: UiScroll


func build() -> void:
	var v := frame("Credits")
	list = UiKit.vbox([], 10)
	scroll = UiKit.scroll(list)
	scroll.focus_mode = FOCUS_ALL
	body = UiKit.panel(scroll)
	UiKit.fill(body, true, true)
	v.add_child(body)
	list.add_child(UiKit.label("Snowball Scuffle", "Big"))
	list.add_child(UiKit.label("Made with Godot Engine, Godot XR Tools and the Godot OpenXR Vendors plugin, all under the MIT licence.", "Body", true))
	var seen := ""
	var any := false
	for f in FILES:
		if not FileAccess.file_exists(f[1]):
			continue
		if f[0] != seen:
			list.add_child(UiKit.margin(UiKit.label(f[0], "Lamp"), 0, 18, 0, 0))
			seen = f[0]
		for line in parse(FileAccess.get_file_as_string(f[1])):
			list.add_child(UiKit.label(line[1], line[0], true))
		any = true
	if not any:
		list.add_child(UiKit.label("The full list of artists is in the CREDITS.md files next to the game.", "Dim", true))


## Small Markdown reader: headings, bullets, tables and paragraphs. Returns [[label kind, text], ...]
static func parse(md: String) -> Array:
	var out := []
	var link := RegEx.create_from_string("\\[([^\\]]+)\\]\\(([^)]+)\\)")
	var first := true
	for raw in md.split("\n"):
		var s := raw.strip_edges()
		if s == "" or s.begins_with("---") or s.begins_with("<!--"):
			continue
		if s.begins_with("|"):
			if s.replace("|", "").replace("-", "").replace(":", "").strip_edges() == "":
				if out.size() > 1 and out[-2][0] == "Cells": # header row of the table
					out.resize(out.size() - 2)
				continue
			var cells := PackedStringArray()
			for c in s.trim_prefix("|").trim_suffix("|").split("|"):
				if c.strip_edges() != "":
					cells.append(c.strip_edges())
			out.append(["Cells", cells[0] if cells.size() else ""])
			if cells.size() > 1:
				out.append(["Dim", ", ".join(cells.slice(1))])
		elif s.begins_with("#"):
			var lvl := s.length() - s.lstrip("#").length()
			s = s.lstrip("# ")
			if first and lvl == 1:
				first = false
				continue
			out.append(["Group", s])
		else:
			out.append(["Dim" if s.begins_with("- ") or s.begins_with("* ") else "Body", s.trim_prefix("- ").trim_prefix("* ")])
		first = false
	for o in out:
		o[1] = link.sub(o[1], "$1 ($2)", true).replace("**", "").replace("`", "").replace("https://", "")
		if o[0] == "Cells":
			o[0] = "Strong"
	return out


func first_focus() -> Control:
	return scroll


func handle(e: InputEvent) -> bool:
	if scroll.has_focus() and (e.is_action_pressed("ui_down", true) or e.is_action_pressed("ui_up", true)):
		scroll.glide((scroll._target if scroll._target >= 0 else float(scroll.scroll_vertical)) + (160.0 if e.is_action_pressed("ui_down", true) else -160.0))
		return true
	return false


func hints() -> Array:
	return [["cancel", "Back"]]
