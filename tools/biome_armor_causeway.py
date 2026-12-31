"""The Drowned Causeway — Tideborn Corsair Plate procedural armor set.

Standalone biome armor module for Blood Champions (set_id = "causeway").
Provides:
  - SET_ID / SET_META (biome metadata, PBR material roles, 5 endgame uniques)
  - paint_textures(out_dir): pure NumPy/Pillow/SciPy seamless 1024x1024 PBR maps
  - build_pieces(Cut, materials, glove_pat, helpers): skinned 5-slot armor meshes
"""
from __future__ import annotations

from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import numpy as np

SET_ID = "causeway"

SET_META = {
    "name": "Tideborn Corsair",
    "biome": "drowned_causeway",
    "abbrev": "CAU",
    "head_dr": 0.50,
    "body_dr": 0.34,
    "min_level": 26,
    "materials": [
        {"key": "iron", "name": "M_Cause_Iron", "role": "ROLE_PLATE"},
        {"key": "coat", "name": "M_Cause_Coat", "role": "ROLE_CLOTH"},
        {"key": "brass", "name": "M_Cause_Brass", "role": "ROLE_FITTINGS"},
        {"key": "coral", "name": "M_Cause_Coral", "role": "ROLE_BONE"},
    ],
    "uniques": [
        {
            "id": "tideborn_deck_boots",
            "name": "Undertow Deck Boots",
            "item_id": "armor_causeway_feet",
            "slot": "feet",
            "min_level": 26,
            "flavor": (
                "Iron-shod sea-captain boots weighted with ballast lead; "
                "neither storm-surge nor warhammer can budge the footing."
            ),
            "stats": {
                "move_mult": 0.18,
                "dodge_chance": 0.10,
                "knockback_mult": 0.35,
                "stamina_regen": 0.22,
                "damage_moving": 0.24,
            },
            "skill_bonus": {"blade_dance": 2},
        },
        {
            "id": "harpooner_gauntlets",
            "name": "Harpooner's Broadside Grips",
            "item_id": "armor_causeway_hands",
            "slot": "hands",
            "min_level": 32,
            "flavor": (
                "Salt-stiffened oilskin bolted with diving brass; every cast "
                "drives clean through gale-force spray and buckler alike."
            ),
            "stats": {
                "power": 11.0,
                "attack_mult": 0.16,
                "projectile_speed_mult": 0.32,
                "pierce": 2.0,
                "ricochet": 2.0,
                "knockback_mult": 0.30,
            },
            "grants": {"grapple_hook": 2},
            "skill_bonus": {"grapple_hook": 2, "throw": 2},
        },
        {
            "id": "corsair_squall_greaves",
            "name": "Squallbreaker Coat-Greaves",
            "item_id": "armor_causeway_legs",
            "slot": "legs",
            "min_level": 38,
            "flavor": (
                "Waxed storm-tarpaulin tails lashed over barnacle-crusted iron; "
                "built to sprint across pitching decks under grapeshot."
            ),
            "stats": {
                "max_hp_flat": 105.0,
                "stamina": 240.0,
                "move_mult": 0.16,
                "dodge_chance": 0.12,
                "damage_moving": 0.34,
                "currency_mult": 0.26,
            },
            "skill_bonus": {"fan_of_knives": 2, "whirling_axe": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "vane_storm_tricorne",
            "name": "Vane's Barnacle Tricorne",
            "item_id": "armor_causeway_head",
            "slot": "head",
            "min_level": 44,
            "flavor": (
                "Hammered from the iron helm of the Drowned Causeway's captain; "
                "every buried chest on the tide glints before you round the pier."
            ),
            "stats": {
                "max_hp_flat": 115.0,
                "damage_taken_mult": -0.10,
                "luck": 5.0,
                "currency_mult": 0.36,
                "chest_chance": 0.26,
                "ricochet": 2.0,
                "all_skills": 1.0,
            },
            "grants": {"the_boys": 1},
            "skill_bonus": {"barrage": 3, "the_boys": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "dreadnought_corsair_coat",
            "name": "Dreadnought Boarding Plate",
            "item_id": "armor_causeway_chest",
            "slot": "chest",
            "min_level": 54,
            "flavor": (
                "Hull-iron bolted over abyssal oilskin and glowing reef-coral; "
                "cannonade and boarding pike break against it like surf on a sea-fort."
            ),
            "stats": {
                "max_hp_flat": 195.0,
                "max_hp_mult": 0.18,
                "damage_taken_flat": -12.0,
                "damage_taken_mult": -0.14,
                "passive_block_chance": 0.22,
                "shield_thorns": 75.0,
                "knockback_mult": 0.45,
                "trigger_shield_ricochet_on_block": 0.42,
            },
            "grants": {"shield_ricochet": 2},
            "skill_bonus": {"shield_ricochet": 3, "bladestorm": 2},
            "random_skill_slots": 2,
        },
    ],
}

# ---------------------------------------------------------------------------
# Seamless 1024x1024 PBR texture synthesis (pure NumPy / Pillow / SciPy)
# ---------------------------------------------------------------------------

_SIZE = 1024
_TAU = float(2.0 * np.pi)
_U = (np.arange(_SIZE, dtype=np.float32)[None, :] + 0.5) / _SIZE
_V = _U.T


def _smoothstep(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _mix(a, b, amount: np.ndarray) -> np.ndarray:
    a_arr = np.asarray(a, dtype=np.float32)
    b_arr = np.asarray(b, dtype=np.float32)
    w = np.clip(amount, 0.0, 1.0)[..., None]
    return a_arr + (b_arr - a_arr) * w


def _axis(coord: np.ndarray, count: int, offset: float):
    q = coord * count + offset
    cell = np.floor(q)
    return cell.astype(np.int32) % count, q - cell


def _pnoise(rng: np.random.Generator, nx: int, ny: int, u=_U, v=_V) -> np.ndarray:
    """Periodic value noise in [-1, 1], guaranteed seamless across [0, 1)^2."""
    grid = 2.0 * rng.random((ny, nx), dtype=np.float32) - 1.0
    ox, oy = rng.random(2, dtype=np.float32)
    i, x = _axis(u, nx, ox)
    j, y = _axis(v, ny, oy)
    ii, jj = (i + 1) % nx, (j + 1) % ny
    x = x * x * (3.0 - 2.0 * x)
    y = y * y * (3.0 - 2.0 * y)
    a = grid[j, i] + x * (grid[j, ii] - grid[j, i])
    b = grid[jj, i] + x * (grid[jj, ii] - grid[jj, i])
    return a + y * (b - a)


def _fbm(rng: np.random.Generator, nx: int, ny: int, u=_U, v=_V) -> np.ndarray:
    return (
        _pnoise(rng, nx, ny, u, v)
        + 0.50 * _pnoise(rng, nx * 2 + 1, ny * 2 + 1, u, v)
        + 0.25 * _pnoise(rng, nx * 5, ny * 5, u, v)
    ) / 1.75


def _voronoi(rng: np.random.Generator, count: int, sx: float, sy: float, u=_U, v=_V):
    """Periodic Voronoi nearest & second-nearest distances + per-site value."""
    from scipy.spatial import cKDTree
    sites = rng.random((count, 2)) * np.array([sx, sy], dtype=np.float64)
    tones = rng.random(count, dtype=np.float32)
    pts = np.stack(((u * sx) % sx, (v * sy) % sy), axis=-1)
    dists, idx = cKDTree(sites, boxsize=(sx, sy)).query(pts, k=2)
    d1 = dists[..., 0].astype(np.float32)
    d2 = dists[..., 1].astype(np.float32)
    return d1, d2 - d1, tones[idx[..., 0]]


def _scuffs(rng: np.random.Generator, count: int) -> np.ndarray:
    """Seamless scratch/cutlass scuff field wrapped across tile borders."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter
    pad = 96
    canvas = Image.new("L", (_SIZE + 2 * pad,) * 2, 0)
    draw = ImageDraw.Draw(canvas)
    for _ in range(count):
        ang = rng.uniform(0.0, np.pi)
        dx, dy = float(np.cos(ang)), float(np.sin(ang))
        cx, cy = rng.uniform(0.0, _SIZE, 2) + pad
        for _ in range(int(rng.integers(1, 4))):
            length = float(rng.uniform(10.0, 68.0))
            off = float(rng.normal(0.0, 2.8))
            ux, uy = cx + dy * off, cy - dx * off
            ink = int(rng.uniform(80, 245))
            for t in np.arange(-length, length, 4.0):
                if rng.random() < 0.14:
                    continue
                px, py = ux + t * dx, uy + t * dy
                val = int(ink * (1.0 - (t / length) ** 2))
                draw.line((px, py, px + 4.0 * dx, py + 4.0 * dy), fill=val, width=1)
    arr = np.asarray(canvas, dtype=np.uint8).copy()
    for view in (arr, arr.T):
        for src, dst in ((0, _SIZE), (_SIZE + pad, pad)):
            edge = view[dst : dst + pad]
            np.maximum(edge, view[src : src + pad], out=edge)
    return gaussian_filter(arr[pad:-pad, pad:-pad].astype(np.float32) / 255.0, 0.55, mode="wrap")


def _normal_opengl(height: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """Convert periodic height field to OpenGL +Y tangent-space normal (0..255)."""
    h = height * 0.5
    for axis in (0, 1):
        h = h + 0.125 * (np.roll(height, 1, axis) + np.roll(height, -1, axis))
    dx = 0.5 * strength * (np.roll(h, 1, 1) - np.roll(h, -1, 1))
    dy = 0.5 * strength * (np.roll(h, -1, 0) - np.roll(h, 1, 0))  # OpenGL +Y is image up
    z = 127.5 / np.sqrt(1.0 + dx * dx + dy * dy)
    return np.stack((127.5 + dx * z, 127.5 + dy * z, 127.5 + z), axis=-1)


def _pack_maps(
    albedo: np.ndarray,
    height: np.ndarray,
    rough: np.ndarray,
    cavity: np.ndarray,
    metal: np.ndarray | float,
    normal_strength: float = 1.0,
):
    from PIL import Image
    orm = np.empty((_SIZE, _SIZE, 3), dtype=np.float32)
    orm[..., 0] = 255.0 * np.clip(1.0 - cavity, 0.12, 1.0)
    orm[..., 1] = 255.0 * np.clip(rough, 0.14, 0.97)
    orm[..., 2] = 255.0 * np.clip(metal, 0.0, 1.0)
    normal = _normal_opengl(height, strength=normal_strength)
    imgs = tuple(
        Image.fromarray(np.clip(buf + 0.5, 0.0, 255.0).astype(np.uint8), mode="RGB")
        for buf in (albedo, normal, orm)
    )
    return imgs  # (albedo, normal, orm)


def _paint_iron(rng: np.random.Generator):
    """Riveted, salt-pitted ship-hull iron plate with salt rings, algae seams & wet streaks."""
    warp_u = _U + 0.0022 * _fbm(rng, 6, 6)
    warp_v = _V + 0.0024 * _fbm(rng, 6, 6)
    broad = _fbm(rng, 7, 7, warp_u, warp_v)
    hammer = _fbm(rng, 22, 22, warp_u, warp_v)
    fine_grain = _fbm(rng, 64, 64, warp_u, warp_v)
    grit = _pnoise(rng, 260, 260)
    brush = _pnoise(rng, 280, 12, warp_u, _V) + 0.5 * _pnoise(rng, 140, 6, _U, warp_v)

    # Staggered riveted ship-hull plates: 4 horizontal courses, 2 staggered butt seams.
    course_v = (_V * 4.0) % 1.0
    course_idx = np.floor(_V * 4.0) % 2.0
    plate_u = (_U * 2.0 + 0.5 * course_idx) % 1.0
    dist_h = np.minimum(course_v, 1.0 - course_v) * (_SIZE / 4.0)
    dist_v = np.minimum(plate_u, 1.0 - plate_u) * (_SIZE / 2.0)
    seam_h = _smoothstep(4.2, 0.8, dist_h)
    seam_v = _smoothstep(3.8, 0.8, dist_v)
    seam = np.maximum(seam_h, seam_v)
    seam_bevel = _smoothstep(9.0, 3.8, dist_h) * (1.0 - seam_h) + _smoothstep(8.0, 3.4, dist_v) * (1.0 - seam_v)
    lap_step = _smoothstep(0.0, 0.035, course_v) - 0.5

    # Rivet rows running parallel to horizontal plate seams (16 across U per course).
    riv_u = ((_U * 16.0 + 0.5) % 1.0 - 0.5) * (_SIZE / 16.0)
    riv_v_top = (course_v - 0.088) * (_SIZE / 4.0)
    riv_v_bot = (course_v - 0.912) * (_SIZE / 4.0)
    d_riv = np.minimum(np.hypot(riv_u, riv_v_top), np.hypot(riv_u, riv_v_bot))
    rivet_body = _smoothstep(7.4, 4.6, d_riv)
    rivet_dome = np.sqrt(np.clip(1.0 - (d_riv / 7.4) ** 2, 0.0, 1.0)) * rivet_body
    rivet_ring = _smoothstep(10.2, 7.6, d_riv) * _smoothstep(5.6, 8.0, d_riv)
    # Crusty dried salt rings & drip trails pooling underneath each rivet head.
    drip_u = np.abs(riv_u)
    drip_v = np.clip((course_v - 0.088) * (_SIZE / 4.0), 0.0, 38.0)
    rivet_drip = _smoothstep(6.2, 1.5, drip_u) * _smoothstep(34.0, 5.0, drip_v) * _smoothstep(4.0, 9.0, drip_v)
    salt_halo = _smoothstep(14.0, 7.8, d_riv) * _smoothstep(6.0, 9.0, d_riv)

    # Organic craggy salt-pitted corrosion (multi-octave fBM + fine micro-pits — no circles!).
    crag = _fbm(rng, 18, 18, warp_u + 0.008 * broad, warp_v + 0.008 * hammer)
    micro_pit = _pnoise(rng, 130, 130) + 0.55 * grit
    pit_clusters = _smoothstep(0.32, 0.72, crag + 0.35 * broad) * _smoothstep(0.10, 0.68, micro_pit)
    deep_pits = _smoothstep(0.54, 0.95, crag + 0.45 * fine_grain + 0.35 * grit)
    pit_mask = np.clip(0.75 * pit_clusters + 0.55 * deep_pits, 0.0, 1.0)

    # Crystalline pale dried salt-crust ridges & tide rings along weathered seams & pits.
    salt_wave = _fbm(rng, 9, 13, warp_u + 0.012 * fine_grain, warp_v + 0.012 * crag)
    salt_grain = 0.55 + 0.45 * _smoothstep(-0.35, 0.65, grit + 0.5 * fine_grain)
    salt_ring = _smoothstep(0.085, 0.012, np.abs(salt_wave - 0.28)) * _smoothstep(-0.08, 0.48, broad) * salt_grain
    seam_salt = _smoothstep(14.0, 3.5, dist_h) * _smoothstep(0.05, 0.60, fine_grain + 0.4 * broad) * salt_grain
    salt_crust = np.clip(
        0.85 * salt_ring + 0.65 * salt_halo * salt_grain + 0.50 * seam_salt + 0.38 * rivet_drip * salt_grain,
        0.0,
        1.0,
    ) * (1.0 - 0.88 * rivet_body)

    # Dark brine/algae buildup inside lap seams & deep corrosion pockets.
    algae = np.clip(
        (0.92 * seam + 0.48 * rivet_ring + 0.35 * seam_bevel * _smoothstep(-0.1, 0.6, crag))
        * _smoothstep(-0.40, 0.50, broad + 0.4 * hammer),
        0.0,
        1.0,
    )
    # Wet vertical metallic brine-runoff streaks.
    wet_streaks = _smoothstep(
        0.18,
        0.78,
        _pnoise(rng, 38, 4, _U + 0.010 * broad, _V) + 0.40 * _pnoise(rng, 84, 8),
    )
    scuffs = _scuffs(rng, 145)

    # Albedo: weathered sea-iron #4a5864 (74,88,100) -> #7c8c98 (124,140,152) + pale salt #a8b6be.
    base_tone = np.clip(
        0.44 + 0.28 * broad + 0.16 * hammer + 0.09 * brush + 0.14 * seam_bevel + 0.20 * rivet_dome + 0.28 * scuffs,
        0.0,
        1.0,
    )
    color = _mix((74, 88, 100), (124, 140, 152), base_tone)
    color = _mix(color, (154, 168, 178), 0.38 * scuffs + 0.25 * rivet_dome)
    color = _mix(color, (54, 48, 44), 0.50 * pit_mask)  # dark salt-eaten rust pits
    color = _mix(color, (26, 48, 44), 0.78 * algae)  # dark damp algae seams
    color = _mix(color, (168, 182, 190), 0.78 * salt_crust)  # pale encrusted salt ridges
    color = _mix(color, (206, 218, 224), 0.46 * salt_ring)  # crisp salt crust lip

    height = (
        0.65 * broad
        + 0.38 * hammer
        + 0.16 * fine_grain
        + 0.48 * lap_step
        + 0.30 * seam_bevel
        + 0.08 * brush
        + 2.45 * rivet_dome
        - 1.55 * seam
        - 0.65 * rivet_ring
        - 0.78 * pit_mask
        - 0.40 * scuffs
        + 0.55 * salt_crust
    )
    rough = (
        0.37
        - 0.05 * broad
        + 0.05 * hammer
        - 0.12 * wet_streaks
        - 0.07 * rivet_dome
        + 0.13 * pit_mask
        + 0.17 * salt_crust
        + 0.10 * algae
        + 0.07 * scuffs
    )
    rough = np.clip(rough, 0.24, 0.56)
    metal = 0.88 - 0.45 * salt_crust - 0.38 * algae - 0.20 * pit_mask + 0.05 * rivet_dome + 0.04 * wet_streaks
    metal = np.clip(metal, 0.28, 0.94)
    cavity = np.clip(0.36 * seam + 0.28 * rivet_ring + 0.22 * pit_mask, 0.0, 0.72)
    return _pack_maps(color, height, rough, cavity, metal, normal_strength=1.20)


def _paint_coat(rng: np.random.Generator):
    """Heavy waxed dark-slate navy maritime oilskin/tarpaulin canvas with stitched seams."""
    fold_u = _fbm(rng, 5, 6)
    fold_v = _fbm(rng, 6, 5)
    u = _U + 0.0040 * fold_u + 0.0009 * _pnoise(rng, 24, 24)
    v = _V + 0.0040 * fold_v + 0.0009 * _pnoise(rng, 24, 24)

    # Heavy duck-canvas tarpaulin weave (warp/weft orthogonal rib).
    warp = np.cos(_TAU * 236.0 * u)
    weft = np.cos(_TAU * 224.0 * v)
    checker = np.sin(np.pi * 236.0 * u) * np.sin(np.pi * 224.0 * v)
    over = _smoothstep(-0.35, 0.35, checker)
    weave = over * warp + (1.0 - over) * weft
    gap = np.clip((1.0 - np.abs(warp)) * (1.0 - np.abs(weft)), 0.0, 1.0)
    yarn = over * _pnoise(rng, 250, 16, u, _V) + (1.0 - over) * _pnoise(rng, 16, 250, _U, v)

    # Broad waxed waterproofing blotches & soft directional cloth drape folds (no contour rings).
    wax_pool = _smoothstep(-0.28, 0.65, _fbm(rng, 5, 7, u, v))
    drape_fold = _pnoise(rng, 10, 3, u + 0.03 * fold_v, v) + 0.45 * _pnoise(rng, 18, 5, u, v + 0.02 * fold_u)
    fold_ridge = _smoothstep(-0.15, 0.80, drape_fold)
    fold_trough = _smoothstep(0.15, -0.82, drape_fold)
    # Fine weathered chalky oilskin fold-scuffs & sea-spray salt dust.
    scuffs = _scuffs(rng, 55)
    salt_dust = _smoothstep(0.52, 0.94, _fbm(rng, 14, 14, u, v) + 0.38 * _pnoise(rng, 96, 96))

    # Double-stitched felled oilskin panel seams (2 vertical & 2 horizontal per tile).
    v_seam_dist = np.abs(((_U * 2.0 + 0.0025 * fold_u) % 1.0) - 0.5) * (_SIZE / 2.0)
    h_seam_dist = np.abs(((_V * 2.0 + 0.0025 * fold_v) % 1.0) - 0.5) * (_SIZE / 2.0)
    seam_groove = np.maximum(_smoothstep(5.5, 1.0, v_seam_dist), _smoothstep(5.5, 1.0, h_seam_dist))
    welt_v = _smoothstep(4.5, 0.8, np.abs(v_seam_dist - 8.5))
    welt_h = _smoothstep(4.5, 0.8, np.abs(h_seam_dist - 8.5))
    welt = np.maximum(welt_v, welt_h)
    seam_wear = np.maximum(_smoothstep(22.0, 5.0, v_seam_dist), _smoothstep(22.0, 5.0, h_seam_dist))

    # Waxed tarred-linen saddle stitches parallel to the seams.
    sv_phase = ((_V * 44.0) % 1.0) - 0.5
    sh_phase = ((_U * 44.0) % 1.0) - 0.5
    stitch_v = _smoothstep(1.9, 0.5, np.abs(v_seam_dist - 14.0)) * _smoothstep(0.38, 0.20, np.abs(sv_phase))
    stitch_h = _smoothstep(1.9, 0.5, np.abs(h_seam_dist - 14.0)) * _smoothstep(0.38, 0.20, np.abs(sh_phase))
    stitch = np.maximum(stitch_v, stitch_h)
    hole_v = _smoothstep(2.0, 0.4, np.hypot(v_seam_dist - 14.0, (0.42 - np.abs(sv_phase)) * 18.0))
    hole_h = _smoothstep(2.0, 0.4, np.hypot(h_seam_dist - 14.0, (0.42 - np.abs(sh_phase)) * 18.0))
    holes = np.maximum(hole_v, hole_h)

    # Albedo: abyssal navy #182936 (24,41,54) to storm-slate #2d4a5c (45,74,92).
    tone = np.clip(
        0.42 + 0.30 * wax_pool + 0.22 * fold_ridge + 0.08 * weave + 0.06 * yarn + 0.16 * welt + 0.18 * scuffs,
        0.0,
        1.0,
    )
    color = _mix((24, 41, 54), (45, 74, 92), tone)
    color = _mix(color, (14, 24, 33), 0.65 * seam_groove + 0.35 * fold_trough + 0.48 * holes)
    color = _mix(color, (94, 118, 132), 0.32 * salt_dust * (0.45 + 0.55 * seam_wear) + 0.16 * scuffs)
    color = _mix(color, (84, 104, 116), 0.88 * stitch)

    height = (
        0.62 * drape_fold
        + 0.34 * weave
        + 0.12 * yarn
        + 0.62 * welt
        + 0.76 * stitch
        - 0.98 * seam_groove
        - 0.55 * holes
        - 0.14 * gap
        - 0.15 * scuffs
    )
    # Damp waxed sheen on taut ridges (0.45), drier salt-worn weave & seams (0.74).
    rough = (
        0.60
        - 0.13 * wax_pool
        - 0.05 * fold_ridge
        - 0.04 * welt
        + 0.09 * gap
        + 0.09 * salt_dust
        + 0.06 * fold_trough
        + 0.09 * stitch
    )
    rough = np.clip(rough, 0.45, 0.74)
    cavity = np.clip(0.30 * seam_groove + 0.22 * holes + 0.16 * gap + 0.14 * fold_trough, 0.0, 0.65)
    return _pack_maps(color, height, rough, cavity, 0.0, normal_strength=1.10)


def _paint_brass(rng: np.random.Generator):
    """Oxidized maritime ship-brass etched with rope-knot/compass bands & verdigris patina."""
    roll = _fbm(rng, 6, 5)
    hammer = _fbm(rng, 20, 20)
    grit = _pnoise(rng, 260, 260)
    u = _U + 0.0012 * roll + 0.0005 * hammer
    v = _V + 0.0012 * _pnoise(rng, 8, 8)
    brush = _pnoise(rng, 320, 10, u, _V) + 0.5 * _pnoise(rng, 160, 6, _U, v)
    scuffs = _scuffs(rng, 85)

    # 4 repeating horizontal nautical bands across V (0..1 per band):
    #   - Twisted hawser rope-knot borders near band edges (bv ~ 0.12 & 0.88)
    #   - Crisp engraved 8-point compass-rose medallions & degree rings at bv = 0.50
    bv = (v * 4.0) % 1.0
    dy_band = (bv - 0.5) * 2.0  # [-1, 1]

    # Rope border twist along top & bottom edges of each band.
    rope_dist = np.minimum(np.abs(bv - 0.12), np.abs(bv - 0.88))
    rope_mask = _smoothstep(0.072, 0.040, rope_dist)
    rope_twist = np.cos(_TAU * (24.0 * u + np.sign(bv - 0.5) * bv * 16.0))
    rope_groove = _smoothstep(0.020, 0.004, np.abs(rope_dist - 0.066))
    rope_relief = rope_mask * (0.55 + 0.45 * rope_twist)

    # Bold 8-point nautical compass-rose medallions repeated 4 times across U per band.
    cu = ((u * 4.0) % 1.0 - 0.5) * 2.0  # [-1, 1]
    cv = dy_band * 1.40
    rad = np.hypot(cu, cv)
    ang = np.arctan2(cv, cu)

    # Double bezel ring with etched compass degree ticks between r=0.66 and r=0.78.
    ring_outer = _smoothstep(0.045, 0.010, np.abs(rad - 0.78))
    ring_mid = _smoothstep(0.036, 0.008, np.abs(rad - 0.65))
    ticks = _smoothstep(0.75, 0.96, np.cos(32.0 * ang)) * _smoothstep(0.64, 0.67, rad) * _smoothstep(0.79, 0.76, rad)
    hub_ring = _smoothstep(0.038, 0.008, np.abs(rad - 0.16))
    hub_boss = _smoothstep(0.15, 0.06, rad)

    # Sharp 4-point cardinal & 4-point intercardinal compass needles (clear silhouette!).
    card_ang = np.abs(((ang + pi / 4.0) % (pi / 2.0)) - pi / 4.0)
    card_half_w = np.clip((0.66 - rad) * 0.34, 0.0, 0.24)
    card_star = _smoothstep(card_half_w + 0.03, card_half_w - 0.015, card_ang) * _smoothstep(0.66, 0.61, rad) * _smoothstep(0.11, 0.16, rad)
    card_edge = _smoothstep(0.032, 0.006, np.abs(card_ang - card_half_w)) * _smoothstep(0.66, 0.58, rad) * _smoothstep(0.14, 0.18, rad)

    inter_ang = np.abs(((ang) % (pi / 2.0)) - pi / 4.0)
    inter_half_w = np.clip((0.50 - rad) * 0.28, 0.0, 0.18)
    inter_star = _smoothstep(inter_half_w + 0.025, inter_half_w - 0.012, inter_ang) * _smoothstep(0.50, 0.46, rad) * _smoothstep(0.13, 0.18, rad)
    inter_edge = _smoothstep(0.028, 0.006, np.abs(inter_ang - inter_half_w)) * _smoothstep(0.50, 0.44, rad) * _smoothstep(0.14, 0.18, rad)

    # Interlacing sailor's figure-eight knot ribbons linking compasses.
    wave_d1 = np.abs(cv - 0.36 * np.sin(_TAU * 4.0 * u))
    wave_d2 = np.abs(cv + 0.36 * np.sin(_TAU * 4.0 * u))
    wave_d = np.minimum(wave_d1, wave_d2)
    wave_band = _smoothstep(0.075, 0.028, wave_d) * _smoothstep(0.75, 0.86, rad)
    wave_groove = _smoothstep(0.030, 0.006, np.abs(wave_d - 0.072)) * _smoothstep(0.74, 0.86, rad)

    # Recessed dial background inside compass bezel (makes raised needles pop!).
    dial_recess = _smoothstep(0.65, 0.61, rad) * (1.0 - np.clip(card_star + inter_star + hub_boss, 0.0, 1.0))

    carved_cut = np.clip(
        0.92 * rope_groove
        + 0.85 * ring_outer
        + 0.72 * ring_mid
        + 0.78 * hub_ring
        + 0.78 * card_edge
        + 0.65 * inter_edge
        + 0.60 * ticks
        + 0.70 * wave_groove
        + 0.55 * dial_recess
        + 0.48 * rope_mask * _smoothstep(0.25, -0.75, rope_twist),
        0.0,
        1.0,
    )
    raised_ornament = np.clip(
        0.88 * rope_relief + 0.92 * card_star + 0.74 * inter_star + 0.90 * hub_boss + 0.60 * wave_band,
        0.0,
        1.0,
    )

    # Tarnish & turquoise-green verdigris patina blooming in carved compass recesses & rope grooves.
    pits = _smoothstep(0.62, 1.04, grit + 0.42 * hammer)
    tarnish = _smoothstep(-0.18, 0.86, 0.48 * roll + 0.45 * hammer + 0.78 * carved_cut + 0.28 * grit)
    verdigris = _smoothstep(
        0.34,
        0.98,
        0.92 * carved_cut + 0.42 * pits + 0.34 * roll + 0.24 * grit - 0.55 * raised_ornament,
    )

    # Albedo: ship-brass #8b7a48 (139,122,72) -> burnished #d2ba74, verdigris #3e8a7d (62,138,125).
    burnish = np.clip(0.40 + 0.48 * raised_ornament + 0.16 * brush + 0.24 * scuffs - 0.24 * tarnish, 0.0, 1.0)
    color = _mix((124, 106, 58), (212, 186, 112), burnish)
    color = _mix(color, (60, 48, 22), 0.58 * carved_cut + 0.26 * tarnish)
    color = _mix(color, (62, 138, 125), 0.88 * verdigris)
    color = _mix(color, (86, 178, 162), 0.40 * verdigris * carved_cut)

    height = (
        0.58 * roll
        + 0.28 * hammer
        + 0.08 * brush
        + 1.25 * raised_ornament
        - 1.25 * carved_cut
        - 0.36 * scuffs
        - 0.30 * pits
        + 0.15 * verdigris
    )
    rough = (
        0.28
        - 0.07 * raised_ornament
        - 0.03 * brush
        + 0.10 * tarnish
        + 0.20 * verdigris
        + 0.11 * pits
        + 0.08 * scuffs
    )
    rough = np.clip(rough, 0.22, 0.54)
    metal = 0.94 - 0.36 * verdigris - 0.10 * carved_cut - 0.10 * pits + 0.03 * raised_ornament
    metal = np.clip(metal, 0.48, 0.96)
    cavity = np.clip(0.36 * carved_cut + 0.16 * pits + 0.08 * verdigris, 0.0, 0.68)
    return _pack_maps(color, height, rough, cavity, metal, normal_strength=1.20)


def _paint_coral(rng: np.random.Generator):
    """Calcified pale sea-barnacle shell & glowing abyssal-cyan surge-coral veins."""
    flow_u = _fbm(rng, 5, 5)
    flow_v = _fbm(rng, 5, 5)
    warp2_u = _fbm(rng, 14, 14)
    warp2_v = _fbm(rng, 14, 14)
    u = _U + 0.018 * flow_u + 0.005 * warp2_u
    v = _V + 0.018 * flow_v + 0.005 * warp2_v

    # Organic calcified reef-limestone substrate + clustered volcano barnacles (no polygon web!).
    reef_ridge = _fbm(rng, 12, 12, u, v)
    calcite_grain = _fbm(rng, 36, 36, u, v)
    grit = _pnoise(rng, 240, 240)
    # Fine brain-coral / calcified shell striations flowing smoothly across the stone.
    striation = np.sin(_TAU * (10.0 * u + 8.0 * v + 1.6 * reef_ridge + 0.45 * calcite_grain)) * 0.5 + 0.5

    # Clustered sea-barnacle volcano cones (only in raised shell pockets, smooth radial ridges).
    d1, edge, tone = _voronoi(rng, 160, 13.0, 13.0, u, v)
    cluster_mask = _smoothstep(0.28, 0.72, tone + 0.42 * reef_ridge)
    cone_wall = _smoothstep(0.46, 0.18, d1) * _smoothstep(0.06, 0.16, d1) * cluster_mask
    aperture = _smoothstep(0.13, 0.04, d1) * cluster_mask
    # Fine porous reef pitting (organic micro-cavities, not polygonal borders).
    pores = _smoothstep(0.55, 0.96, _pnoise(rng, 110, 110) + 0.45 * grit) * (1.0 - 0.7 * cone_wall)

    # Crisp branching dendritic abyssal-cyan surge-coral veins (#48c8d8 -> #4ed6e6 -> #b4f4ff).
    v1 = np.abs(_fbm(rng, 6, 6, u + 0.022 * flow_v, v - 0.022 * flow_u))
    v2 = np.abs(_fbm(rng, 13, 13, u - 0.016 * warp2_u, v + 0.016 * warp2_v))
    # Tight filament widths give sharp glowing veins instead of flat puddles!
    vein_main = _smoothstep(0.075, 0.008, v1)
    vein_halo = _smoothstep(0.16, 0.020, v1) * 0.45
    vein_branch = _smoothstep(0.055, 0.006, v2) * _smoothstep(0.28, 0.04, v1)
    polyp_ring = _smoothstep(0.18, 0.11, d1) * _smoothstep(0.06, 0.11, d1) * cluster_mask * 0.75

    vein_outer = np.clip(vein_halo + 0.85 * vein_main + 0.78 * vein_branch + polyp_ring, 0.0, 1.0)
    vein_core = _smoothstep(0.028, 0.003, v1) + 0.75 * _smoothstep(0.022, 0.003, v2) * _smoothstep(0.24, 0.04, v1)
    vein_core = np.clip(vein_core, 0.0, 1.0)

    # Albedo: calcified bone-grey sea-shell #98a8b0 -> #d4e0e5, dark reef hollows #253d46,
    # radiant cyan surge-coral veins #48c8d8 -> #4ed6e6 -> #b4f4ff.
    shell_tone = np.clip(
        0.46 + 0.24 * reef_ridge + 0.16 * striation + 0.24 * cone_wall + 0.09 * calcite_grain + 0.06 * grit - 0.24 * pores,
        0.0,
        1.0,
    )
    color = _mix((112, 128, 136), (212, 222, 228), shell_tone)
    color = _mix(color, (168, 182, 190), 0.30 * cone_wall)
    color = _mix(color, (32, 54, 62), 0.82 * aperture + 0.42 * pores)
    color = _mix(color, (56, 178, 196), 0.78 * vein_outer)
    color = _mix(color, (78, 214, 230), 0.88 * np.clip(vein_main + vein_branch, 0.0, 1.0))
    color = _mix(color, (180, 244, 255), 0.96 * vein_core)

    height = (
        0.65 * reef_ridge
        + 0.25 * striation
        + 0.22 * calcite_grain
        + 1.75 * cone_wall
        - 1.45 * aperture
        - 0.45 * pores
        - 0.32 * vein_main
        + 0.24 * vein_core
        + 0.12 * grit
    )
    # Sleek wet bioluminescent veins (0.36), drier calcified barnacle shell (0.56-0.65).
    rough = 0.56 + 0.07 * cone_wall + 0.06 * pores - 0.20 * np.clip(vein_main + 0.6 * vein_branch, 0.0, 1.0) - 0.05 * vein_outer + 0.03 * grit
    rough = np.clip(rough, 0.36, 0.65)
    metal = np.clip(0.04 + 0.03 * cone_wall + 0.03 * vein_core - 0.02 * pores, 0.02, 0.09)
    cavity = np.clip(0.48 * aperture + 0.26 * pores + 0.14 * (1.0 - striation) * 0.4, 0.0, 0.72)
    return _pack_maps(color, height, rough, cavity, metal, normal_strength=1.22)


def paint_textures(out_dir: Path) -> dict[str, dict[str, Path]]:
    """Generate seamless 1024x1024 albedo, OpenGL +Y normal, and ORM PNGs for all 4 materials."""
    out_path = Path(out_dir)
    out_path.mkdir(parents=True, exist_ok=True)
    recipes = (
        ("iron", _paint_iron, 0xCA05E001),
        ("coat", _paint_coat, 0xCA05E002),
        ("brass", _paint_brass, 0xCA05E003),
        ("coral", _paint_coral, 0xCA05E004),
    )
    result: dict[str, dict[str, Path]] = {}
    for key, fn, seed in recipes:
        rng = np.random.default_rng(seed)
        albedo, normal, orm = fn(rng)
        paths = {}
        for channel, img in (("albedo", albedo), ("normal", normal), ("orm", orm)):
            file_path = out_path / f"{key}_{channel}.png"
            img.save(file_path)
            paths[channel] = file_path
        result[key] = paths
    return result


# ---------------------------------------------------------------------------
# Procedural 3D armor geometry (Tideborn Corsair Plate)
# ---------------------------------------------------------------------------

def _safe_cord(c, mat: str, bind, points, radius, Vector, sides: int = 6, closed: bool = False):
    """Filter near-duplicate consecutive vertices before passing a path to Cut.cord."""
    raw = [Vector(p) for p in points]
    is_seq = isinstance(radius, (tuple, list))
    radii_in = list(radius) if is_seq else [radius] * len(raw)
    clean_pts = []
    clean_rad = []
    for p, r in zip(raw, radii_in):
        if not clean_pts or (p - clean_pts[-1]).length > 0.35:
            clean_pts.append(p)
            clean_rad.append(r)
    if closed and len(clean_pts) > 2 and (clean_pts[-1] - clean_pts[0]).length <= 0.35:
        clean_pts.pop()
        clean_rad.pop()
    if len(clean_pts) < (3 if closed else 2):
        return
    rad_arg = clean_rad if is_seq else radius
    c.cord(mat, bind, clean_pts, rad_arg, sides=sides, closed=closed)


def _compass_emblem(c, bind, center, normal, size: float, Vector, samples):
    """Layered nautical brass compass-rose medallion with glowing abyssal-coral core."""
    n = Vector(normal).normalized()
    p = Vector(center)
    up_ref = Vector((0, 1, 0)) if abs(n.y) < 0.92 else Vector((0, 0, -1))
    right = up_ref.cross(n).normalized()
    up = n.cross(right).normalized()

    # Recessed bolted sea-iron dial plate + raised octagonal brass binnacle ring.
    c.stud("iron", bind, p, n, size * 0.96, 1.0, 12, size * 0.24)
    c.stud("brass", bind, p + n * (size * 0.14), n, size * 0.78, 1.0, 8, size * 0.22)
    ring_pts = [
        p + n * (size * 0.26) + (right * cos(tau * i / 16) + up * sin(tau * i / 16)) * (size * 0.86)
        for i in range(16)
    ]
    _safe_cord(c, "brass", bind, ring_pts, max(2.2, size * 0.11), Vector, sides=6, closed=True)

    # 8 compass needles (4 cardinal long needles, 4 intercardinal short needles).
    for idx in range(8):
        ang = idx * (pi / 4.0)
        cardinal = (idx % 2 == 0)
        reach = size * (1.28 if cardinal else 0.94)
        direction = right * cos(ang) + up * sin(ang)
        pts = [
            p + n * (size * (0.28 - 0.14 * u)) + direction * (size * 0.22 + (reach - size * 0.22) * u)
            for u in samples(0.0, 1.0, 4)
        ]
        r_base = max(1.8, size * (0.14 if cardinal else 0.10))
        _safe_cord(c, "brass", bind, pts, [r_base, r_base * 0.88, r_base * 0.62, r_base * 0.34, 0.8], Vector, sides=5)

    # Glowing abyssal-cyan surge-coral jewel at compass heart.
    c.stud("coral", bind, p + n * (size * 0.30), n, size * 0.44, 1.08, 8, size * 0.34)


def _barnacle_cluster(c, bind, center, normal, scale: float, Vector):
    """Asymmetrical trio of calcified barnacle/surge-coral nodules clinging to armor."""
    n = Vector(normal).normalized()
    p = Vector(center)
    up_ref = Vector((0, 1, 0)) if abs(n.y) < 0.92 else Vector((1, 0, 0))
    ax = up_ref.cross(n).normalized()
    ay = n.cross(ax).normalized()
    for ox, oy, r, d in (
        (0.0, 0.0, scale, scale * 0.95),
        (scale * 0.82, scale * 0.34, scale * 0.66, scale * 0.72),
        (-scale * 0.68, -scale * 0.52, scale * 0.58, scale * 0.62),
    ):
        pos = p + ax * ox + ay * oy
        c.stud("coral", bind, pos, n, r, 1.0, 6, d)


def _build_head(c, helpers: dict):
    """Armored iron-brimmed corsair storm-helm: swept tricorne/burgonet, riveted brass
    storm-brow, barnacle-crusted coral crest, and folded salt-coat collar.

    Strictly stays within y <= 1935mm and radial <= 190mm from head center (0, 1730, -10).
    """
    SIDES = helpers["SIDES"]
    hood = helpers["hood"]
    lerp = helpers["lerp"]
    roundel = helpers["roundel"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    # 1. Forged sea-iron burgonet skull bowl (fluted iron dome over cranium & occiput).
    def skull(t, h):
        front = cos(t)
        edge = 1708.0 + 42.0 * front - 18.0 * max(0.0, -front) + 6.0 * cos(2.0 * t)
        k = cos(h * pi * 0.492)
        flute = (1.0 + 0.028 * cos(8.0 * t) * sin(pi * h)) * k
        return roundel(
            t,
            lerp(edge, 1848.0, sin(h * pi * 0.5)),
            113.0 * flute,
            (126.0 - 8.0 * front) * flute,
            -12.0 - 10.0 * h,
        )

    c.sweep("iron", "Head", [0.0, 0.08, 0.22, 0.38, 0.56, 0.74, 0.90, 0.985], skull, n=36)
    # Close apex cleanly with brass crown finial.
    c.stud("brass", "Head", (0, 1848, -24), (0, 1, 0), 10.0, 1.0, 8, 9.0)

    # Riveted brass reinforcement ribs radiating over the iron bowl.
    for i in (-3, -2, -1, 1, 2, 3):
        t = i * tau / 8.0
        pts = [skull(t, h) for h in (0.06, 0.20, 0.38, 0.56, 0.74, 0.92)]
        _safe_cord(c, "brass", "Head", pts, [3.6, 3.4, 3.1, 2.8, 2.3, 1.6], Vector, sides=5)

    # 2. Riveted brass storm-brow / burgonet visor peak (clears eye-line cleanly).
    def storm_brow(t, k):
        p = skull(t, 0.0)
        prow = max(0.0, cos(t)) ** 3
        return p + Vector((
            (6.0 + 5.0 * k) * sin(t),
            k * (20.0 + 6.0 * prow) - 12.0 * prow - 6.0,
            (6.0 + 6.0 * k + 18.0 * prow) * cos(t),
        ))

    c.sweep("iron", "Head", [0.0, 0.14, 0.52, 0.92, 1.0], storm_brow, n=22, arc=(-1.58, 1.58))
    for k in (0.0, 1.0):
        _safe_cord(c, "brass", "Head", [storm_brow(t, k) for t in samples(-1.58, 1.58, 22)], 3.2, Vector)
    for s, _ in SIDES:
        for t in (0.36, 0.74, 1.12, 1.46):
            c.stud("brass", "Head", storm_brow(s * t, 0.50), (s * sin(t), 0.12, cos(t)), 5.0 if t < 1.3 else 7.5)
    _compass_emblem(c, "Head", storm_brow(0.0, 0.52) + Vector((0, 2, 3)), (0, 0.15, 1), 13.5, Vector, samples)

    # 3. Swept armored corsair tricorne brim (cocked up on 3 sides, 3 prow corners).
    # Keeps every corner strictly within radial <= 184mm from (0, 1730, -10).
    def tricorne_brim(t, k, thicken: float = 0.0):
        # 3-fold symmetry: peaks at t = 0 (front prow) and t = +/- 2*pi/3 (left/right aft corners).
        prow = 0.5 + 0.5 * cos(3.0 * t)
        cock = 1.0 - prow  # high on the 3 upturned walls: front-left, front-right, rear
        base = skull(t, 0.12 + 0.04 * max(0.0, -cos(t)))
        out_r = (36.0 * prow + 14.0 * cock) * k + thicken
        rise_y = (32.0 * prow + 74.0 * cock) * (k ** 1.15) - 6.0 * (1.0 - k)
        # Slight inward curl on top edge of cocked walls for crisp tricorn silhouette.
        in_curl = -7.0 * cock * (k ** 2)
        rad = out_r + in_curl
        return Vector((
            base.x + rad * sin(t),
            base.y + rise_y,
            base.z + rad * cos(t),
        ))

    # Outer waxed oilskin tricorne brim + inner iron armored backing.
    c.sweep("coat", "Head", [0.0, 0.15, 0.42, 0.72, 0.92, 1.0], lambda t, k: tricorne_brim(t, k, 2.5), n=48)
    c.sweep("iron", "Head", [0.0, 0.25, 0.65, 1.0], lambda t, k: tricorne_brim(t, k, -1.5), n=48, flip=True)
    # Heavy bolted brass piping along the swept cocked tricorne rim.
    rim_pts = [tricorne_brim(t, 1.0, 1.0) for t in samples(-pi, pi, 48)[:-1]]
    _safe_cord(c, "brass", "Head", rim_pts, 4.2, Vector, sides=6, closed=True)
    # Brass cockade/rosette pins anchoring the 3 upturned walls to the skull.
    for t_pin in (pi / 3.0, -pi / 3.0, pi):
        p_pin = tricorne_brim(t_pin, 0.62, 4.0)
        c.stud("brass", "Head", p_pin, (sin(t_pin), 0.20, cos(t_pin)), 8.5, 1.0, 8, 5.5)
        c.stud("coral", "Head", p_pin + Vector((sin(t_pin) * 4.5, 1.0, cos(t_pin) * 4.5)),
               (sin(t_pin), 0.20, cos(t_pin)), 4.2, 1.0, 6, 4.2)

    # 4. Barnacle-crusted dorsal reef-coral & iron comb crest (peaking at y = 1898mm <= 1935mm).
    comb_profile = [
        (82, 1796, 1812),
        (56, 1824, 1862),
        (16, 1844, 1892),
        (-28, 1847, 1898),
        (-74, 1838, 1888),
        (-114, 1814, 1862),
        (-142, 1776, 1818),
    ]
    for s, _ in SIDES:
        c.panel(
            "iron",
            "Head",
            [[(s * x, lerp(lo, hi, k), z) for z, lo, hi in comb_profile]
             for k, x in ((0.0, 7.5), (0.55, 9.5), (1.0, 2.2))],
            flip=s < 0,
        )
        _safe_cord(c, "brass", "Head", [(s * 8.2, lo + 6.0, z) for z, lo, _ in comb_profile], 3.2, Vector)
    # Glowing barnacle-crusted coral spine riding the top ridge of the comb.
    _safe_cord(
        c,
        "coral",
        "Head",
        [(0.0, hi - 2.0, z) for z, _, hi in comb_profile],
        [4.2, 6.4, 7.8, 8.2, 7.2, 5.8, 3.6],
        Vector,
        sides=6,
    )
    for z, _, hi in comb_profile[1:-1]:
        _barnacle_cluster(c, "Head", (0.0, hi + 1.0, z), (0.0, 0.92, (z + 20.0) / 180.0), 5.8, Vector)

    # 5. Burgonet armored iron cheek-guards & rear lobster-tail neck guard.
    for s, _ in SIDES:
        def cheek(u, v):
            ang = s * lerp(0.92, 1.88, u)
            y = lerp(1712.0, 1632.0, v) - 10.0 * sin(pi * u) * v
            w = lerp(115.0, 102.0, v) + 5.0 * sin(pi * v)
            d = lerp(124.0, 108.0, v)
            return roundel(ang, y, w, d, -14.0)

        c.sweep("iron", hood, [1.0, 0.65, 0.30, 0.0], cheek, n=10, arc=(0.0, 1.0), flip=s < 0)
        _safe_cord(c, "brass", hood, [cheek(u, 1.0) for u in samples(0.0, 1.0, 10)], 2.8, Vector)
        c.stud("brass", hood, cheek(0.5, 0.68), (s * 0.92, -0.1, 0.36), 5.2)

    # Rear forged sea-iron neck lame under the tricorne brim (kept tight within 185mm sphere).
    def rear_tail(t, k):
        p = skull(t, 0.0)
        flare = sin((t - 1.38) * pi / (tau - 2.76))
        return p + Vector((
            sin(t) * (3.5 + 2.5 * k),
            12.0 - k * (18.0 + 14.0 * flare),
            cos(t) * (3.0 + 4.0 * k),
        ))

    c.sweep("iron", hood, [1.0, 0.65, 0.25, 0.0], rear_tail, n=18, arc=(1.38, tau - 1.38))
    _safe_cord(c, "brass", hood, [rear_tail(t, 1.0) for t in samples(1.38, tau - 1.38, 18)], 3.0, Vector)

    # 6. Folded waxed salt-coat collar hugging neck/jaw (y = 1608..1688, 3D radial <= 182mm).
    collar_rows = [
        (1608.0, 108.0, 106.0, -16.0, 0.42),
        (1636.0, 114.0, 110.0, -16.0, 0.64),
        (1664.0, 118.0, 113.0, -15.0, 0.88),
        (1688.0, 115.0, 110.0, -15.0, 1.02),
    ]

    def salt_collar(u, row):
        y, w, d, zc, gap = row
        t = pi + (pi - gap) * u
        fold = 2.8 * sin(9.0 * t)
        return roundel(t, y, w + fold, d + fold, zc)

    c.sweep("coat", hood, collar_rows, salt_collar, n=26, arc=(-1.0, 1.0))
    _safe_cord(c, "brass", hood, [salt_collar(u, collar_rows[-1]) for u in samples(-1.0, 1.0, 26)], 3.0, Vector)
    for s, _ in SIDES:
        _safe_cord(c, "brass", hood, [salt_collar(s, r) for r in collar_rows], 2.8, Vector)
        c.stud("brass", hood, salt_collar(s * 0.88, collar_rows[2]), (s * 0.72, 0.1, 0.68), 5.0)


def _build_chest(c, helpers: dict):
    """Bolted sea-iron breastplate over heavy belted navy storm-oilskin greatcoat with sleeves
    (|x| reaching 570mm), broad brass-rimmed anchor-fluke pauldrons, maritime rope sash, and
    sea-compass / abyssal-coral chest emblem.
    """
    SIDES = helpers["SIDES"]
    arm = helpers["arm"]
    hood = helpers["hood"]
    lerp = helpers["lerp"]
    profile = helpers["profile"]
    roundel = helpers["roundel"]
    samples = helpers["samples"]
    smooth = helpers["smooth"]
    spine = helpers["spine"]
    TORSO = helpers["TORSO"]
    Vector = helpers["Vector"]

    def trunk(t, y, offset: float = 0.0, keel: float = 0.0):
        w, d, zc = profile(TORSO, y)
        fold = 3.2 * sin(12.0 * t + y * 0.011) * smooth(1480.0, 1020.0, y)
        prow = keel * (max(0.0, cos(t)) ** 6) * smooth(1160.0, 1340.0, y) * smooth(1530.0, 1430.0, y)
        return roundel(t, y, w + offset + fold, d + offset + fold + prow, zc)

    # 1. Heavy navy storm-oilskin greatcoat torso + high neck storm-collar.
    torso_ys = [row[0] for row in TORSO]
    c.sweep("coat", spine, torso_ys, lambda t, y: trunk(t, y, offset=7.0), n=44)
    # High interlocking storm collar bridging smoothly into the helmet/head.
    c.rings(
        "coat",
        hood,
        [
            (1508.0, 120.0, 114.0, -28.0),
            (1548.0, 112.0, 106.0, -26.0),
            (1580.0, 104.0, 99.0, -22.0),
            (1608.0, 94.0, 90.0, -18.0),
        ],
        n=32,
    )
    _safe_cord(
        c,
        "brass",
        hood,
        [roundel(t, 1606.0, 96.0, 92.0, -18.0) for t in samples(-pi, pi, 32)[:-1]],
        3.2,
        Vector,
        closed=True,
    )

    # Double-breasted corsair coat lapels peeking above and below the breastplate.
    for s, _ in SIDES:
        def lapel(u, y):
            ang = s * lerp(0.14, 0.44, smooth(1060.0, 1510.0, y)) + u * 0.14
            return trunk(ang, y, offset=11.0)

        c.sweep("coat", spine, samples(915.0, 1510.0, 14), lapel, n=4, arc=(-1.0, 1.0))
        _safe_cord(c, "brass", spine, [lapel(s, y) for y in samples(915.0, 1510.0, 14)], 2.6, Vector)
        for y_btn in (955.0, 1005.0, 1055.0):
            p_btn = trunk(s * 0.22, y_btn, offset=12.5)
            c.stud("brass", spine, p_btn, (s * 0.22, 0.0, 0.97), 6.2)

    # 2. Bolted sea-iron breastplate & overlapping hull-plate faulds.
    # Two articulated abdomen/waist iron lames.
    for i in range(2):
        def fauld(t, v):
            y0 = 1096.0 + i * 54.0 + 18.0 * abs(sin(t))
            y1 = 1172.0 + i * 58.0 - 12.0 * abs(cos(t))
            off = 14.0 + (1.0 - v) * (10.0 + 4.0 * i) + 3.0 * cos(10.0 * t)
            return trunk(t, lerp(y0, y1, v), offset=off, keel=8.0)

        c.sweep("iron", spine, [0.0, 0.10, 0.50, 0.90, 1.0], fauld, n=44)
        _safe_cord(c, "brass", spine, [fauld(t, 0.0) for t in samples(-pi, pi, 44)[:-1]], 4.0, Vector, closed=True)

    # Main ship-hull iron cuirass (bold keel prow down chest center, beveled brass rim).
    def cuirass(t, v):
        y0 = 1196.0 + 46.0 * abs(sin(t)) - 14.0 * max(0.0, cos(t)) ** 2
        y1 = 1516.0 - 24.0 * abs(cos(t))
        off = 16.0 + (1.0 - v) * 9.0 + 4.0 * cos(10.0 * t) * sin(pi * v)
        return trunk(t, lerp(y0, y1, v), offset=off, keel=18.0)

    c.sweep("iron", spine, [0.0, 0.06, 0.22, 0.44, 0.66, 0.86, 0.96, 1.0], cuirass, n=48)
    _safe_cord(c, "brass", spine, [cuirass(t, 0.0) for t in samples(-pi, pi, 48)[:-1]], 4.8, Vector, closed=True)
    _safe_cord(c, "brass", spine, [cuirass(t, 1.0) for t in samples(-pi, pi, 48)[:-1]], 4.4, Vector, closed=True)
    # Central iron-keel prow rib on breastplate + flanking hull bolts.
    _safe_cord(c, "brass", spine, [cuirass(0.0, v) for v in samples(0.02, 0.96, 10)], 4.2, Vector)
    for s, _ in SIDES:
        for t_riv in (0.34, 0.68, 1.02, 2.15, 2.65):
            for v_riv in (0.14, 0.82):
                p_r = cuirass(s * t_riv, v_riv)
                c.stud("brass", spine, p_r, (s * sin(t_riv), 0.08, cos(t_riv)), 5.8)

    # Sea-iron gorget collar rim bolted around upper sternum & shoulders.
    c.rings(
        "iron",
        spine,
        [
            (1468.0, 186.0, 158.0, -22.0),
            (1488.0, 180.0, 152.0, -23.0),
            (1522.0, 144.0, 134.0, -25.0),
            (1552.0, 118.0, 112.0, -25.0),
        ],
        n=36,
    )
    _safe_cord(
        c,
        "brass",
        spine,
        [roundel(t, 1552.0, 120.0, 114.0, -25.0) for t in samples(-pi, pi, 36)[:-1]],
        4.0,
        Vector,
        closed=True,
    )

    # Sea-compass / abyssal-coral chest emblem on sternum & matching backplate compass boss.
    _compass_emblem(c, spine, cuirass(0.0, 0.48) + Vector((0, 0, 4)), (0, 0.08, 1), 36.0, Vector, samples)
    _compass_emblem(c, spine, cuirass(pi, 0.56) + Vector((0, 0, -4)), (0, 0.08, -1), 26.0, Vector, samples)

    # Asymmetrical barnacle-coral reef clusters crusting the upper-left cuirass & lower-right flank.
    _barnacle_cluster(c, spine, cuirass(0.68, 0.78), (0.62, 0.25, 0.74), 10.5, Vector)
    _barnacle_cluster(c, spine, cuirass(-0.88, 0.22), (-0.76, -0.10, 0.64), 9.0, Vector)

    # 3. Heavy maritime hawser rope sash (diagonal baldric + doubled waist rope & buckle).
    # Diagonal baldric sash from left shoulder to right hip (front and back).
    for front in (True, False):
        def baldric(u, y):
            x = lerp(-152.0, 142.0, (y - 1070.0) / 445.0) + u * 24.0
            w, d, zc = profile(TORSO, y)
            ratio = max(-0.96, min(0.96, x / (w + 26.0)))
            sgn = 1.0 if front else -1.0
            return Vector((x, y, zc + sgn * sqrt(max(0.02, 1.0 - ratio * ratio)) * (d + 31.0)))

        ys_b = samples(1070.0, 1515.0, 14)
        c.sweep("coat", spine, ys_b, baldric, n=4, arc=(-1.0, 1.0), flip=not front)
        # Twin twisted brass-toned maritime hawser rope cords braiding along the baldric edges.
        for s_edge in (-0.85, 0.85):
            pts = [
                baldric(s_edge + 0.14 * sin(k * 1.4), y) + Vector((0, 0, 4.0 if front else -4.0))
                for k, y in enumerate(ys_b)
            ]
            _safe_cord(c, "brass", spine, pts, 5.2, Vector, sides=6)

    # Heavy corsair waist belt + doubled maritime hawser rope sash (y = 1038..1108).
    def waist_belt(t, h):
        return trunk(t, 1072.0 + h + 10.0 * sin(t + 0.3), offset=27.0 - abs(h) * 0.14)

    c.sweep("coat", spine, [-36.0, -28.0, -14.0, 0.0, 14.0, 28.0, 36.0], waist_belt, n=40)
    # Doubled thick maritime rope strands coiled around the belt.
    for dy_rope, phase in ((-15.0, 0.0), (13.0, 1.6)):
        rope_pts = [
            waist_belt(t, dy_rope + 4.5 * sin(14.0 * t + phase)) + Vector((sin(t) * 5.0, 0.0, cos(t) * 5.0))
            for t in samples(-pi, pi, 48)[:-1]
        ]
        _safe_cord(c, "brass", spine, rope_pts, 6.8, Vector, sides=7, closed=True)
    # Bolted iron & brass anchor-frame captain's belt buckle at front center.
    buckle_pos = waist_belt(0.0, 0.0) + Vector((0, 0, 6))
    c.stud("iron", spine, buckle_pos, (0, 0, 1), 36.0, 0.86, 8, 12.0)
    c.stud("brass", spine, buckle_pos + Vector((0, 0, 6)), (0, 0, 1), 28.0, 0.86, 8, 10.0)
    c.stud("coral", spine, buckle_pos + Vector((0, 0, 11)), (0, 0, 1), 12.5, 1.0, 6, 9.0)
    # Hanging knotted rope sash tail ends on the left hip.
    for idx_tail, (ang_t, drop) in enumerate(((1.18, 145.0), (1.36, 118.0))):
        base_t = waist_belt(ang_t, -18.0) + Vector((sin(ang_t) * 9.0, 0.0, cos(ang_t) * 9.0))
        tail_pts = [
            base_t + Vector((sin(ang_t) * (10.0 * u) + 5.0 * sin(u * 5.0 + idx_tail), -drop * u, cos(ang_t) * (10.0 * u)))
            for u in samples(0.0, 1.0, 6)
        ]
        _safe_cord(c, "brass", "pelvis", tail_pts, [7.2, 6.4, 5.8, 5.6, 6.2, 7.6, 4.5], Vector, sides=6)

    # 4. Broad riveted brass-rimmed anchor-fluke pauldrons + oilskin greatcoat sleeves (|x| -> 570mm).
    sleeve_prof = [
        (135.0, 76.0, 1456.0),
        (192.0, 93.0, 1452.0),
        (246.0, 94.0, 1448.0),
        (316.0, 85.0, 1436.0),
        (392.0, 74.0, 1434.0),
        (450.0, 73.0, 1444.0),
        (498.0, 80.0, 1444.0),
        (542.0, 75.0, 1443.0),
        (572.0, 79.0, 1444.0),
    ]

    for sign, side in SIDES:
        bind = arm(side)

        # Heavy waxed oilskin greatcoat sleeve reaching |x| = 572mm.
        def sleeve(t, x, add: float = 0.0):
            r, y = profile(sleeve_prof, x)
            cloth_ripple = 3.8 * cos(9.0 * t + x * 0.015) + 4.5 * sin(0.024 * x) ** 2
            cuff_flare = 10.0 * smooth(516.0, 572.0, x)
            rr = r + add + cloth_ripple + cuff_flare
            return Vector((sign * x, y + sin(t) * rr, -68.0 + cos(t) * rr * 0.94))

        c.sweep("coat", bind, [row[0] for row in sleeve_prof], sleeve, n=24, flip=sign > 0)
        # Flared buttoned greatcoat cuff at x = 518..572mm with brass rim & buttons.
        c.sweep(
            "coat",
            bind,
            [518.0, 534.0, 554.0, 572.0],
            lambda t, x: sleeve(t, x, add=6.0 + 4.0 * smooth(518.0, 572.0, x)),
            n=24,
            flip=sign > 0,
        )
        _safe_cord(
            c,
            "brass",
            bind,
            [sleeve(t, 570.0, add=10.5) for t in samples(-pi, pi, 24)[:-1]],
            3.8,
            Vector,
            closed=True,
        )
        for xb in (530.0, 548.0, 563.0):
            c.stud("brass", bind, sleeve(pi * 0.5, xb, add=10.0), (0, 1, 0), 5.0)

        # Bolted sea-iron elbow-cop (couter) protecting the elbow joint.
        c.sweep(
            "iron",
            bind,
            [386.0, 405.0, 434.0, 462.0, 480.0],
            lambda t, x: sleeve(t, x, add=9.0 + 13.0 * sin(pi * (x - 386.0) / 94.0)),
            n=20,
            flip=sign > 0,
        )
        _safe_cord(
            c,
            "brass",
            bind,
            [sleeve(t, 434.0, add=23.0) for t in samples(-pi, pi, 20)[:-1]],
            3.5,
            Vector,
            closed=True,
        )
        c.stud("brass", bind, sleeve(pi, 434.0, add=23.0), (0, 0, -1), 11.0, 1.0, 8, 8.0)

        # Broad riveted brass-rimmed anchor-fluke pauldrons (3 nested sea-iron lames).
        arc_p = (-0.34, pi + 0.34)
        for i in reversed(range(3)):
            def pauldron_lame(t, v):
                top = max(0.0, sin(t))
                # Swept anchor-fluke flare: crescent wings peak forward/back (cos(t)^2) and sweep out!
                fluke = (cos(t) ** 2) * (v ** 1.6) * (28.0 if i == 0 else 14.0)
                x = 148.0 + 44.0 * i + v * (116.0 + 26.0 * (top ** 3) + 12.0 * (cos(t) ** 2))
                r = (
                    142.0
                    - 11.0 * i
                    + 11.0 * top
                    + 9.0 * sin(v * pi)
                    - 42.0 * ((1.0 - v) ** 4)
                    + fluke
                    + 4.5 * cos(8.0 * t) * sin(pi * v)
                )
                return Vector((sign * x, 1456.0 + sin(t) * r, -64.0 + cos(t) * r * 0.96))

            c.sweep(
                "iron",
                bind,
                [0.0, 0.10, 0.28, 0.50, 0.74, 0.92, 1.0],
                pauldron_lame,
                n=26,
                arc=arc_p,
                flip=sign > 0,
            )
            _safe_cord(c, "brass", bind, [pauldron_lame(t, 1.0) for t in samples(*arc_p, 26)], 5.6, Vector)
            if i == 0:
                _safe_cord(c, "brass", bind, [pauldron_lame(t, 0.08) for t in samples(*arc_p, 26)], 4.4, Vector)
            for t_s in (-0.12, 0.55, 1.57, 2.59, 3.26):
                c.stud("brass", bind, pauldron_lame(t_s, 0.84), (0, sin(t_s), cos(t_s)), 7.2 if i == 0 else 5.8)

        # Pauldron crown anchor-boss & glowing barnacle-coral crest.
        crown_pt = Vector((sign * 234.0, 1612.0, -64.0))
        _compass_emblem(c, bind, crown_pt, (0, 1, 0), 22.0, Vector, samples)
        _barnacle_cluster(c, bind, Vector((sign * 256.0, 1594.0, -24.0)), (sign * 0.25, 0.78, 0.56), 9.0, Vector)


def _build_hands(c, glove_pat, helpers: dict):
    """Finger-weighted salt-cured oilskin gloves (glove_pat) with bolted diving-iron &
    brass-studded harpooner gauntlets (x = 535..708mm) and flared cuffed sleeves.
    """
    SIDES = helpers["SIDES"]
    arm = helpers["arm"]
    lerp = helpers["lerp"]
    profile = helpers["profile"]
    samples = helpers["samples"]
    smooth = helpers["smooth"]
    Vector = helpers["Vector"]

    # 1. Finger-weighted salt-cured oilskin gloves built directly on glove_pat last.
    vertices, faces = glove_pat
    v_base = len(c.points)
    for p, normal, _, skin in vertices:
        c.vertex(p + normal * lerp(4.0, 2.2, smooth(755.0, 835.0, abs(p.x))), skin)
    for face in faces:
        p0, n0, _, _ = vertices[face[0]]
        mat = "iron" if (n0.y > 0.22 and abs(p0.x) < 765.0) else "coat"
        c.face(mat, tuple(v_base + i for i in face), [vertices[i][2] for i in face])

    cuff_prof = [
        (532.0, 80.0, 1443.0),
        (566.0, 76.0, 1443.0),
        (622.0, 63.0, 1445.0),
        (680.0, 49.0, 1448.0),
        (710.0, 46.0, 1447.0),
    ]

    for sign, side in SIDES:
        bind = arm(side)

        def cuff(t, x, add: float = 0.0):
            r, y = profile(cuff_prof, x)
            return Vector((sign * x, y + (r + add) * sin(t), -66.0 + (r * 0.94 + add) * cos(t)))

        # 2. Flared cuffed storm-sleeve collar (x = 535..585mm).
        def flared_cuff(t, x):
            flare = 15.0 * smooth(582.0, 535.0, x) + 3.5 * cos(6.0 * t)
            return cuff(t, x, add=flare)

        c.sweep("coat", bind, [535.0, 545.0, 562.0, 582.0], flared_cuff, n=22, flip=sign > 0)
        _safe_cord(
            c,
            "brass",
            bind,
            [flared_cuff(t, 535.0) for t in samples(-pi, pi, 22)[:-1]],
            4.2,
            Vector,
            closed=True,
        )

        # 3. Bolted diving-iron vambrace shell (x = 556..708mm).
        levels = [556.0, 572.0, 604.0, 638.0, 668.0, 692.0, 708.0]
        c.sweep("iron", bind, levels, lambda t, x: cuff(t, x, add=3.0 + 2.2 * cos(8.0 * t)), n=22, flip=sign > 0)
        # Heavy riveted brass diving-collar bands near elbow & wrist.
        for x_ring in (566.0, 686.0):
            c.sweep(
                "brass",
                bind,
                [x_ring - 10.0, x_ring, x_ring + 10.0],
                lambda t, h: cuff(t, h, add=8.5),
                n=22,
                flip=sign > 0,
            )
            for t_b in (0.0, pi * 0.5, pi, -pi * 0.5):
                c.stud("brass", bind, cuff(t_b, x_ring, add=9.5), (0, sin(t_b), cos(t_b)), 5.0)

        # Sculpted dorsal harpooner guard splint + brass studs + glowing coral line-cleat.
        def harpoon_guard(t, h):
            x = 570.0 + 116.0 * h - 32.0 * (sin(t) ** 4) * (1.0 - h)
            return cuff(t, x, add=11.0 + 4.5 * sin(pi * h) + 3.0 * cos(4.0 * t))

        c.sweep("iron", bind, [0.0, 0.16, 0.52, 0.86, 1.0], harpoon_guard, n=16, arc=(0.20, pi - 0.20), flip=sign > 0)
        _safe_cord(c, "brass", bind, [harpoon_guard(t, 0.0) for t in samples(0.20, pi - 0.20, 16)], 3.4, Vector)
        _safe_cord(c, "brass", bind, [harpoon_guard(t, 1.0) for t in samples(0.20, pi - 0.20, 16)], 3.2, Vector)
        for h_s in (0.24, 0.76):
            for t_s in (0.62, pi - 0.62):
                c.stud("brass", bind, harpoon_guard(t_s, h_s), (0, sin(t_s), cos(t_s)), 5.0)
        c.stud("brass", bind, harpoon_guard(pi * 0.5, 0.50), (0, 1, 0), 13.0, 1.0, 8, 6.5)
        c.stud("coral", bind, harpoon_guard(pi * 0.5, 0.50) + Vector((0, 4.5, 0)), (0, 1, 0), 6.8, 1.0, 6, 5.8)

        # 4. Articulated diving-iron dorsal hand lames + brass-studded knuckle plates.
        for i in range(3):
            c.sweep(
                "iron",
                bind,
                [0.0, 0.16, 0.82, 1.0],
                lambda t, v, idx=i: (
                    sign * (692.0 + 28.0 * idx + 38.0 * v + 4.0 * sin(t)),
                    1446.0 + (42.0 - idx * 2.0 + 4.0 * v) * sin(t),
                    -58.0 + (0.94 + v * 0.08) * (44.0 + idx * 5.0) * cos(t),
                ),
                n=12,
                arc=(0.10, pi - 0.10),
                flip=sign > 0,
            )
            c.stud(
                "brass",
                bind,
                (sign * (712.0 + 28.0 * i), 1488.0 - 2.0 * i, -58.0),
                (0, 1, 0),
                4.8,
            )

        # Individual proximal knuckle caps weighted to each finger bone so hands curl cleanly.
        for finger, xf, zf in (("index", 798.0, -29.0), ("middle", 796.0, -53.0),
                               ("ring", 789.0, -78.0), ("pinky", 778.0, -100.0)):
            bone = f"{finger}_01_{side}"
            c.sweep(
                "iron",
                bone,
                [0.0, 6.0, 24.0, 30.0],
                lambda t, h, bx=xf, bz=zf: (
                    sign * (bx + h),
                    1450.0 + (21.0 + 2.0 * cos(h * 0.12)) * sin(t),
                    bz + 13.0 * cos(t),
                ),
                n=7,
                arc=(0.18, pi - 0.18),
                flip=sign > 0,
            )
            c.stud("brass", bone, (sign * (xf + 14.0), 1471.0, zf), (0, 1, 0), 3.6)


def _build_legs(c, helpers: dict):
    """Long split waxed-oilskin corsair coat-tails with brass trim over salt-crusted
    sea-iron thigh plates, riveted knee-guards, and storm-leather greaves (y = 220..1040mm).
    """
    SIDES = helpers["SIDES"]
    between = helpers["between"]
    HOSE = helpers["HOSE"]
    hose = helpers["hose"]
    leg = helpers["leg"]
    lerp = helpers["lerp"]
    roundel = helpers["roundel"]
    samples = helpers["samples"]
    smooth = helpers["smooth"]
    Vector = helpers["Vector"]

    # 1. Pelvis breeches liner under the belt (y = 840..1040mm).
    c.rings(
        "coat",
        "pelvis",
        [
            (840.0, 164.0, 110.0, -39.0),
            (882.0, 182.0, 132.0, -37.0),
            (946.0, 178.0, 138.0, -34.0),
            (1002.0, 168.0, 132.0, -30.0),
            (1040.0, 156.0, 118.0, -26.0),
        ],
        n=28,
    )

    hose_ys = [220.0] + [r[0] for r in HOSE if 220.0 < r[0] <= 990.0]

    for sign, side in SIDES:
        bind = leg(side)

        # 2. Fitted storm-oilskin under-trousers (y = 220..990mm).
        c.sweep("coat", bind, hose_ys, lambda t, y: hose(sign, t, y, extra=1.5), n=22)

        # 3. Long split waxed-oilskin corsair coat-tails with wide brass trim.
        # Split cleanly into independent thigh/calf-bound quarters (never bridges crotch).
        def tail_bind(p):
            if p.y > 668.0:
                return between("thigh_" + side, "pelvis", smooth(685.0, 978.0, p.y))
            return between("calf_" + side, "thigh_" + side, smooth(240.0, 640.0, p.y))

        for face_ang in (0.0, pi):
            is_front = face_ang == 0.0

            def coat_tail(t, v):
                if is_front:
                    # Cut-away naval frock-coat front sweeps high at center split to reveal
                    # armored iron thighs & poleyns, dipping low toward the outer hip!
                    hem = lerp(525.0, 295.0, t ** 0.85) + 18.0 * sin(t * pi)
                else:
                    # Dramatic long rear corsair coat-tail sweeping down to y = 228..258mm.
                    hem = 232.0 + 32.0 * (1.0 - t) ** 2 + 10.0 * sin(t * 5.0)
                y = lerp(hem, 1004.0, v)
                ang = face_ang + sign * (0.08 + t * (1.42 if is_front else 1.54))
                wave = 10.0 * cos(t * 14.0 + v * 2.5) * (1.0 - 0.65 * v)
                w = lerp(282.0 if not is_front else 248.0, 186.0, v) + wave
                d = lerp(206.0 if not is_front else 178.0, 148.0, v) + wave
                return roundel(ang, y, w, d, -36.0)

            vs = [0.0, 0.05, 0.14, 0.28, 0.46, 0.66, 0.84, 1.0]
            c.sweep("coat", tail_bind, vs, coat_tail, n=20, arc=(0.0, 1.0), flip=sign < 0)

            # Wide brass trim hem band along bottom edge of coat-tail.
            def hem_trim(t, v):
                p = coat_tail(t, v)
                out = Vector((p.x, 0.0, p.z + 36.0)).normalized()
                return p + out * 3.8

            c.sweep("brass", tail_bind, [0.0, 0.055], hem_trim, n=20, arc=(0.0, 1.0), flip=sign < 0)
            # Brass piping down the split vertical edges + decorative frock-coat buttons.
            _safe_cord(c, "brass", tail_bind, [coat_tail(0.0, v) for v in vs], 4.2, Vector)
            _safe_cord(c, "brass", tail_bind, [coat_tail(1.0, v) for v in vs], 3.4, Vector)
            if is_front:
                for v_b in (0.18, 0.42, 0.66, 0.88):
                    p_b = coat_tail(0.10, v_b)
                    out_n = Vector((p_b.x, 0.0, p_b.z + 36.0)).normalized()
                    c.stud("brass", tail_bind, p_b + out_n * 3.0, out_n, 6.2)

        # 4. Salt-crusted sea-iron thigh cuisses / tasset plates (y = 625..930mm).
        a_arc = -0.64 if sign > 0 else -2.54
        b_arc = 2.54 if sign > 0 else 0.64
        for i in range(2):
            def cuisse(t, v):
                y = 628.0 + i * 118.0 + v * 168.0 - 30.0 * max(0.0, cos(t - 0.55 * sign)) ** 4
                return hose(sign, t, y, extra=15.0 + 10.0 * (1.0 - v) + 4.0 * cos(6.0 * t))

            c.sweep("iron", bind, [0.0, 0.12, 0.50, 0.88, 1.0], cuisse, n=20, arc=(a_arc, b_arc))
            _safe_cord(c, "brass", bind, [cuisse(t, 0.0) for t in samples(a_arc, b_arc, 20)], 4.0, Vector)
            for ang_r in (a_arc + 0.18, 0.55 * sign, b_arc - 0.18):
                c.stud("brass", bind, cuisse(ang_r, 0.16), (sin(ang_r), 0.0, cos(ang_r)), 5.8)
        # Encrusted reef-coral barnacles clinging to the outer thigh plate.
        p_barn = hose(sign, sign * 1.45, 765.0, extra=21.0)
        _barnacle_cluster(c, bind, p_barn, (sign * 0.96, 0.10, 0.24), 8.2, Vector)

        # 5. Riveted iron knee-guards (poleyns) with lateral sea-fan wing & compass boss.
        def poleyn(t, v):
            y = lerp(496.0, 602.0, v) + 18.0 * cos(t) * (1.0 - abs(2.0 * v - 1.0))
            dome = 24.0 * sin(pi * v) * (max(0.0, cos(t)) ** 1.6)
            return hose(sign, t, y, extra=12.0 + dome)

        c.sweep("iron", bind, [0.0, 0.16, 0.42, 0.58, 0.84, 1.0], poleyn, n=18, arc=(-1.65, 1.65))
        _safe_cord(c, "brass", bind, [poleyn(t, 0.0) for t in samples(-1.65, 1.65, 18)], 3.6, Vector)
        _safe_cord(c, "brass", bind, [poleyn(t, 1.0) for t in samples(-1.65, 1.65, 18)], 3.6, Vector)
        # Outer lateral knee fan-wing guard + compass knee medallion.
        c.stud("iron", bind, (sign * 164.0, 548.0, -30.0), (sign, 0.0, 0.15), 42.0, 1.15, 8, 18.0)
        c.stud("brass", bind, (sign * 176.0, 548.0, -28.0), (sign, 0.0, 0.15), 14.0, 1.0, 8, 8.0)
        _compass_emblem(c, bind, poleyn(0.0, 0.50) + Vector((0, 0, 3)), (0, 0, 1), 21.0, Vector, samples)

        # 6. Storm-leather & bolted iron shin greaves (y = 220..502mm).
        def greave(t, y):
            ridge = 11.0 * (max(0.0, cos(t)) ** 8)
            return hose(sign, t, y + 18.0 * cos(t) * smooth(400.0, 495.0, y), extra=10.5 + ridge)

        greave_ys = [224.0, 262.0, 320.0, 385.0, 445.0, 494.0]
        c.sweep("iron", bind, greave_ys, greave, n=18, arc=(-1.82, 1.82))
        _safe_cord(c, "brass", bind, [greave(0.0, y) for y in greave_ys], 4.2, Vector)
        _safe_cord(c, "brass", bind, [greave(t, 224.0) for t in samples(-1.82, 1.82, 18)], 3.6, Vector)
        # Buckled oilskin greave retention straps with brass buckles.
        for y_str in (268.0, 430.0):
            c.sweep(
                "coat",
                bind,
                [y_str - 14.0, y_str - 10.0, y_str + 10.0, y_str + 14.0],
                lambda t, y: hose(sign, t, y + sign * 10.0 * sin(t), extra=13.5),
                n=20,
            )
            t_buck = sign * 1.15
            c.stud("brass", bind, hose(sign, t_buck, y_str + 6.0, extra=18.0), (sin(t_buck), 0, cos(t_buck)), 9.0, 0.85, 6, 6.0)


def _build_feet(c, helpers: dict):
    """Heavy cuffed sea-captain deck boots armored with weighted bolted iron toe-caps,
    brass buckles, and high flared storm cuffs (y = 0..370mm).
    """
    SIDES = helpers["SIDES"]
    between = helpers["between"]
    profile = helpers["profile"]
    samples = helpers["samples"]
    smooth = helpers["smooth"]
    Vector = helpers["Vector"]

    boot_prof = [
        (2.0, 65.0, 160.0, 14.0),
        (16.0, 67.0, 162.0, 14.0),
        (26.0, 64.0, 158.0, 14.0),
        (56.0, 63.0, 152.0, 14.0),
        (82.0, 60.0, 136.0, 1.0),
        (116.0, 59.0, 96.0, -41.0),
        (152.0, 60.0, 75.0, -68.0),
        (206.0, 63.0, 71.0, -71.0),
        (285.0, 73.0, 81.0, -64.0),
        (344.0, 78.0, 88.0, -56.0),
        (372.0, 82.0, 93.0, -54.0),
    ]

    for sign, side in SIDES:
        def bind(p):
            if p.y > 78.0:
                return between("foot_" + side, "calf_" + side, smooth(78.0, 173.0, p.y))
            return between("foot_" + side, "ball_" + side, smooth(19.0, 91.0, p.z))

        def boot(t, h, offset: float = 0.0):
            w, depth, zc = profile(boot_prof, h)
            s_t, c_t = sin(t), cos(t)
            shape = 1.0 + 0.13 * (sin(2.0 * t) ** 2) * smooth(140.0, 70.0, h)
            heel = 1.0 - 0.15 * max(-c_t, 0.0) * smooth(140.0, 70.0, h)
            return Vector((
                sign * 94.0 + s_t * (w + offset) * shape * heel,
                h - 29.0 * (max(0.0, c_t) ** 2) * smooth(24.0, 80.0, h) * smooth(155.0, 80.0, h),
                zc + c_t * (depth + offset) * shape,
            ))

        # 1. Heavy weighted iron-rimmed deck sole (y = 2..25mm) + closed underside face.
        c.sweep("iron", bind, [2.0, 6.0, 16.0, 22.0, 26.0], lambda t, h: boot(t, h, offset=4.5), n=24)
        base = len(c.points) - 24 * 5
        c.face(
            "coat",
            tuple(reversed(range(base, base + 24))),
            [(sin(tau * j / 24.0) * 0.2, cos(tau * j / 24.0) * 0.5) for j in reversed(range(24))],
        )
        # Brass deck-grip welt cord around sole perimeter.
        _safe_cord(
            c,
            "brass",
            bind,
            [boot(t, 24.0, offset=5.5) for t in samples(-pi, pi, 24)[:-1]],
            3.2,
            Vector,
            closed=True,
        )

        # 2. Waxed oilskin sea-captain boot vamp & tall shaft (y = 18..336mm).
        c.sweep(
            "coat",
            bind,
            [18.0, 30.0, 56.0, 78.0, 102.0, 134.0, 174.0, 222.0, 276.0, 336.0],
            boot,
            n=24,
        )

        # 3. Weighted bolted iron toe-cap + articulated instep sabaton lames + armored heel counter.
        # Heavy domed bolted iron toe-cap sheathing the front of the boot.
        def toe_cap(t, v):
            z = 180.0 - 74.0 * v
            x = (71.0 - 20.0 * smooth(136.0, 180.0, z)) * (0.98 + 0.05 * v)
            top = 42.0 + 42.0 * smooth(180.0, 96.0, z)
            return Vector((sign * 94.0 + x * sin(t), 20.0 + (top + 8.0 * (1.0 - v)) * cos(t), z))

        c.sweep("iron", bind, [0.0, 0.14, 0.45, 0.80, 1.0], toe_cap, n=16, arc=(-1.55, 1.55))
        _safe_cord(c, "brass", bind, [toe_cap(t, 0.06) for t in samples(-1.55, 1.55, 16)], 4.2, Vector)
        _safe_cord(c, "brass", bind, [toe_cap(t, 1.0) for t in samples(-1.55, 1.55, 16)], 3.8, Vector)
        for t_bolt in (-1.20, -0.60, 0.0, 0.60, 1.20):
            c.stud("brass", bind, toe_cap(t_bolt, 0.82), (sin(t_bolt), cos(t_bolt), 0.18), 5.2)

        # Three overlapping riveted iron instep plates stepping up toward the ankle.
        for i in range(3):
            def instep_lame(t, v, idx=i):
                z = 112.0 - 38.0 * idx - 46.0 * v
                x = 68.0 - 4.0 * idx
                top = 74.0 + 54.0 * smooth(112.0, -24.0, z)
                return Vector((sign * 94.0 + x * sin(t), 22.0 + (top + 9.0 * (1.0 - v)) * cos(t), z))

            c.sweep("iron", bind, [0.0, 0.12, 0.58, 1.0], instep_lame, n=14, arc=(-1.52, 1.52))
            _safe_cord(c, "brass", bind, [instep_lame(t, 0.0) for t in samples(-1.52, 1.52, 14)], 3.2, Vector)
            for t_riv in (-1.14, 1.14):
                c.stud("brass", bind, instep_lame(t_riv, 0.30), (sin(t_riv), cos(t_riv), 0.0), 4.8)

        # Armored bolted iron heel counter + deck-spur boss on rear heel.
        c.sweep(
            "iron",
            bind,
            [22.0, 44.0, 74.0, 108.0],
            lambda t, h: boot(t, h, offset=6.5),
            n=14,
            arc=(2.05, tau - 2.05),
        )
        c.stud("brass", bind, boot(pi, 64.0, offset=8.5), (0, 0, -1), 10.5, 1.0, 8, 9.0)

        # 4. Twin buckled deck straps across ankle & mid-calf with heavy brass buckles.
        for y_strap in (132.0, 224.0):
            c.sweep(
                "coat",
                bind,
                [y_strap - 14.0, y_strap - 10.0, y_strap + 10.0, y_strap + 14.0],
                lambda t, y: boot(t, y + cos(t) * 6.0, offset=8.5),
                n=24,
            )
            t_b = sign * 1.18
            p_buck = boot(t_b, y_strap, offset=12.0)
            n_buck = (sin(t_b), 0.0, cos(t_b))
            c.stud("brass", bind, p_buck, n_buck, 13.5, 0.78, 4, 7.5)
            c.stud("iron", bind, p_buck + Vector(n_buck) * 3.0, n_buck, 7.8, 0.78, 4, 5.5)

        # 5. High flared sea-captain storm cuff (y = 264..364mm) with brass trim & coral crest.
        def storm_cuff(t, v):
            # Classic flared corsair bucket cuff: peaks at front shin, kicks outward at rim.
            front_peak = 14.0 * (max(0.0, cos(t)) ** 2) * v
            y = 266.0 + 84.0 * v + front_peak
            flare = 10.0 + 16.0 * (v ** 1.3) + 3.0 * cos(6.0 * t)
            return boot(t, min(y, 366.0), offset=flare)

        c.sweep("coat", bind, [0.0, 0.14, 0.45, 0.78, 0.94, 1.0], storm_cuff, n=26)
        # Iron reinforcement collar band wrapping the upper half of the storm cuff.
        c.sweep(
            "iron",
            bind,
            [0.58, 0.72, 0.88, 0.96],
            lambda t, v: storm_cuff(t, v) + Vector((sin(t) * 3.0, 0.0, cos(t) * 3.0)),
            n=26,
        )
        _safe_cord(c, "brass", bind, [storm_cuff(t, 0.0) for t in samples(-pi, pi, 26)[:-1]], 4.0, Vector, closed=True)
        _safe_cord(c, "brass", bind, [storm_cuff(t, 1.0) for t in samples(-pi, pi, 26)[:-1]], 4.6, Vector, closed=True)
        # Outer cuff brass studs & calcified barnacle-coral accent.
        for t_st in (0.0, sign * 0.78, sign * 1.57, pi):
            c.stud("brass", bind, storm_cuff(t_st, 0.76) + Vector((sin(t_st) * 3.5, 0, cos(t_st) * 3.5)),
                   (sin(t_st), 0.12, cos(t_st)), 5.8)
        p_cuff_coral = storm_cuff(sign * 1.48, 0.42) + Vector((sign * 4.0, 0, 0))
        _barnacle_cluster(c, bind, p_cuff_coral, (sign * 0.96, 0.15, 0.20), 6.8, Vector)


def build_pieces(Cut, materials: dict, glove_pat, helpers: dict) -> dict:
    """Build all 5 Tideborn Corsair Plate armor slot Cut meshes."""
    del materials  # Cut references material slot keys directly ("iron", "coat", "brass", "coral").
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
