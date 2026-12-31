"""The Pale Gorge biome endgame armor set: Glacier Valkyrie Aegis (`gorge`).

Standalone procedural texture & armor-cut module for Blood Champions.
Pure Python at module import (NumPy / Pillow / SciPy only — zero `bpy` import).

Exports:
    SET_ID         -> "gorge"
    SET_META       -> armor set metadata, material role table, and 5 unique pieces
    paint_textures -> generates 1024x1024 seamless PBR maps for crystal/steel/fur/trim
    build_pieces   -> sculpts head, chest, hands, legs, feet via Cut & helpers
"""
from __future__ import annotations

import math
from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import numpy as np

SET_ID = "gorge"

SET_META = {
    "id": SET_ID,
    "name": "Glacier Valkyrie",
    "biome": "pale_gorge",
    "abbrev": "GOR",
    "head_dr": 0.52,
    "body_dr": 0.35,
    "min_level": 28,
    "materials": [
        {"key": "crystal", "name": "M_Gorge_Crystal", "role": "ROLE_STEEL"},
        {"key": "steel", "name": "M_Gorge_Steel", "role": "ROLE_PLATE"},
        {"key": "fur", "name": "M_Gorge_Fur", "role": "ROLE_CLOTH"},
        {"key": "trim", "name": "M_Gorge_Trim", "role": "ROLE_FITTINGS"},
    ],
    "uniques": [
        {
            "id": "gorge_valkyrie_diadem",
            "name": "Glacier Valkyrie Diadem",
            "item_id": "armor_gorge_head",
            "slot": "head",
            "min_level": 36,
            "flavor": "Winged in living sapphire; the summit gale whispers every flaw in the foe's guard.",
            "stats": {
                "max_hp_flat": 105.0,
                "crit_chance": 0.12,
                "crit_mult_flat": 0.42,
                "skill_cd_mult": -0.14,
                "dodge_chance": 0.08,
                "all_skills": 1.0,
            },
            "skill_bonus": {"spectral_orbit": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "gorge_sovereign_aegis",
            "name": "Glacier Sovereign Aegis",
            "item_id": "armor_gorge_chest",
            "slot": "chest",
            "min_level": 44,
            "flavor": "Clad in alpine wolf-pelt and prism-core crystal; blows shatter against it like hail off a cliff face.",
            "stats": {
                "max_hp_flat": 155.0,
                "max_hp_mult": 0.14,
                "damage_taken_flat": -10.0,
                "damage_taken_mult": -0.12,
                "stamina_regen": 0.22,
                "trigger_arrow_rain_on_hit": 0.14,
            },
            "grants": {"spectral_orbit": 2},
            "skill_bonus": {"arrow_rain": 2},
            "random_skill_slots": 1,
        },
        {
            "id": "gorge_rimeblade_gauntlets",
            "name": "Rimeblade Vambraces",
            "item_id": "armor_gorge_hands",
            "slot": "hands",
            "min_level": 28,
            "flavor": "Razor-edged frost crystal fins cleave the wind with every draw and swing.",
            "stats": {
                "power": 10.0,
                "attack_mult": 0.18,
                "crit_chance": 0.10,
                "crit_mult_flat": 0.34,
                "extra_attack_chance": 0.12,
                "trigger_whirling_axe_on_hit": 0.16,
            },
            "grants": {"whirling_axe": 1},
            "skill_bonus": {"whirling_axe": 2},
        },
        {
            "id": "gorge_driftstrider_greaves",
            "name": "Driftstrider Greaves",
            "item_id": "armor_gorge_legs",
            "slot": "legs",
            "min_level": 32,
            "flavor": "Crystalline knee-shards shear snowdrifts apart; the faster you glide, the deadlier the strike.",
            "stats": {
                "stamina": 240.0,
                "stamina_regen": 0.20,
                "move_mult": 0.16,
                "dodge_chance": 0.11,
                "damage_moving": 0.30,
                "skill_cd_mult": -0.09,
            },
            "skill_bonus": {"temporal_afterimage": 2},
        },
        {
            "id": "gorge_skyshard_sabatons",
            "name": "Skyshard Valkyrie Sabatons",
            "item_id": "armor_gorge_feet",
            "slot": "feet",
            "min_level": 52,
            "flavor": "Cramponed in mirror-silver and feather-light glacial glass; one bound carries you above the gorge.",
            "stats": {
                "move_mult": 0.22,
                "air_jumps": 2.0,
                "dodge_chance": 0.13,
                "stamina_regen": 0.26,
                "damage_moving": 0.22,
                "trigger_fly_on_jump": 0.16,
            },
            "grants": {"fly": 2},
            "skill_bonus": {"fly": 2, "impale": 2},
        },
    ],
}

# =============================================================================
# Seamless 1024x1024 Procedural PBR Texture Synthesis
# =============================================================================

_TEX_SIZE = 1024
_SEED_BASE = 0x60A6E000


def _sat(x):
    return np.clip(x, 0.0, 1.0)


def _smooth(a: float, b: float, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _mix(a, b, t):
    t = np.asarray(t, dtype=np.float32)
    a_arr = np.asarray(a, dtype=np.float32)
    b_arr = np.asarray(b, dtype=np.float32)
    if t.ndim == 2 and (a_arr.ndim == 1 or a_arr.ndim == 3 or b_arr.ndim == 1 or b_arr.ndim == 3):
        t = t[..., None]
    return a_arr + (b_arr - a_arr) * t


def _hex_rgb(code: str) -> np.ndarray:
    h = code.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255.0


def _value_noise(n: int, fx: int, fy: int, rng: np.random.Generator) -> np.ndarray:
    """Strictly periodic 2D tileable value noise in [0, 1]."""
    fx = max(1, int(fx))
    fy = max(1, int(fy))
    lat = rng.random((fy, fx), dtype=np.float32)
    ox = float(rng.random())
    oy = float(rng.random())
    xs = ((np.arange(n, dtype=np.float32) + 0.5) / n + ox) * fx
    ys = ((np.arange(n, dtype=np.float32) + 0.5) / n + oy) * fy
    x0 = np.floor(xs).astype(np.int32)
    y0 = np.floor(ys).astype(np.int32)
    tx = xs - x0
    tx = tx * tx * (3.0 - 2.0 * tx)
    ty = (ys - y0)[:, None]
    ty = ty * ty * (3.0 - 2.0 * ty)
    ix0, ix1 = x0 % fx, (x0 + 1) % fx
    iy0, iy1 = y0 % fy, (y0 + 1) % fy
    r0, r1 = lat[iy0], lat[iy1]
    top = r0[:, ix0] + (r0[:, ix1] - r0[:, ix0]) * tx
    bot = r1[:, ix0] + (r1[:, ix1] - r1[:, ix0]) * tx
    return (top + (bot - top) * ty).astype(np.float32)


def _fbm(
    n: int,
    fx: int,
    fy: int,
    rng: np.random.Generator,
    octaves: int = 5,
    persistence: float = 0.52,
    ridge: bool = False,
) -> np.ndarray:
    out = np.zeros((n, n), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        v = _value_noise(n, fx << o, fy << o, rng)
        if ridge:
            v = 1.0 - np.abs(v * 2.0 - 1.0)
            v = v * v
        out += amp * v
        norm += amp
        amp *= persistence
    return out / norm


def _sample_periodic(field: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Periodic bilinear sample of a 2D array at normalized [0, 1) coordinates."""
    from scipy.ndimage import map_coordinates

    h, w = field.shape
    coords = np.stack(((v % 1.0) * h - 0.5, (u % 1.0) * w - 0.5))
    return map_coordinates(field, coords, order=1, mode="grid-wrap").astype(np.float32)


def _voronoi_periodic(
    n: int,
    cells_x: int,
    cells_y: int,
    rng: np.random.Generator,
    warp_x: np.ndarray | None = None,
    warp_y: np.ndarray | None = None,
    jitter: float = 0.84,
):
    """Periodic Voronoi returning (f1, edge=f2-f1, cell_hash, cell_dx, cell_dy, cell_ang)."""
    margin = (1.0 - jitter) * 0.5
    pts = rng.uniform(margin, 1.0 - margin, (cells_y, cells_x, 2)).astype(np.float32)
    hashes = rng.random((cells_y, cells_x), dtype=np.float32)
    angles = rng.uniform(0.0, tau, (cells_y, cells_x)).astype(np.float32)

    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    gx = (xs + 0.5) * (cells_x / n)
    gy = (ys + 0.5) * (cells_y / n)
    if warp_x is not None:
        gx = gx + warp_x * cells_x
    if warp_y is not None:
        gy = gy + warp_y * cells_y

    ix = np.floor(gx).astype(np.int32)
    iy = np.floor(gy).astype(np.int32)

    d1 = np.full((n, n), 1e9, dtype=np.float32)
    d2 = np.full((n, n), 1e9, dtype=np.float32)
    best_h = np.zeros((n, n), dtype=np.float32)
    best_dx = np.zeros((n, n), dtype=np.float32)
    best_dy = np.zeros((n, n), dtype=np.float32)
    best_ang = np.zeros((n, n), dtype=np.float32)

    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx = ix + dx
            cy = iy + dy
            mx = cx % cells_x
            my = cy % cells_y
            vx = (cx + pts[my, mx, 0]) - gx
            vy = (cy + pts[my, mx, 1]) - gy
            d = np.hypot(vx, vy)
            closer = d < d1
            second = (~closer) & (d < d2)
            d2 = np.where(closer, d1, np.where(second, d, d2))
            d1 = np.where(closer, d, d1)
            best_h = np.where(closer, hashes[my, mx], best_h)
            best_dx = np.where(closer, vx, best_dx)
            best_dy = np.where(closer, vy, best_dy)
            best_ang = np.where(closer, angles[my, mx], best_ang)

    return d1, (d2 - d1), best_h, best_dx, best_dy, best_ang


def _normal_from_height(height: np.ndarray, strength: float = 8.0) -> np.ndarray:
    """OpenGL tangent-space normal map (+X right, +Y image-up, periodic wrap)."""
    dx1 = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy1 = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    dx2 = (np.roll(height, -2, axis=1) - np.roll(height, 2, axis=1)) * 0.25
    dy2 = (np.roll(height, -2, axis=0) - np.roll(height, 2, axis=0)) * 0.25
    gx = (dx1 * 0.72 + dx2 * 0.28) * strength
    gy = (dy1 * 0.72 + dy2 * 0.28) * strength
    nx = -gx
    ny = gy
    nz = np.ones_like(height, dtype=np.float32)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    out = np.empty(height.shape + (3,), dtype=np.float32)
    out[..., 0] = nx * inv * 0.5 + 0.5
    out[..., 1] = ny * inv * 0.5 + 0.5
    out[..., 2] = nz * inv * 0.5 + 0.5
    return out


def _periodic_scuffs(n: int, rng: np.random.Generator, count: int) -> np.ndarray:
    """Crisp periodic micro-scratches wrapped across tile boundaries."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter

    pad = 96
    img = Image.new("L", (n + 2 * pad, n + 2 * pad), 0)
    draw = ImageDraw.Draw(img)
    for _ in range(count):
        ang = float(rng.uniform(0.0, pi))
        dx, dy = cos(ang), sin(ang)
        x = float(rng.uniform(0.0, n)) + pad
        y = float(rng.uniform(0.0, n)) + pad
        for _ in range(int(rng.integers(1, 4))):
            length = float(rng.uniform(10.0, 68.0))
            off = float(rng.normal(0.0, 2.6))
            ux, uy = x + dy * off, y - dx * off
            ink = int(rng.uniform(75, 225))
            steps = max(4, int(length * 0.5))
            for k in range(-steps, steps):
                if rng.random() < 0.14:
                    continue
                t0 = (k / steps) * length
                t1 = ((k + 1) / steps) * length
                fade = max(0.0, 1.0 - (t0 / length) ** 2)
                draw.line(
                    (ux + t0 * dx, uy + t0 * dy, ux + t1 * dx, uy + t1 * dy),
                    fill=int(ink * fade),
                    width=1,
                )
    pix = np.asarray(img, dtype=np.uint8).copy()
    for view in (pix, pix.T):
        for src, dst in ((0, n), (n + pad, pad)):
            np.maximum(view[dst:dst + pad], view[src:src + pad], out=view[dst:dst + pad])
    crop = pix[pad:-pad, pad:-pad].astype(np.float32) / 255.0
    return gaussian_filter(crop, 0.5, mode="wrap").astype(np.float32)


def _nordic_rune_sdf(n: int, repeat: int = 2) -> np.ndarray:
    """Signed distance field (in output texels) of Nordic/glacial geometric rune knotwork."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import distance_transform_edt, map_coordinates

    tile_sz = 512
    tile = Image.new("1", (tile_sz, tile_sz), 0)
    draw = ImageDraw.Draw(tile)

    def draw_wrapped_poly(pts, width: int):
        for ox in (-tile_sz, 0, tile_sz):
            for oy in (-tile_sz, 0, tile_sz):
                shifted = [(round(px + ox), round(py + oy)) for px, py in pts]
                if any(-32 <= px <= tile_sz + 32 and -32 <= py <= tile_sz + 32 for px, py in shifted):
                    draw.line(shifted, fill=1, width=width, joint="curve")

    # Continuous interlocking Valkyrie frost-diamond lattice & 8-pointed glacial stars
    centers = [(0, 0), (512, 0), (0, 512), (512, 512), (256, 256)]
    for cx, cy in centers:
        # Outer faceted diamond frame
        outer = [(cx, cy - 208), (cx + 168, cy), (cx, cy + 208), (cx - 168, cy), (cx, cy - 208)]
        draw_wrapped_poly(outer, 6)
        # Inner nested frost-diamond
        inner = [(cx, cy - 134), (cx + 106, cy), (cx, cy + 134), (cx - 106, cy), (cx, cy - 134)]
        draw_wrapped_poly(inner, 4)
        # Core glacial compass star (8-point frost rune with feathered spear tips)
        draw_wrapped_poly([(cx, cy - 106), (cx, cy + 106)], 5)
        draw_wrapped_poly([(cx - 78, cy), (cx + 78, cy)], 5)
        draw_wrapped_poly([(cx - 46, cy - 58), (cx + 46, cy + 58)], 4)
        draw_wrapped_poly([(cx - 46, cy + 58), (cx + 46, cy - 58)], 4)
        for sy in (-1, 1):
            draw_wrapped_poly([(cx - 26, cy + sy * 62), (cx, cy + sy * 88), (cx + 26, cy + sy * 62)], 4)
            draw_wrapped_poly([(cx - 42, cy + sy * 158), (cx, cy + sy * 134), (cx + 42, cy + sy * 158)], 4)
        for sx in (-1, 1):
            draw_wrapped_poly([(cx + sx * 42, cy - 26), (cx + sx * 68, cy), (cx + sx * 42, cy + 26)], 4)
            # Swept knotwork bridges connecting outer diamonds continuously to mid-edge nodes
            draw_wrapped_poly([(cx + sx * 134, cy - 42), (cx + sx * 176, cy - 92)], 4)
            draw_wrapped_poly([(cx + sx * 134, cy + 42), (cx + sx * 176, cy + 92)], 4)

    # Interlocking mid-edge diamond knots seamlessly joining every cell
    for cx, cy in ((256, 0), (256, 512), (0, 256), (512, 256)):
        knot = [(cx, cy - 64), (cx + 52, cy), (cx, cy + 64), (cx - 52, cy), (cx, cy - 64)]
        draw_wrapped_poly(knot, 5)
        draw_wrapped_poly([(cx, cy - 38), (cx + 30, cy), (cx, cy + 38), (cx - 30, cy), (cx, cy - 38)], 3)

    mask = np.pad(np.asarray(tile, dtype=bool), 64, mode="wrap")
    sdf = distance_transform_edt(~mask) - distance_transform_edt(mask)
    sdf = sdf[64:-64, 64:-64].astype(np.float32) * (n / float(tile_sz * repeat))
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n
    return map_coordinates(
        sdf,
        (v * (tile_sz * repeat), u * (tile_sz * repeat)),
        order=1,
        mode="grid-wrap",
    ).astype(np.float32)


def _paint_crystal(n: int, rng: np.random.Generator):
    """Voronoi-faceted translucent sapphire glacial crystal with white fracture planes & cobalt rifts."""
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Gentle organic domain warp keeps facets sharp and crystalline, never grid-aligned
    wx = (_fbm(n, 4, 4, rng, octaves=4) - 0.5) * 0.058
    wy = (_fbm(n, 4, 4, rng, octaves=4) - 0.5) * 0.072
    f1, edge1, hash1, dx1, dy1, ang1 = _voronoi_periodic(n, 7, 5, rng, wx, wy, jitter=0.84)
    _, edge2, hash2, dx2, dy2, ang2 = _voronoi_periodic(n, 15, 11, rng, wx * 0.55, wy * 0.55, jitter=0.86)
    _, edge3, _, _, _, _ = _voronoi_periodic(n, 29, 23, rng, wx * 0.35, wy * 0.35, jitter=0.84)

    # True tilted flat planar crystal faces per Voronoi cell
    plane1 = _sat(0.50 + 0.72 * (dx1 * np.cos(ang1) + dy1 * np.sin(ang1)))
    plane2 = _sat(0.50 + 0.52 * (dx2 * np.cos(ang2) + dy2 * np.sin(ang2)))
    facet_tone = _sat(0.42 * hash1 + 0.40 * plane1 + 0.18 * plane2)

    # Internal translucent depth clouds & glacial crystal growth striations
    depth_cloud = _fbm(n, 5, 4, rng, octaves=5, persistence=0.54)
    frost_vein = _fbm(n, 10, 10, rng, octaves=4, persistence=0.55, ridge=True)
    striation = _sample_periodic(
        _fbm(n, 36, 5, rng, octaves=4, persistence=0.52, ridge=True),
        (u + 0.04 * np.sin(v * tau + hash1 * 2.4)) % 1.0,
        (v + 0.02 * np.cos(u * tau)) % 1.0,
    )

    # Deep cobalt fracture rifts + razor-bright internal white fracture planes
    rift1 = np.exp(-edge1 * 54.0)
    rift2 = np.exp(-edge2 * 66.0) * 0.68
    rift3 = np.exp(-edge3 * 82.0) * 0.32
    all_rifts = _sat(rift1 + rift2 + rift3)

    # Crisp white beveled fracture lip catching light right along one flank of each cleavage plane
    white_plane = (
        _smooth(0.008, 0.026, edge1)
        * (1.0 - _smooth(0.026, 0.064, edge1))
        * _smooth(0.32, 0.82, plane1)
    )
    white_plane += (
        _smooth(0.010, 0.028, edge2)
        * (1.0 - _smooth(0.028, 0.058, edge2))
        * _smooth(0.42, 0.88, plane2)
        * 0.55
    )
    white_plane = _sat(white_plane)
    razor_glint = np.exp(-edge1 * 145.0) * (0.45 + 0.55 * plane1)

    # Palette: #4baae8-#b4ecff glacial crystal with #1a4f8f deep cobalt rifts
    c_cobalt_deep = _hex_rgb("#11376d")
    c_cobalt = _hex_rgb("#1a4f8f")
    c_sapphire = _hex_rgb("#3589d6")
    c_glacial = _hex_rgb("#4baae8")
    c_cyan = _hex_rgb("#88dafc")
    c_pale_ice = _hex_rgb("#b4ecff")
    c_fracture_white = _hex_rgb("#eefaff")

    # Build deep translucent layered albedo
    albedo = _mix(c_cobalt, c_sapphire, _smooth(0.12, 0.72, depth_cloud * 0.55 + hash1 * 0.45))
    albedo = _mix(albedo, c_glacial, _smooth(0.24, 0.80, facet_tone * 0.70 + (1.0 - f1 * 0.6) * 0.30))
    albedo = _mix(albedo, c_cyan, _smooth(0.48, 0.90, plane1 * 0.62 + striation * 0.24 + frost_vein * 0.14))
    albedo = _mix(albedo, c_pale_ice, _smooth(0.68, 0.96, facet_tone * 0.60 + plane1 * 0.40) * 0.78)

    # Deep cobalt internal shadows inside rifts & dark cell cores
    internal_shadow = _sat(rift1 * 0.82 + rift2 * 0.50 + _smooth(0.45, 0.10, depth_cloud * hash1) * 0.35)
    albedo = _mix(albedo, c_cobalt_deep, internal_shadow * 0.78)

    # Crisp white fracture planes & hairline diamond sparkles
    frost_mist = _smooth(0.66, 0.93, frost_vein * 0.65 + depth_cloud * 0.35) * 0.34
    albedo = _mix(albedo, c_fracture_white, _sat(white_plane * 0.85 + razor_glint * 0.65 + frost_mist))

    # Crisp faceted heightfield -> specular reflections leap across flat crystal planes
    height = (
        plane1 * 0.58
        + plane2 * 0.18
        + hash1 * 0.14
        + white_plane * 0.09
        + striation * 0.06
        - rift1 * 0.36
        - rift2 * 0.16
        - rift3 * 0.06
    )
    normal = _normal_from_height(height, strength=14.0)

    ao = _sat(0.98 - rift1 * 0.46 - rift2 * 0.22 - rift3 * 0.08 - (1.0 - facet_tone) * 0.06)
    # Mirror-slick crystal facets (0.08..0.26)
    rough = np.clip(
        0.085 + 0.075 * (1.0 - plane1) + 0.065 * frost_mist + 0.095 * all_rifts + 0.045 * white_plane,
        0.08,
        0.26,
    ).astype(np.float32)
    # Specular crystal metallic response (~0.25)
    metal = np.clip(
        0.27 - 0.11 * all_rifts - 0.07 * white_plane + 0.03 * plane1,
        0.12,
        0.30,
    ).astype(np.float32)
    return albedo, normal, ao, rough, metal


def _paint_steel(n: int, rng: np.random.Generator):
    """Cold frosted silver-steel etched with Nordic/glacial runes and hoarfrost-dusted edges."""
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Rolled temper + fine armorer planishing + fine satin anisotropic steel mill-brush
    roll = _fbm(n, 5, 4, rng, octaves=4, persistence=0.52)
    hammer = _fbm(n, 16, 16, rng, octaves=4, persistence=0.55)
    u_w = (u + 0.0022 * (roll - 0.5)) % 1.0
    v_w = (v + 0.0018 * (hammer - 0.5)) % 1.0
    brush_fine = _sample_periodic(_fbm(n, 16, 220, rng, octaves=3, persistence=0.55), u_w, v_w)
    brush_oblique = _sample_periodic(
        _fbm(n, 14, 140, rng, octaves=3, persistence=0.52),
        (u_w + 0.025 * np.sin(v * tau)) % 1.0,
        v_w,
    )
    brush = 0.68 * brush_fine + 0.32 * brush_oblique
    micro_grit = _fbm(n, 64, 64, rng, octaves=3, persistence=0.58)
    scuffs = _periodic_scuffs(n, rng, 125)

    # Geometric Nordic/glacial rune & frost-compass etching (wrapped SDF)
    sdf = _nordic_rune_sdf(n, repeat=2)
    sdf = _sample_periodic(
        sdf,
        (u + 0.0014 * (roll - 0.5)) % 1.0,
        (v + 0.0014 * (hammer - 0.5)) % 1.0,
    )
    wear_mask = _smooth(0.10, 0.72, 0.65 * roll + 0.35 * hammer + 0.25 * micro_grit)
    etched = _smooth(1.4, -1.1, sdf) * (0.68 + 0.32 * wear_mask)
    bevel_lip = _smooth(2.5, 0.2, np.abs(sdf - 2.2))

    # Hoarfrost-dusted edges & crystalline rime clinging along rune channels and hammer pockets
    frost_cloud = _fbm(n, 12, 12, rng, octaves=5, persistence=0.56)
    frost_sparkle = _smooth(0.78, 0.97, _value_noise(n, 256, 256, rng))
    edge_band = _smooth(11.0, 1.0, np.abs(sdf - 4.2))
    hoarfrost = _sat(
        edge_band * _smooth(0.38, 0.80, frost_cloud) * 0.72
        + _smooth(0.68, 0.94, frost_cloud * 0.7 + micro_grit * 0.3) * 0.30
        + frost_sparkle * edge_band * 0.40
    ) * (1.0 - 0.55 * etched)

    # Palette: mirror-bright frosted silver-steel #c8dce8-#eef6fc
    c_steel_mid = _hex_rgb("#c8dce8")
    c_steel_bright = _hex_rgb("#eef6fc")
    c_steel_cool = _hex_rgb("#a5bfd4")
    c_rune_deep = _hex_rgb("#48647f")
    c_rune_glow = _hex_rgb("#73b9e6")
    c_rime = _hex_rgb("#eff9ff")

    albedo = _mix(c_steel_cool, c_steel_mid, _smooth(0.12, 0.74, 0.55 * roll + 0.45 * brush))
    albedo = _mix(albedo, c_steel_bright, _sat(0.46 * _smooth(0.42, 0.90, brush * 0.55 + hammer * 0.45) + 0.52 * bevel_lip + 0.35 * scuffs))
    # Etched Nordic rune channels tinted dark glacial slate-cobalt with delicate icy shimmer inside
    rune_col = _mix(c_rune_deep, c_rune_glow, _smooth(0.45, 0.90, frost_cloud) * 0.34)
    albedo = _mix(albedo, rune_col, etched * 0.80)
    # Hoarfrost edge dusting
    albedo = _mix(albedo, c_rime, hoarfrost * 0.70)

    height = (
        0.24 * roll
        + 0.14 * hammer
        + 0.08 * brush
        + 0.04 * micro_grit
        + 0.22 * bevel_lip
        + 0.09 * hoarfrost
        - 0.58 * etched
        - 0.22 * scuffs
    )
    normal = _normal_from_height(height, strength=7.5)

    ao = _sat(0.98 - 0.38 * etched - 0.10 * scuffs - 0.05 * (1.0 - hammer))
    # Roughness 0.16..0.36
    rough = np.clip(
        0.185 + 0.055 * (1.0 - brush) + 0.045 * hammer + 0.11 * etched + 0.12 * hoarfrost + 0.08 * scuffs - 0.03 * bevel_lip,
        0.16,
        0.36,
    ).astype(np.float32)
    # High metallic frosted silver-steel (~0.92)
    metal = np.clip(
        0.95 - 0.16 * etched - 0.24 * hoarfrost - 0.04 * scuffs,
        0.65,
        0.97,
    ).astype(np.float32)
    return albedo, normal, ao, rough, metal


def _paint_fur(n: int, rng: np.random.Generator):
    """Dense directional layered alpine snow-wolf pelt tufts in cool ivory/ice-grey."""
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Natural macro pelt flow waves (fur drapes down +V with organic wind parting)
    flow_x = (_fbm(n, 4, 4, rng, octaves=4) - 0.5) * 0.048
    flow_y = (_fbm(n, 4, 4, rng, octaves=4) - 0.5) * 0.032
    uw = (u + flow_x) % 1.0
    vw = (v + flow_y) % 1.0

    def tuft_layer(cols: int, rows: int, layer_rng: np.random.Generator):
        """Staggered overlapping pointed wolf-pelt lock shingles (strictly periodic)."""
        jitter = layer_rng.uniform(-0.22, 0.22, (rows, cols, 2)).astype(np.float32)
        tone = layer_rng.random((rows, cols)).astype(np.float32)
        curl = layer_rng.uniform(-0.18, 0.18, (rows, cols)).astype(np.float32)

        gx = uw * cols
        gy = vw * rows
        ix = np.floor(gx).astype(np.int32)
        iy = np.floor(gy).astype(np.int32)

        best_h = np.full((n, n), -1.0, dtype=np.float32)
        best_root = np.zeros((n, n), dtype=np.float32)
        best_tone = np.zeros((n, n), dtype=np.float32)
        best_strand_u = np.zeros((n, n), dtype=np.float32)

        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                cy = iy + dy
                my = cy % rows
                # Half-cell brick stagger per row so tufts shingle organically
                stagger = 0.5 * (my & 1)
                cx = ix + dx
                mx = cx % cols

                ox = cx + stagger + jitter[my, mx, 0]
                oy = cy + jitter[my, mx, 1]
                # Local tuft coordinates: lv in [0, 1.38] downward from root to pointed tip
                lv = gy - oy
                # Gentle curved sweep along tuft length
                lu = gx - ox + curl[my, mx] * (lv * lv)

                # Width tapers into a pointed alpine wolf-hair tuft tip with feather-soft root blend
                half_w = 0.66 * (1.0 - 0.74 * np.clip(lv / 1.44, 0.0, 1.0) ** 1.32)
                in_v = _smooth(-0.10, 0.34, lv) * _smooth(1.46, 0.86, lv)
                dist_u = np.abs(lu) / np.maximum(half_w, 0.06)
                in_u = np.maximum(0.0, 1.0 - dist_u * dist_u)
                # Crown swells softly along length; root blends cleanly underneath upper tufts (zero step!)
                shingle_h = in_v * (in_u ** 0.78) * (0.35 + 0.65 * _smooth(0.0, 0.62, lv))

                # Depth-order multiplicatively so zero-height roots never pop over neighboring clumps
                depth_score = shingle_h * (0.88 + 0.24 * tone[my, mx])
                win = depth_score > best_h
                best_h = np.where(win, depth_score, best_h)
                best_root = np.where(win, _smooth(0.05, 0.55, lv), best_root)
                best_tone = np.where(win, tone[my, mx], best_tone)
                best_strand_u = np.where(win, lu, best_strand_u)

        return _sat(best_h), best_root, best_tone, best_strand_u

    h_macro, root_macro, tone_macro, su_macro = tuft_layer(14, 10, rng)
    h_mid, root_mid, tone_mid, _ = tuft_layer(26, 18, rng)

    # Fine directional combed hair strands (dense high-frequency vertical fibers)
    strand_u = (uw + 0.012 * su_macro) % 1.0
    strands_fine = _sample_periodic(_fbm(n, 220, 16, rng, octaves=3, persistence=0.58), strand_u, vw)
    strands_med = _sample_periodic(_fbm(n, 110, 12, rng, octaves=3, persistence=0.55), strand_u, vw)
    strands = 0.58 * strands_fine + 0.42 * strands_med

    # Guard hair highlights & cool frost-sparkle tips
    pelt_mottle = _fbm(n, 6, 5, rng, octaves=4, persistence=0.52)
    guard_hairs = _smooth(0.56, 0.94, strands_fine * 0.65 + h_macro * 0.35)
    frost_tips = _smooth(0.74, 0.96, h_macro * 0.55 + strands_fine * 0.45) * _smooth(0.35, 0.85, pelt_mottle)

    # Palette: snow-white alpine wolf-pelt #dce6ef-#f4f8fc with cool ice-grey undercoat shadows
    c_root_shadow = _hex_rgb("#8ca2b8")
    c_undercoat = _hex_rgb("#b9cadb")
    c_pelt_mid = _hex_rgb("#dce6ef")
    c_snow_fur = _hex_rgb("#f4f8fc")
    c_frost_tip = _hex_rgb("#ffffff")

    layer_mix = _sat(0.62 * h_macro + 0.38 * h_mid)
    root_shade = _sat(0.58 * root_macro + 0.42 * root_mid)

    albedo = _mix(c_root_shadow, c_undercoat, _smooth(0.08, 0.62, root_shade * 0.65 + layer_mix * 0.35))
    albedo = _mix(albedo, c_pelt_mid, _smooth(0.22, 0.78, layer_mix * 0.55 + strands * 0.35 + tone_macro * 0.10))
    albedo = _mix(albedo, c_snow_fur, _sat(0.55 * _smooth(0.45, 0.92, layer_mix * 0.5 + strands * 0.5) + 0.32 * guard_hairs))
    # Subtle silver-grey dorsal wolf guard-hair streaks
    silver_streak = _smooth(0.68, 0.94, (1.0 - tone_mid) * 0.5 + (1.0 - pelt_mottle) * 0.5) * _smooth(0.3, 0.8, strands_med)
    albedo = _mix(albedo, _hex_rgb("#b4c6d9"), silver_streak * 0.24)
    albedo = _mix(albedo, c_frost_tip, frost_tips * 0.55)

    height = 0.50 * h_macro + 0.28 * h_mid + 0.22 * strands + 0.06 * guard_hairs
    normal = _normal_from_height(height, strength=11.5)

    # Plush deep AO in tuft undercuts, bright frosted outer tips
    ao = _sat(0.54 + 0.32 * layer_mix + 0.14 * root_shade + 0.08 * strands - 0.12 * (1.0 - h_macro))
    # Soft matte wolf fur (0.80..0.94), strictly non-metallic
    rough = np.clip(0.93 - 0.08 * guard_hairs - 0.05 * frost_tips - 0.04 * strands, 0.80, 0.94).astype(np.float32)
    metal = np.zeros((n, n), dtype=np.float32)
    return albedo, normal, ao, rough, metal


def _paint_trim(n: int, rng: np.random.Generator):
    """Gleaming ice-silver & sapphire runic filigree braid with faceted diamond studs (1024x1024)."""
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Evaluate braid geometry in physical ribbon millimetres (240mm repeat along U, 32mm across V)
    # so Cut.panel('trim') renders crisp isotropic diamonds & graceful 38-degree filigree weaves!
    x_mm = u * 240.0
    y_mm = (v - 0.5) * 32.0
    abs_y = np.abs(y_mm)

    micro_grain = _fbm(n, 48, 48, rng, octaves=3, persistence=0.55)
    age = _fbm(n, 16, 16, rng, octaves=4, persistence=0.52)
    enamel_weave = 0.5 + 0.5 * np.sin(tau * (64.0 * u + 32.0 * v))

    # 1. Twin outer runic-silver selvage rules & twisted ice-silver rope cords (periodic top/bottom)
    twist = np.cos(tau * (64.0 * u + abs_y / 2.2))
    outer_rule = _smooth(0.62, 0.22, np.abs(abs_y - 14.3))
    inner_rule = _smooth(0.55, 0.20, np.abs(abs_y - 10.7))
    cord_band = _smooth(1.18, 0.76, np.abs(abs_y - 12.5))

    silver = _sat(outer_rule + inner_rule + cord_band)
    relief = (
        0.52 * outer_rule
        + 0.48 * inner_rule
        + cord_band * (0.72 + 0.18 * twist)
    )
    burnish = _sat(
        0.86 * outer_rule
        + 0.82 * inner_rule
        + cord_band * (0.56 + 0.34 * twist)
    )

    # 2. Twin continuous interlocking silver filigree ribbons (4 smooth sinusoidal weaves across 240mm)
    # Exchange drawing order at cos(phase) == 0 (the peaks, where the two ribbons are 15mm apart!).
    amp_mm = 7.4
    phase = tau * 4.0 * u
    wave = np.sin(phase)
    cos_p = np.cos(phase)
    slope = amp_mm * (tau * 4.0 / 240.0) * cos_p
    inv_len = 1.0 / np.sqrt(1.0 + slope * slope)

    for layer in (-1.0, 1.0):
        # At crossings (sin=0, cos=+-1), layer=-1 draws the under-ribbon and layer=+1 draws the over-ribbon
        sgn = layer * np.where(cos_p >= 0.0, 1.0, -1.0)
        d = np.abs(y_mm - sgn * amp_mm * wave) * inv_len
        band = _smooth(2.25, 1.75, d)
        lip = _smooth(0.55, 0.16, np.abs(d - 1.55))
        spine_rib = _smooth(0.82, 0.32, d)
        stitch = 0.5 + 0.5 * np.sin(tau * (96.0 * u + sgn * y_mm / 3.4))
        lift = 0.5 + 0.5 * sgn * cos_p
        cover = _smooth(2.85, 2.25, d)

        silver = silver * (1.0 - cover) + band
        burnish = burnish * (1.0 - cover) + band * (0.30 + 0.56 * lip + 0.36 * spine_rib * (0.72 + 0.28 * stitch))
        relief = relief * (1.0 - cover) + band * (0.60 + 0.44 * lip + 0.34 * spine_rib + 0.48 * lift + 0.08 * stitch)

    # 3. Eight faceted sapphire-cyan diamond studs centered in each braid loop (every 30mm along 240mm)
    dx_mm = np.abs((x_mm % 30.0) - 15.0)
    signed_dx = (x_mm % 30.0) - 15.0
    diamond = 0.64 * dx_mm + abs_y

    bezel = _smooth(5.1, 4.5, diamond)
    bezel_rim = _smooth(0.95, 0.22, np.abs(diamond - 4.35))
    # Corner silver prong beads & flank filigree pearls
    prongs = _sat(
        _smooth(0.98, 0.56, np.hypot(dx_mm - 3.6, abs_y - 2.1))
        + _smooth(1.05, 0.60, np.hypot(dx_mm - 8.4, abs_y))
        + _smooth(0.90, 0.50, np.hypot(dx_mm, abs_y - 5.4))
    )

    silver = np.maximum(silver, _sat(bezel + prongs))
    burnish = _sat(burnish + bezel * (0.36 + 0.64 * bezel_rim) + 0.92 * prongs)
    relief = np.maximum(relief, bezel * 0.90 + 0.46 * bezel_rim + 0.95 * prongs)

    # Faceted sapphire diamond stone seated inside each bezel
    gem_mask = _smooth(3.55, 3.10, diamond)
    gem_table = _smooth(1.85, 1.40, diamond)
    facet_ang = np.arctan2(y_mm, signed_dx * 0.64)
    facet_cut = _sat(0.52 + 0.42 * np.cos(facet_ang * 4.0 + 0.35) * (1.0 - gem_table))
    facet_side = _sat(0.50 + 0.26 * np.where(signed_dx >= 0.0, 1.0, -1.0) - 0.22 * np.where(y_mm >= 0.0, 1.0, -1.0))
    gem_crown = gem_mask * (0.34 + 0.64 * np.clip((3.35 - diamond) / 1.85, 0.0, 1.0))
    relief = relief + gem_crown * 0.72

    # Palette: #7fd8ff-#e4f8ff runic-silver filigree & faceted sapphire diamonds over deep cobalt enamel
    c_enamel_dark = _hex_rgb("#133157")
    c_enamel_mid = _hex_rgb("#215185")
    c_silver_shade = _hex_rgb("#88c1e3")
    c_silver_bright = _hex_rgb("#e4f8ff")
    c_silver_peak = _hex_rgb("#f7fcff")
    c_gem_deep = _hex_rgb("#1e72bc")
    c_gem_bright = _hex_rgb("#7fd8ff")
    c_gem_table = _hex_rgb("#e2f9ff")

    ground = _mix(c_enamel_dark, c_enamel_mid, _sat(0.35 + 0.45 * enamel_weave + 0.20 * age))
    metal_col = _mix(c_silver_shade, c_silver_bright, _sat(0.30 + 0.70 * burnish - 0.08 * age))
    metal_col = _mix(metal_col, c_silver_peak, _smooth(0.76, 1.0, burnish) * 0.55)
    albedo = _mix(ground, metal_col, _sat(silver))

    gem_col = _mix(c_gem_deep, c_gem_bright, _sat(0.40 * facet_side + 0.45 * facet_cut + 0.15 * age))
    gem_col = _mix(gem_col, c_gem_table, _sat(0.82 * gem_table + 0.35 * _smooth(0.76, 0.98, facet_cut)))
    albedo = _mix(albedo, gem_col, gem_mask)

    height = relief + 0.035 * micro_grain + 0.045 * enamel_weave * (1.0 - _sat(silver))
    normal = _normal_from_height(height, strength=9.5)

    cavity = _sat(
        0.34 * _smooth(0.45, 0.02, relief)
        + 0.22 * _sat(silver) * (1.0 - burnish) * (1.0 - gem_mask)
        + 0.18 * _smooth(3.9, 3.2, diamond) * (1.0 - gem_mask)
    )
    ao = _sat(1.0 - cavity)
    # Gleaming metal & crystal studs (0.14..0.30)
    rough = np.clip(
        0.29 - 0.12 * _sat(silver) - 0.04 * burnish - 0.14 * gem_mask + 0.03 * age,
        0.14,
        0.30,
    ).astype(np.float32)
    # High metallic silver filigree (~0.88), crystal gem studs (~0.24), cobalt enamel (~0.30)
    metal = np.clip(
        0.30 * (1.0 - _sat(silver)) + 0.90 * _sat(silver) * (1.0 - gem_mask) + 0.24 * gem_mask,
        0.20,
        0.93,
    ).astype(np.float32)
    return albedo, normal, ao, rough, metal


def _save_dithered_rgb(path: Path, arr01: np.ndarray, seed: int) -> None:
    from PIL import Image

    rng = np.random.default_rng(seed)
    dither = (rng.random(arr01.shape[:2], dtype=np.float32) - 0.5) * 0.72
    u8 = np.clip(arr01 * 255.0 + 0.5 + dither[..., None], 0.0, 255.0).astype(np.uint8)
    Image.fromarray(u8, mode="RGB").save(path)


def paint_textures(out_dir: Path) -> dict[str, dict[str, Path]]:
    """Generate 1024x1024 seamless PBR texture triplets for crystal, steel, fur, and trim."""
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    recipes = (
        ("crystal", _paint_crystal),
        ("steel", _paint_steel),
        ("fur", _paint_fur),
        ("trim", _paint_trim),
    )
    result: dict[str, dict[str, Path]] = {}
    for idx, (key, fn) in enumerate(recipes):
        rng = np.random.default_rng(_SEED_BASE + idx * 1009)
        albedo, normal, ao, rough, metal = fn(_TEX_SIZE, rng)
        orm = np.dstack((_sat(ao), _sat(rough), _sat(metal))).astype(np.float32)
        paths = {
            "albedo": out_dir / f"{key}_albedo.png",
            "normal": out_dir / f"{key}_normal.png",
            "orm": out_dir / f"{key}_orm.png",
        }
        _save_dithered_rgb(paths["albedo"], albedo, _SEED_BASE + idx * 17 + 1)
        _save_dithered_rgb(paths["normal"], normal, _SEED_BASE + idx * 17 + 2)
        _save_dithered_rgb(paths["orm"], orm, _SEED_BASE + idx * 17 + 3)
        result[key] = paths
    return result


# =============================================================================
# Procedural 3D Armor Geometry Builders (millimetres, Y up, Z forward, +X left)
# =============================================================================


def _clean_path(points, Vector, min_dist: float = 0.75, closed: bool = False):
    """Deduplicate consecutive points so Cut.cord() never encounters a zero tangent."""
    out = []
    for p in points:
        v = Vector(p)
        if not out or (v - out[-1]).length >= min_dist:
            out.append(v)
    if closed and len(out) >= 2 and (out[-1] - out[0]).length < min_dist:
        out.pop()
    return out


def _safe_cord(c, mat, bind, points, radius, Vector, sides: int = 6, closed: bool = False):
    pts = _clean_path(points, Vector, closed=closed)
    if len(pts) < (3 if closed else 2):
        return
    if isinstance(radius, (list, tuple)):
        if len(radius) != len(pts):
            # Resample radii to match cleaned point count
            n = len(pts)
            m = len(radius)
            rad = [
                max(0.6, float(radius[min(m - 1, round(i * (m - 1) / max(1, n - 1)))]))
                for i in range(n)
            ]
        else:
            rad = [max(0.6, float(r)) for r in radius]
    else:
        rad = max(0.6, float(radius))
    c.cord(mat, bind, pts, rad, sides=sides, closed=closed)


def _prism_gem(c, bind, center, normal, size, Vector, gem_mat: str = "crystal", bezel_mat: str = "trim"):
    """Faceted sapphire diamond prism seated inside a gleaming runic-silver bezel."""
    n = Vector(normal).normalized()
    p = Vector(center)
    c.stud(bezel_mat, bind, p, n, size, 1.38, 4, size * 0.30)
    c.stud("steel", bind, p + n * (size * 0.18), n, size * 0.78, 1.40, 4, size * 0.22)
    c.stud(gem_mat, bind, p + n * (size * 0.34), n, size * 0.56, 1.44, 4, size * 0.42)


def _crystal_shard(
    c,
    bind,
    spine_pts,
    width_hint,
    widths,
    thicks,
    Vector,
    mat: str = "crystal",
    sides: int = 4,
):
    """Sculpt a crisp 4- or 6-faceted tapered glacier crystal blade along a 3D spine.

    Constructs an orthonormal right-handed frame (U, V, T) at each station so
    `Cut.panel(..., loop=True, flip=False)` and the tip cap always face outward.
    """
    pts = _clean_path(spine_pts, Vector, min_dist=1.0)
    if len(pts) < 2:
        return
    hint = Vector(width_hint).normalized()
    rows = []
    n = len(pts)
    for j, p in enumerate(pts):
        if j == 0:
            tangent = (pts[1] - pts[0]).normalized()
        elif j == n - 1:
            tangent = (pts[-1] - pts[-2]).normalized()
        else:
            tangent = (pts[j + 1] - pts[j - 1]).normalized()
        # Orthogonalize blade-width axis U against spine tangent T
        u_axis = hint - tangent * hint.dot(tangent)
        if u_axis.length < 1e-4:
            fallback = Vector((0.0, 1.0, 0.0)) if abs(tangent.y) < 0.9 else Vector((1.0, 0.0, 0.0))
            u_axis = fallback - tangent * fallback.dot(tangent)
        u_axis = u_axis.normalized()
        # Right-handed frame: U x V = +T => V = T x U
        v_axis = tangent.cross(u_axis).normalized()
        w = max(1.2, float(widths[j]))
        th = max(1.0, float(thicks[j]))
        rows.append(
            [
                p + u_axis * (w * cos(tau * i / sides)) + v_axis * (th * sin(tau * i / sides))
                for i in range(sides)
            ]
        )
    start = len(c.points)
    c.panel(mat, bind, rows, loop=True, repeat=max(0.12, max(widths) * tau / 320.0))
    # Cap the pointed tip cleanly with outward (+T) winding
    tip_start = start + (len(rows) - 1) * sides
    span = max(widths[-1], 1.5) / 320.0
    c.face(
        mat,
        tuple(range(tip_start, tip_start + sides)),
        [(span * cos(tau * i / sides), span * sin(tau * i / sides)) for i in range(sides)],
    )


# -----------------------------------------------------------------------------
# 1. HEAD — Winged Frost-Valkyrie Crown-Helm
# Strict clearance: y <= 1935mm, 3D radial <= 190mm from head center (0, 1730, -10)
# -----------------------------------------------------------------------------


def _build_head(c, h):
    SIDES = h["SIDES"]
    lerp = h["lerp"]
    roundel = h["roundel"]
    samples = h["samples"]
    Vector = h["Vector"]

    # Sleek frosted silver-steel brow-helm with Valkyrie V-brow & fluted glacier crown
    def helm_shell(t, k):
        front = cos(t)
        # Dramatic V-dip at nose bridge (t=0), high arch over eyes (|t|~0.48), sweeping low over temples/nape
        brow_v = -24.0 * (max(0.0, front) ** 6)
        eye_arch = 24.0 * (sin(t) ** 2) * max(0.0, front)
        rear_drop = -22.0 * max(0.0, -front) ** 1.35
        edge_y = 1712.0 + 48.0 * front + brow_v + eye_arch + rear_drop
        rad_k = cos(k * pi * 0.492)
        flute = (1.0 + 0.026 * cos(8.0 * t) * sin(pi * k)) * rad_k
        w = 116.0 * flute
        d = (130.0 - 11.0 * front) * flute
        y = lerp(edge_y, 1854.0, sin(k * pi * 0.5))
        return roundel(t, y, w, d, -12.0 - 8.0 * k)

    c.sweep("steel", "Head", [0.0, 0.06, 0.18, 0.34, 0.50, 0.66, 0.82, 0.94, 1.0], helm_shell, n=40)

    # Fluted faceted sapphire crystal crown ribs converging at the apex
    for i in range(-3, 5):
        t = i * tau / 8.0
        rib_pts = [helm_shell(t, k) for k in (0.08, 0.22, 0.38, 0.54, 0.70, 0.84, 0.95)]
        _safe_cord(c, "trim" if i % 2 == 0 else "crystal", "Head", rib_pts, [4.2, 4.4, 4.0, 3.6, 3.0, 2.2, 1.4], Vector)

    # Beveled Valkyrie brow-circlet / diadem sweeping around temples
    def brow_band(t, v):
        p = helm_shell(t, 0.03 + 0.16 * v)
        peak = max(0.0, cos(t)) ** 5
        out = 6.0 + 4.5 * sin(pi * v) + 8.0 * peak * (1.0 - v * 0.4)
        return p + Vector((sin(t) * out, 2.0 + 10.0 * peak * v, cos(t) * out))

    c.sweep("steel", "Head", [0.0, 0.14, 0.50, 0.86, 1.0], brow_band, n=28, arc=(-1.92, 1.92))
    c.sweep(
        "trim",
        "Head",
        [0.24, 0.50, 0.76],
        lambda t, v: brow_band(t, v) + Vector((sin(t) * 2.5, 0.0, cos(t) * 2.5)),
        n=28,
        arc=(-1.92, 1.92),
    )
    for k in (0.0, 1.0):
        _safe_cord(c, "trim", "Head", [brow_band(t, k) for t in samples(-1.92, 1.92, 24)], 2.8, Vector)

    # Sculpted Valkyrie cheek-guards framing the temples cleanly clear of the eyes, cheeks & mouth
    for s, _ in SIDES:
        def cheek(u, v):
            # u in [0, 1] front-to-back along temple, v in [0, 1] bottom-to-top
            ang = s * lerp(0.96, 1.60, u)
            y_top = lerp(1726.0, 1704.0, u)
            y_bot = lerp(1652.0, 1666.0, u) + 12.0 * (u - 0.3) ** 2
            y = lerp(y_bot, y_top, v)
            r_x = lerp(109.0, 118.0, v) + 4.0 * sin(pi * u)
            r_z = lerp(112.0, 126.0, v)
            return roundel(ang, y, r_x, r_z, -12.0)

        c.sweep("steel", "Head", [0.0, 0.25, 0.65, 1.0], cheek, n=8, arc=(0.0, 1.0), flip=s < 0)
        _safe_cord(c, "trim", "Head", [cheek(u, 0.0) for u in samples(0.0, 1.0, 8)], 2.6, Vector)
        _safe_cord(c, "trim", "Head", [cheek(0.0, v) for v in samples(0.0, 1.0, 6)], 2.5, Vector)

    # Rear flared armored nape-guard (keeps strong royal silhouette from behind, 3D dist <= 183mm)
    def nape_guard(t, v):
        p = helm_shell(t, 0.0)
        flare = sin((t - 1.38) * pi / (tau - 2.76))
        return p + Vector((sin(t) * (3.5 + 2.5 * v), 9.0 - v * (9.0 + 11.0 * flare), cos(t) * (3.0 + 5.5 * v)))

    c.sweep("steel", "Head", [1.0, 0.72, 0.32, 0.0], nape_guard, n=22, arc=(1.38, tau - 1.38))
    _safe_cord(c, "trim", "Head", [nape_guard(t, 1.0) for t in samples(1.38, tau - 1.38, 22)], 3.0, Vector)

    # Faceted sapphire crystal forehead tiara shard + flanking twin crown prongs (within y <= 1875, r <= 178mm)
    _prism_gem(c, "Head", brow_band(0.0, 0.45), (0.0, 0.14, 1.0), 17.0, Vector)
    _crystal_shard(
        c,
        "Head",
        [(0.0, 1756.0, 118.0), (0.0, 1788.0, 120.0), (0.0, 1824.0, 112.0), (0.0, 1858.0, 96.0)],
        (1.0, 0.0, 0.0),
        [15.0, 16.5, 11.0, 2.0],
        [8.5, 9.5, 6.5, 1.6],
        Vector,
        mat="crystal",
    )
    for s, _ in SIDES:
        _crystal_shard(
            c,
            "Head",
            [(s * 24.0, 1768.0, 110.0), (s * 34.0, 1796.0, 106.0), (s * 42.0, 1832.0, 92.0)],
            (s * 0.85, 0.0, -0.52),
            [9.5, 10.5, 1.8],
            [5.8, 6.4, 1.4],
            Vector,
            mat="crystal",
        )

    # Low-profile faceted dorsal glacier crystal crest seated flush along the crown ridge
    crest_spine = [
        (0.0, 1824.0, 72.0),
        (0.0, 1852.0, 30.0),
        (0.0, 1864.0, -18.0),
        (0.0, 1854.0, -68.0),
        (0.0, 1828.0, -110.0),
        (0.0, 1788.0, -138.0),
    ]
    _crystal_shard(
        c,
        "Head",
        crest_spine,
        (0.0, 1.0, 0.0),
        [10.0, 15.0, 17.5, 15.5, 11.0, 2.2],
        [7.5, 9.0, 9.5, 8.5, 6.2, 1.6],
        Vector,
        mat="crystal",
    )
    _safe_cord(c, "trim", "Head", [(0.0, y - 5.0, z) for _, y, z in crest_spine], [3.4, 3.6, 3.6, 3.4, 3.0, 2.2], Vector)

    # Swept Faceted Sapphire Crystal Valkyrie Wings / Plumes along BOTH temples
    # Carefully engineered so every feather tip stays within y <= 1855mm and 3D dist <= 186mm from (0, 1730, -10)
    feathers = [
        # (root, mid1, mid2, tip, widths, thicks)
        ((112.0, 1762.0, 18.0), (124.0, 1792.0, -4.0), (133.0, 1820.0, -28.0), (137.0, 1842.0, -54.0), [11.0, 13.5, 10.5, 1.8], [5.8, 6.8, 5.2, 1.4]),
        ((114.0, 1754.0, 14.0), (128.0, 1778.0, -14.0), (139.0, 1800.0, -44.0), (144.0, 1814.0, -72.0), [11.5, 14.0, 10.8, 1.8], [5.8, 6.8, 5.2, 1.4]),
        ((115.0, 1744.0, 8.0), (129.0, 1762.0, -22.0), (139.0, 1776.0, -56.0), (143.0, 1784.0, -86.0), [11.0, 13.2, 10.0, 1.8], [5.5, 6.4, 4.8, 1.4]),
        ((114.0, 1734.0, 2.0), (126.0, 1744.0, -30.0), (134.0, 1750.0, -64.0), (136.0, 1752.0, -96.0), [10.0, 12.0, 9.0, 1.8], [5.2, 6.0, 4.5, 1.4]),
        ((111.0, 1724.0, -6.0), (120.0, 1728.0, -38.0), (125.0, 1728.0, -72.0), (125.0, 1724.0, -102.0), [9.0, 10.5, 7.8, 1.6], [4.8, 5.4, 4.0, 1.3]),
    ]
    for s, _ in SIDES:
        # Ornate temple wing-mount brooch & leading silver wing-spar
        _prism_gem(c, "Head", (s * 116.0, 1748.0, 18.0), (s * 0.94, 0.10, 0.32), 14.0, Vector)
        spar_pts = [
            (s * 112.0, 1740.0, 24.0),
            (s * 122.0, 1772.0, 8.0),
            (s * 130.0, 1802.0, -14.0),
            (s * 136.0, 1828.0, -38.0),
        ]
        _safe_cord(c, "trim", "Head", spar_pts, [5.0, 4.8, 4.0, 2.6], Vector)
        for root, m1, m2, tip, ws, ths in feathers:
            pts = [(s * x, y, z) for x, y, z in (root, m1, m2, tip)]
            _crystal_shard(
                c,
                "Head",
                pts,
                (0.0, 0.85, 0.52),
                ws,
                ths,
                Vector,
                mat="crystal",
                sides=4,
            )


# -----------------------------------------------------------------------------
# 2. CHEST — Faceted Frost-Steel & Crystal Cuirass, Alpine Fur Mantle,
#            Icicle-Crested Pauldrons & Frosted Silver Sleeves (|x| >= 540mm)
# -----------------------------------------------------------------------------


def _build_chest(c, h):
    SIDES = h["SIDES"]
    arm = h["arm"]
    between = h["between"]
    hood = h["hood"]
    lerp = h["lerp"]
    profile = h["profile"]
    roundel = h["roundel"]
    smooth = h["smooth"]
    spine = h["spine"]
    TORSO = h["TORSO"]
    samples = h["samples"]
    Vector = h["Vector"]

    def gorge_trunk(t, y, offset=0.0):
        w, d, z = profile(TORSO, y)
        # Architectural faceted cuirass contour: crisp chest keel & glacier rib fluting
        flute = 5.5 * cos(t * 10.0) * smooth(1125.0, 1365.0, y) * smooth(1535.0, 1435.0, y)
        keel = 13.0 * (abs(cos(t)) ** 10) * smooth(1140.0, 1360.0, y)
        add = offset + 8.5 + flute
        return roundel(t, y, w + add, d + add + keel, z)

    # Fitted frosted silver-steel under-cuirass + articulated neck bridge
    c.sweep("steel", spine, [row[0] for row in TORSO], lambda t, y: gorge_trunk(t, y, 0.0), n=48)
    c.rings(
        "steel",
        hood,
        [(1508, 118, 112, -29), (1544, 108, 103, -29), (1564, 94, 92, -26), (1588, 66, 72, -16)],
    )
    c.rings("trim", hood, [(1542, 114, 109, -29), (1566, 99, 97, -26)])

    # 3 overlapping angular V-chevron waist faulds (pelvis bind)
    for i in range(3):
        def lame(t, v):
            v_peak = 24.0 * (abs(cos(t)) ** 3)
            y = 894.0 + 56.0 * i + v * 84.0 - (1.0 - v) * v_peak
            return gorge_trunk(t, y, 7.0 + (1.0 - v) * 16.0 + 3.5 * sin(v * pi))

        c.sweep("crystal" if i == 1 else "steel", "pelvis", [0.0, 0.08, 0.50, 0.90, 1.0], lame, n=44)
        c.sweep(
            "trim",
            "pelvis",
            [0.0, 0.16],
            lambda t, v: lame(t, v) + Vector((3.0 * sin(t), 0.0, 3.0 * cos(t))),
            n=44,
        )

    # Sculpted faceted cuirass breastplate & backplate (lower belly plate + upper Valkyrie cuirass)
    for i in range(2):
        def breast(t, v):
            start = (1116.0 if i == 0 else 1206.0) + (66.0 if i else 22.0) * abs(sin(t)) - (22.0 if i else 12.0) * (abs(cos(t)) ** 4)
            top = (1276.0 if i == 0 else 1516.0) - 22.0 * abs(cos(t))
            y = lerp(start, top, v)
            facet_step = 4.0 * cos(6.0 * t) * sin(pi * v) if i else 0.0
            return gorge_trunk(t, y, 6.0 + (1.0 - v) * (10.0 + 5.0 * i) + facet_step)

        c.sweep("steel", spine, [0.0, 0.05, 0.18, 0.36, 0.54, 0.72, 0.88, 1.0], breast, n=48)
        _safe_cord(c, "trim", spine, [breast(t, 0.0) for t in samples(-pi, pi, 48)[:-1]], 4.8, Vector, closed=True)

        if i == 1:
            # Faceted sapphire crystal chest & back wing-plates inlaid symmetrically over the pectorals/scapulae
            for center in (0.0, pi):
                for s, _ in SIDES:
                    def crystal_plate(u, v):
                        ang = center + s * lerp(0.14, 0.86, u)
                        v_lo = lerp(0.24, 0.44, u)
                        v_hi = lerp(0.76, 0.90, u)
                        vv = lerp(v_lo, v_hi, v)
                        p = breast(ang, vv)
                        ridge = 9.0 * sin(pi * u) * sin(pi * v)
                        return p + Vector((sin(ang) * (4.5 + ridge), 0.0, cos(ang) * (4.5 + ridge)))

                    c.sweep("crystal", spine, [0.0, 0.25, 0.50, 0.75, 1.0], crystal_plate, n=12, arc=(0.0, 1.0), flip=s < 0)
                    # Sweeping Valkyrie runic-silver sunburst vanes radiating from the diamond prism core
                    for j in range(3):
                        vane_pts = [
                            breast(center + s * u * (0.68 + 0.14 * j), 0.38 - 0.07 * j + (0.46 - 0.03 * j) * (u ** 0.72))
                            + Vector((sin(center + s * u) * 5.0, 0.0, cos(center + s * u) * 5.0))
                            for u in samples(0.06, 1.0, 10)
                        ]
                        _safe_cord(c, "trim", spine, vane_pts, [6.2, 6.8, 6.6, 6.0, 5.4, 4.8, 4.2, 3.6, 3.0, 2.0, 1.1], Vector)

                # Iconic Diamond Prism-Core Chest Emblem (front sternum & rear dorsal emblem)
                core_size = 38.0 if center == 0.0 else 30.0
                core_pos = breast(center, 0.36) + Vector((0.0, 0.0, cos(center) * 8.0))
                _prism_gem(c, spine, core_pos, (0.0, 0.05, cos(center)), core_size, Vector)
                # Raised central diamond crystal spike emerging cleanly from the chest prism
                if center == 0.0:
                    _crystal_shard(
                        c,
                        spine,
                        [
                            core_pos + Vector((0.0, -28.0, 4.0)),
                            core_pos + Vector((0.0, 0.0, 24.0)),
                            core_pos + Vector((0.0, 34.0, 6.0)),
                        ],
                        (1.0, 0.0, 0.0),
                        [11.0, 18.0, 9.0],
                        [6.0, 12.0, 5.0],
                        Vector,
                        mat="crystal",
                    )

    # Broad Alpine Snow-Wolf Pelt Mantle Collar (anchored smoothly to upper spine/neck, zero head-spin clipping)
    def mantle_bind(p):
        if p.y > 1515.0:
            return between("spine_03", "neck_01", smooth(1515.0, 1570.0, p.y))
        return spine(p)

    for layer in range(2):
        def fur_mantle(t, v):
            side_lift = abs(sin(t)) ** 2 * 64.0
            back_w = max(0.0, -cos(t))
            back_drape = (back_w ** 1.4) * 56.0
            tuft_wave = 16.0 * abs(cos(7.0 * t + layer * 0.7)) ** 2.2 + 8.0 * sin(15.0 * t)
            y_hem = (1396.0 + 34.0 * layer) + side_lift - back_drape - tuft_wave * (1.0 - v)
            y_top = 1546.0 + 12.0 * layer
            y = lerp(y_hem, y_top, v)
            # Plush puffed wolf-pelt volume standing clearly outside both chest & upper-back cuirass
            w = lerp(246.0 - 14.0 * layer, 138.0 + 8.0 * layer, v) + 14.0 * sin(pi * v) + 6.0 * cos(11.0 * t)
            d = lerp(206.0 - 10.0 * layer, 134.0 + 8.0 * layer, v) + 16.0 * sin(pi * v) + 16.0 * back_w + 5.0 * cos(11.0 * t)
            return roundel(t, y, w, d, -28.0)

        c.sweep("fur", mantle_bind, [0.0, 0.14, 0.34, 0.58, 0.82, 1.0], fur_mantle, n=56)

    # Thick rolled snow-fur neck bolster sitting comfortably around the collar
    c.rings(
        "fur",
        mantle_bind,
        [
            (1512.0, 138.0, 134.0, -26.0),
            (1532.0, 142.0, 138.0, -26.0),
            (1552.0, 134.0, 130.0, -26.0),
            (1564.0, 112.0, 110.0, -25.0),
        ],
        n=40,
    )
    # Twin sapphire mantle clasps on the collarbones
    for s, _ in SIDES:
        _prism_gem(c, spine, (s * 96.0, 1468.0, 138.0), (s * 0.34, 0.24, 0.91), 16.0, Vector)

    # Runic Waist Belt + Sapphire Diamond Buckle
    def belt_band(t, dh):
        return gorge_trunk(t, 1082.0 + dh + 10.0 * sin(t + 0.2), 20.0 - abs(dh) * 0.18)

    c.sweep("steel", spine, [-34.0, -24.0, 0.0, 24.0, 34.0], belt_band, n=40)
    c.sweep(
        "trim",
        spine,
        [-18.0, 0.0, 18.0],
        lambda t, dh: belt_band(t, dh) + Vector((sin(t) * 2.5, 0.0, cos(t) * 2.5)),
        n=40,
    )
    for s, _ in SIDES:
        for t in (0.42, 0.82, 1.32, 1.92, 2.52):
            c.stud("crystal", spine, belt_band(s * t, 0.0), (sin(s * t), 0.0, cos(t)), 6.5, 1.25, 4)
    _prism_gem(c, spine, belt_band(0.0, 0.0), (0.0, 0.0, 1.0), 34.0, Vector)

    # Angular Icicle-Crested Glacial Pauldrons & Frosted Silver-Mail Sleeves (both sides)
    sleeve_rows = [
        (135, 76, 1456),
        (192, 93, 1452),
        (239, 95, 1448),
        (313, 85, 1435),
        (390, 72, 1433),
        (446, 70, 1444),
        (489, 80, 1444),
        (542, 72, 1442),
        (595, 62, 1448),
        (652, 49, 1450),
        (668, 46, 1451),
    ]

    for sign, side in SIDES:
        bind = arm(side)

        # --- Frosted Silver-Steel Sleeves (reaching |x| = 668mm >= 540mm!) ---
        def sleeve(t, x, add=0.0):
            radius, y = profile(sleeve_rows, x)
            r = radius + add
            return Vector((sign * x, y + sin(t) * r, -69.0 + cos(t) * r * 0.92))

        c.sweep("steel", bind, [row[0] for row in sleeve_rows], sleeve, n=24, flip=sign > 0)

        # Faceted sapphire crystal rerebrace & lower arm plates
        for low, high in [(276.0, 396.0), (474.0, 576.0)]:
            c.sweep(
                "crystal",
                bind,
                [low, low + 12.0, (low + high) * 0.5, high - 10.0, high],
                lambda t, x: sleeve(t, x, 6.0 + 6.0 * cos(6.0 * t)),
                n=20,
                arc=(-0.2, pi + 0.2),
                flip=sign > 0,
            )

        # Sculpted faceted elbow couter + outward ice-shard cop
        c.sweep(
            "steel",
            bind,
            [388.0, 408.0, 438.0, 464.0, 486.0],
            lambda t, x: sleeve(t, x, 10.0 + 13.0 * sin(pi * (x - 388.0) / 98.0)),
            n=20,
            flip=sign > 0,
        )
        _crystal_shard(
            c,
            bind,
            [
                (sign * 432.0, 1442.0, -138.0),
                (sign * 448.0, 1446.0, -162.0),
                (sign * 468.0, 1450.0, -178.0),
            ],
            (0.0, 1.0, 0.0),
            [16.0, 13.0, 2.2],
            [9.0, 7.5, 1.6],
            Vector,
            mat="crystal",
        )

        # Runic-silver sleeve bands
        for bx in (368.0, 528.0):
            c.sweep(
                "trim",
                bind,
                [bx - 12.0, bx, bx + 12.0],
                lambda t, x: sleeve(t, x, 12.0),
                n=24,
                flip=sign > 0,
            )

        # --- Angular Icicle-Crested Glacial Pauldrons (3 nested lames + fur trim + 3 crystal spires) ---
        arc = (-0.32, pi + 0.32)
        for i in reversed(range(3)):
            def pauldron(t, v):
                top_w = max(0.0, sin(t))
                x = 148.0 + 44.0 * i + v * (120.0 + 30.0 * (top_w ** 3) + 8.0 * cos(4.0 * t))
                r = 136.0 - 11.0 * i + 12.0 * top_w + 8.0 * sin(v * pi) - 42.0 * ((1.0 - v) ** 4)
                # Crisp angular glacial bevel ridge along the shoulder crest
                r += 8.0 * (top_w ** 5) * sin(pi * v) + 5.0 * cos(6.0 * t) * sin(pi * v)
                return Vector((sign * x, 1454.0 + sin(t) * r, -63.0 + cos(t) * r * 0.94))

            surf = "crystal" if i == 1 else "steel"
            c.sweep(surf, bind, [0.0, 0.10, 0.28, 0.48, 0.68, 0.88, 1.0], pauldron, n=24, arc=arc, flip=sign > 0)
            _safe_cord(c, "trim", bind, [pauldron(t, 1.0) for t in samples(*arc, 24)], 5.0, Vector)
            for t_riv in (0.06, 0.68, 1.57, 2.46, 3.08):
                c.stud("crystal" if i != 1 else "trim", bind, pauldron(t_riv, 0.84), (0.0, sin(t_riv), cos(t_riv)), 6.2, 1.3, 4)

        # Snow-fur shoulder under-puff bridging mantle to pauldron
        c.sweep(
            "fur",
            bind,
            [0.0, 0.35, 0.72, 1.0],
            lambda t, v: Vector(
                (
                    sign * lerp(140.0, 194.0, v),
                    1454.0 + sin(t) * (126.0 + 18.0 * sin(pi * v) + 6.0 * cos(9.0 * t)),
                    -63.0 + cos(t) * (120.0 + 16.0 * sin(pi * v)),
                )
            ),
            n=20,
            arc=(-0.22, pi + 0.22),
            flip=sign > 0,
        )

        # Crown sapphire medallion on the shoulder peak
        _prism_gem(c, bind, (sign * 228.0, 1602.0, -63.0), (sign * 0.15, 0.98, 0.0), 26.0, Vector)

        # 3 Bold Swept Angular Icicle-Crest Spires crowning the pauldron ridge (unmistakable Valkyrie silhouette!)
        spire_specs = [
            # (base_x, tip_x, base_y, tip_y, z_off, w0, t0)
            (182.0, 212.0, 1582.0, 1662.0, -60.0, 17.0, 11.5),
            (226.0, 286.0, 1578.0, 1664.0, -64.0, 20.0, 13.0),
            (268.0, 344.0, 1556.0, 1624.0, -68.0, 16.5, 11.0),
        ]
        for bx, tx, by, ty, zc, w0, th0 in spire_specs:
            mx = lerp(bx, tx, 0.48)
            my = lerp(by, ty, 0.54)
            _crystal_shard(
                c,
                bind,
                [(sign * bx, by, zc), (sign * mx, my, zc - 3.0), (sign * tx, ty, zc - 8.0)],
                (0.0, 0.0, 1.0),
                [w0, w0 * 0.82, 2.2],
                [th0, th0 * 0.80, 1.6],
                Vector,
                mat="crystal",
                sides=4,
            )


# -----------------------------------------------------------------------------
# 3. HANDS — Finger-Weighted Frost-Lined Silver Gauntlets & Crystal Wrist-Fins
# Coverage: wraps x = 535..708mm + full glove_pat fingers
# -----------------------------------------------------------------------------


def _build_hands(c, glove_pat, h):
    SIDES = h["SIDES"]
    arm = h["arm"]
    lerp = h["lerp"]
    profile = h["profile"]
    smooth = h["smooth"]
    samples = h["samples"]
    Vector = h["Vector"]

    # Finger-weighted frost-lined silver gauntlet shell from the Ranger hand last
    vertices, faces = glove_pat
    base_idx = len(c.points)
    for p, normal, _, skin in vertices:
        pv = Vector(p)
        nv = Vector(normal)
        c.vertex(pv + nv * lerp(4.1, 2.2, smooth(755.0, 835.0, abs(pv.x))), skin)
    for face in faces:
        p0, n0, _, _ = vertices[face[0]]
        # Frost-lined alpine fur/suede palm on inner hand; frosted silver-steel armored fingers & dorsum
        mat = "fur" if (n0.y <= -0.24 and abs(p0.x) < 776.0) else "steel"
        c.face(mat, tuple(base_idx + idx for idx in face), [vertices[idx][2] for idx in face])

    vambrace_prof = [
        (531.0, 79.0, 1443.0),
        (564.0, 75.0, 1443.0),
        (622.0, 61.0, 1445.0),
        (682.0, 47.0, 1448.0),
        (711.0, 44.0, 1447.0),
    ]

    for sign, side in SIDES:
        bind = arm(side)

        def cuff(t, x, add=0.0):
            r, y = profile(vambrace_prof, x)
            facet = 2.8 * cos(6.0 * t)
            return Vector((sign * x, y + (r + add + facet) * sin(t), -66.0 + (r * 0.94 + add + facet) * cos(t)))

        # Frosted silver vambrace cleanly spanning x = 535..708mm
        levels = [535.0, 548.0, 568.0, 604.0, 636.0, 668.0, 690.0, 708.0]
        c.sweep("steel", bind, levels, cuff, n=20, flip=sign > 0)

        # Snow-white alpine fur lining collar peeking out at the elbow cuff rim (x = 530..564mm)
        c.sweep(
            "fur",
            bind,
            [530.0, 538.0, 550.0, 562.0],
            lambda t, x: cuff(t, x, 10.5 * sin(pi * (x - 528.0) / 36.0) + 3.0 * cos(9.0 * t)),
            n=20,
            flip=sign > 0,
        )

        # Gleaming runic-silver trim bands at cuff & wrist
        for bx in (558.0, 682.0):
            c.sweep("trim", bind, [bx - 11.0, bx, bx + 11.0], lambda t, x: cuff(t, x, 6.0), n=20, flip=sign > 0)

        # Chiseled sapphire crystal dorsal vambrace splint
        def splint(t, v):
            return cuff(t, 562.0 + 114.0 * v - 32.0 * (sin(t) ** 6) * (1.0 - v), 9.5 + 4.5 * cos(t * 4.0))

        c.sweep("crystal", bind, [0.0, 0.14, 0.52, 1.0], splint, n=16, arc=(0.22, pi - 0.22), flip=sign > 0)
        _safe_cord(c, "trim", bind, [splint(t, 0.0) for t in samples(0.22, pi - 0.22, 16)], 3.0, Vector)

        # Twin Faceted Sapphire Crystal Wrist-Fins sweeping backward-outward along the dorsal/outer vambrace
        fin_primary = [
            cuff(1.62, 684.0, 5.0),
            cuff(1.68, 636.0, 18.0),
            cuff(1.74, 586.0, 32.0),
            cuff(1.80, 540.0, 40.0),
        ]
        _crystal_shard(
            c,
            bind,
            fin_primary,
            (0.0, 0.25, 0.96),
            [11.0, 14.0, 11.5, 2.0],
            [6.5, 8.0, 6.2, 1.5],
            Vector,
            mat="crystal",
            sides=4,
        )
        fin_secondary = [
            cuff(2.24, 672.0, 4.0),
            cuff(2.30, 626.0, 15.0),
            cuff(2.36, 582.0, 26.0),
            cuff(2.42, 548.0, 31.0),
        ]
        _crystal_shard(
            c,
            bind,
            fin_secondary,
            (0.0, 0.85, 0.52),
            [9.5, 11.5, 9.0, 1.8],
            [5.5, 6.5, 5.0, 1.4],
            Vector,
            mat="crystal",
            sides=4,
        )

        # Sapphire wrist prism brooch
        _prism_gem(c, bind, cuff(pi * 0.5, 616.0, 15.0), (0.0, 1.0, 0.0), 14.5, Vector)

        # 3 overlapping dorsal metacarpal lames (alternating frost-steel & sapphire crystal)
        for i in range(3):
            c.sweep(
                "crystal" if i == 1 else "steel",
                bind,
                [0.0, 0.14, 0.84, 1.0],
                lambda t, v, idx=i: (
                    sign * (690.0 + 30.0 * idx + 40.0 * v + 5.0 * sin(t)),
                    1445.0 + (42.0 - idx * 2.0 + 4.5 * v) * sin(t),
                    -58.0 + (0.94 + v * 0.08) * (44.0 + idx * 6.0) * cos(t),
                ),
                n=12,
                arc=(0.08, pi - 0.08),
                flip=sign > 0,
            )

        # Articulated crystal-trimmed finger knuckle caps bound to exact phalanx bones
        for finger, fx, fz in [("index", 798, -29), ("middle", 796, -53), ("ring", 789, -78), ("pinky", 778, -100)]:
            for i in range(2):
                bone = f"{finger}_0{i + 1}_{side}"
                c.sweep(
                    "crystal" if i == 0 else "trim",
                    bone,
                    [0.0, 5.0, 26.0, 32.0],
                    lambda t, dh, xx=fx, zz=fz, idx=i: (
                        sign * (xx + idx * 32.0 + dh),
                        1449.0 + (21.0 - 2.0 * idx + 2.2 * cos(dh * 0.12)) * sin(t),
                        zz + 13.0 * cos(t),
                    ),
                    n=7,
                    arc=(0.16, pi - 0.16),
                    flip=sign > 0,
                )


# -----------------------------------------------------------------------------
# 4. LEGS — Frosted Silver-Steel Thigh Plates, Crystalline Knee-Shards,
#           Split Alpine Snow-Fur War-Skirt & Ice-Faceted Greaves (y = 220..1040mm)
# -----------------------------------------------------------------------------


def _build_legs(c, h):
    SIDES = h["SIDES"]
    between = h["between"]
    leg = h["leg"]
    lerp = h["lerp"]
    roundel = h["roundel"]
    smooth = h["smooth"]
    HOSE = h["HOSE"]
    hose = h["hose"]
    samples = h["samples"]
    Vector = h["Vector"]

    # Fitted frosted silver-steel pelvis girdle bridging cleanly up to y = 1046mm
    c.rings(
        "steel",
        "pelvis",
        [
            (840.0, 164.0, 110.0, -39.0),
            (878.0, 183.0, 132.0, -38.0),
            (946.0, 179.0, 138.0, -34.0),
            (1006.0, 168.0, 133.0, -30.0),
            (1046.0, 154.0, 115.0, -25.0),
        ],
        n=32,
    )

    for sign, side in SIDES:
        bind = leg(side)

        # Fitted contoured under-hose reaching down to y = 143mm (well below 260mm!)
        hose_ys = [row[0] for row in HOSE if row[0] >= 140]
        c.sweep("steel", bind, hose_ys, lambda t, y: hose(sign, t, y, 1.5), n=22)

        # --- Split Alpine Snow-Fur-Trimmed Valkyrie War-Skirt (zero cross-leg stretch!) ---
        def skirt_bind(p):
            if p.y > 668.0:
                return between("thigh_" + side, "pelvis", smooth(685.0, 978.0, p.y))
            return between("calf_" + side, "thigh_" + side, smooth(240.0, 640.0, p.y))

        for face in (0.0, pi):
            rear = face == pi

            def skirt_panel(t, v):
                # Pointed Valkyrie chevron split tails: sleek mid-thigh in front, regal swept coat-tails behind
                base_hem = 468.0 if rear else 592.0
                chevron = (86.0 if rear else 64.0) * abs(sin(t * 2.1))
                hem_y = base_hem + chevron
                y = lerp(hem_y, 1012.0, v)
                ang = face + sign * (0.09 + t * 1.44)
                flute = 7.0 * cos(t * 14.0 + v * 1.5) * (1.0 - 0.65 * v)
                w = lerp(246.0 if rear else 224.0, 186.0, v) + flute
                d = lerp(176.0 if rear else 160.0, 146.0, v) + flute
                return roundel(ang, y, w, d, -36.0)

            sk_rows = [0.0, 0.08, 0.20, 0.38, 0.58, 0.78, 0.92, 1.0]
            c.sweep("steel", skirt_bind, sk_rows, skirt_panel, n=18, arc=(0.0, 1.0), flip=sign < 0)

            # Lush alpine snow-white wolf-pelt fur trim border along the entire pointed war-skirt hem!
            def fur_hem(t, v):
                p = skirt_panel(t, lerp(0.0, 0.19, v))
                out = Vector((p.x, 0.0, p.z + 36.0)).normalized()
                puff = 12.0 * sin(pi * v) + 5.0 + 3.5 * cos(t * 16.0)
                return p + out * puff + Vector((0.0, -10.0 * (1.0 - v), 0.0))

            c.sweep("fur", skirt_bind, [0.0, 0.28, 0.65, 1.0], fur_hem, n=18, arc=(0.0, 1.0), flip=sign < 0)

            # Gleaming runic-silver trim piping above the fur border & along the front/back split edge
            c.sweep(
                "trim",
                skirt_bind,
                [0.18, 0.24],
                lambda t, v: skirt_panel(t, v) + Vector((skirt_panel(t, v).x, 0.0, skirt_panel(t, v).z + 36.0)).normalized() * 5.0,
                n=18,
                arc=(0.0, 1.0),
                flip=sign < 0,
            )
            _safe_cord(c, "trim", skirt_bind, [skirt_panel(0.0, v) for v in sk_rows], 4.2, Vector)
            # Sapphire crystal accent diamond at the split tail point
            p_tip = skirt_panel(0.18, 0.24)
            n_tip = Vector((p_tip.x, 0.0, p_tip.z + 36.0)).normalized()
            _prism_gem(c, skirt_bind, p_tip + n_tip * 5.0, n_tip, 14.0, Vector)

        # --- Sleek Frosted Silver-Steel Thigh Plates (3 overlapping articulated lames) ---
        a_lo = -0.58 if sign > 0 else -2.58
        a_hi = 2.58 if sign > 0 else 0.58
        for i in range(3):
            def tasset(t, v, idx=i):
                y = 626.0 + idx * 82.0 + v * 144.0 - 34.0 * (max(0.0, cos(t - 0.55 * sign)) ** 4)
                return hose(sign, t, y, 12.0 + 10.0 * (1.0 - v) + 4.0 * cos(5.0 * t))

            c.sweep("crystal" if i == 1 else "steel", bind, [0.0, 0.12, 0.48, 0.86, 1.0], tasset, n=18, arc=(a_lo, a_hi))
            _safe_cord(c, "trim", bind, [tasset(t, 0.0) for t in samples(a_lo, a_hi, 18)], 3.8, Vector)
            for ang in (a_lo + 0.18, a_hi - 0.18, 0.55 * sign):
                c.stud("crystal" if i != 1 else "trim", bind, tasset(ang, 0.18), (sin(ang), 0.0, cos(ang)), 5.8, 1.3, 4)

        # --- Crystalline Knee-Shards (Faceted Sapphire Poleyns & Outer Wing-Fins) ---
        c.stud("steel", bind, (sign * 91.0, 548.0, 26.0), (0.0, 0.0, 1.0), 76.0, 1.15, 10, 38.0)
        _prism_gem(c, bind, (sign * 91.0, 548.0, 68.0), (0.0, 0.0, 1.0), 34.0, Vector)
        # Sharp upward-angled faceted knee-shard crest
        _crystal_shard(
            c,
            bind,
            [
                (sign * 91.0, 506.0, 60.0),
                (sign * 91.0, 550.0, 82.0),
                (sign * 91.0, 594.0, 76.0),
                (sign * 91.0, 628.0, 62.0),
            ],
            (1.0, 0.0, 0.0),
            [16.0, 22.0, 15.0, 2.2],
            [10.0, 14.0, 9.5, 1.6],
            Vector,
            mat="crystal",
            sides=4,
        )
        # Swept lateral crystal knee-wing fin
        _crystal_shard(
            c,
            bind,
            [
                (sign * 150.0, 546.0, -8.0),
                (sign * 174.0, 560.0, -24.0),
                (sign * 190.0, 578.0, -44.0),
            ],
            (0.0, 1.0, 0.0),
            [15.0, 12.0, 2.0],
            [8.0, 6.5, 1.5],
            Vector,
            mat="crystal",
            sides=4,
        )
        # Knee & calf runic-silver straps
        for h_strap in (280.0, 442.0, 548.0):
            c.sweep(
                "trim",
                bind,
                [h_strap - 12.0, h_strap, h_strap + 12.0],
                lambda t, y: hose(sign, t, y + sign * 10.0 * sin(t), 10.0),
                n=20,
            )

        # --- Ice-Faceted Greaves (y = 185..506mm, well below 260mm!) ---
        greave_ys = [185.0, 220.0, 272.0, 336.0, 404.0, 462.0, 504.0]

        def greave_steel(t, y):
            keel = 13.0 * (max(0.0, cos(t)) ** 8)
            facet = 4.5 * cos(6.0 * t)
            return hose(sign, t, y + 24.0 * cos(t) * smooth(395.0, 500.0, y), 9.5 + keel + facet)

        c.sweep("steel", bind, greave_ys, greave_steel, n=20, arc=(-1.92, 1.92))

        def greave_crystal(t, y):
            keel = 18.0 * (max(0.0, cos(t)) ** 6)
            return hose(sign, t, y + 22.0 * cos(t) * smooth(400.0, 500.0, y), 11.5 + keel)

        c.sweep("crystal", bind, greave_ys[1:], greave_crystal, n=12, arc=(-0.78, 0.78))
        _safe_cord(c, "trim", bind, [greave_crystal(0.0, y) for y in greave_ys[1:]], 4.2, Vector)


# -----------------------------------------------------------------------------
# 5. FEET — Glacial Valkyrie Armored Sabatons, Frosted Fur Cuff-Collars,
#           Crystalline Shin Ridges & Sharp Steel Ice-Crampons (y = 0..370mm)
# -----------------------------------------------------------------------------


def _build_feet(c, h):
    SIDES = h["SIDES"]
    between = h["between"]
    lerp = h["lerp"]
    profile = h["profile"]
    smooth = h["smooth"]
    samples = h["samples"]
    Vector = h["Vector"]

    boot_prof = [
        (2.0, 64.0, 160.0, 14.0),
        (15.0, 66.0, 162.0, 14.0),
        (24.0, 63.0, 158.0, 14.0),
        (55.0, 62.0, 152.0, 14.0),
        (80.0, 59.0, 136.0, 1.0),
        (115.0, 58.0, 96.0, -41.0),
        (150.0, 59.0, 75.0, -68.0),
        (203.0, 61.0, 70.0, -71.0),
        (288.0, 71.0, 80.0, -64.0),
        (343.0, 76.0, 88.0, -56.0),
        (370.0, 79.0, 93.0, -53.0),
    ]

    for sign, side in SIDES:
        def bind(p):
            if p.y > 78.0:
                return between("foot_" + side, "calf_" + side, smooth(78.0, 173.0, p.y))
            return between("foot_" + side, "ball_" + side, smooth(19.0, 91.0, p.z))

        def boot(t, y_h, offset=0.0):
            w, depth, z = profile(boot_prof, y_h)
            a, b = sin(t), cos(t)
            shape = 1.0 + 0.12 * (sin(2.0 * t) ** 2) * smooth(140.0, 70.0, y_h)
            heel = 1.0 - 0.16 * max(-b, 0.0) * smooth(140.0, 70.0, y_h)
            # Subtle armored shin keel above the ankle
            keel = 7.0 * (max(0.0, b) ** 6) * smooth(120.0, 220.0, y_h)
            return Vector(
                (
                    sign * 94.0 + a * (w + offset) * shape * heel,
                    y_h - 30.0 * (max(0.0, b) ** 2) * smooth(24.0, 80.0, y_h) * smooth(155.0, 80.0, y_h),
                    z + b * (depth + offset + keel) * shape,
                )
            )

        # Closed steel armored outsole (y = 2..24mm)
        c.sweep("steel", bind, [2.0, 6.0, 14.0, 20.0, 25.0], lambda t, y_h: boot(t, y_h, 3.5), n=24)
        base = len(c.points) - 24 * 5
        c.face(
            "steel",
            tuple(reversed(range(base, base + 24))),
            [(sin(tau * j / 24.0) * 0.2, cos(tau * j / 24.0) * 0.5) for j in reversed(range(24))],
        )

        # Main frosted silver-steel armored sabaton shaft (y = 18..336mm)
        c.sweep("steel", bind, [18.0, 32.0, 56.0, 78.0, 102.0, 134.0, 174.0, 224.0, 276.0, 316.0, 338.0], boot, n=24)

        # Lush Alpine Snow-Fur Cuff-Collar crowning the boot top (strictly within y = 290..368mm <= 370mm)
        def fur_cuff(t, v):
            y_h = lerp(288.0, 358.0, v) + 7.5 * cos(t) * (0.4 + 0.6 * v)
            puff = 16.5 * sin(pi * (0.15 + 0.72 * v)) + 5.0 * cos(9.0 * t)
            return boot(t, y_h, puff)

        c.sweep("fur", bind, [0.0, 0.22, 0.52, 0.80, 1.0], fur_cuff, n=24)

        # Gleaming Runic-Silver Ankle & Cuff Straps + Sapphire Buckle Brooches
        for level in (148.0, 286.0):
            def strap(t, y_h):
                return boot(t, y_h + cos(t) * 9.0, 8.5)

            c.sweep("steel", bind, [level - 18.0, level - 12.0, level + 12.0, level + 18.0], strap, n=24)
            c.sweep(
                "trim",
                bind,
                [level - 10.0, level, level + 10.0],
                lambda t, y_h: strap(t, y_h) + Vector((3.0 * sin(t), 0.0, 3.0 * cos(t))),
                n=24,
            )
            _prism_gem(c, bind, strap(sign * 0.78, level), (sign * 0.68, 0.0, 0.73), 12.5, Vector)

        # 5 Articulated Overlapping Sabaton Instep Lames (alternating frost-steel & sapphire crystal)
        for i in range(5):
            def sabaton_lame(t, v, idx=i):
                z = 176.0 - 38.0 * idx - 50.0 * v
                x = 71.0 - 26.0 * smooth(132.0, 178.0, z)
                top = 40.0 + 94.0 * smooth(180.0, -20.0, z)
                return (sign * 94.0 + x * sin(t), 22.0 + (top + 10.5 * (1.0 - v)) * cos(t), z)

            c.sweep("crystal" if i % 2 == 1 else "steel", bind, [0.0, 0.12, 0.56, 1.0], sabaton_lame, n=14, arc=(-1.55, 1.55))
            _safe_cord(c, "trim", bind, [sabaton_lame(t, 0.0) for t in samples(-1.55, 1.55, 14)], 3.6, Vector)
            for t_stud in (-1.18, 1.18):
                c.stud("crystal" if i % 2 == 0 else "trim", bind, sabaton_lame(t_stud, 0.28), (sin(t_stud), cos(t_stud), 0.0), 4.8, 1.25, 4)

        # Prominent Crystalline Shin Ridge blade running up the front of the boot (y = 128..360mm)
        shin_pts = [
            boot(0.0, 128.0, 10.0),
            boot(0.0, 186.0, 18.0),
            boot(0.0, 254.0, 22.0),
            boot(0.0, 318.0, 24.0),
            boot(0.0, 358.0, 14.0),
        ]
        _crystal_shard(
            c,
            bind,
            shin_pts,
            (1.0, 0.0, 0.0),
            [11.0, 14.5, 15.0, 11.5, 2.0],
            [8.5, 11.0, 11.5, 8.5, 1.6],
            Vector,
            mat="crystal",
            sides=4,
        )
        _safe_cord(c, "trim", bind, [boot(0.0, y_h, 9.0) for y_h in (128.0, 188.0, 258.0, 324.0)], 3.5, Vector)

        # Sharp Pointed Armored Toe-Cap & Forefoot Steel Ice-Crampon Teeth
        _crystal_shard(
            c,
            bind,
            [
                (sign * 94.0, 42.0, 148.0),
                (sign * 94.0, 29.0, 174.0),
                (sign * 94.0, 16.0, 196.0),
            ],
            (1.0, 0.0, 0.0),
            [24.0, 15.0, 2.4],
            [14.0, 9.5, 1.8],
            Vector,
            mat="steel",
            sides=4,
        )
        # 4 sharp steel ice-crampon claws gripping along the forefoot sole edge
        for lat_s in (-1.0, 1.0):
            # Front-oblique crampon claw
            _crystal_shard(
                c,
                bind,
                [
                    (sign * 94.0 + lat_s * 34.0, 19.0, 144.0),
                    (sign * 94.0 + lat_s * 48.0, 12.0, 164.0),
                    (sign * 94.0 + lat_s * 54.0, 4.0, 178.0),
                ],
                (0.0, 1.0, 0.0),
                [7.0, 5.2, 1.4],
                [5.5, 4.2, 1.2],
                Vector,
                mat="steel",
                sides=4,
            )
            # Mid-sole lateral crampon cleat
            _crystal_shard(
                c,
                bind,
                [
                    (sign * 94.0 + lat_s * 56.0, 20.0, 88.0),
                    (sign * 94.0 + lat_s * 72.0, 12.0, 94.0),
                    (sign * 94.0 + lat_s * 80.0, 4.0, 98.0),
                ],
                (0.0, 1.0, 0.0),
                [7.5, 5.5, 1.4],
                [6.0, 4.4, 1.2],
                Vector,
                mat="steel",
                sides=4,
            )

        # Twin Sharp Steel Heel-Spur Ice-Crampon Ridges projecting cleanly behind the heel
        _crystal_shard(
            c,
            bind,
            [
                (sign * 94.0, 24.0, -132.0),
                (sign * 94.0, 20.0, -158.0),
                (sign * 94.0, 12.0, -178.0),
            ],
            (0.0, 1.0, 0.0),
            [11.0, 8.5, 1.8],
            [8.0, 6.2, 1.4],
            Vector,
            mat="steel",
            sides=4,
        )
        _crystal_shard(
            c,
            bind,
            [
                (sign * 94.0, 52.0, -130.0),
                (sign * 94.0, 56.0, -154.0),
                (sign * 94.0, 62.0, -172.0),
            ],
            (0.0, 1.0, 0.0),
            [8.5, 6.8, 1.6],
            [5.8, 4.5, 1.3],
            Vector,
            mat="trim",
            sides=4,
        )


def build_pieces(Cut, materials: dict, glove_pat, helpers: dict) -> dict[str, object]:
    """Build and return all 5 Glacier Valkyrie armor Cut objects."""
    _ = materials  # Materials are resolved by Cut.finish() using keys crystal/steel/fur/trim
    head_cut = Cut()
    _build_head(head_cut, helpers)

    chest_cut = Cut()
    _build_chest(chest_cut, helpers)

    hands_cut = Cut()
    _build_hands(hands_cut, glove_pat, helpers)

    legs_cut = Cut()
    _build_legs(legs_cut, helpers)

    feet_cut = Cut()
    _build_feet(feet_cut, helpers)

    return {
        "head": head_cut,
        "chest": chest_cut,
        "hands": hands_cut,
        "legs": legs_cut,
        "feet": feet_cut,
    }
