"""The concept boards for the Blood Ledger menu language.

Each function paints one 1440 x 900 board: the same seven components on a real
still of the camp, so contrast and legibility are judged against the game rather
than a neutral grey. Copy is the shipped copy from the matching screen, so the
boards are a skin proposal and not a rewrite.
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from . import kit
from . import materials as mat
from .kit import (
    BLOOD, BLOOD_DARK, BONE, EMBER, INK, INK_MUTED, INK_SOFT,
    button, chip, divider, draw_text, font, keycap, text_width,
)

ROOT = Path(__file__).resolve().parent.parent.parent
STILL = ROOT / "media" / "concept" / "backdrop_camp.png"

W, H = 1440, 900
TEAL_INK = (42, 92, 82, 255)
DEAD_INK = (98, 92, 82, 255)


# --- shared plate ----------------------------------------------------------

def backdrop(dim: float = 0.50, blur: float = 1.3, warm: float = 1.0) -> Image.Image:
    bg = Image.open(STILL).convert("RGB").resize((W, H), Image.LANCZOS)
    arr = np.asarray(bg, np.float32) / 255.0
    arr *= dim
    arr[..., 0] *= 0.94 * warm
    arr[..., 2] *= 1.07
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    nx = xx / (W - 1) * 2 - 1
    ny = yy / (H - 1) * 2 - 1
    vignette = np.clip(1.0 - 0.38 * (nx * nx + ny * ny), 0.30, 1.0)
    arr *= vignette[..., None]
    bg = Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8), "RGB")
    return bg.filter(ImageFilter.GaussianBlur(blur)).convert("RGBA")


def finish(canvas: Image.Image) -> Image.Image:
    """The photographic pass: film grain, a vignette, and a touch of halation."""
    arr = np.asarray(canvas.convert("RGB"), np.float32) / 255.0
    bloom = arr.copy()
    for _ in range(3):
        bloom = (bloom + np.roll(bloom, 1, 0) + np.roll(bloom, -1, 0)
                 + np.roll(bloom, 1, 1) + np.roll(bloom, -1, 1)) / 5.0
    arr = np.clip(arr + (bloom - arr) * 0.10, 0.0, 1.0)
    rng = np.random.default_rng(4242)
    arr += rng.normal(0.0, 0.006, arr.shape[:2])[..., None]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    vx = xx / (W - 1) * 2 - 1
    vy = yy / (H - 1) * 2 - 1
    arr *= np.clip(1.0 - 0.16 * (vx * vx + vy * vy), 0.55, 1.0)[..., None]
    return Image.fromarray((np.clip(arr, 0, 1) * 255).astype(np.uint8), "RGB")


def caption(canvas: Image.Image, index: str, title: str) -> None:
    """The board's own nameplate, small and out of the way."""
    draw_text(canvas, (30, H - 40), "GHOST OF THE WARBAND", font(12, "body"),
              (150, 132, 106, 200), 3.0)
    draw_text(canvas, (30, H - 24), "THE BLOOD LEDGER  /  MENU LANGUAGE", font(11, "body"),
              (104, 92, 76, 190), 2.4)
    right = f"{index}    {title}"
    draw_text(canvas, (W - 30, H - 30), right, font(12, "body"),
              (150, 132, 106, 200), 2.6, "right")
    draw = ImageDraw.Draw(canvas)
    draw.line((W - 30 - text_width(right, font(12, "body"), 2.6), H - 12,
               W - 30, H - 12), fill=(120, 100, 74, 200), width=1)


def blend(canvas: Image.Image, rect, painter) -> None:
    """Draw translucent furniture on its own layer so the alpha actually blends."""
    x0, y0, x1, y1 = [int(round(v)) for v in rect]
    layer = Image.new("RGBA", (max(1, x1 - x0), max(1, y1 - y0)), (0, 0, 0, 0))
    painter(ImageDraw.Draw(layer), layer.size)
    canvas.alpha_composite(layer, (x0, y0))


def section(canvas: Image.Image, x0: float, x1: float, y: float, label: str) -> None:
    """A rubricated section head: blood ink, small caps, hairline to the margin."""
    f = font(11, "body")
    draw_text(canvas, (x0, y), label, f, BLOOD, 3.0)
    w = text_width(label, f, 3.0)
    draw = ImageDraw.Draw(canvas)
    draw.line((x0 + w + 23, y + 7, x1, y + 7), fill=(120, 96, 64, 150), width=1)
    kit.thorn(canvas, x0 + w + 15, y + 7, 4.2, 0, BLOOD)


def health_bar(canvas: Image.Image, rect, frac: float, tint=(150, 44, 34, 255)) -> None:
    x0, y0, x1, y1 = rect
    draw = ImageDraw.Draw(canvas)
    draw.rectangle((x0 - 1, y0 - 1, x1 + 1, y1 + 1), fill=(24, 20, 15, 255))
    draw.rectangle((x0, y0, x1, y1), fill=(58, 46, 33, 255))
    fill_w = max(0.0, (x1 - x0) * np.clip(frac, 0, 1))
    if fill_w > 1:
        draw.rectangle((x0, y0, x0 + fill_w, y1), fill=tint)
        blend(canvas, (x0, y0, x0 + fill_w, y0 + 2),
              lambda d, s: d.rectangle((0, 0, s[0], s[1]), fill=(255, 206, 180, 70)))
        draw.rectangle((x0, y1 - 1, x0 + fill_w, y1), fill=(40, 8, 8, 255))


def toggle(canvas: Image.Image, rect, on: bool, label: str = "DEPLOYED") -> None:
    x0, y0, x1, y1 = [int(v) for v in rect]
    if not on:
        button(canvas, rect, "DEPLOY", "iron", "idle", seed=x0, label_size=11,
               tracking=1.8)
        return
    blend(canvas, rect, lambda d, s: (
        d.rectangle((0, 0, s[0] - 1, s[1] - 1), fill=(42, 92, 82, 30), outline=(42, 92, 82, 190), width=1)))
    draw = ImageDraw.Draw(canvas)
    bx, by = x0 + 8, y0 + (y1 - y0) * 0.5
    draw.rectangle((bx - 5, by - 5, bx + 5, by + 5), outline=(42, 92, 82, 230),
                   fill=(240, 230, 208, 190), width=1)
    draw.line((bx - 2, by, bx + 1, by + 3), fill=TEAL_INK, width=2)
    draw.line((bx + 1, by + 3, bx + 5, by - 3), fill=TEAL_INK, width=2)
    draw_text(canvas, (x0 + 22, y0 + (y1 - y0) * 0.5 - 8), label, font(10, "body"),
              TEAL_INK, 1.2)


# --- 02: tutorial ----------------------------------------------------------

STEPS = {
    "cages": {
        "numeral": "I",
        "kicker": "STEP I  \u00b7  THE LESSON",
        "title": "You are a soul, not a body",
        "body": ("Four prisoners hang in this camp, and your soul can enter any "
                 "living body. Shift between them: that is the whole game."),
        "keys": [("cap", "F1"), ("cap", "F2"), ("cap", "F3"), ("cap", "F4"),
                 ("text", "or", "italic"), ("cap", "["), ("cap", "]"),
                 ("text", "enter another prisoner", "body")],
        "footnote": "Enter or click CONTINUE to play. TAB opens the warband, P your gear.",
        "caption": "02    TUTORIAL CARD  /  STEP I",
    },
    "latches": {
        "numeral": "III",
        "kicker": "STEP III  \u00b7  THE LATCHES",
        "title": "Four cages, four latches, one shiv",
        "body": ("No cage opens by itself: somebody has to stand at each one and cut "
                 "its latch. Only Corvin kept a blade. Take his body, then walk the "
                 "cage line and cut them one at a time."),
        "keys": [("cap", "F5"), ("text", "or", "italic"), ("cap", "["), ("cap", "]"),
                 ("text", "take Corvin", "body"), ("dot", ""), ("cap", "G"),
                 ("text", "at a cage \u2014 cut its latch", "body")],
        "footnote": "One latch per cage, four in all, and bare hands on a padlock cut nothing.",
        "caption": "02b    TUTORIAL CARD  /  STEP III",
    },
}


def key_line(canvas: Image.Image, x: float, y: float, items, cap: int = 35,
             limit: float = 0.0) -> None:
    for item in items:
        kind = item[0]
        if kind == "cap":
            keycap(canvas, (x, y), item[1], cap)
            x += cap + 6
        elif kind == "text":
            fnt = font(22 if item[2] == "italic" else 21,
                       "italic" if item[2] == "italic" else "body")
            draw_text(canvas, (x + 12, y + 7), item[1], fnt,
                      INK_MUTED if item[2] == "italic" else INK_SOFT)
            x += 12 + text_width(item[1], fnt) + 16
        elif kind == "dot":
            kit.thorn(canvas, x + 12, y + cap * 0.5, 6.5, 0, (110, 84, 54, 255))
            x += 30
        if limit and x > limit:
            break


def tutorial(step: str = "cages") -> Image.Image:
    spec = STEPS[step]
    canvas = backdrop()
    rect = (280, 162, 1160, 742)
    content = kit.window(canvas, rect, "The Cages", "scroll", seed=4,
                         header_height=60, stamp=spec["numeral"])
    cx0, cy0, cx1, cy1 = content
    draw_text(canvas, (cx0, cy0), spec["kicker"], font(15, "body"), BLOOD, 3.8)
    draw_text(canvas, (cx0, cy0 + 30), spec["title"], font(45, "display"), INK)
    y = kit.drop_cap_paragraph(canvas, (cx0, cy0 + 104), spec["body"],
                               font(96, "display"), BLOOD_DARK, font(23, "body"), INK,
                               680, line_gap=13, cap_lines=2, cap_margin=2)

    ky = y + 34
    key_line(canvas, cx0, ky, spec["keys"])
    draw_text(canvas, (cx0, ky + 66), spec["footnote"], font(17, "italic"), INK_MUTED)

    footer = cy1 - 58
    divider(canvas, cx0, cx1, footer - 26)
    kit.progress(canvas, cx0 + 76, footer + 22, 5, 0 if step == "cages" else 2,
                 8.0, 30.0)
    button(canvas, (cx1 - 316, footer, cx1, footer + 58), "CONTINUE", "brass",
           "idle", 21, keycap_label="G", label_size=20)
    caption(canvas, "02" if step == "cages" else "02b",
            "TUTORIAL CARD  /  " + ("STEP I" if step == "cages" else "STEP III"))
    return finish(canvas)


def tutorial_latches() -> Image.Image:
    return tutorial("latches")


def gear() -> Image.Image:
    """The inventory board is the actual Godot surface, not a second drawn layout."""
    with Image.open(ROOT / "media" / "concept" / "game_upgrades.png") as capture:
        return capture.convert("RGB")


# --- 05: quick menu --------------------------------------------------------

def settings() -> Image.Image:
    canvas = backdrop(dim=0.42)
    rect = (500, 130, 940, 770)
    content = kit.window(canvas, rect, "Menu", "gear", seed=31, header_height=60)
    cx0, cy0, cx1, cy1 = content

    draw_text(canvas, (cx0, cy0), "IRONWOOD", font(12, "body"), INK_MUTED, 3.2)
    draw_text(canvas, (cx0, cy0 + 18), "QUICK MENU", font(36, "display"), INK)

    button(canvas, (cx0, cy0 + 68, cx1, cy0 + 118), "RESUME", "brass", "idle",
           seed=151, keycap_label="ESC", label_size=16, tracking=3.6)

    section(canvas, cx0, cx1, cy0 + 136, "JOURNEY")
    button(canvas, (cx0, cy0 + 156, cx1, cy0 + 206), "SAVE JOURNEY", "iron", "idle",
           seed=152, label_size=15, tracking=3.0)
    button(canvas, (cx0, cy0 + 212, cx1, cy0 + 262), "DISPLAY:  WINDOWED", "iron",
           "idle", seed=153, label_size=15, tracking=2.4)

    section(canvas, cx0, cx1, cy0 + 280, "LEAVE")
    button(canvas, (cx0, cy0 + 300, cx1, cy0 + 350), "EXIT TO TOWN", "lacquer",
           "idle", seed=154, label_size=15, tracking=3.0)
    button(canvas, (cx0, cy0 + 356, cx1, cy0 + 406), "EXIT GAME", "lacquer", "idle",
           seed=155, label_size=15, tracking=3.4)

    divider(canvas, cx0, cx1, cy0 + 428)
    draw_text(canvas, (cx0, cy0 + 440), "LAST WRITING", font(10, "body"), INK_MUTED, 2.6)
    draw_text(canvas, (cx0, cy0 + 456), "THE CAGES  \u00b7  12 MINUTES AGO",
              font(13, "italic"), INK_SOFT)
    draw_text(canvas, (cx0, cy0 + 478), "JOURNEY SAVED  \u00b7  1,240 G  \u00b7  44 ITEMS",
              font(11, "body"), TEAL_INK, 1.6)
    caption(canvas, "05", "QUICK MENU  /  ESC")
    return finish(canvas)


# --- 06: title -------------------------------------------------------------

def title() -> Image.Image:
    canvas = backdrop(dim=0.55, blur=2.6)
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((W * 0.18, -140, W * 0.82, 520), fill=(255, 170, 90, 16))
    glow = glow.filter(ImageFilter.GaussianBlur(90))
    canvas.alpha_composite(glow)

    kit.seal_rotated(canvas, W * 0.5, 140, 44, seed=77, glyph="skull", angle=-6)
    draw_text(canvas, (W * 0.5, 208), "GHOST OF", font(28, "body"),
              (208, 190, 160, 235), 10.0, "center")
    draw_text(canvas, (W * 0.5, 234), "THE WARBAND", font(94, "display"),
              (238, 226, 202, 255), 4.0, "center")
    draw_text(canvas, (W * 0.5, 336), "a soul may wear any living body",
              font(24, "italic"), (200, 178, 146, 235), 0.0, "center")

    draw = ImageDraw.Draw(canvas)
    draw.line((W * 0.5 - 300, 380, W * 0.5 - 40, 380), fill=(150, 118, 66, 150), width=1)
    draw.line((W * 0.5 + 40, 380, W * 0.5 + 300, 380), fill=(150, 118, 66, 150), width=1)
    kit.thorn(canvas, W * 0.5, 380, 10, 0, (170, 48, 32, 230))

    labels = [("NEW CAMPAIGN", "brass", "N"), ("CAMPAIGNS", "iron", ""),
              ("JOIN GAME", "iron", ""), ("HOST GAME", "iron", "")]
    y = 442
    for label, variant, cap in labels:
        button(canvas, (W * 0.5 - 250, y, W * 0.5 + 250, y + 54), label, variant,
               "idle", seed=200 + y, keycap_label=cap, label_size=16, tracking=3.4)
        y += 63
    draw_text(canvas, (W * 0.5, y + 16), "ENTER  TO  CONFIRM   \u00b7   ESC  TO  RETURN",
              font(12, "body"), (176, 156, 128, 225), 3.0, "center")
    caption(canvas, "06", "TITLE")
    return finish(canvas)


# --- 07: quartermaster -----------------------------------------------------

STOCK = [
    ("Arming Sword", "SWORD \u00b7 ONE-HANDED", "blade", 240),
    ("Kite Shield", "SHIELD \u00b7 HEAVY", "shield", 185),
    ("Mail Hauberk", "MAIL \u00b7 CHEST", "cuirass", 320),
    ("Shortbow", "BOW \u00b7 MEDIUM", "bow", 140),
    ("Cinder Staff", "STAFF \u00b7 TWO-HANDED", "staff", 410),
    ("Bone Spear", "SPEAR \u00b7 TWO-HANDED", "spear", 260),
]


def quartermaster() -> Image.Image:
    canvas = backdrop(dim=0.44)
    rect = (400, 120, 1040, 780)
    content = kit.window(canvas, rect, "Quartermaster", "coin", seed=57,
                         header_height=60)
    cx0, cy0, cx1, cy1 = content

    draw_text(canvas, (cx0, cy0), "THE TOWN  \u00b7  SUPPLIES", font(11, "body"),
              INK_MUTED, 2.6)
    draw_text(canvas, (cx0, cy0 + 18), "THE QUARTERMASTER", font(33, "display"), INK)
    draw_text(canvas, (cx1, cy0 + 2), "PURSE  1,240 G", font(15, "body"), INK_SOFT, 1.6,
              "right")
    draw_text(canvas, (cx1, cy0 + 24), "74 PIECES HELD", font(11, "body"), INK_MUTED,
              1.8, "right")
    divider(canvas, cx0, cx1, cy0 + 62)

    hy = cy0 + 76
    draw_text(canvas, (cx0, hy), "STEEL", font(10, "body"), INK_MUTED, 2.6)
    draw_text(canvas, (cx1 - 164, hy), "PRICE", font(10, "body"), INK_MUTED, 2.6, "right")

    for index, (name, kind, glyph, price) in enumerate(STOCK):
        y = hy + 22 + index * 58
        if index:
            ImageDraw.Draw(canvas).line((cx0, y - 8, cx1, y - 8),
                                        fill=(92, 72, 48, 70), width=1)
        kit.medallion(canvas, cx0 + 16, y + 16, 13, glyph, seed=880 + index,
                      lit_icon=True)
        draw_text(canvas, (cx0 + 40, y + 1), name, font(21, "body"), INK)
        draw_text(canvas, (cx0 + 40, y + 24), kind, font(9, "body"), INK_MUTED, 2.0)
        draw_text(canvas, (cx1 - 186, y + 4), f"{price} G", font(20, "display"),
                  INK_SOFT, 0.0, "right")
        button(canvas, (cx1 - 150, y - 2, cx1, y + 30), "BUY", "iron", "idle",
               seed=900 + index, label_size=12, tracking=3.0)

    draw_text(canvas, (cx0, cy1 - 18),
              "Medicine is stocked at the counter.",
              font(13, "italic"), INK_MUTED)
    caption(canvas, "07", "QUARTERMASTER")
    return finish(canvas)


# --- 08: altar -------------------------------------------------------------

TIERS = [("HIDE", "12", "2", (150, 128, 92, 255)),
         ("SHADE", "8", "1", (150, 96, 60, 255)),
         ("MALICE", "4", "0", (128, 40, 30, 255))]


def altar() -> Image.Image:
    canvas = backdrop(dim=0.38)
    rect = (90, 100, 1350, 800)
    content = kit.window(canvas, rect, "The Altar", "flame", seed=63,
                         header_height=60)
    cx0, cy0, cx1, cy1 = content

    draw_text(canvas, (cx0, cy0), "THE SACRIFICE  \u00b7  THE SOUL IS THE COLLATERAL",
              font(11, "body"), BLOOD, 2.8)
    draw_text(canvas, (cx0, cy0 + 18), "THE ALTAR", font(44, "display"), INK)
    draw_text(canvas, (cx1, cy0 + 8), "CRUOR  260", font(26, "display"), INK_SOFT,
              0.0, "right")
    draw_text(canvas, (cx1, cy0 + 40), "THE LEDGER OF BOUND SOULS", font(10, "body"),
              INK_MUTED, 2.2, "right")

    top = cy0 + 84
    col1, col2, col3 = cx0, cx0 + 400, cx0 + 720
    col_w1, col_w2, col_w3 = 370, 280, cx1 - col3

    # Column heads.
    for x, w, label in ((col1, col_w1, "UNBIND SPARE STEEL"),
                        (col2, col_w2, "DISTIL  5 : 1"),
                        (col3, col_w3, "BRAND A VESSEL")):
        draw_text(canvas, (x, top), label, font(11, "body"), BLOOD, 3.0)
        draw = ImageDraw.Draw(canvas)
        draw.line((x, top + 22, x + w - 20, top + 22), fill=(96, 74, 50, 150), width=1)

    draw_text(canvas, (col1, top + 30), "Spare pieces only; worn gear stays on the body.",
              font(12, "italic"), INK_MUTED)
    for index, (name, glyph, yield_) in enumerate(
            [("Ring of Small Mercy", "ring", "+80"), ("Cinder Staff", "staff", "+120"),
             ("Bone Spear", "spear", "+70")]):
        y = top + 60 + index * 50
        kit.medallion(canvas, col1 + 14, y + 14, 12, glyph, seed=950 + index,
                      lit_icon=True)
        draw_text(canvas, (col1 + 34, y), name, font(19, "body"), INK)
        draw_text(canvas, (col1 + 34, y + 22), "UNBINDS FOR " + yield_ + " CRUOR",
                  font(10, "body"), INK_MUTED, 1.8)
        button(canvas, (col1 + 250, y - 4, col1 + 350, y + 26), "UNBIND", "iron",
               "idle", seed=960 + index, label_size=10, tracking=2.0)

    for index, (tier, held, out, color) in enumerate(TIERS):
        y = top + 40 + index * 46
        draw_text(canvas, (col2, y), tier, font(11, "body"), color, 2.6)
        draw_text(canvas, (col2, y + 18), f"{held} HELD   \u00b7   {out} ESSENCE",
                  font(12, "body"), INK_SOFT)
        button(canvas, (col2 + 190, y - 2, col2 + 280, y + 30), "DISTIL", "iron",
               "idle" if out != "0" else "disabled", seed=970 + index,
               label_size=10, tracking=2.0)
    button(canvas, (col2, top + 190, col2 + 280, top + 240), "DISTIL ALL", "lacquer",
           "idle", seed=980, label_size=13, tracking=3.0)

    # Brand column: two iron fields and the one brass action of the screen.
    field_h = 40
    draw_text(canvas, (col3, top + 30), "VESSEL", font(9, "body"), INK_MUTED, 2.4)
    blend(canvas, (col3, top + 44, col3 + col_w3 - 20, top + 44 + field_h),
          lambda d, s: (d.rectangle((0, 0, s[0] - 1, s[1] - 1), fill=(24, 20, 15, 40),
                                    outline=(96, 74, 50, 170), width=1)))
    draw_text(canvas, (col3 + 10, top + 54), "Corvin's Prison Shank", font(17, "body"),
              INK_SOFT)

    draw_text(canvas, (col3, top + 98), "ESSENCE", font(9, "body"), INK_MUTED, 2.4)
    blend(canvas, (col3, top + 112, col3 + col_w3 - 20, top + 112 + field_h),
          lambda d, s: (d.rectangle((0, 0, s[0] - 1, s[1] - 1), fill=(24, 20, 15, 40),
                                    outline=(96, 74, 50, 170), width=1)))
    draw_text(canvas, (col3 + 10, top + 122), "MALICE  \u00b7  6 STAMINA", font(17, "body"),
              INK_SOFT)

    draw_text(canvas, (col3, top + 172), "THE BRAND IT BUYS", font(9, "body"),
              INK_MUTED, 2.4)
    draw_text(canvas, (col3, top + 188), "BONECALL", font(28, "display"), BLOOD)
    draw_text(canvas, (col3, top + 222), "Raises three spears of bone from the ground.",
              font(12, "italic"), INK_SOFT)
    button(canvas, (col3, top + 250, col3 + col_w3 - 20, top + 306), "BRAND", "brass",
           "idle", seed=990, label_size=15, tracking=4.0)

    # Column spines.
    for x in (col1 + 382, col2 + 300):
        draw = ImageDraw.Draw(canvas)
        draw.line((x, top, x, cy1 - 54), fill=(96, 74, 50, 120), width=1)
        kit.thorn(canvas, x, cy1 - 64, 7, 0, (120, 30, 22, 210))

    draw_text(canvas, (cx0, cy1 - 18),
              "Only spare steel is offered.  A worn piece is part of the body, not the stock.",
              font(13, "italic"), INK_MUTED)
    caption(canvas, "08", "SACRIFICIAL ALTAR")
    return finish(canvas)


BOARDS = {
    "02_tutorial": tutorial,
    "02b_tutorial_latches": tutorial_latches,
    "04_gear": gear,
    "05_menu": settings,
    "06_title": title,
    "07_quartermaster": quartermaster,
    "08_altar": altar,
}
