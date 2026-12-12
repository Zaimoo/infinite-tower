"""Orin's hair (docs/hero-roster-expansion-concept.md): storm-grey hair blown back by his own
storm, with copper beads, a Kairnfolk highland mage's. Thick pointed clumps rise off the brow and
sweep back over the head in tiers, each tier's points flicking up and out behind like wind-blown
hair; the sides sweep back over the ears; the back is layered in points that flare out at the
nape. One loose storm-touched forelock curls over the forehead, and two braids behind the ears
end in copper beads (costume pieces at BEAD_L / BEAD_R, printed). Built with
tools/hair_ugc_kit.py, textured with assets/hair/orin_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("OrinHair", seed=4515)

cap(front=0.36, side=-0.02, back=-0.34)
curtain(-math.pi, math.pi, 0.915, hem(0.4, 0.04, -0.36, 55, 100), 0.04, 0.07, thick=0.04, nth=64, ny=8, grooves=26, depth=0.012)
crown(dy=0.02, r=0.12)


# 1. Back (first): layered points from the crown down to the nape, each flaring out at its tip.
for layer in (0, 1):
    for k, th_deg in enumerate(range(112 + 8 * layer, 249, 16)):
        th = math.radians(th_deg + rng.uniform(-3, 3))
        base = 0.08 + 0.05 * layer
        y_end = (-0.4 + 0.26 * layer) + rng.uniform(-0.05, 0.05)
        pts = [shell(th, 0.7, base), shell(th, 0.3, base + 0.01), shell(th, (0.3 + y_end) / 2, base + 0.02),
               shell(th + rng.uniform(-0.06, 0.06), y_end, base + 0.1)]
        clump(pts, rng.uniform(0.2, 0.23), 0.06, segs=13, tip=rng.uniform(3.4, 4.2), inner=(layer == 0))

# 2. Sides swept back over the ears, ending in points behind them.
for side in (-1, 1):
    for d, y0, y1 in [(66, 0.42, 0.12), (82, 0.3, -0.02), (98, 0.2, -0.14)]:
        th = math.radians(d) * side
        pts = [shell(th, y0, 0.04), shell(th + math.radians(18) * side, y0 + 0.04, 0.08),
               shell(th + math.radians(40) * side, (y0 + y1) / 2 + 0.03, 0.1), shell(th + math.radians(58) * side, y1, 0.15)]
        clump(pts, 0.2, 0.06, segs=14, tip=3.6, root=0.5, twist=0.1 * side)

# 3. Swept back: wide clumps rise off the brow and run back over the crown along the head's
#    meridian (the same azimuth up the front, its mirror down the back), ending behind the head in
#    points that lift a little out, over the back layer. Depth and length alternate, so neighbours
#    overlap and the ends read as layered points.
for k, th_deg in enumerate(range(-60, 61, 12)):
    th = math.radians(th_deg + rng.uniform(-1.5, 1.5))
    lift = 0.08 + (0.035 if k % 2 else 0.0)
    rear = math.pi - th * 0.85
    ye = (0.36 if k % 2 else 0.12) + rng.uniform(-0.04, 0.04) + 0.12 * abs(th_deg) / 60
    pts = [shell(th, 0.37, 0.0), shell(th, 0.6, lift * 0.85), shell(th * 0.92, 0.84, lift),
           Vector((math.sin(th) * 0.34, CY + RY + lift * 0.9, CZ + 0.06)),
           shell(rear, 0.78, lift + 0.02), shell(rear, (0.78 + ye) / 2, lift + 0.03), shell(rear, ye, lift + 0.1)]
    clump(pts, rng.uniform(0.26, 0.3), 0.07, segs=22, tip=rng.uniform(4.0, 4.8), root=0.6)

# 4. One loose storm-touched forelock slipping out of the sweep on his right, curving across the
#    forehead toward his temple in a soft S, close to the brow.
th = math.radians(10)
pts = [shell(th, 0.5, 0.07), shell(th * 1.8, 0.4, 0.06), shell(th * 2.8, 0.3, 0.045), shell(th * 3.4, 0.2, 0.035), shell(th * 3.6, 0.12, 0.03)]
ribbon(pts, 0.07, 0.03, segs=14, tip=2.4, root=0.8, twist=0.15)

# 5. Two braids behind the ears, each ending in a copper bead.
ends = []
for side in (-1, 1):
    a, b = math.radians(104) * side, math.radians(110) * side
    ends.append(braid([shell(a, 0.18, 0.1), shell(a, -0.12, 0.12), shell(b, -0.42, 0.13), shell(b, -0.62, 0.13)], width=0.075, plaits=8))
print("BEAD_L", [round(c, 3) for c in ends[0]], "BEAD_R", [round(c, 3) for c in ends[1]])

finish("orin", (0.55, 0.56, 0.58))
