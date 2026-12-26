"""Small physical-modelling toolkit. Everything returns float64 numpy arrays at SR."""
import os, zlib
import numpy as np
from numba import njit
from scipy import signal
import soundfile as sf

SR = 44100
POST = 2048      # keep in step with sound_bank.gd
OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def rng(*key):
    return np.random.default_rng(zlib.crc32(repr(key).encode()))


def n_(sec): return int(round(sec * SR))
def t_(sec): return np.arange(n_(sec)) / SR
def db(x): return 10 ** (x / 20)


# ------------------------------------------------------------------ filters
def lp(x, f, order=2): return signal.sosfilt(signal.butter(order, min(f, SR * .49), "low", fs=SR, output="sos"), x)
def hp(x, f, order=2): return signal.sosfilt(signal.butter(order, f, "high", fs=SR, output="sos"), x)
def bp(x, a, b, order=2): return signal.sosfilt(signal.butter(order, [a, min(b, SR * .49)], "band", fs=SR, output="sos"), x)


def peak(x, f, gain_db, q=1.0):
    A = 10 ** (gain_db / 40); w = 2 * np.pi * f / SR; al = np.sin(w) / (2 * q); c = np.cos(w)
    b = np.array([1 + al * A, -2 * c, 1 - al * A]); a = np.array([1 + al / A, -2 * c, 1 - al / A])
    return signal.lfilter(b / a[0], a / a[0], x)


@njit(cache=True, fastmath=True)
def _svf(x, f, q, mode):
    """Time-varying topology-preserving state variable filter. mode 0 low, 1 band (unit peak), 2 high."""
    ic1 = 0.0; ic2 = 0.0; y = np.empty_like(x)
    for i in range(len(x)):
        g = np.tan(np.pi * min(f[i], 20000.0) / 44100.0); k = 1.0 / q[i]
        a1 = 1.0 / (1.0 + g * (g + k)); a2 = g * a1; a3 = g * a2
        v3 = x[i] - ic2; v1 = a1 * ic1 + a2 * v3; v2 = ic2 + a2 * ic1 + a3 * v3
        ic1 = 2 * v1 - ic1; ic2 = 2 * v2 - ic2
        y[i] = v2 if mode == 0 else (k * v1 if mode == 1 else x[i] - k * v1 - v2)
    return y


def svf(x, f, q=0.7, mode="low"):
    f = np.broadcast_to(np.asarray(f, float), x.shape).copy(); q = np.broadcast_to(np.asarray(q, float), x.shape).copy()
    return _svf(x.astype(float), f, q, {"low": 0, "band": 1, "high": 2}[mode])


# ------------------------------------------------------------------ noise, envelopes
def white(n, r): return r.standard_normal(n)


def colored(n, r, slope):
    """Circular noise with a spectral slope in dB/octave (pink = -3)."""
    X = np.fft.rfft(r.standard_normal(n)); f = np.fft.rfftfreq(n, 1 / SR); f[0] = f[1]
    X *= (f / 1000.0) ** (slope / 6.02); X[0] = 0
    y = np.fft.irfft(X, n); return y / np.sqrt(np.mean(y ** 2))


def env(points, n=None, curve=1.0):
    """points = [(sec, value), ...], linear between; curve>1 bends decays."""
    p = np.array(points, float); n = n or n_(p[-1, 0])
    return np.interp(np.arange(n) / SR, p[:, 0], p[:, 1]) ** curve


def expdec(n, tau, attack=0.0005):
    t = np.arange(n) / SR; return np.exp(-t / tau) * np.minimum(1, t / attack)


def smooth_rand(n, r, rate, circular=False):
    """Band-limited random curve, about N(0,1), changing `rate` times a second."""
    k = max(4, int(n / SR * rate) + 1); p = r.standard_normal(k)
    x = np.arange(n) / n * k
    if not circular: p = np.r_[p, p[-3:]]
    i = np.floor(x).astype(int); f = x - i; g = lambda o: p[(i + o) % len(p)]
    a, b, c, d = g(-1) if circular else p[np.maximum(i - 1, 0)], g(0), g(1), g(2)
    return b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))


def fade(x, a=0.002, b=0.01):
    x = x.copy(); na, nb = max(1, n_(a)), max(1, n_(b))
    w = np.ones(len(x)); w[:na] = np.sin(np.linspace(0, np.pi / 2, na)) ** 2; w[-nb:] *= np.cos(np.linspace(0, np.pi / 2, nb)) ** 2
    return (x.T * w).T


def add(dst, src, at=0.0, g=1.0):
    i = n_(at); m = min(len(src), len(dst) - i)
    if m > 0: dst[i:i + m] += src[:m] * g
    return dst


def rms(x): return np.sqrt(np.mean(np.square(x)) + 1e-20)
def norm(x, p=1.0): return x * (p / (np.max(np.abs(x)) + 1e-12))
def sat(x, d=1.0): return np.tanh(x * d) / np.tanh(d)


# ------------------------------------------------------------------ granular fracture (snow, ice, grit)
@njit(cache=True, fastmath=True)
def _grains(out, at, amp, f, tau, mix, seed):
    np.random.seed(seed); n = len(out)
    for k in range(len(at)):
        L = int(min(tau[k] * 7 * 44100, 9000)); i0 = int(at[k] * 44100)
        w = 2 * np.pi * f[k] / 44100; ph = np.random.random() * 6.283; d = np.exp(-1.0 / (tau[k] * 44100)); e = amp[k]
        lpz = 0.0; c = 1 - np.exp(-w)
        att = max(2, int(0.18 / f[k] * 44100))
        for j in range(L):
            i = i0 + j
            if i >= n: break
            lpz += c * (np.random.normal() - lpz)
            a = e * (j / att if j < att else 1.0)
            out[i] += a * ((1 - mix) * np.sin(w * j + ph) + mix * 1.6 * lpz)
            e *= d


def grains(dur, r, density, fmed=2600.0, fspread=0.55, tau=(0.0004, 0.004), power=1.6, mix=0.6, amp=None, at=None):
    """A crushed granular medium: a Poisson train of micro-fractures with heavy-tailed energies.
    density: events/s, a scalar or a function of time; amp: envelope function of time."""
    n = n_(dur)
    if at is None:
        grid = np.linspace(0, dur, 512, endpoint=False)
        lam = np.maximum(np.array([density(t) if callable(density) else density for t in grid], float), 0) * (dur / 512)
        at = np.concatenate([g + r.random(c) * dur / 512 for g, c in zip(grid, r.poisson(lam)) if c] or [np.zeros(0)])
    m = len(at); a = np.minimum((r.pareto(power, m) + 0.15), 12.0)
    if amp is not None: a = a * np.array([amp(t) for t in at], float)
    f = np.clip(fmed * np.exp(r.standard_normal(m) * fspread), 120, 15000)
    tau_ = tau[0] * (tau[1] / tau[0]) ** r.random(m) * np.sqrt(2500 / f).clip(.4, 2.5)
    out = np.zeros(n); _grains(out, at, a, f, tau_, mix, int(r.integers(1 << 30)))
    return out


# ------------------------------------------------------------------ solids
def modal(dur, freqs, taus, amps, r=None, phase=False, glide=0.0, glide_tau=0.03):
    """Sum of damped modes, optionally with a slight tension glide (plates and membranes hit hard)."""
    t = t_(dur); y = np.zeros(len(t)); warp = t + glide * glide_tau * (1 - np.exp(-t / glide_tau))
    for f, ta, a in zip(freqs, taus, amps):
        if f > 18000: continue
        ph = r.random() * 6.283 if (phase and r is not None) else 0.0
        L = min(len(t), n_(ta * 9) + 1)
        y[:L] += a * np.exp(-t[:L] / ta) * np.sin(2 * np.pi * f * warp[:L] + ph)
    return y


def strike(ms, r, noise=0.3):
    """Force pulse of a contact lasting ms, half-sine plus roughness."""
    m = max(3, n_(ms / 1000)); p = np.sin(np.linspace(0, np.pi, m)); return p * (1 + noise * r.standard_normal(m))


def hit_body(exc, body):  # excitation convolved with a modal body
    return signal.fftconvolve(exc, body)[:len(body)]


def thump(dur, f0, f1, tau, r=None, glide=0.02, click=0.0):
    """Low-frequency volume displacement whose pitch relaxes from f0 to f1."""
    t = t_(dur); f = f1 + (f0 - f1) * np.exp(-t / glide); y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / tau) * np.minimum(1, t / 0.002)
    return y


# ------------------------------------------------------------------ voices
@njit(cache=True, fastmath=True)
def _glottal(f, oq, seed, jit, shim):
    """LF-like glottal flow derivative from an f0 curve, with jitter and shimmer."""
    np.random.seed(seed); y = np.zeros(len(f)); ph = 0.0; a = 1.0; j = 1.0
    for i in range(len(f)):
        ph += f[i] * j / 44100.0
        if ph >= 1.0:
            ph -= 1.0; a = 1.0 + shim * np.random.normal(); j = 1.0 + jit * np.random.normal()
        o = oq[i]
        if ph < o:
            x = ph / o; y[i] = a * (np.sin(np.pi * x) * (1 - 0.2 * x) + (-2.2 if x > 0.93 else 0.0) * (x - 0.93) / 0.07)
        else:
            y[i] = -a * 0.9 * np.exp(-(ph - o) * 30.0)
    return y


def glottal(f, r, oq=0.6, jit=0.01, shim=0.05):
    y = _glottal(np.asarray(f, float), np.broadcast_to(np.asarray(oq, float), np.shape(f)).copy(), int(r.integers(1 << 30)), jit, shim)
    return hp(y, 25)


def formants(x, table, g=1.0):
    """table: list of (freq or curve, bandwidth, gain dB) resonators in parallel."""
    y = np.zeros(len(x))
    for f, bw, gdb in table:
        fa = np.broadcast_to(np.asarray(f, float), x.shape)
        y += svf(x, fa, np.maximum(fa / bw, .5), "band") * db(gdb)
    return y * g


# ------------------------------------------------------------------ space
def impulse(dur, r, t60=1.6, damp=4000.0, pre=0.012, width=1.0, dark=0.4):
    """Stereo room response: sparse early taps followed by noise whose highs die sooner."""
    n = n_(dur); out = np.zeros((n, 2)); t = np.arange(n) / SR
    for c in range(2):
        for lo, hi, k in ((60, 400, 1.15), (400, 1500, 1.0), (1500, 5000, dark + .25), (5000, 12000, dark)):
            tau = t60 * k / 6.91
            out[:, c] += bp(r.standard_normal(n), lo, hi) * np.exp(-t / tau) * (1 if hi <= damp else db(-6 * np.log2(hi / damp)))
        out[:, c] *= np.clip((t - pre) / 0.02, 0, 1)
        for _ in range(9):
            add(out[:, c], np.array([r.choice([-1, 1]) * r.uniform(1, 3)]), pre + r.random() ** 1.5 * 0.07)
    m = out.mean(1, keepdims=True); out = m + (out - m) * width
    return out / np.sqrt(np.sum(out ** 2) / 2)


def reverb(x, ir, wet=0.3, circular=False, extra=0.0):
    x = np.atleast_2d(x.T).T; x = np.repeat(x, 2, 1) if x.shape[1] == 1 else x
    if circular:
        n = len(x); h = np.zeros((n, 2)); h[:min(n, len(ir))] = ir[:n]
        w = np.fft.irfft(np.fft.rfft(x, axis=0) * np.fft.rfft(h, axis=0), n, axis=0); return x + wet * w
    x = np.vstack([x, np.zeros((n_(extra), 2))]) if extra else x
    w = np.stack([signal.fftconvolve(x[:, c], ir[:, c])[:len(x)] for c in range(2)], 1); return x + wet * w


# ------------------------------------------------------------------ loudness and files
def kweight(x):
    b, a = [1.53512485958697, -2.69169618940638, 1.19839281085285], [1.0, -1.69065929318241, 0.73248077421585]
    x = signal.lfilter(b, a, x, axis=0); return hp(x.T, 38).T if x.ndim > 1 else hp(x, 38)


def loudness(x, win=0.1):
    """Highest K-weighted level over any `win` seconds, dB (one-shots); win=None: whole signal (loops)."""
    y = kweight(x) ** 2; y = y.mean(1) if y.ndim > 1 else y
    if win is None or len(y) <= n_(win): return 10 * np.log10(np.sum(y) / (len(y) if win is None else n_(win)) + 1e-12)
    c = np.cumsum(np.r_[0, y]); w = n_(win); return 10 * np.log10(np.max(c[w:] - c[:-w]) / w + 1e-12)


def limit(x, ceiling=0.89, rel=0.06, circular=False):
    """Look-ahead peak limiter (transparent up to a few dB)."""
    a = np.abs(x).max(1) if x.ndim > 1 else np.abs(x)
    if a.max() <= ceiling: return x
    if circular: k = n_(1.0); a = np.r_[a[-k:], a, a[:k]]
    need = np.minimum(1, ceiling / (a + 1e-12)); L = n_(0.003)
    from scipy.ndimage import minimum_filter1d
    g = minimum_filter1d(need, 2 * L + 1); g = _release(g, np.exp(-1 / (rel * SR)))
    w = np.hanning(2 * L + 3)[1:-1]; g = np.convolve(np.pad(g, L, mode="edge"), w / w.sum(), "valid")
    if circular: g = g[k:-k]
    g = np.minimum(g, np.minimum(1, ceiling / ((np.abs(x).max(1) if x.ndim > 1 else np.abs(x)) + 1e-12)) + 1e-9)
    return (x.T * g).T


@njit(cache=True)
def _release(g, c):
    y = np.empty_like(g); s = 1.0
    for i in range(len(g)):
        s = g[i] if g[i] < s else 1 - (1 - s) * c if (1 - (1 - s) * c) < g[i] else g[i]
        y[i] = s
    return y


def trim(x, thr=-54):
    a = np.abs(x).max(1) if x.ndim > 1 else np.abs(x); k = np.nonzero(a > a.max() * db(thr))[0]
    return x[: min(len(x), k[-1] + n_(0.02))] if len(k) else x


def write_shot(name, x, level=-18.0, ceiling=-1.0, stereo=False, hpf=28, fades=(0.0008, 0.025), sr=SR):
    """One-shot: DC-free, trimmed, set to a common momentary loudness, limited, dithered 16-bit WAV."""
    if x.ndim > 1 and not stereo: x = x.mean(1)       # positional sounds must be mono
    x = hp(x.T, hpf).T if x.ndim > 1 else hp(x, hpf)
    x = trim(x); a = np.abs(x).max(1) if x.ndim > 1 else np.abs(x); k = max(1, len(a) // 12)
    if a[-k:].max() > a.max() * db(-45): x = fade(x, 0, len(a) / SR * .3)          # still ringing where the model was cut off
    x = fade(x, *fades); x = x * db(level - loudness(x))
    x = limit(x, db(ceiling)); r = rng(name); x = x + (r.random(x.shape) - r.random(x.shape)) / 65536
    S = np.abs(np.fft.rfft(x, axis=0)) ** 2; k = int(len(S) * 9000 / (SR / 2))
    if S[k:].sum() < S.sum() * 10 ** -5.5: x = signal.resample_poly(x, 1, 2, axis=0); sr = SR // 2     # nothing up there: save memory
    p = os.path.join(OUT, "sfx", name + ".wav"); os.makedirs(os.path.dirname(p), exist_ok=True); sf.write(p, x, sr, subtype="PCM_16")


def write_loop(path, x, level, ceiling=-1.5, q=0.45):
    """Loop: x is circular by construction. Encoded to Vorbis; length is a whole number of samples."""
    X = np.fft.rfft(x, axis=0); f = np.fft.rfftfreq(len(x), 1 / SR); g = 1 / np.sqrt(1 + (22 / np.maximum(f, 1e-6)) ** 8)
    x = np.fft.irfft((X.T * g).T, len(x), axis=0)
    y = np.concatenate([x, x]); lv = loudness(y, None); x = x * db(level - lv); x = limit(x, db(ceiling), circular=True)
    p = os.path.join(OUT, path + ".ogg"); os.makedirs(os.path.dirname(p), exist_ok=True)
    # The first POST samples follow the end once more: the engine crossfades 256 samples there, which hides the codec's edges.
    w = p[:-4] + ".tmp.wav"; sf.write(w, np.concatenate([x, x[:POST]]), SR, subtype="PCM_24")
    os.system(f'ffmpeg -v error -y -i "{w}" -c:a libvorbis -q:a {q * 10:.1f} "{p}"'); os.remove(w)
