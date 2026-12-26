extends Node
## Autoload "Game": module registry + top-level state. Modules are deliberately untyped
## (duck typed) so one module failing to parse never breaks another.

enum State { BOOT, MENU, LOBBY, LOADING, PLAYING, RESULTS }

signal state_changed(state: int, previous: int)
signal paused_changed(paused: bool)   # local overlay only; the simulation only stops when offline

var state: int = State.BOOT
var menu_open := false: # local pause/settings overlay is open
	set(v):
		if menu_open != v:
			menu_open = v
			paused_changed.emit(v)

var main: Node3D
var world: Node       # city
var atmosphere: Node  # sky, light, weather, snow deformation, render settings
var balls: Node       # snowball simulation
var snowmen: Node
var players: Node
var powerups: Node
var match_ctl: Node   # rules, waves, scoring
var ui: Node
var audio: Node

var xr_active := false
var args := {}        # parsed "--key=value" user args (after --)


func _enter_tree() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			args[kv[0]] = kv[1] if kv.size() > 1 else "1"


func set_state(s: int) -> void:
	if s == state:
		return
	var prev := state
	state = s
	state_changed.emit(s, prev)


func has_arg(k: String) -> bool:
	return args.has(k)


func arg(k: String, default: String = "") -> String:
	return args.get(k, default)
