extends Node
## Autoload "Net": LAN sessions, roster, shared clock and pose transport. Contract: docs/ARCHITECTURE.md.
##
## Offline is a host without peers: same code path, is_host() is true, pids are assigned here.
## Every packet that arrives from the network is untrusted: sizes, types and ownership are checked,
## peers are rate limited and nothing is ever decoded into an Object.
##
## ENet channels (use as the last @rpc argument). 0 is Godot's default and also carries the roster,
## so anything sent on 0 after `connected` / a join is ordered after the roster that announced it.
const CH_EVENTS := 1       # suggested: reliable gameplay events (throws, hits)
const CH_STATE := 2        # suggested: unreliable_ordered world state (snowmen)
const CH_POSE := 10        # player poses (raw batches)
const CH_CLOCK := 11       # clock + ping table

const PROTOCOL := 3        # bump when any RPC or packet layout changes
const DISCOVERY_PORT := 24560   # hosts use the first free port of DISCOVERY_PORT .. +3
const DISCOVERY_PORTS := 4
const MULTICAST_GROUP := "239.255.71.9"
const MAX_SLOTS := 5
const MAX_ROSTER := 24     # people + bots
const MAX_NAME := 16
const MAX_POSE := 600      # bytes per pose
const MTU := 1150          # payload per pose packet
const JOIN_TIMEOUT := 6.0

signal roster_changed
signal connected                          # joined someone else's game; roster and clock are valid
signal disconnected(reason: String)       # a join failed or a joined game ended; we are offline again
signal games_found(list: Array)           # discovery results changed
signal pose_received(pid: int, bytes: PackedByteArray, t: float)   # t = sender's time() at send_pose
signal player_joined(pid: int)            # extras; roster_changed is emitted as well
signal player_left(pid: int)

enum Mode { OFFLINE, HOST, JOINING, CLIENT }

## pid -> {pid, peer, slot, name, color, hat, team, kind, ready, ping (ms), device}
## `device` is only meaningful on the machine that owns the player.
var roster: Dictionary = {}

var _mode := Mode.OFFLINE
var _my_peer := 1
var _enet: ENetMultiplayerPeer
var _smp: SceneMultiplayer
var _protocol := PROTOCOL
var _slots: Array[Dictionary] = []        # sanitised local slots
var _slots_default := true
var _next_pid := 1
var _verbose := false
var _set_name := ""
var _set_color := Color.WHITE
var _set_hat := 0

# joining
var _join_t := 0.0
var _join_addr := ""
var _join_label := ""
var _join_port := 0
var _resolve_id := -1
var _fail_reason := ""

# host side
var _pending := {}         # authenticating peer -> {slots, reject_at}
var _limits := {}          # peer -> [tokens, last ticks s, strikes]
var _was_joinable := false

# clock: time() = ticks * _rate + _offset
var _offset := 0.0
var _rate := 1.0
var _target := 0.0
var _samples: Array = []   # [rtt, offset]
var _clock_t0 := 0.0
var _next_ping := 0.0
var _ping_seq := 0
var _ping_ms := 0.0
var _jitter_ms := 0.0
var _next_table := 0.0
var _thread: Thread
var _thread_udp: PacketPeerUDP
var _thread_stop := false
var _thread_mutex := Mutex.new()
var _thread_samples: Array = []
var _clock_port := 0

# poses
var _out: Array = []       # [pid, t, bytes, origin peer]
var _seq_out := {}         # peer -> last seq sent
var _seq_in := {}          # peer -> last seq
var _last_rx := 0.0

# stats
var _st := {}
var _acc := {pose_in = 0, pose_out = 0, pose_lost = 0, pose_seen = 0, pose_bytes_in = 0, pose_bytes_out = 0}
var _st_t := 0.0

# discovery
var _guid := ""
var _responder: PacketPeerUDP
var _resp_tokens := 60.0
var _search: PacketPeerUDP
var _search_nonce := ""
var _search_next := 0.0
var _search_addrs: Array[String] = []
var _games := {}           # guid -> entry
var _games_dirty := false
var _games_emit := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000    # flush after every module has queued this frame's poses
	_smp = multiplayer as SceneMultiplayer
	_smp.allow_object_decoding = false
	_smp.auth_callback = _on_auth
	_smp.auth_timeout = 4.0
	_smp.peer_authenticating.connect(_on_authenticating)
	_smp.peer_authentication_failed.connect(_on_auth_failed)
	_smp.peer_packet.connect(_on_packet)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connection_failed.connect(func() -> void: _drop("No answer from %s. Check the address and that both devices are on the same network." % _join_label))
	multiplayer.server_disconnected.connect(func() -> void:
		_drop(_fail_reason if _fail_reason != "" else "Lost connection to the host."))
	if Game.has_arg("net-protocol"):
		_protocol = int(Game.arg("net-protocol"))
	randomize()
	_guid = "%08x%08x" % [randi(), randi()]
	Settings.watch("adv/log_verbose", self, func(v: bool) -> void: _verbose = v)
	_set_name = _clean_name(Settings.value("net/name"))
	_set_color = Settings.value("net/color")
	_set_hat = Settings.value("net/hat")
	Settings.changed.connect(_on_setting)
	_apply_slots([_default_slot()])
	_late_ready.call_deferred()


func _late_ready() -> void:
	await get_tree().process_frame
	# Main starts OpenXR after autoloads are ready.
	if _slots_default and Game.xr_active:
		_apply_slots([_default_slot()])
	if Game.has_arg("host"):
		var e := host()
		print("NET host: ", error_string(e))
	elif Game.has_arg("join"):
		await get_tree().process_frame
		var e := join(Game.arg("join"), int(Game.arg("join-port", "0")))
		print("NET join: ", error_string(e))


func _exit_tree() -> void:
	if _mode != Mode.OFFLINE and _enet:
		if _mode == Mode.HOST and _smp.get_peers().size() > 0:
			_cl_bye.rpc("The host closed the game.")
			_flush_enet()
			OS.delay_msec(40)
		_enet.close()
	_stop_thread()
	_stop_responder()
	stop_search()


# ---------------------------------------------------------------- queries

func is_host() -> bool:
	return _mode == Mode.OFFLINE or _mode == Mode.HOST


func is_online() -> bool:
	return _mode == Mode.HOST or _mode == Mode.CLIENT


func is_joining() -> bool:
	return _mode == Mode.JOINING


func my_peer() -> int:
	return _my_peer


## Everyone simulated on this machine, bots included (on the host), ordered by slot then pid.
func local_pids() -> Array[int]:
	var a: Array[int] = []
	for pid: int in roster:
		if roster[pid].peer == _my_peer:
			a.append(pid)
	a.sort_custom(func(x: int, y: int) -> bool:
		var sx: int = roster[x].slot if roster[x].slot >= 0 else 999
		var sy: int = roster[y].slot if roster[y].slot >= 0 else 999
		return sx < sy if sx != sy else x < y)
	return a


## People sitting at this machine (no bots).
func local_human_pids() -> Array[int]:
	return local_pids().filter(func(p: int) -> bool: return roster[p].kind != Defs.Kind.BOT)


## Shared clock in seconds. Identical on every peer; never steps back while a session lasts.
## Jumps once when joining (before `connected`). Offline it honours Engine.time_scale and pause.
func time() -> float:
	var now := Time.get_ticks_usec() * 1e-6
	var r := 1.0
	if _mode == Mode.OFFLINE:
		r = 0.0 if get_tree().paused else Engine.time_scale
	if r != _rate:
		_offset += now * (_rate - r)
		_rate = r
	return now * _rate + _offset


## {online, role, ping, jitter, loss, in_kbps, out_kbps, in_pps, out_pps, pose_in, pose_out (per s),
##  pose_bytes_in, pose_bytes_out (per s, payload), clock_error (ms, estimate), clock_spread (ms), peers, silent_for, protocol}
func stats() -> Dictionary:
	var peers := {}
	if _mode == Mode.HOST:
		for id in _smp.get_peers():
			var p := _enet.get_peer(id)
			if p:
				peers[id] = {ping = p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
					loss = p.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / float(ENetPacketPeer.PACKET_LOSS_SCALE)}
	var d := {online = is_online(), role = ["offline", "host", "joining", "client"][_mode], ping = _ping_ms, jitter = _jitter_ms,
		loss = 0.0, in_kbps = 0.0, out_kbps = 0.0, in_pps = 0.0, out_pps = 0.0, pose_in = 0.0, pose_out = 0.0,
		pose_bytes_in = 0.0, pose_bytes_out = 0.0, clock_error = absf(_target - _offset) * 1000.0 if _mode == Mode.CLIENT else 0.0,
		clock_spread = _clock_spread(), peers = peers, protocol = _protocol,
		silent_for = (_now() - _last_rx) if _mode == Mode.CLIENT else 0.0}
	d.merge(_st, true)
	return d


func local_addresses() -> Array[String]:
	var best: Array[String] = []
	var rest: Array[String] = []
	for i in _lan_interfaces():
		for a: String in i.addrs:
			if a.begins_with("192.168.") or a.begins_with("10."):
				best.append(a)
			else:
				rest.append(a)
	best.append_array(rest)
	return best


## Local slot dictionaries as last applied (sanitised).
func local_slots() -> Array[Dictionary]:
	return _slots.duplicate(true)


# ---------------------------------------------------------------- session control

func host() -> Error:
	if _mode == Mode.HOST:
		return OK
	if _mode != Mode.OFFLINE:
		leave()
	var port: int = Settings.value("net/port")
	var peer := ENetMultiplayerPeer.new()
	# A few spare transport slots so that a full game can still answer "full" politely.
	var err := peer.create_server(port, int(Settings.value("net/max_players")) + 4)
	if err != OK:
		_log("cannot host on %d: %s" % [port, error_string(err)])
		Events.toast.emit("Port %d is already in use. Pick another one under Multiplayer." % port
			if err in [ERR_CANT_CREATE, ERR_ALREADY_IN_USE] else "Could not start hosting (%s)." % error_string(err))
		return err
	var t := time()
	_mode = Mode.HOST
	_rate = 1.0
	_offset = t - _now()
	_enet = peer
	_my_peer = 1
	_reset_net_state()
	multiplayer.multiplayer_peer = peer
	for pid: int in roster:
		_next_pid = maxi(_next_pid, pid + 1)
	_start_clock_server(port + 1)
	if Settings.value("net/discoverable"):
		_start_responder()
	_log("hosting on port %d" % port)
	roster_changed.emit()
	return OK


## Result arrives as `connected` or `disconnected(reason)`. Accepts names, IPv4/IPv6 and "host:port".
func join(address: String, port: int = 0) -> Error:
	address = address.strip_edges()
	if address.count(":") == 1:
		var bits := address.split(":")
		address = bits[0]
		if port <= 0:
			port = int(bits[1])
	if port <= 0:
		port = Settings.value("net/port")
	if address == "" or address.length() > 64 or port > 65535:
		return ERR_INVALID_PARAMETER
	if _mode != Mode.OFFLINE:
		leave()
	_mode = Mode.JOINING
	_fail_reason = ""
	_join_t = _now()
	_join_label = address
	_join_port = port
	_resolve_id = -1
	if address == "localhost":
		address = "127.0.0.1"
	if address.is_valid_ip_address():
		return _open_client(address)
	_join_addr = address
	_resolve_id = IP.resolve_hostname_queue_item(address, IP.TYPE_ANY)
	if _resolve_id == IP.RESOLVER_INVALID_ID:
		_mode = Mode.OFFLINE
		return ERR_CANT_RESOLVE
	return OK


func _open_client(ip: String) -> Error:
	_join_addr = ip
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, _join_port)
	if err != OK:
		_mode = Mode.OFFLINE
		return err
	_enet = peer
	_reset_net_state()
	multiplayer.multiplayer_peer = peer
	_log("joining %s:%d" % [ip, _join_port])
	return OK


## Back to offline. Silent: `disconnected` is only for things the player did not ask for.
func leave() -> void:
	if _mode == Mode.OFFLINE:
		return
	_log("leaving")
	if _mode == Mode.HOST and _smp.get_peers().size() > 0:
		_cl_bye.rpc("The host closed the game.")
		_flush_enet()
	_go_offline()


func kick(pid: int, reason := "The host removed you from the game.") -> void:
	if _mode == Mode.HOST and roster.has(pid) and roster[pid].peer != 1:
		var peer: int = roster[pid].peer
		if peer in _alive_peers():
			_cl_bye.rpc_id(peer, reason)
		_flush_enet()
		_disconnect_soon(peer)


func _drop(reason: String) -> void:
	if _mode == Mode.OFFLINE:
		return
	_log("dropped: " + reason)
	_go_offline()
	disconnected.emit(reason)


func _go_offline() -> void:
	var t := time()
	var old := _enet
	var was_host := _mode == Mode.HOST
	_mode = Mode.OFFLINE
	_enet = null
	_my_peer = 1
	_rate = 1.0
	_offset = t - _now()     # the clock carries on from where it was
	_stop_thread()
	_stop_responder()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old:
		_linger(old)
	_pending.clear()
	_limits.clear()
	_out.clear()
	_st = {}
	_ping_ms = 0.0
	if was_host:
		for pid: int in roster.keys():
			if roster[pid].peer != 1 or roster[pid].kind == Defs.Kind.BOT:
				_erase(pid)
	else:
		roster.clear()
		_next_pid = 1
	_sync_own_slots()
	roster_changed.emit()


## Lets queued goodbyes reach the wire before the socket closes.
func _linger(peer: ENetMultiplayerPeer) -> void:
	for i in 8:
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			return
		peer.poll()
		while peer.get_available_packet_count() > 0:
			peer.get_packet()
		await get_tree().create_timer(0.03, true, false, true).timeout
	peer.close()


func _reset_net_state() -> void:
	_pending.clear()
	_limits.clear()
	_seq_in.clear()
	_seq_out.clear()
	_out.clear()
	_samples.clear()
	_last_rx = _now()
	_clock_t0 = _now()
	_next_ping = 0.0
	_st_t = _now()
	for k: String in _acc:
		_acc[k] = 0


# ---------------------------------------------------------------- local slots and roster

## [{kind, device, name, color, hat}]; missing keys follow the Multiplayer settings.
## Slot order is identity: slot i keeps its pid while it exists.
func set_local_slots(slots: Array) -> void:
	var a: Array[Dictionary] = []
	for s in slots:
		if s is Dictionary and a.size() < MAX_SLOTS:
			var d := _default_slot()
			d.merge(s, true)
			d.follow = not s.has("name") or a.is_empty()
			if not s.has("name") and a.size() > 0:
				d.name = "%s %d" % [_set_name.left(MAX_NAME - 2), a.size() + 1]
			if not s.has("color") and a.size() > 0:
				d.color = Color.from_hsv(fposmod(_set_color.h + 0.21 * a.size(), 1.0), 0.7, 0.85)
			a.append(d)
	_slots_default = a.is_empty()
	if a.is_empty():
		a.append(_default_slot())
	_apply_slots(a)


func set_team(pid: int, team: int) -> void:
	if is_host():
		_do_team(pid, team)
	elif _mode == Mode.CLIENT:
		_sv_team.rpc_id(1, pid, team)


func set_ready(pid: int, ready: bool) -> void:
	if is_host():
		_do_ready(pid, ready)
	elif _mode == Mode.CLIENT:
		_sv_ready.rpc_id(1, pid, ready)


## Host only. Returns the pid or -1.
func add_bot(bot_name := "Bot", team: int = Defs.Team.NONE) -> int:
	if not is_host() or roster.size() >= MAX_ROSTER:
		return -1
	var hue := fposmod(_next_pid * 0.381966, 1.0)
	var pid := _add(1, -1, {name = bot_name, color = Color.from_hsv(hue, 0.65, 0.85), hat = 1 + _next_pid % 4, kind = Defs.Kind.BOT, device = -1})
	roster[pid].team = clampi(team, 0, Defs.Team.SNOWMEN)
	roster[pid].ready = true
	_push_roster()
	player_joined.emit(pid)
	return pid


func remove_bot(pid: int) -> void:
	if is_host() and roster.has(pid) and roster[pid].kind == Defs.Kind.BOT:
		_erase(pid)
		_push_roster()


func _default_slot() -> Dictionary:
	return {kind = Defs.Kind.VR if Game.xr_active else Defs.Kind.KEYBOARD, device = 0, name = _set_name, color = _set_color, hat = _set_hat, follow = true}


func _on_setting(key: String, v: Variant) -> void:
	match key:
		"net/name", "net/color", "net/hat":
			var old := {name = _set_name, color = _set_color, hat = _set_hat}
			match key:
				"net/name": _set_name = _clean_name(v)
				"net/color": _set_color = v
				"net/hat": _set_hat = v
			var now := {name = _set_name, color = _set_color, hat = _set_hat}
			var a := _slots.duplicate(true)
			var f := key.get_slice("/", 1)
			if a.size() > 0 and a[0][f] == old[f]:
				a[0][f] = now[f]
				_apply_slots(a)
		"net/discoverable":
			if _mode == Mode.HOST:
				if v:
					_start_responder()
				else:
					_stop_responder()
		"net/port":
			if _mode == Mode.HOST:
				Events.toast.emit("The new port is used the next time you host.")


func _apply_slots(a: Array) -> void:
	_slots.clear()
	for s: Dictionary in a:
		var c := _clean_slot(s)
		c.follow = s.get("follow", false)
		_slots.append(c)
	if is_host():
		_sync_own_slots()
		_push_roster()
	elif _mode == Mode.CLIENT:
		_sv_slots.rpc_id(1, _slots_wire())


func _sync_own_slots() -> void:
	_sync_slots(1, _slots)


## Makes the roster entries of `peer` match its slots, keeping pids. Returns false if some did not fit.
func _sync_slots(peer: int, slots: Array) -> bool:
	var have := {}
	for pid: int in roster.keys():
		var e: Dictionary = roster[pid]
		if e.peer == peer and e.kind != Defs.Kind.BOT:
			if e.slot >= slots.size():
				_erase(pid)
			else:
				have[e.slot] = pid
	var ok := true
	for i in slots.size():
		var s: Dictionary = slots[i]
		if have.has(i):
			var e: Dictionary = roster[have[i]]
			e.name = _unique_name(s.name, e.pid)
			e.color = s.color
			e.hat = s.hat
			e.kind = s.kind
			e.device = s.device
		elif _mode == Mode.HOST and human_count() >= int(Settings.value("net/max_players")):
			ok = false
		else:
			var pid := _add(peer, i, s)
			player_joined.emit(pid)
	return ok


func human_count() -> int:
	var n := 0
	for pid: int in roster:
		if roster[pid].kind != Defs.Kind.BOT:
			n += 1
	return n


func _add(peer: int, slot: int, s: Dictionary) -> int:
	var pid := 0
	if _mode == Mode.OFFLINE:
		pid = 1
		while roster.has(pid):
			pid += 1
	else:
		# Pids are not reused right away so late events never hit the wrong person.
		while roster.has(_next_pid) or _next_pid < 1 or _next_pid >= Defs.SNOWMAN_ID_BASE:
			_next_pid = 1 if _next_pid >= Defs.SNOWMAN_ID_BASE - 1 else _next_pid + 1
		pid = _next_pid
		_next_pid += 1
	roster[pid] = {pid = pid, peer = peer, slot = slot, name = _unique_name(_clean_name(s.name), pid), color = s.color, hat = s.hat,
		team = Defs.Team.NONE, kind = s.kind, ready = false, ping = 0, device = s.device}
	return pid


func _erase(pid: int) -> void:
	if roster.erase(pid):
		player_left.emit(pid)


func _do_team(pid: int, team: int) -> void:
	team = clampi(team, 0, Defs.Team.SNOWMEN)
	if roster.has(pid) and roster[pid].team != team:
		roster[pid].team = team
		_push_roster()


func _do_ready(pid: int, ready: bool) -> void:
	if roster.has(pid) and roster[pid].ready != ready:
		roster[pid].ready = ready
		_push_roster()


## Host: replicate and announce the current roster.
func _push_roster() -> void:
	if _mode == Mode.HOST:
		var rows := _roster_wire()
		for id in _alive_peers():
			_cl_roster.rpc_id(id, rows)
	roster_changed.emit()


## Admitted peers whose transport is still up (a peer can be half gone within a frame).
func _alive_peers() -> Array[int]:
	var a: Array[int] = []
	for id in _smp.get_peers():
		var p := _enet.get_peer(id)
		if p and p.get_state() == ENetPacketPeer.STATE_CONNECTED:
			a.append(id)
	return a


func _roster_wire() -> Array:
	var rows := []
	for pid: int in roster:
		var e: Dictionary = roster[pid]
		rows.append([pid, e.peer, e.slot, e.name, e.color, e.hat, e.team, e.kind, e.ready, e.ping])
	return rows


func _slots_wire() -> Array:
	return _slots.map(func(s: Dictionary) -> Array: return [s.kind, s.name, s.color.to_html(false), s.hat])


func _slots_from_wire(v: Variant) -> Array:
	var out := []
	if not v is Array or v.size() < 1 or v.size() > MAX_SLOTS:
		return out
	for r: Variant in v:
		if not (r is Array and r.size() == 4 and _is_num(r[0]) and r[1] is String and r[2] is String and _is_num(r[3])):
			return []
		out.append(_clean_slot({kind = int(r[0]), name = r[1], color = r[2], hat = int(r[3])}))
	return out


func _clean_slot(s: Dictionary) -> Dictionary:
	var c: Variant = s.get("color", _set_color)
	if c is String:
		c = Color.from_string(c.left(9), Color(0.16, 0.55, 0.85))
	elif not c is Color:
		c = _set_color
	c.a = 1.0
	return {kind = clampi(int(s.get("kind", Defs.Kind.KEYBOARD)), Defs.Kind.VR, Defs.Kind.GAMEPAD), device = int(s.get("device", 0)),
		name = _clean_name(s.get("name", "")), color = c.clamp(), hat = clampi(int(s.get("hat", 0)), 0, 15)}


static func _is_num(v: Variant) -> bool:
	return (v is int) or (v is float and is_finite(v) and absf(v) < 1e9)


static func _clean_name(v: Variant) -> String:
	var s := str(v).left(64) if v is String or v is StringName else ""
	var out := ""
	for i in s.length():
		var c := s.unicode_at(i)
		# control, bidi overrides, zero-width, private use; brackets would be BBCode in RichTextLabels
		if c < 32 or (c >= 127 and c < 160) or (c >= 0x200B and c <= 0x200F) or (c >= 0x2028 and c <= 0x202E) \
				or (c >= 0x2060 and c <= 0x206F) or (c >= 0xE000 and c <= 0xF8FF) or c == 0xFEFF or c == 0x5B or c == 0x5D or c > 0x10FFFF:
			continue
		out += s[i]
	out = " ".join(out.split(" ", false)).left(MAX_NAME).strip_edges()
	return out if out != "" else "Player"


func _unique_name(n: String, own_pid: int) -> String:
	var used := {}
	for pid: int in roster:
		if pid != own_pid:
			used[String(roster[pid].name).to_lower()] = true
	if not used.has(n.to_lower()):
		return n
	for i in range(2, 99):
		var suffix := " %d" % i
		var c := n.left(MAX_NAME - suffix.length()).strip_edges() + suffix
		if not used.has(c.to_lower()):
			return c
	return n


# ---------------------------------------------------------------- handshake (before a peer is admitted)

func _on_authenticating(id: int) -> void:
	if _mode == Mode.JOINING and id == 1:
		_smp.send_auth(1, _pack({m = "snowball", p = _protocol, v = version(), t = _now(), s = _slots_wire()}))
	elif _mode == Mode.HOST:
		_tune_peer(id)


func _on_auth(id: int, data: PackedByteArray) -> void:
	var d := _unpack(data)
	if _mode == Mode.HOST:
		if _pending.has(id):
			return     # one hello each
		var reject := ""
		var slots := _slots_from_wire(d.get("s"))
		if d.get("m") != "snowball" or not _is_num(d.get("p")) or not _is_num(d.get("t")):
			reject = "That is not a Snowball Scuffle game."
		elif int(d.p) != _protocol:
			reject = "Different game version. The host has %s, you have %s." % [version(), str(d.get("v", "?")).left(24)]
		elif slots.is_empty():
			reject = "The host could not read your player details."
		elif _in_match() and not Settings.value("net/late_join"):
			reject = "The match has already started and the host does not allow late joining."
		elif human_count() + _pending_count() + slots.size() > int(Settings.value("net/max_players")):
			reject = "That game is full (%d of %d players)." % [human_count(), Settings.value("net/max_players")]
		_pending[id] = {slots = slots, ok = reject == ""}
		_smp.send_auth(id, _pack({m = "snowball", p = _protocol, ok = reject == "", why = reject, t = d.get("t", 0.0) if _is_num(d.get("t")) else 0.0, h = time(), c = _clock_port}))
		_flush_enet()
		if reject == "":
			_smp.complete_auth(id)
		else:
			_log("rejected peer %d: %s" % [id, reject])
			_disconnect_soon(id)
	elif _mode == Mode.JOINING and id == 1:
		if d.get("m") != "snowball" or not d.get("ok") is bool:
			_drop("The host sent an answer this version does not understand.")
		elif not d.ok:
			_drop(_clean_text(d.get("why"), "The host refused the connection."))
		elif _is_num(d.get("h")) and _is_num(d.get("t")):
			var now := _now()
			var rtt := clampf(now - d.t, 0.0, 4.0)
			_rate = 1.0
			_offset = d.h + rtt * 0.5 - now
			_target = _offset
			_samples.append([rtt, _offset])
			_clock_port = clampi(int(d.c), 0, 65535) if _is_num(d.get("c")) else 0
			_smp.complete_auth(1)


func _on_auth_failed(id: int) -> void:
	_pending.erase(id)
	if _mode == Mode.JOINING:
		_drop("The host did not complete the connection. It may run a different version.")


func _pending_count() -> int:
	var n := 0
	for id: int in _pending:
		if _pending[id].ok:
			n += _pending[id].slots.size()
	return n


func _on_peer_connected(id: int) -> void:
	if _mode == Mode.HOST:
		var p: Dictionary = _pending.get(id, {})
		_pending.erase(id)
		if not p.get("ok", false):
			_smp.disconnect_peer(id)
			return
		_tune_peer(id)
		_sync_slots(id, p.slots)
		_push_roster()
		for pid: int in roster:
			if roster[pid].peer == id:
				Events.toast.emit("%s joined" % roster[pid].name)
		_log("peer %d joined" % id)
	elif id == 1 and _mode == Mode.JOINING:
		_tune_peer(1)


func _on_peer_disconnected(id: int) -> void:
	if _mode != Mode.HOST:
		return
	_pending.erase(id)
	_limits.erase(id)
	_seq_in.erase(id)
	_seq_out.erase(id)
	var any := false
	for pid: int in roster.keys():
		if roster[pid].peer == id:
			Events.toast.emit("%s left" % roster[pid].name)
			_erase(pid)
			any = true
	if any:
		_push_roster()
	_log("peer %d left" % id)


func _tune_peer(id: int) -> void:
	var p := _enet.get_peer(id)
	if p:
		p.set_timeout(32, 7000, 14000)       # survives a loading hitch, notices a dead machine
		p.throttle_configure(5000, 32, 0)    # never drop poses because Wi-Fi latency wobbles


func _disconnect_soon(id: int) -> void:
	var e := _enet
	await get_tree().create_timer(0.3, true, false, true).timeout
	if _enet == e and _mode == Mode.HOST:
		_pending.erase(id)
		if id in _smp.get_peers() or id in _smp.get_authenticating_peers():
			_smp.disconnect_peer(id)


func _in_match() -> bool:
	return Game.state == Game.State.LOADING or Game.state == Game.State.PLAYING


func version() -> String:
	var v := str(ProjectSettings.get_setting("application/config/version", ""))
	return "%s.%d" % [v if v != "" else "1.0", _protocol]


# ---------------------------------------------------------------- RPCs

@rpc("authority", "call_remote", "reliable")
func _cl_roster(rows: Array) -> void:
	if _mode != Mode.JOINING and _mode != Mode.CLIENT:
		return
	var before := roster.keys()
	var fresh := {}
	var mine := multiplayer.get_unique_id()
	for r: Variant in rows.slice(0, MAX_ROSTER + 8):
		if not (r is Array and r.size() == 10 and r[0] is int and r[1] is int and r[2] is int and r[3] is String and r[4] is Color \
				and r[5] is int and r[6] is int and r[7] is int and r[8] is bool and r[9] is int):
			continue
		if r[0] < 1 or r[0] >= Defs.SNOWMAN_ID_BASE:
			continue
		var dev := -1
		if r[1] == mine and r[2] >= 0 and r[2] < _slots.size():
			dev = _slots[r[2]].device
		fresh[r[0]] = {pid = r[0], peer = r[1], slot = r[2], name = _clean_name(r[3]), color = r[4], hat = clampi(r[5], 0, 15),
			team = clampi(r[6], 0, 3), kind = clampi(r[7], 0, 3), ready = r[8], ping = r[9], device = dev}
	if _mode == Mode.JOINING:
		if not fresh.values().any(func(e: Dictionary) -> bool: return e.peer == mine):
			return
		# Everything flips at once: mode, peer id and roster are never out of step for other modules.
		_mode = Mode.CLIENT
		_my_peer = mine
		roster.clear()
		roster.merge(fresh)
		_clock_t0 = _now()
		_last_rx = _now()
		_start_clock_client()
		Settings.put("net/last_address", _join_label if _join_port == int(Settings.value("net/port")) else "%s:%d" % [_join_label, _join_port])
		_log("joined as peer %d, pids %s" % [mine, local_pids()])
		roster_changed.emit()
		connected.emit()
		return
	roster.clear()
	roster.merge(fresh)
	for pid: int in before:
		if not roster.has(pid):
			player_left.emit(pid)
	for pid: int in roster:
		if not pid in before:
			player_joined.emit(pid)
	roster_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _cl_bye(reason: String) -> void:
	_fail_reason = _clean_text(reason, "The host closed the game.")
	_drop.call_deferred(_fail_reason)


@rpc("authority", "call_remote", "reliable")
func _cl_toast(text: String) -> void:
	Events.toast.emit(_clean_text(text, ""))


@rpc("any_peer", "call_remote", "reliable")
func _sv_slots(rows: Array) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _mode != Mode.HOST or not _allow(id, 10.0):
		return
	var slots := _slots_from_wire(rows)
	if slots.is_empty():
		return
	if not _sync_slots(id, slots) and id in _alive_peers():
		_cl_toast.rpc_id(id, "There is no room for more players in this game.")
	_push_roster()


@rpc("any_peer", "call_remote", "reliable")
func _sv_team(pid: int, team: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _mode == Mode.HOST and _allow(id, 5.0) and _owns(id, pid):
		_do_team(pid, team)


@rpc("any_peer", "call_remote", "reliable")
func _sv_ready(pid: int, ready: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _mode == Mode.HOST and _allow(id, 5.0) and _owns(id, pid):
		_do_ready(pid, ready)


## True if `peer` is the machine player `pid` sits at. Handy for validating RPC senders.
func _owns(peer: int, pid: int) -> bool:
	return roster.has(pid) and roster[pid].peer == peer


func owns(peer: int, pid: int) -> bool:
	return _owns(peer, pid)


## Token bucket: 600 units/s, burst 600. Poses cost 1, roster requests more. Persistent floods are cut off.
func _allow(id: int, cost: float) -> bool:
	var now := _now()
	var l: Array = _limits.get_or_add(id, [600.0, now, 0])
	l[0] = minf(600.0, l[0] + (now - l[1]) * 600.0)
	l[1] = now
	if l[0] < cost:
		l[2] += 1
		if l[2] == 3000 and _mode == Mode.HOST and id in _alive_peers():
			_log("peer %d floods, disconnecting" % id)
			_cl_bye.rpc_id(id, "Too many messages. The connection was closed.")
			_disconnect_soon(id)
		return false
	l[0] -= cost
	return true


# ---------------------------------------------------------------- raw packets: poses and clock
# u8 type. POSE: u16 seq, f64 base time, then entries [u16 pid, s16 age (0.1 ms), u16 len, bytes]

const _P_POSE := 0x50
const _P_PING := 0x51
const _P_PONG := 0x52
const _P_TABLE := 0x53


func send_pose(pid: int, bytes: PackedByteArray) -> void:
	if not is_online() or bytes.size() > MAX_POSE or not roster.has(pid) or roster[pid].peer != _my_peer:
		return
	if _mode == Mode.HOST and _smp.get_peers().is_empty():
		return
	_out.append([pid, time(), bytes, _my_peer])


func _flush_poses() -> void:
	if _out.is_empty():
		return
	if _mode == Mode.CLIENT:
		_send_batch(1, _out, -1)
	elif _mode == Mode.HOST:
		for id in _alive_peers():
			_send_batch(id, _out, id)
	_out.clear()


func _send_batch(to: int, list: Array, skip_origin: int) -> void:
	var now := time()
	var b := PackedByteArray()
	var n := 0
	for e: Array in list:
		if e[3] == skip_origin:
			continue
		var bytes: PackedByteArray = e[2]
		if n > 0 and b.size() + 6 + bytes.size() > MTU:
			_send_raw(b, to, CH_POSE)
			n = 0
		if n == 0:
			_seq_out[to] = (int(_seq_out.get(to, 0)) + 1) & 0xFFFF
			b = PackedByteArray()
			b.resize(11)
			b.encode_u8(0, _P_POSE)
			b.encode_u16(1, _seq_out[to])
			b.encode_double(3, now)
		var at := b.size()
		b.resize(at + 6)
		b.encode_u16(at, e[0])
		b.encode_s16(at + 2, clampi(roundi((now - e[1]) * 10000.0), -32000, 32000))
		b.encode_u16(at + 4, bytes.size())
		b.append_array(bytes)
		n += 1
		_acc.pose_out += 1
		_acc.pose_bytes_out += bytes.size()
	if n > 0:
		_send_raw(b, to, CH_POSE)


func _send_raw(b: PackedByteArray, to: int, channel: int) -> void:
	_smp.send_bytes(b, to, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED, channel)


func _on_packet(id: int, b: PackedByteArray) -> void:
	# Clients only listen to the host; other clients could reach us through the relay.
	if b.size() < 3 or b.size() > 1500 or (_mode == Mode.CLIENT and id != 1) or not is_online():
		return
	if _mode == Mode.HOST and not _allow(id, 1.0):
		return
	_last_rx = _now()
	match b[0]:
		_P_POSE: _read_poses(id, b)
		_P_PING:
			if _mode == Mode.HOST and b.size() == 11:
				b.resize(19)
				b.encode_u8(0, _P_PONG)
				b.encode_double(11, time())
				_send_raw(b, id, CH_CLOCK)
		_P_PONG:
			if _mode == Mode.CLIENT and b.size() == 19:
				_clock_sample(b.decode_double(3), b.decode_double(11), _now(), true)
		_P_TABLE:
			if _mode == Mode.CLIENT and (b.size() - 1) % 4 == 0:
				for at in range(1, b.size(), 4):
					var pid := b.decode_u16(at)
					if roster.has(pid):
						roster[pid].ping = b.decode_u16(at + 2)


func _read_poses(id: int, b: PackedByteArray) -> void:
	if b.size() < 11:
		return
	var seq := b.decode_u16(1)
	if _seq_in.has(id):
		var gap: int = (seq - int(_seq_in[id])) & 0xFFFF
		if gap > 0 and gap < 1000:
			_acc.pose_lost += gap - 1
			_acc.pose_seen += gap
	_seq_in[id] = seq
	var base := b.decode_double(3)
	var now := time()
	if not is_finite(base) or absf(base - now) > 10.0:
		base = now
	var at := 11
	while at + 6 <= b.size():
		var pid := b.decode_u16(at)
		var t := base - b.decode_s16(at + 2) * 0.0001
		var n := b.decode_u16(at + 4)
		at += 6
		if n > MAX_POSE or at + n > b.size():
			return
		var e: Variant = roster.get(pid)
		var legit: bool = e != null and (e.peer == id if _mode == Mode.HOST else e.peer != _my_peer)
		if legit:
			var bytes := b.slice(at, at + n)
			_acc.pose_in += 1
			_acc.pose_bytes_in += n
			if _mode == Mode.HOST and _out.size() < 256:
				_out.append([pid, t, bytes, id])
			pose_received.emit(pid, bytes, t)
		at += n


# ---------------------------------------------------------------- clock
# Two sources feed one estimator. In-band pings always work but are quantised to frames at both ends,
# so a tiny UDP echo thread on the host answers at once. The samples with the lowest round trip
# win and their median becomes the target, which the clock slews towards.

func _clock_sample(sent: float, host_t: float, now: float, in_band: bool) -> void:
	var rtt := now - sent
	if not is_finite(host_t) or not is_finite(rtt) or rtt < 0.0 or rtt > 3.0:
		return
	if in_band:
		var ms := rtt * 1000.0
		_jitter_ms = lerpf(_jitter_ms, absf(ms - _ping_ms), 0.1)
		_ping_ms = ms if _ping_ms == 0.0 else lerpf(_ping_ms, ms, 0.2)
	_samples.append([rtt, host_t + rtt * 0.5 - now])
	if _samples.size() > 40:
		_samples.pop_front()
	var s := _samples.duplicate()
	s.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var best: Array = s.slice(0, clampi(s.size() / 4, 1, 8)).map(func(x: Array) -> float: return x[1])
	best.sort()
	_target = best[best.size() / 2] if best.size() % 2 else (best[best.size() / 2 - 1] + best[best.size() / 2]) * 0.5


func _clock_spread() -> float:
	if _mode != Mode.CLIENT or _samples.size() < 4:
		return 0.0
	var s := _samples.map(func(x: Array) -> float: return x[0])
	s.sort()
	return s[0] * 500.0      # half the best round trip bounds the error


func _clock_step(dt: float) -> void:
	var err := _target - _offset
	if absf(err) > 0.25:
		_offset = _target    # hopeless (host was suspended): step once
	else:
		var slew := 0.05 if _now() - _clock_t0 < 3.0 else 0.005
		_offset += clampf(err, -slew * dt, slew * dt)


func _start_clock_server(port: int) -> void:
	_stop_thread()
	_thread_udp = PacketPeerUDP.new()
	if port > 65535 or _thread_udp.bind(port, "0.0.0.0", 4096) != OK:
		if _thread_udp.bind(0, "0.0.0.0", 4096) != OK:
			_clock_port = 0
			return
	_clock_port = _thread_udp.get_local_port()
	_thread_stop = false
	_thread = Thread.new()
	_thread.start(_clock_server.bind(_thread_udp, _offset))


func _clock_server(udp: PacketPeerUDP, offset: float) -> void:
	while not _thread_stop:
		if udp.wait() != OK:
			OS.delay_msec(5)
			continue
		while udp.get_available_packet_count() > 0:
			var now := Time.get_ticks_usec() * 1e-6 + offset
			var b := udp.get_packet()
			if b.size() == 24 and b.decode_u32(0) == 0x4B434C43:    # same size back: no amplification
				b.encode_double(16, now)
				udp.set_dest_address(udp.get_packet_ip(), udp.get_packet_port())
				udp.put_packet(b)


func _start_clock_client() -> void:
	_stop_thread()
	var ip := _join_addr
	if _clock_port <= 0 or not ip.is_valid_ip_address() or Game.has_arg("net-inband-clock"):
		return
	_thread_udp = PacketPeerUDP.new()
	if _thread_udp.connect_to_host(ip, _clock_port) != OK:
		return
	_thread_stop = false
	_thread = Thread.new()
	_thread.start(_clock_client.bind(_thread_udp))


func _clock_client(udp: PacketPeerUDP) -> void:
	var b := PackedByteArray()
	b.resize(24)
	b.encode_u32(0, 0x4B434C43)
	var count := 0
	var misses := 0
	while not _thread_stop:
		count += 1
		var sent := Time.get_ticks_usec() * 1e-6
		b.encode_u32(4, count)
		b.encode_double(8, sent)
		udp.put_packet(b)
		var got := false
		while not got and not _thread_stop and Time.get_ticks_usec() * 1e-6 - sent < 0.06:
			OS.delay_usec(150)
			while udp.get_available_packet_count() > 0:
				var now := Time.get_ticks_usec() * 1e-6
				var r := udp.get_packet()
				if r.size() == 24 and r.decode_u32(0) == 0x4B434C43 and r.decode_u32(4) == count and r.decode_double(8) == sent:
					_thread_mutex.lock()
					_thread_samples.append([sent, r.decode_double(16), now])
					_thread_mutex.unlock()
					got = true
		misses = 0 if got else misses + 1
		if misses > 40:
			return           # firewalled: the in-band pings carry on alone
		var pause := 30 if count < 16 else 400
		for i in pause / 10:
			if _thread_stop:
				return
			OS.delay_msec(10)


func _stop_thread() -> void:
	if _thread:
		_thread_stop = true
		if _clock_port > 0 and _mode_was_server():
			var poke := PacketPeerUDP.new()     # wakes the blocking wait()
			poke.set_dest_address("127.0.0.1", _thread_udp.get_local_port())
			poke.put_packet(PackedByteArray([0]))
		_thread.wait_to_finish()
		_thread = null
	if _thread_udp:
		_thread_udp.close()
		_thread_udp = null
	_thread_samples.clear()


func _mode_was_server() -> bool:
	return _thread_udp != null and not _thread_udp.is_socket_connected()


# ---------------------------------------------------------------- frame

func _process(dt: float) -> void:
	var now := _now()
	if _mode == Mode.JOINING:
		_poll_join(now)
	elif _mode == Mode.CLIENT:
		if not _thread_samples.is_empty():
			_thread_mutex.lock()
			var got := _thread_samples
			_thread_samples = []
			_thread_mutex.unlock()
			for s: Array in got:
				_clock_sample(s[0], s[1], s[2], false)
		_clock_step(minf(dt, 0.1))
		if now >= _next_ping:
			_next_ping = now + (0.05 if now - _clock_t0 < 1.0 else 0.5)
			var b := PackedByteArray()
			b.resize(11)
			b.encode_u8(0, _P_PING)
			_ping_seq = (_ping_seq + 1) & 0xFFFF
			b.encode_u16(1, _ping_seq)
			b.encode_double(3, _now())
			_send_raw(b, 1, CH_CLOCK)
	elif _mode == Mode.HOST and now >= _next_table:
		_next_table = now + 1.0
		_send_ping_table()
	if is_online():
		_flush_poses()
		_flush_enet()
		if now - _st_t >= 1.0:
			_roll_stats(now - _st_t)
			_st_t = now
	if _responder:
		_poll_responder(dt)
	if _search:
		_poll_search(now)


func _poll_join(now: float) -> void:
	if _resolve_id >= 0:
		var st := IP.get_resolve_item_status(_resolve_id)
		if st == IP.RESOLVER_STATUS_DONE:
			var ip := IP.get_resolve_item_address(_resolve_id)
			IP.erase_resolve_item(_resolve_id)
			_resolve_id = -1
			if ip == "" or _open_client(ip) != OK:
				_mode = Mode.JOINING
				_drop("Could not find a device called %s on this network." % _join_label)
			return
		elif st == IP.RESOLVER_STATUS_ERROR:
			IP.erase_resolve_item(_resolve_id)
			_resolve_id = -1
			_drop("Could not find a device called %s on this network." % _join_label)
			return
	if now - _join_t > JOIN_TIMEOUT:
		if _resolve_id >= 0:
			IP.erase_resolve_item(_resolve_id)
			_resolve_id = -1
		_drop("No answer from %s. Check the address, the port (%d) and that both devices are on the same network." % [_join_label, _join_port])


func _send_ping_table() -> void:
	var b := PackedByteArray([_P_TABLE])
	for pid: int in roster:
		var e: Dictionary = roster[pid]
		if e.peer != 1:
			var p := _enet.get_peer(e.peer) if e.peer in _smp.get_peers() else null
			e.ping = clampi(int(p.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)), 0, 9999) if p else 0
			var at := b.size()
			b.resize(at + 4)
			b.encode_u16(at, pid)
			b.encode_u16(at + 2, e.ping)
	if b.size() > 1:
		for id in _alive_peers():
			_send_raw(b, id, CH_CLOCK)


func _flush_enet() -> void:
	if _enet and _enet.host:
		_enet.host.flush()


func _roll_stats(dt: float) -> void:
	var h := _enet.host
	_st = {
		out_kbps = snappedf(h.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA) * 0.008 / dt, 0.1),
		in_kbps = snappedf(h.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA) * 0.008 / dt, 0.1),
		out_pps = snappedf(h.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS) / dt, 0.1),
		in_pps = snappedf(h.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS) / dt, 0.1),
		loss = lerpf(_st.get("loss", 0.0), _acc.pose_lost / maxf(_acc.pose_seen, 1.0), 0.3),
	}
	for k: String in ["pose_in", "pose_out", "pose_bytes_in", "pose_bytes_out"]:
		_st[k] = _acc[k] / dt
	for k: String in _acc:
		_acc[k] = 0
	if _verbose and Engine.get_process_frames() % 10 == 0:
		_log("%s" % stats())


# ---------------------------------------------------------------- LAN discovery
# Searchers shout a padded query at every LAN; hosts answer the sender directly. Replies must echo the
# searcher's nonce and are never larger than the query, so hosts cannot be used to flood anyone.

func start_search() -> void:
	if _search:
		return
	_search = PacketPeerUDP.new()
	_search.set_broadcast_enabled(true)
	if _search.bind(0, "0.0.0.0") != OK:
		_search = null
		games_found.emit([])
		return
	_games.clear()
	_search_nonce = "%08x%08x" % [randi(), randi()]
	_search_next = 0.0
	_search_addrs.assign(["127.0.0.1", "255.255.255.255", MULTICAST_GROUP])
	for i in _lan_interfaces():
		for a: String in i.addrs:
			_search_addrs.append(a.get_slice(".", 0) + "." + a.get_slice(".", 1) + "." + a.get_slice(".", 2) + ".255")
	_games_dirty = true


func stop_search() -> void:
	if _search:
		_search.close()
		_search = null
	_games.clear()


func is_searching() -> bool:
	return _search != null


## Latest results without waiting for games_found.
func games() -> Array:
	return _games.values().map(func(g: Dictionary) -> Dictionary:
		var d := g.duplicate()
		d.erase("seen")
		return d)


func _poll_search(now: float) -> void:
	if now >= _search_next:
		_search_next = now + 1.0
		var q := _pack({q = "snowball", p = _protocol, n = _search_nonce, t = now})
		q.resize(512)      # NUL padding, see above
		for a in _search_addrs:
			for i in DISCOVERY_PORTS:
				if _search.set_dest_address(a, DISCOVERY_PORT + i) == OK:
					_search.put_packet(q)
	var budget := 64
	while _search.get_available_packet_count() > 0 and budget > 0:
		budget -= 1
		var b := _search.get_packet()
		var ip := _search.get_packet_ip()
		var d := _unpack(b)
		if d.get("r") != "snowball" or d.get("n") != _search_nonce:
			continue
		var ok := true
		for k: String in ["p", "port", "mode", "players", "max", "t"]:
			ok = ok and _is_num(d.get(k))
		for k: String in ["id", "name", "host", "v"]:
			ok = ok and d.get(k) is String
		if not ok or int(d.port) < 1 or int(d.port) > 65535 or d.id.length() > 16 or d.id == _guid:
			continue
		var ping := maxf((now - d.t) * 1000.0, 0.0)
		var id: String = d.id
		if not _games.has(id) and _games.size() >= 32:
			continue
		var mode := clampi(int(d.mode), 0, Defs.MODE_NAMES.size() - 1)
		var e := {address = ip, port = int(d.port), name = _clean_text(d.name, "Snowball game").left(40), host = _clean_name(d.host),
			mode = mode, mode_name = Defs.MODE_NAMES[mode], players = clampi(int(d.players), 0, 99), max_players = clampi(int(d.max), 0, 99),
			version = _clean_text(d.v, "?").left(16), compatible = int(d.p) == _protocol, in_match = bool(d.get("live") == true),
			joinable = bool(d.get("open") == true) and int(d.p) == _protocol, ping = ping, id = id, seen = now}
		if _games.has(id):
			var old: Dictionary = _games[id]
			# The same host answers through several interfaces: stay with the first working address.
			if now - old.seen < 2.5:
				e.address = old.address
			e.ping = lerpf(old.ping, ping, 0.3) if ping > old.ping else ping
			var same := true
			for k: String in ["address", "port", "name", "host", "mode", "players", "max_players", "joinable", "in_match"]:
				same = same and old[k] == e[k]
			_games_dirty = _games_dirty or not same or absf(old.ping - e.ping) > 5.0
		else:
			_games_dirty = true
		_games[id] = e
	for id: String in _games.keys():
		if now - _games[id].seen > 3.5:
			_games.erase(id)
			_games_dirty = true
	if _games_dirty and now >= _games_emit:
		_games_dirty = false
		_games_emit = now + 0.25
		games_found.emit(games())


func _start_responder() -> void:
	if _responder:
		return
	var udp := PacketPeerUDP.new()
	for i in DISCOVERY_PORTS:
		if udp.bind(DISCOVERY_PORT + i, "0.0.0.0", 16384) == OK:
			_responder = udp
			for itf in _lan_interfaces():
				udp.join_multicast_group(MULTICAST_GROUP, itf.name)
			_log("discoverable on UDP %d" % (DISCOVERY_PORT + i))
			return
	push_warning("Net: discovery ports %d-%d are taken; others must join by address" % [DISCOVERY_PORT, DISCOVERY_PORT + DISCOVERY_PORTS - 1])


func _stop_responder() -> void:
	if _responder:
		_responder.close()
		_responder = null


func _poll_responder(dt: float) -> void:
	_resp_tokens = minf(60.0, _resp_tokens + dt * 60.0)
	var budget := 32
	while _responder.get_available_packet_count() > 0 and budget > 0:
		budget -= 1
		var b := _responder.get_packet()
		if b.size() != 512 or _resp_tokens < 1.0:
			continue
		var d := _unpack(b)
		if d.get("q") != "snowball" or not d.get("n") is String or d.n.length() != 16 or not _is_num(d.get("t")):
			continue
		_resp_tokens -= 1.0
		var humans := human_count()
		var mx: int = Settings.value("net/max_players")
		var live := _in_match()
		var host_name: String = roster[local_pids()[0]].name if not local_pids().is_empty() else _set_name
		var r := _pack({r = "snowball", n = d.n, t = d.t, id = _guid, p = _protocol, v = version(), name = "%s's game" % host_name, host = host_name,
			mode = _current_mode(), players = humans, max = mx, port = int(_enet.host.get_local_port()), live = live,
			open = humans < mx and (not live or bool(Settings.value("net/late_join")))})
		if r.size() <= 512 and _responder.set_dest_address(_responder.get_packet_ip(), _responder.get_packet_port()) == OK:
			_responder.put_packet(r)


func _current_mode() -> int:
	if Game.match_ctl and "cfg" in Game.match_ctl and Game.match_ctl.cfg is Dictionary and Game.match_ctl.cfg.has("mode"):
		return int(Game.match_ctl.cfg.mode)
	return Settings.value("match/mode")


# ---------------------------------------------------------------- helpers

static func _now() -> float:
	return Time.get_ticks_usec() * 1e-6


## JSON on purpose: it can only ever produce plain data.
static func _pack(d: Dictionary) -> PackedByteArray:
	return JSON.stringify(d, "", true, true).to_utf8_buffer()


static func _unpack(b: PackedByteArray) -> Dictionary:
	if b.size() < 2 or b.size() > 2048 or b[0] != 0x7B:
		return {}
	var j := JSON.new()
	if j.parse(b.get_string_from_utf8()) != OK or not j.data is Dictionary:
		return {}
	return j.data


static func _clean_text(v: Variant, fallback: String) -> String:
	if not v is String:
		return fallback
	var out := ""
	for i in mini(v.length(), 200):
		var c: int = v.unicode_at(i)
		if c >= 32 and c != 0x5B and c != 0x5D and not (c >= 127 and c < 160) and not (c >= 0x200B and c <= 0x206F):
			out += v[i]
	return out if out != "" else fallback


## [{name, addrs}] of interfaces that look like a real LAN (no loopback, containers, VMs or tunnels).
static func _lan_interfaces() -> Array:
	var out := []
	for i: Dictionary in IP.get_local_interfaces():
		var n := "%s %s" % [i.get("name", ""), i.get("friendly", "")]
		n = n.to_lower()
		var skip := false
		for bad: String in ["docker", "veth", "br-", "virbr", "vmnet", "vbox", "virtualbox", "vmware", "vethernet", "hyper-v", "tun", "tap", "wg", "tailscale", "zt", "podman", "cni", "lxc", "utun", "ppp", "rmnet"]:
			skip = skip or n.contains(bad)
		if skip:
			continue
		var addrs: Array[String] = []
		for a: String in i.addresses:
			var p := a.split(".")
			if p.size() == 4 and (p[0] == "10" or (p[0] == "192" and p[1] == "168") or (p[0] == "172" and int(p[1]) >= 16 and int(p[1]) <= 31)
					or (p[0] == "169" and p[1] == "254")):
				addrs.append(a)
		if addrs.size() > 0:
			out.append({name = i.name, addrs = addrs})
	return out


func _log(text: String) -> void:
	if _verbose:
		print("[net %.3f] %s" % [_now(), text])
