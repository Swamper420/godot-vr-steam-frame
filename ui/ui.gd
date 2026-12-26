extends Node
## UI module (Game.ui): menus on a flat screen and on a VR panel, HUD, wrist watch, captions.
##
## Contract: open_menu(page), close(), is_open(), team_color(team).
## Extras used by the pages: start_match(cfg), host_game(), join_game(addr, port), leave_game(), end_match(), error(title, text).
## Dev args: --ui=<page>  --ui-section=<settings section>  --ui-search=<text>  --ui-tab=<n>

const DESIGN := Vector2(1600, 900)

var menu: UiMenu
var vp: SubViewport
var vr: UiVr
var flat: CanvasLayer
var flat_rect: TextureRect
var hud: Node
var _open := false
var _awake := 0.0
var _idle := 0.0
var _joining := false
var _join_to := ["", 0]
var _paused_tree := false
var _results_at := -1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 50
	UiLook.configure(Settings.value("access/text_scale"), Settings.value("access/high_contrast_ui"), Settings.value("access/reduce_motion"))
	vp = SubViewport.new()
	vp.name = "MenuViewport"
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.gui_embed_subwindows = true
	vp.handle_input_locally = false
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(vp)
	menu = UiMenu.new()
	menu.vr = Game.xr_active
	menu.device = "vr" if Game.xr_active else "keys"
	vp.add_child(menu)
	menu.dirtied.connect(func() -> void: _awake = maxf(_awake, 0.35))
	menu.closed.connect(close)
	flat = CanvasLayer.new()
	flat.name = "FlatMenu"
	flat.layer = 60
	flat.visible = false
	add_child(flat)
	flat_rect = TextureRect.new()
	flat_rect.texture = vp.get_texture()
	flat_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flat_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	flat_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	flat_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	var pm := CanvasItemMaterial.new()
	pm.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	flat_rect.material = pm
	flat.add_child(flat_rect)
	if Game.xr_active:
		vr = UiVr.new()
		vr.name = "VrMenu"
		add_child(vr)
		vr.setup(menu, vp)
	get_tree().root.size_changed.connect(_fit)
	_fit()
	hud = load("res://ui/hud/hud.gd").new()
	hud.name = "Hud"
	add_child(hud)
	Settings.changed.connect(_on_setting)
	Game.state_changed.connect(_on_state)
	Events.toast.connect(func(t: String) -> void:
		if _open: menu.toast(t))
	Net.connected.connect(_on_connected)
	Net.disconnected.connect(_on_disconnected)
	if Game.has_arg("ui-fake"):
		add_child(load("res://ui/test/fake_city.gd").new())
		add_child(load("res://ui/test/fake_net.gd").new())


# ---------------------------------------------------------------- contract

func open_menu(page := "main", args := {}) -> void:
	if page == "main" and Game.state == Game.State.PLAYING:
		page = "pause"
	menu.open(page, args, not _open)
	_show(true)


func close() -> void:
	if not _open:
		return
	menu.close_overlays()
	_show(false)


func is_open() -> bool:
	return _open


## Everyone's source for team colours; follows access/colorblind.
func team_color(team: int) -> Color:
	return UiLook.TEAM_SETS[int(Settings.value("access/colorblind"))][clampi(team, 0, 3)]


func error(title: String, text: String, retry := Callable()) -> void:
	if not _open:
		open_menu()
	menu.error(title, text, retry)


# ---------------------------------------------------------------- hosting surfaces

func _fit() -> void:
	if Game.xr_active:
		vp.size = Vector2i(Vector2(UiVr.PX) * UiVr.DENSITY)
		vp.size_2d_override = UiVr.PX
	else:
		var w := Vector2(get_tree().root.size)
		var s := maxf(0.2, minf(w.x / DESIGN.x, w.y / DESIGN.y))
		vp.size = Vector2i(w.max(Vector2(64, 64)))
		vp.size_2d_override = Vector2i((w / s).round())
	menu.size = Vector2(vp.size_2d_override)
	_awake = 0.5


func _show(on: bool) -> void:
	_open = on
	Game.menu_open = on and Game.state == Game.State.PLAYING
	# couch players next to someone in VR see the same menu on the monitor
	flat.visible = on and not (Game.xr_active and get_tree().root.use_xr)
	if vr:
		if on: vr.show_panel()
		else: vr.hide_panel()
	_update_pause()
	if on:
		_awake = 0.5
		if not Game.xr_active:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		UiKit.sound("open")
	else:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


## Alone, pausing stops the world. With others it only opens the menu.
func _update_pause() -> void:
	var want: bool = _open and Game.state == Game.State.PLAYING and not Net.is_online()
	if want != _paused_tree:
		_paused_tree = want
		get_tree().paused = want


func _process(delta: float) -> void:
	if _results_at >= 0.0:
		_results_at -= delta
		if _results_at < 0.0 and Game.state == Game.State.RESULTS:
			open_menu("results")
	if not _open:
		return
	# redraw only when something moved, plus a slow heartbeat for carets and live numbers
	_awake -= delta
	_idle += delta
	if _awake > 0.0 or _idle > 0.25:
		_idle = 0.0
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _to_menu(e: InputEvent) -> InputEvent:
	if not e is InputEventMouse:
		return e
	var d := Vector2(vp.size_2d_override)
	var r := flat_rect.size
	var s := minf(r.x / d.x, r.y / d.y)
	var o := (r - d * s) * 0.5
	var c: InputEventMouse = e.duplicate()
	c.position = (e.position - o) / s
	c.global_position = c.position
	if c is InputEventMouseMotion:
		c.relative = e.relative / s
	return c


func _input(e: InputEvent) -> void:
	if _open:
		if e is InputEventMouse and not flat.visible:
			return
		var had := vp.gui_get_hovered_control()
		var m := _to_menu(e)
		if not menu.intercept(m):
			vp.push_input(m, true)
		if not e is InputEventMouseMotion or e.button_mask or vp.gui_get_hovered_control() != had:
			_awake = maxf(_awake, 0.35)
		if menu.page and not menu.page.has_method("wants_world_input"):
			get_viewport().set_input_as_handled()
		return
	if Game.state == Game.State.PLAYING:
		if (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE) or (e is InputEventJoypadButton and e.pressed and e.button_index == JOY_BUTTON_START):
			menu.set_device("pad" if e is InputEventJoypadButton else "keys")
			open_menu("pause")
			get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_awake = 0.5


func _physics_process(_d: float) -> void:
	if Game.xr_active:
		_poll_menu_button()


var _menu_was := true
var _alt_menu_was := true
func _poll_menu_button() -> void:
	var bind := str(Settings.value("ctl/vr_menu"))
	var p := bind.split(":")
	var side := UiFormat.hand_name(p[1]) if p.size() > 1 else ""
	var on := false
	for i in 2:
		if side == "" or side.begins_with(["left", "right"][i]):
			var t := UiVr.tracker(i)
			var v: Variant = t.get_input(p[0]) if t else null
			on = on or (v is bool and v)
	# Controllers whose system/menu buttons are intercepted by the runtime (e.g. PSVR2 Sense, Index)
	# can also open the pause menu with the unused movement-hand Y/Triangle (by_button) or select_button.
	var alt := false
	if bind == "menu_button:any":
		for i in 2:
			var t := UiVr.tracker(i)
			var v: Variant = t.get_input("select_button") if t else null
			on = on or (v is bool and v)
		if not _open and Game.state == Game.State.PLAYING and int(Settings.value("access/one_handed")) == 0:
			var move_hand := int(Settings.value("ctl/move_hand"))
			var crouch := str(Settings.value("ctl/vr_crouch"))
			var crouch_uses_move_by := crouch == "by_button:move" or crouch == "by_button:any" or (crouch == "by_button:left" and move_hand == 0) or (crouch == "by_button:right" and move_hand == 1)
			if not crouch_uses_move_by:
				var tm := UiVr.tracker(move_hand)
				var bv: Variant = tm.get_input("by_button") if tm else null
				alt = bv is bool and bv
	if not menu.capture.is_valid():
		if on and not _menu_was:
			if _open and Game.state == Game.State.PLAYING:
				UiKit.sound("close")
				close()
			elif _open and vr:
				vr.recenter(false)
			elif Game.state == Game.State.PLAYING:
				menu.set_device("vr")
				open_menu("pause")
		elif alt and not _alt_menu_was and not _open and Game.state == Game.State.PLAYING:
			menu.set_device("vr")
			open_menu("pause")
	_menu_was = on
	_alt_menu_was = alt


# ---------------------------------------------------------------- flow

func _on_state(s: int, _prev: int) -> void:
	_results_at = -1.0
	match s:
		Game.State.MENU:
			if Net.is_online():
				Game.set_state.call_deferred(Game.State.LOBBY)
				return
			open_menu("main") if not _open else menu.open("main", {}, true)
			_show(true)
			_dev_args()
		Game.State.LOBBY:
			menu.open("lobby", {}, true)
			_show(true)
		Game.State.LOADING:
			menu.open("loading", {}, true)
			_show(true)
		Game.State.PLAYING:
			menu.close_overlays()
			_show(false)
			_dev_args()
		Game.State.RESULTS:
			_show(false)
			_results_at = 0.05 if Game.has_arg("ui") else 2.4


var _dev_done := false
func _dev_args() -> void:
	if _dev_done or not Game.has_arg("ui") or (Game.has_arg("autostart") and Game.state != Game.State.PLAYING):
		return
	_dev_done = true
	var p := Game.arg("ui")
	if p == "hud":
		return
	var a := {}
	if Game.has_arg("ui-section"): a.section = Game.arg("ui-section")
	if Game.has_arg("ui-tab"): a.tab = int(Game.arg("ui-tab"))
	open_menu(p, a)
	if Game.has_arg("ui-focus"):
		await get_tree().process_frame
		var r: Control = menu.page.find_child("Row_" + Game.arg("ui-focus").replace("/", "_"), true, false)
		if r:
			r.widget.grab_focus()
			match Game.arg("ui-do"):
				"accept": r.widget.accept()
				"error": menu.error("Could not join", "Nobody answered at 192.168.1.20. Check that the host has a game open and that both devices are on the same network.", func() -> void: pass)
				"reset": menu.page._reset_menu()
				"confirm": menu.confirm("Reset everything?", "12 changed options go back to the original value. Your name and key bindings are included.", "Reset everything", func() -> void: pass)
				"keyboard": menu.ask_text("Player name", "Terry", 16, func(_s: String) -> void: pass)
	if Game.has_arg("ui-search") and p == "settings":
		await get_tree().process_frame
		menu.page.search.text = Game.arg("ui-search")
		menu.page.set_query(Game.arg("ui-search"))


func start_match(cfg: Dictionary) -> void:
	if not Game.match_ctl.has_method("host_start"):
		menu.error("Cannot start a match", "The match module is missing from this build.")
		return
	Game.match_ctl.host_start(cfg)


func end_match() -> void:
	if Game.match_ctl.has_method("abort_to_menu"):
		Game.match_ctl.abort_to_menu()
	else:
		Game.set_state(Game.State.MENU)


func leave_game() -> void:
	if Net.has_method("leave"):
		if Game.state in [Game.State.PLAYING, Game.State.RESULTS, Game.State.LOADING] and Game.match_ctl.has_method("abort_to_menu"):
			Game.match_ctl.abort_to_menu()
		Net.leave()
	Game.set_state(Game.State.MENU)
	if menu.current() != "main":
		menu.open("main", {}, true)


func host_game() -> void:
	if not Net.has_method("host"):
		menu.error("Cannot host", "The network module is missing from this build.")
		return
	var err: int = Net.host()
	if err != OK:
		menu.error("Could not host a game", "Port %d is probably in use by another program. Choose a different port under Network options, then try again." % int(Settings.value("net/port")), host_game)
		return
	Game.set_state(Game.State.LOBBY)


func join_game(address: String, port := 0) -> void:
	if not Net.has_method("join"):
		return
	_joining = true
	_join_to = [address, port]
	menu.busy("Joining", "Knocking on the door at %s." % address, func() -> void:
		_joining = false
		Net.leave())
	var err: int = Net.join(address, port)
	if err != OK:
		_joining = false
		menu.close_overlays()
		menu.error("Could not join", "“%s” does not look like an address. It should look like 192.168.1.20." % address)


func _on_connected() -> void:
	if _joining:
		_joining = false
		menu.close_overlays()
		var a: String = _join_to[0]
		if int(_join_to[1]) > 0 and int(_join_to[1]) != int(Settings.value("net/port")) and not ":" in a:
			a += ":%d" % int(_join_to[1])
		Settings.put("net/last_address", a)
	if Game.state == Game.State.MENU:
		Game.set_state(Game.State.LOBBY)


func _on_disconnected(reason: String) -> void:
	var was := _joining
	_joining = false
	_after_disconnect.call_deferred(was, reason)


func _after_disconnect(was_joining: bool, reason: String) -> void:
	if Game.state != Game.State.MENU:
		Game.set_state(Game.State.MENU)
	if not _open:
		open_menu()
	menu.close_overlays()
	if was_joining:
		var to := _join_to.duplicate()
		menu.error("Could not join", reason if reason != "" else "Nobody answered at that address.", func() -> void: join_game(to[0], to[1]))
	else:
		menu.error("Disconnected", reason if reason != "" else "The connection to the host was lost.")


func _on_setting(key: String, _v: Variant) -> void:
	if key in ["access/text_scale", "access/high_contrast_ui", "access/reduce_motion"]:
		UiLook.configure(Settings.value("access/text_scale"), Settings.value("access/high_contrast_ui"), Settings.value("access/reduce_motion"))
		menu.restyle()
	_awake = maxf(_awake, 0.4)
