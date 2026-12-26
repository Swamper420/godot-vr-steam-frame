extends UiPage
## Loading: the progress bar is a snowball that grows as it rolls.

var title_l: Label
var about: Label
var tip: Label
var bar: Control
var shown := 0.0
var target := 0.0
var known := false
var step_l: Label
var _tip_t := 0.0


func build() -> void:
	title_l = UiKit.label("", "Big", true, HORIZONTAL_ALIGNMENT_CENTER)
	about = UiKit.label("", "Dim", true, HORIZONTAL_ALIGNMENT_CENTER)
	step_l = UiKit.label("Building the city", "Strong", false, HORIZONTAL_ALIGNMENT_CENTER)
	tip = UiKit.label("", "Body", true, HORIZONTAL_ALIGNMENT_CENTER)
	bar = Control.new()
	bar.custom_minimum_size = Vector2(0, 110)
	bar.draw.connect(_draw_bar)
	var v := UiKit.vbox([UiKit.spring(), title_l, about, UiKit.gap(34), bar, step_l, UiKit.gap(40), tip, UiKit.spring()], 14)
	var m := UiKit.margin(v, 280, 40, 280, 60)
	m.set_anchors_preset(PRESET_FULL_RECT)
	add_child(m)
	Events.match_state.connect(func(s: String, i: Dictionary) -> void:
		if s == "loading" and i.has("progress"): set_progress(i.progress, i.get("text", "")))


func enter(_a: Dictionary) -> void:
	var cfg: Dictionary = Game.match_ctl.cfg if Game.match_ctl and Game.match_ctl.get("cfg") is Dictionary else {}
	var m := clampi(int(cfg.get("mode", Settings.value("match/mode"))), 0, 5)
	title_l.text = Defs.MODE_NAMES[m]
	about.text = "%s. City number %s." % [UiModes.difficulty_name(clampi(int(cfg.get("difficulty", 1)), 0, 4)), cfg.get("seed", "unknown")] if cfg.has("seed") else UiModes.SHORT[m]
	shown = 0.0
	target = 0.0
	known = false
	_next_tip()


func _next_tip() -> void:
	_tip_t = 0.0
	var i: int = (int(tip.get_meta("i", randi() % UiModes.TIPS.size())) + 1) % UiModes.TIPS.size()
	tip.set_meta("i", i)
	tip.text = UiModes.TIPS[i]


func set_progress(p: float, text := "") -> void:
	known = true
	target = clampf(p, 0.0, 1.0)
	if text != "":
		step_l.text = text


func _process(d: float) -> void:
	if not is_visible_in_tree():
		return
	_tip_t += d
	if _tip_t > 7.0:
		_next_tip()
	var w: Variant = null
	if Game.world and Game.world.has_method("progress"):
		w = Game.world.progress()
	elif Game.world:
		w = Game.world.get("progress")
	if w is float:
		set_progress(w)
	if not known: # nobody reports progress: approach the end without ever claiming to be there
		target = 1.0 - exp(-(Time.get_ticks_msec() - _start()) / 6000.0) * 1.0
		target = minf(target, 0.95)
	shown = move_toward(lerpf(shown, target, 1.0 - exp(-5.0 * d)), target, d * 0.05)
	bar.queue_redraw()
	UiMenu.touch(self)


func _start() -> int:
	if shown == 0.0 or not has_meta("t0"):
		set_meta("t0", Time.get_ticks_msec())
	return get_meta("t0")


func _draw_bar() -> void:
	var w := bar.size.x
	var y := 86.0
	var r := lerpf(13.0, 36.0, shown)
	var x := lerpf(20.0, w - 40.0, shown)
	# untouched snow ahead, pressed track behind
	bar.draw_line(Vector2(0, y), Vector2(w, y), Color(UiLook.LINE, 0.9), 4.0, true)
	bar.draw_line(Vector2(0, y), Vector2(x, y), UiLook.ICE, 6.0, true)
	var c := Vector2(x, y - r + 2.0)
	bar.draw_circle(c + Vector2(0, 2), r, Color(0, 0, 0, 0.35), true, -1, true)
	bar.draw_circle(c, r, Color("d5e2f2"), true, -1, true)
	bar.draw_circle(c + Vector2(-r, -r) * 0.16, r * 0.8, Color("f6f9fd"), true, -1, true)
	var a := x / maxf(r, 1.0)
	for i in 5: # crumbs turn with the ball
		var q := Vector2.from_angle(a + i * 1.257) * r * (0.45 + 0.09 * (i % 3))
		bar.draw_circle(c + q, r * 0.09, Color("b3c7e0"), true, -1, true)


func hints() -> Array:
	return []


func on_back() -> bool:
	return true
