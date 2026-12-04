"""Original warband beard combs in Ranger bind space (+Y up, +Z forward; metres).

The guide coordinates describe *where to part and cut*, not an approximation of
skin depth. Ray hits on the neutral Ranger supply triangles and barycentrics.
The same follicles are then evaluated on the actual selected face's triangles.
All clumps of a style form one skinned primitive; no strands are scene nodes.
"""
from __future__ import annotations

from functools import lru_cache

import numpy as np


_SEED = 37641
GROOM_METADATA = {
    "source": "tools/warband_facial_groom.py; original guides and fibre pigment",
    "fit": "Neutral Ranger triangle barycentrics transferred to each generated face",
    "bind": "metres; +Y up, +Z forward; Head joint",
    "seed": _SEED,
    "maps": "sRGB tintable pigment + coverage (MASK); tangent normal; linear ORM, nonmetal",
}


def _unit(v):
    return v / np.maximum(1e-14, np.linalg.norm(v, axis=-1, keepdims=True))


def _ease(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3.0 - 2.0 * x)


def _jaw_guides(name):
    # An angular chart looks *under* the mentum, not straight through the neck.
    # Lower pitches were placed on radial sections of the real neutral mandible.
    # At the ear, upper and lower rails turn toward one another in front of the tragus.
    az = [0, 6, 12, 16, 20, 27, 38, 49, 58, 65, 71, 74, 78]
    cheek = [23.5, 25, 25.5, 23, 17, 9, 7.5, 5.5, 1, -8, -24, -24, -11]
    under = [48, 48, 47.5, 47, 46, 45, 42, 38, 34, 29, 24, 14, -8]
    if name == "Chinstrap":
        cheek = [30, 30.5, 31.5, 32, 32, 31.5, 30, 25, 19, 9, -13, -16, -9]
        under = [44, 44, 44, 43, 42.5, 41.5, 39, 35, 31, 27, 21, 12, -7]
    elif name == "Stubble":
        under = [45, 45, 44.5, 44, 43, 42, 39.5, 36, 31, 26, 22, 12, -8]

    cols, rows = (105, 19) if name == "Full" else (89, 15)
    s, t = np.meshgrid(np.linspace(-1, 1, cols), np.linspace(0, 1, rows))
    # Comb the cheeks a little forward as they fall, away from the shaved neckline.
    angle = 78 * s - 6.8 * np.sin(np.pi * s) * t
    a = abs(angle)
    high = np.interp(a, az, cheek)
    low = np.interp(a, az, under)
    # Small undulations on the two cut lines, suppressed against the mouth.
    high += .90 * np.sin(24 * s + .5) * _ease((a - 22) / 10) * (1 - abs(s))
    low += .70 * np.sin(41 * s + .7) * (1 - abs(s))
    pitch = np.deg2rad(high + (low - high) * t)
    angle = np.deg2rad(angle)
    direction = np.stack([np.cos(pitch) * np.sin(angle), -np.sin(pitch),
                          np.cos(pitch) * np.cos(angle)], axis=-1)
    origin = np.zeros_like(direction) + [0, 1.643, -.014]

    # Sections swell behind the cheek and return to the skin under the jaw. The
    # front comb falls farther than the side whiskers; the strap stays close cut.
    front = np.cos(angle) ** 2
    envelope = np.maximum(0, np.sin(np.pi * t)) ** .90 * _ease((1 - abs(s)) / .10)
    phase = 14 * s + .31 * np.sin(11 * s - 2 * t) + .16 * np.cos(23 * s + 3 * t)
    lock = .5 + .5 * np.cos(2 * np.pi * phase)
    if name == "Full":
        loft = (.007 + .016 * front) * (.86 + .14 * lock)
        fall = .012 * front * (.75 + .25 * lock)
    elif name == "Chinstrap":
        loft = (.0038 + .0035 * front) * (.88 + .12 * lock)
        fall = .0024 * front
    else:
        loft = .00065 + .00024 * lock
        fall = 0.0
    rise = .00070 + envelope * loft
    drop = envelope * np.sin(t * np.pi / 2) * fall
    uv = np.stack([.02 + .96 * (s + 1) / 2, .02 + .70 * t], axis=-1)
    return origin, direction, rise, drop, uv


def _lip_guides(name, side):
    # Two separate combs, not one horizontal cylinder. The measured midline
    # upper vermilion ends near 1.6302 m; columella begins near 1.6373 m.
    s, t = np.meshgrid(np.linspace(0, 1, 33), np.linspace(0, 1, 8))
    x = .0010 + .034 * s
    keys = [.001, .0035, .008, .013, .018, .024, .029, .032, .035]
    high = np.interp(x, keys, [1.6342, 1.6360, 1.6372, 1.6358, 1.6329,
                               1.6284, 1.6233, 1.6204, 1.6190])
    low = np.interp(x, keys, [1.6328, 1.6316, 1.6313, 1.6292, 1.6266,
                              1.6232, 1.6207, 1.6191, 1.6187])
    # Slight curl and asymmetry at the free tips. The part, mouth and nares do
    # not depend on a painted alpha hole: there is no geometry spanning them.
    y = high + (low - high) * t + side * .00048 * s ** 2
    o = np.stack([side * x, y, np.zeros_like(x)], axis=-1)
    d = np.zeros_like(o)
    d[..., 2] = 1.0
    dome = np.maximum(0, np.sin(t * np.pi)) ** .66 * np.sin(s * np.pi) ** .57
    tuft = .87 + .13 * np.cos(2 * np.pi * (t * 2.25 + .24 * np.sin(5 * s)))
    rise = .00065 + dome * tuft * (.00076 if name == "Stubble" else .0047)
    uv = np.stack([.02 + .96 * s, .78 + .20 * t], axis=-1)
    return o, d, rise, np.zeros_like(x), uv


def _attachments(part, origins, dirs):
    """Farthest outward ray hit, including along the underside (never UV lookup).

    Store the triangle corners, not interpolated world positions. The chin warp
    can move neighbouring source vertices by quite different amounts.
    """
    origin = origins.reshape(-1, 3)
    direction = dirs.reshape(-1, 3)
    triangles = part['indices'].reshape(-1, 3)
    face = part['position'][triangles]
    use = (face[:, :, 1].min(1) < 1.69) & (face[:, :, 1].max(1) > 1.57) & (face[:, :, 2].max(1) > -.018)
    face, triangles = face[use], triangles[use]
    a = face[:, 0]
    b, c = face[:, 1] - a, face[:, 2] - a
    normal = np.cross(b, c)
    area2 = np.sum(normal * normal, axis=1)
    # Dual basis of the triangle plane gives barycentric coordinates directly.
    bu = np.cross(c, normal) / np.maximum(area2[:, None], 1e-30)
    bv = np.cross(normal, b) / np.maximum(area2[:, None], 1e-30)
    corners, weights = [], []
    for start in range(0, len(origin), 32):
        o, d = origin[start:start+32, None, :], direction[start:start+32, None, :]
        denom = np.sum(d * normal, axis=-1)
        delta = o - a
        depth = -np.sum(delta * normal, axis=-1) / np.where(denom > 1e-12, denom, 1.)
        hit = delta + d * depth[..., None]
        u = np.einsum('rti,ti->rt', hit, bu)
        v = np.einsum('rti,ti->rt', hit, bv)
        inside = (denom > 1e-12) & (depth > 0) & (u >= -1e-7) & (v >= -1e-7) & (u + v <= 1 + 1e-7)
        if not inside.any(axis=1).all():
            raise ValueError('Beard guide missed the Ranger jaw or upper lip')
        idx = np.where(inside, depth, -np.inf).argmax(axis=1)
        row = np.arange(len(idx))
        u, v = u[row, idx], v[row, idx]
        corners.append(triangles[idx])
        weights.append(np.stack([1 - u - v, u, v], axis=1))
    return np.concatenate(corners), np.concatenate(weights)


def _grid_indices(shape, reverse):
    grid = np.arange(np.prod(shape)).reshape(shape)
    a, b, c, d = grid[:-1,:-1], grid[1:,:-1], grid[1:,1:], grid[:-1,1:]
    tri = np.stack([a,b,c,a,c,d], axis=-1).reshape(-1, 3)
    return tri[:, ::-1] if reverse else tri


@lru_cache(maxsize=12)
def _combs(head, name):
    guides = []
    if name != 'Moustache':
        guides.append((_jaw_guides(name), False))
    if name != 'Chinstrap':
        for side in (-1, 1):
            guides.append((_lip_guides(name, side), side < 0))
    out = []
    for (origin, direction, rise, drop, uv), reverse in guides:
        corners, weights = _attachments(head.part['head'], origin, direction)
        out.append((corners, weights, rise.ravel(), drop.ravel(), uv.reshape(-1, 2),
                    _grid_indices(rise.shape, reverse)))
    return out


def _normals(pos, tri):
    n = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    out = np.zeros_like(pos)
    for k in range(3):
        np.add.at(out, tri[:, k], n)
    return _unit(out)


def build_beard(head, style, position, builder_type):
    """Return one Builder for a selected neutral-head style and fitted face Nx3."""
    builder = builder_type()
    name = style['name']
    if name == 'None':
        return builder
    if name not in ('Moustache', 'Chinstrap', 'Full', 'Stubble'):
        raise ValueError('Unknown facial groom: ' + name)
    # Smooth support normals across the head atlas's split UV seams. Recompute
    # in the shaped frame; rigidly offsetting along the old chin normals clips.
    skin, inv = np.unique(position, axis=0, return_inverse=True)
    inv = inv.reshape(-1)  # NumPy 2.0.0 kept the reduced axis here.
    skin_n = _normals(skin, inv[head.part['head']['indices'].reshape(-1, 3)])[inv]
    for idx, w, loft, fall, uv, tri in _combs(head, name):
        surface = np.einsum('vki,vk->vi', position[idx], w)
        support = _unit(np.einsum('vki,vk->vi', skin_n[idx], w))
        pos = surface + support * loft[:, None]
        pos[:, 1] -= fall
        base = builder.add(pos, _normals(pos, tri), uv)
        builder.tri.append(tri + base)
    return builder


def _whiskers(u, v, seed):
    """Stipple of clipped whiskers: variable tapered dashes, not uniform noise."""
    rng = np.random.default_rng(seed)
    # Jittered cells keep short fibres apart. Accumulate neighbouring cells too
    # so a stroke straddling one isn't cut into disconnected blocks.
    nx, ny = 103, 29
    ux, vy = u * nx, v * ny
    ix, iy = np.floor(ux).astype(int), np.floor(vy).astype(int)
    idx = np.arange(nx * ny).reshape(ny, nx)
    fx, fy, reach, lean = rng.random((4, nx * ny))
    field = np.zeros_like(u)
    for j in (-1, 0, 1):
        for i in (-1, 0, 1):
            k = idx[(iy + j) % ny, (ix + i) % nx]
            t = (vy - (iy + j + fy[k])) / (.46 + .50 * reach[k])
            x = ux - (ix + i + fx[k]) - t * (.29 * np.sin(6 * u) + .48 * (lean[k] - .5))
            # Wider at the follicle; off-centre ellipses tilt down the growth field.
            width = .28 - .065 * np.clip(t, -1, 1)
            h = 1 - (x / width)**2 - (t / .73)**2
            field = np.maximum(field, _ease(h * 2.3))
    return field


def _fibre_field(across, along, seed):
    """Irregular wavy fibre packets. Across/along follow the sculpt's UV flow."""
    rng = np.random.default_rng(seed)
    broad = 2 * np.pi * (13 * across + .24 * np.sin(12 * across - along * 2.2))
    flow = (across + .0045 * np.sin(broad * .37 + 4 * along)
            + .0025 * np.sin(31 * across + 7 * along))
    # Each fibre has independent pigment, lay and broken ends. A handful of
    # overlapping frequency octaves alone read as regular engraving at portrait scale.
    count = 108
    coord = flow * count
    cell = np.floor(coord).astype(int)
    rng_table = rng.uniform(0, 1, (4, count))
    raised = np.zeros_like(across)
    pigment = np.zeros_like(across)
    for i in (-1, 0, 1):
        k = (cell + i) % count
        spacing, phase, colour, lean = rng_table[:, k]
        dx = coord - (cell + i + .12 + .76 * spacing + .24 * np.sin(5 * along + 6.28 * phase)
                      + (along - .5) * .8 * (lean - .5))
        core = np.exp(-(dx / (.23 + .18 * phase))**2)
        tip = .63 + .37 * np.cos(5 * along + 6.28 * phase)**2
        raised = np.maximum(raised, core * tip)
        pigment += core * tip * (.13 + .15 * colour)
    return raised, np.clip(.69 + .063 * np.cos(broad) + pigment, .6, 1.)


def beard_maps(head, style, size=256):
    """One shared pigment/cutout, +Y tangent normal and linear ORM per style.

    Upper atlas island: comb running cheek → underjaw. Lower island: whiskers
    swept out from the philtrum instead of more vertical grain across the lips.
    """
    name = style['name']
    axis = (np.arange(size) + .5) / size
    x, y = np.meshgrid(axis, axis)
    lip = y > .75
    u = (x - .02) / .96
    v = np.where(lip, (y - .78) / .20, (y - .02) / .70)
    # The moustache grows from its inner upper edge and fans obliquely over
    # each wing: independent fine fibres, rather than mirroring the jaw's rows.
    across = np.where(lip, .105 * (v - .54 * np.sin(u * 2.8)) + .56, u)
    along = np.where(lip, u, v)
    relief, grain = _fibre_field(across, along, _SEED)
    edge = np.minimum(np.minimum(u, 1 - u) * np.where(lip, 6, 26),
                      np.minimum(v, 1 - v) * np.where(lip, 7, 11))
    if name == 'Stubble':
        dots = _whiskers(np.where(lip, v * .13 + .32, u), np.where(lip, u, v), _SEED + 1)
        alpha = dots * _ease(.12 + edge)
        relief = dots * .59
        grain = np.clip(.75 + .22 * grain - .12 * dots, 0, 1)
    else:
        # Opaque underneath, broken overlapping tips at the cut edge. Do not
        # blend whole shells; MASK keeps depth and sorting deterministic.
        alpha = _ease(edge + 1.07 * relief - .15)
    rgb = np.clip(grain[..., None] * [1., .990, .977], 0, 1)
    dy, dx = np.gradient(relief)
    n = _unit(np.stack([-dx * .72, -dy * .72, np.ones_like(x)], axis=-1)) * .5 + .5
    orm = np.stack([np.ones_like(x), .92 - .14 * relief, np.zeros_like(x)], axis=-1)
    return np.dstack([rgb, alpha]), n, orm
