extends SceneTree
## Rebuilds every procedural prop mesh. Run:
##   tools/run.sh --headless -s res://powerups/tools/bake_models.gd --
## Writes powerups/models/*.res and match/models/*.res

const Kit := preload("res://powerups/tools/mesh_kit.gd")
const L := Kit.Layer

const STEEL := Color(0.78, 0.8, 0.83)
const BRASS := Color(0.86, 0.66, 0.32)
const IRON := Color(0.16, 0.16, 0.17)
const PINE := Color(0.62, 0.42, 0.24)
const SNOW := Color(0.93, 0.95, 0.98)
const ROPE := Color(0.62, 0.5, 0.33)

var k: Kit


func _initialize() -> void:
	var only := OS.get_environment("ONLY").split(",", false)
	for n: String in ["cocoa", "rapid_pack", "ice_balls", "giant_balls", "cluster_balls", "seeker_balls", "blizzard_bomb",
			"slush_balls", "reflect_shield", "snow_fort", "speed_skates", "slow_time", "double_points", "snowman_ally",
			"mound", "ice_block", "fort_brick", "lantern", "flag", "target", "target_frame"]:
		if only.size() and not n in only:
			continue
		k = Kit.new()
		var t0 := Time.get_ticks_msec()
		var opts: Dictionary = call("_" + n)
		if opts.get("ao", true):
			k.bake_ao(opts.get("ground", -100.0), opts.get("reach", 0.22))
		var m := k.commit(opts.get("lods", true))
		var dir := "res://match/models/" if n in ["lantern", "flag", "target", "target_frame"] else "res://powerups/models/"
		ResourceSaver.save(m, dir + n + ".res", ResourceSaver.FLAG_COMPRESS)
		print("%-16s %5d tris %5d verts  %s  %d ms" % [n, k.idx.size() / 3, k.v.size(), m.get_aabb().size.snappedf(0.01), Time.get_ticks_msec() - t0])
	quit()


func _v2(a: Array) -> PackedVector2Array:
	var o := PackedVector2Array()
	for i in range(0, a.size(), 2): o.append(Vector2(a[i], a[i + 1]))
	return o


func _snow(uvs := 2.2) -> void:
	k.mat(L.SNOW, SNOW, 0.0, 1.0, Kit.SNOW, uvs)


func _iron() -> void:
	k.mat(L.METAL, IRON, 0.7, 1.0, 0.0, 3.0)


# ---------------------------------------------------------------- props

func _cocoa() -> Dictionary:
	# Enamel mug on a round of birch.
	k.at(Vector3(0, 0.0, 0), Vector3(3, 0, -4))
	k.mat(L.PINE, Color(0.72, 0.56, 0.38), 0.0, 1.1, 0.0, 3.0)
	k.lathe(_v2([0.0, 0.03, 0.148, 0.03, 0.152, 0.024]), 28, true)
	k.mat(L.PINE, Color(0.34, 0.27, 0.2), 0.0, 1.3, 0.0, 6.0)
	k.lathe(_v2([0.152, 0.024, 0.158, 0.0, 0.156, -0.06]), 28, true, 0.012)
	k.at(Vector3(0.01, 0.03, 0.0), Vector3(0, 30, 0))
	k.mat(L.PLAIN, Color(0.62, 0.05, 0.05), 0.0, 0.38, Kit.ENAMEL, 2.0)
	k.lathe(_v2([0.0, 0.0, 0.07, 0.0, 0.082, 0.006, 0.086, 0.02, 0.088, 0.17]), 32)
	k.mat(L.PLAIN, Color(0.06, 0.07, 0.12), 0.0, 0.4, Kit.ENAMEL)
	k.lathe(_v2([0.088, 0.17, 0.0915, 0.174, 0.0905, 0.179, 0.086, 0.179, 0.084, 0.174]), 32)
	k.mat(L.PLAIN, Color(0.93, 0.91, 0.86), 0.0, 0.4, Kit.ENAMEL)
	k.lathe(_v2([0.084, 0.174, 0.083, 0.145]), 32)
	k.mat(L.PLAIN, Color(0.24, 0.115, 0.055), 0.0, 0.35, 0.0, 6.0)
	k.lathe(_v2([0.0, 0.15, 0.07, 0.15, 0.083, 0.153]), 28, true)
	k.mat(L.PLAIN, Color(0.62, 0.05, 0.05), 0.0, 0.38, Kit.ENAMEL)
	k.tube(Kit.arc(Vector3(0.086, 0.09, 0), 0.052, 78, -78, 14), 0.0105, 10, true, false, 0.7)
	k.mat(L.PLAIN, Color(0.96, 0.93, 0.89), 0.0, 1.4, Kit.SNOW, 3.0)
	for m: Array in [[-0.03, 0.02, 12.0], [0.032, 0.03, 50.0], [0.005, -0.036, 80.0], [-0.045, -0.028, 30.0], [0.048, -0.02, 10.0]]:
		k.at(Vector3(m[0], 0.158, m[1]), Vector3(m[2] * 0.3, m[2], 14))
		k.lathe(_v2([0.0, 0.014, 0.012, 0.014, 0.0165, 0.009, 0.0165, -0.008, 0.012, -0.012]), 12, true)
		k.pop()
	# cinnamon stick
	k.mat(L.PINE, Color(0.42, 0.2, 0.09), 0.0, 1.2, 0.0, 8.0)
	k.tube(PackedVector3Array([Vector3(0.02, 0.13, 0.03), Vector3(-0.06, 0.245, -0.045)]), 0.008, 10)
	k.pop()
	k.pop()
	return {ground = -0.02}


func _rapid_pack() -> Dictionary:
	# Aluminium snowball press, open, with a perfect ball in one cup.
	k.at(Vector3(0, 0.075, 0), Vector3(-14, 20, 10))
	for side: float in [-1.0, 1.0]:
		k.at(Vector3(side * 0.092, 0.0 + (0.02 if side > 0 else 0.0), 0.02), Vector3(0, 0, -side * 28.0))
		k.mat(L.METAL, STEEL, 0.75, 0.75, 0.0, 3.0)
		var cup := PackedVector2Array()
		for i in 9: cup.append(Vector2(sin(PI * 0.5 * i / 8.0), -cos(PI * 0.5 * i / 8.0)) * 0.084)
		cup.append(Vector2(0.093, 0.0)); cup.append(Vector2(0.093, 0.005)); cup.append(Vector2(0.0795, 0.005))
		k.lathe(cup, 28)
		var inner := PackedVector2Array()
		for i in 9: inner.append(Vector2(sin(PI * 0.5 * (8 - i) / 8.0), -cos(PI * 0.5 * (8 - i) / 8.0)) * 0.0795)
		k.lathe(inner, 28)
		# arm and rubber grip
		k.mat(L.METAL, STEEL, 0.95, 0.8, 0.0, 3.0)
		k.tube(PackedVector3Array([Vector3(0, -0.02, -0.08), Vector3(0, -0.012, -0.12), Vector3(side * 0.01, -0.005, -0.19)]), 0.0095, 10)
		k.mat(L.PLAIN, Color(0.75, 0.12, 0.06), 0.0, 1.0, 0.0, 6.0)
		k.tube(PackedVector3Array([Vector3(side * 0.01, -0.005, -0.18), Vector3(side * 0.016, 0.0, -0.25), Vector3(side * 0.018, 0.006, -0.335)]),
			[0.0145, 0.0155, 0.0135], 12)
		if side < 0:
			_snow(3.0)
			k.at(Vector3(0, 0.012, 0))
			k.ball(Vector3.ONE * 0.077, 16, 24, 0.008, 3.0)
			k.pop()
		k.pop()
	k.mat(L.METAL, BRASS, 0.9, 0.8)
	k.tube(PackedVector3Array([Vector3(-0.012, 0.025, 0.1), Vector3(0.012, 0.03, 0.1)]), 0.012, 10)
	k.pop()
	for b: Array in [[0.16, 0.02, 0.1, 0.05], [-0.18, 0.015, -0.06, 0.05], [0.11, 0.012, 0.18, 0.047]]:
		k.at(Vector3(b[0], b[1], b[2]))
		_snow(3.0)
		k.ball(Vector3.ONE * b[3], 12, 18, 0.01, b[0] * 40.0)
		k.pop()
	return {ground = -0.01}


func _pail(r0: float, r1: float, h: float, tint: Color, rough: float) -> void:
	k.mat(L.METAL, tint, 0.6, rough, 0.0, 3.0)
	k.lathe(_v2([0.0, 0.0, r0, 0.0, r0, 0.008, lerpf(r0, r1, 0.3), h * 0.3, lerpf(r0, r1, 0.32) + 0.005, h * 0.33,
		lerpf(r0, r1, 0.34) + 0.005, h * 0.36, lerpf(r0, r1, 0.38), h * 0.39, lerpf(r0, r1, 0.74), h * 0.74,
		lerpf(r0, r1, 0.76) + 0.005, h * 0.77, lerpf(r0, r1, 0.8), h * 0.81, r1, h, r1 + 0.007, h + 0.003, r1 + 0.007, h + 0.01, r1, h + 0.012]), 32)
	k.lathe(_v2([r1, h + 0.012, r1 - 0.006, h, r0 + 0.02, h * 0.2]), 32)
	for s: float in [-1.0, 1.0]: # handle ears
		k.at(Vector3(s * (r1 + 0.006), h - 0.03, 0))
		k.box(Vector3(0.006, 0.05, 0.034), 0.002)
		k.pop()


func _ice_balls() -> Dictionary:
	k.at(Vector3(0, -0.02, 0), Vector3(-9, 0, 7))
	_pail(0.1, 0.142, 0.22, Color(0.74, 0.77, 0.8), 0.95)
	k.mat(L.METAL, IRON, 0.8, 1.0)
	k.tube(Kit.arc(Vector3(0, 0.19, 0), 0.15, 0, 180, 20, Vector3.RIGHT, Vector3(0, 0.25, 0.97).normalized()), 0.0042, 6)
	k.mat(L.PINE, PINE, 0.0, 1.0)
	k.tube(PackedVector3Array([Vector3(-0.045, 0.228, 0.145), Vector3(0.045, 0.228, 0.145)]), 0.013, 10)
	_snow()
	k.at(Vector3(0, 0.17, 0))
	k.ball(Vector3(0.128, 0.03, 0.128), 8, 20, 0.12, 1.0)
	k.pop()
	k.mat(L.PLAIN, Color(0.42, 0.66, 0.82), 0.0, 0.16, Kit.ICE, 2.0)
	for b: Array in [[0.06, 0.21, 0.03], [-0.045, 0.213, 0.05], [0.0, 0.212, -0.058], [-0.075, 0.2, -0.03], [0.075, 0.205, -0.05], [0.008, 0.268, 0.005]]:
		k.at(Vector3(b[0], b[1], b[2]), Vector3(b[0] * 900, b[2] * 900, 0))
		k.ball(Vector3.ONE * 0.044, 12, 18, 0.018, b[0] * 50.0)
		k.pop()
	k.pop()
	k.mat(L.PLAIN, Color(0.42, 0.66, 0.82), 0.0, 0.16, Kit.ICE, 2.0)
	k.at(Vector3(0.19, 0.03, 0.09)); k.ball(Vector3.ONE * 0.044, 12, 18, 0.02, 5.0); k.pop()
	return {ground = -0.01}


func _crate(size: Vector3, open := true) -> void:
	var t := 0.014
	for s: float in [-1.0, 1.0]:
		for i in 2: # two boards per side
			var y := size.y * (0.25 + 0.5 * i)
			var tint := PINE.lightened(0.06 * i + (0.05 if s > 0 else 0.0))
			k.mat(L.PINE, tint, 0.0, 1.2, 0.0, 2.4)
			k.at(Vector3(s * (size.x * 0.5 - t * 0.5), y, 0)); k.box(Vector3(t, size.y * 0.47, size.z), 0.003); k.pop()
			k.mat(L.PINE, tint.darkened(0.08), 0.0, 1.2, 0.0, 2.4)
			k.at(Vector3(0, y, s * (size.z * 0.5 + t * 0.5))); k.box(Vector3(size.x + t * 0.4, size.y * 0.47, t), 0.003); k.pop()
		for c: float in [-1.0, 1.0]:
			k.mat(L.PINE, PINE.darkened(0.2), 0.0, 1.2, 0.0, 2.4)
			k.at(Vector3(s * (size.x * 0.5 - 0.02), size.y * 0.5, c * (size.z * 0.5 + t * 1.45))); k.box(Vector3(0.032, size.y * 1.04, t), 0.003); k.pop()
			_iron()
			for i in 2:
				k.at(Vector3(s * (size.x * 0.5 - 0.02), size.y * (0.25 + 0.5 * i), c * (size.z * 0.5 + t * 2.0)), Vector3(90 * c, 0, 0))
				k.lathe(_v2([0.0, 0.003, 0.0035, 0.002, 0.005, 0.0]), 8, true)
				k.pop()
	if open:
		k.mat(L.PINE, PINE.darkened(0.4), 0.0, 1.2)
		k.at(Vector3(0, 0.01, 0)); k.box(Vector3(size.x - t, 0.012, size.z), 0.002); k.pop()


func _giant_balls() -> Dictionary:
	# One absurd snowball, roped onto a small crate.
	k.at(Vector3(0, -0.05, 0), Vector3(4, 14, -6))
	_crate(Vector3(0.3, 0.13, 0.27))
	_snow(1.6)
	k.at(Vector3(0, 0.205, 0)); k.ball(Vector3(0.163, 0.158, 0.163), 22, 32, 0.022, 2.0); k.pop()
	k.mat(L.HESSIAN, ROPE, 0.0, 1.2, 0.0, 14.0)
	for z: float in [-0.05, 0.055]:
		var p := Kit.arc(Vector3(0, 0.205, z), sqrt(0.1665 * 0.1665 - z * z) + 0.003, -28, 208, 26)
		p.insert(0, Vector3(0.158, 0.07, z)); p.append(Vector3(-0.158, 0.07, z))
		k.tube(p, 0.0075, 8)
	var knot := Kit.arc(Vector3(0.01, 0.372, 0.0), 0.017, 0, 330, 12, Vector3.RIGHT, Vector3(0, 0.4, 1).normalized())
	k.tube(knot, 0.0075, 8)
	k.pop()
	return {ground = 0.0}


func _cluster_balls() -> Dictionary:
	# Market tray of small ones, stacked like oranges.
	k.at(Vector3(0, -0.02, 0), Vector3(7, -12, 5))
	_crate(Vector3(0.34, 0.1, 0.25))
	_snow(3.0)
	var r := 0.0375
	for layer in 3:
		var nx := 4 - layer
		var nz := 3 - layer
		for i in nx:
			for j in nz:
				k.at(Vector3((i - (nx - 1) * 0.5) * 0.077, 0.06 + layer * 0.056, (j - (nz - 1) * 0.5) * 0.077), Vector3(i * 70, j * 50, layer * 30))
				k.ball(Vector3.ONE * r, 9, 14, 0.03, i * 3.0 + j * 7.0 + layer)
				k.pop()
	k.pop()
	k.at(Vector3(0.23, 0.015, 0.09)); k.ball(Vector3.ONE * r, 9, 14, 0.03, 4.0); k.pop()
	return {ground = -0.01}


func _seeker_balls() -> Dictionary:
	# A horseshoe magnet with snow on its poles, frozen in a block (drawn separately).
	k.at(Vector3(0, 0.255, 0), Vector3(8, 18, 10))
	var bar := func(path: PackedVector3Array) -> void: k.tube(path, 0.024, 12, true, false, 0.62)
	var top := Kit.arc(Vector3(0, 0.01, 0), 0.062, 0, 180, 18)
	top.insert(0, Vector3(0.062, -0.025, 0)); top.append(Vector3(-0.062, -0.025, 0))
	k.mat(L.PLAIN, Color(0.78, 0.045, 0.035), 0.0, 0.7, Kit.ENAMEL, 3.0)
	bar.call(top)
	k.mat(L.METAL, STEEL, 0.95, 0.75)
	for s: float in [-1.0, 1.0]:
		bar.call(PackedVector3Array([Vector3(s * 0.062, -0.0255, 0), Vector3(s * 0.062, -0.07, 0)]))
	_snow(4.0)
	for b: Array in [[-0.062, -0.09, 0.0, 0.03], [0.058, -0.088, 0.006, 0.026], [0.012, -0.105, 0.004, 0.024]]:
		k.at(Vector3(b[0], b[1], b[2])); k.ball(Vector3.ONE * b[3], 10, 14, 0.03, b[0] * 60.0); k.pop()
	k.pop()
	return {}


func _blizzard_bomb() -> Dictionary:
	# A snow globe with weather of its own.
	k.at(Vector3(0, 0.0, 0), Vector3(5, 0, -7))
	k.mat(L.PINE, Color(0.3, 0.15, 0.08), 0.0, 0.7, 0.0, 3.0)
	k.lathe(_v2([0.0, -0.02, 0.135, -0.02, 0.14, -0.01, 0.138, 0.012, 0.122, 0.022, 0.118, 0.045, 0.125, 0.056, 0.126, 0.066, 0.115, 0.074, 0.09, 0.076]), 36)
	k.mat(L.METAL, BRASS, 0.95, 0.7)
	k.lathe(_v2([0.112, 0.074, 0.117, 0.078, 0.117, 0.09, 0.108, 0.096, 0.1, 0.096]), 36)
	k.at(Vector3(0, 0.035, 0.121), Vector3(6, 0, 0)); k.box(Vector3(0.075, 0.02, 0.005), 0.002); k.pop()
	k.mat(L.PLAIN, Color(0.5, 0.65, 0.85), 0.0, 0.08, Kit.GLOBE, 1.0)
	k.at(Vector3(0, 0.2, 0)); k.ball(Vector3.ONE * 0.128, 20, 32); k.pop()
	k.pop()
	return {ground = 0.0}


func _slush_balls() -> Dictionary:
	# Fairground slush, abandoned.
	k.at(Vector3(0, -0.02, 0), Vector3(-7, 25, 9))
	var segs := 30
	for i in segs: # striped paper cup
		var red := (i / 3) % 2 == 0
		k.mat(L.PLAIN, Color(0.8, 0.09, 0.08) if red else Color(0.94, 0.93, 0.9), 0.0, 0.8, 0.0, 2.0)
		var a := TAU * i / segs
		var b := TAU * (i + 1) / segs
		var q := []
		for s: Array in [[a, 0.076, 0.0], [b, 0.076, 0.0], [a, 0.108, 0.21], [b, 0.108, 0.21]]:
			var d := Vector3(cos(s[0]), 0, sin(s[0]))
			q.append(k._vert(d * s[1] + Vector3(0, s[2], 0), (d + Vector3(0, -0.15, 0)).normalized(), Vector2(s[0] * 0.1, s[2])))
		k._quad(q[0], q[1], q[2], q[3])
	k.mat(L.PLAIN, Color(0.94, 0.93, 0.9), 0.0, 0.8)
	k.tube(Kit.arc(Vector3(0, 0.212, 0), 0.109, 0, 345, 30, Vector3.RIGHT, Vector3.BACK), 0.0042, 6, false, true)
	k.mat(L.SNOW, Color(0.05, 0.62, 0.78), 0.0, 0.35, Kit.ICE, 4.0)
	k.at(Vector3(0, 0.205, 0)); k.ball(Vector3(0.102, 0.078, 0.102), 16, 28, 0.05, 4.0, -0.2); k.pop()
	k.mat(L.PLAIN, Color(0.95, 0.72, 0.1), 0.0, 0.6)
	k.tube(PackedVector3Array([Vector3(0.02, 0.2, 0.0), Vector3(0.055, 0.36, 0.02), Vector3(0.063, 0.385, 0.024), Vector3(0.12, 0.425, 0.045)]), 0.0085, 10, false)
	k.pop()
	k.mat(L.SNOW, Color(0.05, 0.62, 0.78), 0.0, 0.35, Kit.ICE, 4.0)
	k.at(Vector3(0.13, 0.0, 0.1)); k.ball(Vector3(0.085, 0.018, 0.06), 8, 16, 0.12, 2.0); k.pop()
	return {ground = -0.01}


func _reflect_shield() -> Dictionary:
	# Polished round shield standing in the drift.
	k.at(Vector3(0, 0.15, 0), Vector3(-47, 0, 0))
	k.at(Vector3.ZERO, Vector3(0, 0, 8))
	k.mat(L.METAL, Color(0.88, 0.91, 0.95), 1.0, 0.24, 0.0, 1.0)
	var dome := PackedVector2Array()
	for i in 13:
		var r := 0.055 + 0.145 * i / 12.0
		dome.append(Vector2(r, -(0.046 - 0.046 * pow(r / 0.21, 2.0))))
	for i in dome.size(): dome[i].y = -dome[i].y
	k.lathe(dome, 48, true)
	k.mat(L.METAL, BRASS, 1.0, 0.55)
	k.lathe(_v2([0.198, 0.004, 0.204, 0.012, 0.214, 0.012, 0.22, 0.004, 0.22, -0.006, 0.2, -0.008]), 48, true)
	k.lathe(_v2([0.0, 0.078, 0.014, 0.076, 0.034, 0.066, 0.05, 0.05, 0.058, 0.046, 0.066, 0.043, 0.066, 0.04]), 32, true)
	for i in 12:
		var a := TAU * i / 12.0
		k.at(Vector3(cos(a) * 0.185, 0.0115, sin(a) * 0.185)); k.ball(Vector3(0.007, 0.0055, 0.007), 5, 8); k.pop()
	k.mat(L.LEATHER, Color(0.25, 0.13, 0.07), 0.0, 1.0, 0.0, 4.0)
	k.lathe(_v2([0.0, -0.008, 0.2, -0.008]), 32)
	k.pop()
	k.pop()
	return {ground = 0.0}


func _snow_fort() -> Dictionary:
	# Castle pail with a turret already turned out next to it, and a spade.
	k.at(Vector3(-0.075, 0.0, 0.0), Vector3(-5, 0, 9))
	k.mat(L.PLAIN, Color(0.08, 0.26, 0.62), 0.0, 0.8, 0.0, 2.0)
	k.lathe(_v2([0.0, 0.0, 0.074, 0.0, 0.08, 0.006, 0.1, 0.16, 0.108, 0.164, 0.108, 0.178, 0.1, 0.18]), 28)
	k.lathe(_v2([0.1, 0.18, 0.096, 0.16, 0.08, 0.05]), 28)
	_snow(3.0)
	k.at(Vector3(0, 0.165, 0)); k.ball(Vector3(0.096, 0.04, 0.096), 8, 20, 0.09, 6.0); k.pop()
	k.mat(L.PLAIN, Color(0.93, 0.92, 0.9), 0.0, 0.8)
	k.tube(Kit.arc(Vector3(0, 0.165, 0), 0.108, 0, 180, 18, Vector3.RIGHT, Vector3(0, -0.35, 0.94).normalized()), 0.0055, 8)
	k.pop()
	_snow(2.4)
	k.at(Vector3(0.125, -0.02, 0.035), Vector3(0, 20, 0))
	k.lathe(_v2([0.103, -0.01, 0.1, 0.02, 0.086, 0.135, 0.08, 0.142, 0.058, 0.142, 0.054, 0.128, 0.0, 0.126]), 28, false, 0.006)
	for i in 5:
		var a := TAU * i / 5.0
		k.at(Vector3(cos(a) * 0.069, 0.155, sin(a) * 0.069), Vector3(0, -rad_to_deg(a), 0)); k.box(Vector3(0.03, 0.036, 0.042), 0.009, 0.0012); k.pop()
	k.pop()
	k.at(Vector3(0.03, 0.12, -0.12), Vector3(20, 0, -16))
	k.mat(L.PINE, Color(0.7, 0.5, 0.3), 0.0, 1.0, 0.0, 4.0)
	k.tube(PackedVector3Array([Vector3(0, -0.02, 0), Vector3(0, 0.23, 0)]), 0.0105, 10)
	k.tube(PackedVector3Array([Vector3(-0.045, 0.235, 0), Vector3(0.045, 0.235, 0)]), 0.0115, 10)
	k.mat(L.METAL, Color(0.75, 0.1, 0.07), 0.2, 0.9)
	k.at(Vector3(0, -0.08, 0)); k.box(Vector3(0.105, 0.14, 0.006), 0.0028); k.pop()
	k.pop()
	return {ground = 0.0}


func _boot() -> void:
	var rings := []
	# y, centre z, half length, half width, squareness
	for r: Array in [[0.0, 0.0, 0.128, 0.041, 2.6], [0.018, 0.0, 0.134, 0.046, 2.6], [0.045, -0.002, 0.13, 0.046, 2.4], [0.066, -0.014, 0.113, 0.044, 2.2],
			[0.088, -0.034, 0.088, 0.042, 2.1], [0.112, -0.048, 0.068, 0.041, 2.0], [0.15, -0.055, 0.058, 0.041, 2.0], [0.19, -0.056, 0.058, 0.043, 2.0],
			[0.225, -0.056, 0.063, 0.048, 2.0]]:
		var ring := []
		for i in 28:
			var a := TAU * i / 28.0
			var c := cos(a)
			var s := sin(a)
			var w: float = r[3] * (1.0 - 0.13 * s if r[0] < 0.07 else 1.0)
			ring.append(Vector3(signf(c) * pow(absf(c), 2.0 / r[4]) * w, r[0], r[1] + signf(s) * pow(absf(s), 2.0 / r[4]) * r[2]))
		rings.append(ring)
	k.mat(L.LEATHER, Color(0.86, 0.83, 0.77), 0.0, 0.85, 0.0, 5.0)
	k.loft(rings)
	# padded cuff and dark opening
	k.mat(L.FELT, Color(0.5, 0.08, 0.08), 0.0, 1.3, 0.0, 8.0)
	var cuff := PackedVector3Array()
	for p: Vector3 in rings[8]: cuff.append(p + Vector3(0, 0.004, 0))
	k.tube(cuff, 0.0115, 8, false, true)
	k.mat(L.FELT, Color(0.1, 0.02, 0.02), 0.0, 1.3)
	k.at(Vector3(0, 0.212, -0.056)); k.lathe(_v2([0.0, 0.0, 0.05, 0.0]), 16, true); k.pop()
	# sole, heel, blade
	k.mat(L.LEATHER, Color(0.13, 0.08, 0.05), 0.0, 0.9, 0.0, 6.0)
	var lo := []
	var hi := []
	for p: Vector3 in rings[1]:
		lo.append(Vector3(p.x * 1.03, -0.012, p.z * 1.02)); hi.append(Vector3(p.x * 1.03, 0.003, p.z * 1.02))
	k.loft([lo, hi], true)
	k.at(Vector3(0, -0.018, -0.09)); k.box(Vector3(0.07, 0.022, 0.075), 0.004); k.pop()
	k.mat(L.METAL, STEEL, 1.0, 0.5, 0.0, 2.0)
	for z: float in [-0.09, 0.075]:
		k.at(Vector3(0, -0.04, z)); k.box(Vector3(0.007, 0.045, 0.045), 0.002); k.pop()
		k.at(Vector3(0, -0.027 if z < 0 else -0.014, z)); k.box(Vector3(0.058, 0.005, 0.066), 0.002); k.pop()
	var blade := []
	for x: float in [-0.0024, 0.0024]:
		blade.append(x)
	k.at(Vector3(0, -0.068, 0.0)); k.box(Vector3(0.0052, 0.024, 0.3), 0.0015); k.pop()
	k.tube(Kit.arc(Vector3(0, -0.046, 0.147), 0.022, -90, 40, 6, Vector3.BACK, Vector3.UP), 0.0034, 6)
	# laces
	k.mat(L.HESSIAN, Color(0.95, 0.93, 0.88), 0.0, 1.2, 0.0, 20.0)
	var front := [[0.07, 0.092], [0.09, 0.052], [0.112, 0.024], [0.14, 0.008], [0.168, 0.005], [0.196, 0.006]]
	for i in front.size():
		var a: Array = front[i]
		k.tube(PackedVector3Array([Vector3(-0.022, a[0], a[1] - 0.006), Vector3(0, a[0] + 0.007, a[1] + 0.004), Vector3(0.022, a[0] + 0.012, a[1] - 0.006)]), 0.0036, 6)
		if i < front.size() - 1:
			var b: Array = front[i + 1]
			k.tube(PackedVector3Array([Vector3(0.022, a[0], a[1] - 0.006), Vector3(0, (a[0] + b[0]) * 0.5 + 0.003, (a[1] + b[1]) * 0.5 + 0.004), Vector3(-0.022, b[0], b[1] - 0.006)]), 0.0036, 6)
	for s: float in [-1.0, 1.0]: # bow
		var top := Vector3(0, 0.206, 0.012)
		k.tube(PackedVector3Array([top, top + Vector3(s * 0.03, 0.014, 0.012), top + Vector3(s * 0.05, -0.004, 0.016), top + Vector3(s * 0.034, -0.02, 0.014), top + Vector3(0, -0.002, 0.004)]), 0.0034, 6)
		k.tube(PackedVector3Array([top, top + Vector3(s * 0.02, -0.03, 0.016), top + Vector3(s * 0.034, -0.075, 0.02)]), 0.0034, 6)


func _speed_skates() -> Dictionary:
	k.at(Vector3(-0.08, 0.115, 0.0), Vector3(-10, 22, 9)); _boot(); k.pop()
	k.at(Vector3(0.15, 0.085, -0.02), Vector3(-6, -28, -62)); _boot(); k.pop()
	return {ground = 0.0}


func _slow_time() -> Dictionary:
	# A pocket watch, stopped in ice.
	k.at(Vector3(0, 0.245, 0.01), Vector3(84, 12, 0))
	k.mat(L.METAL, BRASS, 1.0, 0.5)
	k.lathe(_v2([0.0, -0.026, 0.05, -0.024, 0.086, -0.012, 0.095, 0.0, 0.09, 0.012, 0.081, 0.019, 0.076, 0.017, 0.075, 0.009]), 40)
	k.mat(L.PLAIN, Color(0.95, 0.92, 0.84), 0.0, 0.7, Kit.ENAMEL)
	k.lathe(_v2([0.0, 0.0095, 0.0755, 0.0095]), 40, true)
	k.mat(L.PLAIN, Color(0.03, 0.03, 0.04), 0.0, 0.6)
	for i in 12:
		var a := TAU * i / 12.0
		var big := i % 3 == 0
		k.at(Vector3(sin(a) * 0.062, 0.0105, -cos(a) * 0.062), Vector3(0, -rad_to_deg(a), 0)); k.box(Vector3(0.007 if big else 0.003, 0.0015, 0.018 if big else 0.011), 0.0005); k.pop()
	for h: Array in [[305.0, 0.036, 0.0075], [62.0, 0.055, 0.005]]:
		var a := deg_to_rad(h[0])
		k.at(Vector3(sin(a) * h[1] * 0.42, 0.0125, -cos(a) * h[1] * 0.42), Vector3(0, -h[0], 0)); k.box(Vector3(h[2], 0.002, h[1] * 1.15), 0.0007); k.pop()
	k.mat(L.METAL, BRASS, 1.0, 0.5)
	k.at(Vector3(0, 0.014, 0)); k.ball(Vector3(0.007, 0.004, 0.007), 6, 10); k.pop()
	k.tube(PackedVector3Array([Vector3(0, 0, -0.092), Vector3(0, 0, -0.112)]), 0.01, 12)
	k.tube(PackedVector3Array([Vector3(0, 0, -0.11), Vector3(0, 0, -0.126)]), 0.0145, 16)
	k.tube(Kit.arc(Vector3(0, 0, -0.133), 0.026, 0, 340, 20, Vector3.RIGHT, Vector3.FORWARD), 0.0036, 8, false, true)
	# chain drifting down through the ice
	for i in 11:
		var t := i / 10.0
		var p := Vector3(0.028 + t * 0.075, -0.004 - 0.025 * sin(t * 3.0), -0.125 + 0.2 * t * t + 0.03 * sin(t * 5.0))
		k.at(p, Vector3(0, -30 - 50 * t, 90 * (i % 2)))
		var link := PackedVector3Array()
		for j in 10: link.append(Vector3(cos(TAU * j / 10.0) * 0.007, 0, sin(TAU * j / 10.0) * 0.012))
		k.tube(link, 0.0022, 5, false, true)
		k.pop()
	k.pop()
	return {}


func _double_points() -> Dictionary:
	# Christmas parcel, wrapped by someone who cared.
	k.at(Vector3(0, -0.02, 0), Vector3(6, 24, -8))
	k.mat(L.PLAIN, Color(0.5, 0.035, 0.05), 0.0, 0.75, Kit.ENAMEL, 2.0)
	k.at(Vector3(0, 0.1, 0)); k.box(Vector3(0.26, 0.2, 0.22), 0.007); k.pop()
	k.mat(L.PLAIN, Color(0.4, 0.028, 0.04), 0.0, 0.75, Kit.ENAMEL, 2.0)
	k.at(Vector3(0, 0.205, 0)); k.box(Vector3(0.276, 0.05, 0.236), 0.006); k.pop()
	var gold := Color(0.92, 0.7, 0.3)
	k.mat(L.PLAIN, gold, 0.55, 0.6, 0.0, 6.0)
	k.at(Vector3(0, 0.103, 0)); k.box(Vector3(0.044, 0.2065, 0.2265), 0.002); k.pop()
	k.at(Vector3(0, 0.103, 0)); k.box(Vector3(0.2665, 0.2065, 0.044), 0.002); k.pop()
	k.at(Vector3(0, 0.207, 0)); k.box(Vector3(0.044, 0.0545, 0.2425), 0.002); k.pop()
	k.at(Vector3(0, 0.207, 0)); k.box(Vector3(0.2825, 0.0545, 0.044), 0.002); k.pop()
	for i in 6: # bow loops: flat ribbon tubes
		var a := TAU * i / 6.0 + 0.3
		var o := Vector3(cos(a), 0, sin(a))
		var base := Vector3(0, 0.238, 0)
		var lift := 0.055 if i % 2 else 0.035
		k.tube(PackedVector3Array([base, base + o * 0.03 + Vector3(0, lift, 0), base + o * 0.075 + Vector3(0, lift * 1.1, 0), base + o * 0.092 + Vector3(0, lift * 0.5, 0), base + o * 0.07 + Vector3(0, 0.008, 0), base + o * 0.02]),
			[0.006, 0.014, 0.018, 0.018, 0.014, 0.006], 10, false, false, 0.22)
	k.at(Vector3(0, 0.252, 0)); k.ball(Vector3(0.02, 0.015, 0.02), 8, 12); k.pop()
	k.pop()
	return {ground = 0.0}


func _snowman_ally() -> Dictionary:
	# Everything a snowman needs, minus the snowman.
	var felt := Color(0.035, 0.035, 0.04)
	k.at(Vector3(-0.03, 0.07, -0.03), Vector3(12, 0, 9))
	k.mat(L.FELT, felt, 0.0, 1.2, 0.0, 6.0)
	k.lathe(_v2([0.0, 0.21, 0.09, 0.212, 0.102, 0.206, 0.104, 0.195, 0.096, 0.1, 0.098, 0.018, 0.108, 0.006, 0.15, 0.004, 0.168, 0.014, 0.17, 0.008, 0.15, -0.004, 0.09, -0.004]), 36, true)
	k.mat(L.PLAIN, Color(0.5, 0.05, 0.05), 0.0, 0.9)
	k.lathe(_v2([0.0985, 0.018, 0.1025, 0.022, 0.1, 0.058, 0.096, 0.062]), 36)
	_snow(3.0)
	k.at(Vector3(0.012, 0.212, 0)); k.ball(Vector3(0.082, 0.02, 0.078), 8, 20, 0.14, 2.0, -0.35); k.pop()
	k.pop()
	# carrot
	k.mat(L.PLAIN, Color(0.9, 0.34, 0.05), 0.0, 1.0, 0.0, 6.0)
	var path := PackedVector3Array()
	var radii := []
	for i in 12:
		var t := i / 11.0
		path.append(Vector3(0.02 + 0.19 * t, 0.045 - 0.016 * t + 0.006 * sin(t * 4.0), 0.15 + 0.025 * t))
		radii.append(0.0245 * pow(1.0 - t, 0.62) * (1.0 + 0.05 * sin(i * 4.7)) + 0.0015)
	k.tube(path, radii, 12)
	k.mat(L.PLAIN, Color(0.2, 0.36, 0.1), 0.0, 1.0)
	for i in 4:
		var a := i * 1.6
		k.tube(PackedVector3Array([Vector3(0.022, 0.045, 0.15), Vector3(-0.012, 0.055 + 0.008 * sin(a), 0.147 + 0.01 * cos(a)), Vector3(-0.04, 0.056 + 0.02 * sin(a), 0.142 + 0.024 * cos(a))]), [0.005, 0.0035, 0.002], 6)
	# coal
	k.mat(L.PLAIN, Color(0.03, 0.03, 0.032), 0.1, 0.85, 0.0, 8.0)
	for c: Array in [[-0.11, 0.15, 0.024], [-0.16, 0.11, 0.021], [-0.07, 0.185, 0.02], [-0.135, 0.19, 0.022]]:
		k.at(Vector3(c[0], 0.028, c[1]), Vector3(c[0] * 900, c[1] * 700, 30)); k.ball(Vector3(1.0, 0.8, 0.9) * c[2], 5, 7, 0.16, c[0] * 80.0); k.pop()
	# twigs
	k.mat(L.PINE, Color(0.2, 0.13, 0.09), 0.0, 1.3, 0.0, 6.0)
	k.tube(PackedVector3Array([Vector3(0.1, 0.02, -0.03), Vector3(0.15, 0.12, -0.06), Vector3(0.17, 0.22, -0.055), Vector3(0.21, 0.33, -0.09)]), [0.0085, 0.0075, 0.006, 0.004], 8)
	k.tube(PackedVector3Array([Vector3(0.168, 0.21, -0.055), Vector3(0.215, 0.27, -0.02), Vector3(0.23, 0.33, 0.0)]), [0.005, 0.004, 0.0025], 6)
	k.tube(PackedVector3Array([Vector3(0.158, 0.15, -0.058), Vector3(0.12, 0.23, -0.1), Vector3(0.115, 0.29, -0.13)]), [0.005, 0.004, 0.0025], 6)
	return {ground = 0.0}


# ---------------------------------------------------------------- shared

func _mound() -> Dictionary:
	# Disturbed snow heaped round the object. Radius 1, edge just under the surface.
	_snow(1.1)
	var rings := 14
	var segs := 40
	var pos := func(i: int, j: int) -> Vector3:
		var t := pow(float(i) / rings, 0.85)
		var a := TAU * j / segs
		var rad := t * (1.0 + 0.07 * sin(a * 3.0 + 1.0) + 0.04 * sin(a * 7.0))
		var h := 0.30 * pow(maxf(0.0, 1.0 - t * t), 1.4) - 0.05 * smoothstep(0.9, 1.0, t)
		h -= 0.16 * exp(-pow(t / 0.3, 2.0)) # dent where the thing sits
		h += 0.045 * smoothstep(0.1, 0.4, t) * (1.0 - smoothstep(0.7, 1.0, t)) * (sin(a * 4.0 + t * 6.0) + 0.7 * sin(a * 9.0 - t * 11.0) + 0.4 * sin(a * 17.0 + t * 19.0))
		return Vector3(cos(a) * rad, h, sin(a) * rad)
	for i in rings + 1:
		for j in segs + 1:
			var p: Vector3 = pos.call(i, j)
			var e := 0.02
			var di: Vector3 = pos.call(mini(i + 1, rings), j) - pos.call(maxi(i - 1, 0), j)
			var dj: Vector3 = pos.call(i, j + 1) - pos.call(i, j - 1)
			var nn := dj.cross(di).normalized() if i > 0 else Vector3.UP
			if nn.y < 0.0: nn = -nn
			k._vert(p, nn, Vector2(p.x, p.z))
	for i in rings:
		for j in segs:
			var a := i * (segs + 1) + j
			k._quad(a, a + 1, a + segs + 1, a + segs + 2)
	return {reach = 0.4}


func _ice_block() -> Dictionary:
	# Melted-edge block, 0.3 x 0.4 x 0.22 with its foot at y = 0.05.
	k.mat(L.PLAIN, Color(0.75, 0.9, 1.0), 0.0, 0.2, Kit.ICE, 1.0)
	var lat := 20
	var lon := 32
	k.at(Vector3(0, 0.25, 0))
	var f := func(i: int, j: int) -> Vector3:
		var t := PI * clampf(float(i) / lat, 0.0, 1.0)
		var a := TAU * j / lon
		var d := Vector3(sin(t) * cos(a), cos(t), sin(t) * sin(a))
		var q := 0.0
		for c in 3: q += pow(absf(d[c]), 7.0)
		d *= pow(q, -1.0 / 7.0) # superellipsoid
		d *= 1.0 + 0.028 * Kit._lumps(d * 1.4)
		return d * Vector3(0.165, 0.205, 0.115) * (1.0 - 0.05 * d.y)
	for i in lat + 1:
		for j in lon + 1:
			var nn: Vector3 = (f.call(i, j + 1) - f.call(i, j - 1)).cross(f.call(maxi(i - 1, 0), j) - f.call(mini(i + 1, lat), j))
			var p: Vector3 = f.call(i, j)
			if i == 0: nn = Vector3.UP
			if i == lat: nn = Vector3.DOWN
			if nn.dot(p) < 0: nn = -nn
			k._vert(p, nn, Vector2(p.x + p.z, p.y))
	for i in lat:
		for j in lon:
			var a := i * (lon + 1) + j
			k._quad(a, a + 1, a + lon + 1, a + lon + 2)
	k.pop()
	return {ao = false}


func _fort_brick() -> Dictionary:
	# Unit block, centred. The shader adds world-anchored lumps so neighbours meet unevenly.
	_snow(1.0)
	var N := 6
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var u := (axis + 1) % 3
			var w := (axis + 2) % 3
			var first := k.v.size()
			for i in N + 1:
				for j in N + 1:
					var c := Vector3()
					c[axis] = side
					c[u] = i * 2.0 / N - 1.0
					c[w] = j * 2.0 / N - 1.0
					var q := 0.0
					for e in 3: q += pow(absf(c[e]), 6.0)
					var p := c * pow(q, -1.0 / 6.0)
					var nn := Vector3()
					for e in 3: nn[e] = signf(p[e]) * pow(absf(p[e]), 5.0)
					k._vert(p * 0.5, nn, Vector2(c[u], c[w]) * 0.5)
			for i in N:
				for j in N:
					var a := first + i * (N + 1) + j
					k._quad(a, a + 1, a + N + 1, a + N + 2)
	return {ao = false}


func _lantern() -> Dictionary:
	# Storm lantern for the hill ring.
	k.mat(L.METAL, Color(0.28, 0.09, 0.06), 0.35, 0.9, 0.0, 3.0)
	k.lathe(_v2([0.0, 0.0, 0.085, 0.0, 0.088, 0.008, 0.086, 0.045, 0.07, 0.058, 0.045, 0.062, 0.042, 0.08, 0.05, 0.085, 0.05, 0.09]), 20)
	k.lathe(_v2([0.05, 0.235, 0.052, 0.24, 0.03, 0.255, 0.032, 0.275, 0.05, 0.28, 0.045, 0.296, 0.02, 0.31, 0.0, 0.312]), 20)
	for s: float in [-1.0, 1.0]:
		k.tube(PackedVector3Array([Vector3(s * 0.07, 0.04, 0), Vector3(s * 0.094, 0.08, 0), Vector3(s * 0.094, 0.24, 0), Vector3(s * 0.07, 0.275, 0), Vector3(s * 0.035, 0.285, 0)]), 0.0065, 7)
	k.tube(Kit.arc(Vector3(0, 0.285, 0), 0.075, 20, 160, 12), 0.003, 5)
	k.mat(L.PLAIN, Color(1.0, 0.75, 0.42), 0.0, 0.3, 0.0, 1.0, 1.0)
	k.lathe(_v2([0.046, 0.09, 0.062, 0.12, 0.066, 0.16, 0.058, 0.205, 0.046, 0.236]), 20)
	return {ground = 0.0}


func _flag() -> Dictionary:
	# Pole (UV2.y = 0) and pennant (UV2.y = 1, waved by the shader; UV.x runs along the cloth).
	k.mat(L.PINE, Color(0.36, 0.25, 0.17), 0.0, 1.2, 0.0, 3.0)
	k.tube(PackedVector3Array([Vector3(0, -0.3, 0), Vector3(0, 1.5, 0), Vector3(0, 4.2, 0)]), [0.04, 0.034, 0.024], 10)
	k.mat(L.METAL, BRASS, 0.9, 0.7)
	k.at(Vector3(0, 4.23, 0)); k.ball(Vector3.ONE * 0.05, 8, 12); k.pop()
	k.bake_ao(0.0)
	k.mat(L.HESSIAN, Color.WHITE, 0.0, 1.2, 0.0, 1.0)
	var nx := 18
	for side: float in [1.0, -1.0]:
		var first := k.v.size()
		for i in nx + 1:
			for j in 5:
				var x := i / float(nx)
				var h := lerpf(0.75, 0.1, x)
				var id := k._vert(Vector3(0.03 + x * 1.7, 3.72 + (j / 4.0 - 0.5) * h, 0.002 * side), Vector3(0, 0, side), Vector2(x, j / 4.0))
				k.uv2[id].y = 1.0
		for i in nx:
			for j in 4:
				var a := first + i * 5 + j
				k._quad(a, a + 1, a + 5, a + 6)
	return {ao = false, lods = false}


func _target() -> Dictionary:
	# Practice target: painted boards hung from an A-frame. Origin is the hinge; face looks down +Z.
	var rings := [Color(0.8, 0.77, 0.7), Color(0.55, 0.06, 0.05), Color(0.8, 0.77, 0.7), Color(0.55, 0.06, 0.05), Color(0.85, 0.62, 0.12)]
	var rad := [0.42, 0.34, 0.25, 0.16, 0.075, 0.0]
	k.at(Vector3(0, -0.5, 0), Vector3(90, 0, 0))
	for i in rings.size():
		k.mat(L.PINE, rings[i], 0.0, 1.1, 0.0, 1.6)
		k.lathe(_v2([rad[i + 1], 0.02, rad[i], 0.02]), 36, true)
	k.mat(L.PINE, Color(0.4, 0.28, 0.18), 0.0, 1.2, 0.0, 1.6)
	k.lathe(_v2([0.42, 0.02, 0.428, 0.012, 0.428, -0.012, 0.42, -0.02]), 36, true)
	k.lathe(_v2([0.42, -0.02, 0.0, -0.02]), 36, true)
	k.pop()
	k.mat(L.HESSIAN, ROPE, 0.0, 1.2, 0.0, 12.0)
	for s: float in [-1.0, 1.0]:
		k.tube(PackedVector3Array([Vector3(s * 0.25, 0.0, 0), Vector3(s * 0.25, -0.17, 0)]), 0.011, 6)
	return {}


func _target_frame() -> Dictionary:
	# Two A-frame legs each side, a crossbar, and the snow that has settled on it.
	k.mat(L.PINE, Color(0.36, 0.25, 0.16), 0.0, 1.2, 0.0, 2.0)
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			k.tube(PackedVector3Array([Vector3(s * 0.62, -0.15, z * 0.42), Vector3(s * 0.56, 1.8, z * -0.02)]), 0.032, 8)
	k.tube(PackedVector3Array([Vector3(-0.72, 1.76, 0), Vector3(0.72, 1.76, 0)]), 0.036, 10)
	_snow(3.0)
	k.at(Vector3(0, 1.79, 0)); k.ball(Vector3(0.66, 0.035, 0.036), 8, 14, 0.12, 2.0); k.pop()
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			k.at(Vector3(s * 0.615, 0.0, z * 0.38)); k.ball(Vector3(0.13, 0.07, 0.13), 6, 14, 0.12, s + z); k.pop()
	return {ground = 0.0}
