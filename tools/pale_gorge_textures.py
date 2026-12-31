"""Generate 1024x1024 tileable PBR textures for The Pale Gorge + 2048x1024 painted alpine sky.

Run:
    python tools/pale_gorge_textures.py

Outputs:
    assets/world/pale_gorge/
        snow_ice_{albedo,normal,orm}.png
        glacier_wall_{albedo,normal,orm}.png
        chasm_rock_{albedo,normal,orm}.png
        monolith_{albedo,normal,orm}.png
        ice_scratches.png
    assets/world/skies/pale_gorge.png  (with PNG `sun_direction` metadata)

Deterministic offline authoring (NumPy + Pillow only). Original artwork for Blood Champions.
"""
from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, PngImagePlugin

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "assets" / "world" / "pale_gorge"
SKY_PATH = ROOT / "assets" / "world" / "skies" / "pale_gorge.png"

SIZE = 1024
SKY_W, SKY_H = 2048, 1024

# Sun placement in the painted alpine sky (degrees):
# azimuth 0 = Godot -Z, increasing toward +X; elevation 42 deg gives stark alpine light.
SUN_AZ_DEG = 36.0
SUN_ALT_DEG = 42.0


def sat(x):
    return np.clip(x, 0.0, 1.0)


def smooth(t):
    t = sat(t)
    return t * t * (3.0 - 2.0 * t)


def smoothstep(a: float, b: float, x):
    return smooth((x - a) / (b - a))


def mix(a, b, t):
    t = np.asarray(t, dtype=np.float32)
    if t.ndim == 2 and np.asarray(a).ndim != 2:
        t = t[..., None]
    elif t.ndim == 2 and np.asarray(b).ndim == 3:
        t = t[..., None]
    elif t.ndim == 2 and np.asarray(a).ndim == 3:
        t = t[..., None]
    return a + (b - a) * t


def rgb_hex(h: str) -> np.ndarray:
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255.0


def stretch(a: np.ndarray, lo: float = 1.0, hi: float = 99.0) -> np.ndarray:
    l, h = np.percentile(a, [lo, hi])
    if h <= l:
        return np.zeros_like(a, dtype=np.float32)
    return np.clip((a - l) / (h - l), 0.0, 1.0).astype(np.float32)


def dither_u8(arr: np.ndarray, seed: int) -> np.ndarray:
    rng = np.random.Generator(np.random.PCG64(seed))
    noise = (rng.random(arr.shape[:2], dtype=np.float32) - 0.5)
    if arr.ndim == 3:
        noise = noise[..., None]
    return np.clip(arr * 255.0 + 0.5 + noise * 0.75, 0.0, 255.0).astype(np.uint8)


def save_rgb(path: Path, arr: np.ndarray, seed: int = 101) -> None:
    Image.fromarray(dither_u8(arr, seed), mode="RGB").save(path)


def value_noise(w: int, h: int, fx: int, fy: int, seed: int) -> np.ndarray:
    """Strictly periodic 2D tileable value noise on an (fx, fy) lattice."""
    fx = max(1, int(fx))
    fy = max(1, int(fy))
    rng = np.random.Generator(np.random.PCG64(seed))
    lat = rng.random((fy, fx), dtype=np.float32)
    xs = (np.arange(w, dtype=np.float32) + 0.5) * (fx / w)
    ys = (np.arange(h, dtype=np.float32) + 0.5) * (fy / h)
    x0 = np.floor(xs).astype(np.int32)
    y0 = np.floor(ys).astype(np.int32)
    tx = smooth(xs - x0)
    ty = smooth(ys - y0)[:, None]
    ix0, ix1 = x0 % fx, (x0 + 1) % fx
    iy0, iy1 = y0 % fy, (y0 + 1) % fy
    r0, r1 = lat[iy0], lat[iy1]
    top = r0[:, ix0] + (r0[:, ix1] - r0[:, ix0]) * tx
    bot = r1[:, ix0] + (r1[:, ix1] - r1[:, ix0]) * tx
    return (top + (bot - top) * ty).astype(np.float32)


def fbm(n: int, fx: int, fy: int, seed: int, octaves: int = 5, persistence: float = 0.52,
        ridge: bool = False) -> np.ndarray:
    out = np.zeros((n, n), dtype=np.float32)
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        v = value_noise(n, n, fx * (1 << o), fy * (1 << o), seed + o * 7919)
        if ridge:
            v = 1.0 - np.abs(v * 2.0 - 1.0)
            v = v * v
        out += amp * v
        norm += amp
        amp *= persistence
    return out / norm


def sample_periodic(field: np.ndarray, u: np.ndarray, v: np.ndarray) -> np.ndarray:
    """Bilinear sample of a periodic 2D field at normalized [0, 1) coords."""
    h, w = field.shape
    x = (u % 1.0) * w - 0.5
    y = (v % 1.0) * h - 0.5
    x0 = np.floor(x).astype(np.int32)
    y0 = np.floor(y).astype(np.int32)
    tx = (x - x0).astype(np.float32)
    ty = (y - y0).astype(np.float32)
    ix0, ix1 = x0 % w, (x0 + 1) % w
    iy0, iy1 = y0 % h, (y0 + 1) % h
    top = field[iy0, ix0] * (1.0 - tx) + field[iy0, ix1] * tx
    bot = field[iy1, ix0] * (1.0 - tx) + field[iy1, ix1] * tx
    return (top * (1.0 - ty) + bot * ty).astype(np.float32)


def voronoi_periodic(n: int, cells_x: int, cells_y: int, seed: int,
                     warp_x: np.ndarray | None = None, warp_y: np.ndarray | None = None,
                     jitter: float = 0.82):
    """Periodic Voronoi returning (f1, edge=f2-f1, cell_hash, cell_dx, cell_dy)."""
    rng = np.random.Generator(np.random.PCG64(seed))
    margin = (1.0 - jitter) * 0.5
    pts = rng.uniform(margin, 1.0 - margin, (cells_y, cells_x, 2)).astype(np.float32)
    hashes = rng.random((cells_y, cells_x), dtype=np.float32)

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

    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx = ix + dx
            cy = iy + dy
            mx = cx % cells_x
            my = cy % cells_y
            px = cx + pts[my, mx, 0]
            py = cy + pts[my, mx, 1]
            vx = px - gx
            vy = py - gy
            d = np.hypot(vx, vy)
            closer = d < d1
            second = (~closer) & (d < d2)
            d2 = np.where(closer, d1, np.where(second, d, d2))
            d1 = np.where(closer, d, d1)
            best_h = np.where(closer, hashes[my, mx], best_h)
            best_dx = np.where(closer, vx, best_dx)
            best_dy = np.where(closer, vy, best_dy)

    return d1, (d2 - d1), best_h, best_dx, best_dy


def normal_from_height(height: np.ndarray, strength: float = 1.0) -> np.ndarray:
    """OpenGL tangent-space normal map (+Y up, periodic wrap)."""
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5
    dy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 0.5
    # Second wider tap adds cleaner macro bevel response without ringing.
    dx2 = (np.roll(height, -2, axis=1) - np.roll(height, 2, axis=1)) * 0.25
    dy2 = (np.roll(height, -2, axis=0) - np.roll(height, 2, axis=0)) * 0.25
    gx = (dx * 0.72 + dx2 * 0.28) * strength
    gy = (dy * 0.72 + dy2 * 0.28) * strength
    nx = -gx
    ny = gy
    nz = np.ones_like(height, dtype=np.float32)
    inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    out = np.empty(height.shape + (3,), dtype=np.float32)
    out[..., 0] = nx * inv * 0.5 + 0.5
    out[..., 1] = ny * inv * 0.5 + 0.5
    out[..., 2] = nz * inv * 0.5 + 0.5
    return out


def assert_seamless(arr: np.ndarray, label: str, max_ratio: float = 1.4) -> None:
    """Verify horizontal and vertical wrap seams are within normal interior row/col gradients."""
    a = arr.astype(np.float32)
    col_steps = np.mean(np.abs(a[:, 1:] - a[:, :-1]), axis=(0, 2) if a.ndim == 3 else 0)
    row_steps = np.mean(np.abs(a[1:, :] - a[:-1, :]), axis=(1, 2) if a.ndim == 3 else 1)
    seam_x = float(np.mean(np.abs(a[:, 0] - a[:, -1])))
    seam_y = float(np.mean(np.abs(a[0, :] - a[-1, :])))
    ref_x = float(np.percentile(col_steps, 98)) + 1e-4
    ref_y = float(np.percentile(row_steps, 98)) + 1e-4
    if seam_x > ref_x * max_ratio or seam_y > ref_y * max_ratio:
        raise AssertionError(
            f"Tile seam detected in {label}: seam_x={seam_x:.4f} (p98 {ref_x:.4f}), "
            f"seam_y={seam_y:.4f} (p98 {ref_y:.4f})"
        )


# ---------------------------------------------------------------------------
# 1. Snow-Crust over Fractured Glacial Ice (Floor)
# ---------------------------------------------------------------------------
def build_snow_ice() -> None:
    n = SIZE
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Wind-scoured diagonal sastrugi waves (periodic along (u+v) and (u-v)).
    warp1 = (fbm(n, 4, 4, 1101, octaves=4) - 0.5) * 0.14
    warp2 = (fbm(n, 6, 6, 1102, octaves=4) - 0.5) * 0.08
    # Wind flows diagonally (+1, +1) -> crests perpendicular along (u - v).
    diag_cross = (u - v + warp1) % 1.0
    diag_along = (u + v + warp2) % 1.0
    dune_field = fbm(n, 5, 10, 1105, octaves=5, persistence=0.54)
    sastrugi = sample_periodic(dune_field, diag_along, diag_cross)
    # Sharpen leeward snow lips slightly for crisp alpine wind-scour read.
    ridge_wave = 0.5 + 0.5 * np.sin((diag_cross * 6.0 + sastrugi * 1.45) * math.tau)
    sastrugi_h = sat(0.58 * sastrugi + 0.24 * (ridge_wave ** 1.35)
                     + 0.18 * fbm(n, 16, 16, 1110, octaves=4))

    # Scoured troughs reveal fractured pale glacial ice underneath.
    scour_mask = smoothstep(0.32, 0.52, 1.0 - sastrugi_h)
    scour_mask *= smoothstep(0.28, 0.72, fbm(n, 3, 3, 1117, octaves=4))

    # Underlying glacial ice fracture network (subtle crisp pale-blue veins).
    w_x = (fbm(n, 5, 5, 1121, octaves=3) - 0.5) * 0.07
    w_y = (fbm(n, 5, 5, 1122, octaves=3) - 0.5) * 0.07
    _, edge1, cell1, _, _ = voronoi_periodic(n, 7, 7, 1125, w_x, w_y)
    _, edge2, _, _, _ = voronoi_periodic(n, 14, 14, 1129, w_x * 0.6, w_y * 0.6)
    ice_cracks = sat(np.exp(-edge1 * 28.0) * 0.78 + np.exp(-edge2 * 34.0) * 0.42)

    # Fine powdery crystalline snow sparkle grain.
    snow_grain = fbm(n, 48, 48, 1135, octaves=3, persistence=0.55)
    sparkle = smoothstep(0.76, 0.96, value_noise(n, n, 256, 256, 1141))

    # High-albedo palette (#dcecf7..#f4f9fd) so dark enemies & blood/fire procs POP!
    snow_crest = rgb_hex("f4f9fd")
    snow_body = rgb_hex("e5f1fa")
    snow_trough = rgb_hex("d8eaf6")
    ice_pale = rgb_hex("b9dff4")
    ice_deep = rgb_hex("89c5e8")

    albedo = mix(snow_trough, snow_body, smoothstep(0.22, 0.65, sastrugi_h))
    albedo = mix(albedo, snow_crest, smoothstep(0.60, 0.92, sastrugi_h))
    albedo = mix(albedo, snow_crest, sparkle * 0.25 * (1.0 - scour_mask))

    # Blend exposed pale glacier ice in scoured pockets.
    ice_col = mix(ice_pale, rgb_hex("d6eefb"), cell1 * 0.55)
    ice_col = mix(ice_col, ice_deep, ice_cracks * 0.62)
    albedo = mix(albedo, ice_col, scour_mask * 0.86)
    # Very delicate hairline frost-cracks visible even under thin snow crust.
    albedo = mix(albedo, rgb_hex("c6e2f5"), ice_cracks * (1.0 - scour_mask) * 0.16)

    # Composite height field for crisp wind-carved normal map.
    height = (
        sastrugi_h * 0.68
        + snow_grain * 0.12 * (1.0 - scour_mask * 0.65)
        - scour_mask * 0.22
        - ice_cracks * (0.14 * scour_mask + 0.03)
    )
    normal = normal_from_height(height, strength=7.5)

    # ORM: R=AO (keep very clean & bright!), G=Roughness, B=Metallic
    ao = sat(0.86 + 0.14 * sastrugi_h - ice_cracks * 0.10 * scour_mask)
    rough = mix(
        sat(0.70 + 0.16 * snow_grain - 0.10 * smoothstep(0.65, 0.95, sastrugi_h)),
        sat(0.18 + 0.14 * cell1 + 0.12 * ice_cracks),
        scour_mask * 0.88,
    )
    metal = np.zeros((n, n), dtype=np.float32)
    orm = np.dstack((ao, rough, metal))

    assert_seamless(albedo, "snow_ice_albedo")
    assert_seamless(normal, "snow_ice_normal")
    assert_seamless(orm, "snow_ice_orm")
    save_rgb(OUT_DIR / "snow_ice_albedo.png", albedo, 1150)
    save_rgb(OUT_DIR / "snow_ice_normal.png", normal, 1151)
    save_rgb(OUT_DIR / "snow_ice_orm.png", orm, 1152)


# ---------------------------------------------------------------------------
# 2. Striated Sapphire Glacier Cliff Wall Ice
# ---------------------------------------------------------------------------
def build_glacier_wall() -> None:
    n = SIZE
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Sweeping sheared glacial compression strata (annual compressed ice & firn bands).
    warp_v = (fbm(n, 3, 3, 2101, octaves=4, persistence=0.55) - 0.5) * 0.18
    warp_u = (fbm(n, 4, 4, 2102, octaves=4, persistence=0.55) - 0.5) * 0.10
    v_band = (v + warp_v) % 1.0
    u_band = (u + warp_u) % 1.0

    # Multi-frequency stratified ice layers sampled through sheared coordinates.
    strata_base = sample_periodic(fbm(n, 2, 18, 2105, octaves=5, persistence=0.56), u_band, v_band)
    strata_fine = sample_periodic(fbm(n, 3, 44, 2107, octaves=4, persistence=0.58), u_band, v_band)
    strata_ridge = sample_periodic(fbm(n, 3, 24, 2109, octaves=4, persistence=0.52, ridge=True), u_band, v_band)

    # Large irregular conchoidal/serac fracture blocks (heavily domain-warped -> natural ice cleavage!).
    wx = (fbm(n, 4, 4, 2111, octaves=4) - 0.5) * 0.16
    wy = (fbm(n, 4, 4, 2112, octaves=4) - 0.5) * 0.16
    _, edge_big, hash_big, bdx, bdy = voronoi_periodic(n, 4, 7, 2115, wx, wy, jitter=0.92)
    _, edge_sec, hash_sec, sdx, sdy = voronoi_periodic(n, 9, 14, 2119, wx * 0.65, wy * 0.65, jitter=0.88)

    # Broad stepped cleavage planes & translucent depth clouds.
    depth_cloud = fbm(n, 4, 4, 2123, octaves=5, persistence=0.54)
    ang = hash_big * math.tau
    cleave_tilt = sat(0.5 + 0.55 * (bdx * np.cos(ang) + bdy * np.sin(ang)))
    cleave_step = sat(0.35 * hash_big + 0.35 * cleave_tilt + 0.30 * hash_sec)

    # Razor-thin internal ice fractures (sharp, NOT puffy outlines).
    crack_major = np.exp(-edge_big * 58.0)
    crack_minor = np.exp(-edge_sec * 64.0) * 0.62
    fractures = sat(crack_major + crack_minor)
    # Faint pale catchlight on one side of major vertical cleavage lips.
    lip_highlight = smoothstep(0.012, 0.032, edge_big) * (1.0 - smoothstep(0.032, 0.068, edge_big)) * smoothstep(0.35, 0.75, cleave_tilt)

    # Compressed white-frost firn bands & wind-whipped snow ledges along strata shelves.
    frost_band = smoothstep(0.64, 0.86, strata_base * 0.55 + strata_ridge * 0.45)
    frost_vein = smoothstep(0.72, 0.92, strata_fine) * smoothstep(0.42, 0.78, strata_base)

    # Deep glacial sapphire -> luminous cerulean -> pale arctic turquoise -> crisp frost.
    abyss_blue = rgb_hex("144675")
    sapphire = rgb_hex("236ca6")
    cerulean = rgb_hex("4ca1d4")
    glacial_cyan = rgb_hex("89d5f2")
    frost_white = rgb_hex("dff4fd")

    albedo = mix(abyss_blue, sapphire, smoothstep(0.18, 0.72, depth_cloud * 0.6 + strata_base * 0.4))
    albedo = mix(albedo, cerulean, smoothstep(0.30, 0.80, cleave_step * 0.55 + strata_base * 0.45))
    albedo = mix(albedo, glacial_cyan, smoothstep(0.48, 0.88, strata_ridge * 0.6 + cleave_tilt * 0.4))
    # Deep dark cobalt inside sharp stress fractures, crisp cyan glint on broken lip.
    albedo = mix(albedo, rgb_hex("0e3259"), sat(crack_major * 0.78 + crack_minor * 0.45))
    albedo = mix(albedo, rgb_hex("bfeafb"), lip_highlight * 0.48)
    # Horizontal glacier compression frost bands.
    albedo = mix(albedo, frost_white, sat(frost_band * 0.62 + frost_vein * 0.45))

    height = (
        strata_base * 0.28
        + strata_ridge * 0.24
        + cleave_step * 0.32
        + strata_fine * 0.12
        + frost_band * 0.08
        - crack_major * 0.28
        - crack_minor * 0.12
    )
    normal = normal_from_height(height, strength=14.0)

    ao = sat(0.96 - crack_major * 0.45 - crack_minor * 0.22 - (1.0 - strata_base) * 0.12)
    rough = sat(0.12 + 0.18 * (1.0 - cleave_tilt) + frost_band * 0.54 + frost_vein * 0.25)
    metal = sat(0.05 * (1.0 - frost_band) * (1.0 - fractures))
    orm = np.dstack((ao, rough, metal))

    assert_seamless(albedo, "glacier_wall_albedo")
    assert_seamless(normal, "glacier_wall_normal")
    assert_seamless(orm, "glacier_wall_orm")
    save_rgb(OUT_DIR / "glacier_wall_albedo.png", albedo, 2150)
    save_rgb(OUT_DIR / "glacier_wall_normal.png", normal, 2151)
    save_rgb(OUT_DIR / "glacier_wall_orm.png", orm, 2152)


# ---------------------------------------------------------------------------
# 3. Dark Jagged Slate-Basalt Bedrock Streaked with Wind-Driven Rime Frost
# ---------------------------------------------------------------------------
def build_chasm_rock() -> None:
    n = SIZE
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Stratified angular alpine slate-basalt beds (gently undulating periodic rock shelves).
    shear_u = (u + (fbm(n, 4, 4, 3101, octaves=4) - 0.5) * 0.16) % 1.0
    shear_v = (v + 0.055 * np.sin(u * math.tau) + (fbm(n, 4, 4, 3102, octaves=4) - 0.5) * 0.14) % 1.0

    slate_macro = sample_periodic(fbm(n, 4, 14, 3105, octaves=5, persistence=0.56, ridge=True), shear_u, shear_v)
    slate_steps = sample_periodic(fbm(n, 7, 26, 3107, octaves=5, persistence=0.58, ridge=True), shear_u, shear_v)
    rock_blocks = fbm(n, 6, 8, 3111, octaves=5, persistence=0.54)
    micro_grit = fbm(n, 36, 36, 3117, octaves=4, persistence=0.60)

    # Heavily warped sparse tectonic joint fissures (jagged mountain cracks, not polygonal tiles!).
    wx = (fbm(n, 5, 5, 3120, octaves=4) - 0.5) * 0.22
    wy = (fbm(n, 5, 5, 3121, octaves=4) - 0.5) * 0.22
    _, edge_joint, hash_joint, _, _ = voronoi_periodic(n, 4, 5, 3123, wx, wy, jitter=0.92)
    joint_crack = np.exp(-edge_joint * 42.0) * smoothstep(0.25, 0.72, rock_blocks)

    # Sculpted jagged cliff heightfield.
    height_raw = (
        slate_macro * 0.44
        + slate_steps * 0.28
        + rock_blocks * 0.18
        + micro_grit * 0.10
        + hash_joint * 0.08
        - joint_crack * 0.34
    )

    # Directional wind-blown rime frost catches ONLY on broad upward rock ledges & streaks.
    ledge_up = np.roll(height_raw, 4, axis=0) - np.roll(height_raw, -4, axis=0)
    wind_drift = sample_periodic(
        fbm(n, 10, 4, 3130, octaves=4, persistence=0.55),
        (u + 0.07 * np.sin(v * math.tau)) % 1.0,
        v,
    )
    rime_mask = smoothstep(0.025, 0.135, ledge_up + (wind_drift - 0.56) * 0.16)
    rime_mask *= smoothstep(0.32, 0.75, wind_drift)
    # Also pack fine snow/frost into broad horizontal shelf hollows.
    rime_mask = sat(rime_mask * 0.92 + smoothstep(0.70, 0.92, slate_macro * wind_drift * 1.35) * 0.42)

    basalt_abyss = rgb_hex("171e29")
    basalt_dark = rgb_hex("232c3b")
    slate_mid = rgb_hex("364255")
    slate_edge = rgb_hex("4e5d73")
    rime_shadow = rgb_hex("a9cde6")
    rime_bright = rgb_hex("e6f4fc")

    albedo = mix(basalt_dark, slate_mid, smoothstep(0.22, 0.78, slate_macro * 0.62 + rock_blocks * 0.38))
    albedo = mix(albedo, slate_edge, smoothstep(0.55, 0.92, slate_steps * 0.7 + micro_grit * 0.3))
    albedo = mix(albedo, basalt_abyss, sat(joint_crack * 0.85 + smoothstep(0.52, 0.18, slate_macro) * 0.45))
    rime_col = mix(rime_shadow, rime_bright, smoothstep(0.30, 0.80, wind_drift * 0.65 + slate_steps * 0.35))
    albedo = mix(albedo, rime_col, rime_mask * 0.86)

    normal = normal_from_height(height_raw + rime_mask * 0.05, strength=16.5)

    ao = sat(0.92 - joint_crack * 0.52 - (1.0 - slate_macro) * 0.24 + rime_mask * 0.12)
    rough = mix(sat(0.74 + 0.18 * micro_grit - 0.08 * slate_steps), sat(0.58 + 0.16 * wind_drift), rime_mask)
    metal = np.full((n, n), 0.03, dtype=np.float32) * (1.0 - rime_mask)
    orm = np.dstack((ao, rough, metal))

    assert_seamless(albedo, "chasm_rock_albedo")
    assert_seamless(normal, "chasm_rock_normal")
    assert_seamless(orm, "chasm_rock_orm")
    save_rgb(OUT_DIR / "chasm_rock_albedo.png", albedo, 3150)
    save_rgb(OUT_DIR / "chasm_rock_normal.png", normal, 3151)
    save_rgb(OUT_DIR / "chasm_rock_orm.png", orm, 3152)


# ---------------------------------------------------------------------------
# 4. Sculpted Crystalline Blue-White Glacier Monolith Surface
# ---------------------------------------------------------------------------
def build_monolith() -> None:
    n = SIZE
    ys, xs = np.mgrid[:n, :n].astype(np.float32)
    u = (xs + 0.5) / n
    v = (ys + 0.5) / n

    # Elongated vertical/chiseled crystal growth prisms + internal translucent depth.
    wx = (fbm(n, 4, 4, 4101, octaves=4) - 0.5) * 0.085
    wy = (fbm(n, 4, 4, 4102, octaves=4) - 0.5) * 0.11
    # Vertically stretched anisotropic crystal cleavage facets (NOT square tiles!).
    _, edge1, hash1, dx1, dy1 = voronoi_periodic(n, 6, 3, 4105, wx, wy, jitter=0.80)
    _, edge2, hash2, dx2, dy2 = voronoi_periodic(n, 13, 6, 4109, wx * 0.55, wy * 0.55, jitter=0.84)

    # Sweeping vertical prismatic striation ridges along crystal faces (strictly periodic).
    striation = sample_periodic(
        fbm(n, 28, 4, 4113, octaves=4, persistence=0.52, ridge=True),
        (u + 0.045 * np.sin(v * math.tau)) % 1.0,
        v,
    )
    internal_cloud = fbm(n, 5, 3, 4115, octaves=5, persistence=0.54)
    frost_flurry = fbm(n, 12, 8, 4118, octaves=4, persistence=0.55)

    # Flat angled crystal planes giving bold tonal jumps between adjacent glacier facets!
    ang1 = hash1 * math.tau
    facet1 = sat(0.5 + 0.65 * (dx1 * np.cos(ang1) + dy1 * np.sin(ang1)))
    ang2 = hash2 * math.tau
    facet2 = sat(0.5 + 0.45 * (dx2 * np.cos(ang2) + dy2 * np.sin(ang2)))
    facet_tone = sat(0.42 * hash1 + 0.38 * facet1 + 0.20 * facet2)

    # Razor-sharp carved crystalline fissures (thin deep sapphire rifts, zero puffy bands!).
    fissure1 = np.exp(-edge1 * 56.0)
    fissure2 = np.exp(-edge2 * 68.0) * 0.65
    fissures = sat(fissure1 + fissure2)

    # Subtle icy catchlight along one sharp broken crystal facet edge.
    sharp_lip = smoothstep(0.010, 0.028, edge1) * (1.0 - smoothstep(0.028, 0.056, edge1)) * smoothstep(0.42, 0.85, facet1)

    deep_sapphire = rgb_hex("134d82")
    cobalt_ice = rgb_hex("287bb8")
    crystal_azure = rgb_hex("66c0eb")
    ice_white = rgb_hex("e4f6fe")

    albedo = mix(cobalt_ice, crystal_azure, smoothstep(0.18, 0.78, facet_tone * 0.65 + internal_cloud * 0.35))
    albedo = mix(albedo, deep_sapphire, smoothstep(0.68, 0.20, internal_cloud * 0.6 + hash1 * 0.4) * 0.55)
    # Frosty white trapped-air crystal clouds & subtle prismatic sheen.
    frost_veil = smoothstep(0.56, 0.88, internal_cloud * 0.55 + frost_flurry * 0.45)
    albedo = mix(albedo, ice_white, sat(frost_veil * 0.55 + striation * 0.22 + sharp_lip * 0.52))
    # Deep carved sapphire fissures with bright hairline crystal core.
    albedo = mix(albedo, rgb_hex("0e3964"), sat(fissure1 * 0.82 + fissure2 * 0.48))
    albedo = mix(albedo, rgb_hex("ccf2ff"), np.exp(-edge1 * 120.0) * 0.40)

    height = (
        facet1 * 0.48
        + facet2 * 0.20
        + striation * 0.16
        + internal_cloud * 0.12
        - fissure1 * 0.34
        - fissure2 * 0.14
    )
    normal = normal_from_height(height, strength=14.5)

    # R=AO (carved fissures darkened cleanly so damage_ratio ignites exact crystal fracture lines!), G=Rough, B=Metal
    ao = sat(0.98 - fissure1 * 0.62 - fissure2 * 0.28 - (1.0 - facet_tone) * 0.08)
    rough = sat(0.08 + 0.14 * (1.0 - facet1) + frost_veil * 0.34 + striation * 0.10 + fissures * 0.20)
    metal = sat(0.08 * (1.0 - frost_veil) * (1.0 - fissures))
    orm = np.dstack((ao, rough, metal))

    assert_seamless(albedo, "monolith_albedo")
    assert_seamless(normal, "monolith_normal")
    assert_seamless(orm, "monolith_orm")
    save_rgb(OUT_DIR / "monolith_albedo.png", albedo, 4150)
    save_rgb(OUT_DIR / "monolith_normal.png", normal, 4151)
    save_rgb(OUT_DIR / "monolith_orm.png", orm, 4152)


# ---------------------------------------------------------------------------
# 5. Ice Scratches, Internal Cracks & Frost Glint Mask (Sheer Ice Patches)
# ---------------------------------------------------------------------------
def build_ice_scratches() -> None:
    """RGB mask for sheer ice patches:
      R = etched skate-scratches & directional ice scoring
      G = deep branching internal fracture crack filaments
      B = crystalline frost-glint sparkles + granular hoarfrost edge noise
    """
    n = SIZE
    rng = np.random.Generator(np.random.PCG64(5101))

    # --- R channel: 2x supersampled periodic skate-scratches & sweeping gouges ---
    hi = n * 2
    canvas = Image.new("L", (hi, hi), 0)
    draw = ImageDraw.Draw(canvas)

    def draw_periodic_arc(x0: float, y0: float, ang: float, length: float,
                          curve: float, width: int, intensity: int) -> None:
        steps = 14
        pts = []
        cx, cy = x0, y0
        cur_a = ang
        ds = length / steps
        for _ in range(steps + 1):
            pts.append((cx, cy))
            cx += math.cos(cur_a) * ds
            cy += math.sin(cur_a) * ds
            cur_a += curve / steps
        # Draw across 3x3 periodic wraps so strokes tile with zero seam!
        for ox in (-hi, 0, hi):
            for oy in (-hi, 0, hi):
                shifted = [(px + ox, py + oy) for px, py in pts]
                if any(-40 <= px <= hi + 40 and -40 <= py <= hi + 40 for px, py in shifted):
                    draw.line(shifted, fill=intensity, width=width, joint="curve")

    # Sweeping long skate arcs + crisp short carving gouges.
    for _ in range(180):
        x0 = float(rng.uniform(0, hi))
        y0 = float(rng.uniform(0, hi))
        ang = float(rng.uniform(0, math.tau))
        length = float(rng.uniform(hi * 0.08, hi * 0.34))
        curve = float(rng.uniform(-0.55, 0.55))
        width = int(rng.choice([1, 1, 2, 2, 3]))
        intensity = int(rng.integers(90, 235))
        draw_periodic_arc(x0, y0, ang, length, curve, width, intensity)

    # Fine clustered directional micro-scuffs.
    for _ in range(320):
        x0 = float(rng.uniform(0, hi))
        y0 = float(rng.uniform(0, hi))
        ang = float(rng.uniform(0, math.tau))
        length = float(rng.uniform(hi * 0.02, hi * 0.09))
        curve = float(rng.uniform(-0.22, 0.22))
        intensity = int(rng.integers(55, 170))
        draw_periodic_arc(x0, y0, ang, length, curve, 1, intensity)

    scratches = np.asarray(canvas.resize((n, n), Image.Resampling.LANCZOS), dtype=np.float32) / 255.0
    # Add subtle high-frequency wind-scoured sheen striations.
    scratches = sat(scratches * 1.15 + fbm(n, 24, 6, 5110, octaves=3) * 0.14)

    # --- G channel: deep multi-scale internal glacial crack filaments ---
    wx = (fbm(n, 6, 6, 5120, octaves=4) - 0.5) * 0.075
    wy = (fbm(n, 6, 6, 5121, octaves=4) - 0.5) * 0.075
    _, e1, _, _, _ = voronoi_periodic(n, 6, 6, 5125, wx, wy, jitter=0.88)
    _, e2, _, _, _ = voronoi_periodic(n, 13, 13, 5129, wx * 0.7, wy * 0.7, jitter=0.85)
    _, e3, _, _, _ = voronoi_periodic(n, 26, 26, 5133, wx * 0.4, wy * 0.4, jitter=0.82)
    cracks_sharp = sat(
        np.exp(-e1 * 34.0) * 0.95
        + np.exp(-e2 * 38.0) * 0.65
        + np.exp(-e3 * 44.0) * 0.35
    )
    # Soft internal glow halo around major fracture veins for parallax depth read.
    cracks_halo = np.exp(-e1 * 9.0) * 0.32 + np.exp(-e2 * 12.0) * 0.16
    cracks = sat(cracks_sharp + cracks_halo)

    # --- B channel: frost-crystal glint mask + crisp hoarfrost border noise ---
    frost_cloud = fbm(n, 10, 10, 5140, octaves=5, persistence=0.56)
    glints_hi = smoothstep(0.84, 0.985, value_noise(n, n, 256, 256, 5145))
    glints_mid = smoothstep(0.80, 0.97, value_noise(n, n, 128, 128, 5149))
    glint_mask = sat(frost_cloud * 0.58 + glints_hi * 0.75 + glints_mid * 0.35)

    packed = np.dstack((scratches, cracks, glint_mask))
    assert_seamless(packed, "ice_scratches", max_ratio=3.2)
    save_rgb(OUT_DIR / "ice_scratches.png", packed, 5150)


# ---------------------------------------------------------------------------
# 6. 2048x1024 Painted Equirectangular Alpine-Glacier Sky Panorama
# ---------------------------------------------------------------------------
def build_pale_gorge_sky() -> None:
    """Follows tools/paint_skies.py high_pass style with bright stark alpine palette."""
    w, h = SKY_W, SKY_H
    az_grid = ((np.arange(w, dtype=np.float32) + 0.5) * 360.0 / w)[None, :]
    el_grid = (90.0 - (np.arange(h, dtype=np.float32) + 0.5) * 180.0 / h)[:, None]

    def delta(x):
        return (x + 180.0) % 360.0 - 180.0

    def grain(seed: int, cells: int, height_deg: float, x=az_grid, y=el_grid) -> np.ndarray:
        rng = np.random.Generator(np.random.PCG64(seed))
        tile = rng.uniform(-1.0, 1.0, (97, cells)).astype(np.float32)
        u = x * (cells / 360.0)
        v = y / height_deg
        i = np.floor(u).astype(np.int32)
        j = np.floor(v).astype(np.int32)
        s = smooth(u - i)
        t = smooth(v - j)
        i, j = i % cells, j % 97
        k, m = (i + 1) % cells, (j + 1) % 97
        return ((1.0 - t) * ((1.0 - s) * tile[j, i] + s * tile[j, k])
                + t * ((1.0 - s) * tile[m, i] + s * tile[m, k])).astype(np.float32)

    def hex255(hx: str) -> np.ndarray:
        hx = hx.lstrip("#")
        return np.array([int(hx[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)

    # Requested stark alpine glacier palette:
    c_zenith = hex255("5ca2d6")   # crisp pale arctic blue zenith
    c_vault = hex255("9accec")    # luminous mid alpine vault
    c_horizon = hex255("e4f3fc")  # stark luminous ice-white horizon
    c_aureole = hex255("fffdf5")  # crisp cold alpine sunlight aureole
    c_c_shade = hex255("a9cce3")  # clean arctic cloud underside
    c_c_light = hex255("f4faff")  # bright snow-lit cloud body
    c_c_rim = hex255("ffffff")    # dazzling cloud rim
    c_ridge_far = hex255("92bee0")
    c_ridge_mid = hex255("6d9fc7")
    c_ridge_near = hex255("4b7ba6")
    c_nadir = hex255("9fc7e3")    # bright pale-blue misty chasm nadir

    seed = 8421
    lat = np.radians(el_grid)
    lon = np.radians(az_grid - SUN_AZ_DEG)
    alt_rad = np.radians(SUN_ALT_DEG)
    ang_dist = np.degrees(
        np.arccos(np.clip(np.sin(lat) * np.sin(alt_rad) + np.cos(lat) * np.cos(alt_rad) * np.cos(lon), -1.0, 1.0))
    )

    # Bright stark sky gradient.
    sky = mix(c_horizon, c_vault, 1.0 - np.exp(-np.maximum(el_grid, 0.0) / 14.0))
    sky = mix(sky, c_zenith, smooth((el_grid - 10.0) / 68.0))
    # Crisp solar aureole + cold high-altitude parhelion glow.
    sky = mix(sky, c_aureole, 0.58 * np.exp(-(ang_dist / 28.0) ** 2) + 0.24 * np.exp(-(ang_dist / 5.5) ** 2))
    disc = smooth((1.35 - ang_dist) * w / 360.0 + 0.5)
    sky = mix(sky, c_c_rim, disc)

    # High arctic mares'-tail cirrus + sculpted sunlit alpine clouds (never gloomy!).
    wind = grain(seed, 14, 12.0)
    cx = az_grid + 4.5 * wind + 1.6 * grain(seed + 1, 31, 5.0)
    cy = el_grid + 2.2 * grain(seed + 2, 19, 7.0) + 0.85 * grain(seed + 3, 53, 3.5)
    rolls = grain(seed + 4, 37, 5.0, cx, cy)
    chips = grain(seed + 5, 108, 2.1, cx, cy)
    bristle = grain(seed + 6, 221, 0.85, cx, cy)

    veil = grain(seed + 7, 8, 5.0, cx, cy + 7.5 * wind + 0.55 * rolls)
    threads = grain(seed + 8, 14, 1.15, cx, cy + 7.5 * wind + 0.65 * rolls)
    sky = mix(
        sky, c_c_rim,
        0.28 * smooth((veil + 0.08) * 1.45) * (0.65 + 0.35 * threads)
        * smooth((el_grid - 10.0) / 18.0) * smooth((80.0 - el_grid) / 24.0),
    )

    knots = [
        (-52, 24, 24, 4.5, 0.08), (-16, 29, 18, 5.5, -0.06),
        (14, 23, 19, 5.0, 0.09), (66, 26, 25, 6.0, -0.10),
        (98, 20, 17, 4.5, 0.12), (138, 27, 23, 6.5, -0.08),
        (178, 22, 22, 5.0, 0.05), (218, 30, 21, 6.0, -0.12),
        (258, 21, 20, 5.0, 0.10), (294, 28, 24, 5.5, -0.07),
        (332, 34, 18, 4.0, 0.14),
    ]
    mass = np.full((h, w), -2.0, dtype=np.float32)
    for bearing, level, kw, kh, tilt in knots:
        dx = delta(cx - bearing)
        dy = (cy - level - tilt * dx) / kh
        d = 1.0 - (dx / kw) ** 2 - (dy * np.where(dy < 0.0, 1.42, 0.92)) ** 2
        overlap = sat(1.0 - np.abs(mass - d) / 0.6)
        mass = np.maximum(mass, d) + 0.14 * overlap ** 2
    body = mass + 0.40 * rolls + 0.19 * chips + 0.07 * bristle
    alpha = smooth((body + 0.06) / 0.24)
    bdx = np.roll(body, -5, axis=1) - np.roll(body, 5, axis=1)
    bdy = np.roll(body, 3, axis=0) - np.roll(body, -3, axis=0)
    sun_side = np.sin(np.radians(SUN_AZ_DEG - az_grid))
    relief = -sun_side * bdx - 0.78 * bdy * np.tanh((SUN_ALT_DEG - el_grid) / 8.0)
    pool = sat(0.50 + 0.62 * relief + 0.28 * rolls + 0.12 * chips + 0.14 * wind)
    cloud_col = mix(c_c_shade, c_c_light, smooth(pool))
    lip = np.exp(-3.5 * np.maximum(body, 0.0)) * sat(0.36 + 1.45 * relief + 0.22 * chips)
    cloud_col = mix(cloud_col, c_c_rim, lip)
    sky = mix(sky, cloud_col, alpha * 0.86)

    # --- Distant jagged snow-clad mountain fangs & glacial ridges (high_pass style) ---
    bearings = [
        0, 11, 21, 33, 47, 61, 74, 88, 103, 118, 134, 149, 163, 176,
        189, 204, 219, 234, 249, 264, 279, 294, 309, 324, 339, 350,
    ]
    skyline = [
        15, 27, 16, 24, 10, 19, 11, 25, 13, 22, 12, 26, 15, 21,
        11, 18, 28, 13, 22, 10, 26, 16, 29, 14, 23, 12,
    ]
    contour = np.interp(az_grid, bearings, skyline, period=360.0).astype(np.float32)
    rock = grain(seed + 100, 72, 1.0, az_grid, 0.0) + 0.58 * grain(seed + 101, 164, 1.0, az_grid, 0.0)
    fangs = 0.52 * (1.0 - np.abs(grain(seed + 103, 48, 1.0, az_grid, 0.0)))
    top = contour + 1.55 * rock + 0.45 * grain(seed + 102, 390, 1.0, az_grid, 0.0) + 2.2 * fangs
    depth = np.maximum(top - el_grid, 0.0)

    # Faceted alpine mountain spurs with blue-ice shadow faces and blinding snow faces!
    spur = az_grid + 0.72 * depth + 0.64 * grain(seed + 104, 85, 5.0)
    facet = grain(seed + 105, 45, 13.0, spur, el_grid) + 0.40 * grain(seed + 106, 168, 4.0, spur, el_grid)
    sun_bias = 0.25 * np.cos(np.radians(az_grid - SUN_AZ_DEG - 45.0))
    windward = smooth(2.9 * (facet + 0.14 + sun_bias))

    # Shadowed blue glacier granite vs sunlit snow-draped cliffs.
    shadow_face = mix(c_ridge_near, hex255("7fb5da"), smooth(facet * 1.4 + 0.5))
    sunlit_snow = mix(hex255("d7eefb"), hex255("ffffff"), windward)
    snow_cover = smooth((el_grid - 9.5 - 0.22 * depth + 2.4 * facet + 1.15 * rock) / 2.6)
    snow_cover = sat(snow_cover * 0.82 + windward * 0.55 * smooth((el_grid - 3.0) / 8.0))
    face = mix(shadow_face, sunlit_snow, snow_cover)
    # Bright arctic horizon mist wraps the mountain bases smoothly!
    face = mix(face, c_horizon, 0.18 + 0.68 * smooth(depth / 15.0))
    sky = mix(sky, face, smooth((top - el_grid) * w / 360.0 + 0.5))

    # Two closer jagged glacial serac & ice-shelf ridge layers emerging from horizon mist.
    for layer, (base_h, col_sh, col_lit) in enumerate([
        (7.6, hex255("5a8db8"), hex255("d4ecfa")),
        (3.2, hex255("7aaed4"), hex255("e3f3fc")),
    ]):
        lh = (
            base_h
            + 3.4 * grain(seed + 122 + layer, 24 + layer * 9, 1.0, az_grid, 0.0)
            + 0.78 * rock
            + 0.58 * grain(seed + 141 + layer, 340, 1.0, az_grid, 0.0)
        )
        ldepth = np.maximum(lh - el_grid, 0.0)
        lspur = az_grid + (0.65 - 0.12 * layer) * ldepth + 0.55 * grain(seed + 150 + layer, 64, 4.0)
        lfacet = grain(seed + 155 + layer, 38 + layer * 10, 8.0, lspur, el_grid)
        lwind = smooth(2.6 * (lfacet + 0.12 + sun_bias * 0.8))
        ridge_col = mix(col_sh, col_lit, lwind * 0.72 + 0.18)
        ridge_col = mix(ridge_col, c_horizon, smooth(ldepth / (7.5 - 1.8 * layer)) * 0.86)
        sky = mix(sky, ridge_col, smooth((lh - el_grid) * w / 360.0 + 0.5))

    # Luminous pale-blue misty glacial chasm nadir below the horizon!
    chasm_haze = mix(c_horizon, c_nadir, smooth((-el_grid - 0.5) / 26.0))
    # Subtle swirling cloud-mist streaks down inside the chasm abyss.
    abyss_swirl = 0.5 + 0.5 * grain(seed + 210, 18, 9.0, az_grid + 8.0 * wind, el_grid)
    chasm_haze = mix(chasm_haze, hex255("cde7f7"), abyss_swirl * 0.24 * smooth((-el_grid - 6.0) / 30.0))
    sky = mix(sky, chasm_haze, smooth((-el_grid + 0.5) / 5.0))

    # Stochastic dithering to prevent any 8-bit sky banding.
    rng = np.random.Generator(np.random.PCG64(seed + 999))
    rgb = np.clip(sky + rng.random((h, w, 1), dtype=np.float32), 0.0, 255.0).astype(np.uint8)

    # Check horizontal seam continuity of the equirectangular panorama.
    seam_diff = float(np.mean(np.abs(rgb[:, 0].astype(np.float32) - rgb[:, -1].astype(np.float32))))
    if seam_diff > 4.0:
        raise AssertionError(f"Sky horizontal seam too large: {seam_diff:.2f}")

    # Embed Godot sun direction metadata (both `sun_direction` and paint_skies.py's key).
    az_rad = math.radians(SUN_AZ_DEG)
    toward = (
        math.sin(az_rad) * math.cos(alt_rad),
        math.sin(alt_rad),
        -math.cos(az_rad) * math.cos(alt_rad),
    )
    direction_str = ", ".join(f"{n:.6f}" for n in toward)
    meta = PngImagePlugin.PngInfo()
    meta.add_text("sun_direction", direction_str)
    meta.add_text("Godot world direction toward luminary", direction_str)

    SKY_PATH.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(rgb, mode="RGB").save(SKY_PATH, pnginfo=meta)
    print(f"pale_gorge sky: sun_direction Vector3({direction_str}) -> {SKY_PATH}")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    build_snow_ice()
    build_glacier_wall()
    build_chasm_rock()
    build_monolith()
    build_ice_scratches()
    build_pale_gorge_sky()
    produced = sorted(OUT_DIR.glob("*.png"))
    print(f"Generated {len(produced)} PBR maps in {OUT_DIR} + sky {SKY_PATH.name}")
    for p in produced:
        im = Image.open(p)
        assert im.size == (SIZE, SIZE), f"Expected 1024x1024 for {p}, got {im.size}"
    sky_im = Image.open(SKY_PATH)
    assert sky_im.size == (SKY_W, SKY_H), f"Expected 2048x1024 sky, got {sky_im.size}"
    assert "sun_direction" in sky_im.info, "Missing sun_direction PNG text metadata"
    print("ALL_TEXTURES_VALIDATED OK")


if __name__ == "__main__":
    main()
