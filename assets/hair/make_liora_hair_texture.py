"""Generates Liora's hair texture (assets/hair/liora_hair_texture.png).

Warm chestnut hair: deep brown at the roots, a soft copper shine near the root, and lighter
honey-chestnut toward the tips, with fine strand lines and darker clump grooves. The hair mesh
(tools/make_liora_hair_ugc.py) maps every lock and every braid plait along its own length (V from
1 at the root to 0 at the tip, U across), so the strands follow the hair. Our own texture; the
same recipe as assets/hair/make_isabelle_hair_texture.py, written with numpy and Blender's image
API so it needs no extra packages (Blender's Python has no PIL):

    /Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \\
        --python assets/hair/make_liora_hair_texture.py
"""

import math
import os
import random

import bpy
import numpy as np

W, H = 256, 1024
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "liora_hair_texture.png")

ROOT = (70, 40, 28)
MID = (122, 74, 46)
TIP = (170, 116, 72)
SHINE = (222, 176, 124)


def smooth(t):
    t = np.clip(t, 0.0, 1.0)
    return t * t * (3 - 2 * t)


def main():
    rng = random.Random(4242)
    streak = np.zeros(W)
    for _ in range(70):
        x = rng.randrange(W)
        amount = rng.uniform(-0.12, 0.08)
        for dx in range(-1, 2):
            streak[(x + dx) % W] += amount * (1 - abs(dx) * 0.5)
    for _ in range(9):
        x = rng.randrange(W)
        for dx in range(-6, 7):
            streak[(x + dx) % W] -= 0.12 * math.cos(dx / 6 * math.pi / 2)

    root, mid, tip, shine_c = (np.array(c, dtype=float) for c in (ROOT, MID, TIP, SHINE))
    v = 1 - np.arange(H) / (H - 1)                     # 1 at the top row (root), 0 at the bottom (tip)
    a = smooth((0.98 - v) / 0.3)[:, None]
    base = root + (mid - root) * a
    b = smooth((0.5 - v) / 0.45)[:, None]
    base = base + (tip - base) * b
    shine = (np.exp(-((v - 0.78) / 0.07) ** 2) * 0.55)[:, None]
    colour = base + (shine_c - base) * shine           # (H, 3)
    rgb = np.clip(colour[:, None, :] * (1 + streak)[None, :, None], 0, 255)  # (H, W, 3), row 0 = root

    # Blender images start at the bottom row; flip so the root ends up at the top of the PNG.
    rgba = np.concatenate([rgb[::-1] / 255.0, np.ones((H, W, 1))], axis=2).astype(np.float32)
    img = bpy.data.images.new("LioraHairTexture", W, H, alpha=False)
    img.colorspace_settings.name = "sRGB"
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = OUT
    img.file_format = "PNG"
    img.save()
    print(OUT)


main()
