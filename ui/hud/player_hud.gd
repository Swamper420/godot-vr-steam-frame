class_name UiPlayerHud
extends Control
## Flat-screen HUD for one player, inside that player's part of the window. Each part is its own
## canvas item and repaints only when its own values change.

var player: Node
var msgs: UiMessages
var state := {}
var k := 1.0                    # units -> px
var vitals: Control
var power: Control
var top: Control
var score: Control
var cross: Control
var map: Control
var map_rect: ColorRect
var board_top: Control
var board_low: Control
var board: PanelContainer
var table: UiScoreboard
var visor: UiVisor
var _sigs := {}
var _charge := 0.0
var _mark_t := 0.0
var _mark_big := false
var _map_t := 0.0
var _low_t := 0.0


func setup(p: Node, m: UiMessages) -> void:
	player = p
	msgs = m
	name = "UiHud"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	visor = UiVisor.new(p)
	visor.attach_2d(self)
	cross = _part(_draw_cross)
	vitals = _part(_draw_vitals)
	power = _part(_draw_power)
	top = _part(_draw_top)
	score = _part(_draw_score)
	map_rect = ColorRect.new()
	map_rect.mouse_filter = MOUSE_FILTER_IGNORE
	var mm := ShaderMaterial.new()
	mm.shader = preload("res://ui/hud/minimap.gdshader")
	map_rect.material = mm
	map_rect.visible = false
	add_child(map_rect)
	map = _part(_draw_map)
	board_top = _part(func() -> void: msgs.draw_top(board_top, Rect2(Vector2.ZERO, board_top.size), k))
	board_low = _part(func() -> void: msgs.draw_bottom(board_low, Rect2(Vector2.ZERO, board_low.size), k, player.head_position(), player.look_dir()))
	msgs.changed.connect(_on_msgs)
	resized.connect(_fit)
	_fit.call_deferred()
	Events.snowman_hit.connect(func(i: Dictionary) -> void: _hit_mark(i.get("source", 0), i.get("zone", "") == "head" or i.get("health", 1.0) <= 0.0))
	Events.player_damaged.connect(func(i: Dictionary) -> void:
		if i.get("pid", 0) != player.pid: _hit_mark(i.get("source", 0), i.get("headshot", false)))


func _part(cb: Callable) -> Control:
	var c := Control.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.draw.connect(cb)
	add_child(c)
	return c


func _on_msgs() -> void:
	board_top.queue_redraw()
	board_low.queue_redraw()


func _hit_mark(source: int, big: bool) -> void:
	if source == player.pid:
		_mark_t = 0.22
		_mark_big = big
		cross.queue_redraw()


## Sizes follow the view, so a quarter of the screen gets a complete but smaller HUD.
func _fit() -> void:
	if size.x < 10 and get_parent() is Control:
		size = (get_parent() as Control).size
	var s := size
	if s.x < 10:
		return
	k = minf(s.x / 1300.0, s.y / 800.0)
	k = clampf(k if k > 1.0 else pow(k, 0.65), 0.5, 2.4) * float(Settings.value("hud/scale"))
	var m := 26.0 * k
	var v := k * 0.86
	_rect(vitals, m, s.y - 150 * v - m, 440 * v, 150 * v)
	_rect(power, s.x - 340 * k - m, s.y - 210 * k - m, 340 * k, 210 * k)
	_rect(top, (s.x - 460 * k) * 0.5, m * 0.6, 460 * k, 120 * k)
	_rect(score, m, m, 300 * k, 90 * k)
	_rect(map, s.x - 190 * k - m, m, 190 * k, 190 * k)
	_rect(map_rect, s.x - 190 * k - m, m, 190 * k, 190 * k)
	_rect(cross, s.x * 0.5 - 50 * k, s.y * 0.5 - 50 * k, 100 * k, 100 * k)
	var w := minf(s.x * 0.94, 1000 * k)
	_rect(board_top, (s.x - w) * 0.5, m * 0.6 + 122 * k, w, 170 * k)
	var lw := minf(s.x - 20 * k, 760 * k)
	_rect(board_low, (s.x - lw) * 0.5, s.y * 0.5, lw, s.y * 0.5 - (30 if s.x > 1100 * k + 760 * k else 165) * k)
	for c in [vitals, power, top, score, map, cross]:
		c.queue_redraw()
	_on_msgs()


func _rect(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.position = Vector2(x, y).round()
	c.size = Vector2(w, h).round()


func restyle() -> void:
	theme = UiLook.theme()
	_fit()
	if table: table._sig = 0


## 10 Hz: compare, then repaint only the parts that differ.
func refresh(s: Dictionary) -> void:
	state = s
	_diff(vitals, "v", hash([ceili(s.health), s.ammo, s.ammo_max, s.special, s.special_n, roundi(s.shield * 20), s.lives, s.respawn if s.respawn < 0 else ceilf(s.respawn)]))
	_diff(power, "p", hash([s.held, s.fx_sig]))
	_diff(top, "t", hash([s.wave, s.left, s.time, s.teams]))
	_diff(score, "s", hash([s.score, s.rank, s.of]))


func _diff(c: Control, id: String, h: int) -> void:
	if _sigs.get(id, 0) != h:
		_sigs[id] = h
		c.queue_redraw()


func tick(delta: float) -> void:
	modulate.a = float(Settings.value("hud/opacity"))
	visor.update(delta)
	var ch: float = 0.0
	if player.has_method("charge"): ch = player.charge()
	elif player.rig and player.rig.has_method("charge"): ch = player.rig.charge()
	cross.visible = Settings.value("hud/crosshair") and player.alive
	if absf(ch - _charge) > 0.01 or (_charge > 0.0 and ch == 0.0):
		_charge = ch
		cross.queue_redraw()
	if _mark_t > 0.0:
		_mark_t -= delta
		cross.queue_redraw()
	_map_t -= delta
	if _map_t <= 0.0 and map_rect.visible:
		_map_t = 0.066
		_move_map()
	if msgs.captions.size():
		_low_t -= delta
		if _low_t <= 0.0:
			_low_t = 0.1
			board_low.queue_redraw()


# ---------------------------------------------------------------- parts

func _draw_cross() -> void:
	var c := cross.size * 0.5
	UiHudDraw.crosshair(cross, c, k * 1.1, Settings.value("hud/crosshair_color"), _charge)
	if _mark_t > 0.0:
		var a := clampf(_mark_t * 7.0, 0.0, 1.0)
		var col := Color(UiLook.LAMP if _mark_big else UiLook.SNOW, a)
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			cross.draw_line(c + d * 15 * k, c + d * 25 * k, Color(0, 0, 0, a * 0.5), 6 * k, true)
			cross.draw_line(c + d * 15 * k, c + d * 25 * k, col, 3.4 * k, true)


func _shade(c: Control, r: Rect2) -> void:
	c.draw_style_box(UiLook.box(Color(UiLook.NIGHT, 1.0 if UiLook.high_contrast else 0.60), Color.TRANSPARENT, 0, Vector4.ZERO, int(10 * k)), r)


func _draw_vitals() -> void:
	if state.is_empty(): return
	var c := vitals
	_shade(c, Rect2(Vector2.ZERO, c.size))
	var u := k * 0.86
	if state.respawn >= 0.0:
		UiHudDraw.icon_c(c, "ko", Vector2(64, 75) * u, 74 * u, UiLook.EMBER)
		UiHudDraw.str_c(c, "Back in %d" % ceili(state.respawn), Vector2(250, 75) * u, 44 * u, UiLook.SNOW, 700)
		return
	var ink := UiHudDraw.health_ink(state.health)
	UiHudDraw.icon_c(c, "heart", Vector2(38, 46) * u, 46 * u, ink)
	UiHudDraw.str_c(c, str(ceili(state.health)), Vector2(108, 46) * u, 54 * u, ink, 700)
	var b := Rect2(Vector2(164, 35) * u, Vector2(252, 22) * u)
	c.draw_style_box(UiLook.box(Color(UiLook.LINE, 0.55), Color.TRANSPARENT, 0, Vector4.ZERO, int(11 * u)), b)
	if state.health > 0.0:
		c.draw_style_box(UiLook.box(ink, Color.TRANSPARENT, 0, Vector4.ZERO, int(11 * u)), Rect2(b.position, Vector2(maxf(b.size.y, b.size.x * state.health / 100.0), b.size.y)))
	if state.special_n > 0:
		c.draw_circle(Vector2(38, 108) * u, 15 * u, UiHudDraw.BALL_TINT[clampi(state.special, 0, 6)], true, -1, true)
		UiHudDraw.str_c(c, "%d" % state.special_n, Vector2(74, 108) * u, 36 * u, UiLook.SNOW, 700)
		UiHudDraw.str_c(c, Defs.BALL_DEFS[state.special].name, Vector2(190, 108) * u, 26 * u, UiLook.MIST, 600, 180 * u)
	elif state.ammo_max > 0:
		var w := (mini(state.ammo_max, 8) - 1) * 0.5 * 34.0
		UiHudDraw.pips(c, Vector2(38 + (w if state.ammo_max <= 8 else 24.0), 108) * u, state.ammo, state.ammo_max, 12 * u, 10 * u, UiLook.SNOW)
	# shield
	var sx := Vector2(394, 106) * u
	UiHudDraw.icon_c(c, "shield_line", sx, 46 * u, UiLook.MIST)
	if state.shield > 0.02:
		var full := Rect2(sx - Vector2(23, 23) * u, Vector2(46, 46) * u)
		var reg := UiLook.icon_region("shield")
		var f: float = clampf(state.shield, 0.0, 1.0)
		c.draw_texture_rect_region(UiLook.ICON_TEX, Rect2(full.position + Vector2(0, full.size.y * (1.0 - f)), Vector2(full.size.x, full.size.y * f)),
			Rect2(reg.position + Vector2(0, reg.size.y * (1.0 - f)), Vector2(reg.size.x, reg.size.y * f)), UiLook.ICE if state.shield > 0.35 else UiLook.EMBER)
	for i in mini(maxi(state.lives, 0), 6):
		UiHudDraw.icon_c(c, "heart", Vector2(350 - i * 22, 108) * u, 20 * u, UiLook.EMBER)


func _draw_power() -> void:
	if state.is_empty(): return
	var c := power
	var u := k
	if state.held >= 0:
		var r := Rect2(c.size - Vector2(150, 118) * u, Vector2(150, 118) * u)
		c.draw_style_box(UiPlateBox.new(UiLook.TEX_CARD, Vector4.ZERO, Color.WHITE, 0.0, u), r)
		UiHudDraw.power_icon(c, state.held, r.position + Vector2(52, 59) * u, 74 * u)
		var cap: String = state.power_key
		var cr := Rect2(r.position + Vector2(94, 40) * u, Vector2(42, 38) * u)
		c.draw_style_box(UiLook.box(UiLook.SNOW, Color.TRANSPARENT, 0, Vector4.ZERO, int(6 * u)), cr)
		UiHudDraw.str_c(c, cap, cr.get_center(), 26 * u, UiLook.NIGHT, 700, 38 * u)
	var x := c.size.x - 40 * u
	for e: Array in state.effects.slice(0, 4):
		var p := Vector2(x, 44 * u if state.held >= 0 else c.size.y - 44 * u)
		c.draw_circle(p, 34 * u, Color(UiLook.NIGHT, 0.7), true, -1, true)
		c.draw_arc(p, 32 * u, -PI * 0.5, -PI * 0.5 + TAU * clampf(e[2], 0.0, 1.0), 32, UiLook.LAMP, 5 * u, true)
		UiHudDraw.power_icon(c, e[0], p, 42 * u)
		x -= 78 * u


func _draw_top() -> void:
	if state.is_empty(): return
	var c := top
	var u := k
	var mid := c.size.x * 0.5
	var teams: Array = state.teams
	var main := "Wave %d" % state.wave if state.wave > 0 else (UiFormat.clock(state.time) if state.time >= 0 else "")
	if main == "" and teams.is_empty():
		return
	var f := UiLook.display()
	var fs := roundi(44 * u)
	var w := maxf(f.get_string_size(main, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 60 * u, 150 * u) if main != "" else 0.0
	if main != "":
		var r := Rect2(mid - w * 0.5, 0, w, 74 * u)
		c.draw_style_box(UiPlateBox.new(UiLook.TEX_BLUE, Vector4.ZERO, Color.WHITE, 0.0, u), r)
		c.draw_string(f, Vector2(r.position.x, r.get_center().y + (f.get_ascent(fs) - f.get_descent(fs)) * 0.5), main, HORIZONTAL_ALIGNMENT_CENTER, w, fs, UiLook.SNOW)
	if teams.size() == 2:
		for i in 2:
			var tr := Rect2(mid - w * 0.5 - 118 * u if i == 0 else mid + w * 0.5 + 8 * u, 8 * u, 110 * u, 58 * u)
			_shade(c, tr)
			UiHudDraw.icon_c(c, UiLook.TEAM_ICONS[i + 1], tr.position + Vector2(28, 29) * u, 32 * u, UiScoreboard.team_ink(i + 1))
			UiHudDraw.str_c(c, str(teams[i]), tr.position + Vector2(74, 29) * u, 36 * u, UiLook.SNOW, 700, 60 * u)
	if state.left > 0:
		var s := "%d left" % state.left
		var fw := UiLook.font(650).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(26 * u)).x + 28 * u
		_shade(c, Rect2(mid - fw * 0.5, 80 * u, fw, 38 * u))
		UiHudDraw.str_c(c, s, Vector2(mid, 99 * u), 26 * u, UiLook.SNOW)


func _draw_score() -> void:
	if state.is_empty(): return
	var u := k
	var s := str(state.score)
	var w := UiLook.font(700).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(42 * u)).x
	var sub: String = "%d of %d" % [state.rank, state.of] if state.of > 1 else ""
	var sw := UiLook.font(600).get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(26 * u)).x if sub != "" else 0.0
	_shade(score, Rect2(0, 0, w + sw + (100 if sub != "" else 78) * u, 62 * u))
	UiHudDraw.icon_c(score, "star", Vector2(32, 31) * u, 36 * u, UiLook.LAMP)
	UiHudDraw.str_c(score, s, Vector2(58 * u + w * 0.5, 31 * u), 42 * u, UiLook.SNOW, 700)
	if sub != "":
		UiHudDraw.str_c(score, sub, Vector2(78 * u + w + sw * 0.5, 32 * u), 26 * u, UiLook.MIST, 600)


# ---------------------------------------------------------------- minimap

const MAP_SPAN := 70.0          # metres across

var _bounds := Rect2()

func set_map(tex: Texture2D, bounds: Rect2) -> void:
	_bounds = bounds
	map_rect.visible = tex != null and bounds.size.x > 1.0
	map.visible = map_rect.visible
	(map_rect.material as ShaderMaterial).set_shader_parameter("map", tex)


func _move_map() -> void:
	var p: Vector3 = player.feet_position()
	var l: Vector3 = player.look_dir()
	var m := map_rect.material as ShaderMaterial
	m.set_shader_parameter("center", Vector2((p.x - _bounds.position.x) / _bounds.size.x, (p.z - _bounds.position.y) / _bounds.size.y))
	m.set_shader_parameter("span", Vector2(MAP_SPAN / _bounds.size.x, MAP_SPAN / _bounds.size.y))
	m.set_shader_parameter("angle", atan2(l.x, -l.z))
	map.queue_redraw()


func _draw_map() -> void:
	if not map_rect.visible:
		return
	var c := map.size * 0.5
	var r := map.size.x * 0.5
	var u := k
	var l: Vector3 = player.look_dir()
	var a := atan2(l.x, -l.z)
	var o: Vector3 = player.feet_position()
	var s := map.size.x / MAP_SPAN
	map.draw_arc(c, r - 2 * u, 0, TAU, 64, UiLook.SNOW, 3 * u, true)
	var n := Vector2.UP.rotated(-a) * (r - 14 * u)
	map.draw_circle(c + n, 12 * u, UiLook.NIGHT, true, -1, true)
	UiHudDraw.str_c(map, "N", c + n, 19 * u, UiLook.SNOW, 700)
	if state.has("dots"):
		for d: Array in state.dots:
			var v := Vector2(d[0].x - o.x, d[0].z - o.z).rotated(-a) * s
			var far := v.length() > r - 12 * u
			if far:
				if not d[2]: continue
				v = v.normalized() * (r - 12 * u)
			map.draw_circle(c + v, 7 * u, UiLook.NIGHT, true, -1, true)
			map.draw_circle(c + v, 5 * u, d[1], true, -1, true)
	UiLook.draw_icon(map, "arrow", Rect2(c - Vector2(13, 13) * u, Vector2(26, 26) * u), UiLook.LAMP)


# ---------------------------------------------------------------- scoreboard while the key is held

func show_board(on: bool) -> void:
	if on and board == null:
		theme = UiLook.theme()
		table = UiScoreboard.new()
		board = UiKit.panel(UiKit.vbox([UiKit.label("Scores", "Head"), table], 10))
		board.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(board)
	if board == null:
		return
	board.visible = on
	if on:
		var ks := clampf(minf(size.x / 1000.0, size.y / 700.0), 0.5, 1.4)
		board.scale = Vector2.ONE * ks
		board.size = Vector2(minf(size.x / ks - 60, 1000), 0)
		table.refresh()
		board.position = Vector2((size.x - board.size.x * ks) * 0.5, size.y * 0.16)


func _exit_tree() -> void:
	if msgs and msgs.changed.is_connected(_on_msgs):
		msgs.changed.disconnect(_on_msgs)
