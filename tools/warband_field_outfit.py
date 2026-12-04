"""Paint the traveller on the shipped Naked set, in bind-space metres (+Z front).

The two garments have independently packed UV islands. Build a position field
per triangle, so a fold, shoulder facing or cuff continues around its seams.
The body uses the original hand-painted skin underneath a pair of soft puttees.
No light direction, random numbers, extra geometry or runtime projection.
"""

import numpy as np


TAU = 2 * np.pi


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def band(x, radius, feather=.0015):
    return 1 - smooth(radius - feather, radius + feather, np.abs(x))


def dye(paint, mask, rgb):
    return paint + np.asarray(mask)[..., None] * (np.asarray(rgb) - paint)


def stitch(t):
    return smooth(-.58, -.12, np.cos(t * TAU))


def shirt_paint(x, y, z):
    ax = np.abs(x)
    # A front and back shoulder yoke over a lighter central linen panel. Two
    # curved princess seams follow the waist rather than cutting straight down.
    facing = y - (1.335 + .38 * ax + .025 * np.cos(x * 14))
    side = ax - (.111 + .026 * np.sin((y - 1.12) * 9))
    c = dye(np.array([.86, .87, .77]), smooth(-.006, .006, side), [.51, .57, .55])
    c = dye(c, band(side + .002, .003), [.94, .84, .63])
    c = dye(c, smooth(-.002, .002, facing), [.46, .54, .51])
    c = dye(c, band(facing, .008), [.81, .68, .48])
    c = dye(c, band(facing, .0018) * stitch(x / .011), [.99, .93, .73])
    # Double-fold sleeve binding, readable even edge-on.
    cuff = ax - (.269 + .065 * (y - 1.42))
    c = dye(c, smooth(-.002, .002, cuff), [.83, .74, .54])
    c = dye(c, band(cuff - .007, .0025) + band(cuff - .029, .0025), [.37, .38, .31])
    # A short V-opening faced in dark cloth; flax cord crosses from the eyelets.
    front = smooth(.005, .055, z)
    neck = ax - np.clip(.022 + .39 * (y - 1.312), .0, .085)
    opening = front * smooth(1.307, 1.314, y)
    c = dye(c, opening * (1 - smooth(.004, .009, neck)), [.33, .32, .27])
    c = dye(c, opening * band(neck - .008, .005), [.81, .71, .52])
    for base, width in ((1.319, .025), (1.348, .033), (1.378, .04), (1.408, .048)):
        span = front * (1 - smooth(width, width + .003, ax))
        lace = np.minimum(abs(y - base - .013 - x * .013 / width),
                          abs(y - base - .013 + x * .013 / width))
        c = dye(c, span * band(lace, .004), [.32, .27, .21])
        c = dye(c, span * band(lace - .001, .0022), [1, .91, .68])
    # Soft woven carrying sash. One circuit comes over the left shoulder,
    # down both faces and disappears into the waist fold on the opposite hip.
    sling = x - (.585 * (y - 1.045) - .164)
    c = dye(c, band(sling, .035), [.31, .31, .28])
    c = dye(c, band(sling, .030), [.83, .62, .39])
    c = dye(c, band(abs(sling) - .022, .0023), [1, .85, .58])
    # A herringbone selvedge and braided hems; the broad bands, not the fine
    # stitches, carry the design at player-camera scale.
    c = dye(c, band(np.sin(y * 156 + abs(sling) * 97), .17, .08) * band(sling, .015) * .35,
            [.47, .37, .26])
    hem = y - .962 - .027 * np.cos(x * 11)
    c = dye(c, band(hem, .014), [.40, .43, .37])
    c = dye(c, band(hem - .005, .0025), [.89, .78, .58])
    waist = y - 1.077 + .075 * x + .008 * np.sin(z * 17)
    c = dye(c, band(waist, .034), [.35, .31, .27])
    c = dye(c, band(waist, .027), [.65, .47, .32])
    c = dye(c, band(abs(waist) - .020, .0017) * stitch((x + z) / .015), [.94, .77, .50])
    # Folded keeper tab on the rear hip and a small stitched loop on the front.
    tab = x + .065 - .14 * waist
    c = dye(c, band(tab, .019) * band(waist, .038), [.36, .32, .27])
    c = dye(c, band(tab, .013) * band(waist, .033), [.87, .66, .41])
    return c


def shorts_paint(x, y, z):
    ax = abs(x)
    # Saddle seat, cutaway hip pockets and bound knee-length hems. Continuous
    # outer gusset means the breeches read from the rear as well as the front.
    side = ax - (.147 - .020 * np.cos((y - .65) * 14))
    c = dye(np.array([.83, .85, .78]), smooth(-.0015, .0015, side), [.52, .57, .55])
    c = dye(c, band(side + .003, .003), [.96, .83, .63])
    pocket = y - .829 - .49 * ax + .055 * z
    c = dye(c, smooth(-.003, .003, pocket), [.68, .65, .55])
    c = dye(c, band(pocket, .008), [.45, .43, .36])
    c = dye(c, band(pocket + .006, .0018) * stitch((x + z) / .013), [.98, .90, .69])
    hem = y - .697 + .105 * ax - .048 * z
    c = dye(c, (1 - smooth(-.001, .001, hem)), [.63, .57, .45])
    c = dye(c, band(hem, .005), [.92, .80, .58])
    c = dye(c, band(hem + .014, .0022), [.38, .39, .35])
    return c


def skin_paint(x, y, z, src):
    # Pigment at exposed joints and across the backs of the hands. Preserve
    # authored nails, knuckles and all native skin normal/roughness maps.
    ax = abs(x)
    joints = (np.exp(-((ax - .50) / .075) ** 2) * smooth(1.28, 1.37, y)
              + .68 * smooth(.69, .78, ax) + .8 * np.exp(-((y - .50) / .07) ** 2))
    c = src * (1 - np.minimum(joints, 1)[:, None] * np.array([.035, .105, .12]))
    # Soft half-hose in worn blue-grey wool; three overlapping windings above
    # the ankle, not tall boots. Stop clear of both the ankle split and knee.
    angle = np.arctan2(ax - .127, z + .075)
    top = .429 + .009 * np.cos(angle + .6)
    bottom = .159 + .007 * np.cos(angle - .3)
    hose = smooth(bottom - .002, bottom + .002, y) * (1 - smooth(top - .002, top + .002, y))
    phase = (y - bottom) / .058 - .25 * np.sin(angle)
    fold = (1 - np.cos(TAU * phase)) / 2
    yarn = (.012 * np.cos(172 * y - 13 * angle) + .025 * np.cos(5 * angle + 12 * y))
    wool = np.array([.39, .48, .52]) + (yarn + .072 * fold)[:, None]
    wool = dye(wool, band(np.sin(np.pi * phase), .14, .04), [.30, .35, .37])
    wool = dye(wool, band(y - top + .021, .012), [.75, .69, .56])
    wool = dye(wool, band(y - bottom - .012, .005), [.76, .70, .56])
    c = dye(c, hose, wool)
    # Single off-white wrap at each wrist; neither fingers nor palms are covered.
    wrist = ax + .12 * (y - 1.42) - .63
    wrap = smooth(-.008, -.006, wrist) * (1 - smooth(.048, .050, wrist))
    linen = dye(np.array([.84, .81, .70]), band(wrist - .014 - z * .12, .0034), [.48, .50, .44])
    return dye(c, wrap, linen)


def raster(doc, blob, accessor, material, size):
    """Inverse-map texel centres to actual glTF POSITION through TEXCOORD_0."""
    points = np.zeros((size, size, 3), np.float32)
    covered = np.zeros((size, size), bool)
    for mesh in doc['meshes']:
        for prim in mesh['primitives']:
            if doc['materials'][prim['material']]['name'] != material:
                continue
            at = prim['attributes']
            p = accessor(doc, blob, at['POSITION'])
            uv = accessor(doc, blob, at['TEXCOORD_0']) * size - .5
            for tri in accessor(doc, blob, prim['indices']).reshape(-1, 3):
                a, b, c = uv[tri]
                lo = np.maximum(np.ceil(np.minimum(np.minimum(a, b), c)), 0).astype(int)
                hi = np.minimum(np.floor(np.maximum(np.maximum(a, b), c)), size - 1).astype(int)
                e, f = b - a, c - a
                det = e[0] * f[1] - e[1] * f[0]
                if abs(det) < 1e-6 or np.any(hi < lo):
                    continue
                vs, us = slice(lo[1], hi[1] + 1), slice(lo[0], hi[0] + 1)
                v, u = np.ogrid[vs, us]
                s = ((u - a[0]) * f[1] - (v - a[1]) * f[0]) / det
                t = ((v - a[1]) * e[0] - (u - a[0]) * e[1]) / det
                hit = (s >= 0) & (t >= 0) & (s + t <= 1)
                pa, pb, pc = p[tri]
                points[vs, us][hit] = pa + s[hit, None] * (pb - pa) + t[hit, None] * (pc - pa)
                covered[vs, us] |= hit
    if not covered.any():
        raise ValueError('Missing UV surface: ' + material)
    return points, covered


def gutter(image, filled, count):
    """Grow each chart's *edge colour*, not black, into the mip gutters."""
    for _ in range(count):
        old = filled.copy()
        for axis, delta in ((0, -1), (1, -1), (0, 1), (1, 1)):
            dst = (~filled) & np.roll(old, delta, axis)
            v, u = np.nonzero(dst)
            image[v, u] = image[(v - delta * (axis == 0)) % image.shape[0],
                                (u - delta * (axis == 1)) % image.shape[1]]
            filled[dst] = True


def field_maps(doc, blob, accessor, skin, shirt, shorts):
    # The face is another part of the SAME atlas. Blush on cheekbones and nose,
    # warm temples, less chalk in the mids; lips and eyelids remain authored.
    v, u = np.ogrid[:skin.shape[0], :skin.shape[1]]
    u, v = u / skin.shape[1], v / skin.shape[0]
    cheek = np.exp(-((abs(u - .187) - .069) / .031) ** 2 - ((v - .218) / .031) ** 2)
    nose = np.exp(-((u - .187) / .017) ** 2 - ((v - .229) / .024) ** 2)
    skin = (skin ** 1.13) * np.array([.97, .90, .835])
    skin *= 1 - (cheek * .75 + nose * .60)[..., None] * np.array([.016, .12, .115])
    for material, atlas, design in (('Naked_Shirt', shirt, shirt_paint),
                                    ('Naked_Shorts', shorts, shorts_paint),
                                    ('Naked_Skin', skin, skin_paint)):
        points, covered = raster(doc, blob, accessor, material, atlas.shape[0])
        x, y, z = points[covered].T
        if material == 'Naked_Skin':
            atlas[covered] = design(x, y, z, atlas[covered])
            # Preserve the other skin charts (head, nails, submeshes).
        else:
            # Keep the artist's linen slubs and twill in the dye. Moderate their
            # contrast so small black island gutters do not outline the seams.
            fibre = .79 + .21 * atlas[covered].mean(axis=-1)
            atlas[covered] = design(x, y, z) * fibre[:, None]
            gutter(atlas, covered, 12)
    return skin, shirt, shorts


def cut_hair(size=256):
    """Continuous swept locks. Short cuts wrap U around the crown and repeat V;
    the afro's rings run from crown (V=0) to nape (V=1). Tile both directions."""
    v, u = (np.indices((size, size)) + .5) * TAU / size
    sweep = u + .090 * np.sin(v + 2 * u) + .035 * np.sin(2 * v - u)
    locks = (.105 * np.cos(6 * sweep) + .046 * np.cos(13 * sweep + .5)
             + .018 * np.cos(29 * sweep - .8) + .035 * np.cos(v - 2 * u))
    return np.clip(np.array([.80, .78, .75]) + locks[..., None], 0, 1)
