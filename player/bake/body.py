import sys
from sdflib import *
OUT = sys.argv[1]
SH, EL, WR = v(.185, 1.405, .012), None, None
A = np.radians(38); D = v(np.sin(A), -np.cos(A), 0)
EL = SH+D*.285; WR = EL+D*.262
HP, KN, AN = v(.098, .90, .0), v(.108, .495, -.005), v(.112, .10, .022)
BONES = {'hips': (0, .95, 0), 'spine': (0, 1.10, 0), 'chest': (0, 1.27, 0), 'head': (0, 1.545, .005),
 'arm_l': (-SH[0], SH[1], SH[2]), 'fore_l': (-EL[0], EL[1], EL[2]), 'arm_r': tuple(SH), 'fore_r': tuple(EL),
 'thigh_l': (-HP[0], HP[1], HP[2]), 'shin_l': (-KN[0], KN[1], KN[2]), 'foot_l': (-AN[0], AN[1], AN[2]),
 'thigh_r': tuple(HP), 'shin_r': tuple(KN), 'foot_r': tuple(AN)}
B = {n: i for i, n in enumerate(BONES)}
def sx(P): return np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], -1)
def puffs(s, period, amp): return (np.abs(np.sin(np.pi*s/period))**.5-.6)*amp
YS = [.74, .79, .83, .92, 1.02, 1.15, 1.28, 1.38, 1.44, 1.48, 1.52, 1.57]
XW = [.196, .203, .212, .208, .198, .204, .216, .196, .148, .104, .092, .090]
ZW = [.150, .156, .162, .158, .152, .160, .166, .150, .122, .104, .098, .094]
def torso0(P):
    y = P[:, 1]; w = interp(y, YS, XW); z = interp(y, YS, ZW)
    zc = interp(y, [.8, 1.1, 1.3, 1.5], [.004, .0, .006, .012])
    q = np.sqrt((P[:, 0]/w)**2+((P[:, 2]-zc)/z)**2)
    return (q-1)*np.minimum(w, z)*.9
def armr(s): return interp(s, [-.02, .08, .24, .29, .36, .50, .56], [.084, .080, .071, .067, .066, .056, .046])
def arm0(P):
    Q = sx(P); s = along(Q, SH, WR); s1 = np.clip(s, -.01, .56); c = SH+s1[:, None]*D
    return length(Q-c)-armr(s), s
def folds(P, amp, sc=(26, 26, 40), off=0.): return fbm(P, sc, 3, off)*amp
def jacket(P):
    t = torso0(P); a, s = arm0(P); y = P[:, 1]
    k = .055; h = np.clip(.5+.5*(a-t)/k, 0, 1)      # 1 = torso
    pt = puffs(y-.795, .078, .016)*smooth(1.50, 1.44, y); pa = puffs(s-.02, .066, .0125)*smooth(-.01, .04, s)*smooth(.545, .52, s)
    d = a+(t-a)*h-k*h*(1-h) - (pt*h+pa*(1-h))
    hood = smin(torus(P, v(0, 1.475, .055), v(0, .8, .6), .098, .036), ellipsoid(P, v(0, 1.425, .150), v(.105, .085, .048)), .03)
    hood = np.maximum(hood, -(P[:, 2]-.0-.03*np.cos(P[:, 0]*9)))+fbm(P, 34, 2, 4.)*.007
    d = smin(d, hood, .016)
    d = smax(d, .775-y, .012); d = smax(d, y-1.555, .008)
    return d+folds(P, .0075, (22, 50, 22))+folds(P, .0035, (60, 90, 60), 9.)
def trousers(P):
    Q = sx(P); kn = Q[:, 1]
    d = smin(capsule(Q, HP, KN, .098, .082), capsule(Q, KN, AN+v(0, .06, -.004), .080, .088), .03)
    d = smin(d, ellipsoid(P, v(0, .90, .004), v(.185, .15, .135)), .05)
    d = smax(d, .135-kn, .01); d = smax(d, kn-1.0, .02)
    amp = .009+.012*np.exp(-((kn-.50)/.07)**2)+.013*np.exp(-((kn-.21)/.07)**2)
    side = Q[:, 0:1]*0+P[:, 0:1]*3
    return d+fbm(P, (13, 34, 13), 3, 2.)*amp
def boot(P):
    Q = sx(P)
    d = smin(capsule(Q, v(.112, .058, .060), v(.118, .050, -.125), .050, .047), capsule(Q, v(.112, .08, .03), v(.112, .235, .028), .062, .068), .035)
    d = smin(d, ellipsoid(Q, v(.118, .056, -.135), v(.050, .046, .060)), .02)
    d = smax(d, .030-Q[:, 1], .004)
    return d+puffs(Q[:, 1]-.10, .05, .004)*smooth(.10, .13, Q[:, 1])+fbm(P, 40, 2)*.003
def sole(P):
    Q = sx(P); c = v(.115, .017, -.035); q = Q-c
    w = interp(q[:, 2], [-.155, -.10, .0, .07, .105], [.030, .052, .047, .046, .036])
    d = np.maximum(np.abs(q[:, 0])-w, np.maximum(-.153-q[:, 2], q[:, 2]-.147+.012))
    tread = .0035*np.sign(np.sin(q[:, 2]*2*np.pi/.028))*(Q[:, 1] < .012)
    return smax(d+tread, np.abs(q[:, 1])-.0165, .006)
def bootfur(P):
    Q = sx(P); return (torus(Q, v(.112, .232, .028), v(0, 1, 0), .062, .017)+fbm(P, 130, 3)*.012)*.8
def cuffs(P):
    Q = sx(P); s = along(Q, SH, WR); c = SH+s[:, None]*D
    return smax(length(Q-c)-.0445, np.abs(s-.545)-.022, .004)
def zipf(P):
    t = torso0(P); return np.maximum(np.maximum(np.abs(P[:, 0])-.0065, np.abs(t-.004)-.0055), np.maximum(P[:, 2], np.maximum(.79-P[:, 1], P[:, 1]-1.545)))
def flap(P):   # storm flap beside the zip
    t = torso0(P); return smax(smax(np.abs(P[:, 0]-.026)-.019, np.abs(t-.007)-.005, .004), np.maximum(P[:, 2], np.maximum(.79-P[:, 1], P[:, 1]-1.53)), .004)+fbm(P, 50, 2, 6.)*.002
def pockets(P):
    Q = sx(P); t = torso0(P); q = Q-v(.115, .965, 0); r = q[:, 0]*.42+q[:, 1]*.907; u = q[:, 0]*.907-q[:, 1]*.42
    return smax(np.maximum(np.abs(u)-.008, np.abs(r)-.062), np.maximum(np.abs(t-.007)-.005, P[:, 2]), .003)
# --- head
HC = v(0, 1.655, -.004)
def skull(P):
    d = ellipsoid(P, HC, v(.0765, .108, .094)); return smin(d, ellipsoid(P, v(0, 1.595, -.030), v(.054, .062, .062)), .03)
def face(P):
    d = skull(P)
    d = smin(d, capsule(P, v(0, 1.672, -.092), v(0, 1.632, -.112), .0085, .0125), .012)
    d = smin(d, ellipsoid(sx(P), v(.034, 1.628, -.078), v(.022, .018, .018)), .015)
    return d
def balaclava(P):
    d = skull(P)-.007; hole = ellipsoid(P, v(0, 1.652, -.115), v(.066, .052, .075))
    return smax(d, -hole, .008)+fbm(P, 60, 2)*.0015
def gaiter(P):   # chunky scarf in two wraps plus a tail
    y = P[:, 1]
    a = torus(P*v(1, 1, 1), v(0, 1.535, -.004), v(.10, 1, -.16), .083, .036)
    b = torus(P, v(0, 1.572, -.012), v(-.12, 1, -.26), .078, .031)
    d = smin(a, b, .012)
    t = torso0(P)
    def end(x0, sl, y0, w, o): 
        X = P[:, 0]-x0-sl*(1.5-y); return smax(smax(np.abs(X)-w+.004*np.cos(X*260)*0, np.abs(t-o-.004*np.sin(X*110+1))-.0105, .009), np.maximum(y0-y+.0045*np.abs(np.sin(X*330)), np.maximum(y-1.53, P[:, 2]+.04)), .006)
    d = smin(d, smin(end(.050, .16, 1.265, .040, .016), end(.012, -.10, 1.325, .038, .021), .003), .010)
    return d+fbm(P, (16, 34, 16), 3, 8.)*.013
def headshell(P, g): return ellipsoid(P, v(0, 1.664, -.002), v(.083+g, .116+g, .101+g))
def gog_c(P): return P-v(0, 1.676, 0)
def gmask(P, hx, hy):
    q = gog_c(P); nose = np.maximum(0, 1-np.abs(q[:, 0])/.022)*.014
    qx = np.abs(q[:, 0])/hx; qy = np.where(q[:, 1] > 0, q[:, 1]/hy, -q[:, 1]/(hy-nose)); return ((qx**4+qy**4)**.25-1)*min(hx, hy)
def goggles(P):
    d = ellipsoid(P, v(0, 1.672, -.012), v(.090, .125, .115)); d = np.maximum(d, -(d+.03))
    return smax(smax(d, gmask(P, .083, .043), .006), P[:, 2]+.028, .004)
def lens(P):
    d = ellipsoid(P, v(0, 1.672, -.012), v(.0915, .127, .1175)); d = np.maximum(d, -(d+.008))
    return smax(smax(d, gmask(P, .074, .034), .003), P[:, 2]+.034, .002)
def strap(P):
    d = headshell(P, .010); return smax(smax(np.abs(d)-.0025, np.abs(P[:, 1]-1.678-.05*P[:, 2])-.019, .002), -(P[:, 2]+.045), .002)

def wt(V, p):
    W = np.zeros((len(V), len(B)), F); x, y, z = V.T; R = x > 0; n = p.name
    def arm_split(s, w):   # upper/fore
        e = smooth(.285-.05, .285+.05, s)
        for sd, m in (('_l', ~R), ('_r', R)):
            W[m, B['arm'+sd]] += (w*(1-e))[m]; W[m, B['fore'+sd]] += (w*e)[m]
    def trunk(w):
        a = smooth(.98, 1.10, y); b = smooth(1.14, 1.28, y); c = smooth(1.50, 1.56, y)
        W[:, B['hips']] += w*(1-a); W[:, B['spine']] += w*a*(1-b); W[:, B['chest']] += w*b*(1-c); W[:, B['head']] += w*c
    if n in ('jacket', 'zip', 'flap', 'pockets', 'gaiter'):
        a, s = arm0(V); t = torso0(V)
        w = smooth(-.025, .03, t-a)*smooth(-.03, .055, s) if n == 'jacket' else np.zeros(len(V), F)
        arm_split(s, w); trunk(1-w)
        if n == 'jacket':  # hem follows the thighs a little
            h = smooth(.93, .78, y)*.45*(1-w)
            for sd, sgn in (('_l', -1), ('_r', 1)):
                q = h*smooth(-.03, .06, x*sgn); W[:, B['thigh'+sd]] += q; W[:, B['hips']] -= q
    elif n == 'cuffs':
        for sd, m in (('_l', ~R), ('_r', R)): W[m, B['fore'+sd]] = 1
    elif n == 'trousers':
        hw = smooth(.80, .95, y); k = smooth(.495+.06, .495-.06, y)
        for sd, sgn in (('_l', -1), ('_r', 1)):
            m = smooth(-.03, .03, x*sgn)*(1-hw); W[:, B['thigh'+sd]] += m*(1-k); W[:, B['shin'+sd]] += m*k
        W[:, B['hips']] += hw
    elif n in ('boot', 'sole', 'bootfur'):
        k = smooth(.12, .20, y) if n != 'sole' else 0*y
        for sd, m in (('_l', ~R), ('_r', R)): W[m, B['foot'+sd]] = (1-k)[m]; W[m, B['shin'+sd]] = k[m]
    else: W[:, B['head']] = 1
    return topk(np.maximum(W, 0))

def body_uv(P):
    a, s = arm0(P); t = torso0(P); isarm = (a < t-.004)&(s > .01)
    u = np.where(isarm, np.arctan2(P[:, 2], np.abs(P[:, 0]))*.35, np.where(np.abs(P[:, 2]) > np.abs(P[:, 0])*.7, P[:, 0], P[:, 2])/.16)
    return np.stack([u, -np.where(isarm, s, P[:, 1])/.16], -1).astype(F), 0.0
def box_uv(tile):
    def f(P):
        return np.stack([(P[:, 0]+P[:, 2])/tile, -P[:, 1]/tile], -1).astype(F), 0.0
    return f
neck = cyl_uv(v(0, 1.4, -.004), v(0, 1.7, -.004), .11, 6)
def jcol(V, c):   # dark shoulder yoke and hem, soft edge hidden in a crease
    a, s = arm0(V); return c
low = '--low' in sys.argv
q = .38 if low else 1.0
def T(n): return int(n*q)
L, Hh = v(-.62, .0, -.30), v(.62, 1.6, .30)
parts = [
 Part('jacket', jacket, v(-.60, .75, -.24), v(.60, 1.59, .26), .0045, T(6400), 0, (.8, .8, .82), body_uv, tint=1., rough=.8, hide=.012),
 Part('trousers', trousers, v(-.26, .10, -.2), v(.26, 1.03, .2), .0055, T(1900), 4, (.115, .12, .145), box_uv(.3), rough=.85, hide=.012),
 Part('boot', boot, v(-.2, .0, -.23), v(.2, .33, .15), .004, T(1100), 2, (.30, .20, .125), box_uv(.22), rough=.85, hide=.01),
 Part('sole', sole, v(-.2, -.01, -.23), v(.2, .05, .15), .004, T(500), 5, (.055, .053, .05), box_uv(.2), rough=.9, hide=.004),
 Part('bootfur', bootfur, v(-.22, .19, -.08), v(.22, .28, .14), .0045, T(620), 3, (.74, .70, .62), box_uv(.1), rough=.95, hide=.008),
 Part('cuffs', cuffs, v(-.62, .85, -.09), v(.62, 1.05, .12), .004, T(260), 1, (.09, .09, .1), box_uv(.09), rough=.95, hide=.006),
 Part('zip', zipf, v(-.02, .77, -.2), v(.02, 1.57, -.05), .0028, T(260), 5, (.07, .07, .075), box_uv(.05), metal=.0, rough=.5, hide=.006),
 Part('flap', flap, v(-.01, .77, -.21), v(.06, 1.57, -.05), .0032, T(420), 0, (.62, .62, .64), box_uv(.16), tint=1., rough=.8, hide=.004),
 Part('pockets', pockets, v(-.18, .88, -.21), v(.18, 1.06, -.05), .0032, T(200), 5, (.05, .05, .055), box_uv(.1), rough=.6, hide=.004),
 Part('gaiter', gaiter, v(-.15, 1.25, -.24), v(.16, 1.64, .15), .0038, T(1700), 1, (.80, .74, .62), neck, rough=.95, hide=.010),
 Part('face', face, v(-.1, 1.54, -.14), v(.1, 1.79, .12), .003, T(700), 6, (.80, .60, .50), box_uv(.1), rough=.62, hide=.006),
 Part('balaclava', balaclava, v(-.11, 1.52, -.14), v(.11, 1.8, .13), .0035, T(900), 1, (.075, .078, .09), box_uv(.12), rough=.95, hide=.006),
 Part('goggles', goggles, v(-.12, 1.6, -.16), v(.12, 1.74, .0), .0026, T(900), 5, (.03, .03, .033), box_uv(.1), rough=.42, hide=.005),
 Part('lens', lens, v(-.11, 1.62, -.16), v(.11, 1.73, .0), .0022, T(500), 7, (.85, .40, .12), box_uv(.1), metal=.95, rough=.10, hide=None),
 Part('strap', strap, v(-.12, 1.64, -.09), v(.12, 1.72, .14), .0026, T(420), 4, (.05, .05, .055), cyl_uv(v(0, 1.6, 0), v(0, 1.8, 0), .06, 8), rough=.8, hide=.003)]
if __name__ == '__main__':
    m = build(parts, wt)
    save(OUT+('/body_low.bin' if low else '/body.bin'), m, {'bones': [{'name': n, 'pos': [float(x) for x in p]} for n, p in BONES.items()]})
