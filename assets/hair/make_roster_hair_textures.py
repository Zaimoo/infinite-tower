"""Strand textures for the roster-expansion heroes' hair (docs/hero-roster-expansion-concept.md).

One 512 x 1024 texture per hero, assets/hair/<hero>_hair_texture.png: darker roots at the top
fading through the mid colour to lighter tips at the bottom, a soft shine band near the root,
fine strand lines and a few darker clump grooves. Across U the left half is the outer locks and
the right half is a little darker and cooler, for the base sheet and inner layers
(tools/hair_ugc_kit.py maps clumps and the curtain that way), so the layers separate.
Our own textures; the same recipe as assets/hair/make_liora_hair_texture.py, with PIL:

    python assets/hair/make_roster_hair_textures.py [hero ...]
"""

import math
import os
import random
import sys

from PIL import Image

W, H = 512, 1024
HERE = os.path.dirname(os.path.abspath(__file__))

# hero: (root, mid, tip, shine)
HAIR = {
    "bram": ((48, 32, 22), (96, 62, 40), (132, 92, 58), (186, 146, 106)),
    "kestrel": ((112, 40, 20), (184, 80, 38), (228, 128, 68), (252, 192, 140)),
    "corvin": ((50, 42, 38), (100, 86, 76), (138, 122, 108), (192, 180, 168)),
    "tamsin": ((112, 150, 140), (180, 218, 206), (220, 242, 234), (250, 255, 252)),
    "orin": ((86, 92, 106), (128, 136, 150), (160, 168, 182), (204, 212, 224)),
    "pell": ((18, 22, 44), (38, 48, 94), (62, 76, 134), (122, 142, 204)),
    "mira": ((22, 16, 32), (52, 38, 76), (104, 84, 152), (164, 144, 214)),
    "wren": ((146, 108, 58), (204, 168, 106), (236, 210, 150), (255, 242, 204)),
    "draxen": ((46, 14, 10), (104, 38, 24), (148, 62, 36), (204, 112, 80)),
    "lyra": ((146, 152, 178), (204, 210, 232), (236, 240, 252), (255, 255, 255)),
    "celeste": ((172, 136, 88), (224, 196, 148), (244, 226, 190), (255, 249, 230)),
}


def smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def make(hero, colours, seed):
    rng = random.Random(seed)
    streak = [0.0] * W
    for _ in range(140):
        x = rng.randrange(W)
        amount = rng.uniform(-0.12, 0.08)
        for dx in range(-1, 2):
            streak[(x + dx) % W] += amount * (1 - abs(dx) * 0.5)
    for _ in range(18):
        x = rng.randrange(W)
        for dx in range(-7, 8):
            streak[(x + dx) % W] -= 0.11 * math.cos(dx / 7 * math.pi / 2)
    # Per column: the strand streaks, and the inner half (u > 0.5) a little darker and cooler.
    cols = []
    for x in range(W):
        inner = smooth((x / (W - 1) - 0.47) / 0.08)
        k = (1 + streak[x]) * (1 - 0.16 * inner)
        cols.append((k * (1 - 0.05 * inner), k, k))
    root, mid, tip, shine_c = colours
    data = bytearray()
    for y in range(H):
        v = 1 - y / (H - 1)  # 1 at the top row (root), 0 at the bottom (tip)
        a = smooth((0.98 - v) / 0.3)
        b = smooth((0.5 - v) / 0.45)
        sh = math.exp(-((v - 0.78) / 0.07) ** 2) * 0.5
        row = []
        for c in range(3):
            base = root[c] + (mid[c] - root[c]) * a
            base = base + (tip[c] - base) * b
            row.append(base + (shine_c[c] - base) * sh)
        for kr, kg, kb in cols:
            data += bytes((min(255, max(0, int(row[0] * kr))), min(255, max(0, int(row[1] * kg))), min(255, max(0, int(row[2] * kb)))))
    img = Image.frombytes("RGB", (W, H), bytes(data))
    out = os.path.join(HERE, f"{hero}_hair_texture.png")
    img.save(out)
    print(out)


if __name__ == "__main__":
    names = sys.argv[1:] or list(HAIR)
    for i, hero in enumerate(HAIR):
        if hero in names:
            make(hero, HAIR[hero], 5100 + i * 37)
