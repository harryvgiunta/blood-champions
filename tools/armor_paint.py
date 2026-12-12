"""Ranger armour swatches. One repeat is 320 mm square, or 240 x 32 mm for trim."""

from __future__ import annotations

from collections.abc import Iterator

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter, map_coordinates, maximum_filter
from scipy.spatial import cKDTree

if __package__:
    from .weapon_paint import _TAU, _maps, _mix, _noise, _smooth
else:
    from weapon_paint import _TAU, _maps, _mix, _noise, _smooth


_SIZE = 1024
_U = (np.arange(_SIZE, dtype=np.float32)[None, :] + 0.5) / _SIZE
_V = _U.T


def _grain(rng, x, y):
    return _noise(rng, x, y, _U, _V)


def _wash(rng, x, y):
    return (_grain(rng, x, y) + 0.52 * _grain(rng, 3 * x, 3 * y)
            + 0.26 * _grain(rng, 8 * x, 8 * y))


def _scuffs(rng, count):
    # Broken groups of parallel scratches as a burr skips across the surface.
    pad = 96
    marks = Image.new('L', (_SIZE + 2 * pad,) * 2)
    draw = ImageDraw.Draw(marks)
    for _ in range(count):
        a = rng.uniform(0, np.pi)
        dx, dy = np.cos(a), np.sin(a)
        x, y = rng.uniform(0, _SIZE, 2) + pad
        for _ in range(rng.integers(1, 5)):
            length = rng.uniform(6, 70)
            offset = rng.normal(0, 3)
            u, v = x + dy * offset, y - dx * offset
            ink = int(rng.uniform(70, 255))
            for t in np.arange(-length, length, 4):
                if rng.random() < 0.12:
                    continue
                p, q = u + t * dx, v + t * dy
                draw.line((p, q, p + 4 * dx, q + 4 * dy), int(ink * (1 - (t / length) ** 2)))
    pixels = np.array(marks)
    for view in (pixels, pixels.T):
        for src, dst in ((0, _SIZE), (_SIZE + pad, pad)):
            edge = view[dst:dst + pad]
            np.maximum(edge, view[src:src + pad], out=edge)
    return gaussian_filter(pixels[pad:-pad, pad:-pad].astype(np.float32) / 255, 0.55, mode='wrap')


# Half-patterns on a 256-unit diamond. Each row is a pen width (zero fills),
# start point, then cubic knots with their two handles. Mirror down the stem.
_FLAME = (
    (3, (0, 4), (24, 65, 86, 83, 111, 128), (78, 176, 19, 201, 0, 252)),
    (0, (0, 26), (4, 54, 35, 70, 22, 98), (22, 80, 12, 75, 9, 74),
     (19, 99, 6, 100, 0, 119)),
    (0, (0, 140), (9, 115, 51, 100, 33, 76), (67, 101, 21, 119, 20, 140),
     (34, 100, 92, 106, 85, 137), (78, 165, 44, 147, 59, 131),
     (74, 121, 77, 143, 65, 140), (75, 153, 89, 126, 68, 121),
     (41, 115, 27, 146, 28, 161), (16, 155, 9, 152, 0, 152)),
    (0, (0, 160), (24, 158, 37, 185, 58, 158), (56, 176, 28, 190, 17, 180),
     (26, 192, 4, 202, 0, 227)),
    (3, (5, 171), (7, 176, 8, 182, 5, 190)),
    (0, (42, 151), (29, 146, 38, 132, 47, 130), (41, 136, 48, 144, 42, 151)),
    (0, (92, 128), (96, 126, 98, 123, 99, 121), (106, 128, 102, 129, 99, 135)),
)

_BRIAR = (
    (4, (0, 229), (4, 177, 84, 172, 81, 124), (80, 81, 21, 92, 33, 126),
     (43, 151, 72, 127, 55, 117)),
    (0, (56, 114), (39, 111, 39, 133, 54, 130), (48, 123, 62, 122, 56, 114)),
    (0, (80, 137), (84, 99, 52, 89, 49, 65), (69, 92, 86, 86, 92, 119),
     (94, 115, 94, 112, 94, 109), (100, 127, 96, 143, 70, 158)),
    (0, (58, 174), (67, 151, 49, 146, 29, 141), (37, 148, 39, 153, 36, 165),
     (34, 143, 12, 142, 24, 112), (0, 144, 22, 158, 10, 186),
     (23, 176, 33, 178, 42, 168), (44, 164, 46, 161, 44, 155),
     (56, 163, 41, 176, 31, 182)),
    (3, (0, 108), (4, 89, 25, 86, 38, 86), (22, 79, 5, 62, 0, 35)),
    (0, (0, 66), (1, 72, 7, 80, 13, 81), (8, 83, 3, 86, 0, 91)),
    (3, (0, 243), (6, 213, 50, 192, 60, 179)),
)

_SPUR = (
    (2, (0, 194), (18, 170, 52, 158, 82, 112)),
    (2, (0, 179), (23, 147, 45, 150, 61, 126)),
    (0, (0, 49), (2, 101, 6, 114, 17, 122), (7, 124, 2, 137, 0, 159)),
    (2, (9, 151), (28, 112, 37, 128, 42, 103)),
)


def _ornament(pattern, repeat, u, v):
    """Signed distance in texels to a half-drop repeat, distorted after carving."""
    tile = Image.new('1', (512, 512))
    draw = ImageDraw.Draw(tile)
    t = np.linspace(0, 1, 25)[:, None]
    basis = np.hstack(((1 - t)**3, 3 * t * (1 - t)**2, 3 * t**2 * (1 - t), t**3))
    for width, start, *knots in pattern:
        path = []
        for knot in knots:
            path.extend(basis @ np.reshape((*start, *knot), (4, 2)))
            start = knot[-2:]
        for ox, oy in ((0, 0), (0, 512), (512, 0), (512, 512), (256, 256)):
            # One point-up diamond centred on the tile, the other at the corners.
            for sign in (-1, 1):
                points = [(round(ox + sign * x * 2), round(oy + (y - 128) * 2)) for x, y in path]
                if width:
                    draw.line(points, 1, width=2 * width, joint='curve')
                else:
                    draw.polygon(points, 1)
    mask = np.pad(np.asarray(tile), 80, mode='wrap')
    field = distance_transform_edt(~mask) - distance_transform_edt(mask)
    field = field[80:-80, 80:-80].astype(np.float32) * (_SIZE / (512 * repeat))
    return map_coordinates(field, (v * (512 * repeat), u * (512 * repeat)), order=1, mode='grid-wrap')


def _cloth(rng):
    dye = _wash(rng, 6, 5)
    u = _U + 0.0037 * dye + 0.0006 * _grain(rng, 31, 25)
    v = _V + 0.0041 * _wash(rng, 4, 8) + 0.0007 * _grain(rng, 26, 30)
    d = _ornament(_FLAME, 4, u, v)
    satin = _smooth(0.95, -0.95, d)
    welt = _smooth(2.4, 0.1, abs(d - 3.6))
    # Warp-faced twill switches to a long weft float in the figure.
    a, b = u * 288, v * 260
    twill = np.cos((_TAU / 4) * (a - b))
    over = _smooth(-0.55, 0.36, twill + 0.30 - 0.9 * satin)
    warp, weft = np.cos(_TAU * a), np.cos(_TAU * b)
    weave = over * warp + (1 - over) * weft
    yarn = over * _noise(rng, 309, 14, u, _V) + (1 - over) * _noise(rng, 15, 301, _U, v)
    lint = _smooth(0.71, 1.12, yarn + 0.32 * _grain(rng, 490, 512) + 0.17 * dye)
    color = _mix((104, 18, 30), (148, 36, 37), np.clip(0.38 + 0.34 * dye + 0.39 * satin, 0, 1))
    color += (3.5 * weave + 4 * yarn + 1.7 * twill + 16 * lint - 5 * welt)[..., None]
    height = (0.35 * dye + 0.19 * weave + 0.08 * twill + 0.11 * yarn + 0.16 * lint
              + 0.39 * _smooth(2.5, -1, d) - 0.14 * welt)
    gap = (1 - warp) * (1 - weft) * 0.25
    rough = 0.78 - 0.13 * satin + 0.04 * yarn + 0.10 * lint + 0.05 * gap
    return _maps(color, height, rough, 0.14 * gap + 0.06 * welt)


def _pebbles(rng, u, v, grain):
    # Irregular pebbles with softer, stretched shoulders along the pull of the hide.
    sites = rng.random((13000, 2)) * (94, 129)
    points = np.stack(((u * 94 + grain * 0.12) % 94, (v * 129 + grain * 0.14) % 129), -1)
    dist = cKDTree(sites, boxsize=(94, 129)).query(points, k=2)[0].astype(np.float32)
    seam = _smooth(0.23, 0, dist[..., 1] - dist[..., 0])
    return _smooth(0.82, 0, dist[..., 0]) - 0.45 * seam, seam


def _leather(rng):
    stain = _wash(rng, 5, 6)
    fold = _wash(rng, 9, 18)
    u = _U + 0.002 * _wash(rng, 14, 17)
    v = _V + 0.002 * fold
    d = _ornament(_BRIAR, 3, u, v)
    stamp = _smooth(3, -1, d)
    bevel = _smooth(4.6, 0.0, abs(d + 0.3))
    rim = _smooth(3.8, 0, abs(d - 5))
    grain = _grain(rng, 173, 216)
    pebble, seam = _pebbles(rng, u, v, grain)
    flex = _smooth(0.12, 0, abs(fold + 0.06 * grain)) * _smooth(-0.34, 0.78, stain)
    pores = _smooth(0.69, 1.05, _grain(rng, 440, 366) + 0.27 * grain)
    scratches = _scuffs(rng, 58)
    faded = np.clip(0.42 + 0.29 * stain + 0.13 * pebble + 0.19 * rim + 0.5 * scratches, 0, 1)
    color = _mix((88, 39, 23), (166, 97, 52), faded)
    color += (5 * grain - 15 * pores - 8 * flex - 5 * seam)[..., None]
    color = _mix(color, (50, 19, 15), 0.41 * stamp + 0.34 * bevel)
    height = (0.58 * stain + 0.36 * abs(fold) + (0.53 * pebble + 0.13 * grain) * (1 - 0.66 * stamp)
              - 0.37 * pores - 0.39 * flex - 0.25 * scratches - 1.26 * stamp - 0.91 * bevel + 0.41 * rim)
    rough = 0.53 - 0.09 * pebble - 0.06 * faded + 0.13 * pores + 0.16 * scratches + 0.12 * stamp
    return _maps(color, height, rough, 0.07 * seam + 0.08 * flex + 0.11 * pores + 0.22 * bevel)


def _metal(rng, brass):
    roll = _wash(rng, 6, 4)
    hammer = _wash(rng, 21, 24)
    u = _U + 0.0016 * roll + 0.0007 * hammer
    v = _V + 0.001 * _grain(rng, 9, 11)
    brush = _noise(rng, 384, 9, u, _V) + 0.53 * _noise(rng, 178, 5, u + 0.01 * roll, _V)
    grit = _grain(rng, 336, 341)
    pits = _smooth(0.84, 1.26, grit + 0.25 * hammer)
    score = _scuffs(rng, 95 if brass else 147)
    height = (0.95 * roll + 0.37 * hammer + 0.063 * brush + 0.04 * grit
              - 0.52 * score - 0.29 * pits)
    variation = 7 * roll + 6 * hammer + 4 * brush + 2 * grit + 36 * score - 15 * pits
    rough = 0.284 - 0.042 * roll + 0.052 * hammer - 0.036 * brush + 0.20 * score + 0.14 * pits
    if brass:
        d = _ornament(_BRIAR, 6, u, v)
        cut = _smooth(1.6, -1.1, d)
        lip = _smooth(2.3, 0, abs(d - 2.5))
        tarnish = _smooth(-0.15, 1.24, 0.54 * roll + hammer + 0.36 * grit + 0.66 * cut)
        bloom = _smooth(0.56, 1.28, cut * tarnish + 0.38 * grit + 0.35 * pits)
        color = _mix((220, 168, 79), (251, 210, 127), lip)
        color += variation[..., None]
        color = _mix(color, (101, 51, 24), 0.52 * cut + 0.39 * tarnish)
        color = _mix(color, (46, 94, 80), 0.86 * bloom)
        height += 0.34 * lip - 0.99 * cut + 0.12 * bloom
        rough += 0.025 + 0.12 * tarnish + 0.23 * bloom - 0.06 * lip
        oxide = 0.09 * tarnish + 0.19 * cut + 0.71 * bloom
    else:
        d = _ornament(_SPUR, 3, u, v)
        cut = _smooth(1.5, -1.1, d) * _smooth(-1.2, -0.08, hammer + 0.24 * grit)
        color = _mix((182, 199, 219), (114, 140, 166), 0.49 * cut)
        color += variation[..., None]
        height -= 0.51 * cut
        rough += 0.13 * cut
        oxide = 0.16 * cut + 0.27 * pits
    return _maps(color, height, rough, 0.15 * cut + 0.08 * pits, 1 - oxide)


def _links(rng):
    """Project round wire on tilted circles, depth-testing the two crossings separately."""
    # Each link threads two in each adjacent row. A row tips towards us at
    # the top and its neighbours at the bottom, reversing which arc is near.
    cols, rows = 16, 50
    depth = np.full((_SIZE, _SIZE), -32, np.float32)
    polish = np.zeros_like(depth)
    side = np.ones_like(depth)
    nx = np.zeros_like(depth)
    ny = np.zeros_like(depth)
    x = np.arange(-33, 34, dtype=np.int32)[None, :]
    y = np.arange(-28, 29, dtype=np.int32)[:, None]
    for j in range(rows):
        for i in range(cols):
            cx = (i + 0.5 * (j % 2)) * (_SIZE / cols) + rng.uniform(-0.72, 0.72)
            cy = j * (_SIZE / rows) + rng.uniform(-0.8, 0.8)
            dx = x.astype(np.float32) + (round(cx) + 0.5 - cx)
            dy = y.astype(np.float32) + (round(cy) + 0.5 - cy)
            r = rng.uniform(26.25, 27.05)
            wire = rng.uniform(4.12, 4.65)
            tilt = (-1 if j % 2 else 1) * rng.uniform(0.61, 0.70)
            c, s = np.cos(tilt).item(), np.sin(tilt).item()
            # Nearest centreline point on the projected ellipse. One Newton
            # correction to the radial angle is enough across the narrow wire.
            angle = np.arctan2(dy, c * dx)
            u, v = np.cos(angle), np.sin(angle)
            angle -= (dx * v - c * dy * u - r * s * s * u * v) / (r * (1 - s * s * u * u))
            u, v = np.cos(angle), np.sin(angle)
            inv = 1 / np.sqrt(v * v + (c * u)**2)
            radial = ((dx - r * u) * c * u + (dy - r * c * v) * v) * inv / wire
            hit = abs(radial) < 1
            iy, ix = np.nonzero(hit)
            target = ((iy + round(cy) - 28) % _SIZE, (ix + round(cx) - 33) % _SIZE)
            radial, u, v, inv = radial[hit], u[hit], v[hit], inv[hit]
            crown = np.sqrt(1 - radial * radial)
            z = r * s * v + wire * crown * inv
            front = z > depth[target]
            visible = target[0][front], target[1][front]
            depth[visible] = z[front]
            # Resolve the cylindrical normal in radial and view-facing axes
            # before compositing, never differentiate across a crossing.
            along = s * u * crown
            nx[visible] = ((c * u * radial + v * along) * inv)[front]
            ny[visible] = ((c * u * along - v * radial) * inv)[front]
            side[visible] = abs(radial[front])
            polish[visible] = rng.uniform(-0.11, 0.11)
    return depth, polish, side, nx, ny


def _mail(rng):
    depth, polish, side, nx, ny = _links(rng)
    link = (depth > -32).astype(np.float32)
    scale = _wash(rng, 37, 42)
    flake = _grain(rng, 360, 320)
    # Curved faces rub clean, the backs of the links retain their bluing.
    back = _smooth(7, -14, depth)
    contact = _smooth(4, 14, maximum_filter(depth, 7, mode='wrap') - depth)
    rub = np.clip(1 - 0.41 * back - 0.63 * side**2 - 0.42 * contact
                  + polish + 0.14 * scale + 0.08 * flake, 0, 1)
    color = _mix((45, 51, 64), (186, 198, 210), rub)
    color = _mix((16, 16, 22), color, link)
    cavity = link * (1 - 0.29 * back - 0.24 * side**3 - 0.27 * contact)
    rough = 0.84 - link * (0.28 + 0.25 * rub - 0.055 * flake)
    metal = link * (0.74 + 0.26 * rub)
    orm = 255 * np.stack((0.20 + 0.8 * cavity, rough, metal), -1)
    # Gentle drape, evaluated across the torus after the depth pass. Bilinear
    # sampling with a small footprint softens stair-steps on the wire edges.
    u = _U * _SIZE - 0.5 + 3.8 * _wash(rng, 6, 7)
    v = _V * _SIZE - 0.5 + 4.2 * _wash(rng, 7, 6)
    coords = np.stack((v, u))

    def drape(field):
        return map_coordinates(gaussian_filter(field, 0.42, mode='wrap'), coords, order=1, mode='grid-wrap')

    for data in (color, orm):
        for channel in data.transpose(2, 0, 1):
            channel[:] = drape(channel)
    nx, ny = drape(nx), drape(ny)
    nz = np.sqrt(np.maximum(0, 1 - nx**2 - ny**2))
    return color, orm, 127.5 * (1 + np.stack((nx, ny, nz), -1))


def _trim(rng):
    """Split gold braid over oxblood velvet, garnets set in lozenge bezels."""
    x = _U * _SIZE
    y = np.arange(128, dtype=np.float32)[:, None] - 63.5
    v = y / 128
    grain = _noise(rng, 396, 52, _U, v)
    age = _noise(rng, 45, 6, _U, v) + 0.54 * grain
    weave = np.sin(_TAU * (328 * _U + 31 * v))
    # Double outer rule, with a twisted cord between its wires.
    edge = abs(y)
    twist = np.cos(_TAU * (112 * _U + edge / 11))
    cord = _smooth(4.0, 2.5, abs(edge - 50.5))
    fillet = _smooth(1.85, 0.65, abs(abs(edge - 50.5) - 5.5))
    gold = fillet + cord
    relief = 1.3 * fillet + cord * (1.7 + 0.35 * twist)
    burnish = fillet + cord * (0.53 + 0.30 * twist)
    # The two ribbons exchange top and bottom at every crossing. Keep each
    # underpass intact until covered by the raised band and its dark piping.
    phase = _TAU * 4 * _U
    wave = np.sin(phase)
    slope = 32 * (_TAU / 256) * np.cos(phase)
    for layer in (-1, 1):
        sign = layer * np.sign(slope)
        d = abs(y - sign * 32 * wave) / np.sqrt(1 + slope * slope)
        band = _smooth(9.6, 8.1, d)
        lip = _smooth(2.1, 0.7, abs(d - 7.4))
        rib = _smooth(5.3, 3.3, d)
        lift = 0.5 + 0.5 * sign * np.cos(phase)
        stitch = np.sin(_TAU * (176 * _U + sign * y / 10))
        cover = _smooth(12.5, 10.1, d)
        gold = gold * (1 - cover) + band
        burnish = burnish * (1 - cover) + band * (0.15 + 0.68 * lip + rib * (0.48 + 0.14 * stitch))
        relief = relief * (1 - cover) + band * (1.4 + lip + 0.8 * rib + 1.4 * lift + 0.12 * stitch)
    # Garnet centres, little scalloped prongs, pearl wire to either side.
    dx = abs(x % 128 - 64)
    diamond = 0.61 * dx + abs(y)
    setting = _smooth(19, 17, diamond)
    beads = _smooth(4.4, 3, np.hypot(dx - 35, y))
    prongs = _smooth(3.6, 2.2, np.hypot(dx - 15, abs(y) - 8))
    gold = np.maximum(gold, setting + beads)
    burnish += setting * _smooth(4, 1, abs(diamond - 16)) + 0.86 * (beads + prongs)
    relief += setting * 1.9 + 1.1 * _smooth(3.5, 0, abs(diamond - 16)) + 2.2 * beads + 1.2 * prongs
    gem = _smooth(12.7, 11.3, diamond)
    table = _smooth(7, 5, diamond)
    relief += gem * (0.6 + np.clip((12 - diamond) * 0.55, 0, 3.4))
    color = _mix((109, 55, 18), (255, 213, 112), np.clip(0.22 + 0.82 * burnish - 0.17 * age, 0, 1))
    ground = np.array([36, 13, 23], np.float32) + (5 * age + 4 * weave)[..., None]
    color = _mix(ground, color, gold)
    color = _mix(color, _mix((115, 9, 32), (231, 34, 45), 0.86 * table + 0.12 * age), gem)
    height = relief + 0.095 * grain + 0.13 * weave * (1 - gold)
    rough = 0.81 - 0.46 * gold - 0.094 * burnish + 0.06 * age - 0.16 * gem
    cavity = 0.21 * _smooth(1.4, 0, relief) + 0.15 * gold * (1 - burnish) * (1 - gem)
    return _maps(color, height, rough, cavity, gold * (1 - gem))


def _images(fields):
    color, orm, normal = fields
    return tuple(Image.fromarray(np.clip(field + 0.5, 0, 255).astype(np.uint8))
                 for field in (color, normal, orm))


def maps() -> Iterator[tuple[str, Image.Image, Image.Image, Image.Image]]:
    """Yield name, sRGB pigment, OpenGL tangent normal and linear glTF ORM."""
    recipes = (('cloth', _cloth), ('leather', _leather), ('mail', _mail),
               ('plate', lambda rng: _metal(rng, brass=False)),
               ('brass', lambda rng: _metal(rng, brass=True)), ('trim', _trim))
    for index, (key, paint) in enumerate(recipes):
        rng = np.random.default_rng(0xB10D0000 + index)
        yield key, *_images(paint(rng))
