extends Node
## Scriptable network peer for net/test/run.py. Prints one JSON object per line, prefixed "NT ".
##   --role=host|client|idle|search   --addr=127.0.0.1  --pose=45 (Hz)  --pose-size=96
##   --do=1.0:ready;2.0:team 2;3:slots 2;4:leave   timed commands     --life=8

var _t := 0.0
var _cmds: Array = []
var _next_status := 0.0
var _pose_acc := 0.0
var _rx := {}      # pid -> [count, worst age, bad payloads, last t, out of order]
var _last_time := 0.0
var _back := 0
var _flood := false


func _ready() -> void:
	say("boot", {roster = Net.roster.values().size(), host = Net.is_host(), online = Net.is_online(), pids = Net.local_pids()})
	Net.connected.connect(func() -> void: say("connected", {pids = Net.local_pids(), peer = Net.my_peer()}))
	Net.disconnected.connect(func(r: String) -> void: say("disconnected", {reason = r, pids = Net.local_pids(), host = Net.is_host()}))
	Net.games_found.connect(func(l: Array) -> void: say("games", {list = l}))
	Net.player_joined.connect(func(p: int) -> void: say("joined", {pid = p}))
	Net.player_left.connect(func(p: int) -> void: say("left", {pid = p}))
	Net.pose_received.connect(_on_pose)
	Events.toast.connect(func(s: String) -> void: say("toast", {text = s}))
	for c in Game.arg("do").split(";", false):
		var kv := c.split(":", true, 1)
		_cmds.append([float(kv[0]), kv[1]])
	match Game.arg("role", "idle"):
		"host": say("host", {err = Net.host()})
		"client": say("join", {err = Net.join(Game.arg("addr", "127.0.0.1"), int(Game.arg("join-port", "0")))})
		"search": Net.start_search()


func say(kind: String, d: Dictionary) -> void:
	d.ev = kind
	d.at = snappedf(_t, 0.001)
	print("NT ", JSON.stringify(d))


func _on_pose(pid: int, b: PackedByteArray, t: float) -> void:
	var r: Array = _rx.get_or_add(pid, [0, 0.0, 0, 0.0, 0])
	r[0] += 1
	r[1] = maxf(r[1], absf(Net.time() - t))
	if b.size() != int(Game.arg("pose-size", "96")) or b[0] != (pid & 0xFF) or b[b.size() - 1] != 0xA5:
		r[2] += 1
	if t <= r[3]:
		r[4] += 1
	r[3] = t


func _process(dt: float) -> void:
	_t += dt
	var nt := Net.time()
	if nt < _last_time:
		_back += 1
	_last_time = nt
	if _flood and Net.is_online():
		for i in 150:
			Net._smp.send_bytes(PackedByteArray([0x50, 0, 0, 0]), 1, 0, 9)
	while _cmds.size() > 0 and _t >= _cmds[0][0]:
		_run(_cmds.pop_front()[1])
	var hz := float(Game.arg("pose", "45"))
	_pose_acc += dt * hz
	if _pose_acc >= 1.0:
		_pose_acc = fmod(_pose_acc, 1.0)
		for pid in Net.local_pids():
			var b := PackedByteArray()
			b.resize(int(Game.arg("pose-size", "96")))
			b[0] = pid & 0xFF
			b[b.size() - 1] = 0xA5
			Net.send_pose(pid, b)
	if _t >= _next_status:
		_next_status = _t + 0.25
		# Wall clock is common to all processes of this machine, so time()-wall compares clocks directly.
		var wall := Time.get_unix_time_from_system()
		say("st", {clock = Net.time() - wall, back = _back, online = Net.is_online(), stats = Net.stats(), rx = _rx,
			roster = Net.roster.values().map(func(e: Dictionary) -> Array: return [e.pid, e.peer, e.slot, e.name, e.team, e.kind, e.ready, e.ping])})
	if _t > float(Game.arg("life", "8")):
		say("end", {})
		get_tree().quit()


func _run(c: String) -> void:
	var a := c.split(" ")
	say("do", {cmd = c})
	match a[0]:
		"ready": Net.set_ready(Net.local_pids()[0], true)
		"team": Net.set_team(Net.local_pids()[0], int(a[1]))
		"steal": Net._sv_team.rpc_id(1, 1, 2)      # not our player: must be ignored
		"slots":
			var s: Array[Dictionary] = []
			for i in int(a[1]):
				s.append({kind = Defs.Kind.GAMEPAD, device = i})
			Net.set_local_slots(s)
		"bot": say("bot", {pid = Net.add_bot("Frosty", 1)})
		"unbot": Net.remove_bot(int(a[1]))
		"name": Settings.put("net/name", a[1])
		"leave": Net.leave()
		"host": say("host", {err = Net.host()})
		"join": say("join", {err = Net.join(a[1])})
		"kick": Net.kick(int(a[1]))
		"state": Game.set_state(int(a[1]))
		"set": Settings.put(a[1], str_to_var(a[2]))
		"search": Net.start_search()
		"nosearch": Net.stop_search()
		"flood":
			_flood = true
		"garbage":
			for i in 400:
				var b := PackedByteArray()
				b.resize(randi_range(1, 200))
				for k in b.size():
					b[k] = randi() & 0xFF
				b[0] = 0x50 + randi_range(0, 4)
				Net._smp.send_bytes(b, 1, 2, 0)
		"quit": get_tree().quit()
