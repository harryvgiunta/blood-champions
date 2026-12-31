"""Black Sanctuary Endgame Armor Set — Caldera Sovereign Regalia (`sanctuary`).

Standalone procedural texture & geometry module for Blood Champions.
Pure Python (NumPy, Pillow, SciPy) at import time — zero `bpy`/`mathutils`
imports at module top level.

Aesthetic: Endgame imperial obsidian cathedral-of-fire plate (Levels 30–60).
- Obsidian: forged dark plum-obsidian cathedral steel (#1b1624–#3b354a)
- Gold: chased Sanctuary cathedral gilt gold (#c88a28–#f5c962)
- Ember: cracked furnace-plate with molten magma-gold fissures (#ff5a10–#ffd858)
- Velvet: royal crimson-plum gothic rose-window damask velvet (#5c1322–#961e2e)
"""

from __future__ import annotations

from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import numpy as np


SET_ID = "sanctuary"

SET_META = {
    "id": SET_ID,
    "name": "Caldera Sovereign",
    "biome": "sanctuary",
    "abbrev": "SAN",
    "head_dr": 0.55,
    "body_dr": 0.36,
    "min_level": 30,
    "materials": [
        {"key": "obsidian", "name": "M_Sanc_Obsidian", "role": "ROLE_PLATE"},
        {"key": "gold", "name": "M_Sanc_Gold", "role": "ROLE_FITTINGS"},
        {"key": "ember", "name": "M_Sanc_Ember", "role": "ROLE_STEEL"},
        {"key": "velvet", "name": "M_Sanc_Velvet", "role": "ROLE_CLOTH"},
    ],
    "uniques": [
        {
            "id": "caldera_sovereign_crown",
            "name": "Diadem of the Black Cathedral",
            "item_id": "armor_sanctuary_head",
            "slot": "head",
            "min_level": 48,
            "flavor": "Crowned in volcanic spire-gold; every prayer uttered beneath its visor calls down skyfire.",
            "stats": {
                "max_hp_flat": 145.0,
                "damage_taken_mult": -0.12,
                "fire_damage_mult": 0.34,
                "ability_radius": 0.28,
                "trigger_meteor_on_crit": 0.28,
                "all_skills": 2.0,
            },
            "grants": {"meteor": 2},
            "skill_bonus": {"meteor": 3, "phoenix": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "caldera_sovereign_cuirass",
            "name": "Mantle of the Caldera Sovereign",
            "item_id": "armor_sanctuary_chest",
            "slot": "chest",
            "min_level": 56,
            "flavor": "Fluted from quenched magma-obsidian and sealed with a living hearth-ruby that answers every blow with eruption.",
            "stats": {
                "max_hp_flat": 240.0,
                "max_hp_mult": 0.22,
                "damage_taken_flat": -15.0,
                "damage_taken_mult": -0.16,
                "fire_damage_mult": 0.38,
                "trigger_fire_nova_on_hit": 0.26,
                "all_skills": 1.0,
            },
            "grants": {"fire_nova": 2},
            "skill_bonus": {"fire_nova": 3, "flame_wall": 2},
            "random_skill_slots": 2,
        },
        {
            "id": "caldera_sovereign_gauntlets",
            "name": "Crucible-Gilt Gauntlets",
            "item_id": "armor_sanctuary_hands",
            "slot": "hands",
            "min_level": 38,
            "flavor": "Articulated obsidian fingers scored with molten channels; steel gripped within ignites on contact.",
            "stats": {
                "power": 16.0,
                "attack_mult": 0.18,
                "crit_chance": 0.12,
                "fire_damage_mult": 0.28,
                "melee_splash_pct": 0.50,
                "trigger_ember_edge_on_crit": 0.34,
            },
            "grants": {"ember_edge": 2},
            "skill_bonus": {"ember_edge": 3, "fireball": 2},
        },
        {
            "id": "caldera_sovereign_greaves",
            "name": "Liturgical Caldera Greaves",
            "item_id": "armor_sanctuary_legs",
            "slot": "legs",
            "min_level": 42,
            "flavor": "Draped in choir-crimson velvet over volcanic plate; the cathedral floor cracks beneath each stride.",
            "stats": {
                "max_hp_flat": 125.0,
                "damage_taken_flat": -9.0,
                "stamina": 260.0,
                "dot_damage_mult": 0.34,
                "ability_radius": 0.24,
                "trigger_earthquake_on_hit": 0.20,
            },
            "skill_bonus": {"earthquake": 2, "fire_tornado": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "caldera_sovereign_sabatons",
            "name": "Cinder-Choir Sabatons",
            "item_id": "armor_sanctuary_feet",
            "slot": "feet",
            "min_level": 30,
            "flavor": "Pointed cathedral-steel sabatons inlaid with glowing furnace filigree; they stride unburned across liquid basalt.",
            "stats": {
                "move_mult": 0.20,
                "max_hp_flat": 85.0,
                "damage_taken_mult": -0.08,
                "stamina_regen": 0.24,
                "fire_damage_mult": 0.22,
                "trigger_fire_nova_on_hit": 0.16,
            },
            "skill_bonus": {"flame_wall": 2, "ember_edge": 1},
        },
    ],
}


# =============================================================================
# Procedural 1024x1024 Seamless PBR Texture Synthesis
# =============================================================================

_TEX_SIZE = 1024
_TAU = 2.0 * np.pi
_U = (np.arange(_TEX_SIZE, dtype=np.float32)[None, :] + 0.5) / _TEX_SIZE
_V = _U.T


def _np_smooth(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _np_mix(a, b, amount: np.ndarray) -> np.ndarray:
    a_arr = np.asarray(a, dtype=np.float32)
    b_arr = np.asarray(b, dtype=np.float32)
    return a_arr + (b_arr - a_arr) * amount[..., None]


def _axis(coord: np.ndarray, count: int, offset: float):
    q = coord * count + offset
    cell = np.floor(q)
    return cell.astype(np.int32) % count, q - cell


def _pnoise(rng: np.random.Generator, nx: int, ny: int,
            u: np.ndarray = _U, v: np.ndarray = _V) -> np.ndarray:
    """Periodic signed value noise on a torus [0,1)^2."""
    grid = 2.0 * rng.random((ny, nx), dtype=np.float32) - 1.0
    ox, oy = rng.random(2, dtype=np.float32)
    i, x = _axis(u, nx, float(ox))
    j, y = _axis(v, ny, float(oy))
    ii = (i + 1) % nx
    jj = (j + 1) % ny
    x = x * x * (3.0 - 2.0 * x)
    y = y * y * (3.0 - 2.0 * y)
    a = grid[j, i] + x * (grid[j, ii] - grid[j, i])
    b = grid[jj, i] + x * (grid[jj, ii] - grid[jj, i])
    return a + y * (b - a)


def _fbm(rng: np.random.Generator, nx: int, ny: int,
         u: np.ndarray = _U, v: np.ndarray = _V) -> np.ndarray:
    return (_pnoise(rng, nx, ny, u, v)
            + 0.50 * _pnoise(rng, nx * 2 + 1, ny * 2 + 1, u, v)
            + 0.25 * _pnoise(rng, nx * 5, ny * 5, u, v))


def _voronoi(rng: np.random.Generator, nx: int, ny: int,
             u: np.ndarray, v: np.ndarray):
    """Seamless periodic Voronoi: returns (d1, d2 - d1, per_cell_tone)."""
    from scipy.spatial import cKDTree

    n_pts = nx * ny
    gx = (np.arange(nx, dtype=np.float32)[None, :] + 0.15 + 0.70 * rng.random((ny, nx), dtype=np.float32))
    gy = (np.arange(ny, dtype=np.float32)[:, None] + 0.15 + 0.70 * rng.random((ny, nx), dtype=np.float32))
    sites = np.stack((gx.ravel(), gy.ravel()), axis=-1)
    tones = (rng.random(n_pts, dtype=np.float32) - 0.5) * 2.0
    query = np.stack(((u * nx) % nx, (v * ny) % ny), axis=-1)
    dists, idxs = cKDTree(sites, boxsize=(float(nx), float(ny))).query(query, k=2)
    d1 = dists[..., 0].astype(np.float32)
    edge = (dists[..., 1] - dists[..., 0]).astype(np.float32)
    tone = tones[idxs[..., 0]]
    return d1, edge, tone


def _scuffs(rng: np.random.Generator, count: int) -> np.ndarray:
    """Periodic parallel forge-scratches wrapped across tile borders."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter

    pad = 96
    canvas = Image.new("L", (_TEX_SIZE + 2 * pad,) * 2, 0)
    draw = ImageDraw.Draw(canvas)
    for _ in range(count):
        ang = rng.uniform(0.0, np.pi)
        dx, dy = np.cos(ang), np.sin(ang)
        cx, cy = rng.uniform(0.0, _TEX_SIZE, 2) + pad
        for _ in range(int(rng.integers(1, 4))):
            length = rng.uniform(8.0, 68.0)
            off = rng.normal(0.0, 3.0)
            u0, v0 = cx + dy * off, cy - dx * off
            ink = int(rng.uniform(65, 240))
            for t in np.arange(-length, length, 4.0):
                if rng.random() < 0.14:
                    continue
                px, py = u0 + t * dx, v0 + t * dy
                val = int(ink * max(0.0, 1.0 - (t / length) ** 2))
                draw.line((px, py, px + 4.0 * dx, py + 4.0 * dy), fill=val, width=1)
    arr = np.array(canvas)
    for view in (arr, arr.T):
        for src, dst in ((0, _TEX_SIZE), (_TEX_SIZE + pad, pad)):
            np.maximum(view[dst:dst + pad], view[src:src + pad], out=view[dst:dst + pad])
    cropped = arr[pad:-pad, pad:-pad].astype(np.float32) / 255.0
    return gaussian_filter(cropped, 0.55, mode="wrap")


def _mask_to_sdf(tile, repeat: int,
                 u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Convert a periodic 1-bit PIL tile to a smooth signed distance field in texels."""
    from scipy.ndimage import distance_transform_edt, map_coordinates

    size = tile.size[0]
    mask = np.pad(np.asarray(tile, dtype=bool), 64, mode="wrap")
    sdf = distance_transform_edt(~mask) - distance_transform_edt(mask)
    sdf = sdf[64:-64, 64:-64].astype(np.float32) * (_TEX_SIZE / (size * repeat))
    return map_coordinates(
        sdf, (v * (size * repeat), u * (size * repeat)), order=1, mode="grid-wrap"
    )


def _cathedral_arch_sdf(u: np.ndarray, v: np.ndarray, repeat: int = 4) -> tuple[np.ndarray, np.ndarray]:
    """Periodic pointed gothic cathedral lancet-arch & ogival filigree SDF + bead mask."""
    from PIL import Image, ImageDraw

    s = 512
    arch_tile = Image.new("1", (s, s), 0)
    bead_tile = Image.new("1", (s, s), 0)
    da = ImageDraw.Draw(arch_tile)
    db = ImageDraw.Draw(bead_tile)

    def wrap_line(draw, pts, width):
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                shifted = [(round(x + ox), round(y + oy)) for x, y in pts]
                draw.line(shifted, fill=1, width=width, joint="curve")

    def wrap_circle(draw, cx, cy, r, width=0):
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                box = (round(cx + ox - r), round(cy + oy - r),
                       round(cx + ox + r), round(cy + oy + r))
                if width > 0:
                    draw.ellipse(box, outline=1, width=width)
                else:
                    draw.ellipse(box, fill=1)

    # Interlocking true equilateral pointed gothic lancet arches & cathedral tracery
    for cx, cy in ((0, 0), (256, 256), (512, 0), (0, 512), (512, 512)):
        # True medieval compass-constructed pointed gothic arches:
        # Arc centered at opposite jamb (cx - sx*rx, cy), radius R = 2*rx, angle 0..pi/3 -> crisp 60-deg apex!
        for rx, scale_y, w in ((116.0, 0.72, 11), (86.0, 0.74, 6)):
            rad = 2.0 * rx
            for sy in (-1, 1):
                for sx in (-1, 1):
                    pts = []
                    for k in range(21):
                        ang = (k / 20.0) * (pi / 3.0)
                        px = cx - sx * rx + sx * rad * cos(ang)
                        py = cy + sy * (rad * sin(ang) * scale_y)
                        pts.append((px, py))
                    wrap_line(da, pts, w)

        # Gothic central lancet mullion, crossbar & diamond quatrefoil
        wrap_line(da, [(cx, cy - 138), (cx, cy + 138)], 6)
        wrap_line(da, [(cx - 86, cy), (cx + 86, cy)], 5)
        diamond = [(cx, cy - 58), (cx + 42, cy), (cx, cy + 58), (cx - 42, cy), (cx, cy - 58)]
        wrap_line(da, diamond, 7)
        for dx, dy in ((0, -34), (0, 34), (-25, 0), (25, 0)):
            wrap_circle(da, cx + dx, cy + dy, 15, width=5)
        wrap_circle(db, cx, cy, 9, width=0)

        # Beaded cathedral finials at pointed apexes & spandrels
        for dx, dy in ((0, -144), (0, 144), (-116, 0), (116, 0), (-52, -62), (52, -62), (-52, 62), (52, 62)):
            wrap_circle(db, cx + dx, cy + dy, 7, width=0)

    # Fine beaded gothic vertical ribs separating nave bays
    for x in (128, 384):
        wrap_line(da, [(x, 0), (x, s)], 5)
        for y in range(24, s, 48):
            wrap_circle(db, x, y, 6, width=0)

    return _mask_to_sdf(arch_tile, repeat, u, v), _mask_to_sdf(bead_tile, repeat, u, v)


def _rose_damask_sdf(u: np.ndarray, v: np.ndarray, repeat: int = 3) -> np.ndarray:
    """Periodic gothic cathedral rose-window & ogival brocade damask SDF."""
    from PIL import Image, ImageDraw

    s = 512
    tile = Image.new("1", (s, s), 0)
    draw = ImageDraw.Draw(tile)

    def wrap_poly(pts):
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                draw.polygon([(round(x + ox), round(y + oy)) for x, y in pts], fill=1)

    def wrap_line(pts, width):
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                draw.line([(round(x + ox), round(y + oy)) for x, y in pts],
                          fill=1, width=width, joint="curve")

    def wrap_ellipse(cx, cy, rx, ry, width=0):
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                box = (round(cx + ox - rx), round(cy + oy - ry),
                       round(cx + ox + rx), round(cy + oy + ry))
                if width > 0:
                    draw.ellipse(box, outline=1, width=width)
                else:
                    draw.ellipse(box, fill=1)

    for cx, cy in ((0, 0), (256, 256), (512, 0), (0, 512), (512, 512)):
        # Outer gothic ogival diamond framing each rose medallion
        for sx in (-1, 1):
            for sy in (-1, 1):
                pts = []
                for k in range(19):
                    t = k / 18.0
                    px = cx + sx * 124.0 * (0.5 - 0.5 * cos(t * pi)) ** 0.88
                    py = cy + sy * 124.0 * (1.0 - (0.5 - 0.5 * cos(t * pi)) ** 0.88)
                    pts.append((px, py))
                wrap_line(pts, 11)
        # 8-petal cathedral rose window
        for k in range(8):
            ang = k * tau / 8.0
            ca, sa = cos(ang), sin(ang)
            px_axis, py_axis = -sa, ca
            petal = []
            for m in range(16):
                th = m * tau / 16.0
                r_along = 46.0 + 34.0 * cos(th)
                r_side = 15.5 * sin(th) * (1.0 - 0.25 * cos(th))
                petal.append((cx + ca * r_along + px_axis * r_side,
                              cy + sa * r_along + py_axis * r_side))
            wrap_poly(petal)
            # Outer trefoil bud between petals
            ang2 = ang + tau / 16.0
            wrap_ellipse(cx + 92.0 * cos(ang2), cy + 92.0 * sin(ang2), 11, 11, 0)
        wrap_ellipse(cx, cy, 86, 86, width=7)
        wrap_ellipse(cx, cy, 24, 24, width=0)

    return _mask_to_sdf(tile, repeat, u, v)


def _normal_map(height: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """OpenGL (+Y up) periodic tangent-space normal map."""
    h = height * 0.5
    for axis in (0, 1):
        h = h + 0.125 * (np.roll(height, 1, axis) + np.roll(height, -1, axis))
    gx = 0.5 * (np.roll(h, 1, 1) - np.roll(h, -1, 1)) * strength
    gy = 0.5 * (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    inv = 127.5 / np.sqrt(1.0 + gx * gx + gy * gy)
    return np.stack((127.5 + gx * inv, 127.5 + gy * inv, 127.5 + inv), axis=-1)


def _pack_pbr(color: np.ndarray, height: np.ndarray, rough: np.ndarray,
              cavity: np.ndarray, metal, normal_strength: float = 1.0):
    from PIL import Image

    orm = np.empty_like(color)
    orm[..., 0] = 255.0 * np.clip(1.0 - cavity, 0.15, 1.0)
    orm[..., 1] = 255.0 * np.clip(rough, 0.14, 0.96)
    orm[..., 2] = 255.0 * np.clip(metal, 0.0, 1.0)
    normal = _normal_map(height, strength=normal_strength)
    return tuple(
        Image.fromarray(np.clip(arr + 0.5, 0, 255).astype(np.uint8))
        for arr in (color, normal, orm)
    )


def _paint_obsidian(rng: np.random.Generator):
    """Forged dark plum-obsidian cathedral steel (#1b1624-#3b354a)."""
    from scipy.ndimage import gaussian_filter

    warp_u = _fbm(rng, 5, 4)
    warp_v = _fbm(rng, 4, 6)
    u = _U + 0.022 * warp_u + 0.005 * _pnoise(rng, 19, 17)
    v = _V + 0.018 * warp_v + 0.005 * _pnoise(rng, 17, 23)

    # Flowing folded volcanic Damascus steel strata
    strata_phase = 12.0 * u + 3.0 * v + 1.65 * _fbm(rng, 6, 5, u, v)
    damascus = 0.5 + 0.5 * np.sin(_TAU * strata_phase)
    fine_strata = 0.5 + 0.5 * np.sin(_TAU * (26.0 * u - 5.0 * v + 1.05 * warp_u))

    # Cathedral fuller-fluting channels + soft hand-planished hammer facets
    flute_wave = np.cos(_TAU * (8.0 * _U + 0.018 * warp_v))
    flute_crest = _np_smooth(-0.25, 0.95, flute_wave)
    d_hammer, _, h_tone = _voronoi(rng, 14, 14, _U + 0.006 * warp_u, _V + 0.006 * warp_v)
    # Softened planishing bowls (blurred smoothly so steel reads forged, never cobbled)
    bowl = gaussian_filter((d_hammer ** 2) * 1.15 - 0.30, 3.2, mode="wrap")
    hammer_mottle = gaussian_filter(h_tone, 4.0, mode="wrap")

    # Fine vertical brushed steel grain, micro forge-pits, and combat scuffs
    brush = _pnoise(rng, 260, 10, _U + 0.002 * warp_u, _V) + 0.48 * _pnoise(rng, 140, 7, _U, _V)
    grit = _pnoise(rng, 300, 310)
    pits = _np_smooth(0.86, 1.24, grit + 0.28 * hammer_mottle)
    scratches = _scuffs(rng, 125)

    # Palette: #1b1624 (27, 22, 36) -> #3b354a (59, 53, 74) + polished steel-violet glint
    tone = np.clip(
        0.30 + 0.30 * damascus + 0.14 * fine_strata + 0.20 * flute_crest
        + 0.07 * hammer_mottle + 0.06 * brush - 0.22 * pits,
        0.0, 1.0,
    )
    color = _np_mix((27, 22, 36), (59, 53, 74), tone)
    # Burnished Damascus wave ridges & crisp scuffs catch cool plum-silver metallic edge glints
    glint = np.clip(0.36 * scratches + 0.22 * (damascus ** 3) * flute_crest + 0.08 * (fine_strata ** 4), 0.0, 1.0)
    color = _np_mix(color, (96, 88, 120), glint)
    # Deep volcanic forge soot in recessed pits & flute valleys
    soot = np.clip(0.55 * pits + 0.24 * (1.0 - flute_crest) * _np_smooth(-0.2, 0.9, warp_v), 0.0, 1.0)
    color = _np_mix(color, (14, 11, 20), soot)

    height = (
        0.85 * flute_wave + 0.38 * bowl + 0.24 * damascus
        + 0.09 * fine_strata + 0.06 * brush - 0.42 * scratches - 0.36 * pits
    )
    rough = (
        0.29 - 0.06 * flute_crest - 0.04 * damascus + 0.025 * hammer_mottle
        - 0.025 * brush + 0.14 * pits + 0.09 * scratches + 0.05 * soot
    )
    rough = np.clip(rough, 0.22, 0.38)
    cavity = np.clip(0.11 * (1.0 - flute_crest) + 0.18 * pits + 0.06 * scratches, 0.0, 0.42)
    metal = np.clip(0.91 - 0.14 * pits - 0.07 * soot + 0.04 * scratches, 0.72, 0.95)
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=1.12)


def _paint_gold(rng: np.random.Generator):
    """Richly chased Sanctuary cathedral gilt gold (#c88a28-#f5c962)."""
    roll = _fbm(rng, 5, 5)
    hammer = _fbm(rng, 18, 20)
    u = _U + 0.0012 * roll + 0.0005 * hammer
    v = _V + 0.0012 * _fbm(rng, 6, 4)

    d_arch, d_bead = _cathedral_arch_sdf(u, v, repeat=4)
    filigree = _np_smooth(2.2, -1.8, d_arch)
    arch_bevel = _np_smooth(4.8, 0.0, np.abs(d_arch - 0.4))
    bead = _np_smooth(2.4, -1.4, d_bead)
    bead_dome = np.clip(1.0 - np.maximum(0.0, d_bead + 2.5) / 5.5, 0.0, 1.0) * bead

    # Fine hand-punched stippling in recessed chase grounds vs mirror-burnished raised gold
    stipple = _pnoise(rng, 220, 220) + 0.5 * _pnoise(rng, 390, 390)
    brush = _pnoise(rng, 260, 14, u, _V)
    scratches = _scuffs(rng, 65)

    raised = np.clip(np.maximum(filigree, bead), 0.0, 1.0)
    recess = 1.0 - raised
    tarnish = _np_smooth(-0.2, 0.95, 0.50 * roll + 0.45 * hammer + 0.45 * recess)

    # Palette: rich burnished Sanctuary gilt gold #c88a28 (200, 138, 40) -> #f5c962 (245, 201, 98)
    gold_base = _np_mix(
        (200, 138, 40),
        (245, 201, 98),
        np.clip(0.36 + 0.44 * raised + 0.28 * arch_bevel + 0.24 * bead_dome + 0.12 * roll, 0.0, 1.0),
    )
    gold_base += (5.0 * brush + 18.0 * scratches * raised)[..., None]
    # Warm chased amber-gold recess (keeps strong gold luster even in hollows)
    color = _np_mix(gold_base, (134, 82, 24), 0.44 * recess * (0.50 + 0.50 * tarnish))
    color = _np_mix(color, (255, 228, 138), 0.36 * bead_dome + 0.24 * arch_bevel)

    height = (
        0.34 * roll + 0.16 * hammer + 1.45 * filigree + 0.58 * arch_bevel
        + 1.70 * bead_dome + 0.24 * stipple * recess + 0.04 * brush - 0.24 * scratches
    )
    rough = (
        0.22 + 0.085 * recess + 0.035 * tarnish * recess + 0.022 * stipple * recess
        - 0.045 * arch_bevel - 0.055 * bead_dome + 0.07 * scratches
    )
    rough = np.clip(rough, 0.18, 0.34)
    cavity = np.clip(0.24 * recess * _np_smooth(7.5, 1.2, d_arch) + 0.07 * recess + 0.04 * scratches, 0.0, 0.38)
    metal = np.clip(0.96 - 0.06 * recess * tarnish, 0.89, 0.98)
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=1.28)


def _paint_ember(rng: np.random.Generator):
    """Cracked blackened furnace-plate glowing molten orange-gold (#ff5a10-#ffd858)."""
    flow_u = _fbm(rng, 6, 6)
    flow_v = _fbm(rng, 6, 7)
    u = _U + 0.028 * flow_u + 0.007 * _pnoise(rng, 21, 19)
    v = _V + 0.028 * flow_v + 0.007 * _pnoise(rng, 19, 23)

    # Dense multi-scale volcanic crack network so thin trim cords & gems always glow hot
    _, e1, tone1 = _voronoi(rng, 11, 11, u, v)
    _, e2, tone2 = _voronoi(rng, 22, 22, u + 0.018 * flow_v, v - 0.018 * flow_u)
    fleck = _fbm(rng, 30, 28)
    slag = _pnoise(rng, 190, 185) + 0.45 * _pnoise(rng, 340, 320)

    # Rich glowing primary magma channels + incandescent secondary web veins
    main_vein = _np_smooth(0.26, 0.0, e1)
    main_core = _np_smooth(0.125, 0.0, e1)
    sub_vein = _np_smooth(0.15, 0.0, e2) * _np_smooth(-0.45, 0.55, flow_u + 0.35 * tone1)
    sub_core = _np_smooth(0.068, 0.0, e2) * sub_vein

    vein = np.clip(np.maximum(main_vein, 0.88 * sub_vein), 0.0, 1.0)
    core = np.clip(np.maximum(main_core, 0.92 * sub_core), 0.0, 1.0)
    crust = 1.0 - vein
    rim_heat = _np_smooth(0.38, 0.14, e1) * crust

    # Scorched blackened furnace-iron plates glowing hot red-orange near fissure lips
    crust_tone = np.clip(0.45 + 0.25 * tone1 + 0.14 * tone2 + 0.16 * fleck + 0.08 * slag, 0.0, 1.0)
    crust_col = _np_mix((28, 18, 22), (66, 44, 46), crust_tone)
    crust_col = _np_mix(crust_col, (188, 52, 12), 0.72 * rim_heat)

    # Incandescent magma gradient: #ff5a10 -> #ff8c18 -> #ffd858 -> white-gold core
    pulse = np.clip(0.60 + 0.30 * fleck + 0.20 * flow_v, 0.0, 1.0)
    magma = _np_mix((235, 62, 12), (255, 118, 22), _np_smooth(0.0, 0.45, vein * (0.80 + 0.30 * pulse)))
    magma = _np_mix(magma, (255, 216, 88), _np_smooth(0.14, 0.82, core * (0.88 + 0.22 * pulse)))
    magma = _np_mix(magma, (255, 246, 188), _np_smooth(0.62, 1.0, core))

    color = _np_mix(crust_col, magma, _np_smooth(0.04, 0.34, vein))

    # Raised blistered volcanic crust, deeply recessed molten channels
    height = (
        0.92 * crust + 0.26 * fleck * crust + 0.14 * slag * crust
        + 0.20 * tone1 * crust - 1.38 * vein - 0.50 * core + 0.12 * pulse * vein
    )
    rough = crust * (0.48 + 0.10 * slag - 0.06 * crust_tone) + vein * (0.19 + 0.05 * (1.0 - core))
    rough = np.clip(rough, 0.16, 0.65)
    cavity = np.clip(0.18 * rim_heat + 0.08 * _np_smooth(0.6, 1.1, -slag) * crust, 0.0, 0.26) * crust
    metal = crust * np.clip(0.56 + 0.08 * crust_tone - 0.06 * rim_heat, 0.45, 0.64) + vein * 0.06
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=1.30)


def _paint_velvet(rng: np.random.Generator):
    """Royal crimson-plum brocade velvet with gothic rose-window damask (#5c1322-#961e2e)."""
    dye = _fbm(rng, 5, 5)
    drape = _fbm(rng, 4, 7)
    u = _U + 0.0032 * dye + 0.0005 * _pnoise(rng, 29, 25)
    v = _V + 0.0036 * drape + 0.0005 * _pnoise(rng, 25, 31)

    d_rose = _rose_damask_sdf(u, v, repeat=3)
    figure = _np_smooth(1.3, -1.3, d_rose)
    welt = _np_smooth(2.6, 0.2, np.abs(d_rose - 3.2))

    # Fine cut-pile velvet micro-weave switching to satin brocade float inside the rose figure
    a, b = u * 304.0, v * 288.0
    twill = np.cos((_TAU / 4.0) * (a - b))
    over = _np_smooth(-0.5, 0.38, twill + 0.28 - 0.88 * figure)
    warp, weft = np.cos(_TAU * a), np.cos(_TAU * b)
    weave = over * warp + (1.0 - over) * weft
    yarn = over * _pnoise(rng, 312, 16, u, _V) + (1.0 - over) * _pnoise(rng, 16, 304, _U, v)
    nap = _pnoise(rng, 440, 440)
    velvet_sheen = _np_smooth(0.62, 1.12, yarn + 0.38 * nap + 0.22 * dye)

    # Palette: deep choir plum-crimson #5c1322 (92, 19, 34) -> royal crimson #961e2e (150, 30, 46)
    shade = np.clip(0.32 + 0.26 * dye + 0.42 * figure + 0.10 * drape, 0.0, 1.0)
    color = _np_mix((74, 14, 28), (150, 30, 46), shade)
    # Lit satin-damask petals catch warm royal crimson-garnet sheen; welt darkens cleanly
    color = _np_mix(color, (176, 44, 58), 0.28 * figure * (0.5 + 0.5 * velvet_sheen))
    color += (3.0 * weave + 3.5 * yarn + 11.0 * velvet_sheen - 10.0 * welt)[..., None]

    height = (
        0.30 * dye + 0.18 * weave + 0.07 * twill + 0.10 * yarn
        + 0.15 * velvet_sheen + 0.44 * _np_smooth(2.6, -1.2, d_rose) - 0.18 * welt
    )
    gap = (1.0 - warp) * (1.0 - weft) * 0.25
    rough = 0.85 - 0.12 * figure + 0.03 * yarn + 0.04 * velvet_sheen + 0.03 * gap
    rough = np.clip(rough, 0.72, 0.88)
    cavity = np.clip(0.14 * gap + 0.10 * welt, 0.0, 0.28)
    metal = np.zeros_like(rough)
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=0.95)


def paint_textures(out_dir: Path) -> dict[str, dict[str, Path]]:
    """Generate 1024x1024 seamless PBR maps for all 4 Black Sanctuary materials."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    recipes = (
        ("obsidian", _paint_obsidian),
        ("gold", _paint_gold),
        ("ember", _paint_ember),
        ("velvet", _paint_velvet),
    )
    result: dict[str, dict[str, Path]] = {}
    for idx, (key, painter) in enumerate(recipes):
        rng = np.random.default_rng(0x5A4C0000 + idx * 997)
        albedo, normal, orm = painter(rng)
        paths = {
            "albedo": out_dir / f"{key}_albedo.png",
            "normal": out_dir / f"{key}_normal.png",
            "orm": out_dir / f"{key}_orm.png",
        }
        albedo.save(paths["albedo"])
        normal.save(paths["normal"])
        orm.save(paths["orm"])
        result[key] = paths
    return result


# =============================================================================
# Procedural Skinned Armor Geometry — Caldera Sovereign Regalia
# =============================================================================

def _dedup_path(Vector, points, radius, closed=False, eps=0.5):
    """Filter consecutive duplicate points so Cut.cord() never hits zero tangents."""
    pts = [Vector(p) for p in points]
    is_seq = isinstance(radius, (tuple, list))
    rads = list(radius) if is_seq else [radius] * len(pts)
    out_pts = []
    out_rads = []
    for p, r in zip(pts, rads):
        if not out_pts or (p - out_pts[-1]).length >= eps:
            out_pts.append(p)
            out_rads.append(max(0.8, float(r)))
    if closed and len(out_pts) > 2 and (out_pts[0] - out_pts[-1]).length < eps:
        out_pts.pop()
        out_rads.pop()
    return out_pts, (out_rads if is_seq else out_rads[0])


def _safe_cord(c, Vector, mat, bind, points, radius, sides=6, closed=False):
    pts, rads = _dedup_path(Vector, points, radius, closed=closed)
    min_pts = 3 if closed else 2
    if len(pts) < min_pts:
        return
    c.cord(mat, bind, pts, rads, sides=sides, closed=closed)


def _sanctuary_seal(c, Vector, bind, center, normal, size, core="ember"):
    """Layered gothic cathedral reliquary seal: gold bezel, obsidian frame, ember ruby."""
    n = Vector(normal).normalized()
    p = Vector(center)
    c.stud("gold", bind, p, n, size, 1.38, 6, size * 0.30)
    c.stud("obsidian", bind, p + n * (size * 0.21), n, size * 0.78, 1.36, 6, size * 0.24)
    c.stud(core, bind, p + n * (size * 0.40), n, size * 0.54, 1.40, 4, size * 0.34)


def _spire_finial(c, Vector, bind, base, axis_dir, out_dir, height, base_r, sides=4):
    """Sculpted tapered gothic cathedral crown-spire (non-zero tip avoids degeneracy)."""
    p0 = Vector(base)
    up = Vector(axis_dir).normalized()
    out = Vector(out_dir)
    out = (out - up * out.dot(up)).normalized()
    side = up.cross(out).normalized()
    levels = [(0.0, 1.00), (0.14, 1.08), (0.42, 0.72), (0.76, 0.34), (1.0, 0.14)]
    rows = []
    for t, scale in levels:
        center = p0 + up * (height * t)
        rx = base_r * scale * 0.88
        rz = base_r * scale * 1.15
        ring = []
        for i in range(sides):
            ang = tau * i / sides
            ring.append(center + side * (rx * sin(ang)) + out * (rz * cos(ang)))
        rows.append(ring)
    c.panel("gold", bind, rows, loop=True)
    # Close tiny pinnacle tip cleanly with a micro-stud cap
    c.stud("gold", bind, p0 + up * (height * 0.96), up, max(1.6, base_r * 0.18), 1.0, sides, max(2.2, base_r * 0.26))


def _clamp_head_point(Vector, p, max_y=1924.0, max_r=184.0):
    """Guarantee every head vertex stays inside y <= 1935mm and radial <= 190mm of (0,1730,-10)."""
    v = Vector(p)
    if v.y > max_y:
        v = Vector((v.x, max_y, v.z))
    origin = Vector((0.0, 1730.0, -10.0))
    d = v - origin
    dist = d.length
    if dist > max_r:
        v = origin + d * (max_r / dist)
    return v


def _build_head(c, h):
    """Crowned fluted obsidian gothic cathedral greathelm with spiky finials, velvet plume & magma visor."""
    SIDES, lerp, roundel, samples, Vector = (
        h["SIDES"], h["lerp"], h["roundel"], h["samples"], h["Vector"]
    )

    # 1. Fluted obsidian gothic cathedral greathelm shell (every vertex within y<=1935, r<=190 of (0,1730,-10))
    def shell(t, v):
        front = cos(t)
        back = max(0.0, -front)
        # Sculpted sallet-greathelm browline arching smoothly over cheeks & lower jaw
        edge_y = 1694.0 + 36.0 * max(0.0, front) - 34.0 * back + 10.0 * cos(2.0 * t)
        k = cos(v * pi * 0.493)
        # 12 crisp cathedral flutes + graceful tapering gothic ogival dome
        flute = (1.0 + 0.042 * cos(12.0 * t) * sin(pi * v)) * k
        prow = 12.0 * (max(0.0, front) ** 6) * sin(pi * (0.12 + 0.78 * v))
        y = lerp(edge_y, 1858.0, sin(v * pi * 0.5) ** 0.96)
        w = 118.0 * flute
        d = (135.0 - 11.0 * front) * flute + prow
        z_off = -15.0 - 11.0 * v
        return _clamp_head_point(Vector, roundel(t, y, w, d, z_off), max_y=1914.0, max_r=176.0)

    c.sweep("obsidian", "Head", [0.0, 0.06, 0.16, 0.30, 0.46, 0.62, 0.78, 0.92, 0.99], shell, n=44)
    c.stud("gold", "Head", _clamp_head_point(Vector, (0.0, 1857.0, -26.0)), (0.0, 1.0, 0.0), 8.0, 1.0, 8, 7.0)

    # Fluted gilded cathedral ribs climbing the sleek curved helmet dome
    for i in range(-5, 6):
        t = i * tau / 12.0
        rib_pts = [shell(t, v) + Vector((sin(t) * 2.2, 1.0, cos(t) * 2.2))
                   for v in (0.12, 0.26, 0.42, 0.58, 0.74, 0.88, 0.96)]
        rib_pts = [_clamp_head_point(Vector, p, max_y=1914.0, max_r=177.0) for p in rib_pts]
        mat = "gold" if i % 2 == 0 else "obsidian"
        _safe_cord(c, Vector, mat, "Head", rib_pts, [3.6, 3.8, 3.5, 3.1, 2.6, 2.0, 1.2], sides=5)

    # 2. Sleek Pointed Gothic Cathedral Visor (tapers cleanly into dome brow, drops to fierce nasal peak)
    def visor(t, k):
        # Upper edge (k=1) hugs the dome at v=0.30; lower edge (k=0) flares into a pointed cathedral prow
        v_dome = lerp(0.0, 0.30, k)
        base = shell(t, v_dome)
        f = max(0.0, cos(t))
        beak = f ** 3
        out_flare = (1.0 - k) * (10.0 + 18.0 * beak) + k * 4.5
        y_drop = -(1.0 - k) * (24.0 * beak + 12.0)
        return _clamp_head_point(
            Vector,
            base + Vector((out_flare * sin(t), y_drop, out_flare * cos(t))),
            max_y=1912.0, max_r=176.0,
        )

    c.sweep("obsidian", "Head", [0.0, 0.16, 0.44, 0.78, 1.0], visor, n=28, arc=(-1.68, 1.68))
    for k in (0.0, 1.0):
        _safe_cord(c, Vector, "gold", "Head", [visor(t, k) for t in samples(-1.68, 1.68, 28)], 3.4, sides=6)

    # Glowing twin magma-ember eye-slit bars + gilded brow filigree
    for s, _ in SIDES:
        slit_pts = [
            _clamp_head_point(Vector, visor(s * t, 0.32) + Vector((s * sin(t) * 3.0, 0.0, cos(t) * 4.2)))
            for t in samples(0.11, 0.80, 10)
        ]
        _safe_cord(c, Vector, "ember", "Head", slit_pts, [2.4, 3.6, 4.0, 4.0, 3.8, 3.5, 3.2, 2.9, 2.5, 2.0, 1.5], sides=6)
        # Gold visor brow fillet crowning the glowing magma slit
        brow_pts = [
            _clamp_head_point(Vector, visor(s * t, 0.56) + Vector((s * sin(t) * 3.0, 1.5, cos(t) * 3.8)))
            for t in samples(0.06, 1.15, 12)
        ]
        _safe_cord(c, Vector, "gold", "Head", brow_pts, 2.6, sides=5)
        # Temple gold hinge bosses
        for t_ang, rad in ((0.96, 5.5), (1.36, 6.8), (1.60, 10.5)):
            c.stud("gold", "Head", visor(s * t_ang, 0.42), (s * sin(t_ang), 0.0, cos(t_ang)), rad)

    _sanctuary_seal(c, Vector, "Head", visor(0.0, 0.72) + Vector((0.0, 2.0, 2.5)), (0.0, 0.16, 1.0), 17.0, "ember")

    # 3. Imperial Gilded Cathedral Diadem hugging the upper dome + 7 Spiky Crown-Finials
    def diadem(t, v):
        base = shell(t, lerp(0.36, 0.54, v))
        crest = 6.5 * (cos(3.0 * t) ** 2) * v
        return _clamp_head_point(
            Vector,
            base + Vector((sin(t) * (5.5 + 2.0 * v), crest, cos(t) * (5.5 + 2.0 * v))),
            max_y=1912.0, max_r=176.0,
        )

    c.sweep("gold", "Head", [0.0, 0.25, 0.75, 1.0], diadem, n=40)
    # Recessed incandescent ember band inside the golden diadem
    ember_ring = [diadem(t, 0.48) + Vector((sin(t) * 2.4, 0.0, cos(t) * 2.4))
                  for t in samples(-pi, pi, 36)[:-1]]
    _safe_cord(c, Vector, "ember", "Head", [_clamp_head_point(Vector, p) for p in ember_ring], 2.5, sides=5, closed=True)

    # 7 gothic cathedral spire-finials rising cleanly from the diadem (all y <= 1922, r <= 184)
    crown_specs = [
        (0.00, 68.0, 12.5, 0.24),
        (0.52, 56.0, 10.2, 0.28),
        (-0.52, 56.0, 10.2, 0.28),
        (1.06, 50.0, 9.4, 0.30),
        (-1.06, 50.0, 9.4, 0.30),
        (1.66, 44.0, 8.6, 0.28),
        (-1.66, 44.0, 8.6, 0.28),
    ]
    for ang, h_len, r_base, tilt in crown_specs:
        base_pt = diadem(ang, 0.85)
        out_vec = Vector((sin(ang), 0.0, cos(ang)))
        axis_vec = (Vector((0.0, 1.0, 0.0)) + out_vec * tilt).normalized()
        # Clamp finial length dynamically so tip + cap stud never violate head envelope
        tip_check = base_pt + axis_vec * h_len
        clamped_tip = _clamp_head_point(Vector, tip_check, max_y=1912.0, max_r=178.0)
        eff_h = max(24.0, (clamped_tip - base_pt).length)
        _spire_finial(c, Vector, "Head", base_pt, axis_vec, out_vec, eff_h, r_base, sides=4)
        if abs(ang) < 1.2:
            c.stud("ember", "Head", base_pt + out_vec * 4.0, out_vec, 4.6, 1.25, 4, 4.2)

    # 5. Sculpted Royal Crimson-Plum Velvet Plume / Comb
    comb_profile = [
        (68.0, 1814.0, 1858.0),
        (46.0, 1836.0, 1888.0),
        (14.0, 1848.0, 1906.0),
        (-22.0, 1852.0, 1908.0),
        (-62.0, 1844.0, 1900.0),
        (-102.0, 1824.0, 1876.0),
        (-134.0, 1790.0, 1838.0),
        (-152.0, 1744.0, 1788.0),
    ]
    for s, _ in SIDES:
        rows = []
        for k, half_x in ((0.0, 8.5), (0.35, 13.0), (0.72, 10.5), (1.0, 1.8)):
            row = []
            for idx, (z_c, lo_y, hi_y) in enumerate(comb_profile):
                ripple = 2.2 * sin(idx * 1.45) * sin(pi * k)
                pt = _clamp_head_point(Vector, (s * (half_x + ripple), lerp(lo_y, hi_y, k), z_c), max_y=1910.0, max_r=178.0)
                row.append(pt)
            rows.append(row)
        c.panel("velvet", "Head", rows, flip=s < 0)
        # Gilded cathedral comb-socket rail along base of plume
        sock = [_clamp_head_point(Vector, (s * 9.5, lo_y + 5.0, z_c), max_y=1910.0, max_r=178.0) for z_c, lo_y, _ in comb_profile]
        _safe_cord(c, Vector, "gold", "Head", sock, 4.0, sides=6)
    # Fine gilded crest cord tracing the sweeping ridge of the velvet plume
    crest = [_clamp_head_point(Vector, (0.0, hi_y + 1.5, z_c), max_y=1912.0, max_r=179.0)
             for z_c, _, hi_y in comb_profile]
    _safe_cord(c, Vector, "gold", "Head", crest, 2.2, sides=5)

    # 6. Articulated Rear Cathedral Nape Lames
    for idx, (drop, reach) in enumerate(((30.0, 10.0), (12.0, 6.0))):
        def nape(t, k):
            p = shell(t, 0.06)
            flare = sin((t - 1.24) * pi / (tau - 2.48))
            return _clamp_head_point(
                Vector,
                p + Vector((sin(t) * (4.0 + 3.0 * k), 8.0 - k * (12.0 + drop * flare), cos(t) * (4.0 + reach * k))),
                max_y=1910.0, max_r=178.0,
            )
        c.sweep("obsidian", "Head", [1.0, 0.88, 0.45, 0.0], nape, n=22, arc=(1.24, tau - 1.24))
        _safe_cord(c, Vector, "gold", "Head", [nape(t, 1.0) for t in samples(1.24, tau - 1.24, 22)], 3.0, sides=5)


def _build_chest(c, h):
    """High-collared fluted obsidian cuirass, grand cathedral pauldrons, crimson velvet sleeves & magma reliquary."""
    SIDES, arm, hood, lerp, profile, roundel, samples, smooth, spine, TORSO, Vector = (
        h["SIDES"], h["arm"], h["hood"], h["lerp"], h["profile"],
        h["roundel"], h["samples"], h["smooth"], h["spine"], h["TORSO"], h["Vector"]
    )

    def torso_surf(t, y, offset=0.0, fluted=False):
        w, d, z = profile(TORSO, y)
        if fluted:
            offset += 10.0 + 6.5 * cos(14.0 * t) * smooth(1120.0, 1365.0, y) * smooth(1548.0, 1442.0, y)
            d += 14.0 * (abs(cos(t)) ** 10)
        return roundel(t, y, w + offset, d + offset, z)

    # 1. Royal Crimson-Plum Velvet Under-Surcoat & Neck Bridge
    c.sweep("velvet", spine, [r[0] for r in TORSO],
            lambda t, y: torso_surf(t, y, 4.0 + 2.5 * sin(16.0 * t + y * 0.01)), n=48)
    c.rings("velvet", hood, [
        (1510, 115, 109, -29),
        (1546, 106, 101, -29),
        (1568, 92, 90, -25),
        (1596, 66, 70, -16),
    ], n=28)

    # 2. Fluted Obsidian Waist Fauld Lames (3 overlapping cathedral-cusp courses)
    for i in range(3):
        def fauld(t, v):
            cusp = 20.0 * (abs(cos(2.0 * t)) ** 2)
            y = 890.0 + 58.0 * i + v * 84.0 - (1.0 - v) * cusp
            return torso_surf(t, y, 10.0 + (1.0 - v) * 18.0 + 4.5 * sin(v * pi), fluted=True)
        c.sweep("obsidian", "pelvis", [0.0, 0.08, 0.48, 0.88, 1.0], fauld, n=44)
        _safe_cord(c, Vector, "gold", "pelvis", [fauld(t, 0.0) for t in samples(-pi, pi, 44)[:-1]], 4.0, closed=True)

    # Liturgical crimson-plum velvet surcoat tabard panels proudly framing front & back waist
    for center in (0.0, pi):
        def tabard(u, v):
            y = lerp(876.0, 1076.0, v)
            half_ang = lerp(0.30, 0.22, v)
            ang = center + u * half_ang
            pt_drop = -28.0 * (1.0 - v) * max(0.0, 1.0 - abs(u))
            return torso_surf(ang, y + pt_drop, 34.0 + 3.5 * cos(u * pi), fluted=False)
        c.sweep("velvet", "pelvis", [0.0, 0.16, 0.5, 0.85, 1.0], tabard, n=12, arc=(-1.0, 1.0))
        for s in (-1.0, 1.0):
            _safe_cord(c, Vector, "gold", "pelvis", [tabard(s, v) for v in samples(0.0, 1.0, 10)], 3.8)
        _safe_cord(c, Vector, "gold", "pelvis", [tabard(u, 0.0) for u in samples(-1.0, 1.0, 12)], 4.2)

    # 3. Sculpted Two-Tier Fluted Obsidian Imperial Cuirass
    for tier in range(2):
        def breast(t, v):
            start = (1114.0 if tier == 0 else 1206.0) + (74.0 if tier else 22.0) * abs(sin(t))
            top = (1274.0 if tier == 0 else 1524.0) - 18.0 * abs(cos(t))
            return torso_surf(t, lerp(start, top, v), 6.0 + (1.0 - v) * (10.0 + 7.0 * tier), fluted=True)

        c.sweep("obsidian", spine, [0.0, 0.05, 0.18, 0.34, 0.52, 0.68, 0.82, 0.94, 1.0], breast, n=48)
        _safe_cord(c, Vector, "gold", spine, [breast(t, 0.0) for t in samples(-pi, pi, 48)[:-1]], 5.2, closed=True)

        if tier == 0:
            # Incandescent molten magma seam nestled along the lower plackart arch
            ember_arc = [breast(t, 0.88) + Vector((sin(t) * 3.0, 0.0, cos(t) * 3.0))
                         for t in samples(-0.85, 0.85, 18)]
            _safe_cord(c, Vector, "ember", spine, ember_arc, 3.2, sides=5)
        else:
            # Gilded Sanctuary Cathedral Ribs radiating from front & rear reliquaries
            for center in (0.0, pi):
                n_ribs = 4 if center == 0.0 else 3
                for s, _ in SIDES:
                    for j in range(n_ribs):
                        pts = [
                            breast(center + s * u * (0.64 + 0.11 * j),
                                   0.34 - 0.075 * j + (0.54 - 0.03 * j) * (u ** 0.72))
                            + Vector((sin(center + s * u * 0.7) * 2.5, 0.0, cos(center + s * u * 0.7) * 2.5))
                            for u in samples(0.05, 1.0, 12)
                        ]
                        rads = [6.8, 7.6, 7.6, 7.2, 6.6, 5.8, 5.0, 4.4, 3.8, 3.2, 2.5, 1.8, 1.1]
                        _safe_cord(c, Vector, "gold", spine, pts, rads, sides=6)
                # Glowing vertical ember spine-vein cleanly framed on the backplate
                if center == pi:
                    vein_pts = [
                        breast(center, v) + Vector((0.0, 0.0, -3.5))
                        for v in samples(0.14, 0.84, 10)
                    ]
                    _safe_cord(c, Vector, "ember", spine, vein_pts, 3.8, sides=5)

            # Grand Glowing Magma-Ruby Chest Reliquary Seal (front sternum)
            chest_center = breast(0.0, 0.38) + Vector((0.0, 0.0, 4.0))
            _sanctuary_seal(c, Vector, spine, chest_center, (0.0, 0.04, 1.0), 40.0, "ember")
            # Ornate gothic lancet reliquary arch crowning the chest ruby
            for s, _ in SIDES:
                arch_pts = [
                    breast(s * 0.17 * sin(u * pi), 0.38 + 0.25 * cos(u * pi) + 0.04)
                    + Vector((s * 3.0, 0.0, 8.0))
                    for u in samples(0.0, 1.0, 12)
                ]
                _safe_cord(c, Vector, "gold", spine, arch_pts, 4.6, sides=6)
                c.stud("gold", spine, breast(s * 0.22, 0.38) + Vector((0.0, 0.0, 4.0)), (s * 0.25, 0.0, 0.96), 7.5)
            c.stud("gold", spine, breast(0.0, 0.67) + Vector((0.0, 0.0, 9.0)), (0.0, 0.18, 0.98), 8.5, 1.45, 4, 9.0)
            # Rear reliquary seal on upper back
            _sanctuary_seal(c, Vector, spine, breast(pi, 0.42) + Vector((0.0, 0.0, -4.0)), (0.0, 0.0, -1.0), 28.0, "ember")

    # 4. High Imperial Gothic Cathedral Collar (standing flared gorget)
    def collar(t, v):
        # Taller & prouder around back & sides, V-notched gracefully at front throat
        front = max(0.0, cos(t))
        top_y = 1608.0 - 44.0 * (front ** 1.6) + 12.0 * abs(cos(3.0 * t)) * (1.0 - 0.5 * front)
        y = lerp(1482.0, top_y, v)
        flare = 1.0 + 0.14 * (v ** 1.6) * (1.0 - 0.45 * front)
        w = lerp(182.0, 118.0, v) * flare
        d = lerp(154.0, 116.0, v) * flare
        z = lerp(-24.0, -26.0, v)
        return roundel(t, y, w, d, z)

    c.sweep("obsidian", spine, [0.0, 0.18, 0.52, 0.86, 1.0], collar, n=40)
    _safe_cord(c, Vector, "gold", spine, [collar(t, 1.0) for t in samples(-pi, pi, 40)[:-1]], 4.8, closed=True)
    _safe_cord(c, Vector, "ember", spine, [
        collar(t, 0.72) + Vector((sin(t) * 2.5, 0.0, cos(t) * 2.5))
        for t in samples(-pi, pi, 36)[:-1]
    ], 2.5, sides=5, closed=True)

    # 5. Imperial Gilded Waist Belt
    def girdle(t, dy):
        return torso_surf(t, 1082.0 + dy + 10.0 * cos(2.0 * t), 24.0 - abs(dy) * 0.15, fluted=False)

    c.sweep("obsidian", spine, [-34.0, -26.0, 0.0, 26.0, 34.0], girdle, n=40)
    for dy in (-26.0, 26.0):
        _safe_cord(c, Vector, "gold", spine, [girdle(t, dy) for t in samples(-pi, pi, 40)[:-1]], 3.8, closed=True)
    for s, _ in SIDES:
        for t_ang in (0.42, 0.78, 1.24, 1.82, 2.48):
            c.stud("gold", spine, girdle(s * t_ang, 0.0), (sin(s * t_ang), 0.0, cos(t_ang)), 7.2)
    _sanctuary_seal(c, Vector, spine, girdle(0.0, 0.0), (0.0, 0.0, 1.0), 34.0, "ember")

    # 6. Grand Cathedral-Arch Layered Pauldrons + Royal Crimson Velvet Sleeves (|x| -> 568mm)
    arm_profile = [
        (135, 76, 1456), (192, 92, 1452), (239, 94, 1448),
        (313, 84, 1435), (390, 71, 1433), (446, 69, 1444),
        (489, 78, 1444), (536, 72, 1443), (568, 66, 1445),
    ]
    for sign, side in SIDES:
        bind = arm(side)

        # Grand 3-Tier Gothic Cathedral-Arch Pauldrons
        for i in reversed(range(3)):
            arc = (-0.32, pi + 0.32)

            def pauldron(t, v, tier=i):
                a = max(0.0, sin(t))
                arch_peak = (a ** 3) * (32.0 - 5.0 * tier)
                cusp = 8.0 * abs(cos(3.0 * t)) * v
                x = 148.0 + 48.0 * tier + v * (126.0 + arch_peak + cusp)
                r = 142.0 - 11.0 * tier + 13.0 * a + 9.0 * sin(v * pi) - 46.0 * ((1.0 - v) ** 3.6)
                r += 5.5 * cos(8.0 * t) * sin(pi * v)
                return Vector((sign * x, 1454.0 + sin(t) * r, -63.0 + cos(t) * r * 0.96))

            c.sweep("obsidian", bind, [0.0, 0.08, 0.24, 0.46, 0.70, 0.90, 1.0],
                    pauldron, n=28, arc=arc, flip=sign > 0)
            _safe_cord(c, Vector, "gold", bind, [pauldron(t, 1.0) for t in samples(*arc, 28)], 5.4, sides=6)
            if i == 1:
                # Glowing ember cathedral band inlaid along mid-pauldron arch
                e_pts = [pauldron(t, 0.78) + Vector((0.0, sin(t) * 3.0, cos(t) * 3.0))
                         for t in samples(-0.15, pi + 0.15, 22)]
                _safe_cord(c, Vector, "ember", bind, e_pts, 3.6, sides=5)
            for t_ang in (0.04, 0.62, 1.57, 2.52, 3.10):
                c.stud("gold", bind, pauldron(t_ang, 0.86), (0.0, sin(t_ang), cos(t_ang)), 7.5)

        # Towering Haute-Piece (Gothic Shoulder Neck-Guard Wing) crowning inner pauldron
        def haute_piece(t, v):
            a = max(0.0, sin(t))
            x = 166.0 + v * 36.0 + (1.0 - v) * 8.0 * (a ** 2)
            r = lerp(136.0, 178.0 + 14.0 * (a ** 2), v)
            return Vector((sign * x, 1456.0 + sin(t) * r, -63.0 + cos(t) * r * 0.92))

        c.sweep("obsidian", bind, [0.0, 0.35, 0.78, 1.0],
                haute_piece, n=18, arc=(0.48, pi - 0.48), flip=sign > 0)
        _safe_cord(c, Vector, "gold", bind, [haute_piece(t, 1.0) for t in samples(0.48, pi - 0.48, 18)], 4.8)
        _sanctuary_seal(c, Vector, bind, (sign * 246.0, 1608.0, -63.0), (0.0, 1.0, 0.0), 27.0, "ember")

        # Royal Crimson-Plum Velvet Sleeves reaching |x| = 568mm (>= 540mm)
        def sleeve(t, x, add=0.0):
            radius, y = profile(arm_profile, x)
            gather = 4.2 * cos(10.0 * t + x * 0.015) * smooth(240.0, 520.0, x)
            r = radius + add + gather
            return Vector((sign * x, y + sin(t) * r, -68.0 + cos(t) * r * 0.93))

        sleeve_xs = [135, 192, 239, 313, 355, 390, 425, 446, 489, 524, 548, 568]
        c.sweep("velvet", bind, sleeve_xs, sleeve, n=24, flip=sign > 0)

        # Fluted Obsidian Rerebrace & Gothic Winged Elbow Couter
        c.sweep("obsidian", bind, [286, 300, 344, 384, 398],
                lambda t, x: sleeve(t, x, 6.0 + 5.0 * cos(8.0 * t)), n=24, flip=sign > 0)
        _safe_cord(c, Vector, "gold", bind,
                   [sleeve(t, 396.0, 10.0) for t in samples(-pi, pi, 24)[:-1]], 3.6, closed=True)

        # Gothic Winged Couter (elbow cop)
        def couter(t, x):
            u = (x - 388.0) / 96.0
            wing = 18.0 * sin(pi * u) * (1.0 + 0.55 * (max(0.0, -cos(t)) ** 3))
            return sleeve(t, x, 9.0 + wing)
        c.sweep("obsidian", bind, [388, 408, 436, 464, 484], couter, n=22, flip=sign > 0)
        _safe_cord(c, Vector, "gold", bind, [couter(t, 436.0) for t in samples(-pi, pi, 22)[:-1]], 4.0, closed=True)
        c.stud("ember", bind, couter(pi * 0.5, 436.0), (0.0, 1.0, 0.0), 10.0, 1.25, 4, 8.0)

        # Gilded velvet forearm cuff bands at x = 528..568mm
        for band_x in (518.0, 558.0):
            c.sweep("gold", bind, [band_x - 8.0, band_x, band_x + 8.0],
                    lambda t, x: sleeve(t, x, 6.5), n=24, flip=sign > 0)


def _build_hands(c, glove_pat, h):
    """Finger-weighted obsidian cathedral gauntlets with golden dorsal lames & ember-etched flared vambraces."""
    SIDES, arm, lerp, profile, samples, smooth, Vector = (
        h["SIDES"], h["arm"], h["lerp"], h["profile"], h["samples"], h["smooth"], h["Vector"]
    )

    # 1. Finger-weighted articulated hand base from glove_pat
    vertices, faces = glove_pat
    for p, normal, _, skin in vertices:
        c.vertex(p + normal * lerp(4.2, 2.2, smooth(755.0, 835.0, abs(p.x))), skin)
    for face in faces:
        p, n, _, _ = vertices[face[0]]
        if n.y <= -0.22:
            mat = "velvet"
        elif 768.0 <= abs(p.x) <= 795.0 and n.y > 0.35:
            mat = "gold"
        else:
            mat = "obsidian"
        c.face(mat, face, [vertices[i][2] for i in face])

    # 2. Flared Gothic Obsidian Vambraces (x = 532..708mm) + Articulated Dorsal Lames
    vambrace_prof = [
        (532, 86, 1444), (552, 79, 1443), (584, 71, 1444),
        (626, 61, 1445), (674, 49, 1447), (708, 45, 1447),
    ]
    for sign, side in SIDES:
        bind = arm(side)

        def cuff(t, x, add=0.0):
            r, y = profile(vambrace_prof, x)
            # Gothic cathedral flare at the elbow rim (532..565) with dorsal peak
            flare = 10.0 * smooth(575.0, 532.0, x) * (0.65 + 0.55 * max(0.0, sin(t)) ** 2)
            flute = 3.2 * cos(8.0 * t) * smooth(540.0, 590.0, x) * smooth(706.0, 665.0, x)
            return Vector((sign * x, y + (r + add + flare + flute) * sin(t),
                           -66.0 + (r * 0.94 + add + flare + flute) * cos(t)))

        levels = [532, 544, 562, 594, 626, 658, 686, 708]
        c.sweep("obsidian", bind, levels, cuff, n=22, flip=sign > 0)

        # Chased gold rim on the flared gothic cuff lip + wrist collar
        _safe_cord(c, Vector, "gold", bind, [cuff(t, 534.0, 2.0) for t in samples(-pi, pi, 22)[:-1]], 4.2, closed=True)
        _safe_cord(c, Vector, "gold", bind, [cuff(t, 706.0, 2.0) for t in samples(-pi, pi, 22)[:-1]], 3.2, closed=True)

        # Ember-etched glowing cuff bands framed by raised gold beads
        for band_x in (556.0, 678.0):
            c.sweep("ember", bind, [band_x - 8.5, band_x, band_x + 8.5],
                    lambda t, x: cuff(t, x, 5.2), n=22, flip=sign > 0)
            for edge_dx in (-9.5, 9.5):
                _safe_cord(c, Vector, "gold", bind,
                           [cuff(t, band_x + edge_dx, 5.8) for t in samples(-pi, pi, 22)[:-1]], 2.6, sides=5, closed=True)

        # Sculpted Gothic Dorsal Forearm Splint-Plate with gold ridge & reliquary boss
        def splint(t, v):
            x = 556.0 + 114.0 * v - 32.0 * (sin(t) ** 4) * (1.0 - v)
            return cuff(t, x, 9.5 + 5.5 * (sin(t) ** 2))

        c.sweep("obsidian", bind, [0.0, 0.14, 0.52, 0.90, 1.0],
                splint, n=18, arc=(0.20, pi - 0.20), flip=sign > 0)
        _safe_cord(c, Vector, "gold", bind, [splint(t, 0.0) for t in samples(0.20, pi - 0.20, 18)], 3.6)
        _safe_cord(c, Vector, "gold", bind, [splint(pi * 0.5, v) for v in samples(0.0, 1.0, 10)], 3.8)
        _sanctuary_seal(c, Vector, bind, cuff(pi * 0.5, 616.0, 17.5), (0.0, 1.0, 0.0), 15.5, "ember")

        # 4 Articulated Golden-Rimmed Obsidian Dorsal Hand Lames
        for i in range(4):
            def lame(t, v, idx=i):
                x = 690.0 + 24.0 * idx + 34.0 * v + 6.0 * (sin(t) ** 2)
                ry = 42.0 - idx * 2.2 + 4.5 * v
                rz = (0.94 + v * 0.08) * (45.0 + idx * 4.5)
                return Vector((sign * x, 1445.0 + ry * sin(t), -58.0 + rz * cos(t)))

            c.sweep("obsidian", bind, [0.0, 0.16, 0.82, 1.0],
                    lame, n=14, arc=(0.08, pi - 0.08), flip=sign > 0)
            _safe_cord(c, Vector, "gold", bind, [lame(t, 1.0) for t in samples(0.08, pi - 0.08, 14)], 2.4, sides=5)

        # Articulated Finger-Scale Plates bound to each proximal & middle phalanx
        for finger, fx, fz in (("index", 798.0, -29.0), ("middle", 796.0, -53.0),
                               ("ring", 789.0, -78.0), ("pinky", 778.0, -100.0)):
            for i in range(2):
                bone = f"{finger}_0{i + 1}_{side}"
                mat = "gold" if i == 0 else "obsidian"
                c.sweep(mat, bone, [0.0, 6.0, 26.0, 32.0],
                        lambda t, d, x0=fx, z0=fz, idx=i: (
                            sign * (x0 + idx * 32.0 + d),
                            1449.0 + (21.5 - 2.0 * idx + 2.2 * cos(d * 0.12)) * sin(t),
                            z0 + 13.5 * cos(t),
                        ), n=8, arc=(0.16, pi - 0.16), flip=sign > 0)


def _build_legs(c, h):
    """Fluted obsidian cuisses & greaves, gilded gothic knee-wings, heavy crimson-velvet liturgical tassets."""
    SIDES, between, HOSE, hose, leg, lerp, roundel, samples, smooth, Vector = (
        h["SIDES"], h["between"], h["HOSE"], h["hose"], h["leg"],
        h["lerp"], h["roundel"], h["samples"], h["smooth"], h["Vector"]
    )

    # 1. Fitted Royal Velvet Pelvis Chausses (y = 838..1048mm)
    c.rings("velvet", "pelvis", [
        (838, 163, 108, -39),
        (876, 182, 130, -38),
        (945, 179, 137, -34),
        (1005, 168, 132, -30),
        (1048, 154, 114, -25),
    ], n=28)

    for sign, side in SIDES:
        bind = leg(side)

        # Continuous fitted crimson-plum velvet under-hose down to y = 110mm (well below 260mm)
        hose_ys = [110, 148, 220, 312, 378, 445, 506, 544, 588, 682, 769, 865, 932, 990]
        c.sweep("velvet", bind, hose_ys, lambda t, y: hose(sign, t, y, 1.0), n=22)

        # 2. Heavy Royal Crimson-Velvet & Gold Liturgical Tasset Drapes
        # Front opens boldly across the thighs & knees so fluted cuisses, gilded knee-wings
        # and cathedral greaves command the silhouette while crimson velvet flanks the hips & rear!
        def drape_bind(p):
            if p.y > 668.0:
                return between("thigh_" + side, "pelvis", smooth(685.0, 978.0, p.y))
            return between("calf_" + side, "thigh_" + side, smooth(240.0, 640.0, p.y))

        for face_ang, a_start, a_span, base_h in (
            (0.0, 0.62, 1.02, 470.0),   # Dramatic side-flanking liturgical banners (open front!)
            (pi, 0.08, 1.48, 370.0),    # Full royal crimson-plum cathedral rear mantle drape
        ):
            def liturgical_drape(t, v, fa=face_ang, a0=a_start, sp=a_span, bh=base_h):
                cathedral_peak = 78.0 * (sin(t * pi) ** 1.35)
                hem_y = bh - cathedral_peak
                y = lerp(hem_y, 1018.0, v)
                a = fa + sign * (a0 + t * sp)
                pleat = 8.5 * cos(t * 12.0 + v * 1.8) * (1.0 - 0.55 * v)
                w = lerp(252.0, 188.0, v) + pleat
                d = lerp(186.0, 148.0, v) + pleat
                return roundel(a, y, w, d, -36.0)

            v_rows = [0.0, 0.06, 0.16, 0.32, 0.52, 0.72, 0.88, 1.0]
            c.sweep("velvet", drape_bind, v_rows, liturgical_drape, n=18, arc=(0.0, 1.0), flip=sign < 0)

            # Broad chased gold border along the liturgical banner hem & vertical split edges
            c.sweep("gold", drape_bind, [0.0, 0.08],
                    lambda t, v: liturgical_drape(t, v) + Vector((liturgical_drape(t, v).x, 0.0, liturgical_drape(t, v).z + 36.0)).normalized() * 3.4,
                    n=18, arc=(0.0, 1.0), flip=sign < 0)
            for edge_t in (0.0, 1.0):
                _safe_cord(c, Vector, "gold", drape_bind,
                           [liturgical_drape(edge_t, v) for v in v_rows], 4.2, sides=5)
            # Glowing ember liturgical emblem near flanking front banner tip
            if face_ang == 0.0:
                emb_p = liturgical_drape(0.48, 0.16)
                out_n = Vector((emb_p.x, 0.0, emb_p.z + 36.0)).normalized()
                _sanctuary_seal(c, Vector, drape_bind, emb_p + out_n * 3.0, out_n, 16.0, "ember")

        # 3. Layered Articulated Obsidian Cathedral Tassets (3 overlapping outer-thigh plates, y = 650..998mm)
        a_lo = -0.52 if sign > 0 else -2.62
        a_hi = 2.62 if sign > 0 else 0.52
        for i in range(3):
            def tasset(t, v, idx=i):
                cusp = 36.0 * (max(0.0, cos(t - 0.58 * sign)) ** 3)
                y = 650.0 + idx * 84.0 + v * 158.0 - (1.0 - v) * cusp
                flute = 4.5 * cos(6.0 * t)
                return hose(sign, t, y, 16.0 + 13.0 * (1.0 - v) + flute)

            c.sweep("obsidian", bind, [0.0, 0.10, 0.48, 0.86, 1.0], tasset, n=20, arc=(a_lo, a_hi))
            _safe_cord(c, Vector, "gold", bind, [tasset(t, 0.0) for t in samples(a_lo, a_hi, 20)], 4.4, sides=6)
            if i == 1:
                _safe_cord(c, Vector, "ember", bind,
                           [tasset(t, 0.36) + Vector((sin(t) * 2.5, 0.0, cos(t) * 2.5))
                            for t in samples(a_lo + 0.18, a_hi - 0.18, 16)], 2.8, sides=5)
            for ang in (a_lo + 0.22, a_hi - 0.22, 0.58 * sign):
                c.stud("gold", bind, tasset(ang, 0.18), (sin(ang), 0.0, cos(ang)), 6.2)

        # 4. Fluted Obsidian Cuisses (thigh plate, y = 590..815mm)
        def cuisse(t, y):
            ridge = 9.0 * (max(0.0, cos(t)) ** 6) + 3.5 * cos(8.0 * t)
            return hose(sign, t, y, 10.0 + ridge)

        c.sweep("obsidian", bind, [592, 636, 694, 754, 812], cuisse, n=20, arc=(-1.90, 1.90))
        _safe_cord(c, Vector, "gold", bind, [cuisse(0.0, y) for y in (592, 636, 694, 754, 812)], 4.0)

        # 5. Sculpted Cathedral Poleyn (Knee Dome) + Gilded Gothic Knee-Wings
        for s_fb in (1, -1):
            c.stud("obsidian", bind, (sign * 91.0, 548.0, -34.0 + s_fb * 64.0),
                   (0.0, 0.0, float(s_fb)), 84.0 if s_fb > 0 else 72.0, 1.15, 12, 42.0)
        _sanctuary_seal(c, Vector, bind, (sign * 91.0, 549.0, 74.0), (0.0, 0.0, 1.0), 34.0, "ember")

        # Iconic Gilded Gothic Knee-Wing flaring cleanly from the outer side of each knee
        def knee_wing(u, v):
            # u in [-1, 1] runs bottom-to-top along the gothic fan; v in [0, 1] runs inner-to-outer tip
            ang = u * 1.12
            reach = lerp(74.0, 108.0 + 18.0 * (cos(u * pi * 0.5) ** 2), v)
            y = 548.0 + sin(ang) * (54.0 + 16.0 * v)
            x = sign * (91.0 + reach)
            z = -34.0 + cos(ang) * (46.0 + 12.0 * v) - 22.0 * v
            return Vector((x, y, z))

        c.sweep("obsidian", bind, [0.0, 0.35, 0.72, 1.0], knee_wing, n=14, arc=(-1.0, 1.0), flip=sign < 0)
        _safe_cord(c, Vector, "gold", bind, [knee_wing(u, 1.0) for u in samples(-1.0, 1.0, 14)], 4.5, sides=6)
        for u_rib in (-0.65, 0.0, 0.65):
            _safe_cord(c, Vector, "gold", bind, [knee_wing(u_rib, v) for v in samples(0.0, 1.0, 8)], 3.2, sides=5)
        c.stud("ember", bind, knee_wing(0.0, 0.32), (float(sign), 0.0, 0.2), 10.5, 1.25, 4, 8.5)

        # 6. Fluted Obsidian Cathedral Greaves (y = 148..500mm, well below y <= 260mm)
        def greave(t, y):
            shin_keel = 13.0 * (max(0.0, cos(t)) ** 8) + 3.0 * cos(8.0 * t)
            top_arch = 26.0 * cos(t) * smooth(405.0, 500.0, y)
            return hose(sign, t, y + top_arch, 10.0 + shin_keel)

        g_ys = [148, 185, 228, 286, 355, 424, 474, 500]
        c.sweep("obsidian", bind, g_ys, greave, n=22, arc=(-1.92, 1.92))
        _safe_cord(c, Vector, "gold", bind, [greave(0.0, y) for y in g_ys], 4.4, sides=6)
        for s_side in (-1.0, 1.0):
            _safe_cord(c, Vector, "ember", bind,
                       [greave(s_side * 0.24, y) + Vector((0.0, 0.0, 2.2)) for y in g_ys[1:-1]], 2.2, sides=5)
            _safe_cord(c, Vector, "gold", bind,
                       [greave(s_side * 0.72, y) for y in g_ys[1:]], 2.8, sides=5)

        # Gilded greave strapping bands & outer clasp studs
        for strap_y in (232.0, 456.0):
            c.sweep("gold", bind, [strap_y - 10.0, strap_y, strap_y + 10.0],
                    lambda t, y: hose(sign, t, y + sign * 12.0 * sin(t), 12.5), n=20)
            t_b = 0.78 * sign
            c.stud("gold", bind, hose(sign, t_b, strap_y + 8.0, 16.0), (sin(t_b), 0.0, cos(t_b)), 8.0)


def _build_feet(c, h):
    """Pointed gothic obsidian-and-gold armored sabatons (y = 0..368mm) with magma toe ridges & gilded shin plates."""
    SIDES, between, lerp, profile, samples, smooth, Vector = (
        h["SIDES"], h["between"], h["lerp"], h["profile"], h["samples"], h["smooth"], h["Vector"]
    )

    boot_profile = [
        (0, 64, 160, 15), (14, 67, 163, 15), (24, 64, 159, 15),
        (55, 62, 152, 14), (80, 59, 136, 1), (115, 58, 96, -40),
        (150, 59, 75, -67), (204, 62, 70, -70), (282, 71, 79, -64),
        (336, 76, 87, -56), (358, 79, 91, -53),
    ]

    for sign, side in SIDES:
        def bind(p):
            if p.y > 78.0:
                return between("foot_" + side, "calf_" + side, smooth(78.0, 173.0, p.y))
            return between("foot_" + side, "ball_" + side, smooth(19.0, 91.0, p.z))

        def boot(t, y_h, offset=0.0):
            w, depth, z = profile(boot_profile, y_h)
            a, b = sin(t), cos(t)
            # Pointed gothic poulaine toe extension at front of low foot
            toe_point = 24.0 * (max(0.0, b) ** 5) * smooth(112.0, 26.0, y_h)
            heel_taper = 1.0 - 0.16 * max(0.0, -b) * smooth(140.0, 70.0, y_h)
            shape = 1.0 + 0.10 * (sin(2.0 * t) ** 2) * smooth(140.0, 70.0, y_h)
            return Vector((
                sign * 94.0 + a * (w + offset) * shape * heel_taper,
                y_h - 28.0 * (max(0.0, b) ** 2) * smooth(24.0, 80.0, y_h) * smooth(155.0, 80.0, y_h),
                z + b * (depth + offset) * shape + toe_point,
            ))

        # 1. Forged Obsidian Armored Outsole (touching y = 0mm cleanly) + Boot Body (up to y = 354mm)
        c.sweep("obsidian", bind, [0, 5, 14, 20, 24], lambda t, y_h: boot(t, y_h, 3.5), n=24)
        base = len(c.points) - 24 * 5
        c.face("obsidian", tuple(reversed(range(base, base + 24))),
               [(sin(tau * j / 24.0) * 0.2, cos(tau * j / 24.0) * 0.5) for j in reversed(range(24))])

        c.sweep("obsidian", bind, [18, 30, 54, 76, 94, 118, 148, 182, 232, 288, 336, 354], boot, n=24)

        # 2. Five Articulated Pointed Gothic Sabaton Lames + Pointed Poulaine Toe-Cap
        for i in range(5):
            def foot_lame(t, v, idx=i):
                z = 196.0 - 38.0 * idx - 46.0 * v
                # Pointed gothic taper toward the front tip
                x_rad = 70.0 - 36.0 * smooth(128.0, 198.0, z)
                arch_h = 34.0 + 96.0 * smooth(200.0, -18.0, z)
                keel = 7.0 * (max(0.0, cos(t)) ** 5)
                return Vector((
                    sign * 94.0 + x_rad * sin(t),
                    20.0 + (arch_h + 9.0 * (1.0 - v) + keel) * cos(t),
                    z + 10.0 * (max(0.0, cos(t)) ** 4) * (1.0 - v),
                ))

            mat = "gold" if i == 0 else "obsidian"
            c.sweep(mat, bind, [0.0, 0.10, 0.56, 1.0], foot_lame, n=16, arc=(-1.54, 1.54))
            _safe_cord(c, Vector, "gold", bind, [foot_lame(t, 0.0) for t in samples(-1.54, 1.54, 16)], 3.4, sides=5)
            for t_s in (-1.14, 1.14):
                c.stud("gold", bind, foot_lame(t_s, 0.25), (sin(t_s), cos(t_s), 0.0), 4.8)

        # Glowing Magma-Filigree Toe Ridge & V-Filigree Cords along the Instep
        toe_ridge = [
            Vector((sign * 94.0, 32.0 + 102.0 * smooth(202.0, 20.0, z), z))
            for z in samples(198.0, 22.0, 12)
        ]
        _safe_cord(c, Vector, "ember", bind, toe_ridge, [2.6, 3.4, 3.8, 3.8, 3.6, 3.5, 3.4, 3.3, 3.2, 3.0, 2.8, 2.4, 2.0], sides=6)
        for s_v in (-1.0, 1.0):
            v_filigree = [
                Vector((sign * 94.0 + s_v * (4.0 + 38.0 * u),
                        30.0 + 82.0 * (u ** 1.15),
                        lerp(186.0, 54.0, u)))
                for u in samples(0.0, 1.0, 9)
            ]
            _safe_cord(c, Vector, "ember", bind, v_filigree, 2.3, sides=5)

        # 3. Gilded Gothic Heel-Spur & Ankle Cuff
        spur_pts = [
            Vector((sign * 94.0, 62.0, -102.0)),
            Vector((sign * 94.0, 66.0, -124.0)),
            Vector((sign * 94.0, 74.0, -144.0)),
        ]
        _safe_cord(c, Vector, "gold", bind, spur_pts, [8.0, 5.2, 1.8], sides=5)
        c.stud("ember", bind, (sign * 94.0, 66.0, -118.0), (0.0, 0.2, -1.0), 5.0, 1.1, 4, 4.5)

        # Ankle Collar + Upper Velvet-and-Gold Boot Rim (y = 324..358mm)
        for level, mat_band in ((144.0, "obsidian"), (338.0, "velvet")):
            def boot_cuff(t, y_h):
                return boot(t, y_h + cos(t) * 10.0, 9.5)
            c.sweep(mat_band, bind, [level - 22.0, level - 14.0, level + 10.0, level + 16.0], boot_cuff, n=24)
            _safe_cord(c, Vector, "gold", bind, [boot_cuff(t, level + 14.0) for t in samples(-pi, pi, 24)[:-1]], 4.0, closed=True)
            _safe_cord(c, Vector, "gold", bind, [boot_cuff(t, level - 18.0) for t in samples(-pi, pi, 24)[:-1]], 3.2, closed=True)
        _sanctuary_seal(c, Vector, bind, boot(sign * 0.74, 146.0, 12.0), (sign * 0.65, 0.0, 0.76), 12.5, "ember")

        # 4. Tall Gilded Gothic Shin Plate (rising to lancet peak at y = 365mm <= 370mm)
        def shin_plate(t, v):
            front = max(0.0, cos(t))
            # Pointed cathedral lancet crest reaching y = 364mm on front centerline
            top_y = 324.0 + 40.0 * (front ** 3)
            bot_y = 148.0 - 16.0 * (front ** 2)
            y_h = lerp(bot_y, top_y, v)
            keel = 14.0 + 9.0 * (front ** 6) + 3.0 * cos(6.0 * t)
            return boot(t, min(356.0, y_h), keel) + Vector((0.0, max(0.0, y_h - 356.0), 0.0))

        c.sweep("gold", bind, [0.0, 0.14, 0.48, 0.84, 1.0], shin_plate, n=20, arc=(-1.78, 1.78))
        # Recessed obsidian fluted shin face sitting inside the gilded frame
        c.sweep("obsidian", bind, [0.08, 0.36, 0.70, 0.90],
                lambda t, v: shin_plate(t, v) + Vector((sin(t) * 2.4, 0.0, cos(t) * 2.8)),
                n=16, arc=(-1.32, 1.32))
        # Gilded perimeter rim & glowing vertical magma-filigree shin channel
        _safe_cord(c, Vector, "gold", bind, [shin_plate(t, 1.0) for t in samples(-1.78, 1.78, 20)], 3.8, sides=6)
        _safe_cord(c, Vector, "ember", bind,
                   [shin_plate(0.0, v) + Vector((0.0, 0.0, 4.2)) for v in samples(0.10, 0.92, 10)], 3.2, sides=5)
        for s_ch in (-1.0, 1.0):
            # Gilded cathedral chevron ribs on the shin plate
            chev = [
                shin_plate(s_ch * lerp(0.08, 1.10, u), lerp(0.76, 0.44, u)) + Vector((s_ch * 2.0, 0.0, 3.2))
                for u in samples(0.0, 1.0, 8)
            ]
            _safe_cord(c, Vector, "gold", bind, chev, 3.0, sides=5)


def build_pieces(Cut, materials: dict, glove_pat, helpers: dict) -> dict[str, object]:
    """Construct all five Caldera Sovereign armor slots using obsidian/gold/ember/velvet."""
    _ = materials  # Material keys are bound by Cut.finish() against this dict.
    pieces = {
        "head": Cut(),
        "chest": Cut(),
        "hands": Cut(),
        "legs": Cut(),
        "feet": Cut(),
    }
    _build_head(pieces["head"], helpers)
    _build_chest(pieces["chest"], helpers)
    _build_hands(pieces["hands"], glove_pat, helpers)
    _build_legs(pieces["legs"], helpers)
    _build_feet(pieces["feet"], helpers)
    return pieces
