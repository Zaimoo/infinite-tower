"""Orin's hair (docs/hero-roster-expansion-concept.md): swept-back storm-grey hair with copper
beads, a Kairnfolk highland mage's. Long locks swept straight back from the brow over the head,
the sides swept back over the ears, and a longer back falling to the nape; two thin braids
behind the ears end in copper beads (costume pieces at BEAD_L / BEAD_R, printed). Built with
tools/hair_ugc_kit.py, textured with assets/hair/orin_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("OrinHair", seed=4505)

cap(front=0.36, side=-0.05, back=-0.4)
curtain(-math.pi, math.pi, 0.915, hem(0.42, 0.0, -0.46, 55, 100), 0.04, 0.07, thick=0.04, nth=64, ny=8, grooves=26, depth=0.012)
crown()

# 1. Swept back: wide locks from the hairline up over the head and down the back.
for th_deg in range(-60, 61, 15):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    back = math.pi - th * 0.7
    pts = [shell(th, 0.36, 0.01), shell(th * 0.95, 0.56, 0.06), shell(th * 0.9, 0.78, 0.08),
           Vector((math.sin(th) * 0.38, CY + RY + 0.09, 0.02)), shell(back, 0.72, 0.1), shell(back, 0.2, 0.11),
           shell(back, -0.36 + rng.uniform(-0.06, 0.06), 0.1)]
    clump(pts, 0.2, 0.05, segs=24, tip=rng.uniform(2.4, 3.0), root=0.5, twist=rng.uniform(-0.2, 0.2))

# 2. Sides swept back over the ears.
for side in (-1, 1):
    for d, y0 in [(64, 0.38), (82, 0.28), (100, 0.18)]:
        th = math.radians(d) * side
        pts = [shell(th, y0, 0.03), shell(th + math.radians(28) * side, y0 + 0.06, 0.06),
               shell(th + math.radians(56) * side, y0 - 0.02, 0.08), shell(math.radians(150) * side, y0 - 0.28, 0.09)]
        clump(pts, 0.17, 0.045, segs=14, tip=2.6, root=0.4)

# 3. Back: overlapping locks falling to the nape.
for k, th_deg in enumerate(range(124, 237, 14)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    pts = [shell(th, 0.7, 0.085), shell(th, 0.3, 0.09), shell(th, -0.1, 0.085), shell(th, rng.uniform(-0.5, -0.42), 0.07)]
    clump(pts, 0.2, 0.05, segs=14, tip=2.2, inner=(k % 2 == 1))

# 4. Two thin braids behind the ears, each ending in a copper bead.
ends = []
for side in (-1, 1):
    a, b = math.radians(108) * side, math.radians(114) * side
    ends.append(braid([shell(a, 0.2, 0.08), shell(a, -0.1, 0.1), shell(b, -0.4, 0.11), shell(b, -0.62, 0.12)], width=0.05, plaits=7))
print("BEAD_L", [round(c, 3) for c in ends[0]], "BEAD_R", [round(c, 3) for c in ends[1]])

finish("orin", (0.55, 0.56, 0.58))
