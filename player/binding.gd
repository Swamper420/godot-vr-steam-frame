extends RefCounted
## Turns ctl/* binding strings into state: "key:W", "mouse:1", "pad:a", and for VR "ax_button:turn".
## Physical key positions are used so WASD works on AZERTY keyboards too.

static var _cache := {}


static func pressed(bind: String, device := 0) -> bool:
	var c: Array = _parse(bind)
	match c[0]:
		0: return Input.is_physical_key_pressed(c[1]) or (c[1] == KEY_CTRL and Input.is_key_pressed(KEY_CTRL))
		1: return Input.is_mouse_button_pressed(c[1])
		2: return Input.is_joy_button_pressed(device, c[1])
	return false


static func _parse(b: String) -> Array:
	if _cache.has(b):
		return _cache[b]
	var kind := b.get_slice(":", 0); var v := b.get_slice(":", 1); var r := [-1, 0]
	match kind:
		"key": r = [0, OS.find_keycode_from_string(v)]
		"mouse": r = [1, int(v)]
		"pad": r = [2, int(v)]
	_cache[b] = r
	return r


## VR: [action, hand role] where role is "move", "turn", "left", "right" or "any".
static func vr(bind: String) -> PackedStringArray:
	return PackedStringArray([bind.get_slice(":", 0), bind.get_slice(":", 1) if bind.contains(":") else "any"])
