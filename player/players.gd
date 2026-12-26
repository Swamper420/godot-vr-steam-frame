extends Node3D
## Players module (/root/Main/Players): manages local and remote Player nodes, VR/desktop/gamepad/bot rigs,
## couch split-screen SubViewports, headset mirror, HUD roots, pose networking, and replicated player events.

const Player := preload("res://player/player.gd")
const VrRig := preload("res://player/vr_rig.gd")
const FlatRig := preload("res://player/flat_rig.gd")
const Codec := preload("res://player/pose_codec.gd")
const Kit := preload("res://player/kit.gd")
const KO_SHADER := preload("res://player/shaders/ko.gdshader")

var _by_pid := {}                    # pid -> Player
var _list: Array[Node] = []
var _hud_layer: CanvasLayer
var _mirror_blank: ColorRect
var _hud_roots := {}                 # pid -> Control
var _couch_root: Control
var _couch_vps := {}                 # pid -> {container: SubViewportContainer, vp: SubViewport}
var _vr_vp: SubViewport
var _send_acc := 0.0
var _spawn_i := 0
var _ko_tex: Texture2D
var _syncing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_priority = 10
	_ko_tex = Kit.res("tex/detail.png")
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "PlayerHudLayer"
	_hud_layer.layer = 10
	add_child(_hud_layer)
	_couch_root = Control.new()
	_couch_root.name = "CouchViewports"
	_couch_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_couch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_couch_root.visible = false
	var couch_layer := CanvasLayer.new()
	couch_layer.name = "CouchLayer"
	couch_layer.layer = 1
	couch_layer.add_child(_couch_root)
	add_child(couch_layer)
	_mirror_blank = ColorRect.new()
	_mirror_blank.name = "MirrorBlank"
	_mirror_blank.color = Color.BLACK
	_mirror_blank.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mirror_blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mirror_blank.visible = false
	var blank_layer := CanvasLayer.new()
	blank_layer.name = "MirrorBlankLayer"
	blank_layer.layer = 2
	blank_layer.add_child(_mirror_blank)
	add_child(blank_layer)

	Net.roster_changed.connect(_on_roster_changed)
	Net.pose_received.connect(_on_pose_received)
	Game.state_changed.connect(_on_state_changed)
	Game.paused_changed.connect(func(_p: bool) -> void: _update_mouse())
	get_tree().root.size_changed.connect(_update_layout)

	Settings.watch("perf/mirror", self, func(_v: Variant) -> void: _update_layout())
	Settings.watch("net/couch_layout", self, func(_v: Variant) -> void: _update_layout())
	Settings.watch("net/couch_players", self, func(_v: Variant) -> void: _update_layout())
	Settings.watch("net/couch_keyboard", self, func(_v: Variant) -> void: _update_layout())

	_sync_roster.call_deferred()
	_update_mouse()


# ------------------------------------------------------------------ contract API

func all() -> Array[Node]:
	return _list


func local_players() -> Array[Node]:
	var out: Array[Node] = []
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local:
			out.append(p)
	return out


func get_player(pid: int) -> Node:
	return _by_pid.get(pid)


func nearest(pos: Vector3, alive_only := true) -> Node:
	var best: Node = null
	var bd := INF
	for p: Node in _list:
		if not is_instance_valid(p):
			continue
		if alive_only and not p.alive:
			continue
		var d: float = p.global_position.distance_squared_to(pos)
		if d < bd:
			bd = d
			best = p
	return best


func spawn_all() -> void:
	_sync_roster()
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local:
			p.spawn_at(pick_spawn(p))


func respawn(pid: int, xform: Transform3D) -> void:
	var p: Node = _by_pid.get(pid)
	if is_instance_valid(p):
		p.spawn_at(xform)


func vr_player() -> Node:
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local and p.kind == Defs.Kind.VR:
			return p
	return null


# ------------------------------------------------------------------ module helpers

func first_local() -> Node:
	var fallback: Node = null
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local:
			if p.kind != Defs.Kind.BOT:
				return p
			if fallback == null:
				fallback = p
	return fallback


func hud_root(pid: int) -> Control:
	return _hud_roots.get(pid)


func wrist_anchor(pid: int) -> Node3D:
	var p: Node = _by_pid.get(pid)
	return p.hud_anchor_wrist if is_instance_valid(p) else null


func head_anchor(pid: int) -> Node3D:
	var p: Node = _by_pid.get(pid)
	return p.hud_anchor_head if is_instance_valid(p) else null


func player_viewports() -> Array[Viewport]:
	var out: Array[Viewport] = []
	if is_instance_valid(_vr_vp):
		out.append(_vr_vp)
	for pid: int in _couch_vps:
		var vp: Viewport = _couch_vps[pid].vp
		if is_instance_valid(vp):
			out.append(vp)
	if out.is_empty():
		out.append(get_tree().root)
	return out


func rule(_key: String, setting_key: String) -> Variant:
	if Game.match_ctl and Game.match_ctl.has_method("rule"):
		return Game.match_ctl.rule(setting_key)
	return Settings.value(setting_key)


func pad_free(device: int) -> bool:
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local and p.kind == Defs.Kind.GAMEPAD and p.device == device:
			return false
	return true


func targets_for(me: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Game.snowmen and Game.snowmen.has_method("positions"):
		for s: Dictionary in Game.snowmen.positions():
			var st := int(s.get("team", Defs.Team.SNOWMEN))
			if st == Defs.Team.SNOWMEN or (me.team != Defs.Team.NONE and st != me.team):
				out.append({id = int(s.id), pos = (s.pos as Vector3) + Vector3(0, 1.1, 0), vel = Vector3.ZERO})
	for p: Node in _list:
		if not is_instance_valid(p) or p == me or not p.alive:
			continue
		if p.can_be_hurt_by(me.pid, me.team):
			out.append({id = p.pid, pos = p.chest_position(), vel = p.velocity})
	return out


func pick_spawn(p: Node) -> Transform3D:
	var w := Game.world
	if w == null or not w.has_method("spawn_points") or (w.has_method("is_generated") and not w.is_generated()):
		return Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0))
	var kind := "player"
	if Game.state in [Game.State.MENU, Game.State.LOBBY, Game.State.BOOT]:
		kind = "menu"
	elif p.team == Defs.Team.RED:
		kind = "red"
	elif p.team == Defs.Team.BLUE:
		kind = "blue"
	var pts: Array = w.spawn_points(kind)
	if pts.is_empty():
		pts = w.spawn_points("player")
	if pts.is_empty():
		return Transform3D(Basis.IDENTITY, Vector3(0, 0.2, 0))
	var idx := _spawn_i % pts.size()
	_spawn_i += 1
	return pts[idx]


func broadcast(kind: String, info: Dictionary) -> void:
	if Net.is_online():
		_rx_event.rpc(kind, info)


@rpc("any_peer", "call_remote", "reliable", 1)
func _rx_event(kind: String, info: Dictionary) -> void:
	if not info is Dictionary:
		return
	var pid := int(info.get("pid", 0))
	if pid <= 0 or not Net.roster.has(pid):
		return
	var sender := multiplayer.get_remote_sender_id()
	if int(Net.roster[pid].get("peer", -1)) != sender:
		return
	var p: Node = _by_pid.get(pid)
	match kind:
		"damaged":
			Events.player_damaged.emit(info)
		"ko":
			if is_instance_valid(p) and not p.is_local:
				p.alive = false
			Events.player_ko.emit(pid, int(info.get("killer", 0)))
		"respawned":
			if is_instance_valid(p) and not p.is_local and info.get("xf") is Transform3D:
				p.spawn_at(info.xf)
		"scooped":
			Events.snowball_scooped.emit(pid, int(info.get("hand", 0)), info.get("pos", Vector3.ZERO))
		"packed":
			Events.snowball_packed.emit(pid, int(info.get("hand", 0)), float(info.get("q", 1.0)))
		"blocked":
			Events.shield_blocked.emit(info)


# ------------------------------------------------------------------ roster & layout

func _on_roster_changed() -> void:
	_sync_roster()


func _sync_roster() -> void:
	if _syncing:
		return
	_syncing = true
	var my_peer: int = Net.my_peer()
	var want := {}
	for pid: int in Net.roster:
		want[pid] = Net.roster[pid]

	# Remove players no longer in the roster or whose locality/kind changed
	for pid: int in _by_pid.keys():
		var p: Node = _by_pid[pid]
		var info: Dictionary = want.get(pid, {})
		var still_ok: bool = not info.is_empty() and is_instance_valid(p) \
			and p.is_local == (int(info.get("peer", -1)) == my_peer) \
			and p.kind == int(info.get("kind", Defs.Kind.KEYBOARD))
		if not still_ok:
			_remove_player(pid)

	# Add or refresh players in the roster
	var pids: Array = want.keys()
	pids.sort()
	for pid: int in pids:
		var info: Dictionary = want[pid]
		if _by_pid.has(pid):
			_by_pid[pid].refresh(info)
		else:
			_add_player(info, int(info.get("peer", -1)) == my_peer)

	_list.clear()
	for pid: int in _by_pid:
		_list.append(_by_pid[pid])

	_syncing = false
	_update_layout()
	_update_mouse()


func _add_player(info: Dictionary, local: bool) -> void:
	var pid := int(info.pid)
	var p := Player.new()
	p.players = self
	var p_slot := int(info.get("slot", -1))
	if local and p_slot < 0:
		p_slot = 0
	p_slot = clampi(p_slot, -1, 4)
	add_child(p)
	p.setup(info, local, p_slot)
	_by_pid[pid] = p

	if local:
		if p.kind == Defs.Kind.VR:
			var vr := VrRig.new()
			vr.name = "VrRig"
			vr.player = p
			vr.view = get_tree().root
			p.rig = vr
			p.add_child(vr)
		else:
			if p.kind != Defs.Kind.BOT:
				_ensure_hud_root(pid)
			var fr := FlatRig.new()
			fr.name = "FlatRig"
			fr.player = p
			fr.view = get_tree().root
			p.rig = fr
			p.add_child(fr)
			if p.kind != Defs.Kind.BOT and _hud_roots.has(pid):
				fr.ko_rect = _make_ko_rect(_hud_roots[pid])
		p.spawn_at(pick_spawn(p))


func _remove_player(pid: int) -> void:
	var p: Node = _by_pid.get(pid)
	_by_pid.erase(pid)
	if is_instance_valid(p):
		p.queue_free()
	if _hud_roots.has(pid):
		var hr: Control = _hud_roots[pid]
		_hud_roots.erase(pid)
		if is_instance_valid(hr):
			hr.queue_free()
	_drop_couch_vp(pid)


func _ensure_hud_root(pid: int) -> Control:
	if _hud_roots.has(pid) and is_instance_valid(_hud_roots[pid]):
		return _hud_roots[pid]
	var c := Control.new()
	c.name = "HudRoot_%d" % pid
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size = Vector2(get_tree().root.size)
	_hud_layer.add_child(c)
	_hud_roots[pid] = c
	return c


func _make_ko_rect(parent: Control) -> ColorRect:
	var r := ColorRect.new()
	r.name = "KoOverlay"
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.visible = false
	var m := ShaderMaterial.new()
	m.shader = KO_SHADER
	m.set_shader_parameter("noise_tex", _ko_tex)
	r.material = m
	parent.add_child(r)
	return r


func _create_sub_viewport(vp_name: String, use_xr: bool) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.world_3d = get_tree().root.world_3d
	vp.use_xr = use_xr
	vp.audio_listener_enable_3d = true
	vp.handle_input_locally = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_to_group("game_viewports")
	if Game.atmosphere and Game.atmosphere.has_method("configure_viewport"):
		Game.atmosphere.configure_viewport(vp)
	return vp


func _drop_couch_vp(pid: int) -> void:
	if not _couch_vps.has(pid):
		return
	var entry: Dictionary = _couch_vps[pid]
	_couch_vps.erase(pid)
	var p: Node = _by_pid.get(pid)
	if is_instance_valid(p) and p.rig and p.rig.has_method("move_view"):
		p.rig.move_view(get_tree().root)
	if is_instance_valid(entry.container):
		entry.container.queue_free()


func _update_layout() -> void:
	var root := get_tree().root
	var win_size := Vector2(root.size).max(Vector2(64, 64))
	var mirror := int(Settings.value("perf/mirror"))
	var flat_humans: Array[Node] = []
	var vr_p: Node = null
	for p: Node in _list:
		if not is_instance_valid(p) or not p.is_local:
			continue
		if p.kind == Defs.Kind.VR:
			vr_p = p
		elif p.kind != Defs.Kind.BOT:
			flat_humans.append(p)

	var use_couch_vps: bool = flat_humans.size() >= 2 or (vr_p != null and flat_humans.size() >= 1)

	# VR viewport setup
	if vr_p != null and Game.xr_active:
		var use_root_xr: bool = (not use_couch_vps) and mirror == 1
		if use_root_xr:
			if is_instance_valid(_vr_vp):
				if vr_p.rig and vr_p.rig.has_method("move_view"):
					vr_p.rig.move_view(root)
				_vr_vp.queue_free()
				_vr_vp = null
			root.use_xr = true
		else:
			root.use_xr = false
			if not is_instance_valid(_vr_vp):
				_vr_vp = _create_sub_viewport("VrViewport", true)
				add_child(_vr_vp)
			if vr_p.rig and vr_p.rig.has_method("move_view") and vr_p.rig.view != _vr_vp:
				vr_p.rig.move_view(_vr_vp)
	else:
		root.use_xr = false
		if is_instance_valid(_vr_vp):
			_vr_vp.queue_free()
			_vr_vp = null

	_mirror_blank.visible = vr_p != null and Game.xr_active and mirror == 0

	# Drop couch viewports that are no longer needed
	var keep := {}
	if use_couch_vps:
		for p: Node in flat_humans:
			keep[p.pid] = true
	for pid: int in _couch_vps.keys():
		if not keep.has(pid):
			_drop_couch_vp(pid)

	# Flat / couch viewport & HUD root layout
	if not use_couch_vps:
		_couch_root.visible = false
		for p: Node in flat_humans:
			if p.rig and p.rig.has_method("move_view") and p.rig.view != root:
				p.rig.move_view(root)
			var hr := _ensure_hud_root(p.pid)
			hr.position = Vector2.ZERO
			hr.size = win_size
			hr.visible = true
	else:
		var show_couch := true
		if vr_p != null and Game.xr_active and mirror == 0:
			show_couch = false
		_couch_root.visible = show_couch
		var rects := _layout_rects(flat_humans.size(), win_size, int(Settings.value("net/couch_layout")))
		for i in flat_humans.size():
			var p: Node = flat_humans[i]
			var r: Rect2 = rects[i]
			if not _couch_vps.has(p.pid):
				var container := SubViewportContainer.new()
				container.name = "Tile_%d" % p.pid
				container.stretch = true
				container.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var vp := _create_sub_viewport("Vp_%d" % p.pid, false)
				container.add_child(vp)
				_couch_root.add_child(container)
				_couch_vps[p.pid] = {container = container, vp = vp}
			var entry: Dictionary = _couch_vps[p.pid]
			var c: SubViewportContainer = entry.container
			c.position = r.position
			c.size = r.size
			if p.rig and p.rig.has_method("move_view") and p.rig.view != entry.vp:
				p.rig.move_view(entry.vp)
			var hr := _ensure_hud_root(p.pid)
			hr.position = r.position
			hr.size = r.size
			hr.visible = show_couch


func _layout_rects(count: int, win_size: Vector2, layout_mode: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if count <= 1:
		out.append(Rect2(Vector2.ZERO, win_size))
	elif count == 2:
		if layout_mode == 1: # stacked
			var h := win_size.y * 0.5
			out.append(Rect2(0, 0, win_size.x, h))
			out.append(Rect2(0, h, win_size.x, h))
		else: # side by side
			var w := win_size.x * 0.5
			out.append(Rect2(0, 0, w, win_size.y))
			out.append(Rect2(w, 0, w, win_size.y))
	else:
		var cols := 2
		var rows := ceili(count / 2.0)
		var tw := win_size.x / cols
		var th := win_size.y / rows
		for i in count:
			var col := i % cols
			var row := i / cols
			var w := win_size.x if (i == count - 1 and count % 2 == 1) else tw
			out.append(Rect2(col * tw, row * th, w, th))
	return out


# ------------------------------------------------------------------ state, input, pose sync

func _on_state_changed(_s: int, _prev: int) -> void:
	_update_mouse()


func _has_local_keyboard() -> bool:
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local and p.kind == Defs.Kind.KEYBOARD:
			return true
	return false


func _update_mouse() -> void:
	if DisplayServer.get_name() == "headless" or Game.xr_active:
		return
	var want_capture: bool = Game.state == Game.State.PLAYING and not Game.menu_open and _has_local_keyboard()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if want_capture else Input.MOUSE_MODE_VISIBLE


func _unhandled_input(e: InputEvent) -> void:
	if DisplayServer.get_name() == "headless" or Game.xr_active:
		return
	if e is InputEventMouseButton and e.pressed and Game.state == Game.State.PLAYING and not Game.menu_open and _has_local_keyboard():
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if not Net.is_online():
		return
	var rate := maxf(float(Settings.value("net/send_rate")), 1.0)
	_send_acc += delta
	if _send_acc < 1.0 / rate:
		return
	_send_acc = fmod(_send_acc, 1.0 / rate)
	for p: Node in _list:
		if is_instance_valid(p) and p.is_local:
			Net.send_pose(p.pid, Codec.encode(p.snapshot()))


func _on_pose_received(pid: int, bytes: PackedByteArray, t: float) -> void:
	var p: Node = _by_pid.get(pid)
	if is_instance_valid(p) and not p.is_local:
		p.push_snapshot(bytes, t)
