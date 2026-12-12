"""Wren's hair (docs/hero-roster-expansion-concept.md): tousled sandy-blond hair, an apprentice
star-scribe who forgets to comb it. A messy fringe falling every way over the brow, clumps
sticking out over the crown, sides flicking out above the ears, a back layered to the nape with
outward flicks, and a strand sticking up. Built with tools/hair_ugc_kit.py, textured with
assets/hair/wren_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("WrenHair", seed=4808)

cap(front=0.32, side=-0.06, back=-0.3)
curtain(-math.pi, math.pi, 0.915, hem(0.46, -0.06, -0.34, 62, 102), 0.05, 0.08, thick=0.04, nth=64, ny=8, grooves=26, depth=0.012)
crown()

# 1. Messy fringe: clumps swaying both ways, staggered ends over the brow.
for th_deg in range(-62, 63, 12):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    sway = rng.uniform(-0.18, 0.18)
    y_end = 0.24 + rng.uniform(-0.08, 0.07)
    pts = [shell(th * 0.3, 0.86, 0.0), shell(th * 0.7, 0.74, 0.08), shell(th + sway * 0.4, 0.5, 0.12), shell(th + sway, y_end, 0.1)]
    clump(pts, rng.uniform(0.15, 0.19), 0.06, segs=14, tip=rng.uniform(2.6, 3.4))

# 2. Crown: clumps sticking out in all directions, standing off the head.
for k in range(12):
    th = math.radians(k * 30 + rng.uniform(-10, 10))
    root = shell(th, 0.88, 0.02)
    lift = rng.uniform(0.03, 0.09)
    pts = [root, shell(th, 0.72, 0.1 + lift * 0.5), shell(th + rng.uniform(-0.15, 0.15), 0.42 + rng.uniform(-0.08, 0.06), 0.13 + lift)]
    clump(pts, rng.uniform(0.14, 0.17), 0.058, segs=12, tip=rng.uniform(2.0, 2.6))

# 3. Sides flicking out above the ears.
for side in (-1, 1):
    for th_deg, y_end in [(70, -0.08), (86, -0.14), (102, -0.12)]:
        th = math.radians(th_deg + rng.uniform(-4, 4)) * side
        pts = [shell(th * 0.85, 0.62, 0.07), shell(th, 0.28, 0.1), shell(th, y_end * 0.5, 0.11), shell(th * 1.04, y_end, 0.17)]
        clump(pts, 0.16, 0.056, segs=12, tip=2.2)

# 4. Back layered to the nape, every tip flicking out.
for k, th_deg in enumerate(range(118, 243, 14)):
    th = math.radians(th_deg + rng.uniform(-4, 4))
    off = 0.09 + (0.02 if k % 2 else 0.0)
    y_end = rng.uniform(-0.4, -0.26)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.92, 0.04), shell(th, 0.72, off), shell(th, 0.3, off), shell(th + rng.uniform(-0.1, 0.1), y_end, off + rng.uniform(0.06, 0.12))]
    clump(pts, rng.uniform(0.16, 0.2), 0.058, segs=14, tip=rng.uniform(2.0, 2.6))

# 5. The strand that never lies down.
root = shell(math.radians(175), 0.9, 0.0)
strand([root, root + Vector((0.03, 0.14, -0.03)), root + Vector((0.07, 0.2, -0.16)), root + Vector((0.1, 0.17, -0.28))], 0.06, 0.032)

finish("wren", (0.8, 0.65, 0.42))
