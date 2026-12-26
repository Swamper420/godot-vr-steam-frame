class_name UiWatchMesh
extends RefCounted
## Outdoor watch built from lathe and sweep profiles: resin case, brushed steel bezel with engraved
## ticks, crown and pushers, ribbed rubber strap with buckle. One surface; vertex colour = albedo,
## UV2 = (roughness, metallic), UV.x/UV.y feed the grain in the shader. +Z faces the wearer, +Y is 12 o'clock.

const FACE_R := 0.0235          # visible display radius
const CASE_R := 0.0285
const ARM := 0.047              # radius of the sleeve the strap wraps around

const RESIN := Color(0.030, 0.036, 0.046)
const STEEL := Color(0.42, 0.43, 0.45)
const DARK := Color(0.012, 0.014, 0.018)
const RUBBER := Color(0.050, 0.075, 0.115)
const AMBER := Color(0.85, 0.36, 0.05)

var st: SurfaceTool


static func build() -> ArrayMesh:
	var b := UiWatchMesh.new()
	b.st = SurfaceTool.new()
	b.st.begin(Mesh.PRIMITIVE_TRIANGLES)
	b._case()
	b._strap()
	b.st.index()
	b.st.generate_tangents()
	return b.st.commit()


func _v(p: Vector3, n: Vector3, uv: Vector2, c: Color, rm: Vector2) -> void:
	st.set_color(c)
	st.set_uv(uv)
	st.set_uv2(rm)
	st.set_normal(n)
	st.add_vertex(p)


func _quad(p: Array, n: Array, uv: Array, c: Color, rm: Vector2) -> void:
	for i in [0, 1, 2, 0, 2, 3]:
		_v(p[i], n[i], uv[i], c, rm)


## Revolve profile points [r, z] around Z. Hard edges come from splitting the profile.
func _lathe(prof: Array, seg: int, c: Color, rm: Vector2, wob := 0.0, teeth := 0) -> void:
	for k in prof.size() - 1:
		var a: Vector2 = prof[k]
		var b: Vector2 = prof[k + 1]
		var d := b - a
		var nr := Vector2(-d.y, d.x).normalized() * -1.0 # outward for a profile running front to back
		for i in seg:
			var t0 := TAU * i / seg
			var t1 := TAU * (i + 1) / seg
			var s0 := 1.0 + (wob if teeth and i * teeth / seg % 2 else 0.0)
			var e0 := Vector3(cos(t0), sin(t0), 0)
			var e1 := Vector3(cos(t1), sin(t1), 0)
			var n0 := e0 * nr.x + Vector3(0, 0, nr.y)
			var n1 := e1 * nr.x + Vector3(0, 0, nr.y)
			_quad([e0 * a.x * s0 + Vector3(0, 0, a.y), e0 * b.x * s0 + Vector3(0, 0, b.y), e1 * b.x * s0 + Vector3(0, 0, b.y), e1 * a.x * s0 + Vector3(0, 0, a.y)],
				[n0, n0, n1, n1], [Vector2(t0, a.y * 90), Vector2(t0, b.y * 90), Vector2(t1, b.y * 90), Vector2(t1, a.y * 90)], c, rm)


## Box with bevelled look, centred at o with half extents h and basis b.
func _box(o: Vector3, h: Vector3, b: Basis, c: Color, rm: Vector2, bev := 0.0008) -> void:
	var ax := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	for i in 3:
		for s: float in [-1.0, 1.0]:
			var n: Vector3 = ax[i] * s
			var u: Vector3 = ax[(i + 1) % 3] * s
			var w: Vector3 = ax[(i + 2) % 3]
			var hn: float = h[i]
			var hu: float = h[(i + 1) % 3] - bev
			var hw: float = h[(i + 2) % 3] - bev
			var p := []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				p.append(o + b * (n * hn + u * q.x * hu + w * q.y * hw))
			var ns := []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				ns.append((b * (n + (u * q.x + w * q.y) * 0.22)).normalized())
			p.reverse()
			ns.reverse()
			_quad(p, ns, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)], c, rm)
	# close the bevel gaps with a slightly smaller block in every other axis pair
	if bev > 0.0 and h.x > bev * 2 and h.y > bev * 2 and h.z > bev * 2:
		for i in 3:
			var g := h - Vector3.ONE * bev * 0.55
			g[i] = h[i] - bev * 0.55
		_box(o, h - Vector3.ONE * bev * 0.55, b, c, rm, 0.0)


func _case() -> void:
	# case back to front: z 0 sits on the sleeve, glass at about 13 mm
	var z := 0.0125
	_lathe([Vector2(FACE_R + 0.0002, z - 0.0016), Vector2(FACE_R + 0.0012, z)], 72, DARK, Vector2(0.35, 0.0))                 # inner lip
	_lathe([Vector2(FACE_R + 0.0012, z), Vector2(FACE_R + 0.0016, z + 0.0006), Vector2(CASE_R - 0.0014, z + 0.0002)], 72, STEEL, Vector2(0.34, 1.0))  # bezel top
	_lathe([Vector2(CASE_R - 0.0014, z + 0.0002), Vector2(CASE_R - 0.0002, z - 0.0014), Vector2(CASE_R, z - 0.0036)], 72, STEEL.darkened(0.15), Vector2(0.42, 1.0), 0.016, 36)
	_lathe([Vector2(CASE_R + 0.0008, z - 0.0036), Vector2(CASE_R + 0.0013, z - 0.0052), Vector2(CASE_R + 0.0008, 0.002), Vector2(CASE_R - 0.004, -0.001)], 72, RESIN, Vector2(0.62, 0.0))
	_lathe([Vector2(CASE_R - 0.0002, z - 0.0034), Vector2(CASE_R + 0.0008, z - 0.0036)], 72, RESIN, Vector2(0.62, 0.0))
	# engraved ticks, amber at twelve
	for i in 60:
		var a := TAU * i / 60.0
		var big := i % 5 == 0
		var r := FACE_R + 0.0027
		var e := Vector3(sin(a), cos(a), 0)
		var b := Basis(Vector3(cos(a), -sin(a), 0), e, Vector3.BACK)
		_box(e * r + Vector3(0, 0, z + 0.00058), Vector3(0.00045 if big else 0.00018, 0.0009 if big else 0.0005, 0.00008), b, AMBER if i == 0 else DARK, Vector2(0.5, 0.0), 0.0)
	# four bezel screws
	for i in 4:
		var a := TAU * (i + 0.5) / 4.0
		var e := Vector3(sin(a), cos(a), 0) * (CASE_R + 0.0004)
		_box(e + Vector3(0, 0, z - 0.0038), Vector3(0.0016, 0.0016, 0.0009), Basis(Vector3.BACK, a), STEEL.darkened(0.3), Vector2(0.4, 1.0), 0.0003)
	# crown and pushers on both sides
	for d: Array in [[0.0, 0.0024, 0.0027], [0.42, 0.0016, 0.0021], [-0.42, 0.0016, 0.0021], [PI - 0.42, 0.0016, 0.0021], [PI + 0.42, 0.0016, 0.0021]]:
		var e := Vector3(cos(d[0]), sin(d[0]), 0)
		var b := Basis(e, Vector3(-e.y, e.x, 0), Vector3.BACK)
		_box(e * (CASE_R + 0.0022) + Vector3(0, 0, 0.0062), Vector3(0.0016, d[2], d[1]), b, STEEL, Vector2(0.36, 1.0), 0.0005)
		_box(e * (CASE_R + 0.0006) + Vector3(0, 0, 0.0062), Vector3(0.0014, d[2] + 0.0012, d[1] + 0.0010), b, RESIN, Vector2(0.62, 0.0), 0.0005)
	# lugs
	for sy: float in [-1.0, 1.0]:
		for sx: float in [-1.0, 1.0]:
			var b := Basis(Vector3.RIGHT, -sy * 0.42)
			_box(Vector3(sx * 0.0118, sy * (CASE_R + 0.0022), 0.0036), Vector3(0.0030, 0.0062, 0.0034), b, RESIN, Vector2(0.58, 0.0), 0.0009)
		_box(Vector3(0, sy * (CASE_R + 0.0054), 0.0026), Vector3(0.0092, 0.0014, 0.0014), Basis(), STEEL.darkened(0.4), Vector2(0.45, 1.0), 0.0004)


## Strap: a flat ribbed band swept around the sleeve from one lug to the other.
func _strap() -> void:
	var c := Vector3(0, 0, -ARM + 0.001)
	var n := 56
	var a0 := 0.62                 # radians from the top where the strap meets the lugs
	var ring := []
	for i in n + 1:
		var t := float(i) / n
		var a := lerpf(a0, TAU - a0, t)
		var rib := 0.00035 * (1.0 if int(t * n) % 4 < 2 else 0.0) * smoothstep(0.08, 0.16, minf(t, 1.0 - t))
		var r := ARM + 0.0012 + rib
		var hw := lerpf(0.0125, 0.0105, smoothstep(0.0, 0.25, minf(t, 1.0 - t)))
		ring.append([Vector3(0, sin(a), cos(a)), r, hw])
	var prof := [Vector2(-1.0, 0.0), Vector2(-0.96, 0.0024), Vector2(-0.80, 0.0033), Vector2(0.80, 0.0033), Vector2(0.96, 0.0024), Vector2(1.0, 0.0)]
	for i in n:
		var p: Array = ring[i]
		var q: Array = ring[i + 1]
		for k in prof.size() - 1:
			var u: Vector2 = prof[k]
			var w: Vector2 = prof[k + 1]
			var nn := Vector2(-(w.y - u.y), (w.x - u.x) * 0.011).normalized()
			var v0: Vector3 = c + p[0] * (p[1] + u.y) + Vector3(u.x * p[2], 0, 0)
			var v1: Vector3 = c + p[0] * (p[1] + w.y) + Vector3(w.x * p[2], 0, 0)
			var v2: Vector3 = c + q[0] * (q[1] + w.y) + Vector3(w.x * q[2], 0, 0)
			var v3: Vector3 = c + q[0] * (q[1] + u.y) + Vector3(u.x * q[2], 0, 0)
			var n0: Vector3 = (p[0] * nn.y + Vector3(nn.x, 0, 0)).normalized()
			var n1: Vector3 = (q[0] * nn.y + Vector3(nn.x, 0, 0)).normalized()
			_quad([v0, v3, v2, v1], [n0, n1, n1, n0], [Vector2(u.x, i), Vector2(u.x, i + 1), Vector2(w.x, i + 1), Vector2(w.x, i)], RUBBER, Vector2(0.78, 0.0))
	# buckle and keeper under the wrist
	for y: float in [-0.0085, 0.0085]:
		_box(c + Vector3(0, y, -ARM - 0.0052), Vector3(0.0135, 0.0012, 0.0011), Basis(), STEEL, Vector2(0.36, 1.0), 0.0004)
	for x: float in [-0.0125, 0.0125]:
		_box(c + Vector3(x, 0, -ARM - 0.0052), Vector3(0.0011, 0.0092, 0.0011), Basis(), STEEL, Vector2(0.36, 1.0), 0.0004)
	_box(c + Vector3(0, 0.0, -ARM - 0.0056), Vector3(0.0009, 0.0085, 0.0009), Basis(), STEEL, Vector2(0.36, 1.0), 0.0003)
	var kb := Basis(Vector3.RIGHT, 0.55)
	_box(c + kb * Vector3(0, 0, -ARM - 0.0034), Vector3(0.0128, 0.0032, 0.0024), kb, RUBBER.darkened(0.2), Vector2(0.75, 0.0), 0.0008)
