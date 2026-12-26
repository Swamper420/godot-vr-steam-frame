import json, sys
from sdflib import *
SC, OUT = sys.argv[1], sys.argv[2]
H = json.load(open(SC+'/hands.json'))
names = [b['name'] for b in H['right']]
J = {b['name'][:-2]: v(*b['g']) for b in H['right']}
FING = ['Thumb', 'Index', 'Middle', 'Ring', 'Little']
R = {'Thumb': (.0195, .0165, .0148, .0128), 'Index': (.016, .0138, .0126, .0112), 'Middle': (.016, .0140, .0128, .0114),
     'Ring': (.016, .0134, .0122, .0108), 'Little': (.0155, .0122, .0110, .0100)}
def joints(f):
    k = ['Metacarpal', 'Proximal', 'Distal', 'Tip'] if f == 'Thumb' else ['Metacarpal', 'Proximal', 'Intermediate', 'Distal', 'Tip']
    return [J[f+'_'+x] for x in k]
CH = {f: joints(f) for f in FING}
# keep bones used for skinning: wrist + chains without tips
bones = ['Wrist']+[f+'_'+x for f in FING for x in (['Metacarpal', 'Proximal', 'Distal'] if f == 'Thumb' else ['Metacarpal', 'Proximal', 'Intermediate', 'Distal'])]

def finger(P, f, grow=0.0, crease=True):
    j = CH[f]; r = R[f]; n = len(j)
    s = 1 if f != 'Thumb' else 0
    rr = list(r)+[r[-1]]
    d = np.full(len(P), 9., F)
    for i in range(s, n-1):
        a, b = j[i], j[i+1]
        ra, rb = rr[min(i, len(rr)-1)], rr[min(i+1, len(rr)-1)]
        t = np.clip(along(P, a, b)/length((b-a)[None])[0], 0, 1)
        puff = 0.0012*np.maximum(np.sin(np.pi*t), 0)**0.7 - 0.0009 if crease else 0
        d = smin(d, capsule(P, a, b, ra, rb)-puff-grow, .0035)
    return d
def palm(P):
    d = np.full(len(P), 9., F)
    for f in FING[1:]:
        j = CH[f]; a = j[0]+v(-.001, 0, .012); d = smin(d, capsule(P, a, j[1]+v(0, 0, .004), .0175, .0158), .012)
    d = smin(d, capsule(P, CH['Thumb'][0]+v(0, -.006, .004), CH['Thumb'][1], .0205, .0185), .016)
    d = smin(d, ellipsoid(P, v(-.012, -.028, -.03), v(.016, .02, .036)), .01)   # heel of the hand
    d = smin(d, ellipsoid(P, v(.004, -.002, .028), v(.026, .034, .034)), .014)   # wrist
    return d
def hand(P):
    d = palm(P)
    fs_ = [finger(P, f) for f in FING]
    for f, x in zip(FING, fs_): d = smin(d, x, .006 if f != 'Thumb' else .009)
    wr = fbm(P, (110, 110, 60), 2)*.0011 + fbm(P, 300, 1, 5.)*.00035
    return d + wr
def leather(P):   # grippy palm + finger pads: a shell slightly outside the glove on the palm side
    best = np.full(len(P), 9., F); mask = P[:, 0]-.0035
    for f in FING:      # palm side of whichever finger is closest
        j = CH[f]
        for i in range(0 if f == 'Thumb' else 1, len(j)-1):
            d = capsule(P, j[i], j[i+1], .012); m = d < best; best = np.minimum(best, d)
            t = np.clip(((P-j[i])@(j[i+1]-j[i]))/((j[i+1]-j[i])@(j[i+1]-j[i])), 0, 1); ax = j[i][0]+t*(j[i+1][0]-j[i][0])
            k = smooth(-.066, -.080, P[:, 2]) if f != 'Thumb' else smooth(.018, .034, P[:, 1])
            mask = np.where(m, (P[:, 0]-.0035)*(1-k)+(P[:, 0]-ax+.0022)*k, mask)
    return smax(hand(P)-.0011, mask, .0015)
def back_pad(P):
    d = np.full(len(P), 9., F)
    for f in FING[1:]:
        k = CH[f][1]; q = P-(k+v(.0165, 0, .004)); d = smin(d, ellipsoid(P, k+v(.0125, 0, .006), v(.0085, .0105, .0165)), .003)
    return np.maximum(d, -(hand(P)+.002))
def cuffr(z): return interp(z, [.012, .03, .040, .052, .072, .092, .104, .112], [.0385, .0375, .0350, .0435, .0475, .0495, .0475, .0445])
def cuff(P):
    q = np.sqrt((P[:, 0]/.80)**2+(P[:, 1])**2)
    d = (q-cuffr(P[:, 2])-.0016*np.sin(P[:, 2]*2*np.pi/.0195)*smooth(.055, .06, P[:, 2]))*.8
    d = smax(d, np.abs(P[:, 2]-.062)-.05, .005)
    return smax(d, -(np.maximum(q-.0405, .078-P[:, 2])), .002) + fbm(P, (90, 90, 50), 2)*.0012
def strap(P):
    q = np.sqrt((P[:, 0]/.80)**2+(P[:, 1])**2)
    return smax(np.abs(q-.0385)*.8-.0022, np.abs(P[:, 2]-.0385-.04*(P[:, 1]))-.0095, .0015)
def buckle(P): return box(P, v(.0325, .008, .0388), v(.0032, .011, .0125), .0022)
lo, hi = v(-.06, -.09, -.205), v(.06, .115, .125)
def segw(V, p):
    n = len(V); W = np.zeros((n, len(bones)), F)
    if p.name in ('cuff', 'strap', 'buckle'):
        W[:, 0] = 1; return topk(W)
    D = np.stack([finger(V, f, crease=False) if f == 'Thumb' else np.minimum(finger(V, f, crease=False), capsule(V, CH[f][0], CH[f][1], .0165, .0155)) for f in FING], 1)
    c = D.argmin(1); d2 = np.sort(D, 1)
    for fi, f in enumerate(FING):
        m = c == fi
        if not m.any(): continue
        P = V[m]; j = CH[f]; ids = [bones.index(b) for b in bones if b.startswith(f+'_')]
        w = np.zeros((m.sum(), len(bones)), F); rest = np.ones(m.sum(), F)
        for k in range(len(ids)-1, -1, -1):   # from the tip backwards
            ax = j[k+1]-j[k]; 
            if k > 0: ax = ax/np.linalg.norm(ax)+(j[k]-j[k-1])/np.linalg.norm(j[k]-j[k-1])
            t = along(P, j[k], j[k]+ax); half = .009 if k > 0 else (.02 if f == 'Thumb' else .012)
            s = smooth(-half, half, t); w[:, ids[k]] += rest*s; rest = rest*(1-s)
        w[:, 0] += rest
        if f == 'Thumb':   # blend the web of the thumb into the palm
            b = smooth(-.012, .010, (d2[m][:, 1]-d2[m][:, 0]))*.5+.5; w *= b[:, None]; w[:, 0] += 1-b
        W[m] = w
    return topk(W)
AX = cyl_uv(v(0, 0, .1), v(0, 0, -.1), .05, 4)
def fuv(P):   # planar on the back/palm, good enough at glove scale
    return np.stack([P[:, 1]/.05, -P[:, 2]/.05], -1).astype(F), 0.0
grey = (.105, .11, .125); blk = (.045, .045, .05)
def shellcol(V, c):
    return c
TR = int(sys.argv[3]) if len(sys.argv) > 3 else 1
parts = [
 Part('shell', hand, lo, hi, .00125, 5200//TR, 0, (.115, .12, .135), fuv, rough=.66, colf=shellcol, hide=.0026),
 Part('leather', leather, lo, hi, .00125, 3000//TR, 2, (.22, .145, .095), fuv, rough=.78, hide=.003),
 Part('knuckles', back_pad, lo, hi, .00125, 500//TR, 2, (.70, .70, .72), fuv, tint=.92, rough=.62, hide=.003),
 Part('cuff', cuff, lo, hi, .0016, 1300//TR, 0, (.70, .70, .72), AX, tint=.92, rough=.70, hide=.0026),
 Part('strap', strap, lo, hi, .0014, 420//TR, 4, blk, AX, rough=.8, hide=.0026),
 Part('buckle', buckle, lo, hi, .0012, 160//TR, 5, (.02, .02, .022), fuv, rough=.45, hide=None)]
m = build(parts, segw)
def rest(side): 
    d = {b['name'][:-2]: b for b in H[side]}
    return [{'name': n, 'parent': (bones.index(H[side][d[n]['parent']]['name'][:-2]) if d[n]['parent'] >= 0 else -1), 'rest': d[n]['rest']} for n in bones]
def poses(side):
    s = '_R' if side == 'right' else '_L'
    return {k: [p.get(n+s, d['rest'][3:]) for n, d in zip(bones, rest(side))] for k, p in H[side+'_poses'].items()}
sfx = '' if TR == 1 else '_low'
save(OUT+f'/glove_r{sfx}.bin', m, {'bones': rest('right'), 'poses': poses('right')})
save(OUT+f'/glove_l{sfx}.bin', mirror_x(m), {'bones': rest('left'), 'poses': poses('left')})
if TR == 1:
    # two-bone sleeve, wrist at origin running to +Z: elbow .26, shoulder .54
    E, S_ = v(0, 0, .26), v(0, 0, .54)
    def rad(z): return interp(z, [-.0, .02, .10, .20, .27, .40, .52, .58], [.034, .038, .046, .052, .056, .062, .070, .066])
    def sleeve(P):
        z = P[:, 2]; r = np.sqrt(P[:, 0]**2+(P[:, 1]*1.04)**2)
        puff = (np.abs(np.sin(np.pi*(z-.035)/.062))**.55-.55)*.0085*smooth(.03, .05, z)
        d = (r-rad(z)-puff)*.75
        d += fbm(P, (38, 38, 85), 3)*.0052 + fbm(P, (16, 16, 26), 1, 3.)*.004
        return smax(d, np.abs(z-.28)-.285, .01)
    def sw(V, p):
        W = np.zeros((len(V), 2), F); s = smooth(.26-.05, .26+.05, V[:, 2]); W[:, 0] = 1-s; W[:, 1] = s
        W = np.concatenate([W, np.zeros((len(V), 2), F)], 1); return topk(W)
    ms = build([Part('sleeve', sleeve, v(-.09, -.09, -.02), v(.09, .09, .6), .003, 3600, 0, (.8, .8, .82), cyl_uv(v(0, 0, 0), v(0, 0, 1), .16, 3), tint=1.0, rough=.8)], sw)
    save(OUT+'/sleeve.bin', ms, {})
