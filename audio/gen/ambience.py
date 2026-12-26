"""Seamless loops. Everything is built in a circular time domain, so the end flows into the start by construction."""
import sys
from dsp import *


def circ_filter(x, gain_fn, win=2048):
    """Time-varying filter by circular overlap-add. gain_fn(frame_phase 0..1, freqs) -> magnitude per bin."""
    n = len(x); hop = win // 4; frames = n // hop; assert n % hop == 0
    w = np.sin(np.pi * (np.arange(win) + .5) / win); f = np.fft.rfftfreq(win, 1 / SR); y = np.zeros(n)
    for k in range(frames):
        i = (np.arange(win) + k * hop) % n; X = np.fft.rfft(x[i] * w) * gain_fn(k / frames, f); np.add.at(y, i, np.fft.irfft(X, win) * w)
    return y / 2


def cseconds(s, hop=512): return int(round(s * SR / hop)) * hop
def csmooth(n, r, rate, frames=None): return smooth_rand(frames or n, r, rate * (n / SR) / ((frames or n) / SR), True) if frames is None else np.interp(np.linspace(0, n, frames, endpoint=False), np.arange(n), smooth_rand(n, r, rate, True))
def cadd(dst, src, at):
    i = (n_(at) + np.arange(len(src))) % len(dst); np.add.at(dst, i, src)


def wind(name, sec, strength, seed):
    """Turbulence noise + gusts + aeolian whistles at eaves and wires (f = 0.2 v / d), different in each ear."""
    n = cseconds(sec); fr = n // 512; r = rng("wind", seed)
    slow = csmooth(n, r, .13 + .1 * strength, fr); quick = csmooth(n, r, .9 + strength, fr)
    v = np.clip(1 + (.28 + .25 * strength) * slow + (.06 + .16 * strength) * quick, .15, 2.4) * (3 + 11 * strength)       # wind speed, m/s
    out = np.zeros((n, 2))
    whistles = [(.0045, .25), (.0075, .4), (.012, .5), (.021, .5)]; wob = [np.exp(.05 * csmooth(n, r, .8, fr)) for _ in whistles]
    for c in range(2):
        q = rng("wind", seed, c); lag = csmooth(n, q, .5, fr); vc = v * np.exp(.10 * lag)
        def g(p, f):
            k = int(p * fr) % fr; s = vc[k]; fc = 95 + 34 * s; a = (s / 10) ** 1.7
            body = 1 / (1 + (f / fc) ** 2) ** .9 + .16 * (s / 12) ** 1.4 / (1 + ((f - 900 - 60 * s) / 900) ** 2); m = a * body * (f / (f + 45))
            for (d, lv), wb in zip(whistles, wob):
                fw = .2 * s / d * wb[k]; m = m + a * lv * max(0, (s - 5) / 9) ** 1.5 * np.exp(-((f - fw) / (fw * .045 + 12)) ** 2)
            return m
        base = colored(n, q, -1.5); out[:, c] = circ_filter(base, g)
        # snow grains hissing over roofs and clothes when it is blowing hard
        if strength > .45:
            h = circ_filter(colored(n, q, 1.0), lambda p, f: (vc[int(p * fr) % fr] / 12) ** 3 * .035 * np.exp(-((np.log(np.maximum(f, 1) / 5200)) / .5) ** 2)); out[:, c] += h * strength
    return name, out


def city(name="loops/city", sec=48):
    n = cseconds(sec); r = rng("city"); fr = n // 512; out = np.zeros((n, 2))
    common = colored(n, r, -6)
    for c in range(2):
        q = rng("city", c); lv = 1 + .25 * csmooth(n, q, .1, fr); x = .7 * common + .7 * colored(n, q, -6)
        out[:, c] = circ_filter(x, lambda p, f: lv[int(p * fr) % fr] * (f / (f + 40)) / (1 + (f / 190) ** 2) ** 1.1 + .02 * np.exp(-((f - 420) / 260) ** 2))
    out /= rms(out)
    t = np.arange(n) / SR; hum = sum(a * np.sin(2 * np.pi * round(f * sec_exact(n)) / sec_exact(n) * t + ph) for f, a, ph in ((50, .10, 0), (100, .16, 1), (150, .03, 2), (200, .05, .5)))   # transformer / ventilation far off
    out += (hum * (1 + .2 * csmooth(n, r, .15)))[:, None]
    for at, pan, dur, lvl in ((3, .2, 9, .55), (19, .8, 11, .7), (34, .35, 10, .45)):             # cars on slush, streets away
        m = n_(dur); tt = np.linspace(-1, 1, m); q = rng("car", at); e = np.exp(-(tt / .38) ** 2); x = svf(colored(m, q, -3), 260 + 520 * e, .6) * e; x += .35 * bp(q.standard_normal(m), 900, 2200, 1) * e ** 2.5
        x = x / np.abs(x).max() * lvl * 2.2; p = pan + .35 * tt * (1 if at % 2 else -1); cadd(out[:, 0], x * np.cos(p.clip(0, 1) * np.pi / 2), at); cadd(out[:, 1], x * np.sin(p.clip(0, 1) * np.pi / 2), at)
    # a tram bell and a door, once per loop, so soft they are felt rather than noticed
    ir = impulse(2.5, r, 2.2, 1500, .06, 1, .2)
    for at, f, g in ((27.5, 1240, .16), (28.05, 1240, .13)):
        b = modal(1.6, [f, f * 1.51, f * 2.2], [.5, .25, .12], [1, .5, .3]); w = reverb(lp(b, 1700), ir, 1.2, extra=2.0) * g; cadd(out[:, 0], w[:, 0] * .5, at); cadd(out[:, 1], w[:, 1], at)
    d = reverb(np.pad(lp(thump(.4, 140, 80, .05), 500), (0, n_(.2))), ir, 1.0, extra=2.0) * .5; cadd(out[:, 0], d[:, 0], 13.0); cadd(out[:, 1], d[:, 1] * .4, 13.0)
    return name, out


def sec_exact(n): return n / SR


def lamp():
    """Sodium lamp ballast: twice mains frequency, odd buzz, a little unsteady. 4 s, whole cycles."""
    n = cseconds(6); t = np.arange(n) / SR; T = n / SR; r = rng("lamp"); y = np.zeros(n)
    for k, a in ((1, 1), (2, .5), (3, .32), (4, .22), (5, .12), (6, .15), (8, .1), (12, .07), (17, .04), (23, .02)): y += a * np.sin(2 * np.pi * round(100 * k * T) / T * t + r.random() * 6)
    am = 1 + .06 * csmooth(n, r, 3); buzz = circ_filter(colored(n, r, 0), lambda p, f: .5 * np.exp(-((f - 2900) / 900) ** 2)) * (.5 + .5 * np.abs(np.sin(np.pi * round(100 * T) / T * t))) ** 3
    return "loops/lamp", (y * am + .5 * buzz)[:, None]


def glide():
    """A snowman ploughing along: rolling compression crunch with a slow uneven gait."""
    n = cseconds(5); T = n / SR; r = rng("glide"); y = np.zeros(n)
    gait = lambda t: .45 + .55 * np.sin(np.pi * ((t / T * 5) % 1)) ** 1.5; g = grains(T + 1, r, lambda t: 2300 * gait(t % T), 1200, .55, (.0006, .005), 1.5, .65, lambda t: gait(t % T)); cadd(y, g[:n], 0)
    fr = n // 512; rum = circ_filter(colored(n, r, -4), lambda p, f: gait(p * T) * (f / (f + 50)) / (1 + (f / 330) ** 2)); y = y / rms(y) + .9 * rum / rms(rum); return "loops/glide", y[:, None]


def shimmer():
    """Around a powerup: bowed glass on an open fifth with a little frost."""
    n = cseconds(8); T = n / SR; t = np.arange(n) / SR; r = rng("shimmer"); out = np.zeros((n))
    for m, a in ((74, 1), (81, .8), (86, .55), (93, .3), (98, .15)):
        f = 440 * 2 ** ((m - 69) / 12)
        for s in (-1, 1): fq = round(f * (1 + s * .0009) * T) / T; out += a * (.6 + .4 * np.sin(2 * np.pi * (r.integers(1, 4)) / T * t + r.random() * 6)) * np.sin(2 * np.pi * fq * t + r.random() * 6)
    g = grains(T, r, 26, 6500, .3, (.001, .008), 1.6, .1); return "loops/shimmer", (out / rms(out) + .35 * limit(g / rms(g), 6, circular=True))[:, None]


def freeze_loop():
    n = cseconds(6); r = rng("frz"); T = n / SR; y = circ_filter(colored(n, r, 0), lambda p, f: .4 * np.exp(-((np.log(np.maximum(f, 1) / 3400)) / .5) ** 2) * (.7 + .3 * np.sin(2 * np.pi * p * 2))); g = grains(T, r, 55, 4200, .5, (.0008, .008), 1.4, .25); return "loops/slow_time", (y / rms(y) * .7 + limit(g / rms(g), 5, circular=True))[:, None]


def flight():
    """A tumbling snowball heard as it comes: turbulent hiss fluttering once per half turn. Pitch and pan are live doppler."""
    n = cseconds(2); T = n / SR; r = rng("flight"); sp = round(23 * T) / T
    y = circ_filter(colored(n, r, -1), lambda p, f: (1 / (1 + (f / 420) ** 2) + .9 * np.exp(-((np.log(np.maximum(f, 1) / 1250)) / .35) ** 2)) * (f / (f + 120)), 1024)
    return "loops/flight", (y * (.6 + .4 * np.sin(2 * np.pi * sp * np.arange(n) / SR)) * (1 + .2 * csmooth(n, r, 12)))[:, None]


if __name__ == "__main__":
    for (name, x), lv in ((flight(), -24), (wind("loops/wind_calm", 30, .12, 1), -30), (wind("loops/wind_gusty", 32, .5, 2), -25), (wind("loops/wind_blizzard", 34, 1.0, 3), -20), (city(), -32), (lamp(), -30), (glide(), -24), (shimmer(), -28), (freeze_loop(), -27)):
        write_loop(name, x, lv, q=.35 if x.shape[1] == 2 else .3); print(name, len(x) / SR, flush=True)
