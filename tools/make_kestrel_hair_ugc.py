"""Kestrel's hair (docs/hero-roster-expansion-concept.md): a high copper ponytail, a lookout's
practical tie. The hair is drawn back from the forehead to a tie high on the back of the crown,
with side-swept bangs over the brow and two face-framing locks down to the jaw; the ponytail arcs
out from the tie and falls between the shoulder blades. The tie itself is a costume piece at TIE
(printed). Built with tools/hair_ugc_kit.py, textured with assets/hair/kestrel_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("KestrelHair", seed=4202)

cap(front=0.3, side=-0.08, back=-0.22)
curtain(-math.pi, math.pi, 0.915, hem(0.36, -0.02, -0.18, 58, 100), 0.03, 0.045, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown()
TIE = shell(math.pi, 0.66, 0.1)

# 1. Drawn back: locks from the hairline over the head into the tie.
for th_deg in list(range(-100, 101, 20)) + [-125, 125]:
    th = math.radians(th_deg)
    start = shell(th, 0.4 if abs(th_deg) < 70 else 0.05, 0.04)
    mid = shell(th * 0.6 + math.copysign(math.pi * 0.4, th_deg or 1), 0.8, 0.07)
    ribbon([jitter(start, 0.005), mid, TIE + Vector((0, 0, -0.04))], 0.2, 0.045, segs=14, root=0.7, end_tie=True)

# 2. Side-swept bangs from a part on her left (-X), sweeping to her right over the brow.
PART = math.radians(-28)
for k, th_deg in enumerate(range(-40, 41, 13)):
    th = math.radians(th_deg)
    y_end = 0.16 + 0.05 * (k % 2) + rng.uniform(-0.03, 0.03) + 0.08 * (th_deg / 40)
    pts = [shell(PART * 0.5, 0.86, 0.0), shell(PART + (th - PART) * 0.5, 0.7, 0.07), shell(th + 0.1, 0.45, 0.095), shell(th + 0.24, y_end, 0.08)]
    clump(pts, rng.uniform(0.15, 0.18), 0.055, segs=14, tip=rng.uniform(3.4, 4.4))

# 3. Two face-framing locks in front of the ears down to the jaw.
for side in (-1, 1):
    th = math.radians(70) * side
    pts = [shell(th * 0.8, 0.6, 0.05), shell(th, 0.25, 0.08), shell(th * 0.97, -0.15, 0.09), shell(th * 0.93, -0.42, 0.1)]
    clump(pts, 0.12, 0.05, segs=14, tip=2.6, twist=0.1 * side)

# 4. The ponytail: clumps arcing up and out from the tie, then falling between the shoulders.
for k in range(11):
    dx = (k - 5) * 0.032
    dz = 0.03 * math.cos(k * 1.7)
    lift = 0.13 + 0.04 * math.cos(k)
    end = -1.9 + rng.uniform(-0.14, 0.1)
    pts = [TIE, TIE + Vector((dx * 0.8, lift, 0.16 + dz)), TIE + Vector((dx * 1.5, 0.02, 0.28 + dz)),
           TIE + Vector((dx * 1.8, -0.6, 0.14 + dz)), TIE + Vector((dx * 1.7 + rng.uniform(-0.03, 0.03), end * 0.72, -0.04)), TIE + Vector((dx * 1.4, end, -0.1))]
    clump(pts, rng.uniform(0.15, 0.19), rng.uniform(0.08, 0.1), segs=22, tip=rng.uniform(2.4, 3.2), root=0.55, inner=(k % 3 == 1))

print("TIE", [round(TIE.x, 3), round(TIE.y, 3), round(TIE.z, 3)])
finish("kestrel", (0.62, 0.2, 0.08))
