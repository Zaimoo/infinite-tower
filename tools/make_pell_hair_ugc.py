"""Pell's hair (docs/hero-roster-expansion-concept.md): neat dark-navy hair with a clean side part,
a Halcyr squire's tidy cut. Parted on his left; the fringe sweeps from the part across the forehead
to his right temple in pointed clumps that lengthen as they go (the left brow stays clear), with a
second, narrower layer behind to fill the gaps. On his right a framing lock falls in front of the
ear to the cheekbone; on his left the hair is combed down and back behind the ear. A layered back
tapers to pointed ends at the nape, with a shorter top layer over the crown. Built the way
tools/make_liora_hair_ugc.py builds its swept fringe, with tools/hair_ugc_kit.py, and textured
with assets/hair/pell_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("PellHair", seed=4616)

cap(front=0.34, side=0.06, back=-0.2)
curtain(-math.pi, math.pi, 0.915, hem(0.42, 0.06, -0.2, 70, 105), 0.04, 0.06, thick=0.035, nth=64, ny=8, grooves=26, depth=0.008)
crown()
PART = math.radians(-34)

# 1. Back (first, so the sides and fringe lie over it): clumps from the crown down to a tapered
#    nape, alternating depth so neighbours overlap, and a shorter top layer over the crown.
for k, th_deg in enumerate(range(100, 261, 13)):
    th = math.radians(th_deg + rng.uniform(-2, 2))
    off = 0.06 + (0.03 if k % 2 else 0.0)
    y_end = -0.2 - 0.06 * math.cos(math.radians(th_deg - 180)) + rng.uniform(-0.03, 0.03)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.93, 0.03), shell(th, 0.76, off + 0.03), shell(th, 0.42, off + 0.02),
           shell(th, 0.05, off + 0.02), shell(th + rng.uniform(-0.04, 0.04), y_end, off - 0.01)]
    clump(pts, rng.uniform(0.17, 0.2), 0.05, segs=13, tip=rng.uniform(3.4, 4.2), inner=(k % 2 == 0))
for th_deg in range(122, 240, 29):
    th = math.radians(th_deg + rng.uniform(-5, 5))
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.92, 0.07), shell(th, 0.76, 0.15), shell(th, 0.46, 0.15),
           shell(th, rng.uniform(0.12, 0.26), 0.14)]
    clump(pts, rng.uniform(0.15, 0.18), 0.05, segs=12, tip=3.4)

# 2. His left (the part side): combed down and back behind the ear, short and neat.
for th_deg, y_end in [(-52, 0.22), (-68, 0.12), (-84, 0.06), (-98, 0.0)]:
    th = math.radians(th_deg)
    pts = [shell(PART, 0.82, 0.02), shell(th * 0.85, 0.66, 0.07), shell(th, 0.4, 0.08), shell(th - math.radians(16), y_end, 0.07)]
    clump(pts, 0.18, 0.05, segs=12, tip=3.4, twist=-0.08)

# 3. His right side: combed down over the temple, and a framing lock in front of the ear.
for th_deg, y_end in [(86, 0.06), (100, 0.02)]:
    th = math.radians(th_deg)
    pts = [shell(th * 0.7, 0.8, 0.05), shell(th, 0.5, 0.08), shell(th + math.radians(6), y_end, 0.07)]
    clump(pts, 0.18, 0.05, segs=12, tip=3.4)
th = math.radians(72)
pts = [shell(th * 0.7, 0.66, 0.06), shell(th, 0.34, 0.1), shell(th, 0.04, 0.11), shell(th * 0.95, -0.14, 0.09), shell(th * 0.9, -0.24, 0.05)]
clump(pts, 0.17, 0.055, segs=15, tip=3.6, twist=0.1)

# 4. The swept fringe: every clump starts at the part, stays high near it, and only reaches its
#    own angle near the tip, leaning on to his right, so the fringe reads as one combed sweep.
#    Tips lengthen toward his right temple; heights alternate a little.
for k, th_deg in enumerate(range(-42, 75, 13)):
    th = math.radians(th_deg + rng.uniform(-1.5, 1.5))
    u = (th_deg + 42) / 116
    y_end = 0.3 - 0.16 * u + (0.01 if k % 2 else -0.008)
    f = [0.1, 0.35, 0.65, 0.88]
    hy = [0.88, 0.77, 0.6, (0.6 + y_end) / 2]
    off = [-0.01, 0.06, 0.09, 0.09]
    pts = [shell(PART + (th - PART) * f[i], hy[i], off[i]) for i in range(4)]
    pts.append(shell(th + math.radians(9), y_end, 0.065))
    clump(pts, 0.2, 0.06, segs=12, tip=3.8, twist=0.08)
for th_deg in range(-34, 70, 19):
    th = math.radians(th_deg)
    u = (th_deg + 34) / 104
    y_end = 0.34 - 0.14 * u
    pts = [shell(PART + (th - PART) * 0.1, 0.86, -0.03), shell(PART + (th - PART) * 0.4, 0.74, 0.02),
           shell(PART + (th - PART) * 0.75, 0.55, 0.04), shell(th + math.radians(6), y_end, 0.03)]
    clump(pts, 0.15, 0.035, segs=10, tip=3.2)

# 5. A fine wisp slipping out at the part side of the fringe.
th = math.radians(-40)
ribbon([shell(th * 0.85, 0.42, 0.07), shell(th, 0.26, 0.065), shell(th * 1.04, 0.12, 0.055), shell(th, 0.02, 0.05)],
       0.055, 0.026, segs=12, tip=2.2, root=0.8, twist=-0.12)

finish("pell", (0.15, 0.19, 0.37))
