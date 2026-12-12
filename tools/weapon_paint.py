"""Original Ironwood armory surfaces. Paint in sRGB; derive data maps separately."""

from __future__ import annotations

import numpy as np
from PIL import Image


FIELDS = (
    'steel', 'edge', 'iron', 'brass',
    'oak', 'ash', 'bark', 'bone',
    'leather', 'red', 'teal', 'cord',
    'flint', 'ember', 'linen', 'char',
)

_TILE = 512
_MARGIN = 16
_SIZE = _TILE - 2 * _MARGIN
_U = (np.arange(_SIZE, dtype=np.float32)[None, :] + 0.5) / _SIZE
_V = _U.T
_TAU = 2 * np.pi


def _smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _mix(a, b, amount):
    """Mix pigment swatches or fields in display units (0..255)."""
    a = np.asarray(a, np.float32)
    return a + (np.asarray(b, np.float32) - a) * amount[..., None]


def _axis(coord, count, offset):
    q = coord * count + offset
    cell = np.floor(q)
    return cell.astype(np.int32) % count, q - cell


def _noise(rng, nx, ny, u=_U, v=_V):
    """Signed periodic value noise. Offset each lattice, including warped ones."""
    grid = 2 * rng.random((ny, nx), dtype=np.float32) - 1
    ox, oy = rng.random(2, dtype=np.float32)
    i, x = _axis(u, nx, ox)
    j, y = _axis(v, ny, oy)
    ii, jj = (i + 1) % nx, (j + 1) % ny
    x = x * x * (3 - 2 * x)
    y = y * y * (3 - 2 * y)
    a, b = grid[j, i], grid[jj, i]
    a += x * (grid[j, ii] - a)
    b += x * (grid[jj, ii] - b)
    return a + y * (b - a)


def _cloud(rng, x, y):
    return (_noise(rng, x, y) + 0.48 * _noise(rng, 2 * x + 1, 2 * y + 3)
            + 0.23 * _noise(rng, 5 * x, 5 * y + 1))


def _cells(rng, nx, ny, u, v):
    """Nearest site distance, distance contrast at seams, and per-site variation."""
    sites = rng.random((3, ny, nx), dtype=np.float32)
    i, x = _axis(u, nx, 0.37)
    j, y = _axis(v, ny, 0.68)
    first = np.full((_SIZE, _SIZE), 10, np.float32)
    second = first.copy()
    tone = np.zeros_like(first)
    for dy in (-1, 0, 1):
        row = (j + dy) % ny
        for dx in (-1, 0, 1):
            col = (i + dx) % nx
            du = x - dx - 0.12 - 0.76 * sites[0, row, col]
            dv = y - dy - 0.12 - 0.76 * sites[1, row, col]
            d = du * du + dv * dv
            closer = d < first
            second = np.where(closer, first, np.minimum(second, d))
            tone = np.where(closer, sites[2, row, col], tone)
            np.minimum(first, d, out=first)
    radius = np.sqrt(first)
    return radius, np.sqrt(second) - radius, tone - 0.5


def _scratches(rng, count):
    """Taper marks in small local windows; wrap the windows across UV cuts."""
    marks = np.zeros((_SIZE, _SIZE), np.float32)
    for k in range(count):
        angle = rng.normal(0, 0.15) if k % 4 else rng.uniform(-1.4, 1.4)
        sx, sy = np.sin(angle), np.cos(angle)
        length = rng.uniform(9, 56) * (1 if k % 4 else 0.55)
        width = rng.uniform(0.75, 1.6)
        rx, ry = int(length * abs(sx)) + 4, int(length * abs(sy)) + 4
        x = np.arange(-rx, rx + 1)[None, :]
        y = np.arange(-ry, ry + 1)[:, None]
        along = (x * sx + y * sy) / length
        across = (x * sy - y * sx + rng.uniform(-0.5, 0.5)) / width
        stroke = np.maximum(0, 1 - along * along - across * across)
        cx, cy = rng.integers(_SIZE, size=2)
        patch = (y + cy) % _SIZE, (x + cx) % _SIZE
        marks[patch] = np.maximum(marks[patch], stroke * rng.uniform(0.4, 1))
    return marks


# Each recipe returns pigment, height in texels, roughness, local cavity and
# (for metal only) exposed metal coverage. No lighting enters the pigments.
_METALS = {
    #         body             fresh metal       rough  relief  marks
    'steel': ((167, 181, 194), (195, 205, 213), 0.29,  1.0,    38),
    'edge':  ((217, 224, 230), (232, 237, 240), 0.205, 0.55,   17),
    'iron':  ((74, 86, 101),   (153, 162, 170), 0.42,  1.65,   47),
    'brass': ((206, 158, 84),  (234, 192, 111), 0.33,  1.1,    32),
}


def _metal(rng, name):
    body, fresh, rough, relief, count = _METALS[name]
    roll = _cloud(rng, 7, 3)
    polish = _noise(rng, 28, 3) + 0.47 * _noise(rng, 55, 7)
    track = _U + 0.002 * _noise(rng, 4, 3)
    brush = _noise(rng, 116, 6, track) + 0.48 * _noise(rng, 207, 15, track)
    # Shallow, slightly oblique finishing passes break up the straight grain.
    cut = _noise(rng, 94, 5, track + 0.022 * np.sin(_TAU * _V))
    tooling = _smooth(0.3, 0.95, cut) * _smooth(-0.4, 0.65, roll)
    score = _scratches(rng, count)
    mottling = _cloud(rng, 9, 10)
    grit = _noise(rng, 153, 137)
    pits = _smooth(0.85, 1.28, grit + 0.45 * mottling)
    wear = np.clip(0.12 * _smooth(0.12, 0.95, polish) + 0.24 * tooling + 0.69 * score, 0, 1)
    color = _mix(body, fresh, wear)
    color += (5 * roll + 5 * polish + 4 * brush + 2 * mottling)[..., None]
    height = relief * (0.22 * roll + 0.074 * polish + 0.046 * brush
                       - 0.061 * tooling - 0.19 * score - 0.18 * pits)
    rough += (0.027 * mottling - 0.046 * polish - 0.024 * brush
              + 0.034 * tooling + 0.09 * score + 0.14 * pits)
    oxide = pits * 0.32
    if name == 'brass':
        # Thin brown tarnish, with a little mineral bloom only in old pitted patches.
        age = _cloud(rng, 5, 7) + 0.57 * mottling + 0.26 * grit - 0.45 * polish
        film = _smooth(-0.1, 1.05, age) * (1 - wear)
        bloom = _smooth(0.92, 1.46, age + 0.45 * pits) * (1 - wear)
        color = _mix(color, (128, 76, 37), 0.56 * film)
        color = _mix(color, (67, 106, 88), 0.86 * bloom)
        oxide += 0.19 * film + 0.78 * bloom
        rough += 0.12 * film + 0.22 * bloom
        height += 0.09 * bloom - 0.12 * pits
    elif name == 'iron':
        scale = _smooth(0.09, 1.1, mottling + 0.41 * roll + 0.26 * grit) * (1 - wear)
        color = _mix(color, (45, 48, 55), 0.64 * scale)
        oxide += 0.09 + 0.56 * scale
        rough += 0.14 * scale
        height += 0.23 * scale
    return color, height, rough, 0.09 * pits + 0.04 * score, 1 - oxide


def _wood(rng, name):
    oak = name == 'oak'
    # A tangential cut doubles back through several rings. The lighter stock
    # is a straighter cut with broader, more open spring growth.
    drift = _cloud(rng, 3, 2)
    u = _U + (0.031 if oak else 0.018) * drift + 0.004 * _noise(rng, 12, 4)
    dx = np.sin(np.pi * (u - 0.37)) / 0.29
    dy = np.sin(np.pi * (_V - 0.58)) / 0.73
    figure = np.exp(-dx * dx - dy * dy)
    ring_u = u + (0.148 if oak else 0.053) * figure
    ring_count = 20 if oak else 14
    phase = ring_u * ring_count + 0.27 * _noise(rng, 9, 2, ring_u)
    spring = (0.5 + 0.5 * np.cos(_TAU * phase)) ** (4 if oak else 3)
    boundary = (0.5 + 0.5 * np.cos(_TAU * (phase + 0.115))) ** 15
    growth = _noise(rng, ring_count, 2, ring_u)
    # Fibres run past the returning contours, not in closed loops around them.
    fibre_u = u + 0.024 * figure + 0.0016 * _noise(rng, 21, 7)
    ribbons = _noise(rng, 49, 4, fibre_u)
    fibre = _noise(rng, 158, 10, fibre_u) + 0.5 * _noise(rng, 211, 29, fibre_u)
    vessel = _noise(rng, 178, 43, fibre_u) + 0.37 * fibre
    pores = _smooth(0.35, 0.95, vessel) * (0.21 + 0.79 * spring)
    rays = _smooth(0.54, 0.95, _noise(rng, 19, 124)) * _smooth(0, 0.8, ribbons)
    tone = (0.53 + 0.21 * growth + 0.135 * drift + 0.13 * ribbons + 0.08 * fibre
            - 0.17 * spring - 0.13 * boundary - 0.31 * pores + (0.18 if oak else 0.06) * rays)
    dark, light = ((67, 33, 19), (153, 92, 51)) if oak else ((125, 68, 30), (211, 155, 88))
    color = _mix(dark, light, np.clip(tone, 0, 1))
    height = 0.22 * ribbons + 0.10 * fibre - 0.16 * spring + 0.065 * boundary - 0.45 * pores
    rough = (0.45 if oak else 0.51) + 0.05 * spring + 0.19 * pores - 0.045 * growth - 0.03 * fibre
    return color, height, rough, 0.13 * pores


def _rind(rng, name):
    char = name == 'char'
    u = _U + 0.013 * _cloud(rng, 7, 3) + 0.002 * _noise(rng, 34, 21)
    v = _V + 0.018 * _cloud(rng, 6, 9)
    _, seam, plate = _cells(rng, 19 if char else 26, 10 if char else 6, u, v)
    split = _smooth(0.16 if char else 0.24, 0, seam)
    ridges = _noise(rng, 39, 5, u) + 0.46 * _noise(rng, 81, 13, u)
    grain = _noise(rng, 144, 28, u)
    flake = _cloud(rng, 21, 29)
    furrow = _smooth(-0.15, -0.9, ridges + 0.22 * grain)
    exposed = _smooth(0.44, 1.12, flake + 0.46 * ridges) * (1 - split)
    tone = np.clip(0.54 + 0.25 * plate + 0.20 * ridges + 0.09 * grain + 0.12 * flake
                   - 0.36 * split - 0.2 * furrow, 0, 1)
    if char:
        color = _mix((17, 16, 18), (52, 44, 39), tone)
        color = _mix(color, (91, 86, 79), 0.43 * exposed)
    else:
        color = _mix((47, 28, 20), (128, 88, 54), tone)
        color = _mix(color, (158, 139, 105), 0.35 * exposed)
    height = (0.55 * plate + 0.51 * ridges + 0.13 * grain + 0.21 * flake
              - 1.12 * split - 0.52 * furrow + 0.22 * exposed)
    rough = (0.74 if char else 0.69) + 0.12 * split + 0.07 * furrow - 0.05 * ridges + 0.06 * exposed
    return color, height, rough, 0.21 * split + 0.095 * furrow


def _bone(rng):
    marrow = _cloud(rng, 6, 3)
    u = _U + 0.014 * marrow
    striae = _noise(rng, 68, 6, u) + 0.43 * _noise(rng, 139, 13, u)
    speck = _noise(rng, 144, 103, u)
    pits = _smooth(0.8, 1.16, speck + 0.36 * striae + 0.24 * marrow)
    craze = _noise(rng, 11, 5, u) + 0.13 * _noise(rng, 37, 22, u)
    hairline = _smooth(0.076, 0, abs(craze)) * _smooth(0.24, 0.87, marrow)
    stain = np.clip(0.27 + 0.23 * marrow + 0.105 * striae + 0.41 * pits + 0.42 * hairline, 0, 1)
    color = _mix((235, 222, 193), (157, 116, 77), stain)
    height = 0.32 * marrow + 0.085 * striae + 0.038 * speck - 0.43 * pits - 0.34 * hairline
    return color, height, 0.35 + 0.24 * stain + 0.08 * pits, 0.1 * pits + 0.075 * hairline


_HIDES = {
    #            dye            rubbed grain     waxed thread    rough
    'leather': ((70, 38, 25),  (140, 84, 46),  (167, 120, 74), 0.45),
    'red':     ((102, 24, 28), (159, 63, 43),  (183, 114, 66), 0.49),
    'teal':    ((17, 64, 70),  (66, 116, 109), (159, 134, 86), 0.5),
}


def _hide(rng, name):
    dye, worn, thread, rough = _HIDES[name]
    body = _cloud(rng, 5, 6)
    u = _U + 0.006 * _cloud(rng, 17, 19)
    v = _V + 0.008 * _cloud(rng, 15, 21)
    radius, seam, tone = _cells(rng, 47, 65, u, v)
    grain = _smooth(0.32, 0, seam)
    crown = _smooth(0.57, 0.03, radius) * (0.68 + 0.55 * tone)
    # Broken flex lines, broader at the shoulders than the compressed centre.
    fold = _noise(rng, 6, 17, u, v + 0.024 * body) + 0.18 * _noise(rng, 22, 34, u, v)
    stress = _smooth(-0.47, 0.78, _cloud(rng, 4, 7))
    crease = _smooth(0.19, 0, abs(fold)) * stress
    nap = _noise(rng, 157, 143)
    rub = _smooth(0.15, 1.13, body + 0.31 * nap + 0.22 * tone)
    scuff = _scratches(rng, 19) * (0.38 + 0.6 * rub)
    fade = np.clip(0.13 + 0.14 * body + 0.08 * crown + 0.23 * rub + 0.58 * scuff, 0, 1)
    color = _mix(dye, worn, fade)
    color += (3 * nap + 5 * tone - 5 * grain - 9 * crease)[..., None]
    height = (0.58 * body + 0.24 * abs(fold) + (0.29 * crown - 0.18 * grain) * (1 - 0.51 * rub)
              - 0.43 * crease + 0.043 * nap - 0.13 * scuff)
    rough += 0.064 * grain + 0.09 * crease - 0.064 * crown - 0.088 * rub + 0.12 * scuff + 0.029 * nap

    # A single line beside the longitudinal join. Short canted stitches dive
    # into punched ends, leaving some of the compressed groove visible.
    side = (_U - 0.055) * _SIZE + 0.7 * np.sin(3 * _TAU * _V)
    t = ((_V * 24 + 0.06 * np.sin(_TAU * _V * 5)) % 1) - 0.5
    groove = _smooth(6.5, 1.2, abs(side))
    hole = _smooth(1.4, 0.18, (side / 2.6) ** 2 + ((0.5 - abs(t)) / 0.15) ** 2)
    stitch = _smooth(2.2, 0.65, abs(side - t * 3.1)) * _smooth(0.47, 0.32, abs(t))
    twist = np.cos(_TAU * (t * 4 + side * 0.15))
    color = _mix(color, (43, 26, 20), 0.3 * groove + 0.58 * hole)
    color = _mix(color, thread, stitch * (0.82 + 0.08 * twist))
    height += stitch * (0.93 + 0.08 * twist) - 0.32 * groove - 0.58 * hole
    rough += (0.64 - rough) * stitch + 0.08 * hole
    cavity = 0.046 * grain + 0.105 * crease + 0.22 * hole + 0.05 * groove * (1 - stitch)
    return color, height, rough, cavity


def _cord(rng):
    # The plies twist together; the finer twist within each ply runs back.
    u = _U + 0.008 * _cloud(rng, 6, 9)
    lay = 5 * u - 11 * _V
    rope = 0.5 + 0.5 * np.cos(_TAU * lay)
    valley = (1 - rope) ** 5
    tow = u + 0.031 * np.sin(_TAU * lay) + 0.003 * _noise(rng, 17, 14)
    yarn = _noise(rng, 53, 7, tow)
    flax = _noise(rng, 139, 17, tow) + 0.48 * _noise(rng, 161, 53, tow)
    slub = _smooth(0.55, 1.12, yarn + 0.38 * flax)
    tone = np.clip(0.54 + 0.21 * yarn + 0.095 * flax + 0.17 * slub - 0.22 * valley, 0, 1)
    color = _mix((124, 81, 43), (217, 184, 129), tone)
    height = 1.33 * rope - 0.63 * valley + 0.21 * yarn + 0.082 * flax + 0.13 * slub
    return color, height, 0.63 + 0.1 * valley + 0.059 * slub - 0.032 * yarn, 0.17 * valley


def _linen(rng):
    stain = _cloud(rng, 5, 7)
    u = _U + 0.005 * stain + 0.0018 * _noise(rng, 13, 11)
    v = _V + 0.005 * _cloud(rng, 6, 5)
    # Alternating over/under yarns, with a little wander and occasional slubs.
    warp = np.sin(np.pi * 54 * u)
    weft = np.sin(np.pi * 48 * v)
    over = _smooth(-0.38, 0.38, warp * weft)
    a, b = abs(warp), abs(weft)
    weave = over * a + (1 - over) * b
    gap = (1 - a) * (1 - b)
    yarn = over * _noise(rng, 71, 5, u) + (1 - over) * _noise(rng, 6, 65, u, v)
    slub = _smooth(0.55, 0.94, yarn) * weave
    tone = np.clip(0.54 + 0.15 * stain + 0.12 * yarn + 0.07 * over + 0.1 * slub - 0.21 * gap, 0, 1)
    color = _mix((167, 143, 110), (239, 229, 203), tone)
    height = 0.55 * weave + 0.15 * (a + b) + 0.19 * slub + 0.28 * stain + 0.068 * yarn
    return color, height, 0.77 + 0.095 * gap + 0.043 * yarn - 0.035 * weave, 0.22 * gap


def _stone(rng, name):
    flow = _cloud(rng, 7, 5)
    molten = name == 'ember'
    warp = 0.039 if molten else 0.011
    u = _U + warp * flow
    v = _V + warp * _cloud(rng, 8, 6)
    radius, seam, tone = _cells(rng, 8, 6, u, v)
    fleck = _cloud(rng, 36, 31)
    if molten:
        # Hot fissures through a cooler, granular skin. The integration layer
        # selects this swatch for emission; there is no fourth atlas channel.
        split = _smooth(0.18, 0, seam)
        skin = _smooth(0.21, 0.58, seam + 0.09 * fleck) * _smooth(-0.7, 0.35, flow + tone)
        heat = np.clip(0.53 + 0.37 * split - 0.42 * skin - 0.16 * flow + 0.087 * fleck, 0, 1)
        color = _mix((145, 38, 12), (253, 104, 15), _smooth(0, 0.5, heat))
        color = _mix(color, (255, 222, 93), _smooth(0.46, 1, heat))
        height = 0.63 * skin - 0.37 * split + 0.21 * fleck + 0.32 * flow
        return color, height, 0.62 - 0.36 * heat + 0.12 * skin, 0.035 * split

    # Shallow conchoidal bowls meet at sharp ridges. Fine nested percussion
    # ripples fade away between the larger glassy fracture faces.
    band = np.sin(_TAU * (6 * radius + 0.21 * flow + 0.055 * fleck))
    ripple = band * _smooth(0.05, 0.36, seam) * _smooth(-0.45, 0.47, flow)
    ridge = _smooth(0.094, 0, seam)
    chalk = _smooth(0.68, 1.28, fleck + 0.46 * flow + 0.38 * ridge)
    tone = np.clip(0.51 + 0.34 * tone + 0.15 * flow + 0.068 * fleck + 0.04 * ripple, 0, 1)
    color = _mix((38, 48, 62), (110, 130, 144), tone)
    color = _mix(color, (163, 163, 151), 0.61 * chalk)
    height = 5.2 * radius ** 2 + 0.15 * ripple + 0.11 * fleck + 0.21 * ridge + 0.13 * chalk
    return color, height, 0.31 + 0.26 * chalk + 0.12 * tone + 0.06 * ridge, 0.0


def _paint(name, rng):
    if name in _METALS:
        return _metal(rng, name)
    if name in ('oak', 'ash'):
        return _wood(rng, name)
    if name in ('bark', 'char'):
        return _rind(rng, name)
    if name in _HIDES:
        return _hide(rng, name)
    if name in ('flint', 'ember'):
        return _stone(rng, name)
    return {'bone': _bone, 'linen': _linen, 'cord': _cord}[name](rng)


def _normal(height):
    # Suppress one-texel chatter before differentiating. Sample across the
    # periodic UV join here, never across the padded atlas boundaries.
    h = height * 0.5
    for axis in (0, 1):
        h += 0.125 * (np.roll(height, 1, axis) + np.roll(height, -1, axis))
    x = 0.5 * (np.roll(h, 1, 1) - np.roll(h, -1, 1))
    y = 0.5 * (np.roll(h, -1, 0) - np.roll(h, 1, 0))  # OpenGL +Y is image up
    z = 127.5 / np.sqrt(1 + x * x + y * y)
    return np.stack((127.5 + x * z, 127.5 + y * z, 127.5 + z), axis=-1)


def _maps(color, height, rough, cavity, metal=0.0):
    orm = np.empty_like(color)
    orm[..., 0] = 255 * (1 - cavity)
    orm[..., 1] = 255 * np.clip(rough, 0.14, 0.97)
    orm[..., 2] = 255 * metal
    return color, orm, _normal(height)


def atlas() -> tuple[Image.Image, Image.Image, Image.Image]:
    """Return RGB pigment, linear ORM and OpenGL tangent normal, top-left first."""
    images = tuple(Image.new('RGB', (4 * _TILE, 4 * _TILE)) for _ in range(3))
    for index, name in enumerate(FIELDS):
        rng = np.random.default_rng(0x1A0D0000 + index)
        origin = (index % 4 * _TILE, index // 4 * _TILE)
        for image, field in zip(images, _maps(*_paint(name, rng))):
            pixels = np.clip(field + 0.5, 0, 255).astype(np.uint8)
            tile = np.pad(pixels, ((_MARGIN, _MARGIN), (_MARGIN, _MARGIN), (0, 0)), mode='edge')
            image.paste(Image.fromarray(tile), origin)
    return images
