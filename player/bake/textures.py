"""gear.png: 8 slices (RG normal, B albedo multiplier, A roughness). shield_*: albedo+rough / normal. detail.png: cracks."""
import sys, glob, numpy as np
from PIL import Image
from scipy import ndimage
DL, OUT = sys.argv[1], sys.argv[2]
def load(a, k, size, mode='RGB'):
    f = glob.glob(f'{DL}/{a}/*_{k}.jpg')[0]; im = Image.open(f)
    if im.mode.startswith('I'): im = im.point(lambda x: x/256)
    return np.asarray(im.convert(mode).resize((size, size), Image.LANCZOS), np.float32)/255
rng = np.random.default_rng(3)
def fb(n, base, oct=4, pers=.5, stretch=(1, 1)):
    s = np.zeros((n, n), np.float32); a = 1; tot = 0
    for o in range(oct):
        fy, fx = base*stretch[0]*2**o, base*stretch[1]*2**o
        g = rng.uniform(-1, 1, (fy, fx)).astype(np.float32)
        yy = np.arange(n)*fy/n; xx = np.arange(n)*fx/n
        s += a*ndimage.map_coordinates(g, np.meshgrid(yy, xx, indexing='ij'), order=3, mode='grid-wrap'); tot += a; a *= pers
    return s/tot
def nrm(h, k):
    gx = (np.roll(h, -1, 1)-np.roll(h, 1, 1))*k; gy = (np.roll(h, -1, 0)-np.roll(h, 1, 0))*k
    l = np.sqrt(gx*gx+gy*gy+1); return np.stack([-gx/l*.5+.5, gy/l*.5+.5], -1)
def pack(n, alb, rough): return np.concatenate([n[..., :2], alb[..., None], rough[..., None]], -1)
N = 512
def lum(c, target=None): l = c@np.array([.3, .59, .11], np.float32); return l
def rel(l, k=1.): m = l.mean(); return np.clip(.75*(1+(l/m-1)*k), 0, 1)
layers = []
# 0 nylon shell: rip-stop weave plus soft crumple
wr = fb(N, 4, 4, .55)+.6*np.abs(fb(N, 6, 3, .5)); y, x = np.mgrid[0:N, 0:N]
weave = .5*np.sin(x*2*np.pi/4)*np.sin(y*2*np.pi/4)
rip = np.maximum(np.exp(-((x % 32-16)/1.1)**2), np.exp(-((y % 32-16)/1.1)**2))
h = wr*5.0+weave*.10+rip*.35
layers.append(pack(nrm(h, .55), np.clip(.78+wr*.10+rip*.04, 0, 1), np.clip(.52+fb(N, 8, 3)*.10+rip*.05, 0, 1)))
# 1 knit
a = 'Fabric085'; layers.append(pack(np.clip((load(a, 'NormalGL', N)-.5)*1.25+.5, 0, 1), rel(lum(load(a, 'Color', N)), 1.5)*np.clip(load(a, 'Displacement', N, 'L')*.9+.45, 0, 1.1), np.full((N, N), .95, np.float32)))
# 2 leather
a = 'Leather026'; layers.append(pack(np.clip((load(a, 'NormalGL', N)-.5)*2.2+.5, 0, 1), rel(lum(load(a, 'Color', N))+.05*fb(N, 5, 4), 1.2), np.clip(load(a, 'Roughness', N, 'L')*1.35+.05+fb(N, 6, 4)*.08, 0, 1)))
# 3 fur / fleece
a = 'Fabric084'; fur = fb(N, 24, 3, .6, (1, 3)); layers.append(pack(np.clip((load(a, 'NormalGL', N)-.5)*1.7+.5, 0, 1), np.clip(.72+fur*.42+.25*(load(a, 'Roughness', N, 'L')-.8), 0, 1), np.full((N, N), .97, np.float32)))
# 4 canvas
a = 'Fabric045'; layers.append(pack(np.clip((load(a, 'NormalGL', N)-.5)*.9+.5, 0, 1), rel(lum(load(a, 'Color', N)), 1.6), np.full((N, N), .90, np.float32)))
# 5 plain plastic
h = fb(N, 40, 2); layers.append(pack(nrm(h, .10), np.clip(.76+fb(N, 5, 4)*.05, 0, 1), np.clip(.55+fb(N, 7, 5, .6)*.10, 0, 1)))
# 6 skin
h = fb(N, 60, 3); layers.append(pack(nrm(h, .16), np.clip(.77+fb(N, 4, 4)*.10, 0, 1), np.clip(.62+fb(N, 20, 2)*.08, 0, 1)))
# 7 lens (almost perfectly smooth)
layers.append(pack(nrm(fb(N, 3, 1), .02), np.clip(.78+.0*wr, 0, 1), np.clip(.5+fb(N, 5, 5, .6)*.25, 0, 1)))
g = np.concatenate([l[:N, :N] for l in layers], 0); Image.fromarray((np.clip(g, 0, 1)*255).astype(np.uint8), 'RGBA').save(OUT+'/gear.png')
# ---- shields
def save(n, rgb, r=None):
    if r is not None: rgb = np.concatenate([rgb, r[..., None]], -1)
    Image.fromarray((np.clip(rgb, 0, 1)*255).astype(np.uint8)).save(f'{OUT}/{n}.webp', quality=93, method=6, exact=True)
def crop(a, y0, y1): return a
n = 1024
c = load('Metal061B', 'Color', n); spang = fb(n, 14, 4, .6); grime = np.clip(fb(n, 5, 6, .6)*1.8-.1, 0, 1)
save('lid_c', c*(.74+.10*spang[..., None])*(1-.45*grime[..., None]*np.array([.75, .95, 1.1])), np.clip(load('Metal061B', 'Roughness', n, 'L')*1.15+.10+spang*.05+grime*.28, 0, 1))
scr = np.zeros((n, n), np.float32)
from PIL import ImageDraw
im = Image.new('L', (n, n)); dr = ImageDraw.Draw(im)
for _ in range(190):
    x0, y0 = rng.uniform(0, n, 2); a = rng.uniform(0, 6.28); L = rng.exponential(60)+8; dr.line([(x0, y0), (x0+L*np.cos(a), y0+L*np.sin(a))], fill=int(rng.uniform(60, 255)), width=1)
scr = ndimage.gaussian_filter(np.asarray(im, np.float32)/255, .7)
nn = nrm(fb(n, 9, 3)*2.2-scr*1.6+fb(n, 80, 2)*.12, .8); save('lid_n', np.concatenate([nn, np.ones((n, n, 1), np.float32)], -1))
def wood(name, a, rot, bright, tint, zoom=1.0):
    C, NN, Rr = load(a, 'Color', n), load(a, 'NormalGL', n), load(a, 'Roughness', n, 'L')
    if rot: C = np.rot90(C); Rr = np.rot90(Rr); NN = np.rot90(NN); NN = np.stack([1-NN[..., 1], NN[..., 0], NN[..., 2]], -1)
    save(name+'_c', C*bright*np.array(tint), Rr*.85+.1); save(name+'_n', np.stack([NN[..., 0], NN[..., 1], np.ones((n, n))], -1))
# grain only: cut single boards so geometry decides where the gaps are
def boards(a, out, y0, h, rot, bright, tint, rr, cnt):
    C, NN, Rr = load(a, 'Color', n), load(a, 'NormalGL', n), load(a, 'Roughness', n, 'L'); hh = n//cnt; Cs, Ns, Rs = [], [], []
    for i in range(cnt):
        s = slice(y0[i % len(y0)], y0[i % len(y0)]+h); sh = int(rng.integers(0, n))
        def res(x): 
            x = np.roll(x[s], sh, 1); z = [hh/h, 1]+([1] if x.ndim == 3 else []); return ndimage.zoom(x, z, order=1)
        Cs.append(res(C)); Ns.append(res(NN)); Rs.append(res(Rr))
    C, NN, Rr = [np.concatenate(z, 0) for z in (Cs, Ns, Rs)]
    C, NN, Rr = np.rot90(C), np.rot90(NN), np.rot90(Rr); NN = np.stack([.5-(NN[..., 1]-.5)*1.3, .5+(NN[..., 0]-.5)*1.3, NN[..., 2]], -1)
    save(out+'_c', C*bright*np.array(tint, np.float32), Rr*rr[0]+rr[1]); save(out+'_n', np.stack([NN[..., 0], NN[..., 1], np.ones(C.shape[:2])], -1))
boards('Planks023A', 'round', [90, 178, 262, 348, 434, 518, 602, 688, 774, 860], 66, True, 1.55, (1.0, .92, .82), (.8, .05), 12)
boards('WoodFloor044', 'sled', [22, 140, 272, 400, 530, 656, 784], 96, True, .72, (1.0, .86, .68), (1.4, .25), 12)
C = load('Ice003', 'Color', n); save('ice_c', C, load('Ice003', 'Roughness', n, 'L')); NN = load('Ice003', 'NormalGL', n); save('ice_n', np.stack([NN[..., 0], NN[..., 1], np.ones((n, n))], -1))
S = load('Snow010A', 'NormalGL', N); D = load('Snow010A', 'Displacement', N, 'L'); save('snow_n', np.stack([S[..., 0], S[..., 1], D], -1))
# ---- cracks: R line, G birth order, B soft noise
im = Image.new('L', (N*2, N*2)); birth = Image.new('L', (N*2, N*2), 255); dr = ImageDraw.Draw(im); db = ImageDraw.Draw(birth)
def crack(x, y, a, L, w, b, depth=0):
    while L > 0:
        s = rng.uniform(10, 26); a += rng.normal(0, .32); x2, y2 = x+s*np.cos(a), y+s*np.sin(a)
        dr.line([(x, y), (x2, y2)], fill=255, width=max(1, int(w))); db.line([(x, y), (x2, y2)], fill=int(min(b, 250)), width=int(w)+13)
        if rng.random() < .2 and depth < 3: crack(x2, y2, a+rng.choice([-1, 1])*rng.uniform(.5, 1.2), L*.55, w*.7, b+22, depth+1)
        x, y = x2, y2; L -= s; w *= .97; b += 2.5
for i, (cx, cy) in enumerate([(430, 600), (640, 380), (560, 720), (330, 330), (760, 640), (500, 180), (200, 560)]):
    k = int(rng.integers(4, 7)); a0 = rng.uniform(0, 6.28)
    for j in range(k): crack(cx, cy, a0+j*6.283/k+rng.normal(0, .25), rng.uniform(150, 420), 5.2, 18+i*30)
R = np.asarray(im.resize((N, N), Image.LANCZOS), np.float32)/255; G = np.asarray(birth.resize((N, N), Image.BILINEAR), np.float32)/255
B = np.clip(fb(N, 10, 5, .6)*.9+.5, 0, 1); save_ = np.stack([R, G, B], -1); Image.fromarray((save_*255).astype(np.uint8)).save(OUT+'/detail.png')
