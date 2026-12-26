"""Shield space: face normal -Z, up +Y, arm on +Z. Surface 'face' uses shield.gdshader (vertex R = iron mask),
'straps' uses the gear shader, 'snow' is a grid lying just under the face that hits push outwards."""
import sys
from sdflib import *
OUT = sys.argv[1]
def rr(P): return np.sqrt(P[:, 0]**2+P[:, 1]**2)
def plate(P, zf, th, edge):
    """zf(P)->front z, slab of thickness th behind it, cut by edge(P)"""
    f = zf(P); return smax(np.maximum(f-P[:, 2], P[:, 2]-f-th)*.85, edge(P), .003)
def lid_z(P):
    r = rr(P); z = -.030-.030*(1-(r/.29)**2)
    z += .007*smooth(.232, .242, r)+.022*smooth(.262, .283, r)            # shoulder, then skirt
    for c in (.075, .125, .175): z -= .0045*np.exp(-((r-c)/.0075)**2)    # pressed rings
    z += fbm(P*v(1, 1, 0), (8, 8, 1), 2, 3.)*.012
    for x, y, a, s in ((.12, .10, .010, .045), (-.15, -.06, .013, .05), (.03, -.18, .009, .035), (-.08, .17, .008, .03)):
        z += a*np.exp(-((P[:, 0]-x)**2+(P[:, 1]-y)**2)/(s*s))             # dents
    return z
def lid(P): return plate(P, lid_z, .0032, lambda P: rr(P)-.286)
def lid_rim(P): return torus(P, v(0, 0, -.004), v(0, 0, 1), .286, .0062)
def lid_handle(P):
    d = capsule(P, v(-.052, 0, -.088), v(.052, 0, -.088), .0062)
    for s in (-1, 1): d = smin(d, capsule(P, v(.052*s, 0, -.088), v(.072*s, 0, -.052), .0062), .008); d = smin(d, box(P, v(.084*s, 0, -.0545), v(.020, .013, .0035), .002), .004)
    return d
def rivets(pts, r=.0055, sq=.55):
    def f(P):
        d = np.full(len(P), 9., F)
        for p in pts: d = np.minimum(d, ellipsoid(P, v(*p), v(r, r, r*sq)))
        return d
    return f
def round_z(P): return -.030*(1-(rr(P)/.30)**2)-.012+fbm(P, 14, 2)*.0025
def planks(P):
    w = .0725; k = np.abs((P[:, 0]/w+.5) % 1-.5)*2; idx = np.floor(P[:, 0]/w+.5)
    g = lambda P: round_z(P)+.0045*smooth(.90, 1.0, k)+.0016*np.sin(idx*12.9)
    return plate(P, g, .013, lambda P: rr(P)-.296)
def iron_rim(P):
    r = rr(P); return smax(np.abs(r-.293)-.011, np.abs(P[:, 2]-round_z(P)-.0065)-.0115, .003)+fbm(P, 60, 2)*.0012
def iron_boss(P):
    d = ellipsoid(P, v(0, 0, -.036), v(.066, .066, .046)); d = np.maximum(d, P[:, 2]+.034)
    fl = smax(rr(P)-.088, np.abs(P[:, 2]-round_z(P)+.0015)-.0035, .002); return smin(d, fl, .006)+fbm(P, 55, 2)*.0015
def sled_z(P): y = P[:, 1]; return -.012-.125*np.maximum((y-.17)/.21, 0)**2.1
def slats(P):
    w = .072; k = P[:, 0]/w+.5; u = np.abs((k % 1)-.5)*w; n = np.floor(k)
    d = smax(plate(P, sled_z, .011, lambda P: u-.0315), np.abs(P[:, 1]+.0)-.385+.012*(np.abs(n) == 2)+.004*np.abs(n), .006)
    return np.maximum(d, np.abs(P[:, 0])-.1795)+fbm(P, 40, 1)*.0008
def bars(P):
    d = np.full(len(P), 9., F); f = sled_z(P)
    for y in (-.29, -.05, .16, .335): d = np.minimum(d, smax(smax(np.abs(P[:, 2]-f-.019)-.009, np.abs(P[:, 1]-y)-.017, .004), np.abs(P[:, 0])-.182, .004))
    return d
SLEDR = [(x*.072, y, float(sled_z(np.array([[0, y, 0]], F))[0])-.0012) for x in (-2, -1, 0, 1, 2) for y in (-.29, -.05, .16, .335)]
rng = np.random.default_rng(5); ANG = np.arange(9)*2*np.pi/9+rng.uniform(-.2, .2, 9); OFF = rng.uniform(.272, .305, 9)
FN = np.stack([np.array([np.cos(a)*s, np.sin(a)*s, -1.]) for a, s in zip(rng.uniform(0, 6.28, 8), rng.uniform(.02, .075, 8))]).astype(F)
FN /= np.linalg.norm(FN, axis=1)[:, None]; FO = rng.uniform(.024, .032, 8)
def ice(P):
    d = np.full(len(P), -9., F)
    for a, o in zip(ANG, OFF):
        c = P[:, 0]*np.cos(a)+P[:, 1]*np.sin(a); d = smax(d, c-o, .006); d = smax(d, (c-o+.020)*.60+(-P[:, 2]-.004)*.80, .004)
    for n, o in zip(FN, FO): d = smax(d, P@n-o, .0025)
    d = smax(d, P[:, 2]-.004-fbm(P, 12, 2)*.006, .004)
    return d+fbm(P, 22, 2)*.0022
PL = planar_uv((1, 0, 0), (0, -1, 0), .60)
UVF = lambda P: (np.stack([P[:, 0]/.9+.5, .5-P[:, 1]/.9], -1), 0.)
def face(name, f, lo, hi, h, t, iron=0., hide=.0015): return Part(name, f, lo, hi, h, t, 0, (iron, 0, 0), UVF, hide=hide)
def straps(zb, wood=False):
    # forearm loop + hand grip on the inside. The forearm runs along X here: hand at +X, elbow at -X.
    def loop(P):
        q = P-v(-.085, 0, zb+.020); r = np.sqrt((q[:, 1]/1.18)**2+q[:, 2]**2); return smax(smax(np.abs(r-.056)-.0022, np.abs(q[:, 0])-.021, .002), zb-.002-P[:, 2], .002)+fbm(P, 60, 2)*.0015
    def grip(P):
        return smin(capsule(P, v(.105, -.045, zb+.048), v(.105, .045, zb+.048), .0125), smin(capsule(P, v(.105, -.045, zb+.048), v(.105, -.068, zb), .009), capsule(P, v(.105, .045, zb+.048), v(.105, .068, zb), .009), .004), .006)
    def pad(P): return box(P, v(-.02, 0, zb+.006), v(.13, .052, .007), .006)+fbm(P, 30, 2)*.003
    U = planar_uv((1, .3, 0), (0, 1, .7), .09)
    lo, hi = v(-.17, -.10, zb-.02), v(.14, .10, zb+.10)
    return [Part('loop', loop, lo, hi, .0028, 420, 2, (.24, .15, .085), U, rough=.8, hide=None), Part('grip', grip, lo, hi, .0028, 360, 2 if not wood else 4, (.12, .10, .09) if not wood else (.30, .20, .12), U, rough=.8, hide=None),
            Part('pad', pad, lo, hi, .004, 200, 3 if wood else 4, (.10, .10, .11) if not wood else (.5, .44, .36), U, rough=.95, hide=None)]
def snowgrid(fields, n=36, ext=.42, exty=None):
    exty = exty or ext; xs = np.linspace(-ext, ext, n); ys = np.linspace(-exty, exty, n); z = np.arange(-.20, .03, .0025)
    X, Y = np.meshgrid(xs, ys, indexing='ij'); hit = np.full(X.shape, np.nan)
    for zi in z:
        P = np.stack([X.ravel(), Y.ravel(), np.full(X.size, zi)], -1).astype(F); d = np.min([f(P) for f in fields], 0).reshape(X.shape); m = np.isnan(hit)&(d < .001); hit[m] = zi
    ok = ~np.isnan(hit); hf = np.where(ok, hit, 0.)
    # fill rims from neighbours so quads close
    zf = hf.copy(); id_ = np.arange(X.size).reshape(X.shape); T = []
    for i in range(n-1):
        for j in range(n-1):
            q = [(i, j), (i+1, j), (i+1, j+1), (i, j+1)]; c = [ok[a] for a in q]
            if sum(c) >= 3:
                zz = np.mean([hf[a] for a, k in zip(q, c) if k])
                for a, k in zip(q, c):
                    if not k: zf[a] = zz+.004
                a, b, c_, d = [id_[a] for a in q]; T += [(a, b, c_), (a, c_, d)]
    T = np.array(T); V = np.stack([X, Y, zf+.006], -1).reshape(-1, 3); gx, gy = np.gradient(zf, xs, ys)
    N = np.stack([gx, gy, -np.ones_like(gx)], -1).reshape(-1, 3); N /= length(N)[:, None]
    used = np.unique(T); mp = np.zeros(len(V), int); mp[used] = np.arange(len(used)); V, N, T = V[used], N[used], mp[T]
    edge = ok.reshape(-1)[used]
    k = len(V); fn = np.cross(V[T[:, 1]]-V[T[:, 0]], V[T[:, 2]]-V[T[:, 0]])[:, 2]
    if fn.mean() > 0: T = T[:, ::-1]
    return {'pos': V, 'nrm': N, 'uv': UVF(V)[0], 'col': np.stack([edge, edge, edge, edge], -1).astype(F), 'cus': np.zeros((k, 4)), 'bi': np.zeros((k, 4)), 'bw': np.tile([1, 0, 0, 0], (k, 1)), 'idx': T}
def flip(m): return m
S = {}
L3 = v(-.335, -.335, -.12), v(.335, .335, .05)
ring = [(.0, 0, 0)]
def lathe():
    """spun sheet metal needs clean normals: polar grid, analytic surface, front and back skins"""
    rs = np.unique(np.concatenate([np.linspace(.008, .284, 15)]+[np.linspace(c-.014, c+.014, 7) for c in (.075, .125, .175)]+[np.linspace(.228, .246, 6), np.linspace(.258, .285, 7)]))
    rs = np.concatenate([[1e-4], rs[np.concatenate([[True], np.diff(rs) > .0022])]]); na = 84; an = np.arange(na)*2*np.pi/na; out = []
    P = np.stack([(rs[:, None]*np.cos(an)).ravel(), (rs[:, None]*np.sin(an)).ravel(), np.zeros(len(rs)*na)], -1).astype(np.float64)
    zf = lambda x, y: lid_z(np.stack([x, y, 0*x], -1).astype(F)).astype(np.float64); e = .0015
    x, y = P[:, 0], P[:, 1]; z = zf(x, y); gx = (zf(x+e, y)-zf(x-e, y))/(2*e); gy = (zf(x, y+e)-zf(x, y-e))/(2*e); N = np.stack([gx, gy, -np.ones_like(gx)], -1); N /= length(N)[:, None]
    i, j = np.meshgrid(np.arange(len(rs)-1), np.arange(na), indexing='ij'); i, j = i.ravel(), j.ravel(); a, b, c, d = i*na+j, (i+1)*na+j, (i+1)*na+(j+1) % na, i*na+(j+1) % na
    T = np.concatenate([np.stack([a, c, b], -1), np.stack([a, d, c], -1)]); P[:, 2] = z; n = len(P)
    ring = 1-.35*np.maximum.reduce([np.exp(-((np.hypot(x, y)-c-.008)/.006)**2) for c in (.075, .125, .175, .235)])
    def mk(P, N, T, ao): return {'pos': P, 'nrm': N, 'uv': UVF(P)[0], 'col': np.stack([0*x, 0*x, 0*x, ao], -1), 'cus': np.zeros((n, 4)), 'bi': np.zeros((n, 4)), 'bw': np.tile([1, 0, 0, 0], (n, 1)), 'idx': T}
    return [mk(P, N, T, ring), mk(P-N*.0028, -N, T[:, ::-1], ring*.8)]
def join(ms):
    o = {k: [] for k in ms[0]}; b = 0
    for m in ms:
        for k in m: o[k].append(m[k]+(b if k == 'idx' else 0))
        b += len(m['pos'])
    return {k: np.concatenate(a) for k, a in o.items()}
S['lid'] = ([face('rim', lid_rim, *L3, .0032, 1500), face('handle', lid_handle, *L3, .0024, 700),
             face('rivets', rivets([(s*.092, t*.0, -.0592) for s in (-1, 1) for t in (0,)], .006), *L3, .0022, 150, hide=None)], -.018, [lid, lid_rim], False, None)
rp = [(.293*np.cos(a), .293*np.sin(a), float(round_z(np.array([[.293, 0, 0]], F))[0])-.005) for a in np.arange(12)*np.pi/6]+[(.078*np.cos(a), .078*np.sin(a), -.0445) for a in np.arange(6)*np.pi/3+.3]
S['round'] = ([face('planks', planks, *L3, .0036, 5200), face('iron', iron_rim, *L3, .003, 2400, 1.), face('boss', iron_boss, *L3, .003, 1100, 1.), face('rivets', rivets(rp, .0075), *L3, .0026, 900, 1., hide=None)], .0, [planks, iron_rim, iron_boss], True, None)
LS = v(-.2, -.41, -.17), v(.2, .41, .05)
S['sled'] = ([face('slats', slats, *LS, .0036, 5600), face('bars', bars, *LS, .0036, 1300), face('screws', rivets(SLEDR, .006), *LS, .0024, 900, 1., hide=None)], .016, [slats], True, .42)
S['ice'] = ([face('ice', ice, *L3, .0038, 4600)], .000, [ice], True, None)
only = sys.argv[2:] 
for n, (ps, zb, fields, wood, ey) in S.items():
    if only and n not in only: continue
    print(n); m = build(ps); m = join([m]+lathe()) if n == 'lid' else m; save(OUT+f'/shield_{n}.bin', m, {'back': zb})
    save(OUT+f'/shield_{n}_straps.bin', build(straps(zb, wood)))
    save(OUT+f'/shield_{n}_snow.bin', snowgrid(fields, 36, .32 if n != 'sled' else .2, ey))
