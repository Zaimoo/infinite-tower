"""
Generates crisp, Option-A-matched 1024x1024 textures for the Gothic Astral Summoning Portal:
  1. SummoningPortal_VortexSwirl.png  — Deep abyssal-indigo spiral vortex with electric cyan nebula & starlight
  2. SummoningPortal_RuneRing.png     — Transparent RGBA glowing cyan concentric arcane rune halo
"""
import math
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = r"c:\WORK\infinite-tower\assets\models\facilities\summoning_portal_gothic_v2"
os.makedirs(OUT_DIR, exist_ok=True)


def generate_vortex_swirl(size: int = 1024):
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    nx = (x - size * 0.5) / (size * 0.5)
    ny = (y - size * 0.5) / (size * 0.5)
    r = np.sqrt(nx * nx + ny * ny) + 1e-6
    theta = np.arctan2(ny, nx)

    # Logarithmic multi-arm cosmic spiral swirl
    swirl_angle = theta + 4.8 * np.log(r + 0.16)
    arm1 = 0.5 + 0.5 * np.sin(swirl_angle * 3.0)
    arm2 = 0.5 + 0.5 * np.sin((theta + 6.5 * np.log(r + 0.22)) * 5.0 + 1.2)
    arm3 = 0.5 + 0.5 * np.sin((theta - 3.2 * np.log(r + 0.25)) * 2.0 - 0.7)

    # Smooth multi-frequency nebula turbulence
    rng = np.random.default_rng(77)
    noise_low = Image.fromarray((rng.random((32, 32)) * 255).astype(np.uint8)).resize((size, size), Image.BICUBIC)
    noise_mid = Image.fromarray((rng.random((96, 96)) * 255).astype(np.uint8)).resize((size, size), Image.BICUBIC)
    n_low = np.asarray(noise_low, dtype=np.float32) / 255.0
    n_mid = np.asarray(noise_mid, dtype=np.float32) / 255.0
    turb = 0.65 * n_low + 0.35 * n_mid

    # Option A look: rich deep abyssal-indigo vortex eye, vivid cobalt-cyan nebula arms, bright rim aura
    abyss_core = np.clip(1.0 - np.exp(-((r / 0.36) ** 2.4)), 0.0, 1.0)
    outer_energy = np.clip((r - 0.32) / 0.72, 0.0, 1.0)
    rim_boost = np.clip((r - 0.68) / 0.38, 0.0, 1.0) ** 1.6

    spiral_energy = (0.52 * (arm1 ** 1.9) + 0.32 * (arm2 ** 2.2) + 0.16 * arm3) * (0.45 + 0.65 * turb)
    energy = np.clip(spiral_energy * (0.20 + 0.85 * abyss_core) + 0.28 * rim_boost, 0.0, 1.10)

    # Rich saturated ramp so ACES Filmic / Roblox Bloom never washes out the indigo center!
    r_ch = np.clip(0.008 + 0.02 * outer_energy + 0.14 * (energy ** 2.8) + 0.22 * (rim_boost ** 2.0), 0.0, 0.92)
    g_ch = np.clip(0.025 + 0.16 * outer_energy + 0.56 * (energy ** 1.50) + 0.34 * rim_boost, 0.0, 0.96)
    b_ch = np.clip(0.110 + 0.34 * abyss_core + 0.68 * (energy ** 1.05) + 0.25 * rim_boost, 0.0, 1.00)

    # Crisp luminous stardust flecks swirling inside the nebula
    star_rng = np.random.default_rng(2026)
    stars = np.zeros((size, size), dtype=np.float32)
    for _ in range(380):
        sx = int(star_rng.integers(12, size - 12))
        sy = int(star_rng.integers(12, size - 12))
        rad = float(star_rng.uniform(1.0, 3.2))
        br = float(star_rng.uniform(0.45, 1.0))
        rr = int(math.ceil(rad * 2.5))
        yy, xx = np.mgrid[-rr:rr + 1, -rr:rr + 1]
        d2 = (xx * xx + yy * yy) / (rad * rad)
        patch = br * np.exp(-d2 * 1.4)
        stars[sy - rr:sy + rr + 1, sx - rr:sx + rr + 1] = np.maximum(
            stars[sy - rr:sy + rr + 1, sx - rr:sx + rr + 1], patch
        )

    r_ch = np.clip(r_ch + stars * 0.85, 0.0, 1.0)
    g_ch = np.clip(g_ch + stars * 0.96, 0.0, 1.0)
    b_ch = np.clip(b_ch + stars * 1.00, 0.0, 1.0)

    rgb = np.stack([r_ch, g_ch, b_ch], axis=-1)
    img = Image.fromarray((rgb * 255).astype(np.uint8), mode="RGB")
    out_path = os.path.join(OUT_DIR, "SummoningPortal_VortexSwirl.png")
    img.save(out_path)
    print("Saved vortex texture:", out_path)
    return out_path


def generate_rune_ring(size: int = 1024):
    """Crisp double-concentric glowing cyan arcane rune halo on alpha transparency."""
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    cx, cy = size * 0.5, size * 0.5

    r_outer = size * 0.44
    r_inner = size * 0.345
    r_thin_out = size * 0.462
    r_thin_in  = size * 0.322

    # Crisp double concentric circles
    for rad, width, val in (
        (r_thin_out, 4, 180),
        (r_outer,    9, 255),
        (r_inner,    8, 255),
        (r_thin_in,  4, 175),
    ):
        draw.ellipse((cx - rad, cy - rad, cx + rad, cy + rad), outline=val, width=width)

    # 24 Geometric Arcane / Gothic Runes arranged cleanly around the ring band
    num_runes = 24
    r_mid = (r_outer + r_inner) * 0.5
    glyph_h = (r_outer - r_inner) * 0.58

    # Normalized local strokes (u along tangent, v along radial) for crisp Elder/Gothic runes
    glyph_lib = [
        [(-0.35, -0.5, 0.35, 0.5), (0.0, -0.5, 0.0, 0.5), (0.0, 0.0, 0.38, -0.35)],
        [(0.0, -0.5, 0.0, 0.5), (-0.35, -0.15, 0.0, 0.45), (0.35, -0.15, 0.0, 0.45)],
        [(-0.32, -0.5, -0.32, 0.5), (0.32, -0.5, 0.32, 0.5), (-0.32, -0.2, 0.32, 0.25)],
        [(-0.35, -0.45, 0.35, 0.45), (-0.35, 0.45, 0.35, -0.45), (0.0, -0.5, 0.0, 0.5)],
        [(0.0, -0.5, 0.0, 0.5), (0.0, 0.45, 0.36, 0.12), (0.36, 0.12, 0.0, -0.15), (0.0, -0.15, 0.36, -0.48)],
        [(-0.34, 0.0, 0.0, 0.48), (0.0, 0.48, 0.34, 0.0), (0.34, 0.0, 0.0, -0.48), (0.0, -0.48, -0.34, 0.0)],
        [(-0.32, -0.5, 0.0, 0.5), (0.0, 0.5, 0.32, -0.5), (-0.22, -0.05, 0.22, -0.05)],
        [(0.0, -0.5, 0.0, 0.5), (-0.35, 0.32, 0.35, 0.32), (-0.24, -0.25, 0.24, -0.25)],
    ]

    for i in range(num_runes):
        ang = (i / num_runes) * math.pi * 2.0
        cos_a, sin_a = math.cos(ang), math.sin(ang)
        # Radial unit vector (cos_a, sin_a), tangent (-sin_a, cos_a)
        gx = cx + cos_a * r_mid
        gy = cy + sin_a * r_mid

        def to_px(u, v):
            return (
                gx + (-sin_a * u + cos_a * v) * glyph_h,
                gy + (cos_a * u + sin_a * v) * glyph_h,
            )

        strokes = glyph_lib[i % len(glyph_lib)]
        for u0, v0, u1, v1 in strokes:
            draw.line([to_px(u0, v0), to_px(u1, v1)], fill=255, width=7)

        # Small radial divider dot between runes
        ang_mid = ((i + 0.5) / num_runes) * math.pi * 2.0
        dx = cx + math.cos(ang_mid) * r_mid
        dy = cy + math.sin(ang_mid) * r_mid
        draw.ellipse((dx - 4, dy - 4, dx + 4, dy + 4), fill=215)

    # 8 subtle outer star-ticks at cardinal/intercardinal points
    for i in range(8):
        ang = (i / 8.0) * math.pi * 2.0
        p0 = (cx + math.cos(ang) * r_thin_out, cy + math.sin(ang) * r_thin_out)
        p1 = (cx + math.cos(ang) * (size * 0.49), cy + math.sin(ang) * (size * 0.49))
        draw.line([p0, p1], fill=220, width=5)

    # Build crisp white-cyan core + soft electric-cyan outer bloom halo
    glow_soft = mask.filter(ImageFilter.GaussianBlur(radius=14))
    glow_mid  = mask.filter(ImageFilter.GaussianBlur(radius=5))

    m_core = np.asarray(mask, dtype=np.float32) / 255.0
    m_mid  = np.asarray(glow_mid, dtype=np.float32) / 255.0
    m_soft = np.asarray(glow_soft, dtype=np.float32) / 255.0

    alpha = np.clip(m_core + 0.85 * m_mid + 0.65 * m_soft, 0.0, 1.0)
    # Hot ice-white center on strokes, rich electric cyan halo around them
    r_ch = np.clip(0.10 * m_soft + 0.35 * m_mid + 0.82 * m_core, 0.0, 1.0)
    g_ch = np.clip(0.82 * m_soft + 0.94 * m_mid + 1.00 * m_core, 0.0, 1.0)
    b_ch = np.clip(1.00 * (m_soft + m_mid + m_core), 0.0, 1.0)

    rgba = np.stack([r_ch, g_ch, b_ch, alpha], axis=-1)
    img = Image.fromarray((rgba * 255).astype(np.uint8), mode="RGBA")
    out_path = os.path.join(OUT_DIR, "SummoningPortal_RuneRing.png")
    img.save(out_path)
    print("Saved rune ring texture:", out_path)
    return out_path


if __name__ == "__main__":
    generate_vortex_swirl(1024)
    generate_rune_ring(1024)
