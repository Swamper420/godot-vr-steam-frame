import sys
from sdflib import *
from body import HC, headshell, box_uv, OUT
UV = cyl_uv(v(0, 1.6, 0), v(0, 1.9, 0), .11, 6)
def crown(P, g, y0):
    return smax(headshell(P, g), y0-P[:, 1]+P[:, 2]*.12, .006)
def beanie(P):
    d = headshell(P*v(1, .93, 1)+v(0, .124, 0), .013); rib = np.sin(np.arctan2(P[:, 0], P[:, 2])*30)*.0011
    return smax(d-rib, 1.715-P[:, 1]+P[:, 2]*.14, .006)+fbm(P, 45, 2)*.003
def fold(P):
    d = headshell(P*v(1, .93, 1)+v(0, .124, 0), .023); rib = np.sin(np.arctan2(P[:, 0], P[:, 2])*30)*.0016
    y = P[:, 1]-P[:, 2]*.14; return smax(d-rib, np.abs(y-1.734)-.026, .010)+fbm(P, 40, 2)*.003
def bobble(P):
    return (length(P-v(0, 1.868, .006))-.036+fbm(P, 95, 3)*.026)*.7
def ush_top(P):
    d = headshell(P*v(1, .96, 1)+v(0, .07, 0), .020); return smax(d, 1.725-P[:, 1], .006)+fbm(P, 30, 2)*.003
def ush_fur(P):
    front = smax(np.abs(headshell(P, .030))-.012, np.abs(P[:, 1]-1.757+np.maximum(P[:, 2], 0)*.1)-.036, .012)
    front = smax(front, P[:, 2]+.02, .02)
    Q = np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], -1)
    ear = ellipsoid(Q, v(.098, 1.655, .012), v(.020, .078, .046)); back = smax(np.abs(headshell(P, .026))-.012, np.maximum(np.abs(P[:, 1]-1.70)-.055, -P[:, 2]-.01), .012)
    d = smin(smin(front, ear, .02), back, .02)
    return (d+fbm(P, 85, 4)*.022)*.7
def tophat(P):
    y = P[:, 1]-P[:, 2]*.05; r = np.sqrt((P[:, 0]/.92)**2+(P[:, 2]+.0)**2)
    R = interp(y, [1.72, 1.76, 1.83, 1.90, 1.925], [.108, .105, .102, .108, .110]); tube = smax((r-R)*.95, np.abs(y-1.825)-.102, .006)
    brim = smax(np.sqrt((P[:, 0]/.95)**2+P[:, 2]**2)-.158, np.abs(y-1.727-2.2*np.maximum(np.abs(P[:, 0])-.09, 0)**1.5)-.0045, .003)
    return smin(tube, brim, .010)+fbm(P, 25, 2)*.002
def band(P):
    y = P[:, 1]-P[:, 2]*.05; r = np.sqrt((P[:, 0]/.92)**2+P[:, 2]**2); return smax((r-.1085)*.95, np.abs(y-1.757)-.017, .002)
def liner(P): return crown(P, .0105, 1.735)
def hp_band(P):
    q = P-v(0, 1.655, .0); r = np.sqrt(q[:, 0]**2+(q[:, 1]*.86)**2); return smax(smax(np.abs(r-.111)-.006, np.abs(P[:, 2])-.016, .005), 1.70-P[:, 1], .004)
def hp_cup(P):
    q = P-v(0, 1.658, .0); q = np.stack([np.abs(q[:, 0])-.103, q[:, 1], q[:, 2]], -1); rad = np.sqrt(q[:, 1]**2*.8+q[:, 2]**2)
    return smax(rad-.041, np.abs(q[:, 0])-.014, .010)
def hp_pad(P):
    Q = np.stack([np.abs(P[:, 0]), P[:, 1], P[:, 2]], -1); return torus(Q, v(.090, 1.658, 0), v(1, 0, 0), .034, .013)+fbm(P, 110, 2)*.005
lo, hi = v(-.18, 1.56, -.2), v(.18, 1.96, .19)
H = {
 'bobble': [Part('beanie', beanie, lo, hi, .003, 1000, 1, (.78, .78, .8), UV, tint=1., rough=.95), Part('fold', fold, lo, hi, .003, 900, 1, (.86, .82, .74), UV, rough=.95),
            Part('pom', bobble, lo, hi, .0032, 900, 3, (.88, .85, .78), box_uv(.09), rough=.98)],
 'ushanka': [Part('top', ush_top, lo, hi, .0035, 700, 4, (.8, .8, .8), UV, tint=.8, rough=.85), Part('fur', ush_fur, lo, hi, .0032, 2600, 3, (.36, .27, .20), box_uv(.12), rough=.98)],
 'tophat': [Part('hat', tophat, lo, hi, .003, 1500, 3, (.035, .035, .042), UV, rough=.7), Part('band', band, lo, hi, .0025, 300, 4, (.8, .8, .8), UV, tint=1., rough=.6),
            Part('liner', liner, lo, hi, .0035, 300, 1, (.07, .07, .08), UV, rough=.9)],
 'headphones': [Part('band', hp_band, lo, hi, .0028, 500, 2, (.07, .07, .075), UV, rough=.6), Part('cups', hp_cup, lo, hi, .0026, 700, 5, (.75, .75, .77), box_uv(.1), tint=1., rough=.4, metal=.2),
                Part('pads', hp_pad, lo, hi, .0032, 800, 3, (.1, .1, .11), box_uv(.09), rough=.95)]}
for n, p in H.items():
    m = build(p); m['pos'] = m['pos']-v(0, 1.545, .005); save(OUT+f'/hat_{n}.bin', m)   # head-bone local
