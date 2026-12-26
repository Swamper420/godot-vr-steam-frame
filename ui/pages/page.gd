class_name UiPage
extends Control
## Base page: header (back, sign, tools), body. Subclasses fill `body` in build().

var menu: UiMenu
var page_name := ""
var body: Control
var header: HBoxContainer
var tools: HBoxContainer
var sign_: UiSign
var back_button: Button
var last_focus: Control


func _init() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_PASS


func build() -> void:
	pass


func enter(_args: Dictionary) -> void:
	pass


func leave() -> void:
	pass


## Where keyboard/gamepad focus lands.
func first_focus() -> Control:
	return find_next_valid_focus()


## [[action, text], ...] for the footer. Actions: accept cancel reset search section scroll
func hints() -> Array:
	return [["accept", "Select"], ["cancel", "Back"]]


func handle(_e: InputEvent) -> bool:
	return false


## Return true to swallow "back".
func on_back() -> bool:
	return false


## 0 clear, 1 title gradient, 2 full pane
func backdrop() -> int:
	return 2


func frame(title: String, with_back := true) -> VBoxContainer:
	sign_ = UiSign.make(title)
	tools = UiKit.hbox([], 12)
	tools.size_flags_vertical = SIZE_SHRINK_CENTER
	header = UiKit.hbox([], 18)
	header.custom_minimum_size.y = 84
	if with_back:
		back_button = UiKit.icon_button("back", "Back", func() -> void: menu.back(), 64)
		back_button.set_meta("back", true)
		header.add_child(back_button)
	header.add_child(sign_)
	header.add_child(UiKit.fill(UiKit.gap()))
	header.add_child(tools)
	var v := UiKit.vbox([header], 18)
	UiKit.fill(v, true, true)
	var m := UiKit.margin(v, 52, 34, 52, 74)
	m.set_anchors_preset(PRESET_FULL_RECT)
	add_child(m)
	return v


## Live redraw of page data (roster, games) twice a second while open.
func tick() -> void:
	pass
