"""Lyra's hair (docs/hero-roster-expansion-concept.md): long moon-silver hair tied half-up, a
dusk archer's. Side-swept bangs, a lock drawn back from each temple into a small knot at the back
of the crown (a silver crescent clip, the costume piece at KNOT, printed), two long face-framing
locks falling in front of her shoulders to the chest, and the rest falling straight down her back
to the waist. Built with tools/hair_ugc_kit.py, textured with assets/hair/lyra_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("LyraHair", seed=5010)

cap(front=0.3, side=-0.14, back=-0.34)
curtain(-math.pi, math.pi, 0.915, hem(0.5, -0.5, -0.5, 66, 104), 0.05, 0.08, thick=0.04, nth=64, ny=8, grooves=26, depth=0.01)
crown()
KNOT = shell(math.pi, 0.5, 0.13)

# 1. Side-swept bangs from a part on her right (+X), sweeping to her left.
PART = math.radians(26)
for k, th_deg in enumerate(range(-44, 45, 11)):
    th = math.radians(th_deg)
    y_end = 0.14 + rng.uniform(-0.03, 0.03) - 0.07 * (th_deg / 44)
    pts = [shell(PART * 0.4, 0.86, 0.0), shell(PART + (th - PART) * 0.5, 0.72, 0.07), shell(th - 0.08, 0.46, 0.1), shell(th - 0.22, y_end, 0.08)]
    clump(pts, rng.uniform(0.15, 0.18), 0.056, segs=14, tip=rng.uniform(3.6, 4.6))

# 2. Long face-framing locks in front of the shoulders, down to the chest.
for side in (-1, 1):
    for th_deg, x_end, end, w in [(66, 0.5, -1.25, 0.14), (78, 0.58, -1.1, 0.15)]:
        th = math.radians(th_deg) * side
        pts = [shell(th * 0.85, 0.56, 0.06), shell(th, 0.2, 0.09), shell(th, -0.3, 0.1),
               Vector((0.6 * side, -0.62, -0.3)), Vector((x_end * side, end * 0.8, -0.42)), Vector((x_end * 0.95 * side, end, -0.44))]
        clump(pts, w, 0.06, segs=20, tip=rng.uniform(2.6, 3.2))

# 3. Half-up: a lock from each temple drawn back into the knot, and the knot's loops.
for side in (-1, 1):
    for th_deg, y0 in [(80, 0.42), (100, 0.36)]:
        th = math.radians(th_deg) * side
        ribbon([shell(th, y0, 0.07), shell(math.radians(140) * side, y0 + 0.08, 0.11), KNOT + Vector((0.05 * side, 0, -0.03))], 0.15, 0.05, segs=14, root=0.8, end_tie=True)
for k in range(4):
    a = k * math.pi / 2 + 0.4
    off = Vector((math.cos(a) * 0.09, math.sin(a) * 0.09, 0.02))
    ribbon([KNOT, KNOT + off * 1.2 + Vector((0, 0, 0.07)), KNOT + off * 0.4 + Vector((0, 0, 0.12))], 0.08, 0.06, segs=10, tip=1.5, root=1.0)

# 4. The long fall down her back to the waist.
long_back(count=10, span=68, length=-2.0, z_back=0.48, width=0.17, thick=0.07, centre_longer=0.12)

print("KNOT", [round(KNOT.x, 3), round(KNOT.y, 3), round(KNOT.z, 3)])
finish("lyra", (0.8, 0.83, 0.91))
