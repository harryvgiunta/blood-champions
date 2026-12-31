"""Author the Shaggy Starter Rags set (`ironwood_starter_rags.glb`) on the Ranger skeleton.

Builds two distinct, deeply tattered dark-fantasy rag outfits (Levy Footman &
Briar Scout) with 1024x1024 procedural coarse burlap / soiled flax / mossy wool /
hemp rope PBR maps (albedo + normal + ORM), skinned directly to the 65-bone
Ranger armature from `assets/characters/ironwood_ranger.glb`.

Usage:
    python tools/prepare_starter_rags.py
"""
from __future__ import annotations

import json
import math
import subprocess
import sys
from math import cos, pi, sin, tau
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / ".runtime" / "starter-rags"
OUTPUT = ROOT / "assets" / "characters" / "armor" / "ironwood_starter_rags.glb"
RANGER = ROOT / "assets" / "characters" / "ironwood_ranger.glb"


def _in_blender() -> bool:
    try:
        import bpy  # noqa: F401
        return True
    except ImportError:
        return False


def _paint_textures() -> None:
    import numpy as np
    from PIL import Image
    from scipy.ndimage import gaussian_filter

    WORK.mkdir(parents=True, exist_ok=True)
    size = 1024
    u = (np.arange(size, dtype=np.float32)[None, :] + 0.5) / size
    v = u.T

    def tile_noise(rng, fx: int, fy: int) -> np.ndarray:
        grid = rng.random((fy, fx), dtype=np.float32)
        gy = (v * fy) % fy
        gx = (u * fx) % fx
        y0 = np.floor(gy).astype(np.int32)
        x0 = np.floor(gx).astype(np.int32)
        y1 = (y0 + 1) % fy
        x1 = (x0 + 1) % fx
        ty = gy - y0
        tx = gx - x0
        sy = ty * ty * (3.0 - 2.0 * ty)
        sx = tx * tx * (3.0 - 2.0 * tx)
        c00 = grid[y0, x0]
        c10 = grid[y0, x1]
        c01 = grid[y1, x0]
        c11 = grid[y1, x1]
        return (c00 * (1 - sx) + c10 * sx) * (1 - sy) + (c01 * (1 - sx) + c11 * sx) * sy

    def fbm(rng, bx: int, by: int) -> np.ndarray:
        return (tile_noise(rng, bx, by)
                + 0.52 * tile_noise(rng, bx * 2, by * 2)
                + 0.28 * tile_noise(rng, bx * 5, by * 5)
                + 0.14 * tile_noise(rng, bx * 11, by * 11)) / 1.94

    def save_pbr(stem: str, rgb: np.ndarray, height: np.ndarray, rough: np.ndarray,
                 ao: np.ndarray, metallic: float = 0.0) -> None:
        albedo = np.clip(rgb, 0, 255).astype(np.uint8)
        Image.fromarray(albedo, mode="RGB").save(WORK / f"{stem}_albedo.png")

        # Tangent-space +Y normal from tileable heightfield.
        h = gaussian_filter(height.astype(np.float32), 0.7, mode="wrap")
        dx = (np.roll(h, -1, axis=1) - np.roll(h, 1, axis=1)) * 4.2
        dy = (np.roll(h, -1, axis=0) - np.roll(h, 1, axis=0)) * 4.2
        nx = -dx
        ny = dy
        nz = np.ones_like(h)
        inv = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
        norm = np.stack(((nx * inv * 0.5 + 0.5) * 255,
                         (ny * inv * 0.5 + 0.5) * 255,
                         (nz * inv * 0.5 + 0.5) * 255), axis=-1)
        Image.fromarray(np.clip(norm, 0, 255).astype(np.uint8), mode="RGB").save(WORK / f"{stem}_normal.png")

        orm = np.stack((np.clip(ao * 255, 0, 255),
                        np.clip(rough * 255, 0, 255),
                        np.full_like(h, metallic * 255)), axis=-1).astype(np.uint8)
        Image.fromarray(orm, mode="RGB").save(WORK / f"{stem}_orm.png")

    def make_burlap(seed: int, stem: str, dark_rgb, light_rgb, grime_rgb,
                    warp_n: int = 128, weft_n: int = 116, grime_amt: float = 0.42,
                    base_rough: float = 0.89) -> None:
        rng = np.random.default_rng(seed)
        stain = fbm(rng, 5, 5)
        blotch = fbm(rng, 9, 7)
        slub_u = tile_noise(rng, warp_n // 2, 10)
        slub_v = tile_noise(rng, 10, weft_n // 2)
        # Coarse open-weave sackcloth / tattered burlap threads with snags & uneven tension.
        du = (stain - 0.5) * 0.012 + (blotch - 0.5) * 0.005
        dv = (blotch - 0.5) * 0.012
        a = (u + du) * warp_n
        b = (v + dv) * weft_n
        checker = np.sin(np.pi * np.floor(a) + np.pi * np.floor(b))
        over = np.clip(0.5 + 0.5 * np.cos(tau * 0.5 * (a - b)), 0.0, 1.0)
        warp = 0.5 + 0.5 * np.cos(tau * a)
        weft = 0.5 + 0.5 * np.cos(tau * b)
        thread = over * (warp * (0.7 + 0.6 * slub_u)) + (1.0 - over) * (weft * (0.7 + 0.6 * slub_v))
        # Frayed pulled fibers & dark holes between coarse threads.
        fray = tile_noise(rng, 180, 180)
        hole = np.clip((1.0 - warp) * (1.0 - weft) * 1.4, 0.0, 1.0)
        # Rough hand-darned patch seams running across the cloth.
        seam = np.exp(-((np.abs(((v + 0.06 * np.sin(tau * u * 2.0)) % 0.5) - 0.25)) / 0.007) ** 2)
        stitch = seam * np.clip(np.cos(tau * u * 44.0), 0.0, 1.0)

        t = np.clip(0.28 + 0.52 * stain + 0.16 * thread - 0.22 * hole + 0.10 * fray, 0.0, 1.0)
        c0 = np.array(dark_rgb, dtype=np.float32)
        c1 = np.array(light_rgb, dtype=np.float32)
        cg = np.array(grime_rgb, dtype=np.float32)
        rgb = c0 * (1.0 - t[..., None]) + c1 * t[..., None]
        grime_mask = np.clip((blotch - 0.42) * 2.2 * grime_amt, 0.0, 0.72)
        rgb = rgb * (1.0 - grime_mask[..., None]) + cg * grime_mask[..., None]
        rgb -= hole[..., None] * 26.0
        rgb += stitch[..., None] * np.array([34.0, 28.0, 18.0], dtype=np.float32)
        height = (0.34 * thread + 0.22 * stain + 0.16 * fray - 0.28 * hole
                  - 0.12 * seam + 0.26 * stitch + 0.05 * checker)
        ao = np.clip(0.95 - 0.32 * hole - 0.14 * grime_mask - 0.12 * seam, 0.38, 1.0)
        rough = np.clip(base_rough + 0.07 * fray - 0.04 * thread + 0.05 * grime_mask, 0.76, 0.98)
        save_pbr(stem, rgb, height, rough, ao, 0.0)

    # 1. Levy Footman dirty charcoal-ash coarse sackcloth
    make_burlap(101, "rag_ash", (48, 44, 40), (96, 90, 82), (24, 21, 18),
                warp_n=118, weft_n=108, grime_amt=0.52, base_rough=0.90)
    # 2. Levy Footman faded rust-ochre patched wool rags
    make_burlap(202, "rag_rust", (64, 38, 28), (118, 76, 52), (32, 22, 16),
                warp_n=126, weft_n=118, grime_amt=0.45, base_rough=0.88)
    # 3. Briar Scout shaggy bog-moss & forest-peat roughspun rags
    make_burlap(303, "rag_moss", (42, 48, 34), (86, 94, 66), (26, 22, 15),
                warp_n=112, weft_n=104, grime_amt=0.55, base_rough=0.92)
    # 4. Briar Scout soiled unbleached dirty flax linen (replaces clean white T-shirt!)
    make_burlap(404, "rag_flax", (88, 80, 64), (144, 132, 108), (48, 40, 30),
                warp_n=144, weft_n=136, grime_amt=0.50, base_rough=0.88)
    # 4b. Apprentice Starter shitty moth-eaten ash-grey beggar rags (soot/mildew-stained drab grey!)
    make_burlap(454, "rag_grey", (64, 66, 68), (118, 120, 123), (30, 31, 33),
                warp_n=116, weft_n=108, grime_amt=0.60, base_rough=0.93)
    make_burlap(464, "rag_grey_pale", (84, 86, 89), (138, 140, 142), (42, 43, 45),
                warp_n=132, weft_n=122, grime_amt=0.52, base_rough=0.91)
    # 5. Coarse twisted hemp rope & weathered rawhide bindings
    rng = np.random.default_rng(505)
    n_f = fbm(rng, 8, 8)
    strand = 0.5 + 0.5 * np.sin(tau * (u * 18.0 + v * 6.0) + n_f * 2.0)
    fibers = 0.5 + 0.5 * np.cos(tau * (u * 96.0 + v * 32.0))
    rgb_hemp = (np.array([76, 62, 42], dtype=np.float32) * (1 - strand[..., None])
                + np.array([138, 118, 84], dtype=np.float32) * strand[..., None])
    rgb_hemp -= (1.0 - fibers[..., None]) * 18.0 + (1.0 - n_f[..., None]) * 14.0
    h_hemp = 0.52 * strand + 0.25 * fibers + 0.18 * n_f
    ao_hemp = np.clip(0.62 + 0.34 * strand, 0.42, 1.0)
    rough_hemp = np.clip(0.90 + 0.06 * (1.0 - fibers), 0.80, 0.98)
    save_pbr("rag_hemp", rgb_hemp, h_hemp, rough_hemp, ao_hemp, 0.0)


def _build_in_blender() -> None:
    import bpy
    from mathutils import Matrix, Vector

    tools_dir = str(Path(__file__).resolve().parent)
    if tools_dir not in sys.path:
        sys.path.insert(0, tools_dir)

    from armor_cut import Cut, SIDES, arm, between, hood, leg, lerp, profile, roundel, smooth, spine
    from armor_coats import TORSO, samples
    from armor_limbs import HOSE, hose
    from prepare_cave_kit import final_material

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.ops.import_scene.gltf(filepath=str(RANGER))
    rig, = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    rig.animation_data_clear()
    for pb in rig.pose.bones:
        pb.matrix_basis = Matrix.Identity(4)
    for obj in list(bpy.data.objects):
        if obj != rig:
            bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.orphans_purge(do_recursive=True)
    bpy.context.view_layer.update()

    paint = {}
    for stem in ("rag_ash", "rag_rust", "rag_moss", "rag_flax", "rag_grey", "rag_grey_pale", "rag_hemp"):
        maps = {ch: WORK / f"{stem}_{ch}.png" for ch in ("albedo", "normal", "orm")}
        paint[stem] = final_material("M_" + stem.title(), maps)

    # Dark mud-stained shadow lining copies (reuse maps, multiply linear pigment).
    for key, src, tint in [
        ("rag_ash_dark", "rag_ash", (0.48, 0.45, 0.42)),
        ("rag_moss_dark", "rag_moss", (0.46, 0.44, 0.36)),
        ("rag_flax_dark", "rag_flax", (0.58, 0.52, 0.44)),
        ("rag_grey_dark", "rag_grey", (0.44, 0.45, 0.47)),
    ]:
        mat = paint[key] = paint[src].copy()
        mat.name = "M_" + key.title()
        tree = mat.node_tree
        bsdf = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
        sock = bsdf.inputs["Base Color"]
        mix = tree.nodes.new("ShaderNodeMix")
        mix.data_type = "RGBA"
        mix.blend_type = "MULTIPLY"
        mix.inputs[0].default_value = 1.0
        a, b = [s for s in mix.inputs if s.type == "RGBA"]
        b.default_value = (*tint, 1.0)
        tree.links.new(sock.links[0].from_socket, a)
        tree.links.new(next(s for s in mix.outputs if s.type == "RGBA"), sock)

    def rag_trunk(t: float, y: float, offset: float = 0.0, seed: float = 0.0) -> Vector:
        w, d, z = profile(TORSO, y)
        crinkle = 5.5 * sin(11 * t + y * 0.014 + seed) + 3.2 * cos(19 * t - y * 0.018)
        return roundel(t, y, w + offset + crinkle, d + offset + crinkle, z)

    def add_shaggy_strip(c: Cut, mat: str, bind, top_fn, length: float, half_w: float,
                         out_flare: float, sway: float, seed: float) -> None:
        """Double-sided jagged, torn cloth tatter strip hanging with organic curl."""
        rows_front = []
        rows_back = []
        vs = (0.0, 0.25, 0.55, 0.82, 1.0)
        us = (-1.0, -0.5, 0.0, 0.5, 1.0)
        for v in vs:
            # Taper irregularly into jagged torn tips at the bottom (v = 1).
            taper = (1.0 - 0.62 * v * v) * (1.0 + 0.14 * sin(seed * 3.1 + v * 5.0))
            fr = []
            bk = []
            for u in us:
                notch = (1.0 - 0.24 * abs(u)) if v > 0.75 else 1.0
                p_top, tangent, normal = top_fn(u * half_w * taper)
                drop = length * v * notch + (12.0 * sin(u * 4.2 + seed) * v)
                out = out_flare * (v ** 1.35) + 5.0 * sin(v * 4.5 + seed + u)
                lat = sway * (v ** 1.5)
                p = p_top + tangent * lat + normal * out + Vector((0.0, -drop, 0.0))
                fr.append(p)
                bk.append(p - normal * 4.0)
            rows_front.append(fr)
            rows_back.append(bk)
        # Front (outward) and back (inward) faces so tattered strips never vanish from behind.
        c.panel(mat, bind, list(reversed(rows_front)))
        c.panel(mat, bind, list(reversed(rows_back)), flip=True)

    # -----------------------------------------------------------------------
    # HEAD PIECES (Zero balloon heads! Exposed hair + shaggy wraps/scarves)
    # -----------------------------------------------------------------------
    def build_levy_head() -> Cut:
        c = Cut()
        # Snug dirty ragged brow cloth wrap hugging the skull tightly (zero floating gap!).
        def band(t: float, v: float) -> Vector:
            wrinkle = 1.6 * sin(t * 9 + v * 3.5) + 0.9 * cos(t * 17)
            y = lerp(1720, 1756, v) - 18.0 * max(0.0, -cos(t))
            return roundel(t, y, 86 + wrinkle + 2.0 * sin(v * pi), 98 + wrinkle + 2.0 * sin(v * pi), -11)
        c.sweep("rag_rust", "Head", [0.0, 0.25, 0.55, 0.8, 1.0], band, n=32)
        c.cord("rag_hemp", "Head", [band(t, 0.5) + Vector((sin(t) * 1.8, 0, cos(t) * 1.8))
                                     for t in samples(-pi, pi, 28)[:-1]], 2.4, closed=True)
        # Two ragged cloth knot tails hanging cleanly down the nape from the knot.
        for s, ang in ((-1, pi - 0.14), (1, pi + 0.14)):
            path = [
                roundel(ang, 1712, 98, 108, -12),
                roundel(ang + s * 0.08, 1656, 106, 118, -14),
                roundel(ang + s * 0.14, 1592, 112, 126, -16),
                roundel(ang + s * 0.20, 1528, 116, 128, -18),
            ]
            c.cord("rag_rust", hood, path, [9.0, 10.5, 8.0, 2.0], sides=5)
        # Slumped tattered neck rag scarf wrapped around throat & clavicles.
        for layer, mat in enumerate(("rag_ash", "rag_ash_dark")):
            def scarf(t: float, v: float) -> Vector:
                front_dip = 22.0 * max(0.0, cos(t)) * v
                jag = (28 * abs(sin(7.5 * t + layer * 1.4)) + 16 * abs(cos(13 * t))) * (1.0 - v)
                y = lerp(1468 + layer * 18 - jag, 1564 - front_dip + layer * 6, v) + 22 * (abs(sin(t)) ** 2) * (1.0 - v)
                w = lerp(196 - layer * 12, 104 + layer * 8, v) + 5.5 * sin(t * 10 + layer)
                d = lerp(164 - layer * 10, 110 + layer * 6, v) + 5.5 * cos(t * 9 - layer)
                return roundel(t, y, w, d, -22)
            c.sweep(mat, hood, [0.0, 0.22, 0.55, 0.85, 1.0], scarf, n=40)
        return c

    def build_scout_head() -> Cut:
        c = Cut()
        # Shaggy pulled-down woodsman rag cowl-scarf bundled loosely at neck & shoulders.
        for layer, mat in enumerate(("rag_moss", "rag_moss_dark", "rag_flax_dark")):
            def collar(t: float, v: float) -> Vector:
                front_dip = 32.0 * max(0.0, cos(t)) * v
                jag = (36 * abs(sin(6.5 * t + layer * 1.9)) + 20 * abs(cos(11 * t - layer))) * (1.0 - v)
                y = lerp(1445 + layer * 22 - jag, 1568 - front_dip + layer * 4, v) + 24 * (abs(sin(t)) ** 2) * (1.0 - v)
                w = lerp(218 - layer * 14, 108 + layer * 7, v) + 7.0 * sin(t * 9 + layer * 2.0)
                d = lerp(176 - layer * 12, 114 + layer * 6, v) + 7.0 * cos(t * 8 + layer)
                # Slumped fold bunched behind the nape like a dropped hood.
                nape = max(0.0, -cos(t)) ** 2
                return roundel(t, y + 22 * nape * v, w, d + 24 * nape * sin(v * pi), -24)
            c.sweep(mat, hood, [0.0, 0.18, 0.45, 0.78, 1.0], collar, n=44)
        # Hemp drawstring cord knotted at the collarbone.
        c.cord("rag_hemp", hood, [roundel(t, 1516 + 10 * cos(t), 126, 122, -22)
                                   for t in samples(-pi, pi, 28)[:-1]], 3.8, closed=True)
        for s in (-1, 1):
            c.cord("rag_hemp", hood, [(s * 18, 1524, 102), (s * 24, 1468, 120), (s * 28, 1412, 128)],
                   [3.4, 3.0, 1.8], sides=5)
        return c

    def build_mage_head() -> Cut:
        c = Cut()
        # Shabby moth-eaten grey slumped beggar cowl & frayed rag shawl around neck/shoulders (no balloon hood!).
        for layer, mat in enumerate(("rag_grey", "rag_grey_dark", "rag_grey_pale")):
            def cowl(t: float, v: float) -> Vector:
                front_dip = 30.0 * max(0.0, cos(t)) * v
                jag = (38 * abs(sin(7.0 * t + layer * 1.7)) + 22 * abs(cos(12 * t - layer))) * (1.0 - v)
                y = lerp(1442 + layer * 20 - jag, 1566 - front_dip + layer * 4, v) + 22 * (abs(sin(t)) ** 2) * (1.0 - v)
                w = lerp(214 - layer * 14, 106 + layer * 7, v) + 6.5 * sin(t * 10 + layer * 1.8)
                d = lerp(174 - layer * 12, 112 + layer * 6, v) + 6.5 * cos(t * 9 + layer)
                nape = max(0.0, -cos(t)) ** 2
                return roundel(t, y + 24 * nape * v, w, d + 26 * nape * sin(v * pi), -24)
            c.sweep(mat, hood, [0.0, 0.18, 0.48, 0.80, 1.0], cowl, n=44)
        # Frayed grey head-rag strip tied loosely across the brow (exposing hair, zero balloon!).
        def brow_rag(t: float, v: float) -> Vector:
            wrinkle = 1.6 * sin(t * 10 + v * 3.0) + 0.9 * cos(t * 16)
            y = lerp(1722, 1752, v) - 16.0 * max(0.0, -cos(t))
            return roundel(t, y, 86 + wrinkle + 1.8 * sin(v * pi), 98 + wrinkle + 1.8 * sin(v * pi), -11)
        c.sweep("rag_grey_dark", "Head", [0.0, 0.3, 0.7, 1.0], brow_rag, n=30)
        c.cord("rag_hemp", hood, [roundel(t, 1518 + 9 * cos(t), 124, 120, -22)
                                   for t in samples(-pi, pi, 26)[:-1]], 3.5, closed=True)
        return c

    # -----------------------------------------------------------------------
    # CHEST PIECES (Shaggy torn tunics + multi-layered shredded ponchos + rope belts)
    # -----------------------------------------------------------------------
    def build_rag_chest(main_mat: str, alt_mat: str, dark_mat: str,
                        patch_mat: str, seed_base: float, is_scout: bool) -> Cut:
        c = Cut()
        # 1. Loose weathered coarse roughspun tunic (jagged uneven lower hem).
        ys = [902, 955, 1020, 1085, 1150, 1225, 1315, 1390, 1448, 1496, 1524, 1548]
        def tunic(t: float, y: float) -> Vector:
            frac = smooth(1100, 902, y)
            jag = (26 * abs(sin(8 * t + seed_base)) + 16 * abs(cos(15 * t - seed_base))) * frac
            flare = 16.0 * frac + 6.0 * sin(9 * t + y * 0.015)
            return rag_trunk(t, y - jag, 10.0 + flare, seed_base)
        c.sweep(main_mat, spine, ys, tunic, n=44)
        # Neck lining so collar never reveals a hollow gap.
        c.rings(dark_mat, hood, [(1510, 116, 110, -29), (1546, 104, 98, -28), (1576, 82, 82, -22)])

        # 2. Stitched patchwork scraps sewn asymmetrically onto chest and back.
        for side_ang, y0, y1, pmat in (
            (0.45, 1160, 1340, patch_mat),
            (-0.62, 1240, 1410, alt_mat),
            (pi + 0.52, 1180, 1370, patch_mat),
            (pi - 0.44, 1120, 1290, dark_mat),
        ):
            def patch(u: float, v: float) -> Vector:
                ang = side_ang + (u - 0.5) * 0.52
                yy = lerp(y0, y1, v) + 9.0 * sin(u * 5.0 + seed_base)
                return rag_trunk(ang, yy, 18.0 + 3.0 * sin(pi * u) * sin(pi * v), seed_base)
            c.panel(pmat, spine, [[patch(u, v) for u in samples(0, 1, 5)] for v in samples(0, 1, 5)])

        # 3. Shaggy multi-layered torn shoulder poncho / mantle draping over chest, back & arms!
        poncho_layers = 3 if is_scout else 2
        for layer in range(poncho_layers):
            lmat = (alt_mat, dark_mat, patch_mat)[layer % 3]
            def shawl(t: float, v: float) -> Vector:
                # Longer ragged drape down the back & shoulders so 3rd-person view reads SHAGGY RAGS.
                back = max(0.0, -cos(t)) ** 1.4
                side = abs(sin(t))
                rag_teeth = (48 * abs(sin(7 * t + layer * 2.1 + seed_base))
                             + 34 * abs(cos(13 * t - layer * 1.3))
                             + 22 * abs(sin(21 * t + seed_base)))
                base_hem = (1135 if is_scout else 1185) + layer * 48 - 115 * back + 62 * side
                y = lerp(base_hem - rag_teeth * (1.0 - 0.25 * layer), 1525 + layer * 4, v)
                w = lerp(285 - layer * 14, 126 + layer * 8, v) + 12 * sin(11 * t + layer) * (1 - v)
                d = lerp(225 - layer * 10, 122 + layer * 7, v) + 12 * cos(10 * t - layer) * (1 - v)
                return roundel(t, y, w, d, -28 - 22 * back * (1 - v))
            c.sweep(lmat, spine, [0.0, 0.14, 0.34, 0.62, 0.85, 1.0], shawl, n=52)

        # 4. Individual hanging shredded rag strips around shoulders, chest, back & waist!
        strip_count = 16 if is_scout else 12
        for i in range(strip_count):
            ang = -pi + (i + 0.35 * sin(i * 2.7 + seed_base)) * tau / strip_count
            back = max(0.0, -cos(ang))
            mat_i = (alt_mat, dark_mat, patch_mat, main_mat)[i % 4]
            top_y = 1445 - 35 * (i % 3) - 25 * abs(sin(ang))
            strip_len = (230 if is_scout else 190) + 110 * back + 55 * abs(sin(i * 1.9 + seed_base))
            half_w = 30.0 + 12.0 * abs(cos(i * 2.3))
            def make_top(a0=ang, y0=top_y):
                def fn(off: float):
                    w, d, z = profile(TORSO, y0)
                    a = a0 + off / max(120.0, w + 25.0)
                    p = roundel(a, y0, w + 28.0, d + 26.0, z)
                    nrm = Vector((sin(a), 0.0, cos(a))).normalized()
                    tan = Vector((cos(a), 0.0, -sin(a))).normalized()
                    return p, tan, nrm
                return fn
            add_shaggy_strip(c, mat_i, spine, make_top(), strip_len, half_w,
                             out_flare=34.0 + 18.0 * back, sway=14.0 * sin(i * 3.1), seed=seed_base + i * 1.7)

        # 5. Double-wrapped twisted coarse hemp rope waist belt + dangling knotted rope & hip tatters!
        for b_off in (-16.0, 14.0):
            pts = [rag_trunk(t, 1054 + b_off + 10.0 * sin(t * 2.0 + b_off), 22.0, seed_base)
                   for t in samples(-pi, pi, 36)[:-1]]
            c.cord("rag_hemp", spine, pts, 9.5, sides=6, closed=True)
        # Hanging knotted rope tails on the hip.
        for s_off, drop_len in ((0.28, 220.0), (0.42, 175.0)):
            p0 = rag_trunk(s_off, 1044, 28.0, seed_base)
            n0 = Vector((sin(s_off), 0.0, cos(s_off)))
            c.cord("rag_hemp", "pelvis", [
                p0,
                p0 + n0 * 14.0 + Vector((6, -drop_len * 0.35, 0)),
                p0 + n0 * 24.0 + Vector((-4, -drop_len * 0.72, 0)),
                p0 + n0 * 30.0 + Vector((8, -drop_len, 0)),
            ], [9.0, 7.5, 6.5, 4.0], sides=6)

        # Waist ragged hip tatters hanging over thighs.
        for i in range(8):
            ang = -pi + (i + 0.5) * tau / 8.0
            mat_h = (dark_mat, alt_mat, patch_mat)[i % 3]
            def make_hip(a0=ang):
                def fn(off: float):
                    w, d, z = profile(TORSO, 1025)
                    a = a0 + off / max(130.0, w + 18.0)
                    p = roundel(a, 1025, w + 18.0, d + 18.0, z)
                    nrm = Vector((sin(a), 0.0, cos(a))).normalized()
                    tan = Vector((cos(a), 0.0, -sin(a))).normalized()
                    return p, tan, nrm
                return fn
            add_shaggy_strip(c, mat_h, "pelvis", make_hip(),
                             165.0 + 48.0 * abs(sin(i * 2.4 + seed_base)),
                             34.0, out_flare=28.0, sway=10.0 * cos(i * 1.9), seed=seed_base + 40 + i)

        # 6. Torn ragged short/mid-bicep sleeves (exposing bare skin forearms from Armor_Naked_Hands!).
        sleeve_meas = [(135, 78, 1456), (192, 96, 1452), (245, 97, 1447), (305, 88, 1438), (355, 80, 1435)]
        for sign, side in SIDES:
            bind = arm(side)
            end_x = 315.0 if is_scout else 350.0
            xs = [135, 192, 245, 290, end_x]
            def sleeve_fn(t: float, x: float) -> Vector:
                r, y = profile(sleeve_meas, x)
                fray = smooth(230, end_x, x)
                jag_x = x - fray * (28.0 * abs(sin(5 * t + sign)) + 16.0 * abs(cos(9 * t)))
                rr = r + 7.0 + fray * (14.0 + 8.0 * sin(7 * t + sign))
                return Vector((sign * jag_x, y + sin(t) * rr, -69 + cos(t) * rr * 0.94))
            c.sweep(main_mat, bind, xs, sleeve_fn, n=22, flip=sign > 0)
            # Ragged shoulder scrap hanging off the upper arm!
            for k in range(2):
                def sh_flap(t: float, v: float) -> Vector:
                    x = lerp(148 + k * 28, 285 + k * 34, v)
                    jag = 26 * abs(sin(6 * t + k * 1.8)) * v
                    r = 104 - k * 8 + 16 * v + 6 * cos(8 * t)
                    return Vector((sign * (x + jag), 1455 + sin(t) * r, -64 + cos(t) * r * 0.95))
                c.sweep(alt_mat if k == 0 else dark_mat, bind, [0.0, 0.35, 0.72, 1.0],
                        sh_flap, n=18, arc=(-0.35, pi + 0.35), flip=sign > 0)
        return c

    # -----------------------------------------------------------------------
    # HANDS PIECES (Frayed spiral forearm cloth wraps & ragged hand bindings)
    # -----------------------------------------------------------------------
    def build_rag_hands(wrap_mat: str, trim_mat: str) -> Cut:
        c = Cut()
        forearm = [(515, 79, 1443), (560, 74, 1444), (618, 60, 1446), (675, 48, 1448), (712, 45, 1447)]
        for sign, side in SIDES:
            bind = arm(side)
            # Overlapping spiral cloth bandage strips up the forearm & wrist.
            for idx in range(5):
                x0 = 528.0 + idx * 36.0
                mat_i = wrap_mat if idx % 2 == 0 else trim_mat
                def band(t: float, v: float) -> Vector:
                    x = x0 + v * 42.0 + 10.0 * sin(t + idx * 1.3)
                    r, y = profile(forearm, x)
                    pad = 5.5 + 3.5 * sin(pi * v) + 2.5 * cos(t * 6 + idx)
                    return Vector((sign * x, y + (r + pad) * sin(t), -66 + (r * 0.94 + pad) * cos(t)))
                c.sweep(mat_i, bind, [0.0, 0.25, 0.75, 1.0], band, n=18, flip=sign > 0)
            # Twine tie cords around forearm & wrist.
            for x_tie in (555.0, 668.0):
                r, y = profile(forearm, x_tie)
                pts = [Vector((sign * (x_tie + 5 * sin(t)), y + (r + 9) * sin(t), -66 + (r * 0.94 + 9) * cos(t)))
                       for t in samples(-pi, pi, 18)[:-1]]
                c.cord("rag_hemp", bind, pts, 3.6, sides=5, closed=True)
            # Loose frayed rag strip dangling from the wrist bandage.
            p_w = Vector((sign * 648.0, 1396.0, -64.0))
            c.cord(wrap_mat, bind, [
                p_w,
                p_w + Vector((-sign * 14, -46, 8)),
                p_w + Vector((-sign * 22, -98, -4)),
            ], [9.5, 7.0, 1.8], sides=5)
        return c

    # -----------------------------------------------------------------------
    # LEGS PIECES (Shaggy patched ragged breeches + shredded thigh tatters)
    # -----------------------------------------------------------------------
    def build_rag_legs(main_mat: str, alt_mat: str, dark_mat: str, seed_base: float) -> Cut:
        c = Cut()
        c.rings(dark_mat, "pelvis", [
            (839, 168, 114, -39), (875, 186, 134, -38), (945, 182, 140, -34),
            (1005, 170, 134, -30), (1054, 154, 114, -24),
        ])
        for sign, side in SIDES:
            bind = leg(side)
            # Loose, wrinkled, mud-grimed ragged trousers down to lower shin.
            def trouser(t: float, y: float) -> Vector:
                bag = 11.0 + 7.0 * sin(t * 7 + y * 0.015 + seed_base) * smooth(960, 260, y)
                jag = (22.0 * abs(sin(6 * t + sign)) + 12.0 * abs(cos(11 * t))) * smooth(320, 165, y)
                return hose(sign, t, max(115.0, y - jag), bag)
            c.sweep(main_mat, bind, [r[0] for r in HOSE if r[0] >= 140], trouser, n=22)

            # Torn patched knee & thigh rag overlays.
            for y0, y1, m_p in ((500, 660, alt_mat), (690, 860, dark_mat)):
                def patch_leg(t: float, v: float) -> Vector:
                    yy = lerp(y0, y1, v) - 18.0 * abs(sin(5 * t + seed_base)) * (1.0 - v)
                    return hose(sign, t, yy, 18.0 + 4.0 * sin(pi * v))
                arc = (-1.1, 1.1) if sign > 0 else (-1.1, 1.1)
                c.sweep(m_p, bind, [0.0, 0.35, 0.75, 1.0], patch_leg, n=14, arc=arc)

            # Spiral ragged cloth shin puttees tied with hemp twine!
            for idx in range(4):
                y_w = 175.0 + idx * 62.0
                def puttee(t: float, v: float) -> Vector:
                    yy = y_w + v * 54.0 + 14.0 * sin(t + idx * 1.5)
                    return hose(sign, t, yy, 14.0 + 4.0 * sin(pi * v))
                c.sweep(alt_mat if idx % 2 == 0 else dark_mat, bind, [0.0, 0.3, 0.7, 1.0], puttee, n=20)
            for y_cord in (235.0, 385.0):
                pts = [hose(sign, t, y_cord + 10 * sin(t), 20.0) for t in samples(-pi, pi, 18)[:-1]]
                c.cord("rag_hemp", bind, pts, 3.8, sides=5, closed=True)
        return c

    # -----------------------------------------------------------------------
    # FEET PIECES (Shaggy rag-wrapped peasant boots / foot bindings)
    # -----------------------------------------------------------------------
    def build_rag_feet(wrap_mat: str, sole_mat: str) -> Cut:
        c = Cut()
        foot_rows = [
            (0, 56, 134, 4), (24, 58, 136, 4), (56, 55, 122, -6),
            (88, 53, 94, -36), (126, 54, 72, -68), (178, 58, 68, -74),
            (238, 63, 72, -70),
        ]
        for sign, side in SIDES:
            bind = leg(side)
            def boot_wrap(t: float, row) -> Vector:
                y, w, d, z = row
                wrinkle = 3.5 * sin(t * 7 + y * 0.03)
                return roundel(t, y, w + wrinkle, d + wrinkle, z, sign * 116)
            c.sweep(wrap_mat, bind, foot_rows, boot_wrap, n=20)
            # Thick dark rawhide/mud sole band + heel cap.
            c.sweep(sole_mat, bind, [(0, 60, 139, 4), (28, 61, 140, 4)], boot_wrap, n=20)
            # Crisscross hemp twine foot bindings around instep & ankle.
            for row in foot_rows[2:6]:
                y, w, d, z = row
                pts = [roundel(t, y + 6 * sin(t), w + 5.5, d + 5.5, z, sign * 116)
                       for t in samples(-pi, pi, 18)[:-1]]
                c.cord("rag_hemp", bind, pts, 3.8, sides=5, closed=True)
        return c

    specs = [
        ("Rags_Levy_Head", build_levy_head()),
        ("Rags_Levy_Chest", build_rag_chest("rag_ash", "rag_ash_dark", "rag_rust", "rag_flax_dark", 1.1, False)),
        ("Rags_Levy_Hands", build_rag_hands("rag_flax_dark", "rag_ash")),
        ("Rags_Levy_Legs", build_rag_legs("rag_ash", "rag_rust", "rag_ash_dark", 2.3)),
        ("Rags_Levy_Feet", build_rag_feet("rag_ash_dark", "rag_hemp")),
        ("Rags_Scout_Head", build_scout_head()),
        ("Rags_Scout_Chest", build_rag_chest("rag_flax", "rag_moss", "rag_moss_dark", "rag_flax_dark", 4.7, True)),
        ("Rags_Scout_Hands", build_rag_hands("rag_flax", "rag_moss_dark")),
        ("Rags_Scout_Legs", build_rag_legs("rag_moss", "rag_flax_dark", "rag_moss_dark", 5.9)),
        ("Rags_Scout_Feet", build_rag_feet("rag_moss_dark", "rag_hemp")),
        ("Rags_Mage_Head", build_mage_head()),
        ("Rags_Mage_Chest", build_rag_chest("rag_grey", "rag_grey_dark", "rag_grey_pale", "rag_ash_dark", 7.3, True)),
        ("Rags_Mage_Hands", build_rag_hands("rag_grey_pale", "rag_grey_dark")),
        ("Rags_Mage_Legs", build_rag_legs("rag_grey", "rag_grey_dark", "rag_ash_dark", 8.1)),
        ("Rags_Mage_Feet", build_rag_feet("rag_grey_dark", "rag_hemp")),
    ]

    meta = {"asset": OUTPUT.name, "pieces": {}}
    total_tris = 0
    for name, cut in specs:
        obj = cut.finish(name, rig, paint)
        tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
        total_tris += tris
        meta["pieces"][name] = {"triangles": tris, "vertices": len(obj.data.vertices)}
        print(f"RAGS_OK {name} tris={tris} verts={len(obj.data.vertices)}", flush=True)

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUTPUT),
        export_format="GLB",
        export_yup=True,
        export_skins=True,
        export_animations=False,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_tangents=True,
    )
    meta["total_triangles"] = total_tris
    OUTPUT.with_suffix(".json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"RAGS_TOTAL tris={total_tris} -> {OUTPUT}", flush=True)


def main() -> None:
    if _in_blender():
        _build_in_blender()
        return
    print("RAGS_PAINT", flush=True)
    _paint_textures()
    from build_makeshift_armor import blender_path
    cmd = [
        str(blender_path()),
        "--background",
        "--factory-startup",
        "--python-exit-code", "1",
        "--python", str(Path(__file__).resolve()),
    ]
    print("RAGS_BLENDER", flush=True)
    subprocess.run(cmd, cwd=ROOT, check=True)


if __name__ == "__main__":
    main()
