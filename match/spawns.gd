extends RefCounted
## Picks where players appear: far from enemies, out of their sight, not twice in a row.

const EYE := Vector3(0, 1.5, 0)

var ctl: Node
var _points := {}        # kind -> Array[Transform3D]
var _used := {}          # position -> clock
var _ray := PhysicsRayQueryParameters3D.new()


func _init(controller: Node) -> void:
	ctl = controller
	_ray.collision_mask = Defs.L_WORLD


func refresh() -> void:
	_points.clear()
	_used.clear()


func points(kind: String) -> Array:
	if not _points.has(kind):
		var list: Array = Game.world.spawn_points(kind) if Game.world.has_method("spawn_points") else []
		_points[kind] = list
	return _points[kind]


## together: match start. Co-op players begin side by side, rivals spread out.
func pick(pid: int, together := false) -> Transform3D:
	var kind := "player"
	if ctl.cfg.teams:
		kind = "red" if ctl.team_of(pid) == Defs.Team.RED else "blue"
	var list := points(kind)
	if list.is_empty():
		list = points("player")
	if list.is_empty():
		var a := float(pid) * 2.4
		return Transform3D(Basis(), _ground(Vector3(cos(a) * 3.0, 0, sin(a) * 3.0)))
	var threats := _threats(pid)
	var friends := []
	if not ctl.cfg.pvp:
		for p: Node in ctl.players():
			if p.pid != pid and ctl.alive(p): friends.append(p.feet_position())
	var best := 0
	var best_cost := INF
	for i in list.size():
		var pos: Vector3 = list[i].origin
		var cost := randf() * 3.0
		for t: Vector3 in threats:
			var d := pos.distance_to(t)
			cost += 60.0 * maxf(0.0, 1.0 - d / 35.0)
			if d < 12.0:
				cost += 80.0
			elif d < 60.0 and _sees(t, pos):
				cost += 40.0
		if together and not ctl.cfg.pvp:
			cost += float(i) * 4.0 # the list starts with a natural cluster
		elif not friends.is_empty():
			var near := INF
			for f: Vector3 in friends: near = minf(near, pos.distance_to(f))
			cost += clampf(near - 10.0, 0.0, 60.0) * 0.8
		if _used.has(pos):
			cost += maxf(0.0, 90.0 - (ctl.now() - _used[pos]) * 9.0)
		if cost < best_cost:
			best_cost = cost
			best = i
	var x: Transform3D = list[best]
	# More players than points: share one, a step apart.
	if _used.has(x.origin) and ctl.now() - _used[x.origin] < 3.0:
		return _around(x, pid)
	_used[x.origin] = ctl.now()
	return x


func _around(x: Transform3D, pid: int) -> Transform3D:
	for k in 8:
		var a := TAU * (k + pid) / 8.0
		var p := x.origin + Vector3(cos(a), 0, sin(a)) * 1.4
		_ray.from = x.origin + EYE
		_ray.to = p + EYE
		if ctl.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
			return Transform3D(x.basis, _ground(p))
	return x


func _ground(p: Vector3) -> Vector3:
	if Game.world.has_method("ground_height"):
		p.y = Game.world.ground_height(p.x, p.z)
	return p


func _threats(pid: int) -> Array:
	var out := []
	for p: Node in ctl.players():
		if p.pid != pid and ctl.alive(p) and ctl.cfg.pvp and ctl.hostile(p.pid, ctl.team_of(p.pid), pid):
			out.append(p.feet_position())
	if Game.snowmen.has_method("positions"):
		for s: Dictionary in Game.snowmen.positions():
			if s.get("team", Defs.Team.SNOWMEN) == Defs.Team.SNOWMEN:
				out.append(s.pos)
	return out


func _sees(from: Vector3, to: Vector3) -> bool:
	_ray.from = from + EYE
	_ray.to = to + EYE
	return ctl.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty()


## A place for a snowman: near the players but not in front of them.
func snowman_point(min_dist := 14.0, max_dist := 65.0) -> Vector3:
	var list := points("snowman")
	var heads := []
	for p: Node in ctl.players():
		if ctl.alive(p): heads.append(p.feet_position())
	if list.is_empty():
		if Game.world.has_method("random_street_point"):
			var c: Vector3 = heads.pick_random() if heads.size() else Vector3.INF
			return Game.world.random_street_point(c, max_dist if heads.size() else 0.0)
		var a := randf() * TAU
		return _ground((heads[0] if heads.size() else Vector3.ZERO) + Vector3(cos(a), 0, sin(a)) * min_dist * 1.3)
	var best: Vector3 = list[0].origin
	var best_cost := INF
	for i in list.size():
		var pos: Vector3 = list[i].origin
		var cost := randf() * 14.0
		var near := INF
		for h: Vector3 in heads:
			var d := pos.distance_to(h)
			near = minf(near, d)
			if d < min_dist: cost += 200.0 - d
			elif d < 45.0 and _sees(h, pos): cost += 35.0
		if near < INF and near > max_dist:
			cost += near - max_dist
		if _used.has(pos):
			cost += maxf(0.0, 40.0 - (ctl.now() - _used[pos]) * 6.0)
		if cost < best_cost:
			best_cost = cost
			best = pos
	_used[best] = ctl.now()
	return best
