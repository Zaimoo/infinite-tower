"""Generates the roster expansion heroes' face decals (docs/hero-roster-expansion-concept.md).

One spec per hero below, drawn with face_kit.py. Writes assets/faces/hero_<id>_face.png and
_preview.png for each, plus roster_faces_sheet.png (every preview side by side) for review.

    python -I assets/faces/make_roster_faces.py            # all eleven
    python -I assets/faces/make_roster_faces.py bram lyra  # some
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from PIL import Image, ImageDraw  # noqa: E402

import face_kit as fk  # noqa: E402

HERE = Path(__file__).resolve().parent


def rgba(c, a=255):
    return tuple(c[:3]) + (a,)


# Iris sets ------------------------------------------------------------------------------------
# Feminine: (top, mid, bottom glow, rim, pupil). Masculine: (top, bottom, rim, pupil).

def bram(img):
    # Bram, the Gatehouse Levy: a steady, stubbled watchman. Hazel-brown eyes under low level
    # brows, a firm half-smile, a nick of a scar through his left brow.
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((86, 58, 36)), "steady")
        fk.masculine_eye(img, flip, ((60, 36, 18), (150, 112, 58), (40, 22, 12), (20, 12, 8)),
                         top_peak=(150, 232), ink=rgba((34, 22, 18)))
    fk.scar(img, rgba((176, 112, 88), 190), points=((322, 196), (330, 214), (338, 236)))
    fk.stubble(img, rgba((96, 66, 44), 62))
    fk.male_nose(img, rgba((156, 98, 72), 150))
    fk.mouth(img, "firm_smile", rgba((70, 38, 30)), rgba((130, 80, 62), 90))


def kestrel(img):
    # Kestrel, the Causeway Scout: freckled and quick, bright hazel-green eyes, copper brows, a
    # confident one-sided smile.
    fk.freckles(img, rgba((178, 104, 70), 140), spread=1.35)
    fk.blush(img, rgba((236, 132, 110), 34), rgba((220, 104, 90), 70), strokes=2)
    iris = ((70, 50, 22), (128, 132, 52), (214, 196, 106), (52, 38, 18), (28, 20, 10))
    for flip in (False, True):
        fk.feminine_eye(img, flip, iris, liner=rgba((64, 34, 22), 245), flicks=1, top_peak=(152, 198))
        fk.arched_brow(img, flip, rgba((150, 78, 44)), points=((100, 204), (150, 186), (214, 200)))
    fk.soft_nose(img, rgba((174, 104, 80), 130))
    fk.mouth(img, "confident", rgba((128, 54, 44)), rgba((172, 96, 80), 110))


def corvin(img):
    # Corvin, the Alleyway Fixer: half-lidded cool grey-teal eyes, one brow cocked, a sly smirk.
    iris = ((40, 70, 78), (118, 168, 176), (30, 46, 52), (12, 16, 18))
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((92, 76, 62)), "sly_raised" if flip else "sly")
        fk.masculine_eye(img, flip, iris, top_peak=(150, 226), iris_centre=(164, 264), lash=(14, 6))
    fk.male_nose(img, rgba((150, 96, 74), 150))
    fk.mouth(img, "smirk", rgba((64, 36, 30)), rgba((124, 76, 60), 90))


def tamsin(img):
    # Tamsin, the Velmari Lamp-Sister: big, kind sea-green eyes that glow from below like a lamp,
    # pale sage-silver brows to match her hair, soft blush and a gentle smile.
    fk.blush(img, rgba((236, 140, 132), 44), rgba((220, 112, 108), 80))
    iris = ((24, 74, 62), (54, 162, 128), (150, 240, 206), (20, 56, 46), (12, 30, 26))
    for flip in (False, True):
        fk.feminine_eye(img, flip, iris, liner=rgba((58, 50, 52), 240), flicks=2,
                        twinkle=rgba((220, 255, 240), 245), top_peak=(152, 192))
        fk.arched_brow(img, flip, rgba((146, 160, 146)), weight=3.2)
    fk.soft_nose(img, rgba((176, 120, 104), 120))
    fk.mouth(img, "soft_smile", rgba((134, 66, 64)), rgba((180, 110, 100), 100))


def orin(img):
    # Orin, the Kairnfolk Storm-Cantor: calm, focused pale electric-blue eyes, storm-grey brows,
    # a copper bolt mark under his left eye (the Kairnfolk forked-bolt sigil), a level mouth.
    iris = ((32, 66, 128), (150, 214, 255), (24, 44, 86), (10, 16, 30))
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((112, 116, 122)), "determined")
        fk.masculine_eye(img, flip, iris, top_peak=(150, 236), ink=rgba((30, 30, 36)))
    fk.cheek_mark(img, "bolt", rgba((204, 126, 70), 235), at=(354, 316), size=11, flip=False)
    fk.male_nose(img, rgba((146, 92, 70), 150))
    fk.mouth(img, "flat", rgba((70, 42, 36)), rgba((126, 80, 64), 90))


def pell(img):
    # Pell, the Observatory Page: a young, earnest squire. Wide, bright lapis-blue eyes, dark navy
    # brows raised in earnest, a determined little smile.
    iris = ((28, 52, 130), (110, 168, 255), (20, 34, 90), (10, 14, 34))
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((40, 46, 78)), "earnest")
        fk.masculine_eye(img, flip, iris, top_peak=(150, 222), bottom_peak=(162, 304), iris_radii=(28, 33),
                         lash=(12, 5), ink=rgba((24, 26, 44)))
    fk.blush(img, rgba((236, 140, 120), 26), rgba((220, 110, 96), 0), strokes=0)
    fk.male_nose(img, rgba((160, 104, 82), 130))
    fk.mouth(img, "firm_smile", rgba((86, 44, 38)), rgba((150, 92, 76), 80))


def mira(img):
    # Mira, the Comet-Step Runner: sharp violet eyes under a cooler, lower lid, dark violet brows,
    # a quick confident smile, and a tiny comet-pink star under her right eye.
    iris = ((60, 24, 96), (156, 92, 220), (236, 170, 255), (40, 14, 66), (20, 8, 30))
    for flip in (False, True):
        fk.feminine_eye(img, flip, iris, liner=rgba((30, 18, 34), 248), top_peak=(150, 204),
                        lash=(3.5, 11.5), flicks=1, twinkle=rgba((255, 214, 246), 235))
        fk.arched_brow(img, flip, rgba((58, 38, 70)), points=((100, 206), (152, 190), (214, 206)), weight=3.8)
    fk.cheek_mark(img, "star", rgba((255, 138, 212), 230), at=(160, 322), size=7.5)
    fk.soft_nose(img, rgba((120, 70, 50), 140))
    fk.mouth(img, "confident", rgba((96, 40, 46)), rgba((140, 80, 70), 110))


def wren(img):
    # Wren, the Chart-Scribe Apprentice: wide, curious amber eyes, dark-gold brows lifted high,
    # an excited open smile and an ink smudge on his cheek.
    iris = ((96, 52, 12), (242, 182, 66), (60, 30, 8), (24, 12, 4))
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((150, 112, 50)), "earnest")
        fk.masculine_eye(img, flip, iris, top_peak=(150, 218), bottom_peak=(162, 306), iris_radii=(29, 34),
                         lash=(11, 5), ink=rgba((40, 28, 18)))
    fk.freckles(img, rgba((190, 128, 92), 110), spread=1.2)
    d = ImageDraw.Draw(img)
    d.ellipse(fk.sc([(330, 330), (352, 340)]), fill=rgba((50, 70, 140), 120))  # ink smudge
    fk.male_nose(img, rgba((168, 112, 86), 120))
    fk.mouth(img, "open_smile", rgba((90, 40, 34)))


def draxen(img):
    # Draxen, the Meteorite Breaker: fierce amber eyes, thick angled auburn brows, a scar from brow
    # to cheek, a toothy grin and a shadow of stubble.
    iris = ((110, 46, 6), (255, 170, 60), (70, 28, 4), (24, 10, 2))
    for flip in (False, True):
        fk.male_brow(img, flip, rgba((110, 44, 26)), "fierce")
        fk.masculine_eye(img, flip, iris, top_peak=(150, 238), ink=rgba((30, 14, 10)), lash=(17, 7))
    fk.scar(img, rgba((168, 100, 80), 210), points=((146, 192), (156, 236), (176, 300)))
    fk.stubble(img, rgba((96, 50, 30), 56))
    fk.male_nose(img, rgba((132, 82, 58), 160))
    fk.mouth(img, "grin", rgba((70, 30, 24)))


def lyra(img):
    # Lyra, the Dusk-String Huntress: cool, half-lidded violet eyes with a silver glow, moon-silver
    # brows, a calm small smile.
    iris = ((44, 34, 96), (130, 112, 226), (210, 220, 255), (30, 22, 66), (14, 10, 30))
    for flip in (False, True):
        fk.feminine_eye(img, flip, iris, liner=rgba((44, 38, 62), 245), top_peak=(150, 208), flicks=2,
                        twinkle=rgba((236, 242, 255), 240))
        fk.arched_brow(img, flip, rgba((150, 156, 178)), points=((100, 208), (152, 194), (214, 208)), weight=3.0)
    fk.soft_nose(img, rgba((170, 120, 110), 120))
    fk.mouth(img, "serene", rgba((120, 66, 76)), rgba((170, 110, 110), 100))


def celeste(img):
    # Celeste, the Vespers Cantor: serene sky-blue eyes, lids gently lowered, dark-gold brows for
    # champagne hair, a small gold star beauty mark and a serene smile.
    fk.blush(img, rgba((238, 150, 140), 34), rgba((222, 120, 110), 60), strokes=2)
    iris = ((40, 84, 140), (110, 180, 236), (210, 240, 255), (30, 60, 104), (14, 26, 44))
    for flip in (False, True):
        fk.feminine_eye(img, flip, iris, liner=rgba((70, 52, 40), 240), top_peak=(152, 204), flicks=3,
                        twinkle=rgba((255, 244, 200), 245))
        fk.arched_brow(img, flip, rgba((176, 140, 80)), weight=3.2)
    fk.cheek_mark(img, "star", rgba((228, 184, 92), 235), at=(346, 316), size=6.5)
    fk.soft_nose(img, rgba((182, 128, 110), 115))
    fk.mouth(img, "serene", rgba((150, 80, 76)), rgba((190, 120, 110), 100))


# id -> (draw function, preview skin)
FACES = {
    "bram": (bram, (226, 182, 142)),
    "kestrel": (kestrel, (246, 212, 182)),
    "corvin": (corvin, (232, 192, 156)),
    "tamsin": (tamsin, (250, 226, 206)),
    "orin": (orin, (214, 166, 128)),
    "pell": (pell, (244, 210, 176)),
    "mira": (mira, (186, 128, 92)),
    "wren": (wren, (248, 218, 188)),
    "draxen": (draxen, (198, 146, 108)),
    "lyra": (lyra, (238, 214, 200)),
    "celeste": (celeste, (250, 228, 210)),
}


def main(names):
    previews = []
    for name in names:
        draw, skin = FACES[name]
        img = fk.blank()
        draw(img)
        _, preview = fk.save(img, HERE / f"hero_{name}_face.png", skin)
        previews.append((name, preview))
        print("wrote", name)
    if len(previews) > 1:
        cell = 256
        cols = 4
        rows = (len(previews) + cols - 1) // cols
        sheet = Image.new("RGBA", (cols * cell, rows * (cell + 20)), (30, 30, 34, 255))
        d = ImageDraw.Draw(sheet)
        for i, (name, prev) in enumerate(previews):
            x, y = (i % cols) * cell, (i // cols) * (cell + 20)
            # Crop to the face band so the features read at review size.
            sheet.paste(prev.crop((64, 140, 448, 460)).resize((cell, cell * 320 // 384)), (x, y + 20))
            d.text((x + 6, y + 4), name, fill=(240, 240, 240, 255))
        sheet.save(HERE / "roster_faces_sheet.png")


if __name__ == "__main__":
    main(sys.argv[1:] or list(FACES))
