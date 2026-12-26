class_name UiFormat
extends RefCounted
## Turns setting values, bindings and statistics into plain words.

const ZERO := {"match/time_limit": "None", "match/score_limit": "None", "match/lives": "Unlimited", "perf/desktop_fps": "No cap",
	"match/seed": "Random", "match/respawn": "None", "net/couch_players": "None", "throw/pouch_size": "No pouch"}
const VR_BUTTONS := {"trigger_click": "Trigger", "trigger": "Trigger", "grip_click": "Grip", "grip": "Grip", "ax_button": "A / X", "by_button": "B / Y",
	"primary_click": "Stick click", "secondary_click": "Trackpad click", "menu_button": "Menu", "select_button": "Select"}
const PAD_BUTTONS := {0: "A", 1: "B", 2: "X", 3: "Y", 4: "View", 6: "Menu", 7: "Left stick click", 8: "Right stick click",
	9: "Left shoulder", 10: "Right shoulder", 11: "D-pad up", 12: "D-pad down", 13: "D-pad left", 14: "D-pad right"}
const MOUSE := {1: "Left mouse", 2: "Right mouse", 3: "Middle mouse", 4: "Wheel up", 5: "Wheel down", 8: "Mouse 4", 9: "Mouse 5"}


static func value(e: Dictionary, v: Variant) -> String:
	match e.type:
		"bool": return "On" if v else "Off"
		"enum": return str(e.options[clampi(int(v), 0, e.options.size() - 1)])
		"range", "int": return number(e, float(v))
		"color": return "#" + (v as Color).to_html(false).to_upper()
		"binding": return binding(str(v))
	return str(v) if str(v) != "" else "(empty)"


static func number(e: Dictionary, v: float) -> String:
	if v == 0.0 and ZERO.has(e.key):
		return ZERO[e.key]
	if e.get("pct", false):
		return "%d%%" % roundi(v * 100.0)
	var s := ""
	if e.type == "int":
		s = str(roundi(v))
	else:
		var st: float = e.step
		var dec := 0
		while dec < 3 and absf(st - snappedf(st, pow(10.0, -dec))) > 0.00001:
			dec += 1
		s = String.num(v, dec)
		if dec > 0:
			s = s.pad_decimals(dec)
	match e.get("unit", ""):
		"": return s
		"x": return s + "×"
		"°": return s + "°"
		"°/s": return s + "°/s"
		var u: return s + " " + u


static func parse(e: Dictionary, s: String) -> float:
	var v := s.rstrip("%x×°msfpHkzni/ balfredcts").to_float()
	return v / 100.0 if e.get("pct", false) else v


static func binding(b: String) -> String:
	var p := b.split(":", true, 1)
	if b == "" or p.size() < 2 or p[1] == "":
		return "Not set"
	match p[0]:
		"key":
			var code := OS.find_keycode_from_string(p[1])
			if code != KEY_NONE and DisplayServer.get_name() != "headless":
				var lab := DisplayServer.keyboard_get_label_from_physical(code)
				if lab != KEY_NONE:
					return OS.get_keycode_string(lab)
			return p[1]
		"mouse": return MOUSE.get(int(p[1]), "Mouse " + p[1])
		"pad": return PAD_BUTTONS.get(int(p[1]), "Button " + p[1])
	var hand := hand_name(p[1])
	return "%s%s" % [VR_BUTTONS.get(p[0], p[0].capitalize()), ", " + hand if hand != "" else ""]


## "move" / "turn" / "left" / "right" / "any" -> which physical hand
static func hand_name(h: String) -> String:
	var move_left := int(Settings.value("ctl/move_hand")) == 0
	match h:
		"left": return "left hand"
		"right": return "right hand"
		"move": return "left hand" if move_left else "right hand"
		"turn": return "right hand" if move_left else "left hand"
	return ""


static func clock(s: float) -> String:
	var t := maxi(0, ceili(s))
	return "%d:%02d" % [t / 60, t % 60]


static func distance(m: float) -> String:
	return "%.0f ft" % (m * 3.28084) if int(Settings.value("ui/units")) == 1 else "%.1f m" % m


static func speed(ms: float) -> String:
	return "%.0f mph" % (ms * 2.23694) if int(Settings.value("ui/units")) == 1 else "%.0f km/h" % (ms * 3.6)


static func percent(a: float, b: float) -> String:
	return "%d%%" % roundi(100.0 * a / b) if b > 0.0 else "0%"
