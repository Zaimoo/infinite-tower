"""Draxen's hair (docs/hero-roster-expansion-concept.md): spiky dark auburn hair, a star-forge
smith's wild crown. Thick pointed spikes in overlapping tiers all round the head, each tier's points
flaring further off the head the higher it sits, like a heap of embers; a jagged fringe of spikes
over the brow that point down and out, flaring spikes over the temples and ears, and a top tier
of wide spikes standing up and out from the crown. Built the way
tools/make_gide_hair_ugc.py layers its spikes, with tools/hair_ugc_kit.py, and textured with
assets/hair/draxen_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("DraxenHair", seed=4919)

cap(front=0.36, side=0.0, back=-0.2)
curtain(-math.pi, math.pi, 0.915, hem(0.4, 0.04, -0.18, 55, 100), 0.03, 0.05, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown(dy=0.02, r=0.12)


def spike(th, y0, y1, off0, flare, width, thick=0.08, sway=0.0, tip=1.9):
    """A pointed spike from (th, y0) down the head to y1, lifting off it to `flare` at the tip."""
    ym = (y0 + y1) / 2
    pts = [shell(th, y0, off0), shell(th + sway * 0.4, ym, off0 + (flare - off0) * 0.3),
           shell(th + sway, y1, flare)]
    clump(pts, width, thick, segs=12, tip=tip, root=0.8, twist=rng.uniform(-0.12, 0.12))


# 1. Tiers round the sides and back (lowest first, so each higher tier lies over the one below):
#    longer spikes low down, shorter ones higher, each flaring further out.
TIERS = [  # (start azimuth, step, y0, y1, off0, flare, width)
    (64, 19, 0.5, -0.12, 0.04, 0.2, 0.25),
    (72, 21, 0.72, 0.16, 0.08, 0.28, 0.26),
    (84, 24, 0.88, 0.42, 0.12, 0.36, 0.25),
]
for t, (start, step, y0, y1, off0, flare, w) in enumerate(TIERS):
    th_deg = start + rng.uniform(0, step * 0.4)
    while th_deg <= 360 - start + 0.1:
        th = math.radians(th_deg + rng.uniform(-3, 3))
        side = 1 if th_deg < 180 else -1
        spike(th, y0 + rng.uniform(-0.03, 0.03), y1 + rng.uniform(-0.06, 0.06), off0, flare + rng.uniform(-0.04, 0.04),
              w * rng.uniform(0.92, 1.06), sway=math.radians(6) * side, tip=rng.uniform(1.7, 2.1))
        th_deg += step

# 2. Temples: spikes swept back over the ears, flaring out behind them.
for side in (-1, 1):
    for d, y0, y1, flare in [(58, 0.62, 0.22, 0.24), (72, 0.5, 0.06, 0.26)]:
        th = math.radians(d) * side
        pts = [shell(th * 0.9, y0, 0.06), shell(th + math.radians(16) * side, (y0 + y1) / 2 + 0.04, 0.12),
               shell(th + math.radians(36) * side, y1, flare)]
        clump(pts, 0.23, 0.08, segs=12, tip=1.9, root=0.8)

# 3. Jagged fringe: spikes from the top of the head falling over the brow, pointing down and out,
#    of uneven length.
for k, th_deg in enumerate(range(-48, 49, 16)):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    y_end = 0.3 + (0.08 if k % 2 else 0.0) + rng.uniform(-0.03, 0.03)
    pts = [shell(th * 0.4, 0.9, 0.06), shell(th * 0.8, 0.74, 0.14), shell(th * 1.0, 0.54, 0.15),
           shell(th * 1.12, y_end, 0.13)]
    clump(pts, rng.uniform(0.22, 0.26), 0.08, segs=13, tip=rng.uniform(1.9, 2.3), root=0.8, twist=rng.uniform(-0.1, 0.1))

# 4. Top tier: wide spikes from the crown radiating out over the tiers, standing up and out, so
#    the crown is closed and the silhouette ends in a spiky peak.
for k in range(9):
    th = math.radians(20 + 40 * k + rng.uniform(-6, 6))
    pts = [shell(th, 0.96, 0.04), shell(th, 0.84, 0.16), shell(th + math.radians(4), 0.58, 0.32 + rng.uniform(-0.03, 0.04))]
    clump(pts, rng.uniform(0.24, 0.28), 0.085, segs=11, tip=1.8, root=0.85, twist=rng.uniform(-0.12, 0.12))

finish("draxen", (0.38, 0.13, 0.08))
