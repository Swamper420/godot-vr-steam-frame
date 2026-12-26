"""Hats, shields, debris chunks, melt piles. props.py <out_bin_dir>"""
import sys, numpy as np
from lib import *
from body import SNOW, LOOSE, BARK, COAL, CARROT, STONE, KNIT, FELT, PAINT, ZINC, CONE, ICE, LEAF
out = sys.argv[1]; M = {}
def smooth_normals(P, idx):
    n = np.zeros_like(P); f = np.cross(P[idx[:, 2]] - P[idx[:, 0]], P[idx[:, 1]] - P[idx[:, 0]])
    for k in range(3): np.add.at(n, idx[:, k], f)
    return norm(n)
def lathe(m, prof, seg, mat, group=0, col=(1, 1, 1), uvs=(4, 6), warp=None, crease=.5, closed_dbl=False, ao=1.):
    """prof [(r,y)...] outside going top -> bottom; sharp corners are split when the angle is large"""
    prof = np.asarray(prof, float); runs = [[0]]
    for k in range(1, len(prof) - 1):
        runs[-1].append(k); a = prof[k] - prof[k - 1]; b = prof[k + 1] - prof[k]
        if np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-9) < crease: runs.append([k])
    runs[-1].append(len(prof) - 1); a = np.linspace(0, 2 * np.pi, seg + 1); L = 0
    for r in runs:
        p = prof[r]; d = np.gradient(p, axis=0) if len(p) > 2 else np.repeat((p[1] - p[0])[None], 2, 0); nr, ny = -d[:, 1], d[:, 0]
        S = L + np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]); L = S[-1]
        P = np.stack([p[:, 0, None] * np.sin(a), np.repeat(p[:, 1, None], seg + 1, 1), -p[:, 0, None] * np.cos(a)], -1); N = np.stack([nr[:, None] * np.sin(a), np.repeat(ny[:, None], seg + 1, 1), -nr[:, None] * np.cos(a)], -1)
        if warp is not None: P = warp(P)
        T = np.stack([np.broadcast_to(np.cos(a), P.shape[:2]), 0 * P[..., 0], np.broadcast_to(np.sin(a), P.shape[:2])], -1); uv = np.stack(np.broadcast_arrays(a[None] / (2 * np.pi) * uvs[0], S[:, None] * uvs[1]), -1)
        # vertical tangent keeps the array normals upright (v axis)
        Tv = np.cross(N, T); m.add(P, N, Tv, uv, grid_idx(len(p), seg + 1), mat, group, col, ao)
def dent(seed, amp, f=9): return lambda P: P + P * [1, .3, 1] * (amp * perlin(P * f + seed, seed))[..., None]

# ---- hats: local space, y up, head radius .232 assumed, origin on the crown of the head
def tophat(l):
    m = Mesh(); s = [30, 16, 8][l]; w = dent(3, .30)
    lathe(m, [(0, .218), (.10, .216), (.124, .212), (.128, .203), (.119, .15), (.113, .09), (.114, .035), (.118, .012), (.15, .002), (.185, .006), (.205, .020), (.207, .015), (.186, -.004), (.15, -.010), (.116, -.004), (.112, -.05)], s, FELT, 0, (.07, .065, .075), (9, 12), w, .3)
    lathe(m, [(.1145, .066), (.1185, .064), (.1200, .020), (.1175, .016)], s, FELT, 1, (1, 1, 1), (9, 12), w, .3)
    if l == 0:   # frayed split in the crown + sprig of holly twig
        tube(m, np.array([[.115, .03, -.03], [.14, .09, -.035], [.15, .15, -.02], [.17, .19, -.03]]), [.0028, .0026, .002, .001], 4, BARK, 0, (1, 1.6))
        for k in range(3):
            c = np.array([.135 + .012 * k, .07 + .035 * k, -.035]); lump(m, c, .0075, k + 3, 0, STONE, 0, (1, 0, -.3), col=(2.2, .18, .12), cuts=0, sz=1, facet=0)
    return m
def bucket(l):
    m = Mesh(); s = [32, 16, 8][l]
    def w(P): d = dent(8, .16, 6)(P); d[..., 0] += .02 * smooth(.02, .16, P[..., 1]) * smooth(.5, 1, P[..., 0] / .15); return d
    lathe(m, [(0, .262), (.095, .262), (.104, .258), (.106, .250), (.1085, .247), (.1155, .185), (.1185, .183), (.1185, .172), (.1165, .170), (.131, .020), (.134, .018), (.1375, .008), (.134, -.002), (.128, .004), (.112, .16)], s, ZINC, 0, (1, 1, 1), (3, 5), w, .35)
    if l < 2:
        a = np.linspace(0, np.pi, 14 if l == 0 else 7); sw = .55
        tube(m, np.stack([np.cos(a) * .142, .012 - np.sin(a) * .135 * np.cos(sw) * .4 - .0 , -.02 - np.sin(a) * .150], 1), .0028, 5 if l == 0 else 3, ZINC, 0, (1, 5), (.7, .7, .7))
        for x in (-1, 1): lump(m, [x * .136, .014, 0], .012, 4, 1 if l == 0 else 0, ZINC, 0, (x, 0, 0), sz=.6, cuts=0, facet=0)
    return m
def bobble(l):
    m = Mesh(); s = [30, 16, 8][l]; w = dent(5, .22, 7)
    t = np.linspace(0, np.pi / 2, [9, 5, 3][l]); lathe(m, [(np.sin(x) * .218, -.105 + np.cos(x) * .235) for x in t], s, KNIT, 1, (1, 1, 1), (13, 10), w, .1)
    lathe(m, [(.212, -.075), (.232, -.072), (.241, -.088), (.243, -.12), (.238, -.150), (.226, -.158), (.21, -.150)], s, KNIT, 1, (1.35, 1.3, 1.25), (14, 10), w, .05)
    v, f = ico([3, 2, 1][l]); r = np.random.default_rng(4); q = v * (.047 * (1 + .22 * r.normal(size=len(v)).clip(-1.2, 1.8) * (l < 2)))[:, None] + [.012, .163, .01]
    m.add(q, v, np.cross(v, [.1, 1, .2]), v[:, :2] * 1.7, f, KNIT, 0, (1.15, 1.12, 1.05))
    return m
def cone(l):
    m = Mesh(); s = [28, 14, 8][l]; w = dent(6, .10, 5)
    lathe(m, [(.024, .455), (.032, .452), (.034, .44), (.062, .305)], s, CONE, 0, (1, 1, 1), (2, 2.5), w)
    lathe(m, [(.0632, .305), (.0850, .200)], s, FELT, 0, (1.45, 1.45, 1.42), (6, 9), w)
    lathe(m, [(.0845, .200), (.1230, .015), (.13, .006)], s, CONE, 0, (1, 1, 1), (2, 2.5), w)
    lathe(m, [(0, .40), (.024, .455)], s, CONE, 0, (.1, .1, .1), (2, 2), w)
    b = .178; c = .035; o = [(-b + c, -b), (b - c, -b), (b, -b + c), (b, b - c), (b - c, b), (-b + c, b), (-b, b - c), (-b, -b + c)]; o = np.array(o); n = len(o)
    for k in range(n):
        p, q = o[k], o[(k + 1) % n]; nn = norm(np.array([p[0] + q[0], 0, p[1] + q[1]])); P = [[p[0], .012, p[1]], [q[0], .012, q[1]], [p[0], -.012, p[1]], [q[0], -.012, q[1]]]
        m.add(P, [nn] * 4, [[0, 1, 0]] * 4, [[0, 0], [.2, 0], [0, .05], [.2, .05]], [0, 1, 2, 1, 3, 2], CONE, 0, (.55, .5, .5))
    for y, sg in ((.012, 1), (-.012, -1)):
        P = np.concatenate([[[0, y, 0]], np.stack([o[:, 0], np.full(n, y), o[:, 1]], 1)]); idx = [[0, 1 + (k + 1) % n, 1 + k] if sg < 0 else [0, 1 + k, 1 + (k + 1) % n] for k in range(n)]
        m.add(P, [[0, sg, 0]] * (n + 1), [[1, 0, 0]] * (n + 1), P[:, [0, 2]] * 2.5, idx, CONE, 0, (.75, .72, .7))
    return m
def crown(l):
    m = Mesh(); r = np.random.default_rng(9); s = [26, 14, 8][l]
    lathe(m, [(.192, .055), (.218, .062), (.236, .03), (.240, -.03), (.226, -.065), (.19, -.06)], s, ICE, 0, (1, 1, 1), (3, 3), dent(9, .35, 8), .1)
    for k in range([15, 11, 7][l]):
        n = [15, 11, 7][l]; a = k / n * 2 * np.pi; big = k % 3 == 0; h = (.30 if big else .16) * r.uniform(.8, 1.25); rd = (.034 if big else .022) * r.uniform(.8, 1.2); d = np.array([np.sin(a), 0, -np.cos(a)])
        t = np.linspace(0, 1, 4 if l == 0 else 3)[:, None]; tube(m, d * .213 + [0, .02, 0] + t * (np.array([0, h, 0]) + d * h * .22), rd * (1 - t[:, 0]) ** .7 + .0012, 5 if l < 2 else 3, ICE, 0, (1, 3), jitter=.12 if l == 0 else 0, rng=r)
    return m
for n, f in dict(tophat=tophat, bucket=bucket, bobble=bobble, cone=cone, crown=crown).items(): M["hat_" + n] = [f(k) for k in range(3)]

# ---- shields: local space, centred, facing -Z
def lid(l):
    m = Mesh(); s = [36, 20, 10][l]; q = Mesh(); R = .335
    lathe(q, [(0, .055), (.055, .054), (.062, .046), (.13, .043), (.14, .036), (.21, .031), (.22, .022), (.29, .014), (.30, .004), (R, -.004), (R + .006, -.014), (R + .001, -.034), (R - .004, -.034), (R - .003, -.016), (.30, -.004), (.22, .012), (.14, .026), (0, .043)], s, ZINC, 0, (1, 1, 1), (4, 4), dent(12, .05, 5), .2)
    a = np.linspace(0, np.pi, 9 if l == 0 else 5); tube(q, np.stack([np.cos(a) * .062, .045 + np.sin(a) * .038, 0 * a], 1), .0065, 6 if l == 0 else 3, ZINC, 0, (1, 4), (.8, .8, .8))
    return m.merge(q, (np.array([[1., 0, 0], [0, 0, 1], [0, -1, 0]]), np.zeros(3)))      # +y -> -z
def door(l):
    m = Mesh(); nx, ny = [(18, 22), (10, 12), (5, 7)][l]
    X = np.linspace(0, 1, nx); Y = np.linspace(0, 1, ny); col = (.95, .28, .22)
    def pt(x, y):                       # door skin, .98 wide x .72 tall lower panel; tumblehome + swage line
        px = (x - .5) * .98 + .02 * np.sin(y * 3); py = (y - .5) * .70 - .16; z = -.055 * np.sin(np.pi * (.15 + .75 * y)) + .010 * np.tanh((y - .72) * 30) * .8 + .05 * (y > 1) + .010 * perlin(np.array([[x * 5, y * 4, 2.]]), 3)[0]
        return np.array([px, py, z])
    P = np.array([[pt(x, 1 - y) for x in X] for y in Y]); idx = grid_idx(ny, nx); fl = P.reshape(-1, 3); n = smooth_normals(fl, idx)
    if n[:, 2].mean() > 0: idx = idx[:, ::-1]; n = -n
    uv = np.stack([fl[:, 0], -fl[:, 1]], 1) * 1.0; m.add(fl, n, np.repeat([[0., 1, 0]], len(fl), 0), uv, idx, PAINT, 0, col)
    m.add(fl + [0, 0, .045], -n, np.repeat([[0., 1, 0]], len(fl), 0), uv * 2, idx[:, ::-1], FELT, 0, (.10, .10, .11), .6)
    e = [(0, i) for i in range(nx)] + [(j, nx - 1) for j in range(1, ny)] + [(ny - 1, i) for i in range(nx - 2, -1, -1)] + [(j, 0) for j in range(ny - 2, 0, -1)]
    tube(m, np.array([P[j, i] + [0, 0, .022] for j, i in e + [e[0]]]), .024, 6 if l == 0 else 4, PAINT, 0, (.2, 1), col)
    fr = np.array([[-.47, .19, .0], [-.40, .40, .03], [-.18, .57, .055], [.20, .585, .055], [.42, .56, .045], [.47, .19, .0]])      # window frame
    fr = np.stack([np.interp(np.linspace(0, 5, [24, 12, 6][l]), range(6), fr[:, k]) for k in range(3)], 1); tube(m, fr, .021, 6 if l == 0 else 3, PAINT, 0, (.2, 1), col)
    # crazed glass shard still in the frame
    m.add([[.44, .2, .02], [.42, .53, .05], [.12, .2, .02]], [[0, 0, -1]] * 3, [[0, 1, 0]] * 3, [[0, 0], [0, .6], [.6, 0]], [0, 1, 2, 0, 2, 1], ICE, 0, (.35, .45, .42))
    if l < 2:
        tube(m, np.array([[.40, .075, -.05], [.38, .08, -.085], [.27, .08, -.088], [.25, .075, -.05]]), .012, 6 if l == 0 else 3, ZINC, 0, (1, 3), (.6, .6, .6))
        tube(m, np.stack([np.linspace(-.47, .47, 6), np.full(6, -.19), np.full(6, -.062)], 1), .013, 5 if l == 0 else 3, FELT, 0, (.3, 4), (.06, .06, .06))
    return m
M["shield_lid"] = [lid(k) for k in range(3)]; M["shield_door"] = [door(k) for k in range(3)]

# ---- debris
def chunk(seed, sub, npl, lo, hi):
    m = Mesh(); r = np.random.default_rng(seed); v, f = ico(sub); d = np.ones(len(v)); cut = np.zeros(len(v))
    for _ in range(npl):
        n = norm(r.normal(size=3)); h = r.uniform(lo, hi); x = v @ n; e = np.where(x > h, h / np.maximum(x, 1e-3), 1.); cut = np.maximum(cut, e < .97); d = np.minimum(d, e)
    d *= 1 + .16 * perlin(v * 2.1 + seed, seed) + (.10 * perlin(v * 6 + seed, seed + 1)) * (.4 + cut); P = v * d[:, None]; P -= P.mean(0); n = smooth_normals(P, f)
    if (n * P).sum(1).mean() < 0: n = -n
    m.add(P, n, np.cross(n, norm(r.normal(size=3))), P[:, :2], f, LOOSE, 0, lerp(np.array([.95, .96, .97]), np.array([1.04, 1.04, 1.04]), cut[:, None]), .92)
    return m
M["chunk_a"] = [chunk(21, 3, 3, .10, .55), chunk(21, 2, 3, .10, .55)]; M["chunk_b"] = [chunk(5, 2, 5, .30, .75), chunk(5, 1, 5, .30, .75)]
def small(f, *a, **k): m = Mesh(); f(m, *a, **k); return m
M["coal"] = [small(lump, [0, 0, 0], 1.0, 3, 1, COAL, 0, cuts=9)]
def carrot():
    m = Mesh(); t = np.linspace(0, 1, 9)
    tube(m, np.stack([.012 * np.sin(t * 2.4), -.02 * t * t, .11 - .23 * t], 1), .025 * ((1 - t) ** .62 * .93 + .07) * (1 + .05 * np.sin(t * 41)), 9, CARROT, 0, (1, 4.3))
    v, f = ico(1); m.add(v * [.024, .024, .008] + [0, 0, .11], v, np.cross(v, [.1, 1, .2]), v[:, :2], f, CARROT, 0, (.55, .5, .3)); return m
M["carrot"] = [carrot()]
def stick():
    m = Mesh(); r = np.random.default_rng(31)
    def b(p, d, l, a, n=5):
        t = np.linspace(0, 1, n)[:, None]; q = p + d * l * t + np.cumsum(r.normal(size=(n, 3)) * .012 * l * 2, 0) * t; tube(m, q, lerp(a, a * .4, t[:, 0]), 5, BARK, 0, (1, 1.6), jitter=.08, rng=r); return q, norm(q[-1] - q[-2])
    q, d = b(np.array([-.3, 0, 0.]), np.array([1., 0, 0]), .5, .017, 7)
    for k in range(3): b(q[-1], norm(d + [0, (k - 1) * .75, r.normal() * .3]), .16, .009, 4)
    b(q[3], norm(d + [0, .6, .5]), .14, .006, 4); return m
M["stick"] = [stick()]
def shard():
    m = Mesh(); r = np.random.default_rng(77); a = np.sort(r.random(6)) * 2 * np.pi; o = np.stack([np.cos(a), np.sin(a)], 1) * r.uniform(.7, 1.1, 6)[:, None]; P = []
    for z in (.10, -.10): P += [[x * (1 - .1 * (z < 0)), y, z] for x, y in o] + [[0, 0, z * 1.35]]
    P = np.array(P); idx = [[6, k, (k + 1) % 6] for k in range(6)] + [[13, 7 + (k + 1) % 6, 7 + k] for k in range(6)]
    for k in range(6): j = (k + 1) % 6; idx += [[k, 7 + k, j], [j, 7 + k, 7 + j]]
    idx = np.array(idx)[:, ::-1]; Q, n = face_normals_flat(P, idx)
    if (n * Q).sum(1).mean() < 0: idx = idx[:, ::-1]; Q, n = face_normals_flat(P, idx)
    m.add(Q, n, np.cross(n, [.3, .8, .5]), Q[:, :2] * .5 + Q[:, 2:] * .3, np.arange(len(Q)), ICE, 0); return m
M["shard"] = [shard()]
def pile(seed, rings, seg):
    m = Mesh(); a = np.linspace(0, 2 * np.pi, seg + 1); rr = np.linspace(0, 1, rings) ** .9; X = rr[:, None] * np.sin(a); Z = -rr[:, None] * np.cos(a); q = np.stack([X, 0 * X, Z], -1)
    ed = 1 + .24 * perlin(np.stack([np.sin(a), 0 * a + seed, np.cos(a)], -1) * 1.4, seed); X = X * ed; Z = Z * ed; q = np.stack([X, 0 * X, Z], -1)
    h = .34 * smooth(1, .05, rr)[:, None] ** 1.3 * (1 + .9 * perlin(q * 2.2 + seed, seed)) + smooth(1, .75, rr)[:, None] * (.10 * np.abs(perlin(q * 5 + seed, seed + 1)) + .045 * np.abs(perlin(q * 11 + seed, seed + 2)))
    r = np.random.default_rng(seed)
    for _ in range(26):                      # rounded clods half sunk in the heap
        c = r.normal(size=2) * .38; R = r.uniform(.05, .15); d = np.hypot(X - c[0], Z - c[1]) / R; h = np.maximum(h, h * .8 + R * .8 * np.sqrt(np.clip(1 - d * d, 0, 1)) * (np.hypot(*c) < .85))
    h = h * smooth(1, .85, rr)[:, None] - .05 * (rr[:, None] > .999); h[:, -1] = h[:, 0]; h[0] = h[0].mean(); P = np.stack([X, h, Z], -1).reshape(-1, 3); idx = grid_idx(rings, seg + 1); n = smooth_normals(P, idx)
    if n[:, 1].mean() < 0: n = -n; idx = idx[:, ::-1]
    n = n.reshape(rings, seg + 1, 3); n[:, 0] = n[:, -1] = norm(n[:, 0] + n[:, -1]); n[0] = [0, 1, 0]
    ao = np.clip(.72 + h * 1.2, .5, 1).ravel(); m.add(P, n, np.cross(n.reshape(-1, 3), [0, .1, 1]), P[:, [0, 2]], idx, LOOSE, 0, (1, 1, 1), 1); m.v[-1][:, 13] = ao; return m
M["pile"] = [pile(3, 15, 30), pile(3, 7, 14)]
def wave(seg):
    """breaking ridge of snow; profile stored in COLOR (x2 on import halves it again), see snow_prop.gdshader"""
    m = Mesh(); a = np.linspace(0, 2 * np.pi, seg + 1); pr = np.array([(-1.5, 0), (-.9, .30), (-.40, .72), (-.05, .98), (.22, 1.0), (.36, .84), (.30, .58), (.34, .25), (.62, 0)]); k = len(pr); d = np.gradient(pr, axis=0); nr = norm(np.stack([-d[:, 1], d[:, 0]], 1))
    P = np.stack([np.sin(a), 0 * a, -np.cos(a)], 1); n1 = perlin(P * 6 + 3, 5); n2 = perlin(P * 15 + 3, 6); V = []; N = []; T = []; C = []; U = []
    for i in range(seg + 1):
        for j in range(k):
            w = 1 + .9 * n1[i] + .5 * n2[i]; x = pr[j, 0] + .25 * n2[i % seg] * pr[j, 1]; y = pr[j, 1] * (1 + .5 * n1[i % seg] + .35 * n2[i % seg])
            V.append(P[i]); N.append(P[i] * nr[j, 0] + np.array([0, nr[j, 1], 0])); T.append([np.cos(a[i]), 0, np.sin(a[i])]); C.append(((x + 2) / 4 * 2, (y + 2) / 4 * 2, 1.0)); U.append((a[i], j / k))
    idx = grid_idx(seg + 1, k); m.v = []; Q = np.array(V) * (5 + (np.array(C)[:, :1] * 2 - 2)) + np.stack([0 * a.repeat(k), np.array(C)[:, 1] * 2 - 2, 0 * a.repeat(k)], 1)
    m.add(Q, N, T, U, idx, LOOSE, 30, np.array(C), .95); m.v[0][:, 0:3] = np.array(V); return m
M["wave"] = [wave(72)]
write_meshes(f"{out}/props.bin", M)
for k, v in M.items(): print(k, [x.tris() for x in v])
