class_name UiWorldTags
extends Node3D
## Player names, snowman health and damage numbers: one MultiMesh, one atlas, one draw call.
## Depth-tested, so walls hide them.

const CAP := 160
const STRIDE := 20
const AT := Vector2i(1024, 512)
const NAME_CELL := Vector2(512, 64)
const DIGIT := Vector2(44, 72)
const NAMES := 12

var mm: MultiMesh
var mmi: MultiMeshInstance3D
var atlas: SubViewport
var painter: Control
var names := {}               # pid -> cell
var cells: Array = []          # cell -> {text, color, icon}
var widths: PackedFloat32Array = []
var numbers: Array = []        # {pos, vel, value, age, big}
var bars := {}                 # snowman id -> {pos, hp, max, lag, t, h}
var buf := PackedFloat32Array()
var count := 0
var _was := 0
var _sig := ""


func _ready() -> void:
	top_level = true
	atlas = SubViewport.new()
	atlas.size = AT
	atlas.transparent_bg = true
	atlas.disable_3d = true
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(atlas)
	painter = Control.new()
	painter.size = AT
	painter.draw.connect(_paint)
	atlas.add_child(painter)
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = q
	mm.instance_count = CAP
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-2000, -500, -2000), Vector3(4000, 1000, 4000))
	mmi = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var m := ShaderMaterial.new()
	m.shader = preload("res://ui/hud/tags.gdshader")
	m.set_shader_parameter("atlas", atlas.get_texture())
	m.render_priority = 10
	mmi.material_override = m
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visible = false
	add_child(mmi)
	buf.resize(CAP * STRIDE)
	Events.snowman_hit.connect(_on_snowman_hit)
	Events.snowman_died.connect(func(i: Dictionary) -> void: bars.erase(i.get("id", 0)))
	Events.player_damaged.connect(func(i: Dictionary) -> void:
		if _is_local(i.get("source", 0)) and not _is_local(i.get("pid", 0)):
			_number(i.get("pos", Vector3.ZERO), i.get("amount", 0.0), i.get("headshot", false)))
	Settings.changed.connect(func(k: String, _v: Variant) -> void:
		if k in ["access/colorblind", "access/text_scale", "hud/scale"]: _sig = "")


func clear() -> void:
	bars.clear()
	numbers.clear()


func _is_local(id: int) -> bool:
	return Net.roster.has(id) and Net.roster[id].get("peer", 1) == Net.my_peer() and Net.roster[id].get("kind", 0) != Defs.Kind.BOT


func _on_snowman_hit(i: Dictionary) -> void:
	var id: int = i.get("id", 0)
	var hp: float = i.get("health", 0.0)
	var amount: float = i.get("amount", 0.0)
	var b: Dictionary = bars.get(id, {})
	if b.is_empty():
		var mx := 0.0
		var n: Object = Game.snowmen.get_snowman(id) if Game.snowmen and Game.snowmen.has_method("get_snowman") else null
		if n and "max_health" in n:
			mx = n.max_health
		b = {hp = hp + amount, max = maxf(mx, hp + amount), lag = 1.0, pos = i.get("pos", Vector3.ZERO), h = 1.9}
		bars[id] = b
	b.hp = hp
	b.t = 0.0
	if hp <= 0.0:
		bars.erase(id)
	if _is_local(i.get("source", 0)):
		_number(i.get("pos", Vector3.ZERO), amount, i.get("zone", "") == "head")


func _number(pos: Vector3, value: float, big: bool) -> void:
	if value < 0.5 or not Settings.value("hud/damage_numbers"):
		return
	if numbers.size() >= 14:
		numbers.pop_front()
	numbers.append({pos = pos + Vector3.UP * 0.15, vel = Vector3(randf_range(-0.35, 0.35), 1.5, randf_range(-0.35, 0.35)), digits = str(roundi(value)), age = 0.0, big = big})


## Text lives in the atlas; repaint only when somebody joins, leaves or changes side.
func _names() -> void:
	var teams: bool = Game.match_ctl and Game.match_ctl.get("cfg") is Dictionary and Game.match_ctl.cfg.get("teams", false)
	var s := str(teams)
	for pid in Net.roster:
		var e: Dictionary = Net.roster[pid]
		s += "|%d%s%d%s" % [pid, e.get("name", ""), e.get("team", 0), e.get("color", "")]
	if s == _sig:
		return
	_sig = s
	names.clear()
	cells.clear()
	widths.clear()
	for pid in Net.roster:
		if cells.size() >= NAMES:
			break
		var e: Dictionary = Net.roster[pid]
		var t := int(e.get("team", 0)) if teams else 0
		names[pid] = cells.size()
		var w := UiLook.font(700).get_string_size(str(e.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x + (46.0 if t else 0.0) + 16.0
		cells.append({text = str(e.get("name", "")), team = t})
		widths.append(minf(w, NAME_CELL.x))
	painter.queue_redraw()
	atlas.render_target_update_mode = SubViewport.UPDATE_ONCE


func _paint() -> void:
	var f := UiLook.font(700)
	for i in cells.size():
		var o := Vector2((i % 2) * NAME_CELL.x, (i / 2) * NAME_CELL.y)
		var x := (NAME_CELL.x - widths[i]) * 0.5 + 8.0
		var c: Dictionary = cells[i]
		if c.team > 0:
			var r := Rect2(o + Vector2(x - 2, 14), Vector2(38, 38))
			UiLook.draw_icon(painter, UiLook.TEAM_ICONS[c.team], r.grow(6), Color(0.0, 0.02, 0.06, 0.85))
			UiLook.draw_icon(painter, UiLook.TEAM_ICONS[c.team], r, UiScoreboard.team_ink(c.team))
			x += 42.0
		painter.draw_string_outline(f, o + Vector2(x, 46), c.text, HORIZONTAL_ALIGNMENT_LEFT, NAME_CELL.x - 16, 40, 12, Color(0.0, 0.02, 0.06, 0.8))
		painter.draw_string(f, o + Vector2(x, 46), c.text, HORIZONTAL_ALIGNMENT_LEFT, NAME_CELL.x - 16, 40, Color.WHITE)
	for d in 10:
		var o := Vector2(d * DIGIT.x + 6, 400 + 58)
		painter.draw_string_outline(f, o, str(d), HORIZONTAL_ALIGNMENT_LEFT, -1, 60, 14, Color(0.0, 0.02, 0.06, 0.85))
		painter.draw_string(f, o, str(d), HORIZONTAL_ALIGNMENT_LEFT, -1, 60, Color.WHITE)


func _put(pos: Vector3, w: float, h: float, ox: float, oy: float, mode: float, col: Color, a: float, c0: float, c1: float, c2: float, c3: float) -> void:
	if count >= CAP:
		return
	var i := count * STRIDE
	buf[i] = w; buf[i + 1] = 0.0; buf[i + 2] = ox; buf[i + 3] = pos.x
	buf[i + 4] = 0.0; buf[i + 5] = h; buf[i + 6] = oy; buf[i + 7] = pos.y
	buf[i + 8] = 0.0; buf[i + 9] = 0.0; buf[i + 10] = mode; buf[i + 11] = pos.z
	buf[i + 12] = col.r; buf[i + 13] = col.g; buf[i + 14] = col.b; buf[i + 15] = a
	buf[i + 16] = c0; buf[i + 17] = c1; buf[i + 18] = c2; buf[i + 19] = c3
	count += 1


func update(delta: float, scale_: float, opacity: float) -> void:
	count = 0
	if Settings.value("hud/nameplates") and Game.players and Game.players.has_method("all"):
		_names()
		for p: Node in Game.players.all():
			if not p.alive or not names.has(p.pid) or (p.is_local and Game.players.local_players().size() == 1):
				continue
			var i: int = names[p.pid]
			var u := (i % 2) * 0.5 + (0.5 - widths[i] / AT.x) * 0.5
			var v := float(i / 2) * NAME_CELL.y / AT.y
			var h := 0.17 * scale_
			_put(p.head_position() + Vector3(0, 0.36, 0), h * widths[i] / NAME_CELL.y, h, 0, h * 0.5, 0.0, Color.WHITE, opacity, u, v, u + widths[i] / AT.x, v + NAME_CELL.y / AT.y)
			if p.health < 99.5 and not _rival(p): # friends show how they are doing
				_put(p.head_position() + Vector3(0, 0.36, 0), 0.42 * scale_, 0.055 * scale_, 0, -0.03, 1.0, UiHudDraw.health_ink(p.health), opacity, p.health / 100.0, p.health / 100.0, 7.6, 0)
	if bars.size() and Settings.value("hud/health_bars"):
		for id: int in bars.keys():
			var b: Dictionary = bars[id]
			b.t += delta
			if b.t > 6.0:
				bars.erase(id)
				continue
			var n: Object = Game.snowmen.get_snowman(id) if Game.snowmen and Game.snowmen.has_method("get_snowman") else null
			if n:
				if n.has_method("head_position"):
					b.pos = n.head_position()
					b.h = 0.42
				elif n is Node3D:
					b.pos = n.global_position
			var f := clampf(b.hp / b.max, 0.0, 1.0)
			b.lag = move_toward(b.lag, f, delta * (0.05 if b.t < 0.35 else 0.9))
			var a := opacity * clampf((6.0 - b.t) * 1.5, 0.0, 1.0)
			_put(b.pos + Vector3(0, b.h, 0), 0.62 * scale_, 0.075 * scale_, 0, 0, 1.0, UiLook.SNOW, a, f, b.lag, 8.3, 0)
	var k := 0
	while k < numbers.size():
		var m: Dictionary = numbers[k]
		m.age += delta
		if m.age > 0.95:
			numbers.remove_at(k)
			continue
		k += 1
		m.pos += m.vel * delta
		m.vel *= 1.0 - 3.0 * delta
		var h := (0.30 if m.big else 0.2) * scale_ * (1.0 + 0.5 * maxf(0.0, 1.0 - m.age * 8.0))
		var w := h * DIGIT.x / DIGIT.y
		var s: String = m.digits
		var a := opacity * clampf((0.95 - m.age) * 4.0, 0.0, 1.0)
		for j in s.length():
			var d := s.unicode_at(j) - 48
			_put(m.pos, w, h, (j - (s.length() - 1) * 0.5) * w * 0.86, 0, 0.0, UiLook.LAMP if m.big else Color.WHITE, a,
				d * DIGIT.x / AT.x, 400.0 / AT.y, (d + 1) * DIGIT.x / AT.x, (400.0 + DIGIT.y) / AT.y)
	if count > 0:
		mm.buffer = buf
	if count != _was:
		_was = count
		mm.visible_instance_count = count
		mmi.visible = count > 0


func _rival(p: Node) -> bool:
	var c: Variant = Game.match_ctl.get("cfg") if Game.match_ctl else null
	if not c is Dictionary or not c.get("pvp", false):
		return false
	if not c.get("teams", false):
		return true
	for q: Node in Game.players.local_players():
		if q.team == p.team:
			return false
	return true
