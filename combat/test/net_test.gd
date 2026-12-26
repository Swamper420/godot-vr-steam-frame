extends Node3D
## Two processes over the real Net module (ENet) on localhost (run test/net_test.sh). The host is the thrower (pid 1),
## the client defends (pid 2) and also throws at a snowman (id 1000). Both sides see the same world.
## --lag=ms shifts the client's clock, which looks like that much extra one-way latency.
## Prints one JSON line per side; net_test.sh compares them.

class P extends Node3D:           # like Players: apply_damage only acts where is_local
	var pid := 0
	var team := 0
	var is_local := false
	var alive := true
	var velocity := Vector3.ZERO
	var damage := 0.0
	var calls := 0
	var reflect := false
	func head_position() -> Vector3: return global_position + Vector3(0, 1.65, 0)
	func chest_position() -> Vector3: return global_position + Vector3(0, 1.2, 0)
	func hand_transform(_h: int) -> Transform3D: return Transform3D(Basis.IDENTITY, global_position + Vector3(0.3, 1.3, 0))
	func on_ball_hit(h: Dictionary) -> String:
		calls += 1
		if reflect:
			Game.balls.deflect(h.ball.id, h.pos + h.normal * 0.1, Game.balls.solve_launch(h.pos + h.normal * 0.1, Game.players.get_player(h.ball.owner).chest_position(), 20.0), pid, 0)
			return "handled"
		if is_local: damage += h.ball.damage
		return "stop"

class Snowman extends StaticBody3D:
	var id := 1000
	var damage := 0.0
	func on_ball_hit(h: Dictionary) -> String:
		if h.local: damage += h.ball.damage
		return "stop"

class Ps extends Node3D:
	var list := []
	func local_players() -> Array: return list.filter(func(p): return p.is_local)
	func all() -> Array: return list
	func get_player(p: int) -> Node:
		for x in list:
			if x.pid == p: return x
		return null

var balls: Node
var server := false
var offset := 0.0
var out := {}
var ends := {}
var impacts := []
var step := 0
var me: P
var other: P
var man: Snowman
var path := {}

func clock() -> float: return Net.time() + offset

func _ready() -> void:
	name = "NetTest"
	server = Game.has_arg("server")
	var ps := Ps.new()
	add_child(ps)
	Game.players = ps
	for k in [1, 2]:
		var p := P.new()
		p.pid = k
		p.is_local = (k == 1) == server
		p.position = Vector3(0, 0, 0 if k == 1 else -15)
		ps.add_child(p)
		ps.list.append(p)
		var b := StaticBody3D.new()
		var c := CollisionShape3D.new()
		var s := CapsuleShape3D.new()
		s.height = 1.8
		s.radius = 0.28
		c.shape = s
		b.add_child(c)
		b.collision_layer = Defs.L_PLAYER
		b.position.y = 0.9
		b.set_meta("hit_owner", p)
		p.add_child(b)
		if p.is_local: me = p
		else: other = p
	man = Snowman.new()
	var mc := CollisionShape3D.new()
	var ms := BoxShape3D.new()
	ms.size = Vector3(0.8, 1.8, 0.8)
	mc.shape = ms
	man.add_child(mc)
	man.collision_layer = Defs.L_SNOWMAN
	man.position = Vector3(6, 0.9, -7)
	add_child(man)
	var wall := StaticBody3D.new()
	var wc := CollisionShape3D.new()
	var ws := BoxShape3D.new()
	ws.size = Vector3(60, 20, 1)
	wc.shape = ws
	wall.add_child(wc)
	wall.position = Vector3(0, 5, -22)
	wall.set_meta("surface", "brick")
	add_child(wall)
	var floor_ := wall.duplicate()
	floor_.position = Vector3(0, -0.5, 0)
	floor_.rotation.x = PI / 2
	(floor_.get_child(0) as CollisionShape3D).shape = ws.duplicate()
	((floor_.get_child(0) as CollisionShape3D).shape as BoxShape3D).size = Vector3(80, 80, 1)
	floor_.set_meta("surface", "snow")
	add_child(floor_)
	balls = load("res://combat/balls.tscn").instantiate()
	balls.name = "Balls"
	Game.balls = balls
	balls.time_source = clock
	add_child(balls)
	Events.ball_impact.connect(func(i: Dictionary) -> void: impacts.append([i.ball.id, i.ball.type, i.surface, i.pos]))
	get_tree().create_timer(40).timeout.connect(func() -> void: print("NET timeout"); get_tree().quit(1))
	if server:
		Net.player_joined.connect(func(_pid: int) -> void: _start())
		print("host ", error_string(Net.host()))
	else:
		offset = float(Game.arg("lag", "0")) * 0.001     # looks exactly like that much one-way latency
		print("join ", error_string(Net.join("127.0.0.1", int(Game.arg("port")))))

func _start() -> void:
	await wait(1.5)
	seg.rpc("direct")            # 1: host throws 8 balls at the client's player
	for k in 8:
		aim(1, me.chest_position() + Vector3(0.4, 0, -0.5), other.chest_position(), 0)
		await wait(0.1)
	await wait(1.5)
	seg.rpc("miss_wall")         # 2: static hits need no messages and agree by themselves
	for t in [0, 1, 2]: balls.throw_ball({owner = 1, pos = Vector3(-3 - t, 1.5, 0), vel = Vector3(-1, 4, -18), type = t})
	await wait(2.5)
	seg.rpc("bomb")              # 3: explosion between everybody
	balls.throw_ball({owner = 1, pos = Vector3(1.2, 1.5, -8), vel = Vector3(0, 1, -13), type = Defs.Ball.EXPLOSIVE})
	await wait(2.0)
	seg.rpc("snowman")           # 4: client throws at the snowman: only the client's copy may count
	_client_throws.rpc()
	await wait(2.0)
	seg.rpc("disagree")          # 5: the client has dodged, the host has not seen it yet
	_dodge.rpc()
	aim(1, me.chest_position() + Vector3(0.4, 0, -0.5), other.chest_position(), 0)
	await wait(2.0)
	seg.rpc("deflect")           # 6: client's shield sends it back at the host
	_reflect.rpc()
	aim(1, me.chest_position() + Vector3(0, 0, -0.5), other.chest_position(), 0)
	await wait(2.5)
	seg.rpc("cluster")           # 7
	balls.throw_ball({owner = 1, pos = Vector3(-4, 1.5, 0), vel = Vector3(-1, 8, -13), type = Defs.Ball.CLUSTER})
	await wait(3.0)
	seg.rpc("done")
	await wait(0.5)
	get_tree().quit()

func aim(owner_id: int, from: Vector3, to: Vector3, type: int) -> void:
	balls.throw_ball({owner = owner_id, pos = from, vel = balls.solve_launch(from, to, 20.0, type), type = type, spin = Vector3.ZERO})

func wait(s: float) -> void: await get_tree().create_timer(s).timeout

@rpc("authority", "call_remote", "reliable")
func _client_throws() -> void: aim(2, me.chest_position() + Vector3(0.4, 0, 0.5), man.global_position, 0)

@rpc("authority", "call_remote", "reliable")
func _dodge() -> void: me.position.x = 1.5

@rpc("authority", "call_remote", "reliable")
func _reflect() -> void:
	me.position.x = 0.0
	me.reflect = true

var _seg := ""
@rpc("authority", "call_local", "reliable")
func seg(n: String) -> void:
	if _seg != "":
		out[_seg] = {my_damage = snappedf(me.damage, 0.1), my_calls = me.calls, proxy_calls = other.calls, proxy_damage = other.damage, man = man.damage, alive = balls.alive_count(),
			impacts = impacts.map(func(i): return [i[0], i[2], snappedf(i[3].x, 0.01), snappedf(i[3].y, 0.01), snappedf(i[3].z, 0.01)])}
		me.damage = 0.0; me.calls = 0; other.calls = 0; man.damage = 0.0
		impacts.clear()
	_seg = n
	if n == "done":
		print("NET ", JSON.stringify({side = "host" if server else "client", out = out}))
		if not server: get_tree().create_timer(0.2).timeout.connect(func() -> void: get_tree().quit())
