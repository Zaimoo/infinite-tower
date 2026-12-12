"""Kestrel's hair (docs/hero-roster-expansion-concept.md): a high copper ponytail, a lookout's
practical tie. The hair is drawn back from the forehead to a tie high on the back of the crown,
with a side-swept fringe parted on her left and two face-framing locks down to the jaw; a full
ponytail arcs out from the tie, bulges, and falls between the shoulder blades in fanned points. The tie itself is a costume piece at TIE
(printed). Built with tools/hair_ugc_kit.py, textured with assets/hair/kestrel_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("KestrelHair", seed=4202)

cap(front=0.3, side=-0.08, back=-0.22)
curtain(-math.pi, math.pi, 0.915, hem(0.36, -0.02, -0.18, 58, 100), 0.03, 0.045, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown()
TIE = shell(math.pi, 0.7, 0.1)

# 1. Drawn back: locks from the hairline over the head into the tie.
for th_deg in list(range(-100, 101, 20)) + [-125, 125]:
    th = math.radians(th_deg)
    start = shell(th, 0.4 if abs(th_deg) < 70 else 0.22, -0.005)
    mid = shell(th * 0.6 + math.copysign(math.pi * 0.4, th_deg or 1), 0.8, 0.07)
    ribbon([jitter(start, 0.005), mid, TIE + Vector((0, 0, -0.04))], 0.2, 0.045, segs=14, root=0.7, end_tie=True)

# 2. Side-swept bangs: parted on her left (-X); every clump starts at the part, stays high near
#    it and reaches its own angle only near the tip, leaning on to her right, so the fringe reads
#    as one sweep. Tips lengthen toward her right temple; a narrower layer behind fills the gaps.
PART = math.radians(-30)
for k, th_deg in enumerate(range(-40, 61, 12)):
    th = math.radians(th_deg + rng.uniform(-1.5, 1.5))
    u = (th_deg + 40) / 100
    y_end = 0.32 - 0.14 * u + (0.012 if k % 2 else -0.01)
    f = [0.1, 0.35, 0.65, 0.88]
    hy = [0.86, 0.76, 0.6, (0.6 + y_end) / 2]
    off = [0.0, 0.06, 0.09, 0.09]
    pts = [shell(PART + (th - PART) * f[i], hy[i], off[i]) for i in range(4)] + [shell(th + math.radians(9), y_end, 0.065)]
    clump(pts, 0.19, 0.055, segs=12, tip=3.8, twist=0.08)
for th_deg in range(-32, 56, 17):
    th = math.radians(th_deg)
    y_end = 0.36 - 0.13 * (th_deg + 32) / 88
    pts = [shell(PART + (th - PART) * 0.1, 0.84, -0.02), shell(PART + (th - PART) * 0.4, 0.73, 0.02),
           shell(PART + (th - PART) * 0.75, 0.55, 0.04), shell(th + math.radians(6), y_end, 0.03)]
    clump(pts, 0.14, 0.035, segs=10, tip=3.2)

# 3. Two face-framing locks in front of the ears down to the jaw.
for side in (-1, 1):
    th = math.radians(70) * side
    pts = [shell(th * 0.8, 0.6, 0.05), shell(th, 0.25, 0.08), shell(th * 0.97, -0.15, 0.09), shell(th * 0.93, -0.42, 0.1)]
    clump(pts, 0.12, 0.05, segs=14, tip=2.6, twist=0.1 * side)

# 4. The ponytail: a full tail of clumps round a centre line that rises out of the tie, arcs back
#    and falls between the shoulder blades. The clumps bulge out round the line after the tie,
#    draw in a little lower down and fan apart into separate points at the end; an inner ring
#    (the darker under-layer) fills the middle.
AXIS = [TIE, TIE + Vector((0, 0.11, 0.18)), TIE + Vector((0, -0.12, 0.34)), TIE + Vector((0, -0.6, 0.32)),
        TIE + Vector((0.02, -1.1, 0.2)), TIE + Vector((0.03, -1.55, 0.1)), TIE + Vector((0.04, -1.85, 0.06))]
RADIUS = [0.04, 0.15, 0.22, 0.21, 0.17, 0.15, 0.22]
for ring, (count, scale, inner) in enumerate([(10, 1.0, False), (6, 0.5, True)]):
    for k in range(count):
        a = 2 * math.pi * (k + 0.5 * ring) / count
        d = Vector((math.cos(a), 0, math.sin(a) * 0.75))
        ln = rng.uniform(-0.1, 0.06)
        pts = []
        for i, (c, r) in enumerate(zip(AXIS, RADIUS)):
            p = c + d * (r * scale)
            if i == len(AXIS) - 1:
                p = p + Vector((0, ln, 0))
            pts.append(p)
        clump(pts, rng.uniform(0.16, 0.19) * (0.9 if inner else 1.0), 0.075, segs=28,
              tip=rng.uniform(3.4, 4.2), root=0.5, inner=inner, twist=rng.uniform(-0.3, 0.3))

print("TIE", [round(TIE.x, 3), round(TIE.y, 3), round(TIE.z, 3)])
finish("kestrel", (0.62, 0.2, 0.08))
