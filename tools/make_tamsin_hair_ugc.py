"""Tamsin's hair (docs/hero-roster-expansion-concept.md): a soft, wavy silver-mint bob, a
Velmari lampkeeper's. A side-parted fringe swept to her right, gently waving side clumps to the
chin that curl in at the tips, and a wavy back to the nape. Built with tools/hair_ugc_kit.py,
textured with assets/hair/tamsin_hair_texture.png.
"""
import os, math
from mathutils import Vector
exec(open(os.path.join(os.getcwd(), "tools", "hair_ugc_kit.py"), encoding="utf-8").read())
rng = begin("TamsinHair", seed=4404)

cap(front=0.3, side=-0.14, back=-0.26)
curtain(-math.pi, math.pi, 0.915, hem(0.5, -0.4, -0.4, 70, 104), 0.05, 0.09, thick=0.04, nth=64, ny=8, grooves=26, depth=0.01)
crown()

def wavy(th, top, bottom, off, amp=0.035, waves=2.0, n=6, flick=0.0, curl=0.0):
    pts = []
    for i in range(n):
        t = i / (n - 1)
        y = top + (bottom - top) * t
        w = amp * math.sin(t * waves * math.pi) * t
        pts.append(shell(th * (1 - curl * t * t) + w, y, off + 0.01 * t + flick * t ** 3))
    return pts

# 1. Side-parted fringe from a part on her left, swept to her right, soft rounded ends.
PART = math.radians(-24)
for k, th_deg in enumerate(range(-46, 47, 13)):
    th = math.radians(th_deg)
    y_end = 0.2 + rng.uniform(-0.03, 0.03) + 0.06 * (th_deg / 46)
    pts = [shell(PART * 0.4, 0.86, 0.0), shell(PART + (th - PART) * 0.5, 0.72, 0.07), shell(th + 0.08, 0.48, 0.1), shell(th + 0.2, y_end, 0.085)]
    clump(pts, rng.uniform(0.18, 0.21), 0.06, segs=14, blunt=True)

# 2. Waving side clumps to the chin, curling in toward the jaw at the tips.
for side in (-1, 1):
    for th_deg, y_end, off in [(64, -0.42, 0.1), (78, -0.52, 0.11), (92, -0.56, 0.115), (106, -0.5, 0.12)]:
        th = math.radians(th_deg + rng.uniform(-2, 2)) * side
        pts = [shell(th * 0.85, 0.62, off - 0.04)] + wavy(th, 0.3, y_end + rng.uniform(-0.04, 0.03), off, amp=0.07 * side, waves=2.5, curl=0.06)
        clump(pts, 0.2, 0.066, segs=18, blunt=True)

# 3. Wavy back to the nape.
for k, th_deg in enumerate(range(120, 241, 13)):
    th = math.radians(th_deg + rng.uniform(-3, 3))
    off = 0.1 + (0.02 if k % 2 else 0.0)
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.93, 0.03), shell(th, 0.76, off)] + wavy(th, 0.45, rng.uniform(-0.5, -0.4), off, amp=0.07 * (1 if k % 2 else -1), waves=2.5, flick=0.05)
    clump(pts, rng.uniform(0.2, 0.23), 0.064, segs=18, blunt=True)

# 4. Soft volume over the crown.
for th_deg in range(110, 251, 35):
    th = math.radians(th_deg + rng.uniform(-6, 6))
    pts = [shell(math.pi * 0.5 + th * 0.5, 0.93, 0.05), shell(th, 0.74, 0.13), shell(th, 0.45, 0.15), shell(th, rng.uniform(0.0, 0.2), 0.17)]
    clump(pts, 0.17, 0.058, segs=12, tip=4.0)

finish("tamsin", (0.6, 0.8, 0.74))
