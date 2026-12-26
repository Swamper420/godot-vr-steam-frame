class_name UiHudDraw
extends RefCounted
## Shared drawing for the watch, the floating display, the flat HUD and the settings previews.
## State keys: health 0..100, ammo, ammo_max, special (Defs.Ball), shield 0..1, held (Defs.Power or -1),
## effects [[power, seconds, share]], score, wave, left (snowmen), time (s or -1), lives (-1), mode, respawn.

const SAMPLE := {health = 72, ammo = 4, ammo_max = 6, special = 0, special_n = 0, shield = 0.8, held = -1, effects = [], score = 340, wave = 3, left = 5, time = -1, lives = 2, mode = 0, respawn = -1}
const BALL_TINT := [Color("f3f7fc"), Color("9fdcff"), Color("dfe9f5"), Color("cfe0ff"), Color("ffd07a"), Color("ff9a7a"), Color("9fc4c9")]


static func health_ink(h: float) -> Color:
	return UiLook.EMBER if h <= 25.0 else (UiLook.LAMP if h <= 50.0 else UiLook.SNOW)


static func str_c(c: CanvasItem, s: String, center: Vector2, px: float, col: Color, weight := 650, max_w := 0.0) -> void:
	var f := UiLook.font(weight)
	var n := maxi(8, roundi(px))
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	if max_w > 0.0 and w > max_w:
		n = maxi(8, int(n * max_w / w))
		w = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	c.draw_string(f, Vector2(center.x - w * 0.5, center.y + (f.get_ascent(n) - f.get_descent(n)) * 0.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, n, col)


static func icon_c(c: CanvasItem, n: String, center: Vector2, px: float, col := Color.WHITE) -> void:
	UiLook.draw_icon(c, n, Rect2(center - Vector2(px, px) * 0.5, Vector2(px, px)), col)


static func power_icon(c: CanvasItem, power: int, center: Vector2, px: float, a := 1.0) -> void:
	var t: Texture2D = null
	var col := Color.WHITE
	if Game.powerups and Game.powerups.has_method("info"):
		var i: Dictionary = Game.powerups.info(power)
		t = i.get("icon")
	if t:
		c.draw_texture_rect(t, Rect2(center - Vector2(px, px) * 0.5, Vector2(px, px)), false, Color(col, a))
	else:
		icon_c(c, "gift", center, px, Color(UiLook.LAMP, a))


static func pips(c: CanvasItem, center: Vector2, n: int, of: int, r: float, gap: float, tint: Color, a := 1.0) -> void:
	of = maxi(of, n)
	if of > 8: # too many to count at a glance
		c.draw_circle(center - Vector2(r * 2.4, 0), r * 1.3, Color(tint, a), true, -1, true)
		str_c(c, str(n), center + Vector2(r * 1.8, 0), r * 4.2, Color(UiLook.SNOW, a))
		return
	for i in of:
		var p := center + Vector2((i - (of - 1) * 0.5) * (r * 2 + gap), 0)
		if i < n:
			c.draw_circle(p, r, Color(tint, a), true, -1, true)
		else:
			c.draw_circle(p, r * 0.8, Color(UiLook.MIST, a * 0.55), false, r * 0.28, true)


## Round display of the wrist watch. r = radius in px.
static func watch_face(c: CanvasItem, o: Vector2, r: float, s: Dictionary, a := 1.0) -> void:
	var k := r / 100.0
	var ts := clampf(UiLook.text_scale, 0.9, 1.25)
	c.draw_circle(o, r, Color(0.012, 0.022, 0.045, 1.0), true, -1, true)
	# health: 20 segments, open at the bottom
	var h := clampf(s.health, 0.0, 100.0)
	var ink := health_ink(h)
	var n := 20
	for i in n:
		var a0 := deg_to_rad(135.0 + i * 13.5 + 1.6)
		var on := h > i * 100.0 / n + 0.01
		c.draw_arc(o, r * 0.90, a0, a0 + deg_to_rad(10.3), 6, Color(ink, a) if on else Color(UiLook.LINE, a * 0.55), r * 0.105, true)
	if s.get("respawn", -1.0) >= 0.0:
		icon_c(c, "ko", o + Vector2(0, -34) * k, 40 * k, Color(UiLook.EMBER, a))
		str_c(c, str(ceili(s.respawn)), o + Vector2(0, 20) * k, 74 * k, Color(UiLook.SNOW, a))
		return
	# top: where the match is
	var top := ""
	if int(s.wave) > 0:
		top = "Wave %d" % s.wave
	elif s.time >= 0:
		top = UiFormat.clock(s.time)
	str_c(c, top, o + Vector2(0, -52) * k, 25 * k * ts, Color(UiLook.LAMP, a), 650, 112 * k)
	# middle: health
	str_c(c, str(ceili(h)), o + Vector2(0, -10) * k, 62 * k, Color(ink, a), 700)
	# snowballs
	if s.get("special_n", 0) > 0:
		c.draw_circle(o + Vector2(-17, 32) * k, 10 * k, Color(BALL_TINT[clampi(s.special, 0, 6)], a), true, -1, true)
		str_c(c, str(s.special_n), o + Vector2(13, 32) * k, 28 * k, Color(UiLook.SNOW, a), 700)
	else:
		pips(c, o + Vector2(0, 32) * k, s.ammo, s.ammo_max, 6.6 * k, 4.0 * k, UiLook.SNOW, a)
	# bottom: score (or lives)
	var low := str(s.score)
	str_c(c, low, o + Vector2(0, 60) * k, 25 * k * ts, Color(UiLook.MIST, a), 650, 80 * k)
	if s.lives >= 0:
		for i in mini(s.lives, 5):
			icon_c(c, "heart", o + Vector2((i - (mini(s.lives, 5) - 1) * 0.5) * 15.0, 84) * k, 13 * k, Color(UiLook.EMBER, a))
	# right: running effect, left: powerup in reserve
	if s.effects.size():
		var e: Array = s.effects[0]
		var p := o + Vector2(60, -12) * k
		c.draw_arc(p, 18 * k, -PI * 0.5, -PI * 0.5 + TAU * clampf(e[2], 0.0, 1.0), 24, Color(UiLook.LAMP, a), 4 * k, true)
		power_icon(c, e[0], p, 25 * k, a)
	if s.held >= 0:
		power_icon(c, s.held, o + Vector2(-60, -12) * k, 30 * k, a)


## Wide version for the floating display and tests: 640 x 200 units.
static func strip(c: CanvasItem, r: Rect2, s: Dictionary, a := 1.0) -> void:
	c.draw_style_box(UiLook.box(Color(UiLook.NIGHT, 0.72 * a), Color(UiLook.LINE, a), 2, Vector4.ZERO, 12), r)
	var o := r.position
	var u := r.size.y / 200.0
	var ink := health_ink(s.health)
	icon_c(c, "heart", o + Vector2(44, 56) * u, 52 * u, Color(ink, a))
	str_c(c, str(ceili(s.health)), o + Vector2(124, 56) * u, 66 * u, Color(ink, a), 700)
	var b := Rect2(o + Vector2(200, 42) * u, Vector2(270, 28) * u)
	c.draw_style_box(UiLook.box(Color(UiLook.LINE, 0.5 * a), Color.TRANSPARENT, 0, Vector4.ZERO, int(14 * u)), b)
	if s.health > 0:
		c.draw_style_box(UiLook.box(Color(ink, a), Color.TRANSPARENT, 0, Vector4.ZERO, int(14 * u)), Rect2(b.position, Vector2(maxf(b.size.y, b.size.x * s.health / 100.0), b.size.y)))
	if s.get("special_n", 0) > 0:
		c.draw_circle(o + Vector2(56, 142) * u, 20 * u, Color(BALL_TINT[clampi(s.special, 0, 6)], a), true, -1, true)
		str_c(c, str(s.special_n), o + Vector2(112, 142) * u, 50 * u, Color(UiLook.SNOW, a), 700)
	else:
		pips(c, o + Vector2(150, 142) * u, s.ammo, s.ammo_max, 14 * u, 9 * u, UiLook.SNOW, a)
	var top := "Wave %d" % s.wave if int(s.wave) > 0 else (UiFormat.clock(s.time) if s.time >= 0 else "")
	str_c(c, top, o + Vector2(545, 56) * u, 40 * u, Color(UiLook.LAMP, a), 650, 170 * u)
	str_c(c, str(s.score), o + Vector2(545, 142) * u, 46 * u, Color(UiLook.SNOW, a), 650, 170 * u)
	if s.held >= 0:
		power_icon(c, s.held, o + Vector2(330, 142) * u, 58 * u, a)
	if s.effects.size():
		var p := o + Vector2(420, 142) * u
		c.draw_arc(p, 34 * u, -PI * 0.5, -PI * 0.5 + TAU * clampf(s.effects[0][2], 0, 1), 32, Color(UiLook.LAMP, a), 6 * u, true)
		power_icon(c, s.effects[0][0], p, 46 * u, a)


static func crosshair(c: CanvasItem, o: Vector2, k: float, col: Color, charge := 0.0) -> void:
	var dark := Color(0, 0, 0, col.a * 0.55)
	var gap := lerpf(9.0, 4.0, charge) * k
	for pass_ in 2:
		var w := (4.5 if pass_ == 0 else 2.2) * k
		var ink := dark if pass_ == 0 else col
		for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			c.draw_line(o + d * gap, o + d * (gap + 8.0 * k), ink, w, true)
		c.draw_circle(o, w * 0.55, ink, true, -1, true)
	if charge > 0.01:
		c.draw_arc(o, 24 * k, -PI * 0.5, -PI * 0.5 + TAU, 40, Color(0, 0, 0, 0.4), 5 * k, true)
		c.draw_arc(o, 24 * k, -PI * 0.5, -PI * 0.5 + TAU * charge, 40, UiLook.LAMP if charge >= 0.99 else col, 3.4 * k, true)


## "Church bell" with a small arrow for where it came from. dir is relative to the view: x right, z back.
static func caption(c: CanvasItem, r: Rect2, text: String, dir: Vector3, px: float, on := true) -> void:
	var a := 1.0 if on else 0.35
	var f := UiLook.font(600)
	var n := roundi(px)
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x
	var aw := r.size.y if Vector2(dir.x, dir.z).length() > 0.05 else 0.0
	var w := tw + 32 + aw
	var b := Rect2(r.get_center().x - w * 0.5, r.position.y, w, r.size.y)
	c.draw_style_box(UiLook.box(Color(0.01, 0.02, 0.04, 0.82 * a), Color.TRANSPARENT, 0, Vector4.ZERO, 6), b)
	c.draw_string(f, Vector2(b.position.x + 16, b.get_center().y + (f.get_ascent(n) - f.get_descent(n)) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, n, Color(UiLook.SNOW, a))
	if aw > 0.0:
		var p := Vector2(b.end.x - aw * 0.55, b.get_center().y)
		c.draw_set_transform(p, atan2(dir.x, -dir.z))
		UiLook.draw_icon(c, "arrow", Rect2(Vector2(-1, -1) * aw * 0.28, Vector2(2, 2) * aw * 0.28), Color(UiLook.LAMP, a))
		c.draw_set_transform(Vector2.ZERO)
