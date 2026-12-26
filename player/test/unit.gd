extends SceneTree
## godot --headless --path . -s player/test/unit.gd      estimator, codec, assist
const Est := preload("res://player/throw_estimator.gd")
const Codec := preload("res://player/pose_codec.gd")
var fails := 0

func _init() -> void:
	seed(42)
	for hz in [72.0, 90.0, 120.0]:
		for sp in [5.0, 10.0, 15.0]:
			_throws(sp, hz, 0.0)
			_throws(sp, hz, 0.05)
	_drop()
	_codec()
	print("UNIT ", "OK" if fails == 0 else "FAILED %d" % fails)
	quit(fails)

func ok(c: bool, what: String) -> void:
	if not c: fails += 1
	print("  ", "pass " if c else "FAIL ", what)

## Arm modelled as shoulder-elbow swing + wrist flick; speed is a bell curve; tracker noise added.
## late = seconds after the peak at which the fingers actually open.
func _throws(speed: float, hz: float, late: float) -> void:
	var ang_e := 0.0; var sp_e := 0.0; var ang_max := 0.0; var bias := 0.0; var N := 200
	var naive := 0.0
	for k in N:
		var est := Est.new()
		var axis := Vector3(1, randf_range(-0.4, 0.4), randf_range(-0.3, 0.3)).normalized()
		var R := randf_range(0.8, 1.1); var lever := Vector3(-0.03, -0.01, -0.07)
		var width := minf(randf_range(1.7, 2.2) / (2.5066 * speed / R), 0.14)   # s: a throw sweeps the arm ~110 deg
		var phase := randf() / hz
		var wmax := 1.0
		var pose := func(t: float, w0: float) -> Transform3D:
			# angle = integral of a gaussian speed profile
			var a := w0 * width * 1.2533 * _erf(t / (width * 1.41421))
			var b := Basis(axis, -a)
			var g := b * Vector3(0, R, 0)
			return Transform3D(b * Basis(Vector3.RIGHT, 0.4 - a * 0.35), g)
		# scale w0 so that the ball point peaks at `speed`
		var h := 1e-4
		var vp: Vector3 = ((pose.call(h, 10.0) * lever) - (pose.call(-h, 10.0) * lever)) / (2.0 * h)
		var w0 := 10.0 * speed / vp.length()
		var truth: Vector3 = ((pose.call(h, w0) * lever) - (pose.call(-h, w0) * lever)) / (2.0 * h)
		var t := -0.4 + phase
		var last: Vector3; var prev: Vector3
		while t <= late:
			var x: Transform3D = pose.call(t, w0)
			var p := x.origin + Vector3(randfn(0, 0.0006), randfn(0, 0.0006), randfn(0, 0.0006))
			var q := (Basis(Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized(), randfn(0, 0.004)) * x.basis).get_rotation_quaternion()
			est.add(p, q, t); prev = last; last = p + q * lever
			t += 1.0 / hz + randfn(0, 0.0002)
		var v: Vector3 = est.estimate(lever, 5, late)
		var a := rad_to_deg(v.angle_to(truth)); ang_e += a; ang_max = maxf(ang_max, a)
		sp_e += absf(v.length() / speed - 1.0); bias += v.length() / speed - 1.0
		naive += rad_to_deg(((last - prev) * hz).angle_to(truth))
	ok(ang_e / N < (3.5 if hz < 80 else 2.1) and sp_e / N < 0.05, "throw %4.1f m/s %3d Hz release %+3d ms: dir %.2f deg (max %.1f, last-frame method %.1f), speed err %.1f%% bias %+.1f%%" % [speed, hz, late * 1000, ang_e / N, ang_max, naive / N, sp_e / N * 100, bias / N * 100])

func _erf(x: float) -> float:
	var t := 1.0 / (1.0 + 0.3275911 * absf(x))
	var y := 1.0 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * exp(-x * x)
	return y if x >= 0 else -y

func _drop() -> void:
	var est := Est.new()
	for i in 30:
		est.add(Vector3(randfn(0, 0.0006), 1 + randfn(0, 0.0006), 0), Quaternion.IDENTITY, i / 90.0)
	var v: Vector3 = est.estimate(Vector3(0, 0, -0.07), 5, 29 / 90.0)
	ok(v.length() < 0.35, "still hand drops the ball (%.2f m/s)" % v.length())

func _codec() -> void:
	var worst_p := 0.0; var worst_r := 0.0; var good := true
	for k in 500:
		var rx := func() -> Transform3D: return Transform3D(Basis(Quaternion(randfn(0, 1), randfn(0, 1), randfn(0, 1), randfn(0, 1)).normalized()), Vector3(randf_range(-2, 2), randf_range(0, 2.4), randf_range(-2, 2)))
		var c := PackedFloat32Array(); for i in 10: c.append(randf())
		var s := {flags = randi() & 255, feet = Vector3(randf_range(-600, 600), randf_range(-20, 60), randf_range(-600, 600)), vel = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)),
			yaw = randf_range(-PI, PI), head = rx.call(), hands = [rx.call(), rx.call()], curls = c, held = [randi_range(-1, 6), randi_range(-1, 6)], packed = [randf(), randf()],
			shield = randf(), shield_style = randi() & 3, shield_mount = randi() & 3, shield_tilt = randf_range(-60, 60), health = randf(), effects = randi() & 0x3FFF, pouch = randi_range(0, 12), serial = randi() & 255}
		var b := Codec.encode(s); var d := Codec.decode(b)
		worst_p = maxf(worst_p, s.feet.distance_to(d.feet))
		for pair in [[s.head, d.head], [s.hands[0], d.hands[0]], [s.hands[1], d.hands[1]]]:
			worst_p = maxf(worst_p, pair[0].origin.distance_to(pair[1].origin))
			worst_r = maxf(worst_r, rad_to_deg((pair[0].basis.get_rotation_quaternion() as Quaternion).angle_to(pair[1].basis.get_rotation_quaternion())))
		good = good and d.flags == s.flags and d.held == s.held and d.shield_style == s.shield_style and d.shield_mount == s.shield_mount and d.pouch == s.pouch and d.effects == s.effects and d.serial == s.serial
		good = good and absf(angle_difference(d.yaw, s.yaw)) < 0.001 and s.vel.distance_to(d.vel) < 0.1 and absf(d.health - s.health) < 0.005 and absf(d.shield_tilt - s.shield_tilt) < 0.51
		for i in 10: good = good and absf(c[i] - d.curls[i]) < 0.035
	ok(good and worst_p < 0.0011 and worst_r < 0.35, "pose packet %d bytes, worst pos %.2f mm, rot %.2f deg" % [Codec.SIZE, worst_p * 1000, worst_r])
	ok(Codec.decode(PackedByteArray([1, 2, 3])).is_empty(), "short packet rejected")
