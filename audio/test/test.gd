extends Node3D
## tools/run.sh --headless --scene res://audio/test/test.tscn -- [--only=name]
## Loads every stream, fires every Events signal at the real module and measures what reaches the Master bus.

class FakeBalls extends Node3D:
	signal near_miss(pid: int, pos: Vector3, speed: float)
	var list: Array[Dictionary] = []
	func active_near(_p: Vector3, _r: float) -> Array[Dictionary]: return list

class FakeWorld extends Node3D:
	var enc := 0.3
	var snow := true
	func enclosure(_p: Vector3) -> float: return enc
	func is_snow(_p: Vector3) -> bool: return snow
	func lamp_positions() -> PackedVector3Array: return PackedVector3Array([Vector3(3, 4, 0), Vector3(20, 4, 0)])

class FakeSnowmen extends Node3D:
	var list: Array[Dictionary] = []
	func positions() -> Array[Dictionary]: return list

class FakePowerups extends Node3D:
	func active() -> Array[Dictionary]: return [{uid = 1, power = 0, pos = Vector3(2, 0, 2)}]

var audio: Node3D
var cam: Camera3D
var cap: AudioEffectCapture
var fails := 0
var heard: Array = []


func check(ok: bool, what: String) -> void:
	print("  ok    " if ok else "  FAIL  ", what)
	fails += 0 if ok else 1


func wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _ready() -> void:
	Game.balls = FakeBalls.new()
	Game.world = FakeWorld.new()
	Game.snowmen = FakeSnowmen.new()
	Game.powerups = FakePowerups.new()
	for n: Node in [Game.balls, Game.world, Game.snowmen, Game.powerups]:
		add_child(n)
	cam = Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.7, 0)
	cam.make_current()
	audio = load("res://audio/audio.tscn").instantiate()
	Game.audio = audio
	add_child(audio)
	cap = AudioEffectCapture.new()
	cap.buffer_length = 4.0
	AudioServer.add_bus_effect(0, cap)
	audio.caption.connect(func(t: String, p: Vector3) -> void: heard.append([t, p]))
	await wait(1.0)
	for t: String in ["streams", "events", "voices", "settings", "levels", "loops", "music", "occlusion", "listeners", "cost"]:
		if Game.arg("only", t) == t:
			print("== ", t)
			await call("t_" + t)
	print("AUDIO TESTS: ", "ALL PASS" if fails == 0 else "%d FAILED" % fails)
	get_tree().quit(1 if fails else 0)


## Peak and RMS (dB) of what the Master bus carried during `s` seconds.
func measure(s: float) -> Array:
	cap.clear_buffer()
	var peak := 0.0
	var sum := 0.0
	var n := 0
	var end := Time.get_ticks_msec() + int(s * 1000)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		for v in cap.get_buffer(cap.get_frames_available()):
			peak = maxf(peak, maxf(absf(v.x), absf(v.y)))
			sum += (v.x * v.x + v.y * v.y) * 0.5
			n += 1
	return [linear_to_db(maxf(peak, 1e-6)), linear_to_db(sqrt(maxf(sum / maxf(n, 1), 1e-12))), n]


func t_streams() -> void:
	var total := 0
	var bytes := 0
	var bad := []
	for id: StringName in audio.voices.ids():
		var a: Array = audio.voices.streams(id)
		if a.size() < 2 or a.any(func(s: Variant) -> bool: return not s is AudioStreamWAV or s.get_length() < 0.03 or s.get_length() > 12.0):
			bad.append(id)
		total += a.size()
		for s: AudioStreamWAV in a:
			bytes += s.data.size()
	check(bad.is_empty(), "%d ids, %d one-shot streams, %.1f MB in memory %s" % [audio.voices.ids().size(), total, bytes / 1e6, bad])
	for d: Dictionary in [audio.Bank.LOOPS, audio.Bank.MUSIC]:
		for k: String in d:
			var s: AudioStreamOggVorbis = audio.Bank.loop(k)
			check(s != null and s.get_length() > 1.5, "%s %.3f s loop=%s" % [k, s.get_length(), s.loop])
	# every file on disk is reachable through the bank
	var orphans := []
	for dir in DirAccess.get_directories_at("res://audio/sfx"):
		for f in DirAccess.get_files_at("res://audio/sfx/" + dir):
			if f.ends_with(".wav") and not audio.voices.has(StringName(dir + "/" + f.get_basename().rsplit("_", true, 1)[0])):
				orphans.append(dir + "/" + f)
	check(orphans.is_empty(), "no orphan files %s" % [orphans])


func fired(f: Callable) -> Array:
	var before := {}
	for id: StringName in audio.voices._sounds:
		before[id] = audio.voices._sounds[id].recent.size()
		audio.voices._sounds[id].recent.clear()
		before[id] = 0
	audio._ball_seen.clear()
	f.call()
	var out := []
	for id: StringName in audio.voices._sounds:
		if audio.voices._sounds[id].recent.size() > before[id]:
			out.append(String(id))
	return out


func t_events() -> void:
	Game.state = Game.State.PLAYING
	var p := Vector3(2, 1, -3)
	var ball := {id = 1, owner = 1, team = 0, pos = p, vel = Vector3(0, 2, -18), radius = 0.05, damage = 12.0, type = Defs.Ball.NORMAL}
	var cases := {
		ball_thrown = [func() -> void: Events.ball_thrown.emit(ball), "throw/whoosh"],
		shield_blocked = [func() -> void: Events.shield_blocked.emit({pid = 1, ball = ball, pos = p, normal = Vector3.UP, speed = 15.0, deflected = false}), "shield/clang"],
		player_damaged = [func() -> void: Events.player_damaged.emit({pid = 1, amount = 12.0, source = 0, pos = p, dir = Vector3.FORWARD, health = 50.0, headshot = true}), "impact/head"],
		player_ko = [func() -> void: Events.player_ko.emit(1, 0), "player/ko"],
		player_respawned = [func() -> void: Events.player_respawned.emit(1), "player/respawn"],
		snowball_scooped = [func() -> void: Events.snowball_scooped.emit(1, 1, p), "snow/scoop"],
		snowball_packed = [func() -> void: Events.snowball_packed.emit(1, 1, 0.6), "snow/pack"],
		footstep = [func() -> void: Events.footstep.emit(1, p, 0.8), "foot/deep"],
		snowman_spawned = [func() -> void: Events.snowman_spawned.emit(1001, Defs.Snowman.GRUNT, p), "snowman/spawn"],
		snowman_hit = [func() -> void: Events.snowman_hit.emit({id = 1001, kind = 0, zone = "head", amount = 10, health = 20, pos = p, source = 1}), "impact/snowman_head"],
		snowman_died = [func() -> void: Events.snowman_died.emit({id = 1001, kind = 0, pos = p, killer = 1}), "snowman/death"],
		snowman_windup = [func() -> void: Events.snowman_windup.emit(1002, p), "snowman/windup"],
		snowman_taunt = [func() -> void: Events.snowman_taunt.emit(1002, p), "snowman/taunt"],
		powerup_spawned = [func() -> void: Events.powerup_spawned.emit(5, 0, p), "power/spawn"],
		powerup_collected = [func() -> void: Events.powerup_collected.emit(1, Defs.Power.COCOA, p), "power/warm_pickup"],
		powerup_expired = [func() -> void: Events.powerup_expired.emit(1, Defs.Power.SPEED_SKATES), "power/speed_expire"],
		match_state = [func() -> void: Events.match_state.emit("countdown", {left = 3}), "match/tick"],
		wave_started = [func() -> void: Events.wave_started.emit(2, 5), "match/wave_horn"],
		wave_cleared = [func() -> void: Events.wave_cleared.emit(2), ""],
		score_changed = [func() -> void: Events.score_changed.emit(1, 5, "bonus"), "match/score"],
		announce = [func() -> void:
			audio._phase = "playing"
			Events.announce.emit("Hill moved", 2), "match/hill"],
		ui_sound = [func() -> void: Events.ui_sound.emit("click"), "ui/click"],
		toast = [func() -> void: Events.toast.emit("hello"), "ui/toast"],
	}
	# all signals declared by Events must be covered here
	for s in Events.get_script().get_script_signal_list():
		if s.name != "ball_impact" and not cases.has(s.name):
			check(false, "signal %s has no sound mapping test" % s.name)
	for k: String in cases:
		var got := fired(cases[k][0])
		await wait(0.04)
		if cases[k][1] == "":
			check(audio.music._sting.playing, "%s -> sting" % k)
		else:
			check(cases[k][1] in got, "%s -> %s" % [k, got])
	for surf: String in audio.Bank.SURFACE:
		var got := fired(func() -> void: Events.ball_impact.emit({ball = ball, pos = p, normal = Vector3.UP, surface = surf, speed = 15.0}))
		check(String(audio.Bank.SURFACE[surf]) in got, "ball_impact %s -> %s" % [surf, got])
		await wait(0.04)
	for ty: int in Defs.Ball.values():
		var b2 := ball.duplicate()
		b2.type = ty
		b2.radius = Defs.BALL_DEFS[ty].radius
		var got := fired(func() -> void: Events.ball_impact.emit({ball = b2, pos = p, normal = Vector3.UP, surface = "brick", speed = 15.0}))
		check(not got.is_empty(), "ball type %s -> %s" % [Defs.BALL_DEFS[ty].name, got])
		await wait(0.04)
	for pw: int in Defs.Power.values():
		var got := fired(func() -> void: Events.powerup_collected.emit(1, pw, p)) + fired(func() -> void: Events.powerup_expired.emit(1, pw))
		check(got.size() == 2, "power %d -> %s" % [pw, got])
	for k in ["hover", "click", "back", "slider", "toggle", "error", "open", "close"]:
		await wait(0.05)
		check("ui/" + k in fired(func() -> void: Events.ui_sound.emit(k)), "ui " + k)
	check(fired(func() -> void:
		Events.shield_blocked.emit({pid = 1, ball = ball, pos = p, normal = Vector3.UP, speed = 15.0, deflected = true})
		Events.ball_impact.emit({ball = ball, pos = p, normal = Vector3.UP, surface = "shield", speed = 15.0})) == ["shield/ring"], "one hit reported twice sounds once")
	var king := fired(func() -> void: Events.snowman_spawned.emit(1100, Defs.Snowman.KING, p))
	check("king/roar" in king and "match/boss_horn" in king, "King -> %s" % [king])
	await wait(0.3)
	check("king/death" in fired(func() -> void: Events.snowman_died.emit({id = 1100, kind = Defs.Snowman.KING, pos = p, killer = 1})), "King dies")
	audio._hook_balls()
	check("throw/near_miss" in fired(func() -> void: Game.balls.near_miss.emit(1, cam.position + Vector3(0.4, 0, 0), 20.0)), "near miss")
	Game.world.snow = false
	check(not "foot/deep" in fired(func() -> void: Events.footstep.emit(1, p, 0.8)), "footsteps change with the ground")
	Game.world.snow = true
	audio.play(&"no/such_sound", p)
	Settings.put("access/captions", true)
	heard.clear()
	audio._caption_last.clear()
	audio.play(&"king/slam", p)
	audio.play(&"shield/ring", p)
	check(heard.size() == 2 and heard[0][1] == p, "captions %s" % [heard])
	Settings.put("access/captions", false)
	Events.match_state.emit("results", {winner_pid = 1})
	check(audio.music._sting.playing and audio.music._sting.stream.resource_path.contains("win"), "results -> win sting")
	audio._phase = "playing"
	await wait(1.0)


func t_voices() -> void:
	for n in [16, 96, 48]:
		Settings.put("audio/voices", n)
		check(audio.voices._pool.size() == n, "budget %d" % n)
	Settings.put("audio/voices", 16)
	audio.voices.stop_all()
	await wait(0.1)
	var ids := [&"impact/brick", &"foot/deep", &"impact/wood", &"snow/scoop", &"impact/metal", &"throw/whoosh"]
	for i in 200:
		audio.play(ids[i % 6], Vector3(randf_range(-12, 12), 1, randf_range(-12, 12)))
	check(audio.voices.active() <= 16, "200 requests, %d active, %s" % [audio.voices.active(), audio.voices.stats])
	var before: int = audio.voices.stats.stolen
	check(audio.voices.play(&"impact/explosion", Vector3(0, 0, -6)) >= 0 and audio.voices.stats.stolen >= before, "an explosion always gets a voice")
	check(audio.voices.play(&"foot/deep", Vector3(0, 0, -300)) < 0, "far sounds are culled")
	Settings.put("audio/voices", 48)
	await wait(1.5)


func t_settings() -> void:
	for k: String in audio.VOLUME:
		var bus := AudioServer.get_bus_index(audio.VOLUME[k])
		Settings.put(k, 0.5)
		var half := AudioServer.get_bus_volume_db(bus)
		Settings.put(k, 0.0)
		check(AudioServer.is_bus_mute(bus) and absf(half + 12.04) < 0.1, "%s: 50%% = %.1f dB, 0%% mutes" % [k, half])
		Settings.put(k, Settings.by_key[k].default)
		check(not AudioServer.is_bus_mute(bus), "%s back" % k)
	Settings.put("audio/hrtf", false)
	check(not AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index("World"), 0), "street reverb off")
	Settings.put("audio/hrtf", true)
	audio.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(AudioServer.is_bus_mute(0), "muted in background")
	Settings.put("audio/mute_unfocused", false)
	check(not AudioServer.is_bus_mute(0), "unless told otherwise")
	Settings.put("audio/mute_unfocused", true)
	audio.notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	Settings.put("audio/hit_tone", false)
	check(not "match/hit_tick" in fired(func() -> void: Events.snowman_hit.emit({id = 1001, kind = 0, zone = "torso", amount = 1, health = 20, pos = Vector3.ZERO, source = 1})), "hit tone off")
	Settings.put("audio/hit_tone", true)
	Settings.put("audio/whoosh", 0.0)
	check(fired(func() -> void: Game.balls.near_miss.emit(1, cam.position + Vector3(0.4, 0, 0), 20.0)).is_empty(), "whoosh off")
	Settings.put("audio/whoosh", 1.0)
	# mono: a hard-right sound must be equal in both ears
	Settings.put("access/mono", true)
	Settings.put("audio/ambience", 0.0)
	Settings.put("audio/music", 0.0)
	await wait(0.8)
	cap.clear_buffer()
	audio.play(&"impact/metal", Vector3(4, 1.7, 0))
	await wait(0.5)
	var diff := 0.0
	var side := 0.0
	for v in cap.get_buffer(cap.get_frames_available()):
		diff = maxf(diff, absf(v.x - v.y))
		side = maxf(side, absf(v.y))
	check(side > 0.01 and diff < 0.001, "mono: peak %.3f, L-R %.5f" % [side, diff])
	Settings.put("access/mono", false)
	await wait(0.5)
	cap.clear_buffer()
	audio.play(&"impact/metal", Vector3(4, 1.7, 0))
	await wait(0.5)
	var l := 0.0
	var r := 0.0
	for v in cap.get_buffer(cap.get_frames_available()):
		l += v.x * v.x
		r += v.y * v.y
	check(r > l * 3.0, "stereo: right ear louder by %.1f dB" % (10.0 * log(r / l) / log(10.0)))


func t_levels() -> void:
	Settings.put("audio/ambience", 0.0)
	Settings.put("audio/music", 0.0)
	await wait(1.0)
	for c: Array in [["snow/scoop", 0.8], ["foot/deep", 1.7], ["throw/whoosh", 0.7], ["impact/snow", 6.0], ["impact/brick", 6.0], ["impact/brick", 25.0], ["shield/clang", 0.6], ["impact/explosion", 5.0], ["impact/explosion", 40.0], ["snowman/growl", 6.0], ["king/roar", 15.0], ["throw/near_miss", 0.6], ["city/bell", 95.0]]:
		audio.voices.stop_all()
		await wait(0.25)
		audio.play(StringName(c[0]), Vector3(0, 1.7, -c[1]))
		var m: Array = await measure(0.8)
		check(m[0] < 0.0 and m[0] > -50.0, "%s at %.1f m: peak %.1f dB, rms %.1f dB" % [c[0], c[1], m[0], m[1]])
	for i in 40:
		audio.play(&"impact/explosion" if i % 8 == 0 else &"impact/brick", Vector3(randf_range(-4, 4), 1.7, randf_range(-4, 4)))
		if i % 5 == 0:
			await get_tree().process_frame
	var m2: Array = await measure(1.0)
	check(m2[0] <= -0.5, "limiter holds a barrage: peak %.2f dB" % m2[0])
	Settings.put("audio/ambience", 0.8)
	Settings.put("audio/music", 0.55)


## Render each loop through the engine's own decoder across its seam.
func t_loops() -> void:
	for d: Dictionary in [audio.Bank.LOOPS, audio.Bank.MUSIC]:
		for k: String in d:
			if k in ["win", "lose", "clear"]:
				continue
			var s: AudioStreamOggVorbis = audio.Bank.loop(k)
			var pb := s.instantiate_playback()
			pb.start(s.beat_count * 60.0 / s.bpm - 0.5)
			var a: PackedVector2Array = pb.mix_audio(1.0, 44100)
			# worst local jump (second difference) anywhere vs. longest silence: a gap or click would show in either
			var worst := 0.0
			var at := 0
			var run := 0
			var gap := 0
			var all := []
			for i in range(2, a.size()):
				var j := absf(a[i].x - 2.0 * a[i - 1].x + a[i - 2].x)
				all.append(j)
				if j > worst:
					worst = j
					at = i
				run = run + 1 if a[i].length_squared() < 1e-12 else 0
				gap = maxi(gap, run)
			all.sort()
			var near_seam := 0.0
			for i in range(22050 - 40, 22050 + 40):
				near_seam = maxf(near_seam, absf(a[i].x - 2.0 * a[i - 1].x + a[i - 2].x))
			check(a.size() == 44100 and pb.get_loop_count() >= 1 and gap < 30 and near_seam <= all[int(all.size() * 0.999)] * 2.5,
				"%s: seam %.4f, p99.9 %.4f, worst %.4f at %d, longest silence %d smp" % [k, near_seam, all[int(all.size() * 0.999)], worst, at, gap])


func t_music() -> void:
	Settings.put("audio/sfx", 0.0)
	Settings.put("audio/ambience", 0.0)
	audio._on_state(Game.State.MENU, 0)
	await wait(3.2)
	var m: Array = await measure(1.5)
	check(audio.music._menu.playing and m[1] > -45.0, "menu waltz: rms %.1f dB" % m[1])
	audio._on_state(Game.State.LOADING, 0)
	audio._on_state(Game.State.PLAYING, 0)
	Game.state = Game.State.PLAYING
	for h: Array in [[0.0, false], [0.4, false], [0.95, false], [0.9, true]]:
		audio._king = 1100 if h[1] else 0
		audio._phase = "playing"
		var end := Time.get_ticks_msec() + 3500
		while Time.get_ticks_msec() < end:
			audio._heat_events = h[0]
			audio.music.heat = h[0]
			await get_tree().process_frame
		m = await measure(1.2)
		check(m[1] > -50.0, "heat %.2f boss %s: stems %s rms %.1f peak %.1f" % [h[0], h[1], audio.music._mix.map(func(x: float) -> float: return snappedf(x, 0.01)), m[1], m[0]])
	audio._king = 0
	Settings.put("audio/sfx", 1.0)
	Settings.put("audio/ambience", 0.8)


func t_occlusion() -> void:
	var wall := StaticBody3D.new()
	wall.collision_layer = Defs.L_WORLD
	var cs := CollisionShape3D.new()
	cs.shape = BoxShape3D.new()
	cs.shape.size = Vector3(20, 20, 0.5)
	wall.add_child(cs)
	add_child(wall)
	wall.position = Vector3(0, 0, -5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var a: int = audio.voices.play(&"impact/brick", Vector3(0, 1.7, -10))
	var b: int = audio.voices.play(&"impact/brick", Vector3(0, 1.7, 10))
	check(audio.voices._pool[a].attenuation_filter_cutoff_hz < 1000.0 and audio.voices._pool[b].attenuation_filter_cutoff_hz > 4000.0, "wall muffles, open street does not")
	wall.queue_free()


func t_listeners() -> void:
	# two couch viewports: both listen, the root (nobody's view) does not
	var players := Node3D.new()
	players.set_script(preload("res://audio/test/fake_players.gd"))
	add_child(players)
	Game.players = players
	var vps := []
	for i in 2:
		var vp := SubViewport.new()
		vp.world_3d = get_viewport().world_3d
		vp.size = Vector2i(64, 64)
		add_child(vp)
		var c := Camera3D.new()
		vp.add_child(c)
		c.position = Vector3(40.0 * i, 1.7, 0)
		c.make_current()
		vps.append(vp)
		players.cams.append(c)
	await wait(0.8)
	check(vps[0].audio_listener_enable_3d and vps[1].audio_listener_enable_3d and not get_viewport().audio_listener_enable_3d, "each couch view listens, the root does not")
	check(audio.voices.listeners.size() == 2, "two listeners")
	check(audio.voices.play(&"foot/deep", Vector3(41, 0, 0)) >= 0 and audio.voices.nearest_listener(Vector3(41, 0, 0)).x == 40.0, "nearest listener rule")
	for vp: SubViewport in vps:
		vp.queue_free()
	Game.players = null
	players.queue_free()
	await wait(0.7)
	check(get_viewport().audio_listener_enable_3d and audio.voices.listeners.size() == 1, "root listens again")


func t_cost() -> void:
	for i in 24:
		Game.snowmen.list.append({id = 1000 + i, kind = i % 6, pos = Vector3(cos(i) * (4 + i), 0, sin(i) * (4 + i)), health = 50.0, team = 3})
	for i in 10:
		Game.balls.list.append({id = i + 1, owner = 1005, team = 3, pos = Vector3(i - 5, 2, -8), vel = Vector3(0, 1, 14), type = 0})
	var us := 0
	var all := []
	var n := 0
	for f in 300:
		for s: Dictionary in Game.snowmen.list:
			s.pos += Vector3(0.02, 0, 0)
		if f % 3 == 0:
			audio.play(&"impact/snow", Vector3(randf_range(-9, 9), 0, randf_range(-9, 9)))
		var t := Time.get_ticks_usec()
		audio._process(0.011)
		var d := Time.get_ticks_usec() - t
		us += d
		all.append(d)
		n += 1
		await get_tree().process_frame
	Game.snowmen.list.clear()
	Game.balls.list.clear()
	all.sort()
	check(us / n < 400, "script cost with 24 snowmen, 10 balls: mean %.3f ms, p95 %.3f, p99 %.3f, worst %.3f ms" % [us / 1000.0 / n, all[285] / 1000.0, all[297] / 1000.0, all[-1] / 1000.0])
