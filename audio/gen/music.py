"""The score. "Snowed In" (menu, 3/4 in G) and an adaptive piece in D minor, 24 bars of 4/4 at 100 bpm, whose
stems (calm, tension, combat, boss) share tempo, form and harmony so they can be layered and crossfaded freely.
All notes ring into a circular buffer, so tails that pass the last bar line continue over the first."""
import sys
from dsp import *
from sfx import bar, horn, hz, thump, modal

NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
def N(s):
    v = NAMES[s[0]]; i = 1
    while s[i] in "#b": v += 1 if s[i] == "#" else -1; i += 1
    return 12 * (int(s[i:]) + 1) + v


# ------------------------------------------------------------------ instruments
@njit(cache=True, fastmath=True)
def _saw(f, ph0):
    y = np.empty(len(f)); p = ph0
    for i in range(len(f)):
        d = f[i] / 44100.0; p += d
        if p >= 1: p -= 1
        v = 2 * p - 1
        if p < d: x = p / d; v -= x + x - x * x - 1
        elif p > 1 - d: x = (p - 1) / d; v -= x * x + x + x + 1
        y[i] = v
    return y


def strings(m, dur, r, players=6, attack=.28, release=.5, vib=1.0, trem=0.0, spread=.7, center=0.0, dark=2600, swell=0.0):
    """A section: every player has their own intonation, vibrato, bow noise and seat."""
    f0 = hz(m); n = n_(dur + release); t = np.arange(n) / SR; out = np.zeros((n, 2))
    for p in range(players):
        a = attack * r.uniform(.8, 1.3); e = np.clip(t / a, 0, 1) ** 1.3 * np.where(t < dur, 1, np.exp(-(t - dur).clip(0) / (release * .28)))
        if swell: e = e * (1 - swell + swell * np.sin(np.pi * np.clip(t / dur, 0, 1)) ** .8)
        vd = vib * r.uniform(5, 10) * np.clip((t - .25) / .6, 0, 1); f = f0 * 2 ** ((r.normal(0, 5) + vd * np.sin(2 * np.pi * r.uniform(4.9, 6.1) * t + 6.3 * r.random()) + 2.5 * smooth_rand(n, r, 3)) / 1200)
        y = _saw(f, r.random()) * (1 + .06 * smooth_rand(n, r, 8)); y += .11 * bp(white(n, r), max(f0 * 1.5, 500), min(f0 * 9, 9000), 1)
        if trem: y *= 1 - trem * (.5 + .5 * np.cos(2 * np.pi * np.cumsum(r.uniform(11, 13.5) * (1 + .06 * smooth_rand(n, r, 4))) / SR + 6.3 * r.random()))
        pan = np.clip(center + spread * ((p + .5) / players * 2 - 1), -1, 1) * np.pi / 4 + np.pi / 4; d = int(r.uniform(0, .012) * SR); y = np.r_[np.zeros(d), (y * e)[:n - d]]
        out += np.outer(y, [np.cos(pan), np.sin(pan)])
    for c in range(2):
        x = lp(out[:, c], dark + f0 * 1.5, 2); x = hp(x, f0 * .7, 1)
        for ff, g, q in ((285, 3, 1.4), (470, 2.5, 1.6), (1050, -2.5, 1.0), (2500, 4, 1.1)): x = peak(x, ff, g, q)
        out[:, c] = x
    return out / (players ** .5) * .12


def spicc(m, r, vel=1.0, players=5, center=0.0, length=.13):
    f0 = hz(m); n = n_(length + .16); t = np.arange(n) / SR; out = np.zeros((n, 2))
    for p in range(players):
        e = np.minimum(1, t / r.uniform(.008, .016)) * np.exp(-(t / length) ** 1.6 * 1.6); y = _saw(np.full(n, f0 * 2 ** (r.normal(0, 5) / 1200)), r.random()) + .5 * hp(white(n, r), 900, 1) * np.exp(-t / .018)
        pan = np.clip(center + .5 * ((p + .5) / players * 2 - 1), -1, 1) * np.pi / 4 + np.pi / 4; d = int(r.uniform(0, .008) * SR); out += np.outer(np.r_[np.zeros(d), (y * e)[:n - d]], [np.cos(pan), np.sin(pan)])
    for c in range(2): out[:, c] = peak(peak(svf(out[:, c], (900 + 3800 * vel) * np.exp(-t / .16) + 500, .6), 300, 3, 1.3), 2300, 3, 1.2)
    return out / players ** .5 * .22 * vel


@njit(cache=True, fastmath=True)
def _ks(exc, period, n, damp, bright):
    """Plucked string: delay loop with a one-pole loss filter and linear fractional tuning."""
    L = int(period - .5) + 2; buf = np.zeros(L); y = np.empty(n); z = 0.0; k = 0; D = period - (1 - bright) / bright * .5 if bright > .5 else period - .5
    di = int(D); fr = D - di
    for i in range(n):
        a = buf[(k - di) % L]; b = buf[(k - di - 1) % L]; s = a + (b - a) * fr; z += bright * (s - z); v = damp * z + (exc[i] if i < len(exc) else 0.0); buf[k] = v; y[i] = v; k = (k + 1) % L
    return y


def pluck(m, r, dur=2.2, vel=.8, bright=.75, tau=1.0, body=True):
    f = hz(m); per = SR / f; e = r.standard_normal(int(per)); e -= e.mean(); e = lp(np.r_[e, np.zeros(40)], 900 + 5200 * vel, 1); pos = int(per * .23); c = np.zeros(len(e) + pos); c[:len(e)] += e; c[pos:] -= e
    y = _ks(c, per, n_(dur), np.exp(-1 / (f * tau)), bright); y = fade(y, .0005, dur * .3)
    if body: y = peak(peak(y, 220, 3, 1.2), 540, 2, 1.5)
    return y / np.abs(y).max() * vel


def celesta(m, r, vel=.7, hold=None):
    """Felt hammer on a steel plate over a tuned wooden box."""
    f = hz(m); d = 2.6; y = bar(f, d, .95 * (440 / f) ** .35, .25 + .5 * vel, r); t = t_(d); y += .30 * np.sin(2 * np.pi * f * 2.002 * t) * np.exp(-t / .22) + .16 * lp(hit(r), 1500)[:len(y)]
    if hold is not None: y = y * np.where(t < hold + .22, 1, np.exp(-(t - hold - .22).clip(0) / .16))      # the damper falls when the key is let go
    return fade(y, .0008, .6) * vel


def hit(r): y = np.zeros(n_(2.6)); m = n_(.03); y[:m] = r.standard_normal(m) * np.exp(-t_(.03) / .004); return y


def choir(m, dur, r, vowel=0.0, players=7, attack=.5, release=.8):
    """vowel 0 = oo ... 1 = ah"""
    f0 = hz(m); n = n_(dur + release); t = np.arange(n) / SR; out = np.zeros((n, 2)); F = lambda a, b: a + (b - a) * vowel
    for p in range(players):
        e = np.clip(t / (attack * r.uniform(.8, 1.3)), 0, 1) ** 1.5 * np.where(t < dur, 1, np.exp(-(t - dur).clip(0) / (release * .3)))
        f = f0 * 2 ** ((r.normal(0, 8) + 14 * np.clip((t - .3) / .8, 0, 1) * np.sin(2 * np.pi * r.uniform(4.6, 5.8) * t + 6.3 * r.random()) + 5 * smooth_rand(n, r, 2.5)) / 1200)
        y = glottal(f, r, .7, .003, .02) + .05 * hp(white(n, r), 1500); s = r.uniform(.93, 1.08); y = formants(y, [(F(330, 700) * s, 90, 0), (F(760, 1150) * s, 110, -7), (2600 * s, 200, F(-26, -15)), (3300 * s, 260, F(-30, -19))])
        pan = ((p + .5) / players * 1.6 - .8) * np.pi / 4 + np.pi / 4; out += np.outer(y * e, [np.cos(pan), np.sin(pan)])
    return out / players ** .5 * .35


def taiko(r, f=62, vel=1.0, dur=1.1):
    y = modal(dur, np.array([1, 1.594, 2.136, 2.296, 2.653, 2.918, 3.6]) * f, [.34, .16, .11, .10, .08, .07, .05], np.array([1, .55, .4, .3, .22, .18, .12]) * np.array([1, vel, vel, vel, vel ** 2, vel ** 2, vel ** 2]), glide=.22 * vel, glide_tau=.05)
    n = len(y); t = t_(dur); s = lp(r.standard_normal(n), 700 + 2600 * vel, 1) * np.exp(-t / .012); y += .35 * vel * s; y[:n_(.0015)] *= np.linspace(0, 1, n_(.0015)); return fade(y / 1.6 * vel, 0, .3)


def rim(r, vel=.6): y = modal(.2, np.array([410, 930, 1720, 2900]) * r.uniform(.98, 1.02), [.022, .014, .009, .005], [1, .8, .6, .4]); y += .3 * hp(r.standard_normal(len(y)), 1200) * np.exp(-t_(.2) / .006); return y * vel * .6


def sleigh(r, vel=.5):   # a strap of small pea-bells: each rattles a few times
    d = .3; y = np.zeros(n_(d))
    for k in range(16):
        f = r.uniform(4200, 8800); add(y, modal(.14, [f, f * 1.37], [.03, .02], [1, .5], r, True), r.exponential(.022), r.uniform(.2, 1))
    return fade(y, .001, .05) * vel * .07


def cymbal_swell(r, d=2.4): n = n_(d + 1.2); t = np.arange(n) / SR; e = np.where(t < d, (t / d) ** 2.6, np.exp(-(t - d).clip(0) / .35)); return svf(colored(n, r, 0), 2500 + 5000 * e, .5, "high") * e * .05


# ------------------------------------------------------------------ circular score buffer
class Score:
    def __init__(self, bars, bar_s): self.bar = bar_s; self.n = n_(bar_s * bars); self.bus = {}
    def put(self, bus, x, bar, beat, beats_per_bar, g=1.0, pan=0.0, r=None, human=.006):
        b = self.bus.setdefault(bus, np.zeros((self.n, 2))); at = (bar - 1 + (beat - 1) / beats_per_bar) * self.bar + (r.normal(0, human) if r is not None else 0)
        if x.ndim == 1: a = (pan + 1) * np.pi / 4; x = np.outer(x, [np.cos(a), np.sin(a)])
        i = (n_(at % (self.n / SR)) + np.arange(len(x))) % self.n; np.add.at(b, i, x * g)
    def mix(self, gains, ir, wets):
        out = np.zeros((self.n, 2)); send = np.zeros((self.n, 2))
        for k, b in self.bus.items(): out += b * gains.get(k, 1); send += b * gains.get(k, 1) * wets.get(k, .3)
        return out + reverb(send, ir, 1.0, circular=True) - send


HALL = impulse(3.2, rng("hall"), 2.4, 3800, .022, 1.0, .35)


# ------------------------------------------------------------------ battle piece
#        bass   pad voicing (4 parts, smooth voice leading)
FORM = [("D2", "A3 D4 F4 A4"), ("D2", "Bb3 D4 F4 Bb4"), ("G2", "Bb3 D4 G4 Bb4"), ("A2", "A3 D4 E4 A4|A3 C#4 E4 A4"),
        ("F2", "A3 D4 F4 A4"), ("G2", "Bb3 D4 F4 A4"), ("Bb2", "Bb3 D4 F4 A4"), ("A2", "A3 D4 E4 G4|A3 C#4 E4 G4"),
        ("F2", "A3 C4 F4 A4"), ("E2", "G3 C4 E4 G4"), ("D2", "G3 Bb3 D4 G4"), ("D2", "A3 D4 F4 A4"),
        ("Bb2", "Bb3 D4 F4 Bb4"), ("A2", "A3 C4 F4 A4"), ("G2", "Bb3 D4 E4 G4"), ("A2", "A3 C#4 E4 A4"),
        ("D2", "A3 D4 F4 A4"), ("C2", "G3 C4 E4 G4"), ("Bb1", "F3 Bb3 D4 F4"), ("A1", "F3 A3 C4 F4"),
        ("G2", "G3 Bb3 D4 G4"), ("F2", "A3 D4 F4 A4"), ("G2", "Bb3 D4 E4 G4"), ("A2", "A3 D4 E4 G4|A3 C#4 E4 G4")]
MELODY = """1 D5 1.5 E5 .5 F5 1 A5 1|G5 1.5 F5 .5 D5 2|Bb4 1 D5 1 G5 1.5 F5 .5|E5 2 D5 1 C#5 1|D5 1.5 E5 .5 F5 1 A5 1|Bb5 1.5 A5 .5 G5 2|F5 1 D5 1 A5 1 F5 1|D5 2 C#5 2
|C6 1.5 A5 .5 F5 1 A5 1|G5 2 E5 1 G5 1|Bb5 1.5 A5 .5 G5 1 D5 1|F5 2 A5 2|D6 1.5 C6 .5 Bb5 1 F5 1|C6 2 A5 1 F5 1|Bb5 1.5 G5 .5 E5 1 G5 1|A5 3 E5 1
|D5 1.5 E5 .5 F5 1 A5 1|G5 1.5 E5 .5 C5 2|D5 1.5 F5 .5 Bb5 1 A5 1|A5 2 C6 2|Bb5 1.5 A5 .5 G5 1 Bb5 1|A5 1.5 F5 .5 D5 2|E5 1 G5 1 Bb5 1 G5 1|A5 2 E5 1 C#5 1""".replace("\n", "")[2:]


def parse(mel):
    for b, txt in enumerate(mel.split("|")):
        w = txt.split(); at = 1.0
        for k in range(0, len(w), 2):
            if w[k] != "-": yield b + 1, at, N(w[k]), float(w[k + 1])
            at += float(w[k + 1])


def chords():
    for b, (bass, v) in enumerate(FORM):
        parts = v.split("|"); beats = 4 / len(parts)
        for k, p in enumerate(parts): yield b + 1, 1 + k * beats, beats, N(bass), [N(x) for x in p.split()]


BAR = 2.4
def calm():
    s = Score(24, BAR); r = rng("calm")
    for b, at, m, d in parse(MELODY): s.put("cel", celesta(m, r, .62 + .1 * (at == 1) + .05 * r.random(), d * .6), b, at, 4, 1, .15, r)
    for b, at, beats, bass, v in chords():
        for k, m in enumerate(v[:3]): s.put("pad", strings(m, beats * .6 + .1, r, 5, .7, .9, .8, 0, .7, -.3 + .3 * k, 1500, .25), b, at, 4, .8)
        if at == 1: s.put("bass", strings(bass + 12, BAR * .96, r, 4, .5, .8, .6, 0, .3, .35, 900), b, 1, 4, .7)
        seq = [bass + 12, v[0], v[1], v[2], v[3], v[2], v[1], v[2]]               # harp, thinner in the first phrase
        for e in range(8):
            if (b <= 8 and e not in (0, 3, 6)) or abs((e / 2 + 1) - at) > beats or (e / 2 + 1) < at: continue
            s.put("harp", pluck(seq[e], r, 2.4, .5 + .15 * (e == 0), .8, 1.1), b, 1 + e / 2, 4, 1, -.35, r)
    for b in (1, 9, 17): s.put("glock", celesta(N("D7") if b != 9 else N("C7"), r, .25), b, 1, 4, .5, .5)
    return s.mix({"cel": .30, "pad": .62, "bass": .5, "harp": .17, "glock": .3}, HALL, {"cel": .5, "pad": .45, "harp": .4, "bass": .25, "glock": .9}), -24


def tension():
    s = Score(24, BAR); r = rng("tension")
    for b, at, beats, bass, v in chords():
        for m in (v[2] + 12, v[3] + 12): s.put("trem", strings(m, beats * .6 + .05, r, 5, .5, .5, .3, .8, .8, -.2, 3200, .5), b, at, 4, .55)
        for e in range(8):
            pos = 1 + e / 2
            if not (at <= pos < at + beats): continue
            m = bass + (0, 0, 12, 0, 0, 7, 12, 0)[e] if v[0] % 12 != 0 or True else bass
            if (m - bass) == 7 and (bass + 7) % 12 not in [x % 12 for x in v]: m = bass + 12
            s.put("low", spicc(m, r, (.75, .4, .5, .4, .62, .45, .5, .42)[e], 5, .3, .11), b, pos, 4, 1, 0, r, .004); 
            if e in (0, 3, 6): s.put("pizz", pluck(m + 12, r, .9, .6, .6, .25), b, pos, 4, 1, .1, r)
        if at == 1:                                                                    # viola sigh: chord tone, upper neighbour, back
            top = v[1]; scale = {0, 2, 4, 5, 7, 9, 10}; up = next(k for k in (1, 2) if (top + k) % 12 in scale)
            if b % 2 == 1: s.put("sigh", strings(top, 1.15, r, 4, .35, .4, 1.1, 0, .4, -.4, 1900, .5), b, 1, 4); s.put("sigh", strings(top + up, .5, r, 4, .12, .3, 1, 0, .4, -.4, 1900), b, 3, 4, .6); s.put("sigh", strings(top, .6, r, 4, .12, .5, 1, 0, .4, -.4, 1800), b, 3.9, 4, .7)
            s.put("drum", taiko(r, 55, .42), b, 1, 4, 1, 0, r); s.put("drum", taiko(r, 55, .3), b, 1.5, 4, 1, 0, r)
            if b % 4 == 0: [s.put("drum", taiko(r, 73.4, .25 + .08 * k), b, 3 + k / 2, 4, 1, .1, r) for k in range(4)]
        for q in range(16):
            pos = 1 + q / 4
            if at <= pos < at + beats and q % 2 == 1: s.put("tick", rim(r, .16 + .08 * (q % 4 == 3)), b, pos, 4, 1, .5, r)
    return s.mix({"trem": .75, "low": .9, "pizz": .22, "sigh": .8, "drum": .8, "tick": .5}, HALL, {"trem": .5, "low": .22, "pizz": .3, "sigh": .5, "drum": .3, "tick": .5}), -24


HORN = """D4 3 F4 1|F4 2 D4 2|G4 3 Bb4 1|A4 4|D4 1 F4 1 A4 2|Bb4 2 A4 2|A4 1.5 F4 .5 D4 2|E4 4
|A4 3 C5 1|C5 2 G4 2|Bb4 3 G4 1|A4 4|D5 2 Bb4 2|C5 3 A4 1|Bb4 2 G4 2|A4 2 C#5 2
|D5 3 A4 1|G4 2 C5 2|D5 1.5 C5 .5 Bb4 2|A4 4|Bb4 1 A4 1 G4 2|A4 2 F4 2|G4 1 Bb4 1 G4 2|E4 2 C#4 2""".replace("\n", "")


def horn_note(m, d, r, bright): return fade(horn(hz(m), max(.45, d), r, bright, 3), .001, .02)


def combat():
    s = Score(24, BAR); r = rng("combat")
    for b, at, m, d in parse(HORN): s.put("horn", horn_note(m, d * .6 + .12, r, .95 if b < 9 else 1.1), b, at, 4, 1, -.25, r)
    for b, at, beats, bass, v in chords():
        tones = [x % 12 for x in v]; fifth = 7 if (bass + 7) % 12 in tones else 12; third = next((k for k in (3, 4) if (bass + k) % 12 in tones), 12); hi = 12 + third if third != 12 else 12
        pat = [0, 0, 12, 0, fifth, 0, 12, 0, hi, 0, 12, fifth, 0, 12, fifth, 12]; acc = [1, .5, .7, .5, .85, .5, .7, .5, .95, .5, .7, .55, .85, .55, .7, .6]
        for q in range(16):
            pos = 1 + q / 4
            if not at <= pos < at + beats: continue
            s.put("ost", spicc(bass + 12 + pat[q], r, acc[q], 5, .35, .10), b, pos, 4, 1, 0, r, .003)
            if q % 4 == 0: s.put("bass", spicc(bass, r, .9, 4, .1, .2), b, pos, 4, 1, 0, r, .003)
            if q in (0, 6, 12) if b % 2 else q in (0, 6, 10):                                          # violins answer off the beat
                for m in v[1:]: s.put("stab", spicc(m + 12, r, .85, 5, -.4, .16), b, pos, 4, .6, 0, r, .004)
        for m in v: s.put("pad", strings(m, beats * .6, r, 4, .25, .4, 1, .35, .8, 0, 2300), b, at, 4, .5)
        if at == 1:
            for q, vel, f in ((0, 1, 55), (3, .55, 73.4), (6, .85, 55), (8, .5, 87.3), (10, .6, 73.4), (12, .8, 55), (14, .45, 87.3), (15, .5, 87.3)): s.put("drum", taiko(r, f, vel * r.uniform(.92, 1.05)), b, 1 + q / 4, 4, 1, (f - 68) / 60, r, .004)
            if b % 4 == 0: [s.put("drum", taiko(r, (110, 98, 87.3, 82.4, 73.4, 65.4, 58.3, 55)[k], .4 + .07 * k), b, 3 + k / 4, 4, 1, .4 - .1 * k, r, .004) for k in range(8)]
            for e in range(8): s.put("bell", sleigh(r, .75 if e % 2 == 0 else .45), b, 1 + e / 2, 4, 1, -.5, r)
            for q in (4, 12): s.put("rim", rim(r, .7), b, 1 + q / 4, 4, 1, .3, r)
            if b in (8, 16, 24): s.put("cym", cymbal_swell(r), b, 1, 4)
    return s.mix({"horn": .44, "ost": .95, "bass": .65, "stab": .68, "pad": .55, "drum": .68, "bell": .7, "rim": .3, "cym": .8}, HALL, {"horn": .45, "ost": .2, "bass": .15, "stab": .35, "pad": .4, "drum": .22, "bell": .4, "rim": .3, "cym": .4}), -20


def boss():
    s = Score(24, BAR); r = rng("boss")
    for b, at, beats, bass, v in chords():
        for m in (v[0], v[1], v[2], v[3]): s.put("choir", choir(m, beats * .6 - .05, r, .85 if b > 8 else .45, 6, .25, .5), b, at, 4, .8)
        lo = bass if bass >= N("D2") else bass + 12
        if at == 1:
            for p, d, m, a in ((1, .85, lo, 1.5), (2.5, .5, lo, 1.2), (3, 1.0, lo, 1.5)): s.put("brass", horn_note(m, d, r, a), b, p, 4, 1, .3, r); s.put("brass", horn_note(m + 12, d, r, a * .8), b, p, 4, .55, .1, r)
            if b % 2 == 0: s.put("brass", horn_note(lo + 1, .3, r, 1.7), b, 4.5, 4, .7, .3, r)       # semitone shove into the next bar
            for p, vel in ((1, 1), (2.5, .7), (3, .95), (4.5, .6)): s.put("drum", taiko(r, 36.7, vel, 1.8), b, p, 4, 1, 0, r, .004)
            if b % 4 == 1: s.put("toll", modal(5.0, 146.8 * np.array([.5, 1, 1.19, 1.5, 2, 2.66, 3.01, 4.17]), [3, 2.2, 1.8, 1.2, 1.1, .7, .5, .3], [.7, .9, .8, .3, .9, .3, .4, .3], r, True), b, 1, 4, .5, -.4)
        for m in (lo + 12, lo + 24): s.put("trem", strings(m, beats * .6, r, 5, .1, .3, .2, .9, .6, .3, 2400), b, at, 4, .7)
    return s.mix({"choir": 1.0, "brass": .62, "drum": .7, "toll": .16, "trem": .7}, HALL, {"choir": .55, "brass": .35, "drum": .25, "toll": .8, "trem": .3}), -20


# ------------------------------------------------------------------ menu: "Snowed In"
WALTZ = [("G2", "G3 B3 D4"), ("F#2", "A3 D4 F#4"), ("E2", "G3 B3 E4"), ("B2", "F#3 B3 D4"), ("C3", "G3 C4 E4"), ("B2", "G3 B3 D4"), ("A2", "G3 C4 E4"), ("D2", "A3 D4 F#4"),
         ("G2", "G3 B3 D4"), ("F#2", "A3 D4 F#4"), ("E2", "G3 B3 E4"), ("D2", "F#3 B3 D4"), ("C3", "G3 C4 E4"), ("B2", "G3 D4 G4"), ("D2", "A3 C4 F#4"), ("G2", "G3 B3 D4"),
         ("E2", "G3 B3 E4"), ("B2", "F#3 B3 D4"), ("C3", "G3 C4 E4"), ("G2", "G3 B3 D4"), ("A2", "A3 C4 E4"), ("G2", "G3 B3 E4"), ("C#3", "G3 A3 E4"), ("D2", "F#3 A3 D4"),
         ("G2", "G3 B3 D4"), ("F#2", "A3 D4 F#4"), ("E2", "G3 B3 E4"), ("B2", "F#3 B3 D4"), ("C3", "G3 C4 E4"), ("C3", "G3 C4 Eb4"), ("D2", "F#3 C4 D4"), ("G2", "G3 B3 D4")]
WMEL = """D5 2 G5 1|F#5 2 A5 1|G5 1.5 F#5 .5 E5 1|D5 3|E5 1 G5 1 C6 1|B5 2 G5 1|A5 1.5 B5 .5 C6 1|A5 3|D5 2 G5 1|A5 2 F#5 1|G5 1.5 A5 .5 B5 1|F#5 3|E5 1 G5 1 C6 1|D6 2 B5 1|C6 1 A5 1 F#5 1|G5 3
|B5 2 G5 1|F#5 2 D5 1|E5 1.5 G5 .5 C6 1|B5 3|C6 2 A5 1|B5 2 G5 1|A5 1 G5 1 E5 1|F#5 2 A5 1|D6 2 B5 1|A5 2 D6 1|B5 1.5 A5 .5 G5 1|F#5 2 B5 1|E5 1 G5 1 C6 1|Eb6 2 C6 1|A5 1 C6 1 F#5 1|G5 3""".replace("\n", "")
CELLO = """G3 3|F#3 3|G3 2 F#3 1|D3 3|E3 3|D3 2 E3 1|G3 2 E3 1|A3 3|B3 3|A3 3|G3 2 F#3 1|D3 3|E3 2 G3 1|Eb3 3|D3 2 C4 1|B3 3""".replace("\n", "")


def menu():
    s = Score(32, BAR); r = rng("menu")
    for b, at, m, d in parse(WMEL):
        s.put("cel", celesta(m, r, .6 + .12 * (at == 1) + .06 * r.random(), d * .8), b, at, 3, 1, .12, r, .010)
        if b > 24: s.put("cel", celesta(m - 12, r, .3, d * .8), b, at, 3, 1, .12, r, .012)
        if 25 <= b: s.put("vln", strings(m, d * .8, r, 7, .22, .5, 1.1, 0, .7, -.35, 2300, .3), b, at, 3, .55)
    for b, (bass, v) in enumerate(WALTZ, 1):
        v = [N(x) for x in v.split()]; bs = N(bass); g = .7 if b <= 8 else 1
        s.put("harp", pluck(bs, r, 2.6, .62, .75, 1.3), b, 1, 3, g, -.3, r, .008)
        for k, p in enumerate((1.5, 2, 2.5, 3, 3.5)):
            if b <= 8 and k in (0, 2, 4): continue
            s.put("harp", pluck((v + [v[1] + 12, v[0] + 12])[(0, 1, 2, 3, 2)[k]], r, 2.2, .42 + .06 * (k == 1), .8, 1.0), b, p, 3, g, -.3, r, .008)
        if b > 8:
            for k, m in enumerate(v): s.put("pad", strings(m, 2.35, r, 5, .6, .8, .9, 0, .7, -.3 + .3 * k, 1500, .25), b, 1, 3, .8)
            s.put("bass", strings(bs, 2.3, r, 4, .4, .7, .6, 0, .3, .4, 800), b, 1, 3, .6)
        if b > 16 and b % 2 == 1:
            nx = [N(x) for x in WALTZ[b % 32][1].split()]; s.put("choir", choir(v[2], 2.3, r, .05, 6, .7, .8), b, 1, 3, .7); s.put("choir", choir(nx[2], 2.3, r, .05, 6, .4, .9), b + 1, 1, 3, .7)
        if b > 8: s.put("bell", sleigh(r, .4), b, 1, 3, 1, -.5, r); s.put("bell", sleigh(r, .2), b, 3, 3, 1, -.5, r)
    for b, at, m, d in parse(CELLO): s.put("cello", strings(m, d * .8 + .05, r, 2, .2, .45, 1.5, 0, .15, .3, 1700, .35), b + 16, at, 3, 1.0)
    return s.mix({"cel": .30, "harp": .18, "pad": .5, "bass": .5, "cello": .55, "choir": .55, "vln": .5, "bell": .5}, HALL, {"cel": .5, "harp": .4, "pad": .5, "bass": .3, "cello": .4, "choir": .7, "vln": .5, "bell": .6}), -22


# ------------------------------------------------------------------ stings (not looped)
def sting(kind):
    s = Score(5, BAR); r = rng(kind); e = .25
    if kind == "win":
        for k, m in enumerate(("D4", "F#4", "A4")): s.put("horn", horn_note(N(m), .32, r, 1.0), 1, 1 + k * .5, 4, .9, -.2, r)
        for m, a in (("D5", 1), ("A4", .8), ("F#4", .7), ("D4", .6)): s.put("horn", horn_note(N(m), 2.6, r, 1.15), 1, 2.5, 4, a, -.2, r)
        for m in ("D3", "A3", "D4", "F#4", "A4", "D5", "F#5"): s.put("str", strings(N(m), 2.7, r, 5, .08, 1.0, 1, .25, .8, 0, 3200, .2), 1, 2.5, 4, .7)
        for k, m in enumerate(("D5", "F#5", "A5", "D6", "F#6", "A6", "D7")): s.put("cel", celesta(N(m), r, .65), 1, 2.5 + k * .25, 4, 1, .3, r)
        for p, v in ((1, .5), (1.5, .55), (2, .65), (2.5, 1.0)): s.put("drum", taiko(r, 58, v), 1, p, 4, 1, 0, r)
        for k in range(8): s.put("bell", sleigh(r, .8), 1, 2.5 + k * .5, 4, 1 - k * .08, -.4, r)
    elif kind == "lose":
        for k, (m, d) in enumerate((("A4", 1), ("F4", 1), ("E4", 1), ("D4", 4))): s.put("str", strings(N(m), d * .62, r, 5, .2, .9, 1.2, 0, .6, -.2, 1900, .3), 1, 1 + k, 4, 1.0); s.put("cel", celesta(N(m) + 12, r, .45), 1, 1 + k, 4, 1, .2, r)
        for p, d, c in ((1, 1.2, "D3 A3 D4"), (3, .6, "Bb2 G3 D4"), (4, 2.6, "D2 A2 F3 A3")): [s.put("str", strings(N(m), d, r, 4, .3, 1.0, .8, 0, .7, .2, 1400), 1, p, 4, .7) for m in c.split()]
        s.put("drum", taiko(r, 50, .6, 1.6), 1, 4, 4); s.put("horn", horn_note(N("D3"), 2.0, r, .5), 1, 4, 4, .5, -.3)
    else:       # wave cleared: snow settles
        for k, m in enumerate("D4 F4 A4 C5 D5 F5 A5 D6".split()): s.put("harp", pluck(N(m), r, 2.6, .5, .85, 1.2), 1, 1 + k * .16, 4, 1, -.4 + k * .1, r)
        for m in ("D3", "A3", "D4", "F4", "A4"): s.put("str", strings(N(m), 1.6, r, 5, .35, 1.2, .9, 0, .8, 0, 1900, .5), 1, 1.8, 4, .8)
        for k, m in enumerate(("A5", "D6")): s.put("cel", celesta(N(m), r, .6), 1, 2.4 + k * .5, 4, 1, .2, r)
    out = s.mix({"horn": .3, "str": .7, "cel": .28, "drum": .8, "bell": .6, "harp": .2}, HALL, {"horn": .4, "str": .4, "cel": .5, "drum": .3, "bell": .4, "harp": .4}); out = out[: n_((7.5, 7.5, 5.5)[("win", "lose", "clear").index(kind)])]
    return fade(out, .002, 2.0)


if __name__ == "__main__":
    want = sys.argv[1:] or ["calm", "tension", "combat", "boss", "menu", "win", "lose", "clear"]
    for k in want:
        if k in ("win", "lose", "clear"): x = sting(k); p = os.path.join(OUT, "music", f"sting_{k}"); x = hp(x.T, 25).T; x = limit(x * db(-16 - loudness(x, 1.0)), .84); sf.write(p + ".wav", x, SR, subtype="PCM_24"); os.system(f'ffmpeg -v error -y -i "{p}.wav" -c:a libvorbis -q:a 5 "{p}.ogg"'); os.remove(p + ".wav")
        else: x, lv = globals()[k](); write_loop("music/" + k, x, lv, q=.45)
        print(k, len(x) / SR, flush=True)
