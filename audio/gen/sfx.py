"""Every one-shot sound effect. Usage: sfx.py [name-prefix ...]"""
import sys
from dsp import *

REG = {}
def sound(name, count=6, level=-18.0, stereo=False, **kw):
    def deco(fn): REG[name] = (fn, count, level, stereo, kw); return fn
    return deco


# ================================================================== snow
def powder(dur, r, bright=2500, tail=0.35, fall=1.0):
    """Loose snow thrown out by an impact: a soft air burst, then grains raining down."""
    n = n_(dur)
    b = colored(n, r, -3) * np.exp(-t_(dur) / (0.028 + 0.02 * r.random())); b = svf(b, 300 + bright * 1.6 * np.exp(-t_(dur) / 0.03), 0.6)
    g = grains(dur, r, lambda t: 900 * np.exp(-t / tail) * min(1, t / 0.02), bright, 0.6, (0.0003, 0.002), 1.8, 0.8, lambda t: np.exp(-t / tail))
    return 0.9 * b + 0.13 * fall * g


def compress(dur, r, f=1800, dens=2600, shape=None, squeak=0.0, sq=900, tau=(0.0005, 0.005)):
    """Snow crushed under load: fracture grains follow the load rate, optional stick-slip squeak of cold snow."""
    shape = shape or (lambda t: np.sin(np.pi * min(max(t / dur, 0), 1)) ** 0.7)
    n = n_(dur); g = grains(dur, r, lambda t: dens * shape(t), f, 0.6, tau, 1.5, 0.65, shape)
    e = np.array([shape(t) for t in np.linspace(0, dur, 256)]); e = np.interp(np.arange(n), np.linspace(0, n, 256), e)
    hiss = lp(hp(white(n, r), 350), f * 1.5) * e * 0.35 * (1 + 0.5 * smooth_rand(n, r, 40)).clip(0)
    y = g + hiss
    if squeak:
        rate = sq * (1 + 0.10 * smooth_rand(n, r, 14)) * (0.85 + 0.3 * np.linspace(0, 1, n) ** 1.5)
        s = glottal(rate, r, 0.35, 0.06, 0.4) * e ** 2 * (0.5 + 0.5 * smooth_rand(n, r, 25)).clip(0)
        s = formants(s, [(sq * 1.0, 300, 0), (sq * 2.3, 500, -4), (sq * 4.1, 900, -9)]); y = y / rms(y) + squeak * s / rms(s)
    return y / rms(y) * 0.1


@sound("snow/scoop", 8, -20)
def scoop(i, r):
    d = r.uniform(.42, .6)
    sh = lambda t: (1 - np.exp(-t / .05)) * np.exp(-((t - .17) / .2) ** 2) * (1 + .6 * np.exp(-((t - .30) / .05) ** 2))
    y = compress(d, r, r.uniform(1500, 2300), 3200, sh)
    drag = colored(n_(d), r, -4); drag = svf(drag, 500 + 900 * np.sin(np.pi * np.linspace(0, 1, n_(d))) ** 2, .7) * env([(0, 0), (.06, 1), (d * .6, .7), (d, 0)], n_(d))
    y += 0.06 * drag; add(y, thump(.12, 150, 90, .025, r), .005, .13); return y


@sound("snow/pack", 8, -20)
def pack(i, r):
    d = r.uniform(.2, .32); k = i / 7
    sh = lambda t: min(1, t / .03) * np.exp(-max(t - .06, 0) / (d * .33))
    y = compress(d, r, 1700 + 900 * k, 4200, sh, 0.55 + .3 * k, r.uniform(620, 900) * (1 + .35 * k)); add(y, thump(.1, 190, 120, .02, r), .0, .09); return y


@sound("snow/pack_done", 4, -20)
def pack_done(i, r):  # firm final pat
    y = compress(.22, r, 1500, 3000, lambda t: np.exp(-t / .03)); add(y, thump(.16, 210 + 20 * i, 130, .035, r), .002, .28); return y


@sound("foot/deep", 8, -24)
def foot_deep(i, r):
    d = r.uniform(.46, .6); a = r.uniform(.17, .23)
    y = compress(d, r, r.uniform(1000, 1500), 2600, lambda t: np.exp(-((t - .07) / .055) ** 2) + .75 * np.exp(-((t - a) / .07) ** 2), .22, r.uniform(330, 470))
    y = lp(y, 4200, 1); add(y, thump(.2, 105, 62, .05, r), .02, .2); return y + 0.25 * powder(d, r, 1300, .15)


@sound("foot/packed", 8, -24)
def foot_packed(i, r):
    d = .34; a = r.uniform(.10, .14)
    y = compress(d, r, r.uniform(1900, 2700), 3600, lambda t: np.exp(-((t - .035) / .025) ** 2) + .7 * np.exp(-((t - a) / .035) ** 2), .5, r.uniform(560, 760))
    add(y, thump(.14, 140, 85, .028, r), .012, .22); return y


@sound("foot/cobble", 8, -24)
def foot_cobble(i, r):
    d = .3; n = n_(d); ex = strike(1.6, r, .6)
    f = np.array([128, 240, 410, 690, 1120, 1900]) * r.uniform(.92, 1.08, 6)
    heel = hit_body(ex, modal(d, f, [.03, .022, .016, .011, .007, .005], [1, .8, .6, .5, .35, .25]))
    y = np.zeros(n); add(y, heel / np.abs(heel).max(), .004, .5); add(y, lp(heel, 1500) / np.abs(heel).max(), r.uniform(.07, .1), .25)
    y += .12 * grains(d, r, lambda t: 900 * np.exp(-((t - .06) / .05) ** 2), 4200, .4, (.0003, .0015), 1.6, .7)    # grit and thin snow
    return y + .3 * compress(d, r, 2300, 1500, lambda t: np.exp(-((t - .03) / .03) ** 2))


@sound("foot/land", 4, -18)
def land(i, r):
    y = compress(.6, r, 1300, 4200, lambda t: np.exp(-t / .07) * min(1, t / .008)); add(y, thump(.3, 95, 48, .08, r), .0, .5); return y + .5 * powder(.6, r, 1500, .2)


# ================================================================== air
def whoosh(dur, r, peak_at, f0, f1, q=1.1, width=.09, lumps=0.0, lump_rate=20, tilt=-3):
    n = n_(dur); t = t_(dur); v = np.exp(-((t - peak_at) / np.where(t < peak_at, width * 1.5, width)) ** 2)   # speed profile
    x = colored(n, r, tilt); y = svf(x, f0 + (f1 - f0) * v, q, "band") + .5 * svf(colored(n, r, tilt), (f0 + (f1 - f0) * v) * 2.1, q * .8, "band")
    am = 1 + lumps * np.sin(2 * np.pi * lump_rate * t + 6 * r.random()) + .25 * smooth_rand(n, r, 45)
    return y * v ** 1.8 * am.clip(0)


@sound("throw/whoosh", 8, -22)
def throw(i, r):
    d = .36; p = r.uniform(.13, .17); y = whoosh(d, r, p, 240, r.uniform(1100, 1700), 1.0, .06)
    sl = bp(white(n_(d), r), 1800, 6500) * np.exp(-((t_(d) - p + .03) / .04) ** 2) * (.6 + .5 * smooth_rand(n_(d), r, 60)).clip(0)   # sleeve
    y = y / rms(y) + .22 * sl / rms(sl); return y + .5 * grains(d, r, lambda t: 260 * (t > p), 3000, .5, (.0003, .001), 1.8, .8, lambda t: np.exp(-(t - p) / .06))


@sound("throw/heavy", 5, -19)
def throw_heavy(i, r): return whoosh(.6, r, .24, 110, r.uniform(420, 600), .9, .11, .2, 11, -4) + .02 * thump(.6, 80, 50, .2)


@sound("throw/near_miss", 8, -17)
def near_miss(i, r):
    d = .5; p = .19; t = t_(d); v = r.uniform(20, 28); b = r.uniform(.35, .7)          # passes b metres from the ear at v m/s
    x = v * (t - p); dist = np.hypot(x, b); dop = 1 / (1 + (x / dist) * v / 343)
    spin = r.uniform(17, 34); n = len(t); f = r.uniform(900, 1500) * dop ** 2.2
    lump = (.55 + .45 * np.sin(2 * np.pi * spin * np.cumsum(dop) / SR) ** 2) * (1 + .3 * smooth_rand(n, r, 80)).clip(0)
    y = svf(white(n, r), f, 1.6, "band") + .5 * svf(white(n, r), f * 2.4, 2.0, "band") + 1.4 * svf(white(n, r), 260 * dop, .8, "band")
    return y * lump * (b / dist) ** 1.35


@sound("throw/near_miss_big", 4, -15)
def near_miss_big(i, r): return whoosh(.75, r, .3, 90, r.uniform(420, 560), .9, .1, .5, r.uniform(8, 12), -4)


# ================================================================== snowball impacts
def splat(d, r, size=1.0, bright=1.0, crack=.5):
    y = np.zeros(n_(d)); pw = powder(d, r, 2300 * bright, .16 * size); y += pw / np.abs(pw).max() * .8
    add(y, thump(.2 * size, 230 / size, 95 / size, .022 * size, r), 0, .8)
    c = grains(.05, r, 9000, 2600 * bright, .5, (.0003, .003), 1.4, .7, lambda t: np.exp(-t / .012)); add(y, c / np.abs(c).max(), 0, crack); return y


@sound("impact/snow", 8, -19)
def imp_snow(i, r):
    y = splat(.45, r, r.uniform(1, 1.3), .55, .25); return lp(y, 3800, 1) + .10 * compress(.45, r, 1100, 1500, lambda t: np.exp(-t / .05)) / .1


@sound("impact/brick", 8, -17)
def imp_brick(i, r):
    y = splat(.6, r, .9, 1.25, .9); add(y, hit_body(strike(2.2, r), modal(.12, [310, 720, 1300, 2300], [.012, .008, .006, .004], [1, .7, .5, .3])), 0, .035)
    fall = grains(.6, r, lambda t: 420 * np.exp(-((t - .28) / .12) ** 2), 1700, .5, (.0005, .003), 1.5, .8); return y + .10 * fall


def sheet(r, f0, count, dur, t0, bright=.8, spread=.5):
    """Thin steel panel: dense inharmonic modes, highs die sooner."""
    k = np.sort(r.random(count) ** .8) * 16 + 1; f = f0 * k ** 1.12; tau = t0 * (f0 / f) ** spread * r.uniform(.6, 1.4, count); a = r.uniform(.3, 1, count) / k ** (1 - bright)
    return modal(dur, f, tau, a, r, True)


@sound("impact/metal", 8, -17)
def imp_metal(i, r):
    d = .9; b = sheet(r, r.uniform(190, 330), 44, d, r.uniform(.07, .16), 1.0, .3); m = hit_body(strike(.4, r), b); y = .75 * m / np.abs(m).max(); s = splat(d, r, .9, 1.1, .6); return y + .65 * s


@sound("impact/glass", 6, -17)
def imp_glass(i, r):
    d = .8; f = r.uniform(170, 240) * np.array([1, 1.62, 2.31, 3.4, 4.9, 6.8, 9.7, 13.1]) * r.uniform(.96, 1.04, 8)
    m = hit_body(strike(.8, r), modal(d, f, [.05, .06, .05, .045, .035, .03, .02, .014], [1, .9, .7, .6, .5, .42, .3, .2], r, True)); y = .8 * m / np.abs(m).max()
    rt = np.zeros(n_(d)); t0 = .02                                                      # pane rattling in its frame
    for k in range(9):
        add(rt, modal(.05, [2700 * r.uniform(.9, 1.1), 4300 * r.uniform(.9, 1.1)], [.008, .005], [1, .7]), t0, .75 ** k); t0 += .021 * .93 ** k
    return y + .10 * rt + .6 * splat(d, r, .9, 1.0, .5)


@sound("impact/wood", 8, -17)
def imp_wood(i, r):
    d = .5; f0 = r.uniform(150, 260); f = f0 * np.array([1, 1.9, 2.75, 4.1, 5.6, 8.3]) * r.uniform(.95, 1.05, 6)
    m = hit_body(strike(.9, r), modal(d, f, [.045, .033, .024, .016, .010, .006], [1, .8, .7, .5, .35, .2])); return .95 * m / np.abs(m).max() + .6 * splat(d, r, .9, .95, .6)


def shards(d, r, count, spread, lo=1800, hi=8500, t0=.03):
    y = np.zeros(n_(d))
    for k in range(count):
        at = r.exponential(spread); f = lo * (hi / lo) ** r.random(); parts = f * np.array([1, 1.47, 2.09, 2.56]) * r.uniform(.97, 1.03, 4); g = r.uniform(.15, 1) * np.exp(-at / (spread * 2.2)) * (2500 / f) ** .25
        for b in range(r.integers(1, 4)):       # each shard bounces
            if at < d - .01: add(y, modal(min(.8, d - at), parts, t0 * r.uniform(.4, 1.6) * (3000 / f) ** .5 * np.array([1, .7, .5, .3]), [1, .6, .5, .3], r, True), at, g)
            at += r.uniform(.03, .11); g *= .45
    return y


@sound("impact/ice", 8, -17)
def imp_ice(i, r):
    d = .6; y = .5 * splat(d, r, .8, 1.5, 1.0); c = grains(.03, r, 6000, 4500, .4, (.0003, .003), 1.2, .5, lambda t: np.exp(-t / .006)); add(y, c / np.abs(c).max(), 0, .7)
    k = hit_body(strike(.8, r), modal(d, r.uniform(700, 1000) * np.array([1, 1.7, 2.6, 4.2, 6.1]), [.03, .025, .018, .012, .008], [1, .8, .7, .5, .4])); s = shards(d, r, 7, .05); return y + .5 * k / np.abs(k).max() + .25 * s / np.abs(s).max()


@sound("impact/ice_shatter", 6, -15)
def shatter(i, r):
    d = 1.5; y = np.zeros(n_(d)); c = grains(.05, r, 9000, 3800, .5, (.0004, .005), 1.2, .5, lambda t: np.exp(-t / .012)); add(y, c / np.abs(c).max(), 0, .9); add(y, thump(.12, 320, 160, .02), 0, .5)
    s = shards(d, r, 46, .14, 1500, 9500, .05); return y + .75 * s / np.abs(s).max() + .12 * grains(d, r, lambda t: 700 * np.exp(-t / .3), 5200, .4, (.0003, .002), 1.5, .5, lambda t: np.exp(-t / .3))


@sound("impact/body", 8, -17)
def imp_body(i, r):
    d = .45; y = np.zeros(n_(d)); add(y, thump(.3, 175, r.uniform(74, 92), .036), 0, .7); add(y, lp(strike(5, r, .8), 1400), 0, .5)
    cl = bp(white(n_(d), r), 900, 5200) * env([(0, 0), (.004, 1), (.05, .25), (.16, .12), (d, 0)], n_(d)) * (1 + .7 * smooth_rand(n_(d), r, 90)).clip(0); return y + .2 * cl + .75 * splat(d, r, 1.0, .9, .5)


@sound("impact/head", 5, -16)
def imp_head(i, r):   # what the victim hears: close, muffled, snow in the ears
    d = .55; y = np.zeros(n_(d)); add(y, thump(.3, 190, 92, .05), 0, 1); y += .9 * lp(splat(d, r, 1.2, .9, .8), 2600, 1); return y + .25 * compress(d, r, 900, 2200, lambda t: np.exp(-t / .09)) / .1 * .4


@sound("impact/snowman", 8, -16)
def imp_snowman(i, r):
    d = .6; y = np.zeros(n_(d)); add(y, thump(.35, 125, r.uniform(52, 66), .06), 0, 1); y += .55 * compress(d, r, 1100, 5200, lambda t: np.exp(-t / .045) * min(1, t / .002), .12, 420) / .1 * .35; return y + .6 * splat(d, r, 1.35, .6, .55)


@sound("impact/snowman_head", 5, -15)
def imp_snowman_head(i, r):
    y = imp_snowman(i, r); d = len(y) / SR; c = grains(d, r, lambda t: 5000 * np.exp(-t / .02), 1900, .4, (.001, .006), 1.2, .4, lambda t: np.exp(-t / .02)); return y + .9 * c / np.abs(c).max()


LID = np.array([1, 1.73, 2.33, 3.91, 4.11, 6.3, 6.71, 8.05, 9.4, 11.8, 13.9, 16.2, 19.4, 23.1, 27.0, 31.5])
def lid(r, d, f0, t0, bright, exc_ms):
    """Galvanised dustbin lid: split-degenerate plate modes that beat, damped by the strap."""
    f = np.concatenate([f0 * LID * r.uniform(.985, 1.0, 16), f0 * LID * r.uniform(1.0, 1.02, 16)]); tau = t0 * (f0 / f) ** .38 * r.uniform(.7, 1.3, 32)
    a = np.r_[1 / LID ** (1 - bright), .8 / LID ** (1 - bright)] * r.uniform(.4, 1, 32); m = hit_body(strike(exc_ms, r), modal(d, f, tau, a, r, True, .02, .02)); return m / np.abs(m).max()


@sound("shield/clang", 8, -16)
def clang(i, r): return .8 * lid(r, 1.1, r.uniform(205, 235), .34, .95, .55) + .6 * splat(1.1, r, 1.0, 1.0, .5) + .25 * np.pad(thump(.2, 160, 100, .03), (0, n_(1.1) - n_(.2)))


@sound("shield/ring", 6, -16)
def ring(i, r):   # a deliberate swing: brighter, longer
    y = .85 * lid(r, 1.8, r.uniform(255, 290), .75, 1.05, .33) + .35 * splat(1.8, r, .8, 1.4, .7); w = whoosh(.4, r, .1, 300, 1500, 1, .06); add(y, w / np.abs(w).max(), 0, .25); return y


@sound("shield/wood", 6, -16)
def sh_wood(i, r):
    f = r.uniform(125, 150) * np.array([1, 1.7, 2.4, 3.3, 4.6, 6.5]); m = hit_body(strike(1.2, r), modal(.6, f, [.07, .05, .035, .022, .013, .008], [1, .9, .7, .5, .35, .2])); return .95 * m / np.abs(m).max() + .55 * splat(.6, r, 1, .9, .5)


@sound("shield/ice", 6, -16)
def sh_ice(i, r):
    f = r.uniform(420, 520) * np.array([1, 1.63, 2.4, 3.7, 5.2, 7.4]); m = hit_body(strike(.6, r), modal(.7, f, [.12, .09, .07, .045, .03, .018], [1, .8, .7, .5, .4, .25], r, True)); return .8 * m / np.abs(m).max() + .5 * np.pad(splat(.6, r, .8, 1.4, .9), (0, n_(.7) - n_(.6)))


@sound("shield/crack", 4, -16)
def sh_crack(i, r): return .6 * lid(r, .7, 190, .1, .6, 3) + .5 * grains(.7, r, lambda t: 4000 * np.exp(-t / .06), 2300, .5, (.0005, .004), 1.3, .5, lambda t: np.exp(-t / .08)) / 6


@sound("impact/explosion", 5, -12)
def explosion(i, r):
    d = 2.6; n = n_(d); t = t_(d); y = .62 * thump(d, 125, 38, .22, glide=.06)
    b = svf(colored(n, r, -3), 180 + 6500 * np.exp(-t / .09), .6) * np.exp(-t / .16) * np.minimum(1, t / .002); y += 1.0 * b
    roll = svf(colored(n, r, -5), 160 + 500 * np.exp(-t / .5), .7) * env([(0, 0), (.05, 1), (.4, .6), (1.4, .15), (d, 0)], n); y = sat(y + .3 * roll, 1.5)
    dbr = grains(d, r, lambda t: 1500 * (np.exp(-((t - .55) / .35) ** 2) + .4 * np.exp(-((t - 1.2) / .4) ** 2)), 1900, .6, (.0004, .003), 1.6, .8); add(y, dbr / np.abs(dbr).max(), 0, .3)
    for k in range(9): add(y, lp(splat(.4, r, 1.3, .5, .3), 1800), r.uniform(.35, 1.7), r.uniform(.05, .16))
    return y


# ================================================================== snowmen
def growl_voice(f0, r, table, rough=.5, breath=.25, jit=.05):
    n = len(f0); sub = 1 + rough * np.sign(np.sin(np.pi * np.cumsum(f0) / SR)) * .5; g = glottal(f0, r, .55, jit, .22) * sub
    nz = lp(white(n, r), 5000) * (.4 + .6 * np.abs(glottal(f0, r, .5, jit, .2)).clip(0, 1)); x = g + breath * nz; y = formants(x, table); y = y / (rms(y) + 1e-9) * .22
    return sat(y + .25 * formants(sat(y, 5), [(420, 260, 0), (1100, 500, -4)]), 1.6)


def icy(y, r, amount=.25, f=1500):
    """The throat is packed snow: the voice's own energy breaks grains loose."""
    n = len(y); e = np.sqrt(lp(y ** 2, 18).clip(0)); e /= e.max() + 1e-9; d = n / SR
    g = grains(d, r, lambda t: 1600 * e[min(int(t * SR), n - 1)] ** 1.5, f, .5, (.0006, .005), 1.4, .6, lambda t: e[min(int(t * SR), n - 1)]); return y + amount * g[:n] / (np.abs(g).max() + 1e-9)


@sound("snowman/creak", 8, -22)
def creak(i, r):
    d = r.uniform(.5, .95); n = n_(d); f = r.uniform(26, 60) * np.exp(.35 * smooth_rand(n, r, 5)) * (1 + .6 * np.linspace(0, 1, n) * r.choice([-1, 1])).clip(.3)
    x = glottal(f, r, .12, .12, .5); b = r.uniform(.85, 1.2); y = formants(x, [(330 * b, 60, 0), (790 * b, 90, -1), (1470 * b, 150, -4), (2600 * b, 300, -9)]) * env([(0, 0), (.08, 1), (d * .7, .7), (d, 0)], n)
    return y / rms(y) * .1 + .5 * compress(d, r, 1200, 1300, None, .2, 380)


@sound("snowman/growl", 6, -18)
def growl(i, r):
    d = r.uniform(.8, 1.3); n = n_(d); f = r.uniform(48, 64) * (1 + .15 * np.sin(np.pi * np.linspace(0, 1, n)) + .05 * smooth_rand(n, r, 9)); o = np.linspace(0, 1, n)
    y = growl_voice(f, r, [(300 + 160 * np.sin(np.pi * o), 90, 0), (820 + 200 * o, 130, -5), (2150, 240, -13), (3100, 400, -18)]); return icy(y * env([(0, 0), (.12, 1), (d * .6, .85), (d, 0)], n), r)


@sound("snowman/taunt", 8, -17)
def taunt(i, r):     # hollow chuckle in two to four syllables
    k = r.integers(2, 5); y = np.zeros(n_(.25 + .27 * k)); at = .02; base = r.uniform(70, 96)
    for s in range(k):
        d = r.uniform(.17, .25); n = n_(d); o = np.linspace(0, 1, n); f = base * (1.25 - .35 * o) * (1 - .06 * s)
        v = growl_voice(f, r, [(520 + 180 * np.sin(np.pi * o), 110, 0), (1050 + 120 * o, 140, -3), (2400, 260, -12)], .35, .35, .03) * np.sin(np.pi * o ** .6) ** 1.2; add(y, v, at, .9 ** s); at += d + r.uniform(.0, .05)
    return icy(y, r, .2, 1900)


@sound("snowman/windup", 6, -18)
def windup(i, r):
    d = .62; n = n_(d); o = np.linspace(0, 1, n); y = growl_voice(62 + 62 * o ** 1.6, r, [(320 + 330 * o, 110, 0), (900 + 420 * o, 150, -4), (2300, 260, -12)], .4, .3) * (.15 + o ** 1.3) * env([(0, 1), (d - .05, 1), (d, 0)], n)
    return icy(y, r, .2) + .5 * compress(d, r, 1500, 2300, lambda t: (t / d) ** 1.5, .3, 520)


@sound("snowman/hurt", 6, -17)
def sm_hurt(i, r):
    d = .34; n = n_(d); o = np.linspace(0, 1, n); return icy(growl_voice(r.uniform(105, 140) * (1.15 - .5 * o), r, [(640 - 200 * o, 120, 0), (1250 - 200 * o, 160, -3), (2500, 260, -11)], .4, .35) * np.exp(-o * 3.2) * np.minimum(1, o * 30), r)


@sound("snowman/spawn", 5, -17)
def spawn(i, r):    # rising out of a drift
    d = 1.3; y = compress(d, r, 1400, 3200, lambda t: np.sin(np.pi * t / d) ** 1.2 * (1 + .4 * np.sin(38 * t)), .2, 360); n = n_(d)
    return y + .25 * svf(colored(n, r, -5), 90 + 220 * np.linspace(0, 1, n), .8) * np.sin(np.pi * np.linspace(0, 1, n)) * .4 + .10 * powder(d, r, 1800, .5)


def collapse(d, r, heavy=1.0, lumps=7):
    y = np.zeros(n_(d)); c = grains(d, r, lambda t: 5200 * np.exp(-t / .05) + 2300 * np.exp(-((t - .35) / .22) ** 2), 1300, .6, (.0006, .006), 1.3, .55, lambda t: np.exp(-t / .5)); y += .45 * c / np.abs(c).max()
    add(y, thump(.4, 120 / heavy, 46 / heavy, .08 * heavy), 0, .8)
    for k in range(lumps):
        at = .12 + (d - .7) * r.random() ** 1.3; s = r.uniform(1.1, 1.9) * heavy; add(y, thump(.3, 150 / s, 62 / s, .045 * s), at, r.uniform(.25, .7) * np.exp(-at / d)); add(y, lp(splat(.35, r, 1.3, .6, .5), 2400), at, r.uniform(.2, .45) * np.exp(-at / d))
    return y


@sound("snowman/death", 7, -15)
def death(i, r):
    d = 1.7; y = collapse(d, r); n = n_(.9); o = np.linspace(0, 1, n); v = growl_voice(88 * (1.1 - .6 * o), r, [(560 - 260 * o, 120, 0), (1050 - 300 * o, 160, -4), (2300, 300, -14)], .5, .7) * np.exp(-o * 2.6) * np.minimum(1, o * 25); add(y, icy(v, r), .02, .55); return y


# ================================================================== the Snow King
@sound("king/roar", 4, -11)
def roar(i, r):
    d = 2.7; n = n_(d); o = np.linspace(0, 1, n); e = env([(0, 0), (.18, .8), (.5, 1), (1.5, .8), (d, 0)], n); y = np.zeros(n)
    for k, b in enumerate((38, 51, 77)):
        f = b * r.uniform(.95, 1.05) * (.85 + .45 * np.sin(np.pi * o ** .7) + .04 * smooth_rand(n, r, 12)); A = np.sin(np.pi * o ** .6)
        y += (1, .8, .55)[k] * growl_voice(f, r, [(260 + 330 * A, 120, 0), (700 + 420 * A, 180, -2), (1900 + 300 * A, 350, -9), (3000, 500, -13)], .6, .45, .06)
    y = icy(sat(y * e, 1.4), r, .35, 1300); y += .5 * thump(d, 58, 36, .9) * e; return reverb(y, impulse(1.8, r, 1.9, 2500, .03), .45, extra=1.0)


@sound("king/slam", 4, -11)
def slam(i, r):
    d = 2.4; n = n_(d); t = t_(d); y = .75 * thump(d, 100, 33, .28, glide=.05) + .9 * lp(colored(n, r, -4), 220) * np.exp(-t / .4) * .4 + .9 * collapse(d, r, 1.5, 9); c = grains(d, r, lambda t: 5000 * np.exp(-t / .03), 1500, .5, (.001, .008), 1.2, .4, lambda t: np.exp(-t / .04)); y += 1.2 * c / np.abs(c).max()
    s = shards(d, r, 14, .3, 1200, 5000); return reverb(sat(y + .08 * s / np.abs(s).max(), 1.5), impulse(1.4, r, 1.3, 2500, .02), .25, extra=.6)


@sound("king/death", 2, -11)
def king_death(i, r):
    y = collapse(4.0, r, 1.6, 22); add(y, roar(i, r)[:, 0], 0, .6); s = shards(4.0, r, 40, .8, 1200, 7000); return reverb(y + .15 * s / np.abs(s).max(), impulse(1.8, r, 1.9, 2800, .03), .35, extra=1.0)


# ================================================================== people
def breathing(d, r, inhale, eff=1.0):
    n = n_(d); o = np.linspace(0, 1, n); x = colored(n, r, -1.5); sh = np.sin(np.pi * o ** (.75 if inhale else .5)) ** 1.4 * (1 + .15 * smooth_rand(n, r, 20))
    tab = [(520 + 180 * o, 260, -6), (1500 + 350 * o, 380, 0), (2700, 600, -4), (4300, 1100, -8)] if inhale else [(430, 260, 0), (1050 - 150 * o, 340, -2), (2350, 600, -9), (3500, 900, -14)]
    return formants(x, tab) * sh * eff


@sound("player/breath", 8, -30)
def breath(i, r):
    y = np.zeros(n_(2.2)); add(y, breathing(.75, r, True), 0, .55); add(y, breathing(1.15, r, False), .9, 1.0); return y


@sound("player/pant", 5, -26)
def pant(i, r):
    y = np.zeros(n_(1.05)); add(y, breathing(.38, r, True), 0, .8); add(y, breathing(.5, r, False), .45, 1.0); return y


def grunt(d, r, f0, drop, vowel, breath=.35, strain=.02):
    n = n_(d); o = np.linspace(0, 1, n); f = f0 * (1 + .12 * np.exp(-o * 12) - drop * o) * (1 + .01 * smooth_rand(n, r, 12)); g = glottal(f, r, .62, strain, .08) + breath * hp(white(n, r), 900) * .35
    F = {"uh": (620, 1180, 2500, 3400), "oh": (480, 880, 2450, 3300), "ah": (740, 1220, 2600, 3500)}[vowel]; s = r.uniform(.96, 1.12)
    return formants(g, [(F[0] * s * (1 - .15 * o), 90, 0), (F[1] * s, 120, -5), (F[2] * s, 190, -14), (F[3] * s, 260, -18)])


@sound("player/hurt", 8, -18)
def hurt(i, r):
    d = r.uniform(.2, .32); n = n_(d); o = np.linspace(0, 1, n); y = grunt(d, r, [118, 172, 104, 196, 135, 158, 126, 182][i], r.uniform(.2, .38), ["uh", "ah", "oh"][i % 3]) * np.minimum(1, o * 18) * np.exp(-o * 2.4) * (1 - o ** 4)
    y = y / np.abs(y).max(); e = breathing(.35, r, False); out = np.zeros(n_(d + .3)); add(out, y, 0, 1); add(out, e / np.abs(e).max(), d * .7, .14); return out


@sound("player/ko", 5, -16)
def ko(i, r):
    out = np.zeros(n_(1.5)); d = .5; n = n_(d); o = np.linspace(0, 1, n); y = grunt(d, r, [112, 178, 126, 192, 145][i], .45, "oh", .6) * np.minimum(1, o * 12) * np.exp(-o * 1.7) * (1 - o ** 3); add(out, y / np.abs(y).max(), 0, .5)
    b = land(i, r); add(out, b / np.abs(b).max(), .42, .9); e = breathing(.7, r, False); add(out, e / np.abs(e).max(), .75, .10); return out


@sound("player/freeze", 5, -20)
def freeze(i, r):    # shivering breath, chattering teeth, frost creeping over the goggles
    d = 1.6; n = n_(d); t = t_(d); out = np.zeros(n); b = breathing(d, r, True) * (1 + .7 * np.sin(2 * np.pi * r.uniform(9, 11) * t)); out += .35 * b / np.abs(b).max(); at = .25
    while at < 1.25:
        add(out, modal(.02, [2100 * r.uniform(.95, 1.05), 3400 * r.uniform(.95, 1.05)], [.003, .002], [1, .6]), at, r.uniform(.12, .3)); at += r.uniform(.075, .1)
    c = grains(d, r, lambda t: 160 * np.sin(np.pi * t / d), 5200, .35, (.0008, .007), 1.3, .2); return out + .30 * c / np.abs(c).max()


@sound("player/respawn", 3, -20)
def respawn(i, r):
    d = 1.3; y = whoosh(d, r, .45, 300, 1500, .8, .22); y = y / np.abs(y).max() * .5; s = shards(d, r, 16, .35, 2200, 6500, .12); return y + .22 * s / np.abs(s).max()


# ================================================================== struck metal, chimes, bells
def bar(f, d, tau=.9, hard=.5, r=None):
    """Free steel bar (celesta plate, glockenspiel): inharmonic upper modes that vanish quickly."""
    y = modal(d, [f, f * 2.756, f * 5.404, f * 8.933], [tau, tau * .22, tau * .07, tau * .03], [1, .42 * hard, .28 * hard ** 1.5, .12 * hard ** 2]); m = n_(.003)
    if r is not None: y[:n_(.02)] += .05 * hard * lp(r.standard_normal(n_(.02)), 3500) * np.exp(-t_(.02) / .003)
    y[:m] *= np.linspace(0, 1, m); return y


def glass(f, d, tau=.7, attack=.05):
    """Rubbed wine glass: nearly pure, slow to speak, gently beating."""
    t = t_(d); a = (1 - np.exp(-t / attack)) * np.exp(-t / tau); return a * (np.sin(2 * np.pi * f * t) + .5 * np.sin(2 * np.pi * f * 1.0021 * t + 1) + .10 * np.sin(2 * np.pi * f * 2.32 * t) + .05 * np.sin(2 * np.pi * f * 4.25 * t))


def hz(m): return 440.0 * 2 ** ((m - 69) / 12)
IR_SMALL = impulse(1.1, rng("small"), .9, 5000, .008)


FAMILY = {  # notes of the pick-up figure (MIDI), colour
    "warm": ([62, 66, 69, 74], "bar"), "ammo": ([64, 71, 76], "wood"), "ice": ([81, 86, 88, 93], "glass"), "blast": ([50, 57, 62], "drum"),
    "shield": ([57, 64, 69, 73], "lid"), "speed": ([69, 71, 73, 76, 78, 81], "bar"), "time": ([76, 69, 64, 57], "glass"), "score": ([79, 83, 86, 91], "bar"), "ally": ([60, 67, 64, 72], "horn")}


def note(kind, m, r):
    f = hz(m)
    if kind == "bar": return bar(f * 2, 1.3, .55, .5, r)
    if kind == "glass": return glass(f, 1.5, .5, .02) + .3 * bar(f * 2, 1.5, .3, .8, r)
    if kind == "wood": return 1.1 * modal(.8, [f, f * 3.93, f * 9.2], [.14, .05, .018], [1, .35, .2]) + .25 * bar(f * 4, .8, .3, .5, r)
    if kind == "drum": return thump(.8, f * 1.5, f, .18) + .35 * bar(f * 4, .8, .4, .5, r)
    if kind == "lid": return .5 * lid(r, 1.2, f, .3, .5, 2) + .5 * bar(f * 2, 1.2, .6, .5, r)
    n = n_(.9); t = t_(.9); y = sum(np.sin(2 * np.pi * f * k * t) * np.exp(-.55 * k) for k in range(1, 9)); return y * env([(0, 0), (.05, 1), (.35, .6), (.9, 0)], n)


def family_sound(notes, kind, r, gap, soft=1.0, air=True):
    d = gap * len(notes) + 1.0; y = np.zeros(n_(d))
    for k, m in enumerate(notes): v = note(kind, m, r); add(y, v / np.abs(v).max(), k * gap * r.uniform(.93, 1.07), .5 * (.8 + .2 * k / len(notes)))
    if air: g = grains(d, r, lambda t: 420 * np.exp(-((t - gap * len(notes)) / .25) ** 2), 6200, .3, (.0005, .004), 1.6, .15); y += .05 * g / np.abs(g).max()
    return reverb(y * soft, IR_SMALL, .22, extra=.3)


for fam, (ns, kd) in FAMILY.items():
    sound(f"power/{fam}_pickup", 4, -17)(lambda i, r, ns=ns, kd=kd: family_sound([m + (0, 0, 2, -2)[i] for m in ns], kd, r, (.075, .085, .07, .08)[i]))
    sound(f"power/{fam}_expire", 3, -21)(lambda i, r, ns=ns, kd=kd: family_sound([m - 5 + (0, 2, -2)[i] for m in ns[::-1][-3:]], kd, r, .13, .8, False))


@sound("power/spawn", 4, -20)
def p_spawn(i, r):
    y = np.zeros(n_(1.9)); w = whoosh(.9, r, .5, 500, 2600, 1.2, .2); add(y, w / np.abs(w).max(), 0, .18)
    for k, m in enumerate((74, 81, 86)): add(y, glass(hz(m + (0, 2, -2, 5)[i]), 1.4, .45, .12), .3 + k * .07, .2)
    return reverb(y, IR_SMALL, .3, extra=.3)


@sound("power/use", 4, -18)
def p_use(i, r):
    y = np.zeros(n_(1.2)); w = whoosh(.7, r, .3, 300, 2000, 1, .14); add(y, w / np.abs(w).max(), 0, .4); add(y, thump(.4, 130, 65, .08), .26, .5); add(y, bar(hz(86 + i), .9, .4, .7, r), .28, .25); return reverb(y, IR_SMALL, .2, extra=.2)


@sound("fort/build", 4, -16)
def fort(i, r):
    y = np.zeros(n_(1.5))
    for k in range(6): at = .05 + k * .17 + r.uniform(0, .04); add(y, thump(.25, 130, 70, .045), at, .6); c = compress(.3, r, 1300, 3600, lambda t: np.exp(-t / .06), .3, 480); add(y, c / np.abs(c).max(), at, .5)
    return y


# ================================================================== match signals
@sound("match/tick", 3, -18)
def tick(i, r):   # countdown: two hardwood blocks, a little lower each second
    f = 760 * (1.0, .943, .89)[i]; m = hit_body(strike(1.0, r, .1), modal(.5, f * np.array([1, 2.52, 4.6, 7.1]), [.05, .022, .012, .006], [1, .6, .35, .2])); y = m / np.abs(m).max(); add(y, bar(hz((74, 72, 69)[i]) * 2, .45, .35, .4, r), 0, .35); return y


def horn(f0, d, r, bright=1.0, players=3, vib=0.0):
    """Lip-reed horn: partials open up with blowing pressure; small pitch scoop and unsteady breath."""
    n = n_(d); t = t_(d); y = np.zeros(n)
    for p in range(players):
        e = env([(0, 0), (.09 + .04 * p, .75), (d * .45, 1), (d - .28, .85), (d, 0)], n) * (1 + .03 * smooth_rand(n, r, 9)); f = f0 * 2 ** (r.normal(0, 4) / 1200) * (1 - .035 * np.exp(-t / .045)) * (1 + .0012 * smooth_rand(n, r, 6)) * (1 + vib * .004 * np.sin(2 * np.pi * 5.1 * t + p)); ph = 2 * np.pi * np.cumsum(f) / SR
        br = (1.6 + 3.8 * bright * e ** 1.5)
        for k in range(1, 26):
            if f0 * k > 9000: break
            y += e * np.exp(-(k - 1) / br) * (.45 if k == 1 else 1) * np.sin(k * ph + p)
        y += .10 * e * bp(white(n, r), f0 * 2, f0 * 9)
    y = peak(peak(y, 480, 5, 1.2), 1300, 3, 1.5); return y / np.abs(y).max()


IR_CITY = impulse(3.0, rng("city"), 2.6, 1800, .05, 1.0, .25)


@sound("match/go", 2, -14, True)
def go(i, r): y = horn(hz(62), .9, r, 1.2) + .7 * horn(hz(69), .9, r, 1.1); return reverb(y / 1.7, IR_CITY, .3, extra=1.2)


@sound("match/wave_horn", 3, -14, True)
def wave_horn(i, r):
    y = np.zeros(n_(3.3)); add(y, horn(hz(50), .8, r, 1.0, 4), 0, .8); add(y, horn(hz((57, 57, 62)[i]), 2.3, r, 1.15, 4), .78, 1.0); add(y, horn(hz((50, 53, 57)[i]), 2.3, r, .8, 3), .78, .5); return reverb(y / 1.4, IR_CITY, .4, extra=1.8)


@sound("match/boss_horn", 2, -13, True)
def boss_horn(i, r):
    y = np.zeros(n_(4.2)); add(y, horn(hz(38), 1.9, r, 1.5, 4), 0, 1); add(y, horn(hz(39 + i), 2.1, r, 1.6, 4), 1.9, 1); add(y, horn(hz(45), 2.1, r, 1.3, 3), 1.9, .5); add(y, thump(2, 60, 34, .5), 1.9, .9); return reverb(y / 1.6, IR_CITY, .45, extra=2.0)


@sound("match/hill", 3, -18, True)
def hill(i, r):
    y = np.zeros(n_(1.6)); [add(y, bar(hz(m + (0, 2, 5)[i]) * 2, 1.4, .8, .5, r), k * .1, .5) for k, m in enumerate((62, 69, 74))]; return reverb(y, IR_SMALL, .3, extra=.4)


@sound("match/score", 4, -23)
def score(i, r): return bar(hz(86 + (0, 2, 4, 7)[i]), .7, .22, .5, r) + .4 * bar(hz(93 + (0, 2, 4, 7)[i]), .7, .16, .4, r)


@sound("match/hit_tick", 5, -22)
def hit_tick(i, r):   # confirmation: a felted tap, not a beep
    f = 1180 * (1 + .025 * i); y = modal(.16, [f, f * 2.41, f * 4.3], [.022, .010, .005], [1, .45, .2]); add(y, thump(.08, 380, 240, .012), 0, .5); return y


@sound("match/low_health", 3, -22)
def heart(i, r):
    y = np.zeros(n_(.75)); add(y, lp(thump(.25, 74, 46, .05), 220), 0, 1); add(y, lp(thump(.25, 82, 52, .04), 240), .27, .65); return y


# church bell: hum, prime, minor-third tierce, quint, nominal ... with doublets that beat
BELL = [(.5, 1.0, 9.0, .65), (1, .85, 5.5, .9), (1.19, .9, 4.2, 1), (1.5, .35, 2.6, .5), (2.0, 1.0, 2.6, 1), (2.51, .3, 1.4, .5), (2.66, .25, 1.2, .4), (3.01, .45, 1.1, .6), (4.17, .35, .7, .5), (5.43, .25, .42, .4), (6.8, .18, .28, .3), (8.2, .12, .18, .2)]


@sound("city/bell", 3, -20, hpf=40)
def bell(i, r):
    f0 = 233.1 * (1, 1, 1)[i]; d = 9.0; fr, ta, am = [], [], []
    for k, a, tau, w in BELL:
        for s in (-1, 1): fr.append(f0 * k * (1 + s * r.uniform(.0004, .0012))); ta.append(tau * r.uniform(.9, 1.1)); am.append(a * w * r.uniform(.7, 1))
    y = hit_body(strike(.6, r, .1), modal(d, fr, ta, am, r, True)); y = y / np.abs(y).max() * env([(0, 1), (5, 1), (d, 0)], len(y), 1.5); y = lp(y, 2600, 1)       # far away over snowed roofs
    return reverb(y, impulse(4.0, r, 3.4, 1400, .09, 1.0, .2), .55, extra=.8)


@sound("city/snow_slide", 5, -20)
def slide(i, r):   # a roof sheds its load somewhere down the street
    d = 2.2; y = compress(d, r, 900, 2600, lambda t: np.exp(-((t - .7) / .45) ** 2)); y = y / np.abs(y).max() * .5
    for k in range(4): add(y, lp(thump(.5, 95, 45, .09), 400), .9 + .22 * k + r.uniform(0, .1), .6 * .7 ** k)
    return lp(y, 2600, 1) + .3 * lp(powder(d, r, 1100, .5), 2000)


@sound("city/crow", 0, -26)
def _none(i, r): return np.zeros(100)


@sound("snow/drip_ice", 5, -26)
def tinkle(i, r): s = shards(.9, r, 5, .12, 2500, 7000, .06); return s


# ================================================================== interface: felt, wood, frost
@sound("ui/hover", 4, -30)
def ui_hover(i, r): y = modal(.09, [1650 * (1 + .03 * i), 3900], [.008, .004], [1, .3]); y += .05 * grains(.09, r, 1500, 5000, .3, (.0003, .001), 1.8, .7, lambda t: np.exp(-t / .012)); return y
@sound("ui/click", 4, -23)
def ui_click(i, r): y = hit_body(strike(.8, r, .1), modal(.2, np.array([610, 1540, 2900]) * (1 + .02 * i), [.022, .011, .005], [1, .5, .25])); y /= np.abs(y).max(); return y + .12 * compress(.2, r, 3000, 2500, lambda t: np.exp(-t / .02)) / .1
@sound("ui/back", 3, -23)
def ui_back(i, r): y = hit_body(strike(1.1, r, .1), modal(.22, np.array([430, 1080, 2100]) * (1 + .02 * i), [.026, .012, .006], [1, .45, .2])); return y
@sound("ui/slider", 4, -29)
def ui_slider(i, r): return modal(.05, [2300 * (1 + .02 * i), 4700], [.005, .003], [1, .35])
@sound("ui/toggle", 4, -23)
def ui_toggle(i, r):
    y = np.zeros(n_(.25)); a = modal(.1, [900, 2300], [.012, .006], [1, .4]); b = modal(.15, [1250, 2900], [.016, .007], [1, .4]); add(y, a, 0, .7); add(y, b, .055 + .003 * i, 1); return y
@sound("ui/error", 3, -21)
def ui_error(i, r):
    y = np.zeros(n_(.5)); [add(y, modal(.25, [196 * k, 196 * k * 2.7], [.05, .015], [1, .4]), at, 1) for at, k in ((0, 1), (.13, .89))]; return y + .08 * compress(.5, r, 1800, 900, lambda t: np.exp(-t / .1)) / .1
@sound("ui/open", 3, -23, True)
def ui_open(i, r):
    y = np.zeros(n_(.9)); [add(y, bar(hz(m) * 2, .8, .35, .4, r), k * .06, .4) for k, m in enumerate((62, 69, 74 + 2 * (i == 1)))]; w = whoosh(.35, r, .12, 500, 2200, 1, .07); add(y, w / np.abs(w).max(), 0, .15); return reverb(y, IR_SMALL, .2, extra=.2)
@sound("ui/close", 3, -24, True)
def ui_close(i, r):
    y = np.zeros(n_(.8)); [add(y, bar(hz(m) * 2, .7, .28, .35, r), k * .06, .4) for k, m in enumerate((69 + 2 * (i == 1), 62))]; w = whoosh(.35, r, .1, 1800, 500, 1, .07); add(y, w / np.abs(w).max(), 0, .12); return reverb(y, IR_SMALL, .2, extra=.2)
@sound("ui/toast", 3, -23, True)
def ui_toast(i, r):
    y = np.zeros(n_(1.0)); [add(y, bar(hz(m), .9, .4, .45, r), k * .09, .4) for k, m in enumerate((81, 86 + (0, 2, -1)[i]))]; return reverb(y, IR_SMALL, .25, extra=.2)


del REG["city/crow"]

if __name__ == "__main__":
    want = sys.argv[1:]
    for name, (fn, count, level, stereo, kw) in REG.items():
        if want and not any(name.startswith(w) for w in want): continue
        for i in range(count): write_shot(f"{name}_{i + 1}", fn(i, rng(name, i)), level, stereo=stereo, **kw)
        print(name, count, flush=True)
