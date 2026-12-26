class_name BallsBallistics
extends RefCounted
## The one integrator every machine, the AI solver and the aim arc share.
## A path is a chain of fixed windows of H seconds. Each window is one explicit midpoint step of
## gravity + quadratic drag relative to wind + Magnus lift; inside a window the position is the
## cubic Hermite curve through the end states. Wind is sampled once per window at its start.

const H := 0.0625          # exactly representable, so window times are identical on every peer
const G := Vector3(0, -Defs.GRAVITY, 0)
const MAGNUS := 0.0022     # a = MAGNUS * spin x v
const MAX_SPIN := 60.0

## Callable(pos: Vector3, t: float) -> Vector3, or invalid for still air.
var wind: Callable


static func drag_of(type: int) -> float:
	return Defs.AIR_DRAG * float(Defs.BALL_DEFS[type].drag)


static func hermite(p0: Vector3, v0: Vector3, p1: Vector3, v1: Vector3, s: float) -> Vector3:
	var u := s / H
	var u2 := u * u
	var u3 := u2 * u
	return p0 * (2.0 * u3 - 3.0 * u2 + 1.0) + v0 * ((u3 - 2.0 * u2 + u) * H) \
		+ p1 * (3.0 * u2 - 2.0 * u3) + v1 * ((u3 - u2) * H)


func predict(pos: Vector3, vel: Vector3, type: int, steps: int, dt: float, t0: float, spin := Vector3.ZERO) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(maxi(steps, 0))
	var k := drag_of(type)
	var p0 := pos
	var v0 := vel
	var tw := 0.0
	var p1 := p0
	var v1 := v0
	var fresh := true
	for i in steps:
		var t := i * dt
		while fresh or t > tw + H:
			if not fresh:
				p0 = p1
				v0 = v1
				tw += H
			fresh = false
			var w: Vector3 = wind.call(p0, t0 + tw) if wind.is_valid() else Vector3.ZERO
			var r := v0 - w
			var vm := v0 + (G - r * (k * r.length()) + spin.cross(v0) * MAGNUS) * (H * 0.5)
			r = vm - w
			p1 = p0 + vm * H
			v1 = v0 + (G - r * (k * r.length()) + spin.cross(vm) * MAGNUS) * H
		out[i] = hermite(p0, v0, p1, v1, t - tw)
	return out


# --- solver -----------------------------------------------------------------------------------
# Aim is (pitch, yaw offset). A shot is flown until it has covered the horizontal distance; the
# height and sideways errors there drive a secant step on pitch and a direct correction on yaw.

var _dir: Vector3          # horizontal unit vector to the target
var _side: Vector3
var _dist: float
var _from: Vector3
var _speed: float
var _k: float
var _t0: float
var _w := PackedVector3Array()  # wind per window along the previous iteration
var _err_y: float
var _err_side: float
var _flight: float


## Flies one shot. Returns false when it never covers the distance.
func _fly(pitch: float, yaw: float, dy: float, sample: bool) -> bool:
	var cp := cos(pitch)
	var v := (_dir * cos(yaw) + _side * sin(yaw)) * (cp * _speed)
	v.y = sin(pitch) * _speed
	var p := Vector3.ZERO
	var k := _k
	var has_wind := wind.is_valid()
	if sample:
		_w.clear()
	var nw := _w.size()
	var w := Vector3.ZERO
	var hh := H * 0.5
	for n in 96:
		if has_wind:
			if sample:
				w = wind.call(_from + p, _t0 + n * H)
				_w.append(w)
			elif nw > 0:
				w = _w[mini(n, nw - 1)]
		var r := v - w
		var vm := v + (G - r * (k * r.length())) * hh
		r = vm - w
		var p1 := p + vm * H
		var v1 := v + (G - r * (k * r.length())) * H
		var x1 := p1.dot(_dir)
		if x1 >= _dist:
			# refine inside the window
			var lo := (_dist - p.dot(_dir)) / maxf(x1 - p.dot(_dir), 1e-6) * H
			var q := hermite(p, v, p1, v1, lo)
			lo += (_dist - q.dot(_dir)) / maxf(vm.dot(_dir), 1e-3)
			q = hermite(p, v, p1, v1, lo)
			_err_y = q.y - dy
			_err_side = q.dot(_side)
			_flight = n * H + lo
			return true
		if v1.dot(_dir) < 0.15 or (p1.y < dy - 60.0 and v1.y < 0.0):
			break
		p = p1
		v = v1
	_err_y = -1000.0
	return false


func solve(from: Vector3, to: Vector3, speed: float, type: int, high: bool, t0: float) -> Vector3:
	var d := to - from
	var flat := Vector3(d.x, 0, d.z)
	_dist = flat.length()
	_from = from
	_speed = speed
	_k = drag_of(type)
	_t0 = t0
	if speed < 0.1:
		return Vector3.ZERO
	if _dist < 0.05:        # straight up or down
		return Vector3(0, signf(d.y) * speed, 0) if absf(d.y) < speed * speed / (2.0 * Defs.GRAVITY) or d.y < 0.0 else Vector3.ZERO
	_dir = flat / _dist
	_side = Vector3(-_dir.z, 0, _dir.x)
	# vacuum solution with the speed lost to drag folded in
	var se := speed * (1.0 - 0.35 * minf(_k * _dist, 1.2))
	var s2 := se * se
	var disc := s2 * s2 - Defs.GRAVITY * (Defs.GRAVITY * _dist * _dist + 2.0 * d.y * s2)
	var los := atan2(d.y, _dist)
	if high and disc >= 0.0:
		var lob := _solve_lob(d, s2, disc)
		if lob != Vector3.ZERO:
			return lob
	var pitch: float
	if disc >= 0.0:
		pitch = atan2(s2 + (sqrt(disc) if high else -sqrt(disc)), Defs.GRAVITY * _dist)
	else:
		var full := speed * speed      # hopeless even without air
		if full * full - Defs.GRAVITY * (Defs.GRAVITY * _dist * _dist + 2.0 * d.y * full) < 0.0 and not wind.is_valid():
			return Vector3.ZERO
		pitch = (los + PI * 0.5) * 0.5
	var yaw := 0.0
	var prev_pitch := 0.0
	var prev_err := 0.0
	var have_prev := false
	for i in 9:
		if not _fly(pitch, yaw, d.y, i < 3):
			break
		if absf(_err_y) < 0.03 and absf(_err_side) < 0.03:
			return _vel(pitch, yaw)
		yaw -= _err_side / _dist
		var slope: float
		if have_prev and absf(pitch - prev_pitch) > 1e-5:
			slope = (_err_y - prev_err) / (pitch - prev_pitch)
		else:             # vacuum derivative of height at fixed distance
			var c := cos(pitch)
			slope = _dist / (c * c) * (1.0 - Defs.GRAVITY * _dist * tan(pitch) / s2)
		if (slope <= 0.02 * _dist and not high) or (slope >= -0.02 * _dist and high):
			break         # around the longest-range angle: secant is unreliable there
		prev_pitch = pitch
		prev_err = _err_y
		have_prev = true
		pitch = clampf(pitch - clampf(_err_y / slope, -0.3, 0.3), -1.5, 1.5)
	return _bracket(los, yaw, d.y, high)


## Steep shots: steer the horizontal velocity by where the ball comes down. Copes with wind that
## carries a lob further than the target is away, where "height at distance" has no meaning.
func _solve_lob(d: Vector3, s2: float, disc: float) -> Vector3:
	var a0 := atan2(s2 + sqrt(disc), Defs.GRAVITY * _dist)
	var h := Vector2(_dir.x, _dir.z) * (cos(a0) * _speed)
	var want := Vector2(d.x, d.z)
	var sp2 := _speed * _speed
	var hh := H * 0.5
	var has_wind := wind.is_valid()
	for iter in 14:
		var u2 := h.length_squared()
		if u2 > sp2 * 0.42:
			return Vector3.ZERO
		var v := Vector3(h.x, sqrt(sp2 - u2), h.y)
		var vy0 := v.y
		var p := Vector3.ZERO
		var land := Vector2.INF
		var tof := 0.0
		if iter < 4:
			_w.clear()
		for n in 160:
			var w := Vector3.ZERO
			if has_wind:
				if n >= _w.size():
					_w.append(wind.call(_from + p, _t0 + n * H))
				w = _w[n]
			var r := v - w
			var vm := v + (G - r * (_k * r.length())) * hh
			r = vm - w
			var p1 := p + vm * H
			var v1 := v + (G - r * (_k * r.length())) * H
			if v1.y < 0.0 and p1.y <= d.y:
				if p.y < d.y and v.y > 0.0:
					return Vector3.ZERO           # topped out below the target
				var s := clampf((p.y - d.y) / maxf(p.y - p1.y, 1e-6), 0.0, 1.0) * H
				var q := hermite(p, v, p1, v1, s)
				s += (d.y - q.y) / minf(vm.y, -0.1)
				q = hermite(p, v, p1, v1, s)
				land = Vector2(q.x, q.z)
				tof = n * H + s
				break
			p = p1
			v = v1
		if land == Vector2.INF:
			return Vector3.ZERO
		var err := land - want
		if err.length_squared() < 0.0009:
			_flight = tof
			return Vector3(h.x, vy0, h.y)
		# d(landing)/d(h): tof across, less along because a flatter shot also hangs shorter
		var eff := (1.0 - exp(-_k * _speed * 0.7 * tof)) / (_k * _speed * 0.7)
		var along := h.normalized()
		var ea := err.dot(along)
		var gain := maxf(1.0 - u2 / (vy0 * vy0), 0.3)
		h -= (along * (ea / gain) + (err - along * ea)) / eff
	return Vector3.ZERO


## Near maximum range: find the best pitch, then bisect on the wanted side of it.
func _bracket(los: float, yaw: float, dy: float, high: bool) -> Vector3:
	var best := -1e9
	var bp := 0.0
	var lo_lim := maxf(los - 0.35, -1.5)
	for i in 9:
		var a := lerpf(lo_lim, 1.45, i / 8.0)
		_fly(a, yaw, dy, i == 4)
		if _err_y > best:
			best = _err_y
			bp = a
	var step := (1.45 - lo_lim) / 16.0
	for i in 5:                     # sharpen the maximum
		for a: float in [bp - step, bp + step]:
			_fly(a, yaw, dy, false)
			if _err_y > best:
				best = _err_y
				bp = a
		step *= 0.5
	if best < 0.0:
		return Vector3.ZERO
	var good := bp                  # overshoots
	var bad := 1.5 if high else lo_lim - 0.2
	for i in 14:
		var m := (good + bad) * 0.5
		if _fly(m, yaw, dy, i % 5 == 0):
			yaw -= _err_side / _dist
		if _err_y >= 0.0:
			good = m
			if _err_y < 0.03 and absf(_err_side) < 0.03:
				break
		else:
			bad = m
	return _vel(good, yaw)


func _vel(pitch: float, yaw: float) -> Vector3:
	var v := (_dir * cos(yaw) + _side * sin(yaw)) * (cos(pitch) * _speed)
	v.y = sin(pitch) * _speed
	return v
