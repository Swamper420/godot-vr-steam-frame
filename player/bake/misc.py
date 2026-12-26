"""Snowball (tight pose in POSITION, loose clump offset in nrm2), pouch, belt, breath-free extras."""
import sys
from sdflib import *
from body import box_uv
OUT = sys.argv[1]
def ico(n):
    p = (1+5**.5)/2; V = [(-1, p, 0), (1, p, 0), (-1, -p, 0), (1, -p, 0), (0, -1, p), (0, 1, p), (0, -1, -p), (0, 1, -p), (p, 0, -1), (p, 0, 1), (-p, 0, -1), (-p, 0, 1)]
    T = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    V = [np.array(x)/np.linalg.norm(x) for x in V]
    for _ in range(n):
        c = {}; N = []
        def mid(a, b):
            k = (min(a, b), max(a, b))
            if k not in c: m = V[a]+V[b]; V.append(m/np.linalg.norm(m)); c[k] = len(V)-1
            return c[k]
        for a, b, d in T: x, y, z = mid(a, b), mid(b, d), mid(d, a); N += [(a, x, z), (b, y, x), (d, z, y), (x, y, z)]
        T = N
    return np.array(V, F), np.array(T)
def shape(U, loose):
    if loose: r = 1+.42*fbm(U, 1.9, 4, 1.)+.17*np.abs(fbm(U, 4.0, 2, 4.))-.04; return U*(r*v(1.12, .86, 1.05)[None].T.T.mean() if False else r[:, None])*v(1.12, .84, 1.05)
    r = 1+.055*fbm(U, 1.6, 2, 2.)+.035*fbm(U, 5., 3, 3.)
    for c, d in (((.6, .5, .62), .03), ((-.7, .3, .6), .035), ((.1, -.8, .55), .03), ((-.3, .75, -.55), .03), ((.75, -.2, -.6), .03)):   # flats pressed by palms
        c = np.array(c)/np.linalg.norm(c); r = np.minimum(r, (1-d)/np.maximum(U@c, .01)+.0)
    return U*r[:, None]
def nr(P):
    fn = np.cross(P[T[:, 1]]-P[T[:, 0]], P[T[:, 2]]-P[T[:, 0]]); n = np.zeros_like(P)
    for i in range(3): np.add.at(n, T[:, i], fn)
    return n/length(n)[:, None]
def emit(nm):
    global T
    A, L = shape(U, 0).astype(F), shape(U, 1).astype(F); na, nl = nr(A), nr(L)
    n = len(U); uv = np.stack([np.arctan2(U[:, 0], U[:, 2])/np.pi, U[:, 1]], -1)
    cav = np.clip(.5+(length(L)-1.05)*1.6, 0, 1)
    if (na*A).sum() < 0: T = T[:, ::-1]; na, nl = -na, -nl
    T = T[:, ::-1]
    save(OUT+f'/{nm}.bin', {'pos': A, 'nrm': na, 'uv': uv, 'col': np.stack([cav]*4, -1), 'cus': np.zeros((n, 4)), 'bi': np.zeros((n, 4)), 'bw': np.tile([1, 0, 0, 0], (n, 1)), 'idx': T, 'pos2': L, 'nrm2': nl})
for lod, nm in ((4, 'ball'), (2, 'ball_low')):
    U, T = ico(lod); emit(nm)
# hip pouch: open canvas bag, mouth up (+Y), belt side on -X, about 20 cm wide
def outer(P, cap=True):
    y = P[:, 1]; w = interp(y, [-.10, -.07, .0, .07, .085], [.060, .088, .098, .094, .097]); d = interp(y, [-.10, -.07, .0, .07, .085], [.040, .058, .066, .062, .065])
    q = (np.abs(P[:, 2]/w)**2.8+np.abs(P[:, 0]/d)**2.8)**(1/2.8); s = (q-1)*.06; w_ = fbm(P, (20, 34, 20), 3)*.009
    return (smax(s, np.abs(y+.008)-.095, .016) if cap else smax(s, -.103-y, .016))+w_
def bag(P): return smax(outer(P), -(outer(P, False)+.0085), .003)
def rim(P):
    y = P[:, 1]; return smax(np.abs(outer(P, False)+.001)-.0055, np.abs(y-.077)-.012, .004)
def patch(P): return smax(np.abs(outer(P)+.0)-.0032, smax(np.abs(P[:, 2])-.045, np.maximum(np.abs(P[:, 1]+.025)-.030, -P[:, 0]), .008), .002)
lo, hi = v(-.10, -.13, -.125), v(.10, .11, .125)
save(OUT+'/pouch.bin', build([Part('bag', bag, lo, hi, .0036, 2400, 4, (.40, .335, .235), box_uv(.26), rough=.95, hide=None), Part('rim', rim, lo, hi, .003, 900, 2, (.21, .13, .075), box_uv(.1), rough=.85, hide=.004),
  Part('patch', patch, lo, hi, .003, 400, 2, (.21, .13, .075), box_uv(.1), rough=.85, hide=.004)]))
