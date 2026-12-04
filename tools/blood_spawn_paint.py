"""Blood Spawn shared sRGB pigment atlas. Usage: python tools/blood_spawn_paint.py OUT_DIR

In Godot/glTF texture coordinates V=0 (PNG top) is the root, V=1 the tip.
Each strip wraps circumferentially *within* its own inset UV rectangle; keep
island UVs eight texels inside all edges when packing the meshes. No lighting,
normal, emission or volatility mask is encoded here.
"""
from pathlib import Path
import argparse
import math

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


SIZE = (1024, 512)
EDGES = (0, 512, 717, 896, 1024)
GUTTER = 8
SEED = 0xB10D


def _soft(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def _mix(a, b, weight):
    t = np.clip(weight, 0, 1)[..., None]
    return (1 - t) * np.asarray(a) + t * np.asarray(b)


def _noise(u, v, cols, rows, rng):
    """Smooth wrapped dye field. Domain distortion preserves its U seam."""
    lattice = rng.uniform(-1, 1, (rows, cols)).astype(np.float32)
    x, y = u * cols, v * rows
    i, j = np.floor(x).astype(int), np.floor(y).astype(int)
    s, t = x - i, y - j
    s, t = s * s * (3 - 2 * s), t * t * (3 - 2 * t)
    i, k = i % cols, (i + 1) % cols
    j, l = j % rows, (j + 1) % rows
    return ((1 - t) * ((1 - s) * lattice[j, i] + s * lattice[j, k])
            + t * ((1 - s) * lattice[l, i] + s * lattice[l, k]))


def _veins(width, height, rng, trees):
    """Tapered, bifurcating subcutaneous trees, rising from the lesion beds.

    Paint in pixel space so branch angles and calibres aren't stretched on the
    narrow mouth/sac charts. Oversampling also preserves their hairline ends.
    """
    ss = 3
    canvas = Image.new('L', (width * ss, height * ss))
    ink = ImageDraw.Draw(canvas)

    def shoot(x, y, theta, length, gauge, depth):
        bend = rng.uniform(-0.8, 0.8)
        phase = rng.uniform(0, math.tau)
        fork_at = int(rng.integers(6, 11))
        for i in range(17):
            t = (i + 0.5) / 17
            a = theta + bend * t + 0.34 * math.sin(5.8 * t + phase)
            xx = x + math.cos(a) * length / 17
            yy = y + math.sin(a) * length / 17
            stroke = max(1, round(ss * gauge * (1 - 0.73 * t)))
            # The wrapped copies preserve a branch crossing the uv seam.
            base = math.floor(x / (width - 1)) * (width - 1)
            for off in (1 - width, 0, width - 1):
                shift = off - base
                ink.line(((x + shift) * ss, y * ss, (xx + shift) * ss, yy * ss),
                         fill=255, width=stroke)
            if depth and i in (fork_at, 14):
                side = (1 if i == fork_at else -1) * rng.uniform(0.38, 0.95)
                shoot(xx, yy, a + side, length * rng.uniform(0.40, 0.65),
                      gauge * 0.53, depth - 1)
            x, y = xx, yy

    for u, v, a, reach, gauge in trees:
        shoot(u * (width - 1), v * (height - 1), a, reach, gauge, 2)
    mask = canvas.resize((width, height), Image.Resampling.LANCZOS)
    return tuple(np.asarray(mask.filter(ImageFilter.GaussianBlur(r)), dtype=float) / 255
                 for r in (0.5, 3.6))


def _paint_strip(index, width, height):
    rng = np.random.default_rng(SEED + index * 101)
    v, u = np.mgrid[0:height, 0:width].astype(np.float32)
    u /= width - 1
    v /= height - 1
    # The same drifting connective tissue runs *through* several scales. Fine
    # grain only modulates these shapes; it never supplies their silhouette.
    def n(x, y, cols, rows):
        return _noise(x, y, cols, rows, rng)

    x = u + 0.115 * n(u, v, 4, 4) + 0.024 * n(u, v, 10, 11)
    y = v + 0.094 * n(u, v, 4, 5) + 0.018 * n(u, v, 12, 12)
    pool = n(x, y, 5, 6) * 0.74 + n(x, y, 11, 14) * 0.26
    cord = n(x, y, 15, 8) + 0.26 * n(x, y, 30, 16)
    grain = n(x, y, max(8, width // 4), height // 4)

    if index == 0:
        rgb = _mix((123, 51, 71), (219, 105, 100), 0.53 + 0.76 * pool)
        marble = np.exp(-((cord + 0.22 * pool) / 0.20) ** 2)
        rgb = _mix(rgb, (235, 148, 131), marble * (0.20 + 0.24 * pool))
        # A few different-sized bruised beds with irregular coalescing lobules,
        # not evenly spaced spots. Oxide rim, plum coagulum, rose petechiae.
        beds = [(0.14, 0.21, .085, .11), (.60, .39, .12, .09),
                (.36, .80, .09, .13), (.92, .67, .064, .07)]
        trees = []
        for j, (cx, cy, rx, ry) in enumerate(beds):
            d = np.full_like(u, 9)
            for k in range(7):
                sx = cx + (rng.normal(0, rx * .63) if k else 0)
                sy = cy + (rng.normal(0, ry * .60) if k else 0)
                size = rng.uniform(.17, .50) if k else .82
                dx = (u - sx + .5) % 1 - .5
                dist = np.hypot(dx / (rx * size), (v - sy) / (ry * size))
                d = np.minimum(d, dist)
            d += 0.38 * cord + 0.14 * n(x, y, 32, 33) + 0.05 * grain
            rgb = _mix(rgb, (174, 84, 104), (1 - _soft(.75, 1.85, d)) * .65)
            rim = np.exp(-((d - .90) / .24) ** 2)
            rgb = _mix(rgb, (231, 136, 117), rim * (.55 + .25 * pool))
            clot = _mix((96, 44, 66), (170, 66, 77), .44 + .76 * cord)
            rgb = _mix(rgb, clot, (1 - _soft(.56, .94, d)) * .94)
            angle = j * 2.2 - 1.4
            for a in (angle, angle + 2.55):
                trees.append((cx, cy, a, rng.uniform(74, 122), rng.uniform(2.6, 4.5)))
        veins, bruise = _veins(width, height, rng, trees)
        rgb = _mix(rgb, (135, 69, 106), bruise * .79)
        rgb = _mix(rgb, (103, 44, 69), veins * (.61 + .20 * cord))
    elif index == 1:
        # Elongated mucosal folds bury into the red meat and surface again.
        fold = n(x, y, 9, 4) + .22 * n(x, y, 21, 9)
        rgb = _mix((104, 38, 64), (188, 73, 95), .54 + .50 * fold + .25 * pool)
        septum = np.exp(-((fold - .15 * pool) / .23) ** 2)
        rgb = _mix(rgb, (222, 113, 118), septum * (.34 + .23 * cord))
        papilla = _soft(.40, .84, n(x, y, 39, 69)) * _soft(-.3, .55, pool)
        rgb = _mix(rgb, (225, 134, 135), papilla * .48)
        veins, _ = _veins(width, height, rng, [(.28, .14, 1.33, 115, 2.7),
                                                (.76, .88, -1.72, 92, 2.9)])
        rgb = _mix(rgb, (127, 40, 75), veins * .66)
    elif index == 2:
        # Infected cementum gives way to old dentine then ivory. The ridging
        # is mineral deposition in interrupted lengths, not specular lines.
        age = _soft(.02, .86, v + .095 * pool)
        rgb = _mix((163, 97, 86), (246, 225, 181), age ** .62)
        flutes = n(u + .025 * n(u, v, 5, 4), y, 29, 5)
        rgb = _mix(rgb, (182, 130, 88), _soft(-.22, .64, flutes) * (.36 - .22 * age))
        strata = np.exp(-((n(x, y, 3, 27) + .23 * flutes) / .20) ** 2)
        rgb = _mix(rgb, (250, 220, 174), strata * (.18 + .12 * pool))
    else:
        # Thin russet septa between lobes of yellow ichor. The field is a
        # nearest / second-nearest gap in pixel space, not a painted glint.
        near = np.full_like(u, 1e3)
        next_near = near.copy()
        for row in range(-1, 9):
            for col in range(3):
                cx = (col + rng.uniform(.14, .86)) / 3
                cy = (row + rng.uniform(.13, .87)) / 8
                dx = ((x - cx + .5) % 1 - .5) * width
                dy = (y - cy) * height
                dist = np.hypot(dx, dy * .84)
                next_near = np.minimum(next_near, np.maximum(near, dist))
                near = np.minimum(near, dist)
        septa = 1 - _soft(0, 6.0, next_near - near)
        rgb = _mix((231, 140, 62), (253, 226, 132), .55 + .62 * pool + .19 * cord)
        rgb = _mix(rgb, (186, 103, 69), septa * (.56 + .18 * pool))
        veins, _ = _veins(width, height, rng, [(.37, .12, 1.49, 98, 2.4),
                                                (.79, .73, -1.28, 105, 2.2)])
        rgb = _mix(rgb, (190, 110, 73), veins * .52)
    rgb += (3.0 * grain + 2.5 * cord)[..., None]
    return np.clip(np.rint(rgb), 0, 255).astype(np.uint8)


def paint(out_dir):
    """Write only hide.png. Each chart dilates its own edge into the gutters."""
    atlas = np.empty((SIZE[1], SIZE[0], 3), dtype=np.uint8)
    for i, (left, right) in enumerate(zip(EDGES, EDGES[1:])):
        strip = _paint_strip(i, right - left - 2 * GUTTER, SIZE[1] - 2 * GUTTER)
        atlas[:, left:right] = np.pad(strip, ((GUTTER, GUTTER), (GUTTER, GUTTER),
                                              (0, 0)), mode='edge')
    dest = Path(out_dir) / 'hide.png'
    dest.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(atlas).save(dest)
    return dest


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('out_dir', type=Path)
    paint(parser.parse_args().out_dir)
