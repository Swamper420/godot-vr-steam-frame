"""Checks every generated file (no ears needed): clipping, DC, edge clicks, loudness spread, spectra, loop seams, size.
analyze.py [--sheet out.png name-prefix ...]"""
import glob, os, sys
import numpy as np, soundfile as sf
from dsp import OUT, SR, POST, loudness, kweight


def load(p): return sf.read(p, always_2d=True)


def shots():
    bad = []; groups = {}
    for p in sorted(glob.glob(OUT + "/sfx/**/*.wav", recursive=True)):
        x, sr = load(p); n = os.path.relpath(p, OUT + "/sfx")[:-4]; g, _ = n.rsplit("_", 1); pk = np.abs(x).max(); m = x.mean(1)
        S = np.abs(np.fft.rfft(m)) ** 2; f = np.fft.rfftfreq(len(m), 1 / sr); cen = (S * f).sum() / S.sum(); hi = 10 * np.log10(S[f > 10000].sum() / S.sum() + 1e-9); lo = S[f < 120].sum() / S.sum()
        hop = 256; e = np.array([np.sum(m[i:i + hop] ** 2) for i in range(0, len(m), hop)]); T = 0 if e.sum() == 0 else np.argmax(e) * hop / sr
        groups.setdefault(g, []).append((len(x) / sr, 20 * np.log10(pk), loudness(x), cen, lo, T, m, hi))
        if pk >= .999: bad.append((n, "clips"))
        if abs(x.mean()) > 1e-3: bad.append((n, "DC %.4f" % x.mean()))
        if max(np.abs(x[0]).max(), np.abs(x[-1]).max()) > .004: bad.append((n, "edge click"))
        if not np.isfinite(x).all() or pk < .02: bad.append((n, "silent/NaN"))
    print("%-24s %2s %6s %6s %14s %7s %5s %6s %6s %5s" % ("sound", "n", "dur", "peak", "loudness", "centr", "<120", "t_max", ">10k", "simil"))
    for g, v in groups.items():
        L = [a[2] for a in v]; sim = 0
        for i in range(len(v)):                        # are variations really different? peak cross-correlation
            for j in range(i):
                a, b = v[i][6], v[j][6]; N = 1 << 17; c = np.fft.irfft(np.fft.rfft(a, N) * np.conj(np.fft.rfft(b, N))); sim = max(sim, np.abs(c).max() / np.sqrt((a ** 2).sum() * (b ** 2).sum()))
        print("%-24s %2d %6.2f %6.1f %6.1f..%6.1f %7.0f %5.2f %6.3f %6.1f %5.2f" % (g, len(v), np.mean([a[0] for a in v]), max(a[1] for a in v), min(L), max(L), np.mean([a[3] for a in v]), np.mean([a[4] for a in v]), np.mean([a[5] for a in v]), np.mean([a[7] for a in v]), sim))
        if max(L) - min(L) > 3: bad.append((g, "loudness spread %.1f dB" % (max(L) - min(L))))
    return bad


def loops():
    bad = []
    for p in sorted(glob.glob(OUT + "/loops/*.ogg") + glob.glob(OUT + "/music/*.ogg")):
        x, sr = load(p); n = os.path.relpath(p, OUT); pk = np.abs(x).max()
        if "sting" not in n: a = x[-POST:].copy(); x = x[:-POST]; f = np.linspace(0, 1, 256)[:, None]; x[:256] = x[:256] * f + a[:256] * (1 - f)      # what the engine plays
        y = np.concatenate([x[-sr:], x[:sr]])
        # seam: the largest second difference at the join against the distribution inside the loop
        d2 = np.abs(np.diff(y, 2, axis=0)).max(1); seam = d2[sr - 2:sr + 1].max(); ref = np.percentile(d2[sr - 1500:sr + 1500], 99)      # the join itself against the 70 ms around it
        w = 2048; r = np.sqrt([np.mean(x[i:i + w] ** 2) for i in range(0, len(x) - w, w)]); jump = 20 * np.log10((np.sqrt(np.mean(x[:w] ** 2)) + 1e-6) / (np.sqrt(np.mean(x[-w:] ** 2)) + 1e-6))
        nj = np.abs(20 * np.log10((r[1:] + 1e-6) / (r[:-1] + 1e-6)))
        print("%-26s %7.3fs %9d smp peak %5.1f dB  LUFS~%6.1f  DC %+.5f  seam %.4f (p99 around %.4f)  level step at seam %+.1f dB (p95 inside %.1f)  L/R corr %.2f" % (n, len(x) / sr, len(x), 20 * np.log10(pk), loudness(x, None), x.mean(), seam, ref, jump, np.percentile(nj, 95), np.corrcoef(x.T)[0, 1] if x.shape[1] > 1 else 1))
        if pk >= .999: bad.append((n, "clips"))
        if abs(x.mean()) > 1e-3: bad.append((n, "DC"))
        if "sting" not in n and "win" not in n and "lose" not in n and seam > max(1.5 * ref, .0005): bad.append((n, "seam click"))
    return bad


def sheet(out, names, cols=6):
    import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt; from scipy import signal
    fs = [p for n in names for p in sorted(glob.glob(OUT + "/" + n + ".*")) if not p.endswith(".import")][:60]; rows = -(-len(fs) // cols)
    fig, ax = plt.subplots(rows, cols, figsize=(cols * 2.9, rows * 1.9), squeeze=False)
    for a in ax.flat: a.axis("off")
    for p, a in zip(fs, ax.flat):
        x, sr = load(p); m = x.mean(1); n = 1024 if len(m) < 4 * sr else 4096; f, t, Z = signal.stft(m, sr, nperseg=n, noverlap=n * 3 // 4 if len(m) < 4 * sr else n // 2)
        D = 20 * np.log10(np.abs(Z) + 1e-7); a.axis("on"); a.pcolormesh(t, f[1:], D[1:], vmin=D.max() - 75, vmax=D.max(), cmap="magma", shading="auto", rasterized=True)
        a.set_yscale("log"); a.set_ylim(40, 16000); a.set_title(os.path.relpath(p, OUT)[:-4].replace("sfx/", ""), fontsize=7, pad=2); a.tick_params(labelsize=5, length=2, pad=1)
    fig.tight_layout(pad=.4); fig.savefig(out, dpi=105)


if __name__ == "__main__":
    if "--sheet" in sys.argv: sheet(sys.argv[2], sys.argv[3:]); sys.exit()
    bad = shots() + loops(); size = sum(os.path.getsize(p) for p in glob.glob(OUT + "/**/*", recursive=True) if os.path.isfile(p)); print("size %.1f MB" % (size / 1e6)); print("PROBLEMS:", bad or "none")
