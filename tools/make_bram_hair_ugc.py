"""Bram's hair (docs/hero-roster-expansion-concept.md): short cropped brown hair, a gate watchman's
practical cut with some life in it. Chunky pointed clumps on top, lifted off the scalp and brushed
forward, with an uneven fringe (three longer pointed bangs over the brow, the rest short); short
sides swept back over the temples in pointed flicks; a short layered back whose points flick out a
little at the nape. Built with tools/hair_ugc_kit.py and textured with
assets/hair/bram_hair_texture.png (assets/hair/make_roster_hair_textures.py).
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("BramHair", seed=4111)

cap(front=0.3, side=0.16, back=-0.08)
curtain(-math.pi, math.pi, 0.915, hem(0.32, 0.22, -0.04, 50, 100), 0.03, 0.05, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown(dy=0.02, r=0.12)

# 1. Back and crown (first, so the top layer lies over it): two layers of pointed clumps from the
#    crown down to a short nape, the points flicking out a little.
for layer in (0, 1):
    for k, th_deg in enumerate(range(96 + 9 * layer, 265, 18)):
        th = math.radians(th_deg + rng.uniform(-3, 3))
        base = 0.04 + 0.04 * layer
        y_end = (-0.06 + 0.18 * layer) - 0.05 * math.cos(math.radians(th_deg - 180)) + rng.uniform(-0.04, 0.04)
        pts = [shell(math.pi * 0.5 + th * 0.5, 0.94, 0.03), shell(th, 0.74, base + 0.06), shell(th, 0.38, base + 0.05),
               shell(th + rng.uniform(-0.05, 0.05), y_end, base + 0.09)]
        clump(pts, rng.uniform(0.2, 0.24), 0.07, segs=12, tip=rng.uniform(3.2, 4.0), inner=(layer == 0))

# 2. Sides: short locks swept back over the temples, ending in pointed flicks above the ears.
for side in (-1, 1):
    for th_deg, y_end, w in [(64, 0.3, 0.19), (80, 0.24, 0.2), (96, 0.2, 0.19)]:
        th = math.radians(th_deg) * side
        pts = [shell(th * 0.75, 0.78, 0.06), shell(th, 0.5, 0.08), shell(th + math.radians(30) * side, y_end, 0.08)]
        clump(pts, w, 0.06, segs=11, tip=3.4, twist=0.12 * side)

# 3. Top: chunky clumps from the crown, lifted high and brushed forward, falling over the
#    hairline in points of uneven length. Three are longer bangs over the brow.
LONG = {-24: 0.17, 6: 0.22, 30: 0.19}
for k, th_deg in enumerate(range(-60, 61, 12)):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    near = min(LONG, key=lambda d: abs(d - th_deg))
    y_end = LONG[near] if abs(near - th_deg) <= 3 else 0.33 + 0.05 * (k % 2) + rng.uniform(-0.03, 0.03)
    lift = 0.1 + 0.03 * (k % 2)
    pts = [shell(th * 0.25, 0.94, 0.04), shell(th * 0.6, 0.86, lift), shell(th * 0.9, 0.66, lift + 0.02),
           shell(th * 1.02, (0.6 + y_end) / 2, lift - 0.02), shell(th * 1.05 + rng.uniform(-0.04, 0.04), y_end, 0.08)]
    clump(pts, rng.uniform(0.2, 0.24), 0.075, segs=14, tip=rng.uniform(3.4, 4.2), twist=rng.uniform(-0.15, 0.15))

# 4. A few shorter clumps over the crown, pointing back, so the top reads layered.
for th_deg in (140, 180, 220, 160, 200):
    th = math.radians(th_deg + rng.uniform(-8, 8))
    pts = [shell(0, 0.95, 0.06), shell(th, 0.88, 0.14), shell(th, 0.66, 0.14), shell(th, rng.uniform(0.35, 0.5), 0.13)]
    clump(pts, rng.uniform(0.18, 0.22), 0.06, segs=11, tip=3.4)

finish("bram", (0.38, 0.24, 0.15))
