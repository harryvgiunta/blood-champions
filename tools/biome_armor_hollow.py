"""Hollow Beneath Biome Unique Endgame Armor Set: Abyssal Devilbone Harness.

Standalone module for the ``hollow`` ("Devilbone") set from *The Hollow Beneath*
(``caves`` biome — Caves, Demons, Gargoyles, Giant Screech Bats).

Exports:
- ``SET_ID``: ``"hollow"``
- ``SET_META``: metadata, material role table, and 5 slot uniques (Lv 24-52)
- ``paint_textures(out_dir)``: pure-Python seamless 1024x1024 PBR generator
  (albedo, OpenGL +Y tangent normal, ORM R=AO G=Roughness B=Metallic)
- ``build_pieces(Cut, materials, glove_pat, helpers)``: skinned 5-slot mesh
  builder using only keys ``basalt``, ``hide``, ``glow``, ``bone``.

No Blender (``bpy`` / ``mathutils``) imports at module top level.
"""
from __future__ import annotations

from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import gaussian_filter


SET_ID = "hollow"

SET_META = {
    "name": "Devilbone",
    "biome": "caves",
    "abbrev": "HOL",
    "head_dr": 0.48,
    "body_dr": 0.32,
    "min_level": 24,
    "materials": [
        {"key": "basalt", "name": "M_Hollow_Basalt", "role": "ROLE_PLATE"},
        {"key": "hide", "name": "M_Hollow_Hide", "role": "ROLE_LEATHER"},
        {"key": "glow", "name": "M_Hollow_Glow", "role": "ROLE_FITTINGS"},
        {"key": "bone", "name": "M_Hollow_Bone", "role": "ROLE_BONE"},
    ],
    "uniques": [
        {
            "id": "hollow_devilbone_crown",
            "name": "Devilbone Horned Crown",
            "item_id": "armor_hollow_head",
            "slot": "head",
            "min_level": 36,
            "flavor": (
                "Horned in cavern basalt and ossuary bone; the screech of the deep "
                "answers every fallen foe."
            ),
            "stats": {
                "max_hp_flat": 95.0,
                "damage_taken_mult": -0.09,
                "minion_life_mult": 0.42,
                "flat_heal_on_kill": 5.0,
                "trigger_raise_dead_on_kill": 0.22,
                "all_skills": 1.0,
            },
            "grants": {"summon_demon": 1},
            "skill_bonus": {"summon_demon": 2, "raise_dead": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "hollow_abyssal_harness",
            "name": "Abyssal Devilbone Cuirass",
            "item_id": "armor_hollow_chest",
            "slot": "chest",
            "min_level": 52,
            "flavor": (
                "Ribbed volcanic basalt laced with ossuary bone around a pulsing "
                "cavern-crystal heart."
            ),
            "stats": {
                "max_hp_flat": 175.0,
                "max_hp_mult": 0.16,
                "damage_taken_flat": -11.0,
                "damage_taken_mult": -0.14,
                "minion_damage_mult": 0.45,
                "dot_damage_mult": 0.34,
                "trigger_corpse_explosion_on_kill": 0.30,
            },
            "grants": {"corpse_explosion": 2},
            "skill_bonus": {"corpse_explosion": 3, "soul_harvest": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "hollow_gargoyle_claws",
            "name": "Gargoyle Claw Gauntlets",
            "item_id": "armor_hollow_hands",
            "slot": "hands",
            "min_level": 28,
            "flavor": (
                "Basalt vambraces and pale knuckle talons that rend marrow and wake "
                "splintered bone."
            ),
            "stats": {
                "power": 11.0,
                "crit_chance": 0.12,
                "crit_mult_flat": 0.40,
                "melee_splash_pct": 0.50,
                "dot_damage_mult": 0.26,
                "flat_heal_on_kill": 5.0,
                "trigger_bone_spear_on_hit": 0.16,
            },
            "skill_bonus": {"bone_spear": 2, "bone_shrapnel": 2},
        },
        {
            "id": "hollow_charnel_greaves",
            "name": "Charnel Basalt Greaves",
            "item_id": "armor_hollow_legs",
            "slot": "legs",
            "min_level": 42,
            "flavor": (
                "Layered in oxblood demon-hide and veined cavern stone; every stride "
                "rattles the ossuary floor."
            ),
            "stats": {
                "max_hp_flat": 115.0,
                "stamina": 240.0,
                "damage_wounded": 0.30,
                "minion_duration_mult": 0.38,
                "skill_cd_mult": -0.12,
                "ability_radius": 0.24,
                "trigger_corpse_explosion_on_kill": 0.24,
            },
            "skill_bonus": {"bone_prison": 2, "corpse_explosion": 2},
        },
        {
            "id": "hollow_cavern_sabatons",
            "name": "Spurred Cavern Sabatons",
            "item_id": "armor_hollow_feet",
            "slot": "feet",
            "min_level": 24,
            "flavor": (
                "Bone-spurred basalt treads that bite wet stone and never yield an "
                "inch in the dark."
            ),
            "stats": {
                "move_mult": 0.16,
                "stamina_regen": 0.22,
                "stamina_on_kill": 60.0,
                "flat_heal_on_kill": 4.0,
                "damage_on_kill": 0.22,
                "dodge_chance": 0.08,
            },
            "skill_bonus": {"soul_harvest": 2},
        },
    ],
}


# ---------------------------------------------------------------------------
# Pure-Python 1024x1024 Seamless PBR Texture Engine
# ---------------------------------------------------------------------------

_SIZE = 1024
_U = (np.arange(_SIZE, dtype=np.float32)[None, :] + 0.5) / _SIZE
_V = _U.T
_TAU = np.float32(2.0 * np.pi)


def _np_smooth(a: float, b: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _mix(a, b, amount: np.ndarray) -> np.ndarray:
    aa = np.asarray(a, dtype=np.float32)
    bb = np.asarray(b, dtype=np.float32)
    return aa + (bb - aa) * np.clip(amount, 0.0, 1.0)[..., None]


def _axis(coord: np.ndarray, count: int, offset: float):
    q = coord * count + offset
    cell = np.floor(q)
    return cell.astype(np.int32) % count, q - cell


def _noise(rng: np.random.Generator, nx: int, ny: int,
           u: np.ndarray = _U, v: np.ndarray = _V) -> np.ndarray:
    """Periodic signed value noise on [0, 1) x [0, 1)."""
    grid = (2.0 * rng.random((ny, nx), dtype=np.float32) - 1.0)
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
    return (
        _noise(rng, nx, ny, u, v)
        + 0.50 * _noise(rng, 2 * nx + 1, 2 * ny + 1, u, v)
        + 0.25 * _noise(rng, 5 * nx, 5 * ny, u, v)
    )


def _voronoi(rng: np.random.Generator, nx: int, ny: int,
             u: np.ndarray = _U, v: np.ndarray = _V):
    """Periodic Voronoi cells: (f1_radius, edge_dist=f2-f1, tone, tilt_x, tilt_y)."""
    sites = rng.random((4, ny, nx), dtype=np.float32)
    i, x = _axis(u, nx, 0.31)
    j, y = _axis(v, ny, 0.67)
    d1 = np.full((_SIZE, _SIZE), 10.0, dtype=np.float32)
    d2 = d1.copy()
    tone = np.zeros_like(d1)
    best_du = np.zeros_like(d1)
    best_dv = np.zeros_like(d1)
    best_ang = np.zeros_like(d1)
    for dy in (-1, 0, 1):
        row = (j + dy) % ny
        for dx in (-1, 0, 1):
            col = (i + dx) % nx
            du = x - dx - 0.14 - 0.72 * sites[0, row, col]
            dv = y - dy - 0.14 - 0.72 * sites[1, row, col]
            d = du * du + dv * dv
            closer = d < d1
            d2 = np.where(closer, d1, np.minimum(d2, d))
            tone = np.where(closer, sites[2, row, col], tone)
            best_ang = np.where(closer, sites[3, row, col] * _TAU, best_ang)
            best_du = np.where(closer, du, best_du)
            best_dv = np.where(closer, dv, best_dv)
            np.minimum(d1, d, out=d1)
    r1 = np.sqrt(np.maximum(d1, 1e-8))
    r2 = np.sqrt(np.maximum(d2, 1e-8))
    plane_tilt = best_du * np.cos(best_ang) + best_dv * np.sin(best_ang)
    return r1, r2 - r1, tone - 0.5, plane_tilt


def _scuffs(rng: np.random.Generator, count: int,
            min_len: float = 8.0, max_len: float = 78.0) -> np.ndarray:
    """Seamless wrapped metallic / hide scratches and forged tool strokes."""
    pad = 96
    canvas = Image.new("L", (_SIZE + 2 * pad, _SIZE + 2 * pad), 0)
    draw = ImageDraw.Draw(canvas)
    for _ in range(count):
        ang = rng.uniform(0.0, np.pi)
        dx, dy = float(np.cos(ang)), float(np.sin(ang))
        cx = float(rng.uniform(0.0, _SIZE)) + pad
        cy = float(rng.uniform(0.0, _SIZE)) + pad
        for _ in range(int(rng.integers(1, 4))):
            length = float(rng.uniform(min_len, max_len))
            off = float(rng.normal(0.0, 2.8))
            ux, uy = cx + dy * off, cy - dx * off
            ink = int(rng.uniform(75, 255))
            step = 4.0
            for t in np.arange(-length, length, step):
                if rng.random() < 0.10:
                    continue
                px, py = ux + t * dx, uy + t * dy
                val = int(ink * max(0.0, 1.0 - (t / length) ** 2))
                draw.line((px, py, px + step * dx, py + step * dy), fill=val, width=1)
    arr = np.array(canvas, dtype=np.uint8)
    for view in (arr, arr.T):
        for src, dst in ((0, _SIZE), (_SIZE + pad, pad)):
            np.maximum(view[dst:dst + pad], view[src:src + pad], out=view[dst:dst + pad])
    cropped = arr[pad:-pad, pad:-pad].astype(np.float32) / 255.0
    return gaussian_filter(cropped, sigma=0.55, mode="wrap")


def _normal_from_height(height: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """OpenGL +Y tangent-space normal map from periodic height field."""
    h = height * 0.5
    for axis in (0, 1):
        h = h + 0.125 * (np.roll(height, 1, axis) + np.roll(height, -1, axis))
    nx = 0.5 * strength * (np.roll(h, 1, 1) - np.roll(h, -1, 1))
    ny = 0.5 * strength * (np.roll(h, -1, 0) - np.roll(h, 1, 0))  # OpenGL +Y up
    inv = 127.5 / np.sqrt(1.0 + nx * nx + ny * ny)
    return np.stack((127.5 + nx * inv, 127.5 + ny * inv, 127.5 + inv), axis=-1)


def _pack_pbr(color: np.ndarray, height: np.ndarray, rough: np.ndarray,
              cavity: np.ndarray, metal, normal_strength: float = 1.0):
    """Return (albedo_img, normal_img, orm_img) as 1024x1024 RGB PIL images."""
    ao = np.clip(1.0 - cavity, 0.12, 1.0)
    r_ch = np.clip(rough, 0.12, 0.96)
    m_ch = np.broadcast_to(np.asarray(metal, dtype=np.float32), (_SIZE, _SIZE))
    m_ch = np.clip(m_ch, 0.0, 1.0)
    orm = np.stack((255.0 * ao, 255.0 * r_ch, 255.0 * m_ch), axis=-1)
    normal = _normal_from_height(height, strength=normal_strength)
    imgs = tuple(
        Image.fromarray(np.clip(field + 0.5, 0.0, 255.0).astype(np.uint8), mode="RGB")
        for field in (color, normal, orm)
    )
    return imgs


def _paint_basalt(rng: np.random.Generator):
    """Wet faceted dark blue-black volcanic basalt-iron with hammered striations."""
    flow = _fbm(rng, 5, 5)
    warp_u = _U + 0.008 * flow + 0.0025 * _noise(rng, 18, 18)
    warp_v = _V + 0.008 * _fbm(rng, 5, 5) + 0.0025 * _noise(rng, 18, 18)

    # Broad chiseled forged volcanic facets (planar normal tilts, NOT mortar tiles!)
    # plus dense cold-hammered peen facets across the dark basalt-iron plate.
    r_lg, edge_lg, tone_lg, tilt_lg = _voronoi(rng, 6, 7, warp_u, warp_v)
    r_peen, edge_peen, tone_peen, tilt_peen = _voronoi(rng, 22, 24, warp_u, warp_v)

    # Sharp metallic facet bevels catch cool specular glints without brick outlines.
    facet_ridge = _np_smooth(0.11, 0.015, edge_lg)
    # Only sporadic chipped volcanic cleavage cracks where stress peaks (not every cell!).
    crack_mask = _np_smooth(0.18, 0.72, _fbm(rng, 4, 4) + 0.35 * tone_lg)
    cleavage = _np_smooth(0.032, 0.0, edge_lg) * crack_mask

    # Hammered peen bowls & cross-forged directional armor striations.
    peen_bowl = _np_smooth(0.68, 0.08, r_peen)
    peen_edge = _np_smooth(0.12, 0.0, edge_peen)
    striae = (
        _noise(rng, 210, 12, warp_u, _V)
        + 0.55 * _noise(rng, 12, 195, _U, warp_v) * 0.45
        + 0.45 * _noise(rng, 96, 6, warp_u + 0.012 * flow, _V)
    )
    grit = _noise(rng, 320, 320)
    vesicles = _np_smooth(0.92, 1.28, grit + 0.34 * _fbm(rng, 20, 20))
    # Damp cavern mineral streaks running down the volcanic plate.
    damp = _np_smooth(-0.10, 0.85, _noise(rng, 12, 3, _U + 0.018 * flow, _V))
    scratches = _scuffs(rng, 145, 10.0, 82.0)

    # Palette anchored in wet blue-black cavern basalt plate #242833 - #464e62.
    base_tone = np.clip(
        0.44
        + 0.22 * flow
        + 0.20 * tone_lg
        + 0.14 * tone_peen
        + 0.18 * facet_ridge
        + 0.10 * peen_edge
        + 0.10 * striae
        + 0.32 * scratches
        - 0.14 * peen_bowl,
        0.0,
        1.0,
    )
    color = _mix((36, 40, 51), (70, 78, 98), base_tone)
    # Cool steel-slate specular sheen along burnished facet ridges and fresh scratches.
    color = _mix(color, (96, 108, 134), 0.30 * facet_ridge * (1.0 - cleavage) + 0.45 * scratches)
    # Deep volcanic soot inside sporadic cleavage fractures and micro-vesicles.
    color = _mix(color, (16, 19, 27), 0.80 * cleavage + 0.65 * vesicles)
    # Damp cavern moisture deepens albedo slightly while sharpening gloss.
    color = color * (1.0 - 0.12 * damp)[..., None]

    height = (
        1.45 * tilt_lg
        + 0.58 * tilt_peen
        - 0.52 * peen_bowl
        + 0.28 * peen_edge
        + 0.42 * facet_ridge
        - 1.65 * cleavage
        + 0.20 * striae
        + 0.06 * grit
        - 0.58 * vesicles
        - 0.45 * scratches
    )

    # Metallic ~0.72 across forged basalt-iron, lower inside oxidized cracks/pits.
    metal = np.clip(0.73 + 0.07 * facet_ridge - 0.26 * cleavage - 0.22 * vesicles, 0.42, 0.80)
    # Roughness 0.28 (damp burnished facets) to 0.52 (volcanic pits & forged scale).
    rough = np.clip(
        0.41
        - 0.11 * damp
        - 0.06 * facet_ridge
        + 0.05 * peen_bowl
        + 0.12 * cleavage
        + 0.11 * vesicles
        + 0.08 * scratches,
        0.28,
        0.52,
    )
    cavity = np.clip(0.36 * cleavage + 0.24 * vesicles + 0.12 * peen_bowl, 0.0, 0.58)
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=1.55)


def _paint_hide(rng: np.random.Generator):
    """Thick pebbled oxblood demon-hide stitched with dark sinew scars & crimson wash."""
    wash = _fbm(rng, 4, 5)
    mottle = _fbm(rng, 9, 10)
    fold_field = _fbm(rng, 7, 14)
    u = _U + 0.006 * _fbm(rng, 10, 12)
    v = _V + 0.006 * fold_field

    # Dual-scale organic stretched demon-hide grain (softer valleys, irregular crowns).
    r_peb, edge_peb, tone_peb, _ = _voronoi(rng, 58, 76, u, v)
    r_cl, _, tone_cl, _ = _voronoi(rng, 14, 19, u, v)
    pebble = _np_smooth(0.72, 0.05, r_peb) * (0.70 + 0.48 * tone_peb)
    seam_peb = _np_smooth(0.19, 0.0, edge_peb)
    cluster = _np_smooth(0.78, 0.08, r_cl) * (0.75 + 0.35 * tone_cl)
    crease = _np_smooth(0.13, 0.0, np.abs(fold_field + 0.07 * _noise(rng, 38, 38))) * _np_smooth(-0.35, 0.72, wash)
    pores = _np_smooth(0.76, 1.14, _noise(rng, 320, 290) + 0.28 * _noise(rng, 110, 110))
    scuffs = _scuffs(rng, 68, 6.0, 56.0)

    # Two wandering stitched sinew battle-scar seams across the hide tile.
    scar_mask = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    welt_mask = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    hole_mask = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    sinew_mask = np.zeros((_SIZE, _SIZE), dtype=np.float32)
    for center_u, amp, freq, phase, stitches in (
        (0.27, 0.018, 2.0, 0.4, 24.0),
        (0.74, 0.022, 3.0, 2.1, 20.0),
    ):
        du = ((_U - center_u - amp * np.sin(_TAU * freq * _V + phase) + 0.5) % 1.0) - 0.5
        px = du * _SIZE
        groove = _np_smooth(5.5, 0.9, np.abs(px))
        welt = _np_smooth(7.5, 0.5, np.abs(np.abs(px) - 9.0))
        sv = ((_V * stitches + 0.03 * np.sin(_TAU * _V * 4.0 + phase)) % 1.0) - 0.5
        py = sv * (_SIZE / stitches)
        hole_l = _np_smooth(3.0, 0.9, np.hypot(px + 13.0, py))
        hole_r = _np_smooth(3.0, 0.9, np.hypot(px - 13.0, py))
        cant = py - 0.14 * px
        thread = _np_smooth(2.5, 0.85, np.abs(cant)) * _np_smooth(15.0, 11.5, np.abs(px))
        scar_mask = np.maximum(scar_mask, groove)
        welt_mask = np.maximum(welt_mask, welt)
        hole_mask = np.maximum(hole_mask, np.maximum(hole_l, hole_r))
        sinew_mask = np.maximum(sinew_mask, thread)

    # Rich oxblood demon-hide palette #591a20 - #8a2b2d with organic crimson wash.
    wear = np.clip(
        0.40
        + 0.30 * wash
        + 0.16 * mottle
        + 0.14 * pebble
        + 0.10 * cluster
        + 0.16 * welt_mask
        + 0.38 * scuffs
        - 0.24 * crease,
        0.0,
        1.0,
    )
    color = _mix((82, 22, 28), (144, 46, 46), wear)
    # Crimson oil-wash highlights on rubbed hide shoulders & dark dried-blood creases.
    color = _mix(color, (164, 58, 52), 0.28 * pebble * _np_smooth(0.15, 0.90, wash))
    color = _mix(color, (44, 12, 17), 0.34 * seam_peb + 0.54 * crease + 0.40 * pores)
    color = _mix(color, (32, 9, 13), 0.80 * scar_mask + 0.86 * hole_mask)
    sinew_tone = np.clip(0.5 + 0.35 * _noise(rng, 160, 160), 0.0, 1.0)
    sinew_col = _mix((68, 48, 42), (126, 96, 78), sinew_tone)
    color = _mix(color, sinew_col, 0.92 * sinew_mask)

    height = (
        0.58 * wash
        + 0.36 * cluster
        + (0.64 * pebble - 0.30 * seam_peb) * (1.0 - 0.72 * scar_mask)
        - 0.62 * crease
        - 0.32 * pores
        - 0.24 * scuffs
        - 1.35 * scar_mask
        + 0.68 * welt_mask
        - 1.15 * hole_mask
        + 1.25 * sinew_mask
    )

    rough = np.clip(
        0.61
        - 0.08 * pebble
        - 0.06 * wear
        + 0.08 * seam_peb
        + 0.10 * crease
        + 0.09 * pores
        + 0.08 * scar_mask
        + 0.06 * sinew_mask,
        0.50,
        0.72,
    )
    cavity = np.clip(
        0.14 * seam_peb + 0.26 * crease + 0.14 * pores + 0.36 * scar_mask + 0.42 * hole_mask,
        0.0,
        0.66,
    )
    return _pack_pbr(color, height, rough, cavity, metal=0.0, normal_strength=1.40)


def _paint_glow(rng: np.random.Generator):
    """Carved obsidian-copper inlaid with glowing cyan-teal bioluminescent veins."""
    flow_u = _U + 0.024 * _fbm(rng, 4, 4)
    flow_v = _V + 0.024 * _fbm(rng, 4, 4)

    # Organic branching mycelium / subterranean mineral vein lattice.
    _, edge1, tone1, tilt1 = _voronoi(rng, 6, 6, flow_u, flow_v)
    _, edge2, _, _ = _voronoi(rng, 14, 14, flow_u + 0.009 * _fbm(rng, 9, 9), flow_v)
    # Fine hammered copper peening across the dark obsidian-bronze base metal.
    r_ham, edge_ham, tone_ham, tilt_ham = _voronoi(rng, 32, 32, _U + 0.004 * _fbm(rng, 6, 6), _V + 0.004 * _fbm(rng, 6, 6))
    hammer_bowl = _np_smooth(0.65, 0.06, r_ham)
    hammer_lip = _np_smooth(0.14, 0.0, edge_ham)

    # Swelling organic glowing width modulated by subterranean mineral flux.
    flux = 0.72 + 0.45 * _np_smooth(-0.4, 0.7, _fbm(rng, 7, 7))
    vein_main = _np_smooth(0.088 * flux, 0.012, edge1)
    vein_core = _np_smooth(0.038 * flux, 0.0, edge1)
    vein_cap = _np_smooth(0.048, 0.006, edge2) * _np_smooth(0.30, 0.04, edge1)
    node_bloom = _np_smooth(0.115, 0.01, edge1) * _np_smooth(0.125, 0.01, edge2)
    vein_mask = np.clip(np.maximum(vein_main, 0.78 * vein_cap) + 0.50 * node_bloom, 0.0, 1.0)
    vein_hot = np.clip(vein_core + 0.78 * node_bloom, 0.0, 1.0)

    # Bioluminescent cavern-violet aura (#9c72e8) kissing the carved obsidian-copper rim.
    violet_halo = _np_smooth(0.155, 0.045, edge1) * (1.0 - vein_core)
    bevel_lip = _np_smooth(0.046, 0.0, np.abs(edge1 - 0.098))
    scuffs = _scuffs(rng, 90, 6.0, 52.0)
    crystal_grain = _noise(rng, 96, 96, flow_u, flow_v)

    # Hammered subterranean obsidian-copper metallic frame (#28202c - #704a42).
    frame_tone = np.clip(
        0.44 + 0.24 * tone1 + 0.16 * tone_ham + 0.12 * hammer_lip - 0.10 * hammer_bowl + 0.26 * scuffs,
        0.0,
        1.0,
    )
    frame_col = _mix((40, 32, 44), (108, 72, 64), frame_tone)
    frame_col = _mix(frame_col, (156, 108, 84), 0.58 * bevel_lip)
    frame_col = _mix(frame_col, (156, 114, 232), 0.48 * violet_halo * (1.0 - vein_mask))

    # Vivid bioluminescent cyan-emerald mineral veins (#48d8d0 / #4deee6 -> aqua crystal core).
    vein_col = _mix((72, 216, 208), (77, 238, 230), np.clip(0.5 + 0.4 * crystal_grain, 0.0, 1.0))
    vein_col = _mix(vein_col, (176, 255, 248), 0.76 * vein_hot)
    color = _mix(frame_col, vein_col, vein_mask)

    height = (
        0.55 * tilt1
        + 0.45 * tilt_ham
        - 0.34 * hammer_bowl
        + 0.22 * hammer_lip
        + 0.82 * bevel_lip
        - 1.12 * vein_mask
        + 0.44 * vein_hot
        + 0.12 * crystal_grain * vein_mask
        - 0.22 * scuffs
    )

    # Frame metallic ~0.78; glowing bioluminescent mineral channels non-metallic so cyan pops!
    metal = np.clip((0.78 + 0.08 * bevel_lip - 0.08 * scuffs) * (1.0 - 0.94 * vein_mask), 0.04, 0.88)
    rough = np.clip(
        (0.30 - 0.07 * bevel_lip + 0.05 * hammer_bowl + 0.10 * scuffs) * (1.0 - vein_mask)
        + (0.16 - 0.03 * vein_hot) * vein_mask,
        0.13,
        0.40,
    )
    channel_wall = _np_smooth(0.032, 0.0, np.abs(edge1 - 0.074)) * (1.0 - vein_hot)
    cavity = np.clip((0.28 * channel_wall + 0.09 * hammer_bowl) * (1.0 - vein_mask), 0.0, 0.40)
    return _pack_pbr(color, height, rough, cavity, metal, normal_strength=1.45)


def _paint_bone(rng: np.random.Generator):
    """Striated cavern ossuary bone with smoky soot staining in ridges."""
    marrow = _fbm(rng, 5, 4)
    u = _U + 0.010 * marrow + 0.0025 * _noise(rng, 16, 8)
    v = _V + 0.004 * _fbm(rng, 4, 6)

    # Multi-scale crisp fibrous longitudinal bone grain & structural flutes.
    flutes = _noise(rng, 28, 4, u, v) + 0.52 * _noise(rng, 64, 6, u, v)
    fibers = (
        _noise(rng, 148, 8, u, v)
        + 0.55 * _noise(rng, 290, 14, u, v)
        + 0.30 * _noise(rng, 440, 22, u, v)
    )
    rings = 0.5 + 0.5 * np.sin(_TAU * (5.0 * v + 0.14 * marrow))
    speck = _noise(rng, 240, 180, u, v)
    pits = _np_smooth(0.84, 1.24, speck + 0.32 * fibers + 0.24 * marrow)

    # Razor-thin longitudinal desiccation hairline cracks (crisp, never blobby!).
    crack_u = _U + 0.014 * _fbm(rng, 6, 5) + 0.003 * _noise(rng, 24, 18)
    craze_field = _noise(rng, 34, 6, crack_u, _V) + 0.25 * _noise(rng, 72, 16, crack_u, _V)
    crack_gate = _np_smooth(0.28, 0.85, _fbm(rng, 5, 4))
    hairline = _np_smooth(0.024, 0.0, np.abs(craze_field)) * crack_gate
    scuffs = _scuffs(rng, 48, 8.0, 56.0)

    # Smoky cavern soot settles into recessed flutes, fine fiber grooves, pores & cracks.
    recess = _np_smooth(0.22, -0.92, flutes + 0.42 * fibers)
    soot = np.clip(
        0.16 + 0.46 * recess + 0.34 * pits + 0.72 * hairline + 0.10 * (1.0 - rings) + 0.18 * scuffs,
        0.0,
        1.0,
    )

    # Pale cavern ossuary bone #c8c0ad - #ebe2ce stained with smoky charcoal soot in ridges.
    ivory = _mix(
        (200, 192, 173),
        (235, 226, 206),
        np.clip(0.46 + 0.28 * flutes + 0.16 * fibers + 0.14 * rings, 0.0, 1.0),
    )
    color = _mix(ivory, (82, 73, 64), 0.70 * soot)
    color = _mix(color, (48, 42, 38), 0.78 * hairline)

    height = (
        0.44 * marrow
        + 0.48 * flutes
        + 0.30 * fibers
        + 0.08 * rings
        + 0.04 * speck
        - 0.56 * pits
        - 0.82 * hairline
        - 0.22 * scuffs
    )

    rough = np.clip(0.48 + 0.17 * soot + 0.07 * pits + 0.06 * hairline - 0.03 * flutes, 0.48, 0.68)
    cavity = np.clip(0.24 * recess + 0.22 * pits + 0.38 * hairline, 0.0, 0.58)
    return _pack_pbr(color, height, rough, cavity, metal=0.0, normal_strength=1.45)


def paint_textures(out_dir: Path) -> dict[str, dict[str, Path]]:
    """Generate seamless 1024x1024 PBR maps for basalt, hide, glow, and bone."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    recipes = (
        ("basalt", _paint_basalt, 0x40110001),
        ("hide", _paint_hide, 0x40110002),
        ("glow", _paint_glow, 0x40110003),
        ("bone", _paint_bone, 0x40110004),
    )
    result: dict[str, dict[str, Path]] = {}
    for key, fn, seed in recipes:
        rng = np.random.default_rng(seed)
        albedo, normal, orm = fn(rng)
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


# ---------------------------------------------------------------------------
# Procedural Geometry Builder (Abyssal Devilbone Harness — 5 Skinned Slots)
# ---------------------------------------------------------------------------

def build_pieces(Cut, materials: dict, glove_pat, helpers: dict) -> dict:
    """Build skinned Cut meshes for head, chest, hands, legs, and feet."""
    SIDES = helpers["SIDES"]
    arm = helpers["arm"]
    between = helpers["between"]
    hood = helpers["hood"]
    leg = helpers["leg"]
    lerp = helpers["lerp"]
    profile = helpers["profile"]
    roundel = helpers["roundel"]
    smooth = helpers["smooth"]
    spine = helpers["spine"]
    TORSO = helpers["TORSO"]
    HOSE = helpers["HOSE"]
    hose = helpers["hose"]
    samples = helpers["samples"]
    Vector = helpers["Vector"]

    TILE = 320.0

    def clean_cord(c, mat, bind, points, radius, sides=6, closed=False, cap_end=False):
        """Cord wrapper that strips consecutive duplicates and enforces valid radii."""
        raw_pts = [Vector(p) for p in points]
        raw_r = list(radius) if isinstance(radius, (list, tuple)) else [float(radius)] * len(raw_pts)
        pts, rads = [], []
        for p, r in zip(raw_pts, raw_r):
            if not pts or (p - pts[-1]).length > 0.25:
                pts.append(p)
                rads.append(max(0.75, float(r)))
        if closed and len(pts) > 2 and (pts[-1] - pts[0]).length <= 0.25:
            pts.pop()
            rads.pop()
        if len(pts) < (3 if closed else 2):
            return
        before = len(c.points)
        c.cord(mat, bind, pts, rads, sides=sides, closed=closed)
        if cap_end and not closed:
            end = len(c.points)
            if end - before >= sides:
                ring = tuple(range(end - sides, end))
                span = max(0.004, rads[-1] / TILE)
                uvs = [(span * cos(tau * i / sides), span * sin(tau * i / sides)) for i in range(sides)]
                c.face(mat, ring, uvs)

    def cavern_seal(c, bind, center, normal, size, claws=False):
        """Bioluminescent cavern-crystal medallion seated in basalt and bone."""
        n = Vector(normal).normalized()
        p = Vector(center)
        c.stud("basalt", bind, p, n, size, 1.24, 6, size * 0.30)
        c.stud("bone", bind, p + n * (size * 0.20), n, size * 0.78, 1.28, 6, size * 0.22)
        c.stud("glow", bind, p + n * (size * 0.38), n, size * 0.56, 1.40, 4, size * 0.34)
        if claws:
            ref = Vector((0, 1, 0)) if abs(n.y) < 0.92 else Vector((1, 0, 0))
            across = ref.cross(n).normalized()
            up = n.cross(across).normalized()
            for k in range(6):
                ang = k * tau / 6.0 + pi / 6.0
                d_vec = across * cos(ang) + up * sin(ang) * 1.18
                p0 = p + d_vec * (size * 0.52) + n * (size * 0.14)
                p1 = p + d_vec * (size * 0.98) + n * (size * 0.28)
                p2 = p + d_vec * (size * 1.32) + n * (size * 0.06)
                clean_cord(c, "bone", bind, [p0, p1, p2], [size * 0.14, size * 0.11, 1.6], sides=5, cap_end=True)

    def torso_point(t, y, offset=0.0):
        w, d, z = profile(TORSO, y)
        # Angular gargoyle-basalt cuirass taper with pronounced sternum keel.
        keel = 12.0 * (abs(cos(t)) ** 10) * smooth(1120, 1340, y) * smooth(1530, 1445, y)
        flute = 4.5 * cos(t * 10.0) * smooth(1135, 1365, y) * smooth(1530, 1450, y)
        return roundel(t, y, w + offset + flute, d + offset + keel + flute * 0.7, z)

    # =======================================================================
    # 1. HEAD — Devilbone Horned Crown (y <= 1935mm, radial <= 190mm of (0,1730,-10))
    # =======================================================================
    def build_head():
        c = Cut()

        # Inner oxblood demon-hide neck guard / aventail (keeps nape sealed in motion).
        coif_rows = [
            (1530, 134, 128, -22),
            (1568, 114, 114, -19),
            (1612, 107, 112, -16),
            (1660, 109, 116, -15),
            (1698, 111, 119, -15),
        ]
        c.sweep(
            "hide",
            hood,
            coif_rows,
            lambda t, r: roundel(t, r[0], r[1], r[2], r[3]),
            n=28,
            arc=(0.78, tau - 0.78),
        )
        clean_cord(
            c,
            "glow",
            hood,
            [roundel(t, 1532, 136, 130, -22) for t in samples(0.78, tau - 0.78, 24)],
            3.2,
            sides=6,
        )

        # Faceted volcanic basalt skull dome with 8 sharp gargoyle flutes.
        def shell(t, h):
            front = cos(t)
            # Drops low at the nape and sweeps down over the temples, clear of eyes/jaw.
            cheek = smooth(0.55, 1.35, abs(t)) * smooth(2.25, 1.45, abs(t))
            edge = 1706.0 + 48.0 * front - 36.0 * max(0.0, -front) - 30.0 * cheek + 8.0 * cos(2.0 * t)
            k = cos(h * pi * 0.492)
            flute = (1.0 + 0.042 * cos(8.0 * t) * sin(pi * h)) * k
            return roundel(
                t,
                lerp(edge, 1858.0, sin(h * pi * 0.5)),
                118.0 * flute,
                (132.0 - 10.0 * front) * flute,
                -14.0 - 10.0 * h,
            )

        c.sweep("basalt", "Head", [0.0, 0.06, 0.18, 0.34, 0.50, 0.66, 0.82, 0.94, 1.0], shell, n=40)
        c.stud("glow", "Head", (0.0, 1858.0, -24.0), (0.0, 1.0, 0.0), 8.0, 1.0, 6)

        # Raised basalt-and-glow structural meridian ribs over the dome.
        for i in range(-4, 5):
            ang = i * tau / 8.0
            rib_mat = "glow" if i % 2 == 0 else "bone"
            pts = [shell(ang, h) for h in (0.08, 0.22, 0.38, 0.55, 0.72, 0.88)]
            clean_cord(c, rib_mat, "Head", pts, [4.2, 4.4, 4.0, 3.4, 2.6, 1.6], sides=5)

        # Swept gargoyle occipital tail guard (stays well inside z >= -176 => |z+10| <= 166mm).
        for layer, (drop, flare_z) in enumerate([(52.0, 15.0), (20.0, 8.0)]):
            def nape(t, k):
                p = shell(t, 0.0)
                mid = sin((t - 1.08) * pi / (tau - 2.16))
                jagged = 8.0 * abs(sin(6.0 * t)) * k
                return p + Vector((
                    sin(t) * (5.0 + 4.0 * k),
                    10.0 - k * (20.0 + drop * mid) - jagged,
                    cos(t) * (5.0 + flare_z * k),
                ))

            c.sweep(
                "basalt" if layer == 0 else "hide",
                "Head",
                [1.0, 0.85, 0.45, 0.0],
                nape,
                n=24,
                arc=(1.08, tau - 1.08),
            )
            if layer == 0:
                clean_cord(
                    c,
                    "glow",
                    "Head",
                    [nape(t, 1.0) for t in samples(1.08, tau - 1.08, 24)],
                    3.2,
                    sides=6,
                )

        # Sculpted temple/cheekbone fangs flanking the open face.
        for sign, _ in SIDES:
            def cheek_plate(t, v):
                p = shell(sign * t, 0.0)
                fang = sin(pi * (t - 0.88) / 0.72)
                return p + Vector((
                    sign * (6.0 + 3.0 * v),
                    12.0 - v * (26.0 + 44.0 * max(0.0, fang)),
                    (4.0 + 8.0 * v) * cos(t),
                ))

            c.sweep(
                "basalt",
                "Head",
                [1.0, 0.55, 0.0],
                cheek_plate,
                n=10,
                arc=(0.88, 1.60),
                flip=sign < 0,
            )
            clean_cord(
                c,
                "bone",
                "Head",
                [cheek_plate(t, 1.0) for t in samples(0.88, 1.60, 10)],
                3.4,
                sides=5,
            )

        # Jagged ossuary cavern-bone brow-plate & sharp central nasal fang.
        def brow(t, k):
            p = shell(t, 0.04)
            nose = max(0.0, cos(t)) ** 5
            wing = sin(min(pi, abs(t) * 1.95)) ** 2
            jagged_top = 18.0 * wing + 10.0 * abs(cos(5.0 * t))
            return p + Vector((
                (7.0 + 6.0 * k) * sin(t),
                k * (28.0 + jagged_top) - 24.0 * nose - 6.0,
                (7.0 + 6.0 * k + 14.0 * nose) * cos(t),
            ))

        c.sweep("bone", "Head", [0.0, 0.14, 0.50, 0.90, 1.0], brow, n=26, arc=(-1.60, 1.60))
        clean_cord(c, "glow", "Head", [brow(t, 0.0) for t in samples(-1.60, 1.60, 26)], 3.0, sides=6)
        clean_cord(c, "basalt", "Head", [brow(t, 1.0) for t in samples(-1.60, 1.60, 26)], 3.2, sides=6)
        for sign, _ in SIDES:
            for ang in (0.48, 0.96, 1.42):
                c.stud("glow", "Head", brow(sign * ang, 0.45), (sign * sin(ang), 0.1, cos(ang)), 5.0, 1.0, 6)
        cavern_seal(c, "Head", brow(0.0, 0.58), (0.0, 0.12, 1.0), 16.0)

        # Central sagittal basalt-and-bone spine crest (peaks y <= 1916mm).
        crest = [
            (92.0, 1796.0, 1814.0),
            (62.0, 1826.0, 1852.0),
            (18.0, 1852.0, 1884.0),
            (-32.0, 1854.0, 1894.0),
            (-82.0, 1838.0, 1884.0),
            (-126.0, 1800.0, 1852.0),
            (-156.0, 1756.0, 1800.0),
        ]
        for sign, _ in SIDES:
            c.panel(
                "basalt",
                "Head",
                [
                    [(sign * w, lerp(lo, hi, k), z) for z, lo, hi in crest]
                    for k, w in ((0.0, 9.0), (0.55, 7.0), (1.0, 1.5))
                ],
                flip=sign < 0,
            )
            clean_cord(c, "glow", "Head", [(sign * 8.5, lo + 6.0, z) for z, lo, _ in crest], 2.8, sides=5)
        # Five jagged bone spine teeth rising gently along the crest (max y <= 1918mm).
        for z, _, hi in crest[1:-1]:
            p0 = Vector((0.0, hi - 4.0, z))
            p1 = Vector((0.0, min(1912.0, hi + 14.0), z - 12.0))
            p2 = Vector((0.0, min(1918.0, hi + 20.0), z - 22.0))
            clean_cord(c, "bone", "Head", [p0, p1, p2], [5.8, 3.8, 1.4], sides=5, cap_end=True)

        # Twin swept ribbed demon/goat horns (strictly y <= 1922mm, radial <= 178mm!).
        for sign, _ in SIDES:
            n_pts = 16
            horn_pts = []
            horn_r = []
            for k in range(n_pts):
                u = k / (n_pts - 1)
                hx = sign * (62.0 + 84.0 * sin(u * 2.15) - 18.0 * (u ** 3))
                hy = 1788.0 + 122.0 * (u ** 0.78) + 10.0 * sin(u * pi)
                hz = 56.0 - 174.0 * (u ** 1.32)
                ring = 1.0 + 0.14 * sin(u * 9.0 * tau) * smooth(0.06, 0.20, u) * smooth(0.98, 0.80, u)
                r = lerp(18.0, 2.4, u ** 0.86) * ring
                horn_pts.append(Vector((hx, hy, hz)))
                horn_r.append(r)
            clean_cord(c, "bone", "Head", horn_pts, horn_r, sides=8, cap_end=True)

            # Basalt horn-root socket collar & twin bioluminescent rings.
            clean_cord(c, "basalt", "Head", horn_pts[:4], [22.0, 21.0, 19.5, 17.5], sides=8)
            for ring_idx in (2, 4):
                p_curr = horn_pts[ring_idx]
                tangent = (horn_pts[ring_idx + 1] - horn_pts[ring_idx - 1]).normalized()
                ref = Vector((0, 1, 0)) if abs(tangent.y) < 0.9 else Vector((1, 0, 0))
                ax1 = ref.cross(tangent).normalized()
                ax2 = tangent.cross(ax1).normalized()
                rr = horn_r[ring_idx] + 2.6
                loop_pts = [p_curr + rr * (cos(tau * m / 12) * ax1 + sin(tau * m / 12) * ax2) for m in range(12)]
                clean_cord(c, "glow", "Head", loop_pts, 2.5, sides=5, closed=True)

            # Secondary smaller lower temple spur-horn curving back over the ear.
            spur_pts, spur_r = [], []
            for k in range(9):
                u = k / 8.0
                sx = sign * (104.0 + 28.0 * sin(u * 2.0))
                sy = 1726.0 + 42.0 * (u ** 0.9)
                sz = -4.0 - 108.0 * (u ** 1.15)
                spur_pts.append(Vector((sx, sy, sz)))
                spur_r.append(lerp(9.5, 1.8, u ** 0.85))
            clean_cord(c, "bone", "Head", spur_pts, spur_r, sides=6, cap_end=True)
            c.stud("basalt", "Head", spur_pts[0], (sign, 0.0, 0.2), 11.0, 1.0, 6)

        return c

    # =======================================================================
    # 2. CHEST — Abyssal Devilbone Cuirass (sleeves |x| >= 560mm -> 665mm)
    # =======================================================================
    def build_chest():
        c = Cut()

        # Full oxblood demon-hide undercoat over TORSO + articulated neck sleeve.
        c.sweep(
            "hide",
            spine,
            [row[0] for row in TORSO],
            lambda t, y: roundel(t, y, profile(TORSO, y)[0] + 6.0, profile(TORSO, y)[1] + 6.0, profile(TORSO, y)[2]),
            n=44,
        )
        c.rings(
            "hide",
            hood,
            [
                (1510, 118, 112, -29),
                (1547, 108, 102, -29),
                (1564, 93, 91, -26),
                (1592, 64, 70, -14),
            ],
            n=28,
        )

        # Jagged gargoyle-basalt gorget flaring up behind the ears, dipped at throat.
        def gorget(t, v):
            ear_peak = (sin(t) ** 2) * (0.65 + 0.35 * max(0.0, -cos(t)))
            lo = 1474.0 + 10.0 * abs(sin(t))
            hi = 1528.0 + 54.0 * ear_peak + 14.0 * max(0.0, -cos(t))
            y = lerp(lo, hi, v)
            w = lerp(188.0, 114.0 + 24.0 * ear_peak, v)
            d = lerp(156.0, 106.0 + 14.0 * max(0.0, -cos(t)), v)
            return roundel(t, y, w, d, lerp(-25.0, -29.0, v))

        c.sweep("basalt", spine, [0.0, 0.25, 0.65, 1.0], gorget, n=32)
        clean_cord(c, "glow", spine, [gorget(t, 1.0) for t in samples(-pi, pi, 32)[:-1]], 4.0, sides=5, closed=True)

        # Three jagged bat-wing basalt & demon-hide lower fauld lames (y = 895..1145).
        for i in range(3):
            def fauld(t, v):
                point = 24.0 * (abs(cos(3.0 * t)) ** 1.6) * (1.0 - v)
                y = 898.0 + 58.0 * i + v * 84.0 - point
                return torso_point(t, y, 10.0 + (1.0 - v) * 18.0 + 4.0 * sin(v * pi))

            mat = "basalt" if i % 2 == 0 else "hide"
            c.sweep(mat, "pelvis", [0.0, 0.08, 0.52, 0.92, 1.0], fauld, n=36)
            clean_cord(c, "glow", "pelvis", [fauld(t, 0.0) for t in samples(-pi, pi, 36)[:-1]], 3.8, sides=5, closed=True)

        # Two-piece ribbed gargoyle-basalt cuirass (plackart + upper breastplate).
        for i in range(2):
            def breast(t, v):
                start = (1116.0 if i == 0 else 1206.0) + (66.0 if i else 20.0) * abs(sin(t))
                top = (1276.0 if i == 0 else 1518.0) - 22.0 * abs(cos(t))
                return torso_point(t, lerp(start, top, v), 8.0 + (1.0 - v) * (10.0 + 6.0 * i))

            c.sweep("basalt", spine, [0.0, 0.05, 0.18, 0.36, 0.54, 0.72, 0.88, 1.0], breast, n=42)
            clean_cord(c, "glow", spine, [breast(t, 0.0) for t in samples(-pi, pi, 42)[:-1]], 4.4, sides=5, closed=True)

        # Heavy demon-hide & basalt waist belt with glowing cavern-crystal buckle.
        def girdle(t, h):
            return torso_point(t, 1076.0 + h + 10.0 * sin(t + 0.2), 23.0 - abs(h) * 0.16)

        c.sweep("hide", spine, [-34.0, -24.0, 0.0, 24.0, 34.0], girdle, n=36)
        c.sweep("basalt", spine, [-16.0, 0.0, 16.0], lambda t, h: girdle(t, h) + Vector((3.0 * sin(t), 0.0, 3.0 * cos(t))), n=36)
        for sign, _ in SIDES:
            for ang in (0.42, 0.78, 1.24, 1.85, 2.52):
                c.stud("bone", spine, girdle(sign * ang, 0.0), (sin(sign * ang), 0.0, cos(ang)), 7.0, 1.15, 6)
        cavern_seal(c, spine, girdle(0.0, 0.0), (0.0, 0.0, 1.0), 34.0)

        # Iconic Ossuary Rib-Straps wrapping the cuirass from dorsal bone spine to sternum!
        spine_pts = [torso_point(pi, y, 22.0) for y in samples(1135.0, 1495.0, 12)]
        clean_cord(c, "bone", spine, spine_pts, [10.0, 11.0, 11.5, 11.5, 11.0, 11.0, 11.0, 10.5, 10.0, 9.5, 9.0, 8.0, 6.5], sides=7)
        for y_v in (1165.0, 1218.0, 1272.0, 1326.0, 1380.0, 1434.0, 1480.0):
            p_b = torso_point(pi, y_v, 22.0)
            clean_cord(c, "bone", spine, [p_b, p_b + Vector((0.0, 8.0, -16.0)), p_b + Vector((0.0, 16.0, -28.0))], [7.5, 4.8, 1.6], sides=5, cap_end=True)

        for rib_idx, y_base in enumerate((1182.0, 1252.0, 1322.0, 1392.0)):
            for sign, _ in SIDES:
                rib_pts, rib_r = [], []
                for k in range(13):
                    u = k / 12.0
                    # Wraps from back dorsal spine (t=pi) around flank to sternum clasp (t=0.22).
                    ang = sign * lerp(pi - 0.08, 0.24 + 0.05 * (rib_idx == 2), u)
                    y_rib = y_base - 18.0 * sin(u * pi) + 14.0 * u
                    off = 22.0 + 4.0 * sin(u * pi)
                    rib_pts.append(torso_point(ang, y_rib, off))
                    rib_r.append(lerp(8.8, 6.2, u) + 2.4 * sin(u * pi))
                clean_cord(c, "bone", spine, rib_pts, rib_r, sides=6, cap_end=True)
                # Glowing cavern-mineral clasp rivet where each bone rib anchors near the sternum.
                c.stud("glow", spine, rib_pts[-1], (sin(sign * 0.28), 0.0, cos(0.28)), 6.5, 1.1, 6)

        # Glowing bioluminescent cavern-crystal core seal on front sternum & upper back,
        # with radiant vein-filigree wings flaring toward the clavicles.
        for center_t, core_y, sz in ((0.0, 1364.0, 36.0), (pi, 1372.0, 26.0)):
            n_dir = (0.0, 0.0, 1.0 if center_t == 0.0 else -1.0)
            p_core = torso_point(center_t, core_y, 22.0)
            cavern_seal(c, spine, p_core, n_dir, sz, claws=(center_t == 0.0))
            for sign, _ in SIDES:
                for branch in range(2):
                    pts = []
                    rads = []
                    for k in range(9):
                        u = k / 8.0
                        ang = center_t + sign * lerp(0.16, 0.78 + 0.14 * branch, u)
                        yy = core_y + lerp(6.0 - 16.0 * branch, 108.0 - 38.0 * branch, u ** 0.85)
                        pts.append(torso_point(ang, yy, 21.0))
                        rads.append(lerp(5.2, 1.6, u))
                    clean_cord(c, "glow", spine, pts, rads, sides=5, cap_end=True)

        # Long oxblood demon-hide sleeves (|x| reaches 665mm >> 540mm!) + rerebrace + elbow couter.
        arm_prof = [
            (135, 76, 1456), (192, 93, 1452), (242, 95, 1448),
            (313, 85, 1435), (390, 72, 1433), (446, 70, 1444),
            (489, 80, 1444), (542, 72, 1442), (595, 62, 1448),
            (645, 51, 1450), (665, 47, 1451),
        ]

        for sign, side in SIDES:
            bind = arm(side)

            def sleeve(t, x, add=0.0):
                r, y = profile(arm_prof, x)
                rad = r + add
                return Vector((sign * x, y + sin(t) * rad, -69.0 + cos(t) * rad * 0.92))

            c.sweep("hide", bind, [row[0] for row in arm_prof], sleeve, n=24, flip=sign > 0)

            # Faceted basalt upper-arm rerebrace + lower forearm overlap splint.
            for low, high in ((276.0, 404.0), (476.0, 578.0)):
                c.sweep(
                    "basalt",
                    bind,
                    [low, low + 10.0, (low + high) * 0.5, high - 8.0, high],
                    lambda t, x: sleeve(t, x, 6.0 + 5.0 * cos(6.0 * t)),
                    n=24,
                    flip=sign > 0,
                )
                clean_cord(
                    c,
                    "glow",
                    bind,
                    [sleeve(t, low + 6.0, 10.0) for t in samples(-pi, pi, 24)[:-1]],
                    3.0,
                    sides=5,
                    closed=True,
                )

            # Spiked basalt & bone elbow couter (x = 388..486mm) with rear bone spur.
            c.sweep(
                "basalt",
                bind,
                [388.0, 408.0, 438.0, 468.0, 486.0],
                lambda t, x: sleeve(t, x, 11.0 + 16.0 * sin(pi * (x - 388.0) / 98.0)),
                n=20,
                flip=sign > 0,
            )
            p_elb = sleeve(pi, 436.0, 24.0)
            clean_cord(
                c,
                "bone",
                bind,
                [
                    p_elb,
                    p_elb + Vector((-sign * 14.0, -8.0, -24.0)),
                    p_elb + Vector((-sign * 28.0, -14.0, -44.0)),
                ],
                [10.0, 6.5, 1.8],
                sides=6,
                cap_end=True,
            )
            c.stud("glow", bind, sleeve(pi * 0.5, 438.0, 26.0), (0.0, 1.0, 0.0), 8.0, 1.1, 6)

            # Jagged winged/spiked demon-basalt pauldrons (3 nested gargoyle lames).
            for i in reversed(range(3)):
                def cap(t, v):
                    up = max(0.0, sin(t))
                    wing_flare = 28.0 * (up ** 3) * (1.0 if i == 0 else 0.55)
                    scallop = 11.0 * abs(cos(4.0 * t)) * v
                    x = 148.0 + 44.0 * i + v * (120.0 + wing_flare + scallop)
                    r = 138.0 - 11.0 * i + 12.0 * up + 9.0 * sin(v * pi) - 42.0 * ((1.0 - v) ** 4)
                    r += 6.0 * cos(6.0 * t) * sin(pi * v)
                    return Vector((sign * x, 1456.0 + sin(t) * r, -64.0 + cos(t) * r * 0.94))

                arc = (-0.28, pi + 0.28)
                mat = "basalt" if i != 1 else "hide"
                c.sweep(mat, bind, [0.0, 0.10, 0.30, 0.55, 0.80, 1.0], cap, n=24, arc=arc, flip=sign > 0)
                clean_cord(c, "glow", bind, [cap(t, 1.0) for t in samples(*arc, 24)], 4.6, sides=6)
                for ang in (0.08, 0.72, 1.57, 2.42, 3.06):
                    c.stud("bone" if i == 0 else "glow", bind, cap(ang, 0.84), (0.0, sin(ang), cos(ang)), 6.5, 1.0, 6)

            # Raised winged basalt upper fin & twin curved ossuary bone shoulder horns!
            def wing_fin(u, v):
                x = 165.0 + 135.0 * u
                arch = sin(u * pi)
                y = 1580.0 + 18.0 * arch + v * (32.0 + 26.0 * arch)
                z = -64.0 + lerp(-24.0, 22.0, u) * (1.0 - 0.3 * v)
                return Vector((sign * x, y, z))

            for side_thick in (-1.0, 1.0):
                c.panel(
                    "basalt",
                    bind,
                    [
                        [wing_fin(u, v) + Vector((0.0, 0.0, side_thick * lerp(7.0, 1.5, v))) for u in samples(0.0, 1.0, 12)]
                        for v in (0.0, 0.5, 1.0)
                    ],
                    flip=(side_thick < 0) ^ (sign < 0),
                )
            clean_cord(c, "glow", bind, [wing_fin(u, 1.0) for u in samples(0.0, 1.0, 12)], 3.8, sides=5)

            for sp_x, sp_z, sp_h, sp_out in ((204.0, -56.0, 68.0, 32.0), (262.0, -76.0, 56.0, 44.0)):
                sp_pts = []
                sp_r = []
                for k in range(8):
                    u = k / 7.0
                    px = sign * (sp_x + sp_out * (u ** 1.25))
                    py = 1592.0 + sp_h * (u ** 0.85)
                    pz = sp_z - 22.0 * (u ** 1.4)
                    sp_pts.append(Vector((px, py, pz)))
                    sp_r.append(lerp(11.5, 1.8, u ** 0.85))
                clean_cord(c, "bone", bind, sp_pts, sp_r, sides=6, cap_end=True)

            cavern_seal(c, bind, (sign * 234.0, 1602.0, -64.0), (0.0, 1.0, 0.0), 26.0)

        return c

    # =======================================================================
    # 3. HANDS — Gargoyle Claw Gauntlets (glove_pat + vambraces 535..708mm)
    # =======================================================================
    def build_hands():
        c = Cut()

        # Finger-weighted articulated hand mesh from glove_pat.
        vertices, faces = glove_pat
        base = len(c.points)
        for p, normal, _, skin in vertices:
            pad = lerp(4.0, 2.1, smooth(755.0, 835.0, abs(p.x)))
            c.vertex(p + normal * pad, skin)
        for face in faces:
            p0, n0, _, _ = vertices[face[0]]
            ax = abs(p0.x)
            if n0.y <= -0.18:
                mat = "hide"
            elif ax >= 834.0:
                mat = "bone"
            else:
                mat = "basalt"
            c.face(mat, tuple(base + idx for idx in face), [vertices[idx][2] for idx in face])

        cuff_prof = [
            (532, 78, 1443),
            (564, 75, 1443),
            (622, 62, 1445),
            (682, 48, 1448),
            (710, 45, 1447),
        ]

        for sign, side in SIDES:
            bind = arm(side)

            def cuff(t, x, add=0.0):
                r, y = profile(cuff_prof, x)
                return Vector((sign * x, y + (r + add) * sin(t), -66.0 + (r * 0.94 + add) * cos(t)))

            # Oxblood demon-hide inner cuff wrapping 535..708mm.
            c.sweep("hide", bind, [535.0, 548.0, 572.0, 608.0, 644.0, 678.0, 696.0, 708.0], cuff, n=22, flip=sign > 0)
            for rx in (546.0, 694.0):
                c.sweep("glow", bind, [rx - 9.0, rx, rx + 9.0], lambda t, h: cuff(t, h, 5.5), n=22, flip=sign > 0)

            # Spiked faceted basalt outer forearm vambrace (538..704mm).
            def vambrace(t, h):
                x = lerp(538.0, 704.0, h)
                flare = 12.0 * (1.0 - h) * (max(0.0, sin(t)) ** 2)
                keel = 9.0 * (max(0.0, sin(t)) ** 4)
                return cuff(t, x, 9.0 + flare + keel + 3.5 * cos(5.0 * t))

            c.sweep("basalt", bind, [0.0, 0.10, 0.35, 0.65, 0.90, 1.0], vambrace, n=18, arc=(-0.18, pi + 0.18), flip=sign > 0)
            clean_cord(c, "glow", bind, [vambrace(t, 0.0) for t in samples(-0.18, pi + 0.18, 18)], 3.4, sides=5)
            clean_cord(c, "glow", bind, [vambrace(t, 1.0) for t in samples(-0.18, pi + 0.18, 18)], 3.0, sides=5)
            # Longitudinal glowing vein ridges flanking the dorsal vambrace keel.
            for ridge_t in (pi * 0.32, pi * 0.68):
                clean_cord(c, "glow", bind, [vambrace(ridge_t, h) for h in samples(0.04, 0.96, 8)], 2.8, sides=5)

            # Three swept gargoyle bone/basalt forearm spikes raking toward the elbow.
            for k_sp, (sx, sh) in enumerate(((566.0, 34.0), (618.0, 28.0), (664.0, 22.0))):
                p0 = cuff(pi * 0.5, sx, 16.0)
                p1 = p0 + Vector((-sign * 14.0, sh * 0.65, -4.0))
                p2 = p0 + Vector((-sign * 28.0, sh, -8.0))
                clean_cord(c, "bone" if k_sp != 1 else "basalt", bind, [p0, p1, p2], [7.5, 4.8, 1.6], sides=5, cap_end=True)

            cavern_seal(c, bind, cuff(pi * 0.5, 616.0, 20.0), (0.0, 1.0, 0.0), 15.0)

            # Three overlapping dorsal basalt metacarpal lames over the back of the hand.
            for i in range(3):
                c.sweep(
                    "basalt",
                    bind,
                    [0.0, 0.15, 0.85, 1.0],
                    lambda t, v: Vector((
                        sign * (692.0 + 29.0 * i + 38.0 * v + 5.0 * sin(t)),
                        1446.0 + (41.0 - 2.0 * i + 4.0 * v) * sin(t),
                        -58.0 + (0.94 + 0.07 * v) * (44.0 + 5.5 * i) * cos(t),
                    )),
                    n=12,
                    arc=(0.08, pi - 0.08),
                    flip=sign > 0,
                )
            # Glowing rim along distal metacarpal lame.
            clean_cord(
                c,
                "glow",
                bind,
                [
                    Vector((
                        sign * (784.0 + 5.0 * sin(t)),
                        1446.0 + 42.0 * sin(t),
                        -58.0 + 55.0 * cos(t),
                    ))
                    for t in samples(0.10, pi - 0.10, 12)
                ],
                2.8,
                sides=5,
            )

            # Raised ossuary bone knuckle-ridge bar + 4 bone knuckle spurs + finger claws!
            knuckle_pts = [
                Vector((sign * (788.0 + 8.0 * sin(pi * u)), 1474.0 + 5.0 * sin(pi * u), lerp(-102.0, -24.0, u)))
                for u in samples(0.0, 1.0, 8)
            ]
            clean_cord(c, "bone", bind, knuckle_pts, [5.5, 6.8, 7.5, 8.0, 8.2, 8.0, 7.5, 6.6, 5.2], sides=6, cap_end=True)

            for finger, fx, fz in (
                ("index", 798.0, -29.0),
                ("middle", 796.0, -53.0),
                ("ring", 789.0, -78.0),
                ("pinky", 778.0, -100.0),
            ):
                # Sharp bone knuckle horn anchored on each first phalanx.
                b1 = f"{finger}_01_{side}"
                kp0 = Vector((sign * (fx - 4.0), 1468.0, fz))
                kp1 = Vector((sign * (fx + 4.0), 1482.0, fz))
                kp2 = Vector((sign * (fx + 10.0), 1490.0, fz))
                clean_cord(c, "bone", b1, [kp0, kp1, kp2], [5.2, 3.6, 1.4], sides=5, cap_end=True)
                for seg in range(2):
                    bone = f"{finger}_0{seg + 1}_{side}"
                    mat_seg = "basalt" if seg == 0 else "bone"
                    c.sweep(
                        mat_seg,
                        bone,
                        [0.0, 6.0, 26.0, 33.0],
                        lambda t, h: Vector((
                            sign * (fx + seg * 32.0 + h),
                            1449.0 + (21.0 - 2.0 * seg + 2.2 * cos(h * 0.12)) * sin(t),
                            fz + 13.0 * cos(t),
                        )),
                        n=7,
                        arc=(0.16, pi - 0.16),
                        flip=sign > 0,
                    )

        return c

    # =======================================================================
    # 4. LEGS — Charnel Basalt Greaves (y = 165..1040mm, reaches <= 220mm)
    # =======================================================================
    def build_legs():
        c = Cut()

        # Pelvis demon-hide breech foundation (reaches y = 1040mm cleanly under chest faulds).
        c.rings(
            "hide",
            "pelvis",
            [
                (836, 164, 110, -39),
                (878, 184, 132, -38),
                (945, 180, 138, -34),
                (1002, 168, 133, -30),
                (1040, 156, 118, -26),
            ],
            n=32,
        )

        # Under-hose rows starting at y = 165mm (safely <= 220mm & <= 260mm to tuck into boots!).
        leg_ys = [165.0] + [r[0] for r in HOSE if r[0] >= 220]

        for sign, side in SIDES:
            bind = leg(side)

            # Fitted oxblood demon-hide inner hose.
            c.sweep("hide", bind, leg_ys, lambda t, y: hose(sign, t, y, 2.0), n=22)

            # Retention straps with glowing buckles at shin & thigh.
            for strap_y in (310.0, 456.0, 646.0, 792.0):
                c.sweep(
                    "hide",
                    bind,
                    [strap_y - 15.0, strap_y - 10.0, strap_y + 10.0, strap_y + 15.0],
                    lambda t, y: hose(sign, t, y + sign * 12.0 * sin(t), 11.0),
                    n=20,
                )
                bt = 0.78 * sign
                c.stud("glow", bind, hose(sign, bt, strap_y + 8.0, 16.0), (sin(bt), 0.0, cos(bt)), 7.5, 1.0, 6)

            # Layered oxblood demon-hide & basalt jagged thigh faulds/tassets (y = 635..995).
            a = -0.58 if sign > 0 else -2.62
            b = 2.62 if sign > 0 else 0.58
            for i in range(3):
                def tasset(t, v):
                    fang = 38.0 * (max(0.0, cos(t - 0.58 * sign)) ** 3.2) * (1.0 - v)
                    y = 640.0 + i * 88.0 + v * 155.0 - fang
                    return hose(sign, t, y, 16.0 + 11.0 * (1.0 - v) + 4.5 * cos(5.0 * t))

                t_mat = "hide" if i % 2 == 0 else "basalt"
                c.sweep(t_mat, bind, [0.0, 0.10, 0.48, 0.88, 1.0], tasset, n=20, arc=(a, b))
                clean_cord(c, "glow", bind, [tasset(t, 0.0) for t in samples(a, b, 20)], 3.8, sides=5)
                for ang in (a + 0.18, b - 0.18, 0.58 * sign):
                    c.stud("bone", bind, tasset(ang, 0.18), (sin(ang), 0.0, cos(ang)), 6.0, 1.1, 6)

            # Split front & rear demon-hide battle-tasset panels (weighted smoothly per leg).
            def skirt_bind(p):
                if p.y > 670.0:
                    return between("thigh_" + side, "pelvis", smooth(685.0, 980.0, p.y))
                return between("calf_" + side, "thigh_" + side, smooth(260.0, 645.0, p.y))

            for face_ang in (0.0, pi):
                def loin_panel(t, v):
                    hem = 590.0 + 46.0 * (t ** 1.4) + (20.0 if face_ang == pi else 0.0)
                    y = lerp(hem, 1020.0, v)
                    ang = face_ang + sign * (0.08 + t * 0.72)
                    w = lerp(218.0, 184.0, v)
                    d = lerp(164.0, 144.0, v)
                    return roundel(ang, y, w, d, -34.0)

                c.sweep("hide", skirt_bind, [0.0, 0.15, 0.50, 0.85, 1.0], loin_panel, n=12, arc=(0.0, 1.0), flip=sign < 0)
                clean_cord(c, "glow", skirt_bind, [loin_panel(t, 0.0) for t in samples(0.0, 1.0, 12)], 3.5, sides=5)

            # Cavern-veined basalt thigh guards (cuisses, y = 590..895) with glowing veins.
            ca = -1.15 if sign > 0 else -1.85
            cb = 1.85 if sign > 0 else 1.15

            def cuisse(t, y):
                crest = 11.0 * (max(0.0, cos(t - 0.18 * sign)) ** 6)
                return hose(sign, t, y, 12.0 + crest)

            c.sweep("basalt", bind, [592.0, 640.0, 715.0, 800.0, 888.0], cuisse, n=18, arc=(ca, cb))
            for vt in (0.0, 0.45 * sign, -0.35 * sign):
                clean_cord(
                    c,
                    "glow",
                    bind,
                    [cuisse(vt + 0.08 * sign * sin(k * 0.9), y) for k, y in enumerate(samples(604.0, 876.0, 7))],
                    3.2,
                    sides=5,
                )

            # Spiked ossuary bone knee-cops (poleyns, y = 492..604) on basalt knee shell.
            def poleyn(t, v):
                y = lerp(492.0, 604.0, v)
                dome = sin(v * pi)
                point = 18.0 * dome * (max(0.0, cos(t)) ** 4)
                return hose(sign, t, y, 12.0 + 10.0 * dome + point)

            c.sweep("basalt", bind, [0.0, 0.18, 0.50, 0.82, 1.0], poleyn, n=18, arc=(-1.72, 1.72))
            clean_cord(c, "glow", bind, [poleyn(t, 0.0) for t in samples(-1.72, 1.72, 18)], 3.4, sides=5)
            clean_cord(c, "glow", bind, [poleyn(t, 1.0) for t in samples(-1.72, 1.72, 18)], 3.4, sides=5)

            # Sculpted bone knee-cop crest horn + lateral bone wing-fangs!
            kn_base = poleyn(0.0, 0.52)
            clean_cord(
                c,
                "bone",
                bind,
                [
                    kn_base + Vector((0.0, -20.0, -6.0)),
                    kn_base + Vector((0.0, 4.0, 14.0)),
                    kn_base + Vector((0.0, 26.0, 32.0)),
                    kn_base + Vector((0.0, 42.0, 38.0)),
                ],
                [12.0, 10.5, 6.2, 1.8],
                sides=6,
                cap_end=True,
            )
            for ws in (-1.0, 1.0):
                wp0 = poleyn(ws * 0.92, 0.50)
                wp1 = wp0 + Vector((ws * 18.0, 10.0, -4.0))
                wp2 = wp0 + Vector((ws * 32.0, 22.0, -14.0))
                clean_cord(c, "bone", bind, [wp0, wp1, wp2], [9.5, 6.2, 1.8], sides=5, cap_end=True)
            cavern_seal(c, bind, poleyn(0.0, 0.45) + Vector((0.0, 0.0, 4.0)), (0.0, 0.0, 1.0), 19.0)

            # Heavy basalt-plate greaves (y = 185..512) with shin keel, glowing vein & bone splints.
            def greave(t, y):
                peak = 26.0 * cos(t) * smooth(392.0, 496.0, y)
                keel = 14.0 * (max(0.0, cos(t)) ** 8)
                return hose(sign, t, y + peak, 10.0 + keel)

            greave_ys = [185.0, 225.0, 290.0, 366.0, 442.0, 496.0]
            c.sweep("basalt", bind, greave_ys, greave, n=22, arc=(-1.96, 1.96))
            # Central vertical glowing cavern vein down the shin keel.
            clean_cord(c, "glow", bind, [greave(0.0, y) + Vector((0.0, 0.0, 3.0)) for y in greave_ys], 4.2, sides=6)
            # Twin ossuary bone splint ridges flanking the basalt greave.
            for fs in (-0.68, 0.68):
                clean_cord(
                    c,
                    "bone",
                    bind,
                    [greave(fs, y) + Vector((sin(fs) * 3.0, 0.0, cos(fs) * 3.0)) for y in greave_ys],
                    [4.5, 5.2, 5.8, 5.8, 5.2, 3.2],
                    sides=5,
                    cap_end=True,
                )

        return c

    # =======================================================================
    # 5. FEET — Spurred Cavern Sabatons (y = 0..360mm)
    # =======================================================================
    def build_feet():
        c = Cut()

        boot_prof = [
            (2, 65, 160, 14),
            (15, 67, 162, 14),
            (24, 64, 158, 14),
            (55, 63, 152, 14),
            (80, 60, 136, 1),
            (115, 59, 96, -41),
            (150, 60, 75, -68),
            (203, 62, 70, -71),
            (288, 72, 80, -64),
            (345, 78, 88, -56),
            (360, 81, 92, -54),
        ]

        for sign, side in SIDES:
            def bind(p):
                if p.y > 78.0:
                    return between("foot_" + side, "calf_" + side, smooth(78.0, 173.0, p.y))
                return between("foot_" + side, "ball_" + side, smooth(19.0, 91.0, p.z))

            def boot(t, h, offset=0.0):
                w, depth, z = profile(boot_prof, h)
                a, b = sin(t), cos(t)
                shape = 1.0 + 0.13 * (sin(2.0 * t) ** 2) * smooth(140.0, 70.0, h)
                heel = 1.0 - 0.15 * max(-b, 0.0) * smooth(140.0, 70.0, h)
                return Vector((
                    sign * 94.0 + a * (w + offset) * shape * heel,
                    h - 30.0 * (max(0.0, b) ** 2) * smooth(24.0, 80.0, h) * smooth(155.0, 80.0, h),
                    z + b * (depth + offset) * shape,
                ))

            # Heavy armored basalt sole platform (closed cleanly underfoot at y = 2mm).
            c.sweep("basalt", bind, [2.0, 6.0, 15.0, 20.0, 25.0], lambda t, h: boot(t, h, 4.0), n=24)
            base_sole = len(c.points) - 24 * 5
            c.face(
                "basalt",
                tuple(reversed(range(base_sole, base_sole + 24))),
                [(sin(tau * j / 24.0) * 0.2, cos(tau * j / 24.0) * 0.5) for j in reversed(range(24))],
            )

            # Fitted demon-hide inner boot rising cleanly to y = 352mm.
            c.sweep(
                "hide",
                bind,
                [18.0, 30.0, 56.0, 78.0, 102.0, 138.0, 185.0, 245.0, 300.0, 352.0],
                boot,
                n=24,
            )

            # Riveted basalt ankle guards + jagged upper cuff rising cleanly to y <= 358mm.
            for cuff_y, span_lo, span_hi, peak_h in ((162.0, 28.0, 26.0, 10.0), (324.0, 28.0, 20.0, 11.0)):
                def collar(t, y):
                    flare = 9.0 + 4.0 * max(0.0, cos(t))
                    return boot(t, min(355.0, y + cos(t) * peak_h), flare)

                c.sweep(
                    "basalt",
                    bind,
                    [cuff_y - span_lo, cuff_y - span_lo * 0.6, cuff_y + span_hi * 0.6, cuff_y + span_hi],
                    collar,
                    n=24,
                )
                clean_cord(
                    c,
                    "glow",
                    bind,
                    [collar(t, cuff_y + span_hi) for t in samples(-pi, pi, 24)[:-1]],
                    3.2,
                    sides=5,
                    closed=True,
                )
                # Rivets ringing the ankle guards.
                for r_idx in range(8):
                    ang = r_idx * tau / 8.0
                    c.stud("bone" if r_idx % 2 == 0 else "glow", bind, collar(ang, cuff_y), (sin(ang), 0.0, cos(ang)), 5.0, 1.0, 6)

            # Flared lateral & medial riveted ankle-shield plates (y = 100..215mm).
            for s_ank in (-1.0, 1.0):
                p_ank = boot(s_ank * pi * 0.5, 148.0, 14.0)
                c.stud("basalt", bind, p_ank, (s_ank, 0.05, 0.0), 26.0, 1.25, 6, 12.0)
                c.stud("glow", bind, p_ank + Vector((s_ank * 9.0, 0.0, 0.0)), (s_ank, 0.05, 0.0), 11.0, 1.2, 4, 8.0)

            # Five overlapping articulated basalt demon-sabaton foot lames.
            def sabaton_lame(i, t, v):
                z = 176.0 - 38.0 * i - 50.0 * v
                x = 71.0 - 25.0 * smooth(132.0, 178.0, z)
                top = 40.0 + 94.0 * smooth(180.0, -20.0, z)
                return Vector((sign * 94.0 + x * sin(t), 22.0 + (top + 11.0 * (1.0 - v)) * cos(t), z))

            for i in range(5):
                c.sweep(
                    "basalt",
                    bind,
                    [0.0, 0.12, 0.55, 1.0],
                    lambda t, v, idx=i: sabaton_lame(idx, t, v),
                    n=14,
                    arc=(-1.54, 1.54),
                )
                clean_cord(
                    c,
                    "glow",
                    bind,
                    [sabaton_lame(i, t, 0.0) for t in samples(-1.54, 1.54, 14)],
                    3.2,
                    sides=5,
                )
                for rt in (-1.18, 1.18):
                    c.stud("bone", bind, sabaton_lame(i, rt, 0.28), (sin(rt), cos(rt), 0.0), 4.8, 1.0, 6)

            # Twin front ridge plates running down the dorsal vamp to twin pointed toe talons!
            for r_side in (-1.0, 1.0):
                def ridge_plate(u, v):
                    z = lerp(-6.0, 182.0, u)
                    x_off = r_side * lerp(32.0, 14.0, u ** 0.85)
                    y_base = lerp(126.0, 34.0, u ** 0.78)
                    crest_h = lerp(12.0, 22.0, sin(u * pi)) * v + 6.0 * u * v
                    return Vector((sign * 94.0 + x_off, y_base + crest_h, z))

                for thick in (-1.0, 1.0):
                    c.panel(
                        "basalt",
                        bind,
                        [
                            [ridge_plate(u, v) + Vector((thick * lerp(5.5, 1.4, v), 0.0, 0.0)) for u in samples(0.0, 1.0, 10)]
                            for v in (0.0, 0.55, 1.0)
                        ],
                        flip=thick > 0,
                    )
                # Bone claw crest capping each front ridge plate into a sharp toe fang.
                crest_pts = [ridge_plate(u, 1.0) for u in samples(0.0, 1.0, 10)]
                crest_pts.append(Vector((sign * 94.0 + r_side * 11.0, 32.0, 194.0)))
                clean_cord(
                    c,
                    "bone",
                    bind,
                    crest_pts,
                    [4.5, 5.2, 5.8, 6.0, 5.8, 5.4, 5.0, 4.6, 4.2, 3.6, 2.8, 1.6],
                    sides=5,
                    cap_end=True,
                )

            # Glowing midline vein nestled between the twin front ridge plates.
            mid_vein = [
                Vector((sign * 94.0, lerp(132.0, 48.0, u ** 0.82), lerp(-10.0, 174.0, u)))
                for u in samples(0.0, 1.0, 9)
            ]
            clean_cord(c, "glow", bind, mid_vein, [4.2, 4.4, 4.5, 4.4, 4.2, 4.0, 3.6, 3.2, 2.6, 1.8], sides=5, cap_end=True)

            # Armored basalt heel counter & swept ossuary bone heel spurs!
            c.sweep(
                "basalt",
                bind,
                [24.0, 52.0, 88.0, 126.0],
                lambda t, h: boot(t, h, 8.0),
                n=14,
                arc=(1.88, tau - 1.88),
            )
            p_heel = boot(pi, 58.0, 10.0)
            heel_spur = [
                p_heel,
                p_heel + Vector((0.0, 6.0, -18.0)),
                p_heel + Vector((0.0, 18.0, -36.0)),
                p_heel + Vector((0.0, 32.0, -52.0)),
            ]
            clean_cord(c, "bone", bind, heel_spur, [11.5, 8.8, 5.4, 1.8], sides=6, cap_end=True)
            c.stud("glow", bind, p_heel + Vector((0.0, 2.0, -4.0)), (0.0, 0.25, -1.0), 11.0, 1.0, 6)
            # Twin smaller angled flank heel spurs.
            for hs in (-1.0, 1.0):
                ps0 = boot(pi + hs * 0.42, 72.0, 10.0)
                ps1 = ps0 + Vector((hs * 12.0, 10.0, -16.0))
                ps2 = ps0 + Vector((hs * 22.0, 22.0, -30.0))
                clean_cord(c, "bone", bind, [ps0, ps1, ps2], [7.0, 4.5, 1.5], sides=5, cap_end=True)

        return c

    return {
        "head": build_head(),
        "chest": build_chest(),
        "hands": build_hands(),
        "legs": build_legs(),
        "feet": build_feet(),
    }
