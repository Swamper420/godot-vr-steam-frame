#!/usr/bin/env python3
"""Bakes combat/tex/*.png (deterministic). numpy + Pillow. Run: python3 combat/bake/bake.py"""
import numpy as np, os
from PIL import Image, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tex")

def tnoise(n, cells, rng):
    """tileable gradient noise, n px, `cells` periods, about -1..1"""
    a = rng.uniform(0, 2*np.pi, (cells, cells)); gx, gy = np.cos(a), np.sin(a)
    c = np.arange(n) * cells / n
    x, y = np.meshgrid(c, c); xi, yi = x.astype(int), y.astype(int); xf, yf = x-xi, y-yi
    f = lambda t: t*t*t*(t*(t*6-15)+10)
    def g(ix, iy, dx, dy): ix %= cells; iy %= cells; return gx[iy, ix]*dx + gy[iy, ix]*dy
    u, v = f(xf), f(yf)
    a0 = g(xi, yi, xf, yf)*(1-u) + g(xi+1, yi, xf-1, yf)*u
    a1 = g(xi, yi+1, xf, yf-1)*(1-u) + g(xi+1, yi+1, xf-1, yf-1)*u
    return (a0*(1-v) + a1*v) * 1.5
def fbm(n, cells, octs, rng, gain=.5):
    s, amp = np.zeros((n, n)), 1.0
    for _ in range(octs):
        if cells >= n: break
        s += amp*tnoise(n, cells, rng); amp *= gain; cells *= 2
    return s
def grains(n, count, rmin, rmax, rng, wrap=True):
    """height of many hemispherical grains (max blended)"""
    h = np.zeros((n, n)); 
    for _ in range(count):
        r = rng.uniform(rmin, rmax); cx, cy = rng.uniform(0, n, 2); k = int(r)+2
        ys = np.arange(int(cy)-k, int(cy)+k+1); xs = np.arange(int(cx)-k, int(cx)+k+1)
        X, Y = np.meshgrid(xs, ys); d = 1 - ((X-cx)**2 + (Y-cy)**2)/(r*r)
        p = np.sqrt(np.clip(d, 0, 1)) * r/rmax
        ii, jj = np.ix_(ys % n, xs % n); h[ii, jj] = np.maximum(h[ii, jj], p)
    return h
def normal(h, strength, wrap=True):
    if wrap: dx = np.roll(h, -1, 1)-np.roll(h, 1, 1); dy = np.roll(h, -1, 0)-np.roll(h, 1, 0)
    else: dy, dx = np.gradient(h); dx, dy = dx*2, dy*2
    nx, ny = -dx*strength, -dy*strength; l = np.sqrt(nx*nx+ny*ny+1); return nx/l, ny/l
def save(name, chans):
    a = np.stack([np.clip(c, 0, 1) for c in chans], -1); Image.fromarray((a*255+.5).astype(np.uint8)).save(os.path.join(OUT, name))
def blur(a, s):
    im = Image.fromarray(a.astype(np.float32), "F")
    k = max(1, int(s)); b = a.astype(float)
    for _ in range(3):
        for ax in (0, 1): b = sum(np.roll(b, o, ax) for o in range(-k, k+1))/(2*k+1)
    return b

def snow_detail():
    """packed snow: soft irregular crumbs of many sizes, no regular pebbling. rg normal, b cavity, a height"""
    rng = np.random.default_rng(5); n = 256
    w = (fbm(n, 9, 4, rng)*5).astype(int), (fbm(n, 9, 4, rng)*5).astype(int)
    yy, xx = np.mgrid[0:n, 0:n]; warp = lambda a: a[(yy+w[0]) % n, (xx+w[1]) % n]
    patch = np.clip(.5+fbm(n, 4, 3, rng)*1.1, 0, 1)                 # crumbly here, pressed smooth there
    h = .75*fbm(n, 4, 6, rng, .58) + patch*.42*warp(grains(n, 900, 1.5, 7, rng)) + .16*warp(grains(n, 7000, 1.0, 2.6, rng)) \
        - .5*np.clip(fbm(n, 7, 3, rng)-.42, 0, 1)                   # small voids
    h = (h-h.min())/(h.max()-h.min()); nx, ny = normal(h, 6.5)
    cav = np.clip(.62 + (h-blur(h, 4))*3.0, 0, 1)
    save("snow_detail.png", [nx*.5+.5, ny*.5+.5, cav, h])

def splats():
    """an aggregate of broken crumbs: dense and thick in the middle, ragged at the rim. r height, gb normal, a occlusion"""
    n = 512; atlas = [np.zeros((n*2, n*2)) for _ in range(4)]
    c = (np.arange(n)+.5)/n*2-1; X, Y = np.meshgrid(c, c)
    for v in range(4):
        rng = np.random.default_rng(60+v)
        x, y = X+fbm(n, 5, 6, rng, .6)*.055, Y+fbm(n, 5, 6, rng, .6)*.055
        x2, y2 = X+fbm(n, 24, 4, rng, .6)*.022, Y+fbm(n, 24, 4, rng, .6)*.022
        r, th = np.hypot(x, y), np.arctan2(y, x)
        R = np.full_like(r, .50)
        for k in range(1, 9): R += .042/np.sqrt(k)*np.cos(k*th+rng.uniform(0, 6.28))*rng.uniform(.5, 1.6)
        rag = fbm(n, 11, 5, rng, .62)
        t = np.clip((R-r)/R + rag*.16, 0, 1)
        dome = .16*np.clip(t*9, 0, 1) + .36*np.clip(t*1.2, 0, 1)**.8 + .12*np.exp(-(r/.2)**2)
        h = dome*(t > 0)
        def blob(cx, cy, s, amp, e, an):
            k = int(s*e*1.25*n/2)+3; ix, iy = int((cx+1)*n/2), int((cy+1)*n/2)
            sl = np.s_[max(0, iy-k):min(n, iy+k), max(0, ix-k):min(n, ix+k)]
            dx, dy = x2[sl]-cx, y2[sl]-cy; u = dx*np.cos(an)+dy*np.sin(an); w = -dx*np.sin(an)+dy*np.cos(an)
            return sl, amp*np.sqrt(np.clip(1-(u/(s*e))**2-(w/s)**2, 0, 1))
        for i in range(46):                               # lumps of the ball that survived
            q = abs(rng.normal(0, .24)); a = rng.uniform(0, 6.28); q = min(q, .5); s = rng.uniform(.05, .15)
            sl, b = blob(np.cos(a)*q, np.sin(a)*q, s, s*1.7, rng.uniform(1, 1.5), rng.uniform(0, 6.28))
            h[sl] = np.maximum(h[sl], np.where(b > 0, .16+.34*max(0, 1-q/.55)**.8+b, 0))
        for i in range(420):                              # crumbs, smaller and sparser outwards
            q = abs(rng.normal(0, .33)); a = rng.uniform(0, 6.28)
            if q > .97: continue
            s = max(.010, rng.beta(1.2, 3.4)*.135*(1.12-q)); base = max(0, .05+.40*(1-q/.6))
            sl, b = blob(np.cos(a)*q, np.sin(a)*q, s, s*2.6, rng.uniform(1, 1.45), rng.uniform(0, 6.28))
            h[sl] = np.maximum(h[sl], np.where(b > 0, base+b, 0))
        for i in range(260):                              # fine spatter flung outwards
            q = .46+.5*rng.beta(1.2, 2.2); a = rng.uniform(0, 6.28); s = .005+.017*rng.beta(1, 3.5)
            sl, b = blob(np.cos(a)*q, np.sin(a)*q, s, s*6, rng.uniform(1, 1.8), a); h[sl] = np.maximum(h[sl], b)
        body = np.clip(h*9, 0, 1)
        h = np.clip(h + body*(.05*fbm(n, 20, 5, rng, .65) + .035*grains(n, 9000, 1.2, 3.6, rng) - .012), 0, 1)
        h *= np.clip((1-np.hypot(X, Y))*14, 0, 1)
        nx, ny = normal(h, 13.0, False); ao = np.clip(.68+(h-blur(h, 10))*3.0, 0, 1)
        oy, ox = (v//2)*n, (v % 2)*n
        for i, ch in enumerate([h, nx*.5+.5, ny*.5+.5, ao]): atlas[i][oy:oy+n, ox:ox+n] = ch
    save("splat_atlas.png", atlas)

def powder():
    """r soft cloud density, g radial spray of fine grains, ba cloud normal"""
    n = 256; atlas = [np.zeros((n*2, n*2)) for _ in range(4)]
    c = (np.arange(n)+.5)/n*2-1; X, Y = np.meshgrid(c, c)
    for v in range(4):
        rng = np.random.default_rng(90+v); w = .13
        x, y = X+fbm(n, 3, 5, rng, .55)*w, Y+fbm(n, 3, 5, rng, .55)*w; r = np.hypot(x, y)
        f = np.clip(fbm(n, 4, 6, rng, .55)*.5+.5, 0, 1)
        dens = np.clip(1-r*1.08, 0, 1)**1.1*(.45+.75*f)
        dens *= np.clip((1-np.hypot(X, Y))*4, 0, 1); dens /= dens.max()
        g = np.zeros((n, n))
        for _ in range(1500):                              # denser towards the middle, streaked outwards
            a = rng.uniform(0, 6.28); q = .96*rng.beta(1.25, 1.9); s = .45+1.5*rng.beta(1, 9); L = 1+2.2*q*rng.uniform(0, 1)
            cx, cy = (np.cos(a)*q*.5+.5)*n, (np.sin(a)*q*.5+.5)*n; k = int(s*L)+2
            sl = np.s_[max(0, int(cy)-k):min(n, int(cy)+k+1), max(0, int(cx)-k):min(n, int(cx)+k+1)]
            YY, XX = np.mgrid[sl]; dx, dy = XX+.5-cx, YY+.5-cy; u, t = (dx*np.cos(a)+dy*np.sin(a))/L, -dx*np.sin(a)+dy*np.cos(a)
            g[sl] = np.maximum(g[sl], np.clip(s+.5-np.hypot(u, t), 0, 1)*rng.uniform(.3, 1))
        nx, ny = normal(blur(dens, 4), 9, False)
        oy, ox = (v//2)*n, (v % 2)*n
        for i, ch in enumerate([dens, g, nx*.5+.5, ny*.5+.5]): atlas[i][oy:oy+n, ox:ox+n] = ch
    save("powder_atlas.png", atlas)
os.makedirs(OUT, exist_ok=True); snow_detail(); splats(); powder(); print("baked")
