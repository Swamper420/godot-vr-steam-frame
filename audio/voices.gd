extends Node3D
## Pooled one-shot voices. Positional sounds share one budget (audio/voices); when it is spent, the least
## important and quietest voice is stolen. Nothing is instantiated while playing.

const Bank := preload("res://audio/sound_bank.gd")
const BUS := [&"World", &"Body", &"UI", &"Announcer"]
const FLAT_VOICES := 10
const OPEN_CUTOFF := 4600.0       # snow swallows treble even outdoors
const WALL_CUTOFF := 850.0
const RAYS_PER_FRAME := 4

var listeners: Array[Vector3] = []          # refreshed by audio.gd every frame
var time_pitch := 1.0
var _sounds := {}                            # id -> {streams, def, last, recent}
var _pool: Array[AudioStreamPlayer3D] = []
var _meta: Array = []                        # [id, priority, start ms, gain dB, end ms, follow velocity or null]
var _flat: Array[AudioStreamPlayer] = []
var _flat_meta: Array = []
var _rays := 0
var _query := PhysicsRayQueryParameters3D.new()
var _rng := RandomNumberGenerator.new()
var _task := -1
var stats := {played = 0, culled = 0, stolen = 0, dropped = 0, rays = 0, occluded = 0}


func setup() -> void:
	_query.collision_mask = Defs.L_WORLD
	var t := Bank.table()
	for id: StringName in t:
		_sounds[id] = {streams = [], def = t[id], bag = [], recent = []}
	for i in FLAT_VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_flat.append(p)
		_flat_meta.append([&"", 0, 0, 0.0, 0])
	_task = WorkerThreadPool.add_task(_load_all, false, "audio load")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)


func _load_all() -> void:
	for id: StringName in _sounds:
		if not is_inside_tree():
			return
		_load_one(id)


func _load_one(id: StringName) -> Array:
	var a := []
	var i := 1
	while true:
		var path := "%s%s_%d.wav" % [Bank.DIR, id, i]
		if not ResourceLoader.exists(path):
			break
		a.append(load(path))
		i += 1
	_sounds[id].streams = a          # one assignment: safe to race with the main thread doing the same
	return a


func set_budget(n: int) -> void:
	while _pool.size() < n:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.attenuation_filter_db = -30.0
		p.panning_strength = 1.0
		p.max_db = 3.0
		add_child(p)
		_pool.append(p)
		_meta.append([&"", 0, 0, -80.0, 0, null])
	while _pool.size() > n:
		_pool.pop_back().queue_free()
		_meta.pop_back()


func has(id: StringName) -> bool:
	return _sounds.has(id)


func ids() -> Array:
	return _sounds.keys()


func streams(id: StringName) -> Array:
	var a: Array = _sounds[id].streams
	return a if not a.is_empty() else _load_one(id)


func nearest_listener(pos: Vector3) -> Vector3:
	var best := pos
	var bd := INF
	for l in listeners:
		var d := l.distance_squared_to(pos)
		if d < bd:
			bd = d
			best = l
	return best


## Never the same take twice in a row, every take once per round.
func _pick(s: Dictionary, list: Array) -> AudioStream:
	var bag: Array = s.bag
	if bag.is_empty():
		for i in list.size():
			bag.append(i)
		for i in range(bag.size() - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var x: int = bag[i]
			bag[i] = bag[j]
			bag[j] = x
	return list[mini(bag.pop_back(), list.size() - 1)]


## Counts live instances and forgets finished ones. Returns false when this sound is already dense enough.
func _admit(s: Dictionary, now: int, pos: Vector3) -> bool:
	var rec: Array = s.recent
	while not rec.is_empty() and rec[0][0] < now:
		rec.pop_front()
	if rec.size() >= int(s.def[6]):
		return false
	for r: Array in rec:
		if now - r[2] < 28 and pos.distance_squared_to(r[1]) < 1.0:
			return false                     # the same event reported twice
	return true


## Returns the voice index or -1.
func play(id: StringName, pos: Vector3, db := 0.0, pitch := 1.0, vel: Variant = null, take := -1) -> int:
	var s: Dictionary = _sounds[id]
	var def: Array = s.def
	if def[2] <= 0.0:
		return play_flat(id, db, pitch, take)
	var ear := nearest_listener(pos)
	var dist := ear.distance_to(pos)
	db += def[1]
	var heard := db + 20.0 * log(def[2] / maxf(dist, 0.05)) / log(10.0)
	if dist > def[3] or heard < -46.0 or listeners.is_empty():
		stats.culled += 1
		return -1
	var now := Time.get_ticks_msec()
	if not _admit(s, now, pos):
		stats.dropped += 1
		return -1
	var list := streams(id)
	if list.is_empty():
		return -1
	var v := _free_voice(def[4], minf(heard, db), now)
	if v < 0:
		stats.dropped += 1
		return -1
	var st: AudioStream = list[clampi(take, 0, list.size() - 1)] if take >= 0 else _pick(s, list)
	pitch = clampf(pitch * time_pitch * (1.0 + _rng.randf_range(-def[5], def[5])), 0.25, 3.0)
	var p := _pool[v]
	p.stream = st
	p.bus = BUS[def[0]]
	p.unit_size = def[2]
	p.max_distance = def[3]
	p.pitch_scale = pitch
	p.global_position = pos
	var cut := OPEN_CUTOFF
	if def[0] == Bank.W and dist > 3.0 and def[4] >= 1 and id != &"city/bell" and _rays < RAYS_PER_FRAME and _blocked(ear, pos, dist):
		cut = WALL_CUTOFF
		db -= 7.0
		stats.occluded += 1
	p.attenuation_filter_cutoff_hz = cut
	# The built-in shelf scales with distance attenuation; behind a wall it has to bite up close too.
	p.attenuation_filter_db = -30.0 if cut == OPEN_CUTOFF else -52.0
	p.volume_db = db
	p.play()
	var end := now + int(st.get_length() * 1000.0 / pitch)
	_meta[v] = [id, def[4], now, minf(heard, db), end, vel]
	s.recent.append([end, pos, now])
	stats.played += 1
	return v


func play_flat(id: StringName, db := 0.0, pitch := 1.0, take := -1) -> int:
	var s: Dictionary = _sounds[id]
	var def: Array = s.def
	var now := Time.get_ticks_msec()
	if not _admit(s, now, Vector3(randf() * 1e3, 0, 0)):
		return -1
	var list := streams(id)
	if list.is_empty():
		return -1
	var best := -1
	for i in _flat.size():
		if not _flat[i].playing:
			best = i
			break
	if best < 0:
		var low := 99
		for i in _flat.size():
			if _flat_meta[i][1] < low:
				low = _flat_meta[i][1]
				best = i
		if low > def[4]:
			return -1
	var p := _flat[best]
	p.stream = list[clampi(take, 0, list.size() - 1)] if take >= 0 else _pick(s, list)
	p.bus = BUS[def[0]]
	p.volume_db = db + def[1]
	p.pitch_scale = clampf(pitch * (1.0 + _rng.randf_range(-def[5], def[5])), 0.25, 3.0)
	p.play()
	var end := now + int(p.stream.get_length() * 1000.0 / p.pitch_scale)
	_flat_meta[best] = [id, def[4], now, 0.0, end]
	s.recent.append([end, Vector3.INF, now])
	stats.played += 1
	return best


func _free_voice(priority: int, loud: float, now: int) -> int:
	var worst := -1
	var score := INF
	for i in _pool.size():
		var m: Array = _meta[i]
		if m[4] <= now or not _pool[i].playing:
			return i
		# old and quiet voices of low priority go first
		var sc: float = m[1] * 12.0 + m[3] - (now - m[2]) * 0.012
		if sc < score:
			score = sc
			worst = i
	if worst >= 0 and priority * 12.0 + loud > score:
		stats.stolen += 1
		return worst
	return -1


func _blocked(from: Vector3, to: Vector3, dist: float) -> bool:
	var w := get_world_3d()
	if w == null or w.direct_space_state == null:
		return false
	_rays += 1
	stats.rays += 1
	_query.from = from
	_query.to = to + (from - to) / dist * 0.35 + Vector3(0, 0.12, 0)
	return not w.direct_space_state.intersect_ray(_query).is_empty()


## True if a wall stands between the nearest listener and pos. Costs a ray; call sparingly.
func occluded(pos: Vector3) -> bool:
	var ear := nearest_listener(pos)
	var d := ear.distance_to(pos)
	return d > 2.0 and _blocked(ear, pos, d)


func tick(delta: float) -> void:
	_rays = 0
	var now := Time.get_ticks_msec()
	for i in _pool.size():
		var m: Array = _meta[i]
		if m[5] != null and m[4] > now:
			_pool[i].global_position += m[5] * delta


func stop_all() -> void:
	for p in _pool:
		p.stop()
	for p in _flat:
		if p.bus != &"UI":
			p.stop()


func active() -> int:
	var n := 0
	var now := Time.get_ticks_msec()
	for m: Array in _meta:
		n += 1 if m[4] > now else 0
	return n
