"""Generates Liora's face decal (assets/faces/hero_liora_face.png).

Liora, the Lantern Pilgrim (the Battle Pass Lv.30 Healer). Uses the feminine eye() from
make_jenna_face.py by way of make_eolka_face.py (tall rounded eyes, winged lash line, large iris).
A transparent 512x512 PNG in the Roblox face-decal layout: a warm, gentle traveller with big
open eyes whose outer corners sit a little low (kind, not sly), honey-amber irises that glow
from below like lantern light with a small star-shaped twinkle, two soft lash flicks curling
out at each outer corner, soft chestnut brows to match her hair (assets/hair/liora_hair_texture.png), rosy
cheeks with faint blush strokes, a light dusting of sun freckles over the nose and a small,
soft smile.
Drawn at 4x and downsampled with high-quality antialiasing.

    python assets/faces/make_liora_face.py
"""

from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 512
S = 4  # supersampling factor
W = SIZE * S

OUT = Path(__file__).with_name("hero_liora_face.png")
PREVIEW = Path(__file__).with_name("hero_liora_face_preview.png")

IRIS_TOP = (84, 40, 18)            # Deep chestnut under the lid
IRIS_MID = (198, 122, 46)          # Honey amber
IRIS_BOTTOM = (255, 210, 128)      # Lantern glow
IRIS_RIM = (70, 32, 16, 255)       # Outer limbal ring
PUPIL = (36, 18, 12, 255)          # Deep warm brown
SCLERA = (253, 251, 247, 255)      # Warm white
LID = (50, 27, 20, 242)            # Warm dark-brown liner
LID_CREASE = (128, 78, 60, 105)    # Soft eyelid fold
NOSE = (168, 102, 80, 130)         # Soft warm nose shadow
MOUTH_LIP = (92, 40, 34, 255)      # Soft rosy-brown smile line
BROW = (104, 60, 38, 255)          # Chestnut, a shade darker than her hair
BLUSH = (238, 128, 116, 46)        # Rosy cheeks
BLUSH_LINE = (222, 104, 96, 90)    # Faint anime blush strokes
FRECKLE = (176, 108, 82, 120)      # Light sun freckles
TWINKLE = (255, 246, 214, 245)     # Lantern-light sparkle in the iris


def sc(points):
    return [(x * S, y * S) for x, y in points]


def bezier(p0, p1, p2, steps=28):
    out = []
    for i in range(steps + 1):
        t = i / steps
        a, b, c = (1 - t) ** 2, 2 * (1 - t) * t, t * t
        out.append((a * p0[0] + b * p1[0] + c * p2[0], a * p0[1] + b * p1[1] + c * p2[1]))
    return out


def mirror(points):
    return [(SIZE - x, y) for x, y in points]


# Eye shape, in 512 space for the viewer's left eye (mirrored for the other). Open and rounded,
# with the outer corner only a little higher than the inner one, so the eye reads gentle.
EYE_OUTER = (100, 256)
EYE_INNER = (222, 270)
EYE_TOP_PEAK = (152, 194)      # a high, open lid: warm and attentive
EYE_BOTTOM_PEAK = (166, 320)
IRIS_CENTRE = (163, 266)
IRIS_RADII = (32, 39)
LASH_THICK = (3.0, 10.5)       # upper lash thickness at the inner corner and at the outer corner
BROW_POINTS = ((98, 202), (150, 182), (214, 203))


def eye(img, flip):
    """Draws one eye; coordinates are for the viewer's left eye, mirrored when flip."""
    m = mirror if flip else (lambda p: p)
    outer, inner = EYE_OUTER, EYE_INNER
    top = bezier(outer, EYE_TOP_PEAK, inner, 40)
    bottom = bezier(inner, EYE_BOTTOM_PEAK, outer, 40)

    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).polygon(sc(m(top + bottom)), fill=255)
    img.paste(Image.new("RGBA", (W, W), SCLERA), (0, 0), mask)

    cx, cy = IRIS_CENTRE
    if flip:
        cx = SIZE - cx
    rx, ry = IRIS_RADII
    iris = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(iris)
    for row in range(-ry * S, ry * S + 1):
        t = (row / S + ry) / (2 * ry)
        if t < 0.5:
            u = t / 0.5
            col = tuple(round(IRIS_TOP[i] + (IRIS_MID[i] - IRIS_TOP[i]) * u) for i in range(3)) + (255,)
        else:
            u = (t - 0.5) / 0.5
            col = tuple(round(IRIS_MID[i] + (IRIS_BOTTOM[i] - IRIS_MID[i]) * u) for i in range(3)) + (255,)
        half = rx * (1 - (row / S / ry) ** 2) ** 0.5
        d.line([((cx - half) * S, cy * S + row), ((cx + half) * S, cy * S + row)], fill=col, width=1)
    d.ellipse([((cx - rx) * S, (cy - ry) * S), ((cx + rx) * S, (cy + ry) * S)], outline=IRIS_RIM, width=int(2.6 * S))
    # Pupil, then a bright crescent in the lower iris so the eye glows from below like lamplight
    prx, pry = rx * 0.34, ry * 0.40
    d.ellipse([((cx - prx) * S, (cy - pry) * S), ((cx + prx) * S, (cy + pry) * S)], fill=PUPIL)
    d.arc([((cx - rx * 0.70) * S, (cy - ry * 0.12) * S), ((cx + rx * 0.70) * S, (cy + ry * 0.80) * S)],
          start=20, end=160, fill=tuple(IRIS_BOTTOM) + (240,), width=int(3.6 * S))
    # Shadow the lid casts on the top of the iris and the white
    shade = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shade)
    lid_shadow = [(x, y + 12) for x, y in top]
    sd.polygon(sc(m(top + list(reversed(lid_shadow)))), fill=(70, 34, 40, 44))
    iris = Image.alpha_composite(iris, Image.composite(shade, Image.new("RGBA", (W, W), (0, 0, 0, 0)), mask))
    d = ImageDraw.Draw(iris)
    # Catchlights: a large one toward the light (upper, viewer's left), a small one opposite,
    # and a four-point lantern twinkle low in the iris
    hx, hy = cx - rx * 0.34, cy - ry * 0.38
    d.ellipse([((hx - rx * 0.32) * S, (hy - ry * 0.28) * S), ((hx + rx * 0.32) * S, (hy + ry * 0.28) * S)], fill=(255, 255, 255, 252))
    sx, sy = cx + rx * 0.42, cy + ry * 0.30
    d.ellipse([((sx - rx * 0.12) * S, (sy - rx * 0.12) * S), ((sx + rx * 0.12) * S, (sy + rx * 0.12) * S)], fill=(255, 255, 255, 220))
    tx, ty, tr, tw = cx - rx * 0.30, cy + ry * 0.42, 6.5, 1.5
    d.polygon(sc([(tx, ty - tr), (tx + tw, ty - tw), (tx + tr, ty), (tx + tw, ty + tw),
                  (tx, ty + tr), (tx - tw, ty + tw), (tx - tr, ty), (tx - tw, ty - tw)]), fill=TWINKLE)
    img.paste(iris, (0, 0), Image.composite(mask, Image.new("L", (W, W), 0), iris.split()[3]))
    img.alpha_composite(Image.composite(shade, Image.new("RGBA", (W, W), (0, 0, 0, 0)), mask))

    d_main = ImageDraw.Draw(img)
    # Upper lash line: a filled band that thickens toward the outer corner, then a soft wing
    n = len(top)
    upper = []
    for i, (x, y) in enumerate(top):
        t = 1 - i / (n - 1)  # 1 at the outer corner
        upper.append((x - 1.5 * t, y - (LASH_THICK[0] + (LASH_THICK[1] - LASH_THICK[0]) * t ** 1.4)))
    d_main.polygon(sc(m(top + list(reversed(upper)))), fill=LID)
    ox, oy = outer
    wing = bezier((ox + 12, oy - LASH_THICK[1] - 1), (ox - 3, oy - LASH_THICK[1] - 2), (ox - 13, oy - LASH_THICK[1] - 6), 10)
    d_main.polygon(sc(m(wing + bezier((ox - 13, oy - LASH_THICK[1] - 6), (ox - 5, oy - 2), (ox + 6, oy + 1), 10))), fill=LID)
    # Two fine lash flicks above the outer third of the lid, sweeping up and outward
    for i, (lx, ly) in ((3, (-11, -6)), (8, (-9, -9))):
        bx, by = upper[i]
        base_a, base_b = (bx - 3.0, by + 2.0), (bx + 3.0, by + 1.5)
        tip = (bx + lx, by + ly)
        curve = bezier(base_b, (bx + lx * 0.2, by + ly * 0.9), tip, 8) + bezier(tip, (bx + lx * 0.4, by + ly * 0.3), base_a, 8)
        d_main.polygon(sc(m(curve)), fill=LID)
    # Lower lid: only the outer third, so the eye stays soft
    d_main.line(sc(m(bottom[25:38])), fill=LID, width=int(1.8 * S), joint="curve")
    # Eyelid crease, following the lid
    crease = bezier((outer[0] + 14, outer[1] - LASH_THICK[1] - 13), (EYE_TOP_PEAK[0], EYE_TOP_PEAK[1] - 8), (inner[0] - 18, inner[1] - 17))
    d_main.line(sc(m(crease)), fill=LID_CREASE, width=int(1.8 * S), joint="curve")


def brow(img, flip):
    """A slim, softly arched brow that tapers at both ends."""
    m = mirror if flip else (lambda p: p)
    pts = bezier(*BROW_POINTS, 30)
    d = ImageDraw.Draw(img)
    for i in range(len(pts) - 1):
        t = i / (len(pts) - 1)  # 0 at the outer tail, 1 at the inner head
        w = (1.5 + 3.6 * (1 - abs(t - 0.7) / 0.7) ** 0.8) * S
        d.line(sc(m([pts[i], pts[i + 1]])), fill=BROW, width=max(1, int(w)))


def blush(img):
    """Rosy cheeks with three faint diagonal strokes on each."""
    d = ImageDraw.Draw(img)
    for flip in (False, True):
        m = mirror if flip else (lambda p: p)
        (x0, y0), (x1, y1) = m([(110, 304)])[0], m([(180, 330)])[0]
        d.ellipse(sc([(min(x0, x1), y0), (max(x0, x1), y1)]), fill=BLUSH)
        for k in range(3):
            x = 130 + k * 11
            d.line(sc(m([(x + 4, 309), (x - 2, 323)])), fill=BLUSH_LINE, width=int(1.6 * S))


def freckles(img):
    """A light dusting of sun freckles over the bridge of the nose, from the road."""
    d = ImageDraw.Draw(img)
    dots = [(238, 306, 1.4), (246, 311, 1.6), (233, 314, 1.3), (243, 318, 1.2),
            (274, 306, 1.4), (266, 311, 1.6), (279, 314, 1.3), (269, 318, 1.2)]
    for x, y, r in dots:
        d.ellipse(sc([(x - r, y - r), (x + r, y + r)]), fill=FRECKLE)


def mouth_and_nose(img):
    """A small nose shadow and a soft, warm closed smile."""
    d = ImageDraw.Draw(img)
    d.ellipse(sc([(253, 318), (259, 324)]), fill=NOSE)
    smile = bezier((232, 366), (256, 380), (282, 364))
    d.line(sc(smile), fill=MOUTH_LIP, width=int(2.6 * S), joint="curve")
    # Gently lifted corners
    d.line(sc(bezier((232, 366), (229, 364), (227, 360), 6)), fill=MOUTH_LIP, width=int(2.0 * S), joint="curve")
    d.line(sc(bezier((282, 364), (285, 362), (287, 358), 6)), fill=MOUTH_LIP, width=int(2.0 * S), joint="curve")
    # Faint lower lip
    d.line(sc(bezier((248, 390), (256, 393), (264, 390))), fill=(168, 92, 80, 110), width=int(2.0 * S), joint="curve")


def main():
    hi = Image.new("RGBA", (W, W), (0, 0, 0, 0))

    blush(hi)
    freckles(hi)
    eye(hi, flip=False)
    eye(hi, flip=True)
    brow(hi, flip=False)
    brow(hi, flip=True)
    mouth_and_nose(hi)

    # Downsample supersampled drawing
    final = hi.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    final.save(OUT)
    print(f"Saved: {OUT}")

    # Generate a preview against warm peach skin background
    bg = Image.new("RGBA", (SIZE, SIZE), (247, 223, 198, 255))
    preview = Image.alpha_composite(bg, final)
    preview.save(PREVIEW)
    print(f"Saved: {PREVIEW}")


if __name__ == "__main__":
    main()
