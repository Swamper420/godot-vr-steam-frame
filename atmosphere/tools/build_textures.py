"""Packs CC0 Poly Haven sources into atmosphere/textures. usage: python3 -I build_textures.py <src dir> <out dir>"""
import sys, numpy as np
from PIL import Image
SRC, OUT = sys.argv[1], sys.argv[2]
rng = np.random.default_rng(7)

def load(n, size=1024):
    a = Image.open(f"{SRC}/{n}.png")
    if a.mode in ("LA", "I;16", "I", "I;16B"):
        arr = np.asarray(a if a.mode != "LA" else a.getchannel(0)).astype(np.float32)
        arr /= 65535.0 if arr.max() > 255 else 255.0
        k = arr.shape[0] // size
        return arr.reshape(size, k, size, k).mean((1, 3))
    arr = np.asarray(a.convert("RGB") if a.mode != "L" else a).astype(np.float32) / 255.0
    k = arr.shape[0] // size
    return arr.reshape(size, k, size, k, -1).mean((1, 3)).squeeze()

def blur(a, s):  # periodic gaussian, sigma in px
    f = np.fft.rfft2(a)
    fy = np.fft.fftfreq(a.shape[0])[:, None]; fx = np.fft.rfftfreq(a.shape[1])[None]
    return np.fft.irfft2(f * np.exp(-2 * (np.pi * s) ** 2 * (fx**2 + fy**2)), a.shape)

def noise(size, lo, hi, slope, ax=1.0, ay=1.0):  # periodic band-limited noise, frequencies in cycles per tile
    fy = np.fft.fftfreq(size)[:, None] * size * ay; fx = np.fft.rfftfreq(size)[None] * size * ax
    r = np.sqrt(fx**2 + fy**2)
    amp = np.where((r >= lo) & (r <= hi), np.maximum(r, 1e-3) ** -slope, 0)
    n = np.fft.irfft2(np.fft.rfft2(rng.standard_normal((size, size))) * amp, (size, size))
    return (n - n.mean()) / n.std()

def unit(a, lo=0.3, hi=99.7):
    p, q = np.percentile(a, [lo, hi]); return np.clip((a - p) / (q - p), 0, 1)

def save(name, *ch):
    a = np.stack([np.clip(c, 0, 1) for c in ch], -1)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8), "RGBA" if len(ch) == 4 else "RGB").save(f"{OUT}/{name}.png", optimize=True)

def grad(h, scale):
    return -(np.roll(h, -1, 1) - np.roll(h, 1, 1)) * scale, -(np.roll(h, -1, 0) - np.roll(h, 1, 0)) * scale

# fresh powder: keep the scan's grain, remove its big recognisable features, add soft clumps
n = load("snow_02_nor_gl"); h = load("snow_02_disp")
nx, ny = n[..., 0] * 2 - 1, -(n[..., 1] * 2 - 1)      # +y down = +z world for uv = xz
nx -= blur(nx, 26); ny -= blur(ny, 26)
clump = noise(1024, 6, 60, 1.6)
gx, gy = grad(clump, 0.55)
nx = np.clip(nx * 1.1, -.5, .5) + gx; ny = np.clip(ny * 1.1, -.5, .5) + gy
hh = unit(h - blur(h, 40)) * 0.45 + unit(clump) * 0.55
save("snow_fresh", nx * .5 + .5, ny * .5 + .5, hh, unit(load("snow_02_rough")))

# trodden street snow: real boot prints and ruts
n = load("snow_01_nor_gl"); h = load("snow_01_disp"); d = load("snow_01_diff").mean(-1); ao = load("snow_01_ao")
nx, ny = n[..., 0] * 2 - 1, -(n[..., 1] * 2 - 1)
save("snow_packed", nx * .5 + .5, ny * .5 + .5, unit(h), np.clip(unit(d) * .6 + ao * .4, 0, 1))

# bare street: fan-pattern setts
n = load("patterned_cobblestone_nor_gl"); h = load("patterned_cobblestone_disp"); d = load("patterned_cobblestone_diff").mean(-1)
save("cobble", n[..., 0], 1 - n[..., 1], unit(h), unit(d))

# macro: RG = gradient of wind-shaped undulation, B = patch noise, A = stretched streak noise (spindrift)
S = 512
dune = noise(S, 2, 26, 1.7, 1.0, 1.7)
gx, gy = grad(dune, 3.2)
streak = noise(S, 3, 90, 1.15, 5.0, 1.0)
save("snow_macro", gx * .5 + .5, gy * .5 + .5, unit(noise(S, 2, 40, 1.4)), unit(streak))

# crystals: RG = facet tilt, B = brightness, A = phase
a = rng.random((256, 256, 4)); save("snow_crystals", *[a[..., i] for i in range(4)])

# snowflake sprites 4x (soft clumps of dendrites), alpha in L
def flakes():
    c = 64; im = np.zeros((c, c * 4), np.float32); y, x = np.mgrid[0:c, 0:c] / (c - 1) * 2 - 1
    for i in range(4):
        f = np.zeros((c, c))
        for _ in range(9 + i * 3):
            px, py = rng.normal(0, .23, 2); r = rng.uniform(.10, .24)
            f += np.exp(-((x - px) ** 2 + (y - py) ** 2) / r**2) * rng.uniform(.4, 1)
        rr = np.sqrt(x**2 + y**2)
        im[:, i * c:(i + 1) * c] = np.clip(f, 0, 1) * np.clip((1 - rr) * 4, 0, 1)
    Image.fromarray((im * 255).astype(np.uint8), "L").save(f"{OUT}/flakes.png")
flakes()

# --- skies: upper hemisphere only, sun clipped (the DirectionalLight supplies it)
def read_hdr(p):
    b = open(p, "rb").read(); i = b.index(b"\n\n") + 2; j = b.index(b"\n", i)
    t = b[i:j].split(); H, W = int(t[1]), int(t[3]); p = j + 1
    out = np.zeros((H, W, 4), np.uint8); buf = np.frombuffer(b, np.uint8)
    for yy in range(H):
        assert buf[p] == 2 and buf[p + 1] == 2; p += 4
        for c in range(4):
            xx = 0
            while xx < W:
                k = int(buf[p]); p += 1
                if k > 128: out[yy, xx:xx + k - 128, c] = buf[p]; p += 1; xx += k - 128
                else: out[yy, xx:xx + k, c] = buf[p:p + k]; p += k; xx += k
    e = np.ldexp(1.0, out[..., 3].astype(int) - 136)
    return out[..., :3] * e[..., None]

def write_hdr(p, a):
    m = a.max(-1); e = np.zeros(m.shape, int); f = np.zeros(m.shape); ok = m > 1e-9
    f[ok], e[ok] = np.frexp(m[ok]); s = np.where(ok, f * 256 / np.maximum(m, 1e-9), 0)
    o = np.concatenate([np.clip(a * s[..., None], 0, 255).astype(np.uint8), np.where(ok, e + 128, 0)[..., None].astype(np.uint8)], -1)
    open(p, "wb").write(b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y %d +X %d\n" % a.shape[:2] + o.tobytes())

for name, src in dict(day="rocky_ridge_puresky", golden="belfast_sunset_puresky", dusk="qwantani_dusk_2_puresky", night="kloppenheim_02_puresky", overcast="snow_field_2_puresky", broken="kloppenheim_07_puresky").items():
    a = read_hdr(f"{SRC}/{src}.hdr"); a = a[:528]
    lum = a.mean(-1); i = np.unravel_index(np.argmax(blur(np.minimum(lum, 1e4), 3)), lum.shape)
    med = np.median(lum); cap = med * (5 if name != "night" else 14)
    k = np.minimum(1, cap / np.maximum(lum, 1e-9)); a = a * k[..., None] / med * 0.5
    a = a[:512]
    print(name, "sun u=%.3f elev=%.1f" % (i[1] / 2048, 90 - i[0] / 1024 * 180), "median", med)
    write_hdr(f"{OUT}/sky_{name}.hdr", a)
    Image.fromarray((np.clip(a / (1 + a), 0, 1) ** .4545 * 255).astype(np.uint8)).save(f"{SRC}/prev_{name}.png")
