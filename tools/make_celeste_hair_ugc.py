"""Celeste's hair (docs/hero-roster-expansion-concept.md): long, straight champagne-blond hair
under a slim gold circlet (costume pieces), a choir oracle's. Parted in the centre, soft curtain
bangs falling to each side, long face-framing locks in front of the shoulders to the chest, and
the rest falling straight and smooth down her back to the waist. Built with tools/hair_ugc_kit.py,
textured with assets/hair/celeste_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("CelesteHair", seed=5111)

cap(front=0.3, side=-0.14, back=-0.34)
curtain(-math.pi, math.pi, 0.915, hem(0.5, -0.5, -0.5, 64, 104), 0.05, 0.08, thick=0.04, nth=64, ny=8, grooves=26, depth=0.008)
crown()

# 1. Centre part with curtain bangs: each side sweeps out from the part, longer toward the temples.
for side in (-1, 1):
    for k, th_deg in enumerate((6, 18, 30, 42, 54)):
        th = math.radians(th_deg) * side
        y_end = 0.3 - 0.07 * k + rng.uniform(-0.02, 0.02)
        pts = [shell(0.02 * side, 0.86, 0.0), shell(th * 0.6, 0.72, 0.07), shell(th + 0.1 * side, 0.46, 0.1), shell(th + 0.22 * side, y_end, 0.085)]
        clump(pts, 0.16, 0.055, segs=14, tip=rng.uniform(3.8, 4.6))

# 2. Long face-framing locks in front of the shoulders, down to the chest.
for side in (-1, 1):
    for th_deg, x_end, end, w in [(68, 0.48, -1.35, 0.15), (80, 0.57, -1.2, 0.16)]:
        th = math.radians(th_deg) * side
        pts = [shell(th * 0.85, 0.56, 0.06), shell(th, 0.2, 0.09), shell(th, -0.3, 0.1),
               Vector((0.6 * side, -0.62, -0.3)), Vector((x_end * side, end * 0.8, -0.42)), Vector((x_end * 0.95 * side, end, -0.44))]
        clump(pts, w, 0.06, segs=20, tip=rng.uniform(3.0, 3.6))

# 3. Smooth top layer over the head, from the part down the sides and back.
for k, th_deg in enumerate(range(80, 281, 20)):
    th = math.radians(th_deg)
    pts = [shell(math.pi * 0.5 + th * 0.5 if th_deg < 180 else th * 0.5 + math.pi * 0.5, 0.93, 0.02), shell(th, 0.74, 0.08), shell(th, 0.35, 0.095), shell(th, -0.1, 0.1)]
    clump(pts, 0.2, 0.05, segs=12, tip=2.4)

# 4. The long fall down her back to the waist.
long_back(count=10, span=70, length=-2.05, z_back=0.48, width=0.17, thick=0.068, centre_longer=0.1)

finish("celeste", (0.88, 0.78, 0.6))
