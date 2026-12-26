class_name UiMenu
extends Control
## The whole menu as one Control tree in fixed design units. Hosted by a SubViewport that is
## shown full screen (flat) or on the VR panel. Owns the page stack, dialogs and the footer.

const PAGES := {
	"main": "res://ui/pages/title.gd", "play": "res://ui/pages/play.gd", "multiplayer": "res://ui/pages/multiplayer.gd",
	"couch": "res://ui/pages/couch.gd", "lobby": "res://ui/pages/lobby.gd", "settings": "res://ui/settings/settings_page.gd",
	"help": "res://ui/pages/help.gd", "credits": "res://ui/pages/credits.gd", "pause": "res://ui/pages/pause.gd",
	"results": "res://ui/pages/results.gd", "loading": "res://ui/pages/loading.gd",
}

signal closed
signal page_changed(name: String)
signal dirtied

static var inst: UiMenu

var vr := false
var device := "keys"            # "keys", "pad", "vr": decides glyphs and text entry
var pane: ColorRect
var host: Control
var overlays: Control
var footer: Control
var toast_label: PanelContainer
var pages := {}
var stack: Array = []           # [{name, args}]
var page: UiPage
var _overlay_stack: Array = []  # [{node, focus, cancel}]
var _tick := 0.0
var _peeking := false
var _tween: Tween
var _nav_dir := ""
var _nav_t := 0.0
var _axis := {}
var capture: Callable           # raw input consumer while a binding is captured


static func of(_n: Node) -> UiMenu:
	return inst if is_instance_valid(inst) else null


## Something on the menu changed: redraw the viewport for a moment.
static func touch(_n: Node = null) -> void:
	if is_instance_valid(inst):
		inst.dirtied.emit()


func _init() -> void:
	inst = self
	name = "Menu"
	theme = UiLook.theme()
	mouse_filter = MOUSE_FILTER_IGNORE


func _ready() -> void:
	pane = ColorRect.new()
	var m := ShaderMaterial.new()
	m.shader = preload("res://ui/look/pane.gdshader")
	m.set_shader_parameter("frost", UiLook.TEX_FROST)
	pane.material = m
	pane.mouse_filter = MOUSE_FILTER_IGNORE
	host = Control.new()
	overlays = Control.new()
	footer = UiFooter.new()
	for c: Control in [pane, host, footer, overlays]:
		c.set_anchors_preset(PRESET_FULL_RECT)
		add_child(c)
	host.mouse_filter = MOUSE_FILTER_IGNORE
	overlays.mouse_filter = MOUSE_FILTER_IGNORE
	toast_label = UiKit.panel(UiKit.label("", "Strong"), "Dialog")
	toast_label.visible = false
	toast_label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(toast_label)
	resized.connect(_fit_pane)
	get_viewport().gui_focus_changed.connect(func(_c: Control) -> void: touch())
	_fit_pane()


func _fit_pane() -> void:
	var m: ShaderMaterial = pane.material
	m.set_shader_parameter("size", size)
	m.set_shader_parameter("radius", 34.0 if vr else 0.0)
	var b := page.backdrop() if page else 2
	var a := 1.0 if UiLook.high_contrast else (0.94 if vr else 0.86)
	if b == 0:
		a = 0.0
	m.set_shader_parameter("side", 1.0 if b == 1 and not vr else 0.0)
	m.set_shader_parameter("top", Color(UiLook.NIGHT, 0.95 if b == 1 and not vr else a))
	m.set_shader_parameter("bottom", Color(UiLook.GLASS.lightened(0.04), 0.95 if b == 1 and not vr else a * 0.96))
	m.set_shader_parameter("frost_amount", 0.0 if UiLook.high_contrast or b == 0 else (0.62 if b == 1 else 0.34))


func restyle() -> void:
	theme = UiLook.theme()
	_fit_pane()
	footer.queue_redraw()
	touch()


# ---------------------------------------------------------------- pages

func open(p: String, args := {}, replace := false) -> void:
	if not PAGES.has(p):
		push_warning("no such page: " + p)
		p = "main"
	if replace:
		stack.clear()
	if stack.size() and stack[-1].name == p:
		stack[-1].args = args
	else:
		if stack.size() and page and is_ancestor_of(page):
			var f := get_viewport().gui_get_focus_owner()
			page.last_focus = f if f and page.is_ancestor_of(f) else null
		stack.append({name = p, args = args})
	_show(p, args, 1)


func _show(p: String, args: Dictionary, dir: int, restore := false) -> void:
	close_overlays()
	if page:
		page.leave()
		page.visible = false
		page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	if not pages.has(p):
		var n: UiPage = load(PAGES[p]).new()
		n.menu = self
		n.page_name = p
		n.name = p.capitalize().replace(" ", "")
		host.add_child(n)
		n.build()
		pages[p] = n
	page = pages[p]
	page.visible = true
	page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	page.enter(args)
	_fit_pane()
	footer.queue_redraw()
	page_changed.emit(p)
	var want: Control = page.last_focus if restore and is_instance_valid(page.last_focus) and page.last_focus.is_visible_in_tree() else page.first_focus()
	if want:
		want.grab_focus(device == "vr")
	if _tween:
		_tween.kill()
	page.modulate.a = 1.0
	page.position.x = 0.0
	if not UiLook.reduce_motion and is_visible_in_tree():
		page.modulate.a = 0.0
		page.position.x = 26.0 * dir
		_tween = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		_tween.tween_property(page, "modulate:a", 1.0, 0.16)
		_tween.tween_property(page, "position:x", 0.0, 0.2)
	touch()


func back() -> void:
	if _overlay_stack.size():
		_pop_overlay(true)
		return
	if page and page.on_back():
		return
	if stack.size() > 1:
		stack.pop_back()
		UiKit.sound("back")
		_show(stack[-1].name, stack[-1].args, -1, true)
	elif page and page.page_name == "pause":
		UiKit.sound("close")
		closed.emit()


func current() -> String:
	return stack[-1].name if stack.size() else ""


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_tick += delta
	if _tick > 0.5:
		_tick = 0.0
		if page:
			page.tick()
	if _tween and _tween.is_running():
		touch()
	_navigate(delta)


## Looks through the menu at the city for a while.
func peek() -> void:
	if _peeking:
		return
	_peeking = true
	for c in [pane, host, footer]:
		c.modulate.a = 0.0
	toast("Press anything to bring the menu back", 60.0)
	touch()


func _unpeek() -> void:
	_peeking = false
	for c in [pane, host, footer]:
		c.modulate.a = 1.0
	toast_label.visible = false
	touch()


func toast(text: String, secs := 3.0) -> void:
	(toast_label.get_child(0) as Label).text = text
	toast_label.visible = true
	toast_label.reset_size()
	toast_label.position = Vector2((size.x - toast_label.size.x) * 0.5, size.y - toast_label.size.y - 84.0)
	touch()
	var id := Time.get_ticks_usec()
	toast_label.set_meta("id", id)
	await get_tree().create_timer(secs, true, false, true).timeout
	if toast_label.get_meta("id") == id and not _peeking:
		toast_label.visible = false
		touch()


# ---------------------------------------------------------------- input (events arrive in design units)

func wants_keyboard() -> bool:
	return device != "keys"


func set_device(d: String) -> void:
	if d != device:
		device = d
		footer.queue_redraw()
		touch()


## Returns true when the event was consumed here instead of going to the viewport.
func intercept(e: InputEvent) -> bool:
	if e is InputEventKey or (e is InputEventMouseButton and not vr):
		set_device("keys")
	elif e is InputEventJoypadButton or (e is InputEventJoypadMotion and absf(e.axis_value) > 0.5):
		set_device("pad")
	if capture.is_valid():
		capture.call(e)
		return true
	if _peeking:
		if (e is InputEventKey or e is InputEventJoypadButton or e is InputEventMouseButton) and e.is_pressed():
			_unpeek()
		return true
	if e is InputEventJoypadMotion:
		_axis[e.axis] = e.axis_value
		return true
	if e is InputEventJoypadButton and e.button_index >= JOY_BUTTON_DPAD_UP and e.button_index <= JOY_BUTTON_DPAD_RIGHT:
		_axis["d%d" % (e.button_index - JOY_BUTTON_DPAD_UP)] = 1.0 if e.pressed else 0.0
		return true
	if e.is_action_pressed("ui_cancel"):
		var f := get_viewport().gui_get_focus_owner()
		if f is LineEdit and (f as LineEdit).is_editing() and e is InputEventKey:
			(f as LineEdit).unedit()
			if f.get_parent() is UiSlider:
				return false
			return true
		if e is InputEventJoypadButton and _overlay_stack.is_empty() and page and page.has_method("pad_cancel") and page.pad_cancel(e.device):
			return true
		back()
		return true
	if _overlay_stack.size():
		var n: Node = _overlay_stack[-1].node
		return n.has_method("handle") and n.handle(e)
	return page != null and page.handle(e)


## Stick and d-pad become repeating ui_* actions; right stick scrolls.
func _navigate(delta: float) -> void:
	var x: float = _axis.get(JOY_AXIS_LEFT_X, 0.0) + _axis.get("d3", 0.0) - _axis.get("d2", 0.0)
	var y: float = _axis.get(JOY_AXIS_LEFT_Y, 0.0) + _axis.get("d1", 0.0) - _axis.get("d0", 0.0)
	var dir := ""
	if maxf(absf(x), absf(y)) > 0.55:
		dir = ("ui_right" if x > 0 else "ui_left") if absf(x) > absf(y) else ("ui_down" if y > 0 else "ui_up")
	if dir != _nav_dir:
		_nav_dir = dir
		_nav_t = 0.38
		if dir != "":
			_send_action(dir)
	elif dir != "":
		_nav_t -= delta
		if _nav_t <= 0.0:
			_nav_t = 0.075
			_send_action(dir)
	var ry: float = _axis.get(JOY_AXIS_RIGHT_Y, 0.0)
	if absf(ry) > 0.2:
		scroll_by(ry * absf(ry) * 1500.0 * delta)


func _send_action(a: String) -> void:
	for p in [true, false]:
		var e := InputEventAction.new()
		e.action = a
		e.pressed = p
		get_viewport().push_input(e, true)
	touch()


func scroll_by(px: float, at := Vector2.INF) -> void:
	var c: Node = get_viewport().gui_get_hovered_control() if at != Vector2.INF else get_viewport().gui_get_focus_owner()
	while c and not c is ScrollContainer:
		c = c.get_parent()
	if c is UiScroll:
		c.nudge(px)
	elif c is ScrollContainer:
		c.scroll_vertical += roundi(px)
	touch()


# ---------------------------------------------------------------- overlays

func _push_overlay(node: Control, dim := true, on_cancel := Callable()) -> void:
	var under: Control = _overlay_stack[-1].root if _overlay_stack.size() else page
	if under:
		under.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	var root := Control.new()
	root.set_anchors_preset(PRESET_FULL_RECT)
	var catch := ColorRect.new()
	catch.color = Color(0.01, 0.03, 0.07, 0.62 if dim else 0.0)
	catch.set_anchors_preset(PRESET_FULL_RECT)
	catch.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_pop_overlay(true))
	root.add_child(catch)
	root.add_child(node)
	var f := get_viewport().gui_get_focus_owner()
	overlays.add_child(root)
	_overlay_stack.append({node = node, root = root, focus = f, cancel = on_cancel})
	UiKit.sound("open")
	touch()


func _pop_overlay(cancelled := false) -> void:
	if _overlay_stack.is_empty():
		return
	var o: Dictionary = _overlay_stack.pop_back()
	capture = Callable()
	o.root.queue_free()
	overlays.remove_child(o.root)
	var under: Control = _overlay_stack[-1].root if _overlay_stack.size() else page
	if under:
		under.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(o.focus) and o.focus.is_visible_in_tree():
		o.focus.grab_focus(device == "vr")
	if cancelled:
		UiKit.sound("back")
		if o.cancel.is_valid():
			o.cancel.call()
	touch()


func close_overlays() -> void:
	while _overlay_stack.size():
		_pop_overlay()


func has_overlay() -> bool:
	return _overlay_stack.size() > 0


## Drop-down list next to a control.
func pick_list(anchor: Control, options: Array, current_i: int, cb: Callable) -> void:
	var box := UiKit.vbox([], 4)
	var focus: Button
	for i in options.size():
		var b := UiKit.button(str(options[i]), func() -> void:
			_pop_overlay()
			cb.call(i), "Rail")
		b.toggle_mode = true
		b.set_pressed_no_signal(i == current_i)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 54
		box.add_child(b)
		if focus == null or i == current_i:
			focus = b
	var p := UiKit.panel(box)
	p.add_theme_stylebox_override("panel", UiLook.box(UiLook.GLASS, UiLook.ICE, 2, Vector4(10, 10, 10, 10), 6))
	_push_overlay(p, false)
	var r := anchor.get_global_rect()
	p.custom_minimum_size.x = maxf(r.size.x, 300.0)
	p.reset_size()
	p.position = Vector2(clampf(r.position.x, 12, size.x - p.size.x - 12), r.end.y + 8)
	if p.position.y + p.size.y > size.y - 12:
		p.position.y = maxf(12.0, r.position.y - p.size.y - 8 if r.position.y - p.size.y - 8 > 12 else size.y - p.size.y - 12)
	focus.grab_focus(device == "vr")


func _dialog(title: String, content: Control, buttons: Array, width := 760.0, on_cancel := Callable()) -> void:
	var v := UiKit.vbox([UiKit.label(title, "Title", true), content], 22)
	if buttons.size():
		var h := UiKit.hbox(buttons, 16, BoxContainer.ALIGNMENT_END)
		v.add_child(UiKit.gap(4))
		v.add_child(h)
	var c := CenterContainer.new()
	c.set_anchors_preset(PRESET_FULL_RECT)
	c.mouse_filter = MOUSE_FILTER_IGNORE
	var p := UiKit.panel(v, "Dialog")
	p.custom_minimum_size.x = width
	c.add_child(p)
	_push_overlay(c, true, on_cancel)
	if buttons.size():
		buttons[-1].grab_focus(device == "vr")


func confirm(title: String, text: String, yes: String, cb: Callable) -> void:
	_dialog(title, UiKit.label(text, "Body", true), [
		UiKit.button(yes, func() -> void:
			_pop_overlay()
			cb.call()),
		UiKit.button("Cancel", func() -> void: _pop_overlay())])


func error(title: String, text: String, retry := Callable()) -> void:
	UiKit.sound("error")
	var b := [UiKit.button("Close", func() -> void: _pop_overlay())]
	if retry.is_valid():
		b.append(UiKit.button("Try again", func() -> void:
			_pop_overlay()
			retry.call()))
	_dialog(title, UiKit.hbox([UiKit.glyph("warning", 56, UiLook.EMBER), UiKit.label(text, "Body", true)], 22), b)


func busy(title: String, text: String, cancel_cb: Callable) -> void:
	_dialog(title, UiKit.label(text, "Body", true), [UiKit.button("Cancel", func() -> void:
		_pop_overlay()
		cancel_cb.call())], 700, cancel_cb)


func pick_color(title: String, col: Color, cb: Callable) -> void:
	var d := UiColorDialog.new()
	d.setup(col, cb)
	_dialog(title, d, [UiKit.button("Done", func() -> void: _pop_overlay())], 820)


func ask_text(title: String, text: String, max_len: int, cb: Callable, opts := {}) -> void:
	var k := UiKeyboard.new()
	k.setup(title, text, max_len, opts.get("numeric", false), cb if opts.get("live", false) else Callable())
	k.done.connect(func(s: String) -> void:
		_pop_overlay()
		cb.call(s))
	_push_overlay(k, not opts.get("live", false), func() -> void:
		if opts.get("live", false):
			cb.call(k.text))
	k.place(size)
	k.grab_focus(true)


## Waits for one press. Keyboard and mouse for ctl/key_*, controller buttons for ctl/vr_*.
func capture_binding(title: String, old: String, cb: Callable) -> void:
	var kind := old.get_slice(":", 0)
	var for_vr := not kind in ["key", "mouse", "pad"]
	var text := "Press a button on either controller." if for_vr else "Press a key or mouse button."
	if for_vr and not vr:
		text = "Press a button on a VR controller, or choose one here."
	var note := UiKit.label("Escape cancels." if not vr else "Point at Cancel and wait to keep the old button.", "Dim", true)
	var content := UiKit.vbox([UiKit.label(text, "Body", true), UiKit.label("Now: " + UiFormat.binding(old), "Strong"), note], 14)
	var finish := func(b: String) -> void:
		_pop_overlay()
		cb.call(b)
	if for_vr and not vr:
		var g := HFlowContainer.new()
		for h in ["move", "turn"]:
			for b in ["ax_button", "by_button", "menu_button", "primary_click", "trigger_click", "grip_click"]:
				g.add_child(UiKit.button(UiFormat.binding(b + ":" + h).replace(", ", "\n"), finish.bind(b + ":" + h)))
		content.add_child(g)
		_dialog(title, content, [UiKit.button("Cancel", func() -> void: _pop_overlay())], 1060)
		return
	_dialog(title, content, [], 760)
	capture = func(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and not e.echo:
			if e.keycode == KEY_ESCAPE:
				_pop_overlay(true)
			elif not for_vr:
				finish.call("key:" + OS.get_keycode_string(e.physical_keycode if e.physical_keycode else e.keycode))
		elif e is InputEventMouseButton and e.pressed and not for_vr:
			finish.call("mouse:%d" % e.button_index)
		elif e is InputEventJoypadButton and e.pressed:
			if kind == "pad":
				finish.call("pad:%d" % e.button_index)
			elif e.button_index == JOY_BUTTON_B:
				_pop_overlay(true)
	set_meta("capture_vr", finish if for_vr else Callable())


## VR host reports raw button presses while a VR binding is being captured.
func vr_captured(hand: int, button: String) -> void:
	var f: Callable = get_meta("capture_vr", Callable())
	if capture.is_valid() and f.is_valid():
		var role := "move" if (hand == 0) == (int(Settings.value("ctl/move_hand")) == 0) else "turn"
		f.call(button + ":" + role)
