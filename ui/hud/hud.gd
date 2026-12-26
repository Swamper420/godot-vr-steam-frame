extends Node
## Creates and feeds every HUD: one flat HUD per seated player, watch + goggles + message board in VR,
## and the floating world tags. Values are polled at 10 Hz and compared as numbers; text is only built on change.

const VR_LAYER := 1 << 10       # Players renders bits 10.. for one local slot only

var msgs: UiMessages
var tags: UiWorldTags
var units := {}                 # pid -> {player, flat, wrist, visor, board..., state}
var vr_board: MeshInstance3D
var vr_vp: SubViewport
var vr_top: Control
var vr_low: Control
var _poll := 0.0
var _slow := 0.0
var _scores := {}               # pid -> [score, rank]
var _of := 0
var _teams: Array = []
var _dots: Array = []
var _map_tex: Texture2D
var _shown := false
var _wrist_mode := -1
var _board_seen := 0.0
var cost_us := 0.0              # smoothed script time, for tests


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 200         # after the rigs have moved
	msgs = UiMessages.new()
	msgs.name = "Messages"
	add_child(msgs)
	tags = UiWorldTags.new()
	tags.name = "WorldTags"
	add_child(tags)
	Events.player_damaged.connect(_on_damaged)
	Events.player_respawned.connect(func(pid: int) -> void:
		if units.has(pid): _visor(units[pid]).clear())
	Events.ball_impact.connect(_on_impact)
	Events.score_changed.connect(func(_p: int, _s: int, _r: String) -> void: _slow = 0.0)
	Game.state_changed.connect(_on_state)
	Net.roster_changed.connect(func() -> void: _slow = 0.0)
	Settings.changed.connect(_on_setting)


func _on_state(s: int, _p: int) -> void:
	msgs.active = s in [Game.State.PLAYING, Game.State.RESULTS]
	if s == Game.State.LOADING:
		_map_tex = null
		tags.clear()
		msgs.reset()
	_slow = 0.0


func _on_setting(k: String, _v: Variant) -> void:
	if k == "hud/wrist" or k == "hud/wrist_hand" or k == "vr/dominant_hand":
		for pid in units: _drop_vr(units[pid])
	if k in ["hud/scale", "access/text_scale", "access/high_contrast_ui", "access/colorblind", "hud/crosshair_color", "net/couch_layout"]:
		_restyle.call_deferred()


func _restyle() -> void:
	for pid in units:
		var u: Dictionary = units[pid]
		if is_instance_valid(u.flat): u.flat.restyle()
		if is_instance_valid(u.wrist):
			u.wrist.set_scale_factor(Settings.value("hud/scale"))
			u.wrist.force()


func _map_rect() -> Rect2:
	if Game.world.has_method("minimap_rect"):
		return Game.world.minimap_rect()
	var b: AABB = Game.world.bounds()
	return Rect2(b.position.x, b.position.z, b.size.x, b.size.z)


func _visor(u: Dictionary) -> UiVisor:
	return u.flat.visor if is_instance_valid(u.flat) else u.visor


# ---------------------------------------------------------------- who needs a HUD

func _sync_units() -> void:
	var ps: Array = Game.players.local_players() if Game.players and Game.players.has_method("local_players") else []
	var want := {}
	if Game.state in [Game.State.PLAYING, Game.State.RESULTS]:
		for p: Node in ps:
			if p.kind != Defs.Kind.BOT:
				want[p.pid] = p
	for pid in units.keys():
		if not want.has(pid) or units[pid].player != want[pid] or not is_instance_valid(units[pid].player):
			_drop(units[pid])
			units.erase(pid)
	for pid in want:
		if not units.has(pid):
			units[pid] = {player = want[pid], flat = null, wrist = null, visor = null, state = {}, sig = 0}
		var u: Dictionary = units[pid]
		if want[pid].kind == Defs.Kind.VR:
			_make_vr(u)
		elif not is_instance_valid(u.flat):
			_make_flat(u)


func _make_flat(u: Dictionary) -> void:
	var root: Control = Game.players.hud_root(u.player.pid) if Game.players.has_method("hud_root") else null
	if root == null:
		return
	var h := UiPlayerHud.new()
	root.add_child(h)
	h.setup(u.player, msgs)
	h.restyle()
	if _map_tex: h.set_map(_map_tex, _map_rect())
	u.flat = h


func _make_vr(u: Dictionary) -> void:
	var cam: Camera3D = u.player.camera() if u.player.has_method("camera") else null
	if cam == null:
		return
	if u.visor == null or not is_instance_valid(u.visor.mmi):
		u.visor = UiVisor.new(u.player)
		u.visor.attach_3d(cam, VR_LAYER)
	var mode := int(Settings.value("hud/wrist"))
	if not is_instance_valid(u.wrist) and mode != 2:
		var w := UiWrist.new()
		if mode == 0:
			var anchor: Node3D = Game.players.wrist_anchor(u.player.pid) if Game.players.has_method("wrist_anchor") else null
			if anchor == null:
				w.free()
				return
			anchor.add_child(w)
		else:
			add_child(w)
			w.top_level = true
		w.setup(u.player, VR_LAYER, mode == 1)
		w.set_scale_factor(Settings.value("hud/scale"))
		u.wrist = w
	if vr_board == null:
		_make_board()


func _drop_vr(u: Dictionary) -> void:
	if is_instance_valid(u.wrist):
		u.wrist.queue_free()
	u.wrist = null


func _drop(u: Dictionary) -> void:
	_drop_vr(u)
	if is_instance_valid(u.flat): u.flat.queue_free()
	if u.visor: u.visor.free_nodes()


## Announcements, captions and hints for VR: one texture, one mesh with an upper and a lower part.
func _make_board() -> void:
	vr_vp = SubViewport.new()
	vr_vp.size = Vector2i(1280, 640)
	vr_vp.disable_3d = true
	vr_vp.transparent_bg = true
	vr_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vr_vp)
	vr_top = Control.new()
	vr_top.size = Vector2(1280, 240)
	vr_top.draw.connect(func() -> void: msgs.draw_top(vr_top, Rect2(Vector2.ZERO, vr_top.size), 1.25))
	vr_low = Control.new()
	vr_low.position.y = 240
	vr_low.size = Vector2(1280, 400)
	vr_low.draw.connect(func() -> void:
		var c := _vr_cam()
		if c: msgs.draw_bottom(vr_low, Rect2(Vector2.ZERO, vr_low.size), 1.45, c.global_position, -c.global_transform.basis.z))
	vr_vp.add_child(vr_top)
	vr_vp.add_child(vr_low)
	vr_board = MeshInstance3D.new()
	vr_board.top_level = true
	vr_board.layers = VR_LAYER
	vr_board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 1.9
	for part: Array in [[0.0, 0.375, 0.62], [0.375, 1.0, -0.38]]: # v from, v to, top edge height
		var h: float = (part[1] - part[0]) * w * 0.5
		var c := [Vector3(-w * 0.5, part[2], 0), Vector3(w * 0.5, part[2], 0), Vector3(w * 0.5, part[2] - h, 0), Vector3(-w * 0.5, part[2] - h, 0)]
		var uv := [Vector2(0, part[0]), Vector2(1, part[0]), Vector2(1, part[1]), Vector2(0, part[1])]
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_uv(uv[i])
			st.add_vertex(c[i])
	vr_board.mesh = st.commit()
	var m := ShaderMaterial.new()
	m.shader = preload("res://ui/vr/panel.gdshader")
	m.set_shader_parameter("tex", vr_vp.get_texture())
	m.render_priority = 25
	vr_board.material_override = m
	vr_board.visible = false
	add_child(vr_board)
	msgs.changed.connect(_paint_board)


func _paint_board() -> void:
	vr_top.queue_redraw()
	vr_low.queue_redraw()
	vr_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _vr_cam() -> Camera3D:
	for pid in units:
		var p: Node = units[pid].player
		if p.kind == Defs.Kind.VR:
			return p.camera()
	return null


# ---------------------------------------------------------------- events

func _source_dir(p: Node, info: Dictionary) -> Vector3:
	var s: int = info.get("source", 0)
	var n: Node = null
	if s >= Defs.SNOWMAN_ID_BASE:
		n = Game.snowmen.get_snowman(s) if Game.snowmen.has_method("get_snowman") else null
	elif s > 0 and Game.players.has_method("get_player"):
		n = Game.players.get_player(s)
	if n is Node3D and n != p:
		return (n.global_position - p.head_position())
	var d: Vector3 = info.get("dir", Vector3.ZERO)
	return -d if d.length_squared() > 0.01 else p.look_dir()


func _on_damaged(info: Dictionary) -> void:
	var u: Dictionary = units.get(info.get("pid", 0), {})
	if not u.is_empty() and _visor(u):
		_visor(u).hit(_source_dir(u.player, info), info.get("headshot", false))


func _on_impact(info: Dictionary) -> void:
	if info.get("surface", "") != "player" or info.get("ball", {}).get("type", 0) != Defs.Ball.SLUSH:
		return
	for pid in units:
		if units[pid].player.head_position().distance_to(info.pos) < 1.1 and _visor(units[pid]):
			_visor(units[pid]).splat(5)


# ---------------------------------------------------------------- frame

func _process(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_frame(delta)
	cost_us = lerpf(cost_us, float(Time.get_ticks_usec() - t0), 0.02)


func _frame(delta: float) -> void:
	var on: bool = Game.state == Game.State.PLAYING and not (Game.menu_open and get_tree().paused)
	if on != _shown:
		_shown = on
		for pid in units:
			_show_unit(units[pid], on)
	_slow -= delta
	if _slow <= 0.0:
		_slow = 0.5
		_sync_units()
		_gather_shared()
		for pid in units: _show_unit(units[pid], on)
	if not on:
		if tags.mmi.visible and Game.state != Game.State.PLAYING:
			tags.mmi.visible = false
			tags._was = 0
		if vr_board: vr_board.visible = Game.state == Game.State.RESULTS and msgs.head != "" and _follow_board(delta)
		return
	_poll -= delta
	var fresh := _poll <= 0.0
	if fresh:
		_poll = 0.1
	var op: float = Settings.value("hud/opacity")
	for pid: int in units:
		var u: Dictionary = units[pid]
		if not is_instance_valid(u.player):
			_slow = 0.0
			continue
		if fresh:
			_gather(u)
		if is_instance_valid(u.flat):
			if fresh:
				u.flat.refresh(u.state)
				_scores_key(u)
			u.flat.tick(delta)
		else:
			if u.visor: u.visor.update(delta)
			if is_instance_valid(u.wrist):
				if fresh: u.wrist.refresh(u.state, _face_sig(u.state))
				u.wrist.tick(delta, u.player.camera(), op)
	tags.update(delta, float(Settings.value("hud/scale")) * lerpf(1.0, UiLook.text_scale, 0.6), op)
	if vr_board:
		vr_board.visible = not msgs.empty() and not Game.menu_open and _follow_board(delta)


func _show_unit(u: Dictionary, on: bool) -> void:
	if is_instance_valid(u.flat): u.flat.visible = on
	if is_instance_valid(u.wrist): u.wrist.visible = on
	if u.visor and is_instance_valid(u.visor.mmi) and not on: u.visor.mmi.visible = false


func _follow_board(delta: float) -> bool:
	var cam := _vr_cam()
	if cam == null:
		return false
	var c := cam.global_transform
	var f := Vector3(-c.basis.z.x, 0, -c.basis.z.z)
	if f.length() < 0.15:
		f = Vector3(c.basis.y.x, 0, c.basis.y.z)
	var b := Basis.looking_at(f.normalized(), Vector3.UP)
	var goal := Transform3D(b, c.origin + f.normalized() * 2.3)
	var now := vr_board.global_transform
	if not vr_board.visible or now.origin.distance_to(goal.origin) > 3.0:
		vr_board.global_transform = goal
	else:
		vr_board.global_transform = Transform3D(now.basis.slerp(goal.basis, 1.0 - exp(-4.0 * delta)).orthonormalized(), goal.origin.lerp(now.origin, exp(-5.0 * delta)))
	if msgs.captions.size():
		_board_seen += delta
		if _board_seen > 0.12:
			_board_seen = 0.0
			_paint_board()
	return true


## Hold the scoreboard key (or View on a gamepad).
func _scores_key(u: Dictionary) -> void:
	var p: Node = u.player
	var on := false
	if p.kind == Defs.Kind.GAMEPAD:
		on = Input.is_joy_button_pressed(p.device if "device" in p else 0, JOY_BUTTON_BACK)
	else:
		var b := str(Settings.value("ctl/key_scores"))
		var v := b.get_slice(":", 1)
		on = Input.is_physical_key_pressed(OS.find_keycode_from_string(v)) if b.begins_with("key:") else Input.is_mouse_button_pressed(int(v))
	if Game.menu_open: on = false
	if on or (u.flat.board and u.flat.board.visible):
		u.flat.show_board(on)


# ---------------------------------------------------------------- values

func _gather_shared() -> void:
	var m := Game.match_ctl
	_scores.clear()
	_of = 0
	if m and m.has_method("scores"):
		var i := 0
		for r: Dictionary in m.scores():
			i += 1
			_scores[r.pid] = [r.score, i]
			if not r.get("left", false): _of += 1
	_teams = []
	if m and m.get("cfg") is Dictionary and m.cfg.get("teams", false) and m.has_method("team_scores"):
		var t: Dictionary = m.team_scores()
		_teams = [t.get(1, 0), t.get(2, 0)]
	if _map_tex == null and Game.world and Game.world.has_method("minimap") and Game.world.has_method("bounds"):
		_map_tex = Game.world.minimap()
		if _map_tex:
			for pid in units:
				if is_instance_valid(units[pid].flat): units[pid].flat.set_map(_map_tex, _map_rect())
	# dots for the minimap: [pos, colour, stay on the rim when far]
	_dots = []
	var any_flat := false
	for pid in units: any_flat = any_flat or is_instance_valid(units[pid].flat)
	if any_flat and Game.state == Game.State.PLAYING:
		if Game.snowmen and Game.snowmen.has_method("positions"):
			for s: Dictionary in Game.snowmen.positions():
				_dots.append([s.pos, UiLook.EMBER if s.get("team", 3) == Defs.Team.SNOWMEN else UiLook.PINE, false])
		if Game.powerups and Game.powerups.has_method("active"):
			for a: Dictionary in Game.powerups.active():
				_dots.append([a.pos, UiLook.LAMP, false])
		if Game.players and Game.players.has_method("all"):
			for p: Node in Game.players.all():
				if p.alive and not tags._rival(p):
					_dots.append([p.feet_position(), p.color, true])
		if m and m.has_method("hill"):
			var h: Dictionary = m.hill()
			if h.get("active", false): _dots.append([h.pos, UiLook.SNOW, true])


func _gather(u: Dictionary) -> void:
	var p: Node = u.player
	var s: Dictionary = u.state
	var m := Game.match_ctl
	s.health = p.health
	s.special_n = p.special_count() if p.has_method("special_count") else 0
	s.special = p.ball_type() if p.has_method("ball_type") else 0
	s.ammo = p.pouch_count() if p.has_method("pouch_count") else 0
	s.ammo_max = int(Settings.value("throw/pouch_size"))
	s.shield = p.shield_health() if p.has_method("shield_health") else 1.0
	s.held = Game.powerups.held(p.pid) if Game.powerups and Game.powerups.has_method("held") else -1
	var fx := []
	var sig := 0
	if Game.powerups and Game.powerups.has_method("effects"):
		for e: Dictionary in Game.powerups.effects(p.pid):
			fx.append([e.power, e.left, e.left / maxf(e.duration, 0.1)])
	elif p.has_method("effects"):
		var d: Dictionary = p.effects()
		for k in d: fx.append([k, d[k], d[k] / 20.0])
	for e: Array in fx: sig = sig * 31 + int(e[0]) * 64 + int(e[2] * 40.0)
	s.effects = fx
	s.fx_sig = sig + fx.size() * 7919
	var sc: Array = _scores.get(p.pid, [0, 1])
	s.score = sc[0]
	s.rank = sc[1]
	s.of = _of
	s.teams = _teams
	s.dots = _dots
	s.wave = m.wave() if m and m.has_method("wave") else 0
	s.left = m.remaining() if m and m.has_method("remaining") else 0
	s.lives = m.lives(p.pid) if m and m.has_method("lives") else -1
	var t: float = m.time_left() if m and m.has_method("time_left") else -1.0
	s.time = ceili(t) if t >= 0.0 else -1
	s.respawn = -1.0
	if not p.alive:
		s.respawn = maxf(0.0, m.respawn_in(p.pid)) if m and m.has_method("respawn_in") else 0.0
	if p.kind == Defs.Kind.GAMEPAD:
		s.power_key = "Y"
	else:
		var b := str(Settings.value("ctl/key_power"))
		if s.get("_pk", "") != b:
			s._pk = b
			s.power_key = UiFormat.binding(b)


func _face_sig(s: Dictionary) -> int:
	return hash([ceili(s.health), s.ammo, s.ammo_max, s.special, s.special_n, s.wave, s.time if s.wave <= 0 else 0, s.score, s.lives, s.held, s.fx_sig, ceili(s.respawn)])
