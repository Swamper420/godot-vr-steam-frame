extends RefCounted
## Minimal stand-ins for the other modules, just enough to exercise rules and flow headlessly.

class World extends Node3D:
	var generated := 0
	var last := {}
	var slow_frames := 2
	func _ready() -> void:
		var b := StaticBody3D.new()
		var c := CollisionShape3D.new()
		c.shape = WorldBoundaryShape3D.new()
		b.add_child(c)
		add_child(b)
	func generate(cfg: Dictionary) -> void:
		last = cfg.duplicate()
		for i in slow_frames: await get_tree().process_frame
		generated += 1
	func ground_height(_x: float, _z: float) -> float: return 0.0
	func spawn_points(kind: String) -> Array[Transform3D]:
		var out: Array[Transform3D] = []
		var n: int = {player = 10, red = 5, blue = 5, snowman = 14, powerup = 12, hill = 4, boss = 2, menu = 4}.get(kind, 0)
		var r: float = {player = 24.0, red = 30.0, blue = 30.0, snowman = 45.0, powerup = 18.0, hill = 12.0, boss = 40.0, menu = 2.0}.get(kind, 10.0)
		var base := PI if kind == "blue" else 0.0
		for i in n:
			var a: float = base + (TAU * i / n if not kind in ["red", "blue"] else (i - 2) * 0.2)
			out.append(Transform3D(Basis(Vector3.UP, a), Vector3(sin(a) * r, 0, cos(a) * r)))
		return out
	func random_street_point(near := Vector3.INF, radius := 0.0) -> Vector3:
		var a := randf() * TAU
		return (near if near.is_finite() else Vector3.ZERO) + Vector3(sin(a), 0, cos(a)) * radius

class Atmosphere extends Node3D:
	var applied := []
	var warmed := 0
	func apply_environment(t: int, w: int, wind: float) -> void: applied = [t, w, wind]
	func warm_up() -> void:
		await get_tree().process_frame
		warmed += 1

class Player extends Node3D:
	var pid := 0
	var team := 0
	var kind := 0
	var is_local := true
	var display_name := ""
	var color := Color.WHITE
	var health := 100.0
	var alive := false
	var velocity := Vector3.ZERO
	var frozen := false
	var spawns := 0
	var fx := {}
	var ammo := {}
	var healed := 0.0
	var hands := [Vector3(0, -50, 0), Vector3(0, -50, 0)]
	func head_position() -> Vector3: return global_position + Vector3(0, 1.65, 0)
	func chest_position() -> Vector3: return global_position + Vector3(0, 1.25, 0)
	func feet_position() -> Vector3: return global_position
	func look_dir() -> Vector3: return -global_basis.z
	func hand_transform(i: int) -> Transform3D: return Transform3D(Basis(), hands[i])
	func apply_damage(amount: float, source: int, info := {}) -> void:
		if not alive or not Game.match_ctl.can_hurt(source, info.get("team", 0), pid): return
		amount *= Game.match_ctl.damage_scale(pid)
		health -= amount
		Events.player_damaged.emit({pid = pid, amount = amount, source = source, pos = head_position(), dir = Vector3.ZERO, health = health, headshot = info.get("headshot", false)})
		if health <= 0.0:
			alive = false
			Events.player_ko.emit(pid, source)
			get_parent().share(self)
	func heal(a: float) -> void:
		healed += a
		health = minf(health + a, 100.0)
	func add_effect(p: int, d: float) -> void: fx[p] = d
	func has_effect(p: int) -> bool: return fx.get(p, 0.0) > 0.0
	func remove_effect(p: int) -> void: fx.erase(p)
	func effects() -> Dictionary: return fx
	func set_frozen(b: bool) -> void: frozen = b
	func give_balls(t: int, n: int) -> void: ammo[t] = ammo.get(t, 0) + n
	func haptic(_h: int, _s: float, _t: float) -> void: pass

class Players extends Node3D:
	func _ready() -> void:
		Net.roster_changed.connect(sync)
		sync()
	func sync() -> void:
		for c in get_children():
			if not Net.roster.has(c.pid): c.free()
		for pid: int in Net.roster:
			var p: Node = get_player(pid)
			if p == null:
				p = Player.new()
				p.pid = pid
				add_child(p)
			p.team = Net.roster[pid].team
			p.kind = Net.roster[pid].kind
			p.is_local = pid in Net.local_pids()
			p.display_name = Net.roster[pid].name
	func all() -> Array: return get_children()
	func local_players() -> Array: return get_children().filter(func(p: Node) -> bool: return p.is_local)
	func get_player(pid: int) -> Node:
		for c in get_children():
			if c.pid == pid: return c
		return null
	func spawn_all() -> void: pass
	func respawn(pid: int, x: Transform3D) -> void:
		var p := get_player(pid)
		p.global_transform = x
		p.health = 100.0
		p.alive = true
		p.spawns += 1
		Events.player_respawned.emit(pid)
		share(p)
	func share(p: Node) -> void:
		if Net.is_online(): _rpc_pose.rpc(p.pid, p.alive, p.global_position)
	@rpc("any_peer", "reliable")
	func _rpc_pose(pid: int, alive: bool, pos: Vector3) -> void:
		var p := get_player(pid)
		if p and not p.is_local:
			p.alive = alive
			p.global_position = pos

class Snowmen extends Node3D:
	var men := {}
	var next := 1000
	var last_opts := {}
	var difficulty := -1
	func spawn(kind: int, pos: Vector3, opts := {}) -> int:
		next += 1
		men[next] = {id = next, kind = kind, pos = pos, health = 100.0, team = opts.get("team", 3)}
		last_opts = opts
		Events.snowman_spawned.emit(next, kind, pos)
		return next
	func clear() -> void: men.clear()
	func set_difficulty(d: int) -> void: difficulty = d
	func alive_count(_t := -1) -> int: return men.size()
	func positions() -> Array[Dictionary]:
		var o: Array[Dictionary] = []
		for m: Dictionary in men.values(): o.append(m)
		return o
	func kill(id: int, killer: int, zone := "torso") -> void:
		var m: Dictionary = men[id]
		men.erase(id)
		Events.snowman_hit.emit({id = id, kind = m.kind, zone = zone, amount = 100.0, health = 0.0, pos = m.pos, source = killer})
		Events.snowman_died.emit({id = id, kind = m.kind, pos = m.pos, killer = killer})


## Attaches stubs + the real Match and Powerups under root, which must sit at /root/Main.
static func boot(root: Node, real := ["match_ctl", "powerups"]) -> void:
	Game.main = root
	for m: Array in [["World", "world", World, "res://world/world.tscn"], ["Atmosphere", "atmosphere", Atmosphere, "res://atmosphere/atmosphere.tscn"],
			["Audio", "audio", Node3D, ""], ["Balls", "balls", Node3D, "res://combat/balls.tscn"],
			["Snowmen", "snowmen", Snowmen, "res://snowmen/snowmen.tscn"], ["Players", "players", Players, "res://player/players.tscn"],
			["Powerups", "powerups", Node3D, "res://powerups/powerups.tscn"], ["Match", "match_ctl", Node3D, "res://match/match.tscn"],
			["UI", "ui", Node3D, ""]]:
		var n: Node = load(m[3]).instantiate() if m[1] in real else m[2].new()
		n.name = m[0]
		Game.set(m[1], n)
		root.add_child(n)
	Game.set_state(Game.State.MENU)
