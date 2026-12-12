"""Draxen's hair (docs/hero-roster-expansion-concept.md): spiky dark auburn hair, a star-forge
smith's wild crown. Big pointed spikes sweeping up and back from the crown, smaller spikes
jutting out at the sides and back, a few spikes pushed up off the forehead, and short sides.
Built with tools/hair_ugc_kit.py, textured with assets/hair/draxen_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("DraxenHair", seed=4909)

cap(front=0.38, side=0.02, back=-0.24)
curtain(-math.pi, math.pi, 0.915, hem(0.44, 0.06, -0.24, 55, 100), 0.03, 0.05, thick=0.035, nth=64, ny=8, grooves=26, depth=0.01)
crown()

# 1. Top: big spikes from the front of the crown sweeping up and back, flaring off the head.
for k, th_deg in enumerate(range(-56, 57, 14)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    rise = 1.02 + 0.08 * math.cos(math.radians(th_deg) * 1.4) + rng.uniform(-0.03, 0.03)
    pts = [shell(th, 0.5, 0.05), shell(th * 0.92, 0.82, 0.12), Vector((math.sin(th) * 0.5, rise, 0.24)),
           Vector((math.sin(th) * 0.62, rise + 0.04, 0.62 + rng.uniform(-0.05, 0.05)))]
    clump(pts, rng.uniform(0.21, 0.25), 0.075, segs=14, tip=1.6, root=0.85)

# 2. Back: spikes from the back of the crown jutting back and a little down.
for k, th_deg in enumerate(range(130, 231, 20)):
    th = math.radians(th_deg + rng.uniform(-4, 4))
    y0 = 0.62 + rng.uniform(-0.04, 0.04)
    pts = [shell(th, y0 + 0.2, 0.05), shell(th, y0, 0.14), shell(th + rng.uniform(-0.1, 0.1), y0 - 0.12, 0.42)]
    clump(pts, rng.uniform(0.2, 0.23), 0.075, segs=12, tip=1.6, root=0.85)
for k, th_deg in enumerate(range(140, 221, 20)):
    th = math.radians(th_deg + rng.uniform(-4, 4))
    pts = [shell(th, 0.4, 0.07), shell(th, 0.22, 0.12), shell(th, 0.02, 0.3)]
    clump(pts, 0.19, 0.065, segs=10, tip=1.6, root=0.85)

# 3. Sides: spikes swept back from the temples along the head, flaring out behind the ears.
for side in (-1, 1):
    for th_deg, y0, flare in [(66, 0.5, 0.34), (80, 0.3, 0.3), (92, 0.1, 0.24)]:
        th = math.radians(th_deg) * side
        pts = [shell(th, y0, 0.05), shell(th + math.radians(34) * side, y0 + 0.08, 0.12),
               shell(th + math.radians(66) * side, y0 + 0.14, flare)]
        clump(pts, 0.19, 0.068, segs=12, tip=1.6, root=0.85)

# 4. A few spikes pushed up off the forehead.
for th_deg in (-30, -8, 16, 38):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    root = shell(th, 0.46, 0.06)
    pts = [shell(th * 0.6, 0.78, 0.04), root + Vector((0, 0.0, -0.06)), root + Vector((math.sin(th) * 0.06, 0.16, -0.18))]
    clump(pts, 0.16, 0.065, segs=12, tip=1.5)

finish("draxen", (0.38, 0.13, 0.08))
