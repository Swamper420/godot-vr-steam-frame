class_name SnowmenPose
extends RefCounted
## Writes the event-driven half of a pose row: seeded individuality, part mask and craters.

const G := SnowmenRender.G
const SCARF_COLORS := [Color(0.62, 0.05, 0.05), Color(0.06, 0.16, 0.42), Color(0.08, 0.30, 0.14), Color(0.70, 0.45, 0.08), Color(0.36, 0.08, 0.30), Color(0.55, 0.52, 0.46), Color(0.10, 0.10, 0.12)]


static func dress(r: SnowmenRender, slot: int, kind: int, seed_: int) -> Dictionary:
	var g := RandomNumberGenerator.new()
	g.seed = hash(Vector2i(seed_, 7919))
	var o := slot * SnowmenRender.STRIDE
	var p := r.pose
	for i in SnowmenRender.STRIDE:
		p[o + i] = 0.0
	var king := kind == Defs.Snowman.KING
	var fat := g.randf_range(-0.09, 0.11)
	var scale := 1.0 if king else g.randf_range(0.93, 1.07)
	var mask := 0xFFFFFF & ~(1 << G.BALL_R | 1 << G.BALL_L) | (1 << G.BALL_R) | (1 << G.BALL_L)
	if g.randf() < 0.45: mask &= ~(1 << G.BROW)
	if g.randf() < 0.45: mask &= ~(1 << G.SCARF)
	if g.randf() < 0.12: mask &= ~(1 << G.MOUTH)
	if g.randf() < 0.25: mask &= ~(1 << G.BUTTON)
	if g.randf() < 0.35: mask &= ~(1 << G.XA)
	if g.randf() < 0.35: mask &= ~(1 << G.XB)
	var hat := -1
	match kind:
		Defs.Snowman.KING: hat = 4; mask |= 1 << G.BROW | 1 << G.MOUTH | 1 << G.BUTTON
		Defs.Snowman.GRUNT: hat = [-1, -1, 0, 1, 2, 2, 3, 1][g.randi() % 8]
		Defs.Snowman.PITCHER: hat = [2, 2, -1, 3][g.randi() % 4]
		Defs.Snowman.BRUTE: hat = [1, -1, 3][g.randi() % 3]
		Defs.Snowman.SNIPER: hat = [0, 0, -1][g.randi() % 3]
		Defs.Snowman.BOMBER: hat = [3, 1, 2][g.randi() % 3]
		Defs.Snowman.SHIELDBEARER: hat = [1, 1, -1][g.randi() % 3]
	if hat < 0: mask &= ~SnowmenRender.HAT_BIT
	p[o + 6] = scale; p[o + 7] = mask
	p[o + 8] = 1.0; p[o + 9] = 1.0; p[o + 10] = 1.0; p[o + 11] = 1.0
	p[o + 12] = 1.0 + fat + g.randf_range(-0.05, 0.05); p[o + 13] = 1.0 + g.randf_range(-0.07, 0.07)
	p[o + 14] = 1.0 + fat + g.randf_range(-0.05, 0.05); p[o + 15] = 1.0 + g.randf_range(-0.06, 0.08)
	p[o + 16] = 1.0 + g.randf_range(-0.07, 0.10); p[o + 17] = 1.0 + g.randf_range(-0.09, 0.09); p[o + 18] = 1.0
	p[o + 26] = g.randf_range(-0.10, 0.10)
	# resting arms: right up a little, left drooping
	var a := Vector3(1.0, g.randf_range(0.05, 0.65), g.randf_range(-0.35, 0.1)).normalized()
	var b := (a + Vector3(0, g.randf_range(-0.1, 0.55), -0.25)).normalized()
	var c := Vector3(-1.0, g.randf_range(-0.35, 0.4), g.randf_range(-0.35, 0.1)).normalized()
	var d := (c + Vector3(0, g.randf_range(-0.3, 0.45), -0.25)).normalized()
	_v3(p, o + 28, a); _v3(p, o + 32, b); _v3(p, o + 36, c); _v3(p, o + 40, d)
	p[o + 43] = g.randf_range(-0.9, 0.9)
	var col: Color = SCARF_COLORS[g.randi() % SCARF_COLORS.size()]
	p[o + 44] = col.r; p[o + 45] = col.g; p[o + 46] = col.b; p[o + 47] = g.randf() * 10.0
	col = SCARF_COLORS[g.randi() % SCARF_COLORS.size()]
	p[o + 48] = col.r; p[o + 49] = col.g; p[o + 50] = col.b; p[o + 51] = kind
	p[o + 52] = g.randf_range(-0.16, 0.10); p[o + 53] = g.randf_range(-0.16, 0.16); p[o + 54] = g.randf_range(0.96, 1.08) if not king else 1.0
	r.pose = p
	r.alloc(slot, kind, hat)
	return {scale = scale, hat = hat, rest_r = [a, b], rest_l = [c, d], mouth = p[o + 43], roll = p[o + 26]}


static func _v3(p: PackedFloat32Array, i: int, v: Vector3) -> void:
	p[i] = v.x; p[i + 1] = v.y; p[i + 2] = v.z


static func set_part(r: SnowmenRender, slot: int, group: int, on: bool) -> void:
	var i := slot * SnowmenRender.STRIDE + 7
	var m := int(r.pose[i])
	r.pose[i] = (m | 1 << group) if on else (m & ~(1 << group))


static func has_part(r: SnowmenRender, slot: int, group: int) -> bool:
	return int(r.pose[slot * SnowmenRender.STRIDE + 7]) & (1 << group) != 0


## Carves a crater. c in rest-pose metres. Overlapping hits deepen; when full the smallest is replaced.
static func add_hit(r: SnowmenRender, slot: int, c: Vector3, radius: float) -> void:
	var o := slot * SnowmenRender.STRIDE
	var kh := int(r.pose[o + 51])
	var n := kh >> 4
	var at := n
	for i in n:
		var q := o + 56 + i * 4
		if Vector3(r.pose[q], r.pose[q + 1], r.pose[q + 2]).distance_to(c) < radius * 0.7:
			r.pose[q + 3] = minf(r.pose[q + 3] * 1.18, radius * 1.8)
			return
	if n >= SnowmenRender.MAX_HITS:
		at = 0
		for i in n:
			if r.pose[o + 59 + i * 4] < r.pose[o + 59 + at * 4]:
				at = i
	else:
		r.pose[o + 51] = (kh & 15) | ((n + 1) << 4)
	var w := o + 56 + at * 4
	r.pose[w] = c.x; r.pose[w + 1] = c.y; r.pose[w + 2] = c.z; r.pose[w + 3] = radius
