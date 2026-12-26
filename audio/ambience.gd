extends Node3D
## Wind, the sleeping city, lamps, the bell tower, and loops that follow moving things.

const Bank := preload("res://audio/sound_bank.gd")
const LAMPS := 3
const GLIDES := 4
const FLIGHTS := 4
const SHIMMERS := 3
const WEATHER_WIND := [0.12, 0.22, 0.5, 1.0]      # by Defs.Weather

var voices: Node3D
var wind_level := 0.2          # 0 still .. 1 storm, smoothed
var whoosh := 1.0
var _wind: Array[AudioStreamPlayer] = []
var _city: AudioStreamPlayer
var _slow: AudioStreamPlayer
var _lamps: Array = []         # [player, wanted position]
var _lamp_pos := PackedVector3Array()
var _glides: Array = []        # [player, snowman id, gain, position, velocity]
var _flights: Array = []       # [player, ball id, position, velocity, gain]
var _shimmers: Array = []
var _snow_last := {}           # id -> [pos, speed, velocity]
var _next := {}                # job -> time due
var _t := 0.0
var _bell_left := 0
var _bell_take := 0
var _last_quarter := -1
var _gust := 0.0


func setup() -> void:
	for n: String in ["wind_calm", "wind_gusty", "wind_blizzard"]:
		_wind.append(_flat(n))
	_city = _flat("city")
	_slow = _flat("slow_time")
	_slow.stop()
	for i in LAMPS: _lamps.append([_spatial("lamp", 1.6, 14.0, -2.0), Vector3.INF, 0.0])
	for i in GLIDES: _glides.append([_spatial("glide", 2.6, 34.0, 0.0), 0, 0.0, Vector3.ZERO, Vector3.ZERO])
	for i in SHIMMERS: _shimmers.append([_spatial("shimmer", 2.0, 18.0, 0.0), 0, 0.0])
	for i in FLIGHTS:
		var p := _spatial("flight", 2.4, 18.0, 0.0)
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		p.attenuation_filter_cutoff_hz = 9000.0
		p.bus = &"Body"
		_flights.append([p, 0, Vector3.ZERO, Vector3.ZERO, 0.0])
	_last_quarter = _quarter()


func _flat(n: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = Bank.loop(n)
	p.bus = &"Ambience"
	p.volume_db = -60.0
	add_child(p)
	p.play(randf() * p.stream.get_length() * 0.8)
	return p


func _spatial(n: String, size: float, reach: float, db: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = Bank.loop(n)
	p.unit_size = size
	p.max_distance = reach
	p.volume_db = db
	p.attenuation_filter_cutoff_hz = 4600.0
	p.attenuation_filter_db = -30.0
	p.bus = &"World" if n != "lamp" else &"Ambience"
	add_child(p)
	return p


func _due(job: String, every: float) -> bool:
	if _t < _next.get(job, 0.0):
		return false
	_next[job] = _t + every
	return true


func tick(delta: float) -> void:
	_t += delta
	var ears: Array[Vector3] = voices.listeners
	if ears.is_empty():
		return
	if _due("wind", 0.1):
		_tick_wind(ears[0])
	if _due("lamps", 0.5):
		_tick_lamps(ears[0])
	if _due("bell", 1.0):
		_tick_bell()
	if _due("life", 1.0):
		_tick_life(ears[0])
	if _due("snowmen", 0.1):
		_scan_snowmen()
	if _due("shimmer", 0.33):
		_scan_powerups()
	if _due("flight", 0.06):
		_scan_balls(ears)
	_move(delta)


# ---------------------------------------------------------------- wind and city

func _weather() -> int:
	var m: Node = Game.match_ctl
	if Game.state >= Game.State.LOADING and m and "cfg" in m and m.cfg is Dictionary and m.cfg.has("weather"):
		return clampi(int(m.cfg.weather), 0, 3)
	return clampi(int(Settings.value("match/weather")), 0, 3)


func _tick_wind(ear: Vector3) -> void:
	var base: float = WEATHER_WIND[_weather()]
	var scale := clampf(float(Settings.value("match/wind")), 0.0, 2.0)
	if Game.match_ctl and "cfg" in Game.match_ctl and Game.match_ctl.cfg is Dictionary:
		scale = float(Game.match_ctl.cfg.get("wind", scale))
	var target := base * (0.6 + 0.8 * scale)
	if Game.atmosphere and Game.atmosphere.has_method("wind_at"):
		var v: Variant = Game.atmosphere.wind_at(ear, Net.time())
		if v is Vector3:
			_gust = lerpf(_gust, clampf(v.length() / 9.0, 0.0, 1.2), 0.15)
			target = lerpf(target, _gust, 0.5)
	target = clampf(target, 0.05, 1.1)
	wind_level = lerpf(wind_level, target, 0.06)
	var shelter := 0.0
	if Game.world and Game.world.has_method("enclosure"):
		shelter = clampf(float(Game.world.enclosure(ear)), 0.0, 1.0)
	var w := wind_level
	var g := [1.0 - smoothstep(0.15, 0.45, w), smoothstep(0.12, 0.4, w) * (1.0 - smoothstep(0.6, 0.95, w)), smoothstep(0.55, 0.95, w)]
	for i in 3:
		_wind[i].volume_db = linear_to_db(maxf(sqrt(g[i]) * (1.0 - 0.45 * shelter), 0.001))
	_city.volume_db = -1.0 - 9.0 * clampf(w - 0.3, 0.0, 1.0) - (0.0 if Game.state != Game.State.LOADING else 6.0)
	if _slow.playing != _slowed():
		if _slow.playing:
			_slow.stop()
		else:
			_slow.volume_db = 0.0
			_slow.play()


func _slowed() -> bool:
	if Game.state != Game.State.PLAYING or not Game.players or not Game.players.has_method("local_players"):
		return false
	for p: Node in Game.players.local_players():
		if p.has_method("has_effect") and p.has_effect(Defs.Power.SLOW_TIME):
			return true
	return false


func _tick_lamps(ear: Vector3) -> void:
	if Game.world and Game.world.has_method("lamp_positions") and (_lamp_pos.is_empty() or _due("lamp_list", 5.0)):
		_lamp_pos = Game.world.lamp_positions()
	var best := []
	for p in _lamp_pos:
		var d := p.distance_squared_to(ear)
		if d < 180.0:
			best.append([d, p])
	best.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	best = best.slice(0, LAMPS)
	# keep players on lamps that are still wanted, hand the rest to new ones
	for l: Array in _lamps:
		var keep := false
		for b: Array in best:
			if b[1] == l[1]:
				keep = true
				best.erase(b)
				break
		if not keep:
			l[1] = Vector3.INF
			l[0].stop()
	for l: Array in _lamps:
		if l[1] == Vector3.INF and not best.is_empty():
			l[1] = best.pop_front()[1]
			l[0].global_position = l[1]
			l[0].pitch_scale = 1.0
			l[0].play(randf() * 5.0)


func _quarter() -> int:
	var t := Time.get_time_dict_from_system()
	return t.hour * 4 + t.minute / 15


## The tower keeps real time: one stroke on the quarters, the full count on the hour.
func _tick_bell() -> void:
	var q := _quarter()
	if q != _last_quarter:
		_last_quarter = q
		strike(((q / 4 + 11) % 12) + 1 if q % 4 == 0 else 1)
	if _bell_left > 0 and _due("stroke", 3.2):
		_bell_left -= 1
		voices.play(&"city/bell", bell_position(), 0.0, 1.0, null, _bell_take)
		_bell_take = (_bell_take + 1) % 3


func strike(count: int) -> void:
	_bell_left = clampi(count, 0, 12)


func bell_position() -> Vector3:
	if Game.world and Game.world.has_method("bell_position"):
		return Game.world.bell_position()
	if Game.world and Game.world.has_method("bounds"):
		var b: AABB = Game.world.bounds()
		return Vector3(b.position.x - 30.0, 32.0, b.get_center().z + b.size.z * 0.2)
	return Vector3(-90, 32, 30)


## Things that happen in a quiet city.
func _tick_life(ear: Vector3) -> void:
	if not _next.has("slide"):
		_next.slide = _t + randf_range(20.0, 60.0)
		_next.tinkle = _t + randf_range(8.0, 25.0)
	var a := randf() * TAU
	if _due("slide", randf_range(45.0, 110.0)):
		voices.play(&"city/snow_slide", ear + Vector3(cos(a), 0.0, sin(a)) * randf_range(14.0, 32.0) + Vector3(0, 7, 0))
	if _due("tinkle", randf_range(14.0, 40.0)):
		voices.play(&"snow/drip_ice", ear + Vector3(cos(a), 0.0, sin(a)) * randf_range(5.0, 14.0) + Vector3(0, 4, 0), -3.0)


# ---------------------------------------------------------------- moving loops

func _scan_snowmen() -> void:
	if not Game.snowmen or not Game.snowmen.has_method("positions"):
		return
	var list: Array = Game.snowmen.positions()
	var seen := {}
	var near := []
	for s: Dictionary in list:
		var l: Array = _snow_last.get(s.id, [s.pos, 0.0, Vector3.ZERO])
		var v: Vector3 = (s.pos - l[0]) / 0.1
		if v.length() > 15.0:
			v = Vector3.ZERO             # teleported or respawned
		var sp := lerpf(l[1], v.length(), 0.4)
		seen[s.id] = [s.pos, sp, v]
		var d: float = voices.nearest_listener(s.pos).distance_to(s.pos)
		if d < 30.0 and sp > 0.15:
			near.append([d, s.id, sp, s.pos, v, int(s.get("kind", 0))])
		if d < 13.0 and randf() < 0.006:
			voices.play(&"snowman/creak" if randf() < 0.6 else &"snowman/growl", s.pos + Vector3(0, 1.3, 0), 0.0, _kind_pitch(int(s.get("kind", 0))))
	_snow_last = seen
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	near = near.slice(0, GLIDES)
	for g: Array in _glides:
		var hit: Variant = null
		for n: Array in near:
			if n[1] == g[1]:
				hit = n
		if hit:
			near.erase(hit)
			g[2] = clampf(hit[2] / 2.2, 0.15, 1.0)
			g[3] = hit[3]
			g[4] = hit[4]
			g[0].pitch_scale = clampf(_kind_pitch(hit[5]) * (0.8 + 0.18 * hit[2]), 0.5, 1.6)
		else:
			g[1] = 0
			g[2] = 0.0
	for g: Array in _glides:
		if g[1] == 0 and g[0].volume_db < -45.0 and not near.is_empty():
			var n: Array = near.pop_front()
			g[1] = n[1]
			g[3] = n[3]
			g[4] = n[4]
			g[0].global_position = n[3]
			g[0].play(randf() * 4.0)


static func _kind_pitch(kind: int) -> float:
	match kind:
		Defs.Snowman.BRUTE: return 0.78
		Defs.Snowman.KING: return 0.6
		Defs.Snowman.PITCHER, Defs.Snowman.SNIPER: return 1.12
		Defs.Snowman.BOMBER: return 0.92
	return 1.0


func _scan_powerups() -> void:
	var list: Array = Game.powerups.active() if Game.powerups and Game.powerups.has_method("active") else []
	var near := []
	for p: Dictionary in list:
		var d: float = voices.nearest_listener(p.pos).distance_to(p.pos)
		if d < 16.0:
			near.append([d, p.uid, p.pos])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	near = near.slice(0, SHIMMERS)
	for s: Array in _shimmers:
		var keep := false
		for n: Array in near:
			if n[1] == s[1]:
				keep = true
				near.erase(n)
				break
		if not keep and s[1] != 0:
			s[1] = 0
			s[0].stop()
	for s: Array in _shimmers:
		if s[1] == 0 and not near.is_empty():
			var n: Array = near.pop_front()
			s[1] = n[1]
			s[0].global_position = n[2]
			s[0].play(randf() * 7.0)


func _scan_balls(ears: Array[Vector3]) -> void:
	if not Game.balls or not Game.balls.has_method("active_near") or whoosh <= 0.0:
		return
	var mine := Net.local_pids()
	for f: Array in _flights:
		f[4] = 0.0
	for ear in ears:
		for b: Dictionary in Game.balls.active_near(ear, 15.0):
			if b.owner in mine and (b.pos - ear).dot(b.vel) > 0.0:
				continue                     # my own throw, going away
			var slot: Variant = null
			for f: Array in _flights:
				if f[1] == b.id:
					slot = f
			if slot == null:
				for f: Array in _flights:
					if f[1] == 0:
						slot = f
						break
				if slot == null:
					continue
				slot[1] = b.id
				slot[0].global_position = b.pos
				slot[0].volume_db = -40.0
				slot[0].play(randf() * 1.8)
			slot[2] = b.pos
			slot[3] = b.vel
			slot[4] = clampf((b.vel.length() - 4.0) / 18.0, 0.0, 1.0)
	for f: Array in _flights:
		if f[4] <= 0.0 and f[1] != 0:
			f[1] = 0
			f[0].stop()


func _move(delta: float) -> void:
	for g: Array in _glides:
		if g[0].playing:
			g[3] += g[4] * delta
			g[0].global_position = g[3]
			g[0].volume_db = move_toward(g[0].volume_db, linear_to_db(maxf(g[2], 0.001)), delta * (90.0 if g[2] > 0.0 else 160.0))
			if g[1] == 0 and g[0].volume_db < -50.0:
				g[0].stop()
		else:
			g[0].volume_db = -60.0
	for f: Array in _flights:
		if f[1] != 0:
			f[2] += f[3] * delta
			f[0].global_position = f[2]
			f[0].volume_db = linear_to_db(maxf(f[4] * whoosh * 0.8, 0.001))
			f[0].pitch_scale = 0.75 + 0.5 * f[4]


func clear() -> void:
	_lamp_pos = PackedVector3Array()
	_snow_last.clear()
	for g: Array in _glides:
		g[0].stop()
		g[1] = 0
	for s: Array in _shimmers:
		s[0].stop()
		s[1] = 0
	for f: Array in _flights:
		f[0].stop()
		f[1] = 0
