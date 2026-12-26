class_name UiMessages
extends Node
## Announcements, toasts, hints, captions and network figures, collected once and drawn by any
## number of message boards (one per flat player, one floating in VR).

signal changed

const HINTS := [ # id, VR, keyboard, gamepad, done when
	["scoop", "Reach down and squeeze to scoop up snow", "Press {scoop} near snow to scoop up a snowball", "Press X near snow to scoop up a snowball"],
	["throw", "Swing your arm and let go to throw", "Hold {throw} to charge, let go to throw", "Hold the right trigger to charge, let go to throw"],
	["block", "Hold your shield between you and the snow", "Hold {shield} to raise your shield", "Hold the left trigger to raise your shield"],
	["watch", "Turn your wrist to read your watch", "", ""],
	["power", "Press {vr_power} to use what you picked up", "Press {power} to use what you picked up", "Press Y to use what you picked up"],
]
const HINT_TIME := 14.0
const FILE := "user://hints.cfg"

var head := ""                  # announcement
var head_big := false
var head_a := 0.0
var _head_t := 0.0
var _queue: Array = []
var toasts: Array = []          # [text, seconds left]
var captions: Array = []        # [text, pos, seconds left]
var hint := ""
var hint_id := ""
var net := ""
var _hint_t := 0.0
var _hint_wait := 3.0
var _done := {}
var _net_t := 0.0
var _audio_hooked := false
var active := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	Events.announce.connect(_announce)
	Events.toast.connect(func(t: String) -> void:
		toasts.append([t, 4.0])
		if toasts.size() > 3: toasts.pop_front()
		changed.emit())
	var cf := ConfigFile.new()
	if not Game.has_arg("fresh-settings") and cf.load(FILE) == OK:
		for k in cf.get_section_keys("done") if cf.has_section("done") else []:
			_done[k] = true
	Events.snowball_scooped.connect(func(pid: int, _h: int, _p: Vector3) -> void: _learn(pid, "scoop"))
	Events.ball_thrown.connect(func(b: Dictionary) -> void: _learn(b.get("owner", 0), "throw"))
	Events.shield_blocked.connect(func(i: Dictionary) -> void: _learn(i.get("pid", 0), "block"))
	Events.powerup_expired.connect(func(pid: int, _p: int) -> void: _learn(pid, "power"))
	Settings.changed.connect(func(k: String, _v: Variant) -> void:
		if k == "hud/hints" and not Settings.value(k):
			hint = ""
			changed.emit()
		if k == "adv/net_stats":
			net = ""
			changed.emit())


func reset() -> void:
	_queue.clear()
	captions.clear()
	head = ""
	hint = ""
	_hint_wait = 3.0
	changed.emit()


func _announce(text: String, priority: int) -> void:
	if priority >= 2:
		_queue = _queue.filter(func(q: Array) -> bool: return q[1] >= 2)
	elif _queue.size() >= 2:
		return
	_queue.append([text, priority])


func _learn(pid: int, id: String) -> void:
	if _done.has(id) or not Net.roster.has(pid) or Net.roster[pid].get("peer", 1) != Net.my_peer() or Net.roster[pid].get("kind", 0) == Defs.Kind.BOT:
		return
	_done[id] = true
	if hint_id == id:
		_hint_t = minf(_hint_t, 1.2)
	if not Game.has_arg("fresh-settings"):
		var cf := ConfigFile.new()
		for k in _done: cf.set_value("done", k, true)
		cf.save(FILE)


func _hint_text(h: Array, kind: int) -> String:
	var s: String = h[1 + kind]
	for k in ["scoop", "throw", "shield", "power"]:
		if s.contains("{" + k + "}"):
			s = s.replace("{" + k + "}", UiFormat.binding(Settings.value("ctl/key_" + k)))
	if s.contains("{vr_power}"):
		s = s.replace("{vr_power}", UiFormat.binding(Settings.value("ctl/vr_power")))
	return s


func _process(delta: float) -> void:
	if not _audio_hooked and Game.audio and Game.audio.has_signal("caption"):
		_audio_hooked = true
		Game.audio.caption.connect(add_caption)
	if not active:
		return
	var dirty := false
	# announcement: fade in, hold for reading time, fade out
	if head == "":
		if _queue.size():
			var q: Array = _queue.pop_front()
			head = q[0]
			head_big = q[1] >= 2
			_head_t = clampf(1.6 + head.length() * 0.045, 2.2, 5.0)
			head_a = 0.0
	else:
		_head_t -= delta
		var a := clampf(minf(head_a + delta * 6.0, _head_t * 3.0), 0.0, 1.0)
		if absf(a - head_a) > 0.02 or (a == 1.0 and head_a != 1.0):
			head_a = a
			dirty = true
		if _head_t <= 0.0 or (_queue.size() and _queue[0][1] >= 2 and _head_t > 0.4 and not head_big):
			if _head_t <= 0.0:
				head = ""
				dirty = true
			else:
				_head_t = 0.33
	var i := 0
	while i < toasts.size():
		toasts[i][1] -= delta
		if toasts[i][1] <= 0.0:
			toasts.remove_at(i)
			dirty = true
		else: i += 1
	i = 0
	while i < captions.size():
		captions[i][2] -= delta
		if captions[i][2] <= 0.0:
			captions.remove_at(i)
			dirty = true
		else: i += 1
	# hints, one at a time, only for things not done yet
	if hint != "":
		_hint_t -= delta
		if _hint_t <= 0.0:
			hint = ""
			hint_id = ""
			_hint_wait = 5.0
			dirty = true
	elif Settings.value("hud/hints") and Game.state == Game.State.PLAYING:
		_hint_wait -= delta
		if _hint_wait <= 0.0:
			_hint_wait = 2.0
			dirty = _next_hint() or dirty
	if Settings.value("adv/net_stats"):
		_net_t -= delta
		if _net_t <= 0.0:
			_net_t = 1.0
			var s: Dictionary = Net.stats() if Net.has_method("stats") else {}
			net = "Ping %d ms   Loss %.1f%%   In %d   Out %d kbit/s" % [roundi(s.get("ping", 0.0)), float(s.get("loss", 0.0)) * 100.0, roundi(s.get("in_kbps", 0.0)), roundi(s.get("out_kbps", 0.0))] if s.get("online", false) else "Not connected"
			dirty = true
	if dirty:
		changed.emit()


func _next_hint() -> bool:
	var ps: Array = Game.players.local_players() if Game.players and Game.players.has_method("local_players") else []
	if ps.is_empty():
		return false
	var p: Node = ps[0]
	var kind: int = [0, 1, 2, 1][clampi(p.kind, 0, 3)]
	for h in HINTS:
		if _done.has(h[0]) or h[1 + kind] == "":
			continue
		if h[0] == "power" and not (Game.powerups and Game.powerups.has_method("held") and Game.powerups.held(p.pid) >= 0):
			continue
		hint_id = h[0]
		hint = _hint_text(h, kind)
		_hint_t = HINT_TIME
		if h[0] == "watch":
			_done.watch = true
			_hint_t = 7.0
		return true
	return false


func add_caption(text: String, pos := Vector3.INF) -> void:
	if not Settings.value("access/captions"):
		return
	for c in captions:
		if c[0] == text:
			c[1] = pos
			c[2] = 2.6
			return
	captions.append([text, pos, 2.6])
	if captions.size() > 3:
		captions.pop_front()
	changed.emit()


func empty() -> bool:
	return head == "" and toasts.is_empty() and captions.is_empty() and hint == "" and net == ""


## Upper part: the announcement. area is in the caller's units.
func draw_top(c: CanvasItem, area: Rect2, k: float) -> void:
	if head == "":
		return
	var f := UiLook.display()
	var fs := roundi((46.0 if head_big else 38.0) * k * lerpf(1.0, UiLook.text_scale, 0.6))
	var w := area.size.x - 80 * k
	var sz := f.get_multiline_string_size(head, HORIZONTAL_ALIGNMENT_CENTER, w, fs)
	var one := f.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var bw := minf(one, sz.x) + 76 * k
	var b := Rect2(area.get_center().x - bw * 0.5, area.position.y + 12 * k, bw, sz.y + 26 * k)
	c.draw_style_box(UiPlateBox.new(UiLook.TEX_BLUE, Vector4.ZERO, Color(1, 1, 1, head_a * 0.94), 0.0, k) if head_big else UiLook.box(Color(UiLook.NIGHT, 0.74 * head_a), Color.TRANSPARENT, 0, Vector4.ZERO, int(8 * k)), b)
	if head_big and not UiLook.reduce_motion:
		c.draw_set_transform(Vector2.ZERO)
	c.draw_multiline_string(f, Vector2(area.get_center().x - w * 0.5, b.position.y + 13 * k + f.get_ascent(fs)), head, HORIZONTAL_ALIGNMENT_CENTER, w, fs, -1, Color(UiLook.SNOW, head_a))


## Lower part, stacked upwards: network line, captions, hint, toasts. look turns sound positions into arrows.
func draw_bottom(c: CanvasItem, area: Rect2, k: float, eye: Vector3, look: Vector3) -> void:
	var y := area.end.y
	var px := 26.0 * k * lerpf(1.0, UiLook.text_scale, 0.8)
	var row := px * 1.72
	if net != "":
		y -= row
		UiHudDraw.caption(c, Rect2(area.position.x, y, area.size.x, row - 6 * k), net, Vector3.ZERO, px * 0.92)
	for i in range(captions.size() - 1, -1, -1):
		y -= row
		var d := Vector3.ZERO
		var p: Vector3 = captions[i][1]
		if p.is_finite():
			var to := p - eye
			var a := Vector2(look.x, look.z).angle_to(Vector2(to.x, to.z))
			d = Vector3(sin(a), 0, -cos(a))
		UiHudDraw.caption(c, Rect2(area.position.x, y, area.size.x, row - 6 * k), captions[i][0], d, px)
	if hint != "":
		var f := UiLook.font(600)
		var n := roundi(px)
		var w := minf(f.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x + row + 28 * k, area.size.x)
		y -= row * 1.25
		var b := Rect2(area.get_center().x - w * 0.5, y, w, row * 1.1)
		c.draw_style_box(UiLook.box(Color(UiLook.NIGHT, 0.86), UiLook.LAMP, 2, Vector4.ZERO, int(7 * k)), b)
		UiLook.draw_icon(c, "info", Rect2(b.position + Vector2(10 * k, (b.size.y - px * 1.2) * 0.5), Vector2(px, px) * 1.2), UiLook.LAMP)
		c.draw_string(f, Vector2(b.position.x + row, b.get_center().y + (f.get_ascent(n) - f.get_descent(n)) * 0.5), hint, HORIZONTAL_ALIGNMENT_LEFT, b.size.x - row - 8 * k, n, UiLook.SNOW)
	for i in range(toasts.size() - 1, -1, -1):
		y -= row * 1.05
		UiHudDraw.caption(c, Rect2(area.position.x, y, area.size.x, row - 6 * k), toasts[i][0], Vector3.ZERO, px)
