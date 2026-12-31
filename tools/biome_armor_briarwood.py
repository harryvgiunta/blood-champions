"""Briarwood Biome Unique Endgame Armor Set: Thornwarden's Vestments.

Standalone module providing:
- ``SET_ID`` and ``SET_META`` (ArmorFlair roles & ArmorLoot unique entries)
- ``paint_textures(out_dir)``: seamless 1024x1024 PBR maps (albedo, OpenGL +Y
  tangent normal, linear glTF ORM) in pure NumPy/Pillow/SciPy (no ``bpy``).
- ``build_pieces(Cut, materials, glove_pat, helpers)``: sculpted Ranger-rig
  ``head``, ``chest``, ``hands``, ``legs``, and ``feet`` geometry using only
  material keys ``"bark"``, ``"cloth"``, ``"brass"``, and ``"bone"``.
"""
from __future__ import annotations

from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import numpy as np


SET_ID = "briarwood"

SET_META = {
    "name": "Thornwarden",
    "biome": "wilderness",
    "abbrev": "BRI",
    "head_dr": 0.42,
    "body_dr": 0.28,
    "min_level": 20,
    "materials": [
        {"key": "bark",  "name": "M_Briar_Bark",  "role": "ROLE_PLATE"},
        {"key": "cloth", "name": "M_Briar_Cloth", "role": "ROLE_CLOTH"},
        {"key": "brass", "name": "M_Briar_Brass", "role": "ROLE_FITTINGS"},
        {"key": "bone",  "name": "M_Briar_Bone",  "role": "ROLE_BONE"},
    ],
    "uniques": [
        {
            "id": "briar_crown_of_the_stag",
            "name": "Thornwarden's Antler Crown",
            "item_id": "armor_briarwood_head",
            "slot": "head",
            "min_level": 28,
            "flavor": "Woven of bleached stag bone and living ironoak; the forest's dead bow to its shadowed brow.",
            "stats": {
                "max_hp_flat": 85.0,
                "damage_taken_mult": -0.09,
                "spell_damage_mult": 0.22,
                "minion_life_mult": 0.40,
                "dot_damage_mult": 0.26,
                "trigger_raise_dead_on_kill": 0.22,
                "all_skills": 1.0,
            },
            "grants": {"bone_prison": 1},
            "skill_bonus": {"raise_dead": 2, "soul_harvest": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "briar_heartwood_cuirass",
            "name": "Heartwood Bark-Cuirass",
            "item_id": "armor_briarwood_chest",
            "slot": "chest",
            "min_level": 36,
            "flavor": "Layered ironoak plates knotted with lich-bone and mossy velvet; blades snag on its briars and bleed dry.",
            "stats": {
                "max_hp_flat": 135.0,
                "max_hp_mult": 0.14,
                "damage_taken_flat": -8.0,
                "damage_taken_mult": -0.11,
                "flat_heal_on_kill": 6.0,
                "minion_damage_mult": 0.34,
                "trigger_corpse_explosion_on_kill": 0.26,
            },
            "grants": {"corpse_explosion": 1},
            "skill_bonus": {"corpse_explosion": 2, "bone_shrapnel": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "briar_thornvine_grips",
            "name": "Thornvine Vambraces",
            "item_id": "armor_briarwood_hands",
            "slot": "hands",
            "min_level": 24,
            "flavor": "Verdigris briar-claws laced over dark bark-hide; every loose or slash drags barbed thorns behind it.",
            "stats": {
                "power": 10.0,
                "attack_mult": 0.16,
                "crit_chance": 0.11,
                "crit_mult_flat": 0.34,
                "dot_damage_mult": 0.30,
                "arrow_damage_mult": 0.22,
                "trigger_fan_knives_on_hit": 0.18,
            },
            "grants": {"fan_of_knives": 1},
            "skill_bonus": {"fan_of_knives": 2, "barrage": 2},
        },
        {
            "id": "briar_rootbound_greaves",
            "name": "Rootbound Watcher Tassets",
            "item_id": "armor_briarwood_legs",
            "slot": "legs",
            "min_level": 44,
            "flavor": "Split grave-moss panels over ironoak cuisses; marrow splinters leap from every stride.",
            "stats": {
                "max_hp_flat": 105.0,
                "stamina": 240.0,
                "dodge_chance": 0.11,
                "damage_moving": 0.28,
                "pierce": 2.0,
                "skill_cd_mult": -0.12,
                "trigger_bone_spear_on_hit": 0.18,
            },
            "grants": {"bone_spear": 2},
            "skill_bonus": {"bone_spear": 3, "ambush": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "briar_mossstep_sabatons",
            "name": "Moss-Strider Sabatons",
            "item_id": "armor_briarwood_feet",
            "slot": "feet",
            "min_level": 20,
            "flavor": "Ironoak-shod boots bound in verdigris spurs that leave no track upon the forest loam.",
            "stats": {
                "move_mult": 0.20,
                "dodge_chance": 0.10,
                "stamina_regen": 0.24,
                "stamina_on_kill": 50.0,
                "air_jumps": 1.0,
                "bow_draw_mult": 0.18,
                "trigger_arrow_rain_on_hit": 0.12,
            },
            "grants": {"ambush": 1},
            "skill_bonus": {"ambush": 2, "arrow_rain": 1},
        },
    ],
}


# ---------------------------------------------------------------------------
# Procedural 1024x1024 seamless PBR texture synthesis
# ---------------------------------------------------------------------------

_SIZE = 1024
_TAU = 2.0 * np.pi
_U = (np.arange(_SIZE, dtype=np.float32)[None, :] + 0.5) / _SIZE
_V = _U.T


def _smoothstep(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _mix(a, b, amount: np.ndarray) -> np.ndarray:
    a_arr = np.asarray(a, dtype=np.float32)
    b_arr = np.asarray(b, dtype=np.float32)
    return a_arr + (b_arr - a_arr) * amount[..., None]


def _axis(coord: np.ndarray, count: int, offset: float):
    q = coord * count + offset
    cell = np.floor(q)
    return cell.astype(np.int32) % count, q - cell


def _noise(rng, nx: int, ny: int, u: np.ndarray = _U, v: np.ndarray = _V) -> np.ndarray:
    """Periodic signed value noise in [-1, 1] seamlessly tiling on [0, 1)^2."""
    grid = 2.0 * rng.random((ny, nx), dtype=np.float32) - 1.0
    ox, oy = rng.random(2, dtype=np.float32)
    i, x = _axis(u, nx, float(ox))
    j, y = _axis(v, ny, float(oy))
    ii, jj = (i + 1) % nx, (j + 1) % ny
    x = x * x * (3.0 - 2.0 * x)
    y = y * y * (3.0 - 2.0 * y)
    a = grid[j, i] + x * (grid[j, ii] - grid[j, i])
    b = grid[jj, i] + x * (grid[jj, ii] - grid[jj, i])
    return a + y * (b - a)


def _fbm(rng, x: int, y: int, u: np.ndarray = _U, v: np.ndarray = _V) -> np.ndarray:
    return (
        _noise(rng, x, y, u, v)
        + 0.50 * _noise(rng, 2 * x + 1, 2 * y + 1, u, v)
        + 0.25 * _noise(rng, 5 * x, 5 * y, u, v)
    )


def _voronoi(rng, nx: int, ny: int, u: np.ndarray, v: np.ndarray):
    """Periodic cellular Voronoi: nearest distance, edge gap, and cell tone."""
    sites = rng.random((3, ny, nx), dtype=np.float32)
    i, x = _axis(u, nx, 0.31)
    j, y = _axis(v, ny, 0.67)
    first = np.full((_SIZE, _SIZE), 10.0, dtype=np.float32)
    second = first.copy()
    tone = np.zeros_like(first)
    for dy in (-1, 0, 1):
        row = (j + dy) % ny
        for dx in (-1, 0, 1):
            col = (i + dx) % nx
            du = x - dx - 0.14 - 0.72 * sites[0, row, col]
            dv = y - dy - 0.14 - 0.72 * sites[1, row, col]
            d = du * du + dv * dv
            closer = d < first
            second = np.where(closer, first, np.minimum(second, d))
            tone = np.where(closer, sites[2, row, col], tone)
            np.minimum(first, d, out=first)
    r1 = np.sqrt(first)
    return r1, np.sqrt(second) - r1, tone - 0.5


def _scuffs(rng, count: int) -> np.ndarray:
    """Wrapped micro-scratches and tool scores."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter
    pad = 96
    marks = Image.new("L", (_SIZE + 2 * pad, _SIZE + 2 * pad))
    draw = ImageDraw.Draw(marks)
    for _ in range(count):
        ang = rng.uniform(0.0, np.pi)
        dx, dy = np.cos(ang), np.sin(ang)
        cx, cy = rng.uniform(0.0, _SIZE, 2) + pad
        for _ in range(int(rng.integers(1, 4))):
            length = rng.uniform(8.0, 68.0)
            off = rng.normal(0.0, 3.0)
            px, py = cx + dy * off, cy - dx * off
            ink = int(rng.uniform(75, 245))
            for t in np.arange(-length, length, 4.0):
                if rng.random() < 0.14:
                    continue
                x0, y0 = px + t * dx, py + t * dy
                val = int(ink * max(0.0, 1.0 - (t / length) ** 2))
                draw.line((x0, y0, x0 + 4.0 * dx, y0 + 4.0 * dy), val)
    arr = np.array(marks)
    for view in (arr, arr.T):
        for src, dst in ((0, _SIZE), (_SIZE + pad, pad)):
            edge = view[dst:dst + pad]
            np.maximum(edge, view[src:src + pad], out=edge)
    return gaussian_filter(arr[pad:-pad, pad:-pad].astype(np.float32) / 255.0, 0.55, mode="wrap")


# Half-diamond briar-vine & thorn motifs (mirror across x=0, half-drop repeat).
# Each entry: (stroke_width_or_0_for_fill, start_xy, *cubic_bezier_6tuples).
_THORN_DAMASK = (
    # Primary sweeping briar stem arching from base to crown
    (4, (0, 244), (10, 198, 68, 184, 88, 134), (96, 98, 44, 72, 16, 48), (6, 36, 2, 18, 0, 6)),
    # Secondary inner curling tendril
    (3, (64, 152), (44, 148, 22, 134, 24, 110), (26, 88, 54, 92, 52, 114)),
    # Sharp outer briar thorns budding along the main vine
    (0, (82, 144), (96, 146, 108, 136, 114, 122), (102, 128, 92, 128, 86, 124)),
    (0, (54, 82), (72, 74, 86, 62, 92, 46), (76, 56, 62, 64, 46, 68)),
    (0, (36, 184), (56, 192, 72, 196, 82, 188), (66, 182, 52, 174, 44, 168)),
    # Stylized woodland oak-leaf cluster tucked inside the vine curve
    (0, (0, 196), (14, 182, 26, 166, 22, 148), (12, 158, 6, 166, 0, 172)),
    (0, (0, 142), (16, 126, 28, 102, 18, 80), (10, 94, 4, 108, 0, 118)),
    # Crown bud & thorn finial
    (0, (0, 60), (12, 52, 24, 38, 18, 24), (8, 34, 4, 42, 0, 46)),
)

_BRIAR_FILIGREE = (
    # Heavy intertwined thorny brass scroll
    (5, (0, 236), (14, 186, 84, 176, 86, 128), (88, 84, 24, 88, 30, 124),
     (36, 154, 68, 134, 54, 118)),
    # Inner hooked thorn spiral
    (3, (0, 112), (8, 90, 34, 84, 44, 72), (24, 70, 8, 52, 0, 24)),
    # Barbed thorn spurs
    (0, (82, 138), (98, 136, 110, 126, 114, 110), (98, 118, 90, 118, 84, 112)),
    (0, (56, 178), (74, 186, 88, 182, 94, 170), (76, 172, 66, 166, 62, 158)),
    (0, (24, 82), (42, 68, 52, 52, 48, 36), (34, 50, 24, 62, 14, 70)),
    # Small diamond rosette berry in the curl center
    (0, (52, 114), (42, 116, 42, 130, 52, 132), (62, 130, 62, 116, 52, 114)),
    # Lower cross-tendril
    (3, (0, 246), (18, 224, 48, 206, 66, 186)),
)


def _ornament_sdf(pattern, repeat: int, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Signed distance in output texels to a seamless half-drop motif."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import distance_transform_edt, map_coordinates
    res = 512
    tile = Image.new("1", (res, res))
    draw = ImageDraw.Draw(tile)
    t = np.linspace(0.0, 1.0, 24, dtype=np.float32)[:, None]
    basis = np.hstack(((1.0 - t) ** 3, 3.0 * t * (1.0 - t) ** 2, 3.0 * t ** 2 * (1.0 - t), t ** 3))
    for width, start, *knots in pattern:
        pts_raw = []
        cur = start
        for knot in knots:
            seg = basis @ np.reshape((*cur, *knot), (4, 2))
            pts_raw.extend(seg)
            cur = knot[-2:]
        for ox, oy in ((0, 0), (0, res), (res, 0), (res, res), (res // 2, res // 2)):
            for sign in (-1, 1):
                pts = [(round(ox + sign * float(x) * 2.0), round(oy + (float(y) - 128.0) * 2.0))
                       for x, y in pts_raw]
                if width:
                    draw.line(pts, 1, width=2 * width, joint="curve")
                else:
                    draw.polygon(pts, 1)
    pad = 72
    mask = np.pad(np.asarray(tile, dtype=bool), pad, mode="wrap")
    sdf = distance_transform_edt(~mask) - distance_transform_edt(mask)
    sdf = sdf[pad:-pad, pad:-pad].astype(np.float32) * (_SIZE / float(res * repeat))
    coords = (v * float(res * repeat), u * float(res * repeat))
    return map_coordinates(sdf, coords, order=1, mode="grid-wrap")


def _normal_from_height(height: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """OpenGL tangent-space normal (+Y = image UP) with periodic wrapping."""
    h = (height * strength).astype(np.float32)
    smooth_h = h * 0.5
    for axis in (0, 1):
        smooth_h += 0.125 * (np.roll(h, 1, axis) + np.roll(h, -1, axis))
    nx = 0.5 * (np.roll(smooth_h, 1, 1) - np.roll(smooth_h, -1, 1))
    ny = 0.5 * (np.roll(smooth_h, -1, 0) - np.roll(smooth_h, 1, 0))
    inv = 127.5 / np.sqrt(1.0 + nx * nx + ny * ny)
    return np.stack((127.5 + nx * inv, 127.5 + ny * inv, 127.5 + inv), axis=-1)


def _pack_maps(color, height, rough, cavity, metal=0.0, normal_strength: float = 1.0):
    from PIL import Image
    orm = np.empty_like(color)
    orm[..., 0] = 255.0 * np.clip(1.0 - cavity, 0.22, 1.0)
    orm[..., 1] = 255.0 * np.clip(rough, 0.14, 0.97)
    orm[..., 2] = 255.0 * np.clip(metal, 0.0, 1.0)
    normal = _normal_from_height(height, normal_strength)
    return tuple(
        Image.fromarray(np.clip(field + 0.5, 0.0, 255.0).astype(np.uint8), mode="RGB")
        for field in (color, normal, orm)
    )


def _paint_bark(rng):
    """Deeply furrowed ironoak bark scales with mossy crevices and woodgrain knots."""
    # Strong organic domain warp + swirling woodgrain knots bending vertical furrows.
    warp_u = 0.026 * _fbm(rng, 4, 3) + 0.008 * _noise(rng, 14, 7)
    warp_v = 0.018 * _fbm(rng, 4, 5)
    u = _U + warp_u
    v = _V + warp_v
    knot_bump = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    knot_ring = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    for ku, kv, rx, ry, twist in ((0.27, 0.34, 0.12, 0.18, 0.036),
                                  (0.75, 0.72, 0.10, 0.15, -0.030)):
        du = np.sin(np.pi * (_U - ku)) / rx
        dv = np.sin(np.pi * (_V - kv)) / ry
        r2 = du * du + dv * dv
        env = np.exp(-r2)
        u = u + twist * dv * env
        v = v - twist * 0.42 * du * env
        ring = 0.5 + 0.5 * np.cos(10.0 * np.sqrt(r2 + 0.03))
        knot_bump += env * (0.55 + 0.45 * ring)
        knot_ring += env * ring

    # Deep craggy vertical ridges (ridged fBm) + fractured overlapping bark plates.
    u_crag = u + 0.011 * _noise(rng, 22, 16, u, v)
    v_crag = v + 0.009 * _noise(rng, 16, 22, u, v)
    r_a = 1.0 - np.abs(_noise(rng, 22, 4, u_crag, v_crag))
    r_b = 1.0 - np.abs(_noise(rng, 46, 8, u_crag, v_crag))
    r_c = 1.0 - np.abs(_noise(rng, 96, 16, u_crag, v_crag))
    ridge_field = 0.52 * (r_a ** 1.6) + 0.32 * (r_b ** 1.4) + 0.16 * r_c
    furrow = _smoothstep(0.46, 0.14, ridge_field)
    deep_fissure = _smoothstep(0.30, 0.08, ridge_field)

    # Secondary fractured bark scale platelets (heavily warped so no clean polygons show).
    rad, seam, plate_tone = _voronoi(rng, 24, 7, u_crag + 0.012 * r_b, v_crag)
    plate_split = _smoothstep(0.14, 0.0, seam) * _smoothstep(0.10, 0.65, 1.0 - r_a)
    crevice = np.clip(0.75 * deep_fissure + 0.62 * plate_split + 0.25 * furrow, 0.0, 1.0)

    # High-frequency fibrous bark grain, rough corky micro-pitting, and horizontal checks.
    fibres = (
        0.55 * _noise(rng, 190, 22, u, v)
        + 0.30 * _noise(rng, 340, 44, u, v)
        + 0.15 * _noise(rng, 512, 96, u, v)
    )
    cork = _noise(rng, 240, 240, _U, _V)
    cross_check = _smoothstep(0.74, 1.02, _noise(rng, 20, 110, u, v) + 0.38 * _noise(rng, 42, 220, u, v))
    cross_check *= (1.0 - 0.6 * deep_fissure)

    # Organic clustered moss nestled only in selected deep crevices & knot pockets.
    moss_patch = _fbm(rng, 4, 4) + 0.45 * _noise(rng, 13, 13)
    moss_mask = _smoothstep(0.14, 0.78, moss_patch)
    moss = _smoothstep(0.24, 0.72, crevice + 0.24 * moss_patch) * moss_mask
    lichen_grain = _noise(rng, 48, 48) + 0.55 * _noise(rng, 116, 116)
    lichen = _smoothstep(0.84, 1.18, lichen_grain + 0.25 * ridge_field) * (1.0 - crevice) * _smoothstep(0.15, 0.85, moss_patch)

    # Ironoak palette: deep charred umber fissures #241b13 -> gnarled bark #4a3b2c..#7a6850.
    scale_tone = np.clip(
        0.25 + 0.48 * ridge_field + 0.18 * plate_tone + 0.14 * fibres + 0.06 * cork
        + 0.20 * knot_bump - 0.24 * furrow - 0.16 * cross_check,
        0.0, 1.0,
    )
    color = _mix((48, 37, 27), (126, 108, 84), scale_tone)
    color = _mix(color, (148, 132, 106), 0.28 * _smoothstep(0.68, 0.96, ridge_field) * (1.0 - crevice))
    color = _mix(color, (66, 48, 33), 0.32 * knot_ring)
    color = _mix(color, (28, 21, 16), 0.84 * deep_fissure + 0.55 * plate_split + 0.36 * cross_check)
    color = _mix(color, _mix((36, 54, 34), (78, 106, 62), np.clip(0.45 + 0.45 * cork + 0.3 * moss_patch, 0.0, 1.0)), 0.84 * moss)
    color = _mix(color, (154, 178, 124), 0.78 * lichen)

    height = (
        1.65 * ridge_field
        + 0.55 * (1.0 - 0.45 * rad)
        + 0.42 * plate_tone
        + 0.40 * fibres
        + 0.14 * cork
        + 0.65 * knot_bump
        - 2.25 * deep_fissure
        - 1.45 * plate_split
        - 0.68 * furrow
        - 0.52 * cross_check
        + 0.28 * moss
        + 0.22 * lichen
    )
    rough = 0.70 - 0.12 * scale_tone + 0.16 * crevice + 0.16 * moss + 0.12 * lichen + 0.06 * cross_check
    cavity = np.clip(0.44 * deep_fissure + 0.30 * plate_split + 0.16 * furrow + 0.10 * cross_check, 0.0, 0.76)
    # Iron-infused heartwood bark averages ~0.08 metallic on ridges, 0.0 in moss & deep splits.
    metal = np.clip(0.115 * (1.0 - 0.85 * crevice) * (1.0 - moss) * (0.65 + 0.35 * scale_tone), 0.0, 0.13)
    return _pack_maps(color, height, rough, cavity, metal, normal_strength=1.65)


def _paint_cloth(rng):
    """Heavy woven briar-moss damask twill with sage-lichen flecks and thorn motifs."""
    dye = _fbm(rng, 5, 6)
    u = _U + 0.0034 * dye + 0.0007 * _noise(rng, 29, 24)
    v = _V + 0.0038 * _fbm(rng, 6, 4) + 0.0007 * _noise(rng, 25, 31)

    d = _ornament_sdf(_THORN_DAMASK, 4, u, v)
    satin = _smoothstep(1.1, -1.1, d)
    welt = _smoothstep(2.6, 0.2, np.abs(d - 3.4))

    # 2/2 diagonal twill ground switching to longer satin weft floats in the thorn damask.
    a, b = u * 268.0, v * 252.0
    twill = np.cos((_TAU / 4.0) * (a - b))
    over = _smoothstep(-0.52, 0.38, twill + 0.28 - 0.88 * satin)
    warp, weft = np.cos(_TAU * a), np.cos(_TAU * b)
    weave = over * warp + (1.0 - over) * weft
    yarn = over * _noise(rng, 286, 16, u, _V) + (1.0 - over) * _noise(rng, 16, 274, _U, v)
    lint = _smoothstep(0.68, 1.12, yarn + 0.34 * _noise(rng, 440, 460) + 0.18 * dye)

    # Subtle woodland sage-lichen flecks & damp loam shading.
    lichen_field = _noise(rng, 38, 38) + 0.55 * _noise(rng, 88, 92) + 0.3 * dye
    lichen = _smoothstep(0.76, 1.16, lichen_field)
    damp = _smoothstep(0.20, 1.05, _fbm(rng, 4, 5))

    # Mossy forest velvet palette: #2b3c2c -> #5d784d with sage-lichen #9ab27c highlights.
    tone = np.clip(0.34 + 0.26 * dye + 0.42 * satin - 0.16 * damp, 0.0, 1.0)
    color = _mix((41, 58, 42), (96, 124, 79), tone)
    color = _mix(color, (118, 146, 96), 0.32 * satin * (0.5 + 0.5 * dye))
    color += (3.8 * weave + 4.5 * yarn + 1.8 * twill + 12.0 * lint - 6.0 * welt)[..., None]
    color = _mix(color, (154, 178, 124), 0.64 * lichen)

    height = (
        0.34 * dye
        + 0.26 * weave
        + 0.10 * twill
        + 0.12 * yarn
        + 0.16 * lint
        + 0.56 * _smoothstep(2.4, -1.2, d)
        - 0.18 * welt
        + 0.12 * lichen
    )
    gap = (1.0 - warp) * (1.0 - weft) * 0.25
    rough = np.clip(0.87 - 0.08 * satin + 0.03 * yarn + 0.04 * lint + 0.04 * gap + 0.03 * lichen, 0.78, 0.92)
    cavity = np.clip(0.16 * gap + 0.09 * welt + 0.06 * damp, 0.0, 0.45)
    return _pack_maps(color, height, rough, cavity, metal=0.0, normal_strength=1.25)


def _paint_brass(rng):
    """Hammered verdigris-patinated bronze embossed with intertwining thorny briar vines."""
    roll = _fbm(rng, 6, 5)
    # Soft hammered peen dimples via periodic Voronoi cell domes.
    peen_r, peen_seam, peen_tone = _voronoi(rng, 22, 22, _U, _V)
    dimple = (1.0 - np.clip(peen_r * 1.15, 0.0, 1.0)) ** 2
    u = _U + 0.0018 * roll + 0.0008 * _noise(rng, 24, 24)
    v = _V + 0.0015 * _fbm(rng, 7, 8)

    d = _ornament_sdf(_BRIAR_FILIGREE, 5, u, v)
    emboss = _smoothstep(2.2, -1.2, d)
    chased = _smoothstep(2.8, 0.0, np.abs(d - 2.6))
    ridge_hi = _smoothstep(-0.8, -3.5, d)

    brush = _noise(rng, 340, 11, u, _V) + 0.48 * _noise(rng, 180, 6, u + 0.01 * roll, _V)
    grit = _noise(rng, 290, 295)
    pits = _smoothstep(0.80, 1.24, grit + 0.30 * roll)
    score = _scuffs(rng, 88)

    # Tarnish and verdigris copper patina settling into chased recesses & pits.
    tarnish = _smoothstep(-0.18, 1.18, 0.48 * roll + 0.52 * peen_tone + 0.34 * grit + 0.72 * chased)
    verdigris = _smoothstep(0.45, 1.18, 0.88 * chased + 0.42 * pits + 0.34 * tarnish - 0.58 * ridge_hi)
    verdigris *= (1.0 - 0.78 * ridge_hi)

    # Antique bronze #8f7a44 -> burnished gold-bronze #baa25f + verdigris #558468.
    color = _mix((140, 118, 65), (196, 170, 100), np.clip(0.34 + 0.52 * emboss + 0.24 * ridge_hi, 0.0, 1.0))
    color += (6.0 * roll + 5.0 * peen_tone + 4.0 * brush + 28.0 * score - 14.0 * pits)[..., None]
    color = _mix(color, (84, 62, 34), 0.44 * tarnish + 0.34 * chased)
    color = _mix(color, _mix((62, 112, 88), (96, 146, 116), np.clip(0.5 + 0.4 * grit, 0.0, 1.0)), 0.88 * verdigris)

    height = (
        0.55 * roll
        - 0.48 * dimple
        + 0.16 * _smoothstep(0.18, 0.0, peen_seam)
        + 0.06 * brush
        + 1.30 * emboss
        + 0.35 * ridge_hi
        - 0.94 * chased
        - 0.44 * score
        - 0.32 * pits
        + 0.16 * verdigris
    )
    rough = (
        0.30 - 0.06 * ridge_hi - 0.04 * brush + 0.04 * dimple
        + 0.13 * tarnish + 0.38 * verdigris + 0.16 * score + 0.14 * pits
    )
    cavity = np.clip(0.28 * chased + 0.14 * pits + 0.08 * dimple, 0.0, 0.60)
    # High metallic bronze (~0.85 mean), dipping inside chalky verdigris crevices.
    metal = np.clip(0.95 - 0.08 * tarnish - 0.60 * verdigris - 0.16 * pits, 0.18, 0.96)
    return _pack_maps(color, height, rough, cavity, metal, normal_strength=1.40)


def _paint_bone(rng):
    """Aged bleached stag-antler & Lich-bone with porous marrow grain and hairline cracks."""
    from scipy.spatial import cKDTree
    marrow = _fbm(rng, 5, 3)
    u = _U + 0.014 * marrow + 0.003 * _noise(rng, 18, 10)
    v = _V + 0.009 * _fbm(rng, 4, 5)

    # Longitudinal stag-antler vascular fluting & fine osteon grain.
    flutes = (
        0.58 * _noise(rng, 28, 4, u, v)
        + 0.32 * _noise(rng, 68, 8, u, v)
        + 0.18 * (1.0 - np.abs(_noise(rng, 18, 3, u, v)))
    )
    striae = _noise(rng, 154, 16, u, v) + 0.48 * _noise(rng, 310, 34, u, v)
    micro_grain = _noise(rng, 320, 190, u, v) + 0.45 * _noise(rng, 480, 340, _U, _V)
    pore_band = _smoothstep(-0.15, 0.85, marrow + 0.4 * _noise(rng, 14, 10))
    pores = _smoothstep(0.76, 1.18, micro_grain + 0.30 * striae) * (0.35 + 0.65 * pore_band)

    # Crisp fine hairline stress cracks along osteon grain.
    craze_a = _noise(rng, 11, 5, u, v) + 0.14 * _noise(rng, 38, 22, u, v)
    craze_b = _noise(rng, 8, 13, u + 0.37, v + 0.21) + 0.12 * _noise(rng, 32, 42, u, v)
    hairline = np.maximum(
        _smoothstep(0.026, 0.0, np.abs(craze_a)) * _smoothstep(0.18, 0.82, marrow),
        _smoothstep(0.022, 0.0, np.abs(craze_b)) * _smoothstep(0.28, 0.88, -marrow),
    )

    # Subtle weathered antler pearling nodules along ridge crests.
    sites = rng.random((3400, 2)) * (64.0, 64.0)
    pts = np.stack(((u * 64.0) % 64.0, (v * 64.0) % 64.0), axis=-1)
    pearl_d = cKDTree(sites, boxsize=(64.0, 64.0)).query(pts, k=1)[0].astype(np.float32)
    pearl = _smoothstep(0.38, 0.0, pearl_d) * _smoothstep(0.12, 0.78, flutes)

    # Bleached stag-antler & Lich-bone palette: #efe7d4 -> #d4cbb4 -> sepia-moss grooves.
    age = np.clip(0.28 + 0.24 * marrow - 0.18 * flutes + 0.11 * striae + 0.34 * pores + 0.56 * hairline, 0.0, 1.0)
    color = _mix((239, 231, 212), (176, 162, 132), age)
    color = _mix(color, (218, 210, 188), 0.38 * pearl)
    color = _mix(color, (82, 70, 52), 0.84 * hairline + 0.42 * pores)
    # Faint trace of forest moss stain in deepest vascular flutes.
    damp_groove = _smoothstep(-0.28, -0.88, flutes) * _smoothstep(0.05, 0.85, marrow)
    color = _mix(color, (94, 106, 78), 0.36 * damp_groove)

    height = (
        0.78 * flutes
        + 0.36 * marrow
        + 0.24 * striae
        + 0.34 * pearl
        + 0.07 * micro_grain
        - 0.72 * pores
        - 0.92 * hairline
    )
    rough = np.clip(0.45 + 0.14 * age + 0.08 * pores + 0.07 * hairline - 0.04 * pearl, 0.45, 0.65)
    cavity = np.clip(0.24 * pores + 0.34 * hairline + 0.12 * damp_groove, 0.0, 0.60)
    return _pack_maps(color, height, rough, cavity, metal=0.0, normal_strength=1.75)


def paint_textures(out_dir: Path) -> dict[str, dict[str, Path]]:
    """Generate seamless 1024x1024 PBR maps for all 4 Briarwood materials."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    recipes = (
        ("bark", _paint_bark),
        ("cloth", _paint_cloth),
        ("brass", _paint_brass),
        ("bone", _paint_bone),
    )
    result: dict[str, dict[str, Path]] = {}
    for index, (key, recipe) in enumerate(recipes):
        rng = np.random.default_rng(0xB41A7000 + index)
        albedo, normal, orm = recipe(rng)
        paths: dict[str, Path] = {}
        for channel, image in (("albedo", albedo), ("normal", normal), ("orm", orm)):
            path = out_dir / f"{key}_{channel}.png"
            image.save(path)
            paths[channel] = path
        result[key] = paths
    return result


# ---------------------------------------------------------------------------
# Procedural 3D Armor Sculpting (mm, Y-up, Z-forward in Ranger T-pose)
# ---------------------------------------------------------------------------

def _safe_cord(c, mat, bind, points, radius, sides=6, closed=False, Vector=None):
    """Call Cut.cord after filtering consecutive duplicates and validating radii."""
    pts = [Vector(p) for p in points]
    is_seq = isinstance(radius, (tuple, list))
    rads = list(radius) if is_seq else [float(radius)] * len(pts)
    clean_pts = []
    clean_rads = []
    for p, r in zip(pts, rads):
        if clean_pts and (p - clean_pts[-1]).length < 0.25:
            continue
        clean_pts.append(p)
        clean_rads.append(max(0.55, float(r)))
    if closed and len(clean_pts) > 2 and (clean_pts[0] - clean_pts[-1]).length < 0.25:
        clean_pts.pop()
        clean_rads.pop()
    min_len = 3 if closed else 2
    if len(clean_pts) < min_len:
        return
    c.cord(mat, bind, clean_pts, clean_rads if is_seq else clean_rads[0], sides=sides, closed=closed)


def _briar_brooch(c, bind, center, normal, size, Vector, outer="brass", core="bone", inner="cloth"):
    """Layered Briarwood Lich-relic medallion with verdigris bezel and bone crest."""
    n = Vector(normal).normalized()
    p = Vector(center)
    c.stud(outer, bind, p, n, size, 1.24, 6, size * 0.30)
    c.stud(core, bind, p + n * (size * 0.22), n, size * 0.74, 1.28, 6, size * 0.28)
    c.stud(inner, bind, p + n * (size * 0.44), n, size * 0.42, 1.32, 6, size * 0.26)


def _thorn_spike(c, mat, bind, base, tip, r_base, r_tip, Vector, sides=5, bend=None):
    """Curved tapered thorn/bone barb rendered as a clean 4-station cord."""
    p0 = Vector(base)
    p3 = Vector(tip)
    mid = p0 + (p3 - p0) * 0.5
    if bend is not None:
        mid = mid + Vector(bend)
    pts = [
        p0,
        p0 * 0.68 + mid * 0.32,
        mid * 0.58 + p3 * 0.42,
        p3,
    ]
    rads = [r_base, r_base * 0.78, max(r_tip * 1.45, r_base * 0.42), r_tip]
    _safe_cord(c, mat, bind, pts, rads, sides=sides, closed=False, Vector=Vector)


def _build_head(Cut, helpers):
    """Crowned mossy briar-cowl, gnarled ironoak visor-brow, and twin stag antlers.

    Strictly clamped to y <= 1935mm and horizontal radial <= 190mm around (0, 1730, -10).
    """
    SIDES = helpers["SIDES"]
    hood = helpers["hood"]
    lerp = helpers["lerp"]
    roundel = helpers["roundel"]
    smooth = helpers["smooth"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    c = Cut()

    # 1. Fitted mossy briar-cowl hugging the head with organic drape folds.
    cowl_rows = [
        (1486, 150, 140, -20, 0.14),
        (1530, 132, 126, -18, 0.24),
        (1576, 115, 119, -15, 0.50),
        (1620, 108, 119, -13, 0.85),
        (1686, 110, 124, -13, 0.94),
        (1744, 109, 125, -14, 0.78),
        (1784, 104, 122, -15, 0.46),
        (1808,  96, 116, -16, 0.020),
    ]

    def cowl_pt(u, row):
        y, w, d, z, gap = row
        t = pi + (pi - gap) * u
        fold = 3.2 * sin(t * 11.0 + y * 0.013) * smooth(1765, 1515, y)
        back = max(0.0, -cos(t)) ** 2
        drape_d = 14.0 * back * sin(pi * smooth(1515, 1808, y))
        return roundel(t, y, w + fold, d + fold + drape_d, z)

    c.sweep("cloth", hood, cowl_rows, cowl_pt, n=32, arc=(-1.0, 1.0))

    # Seamless mossy hood dome closing cleanly at the crown.
    c.rings("cloth", "Head", [
        (1805, 97, 117, -16),
        (1820, 86, 107, -21),
        (1833, 64,  85, -31),
        (1840, 36,  54, -43),
        (1842, 13,  22, -54),
        (1840,  3,   5, -62),
    ], n=28)

    # Gnarled bark piping & verdigris bronze vine border along the cowl opening.
    for sign, _ in SIDES:
        edge_path = [cowl_pt(sign, row) for row in cowl_rows]
        _safe_cord(c, "bark", hood, edge_path, 5.6, sides=7, Vector=Vector)
        _safe_cord(
            c, "brass", hood,
            [p + Vector((sign * 2.0, 0.0, 5.2)) for p in edge_path],
            2.2, sides=6, Vector=Vector,
        )

    # Dorsal gnarled bark spine seam along the crown & occiput of the hood.
    _safe_cord(
        c, "bark", "Head",
        [(0, 1808, 100), (0, 1829, 64), (0, 1844, 12), (0, 1843, -44),
         (0, 1820, -104), (0, 1764, -140), (0, 1692, -145)],
        [3.6, 4.0, 4.2, 4.2, 4.0, 3.6, 2.8], sides=6, Vector=Vector,
    )

    # 2. Compact scalloped moss-leaf cowl collar (stays strictly within radial <= 180mm).
    def collar_drape(t, v):
        a = abs(sin(t))
        leaf = abs(cos(7.0 * t)) ** 2.6 * 26.0 * (1.0 - a * 0.55)
        y = 1468.0 + a * a * 44.0 - leaf * (1.0 - v)
        w = lerp(168.0, 114.0, v) + 4.0 * cos(12.0 * t) * (1.0 - v)
        d = lerp(150.0, 118.0, v) + 4.0 * cos(12.0 * t) * (1.0 - v)
        return roundel(t, lerp(y, 1554.0, v), w, d, -18.0)

    c.sweep("cloth", hood, [0.0, 0.14, 0.38, 0.70, 1.0], collar_drape, n=40)
    _safe_cord(
        c, "bark", hood,
        [collar_drape(t, 0.04) for t in samples(-pi, pi, 40)[:-1]],
        4.2, sides=6, closed=True, Vector=Vector,
    )
    for i in range(10):
        t = i * tau / 10.0
        c.stud("brass", hood, collar_drape(t, 0.16), (sin(t), 0.28, cos(t)), 5.2)

    # 3. Gnarled Ironoak Visor-Brow & Circlet Diadem (dramatic woodland crown framing the brow).
    def brow_plate(t, k):
        front = max(0.0, cos(t))
        peak = front ** 4
        # Arched brow band dipping into a sculpted ironoak nasal-brow crest above the eyes.
        base_y = 1744.0 + 22.0 * front - 26.0 * peak + 8.0 * cos(4.0 * t)
        h_span = 52.0 + 22.0 * peak + 6.0 * sin(3.0 * abs(t))
        y = base_y + k * h_span
        flute = 1.0 + 0.036 * cos(12.0 * t) * sin(pi * k)
        w = (114.0 + 7.0 * (1.0 - k)) * flute
        d = (129.0 + 11.0 * peak + 6.0 * (1.0 - k)) * flute
        return roundel(t, y, w, d, -14.0 - 4.0 * k)

    c.sweep("bark", "Head", [0.0, 0.12, 0.42, 0.76, 1.0], brow_plate, n=28, arc=(-1.72, 1.72))
    # Rear ironoak circlet strap completing the crown around the occiput.
    def rear_band(t, k):
        y = 1740.0 + 12.0 * cos(t) + k * 36.0
        return roundel(t, y, 112.0 + 3.0 * (1.0 - k), 129.0 + 4.0 * (1.0 - k), -16.0)

    c.sweep("bark", "Head", [0.0, 0.35, 0.75, 1.0], rear_band, n=22, arc=(1.60, tau - 1.60))

    # Intertwined verdigris-bronze briar vines banding the visor-brow edges.
    for k, rad in ((0.03, 3.8), (0.96, 3.4)):
        vine_pts = [
            brow_plate(t, k) + Vector((sin(t) * 3.0, 2.4 * sin(t * 7.0 + k * 3.0), cos(t) * 3.0))
            for t in samples(-1.72, 1.72, 28)
        ]
        _safe_cord(c, "brass", "Head", vine_pts, rad, sides=6, Vector=Vector)

    # Carved Lich-bone forehead talisman crest set in verdigris bronze.
    _briar_brooch(c, "Head", brow_plate(0.0, 0.48), (0.0, 0.14, 1.0), 19.0, Vector,
                  outer="brass", core="bone", inner="bark")
    # Small bone crown thorns jutting along the front briar diadem.
    for s_ang in (-0.95, -0.50, 0.0, 0.50, 0.95):
        p_base = brow_plate(s_ang, 0.92)
        out_dir = Vector((sin(s_ang), 0.78, cos(s_ang))).normalized()
        tall = 29.0 if s_ang == 0.0 else 21.0
        _thorn_spike(c, "bone", "Head", p_base, p_base + out_dir * tall, 4.8, 1.2, Vector,
                     sides=5, bend=(sin(s_ang) * 3.0, 3.0, 4.0))

    # 4. Twin Swept Bleached Stag Antlers & Root-Sockets (y <= 1928, radial <= 182).
    for sign, _ in SIDES:
        # Gnarled ironoak & bronze pedicle socket at each temple.
        ped_pts = [
            (sign * 84.0, 1772.0, 26.0),
            (sign * 96.0, 1788.0, 21.0),
            (sign * 105.0, 1802.0, 14.0),
        ]
        _safe_cord(c, "bark", "Head", ped_pts, [18.5, 16.5, 14.0], sides=8, Vector=Vector)
        _safe_cord(c, "brass", "Head", ped_pts[:2], [19.6, 17.4], sides=8, Vector=Vector)

        # Swept main stag antler beam (majestic sculptural curve, strictly within clearance).
        beam = [
            (sign * 88.0,  1778.0,  24.0),
            (sign * 112.0, 1808.0,  15.0),
            (sign * 140.0, 1844.0,  -6.0),
            (sign * 156.0, 1882.0, -28.0),
            (sign * 148.0, 1910.0, -44.0),
            (sign * 124.0, 1924.0, -48.0),
        ]
        _safe_cord(c, "bone", "Head", beam, [14.5, 12.6, 10.6, 8.6, 6.0, 2.0], sides=8, Vector=Vector)

        # Forward brow tine curving upward above the temple.
        brow_tine = [
            (sign * 106.0, 1802.0,  18.0),
            (sign * 108.0, 1824.0,  56.0),
            (sign * 94.0,  1856.0,  80.0),
            (sign * 74.0,  1880.0,  88.0),
        ]
        _safe_cord(c, "bone", "Head", brow_tine, [9.2, 7.2, 4.8, 1.6], sides=7, Vector=Vector)

        # Mid royal tine arching inward & upward toward the crown center.
        royal_tine = [
            (sign * 140.0, 1844.0,  -6.0),
            (sign * 130.0, 1876.0,  14.0),
            (sign * 108.0, 1904.0,  14.0),
            (sign * 88.0,  1920.0,   4.0),
        ]
        _safe_cord(c, "bone", "Head", royal_tine, [8.6, 6.8, 4.6, 1.5], sides=7, Vector=Vector)

        # Outer crown fork tine flaring gently back-upward.
        outer_tine = [
            (sign * 154.0, 1878.0, -26.0),
            (sign * 168.0, 1898.0, -34.0),
            (sign * 170.0, 1922.0, -30.0),
        ]
        _safe_cord(c, "bone", "Head", outer_tine, [7.0, 4.8, 1.6], sides=6, Vector=Vector)

        # Verdigris bronze briar vine coiling around the lower antler beam.
        vine = []
        for idx, frac in enumerate(samples(0.0, 0.72, 10)):
            b_idx = frac * (len(beam) - 1)
            i0 = min(int(b_idx), len(beam) - 2)
            ft = b_idx - i0
            p_c = Vector(beam[i0]).lerp(Vector(beam[i0 + 1]), ft)
            ang = idx * 1.15 * sign
            vine.append(p_c + Vector((cos(ang) * 9.5, sin(ang) * 4.5, sin(ang) * 9.5)))
        _safe_cord(c, "brass", "Head", vine, 2.2, sides=5, Vector=Vector)

        # Temple ironoak cheek-wing & bronze rivet.
        c.stud("brass", "Head", brow_plate(sign * 1.48, 0.45), (sign * 0.96, 0.0, 0.25), 9.0)

    return c


def _build_chest(Cut, helpers):
    """Articulated ironoak bark-lamellar cuirass over mossy linen coat with long sleeves,
    coiled briar-thorn pauldrons with bone-barb spikes, twisted root belt, and Lich-relic brooch.
    """
    SIDES = helpers["SIDES"]
    arm = helpers["arm"]
    hood = helpers["hood"]
    lerp = helpers["lerp"]
    profile = helpers["profile"]
    roundel = helpers["roundel"]
    smooth = helpers["smooth"]
    spine = helpers["spine"]
    TORSO = helpers["TORSO"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    c = Cut()

    def trunk(t, y, offset=0.0, fluted=False):
        w, d, z = profile(TORSO, y)
        if fluted:
            offset += 8.5 + 5.5 * cos(t * 10.0) * smooth(1120, 1360, y) * smooth(1530, 1430, y)
            d += 10.0 * abs(cos(t)) ** 10
        else:
            offset += 4.0 + 3.2 * sin(14.0 * t + y * 0.009)
        return roundel(t, y, w + offset, d + offset, z)

    # 1. Dark mossy linen coat foundation + high articulated collar bridging neck.
    c.sweep("cloth", spine, [row[0] for row in TORSO], lambda t, y: trunk(t, y, 1.5, False), n=48)
    c.rings("cloth", hood, [
        (1510, 117, 111, -29),
        (1546, 108, 102, -29),
        (1564,  93,  91, -26),
        (1590,  64,  70, -15),
    ], n=28)

    # Ironoak bark gorget collar with verdigris bronze edging.
    c.rings("bark", spine, [
        (1466, 184, 156, -24),
        (1480, 185, 158, -24),
        (1522, 142, 135, -26),
        (1552, 112, 110, -28),
        (1572, 105, 106, -25),
    ], n=32)
    _safe_cord(
        c, "brass", spine,
        [roundel(t, 1570.0, 107.0, 108.0, -25.0) for t in samples(-pi, pi, 32)[:-1]],
        3.8, sides=6, closed=True, Vector=Vector,
    )

    # 2. Articulated layered ironoak bark-lamellar waist faulds (3 overlapping courses).
    for i in range(3):
        def fauld(t, v, idx=i):
            y = 898.0 + 54.0 * idx + v * 80.0 - (1.0 - v) * 20.0 * abs(cos(4.0 * t))
            return trunk(t, y, 8.0 + (1.0 - v) * 15.0 + 4.0 * sin(v * pi), fluted=True)

        c.sweep("bark", spine, [0.0, 0.08, 0.50, 0.90, 1.0], fauld, n=40)
        _safe_cord(
            c, "brass", spine,
            [fauld(t, 0.02) for t in samples(-pi, pi, 40)[:-1]],
            3.4, sides=6, closed=True, Vector=Vector,
        )

    # 3. Layered upper & lower ironoak bark cuirass plates.
    for i in range(2):
        def breast(t, v, idx=i):
            start = (1114.0 if idx == 0 else 1206.0) + (66.0 if idx else 18.0) * abs(sin(t))
            top = (1274.0 if idx == 0 else 1516.0) - 22.0 * abs(cos(t))
            return trunk(t, lerp(start, top, v), 5.0 + (1.0 - v) * (10.0 + 6.0 * idx), fluted=True)

        c.sweep("bark", spine, [0.0, 0.04, 0.18, 0.36, 0.54, 0.72, 0.88, 1.0], breast, n=48)
        _safe_cord(
            c, "brass", spine,
            [breast(t, 0.01) for t in samples(-pi, pi, 48)[:-1]],
            4.8, sides=6, closed=True, Vector=Vector,
        )
        if i == 1:
            # Sweeping thorny bronze briar-filigree vanes radiating from the chest & back relics.
            for center in (0.0, pi):
                for sign, _ in SIDES:
                    for j in range(3):
                        pts = [
                            breast(
                                center + sign * u * (0.72 + 0.14 * j),
                                0.38 - 0.09 * j + (0.46 - 0.03 * j) * (u ** 0.72) + 0.03 * sin(u * pi * 2.0),
                            ) + Vector((0.0, 0.0, 2.5 * cos(center)))
                            for u in samples(0.05, 1.0, 10)
                        ]
                        _safe_cord(
                            c, "brass", spine, pts,
                            [6.2, 6.8, 6.6, 6.2, 5.6, 5.0, 4.4, 3.8, 3.0, 2.0, 1.0],
                            sides=6, Vector=Vector,
                        )
                # Carved Lich-relic chest brooch (front) and dorsal spine relic (back).
                brooch_pos = breast(center, 0.36)
                out_z = 1.0 if center == 0.0 else -1.0
                _briar_brooch(c, spine, brooch_pos, (0.0, 0.05, out_z), 32.0 if center == 0.0 else 24.0,
                              Vector, outer="brass", core="bone", inner="cloth")
                if center == 0.0:
                    # Six miniature bone rib-thorns radiating around the Lich-relic chest brooch.
                    for k in range(6):
                        ang = k * tau / 6.0 + pi / 6.0
                        base = brooch_pos + Vector((cos(ang) * 26.0, sin(ang) * 32.0, 4.0))
                        tip = base + Vector((cos(ang) * 18.0, sin(ang) * 22.0, 8.0))
                        _thorn_spike(c, "bone", spine, base, tip, 4.2, 1.1, Vector, sides=5)

    # 4. Twisted root-and-briar waist belt with carved Lich-bone buckle.
    def girdle(t, h):
        return trunk(t, 1068.0 + h + 10.0 * sin(t + 0.3), 18.0 - abs(h) * 0.16, fluted=False)

    c.sweep("bark", spine, [-36.0, -28.0, -16.0, 0.0, 16.0, 28.0, 36.0], girdle, n=40)
    # Two intertwined gnarled root-vines twisting around the waist belt.
    for strand, mat_s in ((0.0, "bark"), (pi, "brass")):
        twist_pts = [
            girdle(t, 16.0 * sin(6.0 * t + strand)) + Vector((sin(t) * 6.5, 0.0, cos(t) * 6.5))
            for t in samples(-pi, pi, 48)[:-1]
        ]
        _safe_cord(c, mat_s, spine, twist_pts, 6.2 if mat_s == "bark" else 3.8, sides=6, closed=True, Vector=Vector)
    for sign, _ in SIDES:
        for t in (0.42, 0.85, 1.45, 2.25):
            c.stud("brass", spine, girdle(sign * t, 0.0), (sin(sign * t), 0.0, cos(t)), 6.5)
    _briar_brooch(c, spine, girdle(0.0, 0.0), (0.0, 0.0, 1.0), 34.0, Vector,
                  outer="brass", core="bone", inner="bark")

    # 5. Long mossy sleeves (|x| reaching 615mm >= 540mm) + bark arm splints & coiled briar pauldrons.
    arm_meas = [
        (135, 75, 1456), (192, 92, 1452), (239, 94, 1448),
        (313, 84, 1435), (390, 70, 1433), (446, 68, 1444),
        (489, 77, 1444), (542, 70, 1442), (585, 62, 1446),
        (615, 55, 1448),
    ]
    arm_levels = [row[0] for row in arm_meas]

    for sign, side in SIDES:
        bind = arm(side)

        def sleeve_pt(t, x, add=0.0):
            radius, y = profile(arm_meas, x)
            r = radius + add + 3.2 * cos(t * 10.0 + x * 0.012) * smooth(240, 380, x) * smooth(615, 540, x)
            return Vector((sign * x, y + sin(t) * r, -68.0 + cos(t) * r * 0.92))

        c.sweep("cloth", bind, arm_levels, sleeve_pt, n=24, flip=sign > 0)

        # Sculpted ironoak upper-arm bark guard and carved elbow cop.
        c.sweep(
            "bark", bind, [282.0, 304.0, 348.0, 392.0, 408.0],
            lambda t, x: sleeve_pt(t, x, 6.0 + 4.5 * cos(6.0 * t)),
            n=20, arc=(-0.15, pi + 0.15), flip=sign > 0,
        )
        c.sweep(
            "bark", bind, [396.0, 415.0, 445.0, 472.0, 492.0],
            lambda t, x: sleeve_pt(t, x, 9.0 + 13.0 * sin(pi * (x - 396.0) / 96.0)),
            n=20, arc=(-0.35, pi + 0.35), flip=sign > 0,
        )
        for bx in (386.0, 512.0, 568.0):
            _safe_cord(
                c, "brass", bind,
                [sleeve_pt(t, bx, 6.0) for t in samples(-pi, pi, 20)[:-1]],
                3.4, sides=6, closed=True, Vector=Vector,
            )

        # Coiled briar-thorn pauldrons (3 overlapping ironoak bark lames along arm axis).
        arc = (-0.30, pi + 0.30)
        for i in reversed(range(3)):
            def pauldron_cap(t, v, idx=i):
                a = max(0.0, sin(t))
                x = 152.0 + 44.0 * idx + v * (118.0 + 26.0 * (a ** 4) + 8.0 * cos(6.0 * t))
                r = 136.0 - 12.0 * idx + 10.0 * a + 8.0 * sin(v * pi) - 42.0 * ((1.0 - v) ** 4)
                r += 5.5 * cos(8.0 * t) * sin(pi * v)
                return Vector((sign * x, 1456.0 + sin(t) * r, -63.0 + cos(t) * r * 0.95))

            c.sweep("bark", bind, [0.0, 0.10, 0.28, 0.50, 0.74, 0.90, 1.0],
                    pauldron_cap, n=24, arc=arc, flip=sign > 0)
            _safe_cord(
                c, "brass", bind,
                [pauldron_cap(t, 1.0) for t in samples(*arc, 24)],
                4.8, sides=6, Vector=Vector,
            )
            for t_stud in (0.05, 0.72, 1.57, 2.42, 3.09):
                c.stud("brass", bind, pauldron_cap(t_stud, 0.84), (0.0, sin(t_stud), cos(t_stud)), 6.0)

        # Coiled gnarly briar vine crest wrapping the top shoulder dome.
        coil_pts = []
        for idx, t in enumerate(samples(0.18, pi - 0.18, 16)):
            x = 205.0 + 28.0 * sin(idx * 0.7)
            r = 148.0 + 6.0 * cos(idx * 1.1)
            coil_pts.append(Vector((sign * x, 1460.0 + sin(t) * r, -63.0 + cos(t) * r * 0.92)))
        _safe_cord(c, "brass", bind, coil_pts, 6.2, sides=6, Vector=Vector)

        # Carved bone shoulder seal + 3 swept bleached bone-barb spikes per pauldron.
        _briar_brooch(c, bind, (sign * 236.0, 1606.0, -63.0), (0.0, 1.0, 0.0), 26.0,
                      Vector, outer="brass", core="bone", inner="bark")
        spike_specs = [
            ((sign * 212.0, 1598.0, -40.0), (sign * 234.0, 1662.0, -16.0), 9.0, 1.5, (sign * 6.0, 12.0, 10.0)),
            ((sign * 246.0, 1602.0, -66.0), (sign * 288.0, 1668.0, -68.0), 10.2, 1.6, (sign * 10.0, 14.0, -2.0)),
            ((sign * 224.0, 1592.0, -98.0), (sign * 256.0, 1654.0, -124.0), 8.6, 1.5, (sign * 8.0, 10.0, -8.0)),
        ]
        for base, tip, r0, r1, bend in spike_specs:
            _thorn_spike(c, "bone", bind, base, tip, r0, r1, Vector, sides=6, bend=bend)

    return c


def _build_hands(Cut, glove_pat, helpers):
    """Finger-weighted dark bark/hide gloves with sculpted thorn-vine ironoak vambraces
    (x = 535..708mm) and bronze knuckle bands.
    """
    SIDES = helpers["SIDES"]
    arm = helpers["arm"]
    lerp = helpers["lerp"]
    profile = helpers["profile"]
    smooth = helpers["smooth"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    c = Cut()

    # 1. Finger-weighted dark bark-hide & mossy-palm gloves built directly on glove_pat.
    vertices, faces = glove_pat
    base_idx = len(c.points)
    for p, normal, _, skin in vertices:
        offset = lerp(4.0, 2.2, smooth(755.0, 835.0, abs(p.x)))
        c.vertex(p + normal * offset, skin)
    for face in faces:
        p0, n0, _, _ = vertices[face[0]]
        mat = "bark" if (n0.y > -0.18 and abs(p0.x) < 818.0) else "cloth"
        c.face(mat, tuple(base_idx + i for i in face), [vertices[i][2] for i in face])

    # 2. Sculpted thorn-vine ironoak vambraces (x = 535..708mm) + bronze knuckle guards.
    cuff_profile = [
        (531, 80, 1443),
        (564, 76, 1443),
        (622, 62, 1445),
        (682, 48, 1448),
        (711, 45, 1447),
    ]

    for sign, side in SIDES:
        bind = arm(side)

        def cuff(t, x, add=0.0):
            r, y = profile(cuff_profile, x)
            return Vector((sign * x, y + (r + add) * sin(t), -66.0 + (r * 0.94 + add) * cos(t)))

        # Inner mossy forearm lining & flared ironoak vambrace cylinder (535..708mm).
        levels = [535.0, 548.0, 572.0, 608.0, 642.0, 672.0, 694.0, 708.0]
        c.sweep("bark", bind, levels, lambda t, x: cuff(t, x, 3.0 + 3.0 * smooth(585, 535, x)),
                n=20, flip=sign > 0)

        # Mossy cloth cuff hems at proximal and wrist edges.
        for bx in (546.0, 686.0):
            c.sweep("cloth", bind, [bx - 10.0, bx, bx + 10.0],
                    lambda t, x: cuff(t, x, 7.2), n=20, flip=sign > 0)

        # Raised outer ironoak bark ridge-splint along the dorsal forearm.
        def splint(t, h):
            x = 552.0 + 132.0 * h - 32.0 * (sin(t) ** 6) * (1.0 - h)
            return cuff(t, x, 11.0 + 5.5 * cos(t * 4.0))

        c.sweep("bark", bind, [0.0, 0.12, 0.50, 0.88, 1.0], splint, n=16, arc=(0.20, pi - 0.20), flip=sign > 0)
        _safe_cord(c, "brass", bind, [splint(t, 0.02) for t in samples(0.20, pi - 0.20, 16)], 3.4, Vector=Vector)

        # Coiled helical verdigris-bronze briar vine wrapping around the vambrace.
        vine_pts = [
            cuff(sign * (u * tau * 1.45 - 0.4), lerp(548.0, 696.0, u), 9.5 + 3.5 * sin(u * pi))
            for u in samples(0.0, 1.0, 22)
        ]
        _safe_cord(c, "brass", bind, vine_pts, 3.2, sides=6, Vector=Vector)

        # Three swept bleached bone-thorns rising along the outer ulna crest.
        for tx in (574.0, 618.0, 662.0):
            p_base = cuff(pi * 0.62, tx, 13.0)
            p_tip = p_base + Vector((-sign * 20.0, 22.0, -8.0))
            _thorn_spike(c, "bone", bind, p_base, p_tip, 4.6, 1.1, Vector, sides=5)

        # Carved bone & bronze medallion at mid-vambrace.
        _briar_brooch(c, bind, cuff(pi * 0.5, 614.0, 16.5), (0.0, 1.0, 0.0), 14.5,
                      Vector, outer="brass", core="bone", inner="bark")

        # Articulated dorsal ironoak metacarpal lames (hand back).
        for i in range(3):
            c.sweep(
                "bark", bind, [0.0, 0.15, 0.82, 1.0],
                lambda t, v, idx=i: (
                    sign * (692.0 + 27.0 * idx + 36.0 * v + 4.0 * sin(t)),
                    1446.0 + (41.0 - idx * 2.0 + 4.0 * v) * sin(t),
                    -58.0 + (0.94 + v * 0.07) * (44.0 + idx * 5.0) * cos(t),
                ),
                n=12, arc=(0.10, pi - 0.10), flip=sign > 0,
            )

        # Hammered verdigris-bronze knuckle band hugging the metacarpal heads.
        knuckle_pts = [
            Vector((sign * 774.0, 1447.0 + 27.0 * sin(t), -58.0 + 47.0 * cos(t)))
            for t in samples(0.16, pi - 0.16, 12)
        ]
        _safe_cord(c, "brass", f"hand_{side}", knuckle_pts, 4.2, sides=6, Vector=Vector)

        # Bronze finger knuckle bands & bone knuckle rivets bound to first phalanges.
        for finger, fx, fz in (("index", 796.0, -29.0), ("middle", 795.0, -53.0),
                               ("ring", 788.0, -78.0), ("pinky", 777.0, -100.0)):
            c.stud("bone", f"hand_{side}", (sign * 778.0, 1465.0, fz), (sign * 0.30, 0.95, 0.0), 4.6, 1.0, 6, 5.5)
            for j in range(2):
                bone = f"{finger}_0{j + 1}_{side}"
                c.sweep(
                    "brass" if j == 0 else "bark", bone, [0.0, 5.0, 22.0, 28.0],
                    lambda t, h, bx=fx, bz=fz, idx=j: (
                        sign * (bx + idx * 31.0 + h),
                        1448.0 + (18.5 - 1.8 * idx + 1.8 * cos(h * 0.12)) * sin(t),
                        bz + 12.2 * cos(t),
                    ),
                    n=7, arc=(0.18, pi - 0.18), flip=sign > 0,
                )

    return c


def _build_legs(Cut, helpers):
    """Layered mossy watcher war-skirt / split root-tassets over articulated
    bark-and-bone thigh plates and thorn-laced greaves (y = 143..1048mm).
    """
    SIDES = helpers["SIDES"]
    between = helpers["between"]
    leg = helpers["leg"]
    lerp = helpers["lerp"]
    roundel = helpers["roundel"]
    smooth = helpers["smooth"]
    HOSE = helpers["HOSE"]
    hose = helpers["hose"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    c = Cut()

    # 1. Pelvis foundation bridging smoothly into the chest cuirass seam.
    c.rings("cloth", "pelvis", [
        (840, 164, 110, -39),
        (878, 183, 131, -38),
        (945, 179, 138, -34),
        (1005, 168, 133, -30),
        (1048, 154, 115, -24),
    ], n=28)

    for sign, side in SIDES:
        bind = leg(side)

        # 2. Full mossy grave-cloth under-hose reaching down to y = 143mm (well below 260mm).
        c.sweep("cloth", bind, [row[0] for row in HOSE if row[0] >= 143],
                lambda t, y: hose(sign, t, y, 1.5), n=22)

        # 3. Split mossy Watcher war-skirt: open front cutaway showcasing thigh plates &
        #    Lich-bone knee poleyns, sweeping low along outer hips & rear coat-tails!
        def skirt_bind(p, s_tag=side):
            if p.y > 668.0:
                return between("thigh_" + s_tag, "pelvis", smooth(685.0, 978.0, p.y))
            return between("calf_" + s_tag, "thigh_" + s_tag, smooth(240.0, 640.0, p.y))

        for face in (0.0, pi):
            def war_skirt(t, v, f_ang=face):
                leaf_jag = 34.0 * abs(sin(t * 9.5 + f_ang)) + 18.0 * abs(cos(t * 16.0))
                if f_ang == 0.0:
                    # Front half sweeps upward toward front-center to expose armored thighs & knees.
                    hem = lerp(710.0, 415.0, t ** 0.72) + leaf_jag * (0.45 + 0.55 * t)
                    a = sign * (0.52 + t * 1.05)
                else:
                    # Rear half drapes full woodland coat-tail length with jagged briar-leaf hem.
                    hem = 345.0 + 52.0 * abs(sin(t * 2.8)) + leaf_jag
                    a = pi + sign * (0.09 + t * 1.48)
                y = lerp(hem, 1006.0, v)
                ripple = 10.0 * cos(t * 18.0 + v * 2.0) * (0.9 - 0.6 * v)
                w = lerp(262.0, 188.0, v) + ripple
                d = lerp(194.0, 149.0, v) + ripple
                return roundel(a, y, w, d, -36.0)

            heights = [0.0, 0.05, 0.14, 0.28, 0.46, 0.66, 0.84, 1.0]
            c.sweep("cloth", skirt_bind, heights, war_skirt, n=18, arc=(0.0, 1.0), flip=sign < 0)
            _safe_cord(c, "brass", skirt_bind, [war_skirt(0.0, h) for h in heights], 3.8, Vector=Vector)
            _safe_cord(c, "bark", skirt_bind, [war_skirt(t, 0.02) for t in samples(0.0, 1.0, 18)], 3.8, Vector=Vector)

        # 4. Split overlapping ironoak root-tassets & bark thigh plates.
        a_arc = -0.58 if sign > 0 else -2.62
        b_arc = 2.62 if sign > 0 else 0.58
        for i in range(3):
            def tasset(t, v, idx=i):
                y = 648.0 + idx * 86.0 + v * 150.0 - 38.0 * (max(0.0, cos(t - 0.60 * sign)) ** 4)
                return hose(sign, t, y, 14.0 + 12.0 * (1.0 - v) + 4.5 * cos(5.0 * t))

            c.sweep("bark", bind, [0.0, 0.10, 0.48, 0.86, 1.0], tasset, n=20, arc=(a_arc, b_arc))
            _safe_cord(c, "brass", bind, [tasset(t, 0.02) for t in samples(a_arc, b_arc, 20)], 4.0, Vector=Vector)
            for ang in (a_arc + 0.18, b_arc - 0.18, 0.60 * sign):
                c.stud("bone" if ang == 0.60 * sign else "brass", bind,
                       tasset(ang, 0.16), (sin(ang), 0.0, cos(ang)), 6.2)

        # Articulated bark-and-bone thigh straps.
        for h in (315.0, 468.0, 628.0):
            c.sweep("bark", bind, [h - 15.0, h - 10.0, h + 10.0, h + 15.0],
                    lambda t, y: hose(sign, t, y + sign * 14.0 * sin(t), 10.0), n=20)
            t_b = 0.78 * sign
            c.stud("brass", bind, hose(sign, t_b, h + 8.0, 15.0), (sin(t_b), 0.0, cos(t_b)), 7.5)

        # 5. Sculpted ironoak & Lich-bone knee poleyn with twin antler-wing flanges.
        c.stud("bark", bind, (sign * 91.0, 548.0, 29.0), (0.0, 0.0, 1.0), 78.0, 1.14, 12, 42.0)
        c.stud("bark", bind, (sign * 91.0, 548.0, -96.0), (0.0, 0.0, -1.0), 66.0, 1.08, 10, 32.0)
        _briar_brooch(c, bind, (sign * 91.0, 549.0, 74.0), (0.0, 0.0, 1.0), 32.0,
                      Vector, outer="brass", core="bone", inner="bark")
        # Twin outward-curving bleached bone knee-wings.
        _thorn_spike(c, "bone", bind, (sign * 148.0, 548.0, 14.0), (sign * 174.0, 594.0, -6.0),
                     9.0, 1.6, Vector, sides=6, bend=(sign * 8.0, 8.0, 4.0))

        # 6. Thorn-laced ironoak shin greaves (y = 195..500mm, well below 260mm).
        def greave(t, y):
            return hose(sign, t, y + 26.0 * cos(t) * smooth(395.0, 498.0, y),
                        10.0 + 11.5 * (max(0.0, cos(t)) ** 8))

        g_ys = [195.0, 228.0, 275.0, 335.0, 400.0, 456.0, 496.0]
        c.sweep("bark", bind, g_ys, greave, n=20, arc=(-1.88, 1.88))
        # Central bronze shin keel + thorn-lacing crisscross vines.
        _safe_cord(c, "brass", bind, [greave(0.0, y) + Vector((0.0, 0.0, 3.0)) for y in g_ys], 4.2, Vector=Vector)
        for dir_s in (-1.0, 1.0):
            lace = [
                greave(dir_s * lerp(-1.55, 1.55, u), lerp(215.0, 470.0, u)) + Vector((0.0, 0.0, 2.5))
                for u in samples(0.0, 1.0, 12)
            ]
            _safe_cord(c, "brass", bind, lace, 2.6, sides=5, Vector=Vector)
        for sy in (260.0, 345.0, 430.0):
            p_b = greave(0.0, sy)
            c.stud("bone", bind, p_b + Vector((0.0, 0.0, 4.0)), (0.0, 0.2, 1.0), 7.5, 1.25, 6, 9.5)

    return c


def _build_feet(Cut, helpers):
    """Heavy ironoak-shod woodland sabatons (y = 2..358mm) with root-clasped
    shin cuffs, verdigris bronze spurs, and mossy wraps.
    """
    SIDES = helpers["SIDES"]
    between = helpers["between"]
    profile = helpers["profile"]
    smooth = helpers["smooth"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    c = Cut()

    boot_prof = [
        (2,   64, 159,  14),
        (15,  66, 161,  14),
        (24,  63, 157,  14),
        (55,  62, 151,  14),
        (80,  59, 135,   1),
        (115, 58,  95, -41),
        (150, 59,  74, -68),
        (203, 62,  70, -71),
        (288, 72,  80, -64),
        (345, 78,  89, -56),
        (362, 80,  92, -54),
    ]

    for sign, side in SIDES:
        def bind(p, s_tag=side):
            if p.y > 78.0:
                return between("foot_" + s_tag, "calf_" + s_tag, smooth(78.0, 173.0, p.y))
            return between("foot_" + s_tag, "ball_" + s_tag, smooth(19.0, 91.0, p.z))

        def boot(t, h, offset=0.0):
            w, depth, z = profile(boot_prof, h)
            a, b = sin(t), cos(t)
            shape = 1.0 + 0.13 * (sin(2.0 * t) ** 2) * smooth(140.0, 70.0, h)
            heel = 1.0 - 0.16 * max(-b, 0.0) * smooth(140.0, 70.0, h)
            return Vector((
                sign * 94.0 + a * (w + offset) * shape * heel,
                h - 30.0 * (max(0.0, b) ** 2) * smooth(24.0, 80.0, h) * smooth(155.0, 80.0, h),
                z + b * (depth + offset) * shape,
            ))

        # 1. Heavy ironoak outsole (closed underfoot).
        c.sweep("bark", bind, [2.0, 6.0, 15.0, 20.0, 25.0], lambda t, h: boot(t, h, 3.5), n=24)
        sole_base = len(c.points) - 24 * 5
        c.face(
            "bark",
            tuple(reversed(range(sole_base, sole_base + 24))),
            [(sin(tau * j / 24.0) * 0.2, cos(tau * j / 24.0) * 0.5) for j in reversed(range(24))],
        )

        # 2. Inner mossy woodland boot body & layered diagonal moss wraps (y = 18..342mm).
        c.sweep("cloth", bind, [18.0, 32.0, 56.0, 82.0, 114.0, 152.0, 202.0, 265.0, 325.0, 342.0],
                boot, n=24)
        for i in range(3):
            c.sweep(
                "cloth", bind, [0.0, 0.50, 1.0],
                lambda t, v, idx=i: boot(t, 148.0 + 46.0 * idx + 52.0 * v + 14.0 * sin(t + idx * 1.4), 5.5 + 3.5 * v),
                n=22,
            )

        # 3. Heavy ironoak-shod articulated sabaton lames over vamp & toe.
        for i in range(5):
            def lame(t, v, idx=i):
                z = 176.0 - 38.0 * idx - 50.0 * v
                rx = 71.0 - 24.0 * smooth(134.0, 178.0, z)
                top = 40.0 + 94.0 * smooth(180.0, -19.0, z)
                return Vector((
                    sign * 94.0 + rx * sin(t),
                    22.0 + (top + 11.0 * (1.0 - v)) * cos(t),
                    z,
                ))

            c.sweep("bark", bind, [0.0, 0.10, 0.55, 1.0], lame, n=14, arc=(-1.54, 1.54))
            _safe_cord(c, "brass", bind, [lame(t, 0.02) for t in samples(-1.54, 1.54, 14)], 3.5, Vector=Vector)
            for t_riv in (-1.18, 1.18):
                c.stud("bone" if i == 0 else "brass", bind, lame(t_riv, 0.28), (sin(t_riv), cos(t_riv), 0.0), 5.2)

        # Carved bleached bone toe-claw crest on the front sabaton plate.
        _thorn_spike(c, "bone", bind, (sign * 94.0, 48.0, 166.0), (sign * 94.0, 32.0, 198.0),
                     7.5, 1.8, Vector, sides=6, bend=(0.0, 6.0, 8.0))

        # 4. Ankle collar + root-clasped ironoak shin cuff rising cleanly to y = 358mm.
        for level, crest in ((144.0, 8.0), (326.0, 18.0)):
            def cuff(t, y, cr=crest):
                return boot(t, y + cos(t) * cr, 13.0 if level > 200.0 else 10.5)

            c.sweep("bark", bind, [level - 26.0, level - 16.0, level + 8.0, level + 14.0], cuff, n=24)
            # Intertwined gnarled root-clasp & verdigris bronze bands around shin cuff.
            _safe_cord(
                c, "brass", bind,
                [cuff(t, level + 11.0) + Vector((sin(t) * 2.5, 0.0, cos(t) * 2.5)) for t in samples(-pi, pi, 24)[:-1]],
                4.2, sides=6, closed=True, Vector=Vector,
            )
            _safe_cord(
                c, "bark", bind,
                [cuff(t, level - 12.0 + 6.0 * sin(4.0 * t)) + Vector((sin(t) * 4.5, 0.0, cos(t) * 4.5))
                 for t in samples(-pi, pi, 24)[:-1]],
                4.8, sides=6, closed=True, Vector=Vector,
            )
            _briar_brooch(c, bind, cuff(0.0 if level > 200.0 else sign * 0.72, level),
                          (0.0 if level > 200.0 else sign * 0.65, 0.1, 0.8), 14.0 if level > 200.0 else 11.0,
                          Vector, outer="brass", core="bone", inner="bark")

        # 5. Tarnished verdigris-bronze woodland spurs with thorny bone rowel.
        spur_arc = [boot(t, 64.0, 9.0) for t in samples(1.55, tau - 1.55, 14)]
        _safe_cord(c, "brass", bind, spur_arc, 4.4, sides=6, Vector=Vector)
        heel_back = boot(pi, 64.0, 10.0)
        shank = [
            heel_back,
            heel_back + Vector((0.0, 2.0, -18.0)),
            heel_back + Vector((0.0, 6.0, -34.0)),
            heel_back + Vector((0.0, 9.0, -46.0)),
        ]
        _safe_cord(c, "brass", bind, shank, [5.4, 4.6, 4.0, 3.4], sides=6, Vector=Vector)
        rowel_center = shank[-1] + Vector((0.0, 0.0, -4.0))
        c.stud("brass", bind, rowel_center, (sign * 1.0, 0.0, 0.0), 11.0, 1.0, 6, 4.5)
        c.stud("brass", bind, rowel_center, (-sign * 1.0, 0.0, 0.0), 11.0, 1.0, 6, 4.5)
        # Sharp little thorn spikes radiating from the spur rowel.
        for k in range(5):
            ang = k * tau / 5.0
            tip = rowel_center + Vector((0.0, sin(ang) * 16.0, cos(ang) * 16.0))
            _thorn_spike(c, "bone", bind, rowel_center, tip, 3.0, 0.9, Vector, sides=4)

    return c


def build_pieces(Cut, materials: dict, glove_pat, helpers: dict) -> dict:
    """Build all five Thornwarden's Vestments slots on the Ranger T-pose rig."""
    _ = materials  # Material keys are resolved by Cut.finish() inside Blender.
    return {
        "head": _build_head(Cut, helpers),
        "chest": _build_chest(Cut, helpers),
        "hands": _build_hands(Cut, glove_pat, helpers),
        "legs": _build_legs(Cut, helpers),
        "feet": _build_feet(Cut, helpers),
    }
