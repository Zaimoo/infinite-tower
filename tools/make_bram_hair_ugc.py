"""Bram's hair (docs/hero-roster-expansion-concept.md): short, cropped brown hair, a gate
watchman's practical cut. Short forward-brushed locks on top that lift a little at the hairline,
close-cut sides above the ears and a short tapered back. Built with tools/hair_ugc_kit.py and
textured with assets/hair/bram_hair_texture.png (assets/hair/make_roster_hair_textures.py).
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("BramHair", seed=4101)

cap(front=0.38, side=0.02, back=-0.24)
curtain(-math.pi, math.pi, 0.915, hem(0.42, 0.05, -0.26, 55, 100), 0.03, 0.05, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown()

# 1. Top: short locks brushed forward from the crown, their ends lifting at the hairline.
for th_deg in range(-63, 64, 14):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    y_end = 0.44 + 0.04 * (abs(th_deg) / 63) + rng.uniform(-0.03, 0.03)
    pts = [shell(th * 0.2, 0.9, 0.02), shell(th * 0.6, 0.76, 0.08), shell(th * 0.9, 0.58, 0.11), shell(th, y_end, 0.15)]
    clump(pts, rng.uniform(0.17, 0.2), 0.05, segs=12, tip=rng.uniform(2.0, 2.6))

# 2. Crown and back: short locks from the crown down to a tapered nape.
for k, th_deg in enumerate(range(100, 261, 16)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    y_end = -0.2 - 0.06 * math.cos(math.radians(th_deg - 180)) + rng.uniform(-0.03, 0.03)
    off = 0.06 + (0.015 if k % 2 else 0.0)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.92, 0.02), shell(th, 0.66, off), shell(th, 0.25, off), shell(th, y_end, off - 0.02)]
    clump(pts, rng.uniform(0.18, 0.21), 0.05, segs=12, tip=rng.uniform(1.8, 2.4))

# 3. Sides: close-cut, brushed down and back, ending above the ear.
for side in (-1, 1):
    for th_deg, y_end in [(68, 0.12), (84, 0.06), (98, 0.02)]:
        th = math.radians(th_deg) * side
        pts = [shell(th * 0.9, 0.7, 0.04), shell(th, 0.42, 0.06), shell(th + math.radians(8) * side, y_end, 0.05)]
        clump(pts, 0.17, 0.042, segs=10, tip=2.0)

finish("bram", (0.38, 0.24, 0.15))
