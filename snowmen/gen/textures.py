"""Prop material array (11 layers, 512x512) + snow detail map. textures.py <polyhaven_dir> <out_tex_dir>
albedo array: rgb + height;  normal array: normal.xy, roughness, metallic"""
import sys, numpy as np
from PIL import Image
from lib import *
ph, out = sys.argv[1:3]; S = 512
ys, xs = np.mgrid[0:S, 0:S].astype(F) / S
def tn(freq, seed, oct=4, sx=1, sy=1, gain=.5):
    """tiling fbm: the unit square mapped on a 4-torus is overkill; crossfade instead"""
    def f(x, y): return fbm(np.stack([x * sx, y * sy, 0 * x + seed * 3.7], -1), freq, oct, seed, gain)
    wx, wy = smooth(0, .25, xs), smooth(0, .25, ys)
    a = lerp(f(xs + 1, ys), f(xs, ys), wx); b = lerp(f(xs + 1, ys + 1), f(xs, ys + 1), wx); return lerp(b, a, wy)
def worley(n, seed):
    r = np.random.default_rng(seed); p = r.random((n, 2)).astype(F); c = r.random(n); d = np.stack([np.minimum(np.abs(xs - a), 1 - np.abs(xs - a)) ** 2 + np.minimum(np.abs(ys - b), 1 - np.abs(ys - b)) ** 2 for a, b in p]); i = np.argpartition(d, 2, 0)[:2]
    e = np.sqrt(np.take_along_axis(d, i, 0)); e.sort(0); return e[0], e[1], c[np.argmin(d, 0)]
def nrm(h, k):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k * S / 2; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k * S / 2
    return norm(np.stack([-dx, dy, np.ones_like(h)], -1))
def img(n, s=S):
    im = Image.open(f"{ph}/{n}.jpg").convert("RGB"); w = min(im.size); return np.asarray(im.crop((0, 0, w, w)).resize((s, s), 1), F) / 255
def rgb(*c): return np.broadcast_to(np.array(c, F), (S, S, 3)).copy()
A, N = [], []
def layer(col, h, nn, rough, metal=0.):
    b = lambda a: np.broadcast_to(np.asarray(a, F), (S, S)); A.append(np.dstack([np.clip(col, 0, 1), np.clip(h, 0, 1)])); N.append(np.dstack([nn[..., 0] * .5 + .5, nn[..., 1] * .5 + .5, np.clip(b(rough), .04, 1), b(metal)]))
# 0 bark (Poly Haven bark_willow, darkened: wet winter branch)
c = img("bark_willow_d"); g = c.mean(-1, keepdims=True); h = img("bark_willow_h")[..., 0]
layer(lerp(g, c, .7) * np.array([1.25, 1.08, .92]) * (.45 + .8 * h[..., None]), h, img("bark_willow_n") * 2 - 1, .82)
# 1 coal: conchoidal facets, glossy vitrain bands
a, b, c = worley(46, 3); a2, b2, c2 = worley(300, 4); h = .5 + .25 * (c - .5) + 1.6 * (b - a) * .4 + .12 * (c2 - .5) + .10 * tn(14, 5); band = smooth(.05, .3, tn(3, 8, 3, 1, 5))
layer(rgb(.030, .030, .034) * (.6 + .9 * h[..., None]) + band[..., None] * .012, h, nrm(h, .030), .52 - .30 * band + .12 * tn(20, 9))
# 2 carrot: u around, v along (0 = crown)
ring = 0; r = np.random.default_rng(2); wob = tn(5, 40)
for k in range(38):
    v = r.random(); ph0 = r.random(); l = r.uniform(.10, .45); d = np.abs(((ys - v + .008 * np.sin(xs * 6.283 + ph0 * 9) + .006 * wob + .5) % 1) - .5); du = np.abs(((xs - ph0 + .5) % 1) - .5); ring = ring + r.uniform(.4, 1) * np.exp(-(d / r.uniform(.0025, .006)) ** 2) * smooth(l, l * .5, du)
fib = tn(5, 21, 5, 6, .6); bl = smooth(.15, .5, tn(4, 22)); h = .6 - .30 * np.clip(ring, 0, 1.2) + .06 * fib + .05 * tn(26, 23)
col = lerp(np.array([.80, .285, .035]), np.array([.88, .40, .085]), smooth(-.3, .4, fib)[..., None]); col = lerp(col, np.array([.40, .20, .07]), np.clip(ring, 0, 1)[..., None] * .75); col = lerp(col, np.array([.60, .23, .05]), bl[..., None] * .5)
sp = (tn(60, 24, 2) > .42)[..., None]; col = np.where(sp, col * .55, col); layer(col, h, nrm(h, .012), .50 + .15 * bl)
# 3 stone: speckled river pebble
f = tn(5, 30); sp = tn(70, 31, 3); layer(rgb(.30, .29, .275) * (1 + .5 * f[..., None]) + np.where(sp > .3, .16, 0)[..., None] - np.where(sp < -.33, .13, 0)[..., None], .5 + .3 * f, nrm(.5 + .06 * tn(30, 32) + .1 * f, .012), .62 + .1 * f)
# 4 knit: stocking stitch, 10 x 14 stitches; grey so the instance tint colours it
nx, ny = 10, 14; X = (xs * nx) % 1; Y = ys * ny; side = np.where(X < .5, -1., 1.); lx = np.abs(X - .5) * 2; t = (Y + lx * .85) % 1; id_ = np.floor(Y + lx * .85) * 7 + np.floor(xs * nx) * 3 + (side > 0)
prof = np.sqrt(np.clip(1 - ((t - .5) / .54) ** 2, 0, 1)) * np.sqrt(np.clip(1 - ((lx - .48) / .56) ** 2, 0, 1)); ply = .5 + .5 * np.sin((lx * 1.1 - t * 1.6) * 6.283 * 2.0); fz = tn(80, 41, 2, 1, 1); h = prof * (.80 + .16 * ply) + .10 * fz
layer((rgb(.80, .79, .77) * (.16 + .84 * np.clip(h, 0, 1)[..., None] ** 1.25)) * (1 + .10 * np.sin(id_ * 12.9)[..., None]) + .05 * fz[..., None], h, nrm(h, .040), .95)
# 5 felt: caban weave, greyscale
h = img("caban_h")[..., 0]; fz = tn(60, 50, 3); layer(rgb(.55, .54, .53) * (.7 + .5 * h[..., None]) * (1 + .25 * fz[..., None]) + .06 * tn(4, 51)[..., None], h, norm((img("caban_n") * 2 - 1) * [1, 1, 1]), .93)
# 6 painted metal (green_metal_rust), scratches show steel
c = img("green_metal_rust_d"); layer(c * 1.25, img("green_metal_rust_h")[..., 0], img("green_metal_rust_n") * 2 - 1, img("green_metal_rust_r")[..., 0] * .8, .15)
# 7 galvanised steel with spangle, dents, rust runs
a, b, c = worley(130, 70); ru = smooth(.10, .42, tn(3, 71, 4, 2.2, .7) + .25 * tn(20, 72)); rc = img("rusty_metal_04_d"); h = .5 + .05 * (c - .5) + .12 * tn(4, 73, 2) + ru * .05 * tn(30, 74)
layer(lerp((rgb(.46, .48, .50) * (.80 + .35 * c[..., None]) * (1 + .15 * tn(9, 75)[..., None])), rgb(.24, .115, .055) * (.5 + 1.4 * rc.mean(-1, keepdims=True)), ru[..., None] * .85), h, nrm(h, .020), .38 + .15 * c + .4 * ru, .85 * (1 - ru))
# 8 cone plastic: sun-faded orange, scuffs, road grime
sc = smooth(.25, .5, np.abs(tn(9, 80, 4, .7, 3))); gr = smooth(-.05, .5, tn(3, 81)); h = .5 + .04 * tn(24, 82); layer(lerp(lerp(rgb(.83, .19, .035), rgb(.86, .33, .15), sc[..., None] * .5), rgb(.16, .13, .11), gr[..., None] * .42), h, nrm(h, .015), .50 + .25 * gr)
# 9 ice: refrozen meltwater. Cloudy core, few long fractures, bubbles; never a honeycomb
wx, wy = tn(3, 91, 3) * .16, tn(3, 96, 3) * .16; X0, Y0 = xs, ys; xs, ys = (X0 + wx) % 1, (Y0 + wy) % 1; a, b, c = worley(9, 90); xs, ys = X0, Y0
cr = np.exp(-((b - a) / .006) ** 2) * smooth(-.15, .25, tn(4, 97)); a2, b2, c2 = worley(60, 92); cr2 = np.exp(-((b2 - a2) / .004) ** 2) * .4 * smooth(.05, .35, tn(5, 98)); cl = smooth(-.25, .5, tn(3, 93, 6)); bu = smooth(.38, .5, tn(55, 94, 2)); w = np.clip(cr * .55 + cr2 * .6 + .62 * cl + bu * .3, 0, 1)
h = .5 + .30 * tn(5, 95, 4) + .06 * cr; layer(lerp(rgb(.20, .30, .355), rgb(.70, .77, .81), w[..., None]), w, nrm(h, .040), .12 + .25 * cr + .30 * cl)
# 10 leaf: midrib along u
mid = np.exp(-((ys - .5) / .008) ** 2); vv = np.abs((xs * 9 - np.abs(ys - .5) * 7) % 1 - .5); ve = np.exp(-(vv / .05) ** 2) * .6; m = tn(5, 100); layer(lerp(lerp(np.array([.25, .125, .045]), np.array([.40, .235, .085]), smooth(-.3, .4, m)[..., None]), np.array([.46, .32, .16]), np.clip(mid + ve, 0, 1)[..., None] * .5) * (1 - .55 * smooth(.2, .45, tn(12, 101)))[..., None], .5 + .3 * mid + .2 * ve, nrm(.5 + .3 * mid + .2 * ve + .1 * m, .02), .72)
for nm, L, gamma in (("props_c", A, True), ("props_n", N, False)):
    a = np.concatenate(L, 0)
    if nm == "props_c": a[..., :3] = a[..., :3] ** (1 / 2.2) if False else a[..., :3]
    # procedural colours are authored linear, photos are sRGB: convert the procedural ones
    if nm == "props_c":
        for k in range(len(L)):
            if k not in (0, 6): a[k * S:(k + 1) * S, :, :3] = np.clip(a[k * S:(k + 1) * S, :, :3], 0, 1) ** (1 / 2.2)
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype('u1'), "RGBA").save(f"{out}/{nm}.png")
print("layers", len(A))
# snow detail: rg = fine packed grain (snow_02 high-pass), ba = crumbs (snow_03)
def hp(n, r):
    a = np.asarray(Image.open(f"{ph}/{n}.jpg").convert("RGB"), F) / 255 * 2 - 1; g = np.stack([a[..., k] - blur(a[..., k], r, r) for k in (0, 1)], -1); return g
f = hp("snow_02_n", 22) * 2.2; g = hp("snow_03_n", 60) * 1.2
Image.fromarray((np.clip(np.dstack([f, g]) * .5 + .5, 0, 1) * 255 + .5).astype('u1'), "RGBA").save(f"{out}/snow_detail.png")
