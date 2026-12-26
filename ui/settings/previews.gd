class_name UiPreviews
extends Control
## Small live demos for options that are hard to imagine from a sentence.

const KEYS := ["ctl/deadzone", "throw/release_threshold", "hud/opacity", "hud/scale", "hud/wrist", "hud/crosshair", "hud/crosshair_color",
	"access/colorblind", "access/text_scale", "access/captions", "vr/vignette", "vr/snap_angle", "ctl/fov", "net/color", "net/hat", "net/couch_layout",
	"ui/units", "shield/angle", "ctl/haptics_strength", "hud/hit_direction"]
const LIVE := ["ctl/deadzone", "throw/release_threshold"]

var key := ""
var stick := Vector2.ZERO
var grip := 0.0


static func make(k: String) -> UiPreviews:
	if k.begins_with("audio/") and k != "audio/voices":
		var a := UiPreviews.new()
		a.key = k
		return a
	if not k in KEYS:
		return null
	var p := UiPreviews.new()
	p.key = k
	p.custom_minimum_size = Vector2(0, 190)
	return p


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_process(key in LIVE)


func on_setting(k: String) -> void:
	if k != key:
		return
	if key.begins_with("audio/"):
		var bus: String = {"audio/sfx": "throw", "audio/announcer": "announce", "audio/ui": "click"}.get(key, "")
		if Game.audio and Game.audio.has_method("preview"):
			Game.audio.preview(key)
		elif bus == "click" or bus == "":
			UiKit.sound("click")
	elif key == "ctl/haptics_strength":
		for i in 2:
			UiVr.pulse(i, 0.6, 0.12)


func _process(_d: float) -> void:
	var s := Vector2.ZERO
	var g := 0.0
	for d in Input.get_connected_joypads():
		for st in 2:
			var v := Vector2(Input.get_joy_axis(d, JOY_AXIS_LEFT_X + st * 2), Input.get_joy_axis(d, JOY_AXIS_LEFT_Y + st * 2))
			if v.length() > s.length():
				s = v
	for h in 2:
		var t := UiVr.tracker(h)
		if t:
			var v: Variant = t.get_input("primary")
			if v is Vector2 and v.length() > s.length():
				s = Vector2(v.x, -v.y)
			var gv: Variant = t.get_input("grip")
			if gv is float:
				g = maxf(g, gv)
	if s.distance_to(stick) > 0.004 or absf(g - grip) > 0.004:
		stick = s
		grip = g
		queue_redraw()
		UiMenu.touch(self)


func _t(s: String, r: Rect2, col := UiLook.MIST, px := 24, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var f := UiLook.font(550)
	var n := mini(UiLook.fs(px), 34)
	draw_string(f, Vector2(r.position.x, r.position.y + (r.size.y + f.get_ascent(n) - f.get_descent(n)) * 0.5), s, align, r.size.x, n, col)


func _draw() -> void:
	if key.begins_with("audio/"):
		return
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(UiLook.box(UiLook.NIGHT, UiLook.LINE, 1, Vector4.ZERO, 5), r)
	var c := r.get_center()
	match key:
		"ctl/deadzone":
			var rad := 74.0
			var o := Vector2(size.x * 0.33, c.y)
			var dz: float = Settings.value(key)
			draw_circle(o, rad, UiLook.RAISED, true, -1, true)
			draw_circle(o, rad, UiLook.LINE, false, 2.0, true)
			draw_circle(o, rad * dz, Color(UiLook.EMBER, 0.35), true, -1, true)
			draw_circle(o, rad * dz, UiLook.EMBER, false, 2.0, true)
			var live := stick.length() > dz
			draw_circle(o + stick.limit_length() * rad, 9, UiLook.PINE if live else UiLook.SNOW, true, -1, true)
			_t("Moving" if live else "Ignored", Rect2(size.x * 0.6, c.y - 34, size.x * 0.38, 30), UiLook.PINE if live else UiLook.EMBER)
			_t("%d%%" % roundi(stick.length() * 100), Rect2(size.x * 0.6, c.y + 2, size.x * 0.38, 30))
		"throw/release_threshold":
			var th: float = Settings.value(key)
			var b := Rect2(24, c.y - 12, size.x - 48, 24)
			draw_rect(b, UiLook.RAISED)
			draw_rect(Rect2(b.position, Vector2(b.size.x * grip, 24)), UiLook.PINE if grip > th else UiLook.EMBER)
			var x := b.position.x + b.size.x * th
			draw_line(Vector2(x, b.position.y - 12), Vector2(x, b.end.y + 12), UiLook.SNOW, 3)
			_t("Let go" if grip <= th else "Holding", Rect2(24, 22, size.x - 48, 30), UiLook.SNOW)
			_t("Squeeze to test", Rect2(24, b.end.y + 20, size.x - 48, 30))
		"hud/opacity", "hud/scale", "hud/wrist":
			var k: float = Settings.value("hud/scale")
			UiHudDraw.watch_face(self, c, 62.0 * minf(k, 1.35), UiHudDraw.SAMPLE, Settings.value("hud/opacity") if int(Settings.value("hud/wrist")) != 2 else 0.15)
		"hud/crosshair", "hud/crosshair_color":
			draw_rect(Rect2(1, 1, size.x * 0.5 - 1, size.y - 2), Color("dfe8f2"))
			if Settings.value("hud/crosshair"):
				for i in 2:
					UiHudDraw.crosshair(self, Vector2(size.x * (0.25 + 0.5 * i), c.y), 1.4, Settings.value("hud/crosshair_color"), 0.6 * i)
		"access/colorblind":
			var row := size.y / 4.0
			for i in 4:
				var y := row * i
				if i == int(Settings.value(key)):
					draw_rect(Rect2(2, y + 2, size.x - 4, row - 4), UiLook.ENAMEL)
				for t in [1, 2]:
					var q := Rect2(20 + (t - 1) * 46, y + row * 0.5 - 15, 30, 30)
					UiLook.draw_icon(self, UiLook.TEAM_ICONS[t], q.grow(4), Color(1, 1, 1, 0.55))
					UiLook.draw_icon(self, UiLook.TEAM_ICONS[t], q, UiLook.TEAM_SETS[i][t])
				_t("%s, %s" % [UiLook.TEAM_NAMES[i][1], UiLook.TEAM_NAMES[i][2].to_lower()], Rect2(122, y, size.x - 130, row), UiLook.SNOW, 24, HORIZONTAL_ALIGNMENT_LEFT)
		"access/text_scale":
			var f := UiLook.font(550)
			var n := roundi(26 * float(Settings.value(key)))
			draw_string(f, Vector2(18, c.y + n * 0.35), "Snow falls softly", HORIZONTAL_ALIGNMENT_CENTER, size.x - 36, n, UiLook.SNOW)
		"access/captions":
			UiHudDraw.caption(self, Rect2(14, c.y - 24, size.x - 28, 48), "Church bell", Vector3(1, 0, 0), 26, Settings.value(key))
		"vr/vignette":
			var lv := int(Settings.value(key))
			draw_rect(r.grow(-1), Color("6f8fb8"))
			draw_rect(Rect2(1, size.y * 0.6, size.x - 2, size.y * 0.4 - 1), Color("dfe8f2"))
			if lv > 0:
				for i in 26:
					var rr := size.x * (0.60 - 0.075 * lv) + i * 7.0
					draw_arc(c, rr, 0, TAU, 48, Color(0, 0, 0, minf(1.0, i / 12.0)), 8.0)
				draw_style_box(_frame(), r)
		"vr/snap_angle":
			var a := deg_to_rad(float([22.5, 30.0, 45.0, 60.0, 90.0][int(Settings.value(key))]))
			var o := Vector2(c.x, size.y - 26)
			for i in range(-4, 5):
				if absf(a * i) <= PI * 0.5 + 0.01:
					draw_line(o, o + Vector2.UP.rotated(a * i) * 140, UiLook.LAMP if i == 1 else UiLook.LINE, 4 if i == 1 else 2, true)
			draw_arc(o, 84, -PI * 0.5, -PI * 0.5 + a, 24, UiLook.LAMP, 3, true)
			draw_circle(o, 9, UiLook.SNOW, true, -1, true)
		"ctl/fov":
			var a := deg_to_rad(float(Settings.value(key))) * 0.5
			var o := Vector2(c.x, size.y - 20)
			var pts := PackedVector2Array([o])
			for i in 21:
				pts.append(o + Vector2.UP.rotated(lerpf(-a, a, i / 20.0)) * 140)
			draw_colored_polygon(pts, Color(UiLook.ICE, 0.35))
			draw_circle(o, 9, UiLook.SNOW, true, -1, true)
		"net/color", "net/hat":
			var col: Color = Settings.value("net/color")
			draw_circle(Vector2(c.x, c.y + 6), 34, Color("e8c4a6"), true, -1, true)
			draw_style_box(UiLook.box(col, Color.TRANSPARENT, 0, Vector4.ZERO, 34), Rect2(c.x - 62, c.y + 46, 124, 80))
			draw_rect(Rect2(1, size.y, size.x, 0), UiLook.NIGHT)
			var h := int(Settings.value("net/hat"))
			if h > 0:
				UiLook.draw_icon(self, ["", "hat_bobble", "hat_ushanka", "hat_top", "hat_phones"][h], Rect2(c.x - 44, c.y - 88 + (28 if h == 4 else 0), 88, 88), UiLook.SNOW)
		"net/couch_layout":
			var q := Rect2(c.x - 110, c.y - 62, 220, 124)
			var side := int(Settings.value(key)) == 0
			for i in 2:
				var p := Rect2(q.position + (Vector2(111 * i, 0) if side else Vector2(0, 63 * i)), Vector2(109, 124) if side else Vector2(220, 61))
				draw_rect(p, UiLook.ENAMEL)
				_t(str(i + 1), p, UiLook.SNOW, 28)
		"ui/units":
			_t("Fastest throw", Rect2(0, c.y - 46, size.x, 36))
			_t(UiFormat.speed(21.4), Rect2(0, c.y - 8, size.x, 44), UiLook.SNOW, 34)
		"shield/angle":
			draw_line(Vector2(c.x - 90, c.y + 30), Vector2(c.x + 50, c.y + 10), Color("e8c4a6"), 22, true)
			var d := Vector2.UP.rotated(deg_to_rad(float(Settings.value(key)) - 8.0))
			draw_line(c - d * 62 + Vector2(10, 0), c + d * 62 + Vector2(10, 0), UiLook.ICE, 9, true)
		"ctl/haptics_strength":
			var a: float = Settings.value(key)
			var pts := PackedVector2Array()
			for i in 121:
				var x := i / 120.0
				pts.append(Vector2(20 + x * (size.x - 40), c.y + sin(x * 60.0) * 60.0 * a * exp(-x * 2.5)))
			draw_polyline(pts, UiLook.LAMP, 3, true)
		"hud/hit_direction":
			draw_rect(r.grow(-1), Color("35507c"))
			if Settings.value(key):
				for i in 14:
					draw_arc(c, size.x * 0.40 + i * 5, -0.75, 0.75, 30, Color(0.9, 0.96, 1.0, i / 15.0), 6)
			draw_style_box(_frame(), r)


func _frame() -> StyleBoxFlat:
	var b := UiLook.box(Color.TRANSPARENT, UiLook.LINE, 1, Vector4.ZERO, 5)
	b.draw_center = false
	return b
