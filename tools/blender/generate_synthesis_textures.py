"""
Generates 3 crisp 1024x1024 textures for Option B: Alchemical Obsidian Crucible Sanctum:
  1. Synthesis_MagicCircle.png   — Transparent RGBA 16-stud glowing cyan & violet alchemical floor circle
  2. Synthesis_StainedGlass.png  — Luminous cyan-to-violet Gothic leaded stained-glass lancet pattern
  3. Synthesis_RuneFrieze.png    — Seamless horizontal glowing arcane violet alchemy rune strip (RGBA)
"""
import math
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = r"c:\WORK\infinite-tower\assets\models\facilities\synthesis_chamber_v2"
os.makedirs(OUT_DIR, exist_ok=True)


GLYPH_LIB = [
    [(-0.35, -0.5, 0.35, 0.5), (0.0, -0.5, 0.0, 0.5), (0.0, 0.0, 0.38, -0.35)],
    [(0.0, -0.5, 0.0, 0.5), (-0.35, -0.15, 0.0, 0.45), (0.35, -0.15, 0.0, 0.45)],
    [(-0.32, -0.5, -0.32, 0.5), (0.32, -0.5, 0.32, 0.5), (-0.32, -0.2, 0.32, 0.25)],
    [(-0.35, -0.45, 0.35, 0.45), (-0.35, 0.45, 0.35, -0.45), (0.0, -0.5, 0.0, 0.5)],
    [(0.0, -0.5, 0.0, 0.5), (0.0, 0.45, 0.36, 0.12), (0.36, 0.12, 0.0, -0.15), (0.0, -0.15, 0.36, -0.48)],
    [(-0.34, 0.0, 0.0, 0.48), (0.0, 0.48, 0.34, 0.0), (0.34, 0.0, 0.0, -0.48), (0.0, -0.48, -0.34, 0.0)],
    [(-0.32, -0.5, 0.0, 0.5), (0.0, 0.5, 0.32, -0.5), (-0.22, -0.05, 0.22, -0.05)],
    [(0.0, -0.5, 0.0, 0.5), (-0.35, 0.32, 0.35, 0.32), (-0.24, -0.25, 0.24, -0.25)],
]


def generate_magic_circle(size: int = 1024):
    cyan_mask = Image.new("L", (size, size), 0)
    viol_mask = Image.new("L", (size, size), 0)
    dc = ImageDraw.Draw(cyan_mask)
    dv = ImageDraw.Draw(viol_mask)
    cx, cy = size * 0.5, size * 0.5

    # Concentric cyan & violet rings
    for rad, w in ((size * 0.475, 7), (size * 0.455, 4), (size * 0.345, 7), (size * 0.235, 5)):
        dc.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), outline=255, width=w)
    for rad, w in ((size * 0.435, 6), (size * 0.365, 6), (size * 0.255, 4)):
        dv.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), outline=255, width=w)

    # Inscribed hexagram (two overlapping equilateral triangles) in cyan
    r_hex = size * 0.342
    for offset_deg in (0, 60):
        pts = []
        for k in range(3):
            a = math.radians(offset_deg + k * 120 - 90)
            pts.append((cx + math.cos(a) * r_hex, cy + math.sin(a) * r_hex))
        dc.polygon(pts, outline=255, width=6)

    # Secondary inner 6-pointed star in violet
    r_in = size * 0.232
    for offset_deg in (30, 90):
        pts = []
        for k in range(3):
            a = math.radians(offset_deg + k * 120 - 90)
            pts.append((cx + math.cos(a) * r_in, cy + math.sin(a) * r_in))
        dv.polygon(pts, outline=235, width=4)

    # 6 small alchemical node circles at hexagram vertices
    for k in range(6):
        a = math.radians(k * 60 - 90)
        nx = cx + math.cos(a) * (size * 0.345)
        ny = cy + math.sin(a) * (size * 0.345)
        dv.ellipse((nx - 24, ny - 24, nx + 24, ny + 24), outline=255, width=5)
        dc.ellipse((nx - 10, ny - 10, nx + 10, ny + 10), fill=255)

    # 24 Alchemy runes around the outer violet ring band
    r_mid = size * 0.400
    gh = size * 0.044
    for i in range(24):
        ang = (i / 24.0) * math.pi * 2.0
        ca, sa = math.cos(ang), math.sin(ang)
        gx, gy = cx + ca * r_mid, cy + sa * r_mid
        def to_px(u, v):
            return (gx + (-sa * u + ca * v) * gh, gy + (ca * u + sa * v) * gh)
        for u0, v0, u1, v1 in GLYPH_LIB[i % len(GLYPH_LIB)]:
            dv.line([to_px(u0, v0), to_px(u1, v1)], fill=255, width=6)

    # Bloom & composite Cyan + Violet onto RGBA
    c_core = np.asarray(cyan_mask, dtype=np.float32) / 255.0
    c_glow = np.asarray(cyan_mask.filter(ImageFilter.GaussianBlur(10)), dtype=np.float32) / 255.0
    v_core = np.asarray(viol_mask, dtype=np.float32) / 255.0
    v_glow = np.asarray(viol_mask.filter(ImageFilter.GaussianBlur(12)), dtype=np.float32) / 255.0

    r_ch = np.clip(0.18 * c_glow + 0.72 * c_core + 0.78 * v_glow + 0.92 * v_core, 0.0, 1.0)
    g_ch = np.clip(0.86 * c_glow + 1.00 * c_core + 0.35 * v_glow + 0.62 * v_core, 0.0, 1.0)
    b_ch = np.clip(1.00 * (c_glow + c_core) + 1.00 * (v_glow + v_core), 0.0, 1.0)
    alpha = np.clip(c_core + 0.85 * c_glow + v_core + 0.85 * v_glow, 0.0, 1.0)

    rgba = np.stack([r_ch, g_ch, b_ch, alpha], axis=-1)
    out = os.path.join(OUT_DIR, "Synthesis_MagicCircle.png")
    Image.fromarray((rgba * 255).astype(np.uint8), mode="RGBA").save(out)
    print("Saved:", out)


def generate_stained_glass(w: int = 512, h: int = 1024):
    """Luminous bottom-cyan to top-violet Gothic leaded diamond stained glass."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u = x / w
    v = 1.0 - (y / h)  # 0 bottom, 1 top

    # Smooth luminous cyan (bottom) -> royal arcane violet (upper) gradient
    rng = np.random.default_rng(19)
    n_img = Image.fromarray((rng.random((24, 48)) * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    noise = np.asarray(n_img, dtype=np.float32) / 255.0

    # Center glow brighter than edges
    edge_falloff = 1.0 - 0.32 * ((u - 0.5) * 2.0) ** 2
    t = np.clip(v * 1.15 - 0.10 + (noise - 0.5) * 0.14, 0.0, 1.0)

    # Bottom cyan (0.12, 0.92, 1.0) -> Mid electric indigo (0.48, 0.34, 1.0) -> Top violet-magenta (0.76, 0.36, 1.0)
    r_ch = (0.12 * (1.0 - t) + 0.78 * t) * (0.85 + 0.25 * noise) * edge_falloff
    g_ch = (0.94 * ((1.0 - t) ** 1.35) + 0.34 * t) * (0.85 + 0.25 * noise) * edge_falloff
    b_ch = (0.98 * (0.90 + 0.15 * noise)) * edge_falloff

    # Dark wrought-iron Gothic diamond lattice lead lines
    lead = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(lead)
    step = 64
    for off in range(-h, w + h, step):
        d.line([(off, 0), (off + h, h)], fill=255, width=5)
        d.line([(off, 0), (off - h, h)], fill=255, width=5)
    # Central vertical gothic mullion & horizontal transoms
    d.line([(w // 2, 0), (w // 2, h)], fill=255, width=10)
    for ty in (int(h * 0.28), int(h * 0.56), int(h * 0.80)):
        d.line([(0, ty), (w, ty)], fill=255, width=8)
    # Gothic trefoil rose circle near upper apex
    rcx, rcy, rr = w // 2, int(h * 0.18), int(w * 0.22)
    d.ellipse((rcx - rr, rcy - rr, rcx + rr, rcy + rr), outline=255, width=9)

    l_arr = np.asarray(lead, dtype=np.float32) / 255.0
    r_ch = np.clip(r_ch * (1.0 - 0.88 * l_arr) + 0.05 * l_arr, 0.0, 1.0)
    g_ch = np.clip(g_ch * (1.0 - 0.88 * l_arr) + 0.05 * l_arr, 0.0, 1.0)
    b_ch = np.clip(b_ch * (1.0 - 0.88 * l_arr) + 0.08 * l_arr, 0.0, 1.0)

    rgb = np.stack([r_ch, g_ch, b_ch], axis=-1)
    out = os.path.join(OUT_DIR, "Synthesis_StainedGlass.png")
    Image.fromarray((rgb * 255).astype(np.uint8), mode="RGB").save(out)
    print("Saved:", out)


def generate_rune_frieze(w: int = 2048, h: int = 256):
    """Seamless horizontal strip of glowing carved arcane violet alchemy runes on dark obsidian."""
    mask = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask)
    num_glyphs = 32
    cell_w = w / num_glyphs
    gh = h * 0.52
    cy = h * 0.5

    for i in range(num_glyphs):
        gx = (i + 0.5) * cell_w
        strokes = GLYPH_LIB[i % len(GLYPH_LIB)]
        for u0, v0, u1, v1 in strokes:
            draw.line([(gx + u0 * gh, cy - v0 * gh), (gx + u1 * gh, cy - v1 * gh)], fill=255, width=9)
        if i % 2 == 0:
            dx = (i + 1.0) * cell_w
            draw.ellipse((dx - 6, cy - 6, dx + 6, cy + 6), fill=210)

    core = np.asarray(mask, dtype=np.float32) / 255.0
    glow = np.asarray(mask.filter(ImageFilter.GaussianBlur(10)), dtype=np.float32) / 255.0

    # Deep obsidian stone backing with glowing neon-violet etched runes
    r_ch = np.clip(0.05 + 0.72 * glow + 0.94 * core, 0.0, 1.0)
    g_ch = np.clip(0.05 + 0.28 * glow + 0.72 * core, 0.0, 1.0)
    b_ch = np.clip(0.08 + 0.98 * glow + 1.00 * core, 0.0, 1.0)
    alpha = np.clip(core + 0.90 * glow, 0.0, 1.0)

    rgba = np.stack([r_ch, g_ch, b_ch, alpha], axis=-1)
    out = os.path.join(OUT_DIR, "Synthesis_RuneFrieze.png")
    Image.fromarray((rgba * 255).astype(np.uint8), mode="RGBA").save(out)
    print("Saved:", out)


if __name__ == "__main__":
    generate_magic_circle(1024)
    generate_stained_glass(512, 1024)
    generate_rune_frieze(2048, 256)
