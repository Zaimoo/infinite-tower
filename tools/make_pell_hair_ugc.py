"""Pell's hair (docs/hero-roster-expansion-concept.md): neat dark-navy hair with a side part, a
Halcyr squire's tidy cut. A part on his left; the top combed across to his right and a little
forward, a short neat fringe clear of the brows, combed-down sides above the ears and a short,
tidy back. Built with tools/hair_ugc_kit.py, textured with assets/hair/pell_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("PellHair", seed=4606)

cap(front=0.36, side=0.0, back=-0.26)
curtain(-math.pi, math.pi, 0.915, hem(0.42, 0.04, -0.28, 55, 100), 0.03, 0.05, thick=0.035, nth=64, ny=8, grooves=26, depth=0.008)
crown()
PART = math.radians(-38)

# 1. Top: combed from the part across to his right and forward, ending in a neat fringe.
for k, th_deg in enumerate(range(-30, 71, 12)):
    th = math.radians(th_deg)
    y_end = 0.38 + 0.08 * max(0.0, th_deg / 70) + rng.uniform(-0.02, 0.02)
    pts = [shell(PART, 0.8, 0.02), shell(PART + (th - PART) * 0.4, 0.84, 0.07), shell(th * 0.85, 0.66, 0.09), shell(th + 0.1, y_end, 0.1)]
    clump(pts, 0.2, 0.05, segs=14, tip=rng.uniform(3.0, 3.6))

# 2. Left of the part: short locks combed down toward his left ear.
for th_deg in (-50, -64, -78):
    th = math.radians(th_deg)
    pts = [shell(PART, 0.8, 0.02), shell(th, 0.66, 0.07), shell(th - 0.05, 0.36, 0.075), shell(th - 0.08, 0.14, 0.06)]
    clump(pts, 0.18, 0.045, segs=12, tip=2.6)

# 3. Sides combed down, ending above the ears.
for side in (-1, 1):
    for th_deg, y_end in [(86, 0.05), (100, 0.02)]:
        th = math.radians(th_deg) * side
        pts = [shell(th * 0.9, 0.7, 0.04), shell(th, 0.42, 0.06), shell(th, y_end, 0.05)]
        clump(pts, 0.17, 0.04, segs=10, tip=2.2)

# 4. A short, tidy back.
for k, th_deg in enumerate(range(112, 249, 17)):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.92, 0.02), shell(th, 0.62, 0.065), shell(th, 0.2, 0.065), shell(th, -0.24 + rng.uniform(-0.02, 0.02), 0.045)]
    clump(pts, 0.21, 0.046, segs=12, tip=2.2)

finish("pell", (0.15, 0.19, 0.37))
