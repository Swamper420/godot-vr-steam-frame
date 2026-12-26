"""Sculpts each snowman kind as one displaced lathe surface (u = azimuth, v = arc length from the
crown of the head to the ground), bakes normal/AO/albedo/ice maps, and builds LOD meshes with
face, arms and props merged in. Usage: body.py <polyhaven_dir> <out_bin> <out_tex_dir> [kinds] [size]"""
import sys, numpy as np
from PIL import Image
from lib import *

# materials                                       groups (bits in the per-snowman mask)
SNOW, LOOSE, BARK, COAL, CARROT, STONE, KNIT, FELT, PAINT, ZINC, CONE, ICE, LEAF = range(13)
G_BODY, G_HEAD, G_ARMR, G_ARML, G_NOSE, G_BROW, G_MOUTH, G_BUTTON, G_SCARF, G_XA, G_XB, G_BALLR, G_BALLL, G_PLATE = range(14)

# sections: (y centre, radius xz, radius y, axis offset x, axis offset z)   forward is -Z
KINDS = {
 "grunt": dict(sec=[(.36, .455, .40, 0, 0), (.935, .335, .30, .015, -.01), (1.375, .232, .215, -.01, -.03)], waist=.70, neck=1.19,
    arm=dict(len=.62, r=.021, forks=3), sh=(.27, 1.02), eye=(.36, .045, .036), nose=("carrot", .23, .024), seed=11, rough=.5, scarf=True, buttons=3),
 "pitcher": dict(sec=[(.33, .385, .37, 0, .02), (.89, .275, .285, .03, .0), (1.33, .205, .215, .02, -.05)], waist=.66, neck=1.145,
    arm=dict(len=.95, r=.019, forks=4), sh=(.22, .99), eye=(.38, .05, .031), nose=("carrot", .27, .019), seed=23, rough=.35, scarf=False, buttons=2),
 "brute": dict(sec=[(.55, .80, .62, 0, .04), (1.45, .74, .56, -.02, -.04), (2.10, .285, .25, .03, -.20)], waist=1.04, neck=1.92,
    arm=dict(len=1.05, r=.046, forks=4), sh=(.66, 1.60), eye=(.36, .03, .042), nose=("carrot", .17, .036), seed=37, rough=1.0, scarf=False, buttons=3),
 "sniper": dict(sec=[(.30, .355, .33, 0, .02), (.80, .262, .27, .02, .01), (1.25, .212, .235, -.02, .0), (1.655, .172, .21, .0, -.02), (2.02, .158, .185, .01, -.05)], waist=.58, neck=1.87,
    arm=dict(len=.88, r=.016, forks=3), sh=(.17, 1.60), eye=(.40, .03, .024), nose=("icicle", .40, .020), seed=41, rough=.25, scarf=False, buttons=4),
 "bomber": dict(sec=[(.50, .655, .54, 0, 0), (1.10, .56, .44, .02, -.02), (1.60, .235, .215, .0, -.06)], waist=.88, neck=1.44,
    arm=dict(len=.55, r=.026, forks=3), sh=(.50, 1.22), eye=(.38, .035, .040), nose=("carrot", .12, .032), seed=53, rough=.6, scarf=True, buttons=3),
 "shieldbearer": dict(sec=[(.39, .52, .43, 0, 0), (1.00, .43, .35, .0, -.01), (1.46, .235, .215, .0, -.03)], waist=.74, neck=1.29,
    arm=dict(len=.60, r=.027, forks=3), sh=(.36, 1.10), eye=(.34, .02, .036), nose=("carrot", .15, .028), seed=67, rough=.7, scarf=False, buttons=3),
 "king": dict(sec=[(.84, 1.12, .94, 0, .03), (2.02, .86, .66, .0, -.04), (2.90, .46, .44, .0, -.16)], waist=1.62, neck=2.56,
    arm=dict(len=1.45, r=.055, forks=5), sh=(.76, 2.22), eye=(.36, .06, .066), nose=("icicle", .52, .052), seed=79, rough=.8, scarf=False, buttons=4),
}

class Sculpt:
    def __init__(s, name, cfg, ph, size):
        s.name, s.c, s.sz = name, cfg, size; s.rng = np.random.default_rng(cfg['seed'])
        s.big = cfg['sec'][0][1] / .455           # scale of the figure relative to a grunt
        s.profile(); s.relief(ph)

    # -- smooth stacked-ball profile -----------------------------------------
    def profile(s):
        c = s.c; top = max(k[0] + k[2] for k in c['sec']); n = 6000
        y = top * (1 - (1 - np.cos(np.linspace(0, np.pi / 2, n))) * .5 - np.linspace(0, 1, n) * .5); y = np.sort(np.clip(y, 0, top))[::-1]
        R = []
        for (cy, rx, ry, ax, az) in c['sec']:
            ryy = np.where(y < cy, ry * 1.42, ry) if len(R) == 0 else ry; q = 1 - ((y - cy) / ryy) ** 2; R.append(np.where(q > 0, rx * np.sqrt(np.maximum(q, 0)), q * rx * .35))
        # smooth max: the packed collar of snow where balls meet
        k = .034 * s.big ** .5; m = np.max(R, 0); r = m + k * np.log(np.sum(np.exp((np.array(R) - m) / k), 0)) - 0
        r *= smooth(0, .012, 1 - y / top) * .6 + .4 * np.sqrt(np.clip((top - y) / .02, 0, 1))
        r = np.maximum(r, 0); r[0] = 0
        r += .15 * s.big * np.exp(-(y / (.062 * s.big)) ** 1.05)        # skirt of drifted snow at the foot
        ds = np.hypot(np.diff(r), np.diff(y)); S = np.concatenate([[0], np.cumsum(ds)]); s.S = S[-1]
        H = s.sz; v = (np.arange(H) + .5) / H * s.S
        s.y = np.interp(v, S, y); s.r = np.interp(v, S, r)
        g = lambda a, sg: np.convolve(np.pad(a, 60, 'edge'), (lambda t: np.exp(-t * t / 2 / sg ** 2) / np.exp(-t * t / 2 / sg ** 2).sum())(np.arange(-60, 61)), 'valid')
        sg = .024 * s.big ** .5 / (s.S / H)
        ry = np.gradient(g(s.y, sg)); rr = np.gradient(g(s.r, sg)); L = np.hypot(ry, rr); s.nr, s.ny = -ry / L, rr / L
        w = [np.exp(-((s.y - k[0]) / k[2]) ** 2 * 1.5) for k in c['sec']]; W = np.sum(w, 0)
        s.ax = g(sum(a * k[3] for a, k in zip(w, c['sec'])) / W, sg); s.az = g(sum(a * k[4] for a, k in zip(w, c['sec'])) / W, sg)
        # crevice occlusion from the profile itself
        s.crease = np.zeros(H)
        for sc, am in ((.03, 6.), (.09, 3.2), (.2, 1.3)):
            q = sc * s.big / (s.S / H); q = min(q, H / 5); t = np.arange(-H // 2, H // 2 + 1); kn = np.exp(-t * t / 2 / q ** 2); kn /= kn.sum()
            f = lambda a: np.convolve(np.pad(a, H // 2, 'reflect'), kn, 'valid')
            d = (f(s.r) - s.r) * s.nr + (f(s.y) - s.y) * s.ny; s.crease += np.clip(d, 0, 1) * am / s.big

    def base(s):
        W = s.sz; a = ((np.arange(W) + .5) / W - .5) * 2 * np.pi; sa, ca = np.sin(a), np.cos(a)
        P = np.stack([s.r[:, None] * sa + s.ax[:, None], np.repeat(s.y[:, None], W, 1), -s.r[:, None] * ca + s.az[:, None]], -1)
        N = np.stack([s.nr[:, None] * sa, np.repeat(s.ny[:, None], W, 1), -s.nr[:, None] * ca], -1)
        T = np.stack([np.broadcast_to(ca, (s.sz, W)), np.zeros((s.sz, W)), np.broadcast_to(sa, (s.sz, W))], -1)
        return P.astype(F), N.astype(F), T.astype(F)

    def win(s, u0, v0, R):
        """pixel window around (u0,v0) + metric tangent coordinates"""
        H = W = s.sz; dv = s.S / H; r = max(s.r[int(np.clip(v0 * H, 0, H - 1))], .03); du = 2 * np.pi * r / W
        j0 = int(v0 * H); i0 = int(u0 * W); nj = int(R / dv) + 2; ni = min(int(R / du) + 2, W // 2 - 1)
        J = np.arange(max(j0 - nj, 0), min(j0 + nj, H)); I = np.arange(i0 - ni, i0 + ni + 1)
        rr = np.maximum(s.r[J], .02)[:, None]
        X = ((I + .5) / W - u0)[None] * 2 * np.pi * rr; Y = np.repeat(((J + .5) / H - v0)[:, None] * s.S, len(I), 1)
        return np.ix_(J, I % W), X.astype(F), Y.astype(F)

    def rand_uv(s, lo=0.0, hi=1.0):
        """uniform by area, y fraction limited"""
        if not hasattr(s, 'cdf'): s.cdf = np.cumsum(s.r); s.cdf /= s.cdf[-1]
        while True:
            v = np.interp(s.rng.random(), s.cdf, (np.arange(s.sz) + .5) / s.sz)
            if lo <= v <= hi: return s.rng.random(), v

    def vy(s, y): return np.interp(-y, -s.y, (np.arange(s.sz) + .5) / s.sz)

    # -- relief -----------------------------------------------------------------
    def relief(s, ph):
        rng, c, B = s.rng, s.c, s.big; H = s.sz; P, N, T = s.base(); sd = c['seed']; rgh = c['rough']; Bq = B ** .5
        head_v = s.vy(c['neck'])
        isbig = lerp(.55, 1., smooth(head_v - .05, head_v + .05, (np.arange(H) + .5) / H))[:, None].astype(F)       # less macro relief on the head
        n2 = perlin(P * 38 / Bq, sd + 5); nl = perlin(P * 8 / Bq, sd + 7); n3 = perlin(P * 17 / Bq, sd + 6)
        # 1. overall lopsidedness, flat spots
        h = (.085 * B * perlin(P * 1.9 / B + sd, sd) + .060 * B * perlin(P * 4.3 / B + sd, sd + 1)) * isbig
        h += .012 * Bq * perlin(P * 9 / Bq, sd + 2) * (.5 + rgh)
        # 2. rolled layers: ragged terraces where the ball picked up sheets of snow
        for q, (cy, rx, ry, _, _) in enumerate(c['sec'][:-1]):
            ax = norm(rng.normal(size=3) * [1, .55, 1]); d = P - np.array([0, cy, 0]); t = (d @ ax) / (.15 * Bq) + 1.1 * perlin(P * 3.1 / Bq, sd + 20 + q) + .22 * n3
            f = t - np.floor(t); saw = f * smooth(1.0, .90, f); w = np.exp(-((P[..., 1] - cy) / (ry * .8)) ** 4)
            h += w * .013 * Bq * (saw - .45) * smooth(-.25, .25, perlin(P * 2.3 / Bq + 9, sd + 30 + q)) * (.6 + .5 * rgh)
        area = s.S * 2 * np.pi * s.r.mean() / Bq ** 2
        blurpx = lambda m: max(m / (s.S / H), .8)
        # 2b. big flat spots beaten in with a whole hand
        for _ in range(int(area * 9)):
            u, v = s.rand_uv(.03, .97); hd = v < head_v; R = rng.uniform(.08, .15) * Bq * (.62 if hd else 1); ix, X, Y = s.win(u, v, R * 1.3); Rc = max(s.r[int(v * H)], .1)
            d = np.hypot(X, Y * rng.uniform(.8, 1.25)) + R * (.5 * nl[ix] + .3 * n3[ix]); w = smooth(R, R * .35, d); mean = (h[ix] * w).sum() / max(w.sum(), 1e-6)
            tgt = mean - .30 * R * R / (2 * Rc) + np.minimum(d * d, R * R) / (2 * Rc) * .9 + (X * rng.normal() + Y * rng.normal()) * .05
            h[ix] = lerp(h[ix], tgt + (h[ix] - mean) * .25, w * rng.uniform(.5, .9))
        # 3. handfuls slapped on: overlapping flattened pats
        for _ in range(int(area * 34)):
            u, v = s.rand_uv(); R = rng.uniform(.045, .115) * Bq * (.62 if v < head_v else 1); ix, X, Y = s.win(u, v, R * 1.5)
            a = rng.uniform(0, np.pi); e = rng.uniform(.65, 1); X, Y = (X * np.cos(a) + Y * np.sin(a)) / e, (-X * np.sin(a) + Y * np.cos(a))
            d = np.hypot(X, Y) / R + .75 * n3[ix] + .38 * n2[ix] + .5 * nl[ix]; es = rng.uniform(-np.pi, np.pi); soft = .10 + .55 * smooth(-.3, .7, np.cos(np.arctan2(Y, X) - es)); m = smooth(1.0, 1 - soft, d); w = smooth(1.35, 0, d)
            mean = (h[ix] * w).sum() / max(w.sum(), 1e-6); th = rng.uniform(.002, .0105) * Bq * (.7 + .6 * rgh)
            tilt = (X * rng.normal() + Y * rng.normal()) / R * .003 * Bq
            tgt = mean + th - .20 * R * (d * d) * .12 + tilt; keep = rng.uniform(.25, .55)
            h[ix] = lerp(h[ix], np.maximum(tgt + (h[ix] - mean) * keep, h[ix] - .004 * Bq), m)
        # 4. small clumps stuck on, and crumbs fallen out
        for _ in range(int(area * 62 * (.4 + rgh))):
            u, v = s.rand_uv(); R = rng.uniform(.008, .03) * Bq ** .7; ix, X, Y = s.win(u, v, R * 1.6)
            d = np.hypot(X, Y * rng.uniform(.7, 1.4)) / R + .75 * n2[ix] + .5 * n3[ix]
            if rng.random() < .86: h[ix] += R * rng.uniform(.20, .48) * np.clip(1 - d * d, 0, 1) ** .8
            else: h[ix] -= R * rng.uniform(.2, .38) * smooth(1.1, .2, d) * (1 + .8 * n2[ix])
        # 5. finger presses: three or four parallel dents with a raised lip, plus thumbs
        fing = np.zeros_like(h)
        for _ in range(int(area * 7.5)):
            u, v = s.rand_uv(.0 if head_v > .1 else 0, .97); a = rng.uniform(-.9, .9) + (np.pi / 2 if rng.random() < .5 else 0); nf = rng.choice([1, 1, 2, 3, 3, 4]); hs = rng.uniform(.9, 1.1)
            fan = rng.normal() * .22; strg = rng.uniform(.25, 1.25, 4); Lf = rng.uniform(.018, .058) * hs; dep = rng.uniform(.0035, .0085); ix, X, Y = s.win(u, v, .13)
            X, Y = X * np.cos(a) + Y * np.sin(a), -X * np.sin(a) + Y * np.cos(a)
            for k in range(nf):
                x0 = (k - (nf - 1) / 2) * .0225 * hs + rng.normal() * .0035 + fan * (k - 1.3) * 0; l = Lf * (1 - .22 * abs(k - 1.3) / 1.5); y0 = -.010 * abs(k - 1.3) + rng.normal() * .003
                yy = np.clip(Y - y0, -l / 2, l / 2); d = np.hypot(X - x0 - fan * (k - 1.3) * (Y - y0) * .5 + .006 * n3[ix], Y - y0 - yy) / (.0100 * hs) + .30 * n2[ix]
                g = dep * strg[k] * smooth(1.15, .25, d) * smooth(-l / 2 - .012, l / 2, (Y - y0))
                h[ix] -= g; h[ix] += dep * .28 * np.exp(-((d - 1.35) / .3) ** 2); fing[ix] = np.maximum(fing[ix], smooth(1.2, .4, d))
        # 6. seams: loose snow packed in by hand is lumpier
        cr = np.clip(s.crease, 0, 1)[:, None].astype(F)
        h = lerp(h, h * .35 + .010 * Bq * perlin(P * 13 / Bq, sd + 40) + .006 * n2 + .004 * Bq, smooth(.15, .6, cr))
        # 7. crumbly texture, scanned crumbs in patches; compacted elsewhere
        patch = smooth(-.22, .24, perlin(P * 5.2 / Bq + 3, sd + 50) + .4 * perlin(P * 13, sd + 51) + .18 * (rgh - .5)); patch = np.maximum(patch, cr) * (1 - .8 * fing)
        crumbs = np.asarray(Image.open(ph + "/snow_03_h.jpg").convert("L"), F) / 255
        crumbs = crumbs - np.asarray(Image.fromarray((crumbs * 255).astype('u1')).resize((24, 24), 2).resize((1024, 1024), 3), F) / 255
        cs = triplanar(crumbs, P, N, .62); cs2 = triplanar(crumbs, P + .37, N, .27)
        h += (cs * .0165 + cs2 * .0085) * (.12 + .88 * patch)
        h += .0020 * perlin(P * 85, sd + 60) * (.25 + patch) + .0010 * perlin(P * 170, sd + 61) * (.3 + patch)
        # 8. thawed and refrozen glaze: smooth, runs downward
        q = P * np.array([6.5, 2.1, 6.5]) / Bq; ice = perlin(q, sd + 70) + .35 * perlin(q * 2.6, sd + 71) + .12 * n3
        ice = smooth(.24, .40, ice) * smooth(.0, .15, s.y / s.y[0])[:, None]
        sm = blur(h, blurpx(.006), blurpx(.006)); h = lerp(h, sm - .0015 * Bq + .0011 * perlin(P * np.array([30, 12, 30]), sd + 72), ice * .9)
        # 9. face: sockets, pressed-in mouth, pushed-up cheeks
        ang, ey, er = c['eye']; hy = c['sec'][-1][0]; hr = c['sec'][-1][1]
        s.eyes = [(.5 + sg * ang / (2 * np.pi), s.vy(hy + ey)) for sg in (-1, 1)]; s.noseuv = (.5, s.vy(hy + ey - er * 1.55))
        for u, v in s.eyes:
            ix, X, Y = s.win(u, v, er * 3.4); d = np.hypot(X, Y * 1.1) / er + .12 * n3[ix]
            h[ix] -= er * .50 * smooth(1.9, .55, d); h[ix] += er * .20 * np.exp(-((d - 2.15) / .5) ** 2) * (Y < 0) * 1.0
        ix, X, Y = s.win(*s.noseuv, hr); d = np.hypot(X, Y) / (hr * .20); h[ix] += hr * .035 * np.exp(-(d - 1.0) ** 2 * 2) - hr * .05 * smooth(1, .4, d)
        # keep crown pole + foot tidy
        vv = (np.arange(H) + .5) / H; h *= smooth(0, .03, vv)[:, None] * .85 + .15
        s.h = h.astype(F); s.ice = ice
        # ---- derived maps
        P1 = P + N * s.h[..., None]; s.P = P1; s.N = N; s.T = T
        dPu = (np.roll(P1, -1, 1) - np.roll(P1, 1, 1)); dPv = np.gradient(P1, axis=0)
        n = norm(np.cross(dPv, dPu)); n *= np.sign((n * N).sum(-1, keepdims=True).mean())
        # near the pole the chart degenerates: fall back to the analytic normal
        n = norm(lerp(N, n, smooth(.02, .05, s.r)[:, None, None])); s.n = n
        Bt = np.cross(N, T); s.nm = np.stack([(n * T).sum(-1), (n * Bt).sum(-1), (n * N).sum(-1)], -1)
        cav = 0
        for m, g in ((.006, 26), (.018, 13), (.05, 5.5)):
            cav = cav + np.clip(blur(s.h, blurpx(m) * .8, blurpx(m)) - s.h, -.004, 1) * g / Bq
        ao = np.exp(-np.clip(cav * 1.15 + np.clip(s.crease, 0, .8)[:, None] * .9, 0, 2)); ao *= lerp(.55, 1, smooth(0, .16 * B, s.y))[:, None]
        s.ao = np.clip(ao, .12, 1)
        # ---- albedo: snow is not white paint. Packed = greyer/denser, crumbs = brighter, dirt from the street
        lum = .845 + .05 * (patch - .5) + .045 * perlin(P * 3.3, sd + 80) + .03 * perlin(P * 11, sd + 81) + .02 * n2
        col = lum[..., None] * np.array([.985, .995, 1.01]); col = lerp(col, np.array([.67, .755, .80]) * (1 + .1 * n3[..., None]), ice[..., None] * .75)
        low = smooth(.75 * B, .0, P[..., 1]); streak = smooth(.10, .55, perlin(P * np.array([5, 14, 5]) / Bq + 5, sd + 90) + .5 * perlin(P * 27, sd + 91) + .30 * low - .12)
        dirt = streak * (.10 + .42 * low) * (.45 + .55 * smooth(0, .006 * Bq, blur(s.h, 6, 6) - s.h + .002)); col = lerp(col, np.array([.36, .315, .26]), dirt[..., None] * .55)
        # grit, needles, dead grass, leaf scraps
        grime = smooth(.05, .45, perlin(P * 3.7 / Bq + 2, sd + 95) + .25 * low - .05)
        for _ in range(int(area * 330)):
            u, v = s.rand_uv(); 
            
            if rng.random() > .10 + .9 * grime[int(v * H) % H, int(u * H) % H]: continue
            R = rng.uniform(.0012, .0026) * (1 + 1.2 * (rng.random() < .08)); ix, X, Y = s.win(u, v, R * 2.2); m = smooth(1.3, .6, np.hypot(X, Y * rng.uniform(.6, 1.3)) / R + .3 * n2[ix])
            col[ix] = lerp(col[ix], np.array([.13, .11, .095]) * rng.uniform(.5, 2.2), m[..., None] * .9)
        for _ in range(int(area * 26)):
            u, v = s.rand_uv(.02, .98); l = rng.uniform(.018, .06); a = rng.uniform(0, np.pi); k = rng.normal() * 9; ix, X, Y = s.win(u, v, l * .6)
            X, Y = X * np.cos(a) + Y * np.sin(a), -X * np.sin(a) + Y * np.cos(a); d = np.abs(Y - k * X * X) ; w = .0017
            m = smooth(w * 1.7, w * .5, d) * (np.abs(X) < l / 2) * smooth(-.35, .1, n3[ix] + .2); ccol = [np.array([.33, .25, .12]), np.array([.17, .125, .07]), np.array([.21, .23, .10])][rng.integers(3)]
            col[ix] = lerp(col[ix], ccol * rng.uniform(.7, 1.3), m[..., None] * .92)
        s.col = np.clip(col, .02, .97)
        s.rough_map = np.clip(.80 + .12 * patch - .55 * ice, .16, 1)

    def surf(s, u, v):
        H = s.sz; j = int(np.clip(v * H, 1, H - 2)); i = int(u * H) % H; k = max(H // 170, 1)
        J = np.clip(np.arange(j - k, j + k + 1), 0, H - 1); I = np.arange(i - k, i + k + 1) % H
        return s.P[np.ix_(J, I)].mean((0, 1)), norm(s.n[np.ix_(J, I)].mean((0, 1)))

    def save(s, d):
        n = (s.nm * .5 + .5)[..., :2]; o = np.concatenate([n, s.ao[..., None], s.rough_map[..., None]], -1)
        hh = s.h - blur(s.h, 14, 14); a = np.concatenate([np.clip(s.col, 0, 1) ** (1 / 2.2), np.clip(hh / .03 + .5, 0, 1)[..., None]], -1)
        Image.fromarray((np.clip(o, 0, 1) * 255 + .5).astype('u1'), "RGBA").save(f"{d}/{s.name}_n.png")
        Image.fromarray((a * 255 + .5).astype('u1'), "RGBA").save(f"{d}/{s.name}_c.png")

    # -- geometry -----------------------------------------------------------------
    def weights(s, y):
        c = s.c; w = .05 * s.big ** .5 * (.6 if s.name == 'sniper' else 1)
        return smooth(c['waist'] - w, c['waist'] + w, y), smooth(c['neck'] - w * .8, c['neck'] + w * .8, y)

    def shell(s, m, rows, cols):
        H = s.sz; Pn = blur(s.h, H / cols * .28, H / rows * .28)
        vs = np.linspace(0, 1, rows); us = np.linspace(0, 1, cols + 1); vp = np.clip(vs * H - .5, 0, H - 1); j0 = np.floor(vp).astype(int); j1 = np.minimum(j0 + 1, H - 1); f = vp - j0
        L = lambda a: a[j0] * (1 - f) + a[j1] * f
        r, y, nr, ny, ax, az = map(L, (s.r, s.y, s.nr, s.ny, s.ax, s.az)); r[0] = 0; nr[0] = 0; ny[0] = 1
        ii = (us * H).astype(int) % H; hh = Pn[j0][:, ii] * (1 - f)[:, None] + Pn[j1][:, ii] * f[:, None]; hh[0] = hh[0].mean()
        a = (us - .5) * 2 * np.pi; sa, ca = np.sin(a), np.cos(a)
        N = np.stack([nr[:, None] * sa, np.repeat(ny[:, None], cols + 1, 1), -nr[:, None] * ca], -1)
        P = np.stack([r[:, None] * sa + ax[:, None], np.repeat(y[:, None], cols + 1, 1), -r[:, None] * ca + az[:, None]], -1) + N * hh[..., None]
        T = np.stack([np.broadcast_to(ca, hh.shape), 0 * hh, np.broadcast_to(sa, hh.shape)], -1)
        # sink a hem below the ground so slopes never show daylight
        P = np.concatenate([P, P[-1:] * np.array([.93, 1, .93]) - np.array([0, .16 * s.big, 0])]); N = np.concatenate([N, N[-1:]]); T = np.concatenate([T, T[-1:]])
        uv = np.stack(np.broadcast_arrays(us[None], np.append(vs, 1)[:, None]), -1); wt, wh = s.weights(P[..., 1])
        cust = np.stack([wt, wh, 0 * wt, 0 * wt], -1).reshape(-1, 4)
        m.add(P, N, T, uv, grid_idx(rows + 1, cols + 1), SNOW, G_BODY, cust=cust)

    def arm(s, m, side, lod):
        c = s.c['arm']; rng = np.random.default_rng(s.c['seed'] * 7 + (side > 0)); L = c['len']; R = c['r']
        if s.name == 'pitcher' and side < 0: L *= .68
        sx, sy = s.c['sh']; sz = s.c['sec'][-2][4]; O = np.array([side * sx, sy, sz]); el = L * .48
        n = [9, 6, 4, 3][lod]; sides = [7, 5, 3, 3][lod]
        def stick(p0, d, l, r0, r1, n, depth, grp=G_ARMR if side > 0 else G_ARML):
            t = np.linspace(0, 1, n)[:, None]; bend = rng.normal(size=3) * .10 * l; kink = np.cumsum(rng.normal(size=(n, 3)) * .018 * l, 0) * (n > 3)
            p = p0 + d * l * t + bend * t * (1 - t) * 4 * .5 + kink * t ** .5; rad = lerp(r0, r1, t[:, 0] ** .85) * (1 + .10 * rng.normal(size=n)) 
            fore = smooth(el * .78, el * 1.22, np.abs(p[:, 0]) - sx + np.linalg.norm(p[:, 1:] - O[1:], axis=1) * .25)
            cu = np.stack([np.ones(n), np.zeros(n), np.full(n, side), fore], 1)
            tube(m, p, rad, sides if depth == 0 else max(3, sides - 2 * depth), BARK, grp, uvs=(1, 1.6), col=np.full(3, rng.uniform(.8, 1.1)), cust=cu, jitter=.10 if lod == 0 else 0, rng=rng)
            return p, norm(p[-1] - p[-2])
        d = norm(np.array([side, .04 * rng.normal(), .05 * rng.normal()])); st = rng.bit_generator.state
        p, tip = stick(O - d * .10 * s.big, d, L * .80 + .10 * s.big, R * 1.05, R * .55, n, 0)
        forks = c['forks'] if lod < 2 else (2 if lod == 2 else 0); rng = np.random.default_rng(s.c['seed'] * 13 + (side > 0))
        end = p[-1]; base = O + np.array([side * L * .8, 0, 0])
        for k in range(forks):                        # splayed twig fingers
            a = (k / max(forks - 1, 1) - .5) * 1.7 + rng.normal() * .12; dd = norm(tip + np.array([0, np.sin(a), .55 * np.cos(k * 2.4) * abs(np.sin(a)) + .1 * rng.normal()])); l = L * rng.uniform(.17, .28)
            q, tq = stick(end - tip * .012, dd, l, R * .52, R * .20, 5 if lod == 0 else 3, 1)
            if lod == 0 and rng.random() < .75:
                stick(q[2], norm(tq + rng.normal(size=3) * .55), l * .5, R * .27, R * .13, 3, 2)
        if lod < 2:
            for k in range(2 + (s.name in ('brute', 'king'))):
                f = rng.uniform(.35, .8); q0 = p[int(f * (len(p) - 1))]; stick(q0, norm(tip + rng.normal(size=3) * .9), L * rng.uniform(.10, .22), R * .42, R * .14, 4 if lod == 0 else 3, 1)
        # packed snow plug where the branch enters the body
        if lod < 2:
            ang = .5 + side * .25; hp = O + d * (-.02 * s.big)
            v, f = ico(2 if lod == 0 else 1); q = v * (1 + .25 * perlin(v * 2.2 + side * 5, 7)[:, None]) * np.array([.55, 1, 1]) * R * 2.6 
            m.add(q + hp, v, np.cross(v, [0.1, 1, .2]), v[:, :2], f, LOOSE, G_BODY, ao=.9, cust=(1, 0, 0, 0))
        # snowball held between the fingers, scaled by the shader about its centre
        bc = O + np.array([side * L * 1.02, 0, 0]); 
        if lod < 3:
            v, f = ico([2, 1, 0][lod]); q = v * (1 + .16 * perlin(v * 1.7 + 3, 3) + .10 * perlin(v * 4 + 3, 4))[:, None]
            m.add(np.repeat(bc[None], len(v), 0), v, np.cross(v, [0.1, 1, .2]), v[:, :2], f, LOOSE, G_BALLR if side > 0 else G_BALLL, cust=(1, 0, side, 1), col=q * .25 + .5)
        s.hands[side] = bc

    def face(s, m, lod):
        er = s.c['eye'][2]; sub = [2, 1, 0, 0][lod]; hr = s.c['sec'][-1][1]; H = (1, 1, 0, 0); sd = s.c['seed']
        for k, (u, v) in enumerate(s.eyes):
            p, n = s.surf(u, v); n = norm(n * [1, .3, 1]); lump(m, p + n * er * .16, er * [.98, 1.06][k], sd + k, sub, COAL, G_HEAD, n, sz=.72, cust=H, cuts=11, ao=.85)
        if lod < 3:                                       # crooked coal grin; extra = -1..1 position for the shader's mouth curve
            nm = {'king': 9, 'brute': 7, 'sniper': 5}.get(s.name, 6)
            for k in range(nm):
                t = (k / (nm - 1) - .5) * 2; r2 = np.random.default_rng(sd * 3 + k); w = .62 if s.name != 'brute' else .8
                u = .5 + t * w / (2 * np.pi) + r2.normal() * .004; hy, hry = s.c['sec'][-1][0], s.c['sec'][-1][2]; v = s.vy(hy - hry * (.50 - .13 * t * t) + r2.normal() * .003)
                p, n = s.surf(u, v); lump(m, p + n * er * .10, er * r2.uniform(.42, .62), sd * 5 + k, max(sub - 1, 0), COAL, G_MOUTH, n, cust=(1, 1, 0, t), cuts=8, ao=.8)
        if lod < 2:                                       # twig brows, angled in
            for sg, (u, v) in zip((-1, 1), s.eyes):
                a, n1 = s.surf(u - sg * .030, v - er * .98 / s.S * 1.0); b, n2 = s.surf(u + sg * .050, v - er * 1.95 / s.S); mid = (a + b) / 2 + n1 * er * .32
                tube(m, np.array([a + n1 * er * .16, mid, b + n2 * er * .20]), [er * .16, er * .17, er * .09], 5 if lod == 0 else 3, BARK, G_BROW, uvs=(1, 1.6), cust=H, col=(.8, .8, .8))
        kind, l, r = s.c['nose']; p, n = s.surf(*s.noseuv); n = norm(n * [1, .25, 1] + np.array([0, .02, 0])); s.nosepos = p
        nn, sides = [(15, 12), (7, 7), (3, 4), (2, 3)][lod]; t = np.linspace(0, 1, nn); rg = np.random.default_rng(sd + 5)
        path = p - n * r * 1.1 + n * l * t[:, None] * 1.0 + np.stack([.05 * l * np.sin(t * 2.4) * rg.normal(), -.07 * l * t ** 2 * (kind == "carrot"), 0 * t], 1)
        if kind == "carrot":
            rad = r * (np.clip(1 - t, 0, 1) ** .62 * .93 + .07) * (1 + .055 * np.sin(t * 41 + sd) + .04 * rg.normal(size=nn)) if lod < 2 else r * (1 - t * .93)
            tube(m, path, rad, sides, CARROT, G_NOSE, uvs=(1, 1 / l), cust=H, col=lerp(np.array([1, 1, 1]), np.array([1.05, .9, .8]), t[:, None]))
            if lod == 0:
                for _ in range(9):                        # root hairs
                    k = rg.uniform(.25, .98); i = int(k * (nn - 1)); d = norm(rg.normal(size=3) + n * .6 - n * np.dot(rg.normal(size=3), n)); q = path[i] + d * rad[i] * .8
                    tube(m, np.array([q, q + d * .009 + n * .004, q + d * .016 + n * .013 + [0, -.004, 0]]), [.0009, .0006, .0002], 3, CARROT, G_NOSE, cust=H, col=(.75, .55, .4), cap=False)
        else:
            rad = r * (1 - t) ** .8 * (1 + .10 * np.sin(t * 19 + sd) * (1 - t)) + r * .02
            tube(m, path, rad, sides, ICE, G_NOSE, uvs=(1, 1.2 / l), cust=H)

    def dressing(s, m, lod):
        if lod < 3:                                       # stone buttons
            c = s.c; y0, y1 = c['sec'][-2][0] + c['sec'][-2][2] * .52, c['sec'][-2][0] - c['sec'][-2][2] * .62
            if s.name == 'sniper': y1 = .72
            for k in range(c['buttons']):
                rg = np.random.default_rng(c['seed'] * 11 + k); y = lerp(y0, y1, k / (c['buttons'] - 1)); p, n = s.surf(.5 + rg.normal() * .006, s.vy(y)); r = rg.uniform(.021, .030) * s.big ** .7
                lump(m, p + n * r * .15, r, c['seed'] + 40 + k, [1, 1, 0][lod], STONE if s.name != 'king' else ICE, G_BUTTON, n, sz=.55, facet=.12, cuts=3, cust=(1, 0, 0, 0), col=np.array([1, .97, .93]) * rg.uniform(.7, 1.3), ao=.85)
        if lod < 2:                                       # half-buried twigs and dead leaves
            rg = np.random.default_rng(s.c['seed'] * 17)
            for k in range(7 if lod == 0 else 4):
                u, v = rg.random(), np.interp(rg.random(), s.cdf, np.linspace(0, 1, s.sz)); v = min(v, .97); p, n = s.surf(u, v); wt, wh = s.weights(p[1]); cu = (wt, wh, 0, 0); t = norm(np.cross(n, rg.normal(size=3))); l = rg.uniform(.05, .13) * s.big ** .5
                tube(m, np.array([p - n * .006, p + t * l * .5 + n * .012, p + t * l + n * rg.uniform(.012, .05)]), [.0032, .003, .0014], 4 if lod == 0 else 3, BARK, G_XA if k % 2 else G_XB, uvs=(1, 1.6), cust=cu)
            for k in range(9 if lod == 0 else 5):
                u, v = rg.random(), np.interp(rg.random(), s.cdf, np.linspace(0, 1, s.sz)); v = min(v, .97); p, n = s.surf(u, v); wt, wh = s.weights(p[1]); t = norm(np.cross(n, rg.normal(size=3))); b = np.cross(n, t); l = rg.uniform(.022, .042)
                g = np.linspace(-1, 1, 4); w = np.array([.12, .8, .95, .05]) * .52; q = []; uv = []; nn = []
                for a, ww in zip(g, w):
                    for e in (-1, 0, 1): q.append(p + t * a * l + b * e * ww * l + n * (.003 + .30 * l * (abs(e) * .5 + a * a * .5) * rg.uniform(.7, 1.3))); uv.append((a * .5 + .5, e * ww * .9 + .5)); nn.append(n + b * e * -.5 + t * a * -.4)
                gi = grid_idx(4, 3); gi = np.concatenate([gi, gi[:, ::-1]])
                m.add(q, nn, np.repeat(t[None], 12, 0), uv, gi, LEAF, G_XB if k % 2 else G_XA, cust=(wt, wh, 0, 0), col=np.array([1, .85, .7]) * rg.uniform(.6, 1.2))

    def scarf(s, m, lod):
        c = s.c; ny = c['neck']; j = np.argmin(np.abs(s.y - ny)); rn = s.r[j] + .012; cx, cz = s.ax[j], s.az[j]; n, sd = [(32, 8), (18, 5), (9, 4), (7, 3)][lod]; w = .052 * s.big ** .5
        a = np.linspace(0, 2 * np.pi, n + 1); rg = np.random.default_rng(3)
        th = w * .46; e = np.linspace(0, 2 * np.pi, sd + 1); P = []; N = []; UV = []; T = []
        for i, q in enumerate(a):
            d = np.array([np.sin(q), 0, -np.cos(q)]); yo = .013 * np.sin(q * 2 + 1) + .010 * np.sin(q * 5) - .02 * np.cos(q)
            for f in e:
                bul = 1 + .10 * np.sin(q * 7 + f * 2); o = d * np.cos(f) * th * bul + np.array([0, np.sin(f) * w * bul, 0]); P.append(np.array([cx, ny + yo, cz]) + d * (rn + th * .55) + o); N.append(d * np.cos(f) / th + np.array([0, np.sin(f) / w, 0])); UV.append((q * rn / .10, f / (2 * np.pi) * 2.4)); T.append([np.cos(q), 0, np.sin(q)])
        m.add(P, N, T, UV, grid_idx(n + 1, sd + 1), KNIT, G_SCARF, cust=(1, .45, 0, 0))
        if lod == 3: return
        for tl, u0, seed in ((.34, .555, 1), (.27, .60, 2)):           # two hanging tails that follow the chest
            tl *= s.big ** .5; k = [14, 7, 3][lod]; vs = np.linspace(s.vy(ny + .005), s.vy(ny) + tl / s.S, k); cs = 5 if lod == 0 else 3; hw = .052 * s.big ** .5; P = []; N = []; UV = []; T = []; E = []
            for i, v in enumerate(vs):
                p, nn = s.surf(u0 + .006 * np.sin(i * .5 + seed), v); nn = norm(s.N[int(np.clip(v * s.sz, 0, s.sz - 1)), int(u0 * s.sz)] * .8 + nn * .2); tt = norm(np.cross([0, 1, 0], nn)) ; f = i / (k - 1)
                for q in np.linspace(-1, 1, cs): P.append(p + nn * (.018 + .012 * (1 - q * q) + .010 * np.sin(i * .9 + seed) + (.02 if i == 0 else 0)) + tt * q * hw * (1 - .1 * f)); N.append(nn - tt * q * -.35); UV.append((q * .5 * hw * 2 / .10, f * tl / .10)); T.append(tt); E.append((1, 0, 0, f))
            g = grid_idx(k, cs); m.add(P, N, T, UV, np.concatenate([g, g[:, ::-1]]), KNIT, G_SCARF, cust=np.array(E))
            if lod == 0:
                for q in np.linspace(-.95, .95, 9):        # fringe
                    pp = np.array(P[-cs:]); b = pp[0] * (1 - (q + 1) / 2) + pp[-1] * (q + 1) / 2; nn = N[-3]
                    tube(m, np.array([b, b + [rg.normal() * .004, -.02, 0] + np.array(nn) * .003, b + [rg.normal() * .008, -.042, 0]]), [.0032, .0030, .002], 4, KNIT, G_SCARF, uvs=(.3, 8), cust=(1, 0, 0, 1))

    def king_ice(s, m, lod):
        """breakable plates of ice frozen onto the body, and an icicle beard"""
        rg = np.random.default_rng(5); sec = s.c['sec']; k = 0
        for (uc, yc, wu, hh) in ((.5, sec[1][0] + .02, .21, .78), (.29, sec[1][0] + .1, .17, .74), (.71, sec[1][0] + .1, .17, .74), (.43, sec[0][0] + .12, .155, .86), (.60, sec[0][0] + .10, .155, .92), (.0, sec[1][0], .24, .8)):
            nu, nv = [(12, 10), (7, 6), (4, 4), (3, 3)][lod]; pol = rg.uniform(.58, 1.0, 9); CC = []; P = []; UV = []; Np = []; T = []
            for j in range(nv):
                for i in range(nu):
                    a = (i / (nu - 1) - .5) * 2; b = (j / (nv - 1) - .5) * 2; rad = max(abs(a), abs(b)); an = np.arctan2(b, a); pr = np.interp((an + np.pi) / (2 * np.pi) * 8, range(9), np.append(pol[:8], pol[0])); q = 1 / max(1, np.hypot(a, b) / pr) if rad > 0 else 1
                    a2, b2 = a * q, b * q; u = (uc + a2 * wu / 2) % 1; v = s.vy(yc - b2 * hh / 2); jj = int(np.clip(v * s.sz, 0, s.sz - 1)); ii = int(u * s.sz) % s.sz
                    edge = smooth(1.0, .80, max(abs(a), abs(b))); Lh = blur_cached(s)[jj, ii]; p = s.P[jj, ii] + s.N[jj, ii] * (Lh - s.h[jj, ii] - .03 + edge * (.10 + .02 * rg.normal()))
                    P.append(p); Np.append(s.N[jj, ii]); UV.append((a2 * wu * 3.0 + uc * 3, b2 * hh * .7)); T.append(s.T[jj, ii])
            P = np.array(P); idx = grid_idx(nv, nu); fl, fn = face_normals_flat(P, idx); jx = idx.ravel(); N = norm(fn * .65 + np.array(Np)[jx] * .35); cw = (1, 0, 0, 0) if yc > 1.6 else (0, 0, 0, 0)
            if (fn * np.array(Np)[jx]).sum(-1).mean() < 0: N = norm(-fn * .65 + np.array(Np)[jx] * .35)
            m.add(fl, N, np.array(T)[jx], np.array(UV)[jx], np.arange(len(jx)), ICE, G_PLATE + k, col=np.repeat(np.array(CC)[jx][:, None], 3, 1), cust=cw); k += 1
        hy, hr, hry = sec[2][0], sec[2][1], sec[2][2]
        for i in range([15, 9, 5, 0][lod]):                 # beard
            t = (i / ([15, 9, 5, 1][lod] - 1) - .5) * 2; u = .5 + t * .16; p, n = s.surf(u, s.vy(hy - hry * (.62 - .34 * t * t))); l = (.34 - .16 * abs(t)) * rg.uniform(.7, 1.2); r = .030 * rg.uniform(.8, 1.3)
            q = np.linspace(0, 1, [6, 4, 2, 2][lod])[:, None]; tube(m, p - n * .03 + q * np.array([0, -l, 0]) + n * q * .06, r * (1 - q[:, 0]) ** .8 + .002, [7, 5, 3, 3][lod], ICE, G_HEAD, uvs=(1, 3), cust=(1, 1, 0, 0))

    def build(s):
        lods = []; s.hands = {}
        for lod, (rows, cols) in enumerate([(64, 58), (32, 30), (17, 16), (11, 10)]):
            if s.name == 'sniper': rows = int(rows * 1.3); cols = int(cols * .8)
            if s.name == 'king': rows = int(rows * 1.35); cols = int(cols * 1.35)
            m = Mesh(); s.shell(m, rows, cols); s.arm(m, 1, lod); s.arm(m, -1, lod); s.face(m, lod); s.dressing(m, lod)
            if s.c['scarf']: s.scarf(m, lod)
            if s.name == 'king': s.king_ice(m, lod)
            lods.append(m)
        return lods

_bc = {}
def blur_cached(s):
    if s.name not in _bc: _bc[s.name] = blur(s.h, 26, 26)
    return _bc[s.name]

if __name__ == "__main__":
    ph, out, tex = sys.argv[1:4]; names = sys.argv[4].split(",") if len(sys.argv) > 4 and sys.argv[4] != "all" else list(KINDS); size = int(sys.argv[5]) if len(sys.argv) > 5 else 1024
    info = {}
    for n in names:
        s = Sculpt(n, KINDS[n], ph, size); s.save(tex); L = s.build(); write_meshes(f"{out}/{n}.bin", {n: L}); c = KINDS[n]; L0 = c['arm']['len']
        top, _ = s.surf(.5, .004)
        info[n] = dict(waist=c['waist'], neck=c['neck'], shoulder=[c['sh'][0], c['sh'][1], c['sec'][-2][4]], armR=L0, armL=L0 * (.68 if n == 'pitcher' else 1),
            head=[c['sec'][-1][3], c['sec'][-1][0], c['sec'][-1][4]], head_r=c['sec'][-1][1], torso=[c['sec'][-2][3], c['sec'][-2][0], c['sec'][-2][4]], torso_r=c['sec'][-2][1], base=[0, c['sec'][0][0], c['sec'][0][4]], base_r=c['sec'][0][1], top=float(s.y[0]), secs=[list(k) for k in c['sec']], nose=[float(x) for x in s.nosepos])
        print(n, [m.tris() for m in L], "S=%.2f" % s.S, flush=True)
        json.dump(info[n], open(f"{out}/{n}.json", "w"))
