"""Shared building blocks for the hero face decals (docs/hero-art-pipeline.md §4.3).

The older generators (make_<hero>_face.py) each carry their own copy of these helpers. The roster
expansion heroes (docs/hero-roster-expansion-concept.md) are described as data instead, in
make_roster_faces.py, and drawn with this module:

- feminine_eye(): the constant-driven feminine eye from make_jenna_face.py / make_liora_face.py
  (tall, rounded, a filled lash band thickening to a winged outer corner, a large gradient iris
  that glows from below, a big catchlight, optional lash flicks and a star twinkle).
- masculine_eye(): the narrower male eye from make_han_face.py (a flat heavy lid that can clip
  the top of the iris, a thick ink lash line with a flick, a thin lower lid).
- brows, mouths and extras (freckles, blush, stubble, a scar, a small cheek mark).

All coordinates are in 512 space for the viewer's left side and mirrored for the right. Faces
are drawn at 4x and downsampled with LANCZOS.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

SIZE = 512
S = 4
W = SIZE * S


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


def ident(points):
    return points


def _lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def _iris_gradient(d, cx, cy, rx, ry, top, mid, bottom):
    for row in range(-ry * S, ry * S + 1):
        t = (row / S + ry) / (2 * ry)
        col = _lerp(top, mid, t / 0.5) if t < 0.5 else _lerp(mid, bottom, (t - 0.5) / 0.5)
        half = rx * max(0.0, 1 - (row / S / ry) ** 2) ** 0.5
        d.line([((cx - half) * S, cy * S + row), ((cx + half) * S, cy * S + row)], fill=col + (255,), width=1)


def _twinkle(d, x, y, r, w, colour):
    d.polygon(sc([(x, y - r), (x + w, y - w), (x + r, y), (x + w, y + w),
                  (x, y + r), (x - w, y + w), (x - r, y), (x - w, y - w)]), fill=colour)


# --------------------------------------------------------------------------------------------
# Eyes
# --------------------------------------------------------------------------------------------

FEMININE = dict(
    outer=(100, 256), inner=(222, 270), top_peak=(152, 194), bottom_peak=(166, 320),
    iris_centre=(163, 266), iris_radii=(32, 39), lash=(3.0, 10.5),
    sclera=(253, 251, 247, 255), liner=(50, 27, 20, 242), crease=(128, 78, 60, 105),
    lid_shadow=(70, 34, 40, 44), flicks=2, twinkle=None, lower_lid=(25, 38),
)


def feminine_eye(img, flip, iris, **over):
    """iris = (top, mid, bottom, rim, pupil) RGB tuples (rim/pupil may carry alpha)."""
    p = dict(FEMININE)
    p.update(over)
    m = mirror if flip else ident
    outer, inner = p["outer"], p["inner"]
    top = bezier(outer, p["top_peak"], inner, 40)
    bottom = bezier(inner, p["bottom_peak"], outer, 40)

    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).polygon(sc(m(top + bottom)), fill=255)
    img.paste(Image.new("RGBA", (W, W), p["sclera"]), (0, 0), mask)

    cx, cy = p["iris_centre"]
    if flip:
        cx = SIZE - cx
    rx, ry = p["iris_radii"]
    itop, imid, ibot, rim, pupil = iris
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    _iris_gradient(d, cx, cy, rx, ry, itop, imid, ibot)
    d.ellipse([((cx - rx) * S, (cy - ry) * S), ((cx + rx) * S, (cy + ry) * S)], outline=tuple(rim[:3]) + (255,), width=int(2.6 * S))
    prx, pry = rx * 0.34, ry * 0.40
    d.ellipse([((cx - prx) * S, (cy - pry) * S), ((cx + prx) * S, (cy + pry) * S)], fill=tuple(pupil[:3]) + (255,))
    d.arc([((cx - rx * 0.70) * S, (cy - ry * 0.12) * S), ((cx + rx * 0.70) * S, (cy + ry * 0.80) * S)],
          start=20, end=160, fill=tuple(ibot) + (240,), width=int(3.6 * S))
    shade = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    lid_shadow = [(x, y + 12) for x, y in top]
    ImageDraw.Draw(shade).polygon(sc(m(top + list(reversed(lid_shadow)))), fill=p["lid_shadow"])
    clear = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    layer = Image.alpha_composite(layer, Image.composite(shade, clear, mask))
    d = ImageDraw.Draw(layer)
    side = 1 if flip else -1  # catchlight toward the viewer's upper left on both eyes
    hx, hy = cx - rx * 0.34, cy - ry * 0.38
    d.ellipse([((hx - rx * 0.32) * S, (hy - ry * 0.28) * S), ((hx + rx * 0.32) * S, (hy + ry * 0.28) * S)], fill=(255, 255, 255, 252))
    sx, sy = cx + rx * 0.42, cy + ry * 0.30
    d.ellipse([((sx - rx * 0.12) * S, (sy - rx * 0.12) * S), ((sx + rx * 0.12) * S, (sy + rx * 0.12) * S)], fill=(255, 255, 255, 220))
    if p["twinkle"]:
        _twinkle(d, cx - rx * 0.30, cy + ry * 0.42, 6.5, 1.5, p["twinkle"])
    del side
    img.paste(layer, (0, 0), Image.composite(mask, Image.new("L", (W, W), 0), layer.split()[3]))
    img.alpha_composite(Image.composite(shade, clear, mask))

    dm = ImageDraw.Draw(img)
    lash0, lash1 = p["lash"]
    n = len(top)
    upper = []
    for i, (x, y) in enumerate(top):
        t = 1 - i / (n - 1)
        upper.append((x - 1.5 * t, y - (lash0 + (lash1 - lash0) * t ** 1.4)))
    dm.polygon(sc(m(top + list(reversed(upper)))), fill=p["liner"])
    ox, oy = outer
    wing = bezier((ox + 12, oy - lash1 - 1), (ox - 3, oy - lash1 - 2), (ox - 13, oy - lash1 - 6), 10)
    dm.polygon(sc(m(wing + bezier((ox - 13, oy - lash1 - 6), (ox - 5, oy - 2), (ox + 6, oy + 1), 10))), fill=p["liner"])
    flicks = ((3, (-11, -6)), (8, (-9, -9)), (13, (-6, -9)))[: p["flicks"]]
    for i, (lx, ly) in flicks:
        bx, by = upper[i]
        base_a, base_b = (bx - 3.0, by + 2.0), (bx + 3.0, by + 1.5)
        tip = (bx + lx, by + ly)
        curve = bezier(base_b, (bx + lx * 0.2, by + ly * 0.9), tip, 8) + bezier(tip, (bx + lx * 0.4, by + ly * 0.3), base_a, 8)
        dm.polygon(sc(m(curve)), fill=p["liner"])
    a, b = p["lower_lid"]
    dm.line(sc(m(bottom[a:b])), fill=p["liner"], width=int(1.8 * S), joint="curve")
    crease = bezier((outer[0] + 14, outer[1] - lash1 - 13), (p["top_peak"][0], p["top_peak"][1] - 8), (inner[0] - 18, inner[1] - 17))
    dm.line(sc(m(crease)), fill=p["crease"], width=int(1.8 * S), joint="curve")


MASCULINE = dict(
    outer=(98, 250), inner=(214, 270), top_peak=(150, 236), bottom_peak=(162, 300),
    iris_centre=(162, 264), iris_radii=(27, 31), lash=(15, 6), ink=(22, 16, 16, 255),
    sclera=(252, 250, 247, 255), lower=(70, 40, 34, 200), crease=(70, 40, 34, 150),
    crease_pts=((112, 230), (156, 214), (200, 238)), flick=((86, 246), (92, 262)),
)


def masculine_eye(img, flip, iris, **over):
    """iris = (top, bottom, rim, pupil). A higher top_peak (smaller y) opens the eye."""
    p = dict(MASCULINE)
    p.update(over)
    m = mirror if flip else ident
    outer, inner = p["outer"], p["inner"]
    top = bezier(outer, p["top_peak"], inner)
    bottom = bezier(inner, p["bottom_peak"], outer)
    mask = Image.new("L", (W, W), 0)
    ImageDraw.Draw(mask).polygon(sc(m(top + bottom)), fill=255)
    img.paste(Image.new("RGBA", (W, W), p["sclera"]), (0, 0), mask)

    itop, ibot, rim, pupil = iris
    cx, cy = p["iris_centre"]
    if flip:
        cx = SIZE - cx
    rx, ry = p["iris_radii"]
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    _iris_gradient(d, cx, cy, rx, ry, itop, _lerp(itop, ibot, 0.5), ibot)
    d.ellipse([(cx - rx) * S, (cy - ry) * S, (cx + rx) * S, (cy + ry) * S], outline=tuple(rim[:3]) + (255,), width=3 * S)
    pr = rx * 0.44
    d.ellipse([(cx - pr) * S, (cy - pr * 1.15) * S, (cx + pr) * S, (cy + pr * 1.15) * S], fill=tuple(pupil[:3]) + (255,))
    hx = cx - rx * 0.33
    d.ellipse([(hx - 7) * S, (cy - 19) * S, (hx + 7) * S, (cy - 5) * S], fill=(255, 255, 255, 255))
    lx = cx + rx * 0.37
    d.ellipse([(lx - 3) * S, (cy + 10) * S, (lx + 3) * S, (cy + 16) * S], fill=(255, 255, 255, 220))
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), mask))
    img.alpha_composite(layer)

    l0, l1 = p["lash"]
    thick = []
    for i, (x, y) in enumerate(top):
        t = i / (len(top) - 1)
        thick.append((x, y - (l0 - (l0 - l1) * t)))
    lash = top + list(reversed(thick)) + list(p["flick"])
    ImageDraw.Draw(img).polygon(sc(m(lash)), fill=p["ink"])
    lower = bezier(outer, (130, p["bottom_peak"][1] - 12), (176, p["bottom_peak"][1] - 10), 12)
    ImageDraw.Draw(img).line(sc(m(lower)), fill=p["lower"], width=3 * S, joint="curve")
    c0, c1, c2 = p["crease_pts"]
    ImageDraw.Draw(img).line(sc(m(bezier(c0, c1, c2, 12))), fill=p["crease"], width=3 * S, joint="curve")


# --------------------------------------------------------------------------------------------
# Brows
# --------------------------------------------------------------------------------------------

def arched_brow(img, flip, colour, points=((98, 202), (150, 182), (214, 203)), weight=3.6):
    """A slim, softly arched feminine brow that tapers at both ends."""
    m = mirror if flip else ident
    pts = bezier(*points, 30)
    d = ImageDraw.Draw(img)
    for i in range(len(pts) - 1):
        t = i / (len(pts) - 1)
        w = (1.5 + weight * (1 - abs(t - 0.7) / 0.7) ** 0.8) * S
        d.line(sc(m([pts[i], pts[i + 1]])), fill=colour, width=max(1, int(w)))


MALE_BROWS = {
    # Inner end lower than the outer: determined (Han).
    "determined": [(90, 200), (150, 198), (236, 228), (232, 244), (150, 214), (98, 212)],
    # Low and nearly level: stern, steady.
    "steady": [(88, 208), (160, 204), (232, 214), (230, 228), (160, 220), (92, 222)],
    # Inner end raised a little: warm, open, earnest.
    "earnest": [(92, 214), (156, 198), (230, 202), (228, 214), (156, 212), (96, 226)],
    # Thick, steeply angled: fierce.
    "fierce": [(84, 192), (148, 194), (240, 236), (234, 254), (148, 214), (90, 210)],
    # Pinched and uneven: sly (drawn per side with "sly_raised" on the other).
    "sly": [(90, 206), (150, 200), (234, 224), (230, 238), (150, 214), (96, 218)],
    "sly_raised": [(92, 196), (152, 186), (232, 206), (230, 220), (152, 200), (98, 210)],
}


def male_brow(img, flip, colour, shape="determined"):
    m = mirror if flip else ident
    ImageDraw.Draw(img).polygon(sc(m(MALE_BROWS[shape])), fill=colour)


# --------------------------------------------------------------------------------------------
# Nose and mouths
# --------------------------------------------------------------------------------------------

def soft_nose(img, colour):
    ImageDraw.Draw(img).ellipse(sc([(253, 318), (259, 324)]), fill=colour)


def male_nose(img, colour):
    ImageDraw.Draw(img).line(sc([(266, 298), (270, 330), (258, 338)]), fill=colour, width=4 * S, joint="curve")


def mouth(img, kind, lip, shadow=None):
    d = ImageDraw.Draw(img)
    shadow = shadow or tuple(lip[:3]) + (100,)
    if kind == "soft_smile":
        d.line(sc(bezier((232, 366), (256, 380), (282, 364))), fill=lip, width=int(2.6 * S), joint="curve")
        d.line(sc(bezier((232, 366), (229, 364), (227, 360), 6)), fill=lip, width=int(2.0 * S), joint="curve")
        d.line(sc(bezier((282, 364), (285, 362), (287, 358), 6)), fill=lip, width=int(2.0 * S), joint="curve")
        d.line(sc(bezier((248, 390), (256, 393), (264, 390))), fill=shadow, width=int(2.0 * S), joint="curve")
    elif kind == "serene":
        d.line(sc(bezier((240, 370), (256, 378), (272, 370))), fill=lip, width=int(2.4 * S), joint="curve")
        d.line(sc(bezier((250, 388), (256, 390), (262, 388))), fill=shadow, width=int(1.8 * S), joint="curve")
    elif kind == "confident":
        # A closed smile lifted more on the viewer's right.
        d.line(sc(bezier((234, 370), (258, 380), (284, 362))), fill=lip, width=int(2.8 * S), joint="curve")
        d.line(sc(bezier((284, 362), (288, 359), (290, 354), 6)), fill=lip, width=int(2.0 * S), joint="curve")
        d.line(sc(bezier((250, 392), (258, 394), (266, 391))), fill=shadow, width=int(2.0 * S), joint="curve")
    elif kind == "flat":
        d.line(sc(bezier((232, 386), (256, 382), (282, 386), 12)), fill=lip, width=5 * S, joint="curve")
        d.line(sc([(246, 398), (268, 398)]), fill=shadow, width=3 * S)
    elif kind == "firm_smile":
        d.line(sc(bezier((230, 382), (256, 392), (284, 380), 14)), fill=lip, width=5 * S, joint="curve")
        d.line(sc([(248, 402), (266, 402)]), fill=shadow, width=3 * S)
    elif kind == "smirk":
        d.line(sc(bezier((236, 388), (258, 390), (286, 374), 14)), fill=lip, width=5 * S, joint="curve")
        d.line(sc(bezier((286, 374), (290, 371), (292, 366), 6)), fill=lip, width=3 * S, joint="curve")
        d.line(sc([(250, 402), (268, 401)]), fill=shadow, width=3 * S)
    elif kind in ("grin", "open_smile"):
        # An open mouth: a D shape, teeth along the top, a tongue for the open smile.
        top = bezier((226, 376), (256, 382), (288, 374), 16)
        bot = bezier((288, 374), (258, 420 if kind == "open_smile" else 404), (226, 376), 16)
        d.polygon(sc(top + bot), fill=(96, 34, 34, 255))
        if kind == "grin":
            teeth = bezier((230, 378), (256, 384), (284, 376), 16)
            teeth_low = [(x, y + 9) for x, y in reversed(teeth)]
            d.polygon(sc(teeth + teeth_low), fill=(250, 246, 240, 255))
            for x in (243, 256, 269):
                d.line(sc([(x, 381), (x, 390)]), fill=(196, 180, 172, 255), width=int(1.2 * S))
        else:
            # The tongue, clipped to the open mouth.
            mask = Image.new("L", (W, W), 0)
            ImageDraw.Draw(mask).polygon(sc(top + bot), fill=255)
            tongue = Image.new("RGBA", (W, W), (0, 0, 0, 0))
            ImageDraw.Draw(tongue).ellipse(sc([(238, 384), (276, 410)]), fill=(214, 106, 104, 255))
            img.paste(tongue, (0, 0), ImageChops.multiply(mask, tongue.getchannel("A")))
            d = ImageDraw.Draw(img)
        d.line(sc(top + bot), fill=lip, width=int(2.6 * S), joint="curve")


# --------------------------------------------------------------------------------------------
# Extras
# --------------------------------------------------------------------------------------------

def blush(img, colour=(238, 128, 116, 46), lines=(222, 104, 96, 90), strokes=3):
    d = ImageDraw.Draw(img)
    for flip in (False, True):
        m = mirror if flip else ident
        (x0, y0), (x1, y1) = m([(110, 304)])[0], m([(180, 330)])[0]
        d.ellipse(sc([(min(x0, x1), y0), (max(x0, x1), y1)]), fill=colour)
        for k in range(strokes):
            x = 130 + k * 11
            d.line(sc(m([(x + 4, 309), (x - 2, 323)])), fill=lines, width=int(1.6 * S))


def freckles(img, colour=(176, 108, 82, 120), spread=1.0):
    d = ImageDraw.Draw(img)
    base = [(238, 306, 1.4), (246, 311, 1.6), (233, 314, 1.3), (243, 318, 1.2), (226, 309, 1.1)]
    for x, y, r in base:
        for xx in (x, SIZE - x):
            cx = 256 + (xx - 256) * spread
            d.ellipse(sc([(cx - r, y - r), (cx + r, y + r)]), fill=colour)


def stubble(img, colour=(92, 64, 48, 70)):
    """A soft shadow of stubble over the jaw, chin and upper lip: many fine dots filling a band
    (not a ring), fading out toward the cheeks, so it reads as texture rather than an outline."""
    import math
    import random

    rng = random.Random(7)
    d = ImageDraw.Draw(img)
    r_, g_, b_, a_ = colour
    for _ in range(1600):
        if rng.random() < 0.8:
            ang = math.pi * rng.uniform(0.12, 0.88)
            rad = rng.uniform(0.62, 1.0)
            x = 256 + math.cos(ang) * 112 * rad
            y = 372 + math.sin(ang) * 92 * rad
            fade = 1 - abs(ang - math.pi / 2) / (math.pi * 0.38)
        else:
            x = rng.uniform(226, 286)
            y = rng.uniform(358, 370)
            fade = 0.8
        if y < 352:
            continue
        r = rng.uniform(0.5, 1.0)
        d.ellipse(sc([(x - r, y - r), (x + r, y + r)]), fill=(r_, g_, b_, max(0, int(a_ * fade))))


def scar(img, colour=(190, 118, 98, 200), points=((300, 186), (314, 214), (326, 252)), flip=False):
    """A healed cut (a pale line with stitch ticks across it)."""
    m = mirror if flip else ident
    d = ImageDraw.Draw(img)
    path = bezier(*points, 14)
    d.line(sc(m(path)), fill=colour, width=int(3.2 * S), joint="curve")
    for i in (3, 7, 11):
        x, y = path[i]
        d.line(sc(m([(x - 6, y + 1), (x + 6, y - 1)])), fill=colour, width=int(2.0 * S))


def cheek_mark(img, kind, colour, at=(352, 318), size=9.0, flip=False):
    """A small mark on the cheek: 'star' (four points), 'bolt' (a lightning zig) or 'dot'."""
    x, y = mirror([at])[0] if flip else at
    d = ImageDraw.Draw(img)
    if kind == "star":
        _twinkle(d, x, y, size, size * 0.24, colour)
    elif kind == "bolt":
        pts = [(x - size * 0.2, y - size), (x + size * 0.45, y - size * 0.1), (x + size * 0.05, y - size * 0.05),
               (x + size * 0.3, y + size), (x - size * 0.45, y + size * 0.05), (x - size * 0.05, y)]
        d.polygon(sc(pts), fill=colour)
    else:
        d.ellipse(sc([(x - size * 0.3, y - size * 0.3), (x + size * 0.3, y + size * 0.3)]), fill=colour)


def save(img, out: Path, skin):
    face = img.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    out.parent.mkdir(parents=True, exist_ok=True)
    face.save(out)
    preview = Image.new("RGBA", (SIZE, SIZE), tuple(skin) + (255,))
    preview.alpha_composite(face)
    preview_path = out.with_name(out.stem + "_preview.png")
    preview.save(preview_path)
    return face, preview


def blank():
    return Image.new("RGBA", (W, W), (0, 0, 0, 0))
