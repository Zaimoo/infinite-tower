"""Corvin's hair (docs/hero-roster-expansion-concept.md): messy ash-brown hair with long bangs
falling over his right eye, a back-alley runner's untidy cut. Choppy fringe clumps across the
brow, one heavy lock over the right eye (+X), layered sides to the earlobes and a back layered
to the nape with outward flicks. Built with tools/hair_ugc_kit.py, textured with
assets/hair/corvin_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("CorvinHair", seed=4303)

cap(front=0.3, side=-0.1, back=-0.3)
curtain(-math.pi, math.pi, 0.915, hem(0.46, -0.08, -0.34, 64, 104), 0.04, 0.07, thick=0.04, nth=64, ny=8, grooves=26, depth=0.01)
crown()

# 1. Choppy fringe swept toward his right, ending around the brows.
SWEEP = math.radians(9)
for th_deg in range(-62, 63, 13):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    y_end = 0.2 + rng.uniform(-0.05, 0.05) - 0.06 * max(0.0, th_deg / 62)
    pts = [shell(th * 0.3, 0.86, -0.01), shell(th * 0.7, 0.72, 0.06), shell(th * 0.95 + SWEEP * 0.4, 0.48, 0.1), shell(th + SWEEP, y_end, 0.08)]
    clump(pts, rng.uniform(0.15, 0.19), 0.058, segs=14, tip=rng.uniform(3.0, 4.0))

# 2. The long lock over his right eye, and a shorter one beside it.
for th_deg, y_end, w in [(22, -0.06, 0.2), (36, 0.04, 0.16)]:
    th = math.radians(th_deg)
    pts = [shell(th * 0.2, 0.88, 0.0), shell(th * 0.6, 0.72, 0.08), shell(th * 0.9, 0.42, 0.12), shell(th, 0.15, 0.11), shell(th + 0.08, y_end, 0.09)]
    clump(pts, w, 0.065, segs=16, tip=3.2, twist=0.12)

# 3. Sides: layered to the earlobes, flicking out a little.
for side in (-1, 1):
    for th_deg, y_end in [(70, -0.12), (86, -0.22), (102, -0.2)]:
        th = math.radians(th_deg + rng.uniform(-3, 3)) * side
        pts = [shell(th * 0.85, 0.62, 0.06), shell(th, 0.28, 0.09), shell(th, y_end * 0.6, 0.095), shell(th * 1.03, y_end, 0.13)]
        clump(pts, 0.16, 0.055, segs=12, tip=2.4)

# 4. Back: layered clumps to the nape with outward flicks.
for k, th_deg in enumerate(range(116, 245, 14)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    off = 0.08 + (0.02 if k % 2 else 0.0)
    y_end = rng.uniform(-0.42, -0.3)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.92, 0.03), shell(th, 0.74, off), shell(th, 0.35, off), shell(th, y_end * 0.6, off + 0.01), shell(th, y_end, off + 0.07)]
    clump(pts, rng.uniform(0.16, 0.2), 0.058, segs=14, tip=rng.uniform(2.0, 2.6))

# 5. Messy top: short clumps flicking up over the crown, and one stray strand.
for th_deg in range(110, 251, 35):
    th = math.radians(th_deg + rng.uniform(-8, 8))
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.93, 0.05), shell(th, 0.75, 0.13), shell(th, 0.5, 0.15), shell(th, rng.uniform(0.2, 0.35), 0.2)]
    clump(pts, 0.13, 0.05, segs=10, tip=2.2)
root = shell(math.radians(170), 0.9, 0.0)
strand([root, root + Vector((0.02, 0.12, -0.02)), root + Vector((0.05, 0.16, -0.14))], 0.05, 0.03)

finish("corvin", (0.4, 0.34, 0.3))
