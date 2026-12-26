#!/usr/bin/env python3
"""Generates the UI textures: frost fern corner, enamel plate nine-patches, snow blob atlas. Run: python3 -I ui/look/build_textures.py"""
import math, os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
H = os.path.dirname(os.path.abspath(__file__))
rnd = random.Random(7)

def noise(n, cells, seed):
    r = np.random.default_rng(seed); g = r.random((cells+1, cells+1)).astype('f4')
    return np.asarray(Image.fromarray(g).resize((n, n), Image.BICUBIC))
def fbm(n, seed, base=4, oct=5):
    o = np.zeros((n, n), 'f4'); a = .5
    for i in range(oct): o += a*noise(n, base*2**i, seed+i); a *= .5
    return o

# ---- frost: window ferns growing out of the top-left corner ----
N, SS = 1024, 2
im = Image.new('L', (N*SS, N*SS), 0); d = ImageDraw.Draw(im)
def line(x0, y0, x1, y1, w, a):
    if a < 4: return
    d.line([(x0*SS, y0*SS), (x1*SS, y1*SS)], fill=int(min(a, 255)), width=max(1, round(w*SS)))
def fern(x, y, ang, L, w, a, depth, curl):
    step = 5.0 if depth == 0 else 3.6
    n = int(L/step); side = 1
    for i in range(n):
        t = i/max(n, 1)
        ang += curl*step/100 + rnd.uniform(-.018, .018)
        nx, ny = x+math.cos(ang)*step, y+math.sin(ang)*step
        fade = (1-t)**.7
        line(x, y, nx, ny, w*(1-.65*t), a*(.35+.65*fade))
        if depth < 3 and i > 1 and i % (2 if depth else 2) == 0:
            for s in (1, -1):
                l = L*(.40 if depth == 0 else .34)*(math.sin(math.pi*min(1, t*.86+.14))**.8)*rnd.uniform(.72, 1.1)
                if l > 5: fern(nx, ny, ang+s*rnd.uniform(.86, 1.08), l, w*.56, a*(.78-.12*depth), depth+1, -s*curl*.2+s*rnd.uniform(-.5, .1))
        x, y = nx, ny
seeds = []
for k in range(17):                       # along both frame edges, longest at the corner
    t = (k/16)**1.15
    for horiz in (0, 1):
        p = 12+t*900*rnd.uniform(.93, 1.05); L = (330*(1-t)**1.25+46)*rnd.uniform(.72, 1.12)
        a = (math.pi/2 if horiz else 0) + rnd.uniform(-.42, .42) + (-.25 if horiz else .25)*(1-t)
        seeds.append((p if horiz else -4, -4 if horiz else p, a, L, 235*(1-.55*t)))
rnd.shuffle(seeds)
for x, y, a, L, al in seeds: fern(x, y, a, L, 3.0, al, 0, rnd.uniform(-.55, .55))
fr = np.asarray(im.resize((N, N), Image.LANCZOS), 'f4')/255
soft = np.asarray(im.resize((N, N), Image.LANCZOS).filter(ImageFilter.GaussianBlur(7)), 'f4')/255
yy, xx = np.mgrid[0:N, 0:N].astype('f4')/N
edge = np.minimum(xx, yy); corner = np.hypot(xx, yy)
f = fbm(N, 3)
haze = np.clip(1-edge*7/(.35+1.1*np.clip(1-corner, 0, 1))-(.62-f)*1.1, 0, 1)**1.5*np.clip(1.08-corner*.92, 0, 1)
grain = fbm(N, 40, 64, 3)
out = np.clip(fr*.92+soft*.42+haze*(.34+.40*grain), 0, 1)*np.clip((1.0-np.maximum(xx, yy))*6, 0, 1)
a = (out*255).astype('u1')
Image.merge('RGBA', [Image.new('L', (N, N), 255)]*3+[Image.fromarray(a)]).save(f'{H}/frost.png')

# ---- enamel plates (nine-patch, drawn at 1/3 scale by plate_box.gd: 96 units, 36 unit margins) ----
def plate(name, fill, lineC, grad=.12, fillA=255, outer=0):
    n, z = 288, 4; m = n*z; q = 3*z
    mask = Image.new('L', (m, m), 0); md = ImageDraw.Draw(mask)
    def notched(dr, inset, r, col, cx=0):
        i = inset*q; dr.rectangle([i, i, m-1-i, m-1-i], fill=col)
        rr = r*q
        for X in (cx*q, m-1-cx*q):
            for Y in (cx*q, m-1-cx*q): dr.ellipse([X-rr, Y-rr, X+rr, Y+rr], fill=0)
    notched(md, 0, 17, 255)
    ln = Image.new('L', (m, m), 0); ld = ImageDraw.Draw(ln); notched(ld, 6, 24, 255)
    inn = Image.new('L', (m, m), 0); idr = ImageDraw.Draw(inn); notched(idr, 9.5, 28, 255)
    ring = np.clip(np.asarray(ln, 'f4')-np.asarray(inn, 'f4'), 0, 255)/255; M = np.asarray(mask, 'f4')/255
    y = np.linspace(0, 1, m, dtype='f4')[:, None]*np.ones((m, m), 'f4')
    rgb = np.zeros((m, m, 4), 'f4')
    for c in range(3):
        base = fill[c]/255*(1+grad*(1-2*y)); rgb[..., c] = base*(1-ring)+lineC[c]/255*ring
    rgb[..., 3] = np.maximum(M*fillA/255, ring*M)
    rgb[..., :3] *= rgb[..., 3:4]
    sm = rgb.reshape(n, z, n, z, 4).mean((1, 3)); al = np.maximum(sm[..., 3:4], 1e-4)
    sm[..., :3] = np.clip(sm[..., :3]/al, 0, 1)
    Image.fromarray((np.clip(sm, 0, 1)*255+.5).astype('u1'), 'RGBA').save(f'{H}/{name}.png')
plate('plate_blue', (30, 74, 138), (232, 240, 250))
plate('plate_lamp', (255, 180, 80), (92, 52, 10), .06)
plate('plate_card', (24, 43, 73), (92, 124, 170), .10)
plate('plate_card_on', (30, 74, 138), (255, 180, 80), .12)
plate('plate_pane', (15, 28, 50), (70, 98, 140), .10)

# ---- snow blobs for goggles / couch visor: 4 lumpy splats in RG = height, alpha edge ----
B = 512; T = np.zeros((B, B, 4), 'u1')
for i in range(4):
    n = 256; f1 = fbm(n, 100+i*9, 3); f2 = fbm(n, 200+i*9, 10, 4)
    Y, X = np.mgrid[0:n, 0:n].astype('f4')/n*2-1
    ang = np.arctan2(Y, X); r = np.hypot(X, Y)
    r2 = random.Random(i+3); spokes = sum(r2.uniform(.03, .09)*np.sin(ang*k+r2.uniform(0, 6.3)) for k in range(2, 11))
    h = .62+spokes*np.clip(r*1.8-.25, 0, 1)-r+(f1-.48)*.75+(f2-.48)*.5
    for _ in range(26):                          # crumbs thrown outwards
        an, rr, s = r2.uniform(0, 6.283), r2.uniform(.55, .9), r2.uniform(.015, .055)
        h = np.maximum(h, (s-np.hypot(X-rr*math.cos(an), Y-rr*math.sin(an)))*3)
    h *= np.clip((1-np.maximum(abs(X), abs(Y)))*8, 0, 1)
    al = np.clip(h*7, 0, 1); hh = np.clip(np.clip(h, 0, 1)**.5*.8+(f2-.4)*.6, 0, 1)
    gy, gx = np.gradient(np.asarray(Image.fromarray((hh*255).astype('u1')).filter(ImageFilter.GaussianBlur(1.6)), 'f4')/255)
    nx, ny = np.clip(.5-gx*6, 0, 1), np.clip(.5-gy*6, 0, 1)
    x0, y0 = (i % 2)*n, (i//2)*n
    T[y0:y0+n, x0:x0+n] = (np.dstack([nx, ny, hh, al])*255).astype('u1')
Image.fromarray(T, 'RGBA').save(f'{H}/snow_blobs.png')
