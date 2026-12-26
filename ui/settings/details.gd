class_name UiSettingDetails
extends ScrollContainer
## Right-hand pane: what the focused option does, its default, warnings and a live demo.

var page: UiSettingsPage
var entry := {}
var title: Label
var tip: Label
var facts: Label
var warn: Label
var host: VBoxContainer
var preview: Control


func _init() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	focus_mode = FOCUS_NONE
	title = UiKit.label("", "Head", true)
	tip = UiKit.label("", "Body", true)
	facts = UiKit.label("", "Small", true)
	warn = UiKit.label("", "Error", true)
	host = UiKit.vbox([], 0)
	var v := UiKit.vbox([title, tip, warn, host, facts], 14)
	UiKit.fill(v)
	add_child(v)


func show_section(s: String) -> void:
	entry = {}
	title.text = s
	tip.text = {"Graphics": "Changes show at once in the city behind this page. Use Preview to look at it without the menu.",
		"Performance": "Keep the headset at its full frame rate. Lower the render scale first if it stutters.",
		"VR Comfort": "If you feel queasy, try teleport movement, snap turning and a stronger vignette.",
		"Throwing & Shield": "Match the throw to your arm and the shield to your sleeve.",
		"Controls": "Select a binding, then press the new button.",
		"Audio": "Volumes and how sound behaves.",
		"Interface": "What you see during a match, and how the menu floats in VR.",
		"Match Rules": "Mode, snowmen, items and the city itself.",
		"Multiplayer": "Your name and look, and how this device talks to others.",
		"Accessibility": "Colours, text, captions and one-handed play.",
		"Advanced": "Tools for finding problems."}.get(s, "")
	facts.text = "A small amber dot marks anything you have changed."
	warn.visible = false
	_set_preview(null)


func show_entry(e: Dictionary) -> void:
	if entry.get("key", "") == e.key:
		return
	entry = e
	title.text = e.label
	tip.text = e.tip if e.tip != "" else ("Select it, then press the new button." if e.type == "binding" else "Choose any colour you like.")
	_set_preview(UiPreviews.make(e.key))
	_facts()
	scroll_vertical = 0


func refresh(key: String) -> void:
	if entry.is_empty():
		return
	_facts()
	if preview and preview.has_method("on_setting"):
		preview.on_setting(key)
		preview.queue_redraw()


func _facts() -> void:
	var f := PackedStringArray()
	f.append("Original value: " + UiFormat.value(entry, entry.default))
	if entry.type in ["range", "int"]:
		f.append("From %s to %s" % [UiFormat.number(entry, entry.min), UiFormat.number(entry, entry.max)])
	if entry.has("restart"):
		f.append("Takes effect after a restart." if entry.restart is bool else str(entry.restart))
	facts.text = "\n".join(f)
	var w := PackedStringArray()
	if UiSettingsPage.is_locked(entry):
		w.append("Set by the host of this game.")
	if not UiSettingsPage.needs_met(entry):
		var n: Dictionary = Settings.by_key[entry.needs.trim_prefix("!")]
		w.append("No effect while “%s” is %s." % [n.label, UiFormat.value(n, Settings.value(n.key)).to_lower()])
	if entry.type == "binding":
		var c := UiSettingsPage.conflicts(entry.key)
		if c.size():
			w.append("Also used by: %s." % ", ".join(PackedStringArray(c)))
	warn.text = "\n".join(w)
	warn.visible = w.size() > 0


func _set_preview(p: Control) -> void:
	UiKit.clear(host)
	preview = p
	if p:
		host.add_child(p)
