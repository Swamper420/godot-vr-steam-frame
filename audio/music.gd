extends Node
## The score. In a match four stems of one piece run in lock-step (AudioStreamSynchronized) and are mixed by how
## fierce the fight is; menus have their own waltz. Stings sit on top while the bed ducks.

const Bank := preload("res://audio/sound_bank.gd")
const STEMS := ["calm", "tension", "combat", "boss"]
const SILENT := -70.0
const LIFT := 3.0

var heat := 0.0                # 0 peaceful .. 1 all-out brawl, fed by audio.gd
var boss := false
var _match: AudioStreamPlayer
var _menu: AudioStreamPlayer
var _sting: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _mix := [0.0, 0.0, 0.0, 0.0]          # linear gains
var _menu_gain := 0.0
var _match_gain := 0.0
var _duck := 1.0
var _duck_until := 0
var mode := "off"              # off | menu | match


func setup() -> void:
	_match = _player()
	_menu = _player()
	_sting = _player()
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = STEMS.size()
	for i in STEMS.size():
		_sync.set_sync_stream(i, Bank.loop(STEMS[i]))
		_sync.set_sync_stream_volume(i, SILENT)
	_match.stream = _sync
	_menu.stream = Bank.loop("menu")


func _player() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = &"Music"
	p.volume_db = SILENT
	add_child(p)
	return p


func set_mode(m: String) -> void:
	if m == mode:
		return
	mode = m
	if m == "menu" and not _menu.playing:
		_menu.play()
	elif m == "match":
		heat = 0.0
		_match.play()          # from the top


func sting(name: String, bed := 0.25) -> void:
	_sting.stream = Bank.loop(name)
	_sting.volume_db = 2.0
	_sting.play()
	_duck = minf(_duck, bed)
	_duck_until = Time.get_ticks_msec() + int(_sting.stream.get_length() * 1000.0) - 1800


## Target gain of each stem. Layers overlap so that something always carries the harmony.
func targets(h: float) -> Array:
	if boss:
		return [0.0, 0.35, 0.75, 1.0]
	return [1.0 - 0.75 * smoothstep(0.35, 0.7, h), smoothstep(0.12, 0.35, h) * (1.0 - 0.45 * smoothstep(0.65, 0.9, h)),
		smoothstep(0.42, 0.75, h), 0.0]


func tick(delta: float) -> void:
	var real := delta / maxf(Engine.time_scale, 0.05)
	_match_gain = move_toward(_match_gain, 1.0 if mode == "match" else 0.0, real / 2.2)
	_menu_gain = move_toward(_menu_gain, 1.0 if mode == "menu" else 0.0, real / 2.5)
	if Time.get_ticks_msec() > _duck_until:
		_duck = move_toward(_duck, 1.0, real / 2.5)
	if _match.playing:
		var t := targets(heat)
		for i in 4:
			var up: bool = t[i] > _mix[i]
			_mix[i] = move_toward(_mix[i], t[i], real / (1.8 if up else 5.0))
			_sync.set_sync_stream_volume(i, linear_to_db(maxf(_mix[i], 0.0003)))
		_match.volume_db = linear_to_db(maxf(_match_gain * _duck, 0.0003)) + LIFT
		if _match_gain <= 0.0:
			_match.stop()
	if _menu.playing:
		_menu.volume_db = linear_to_db(maxf(_menu_gain * _duck, 0.0003)) + LIFT
		if _menu_gain <= 0.0:
			_menu.stop()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in [_match, _menu, _sting]:
		p.stop()
		p.stream = null


func levels() -> Dictionary:
	return {mode = mode, heat = heat, boss = boss, mix = _mix.duplicate(), menu = _menu_gain, game = _match_gain, duck = _duck}
