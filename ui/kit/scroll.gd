class_name UiScroll
extends ScrollContainer
## Vertical scroll area: keeps the focused control comfortably inside the view and glides there.

var _target := -1.0


func _init() -> void:
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	follow_focus = false
	set_process(false)


func _ready() -> void:
	get_viewport().gui_focus_changed.connect(_on_focus)


func _on_focus(c: Control) -> void:
	await get_tree().process_frame # let a freshly opened page lay itself out first
	if not is_instance_valid(c) or not c.has_focus() or size.y < 20.0:
		return
	if not is_visible_in_tree() or not is_ancestor_of(c) or c is ScrollBar:
		return
	var y := c.get_global_rect().position.y - global_position.y + scroll_vertical
	var pad := minf(90.0, size.y * 0.2)
	var lo := y + c.size.y + pad - size.y
	var hi := y - pad
	var cur := _target if _target >= 0.0 else float(scroll_vertical)
	var want := cur
	if cur < lo:
		want = lo
	elif cur > hi:
		want = hi
	if absf(want - cur) > 1.0:
		glide(want)


func glide(to: float) -> void:
	_target = clampf(to, 0.0, maxf(0.0, get_v_scroll_bar().max_value - size.y))
	if UiLook.reduce_motion or not is_visible_in_tree():
		scroll_vertical = roundi(_target)
		_target = -1.0
		return
	set_process(true)


func nudge(px: float) -> void:
	_target = -1.0
	set_process(false)
	scroll_vertical += roundi(px)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		_target = -1.0
		set_process(false)


func _process(delta: float) -> void:
	var cur := lerpf(scroll_vertical, _target, 1.0 - exp(-18.0 * delta))
	if absf(cur - _target) < 1.5:
		scroll_vertical = roundi(_target)
		_target = -1.0
		set_process(false)
	else:
		scroll_vertical = roundi(cur + signf(_target - cur) * 0.5)
	UiMenu.touch(self)
