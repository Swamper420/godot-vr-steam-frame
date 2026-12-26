#!/usr/bin/env python3
"""Packs the prop texture arrays. usage: make_textures.py <dir with Poly Haven 1k jpgs> <out dir>
Layers: 0 scuffed plain, 1 pine, 2 scratched metal, 3 packed snow, 4 felt, 5 leather, 6 hessian.
albedo.rgb is normalised to mean 0.5 (shader multiplies by 2 x vertex tint), .a = roughness.
detail.rg = tangent normal (GL), .b = cavity."""
import sys, numpy as np
from PIL import Image, ImageDraw, ImageFilter
src, out = sys.argv[1], sys.argv[2]
S = 512
rng = np.random.default_rng(7)

def noise(beta, lo=1.0):
    f = np.fft.fftfreq(S) * S
    r = np.hypot(*np.meshgrid(f, f)); r[0, 0] = 1
    spec = np.fft.fft2(rng.standard_normal((S, S))) * np.where(r < lo, 0, r ** -beta)
    n = np.real(np.fft.ifft2(spec)); return (n - n.mean()) / n.std()

def normal(h, k):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k; dy = (np.roll(h, 1, 0) - np.roll(h, -1, 0)) * k
    n = np.stack([-dx, -dy, np.ones_like(h)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return n[..., :2] * 0.5 + 0.5

def scan(name, desat):
    d = np.asarray(Image.open(f"{src}/{name}_d.jpg").convert("RGB").resize((S, S), Image.LANCZOS)) / 255.0
    n = np.asarray(Image.open(f"{src}/{name}_n.jpg").convert("RGB").resize((S, S), Image.LANCZOS)) / 255.0
    r = np.asarray(Image.open(f"{src}/{name}_r.jpg").convert("L").resize((S, S), Image.LANCZOS)) / 255.0
    lum = d.mean(-1, keepdims=True); d = d * (1 - desat) + lum * desat
    d = d / d.reshape(-1, 3).mean(0) * 0.5
    cav = np.clip(lum[..., 0] / lum.mean(), 0, 1)
    xy = (n[..., :2] - 0.5); xy = xy / max(np.abs(xy).std() * 16, 1e-3) if np.abs(xy).std() < 0.03 else xy
    return d, r, np.clip(xy + 0.5, 0, 1), cav

def grey(v): return np.repeat(v[..., None], 3, -1)
def scratches(n, w):
    im = Image.new("L", (S * 3, S * 3), 0); dr = ImageDraw.Draw(im)
    for _ in range(n):
        x, y = rng.uniform(0, S, 2); a = rng.uniform(0, np.pi); l = rng.exponential(60) + 8
        for ox in range(3):
            for oy in range(3):
                dr.line([x + ox * S, y + oy * S, x + ox * S + np.cos(a) * l, y + oy * S + np.sin(a) * l], fill=int(rng.uniform(60, 255)), width=w)
    return np.asarray(im.filter(ImageFilter.GaussianBlur(0.6)))[S:2 * S, S:2 * S] / 255.0

layers = []
n0 = noise(1.4, 3); sc = scratches(70, 1)
layers.append((grey(np.clip(0.5 + n0 * 0.02 - sc * 0.04, 0, 1)), np.clip(0.55 + n0 * 0.06 + sc * 0.2, 0, 1), normal(n0 * 0.4 - sc * 0.5, 0.25), np.ones((S, S))))
layers.append(scan("coated_pine", 0.85))
n2, n3, s2 = noise(1.8, 2), noise(0.9, 8), scratches(420, 1)
layers.append((grey(np.clip(0.5 + n2 * 0.045 + n3 * 0.02 + s2 * 0.10, 0, 1)), np.clip(0.42 + n2 * 0.10 + n3 * 0.03 - s2 * 0.12, 0.05, 1), normal(n2 * 0.6 + n3 * 0.15 - s2 * 0.8, 0.2), np.ones((S, S))))
a, b, c = noise(1.9, 2), noise(1.35, 10), noise(0.6, 60)
h = a * 1.0 + b * 0.55 + c * 0.10
layers.append((grey(np.clip(0.5 + b * 0.012 + c * 0.01, 0, 1)), np.clip(0.85 + c * 0.05, 0, 1), normal(h, 0.55), np.clip(0.86 + h * 0.10, 0, 1)))
layers.append(scan("knitted_fleece", 0.6)); layers.append(scan("brown_leather", 0.5)); layers.append(scan("hessian_230", 0.4))
A = np.concatenate([np.dstack([np.clip(d, 0, 1), r]) for d, r, _, _ in layers]); B = np.concatenate([np.dstack([n, c]) for _, _, n, c in layers])
Image.fromarray((A * 255 + 0.5).astype(np.uint8), "RGBA").save(f"{out}/props_albedo.png")
Image.fromarray((np.clip(B, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB").save(f"{out}/props_detail.png")
