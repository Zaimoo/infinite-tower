"""Mira's hair (docs/hero-roster-expansion-concept.md): a sleek lavender-black bob, a Solmere
star-dancer's. A choppy straight fringe across the brow, side clumps to the chin that curve in
toward the jaw, and a smooth back to the nape. Built with tools/hair_ugc_kit.py, textured with
assets/hair/mira_hair_texture.png (black roots fading to lavender ends).
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("MiraHair", seed=4707)

cap(front=0.3, side=-0.14, back=-0.28)
curtain(-math.pi, math.pi, 0.915, hem(0.5, -0.46, -0.42, 70, 104), 0.05, 0.085, thick=0.04, nth=64, ny=8, grooves=26, depth=0.01)
crown()

# 1. Choppy straight fringe across the brow.
for th_deg in range(-64, 65, 12):
    th = math.radians(th_deg + rng.uniform(-1.5, 1.5))
    y_end = 0.16 - 0.08 * (abs(th_deg) / 64) ** 2 + rng.uniform(-0.035, 0.035)
    pts = [shell(th * 0.3, 0.86, -0.01), shell(th * 0.7, 0.74, 0.06), shell(th * 0.95, 0.5, 0.095), shell(th, y_end, 0.075)]
    clump(pts, rng.uniform(0.15, 0.18), 0.056, segs=14, tip=rng.uniform(3.6, 4.6))

# 2. Side clumps to the chin, curving in toward the jaw at the tips.
for side in (-1, 1):
    for th_deg, y_end, off in [(64, -0.46, 0.09), (78, -0.56, 0.1), (92, -0.6, 0.105), (106, -0.54, 0.11)]:
        th = math.radians(th_deg + rng.uniform(-2, 2)) * side
        pts = [shell(th * 0.85, 0.6, off - 0.03), shell(th, 0.25, off), shell(th, -0.1, off + 0.005), shell(th * 0.97, y_end * 0.8, off), shell(th * 0.92, y_end, off - 0.03)]
        clump(pts, 0.18, 0.062, segs=16, tip=rng.uniform(3.4, 4.2))

# 3. Smooth back to the nape, a little longer at the sides than the middle.
for k, th_deg in enumerate(range(118, 243, 12)):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    off = 0.09 + (0.018 if k % 2 else 0.0)
    y_end = -0.46 + 0.06 * math.cos(math.radians(th_deg - 180)) + rng.uniform(-0.03, 0.03)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.93, 0.03), shell(th, 0.78, off), shell(th, 0.4, off + 0.01), shell(th, 0.0, off + 0.01), shell(th, y_end, off - 0.01)]
    clump(pts, rng.uniform(0.17, 0.2), 0.06, segs=16, tip=rng.uniform(3.2, 4.0))

finish("mira", (0.2, 0.15, 0.3))
