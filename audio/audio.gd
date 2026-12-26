extends Node3D
## Game.audio: every sound in the game. Listens to Events, Game.state and Game.balls.near_miss and plays
## synthesised one-shots (voices.gd), loops (ambience.gd) and the adaptive score (music.gd).
##
## play(id, pos, volume_db, pitch): id is a sound_bank.gd key ("king/slam") or alias ("slam").
## caption(text, pos) is emitted when access/captions is on; pos is Vector3.INF for sounds without a place.

signal caption(text: String, pos: Vector3)

const Bank := preload("res://audio/sound_bank.gd")
const Voices := preload("res://audio/voices.gd")
const Music := preload("res://audio/music.gd")
const Ambience := preload("res://audio/ambience.gd")

const VOLUME := {"audio/master": &"Master", "audio/sfx": &"SFX", "audio/ambience": &"Ambience", "audio/music": &"Music", "audio/ui": &"UI", "audio/announcer": &"Announcer"}

var voices: Node3D
var music: Node
var ambience: Node3D

var _kinds := {}               # snowman id -> kind
var _ball_seen := {}           # ball id -> ms of the event that already voiced it
var _caption_last := {}        # text -> ms
var _captions := false
var _reverb_on := true
var _whoosh := 1.0
var _hit_tone := true
var _mute_unfocused := true
var _focused := true
var _enclosure := 0.4
var _env_due := 0.0
var _listener_due := 0.0
var _view_due := 0.0
var _cams: Array = []          # Camera3D of everybody playing here
var _muffle := 0.0             # snow in the ears after a head hit
var _bus := {}
var _reverb: AudioEffectReverb
var _muffler: AudioEffectLowPassFilter
var _balls_hooked: Node
var _breath_due := 0.0
var _heart_due := 0.0
var _steps := {}               # pid -> alternating pitch
var _heat_events := 0.0
var _count_last := -1
var _phase := ""
var _king := 0                 # id of the living Snow King
var _last_ui := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_buses()
	voices = Voices.new()
	voices.name = "Voices"
	add_child(voices)
	voices.setup()
	music = Music.new()
	music.name = "Score"
	add_child(music)
	music.setup()
	ambience = Ambience.new()
	ambience.name = "Ambience"
	add_child(ambience)
	ambience.voices = voices
	ambience.setup()
	for key: String in VOLUME:
		Settings.watch(key, self, func(v: float) -> void: _set_volume(VOLUME[key], v))
	Settings.watch("audio/hrtf", self, func(v: bool) -> void:
		_reverb_on = v
		AudioServer.set_bus_effect_enabled(_bus[&"World"], 0, v))
	Settings.watch("audio/whoosh", self, func(v: float) -> void:
		_whoosh = v
		ambience.whoosh = v)
	Settings.watch("audio/hit_tone", self, func(v: bool) -> void: _hit_tone = v)
	Settings.watch("audio/mute_unfocused", self, func(v: bool) -> void:
		_mute_unfocused = v
		_apply_focus())
	Settings.watch("audio/voices", self, func(v: int) -> void: voices.set_budget(v))
	Settings.watch("access/mono", self, func(v: bool) -> void: AudioServer.set_bus_effect_enabled(0, 0, v))
	Settings.watch("access/captions", self, func(v: bool) -> void: _captions = v)
	_connect_events()
	Game.state_changed.connect(_on_state)
	Game.paused_changed.connect(func(open: bool) -> void: AudioServer.set_bus_effect_enabled(_bus[&"Music"], 0, open))


# ---------------------------------------------------------------- buses
#  World(reverb, muffler) -> SFX;  Body -> SFX;  SFX, Ambience, Music, UI, Announcer -> Master(mono, limiter)

func _build_buses() -> void:
	for b: Array in [[&"SFX", &"Master"], [&"World", &"SFX"], [&"Body", &"SFX"], [&"Ambience", &"Master"], [&"Announcer", &"Master"], [&"Music", &"Master"], [&"UI", &"Master"]]:
		var i := AudioServer.get_bus_index(b[0])
		if i < 0:
			AudioServer.add_bus()
			i = AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b[0])
			AudioServer.set_bus_send(i, b[1])
		_bus[b[0]] = i
	_bus[&"Master"] = 0
	var mono := AudioEffectStereoEnhance.new()
	mono.pan_pullout = 0.0
	_effect(0, 0, mono)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = -0.8
	lim.release = 0.12
	_effect(0, 1, lim)
	_reverb = AudioEffectReverb.new()
	_reverb.dry = 1.0
	_reverb.predelay_feedback = 0.0
	_reverb.hipass = 0.12
	_reverb.spread = 1.0
	_effect(_bus[&"World"], 0, _reverb)
	_muffler = AudioEffectLowPassFilter.new()
	_muffler.cutoff_hz = 20000.0
	_muffler.resonance = 0.3
	_effect(_bus[&"World"], 1, _muffler)
	AudioServer.set_bus_effect_enabled(_bus[&"World"], 1, false)
	var veil := AudioEffectLowPassFilter.new()       # music steps behind the pause menu
	veil.cutoff_hz = 900.0
	veil.resonance = 0.3
	_effect(_bus[&"Music"], 0, veil)
	AudioServer.set_bus_effect_enabled(_bus[&"Music"], 0, false)
	var duck := AudioEffectCompressor.new()          # and makes room for horns and countdowns
	duck.sidechain = &"Announcer"
	duck.threshold = -30.0
	duck.ratio = 3.0
	duck.attack_us = 8000.0
	duck.release_ms = 500.0
	_effect(_bus[&"Music"], 1, duck)
	_set_space(0.4)


func _effect(bus: int, slot: int, fx: AudioEffect) -> void:
	if AudioServer.get_bus_effect_count(bus) > slot:       # scene reloaded in the same process
		AudioServer.remove_bus_effect(bus, slot)
	AudioServer.add_bus_effect(bus, fx, slot)


func _set_volume(bus: StringName, v: float) -> void:
	var i: int = _bus[bus]
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v * v, 0.00001)))      # squared: even steps to the ear
	if bus != &"Master":
		AudioServer.set_bus_mute(i, v <= 0.0)
	else:
		_apply_focus()


func _apply_focus() -> void:
	var hush := _mute_unfocused and not _focused and not Game.xr_active
	AudioServer.set_bus_mute(0, hush or float(Settings.value("audio/master")) <= 0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = what == NOTIFICATION_APPLICATION_FOCUS_IN
		if voices:
			_apply_focus()


## 0 open square .. 1 tight alley. Snow eats the tail, so streets are short and dark; alleys flutter.
func _set_space(e: float) -> void:
	_reverb.room_size = lerpf(0.62, 0.28, e)
	_reverb.damping = lerpf(0.85, 0.62, e)
	_reverb.wet = lerpf(0.05, 0.17, e)
	_reverb.predelay_msec = lerpf(95.0, 22.0, e)


# ---------------------------------------------------------------- public API

func play(sound: StringName, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	var id := _resolve(sound)
	if id == &"":
		return
	if voices.play(id, pos, volume_db, pitch) >= 0:
		_say(id, pos)


func play_ui(sound: StringName) -> void:
	var s: StringName = Bank.UI.get(String(sound), sound)
	var id := _resolve(s)
	if id != &"":
		voices.play_flat(id)


## Settings page: let the player hear what a slider does.
func preview(key: String) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_ui < 140:
		return
	_last_ui = now
	match key:
		"audio/announcer": voices.play_flat(&"match/tick")
		"audio/sfx", "audio/hrtf", "access/mono", "audio/voices", "audio/master": voices.play(&"impact/brick", _ear() + _side() * 3.0)
		"audio/whoosh": voices.play(&"throw/near_miss", _ear() + _side() * 0.6, linear_to_db(maxf(_whoosh, 0.001)))
		"audio/hit_tone": voices.play_flat(&"match/hit_tick")
		"audio/ambience", "audio/music", "audio/mute_unfocused", "access/captions": pass     # always audible, or nothing to hear
		_: voices.play_flat(&"ui/click")


## For HUDs and tests.
func stats() -> Dictionary:
	var d: Dictionary = voices.stats.duplicate()
	d.active = voices.active()
	d.music = music.levels()
	d.wind = ambience.wind_level
	d.enclosure = _enclosure
	return d


var _warned := {}
func _resolve(sound: StringName) -> StringName:
	var id: StringName = Bank.ALIAS.get(sound, sound)
	if voices.has(id):
		return id
	if not _warned.has(sound):
		_warned[sound] = true
		push_warning("audio: no sound called '%s'" % sound)
	return &""


func _say(id: StringName, pos := Vector3.INF, text := "") -> void:
	if not _captions:
		return
	if text == "":
		text = voices._sounds[id].def[7]
	if text == "":
		return
	var now := Time.get_ticks_msec()
	if now - int(_caption_last.get(text, -100000)) < 1800:
		return
	_caption_last[text] = now
	caption.emit(text, pos)


func _emit(id: StringName, pos: Vector3, db := 0.0, pitch := 1.0) -> int:
	var v: int = voices.play(id, pos, db, pitch)
	if v >= 0:
		_say(id, pos)
	return v


func _flat(id: StringName, db := 0.0, pitch := 1.0) -> void:
	if voices.play_flat(id, db, pitch) >= 0:
		_say(id)


# ---------------------------------------------------------------- frame

func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	voices.time_pitch = lerpf(1.0, clampf(Engine.time_scale, 0.3, 1.0), 0.6)
	_find_cameras(now)
	voices.tick(delta)
	music.tick(delta)
	ambience.tick(delta)
	if now >= _env_due:
		_env_due = now + 0.2
		_update_space()
		_update_heat(0.2)
		_update_body(now)
		_hook_balls()
	if _muffle > 0.0:
		_muffle = maxf(0.0, _muffle - delta * 0.7)
		_muffler.cutoff_hz = lerpf(20000.0, 700.0, smoothstep(0.0, 1.0, _muffle))
		if _muffle <= 0.0:
			AudioServer.set_bus_effect_enabled(_bus[&"World"], 1, false)


## Godot mixes every viewport that is an audio listener and keeps the loudest result per speaker, i.e. the
## nearest listener wins. So: exactly the viewports that show a local player listen, and nothing else.
func _find_cameras(now: float) -> void:
	if now >= _view_due:
		_view_due = now + 0.5
		_cams.clear()
		if Game.players and Game.players.has_method("local_players"):
			for p: Node in Game.players.local_players():
				var bot: bool = "kind" in p and p.kind == Defs.Kind.BOT
				var c: Variant = p.camera() if p.has_method("camera") and not bot else null
				if c is Camera3D and c.is_inside_tree():
					_cams.append(c)
		var root := get_viewport()
		var used := {}
		for c: Camera3D in _cams:
			var vp := c.get_viewport()
			if vp.get_camera_3d() == c:
				used[vp] = true
		for vp: Viewport in used:
			if not vp.audio_listener_enable_3d:
				vp.audio_listener_enable_3d = true
		root.audio_listener_enable_3d = used.is_empty() or used.has(root)
		if used.is_empty():
			_cams.clear()
			if root.get_camera_3d():
				_cams.append(root.get_camera_3d())
	voices.listeners.clear()
	for c: Variant in _cams:
		if is_instance_valid(c) and c.is_inside_tree():
			voices.listeners.append(c.global_position)


func _ear() -> Vector3:
	return voices.listeners[0] if not voices.listeners.is_empty() else Vector3.ZERO


func _side() -> Vector3:
	return _cams[0].global_basis.x if not _cams.is_empty() and is_instance_valid(_cams[0]) else Vector3.RIGHT


func _update_space() -> void:
	if not Game.world or not Game.world.has_method("enclosure") or voices.listeners.is_empty():
		return
	var e := clampf(float(Game.world.enclosure(_ear())), 0.0, 1.0)
	if absf(e - _enclosure) > 0.01:
		_enclosure = lerpf(_enclosure, e, 0.35)
		if _reverb_on:
			_set_space(_enclosure)


## How fierce is it for the people sitting here? Events push heat up, snowmen nearby hold it, time cools it.
func _update_heat(dt: float) -> void:
	_heat_events = maxf(0.0, _heat_events - dt * 0.055)
	if _phase == "countdown" or _phase == "loading":
		_heat_events = 0.0
	var near := 0.0
	if Game.snowmen and Game.snowmen.has_method("positions") and Game.state == Game.State.PLAYING:
		for s: Dictionary in Game.snowmen.positions():
			var d: float = voices.nearest_listener(s.pos).distance_to(s.pos)
			near += clampf(1.0 - d / 32.0, 0.0, 1.0) * (0.10 if int(s.get("kind", 0)) != Defs.Snowman.BRUTE else 0.22)
	var h := clampf(minf(near, 0.6) + _heat_events, 0.0, 1.0)
	if _phase == "intermission":
		h *= 0.35
	music.heat = lerpf(music.heat, h, 0.12 if h > music.heat else 0.04)
	music.boss = _king != 0 and _phase == "playing"


func _warm(amount: float) -> void:
	_heat_events = minf(_heat_events + amount, 0.85)


func _update_body(now: float) -> void:
	if Game.state != Game.State.PLAYING or not Game.players or not Game.players.has_method("get_player"):
		return
	var people := Net.local_human_pids() if Net.has_method("local_human_pids") else Net.local_pids()
	if people.size() != 1:
		return                 # on a shared couch nobody wants to hear four people breathe
	var p: Node = Game.players.get_player(people[0])
	if p == null or not p.get("alive"):
		return
	var hp := float(p.get("health")) if p.get("health") != null else 100.0
	var v: Variant = p.get("velocity")
	var speed: float = v.length() if v is Vector3 else 0.0
	if now >= _breath_due:
		var hard := hp < 35.0 or speed > 3.6
		_breath_due = now + (1.15 if hard else randf_range(4.2, 6.5))
		voices.play(&"player/pant" if hard else &"player/breath", _ear() + Vector3(0, -0.12, 0), 0.0 if hard else -3.0)
	if hp <= 25.0 and now >= _heart_due:
		_heart_due = now + lerpf(0.72, 0.95, hp / 25.0)
		voices.play_flat(&"match/low_health", -3.0)


# ---------------------------------------------------------------- game state

func _on_state(s: int, _prev: int) -> void:
	match s:
		Game.State.MENU, Game.State.LOBBY:
			music.set_mode("menu")
			_king = 0
			_phase = ""
			_kinds.clear()
		Game.State.LOADING:
			music.set_mode("off")
			ambience.clear()
			voices.stop_all()
			_king = 0
			_kinds.clear()
		Game.State.PLAYING:
			music.set_mode("match")


func _hook_balls() -> void:
	if Game.balls and Game.balls != _balls_hooked and Game.balls.has_signal("near_miss"):
		_balls_hooked = Game.balls
		Game.balls.near_miss.connect(_on_near_miss)


# ---------------------------------------------------------------- events

func _connect_events() -> void:
	Events.ball_thrown.connect(_on_thrown)
	Events.ball_impact.connect(_on_impact)
	Events.shield_blocked.connect(_on_blocked)
	Events.player_damaged.connect(_on_damaged)
	Events.player_ko.connect(_on_ko)
	Events.player_respawned.connect(func(pid: int) -> void: _emit(&"player/respawn", _where(pid)))
	Events.snowball_scooped.connect(func(_pid: int, _hand: int, pos: Vector3) -> void: _emit(&"snow/scoop", pos))
	Events.snowball_packed.connect(_on_packed)
	Events.footstep.connect(_on_step)
	Events.snowman_spawned.connect(_on_snowman_spawned)
	Events.snowman_hit.connect(_on_snowman_hit)
	Events.snowman_died.connect(_on_snowman_died)
	Events.snowman_windup.connect(_on_windup)
	Events.snowman_taunt.connect(func(id: int, pos: Vector3) -> void:
		_emit(&"king/roar" if _kind(id) == Defs.Snowman.KING else &"snowman/taunt", pos + Vector3(0, 1.4, 0), 0.0, _voice(id)))
	Events.powerup_spawned.connect(func(_uid: int, _power: int, pos: Vector3) -> void: _emit(&"power/spawn", pos))
	Events.powerup_collected.connect(func(_pid: int, power: int, pos: Vector3) -> void: _emit(_family(power, "pickup"), pos))
	Events.powerup_expired.connect(func(pid: int, power: int) -> void: _emit(_family(power, "expire"), _where(pid), 0.0 if _mine(pid) else -8.0))
	Events.match_state.connect(_on_match_state)
	Events.wave_started.connect(_on_wave)
	Events.wave_cleared.connect(func(_w: int) -> void:
		_heat_events = 0.0
		if _phase != "results":
			music.sting("clear", 0.35)
		_say(&"match/hill", Vector3.INF, "The last snowman falls"))
	Events.score_changed.connect(func(pid: int, _score: int, reason: String) -> void:
		if _mine(pid) and not reason in ["hit", "ko", "damage"]:
			voices.play_flat(&"match/score"))
	Events.announce.connect(func(_text: String, priority: int) -> void:
		if priority >= 2 and _phase == "playing":
			voices.play_flat(&"match/hill"))
	Events.ui_sound.connect(func(kind: String) -> void: play_ui(StringName(kind)))
	Events.toast.connect(func(_text: String) -> void: voices.play_flat(&"ui/toast"))


func _mine(pid: int) -> bool:
	return Net.roster.has(pid) and Net.roster[pid].peer == Net.my_peer() and Net.roster[pid].kind != Defs.Kind.BOT


func _where(pid: int) -> Vector3:
	if Game.players and Game.players.has_method("get_player"):
		var p: Node = Game.players.get_player(pid)
		if p and p.has_method("head_position"):
			return p.head_position() - Vector3(0, 0.1, 0)
	return _ear()


func _kind(id: int) -> int:
	return _kinds.get(id, Defs.Snowman.GRUNT)


func _voice(id: int) -> float:
	# every snowman keeps its own pitch, big ones are deep; the King's own recordings already are
	var k := _kind(id)
	return 1.0 if k == Defs.Snowman.KING else Ambience._kind_pitch(k) * (0.93 + 0.14 * fposmod(id * 0.618, 1.0))


func _family(power: int, what: String) -> StringName:
	return StringName("power/%s_%s" % [Bank.FAMILY.get(power, &"score"), what])


## True once per ball: impact, block and damage events may all describe the same hit.
func _first(ball: Variant) -> bool:
	if not ball is Dictionary or not ball.has("id"):
		return true
	var now := Time.get_ticks_msec()
	var fresh: bool = now - int(_ball_seen.get(ball.id, -100000)) > 250
	_ball_seen[ball.id] = now
	if _ball_seen.size() > 256:
		for k: int in _ball_seen.keys():
			if now - _ball_seen[k] > 1000:
				_ball_seen.erase(k)
	return fresh


func _on_thrown(b: Dictionary) -> void:
	var big: bool = int(b.get("type", 0)) == Defs.Ball.GIANT or float(b.get("radius", 0.05)) > 0.11
	var speed: float = b.vel.length()
	var own := _mine(int(b.get("owner", 0)))
	_emit(&"throw/heavy" if big else &"throw/whoosh", b.pos, clampf((speed - 14.0) * 0.45, -8.0, 3.0), clampf(0.8 + speed * 0.014, 0.8, 1.25))
	if own:
		_warm(0.02)


func _on_impact(i: Dictionary) -> void:
	var ball: Dictionary = i.get("ball", {})
	var type := int(ball.get("type", 0))
	var size := clampf(float(ball.get("radius", 0.05)) / 0.05, 0.6, 3.5)
	var speed := float(i.get("speed", 12.0))
	var db := clampf(6.0 * log(maxf(speed, 1.0) / 14.0) / log(2.0) * 0.8, -12.0, 3.0) + 5.0 * log(size) / log(2.0) * 0.6
	var pitch := clampf(pow(size, -0.28), 0.6, 1.2)
	var surface := String(i.get("surface", "snow"))
	if type == Defs.Ball.EXPLOSIVE:
		_emit(&"impact/explosion", i.pos)
		_warm(0.15)
		_first(ball)
		return
	if _near_ear(i.pos, 9.0):
		_warm(0.035)
	if surface == "shield":
		if _first(ball):                       # normally shield_blocked has the details; this is the fallback
			_emit(Bank.SURFACE.shield, i.pos, db, pitch)
		return
	if not _first(ball):
		return
	_emit(Bank.SURFACE.get(surface, &"impact/snow"), i.pos, db, pitch)
	if type == Defs.Ball.ICE and surface != "ice":
		_emit(&"impact/ice", i.pos, db - 1.0, 1.1)
	elif type == Defs.Ball.SLUSH:
		_emit(&"impact/snow", i.pos, db - 2.0, 0.72)
		if surface == "player" and i.pos.distance_to(_ear()) < 1.6:
			_emit(&"player/freeze", _ear())


func _near_ear(pos: Vector3, r: float) -> bool:
	return voices.nearest_listener(pos).distance_squared_to(pos) < r * r


func _on_blocked(i: Dictionary) -> void:
	_first(i.get("ball"))
	var speed := float(i.get("speed", 14.0))
	var db := clampf((speed - 16.0) * 0.35, -6.0, 3.0)
	if i.get("deflected", false):
		_emit(&"shield/ring", i.pos, db)
	else:
		var style := int(i.get("style", Settings.value("shield/style") if _mine(int(i.get("pid", 0))) else 0))
		_emit(Bank.SHIELD[clampi(style, 0, 3)], i.pos, db)
	if _mine(int(i.get("pid", 0))):
		_warm(0.06)


func _on_damaged(i: Dictionary) -> void:
	var pid := int(i.get("pid", 0))
	var me := _mine(pid)
	var amount := float(i.get("amount", 10.0))
	if me:
		_warm(0.12)
		if i.get("headshot", false):
			_emit(&"impact/head", _where(pid))
			if voices.listeners.size() == 1:
				_muffle = 1.0
				AudioServer.set_bus_effect_enabled(_bus[&"World"], 1, true)
	if amount >= 4.0 and float(i.get("health", 1.0)) > 0.0:
		var v: int = voices.play(&"player/hurt", _where(pid), -4.0 if me else 0.0, 1.0, null, pid % 8)     # everyone keeps one voice
		if v >= 0 and me:
			_say(&"player/hurt", Vector3.INF, "You are hit")
	if _mine(int(i.get("source", 0))) and not me:
		_tick_hit(i.get("headshot", false))


func _tick_hit(crit: bool) -> void:
	_warm(0.05)
	if _hit_tone:
		voices.play_flat(&"match/hit_tick", 1.5 if crit else 0.0, 1.22 if crit else 1.0)


func _on_ko(pid: int, killer: int) -> void:
	_emit(&"player/ko", _where(pid))
	_warm(0.15)
	if _mine(killer) and killer != pid:
		voices.play_flat(&"match/score", 1.0)


func _on_packed(pid: int, hand: int, quality: float) -> void:
	var pos := _where(pid) - Vector3(0, 0.4, 0)
	if Game.players and Game.players.has_method("get_player"):
		var p: Node = Game.players.get_player(pid)
		if p and p.has_method("hand_transform"):
			pos = p.hand_transform(hand).origin
	var q := clampf(quality, 0.0, 1.0)
	_emit(&"snow/pack_done" if q >= 0.99 else &"snow/pack", pos, lerpf(-4.0, 0.0, q), lerpf(0.88, 1.15, q))     # tighter snow squeaks higher


func _on_step(pid: int, pos: Vector3, strength: float) -> void:
	var id := &"foot/deep"
	if Game.world and Game.world.has_method("is_snow") and not Game.world.is_snow(pos):
		id = &"foot/packed" if ambience._weather() >= Defs.Weather.LIGHT_SNOW and fposmod(pos.x * 0.13 + pos.z * 0.17, 1.0) > 0.4 else &"foot/cobble"
	if strength > 1.2:
		id = &"foot/land"
	_steps[pid] = not _steps.get(pid, false)          # left and right boot differ a little
	_emit(id, pos, clampf(linear_to_db(maxf(strength, 0.05)), -14.0, 3.0) - (3.0 if _mine(pid) else 0.0), 0.97 if _steps[pid] else 1.03)


func _on_near_miss(_pid: int, pos: Vector3, speed: float) -> void:
	if _whoosh <= 0.0:
		return
	var db := linear_to_db(_whoosh) + clampf((speed - 16.0) * 0.4, -8.0, 3.0)
	var big := false
	if Game.balls.has_method("active_near"):
		for b: Dictionary in Game.balls.active_near(pos, 2.0):
			big = big or int(b.type) == Defs.Ball.GIANT
	var id := &"throw/near_miss_big" if big else &"throw/near_miss"
	var v: int = voices.play(id, pos, db, clampf(0.75 + speed * 0.013, 0.8, 1.3))
	if v >= 0:
		voices._pool[v].seek(0.09 if not big else 0.14)      # the ball is already here, so start near the swell
		_say(id, pos)
	_warm(0.07)


func _on_snowman_spawned(id: int, kind: int, pos: Vector3) -> void:
	_kinds[id] = kind
	if kind == Defs.Snowman.KING:
		_king = id
		_flat(&"match/boss_horn")
		_emit(&"king/roar", pos + Vector3(0, 3, 0))
	else:
		_emit(&"snowman/spawn", pos, 0.0, _voice(id))


func _on_snowman_hit(i: Dictionary) -> void:
	if i.has("kind"):
		_kinds[i.id] = i.kind
	var hurt := String(i.get("zone", ""))
	if hurt == "head":
		_emit(&"impact/snowman_head", i.pos)
	if float(i.get("health", 1.0)) > 0.0 and randf() < 0.65:
		_emit(&"snowman/hurt", i.pos, 0.0, _voice(i.id))
	if _mine(int(i.get("source", 0))):
		_tick_hit(hurt == "head")


func _on_snowman_died(i: Dictionary) -> void:
	var king: bool = int(i.get("kind", _kind(i.id))) == Defs.Snowman.KING
	_emit(&"king/death" if king else &"snowman/death", i.pos + Vector3(0, 0.6, 0), 0.0, _voice(i.id))
	if i.id == _king:
		_king = 0
	_kinds.erase(i.id)
	_warm(0.06)


func _on_windup(id: int, pos: Vector3) -> void:
	_emit(&"king/roar" if _kind(id) == Defs.Snowman.KING and randf() < 0.4 else &"snowman/windup", pos + Vector3(0, 1.4, 0), 0.0, _voice(id))
	if _near_ear(pos, 20.0):
		_warm(0.02)


func _on_match_state(state: String, info: Dictionary) -> void:
	var was := _phase
	_phase = state
	match state:
		"countdown":
			var left := int(info.get("left", info.get("seconds", 0)))
			if left != _count_last and left >= 1 and left <= 3:
				voices.play_flat(&"match/tick", 0.0, 1.0, 3 - left)
			_count_last = left
		"playing":
			_count_last = -1
			if info.get("overtime", false):
				_flat(&"match/wave_horn")
			elif was == "countdown":
				_flat(&"match/go")
				if ambience._bell_left == 0:
					_ring_later()
		"results":
			_king = 0
			music.boss = false
			_results(info)


func _ring_later() -> void:
	await get_tree().create_timer(18.0).timeout
	if _phase == "playing" and is_inside_tree():
		ambience.strike(2)


func _results(info: Dictionary) -> void:
	var won := false
	var pid := int(info.get("winner_pid", 0))
	var team := int(info.get("winner_team", 0))
	for p: int in Net.local_pids():
		if not _mine(p):
			continue
		won = won or p == pid or (team != 0 and Net.roster[p].team == team)
	if info.has("won"):
		won = bool(info.won)
	elif pid == 0 and team == 0:       # co-operative: the reason tells
		won = String(info.get("reason", "")) in ["won", "win", "victory", "cleared", "boss", "bosses", "complete"]
	var tie: bool = info.get("draw", false)
	music.sting("clear" if tie else ("win" if won else "lose"), 0.0)
	_say(&"match/hill", Vector3.INF, "A quiet harp" if tie else ("Triumphant horns" if won else "Mournful strings"))
	await get_tree().create_timer(5.5).timeout
	if _phase == "results" and is_inside_tree():
		music.set_mode("menu")


func _on_wave(wave: int, _count: int) -> void:
	_flat(&"match/wave_horn", 0.0, 1.0 if wave < 10 else 0.94)
	_warm(0.1)
