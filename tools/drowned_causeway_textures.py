#!/usr/bin/env python3
"""Generate 1024x1024 tileable PBR maps and 2048x1024 sky for The Drowned Causeway.

Run:
    python tools/drowned_causeway_textures.py

Outputs:
  assets/world/drowned_causeway/
    flagstone_{albedo,normal,orm}.png
    seawall_{albedo,normal,orm}.png
    hull_oak_{albedo,normal,orm}.png
    iron_{albedo,normal,orm}.png
    water_foam.png
  assets/world/skies/drowned_causeway.png
"""
from __future__ import annotations

import math
from pathlib import Path
import sys

import numpy as np
from PIL import Image, PngImagePlugin

TOOLS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS_DIR))
from world_textures import (  # noqa: E402
    cellular,
    dither,
    fbm,
    lerp,
    mix,
    normal_from_height,
    rgb,
    sample_field,
    smooth,
    smoothstep,
    stretch,
    to_image,
    value_hash,
)

ROOT = TOOLS_DIR.parent
OUT_TEX = ROOT / "assets/world/drowned_causeway"
OUT_SKY = ROOT / "assets/world/skies"
N = 1024
BASE_SEED = 84210


def _tile_warp(n: int, fx: int, fy: int, seed: int, strength: float):
    """Return warped periodic UV coordinates in [0, 1)."""
    wx = (fbm(n, n, fx, fy, seed, octaves=4, persistence=0.55) - 0.5) * strength
    wy = (fbm(n, n, fx, fy, seed + 313, octaves=4, persistence=0.55) - 0.5) * strength
    u = ((np.arange(n, dtype=np.float32) + 0.5) / n)[None, :] + wx
    v = ((np.arange(n, dtype=np.float32) + 0.5) / n)[:, None] + wy
    return u % 1.0, v % 1.0


def _save_pbr(stem: str, albedo: np.ndarray, height: np.ndarray,
              ao: np.ndarray, roughness: np.ndarray, metallic: np.ndarray,
              normal_strength: float, seed: int) -> None:
    norm = normal_from_height(height.astype(np.float32), normal_strength)
    orm = np.dstack([
        np.clip(ao, 0.0, 1.0),
        np.clip(roughness, 0.04, 1.0),
        np.clip(metallic, 0.0, 1.0),
    ]).astype(np.float32)
    alb_img = to_image(np.clip(dither(albedo.astype(np.float32), 0.75, seed), 0.0, 1.0), "RGB")
    nrm_img = to_image(np.clip(norm, 0.0, 1.0), "RGB")
    orm_img = to_image(np.clip(dither(orm, 0.5, seed + 17), 0.0, 1.0), "RGB")
    alb_img.save(OUT_TEX / f"{stem}_albedo.png")
    nrm_img.save(OUT_TEX / f"{stem}_normal.png")
    orm_img.save(OUT_TEX / f"{stem}_orm.png")
    print(f"  wrote {stem}_{{albedo,normal,orm}}.png ({alb_img.size[0]}x{alb_img.size[1]})")


def _running_bond_blocks(n: int, rows: int, cols: int, seed: int,
                         warp_px: float = 7.0, bevel: float = 0.085,
                         joint_w: float = 0.036, row_jitter: float = 0.22):
    """Tileable hand-dressed coursed masonry grid with warped edges & per-block IDs."""
    rng = np.random.default_rng(seed)
    wx = (fbm(n, n, 10, 10, seed + 11, octaves=4) - 0.5) * (warp_px / n)
    wy = (fbm(n, n, 10, 10, seed + 29, octaves=4) - 0.5) * (warp_px / n)
    u = (((np.arange(n, dtype=np.float32) + 0.5) / n)[None, :] + wx) % 1.0
    v = (((np.arange(n, dtype=np.float32) + 0.5) / n)[:, None] + wy) % 1.0

    # Slight organic variation in course heights (periodic sum == 1)
    row_weights = rng.uniform(1.0 - row_jitter, 1.0 + row_jitter, rows).astype(np.float32)
    row_edges = np.concatenate(([0.0], np.cumsum(row_weights) / row_weights.sum()))
    row_idx = np.clip(np.searchsorted(row_edges[1:], v, side="right"), 0, rows - 1)
    r0 = row_edges[row_idx]
    r1 = row_edges[row_idx + 1]
    lv = (v - r0) / np.maximum(r1 - r0, 1e-4)

    # Staggered running bond + per-row jittered block lengths
    row_offsets = (np.arange(rows, dtype=np.float32) * 0.5
                   + rng.uniform(-0.18, 0.18, rows).astype(np.float32)) / cols
    col_tables = []
    for r in range(rows):
        w = rng.uniform(0.72, 1.32, cols).astype(np.float32)
        edges = np.concatenate(([0.0], np.cumsum(w) / w.sum()))
        col_tables.append(edges)
    col_tables = np.stack(col_tables, axis=0)  # (rows, cols+1)

    u_shift = (u + row_offsets[row_idx]) % 1.0
    # Vectorized search per row
    col_idx = np.zeros((n, n), dtype=np.int32)
    lu = np.zeros((n, n), dtype=np.float32)
    for r in range(rows):
        mask = row_idx == r
        if not np.any(mask):
            continue
        edges = col_tables[r]
        us = u_shift[mask]
        ci = np.clip(np.searchsorted(edges[1:], us, side="right"), 0, cols - 1)
        c0 = edges[ci]
        c1 = edges[ci + 1]
        col_idx[mask] = ci
        lu[mask] = (us - c0) / np.maximum(c1 - c0, 1e-4)

    block_id = row_idx * cols + col_idx
    # Edge distance in normalised tile-space (convert to approx isotropic units)
    row_h = r1 - r0
    # Estimate column width per block
    col_w = np.zeros((n, n), dtype=np.float32)
    for r in range(rows):
        mask = row_idx == r
        if np.any(mask):
            edges = col_tables[r]
            ci = col_idx[mask]
            col_w[mask] = edges[ci + 1] - edges[ci]

    du = np.minimum(lu, 1.0 - lu) * col_w * cols
    dv = np.minimum(lv, 1.0 - lv) * row_h * rows
    # Rounded corner chamfer distance
    edge_dist = np.minimum(du, dv)
    corner_r = np.hypot(np.maximum(0.0, bevel - du), np.maximum(0.0, bevel - dv))
    chamfer = bevel - corner_r
    dist = np.minimum(edge_dist, chamfer)

    mortar = 1.0 - smoothstep(joint_w * 0.5, joint_w * 1.35, dist)
    bevel_h = smoothstep(joint_w * 0.7, joint_w + bevel, dist)
    return block_id, mortar, bevel_h, lu, lv, dist


def make_flagstone() -> None:
    """Wet dark sea-fort cobblestones: salt-crusted mortar, algae crevices, wet sheen."""
    s = BASE_SEED + 100
    block_id, mortar, bevel_h, lu, lv, dist = _running_bond_blocks(
        N, rows=9, cols=7, seed=s, warp_px=9.5, bevel=0.11, joint_w=0.044, row_jitter=0.18
    )
    b_tone = value_hash(block_id, s + 1)
    b_hue = value_hash(block_id, s + 2)
    b_tilt_u = (value_hash(block_id, s + 3) - 0.5) * 0.14
    b_tilt_v = (value_hash(block_id, s + 4) - 0.5) * 0.14
    b_height = (value_hash(block_id, s + 5) - 0.5) * 0.12

    macro = fbm(N, N, 5, 5, s + 10, octaves=5, persistence=0.55)
    grain = fbm(N, N, 24, 24, s + 11, octaves=5, persistence=0.58)
    micro = fbm(N, N, 96, 96, s + 12, octaves=3, persistence=0.52)
    # Domain-warped cellular fracture network so cracks look organic rather than geometric
    u_cr, v_cr = _tile_warp(N, 12, 12, s + 130, strength=0.022)
    pits_f1, pits_f2, _ = cellular(N, N, 20, 20, s + 13)
    cracks_raw = 1.0 - smoothstep(0.0, 2.4, pits_f2 - pits_f1)
    cracks = sample_field(cracks_raw, u_cr, v_cr, wrap_x=True, wrap_y=True)
    cracks *= smoothstep(0.58, 0.80, fbm(N, N, 8, 8, s + 14, octaves=4))

    # Height field: worn domed cobble tops, slight tilt per flag, chiseled pits, deep joints
    dome = np.sin(np.clip(lu, 0.0, 1.0) * math.pi) * np.sin(np.clip(lv, 0.0, 1.0) * math.pi)
    face_h = (
        0.58
        + b_height
        + b_tilt_u * (lu - 0.5)
        + b_tilt_v * (lv - 0.5)
        + 0.08 * dome
        + 0.14 * (grain - 0.5)
        + 0.055 * (micro - 0.5)
        - 0.16 * cracks
    )
    mortar_h = 0.16 + 0.07 * micro + 0.05 * grain
    height = lerp(mortar_h, face_h, bevel_h) * (1.0 - 0.65 * mortar) + mortar_h * (0.65 * mortar)
    height = np.clip(height, 0.0, 1.0)

    # Rich wet slate-granite palette (dark storm slate with cool navy-charcoal & muted steel variation)
    slate_dark = rgb(36, 44, 52)
    slate_mid = rgb(54, 65, 74)
    slate_warm = rgb(62, 64, 62)
    slate_light = rgb(78, 88, 96)
    stone = mix(slate_dark, slate_mid, b_tone)
    stone = mix(stone, slate_warm, b_hue * 0.42)
    stone = mix(stone, slate_light, smoothstep(0.45, 0.85, grain) * 0.36)
    stone *= (0.82 + 0.32 * macro)[..., None]
    stone *= (0.90 + 0.20 * micro)[..., None]
    # Darken fractures
    stone = mix(stone, rgb(18, 22, 26), cracks * 0.72)

    # Mortar bed: dark saturated marine silt
    mortar_col = mix(rgb(22, 27, 30), rgb(38, 44, 46), micro)
    albedo = mix(stone, mortar_col, mortar)

    # Salt-crusted rims clinging along upper mortar lip and stone bevel shoulders
    salt_noise = fbm(N, N, 18, 18, s + 20, octaves=4, persistence=0.6)
    salt_ring = smoothstep(0.025, 0.065, dist) * (1.0 - smoothstep(0.065, 0.145, dist))
    salt_mask = np.clip(salt_ring * smoothstep(0.44, 0.72, salt_noise) * 1.35, 0.0, 0.85)
    albedo = mix(albedo, rgb(138, 152, 158), salt_mask * 0.62)

    # Dark emerald-olive sea algae nestled inside damp mortar joints & low stone depressions
    algae_field = fbm(N, N, 11, 11, s + 21, octaves=5, persistence=0.58)
    algae_mask = np.clip(
        (mortar * 0.95 + (1.0 - bevel_h) * 0.55 + smoothstep(0.42, 0.25, height) * 0.35)
        * smoothstep(0.46, 0.74, algae_field),
        0.0,
        1.0,
    )
    algae_col = mix(rgb(24, 48, 34), rgb(44, 68, 42), micro)
    albedo = mix(albedo, algae_col, algae_mask * 0.78)

    # ORM: deep joint AO, glossy wet stone specular with matte salt rims
    ao = np.clip(
        (0.28 + 0.72 * bevel_h) * (1.0 - 0.58 * mortar) * (1.0 - 0.45 * cracks)
        * (0.86 + 0.14 * grain),
        0.16,
        1.0,
    )
    puddle = smoothstep(0.55, 0.78, 1.0 - macro) * bevel_h
    roughness = (
        0.34
        + 0.16 * (1.0 - b_tone)
        + 0.12 * micro
        - 0.16 * puddle
        + 0.36 * mortar
        + 0.34 * salt_mask
        - 0.14 * algae_mask
    )
    roughness = np.clip(roughness, 0.14, 0.92)
    metallic = np.clip(0.03 * smoothstep(0.75, 0.96, micro) * (1.0 - mortar), 0.0, 0.12)

    _save_pbr("flagstone", albedo, height, ao, roughness, metallic, normal_strength=13.5, seed=s)


def make_seawall() -> None:
    """Weathered ashlar coastal granite blocks, tide stains, lichen & barnacle pitting."""
    s = BASE_SEED + 200
    block_id, mortar, bevel_h, lu, lv, dist = _running_bond_blocks(
        N, rows=6, cols=4, seed=s, warp_px=6.5, bevel=0.075, joint_w=0.032, row_jitter=0.14
    )
    b_tone = value_hash(block_id, s + 1)
    b_warm = value_hash(block_id, s + 2)
    b_h = (value_hash(block_id, s + 3) - 0.5) * 0.14

    macro = fbm(N, N, 4, 4, s + 10, octaves=5, persistence=0.56)
    granite = fbm(N, N, 20, 20, s + 11, octaves=5, persistence=0.60)
    spall = fbm(N, N, 48, 48, s + 12, octaves=4, persistence=0.58)
    micro = fbm(N, N, 128, 128, s + 13, octaves=3)

    # Vertical water-streak tide staining (periodic in both X and Y, stretched vertically)
    streaks = fbm(N, N, 16, 3, s + 14, octaves=5, persistence=0.60)
    tide_band = smoothstep(0.32, 0.72, streaks * 0.7 + (1.0 - macro) * 0.3)

    # Organic clustered barnacle & calcareous tide-crust colonies near mortar joints
    u_bn, v_bn = _tile_warp(N, 18, 18, s + 150, strength=0.014)
    bf1, bf2, _ = cellular(N, N, 88, 88, s + 15)
    barnacle_raw = smoothstep(4.6, 1.3, bf1) * (0.55 + 0.45 * smoothstep(0.4, 2.2, bf2 - bf1))
    barnacle_bumps = sample_field(barnacle_raw, u_bn, v_bn, wrap_x=True, wrap_y=True)
    colony_mask = smoothstep(0.62, 0.78, fbm(N, N, 9, 9, s + 16, octaves=5, persistence=0.62))
    colony_mask *= smoothstep(0.38, 0.78, (1.0 - bevel_h) * 0.75 + tide_band * 0.55 + 0.15)
    barnacles = np.clip(barnacle_bumps * colony_mask * 1.35, 0.0, 1.0)
    # Pale calcareous salt/crust bed underlying each barnacle colony
    crust_bed = np.clip(colony_mask * smoothstep(0.35, 0.75, spall) * 0.65, 0.0, 0.65)

    # Eroded salt pitting
    pf1, _, _ = cellular(N, N, 42, 42, s + 17)
    pits = smoothstep(3.0, 0.8, pf1) * smoothstep(0.62, 0.82, spall)

    face_h = (
        0.62
        + b_h
        + 0.16 * (granite - 0.5)
        + 0.08 * (spall - 0.5)
        - 0.18 * pits
        + 0.14 * barnacles
        + 0.04 * crust_bed
    )
    mortar_h = 0.14 + 0.06 * micro
    height = np.clip(lerp(mortar_h, face_h, bevel_h) * (1.0 - 0.72 * mortar) + mortar_h * (0.72 * mortar), 0.0, 1.0)

    # Coastal ashlar granite palette
    g_dark = rgb(58, 66, 72)
    g_mid = rgb(84, 92, 96)
    g_warm = rgb(92, 84, 76)
    g_pale = rgb(116, 122, 124)
    stone = mix(g_dark, g_mid, b_tone)
    stone = mix(stone, g_warm, b_warm * 0.38)
    stone = mix(stone, g_pale, smoothstep(0.52, 0.86, granite) * 0.34)
    stone *= (0.82 + 0.34 * spall)[..., None]

    # Dark wet mineral tide streaks
    stone = mix(stone, rgb(28, 38, 43), tide_band * 0.52)

    # Coastal olive/chartreuse sea-lichen flecks
    lichen_f = fbm(N, N, 14, 14, s + 20, octaves=5, persistence=0.62)
    lichen = smoothstep(0.62, 0.78, lichen_f) * (1.0 - mortar * 0.7)
    albedo = mix(stone, rgb(74, 88, 58), lichen * 0.54)

    # Calcareous pale barnacle crusts & salty mineral deposits
    albedo = mix(albedo, rgb(134, 140, 134), crust_bed * 0.45)
    albedo = mix(albedo, rgb(156, 162, 152), barnacles * 0.62)

    # Recessed dark mortar
    mortar_col = mix(rgb(28, 32, 34), rgb(44, 48, 48), micro)
    albedo = mix(albedo, mortar_col, mortar)

    ao = np.clip(
        (0.24 + 0.76 * bevel_h) * (1.0 - 0.65 * mortar) * (1.0 - 0.35 * pits)
        * (0.88 + 0.12 * granite),
        0.15,
        1.0,
    )
    roughness = np.clip(
        0.74 + 0.14 * (spall - 0.5) - 0.28 * tide_band + 0.16 * mortar + 0.12 * barnacles,
        0.34,
        0.95,
    )
    metallic = np.zeros((N, N), dtype=np.float32)

    _save_pbr("seawall", albedo, height, ao, roughness, metallic, normal_strength=15.0, seed=s)


def make_hull_oak() -> None:
    """Waterlogged dark wrecked ship planks, iron bolt heads, split grain, sea-moss rot."""
    s = BASE_SEED + 300
    planks = 8
    u0 = ((np.arange(N, dtype=np.float32) + 0.5) / N)[None, :]
    v0 = ((np.arange(N, dtype=np.float32) + 0.5) / N)[:, None]

    # Gentle organic sag in plank seams (periodic)
    seam_wobble = (fbm(N, N, 4, 8, s + 1, octaves=3) - 0.5) * 0.012
    v_p = (v0 + seam_wobble) % 1.0
    p_idx = np.floor(v_p * planks).astype(np.int32) % planks
    lv = (v_p * planks) % 1.0

    # Staggered vertical butt joints (2 planks per horizontal repeat)
    rng = np.random.default_rng(s + 2)
    butt_off = rng.uniform(0.0, 1.0, planks).astype(np.float32)
    u_butt = (u0 + butt_off[p_idx]) % 1.0
    seg_idx = np.floor(u_butt * 2.0).astype(np.int32)
    lu = (u_butt * 2.0) % 1.0
    plank_id = p_idx * 2 + seg_idx

    h_dist = np.minimum(lv, 1.0 - lv)
    v_dist = np.minimum(lu, 1.0 - lu) * 2.0
    seam_h = 1.0 - smoothstep(0.016, 0.042, h_dist)
    seam_v = 1.0 - smoothstep(0.010, 0.028, v_dist)
    seam = np.maximum(seam_h, seam_v)
    bevel = smoothstep(0.018, 0.085, h_dist) * smoothstep(0.010, 0.055, v_dist)

    # Anisotropic longitudinal oak wood grain with cathedral-ring warp & deep weather splits
    warp = (fbm(N, N, 3, 12, s + 10, octaves=4) - 0.5) * 0.14
    uu = (u0 + value_hash(plank_id, s + 11) * 0.37) % 1.0
    vv = (v0 + warp) % 1.0
    grain_long = sample_field(fbm(N, N, 5, 48, s + 12, octaves=5, persistence=0.60), uu, vv, True, True)
    grain_fine = sample_field(fbm(N, N, 12, 110, s + 13, octaves=4, persistence=0.55), uu, vv, True, True)
    splits = smoothstep(0.56, 0.34, fbm(N, N, 4, 34, s + 14, octaves=5, ridge=True))
    splits *= smoothstep(0.42, 0.72, fbm(N, N, 6, 10, s + 15, octaves=3))

    # Iron bolt heads along 4 rib frame stations (pairs of bolts near upper/lower plank edges)
    rib_x = np.array([0.125, 0.375, 0.625, 0.875], dtype=np.float32)
    bolt_mask = np.zeros((N, N), dtype=np.float32)
    bolt_dome = np.zeros((N, N), dtype=np.float32)
    rust_streak = np.zeros((N, N), dtype=np.float32)
    for rx in rib_x:
        dx = np.abs(u0 - rx)
        dx = np.minimum(dx, 1.0 - dx)
        for py in (0.24, 0.76):
            dy_p = (lv - py) / planks
            r = np.hypot(dx, dy_p)
            rad = 0.0115
            b = smoothstep(rad * 1.15, rad * 0.72, r)
            dome = np.sqrt(np.clip(1.0 - (r / rad) ** 2, 0.0, 1.0))
            bolt_mask = np.maximum(bolt_mask, b)
            bolt_dome = np.maximum(bolt_dome, dome * b)
            # Downward vertical rust drip from bolt
            drip_dy = np.clip((lv - py) / planks, 0.0, 0.085)
            in_drip = ((lv >= py - 0.04) & (lv <= py + 0.58)).astype(np.float32)
            streak = np.exp(-(dx / 0.011) ** 2) * np.exp(-drip_dy / 0.032) * in_drip
            rust_streak = np.maximum(rust_streak, streak)

    rust_streak *= 0.6 + 0.6 * fbm(N, N, 24, 10, s + 20, octaves=3)

    # Waterlogged dark oak colors with richer salt-bleached grain & damp moss seams
    tone = value_hash(plank_id, s + 21)
    oak_dark = rgb(38, 28, 21)
    oak_mid = rgb(68, 51, 37)
    oak_salt = rgb(104, 94, 82)  # salt-bleached weathered wood fibers
    wood = mix(oak_dark, oak_mid, tone)
    wood = mix(wood, oak_salt, smoothstep(0.52, 0.84, grain_long) * 0.52)
    wood *= (0.74 + 0.42 * grain_fine)[..., None]
    wood = mix(wood, rgb(14, 10, 8), splits * 0.85)

    # Sea-moss rot creeping out of caulked seams & damp rot pockets
    rot_noise = fbm(N, N, 7, 10, s + 22, octaves=5, persistence=0.6)
    moss = np.clip((seam * 0.95 + (1.0 - bevel) * 0.65 + 0.34) * smoothstep(0.48, 0.74, rot_noise), 0.0, 1.0)
    wood = mix(wood, mix(rgb(26, 54, 32), rgb(48, 74, 38), grain_fine), moss * 0.80)

    # Rust stain streaks around bolts
    wood = mix(wood, rgb(84, 42, 22), np.clip(rust_streak * 0.75, 0.0, 0.75))

    # Tarred caulking seams
    albedo = mix(wood, rgb(15, 13, 12), seam * 0.92)

    # Corroded forged iron bolt heads
    bolt_col = mix(rgb(44, 38, 36), rgb(96, 52, 30), smoothstep(0.35, 0.78, grain_fine))
    albedo = mix(albedo, bolt_col, bolt_mask)

    height = (
        0.54
        + 0.08 * (tone - 0.5)
        + 0.14 * (grain_long - 0.5)
        + 0.07 * (grain_fine - 0.5)
        - 0.22 * splits
    ) * bevel * (1.0 - 0.80 * seam) + 0.10 * seam
    height = np.clip(height + 0.26 * bolt_dome, 0.0, 1.0)

    ao = np.clip(
        (0.22 + 0.78 * bevel) * (1.0 - 0.72 * seam) * (1.0 - 0.52 * splits)
        * (1.0 - 0.28 * smoothstep(0.01, 0.03, bolt_mask) * (1.0 - bolt_dome)),
        0.14,
        1.0,
    )
    roughness = np.clip(
        0.58 + 0.16 * (1.0 - grain_long) + 0.22 * splits - 0.22 * moss
        + 0.24 * np.clip(rust_streak, 0.0, 1.0) - 0.18 * bolt_mask,
        0.26,
        0.94,
    )
    metallic = np.clip(bolt_mask * 0.78, 0.0, 0.85)

    _save_pbr("hull_oak", albedo, height, ao, roughness, metallic, normal_strength=13.0, seed=s)


def make_iron() -> None:
    """Rusted cast iron with verdigris bronze streaks for chains, rings, cages & portcullis."""
    s = BASE_SEED + 400
    # Subtle forged metal grain & cast pitting (no polka-dot spots!)
    hammer = fbm(N, N, 14, 14, s + 1, octaves=4, persistence=0.52)
    macro = fbm(N, N, 5, 5, s + 2, octaves=5, persistence=0.58)
    pit_noise = fbm(N, N, 26, 26, s + 3, octaves=5, persistence=0.62)
    micro = fbm(N, N, 110, 110, s + 4, octaves=3)
    scratch = fbm(N, N, 48, 8, s + 5, octaves=4, persistence=0.55)

    # Riveted forged band seams (2 horizontal bands per tile)
    v0 = ((np.arange(N, dtype=np.float32) + 0.5) / N)[:, None]
    u0 = ((np.arange(N, dtype=np.float32) + 0.5) / N)[None, :]
    band_dist = np.minimum(np.abs(v0 - 0.25), np.abs(v0 - 0.75))
    band_ridge = 1.0 - smoothstep(0.025, 0.042, band_dist)
    band_seam = smoothstep(0.032, 0.044, band_dist) * (1.0 - smoothstep(0.044, 0.056, band_dist))

    rivet = np.zeros((N, N), dtype=np.float32)
    for ry in (0.25, 0.75):
        dy = np.abs(v0 - ry)
        for i in range(8):
            rx = (i + 0.5) / 8.0
            dx = np.abs(u0 - rx)
            dx = np.minimum(dx, 1.0 - dx)
            r = np.hypot(dx, dy)
            rivet = np.maximum(rivet, np.sqrt(np.clip(1.0 - (r / 0.015) ** 2, 0.0, 1.0)))

    # Marine rust blooms & vertical verdigris bronze patina streaks
    rust_field = fbm(N, N, 8, 8, s + 10, octaves=5, persistence=0.62) * 0.62 + pit_noise * 0.38
    rust_mask = smoothstep(0.47, 0.68, rust_field + 0.16 * band_seam)
    verd_streaks = fbm(N, N, 12, 3, s + 11, octaves=5, persistence=0.62)
    verd_mask = smoothstep(0.57, 0.75, verd_streaks * 0.72 + (1.0 - macro) * 0.28 + 0.12 * band_ridge)
    verd_mask *= (1.0 - rust_mask * 0.45)

    # Dark hammered cast-iron base with subtle metallic sheen & brushed streaks
    iron_dark = rgb(36, 42, 48)
    iron_bright = rgb(72, 80, 88)
    base = mix(iron_dark, iron_bright, smoothstep(0.28, 0.78, hammer * 0.45 + macro * 0.35 + scratch * 0.20))
    base *= (0.88 + 0.24 * micro)[..., None]

    # Deep flaky marine rust (burnt umber -> rich iron oxide)
    rust_col = mix(rgb(68, 32, 18), rgb(124, 54, 24), smoothstep(0.35, 0.80, pit_noise))
    albedo = mix(base, rust_col, rust_mask * 0.84)

    # Verdigris bronze patina streaks
    verd_col = mix(rgb(38, 96, 86), rgb(82, 146, 132), smoothstep(0.4, 0.85, micro))
    albedo = mix(albedo, verd_col, verd_mask * 0.76)

    # Rubbed metallic highlights on rivet domes & raised band edges
    albedo = mix(albedo, rgb(98, 106, 114), smoothstep(0.52, 0.95, rivet) * 0.52)

    height = np.clip(
        0.52
        + 0.06 * (hammer - 0.5)
        + 0.04 * (scratch - 0.5)
        + 0.11 * band_ridge
        - 0.10 * band_seam
        + 0.24 * rivet
        - 0.14 * rust_mask * (1.0 - pit_noise)
        + 0.06 * (micro - 0.5),
        0.0,
        1.0,
    )
    ao = np.clip(
        (0.86 + 0.14 * hammer) * (1.0 - 0.45 * band_seam) * (1.0 - 0.25 * rust_mask * (1.0 - pit_noise)),
        0.24,
        1.0,
    )
    oxide = np.clip(np.maximum(rust_mask * 0.9, verd_mask * 0.85), 0.0, 1.0)
    roughness = np.clip(
        0.32 + 0.10 * micro + 0.52 * oxide - 0.12 * smoothstep(0.5, 0.9, rivet),
        0.22,
        0.95,
    )
    metallic = np.clip(0.90 * (1.0 - oxide * 0.88), 0.06, 0.94)

    _save_pbr("iron", albedo, height, ao, roughness, metallic, normal_strength=11.0, seed=s)


def make_water_foam() -> None:
    """1024x1024 tileable lacy sea-foam & swirling caustic mask (RGB)."""
    s = BASE_SEED + 500
    # Domain-warped periodic cellular web for delicate lacy sea-foam tendrils
    u_w, v_w = _tile_warp(N, 6, 6, s + 1, strength=0.065)

    f1_a, f2_a, _ = cellular(N, N, 14, 14, s + 2)
    f1_b, f2_b, _ = cellular(N, N, 30, 30, s + 3)
    web_a = np.exp(-0.22 * (f2_a - f1_a))
    web_b = np.exp(-0.34 * (f2_b - f1_b))
    lace_raw = np.clip(web_a * 0.72 + web_b * 0.52, 0.0, 1.0)
    lace = sample_field(lace_raw, u_w, v_w, wrap_x=True, wrap_y=True)
    # Break uniform lattice into organic tattered sea-foam islands
    clump = fbm(N, N, 6, 6, s + 4, octaves=5, persistence=0.58)
    lace = np.clip(smoothstep(0.28, 0.76, lace * (0.55 + 0.85 * clump)), 0.0, 1.0)

    # Channel G: swirling caustic & turbulent surge-curl ribbons
    u_c, v_c = _tile_warp(N, 5, 5, s + 10, strength=0.095)
    caustic_a = fbm(N, N, 9, 9, s + 11, octaves=5, persistence=0.55, ridge=True)
    caustic_b = fbm(N, N, 18, 18, s + 12, octaves=4, persistence=0.55, ridge=True)
    caustic = sample_field(stretch(caustic_a * 0.65 + caustic_b * 0.35, 6, 98), u_c, v_c, True, True)
    caustic = np.power(np.clip(caustic, 0.0, 1.0), 1.45)

    # Channel B: fine bubble spray & soft breakup field
    fine_f1, _, _ = cellular(N, N, 64, 64, s + 20)
    bubbles = smoothstep(5.5, 1.2, fine_f1)
    spray = np.clip(0.55 * stretch(clump, 5, 95) + 0.45 * bubbles * (0.35 + 0.65 * lace), 0.0, 1.0)

    img = to_image(np.dstack([lace, caustic, spray]), "RGB")
    img.save(OUT_TEX / "water_foam.png")
    print(f"  wrote water_foam.png ({img.size[0]}x{img.size[1]})")


def make_sky() -> None:
    """2048x1024 painterly dark stormy maritime twilight equirectangular sky."""
    W, H = 2048, 1024
    az_grid = ((np.arange(W, dtype=np.float32) + 0.5) * 360.0 / W)[None, :]
    el_grid = (90.0 - (np.arange(H, dtype=np.float32) + 0.5) * 180.0 / H)[:, None]

    # Moon breaking through a dramatic storm cloud rift in the NNW (-28 deg az, 24 deg el)
    seed = 77431
    moon_az = -28.0
    moon_alt = 24.0
    moon_r = 2.65

    def sat(x):
        return np.clip(x, 0.0, 1.0)

    def sm(x):
        x = sat(x)
        return x * x * (3.0 - 2.0 * x)

    def cmix(a, b, t):
        return a + (b - a) * np.asarray(t, dtype=np.float32)[..., None]

    def delta(x):
        return (x + 180.0) % 360.0 - 180.0

    def grain(gseed, cells, height, x=az_grid, y=el_grid):
        rng = np.random.Generator(np.random.PCG64(gseed))
        tile = rng.uniform(-1.0, 1.0, (97, cells)).astype(np.float32)
        u, v = x * (cells / 360.0), y / height
        i, j = np.floor(u).astype(np.int32), np.floor(v).astype(np.int32)
        s_, t_ = sm(u - i), sm(v - j)
        i, j = i % cells, j % 97
        k, m = (i + 1) % cells, (j + 1) % 97
        return ((1.0 - t_) * ((1.0 - s_) * tile[j, i] + s_ * tile[j, k])
                + t_ * ((1.0 - s_) * tile[m, i] + s_ * tile[m, k])).astype(np.float32)

    # Display-space painterly palette (0..255 float)
    c_zenith = np.array([10, 19, 28], dtype=np.float32)        # #0a131c deep storm zenith
    c_vault = np.array([20, 33, 44], dtype=np.float32)         # #14212c brooding slate-navy
    c_horizon = np.array([58, 82, 98], dtype=np.float32)       # #3a5262 misty storm horizon
    c_aureole = np.array([109, 141, 161], dtype=np.float32)    # #6d8da1 silver-moonlight rift
    c_moon = np.array([224, 240, 248], dtype=np.float32)       # #e0f0f8 silver moon core
    c_cloud_sh = np.array([16, 27, 38], dtype=np.float32)      # #101b26 dark storm cloud belly
    c_cloud_lt = np.array([56, 80, 96], dtype=np.float32)      # #385060 cold slate cloud flank
    c_cloud_rim = np.array([154, 186, 204], dtype=np.float32)  # #9abacc crisp silver lining
    c_land_far = np.array([36, 54, 66], dtype=np.float32)      # #243642 distant misty headland
    c_land_mid = np.array([24, 38, 47], dtype=np.float32)      # #18262f sea-stack silhouette
    c_land_near = np.array([15, 25, 32], dtype=np.float32)     # #0f1920 near rocky promontory
    c_nadir = np.array([8, 16, 23], dtype=np.float32)          # #081017 dark storm sea nadir

    lat = np.radians(el_grid)
    lon = np.radians(az_grid - moon_az)
    h_rad = np.radians(moon_alt)
    ang_dist = np.degrees(np.arccos(np.clip(
        np.sin(lat) * np.sin(h_rad) + np.cos(lat) * np.cos(h_rad) * np.cos(lon), -1.0, 1.0
    )))

    # Base twilight storm dome + broken silver-moonlight rift
    sky = cmix(c_horizon, c_vault, 1.0 - np.exp(-np.maximum(el_grid, 0.0) / 14.0))
    sky = cmix(sky, c_zenith, sm((el_grid - 10.0) / 68.0))

    # Dramatic rift glow fanning diagonally through the storm deck near the moon
    rift_noise = grain(seed + 1, 12, 10) + 0.45 * grain(seed + 2, 29, 4.5)
    rift = np.exp(-((ang_dist + 8.0 * rift_noise) / 36.0) ** 2)
    sky = cmix(sky, c_aureole, 0.72 * rift + 0.34 * np.exp(-(ang_dist / 12.0) ** 2))

    # Subtle distant lightning-sheet glow deep in the eastern storm bank
    e_dist = np.hypot(delta(az_grid - 104.0) * 0.75, (el_grid - 14.0) * 1.4)
    sky = cmix(sky, np.array([84, 118, 138], dtype=np.float32), 0.28 * np.exp(-(e_dist / 18.0) ** 2))

    # Crisp moon disc peeking through wisps
    disc = sm((moon_r - ang_dist) * W / 360.0 + 0.5)
    sky = cmix(sky, c_moon, disc * 0.92)

    # Painterly heavy storm cloud deck (leaving a dramatic torn rift open around the moon!)
    knots = [
        # Heavy cloud bank flanking left & above the moon rift
        (-68, 22, 34, 10, -0.18), (-56, 36, 26, 12, -0.22), (-12, 42, 30, 10, 0.14),
        # Thick brooding storm wall sweeping East & South
        (14, 18, 28, 9, 0.18), (38, 28, 32, 12, 0.22), (72, 20, 36, 10, -0.12),
        (106, 31, 34, 13, 0.16), (144, 19, 32, 9, -0.20), (176, 30, 38, 13, 0.10),
        (214, 21, 34, 10, -0.15), (248, 34, 30, 12, 0.20), (274, 18, 28, 9, -0.18),
        # High dark anvil overhang overhead
        (-95, 52, 48, 11, -0.10), (45, 56, 52, 12, 0.12), (185, 54, 56, 13, -0.08),
    ]
    wind = grain(seed + 10, 14, 11)
    cx = az_grid + 4.5 * wind + 1.8 * grain(seed + 11, 31, 5)
    cy = el_grid + 2.2 * grain(seed + 12, 19, 6.5) + 0.9 * grain(seed + 13, 53, 3.2)
    rolls = grain(seed + 14, 37, 5, cx, cy)
    chips = grain(seed + 15, 108, 2.0, cx, cy)
    bristle = grain(seed + 16, 221, 0.85, cx, cy)

    # High wind-sheared storm mare's tails streaming across the rift
    veil = grain(seed + 17, 9, 4.5, cx, cy + 7.0 * wind + 0.6 * rolls)
    threads = grain(seed + 18, 16, 1.1, cx, cy + 7.0 * wind + 0.7 * rolls)
    sky = cmix(
        sky, c_cloud_rim,
        0.24 * sm((veil + 0.08) * 1.5) * (0.65 + 0.35 * threads)
        * sm((el_grid - 6.0) / 16.0) * sm((80.0 - el_grid) / 24.0)
    )

    mass = np.full((H, W), -2.0, dtype=np.float32)
    for bearing, level, w, h, tilt in knots:
        dx = delta(cx - bearing)
        dy = (cy - level - tilt * dx) / h
        d = 1.0 - (dx / w) ** 2 - (dy * np.where(dy < 0, 1.38, 0.92)) ** 2
        overlap = sat(1.0 - np.abs(mass - d) / 0.62)
        mass = np.maximum(mass, d) + 0.16 * overlap ** 2

    # Carve a subtle moonlit rift window so the moon shines cleanly between storm banks
    rift_carve = 0.75 * np.exp(-((ang_dist + 3.0 * rolls) / 14.0) ** 2)
    body = mass - rift_carve + 0.44 * rolls + 0.22 * chips + 0.08 * bristle
    alpha = sm((body + 0.12) / 0.25)

    dx = np.roll(body, -5, axis=1) - np.roll(body, 5, axis=1)
    dy = np.roll(body, 3, axis=0) - np.roll(body, -3, axis=0)
    direction = np.sin(np.radians(moon_az - az_grid))
    relief = -direction * dx - 0.85 * dy * np.tanh((moon_alt - el_grid) / 8.0)
    pool = sat(0.38 + 0.65 * relief + 0.28 * rolls + 0.14 * chips + 0.14 * wind)
    paint = cmix(c_cloud_sh, c_cloud_lt, sm(pool))
    # Bright silver moonlight lining on cloud edges facing the moon rift
    moon_prox = np.exp(-(ang_dist / 52.0) ** 2)
    lip = np.exp(-3.4 * np.maximum(body, 0.0)) * sat(0.28 + 1.65 * relief + 0.25 * chips) * (0.45 + 0.85 * moon_prox)
    paint = cmix(paint, c_cloud_rim, sat(lip))
    sky = cmix(sky, paint, alpha * (0.92 + 0.08 * sm(body)))

    # Horizon silhouette: jagged coastal headlands & towering sea-stack spires in 3 receding misty bands
    # Keep a dramatic open ocean sea-channel directly beneath the moon (-45..-10 deg)!
    bearings = [-180, -155, -132, -108, -88, -68, -50, -38, -28, -14, 4, 24, 46, 68, 92, 118, 142, 165]
    heights_far = [6.5, 4.0, 7.8, 5.2, 8.6, 4.5, 2.2, 0.4, 0.1, 0.5, 3.8, 7.2, 5.0, 9.2, 6.0, 3.5, 7.5, 5.4]
    heights_mid = [3.4, 6.2, 2.2, 7.4, 3.8, 5.8, 1.2, 0.1, 0.1, 2.4, 5.6, 2.8, 6.4, 3.0, 7.8, 4.2, 2.0, 5.2]
    for i, pigment in enumerate((c_land_far, c_land_mid, c_land_near)):
        key = seed + 200 + 17 * i
        rough = grain(key, 56 + i * 24, 1.0, az_grid, 0.0) + 0.48 * grain(key + 1, 148 + i * 32, 1.0, az_grid, 0.0)
        if i == 0:
            top = np.interp(az_grid + 1.4 * grain(key + 2, 28, 1.0, az_grid, 0.0),
                            bearings, heights_far, period=360.0).astype(np.float32) + rough * 0.85
        elif i == 1:
            top = np.interp(az_grid + 1.1 * grain(key + 2, 34, 1.0, az_grid, 0.0),
                            bearings, heights_mid, period=360.0).astype(np.float32) + rough * 0.72
            # Add sharp basalt sea-stack needles rising from the mist
            for stack_az, stack_h, stack_w in [(-118, 8.5, 2.2), (-62, 7.6, 1.9), (16, 8.2, 2.1),
                                               (78, 9.4, 2.6), (134, 7.0, 1.8), (-166, 6.8, 2.0)]:
                sd = delta(az_grid - stack_az)
                needle = stack_h * np.exp(-((sd / stack_w) ** 2)) * (0.85 + 0.15 * rough)
                top = np.maximum(top, needle)
        else:
            # Low rugged rocky outer reef band
            reef = 1.6 + 1.5 * grain(key + 2, 22, 1.0, az_grid, 0.0) + 0.65 * rough
            # Open channel under moon
            channel = np.exp(-(delta(az_grid - moon_az) / 22.0) ** 2)
            top = reef * (1.0 - 0.85 * channel)

        depth = np.maximum(top - el_grid, 0.0)
        flank = az_grid + depth * (0.52 + 0.35 * rough)
        fold = grain(key + 4, 52, 11.0, flank, el_grid) + 0.42 * grain(key + 5, 134, 3.8, flank, el_grid)
        faces = sm((fold + 0.10) * 1.7) * np.exp(-depth / (3.8 + i))
        rim_lit = np.exp(-(delta(az_grid - moon_az) / 48.0) ** 2) * np.exp(-depth / 3.5)
        land_col = (
            pigment
            + faces[..., None] * np.array([12, 18, 22], dtype=np.float32)
            + rim_lit[..., None] * np.array([26, 36, 44], dtype=np.float32)
        )
        # Misty coastal sea-spray fading near base
        mist = np.exp(-np.maximum(el_grid, 0.0) / 2.6) * (0.48 - 0.12 * i)
        land_col = cmix(land_col, c_horizon * 0.85, mist)
        sky = cmix(sky, land_col, sm((top - el_grid) * W / 360.0 + 0.5))

    # Below horizon: dark storm sea nadir with subtle broken silver moonlight glitter trail
    below = sm(-el_grid * W / 360.0 + 0.5)
    sea_wave = grain(seed + 400, 96, 1.2, az_grid, el_grid) + 0.5 * grain(seed + 401, 240, 0.45, az_grid, el_grid)
    sea_grad = cmix(np.array([24, 38, 48], dtype=np.float32), c_nadir, sm((-el_grid) / 24.0))
    # Broken moonlight reflection path stretching down the dark sea beneath the moon
    glitter_az = np.exp(-(delta(az_grid - moon_az) / (7.5 + (-np.minimum(el_grid, 0.0)) * 0.45)) ** 2)
    glitter = glitter_az * sm((sea_wave + 0.12) * 1.6) * np.exp(np.minimum(el_grid, 0.0) / 22.0)
    sea_col = cmix(sea_grad, c_aureole * 1.15, sat(glitter * 0.65))
    sky = cmix(sky, sea_col, below)

    # Sub-LSB stochastic dither to eliminate 8-bit banding
    rng = np.random.Generator(np.random.PCG64(seed + 999))
    rgb_u8 = np.clip(sky + rng.random((H, W, 1), dtype=np.float32), 0.0, 255.0).astype(np.uint8)

    a_rad = math.radians(moon_az)
    vec = (math.sin(a_rad) * math.cos(h_rad), math.sin(h_rad), -math.cos(a_rad) * math.cos(h_rad))
    direction = ", ".join(f"{n:.6f}" for n in vec)
    meta = PngImagePlugin.PngInfo()
    meta.add_text("sun_direction", direction)
    meta.add_text("Godot world direction toward luminary", direction)
    OUT_SKY.mkdir(parents=True, exist_ok=True)
    sky_path = OUT_SKY / "drowned_causeway.png"
    Image.fromarray(rgb_u8).save(sky_path, pnginfo=meta)
    print(f"  wrote {sky_path.relative_to(ROOT)} ({W}x{H}) sun_direction=Vector3({direction})")


def main() -> None:
    OUT_TEX.mkdir(parents=True, exist_ok=True)
    OUT_SKY.mkdir(parents=True, exist_ok=True)
    print("Generating Drowned Causeway PBR textures & painted sky...")
    make_flagstone()
    make_seawall()
    make_hull_oak()
    make_iron()
    make_water_foam()
    make_sky()
    print("Done.")


if __name__ == "__main__":
    main()
