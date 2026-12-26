"""Shared helpers for the offline snowman generator (numpy + PIL only)."""
import numpy as np, json, struct
F = np.float32

# ---------------------------------------------------------------- noise
def _grad(seed):
    r = np.random.default_rng(seed)
    p = r.permutation(256).astype(np.int32)
    g = r.normal(size=(256, 3)).astype(F); g /= np.linalg.norm(g, axis=1, keepdims=True)
    return np.concatenate([p, p]), g

def perlin(P, seed=0):
    """P (...,3) -> (...) about -0.7..0.7"""
    p, g = _grad(seed)
    sh = P.shape[:-1]; P = P.reshape(-1, 3).astype(F)
    i = np.floor(P).astype(np.int32); f = P - i; i &= 255
    w = f * f * f * (f * (f * 6 - 15) + 10)
    out = np.zeros(len(P), F)
    for cx in (0, 1):
        a = p[(i[:, 0] + cx) & 255]; wx = w[:, 0] if cx else 1 - w[:, 0]
        for cy in (0, 1):
            b = p[(a + i[:, 1] + cy) & 255]; wy = wx * (w[:, 1] if cy else 1 - w[:, 1])
            for cz in (0, 1):
                gi = g[p[(b + i[:, 2] + cz) & 255]]
                d = gi[:, 0] * (f[:, 0] - cx) + gi[:, 1] * (f[:, 1] - cy) + gi[:, 2] * (f[:, 2] - cz)
                out += wy * (w[:, 2] if cz else 1 - w[:, 2]) * d
    return out.reshape(sh)

def fbm(P, freq, octaves, seed=0, gain=0.5, lac=2.03):
    o = 0; a = 1.0
    for k in range(octaves):
        o = o + a * perlin(P * freq + 17.3 * k, seed + k); a *= gain; freq *= lac
    return o

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def lerp(a, b, t): return a + (b - a) * t
def norm(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)

def blur(h, su, sv):
    """Gaussian, periodic in axis 1 (u), mirrored in axis 0 (v); sigmas in pixels."""
    H, W = h.shape
    e = np.concatenate([h, h[::-1]], 0)
    fu = np.fft.rfftfreq(W); fv = np.fft.fftfreq(2 * H)
    G = np.exp(-2 * np.pi ** 2 * ((fu[None] * su) ** 2 + (fv[:, None] * sv) ** 2))
    return np.fft.irfft2(np.fft.rfft2(e) * G, s=e.shape)[:H].astype(F)

def sample_tile(img, u, v):
    """bilinear, tiling; u,v in tiles"""
    H, W = img.shape[:2]; x = (u % 1) * W; y = (v % 1) * H
    x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int); fx = x - x0; fy = y - y0
    x0 %= W; y0 %= H; x1 = (x0 + 1) % W; y1 = (y0 + 1) % H
    return ((img[y0, x0] * (1 - fx) + img[y0, x1] * fx) * (1 - fy) + (img[y1, x0] * (1 - fx) + img[y1, x1] * fx) * fy)

def triplanar(img, P, N, scale):
    w = np.abs(N) ** 4; w /= w.sum(-1, keepdims=True); q = P / scale
    return (sample_tile(img, q[..., 2], -q[..., 1]) * w[..., 0] + sample_tile(img, q[..., 0], q[..., 2]) * w[..., 1]
            + sample_tile(img, q[..., 0], -q[..., 1]) * w[..., 2])

# ---------------------------------------------------------------- meshes
# Vertex layout: pos3 nrm3 tan4 col4 uv2 uv2_2 custom4  (22 floats)
#   col.rgb = albedo multiplier, col.a = baked AO
#   uv2 = (material id, part group)       custom0 = (w_torso, w_head, arm side, extra)
class Mesh:
    def __init__(s): s.v = []; s.i = []; s.n = 0
    def add(s, pos, nrm, tan, uv, idx, mat, group, col=(1, 1, 1), ao=1.0, cust=(0, 0, 0, 0)):
        pos = np.asarray(pos, F).reshape(-1, 3); n = len(pos); a = np.zeros((n, 22), F)
        a[:, 0:3] = pos; a[:, 3:6] = norm(np.asarray(nrm, F).reshape(-1, 3))
        t = np.asarray(tan, F).reshape(-1, 3); a[:, 6:9] = norm(t); a[:, 9] = 1
        a[:, 10:13] = col; a[:, 13] = ao; a[:, 14:16] = np.asarray(uv, F).reshape(-1, 2)
        a[:, 16] = mat; a[:, 17] = group; a[:, 18:22] = cust
        f = np.asarray(idx, np.int32).reshape(-1, 3); g = np.cross(pos[f[:, 1]] - pos[f[:, 0]], pos[f[:, 2]] - pos[f[:, 0]]); d = (g * a[f, 3:6].sum(1)).sum(1)
        if abs(d.sum()) > .2 * np.abs(d).sum() and d.sum() > 0: f = f[:, ::-1]      # Godot: front faces wind clockwise
        s.v.append(a); s.i.append(f.ravel() + s.n); s.n += n
        return s
    def merge(s, o, xf=None, **ov):
        off = 0
        for a, i in zip(o.v, o.i):
            n = len(a); a = a.copy()
            if xf is not None:
                M, t = xf; a[:, 0:3] = a[:, 0:3] @ M.T + t; a[:, 3:6] = norm(a[:, 3:6] @ np.linalg.inv(M)); a[:, 6:9] = norm(a[:, 6:9] @ M.T)
            if 'group' in ov: a[:, 17] = ov['group']
            if 'cust' in ov: a[:, 18:22] = ov['cust']
            if 'col' in ov: a[:, 10:13] *= np.asarray(ov['col'], F)
            s.v.append(a); s.i.append(i - off + s.n); s.n += n; off += n
        return s
    def arrays(s): return np.concatenate(s.v), np.concatenate(s.i)
    def tris(s): return sum(len(i) for i in s.i) // 3

def grid_idx(rows, cols, flip=False):
    """rows x cols vertices"""
    r = np.arange(rows - 1)[:, None]; c = np.arange(cols - 1)[None]
    a = (r * cols + c).ravel(); b = a + 1; d = a + cols; e = d + 1
    t = np.stack([a, b, d, b, e, d], 1) if not flip else np.stack([a, d, b, b, d, e], 1)
    return t

def frames(path):
    """parallel transport frames"""
    T = norm(np.gradient(path, axis=0)); U = np.zeros_like(path)
    a = np.array([0, 1, 0.0]) if abs(T[0, 1]) < 0.9 else np.array([1.0, 0, 0])
    U[0] = norm(np.cross(T[0], a))
    for k in range(1, len(path)):
        u = U[k - 1] - T[k] * np.dot(U[k - 1], T[k]); U[k] = norm(u)
    return T, U, np.cross(T, U)

def tube(m, path, rad, sides, mat, group, uvs=(1, 1), col=(1, 1, 1), ao=1.0, cust=(0, 0, 0, 0), jitter=0, rng=None, cap=True):
    path = np.asarray(path, F); rad = np.broadcast_to(np.asarray(rad, F), (len(path),)).copy()
    T, U, V = frames(path); a = np.linspace(0, 2 * np.pi, sides + 1)
    ring = np.cos(a)[None, :, None] * U[:, None] + np.sin(a)[None, :, None] * V[:, None]
    rr = rad[:, None]
    if jitter and rng is not None:
        j = 1 + jitter * rng.normal(size=(len(path), sides)); j = np.concatenate([j, j[:, :1]], 1); rr = rr * j
    P = path[:, None] + ring * rr[..., None]
    L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    uv = np.stack(np.broadcast_arrays(np.linspace(0, uvs[0], sides + 1)[None], (L * uvs[1])[:, None]), -1)
    tan = np.broadcast_to(T[:, None], P.shape)
    c = np.asarray(cust, F)
    if c.ndim == 2: c = np.repeat(c, sides + 1, 0)
    cc = np.asarray(col, F)
    if cc.ndim == 2: cc = np.repeat(cc, sides + 1, 0)
    aa = np.repeat(np.broadcast_to(ao, (len(path),)), sides + 1)
    m.add(P, ring, tan, uv, grid_idx(len(path), sides + 1), mat, group, cc, aa, c)
    if cap:  # end cap fan
        k = len(path) - 1; pc = np.concatenate([P[k, :-1], path[k:k + 1] + T[k:k + 1] * rad[k] * 0.4])
        n = np.concatenate([ring[k, :-1] * 0.3 + T[k], T[k:k + 1]])
        idx = [[(j + 1) % sides, sides, j] for j in range(sides)]
        cu = c[-1] if c.ndim == 2 else c; cl = cc[-1] if cc.ndim == 2 else cc
        m.add(pc, n, np.broadcast_to(U[k], pc.shape), np.full((sides + 1, 2), 0.5), idx, mat, group, cl, aa[-1], cu)

def ico(sub):
    t = (1 + 5 ** .5) / 2
    v = norm(np.array([[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]]))
    f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
    v = [x for x in v]
    for _ in range(sub):
        c = {}; g = []
        def mid(a, b):
            k = (min(a, b), max(a, b))
            if k not in c: v.append(norm(v[a] + v[b])); c[k] = len(v) - 1
            return c[k]
        for a, b, d in f:
            x, y, z = mid(a, b), mid(b, d), mid(d, a); g += [[a, x, z], [b, y, x], [d, z, y], [x, y, z]]
        f = g
    return np.array(v), np.array(f)[:, ::-1]   # Godot front faces are clockwise

def face_normals_flat(P, idx):
    """unshared vertices for facetted lumps"""
    Q = P[idx.ravel()]; n = np.cross(Q[2::3] - Q[0::3], Q[1::3] - Q[0::3]); return Q, np.repeat(norm(n), 3, 0)

def lump(m, center, radius, seed, sub, mat, group, normal=(0, 0, 1), sx=1.0, sy=1.0, sz=0.8, facet=0.6, cust=(0, 0, 0, 0), col=(1, 1, 1), rough=0.35, cuts=7, ao=1.0):
    """coal / pebble: ball planed by random cuts, blended flat+smooth normals"""
    r = np.random.default_rng(seed); v, f = ico(sub); d = np.ones(len(v))
    for _ in range(cuts):
        n = norm(r.normal(size=3)); h = r.uniform(0.62, 0.95); x = v @ n; d = np.minimum(d, np.where(x > h, h / np.maximum(x, 1e-3), 1.0))
    d = d + rough * 0.25 * perlin(v * 2.3 + seed, seed % 97)
    P = v * d[:, None] * np.array([sx, sy, sz])
    n = norm(np.asarray(normal, float)); a = np.array([0, 1, 0]) if abs(n[1]) < .9 else np.array([1, 0, 0.]); x = norm(np.cross(a, n)); y = np.cross(n, x)
    R = np.stack([x, y, n], 1); ang = r.uniform(-.5, .5); c, s = np.cos(ang), np.sin(ang); R = R @ np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])
    P = P @ R.T * radius
    Q, fn = face_normals_flat(P, f); sn = norm(P[f.ravel()]); N = norm(fn * facet + sn * (1 - facet))
    uv = (np.stack([Q @ x, Q @ y], 1) / (radius * 2.2)) + r.uniform(size=2)
    m.add(Q + np.asarray(center), N, np.broadcast_to(x, Q.shape), uv, np.arange(len(Q)), mat, group, col, ao, cust)

def write_meshes(path, meshes):
    """meshes: {name: [Mesh lod0, lod1...]} -> custom binary read by build_meshes.gd"""
    hdr = {}; blob = b""
    for name, lods in meshes.items():
        hdr[name] = []
        for m in lods:
            v, i = m.arrays(); hdr[name].append(dict(vo=len(blob), vn=len(v), io=len(blob) + v.nbytes, inn=len(i)))
            blob += v.astype('<f4').tobytes() + i.astype('<i4').tobytes()
    h = json.dumps(hdr).encode()
    open(path, "wb").write(struct.pack("<I", len(h)) + h + blob)
