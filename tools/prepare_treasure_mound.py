"""Author the Gilded Sunken Treasure Mound & Giant Pirate Chest prop for Blood Champions.

Blender 5.1+:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_treasure_mound.py

Authoring space: metres, +X left, -X right, +Y forward (chest front), +Z up.
glTF export (export_yup=True) converts to Godot: +X left, +Y up, -Z forward.

Outputs:
    assets/props/treasure_mound/ironwood_treasure_mound.glb
    assets/props/treasure_mound/ironwood_treasure_mound.json
"""
from __future__ import annotations

import hashlib
import json
import math
import random
import struct
import sys
from math import cos, pi, sin, sqrt, tau
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface as field  # noqa: E402

ROOT = TOOLS.parent
OUT_GLB = ROOT / "assets/props/treasure_mound/ironwood_treasure_mound.glb"
OUT_JSON = OUT_GLB.with_suffix(".json")
WORK = ROOT / ".runtime/treasure_mound"
TEX_DIR = WORK / "textures"

NAME = "TreasureMound"
SEED = 51829
ATLAS_SIZE = 1024

MAT_GOLD = "Treasure_Gold"
MAT_WOOD = "Treasure_Wood"
MAT_IRON = "Treasure_Iron"
MAT_GEMS = "Treasure_Gems"
MAT_ORDER = (MAT_GOLD, MAT_WOOD, MAT_IRON, MAT_GEMS)

# 3D rest-space registries for rich multi-material regions within the 4 PBR atlases
BARNACLE_ZONES: list[tuple[float, float, float, float]] = []
KELP_ZONES: list[tuple[float, float, float, float]] = []
SEAM_GLOW_BOX = ((-0.88, 0.88), (0.36, 0.68), (1.18, 1.44))  # front cracked-lid spectral seam!


# ---------------------------------------------------------------------------
# Helpers


def hash01(v: float, salt: float = 0.0) -> float:
    x = sin(v * 127.1 + salt * 311.7 + SEED * 0.009) * 43758.5453123
    return x - math.floor(x)


def frame_basis(tangent: Vector, hint: Vector = Vector((1.0, 0.0, 0.0))) -> tuple[Vector, Vector]:
    t = tangent.normalized()
    ref = hint
    if abs(t.dot(ref)) > 0.92:
        ref = Vector((0.0, 0.0, 1.0)) if abs(t.z) < 0.92 else Vector((0.0, 1.0, 0.0))
    b = t.cross(ref).normalized()
    a = b.cross(t).normalized()
    return a, b


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0
    BARNACLE_ZONES.clear()
    KELP_ZONES.clear()


def set_active(obj: bpy.types.Object) -> None:
    for other in bpy.context.selected_objects:
        other.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


class MeshBuilder:
    """Clean watertight mesh builder for static props."""

    def __init__(self, mat_name: str):
        self.mat_name = mat_name
        self.verts: list[Vector] = []
        self.faces: list[tuple[int, ...]] = []
        self.flat_flags: list[bool] = []

    def add_vert(self, p: Vector | tuple[float, float, float]) -> int:
        idx = len(self.verts)
        self.verts.append(Vector(p))
        return idx

    def add_ring(self, pts: list[Vector]) -> list[int]:
        return [self.add_vert(p) for p in pts]

    def add_face(self, verts: tuple[int, ...], flat: bool = False) -> None:
        self.faces.append(verts)
        self.flat_flags.append(flat)

    def bridge(self, a: list[int], b: list[int], flat: bool = False) -> None:
        n = len(a)
        for i in range(n):
            j = (i + 1) % n
            self.add_face((a[i], a[j], b[j], b[i]), flat=flat)

    def cap_ring(self, ring: list[int], center: Vector, flip: bool = False, flat: bool = False) -> None:
        c = self.add_vert(center)
        n = len(ring)
        for i in range(n):
            j = (i + 1) % n
            self.add_face((c, ring[j], ring[i]) if flip else (c, ring[i], ring[j]), flat=flat)

    def loft(self, rows: list[list[Vector]], cap_start: bool = True, cap_end: bool = True,
             flat: bool = False) -> list[list[int]]:
        rings = [self.add_ring(pts) for pts in rows]
        for i in range(len(rings) - 1):
            self.bridge(rings[i], rings[i + 1], flat=flat)
        if cap_start:
            c0 = sum(rows[0], Vector()) / len(rows[0])
            self.cap_ring(rings[0], c0, flip=True, flat=flat)
        if cap_end:
            c1 = sum(rows[-1], Vector()) / len(rows[-1])
            self.cap_ring(rings[-1], c1, flip=False, flat=flat)
        return rings

    def add_box(self, center: Vector, size: tuple[float, float, float],
                rot: Quaternion | None = None, bevel: float = 0.0, flat: bool = True) -> None:
        hx, hy, hz = size[0] * 0.5, size[1] * 0.5, size[2] * 0.5
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        if bevel <= 1e-5:
            corners = [
                Vector((-hx, -hy, -hz)), Vector((hx, -hy, -hz)),
                Vector((hx, hy, -hz)), Vector((-hx, hy, -hz)),
                Vector((-hx, -hy, hz)), Vector((hx, -hy, hz)),
                Vector((hx, hy, hz)), Vector((-hx, hy, hz)),
            ]
            ids = [self.add_vert(center + q @ c) for c in corners]
            for f in (
                (ids[0], ids[3], ids[2], ids[1]),
                (ids[4], ids[5], ids[6], ids[7]),
                (ids[0], ids[1], ids[5], ids[4]),
                (ids[1], ids[2], ids[6], ids[5]),
                (ids[2], ids[3], ids[7], ids[6]),
                (ids[3], ids[0], ids[4], ids[7]),
            ):
                self.add_face(f, flat=flat)
        else:
            b = min(bevel, hx * 0.35, hy * 0.35, hz * 0.35)
            rows = []
            for zr, sx_r, sy_r in (
                (-hz, hx - b, hy - b),
                (-hz + b, hx, hy),
                (hz - b, hx, hy),
                (hz, hx - b, hy - b),
            ):
                pts = [
                    center + q @ Vector((-sx_r, -sy_r, zr)),
                    center + q @ Vector((sx_r, -sy_r, zr)),
                    center + q @ Vector((sx_r, sy_r, zr)),
                    center + q @ Vector((-sx_r, sy_r, zr)),
                ]
                rows.append(pts)
            self.loft(rows, cap_start=True, cap_end=True, flat=flat)

    def add_cylinder(self, center: Vector, r_bot: float, r_top: float, height: float,
                     sides: int = 8, rot: Quaternion | None = None, flat: bool = False) -> None:
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        hz = height * 0.5
        r0 = [center + q @ Vector((r_bot * cos(tau * i / sides), r_bot * sin(tau * i / sides), -hz)) for i in range(sides)]
        r1 = [center + q @ Vector((r_top * cos(tau * i / sides), r_top * sin(tau * i / sides), hz)) for i in range(sides)]
        self.loft([r0, r1], cap_start=True, cap_end=True, flat=flat)

    def add_sphere(self, center: Vector, radii: tuple[float, float, float],
                   segs: int = 8, rings: int = 4, rot: Quaternion | None = None, flat: bool = False) -> None:
        rx, ry, rz = radii
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        rows = []
        for r in range(1, rings):
            phi = pi * r / rings
            sp, cp = sin(phi), cos(phi)
            rows.append([center + q @ Vector((rx * sp * cos(tau * s / segs), ry * sp * sin(tau * s / segs), rz * cp)) for s in range(segs)])
        ring_ids = [self.add_ring(pts) for pts in rows]
        for i in range(len(ring_ids) - 1):
            self.bridge(ring_ids[i], ring_ids[i + 1], flat=flat)
        self.cap_ring(ring_ids[0], center + q @ Vector((0.0, 0.0, rz)), flip=True, flat=flat)
        self.cap_ring(ring_ids[-1], center + q @ Vector((0.0, 0.0, -rz)), flip=False, flat=flat)

    def add_gem(self, center: Vector, rx: float, ry: float, rz: float,
                rot: Quaternion | None = None, sides: int = 6) -> None:
        """Crisp faceted emerald/ruby/sapphire cut gemstone."""
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        mid_r = [center + q @ Vector((rx * cos(tau * i / sides), ry * sin(tau * i / sides), 0.0)) for i in range(sides)]
        top_r = [center + q @ Vector((rx * 0.58 * cos(tau * i / sides), ry * 0.58 * sin(tau * i / sides), rz * 0.62)) for i in range(sides)]
        bot_r = [center + q @ Vector((rx * 0.45 * cos(tau * i / sides), ry * 0.45 * sin(tau * i / sides), -rz * 0.55)) for i in range(sides)]
        self.loft([bot_r, mid_r, top_r], cap_start=True, cap_end=True, flat=True)

    def tube(self, path: list[Vector], radii: list[float] | list[tuple[float, float]],
             sides: int = 6, hint: Vector = Vector((1.0, 0.0, 0.0)),
             cap_start: bool = True, cap_end: bool = True, flat: bool = False) -> None:
        n_pts = len(path)
        rows = []
        prev_a = None
        for i, p in enumerate(path):
            if i == 0:
                tang = (path[1] - p).normalized()
            elif i == n_pts - 1:
                tang = (p - path[i - 1]).normalized()
            else:
                tang = (path[i + 1] - path[i - 1]).normalized()
            if prev_a is None:
                a, b = frame_basis(tang, hint)
            else:
                a = prev_a - tang * prev_a.dot(tang)
                if a.length < 1e-5:
                    a, b = frame_basis(tang, hint)
                else:
                    a.normalize()
                    b = tang.cross(a).normalized()
            prev_a = a
            r = radii[i]
            ra, rb = (r, r) if isinstance(r, (int, float)) else (r[0], r[1])
            pts = [p + a * (ra * cos(tau * j / sides)) + b * (rb * sin(tau * j / sides)) for j in range(sides)]
            rows.append(pts)
        self.loft(rows, cap_start=cap_start, cap_end=cap_end, flat=flat)

    def torus_link(self, center: Vector, axis_major: Vector, axis_minor: Vector,
                   half_len: float, radius_ring: float, wire_r: float,
                   segs_ring: int = 8, segs_wire: int = 5) -> None:
        u = axis_major.normalized()
        v = axis_minor.normalized()
        n = u.cross(v).normalized()
        v = n.cross(u).normalized()
        pts_c = []
        for i in range(segs_ring):
            ang = tau * i / segs_ring
            ca, sa = cos(ang), sin(ang)
            stretch = half_len * (1.0 if ca >= 0 else -1.0) * (abs(ca) ** 0.55)
            pts_c.append(center + u * (stretch + radius_ring * ca) + v * (radius_ring * sa))
        rings = []
        for i in range(segs_ring):
            p = pts_c[i]
            tang = (pts_c[(i + 1) % segs_ring] - pts_c[(i - 1) % segs_ring]).normalized()
            out_dir = tang.cross(n).normalized()
            rings.append(self.add_ring([p + (out_dir * cos(tau * j / segs_wire) + n * sin(tau * j / segs_wire)) * wire_r for j in range(segs_wire)]))
        for i in range(segs_ring):
            self.bridge(rings[i], rings[(i + 1) % segs_ring], flat=False)

    def barnacle_cone(self, center: Vector, normal: Vector, base_r: float, height: float,
                      sides: int = 5, salt: float = 0.0) -> None:
        n = normal.normalized()
        u, v = frame_basis(n)
        layers = [
            (-height * 0.18, base_r * 1.10),
            (height * 0.35, base_r * 0.85),
            (height * 1.00, base_r * 0.42),
            (height * 0.48, base_r * 0.14),
        ]
        rings = []
        for li, (h_off, rad) in enumerate(layers):
            pts = []
            for s in range(sides):
                ang = tau * s / sides + salt
                flute = 1.0 + 0.14 * cos(ang * sides * 0.5 + salt)
                pts.append(center + n * h_off + (u * cos(ang) + v * sin(ang)) * (rad * flute))
            rings.append(self.add_ring(pts))
        for i in range(len(rings) - 1):
            self.bridge(rings[i], rings[i + 1], flat=(i in (0, 1)))
        self.cap_ring(rings[0], center - n * (height * 0.22), flip=True)
        self.cap_ring(rings[-1], center + n * (height * 0.36), flip=False)
        BARNACLE_ZONES.append((center.x, center.y, center.z, max(base_r, height) * 1.35))

    def to_object(self, mat: bpy.types.Material) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(self.mat_name)
        mesh.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        mesh.validate(verbose=False)
        mesh.update()
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        for poly, is_flat in zip(mesh.polygons, self.flat_flags):
            poly.use_smooth = not is_flat
        mesh.update()
        mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.mat_name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


# ---------------------------------------------------------------------------
# 1. Irregular Gleaming Mound of Thousands of Gold Coins + Spilled Plunder


def mound_height(x: float, y: float) -> float:
    """Analytic organic heaped gold-coin mound surface (footprint radius ~2.60 m,
    plateau around z ~ 0.68 m beneath chest, zero at perimeter)."""
    ang = math.atan2(y, x)
    # Irregular scalloped pirate hoard perimeter (radius ~2.35 .. 2.65 m)
    rad_limit = 2.46 + 0.16 * sin(ang * 3.0 + 0.6) + 0.10 * cos(ang * 5.0 - 0.9) + 0.06 * sin(ang * 7.0 + 1.4)
    r = sqrt(x * x + y * y)
    u = r / rad_limit
    if u >= 1.0:
        return 0.0
    # Steep central hoard pile tapering softly into scattered coin apron at water-line
    core = (1.0 - u * u) ** 1.45
    h = 0.74 * core
    # 3 secondary coin avalanche hillocks around the base of the chest!
    for lx, ly, lr, lh in (
        (0.95, 0.85, 0.95, 0.20),
        (-1.10, 0.65, 1.00, 0.18),
        (0.15, -1.05, 1.05, 0.22),
        (-0.55, 1.15, 0.85, 0.14),
    ):
        d2 = ((x - lx) ** 2 + (y - ly) ** 2) / (lr * lr)
        if d2 < 1.0:
            h += lh * ((1.0 - d2) ** 1.6) * (1.0 - 0.65 * u)
    # Bumpy coin-cluster silhouette undulation
    bumps = (
        0.042 * sin(x * 4.8 + y * 3.6) * cos(x * 3.1 - y * 4.5)
        + 0.025 * sin(x * 9.5 - y * 7.2 + 0.8)
    ) * (1.0 - u * u)
    return max(0.0, h + bumps)


def build_coin_mound_and_plunder(
    gold: MeshBuilder, wood: MeshBuilder, iron: MeshBuilder, gems: MeshBuilder
) -> None:
    rng = random.Random(SEED + 101)

    # A) Main Sculpted Heaped Gold Coin Mound (flush flat base at z = 0.000!)
    n_ang = 28
    n_rad = 9
    rows: list[list[Vector]] = []
    # Outer skirt sits solidly flush at z = 0.000
    for ri in range(n_rad):
        f = 1.0 - (ri / n_rad)  # 1.0 = outer edge -> ~0.11 = near top
        pts = []
        for j in range(n_ang):
            ang = tau * j / n_ang
            rad_limit = 2.46 + 0.16 * sin(ang * 3.0 + 0.6) + 0.10 * cos(ang * 5.0 - 0.9) + 0.06 * sin(ang * 7.0 + 1.4)
            r = rad_limit * (f ** 0.92)
            px, py = r * cos(ang), r * sin(ang)
            pz = 0.0 if ri == 0 else mound_height(px, py)
            pts.append(Vector((px, py, pz)))
        rows.append(pts)

    ring_ids = [gold.add_ring(pts) for pts in rows]
    for i in range(len(ring_ids) - 1):
        gold.bridge(ring_ids[i], ring_ids[i + 1], flat=False)
    # Close top plateau under chest & flat bottom disk at z = 0.000
    gold.cap_ring(ring_ids[-1], Vector((0.0, 0.0, mound_height(0.0, 0.0))), flip=False)
    gold.cap_ring(ring_ids[0], Vector((0.0, 0.0, 0.0)), flip=True)

    # B) Scattered Tilted Gold Coin Stacks & Spilled Coin Clusters across slopes & water-line!
    for si in range(20):
        ang = tau * (si + rng.uniform(-0.35, 0.35)) / 20.0
        dist = rng.uniform(0.95, 2.38)
        cx, cy = dist * cos(ang), dist * sin(ang)
        cz = mound_height(cx, cy)
        # Keep clear of chest core footprint
        if abs(cx) < 0.85 and abs(cy) < 0.52:
            continue
        r_coin = rng.uniform(0.058, 0.098)
        h_stack = rng.uniform(0.036, 0.118)
        tilt = Euler((rng.uniform(-0.42, 0.42), rng.uniform(-0.42, 0.42), rng.uniform(0, tau)), "XYZ").to_quaternion()
        gold.add_cylinder(
            Vector((cx, cy, max(h_stack * 0.42, cz + h_stack * 0.18))),
            r_coin, r_coin * 0.96, h_stack, sides=6, rot=tilt, flat=True,
        )

    # C) 3 Ornate Spilled Gold Goblets / Chalices half-buried in the gold slopes!
    chalice_specs = [
        (Vector((1.22, 0.95, mound_height(1.22, 0.95) + 0.06)), Euler((1.15, 0.25, -0.65), "XYZ").to_quaternion(), 1.05),
        (Vector((-1.34, 0.72, mound_height(-1.34, 0.72) + 0.05)), Euler((-1.05, 0.38, 0.82), "XYZ").to_quaternion(), 0.95),
        (Vector((0.55, -1.35, mound_height(0.55, -1.35) + 0.06)), Euler((1.28, -0.20, 2.40), "XYZ").to_quaternion(), 1.00),
    ]
    for c_pos, c_rot, sc in chalice_specs:
        profile = [
            (-0.18, 0.095), (-0.13, 0.034), (-0.01, 0.028),
            (0.05, 0.068), (0.17, 0.118), (0.19, 0.104), (0.09, 0.076),
        ]
        c_rows = []
        for pz_l, rad in profile:
            pts = [c_pos + c_rot @ Vector((rad * sc * cos(tau * k / 8), rad * sc * sin(tau * k / 8), pz_l * sc)) for k in range(8)]
            c_rows.append(pts)
        gold.loft(c_rows, cap_start=True, cap_end=True, flat=False)

    # D) Jeweled Golden Pirate Crown resting prominently on the front-right slope!
    cr_x, cr_y = -0.78, 1.24
    cr_c = Vector((cr_x, cr_y, mound_height(cr_x, cr_y) + 0.09))
    cr_q = Euler((0.36, -0.28, 0.45), "XYZ").to_quaternion()
    n_c = 14
    cr_rows = []
    for ri, (zl, ro, ri_in) in enumerate((
        (-0.04, 0.165, 0.142),
        (0.04, 0.178, 0.154),
        (0.14, 0.202, 0.176),
    )):
        pts_o = []
        for k in range(n_c):
            ang = tau * k / n_c
            spike = 0.075 * (1.0 if (k % 2 == 0 and ri == 2) else 0.0)
            pts_o.append(cr_c + cr_q @ Vector((ro * cos(ang), ro * sin(ang), zl + spike)))
        cr_rows.append(pts_o)
    # Inner wall back down to close crown ring watertight
    for ri, (zl, ri_in) in enumerate(((0.12, 0.176), (-0.04, 0.142))):
        pts_i = []
        for k in range(n_c):
            ang = tau * k / n_c
            spike = 0.065 * (1.0 if (k % 2 == 0 and ri == 0) else 0.0)
            pts_i.append(cr_c + cr_q @ Vector((ri_in * cos(ang), ri_in * sin(ang), zl + spike)))
        cr_rows.append(pts_i)
    rings_cr = [gold.add_ring(pts) for pts in cr_rows]
    for i in range(len(rings_cr)):
        gold.bridge(rings_cr[i], rings_cr[(i + 1) % len(rings_cr)], flat=True)
    # Glowing cut gems embedded around the Crown headband!
    for k in range(0, n_c, 2):
        ang = tau * k / n_c
        gp = cr_c + cr_q @ Vector((0.184 * cos(ang), 0.184 * sin(ang), 0.035))
        gq = cr_q @ Quaternion((0.0, 0.0, 1.0), ang) @ Quaternion((0.0, 1.0, 0.0), pi * 0.5)
        gems.add_gem(gp, 0.028, 0.022, 0.024, rot=gq, sides=5)

    # E) Stacked Gold Bullion Ingots poking from front-left slope!
    for bx, by, bz_off, yaw in (
        (0.92, 1.32, 0.05, 0.55),
        (1.06, 1.24, 0.06, 0.25),
        (0.96, 1.28, 0.13, 0.92),
    ):
        bq = Euler((0.22, -0.18, yaw), "XYZ").to_quaternion()
        gold.add_box(Vector((bx, by, mound_height(bx, by) + bz_off)), (0.28, 0.13, 0.09), rot=bq, bevel=0.018, flat=True)

    # F) 16 Oversized Faceted Cut Rubies, Emeralds & Sapphires gleaming across the mound!
    gem_spots = [
        (0.18, 1.02, 0.072), (-0.26, 0.96, 0.068), (0.58, 1.48, 0.065),
        (-0.52, 1.62, 0.070), (1.42, 0.45, 0.064), (-1.48, 0.28, 0.066),
        (0.05, 1.56, 0.074), (1.12, -0.78, 0.060), (-1.18, -0.82, 0.064),
        (0.32, -1.55, 0.066), (-0.42, -1.42, 0.062), (0.78, 0.88, 0.060),
        (-0.98, 1.02, 0.058), (1.68, 1.05, 0.056), (-1.62, 1.15, 0.058),
        (0.00, 0.82, 0.076),
    ]
    for gi, (gx, gy, gs) in enumerate(gem_spots):
        gz = mound_height(gx, gy) + gs * 0.45
        gq = Euler((rng.uniform(-0.6, 0.6), rng.uniform(-0.6, 0.6), rng.uniform(0, tau)), "XYZ").to_quaternion()
        gems.add_gem(Vector((gx, gy, gz)), gs, gs * 0.84, gs * 0.95, rot=gq, sides=5)

    # G) Draped Rusted Iron Anchor Chain snaking heavily down the front-left slope into water!
    chain_pts = []
    for ci in range(13):
        f = ci / 12.0
        cx = 0.68 + 0.94 * f + 0.22 * sin(f * pi * 1.4)
        cy = 0.48 + 1.58 * f - 0.16 * cos(f * pi * 1.2)
        cz = max(0.055, mound_height(cx, cy) + 0.048)
        chain_pts.append(Vector((cx, cy, cz)))
    for ci in range(len(chain_pts) - 1):
        p0, p1 = chain_pts[ci], chain_pts[ci + 1]
        mid = p0.lerp(p1, 0.5)
        tang = (p1 - p0).normalized()
        up = Vector((0.0, 0.0, 1.0))
        side = tang.cross(up).normalized()
        minor = side if ci % 2 == 0 else up
        iron.torus_link(mid, tang, minor, half_len=0.050, radius_ring=0.060, wire_r=0.023,
                        segs_ring=6, segs_wire=4)

    # H) Water-Line Barnacle Clusters & Seaweed Fronds hugging the wet skirt (z = 0.00 .. 0.28 m)!
    for bi in range(10):
        ang = tau * (bi + 0.25) / 10.0
        rad_limit = 2.46 + 0.16 * sin(ang * 3.0 + 0.6) + 0.10 * cos(ang * 5.0 - 0.9) + 0.06 * sin(ang * 7.0 + 1.4)
        r = rad_limit * rng.uniform(0.76, 0.94)
        bx, by = r * cos(ang), r * sin(ang)
        bz = max(0.015, mound_height(bx, by))
        nrm = Vector((cos(ang) * 0.42, sin(ang) * 0.42, 0.90)).normalized()
        br = rng.uniform(0.060, 0.098)
        bh = rng.uniform(0.085, 0.140)
        wood.barnacle_cone(Vector((bx, by, bz)), nrm, br, bh, sides=5, salt=200.0 + bi * 3.1)
        if bi % 2 == 0:
            off = Vector((-sin(ang), cos(ang), 0.0)) * (br * 0.95)
            wood.barnacle_cone(Vector((bx, by, bz)) + off, (nrm + off * 2.0).normalized(), br * 0.62, bh * 0.64, sides=4, salt=240.0 + bi)

    # Wet glistening Seaweed Tendrils hugging the curved coin mound slope flush (zero floating sticks!)
    for ki in range(7):
        ang = tau * (ki + 0.5) / 7.0 + 0.22
        rad_limit = 2.46 + 0.16 * sin(ang * 3.0 + 0.6) + 0.10 * cos(ang * 5.0 - 0.9)
        pts_k = []
        for s in range(7):
            fs = s / 6.0
            rr = rad_limit * (0.72 + 0.27 * fs)
            wiggle = 0.16 * sin(fs * pi * 2.2 + ki * 1.3)
            kx = rr * cos(ang) - wiggle * sin(ang)
            ky = rr * sin(ang) + wiggle * cos(ang)
            kz = max(0.012, mound_height(kx, ky) + 0.008)
            pts_k.append(Vector((kx, ky, kz)))
            KELP_ZONES.append((kx, ky, kz, 0.09))
        wood.tube(pts_k, [(0.052, 0.010), (0.048, 0.010), (0.042, 0.009), (0.036, 0.009), (0.028, 0.008), (0.018, 0.007), (0.008, 0.004)],
                  sides=4, hint=Vector((0.0, 0.0, 1.0)))


# ---------------------------------------------------------------------------
# 2. Massive Ornate Dark-Oak & Hammered-Gold Pirate Captain's Treasure Chest
# Seated prominently atop the mound (z ~ 0.64 m .. 1.94 m, front facing +Y)


def build_giant_pirate_chest(
    gold: MeshBuilder, wood: MeshBuilder, iron: MeshBuilder, gems: MeshBuilder
) -> None:
    """Hero Pirate Captain's Treasure Chest (width 1.76 m, depth 1.12 m, z 0.62 .. 1.94 m):
    dark-oak planked body, arched iron-studded vaulted lid slightly cracked open (~8 deg),
    hammered-gold vault straps, corner brackets, side ring handles, ornate brass lockplate,
    and glowing spectral green-gold treasure seam shining out beneath the lid!"""
    base_z = 0.66
    w = 1.78
    d = 1.14
    body_h = 0.70
    lid_z = base_z + body_h  # 1.36 m
    dome_h = 0.58            # lid apex ~1.94..1.98 m with tilt & straps!

    # Slight settled heroic pirate tilt (~2.5 deg) so chest feels heavy & nestled in coins
    chest_pivot = Vector((0.0, 0.0, base_z))
    chest_q = Euler((0.03, -0.04, 0.06), "XYZ").to_quaternion()

    def xf(p: Vector) -> Vector:
        return chest_pivot + chest_q @ (p - chest_pivot)

    def xq(q: Quaternion) -> Quaternion:
        return chest_q @ q

    # A) Dark-Oak Chest Carcass & Beveled Timber Plinth (z = 0.66 .. 1.36 m)
    wood.add_box(xf(Vector((0.0, 0.0, base_z + body_h * 0.5))), (w - 0.06, d - 0.06, body_h), rot=chest_q, bevel=0.0)
    # Heavy oak base plinth flaring into the gold mound
    wood.add_box(xf(Vector((0.0, 0.0, base_z + 0.055))), (w + 0.12, d + 0.12, 0.11), rot=chest_q, bevel=0.016)

    # Individual recessed horizontal oak planks on front (+Y) & back (-Y) faces!
    n_planks = 4
    p_gap = 0.012
    p_h = (body_h - 0.12 - p_gap * (n_planks - 1)) / n_planks
    for sy in (1.0, -1.0):
        for i in range(n_planks):
            pz = base_z + 0.11 + p_h * 0.5 + i * (p_h + p_gap)
            wood.add_box(xf(Vector((0.0, sy * (d * 0.5 - 0.015), pz))),
                         (w - 0.08, 0.052, p_h), rot=chest_q, bevel=0.0)
    # Side panel oak planks (+X and -X)
    for sx in (1.0, -1.0):
        for i in range(n_planks):
            pz = base_z + 0.11 + p_h * 0.5 + i * (p_h + p_gap)
            wood.add_box(xf(Vector((sx * (w * 0.5 - 0.015), 0.0, pz))),
                         (0.052, d - 0.08, p_h), rot=chest_q, bevel=0.0)

    # B) Glowing Spectral Green-Gold Treasure Hoard & Crisp Cracked-Lid Seam!
    gems.add_box(xf(Vector((0.0, 0.02, lid_z + 0.015))), (w - 0.16, d - 0.14, 0.11), rot=chest_q, bevel=0.0, flat=False)
    gems.add_box(xf(Vector((0.0, d * 0.5 - 0.032, lid_z + 0.032))), (w - 0.16, 0.085, 0.062), rot=chest_q, bevel=0.0, flat=False)

    # C) Arched Barrel-Vaulted Lid — Cracked Open ~7.5 degrees around Rear Hinge (-Y)!
    hinge = Vector((0.0, -d * 0.5, lid_z))
    lid_open_q = Quaternion((1.0, 0.0, 0.0), -0.132)  # unmistakable glowing spectral green-gold seam!

    def x_lid(p: Vector) -> Vector:
        return xf(hinge + lid_open_q @ (p - hinge))

    def q_lid(q: Quaternion) -> Quaternion:
        return chest_q @ lid_open_q @ q

    def lid_arc(t: float, rad_off: float = 0.0) -> Vector:
        # t=0 -> front (+Y), t=pi/2 -> top apex (+Z), t=pi -> back (-Y)
        ry = d * 0.5 + rad_off
        rz = dome_h + rad_off
        return Vector((0.0, ry * cos(t), lid_z + rz * sin(t)))

    # Sculpted vaulted dark-oak lid staves (9 arched planks running full width X)
    n_staves = 9
    for si in range(n_staves):
        t0 = pi * (si + 0.04) / n_staves
        t1 = pi * (si + 0.96) / n_staves
        tm = 0.5 * (t0 + t1)
        p_out0 = lid_arc(t0, 0.0)
        p_out1 = lid_arc(t1, 0.0)
        p_in0 = lid_arc(t0, -0.065)
        p_in1 = lid_arc(t1, -0.065)
        row_l = [x_lid(Vector((-w * 0.5 + 0.03, p.y, p.z))) for p in (p_out0, p_out1, p_in1, p_in0)]
        row_r = [x_lid(Vector((w * 0.5 - 0.03, p.y, p.z))) for p in (p_out0, p_out1, p_in1, p_in0)]
        wood.loft([row_l, row_r], cap_start=True, cap_end=True, flat=True)

    # Solid vaulted end-cheeks closing both sides (+X/-X) of the arched lid
    for sx in (1.0, -1.0):
        n_arc = 10
        x_in = sx * (w * 0.5 - 0.06)
        x_out = sx * (w * 0.5 + 0.005)
        pts_in = [x_lid(Vector((x_in, lid_arc(pi * k / (n_arc - 1)).y, lid_arc(pi * k / (n_arc - 1)).z))) for k in range(n_arc)]
        pts_out = [x_lid(Vector((x_out, lid_arc(pi * k / (n_arc - 1)).y, lid_arc(pi * k / (n_arc - 1)).z))) for k in range(n_arc)]
        if sx < 0:
            wood.loft([pts_out, pts_in], cap_start=True, cap_end=True, flat=True)
        else:
            wood.loft([pts_in, pts_out], cap_start=True, cap_end=True, flat=True)

    # D) 3 Sweeping Hammered-Gold Vault Straps + Ornate Rim Bands + Iron Dome Studs!
    strap_xs = (-w * 0.44, 0.0, w * 0.44)
    for sx_pos in strap_xs:
        sw = 0.13 if abs(sx_pos) > 0.1 else 0.15
        # Lower body straps (front & back vertical hammered-gold bands)
        for sy in (1.0, -1.0):
            gold.add_box(xf(Vector((sx_pos, sy * (d * 0.5 + 0.016), base_z + body_h * 0.5))),
                         (sw, 0.044, body_h + 0.02), rot=chest_q, bevel=0.0)
            # Bold forged iron rivets hammered into body straps
            for rz in (base_z + 0.18, base_z + 0.36, base_z + 0.54):
                iron.add_sphere(xf(Vector((sx_pos, sy * (d * 0.5 + 0.040), rz))), (0.025, 0.018, 0.025), segs=4, rings=2, rot=chest_q, flat=True)

        # Arched lid gold vault strap curving cleanly over the dome!
        n_s = 10
        s_rows = []
        for k in range(n_s):
            t = pi * k / (n_s - 1)
            pi_in = lid_arc(t, 0.002)
            pi_out = lid_arc(t, 0.042)
            pts = [
                x_lid(Vector((sx_pos - sw * 0.5, pi_out.y, pi_out.z))),
                x_lid(Vector((sx_pos + sw * 0.5, pi_out.y, pi_out.z))),
                x_lid(Vector((sx_pos + sw * 0.5, pi_in.y, pi_in.z))),
                x_lid(Vector((sx_pos - sw * 0.5, pi_in.y, pi_in.z))),
            ]
            s_rows.append(pts)
        gold.loft(s_rows, cap_start=True, cap_end=True, flat=True)

        # Marching row of forged Iron Studs across the arched lid strap!
        for k in range(1, 6):
            t = pi * k / 6.0
            sp = lid_arc(t, 0.044)
            iron.add_sphere(x_lid(Vector((sx_pos, sp.y, sp.z))), (0.026, 0.026, 0.026), segs=4, rings=2, rot=q_lid(Quaternion()), flat=True)

    # Hammered-Gold Rim Framing Bands along top edge of chest body & bottom rim of lid!
    for sy in (1.0, -1.0):
        gold.add_box(xf(Vector((0.0, sy * (d * 0.5 + 0.010), lid_z - 0.03))), (w + 0.06, 0.045, 0.070), rot=chest_q, bevel=0.0)
        gold.add_box(x_lid(Vector((0.0, sy * (d * 0.5 + 0.014), lid_z + 0.032))), (w + 0.06, 0.048, 0.068), rot=q_lid(Quaternion()), bevel=0.0)
    for sx in (1.0, -1.0):
        gold.add_box(xf(Vector((sx * (w * 0.5 + 0.010), 0.0, lid_z - 0.03))), (0.045, d + 0.06, 0.070), rot=chest_q, bevel=0.0)
        gold.add_box(x_lid(Vector((sx * (w * 0.5 + 0.014), 0.0, lid_z + 0.032))), (0.048, d + 0.06, 0.068), rot=q_lid(Quaternion()), bevel=0.0)
        # Iron inner reinforcing lip strip
        iron.add_box(xf(Vector((sx * (w * 0.5 + 0.012), 0.0, base_z + 0.14))), (0.042, d + 0.05, 0.055), rot=chest_q, bevel=0.0)

    # Ornate Stepped Hammered-Gold Corner Brackets on all 4 corners!
    for sx in (1.0, -1.0):
        for sy in (1.0, -1.0):
            gold.add_box(xf(Vector((sx * (w * 0.5 + 0.008), sy * (d * 0.5 + 0.008), base_z + body_h * 0.5))),
                         (0.11, 0.11, body_h + 0.03), rot=chest_q, bevel=0.0)

    # E) Gleaming Ornate Brass/Gold Front Lockplate, Keyhole Crest & Broken Hasp!
    lp_c = xf(Vector((0.0, d * 0.5 + 0.042, lid_z - 0.14)))
    gold.add_box(lp_c, (0.30, 0.048, 0.34), rot=chest_q, bevel=0.016)
    # Embossed lower point shield on lockplate
    gold.add_box(xf(Vector((0.0, d * 0.5 + 0.052, lid_z - 0.25))), (0.18, 0.044, 0.16),
                 rot=xq(Quaternion((0.0, 1.0, 0.0), pi * 0.25)), bevel=0.010)
    # Dark recessed iron keyhole plate & emerald gem crest centerpiece!
    iron.add_box(xf(Vector((0.0, d * 0.5 + 0.068, lid_z - 0.16))), (0.058, 0.022, 0.12), rot=chest_q, bevel=0.004)
    gems.add_gem(xf(Vector((0.0, d * 0.5 + 0.072, lid_z - 0.05))), 0.046, 0.032, 0.054,
                 rot=xq(Quaternion((1.0, 0.0, 0.0), pi * 0.5)), sides=6)
    # Upper lid hasp tongue reaching down over the glowing cracked gap!
    gold.add_box(x_lid(Vector((0.0, d * 0.5 + 0.048, lid_z + 0.06))), (0.14, 0.046, 0.24), rot=q_lid(Quaternion()), bevel=0.010)

    # F) Heavy Swinging Hammered-Gold Ring Handles mounted on Left & Right Sides!
    for sx in (1.0, -1.0):
        mount = xf(Vector((sx * (w * 0.5 + 0.035), 0.0, base_z + body_h * 0.54)))
        gold.add_sphere(mount, (0.040, 0.085, 0.085), segs=8, rings=4, rot=chest_q)
        ring_p = xf(Vector((sx * (w * 0.5 + 0.078), 0.0, base_z + body_h * 0.42)))
        u_dir = chest_q @ Vector((0.0, 1.0, 0.0))
        v_dir = chest_q @ Vector((0.0, 0.0, 1.0))
        gold.torus_link(ring_p, u_dir, v_dir, half_len=0.018, radius_ring=0.095, wire_r=0.024, segs_ring=10, segs_wire=5)


# ---------------------------------------------------------------------------
# Assemble Mesh & 1024x1024 Procedural PBR Baking (Blender 5.1 Compliant!)


def build_geometry() -> bpy.types.Object:
    parts = {m: MeshBuilder(m) for m in MAT_ORDER}
    build_coin_mound_and_plunder(parts[MAT_GOLD], parts[MAT_WOOD], parts[MAT_IRON], parts[MAT_GEMS])
    build_giant_pirate_chest(parts[MAT_GOLD], parts[MAT_WOOD], parts[MAT_IRON], parts[MAT_GEMS])

    objs = []
    for m_name in MAT_ORDER:
        mat = bpy.data.materials.new(m_name)
        objs.append(parts[m_name].to_object(mat))

    bpy.ops.object.select_all(action="DESELECT")
    target = objs[0]
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    mesh_obj = bpy.context.object
    mesh_obj.name = NAME
    mesh_obj.data.name = NAME

    tri = mesh_obj.modifiers.new("Triangulate", "TRIANGULATE")
    tri.quad_method = "BEAUTY"
    bpy.ops.object.modifier_apply(modifier=tri.name)

    # Guarantee 100% flush grounding at z = 0.000
    min_z = min(v.co.z for v in mesh_obj.data.vertices)
    if min_z < 0.0:
        for v in mesh_obj.data.vertices:
            if v.co.z < 0.0:
                v.co.z = 0.0
        mesh_obj.data.update()

    xs = [v.co.x for v in mesh_obj.data.vertices]
    ys = [v.co.y for v in mesh_obj.data.vertices]
    zs = [v.co.z for v in mesh_obj.data.vertices]
    print(
        f"TREASURE_MOUND_MESH verts={len(mesh_obj.data.vertices)} tris={len(mesh_obj.data.polygons)} "
        f"x=[{min(xs):.3f},{max(xs):.3f}] y=[{min(ys):.3f},{max(ys):.3f}] z=[{min(zs):.3f},{max(zs):.3f}]"
    )
    return mesh_obj


def compute_vertex_cavity(mesh: bpy.types.Mesh) -> tuple[np.ndarray, np.ndarray]:
    n_v = len(mesh.vertices)
    coords = np.empty((n_v, 3), dtype=np.float32)
    norms = np.empty((n_v, 3), dtype=np.float32)
    mesh.vertices.foreach_get("co", coords.ravel())
    mesh.vertices.foreach_get("normal", norms.ravel())

    nbr_sum = np.zeros_like(coords)
    nbr_cnt = np.zeros(n_v, dtype=np.float32)
    edges = np.empty(len(mesh.edges) * 2, dtype=np.int32)
    mesh.edges.foreach_get("vertices", edges)
    e0, e1 = edges[0::2], edges[1::2]
    np.add.at(nbr_sum, e0, coords[e1])
    np.add.at(nbr_sum, e1, coords[e0])
    np.add.at(nbr_cnt, e0, 1.0)
    np.add.at(nbr_cnt, e1, 1.0)

    mean_nbr = nbr_sum / np.maximum(nbr_cnt[:, None], 1.0)
    curv = np.einsum("ij,ij->i", coords - mean_nbr, norms)
    scale = max(float(np.percentile(np.abs(curv), 92)), 1e-4)
    return norms, np.clip(curv / scale, -1.0, 1.0).astype(np.float32)


def unwrap_per_material(mesh_obj: bpy.types.Object) -> None:
    set_active(mesh_obj)
    if not mesh_obj.data.uv_layers:
        mesh_obj.data.uv_layers.new(name="UVMap")
    mesh_obj.data.uv_layers[0].name = "UVMap"
    for slot in range(len(mesh_obj.data.materials)):
        bpy.ops.object.mode_set(mode="EDIT")
        bm = bmesh.from_edit_mesh(mesh_obj.data)
        for face in bm.faces:
            face.select = face.material_index == slot
        bmesh.update_edit_mesh(mesh_obj.data)
        bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.014)
        bpy.ops.uv.pack_islands(margin=0.008)
        bpy.ops.object.mode_set(mode="OBJECT")


def rasterize_slot(mesh_obj: bpy.types.Object, slot: int, size: int,
                   v_norms: np.ndarray, v_curv: np.ndarray):
    mesh = mesh_obj.data
    uv_data = mesh.uv_layers[0].data
    coords = np.empty((len(mesh.vertices), 3), dtype=np.float32)
    mesh.vertices.foreach_get("co", coords.ravel())
    uv = np.empty((len(uv_data), 2), dtype=np.float64)
    uv_data.foreach_get("uv", uv.ravel())

    flats, pts_list, nrm_list, crv_list = [], [], [], []
    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        li0, li1, li2 = poly.loop_indices[0], poly.loop_indices[1], poly.loop_indices[2]
        vi0 = mesh.loops[li0].vertex_index
        vi1 = mesh.loops[li1].vertex_index
        vi2 = mesh.loops[li2].vertex_index
        u0, v0 = uv[li0]
        u1, v1 = uv[li1]
        u2, v2 = uv[li2]
        xmin = max(0, int(math.floor(min(u0, u1, u2) * size)) - 1)
        xmax = min(size - 1, int(math.ceil(max(u0, u1, u2) * size)) + 1)
        ymin = max(0, int(math.floor(min(v0, v1, v2) * size)) - 1)
        ymax = min(size - 1, int(math.ceil(max(v0, v1, v2) * size)) + 1)
        if xmax < xmin or ymax < ymin:
            continue
        xs = (np.arange(xmin, xmax + 1, dtype=np.float64) + 0.5) / size
        ys = (np.arange(ymin, ymax + 1, dtype=np.float64) + 0.5) / size
        px, py = np.meshgrid(xs, ys)
        denom = (v1 - v2) * (u0 - u2) + (u2 - u1) * (v0 - v2)
        if abs(denom) < 1e-12:
            continue
        wa = ((v1 - v2) * (px - u2) + (u2 - u1) * (py - v2)) / denom
        wb = ((v2 - v0) * (px - u2) + (u0 - u2) * (py - v2)) / denom
        wc = 1.0 - wa - wb
        inside = (wa >= -1e-6) & (wb >= -1e-6) & (wc >= -1e-6)
        if not np.any(inside):
            continue
        iy, ix = np.nonzero(inside)
        wa = wa[iy, ix].astype(np.float32)
        wb = wb[iy, ix].astype(np.float32)
        wc = wc[iy, ix].astype(np.float32)
        p = wa[:, None] * coords[vi0] + wb[:, None] * coords[vi1] + wc[:, None] * coords[vi2]
        n = wa[:, None] * v_norms[vi0] + wb[:, None] * v_norms[vi1] + wc[:, None] * v_norms[vi2]
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-5)
        c = wa * v_curv[vi0] + wb * v_curv[vi1] + wc * v_curv[vi2]
        flats.append(((iy + ymin) * size + (ix + xmin)).astype(np.int64))
        pts_list.append(p)
        nrm_list.append(n)
        crv_list.append(c)
    if not flats:
        return None
    return (
        np.concatenate(flats),
        np.concatenate(pts_list),
        np.concatenate(nrm_list),
        np.concatenate(crv_list),
    )


def voronoi_2d_coins(x: np.ndarray, y: np.ndarray, freq: float, seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Embossed overlapping pirate doubloon coin generator in world XY space!
    Returns (coin_height, coin_rim_highlight, coin_id_hue)."""
    qx = x * np.float32(freq)
    qy = y * np.float32(freq)
    bx = np.floor(qx).astype(np.int32)
    by = np.floor(qy).astype(np.int32)
    lut = np.random.default_rng(seed).uniform(0.15, 0.85, (4096, 3)).astype(np.float32)

    best_h = np.zeros(len(x), dtype=np.float32)
    best_rim = np.zeros(len(x), dtype=np.float32)
    best_tint = np.full(len(x), 0.5, dtype=np.float32)

    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            cx, cy = bx + ox, by + oy
            h = ((cx * 73856093) ^ (cy * 19349663)) & 4095
            dx = qx - cx - lut[h, 0]
            dy = qy - cy - lut[h, 1]
            # Slight perspective tilt per coin
            tilt = (lut[h, 2] - 0.5) * 0.45
            dist = np.sqrt(dx * dx + (dy * (1.0 + tilt)) ** 2)
            rad = np.float32(0.46)
            inside = dist < rad
            # Raised milled coin rim + embossed central portrait stamp!
            rim = np.exp(-(((dist - rad * 0.86) / 0.065) ** 2))
            center_emboss = np.exp(-((dist / (rad * 0.45)) ** 2)) * 0.65
            coin_z = (0.35 + 0.48 * lut[h, 2] + 0.22 * rim + 0.16 * center_emboss) * inside.astype(np.float32)
            higher = coin_z > best_h
            best_h = np.where(higher, coin_z, best_h)
            best_rim = np.where(higher, rim + center_emboss * 0.7, best_rim)
            best_tint = np.where(higher, lut[h, 2], best_tint)
    return best_h, best_rim, best_tint


def voronoi_3d(p: np.ndarray, freq: float, seed: int) -> np.ndarray:
    q = p * np.float32(freq)
    base = np.floor(q).astype(np.int32)
    f1 = np.full(len(q), 9.0, dtype=np.float32)
    lut = np.random.default_rng(seed).uniform(0.12, 0.88, (4096, 3)).astype(np.float32)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            for oz in (-1, 0, 1):
                cx, cy, cz = base[:, 0] + ox, base[:, 1] + oy, base[:, 2] + oz
                h = ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & 4095
                d = (q[:, 0] - cx - lut[h, 0]) ** 2 + (q[:, 1] - cy - lut[h, 1]) ** 2 + (q[:, 2] - cz - lut[h, 2]) ** 2
                f1 = np.minimum(f1, d)
    return np.sqrt(f1)


def mix_rgb(a: tuple[float, float, float], b: tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    t = np.clip(t, 0.0, 1.0)[..., None]
    return np.array(a, dtype=np.float32) + (np.array(b, dtype=np.float32) - np.array(a, dtype=np.float32)) * t


def sphere_mask(p: np.ndarray, zones: list[tuple[float, float, float, float]], softness: float = 0.25) -> np.ndarray:
    mask = np.zeros(len(p), dtype=np.float32)
    for cx, cy, cz, rad in zones:
        d = np.sqrt((p[:, 0] - cx) ** 2 + (p[:, 1] - cy) ** 2 + (p[:, 2] - cz) ** 2)
        mask = np.maximum(mask, field._smoothstep(rad, rad * (1.0 - softness), d))
    return mask


def sample_surface(mat_name: str, p: np.ndarray, nrm: np.ndarray, curv: np.ndarray) -> dict[str, np.ndarray | None]:
    tab = field._table(SEED + (hash(mat_name) & 0xFFFF))
    sm = field._smoothstep
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    nz = nrm[:, 2]
    cavity = sm(0.06, -0.72, curv)
    ridge = sm(0.12, 0.85, curv)

    broad = field._fbm3(p, (2.4, 2.4, 2.4), SEED + 11, tab, 3)
    med = field._fbm3(p, (12.0, 12.0, 12.0), SEED + 29, tab, 3)
    fine = field._fbm3(p, (45.0, 45.0, 45.0), SEED + 47, tab, 2)
    micro = field._value3(p, (140.0, 140.0, 140.0), SEED + 71, tab)

    if mat_name == MAT_GOLD:
        # Rich lustrous 24k pirate gold: embossed doubloon coin texture across the mound (z < 0.78)
        # + hammered antique gold trim/lockplate/handles on the chest (z >= 0.78)!
        is_mound = sm(0.84, 0.68, z)
        ch1, rim1, tint1 = voronoi_2d_coins(x, y, 11.5, SEED + 101)
        ch2, rim2, tint2 = voronoi_2d_coins(x + 0.043, y - 0.037, 15.5, SEED + 109)
        coin_h = np.maximum(ch1, ch2 * 0.90)
        coin_rim = np.clip(np.maximum(rim1, rim2 * 0.85), 0.0, 1.0)
        coin_tint = 0.6 * tint1 + 0.4 * tint2
        hammer = field._ridged(field._fbm3(p, (24.0, 24.0, 24.0), SEED + 121, tab, 3))

        # Deep warm pirate doubloon gold -> gleaming burnished royal chest gold
        gold_deep = mix_rgb((0.56, 0.36, 0.06), (0.99, 0.80, 0.24), np.clip(0.45 * coin_tint + 0.35 * coin_rim + 0.20 * ridge, 0.0, 1.0))
        gold_chest = mix_rgb((0.72, 0.48, 0.10), (1.00, 0.84, 0.30), np.clip(0.42 * hammer + 0.58 * ridge, 0.0, 1.0))
        col = gold_chest * (1.0 - is_mound[:, None]) + gold_deep * is_mound[:, None]

        # Subtle crevice darkening between stacked coins & faint sea-patina near water-line
        coin_gap = sm(0.42, 0.12, coin_h) * is_mound
        wet_base = sm(0.24, 0.02, z)
        tarnish = np.clip(0.32 * cavity + 0.52 * coin_gap + 0.20 * wet_base * (1.0 - coin_rim), 0.0, 0.72)
        col = col * (1.0 - tarnish[:, None]) + np.array((0.20, 0.12, 0.03), np.float32) * tarnish[:, None]

        height = np.clip(
            (0.48 + 0.36 * (coin_h - 0.5) + 0.16 * coin_rim) * is_mound
            + (0.52 + 0.20 * (hammer - 0.5) - 0.12 * cavity) * (1.0 - is_mound)
            + 0.05 * (micro - 0.5),
            0.0, 1.0,
        )
        metallic = np.clip(0.94 - 0.20 * tarnish + 0.04 * coin_rim, 0.70, 0.98)
        rough = np.clip(0.20 + 0.24 * tarnish - 0.05 * coin_rim - 0.04 * wet_base + 0.05 * (micro - 0.5), 0.14, 0.50)
        glint = np.clip((coin_rim * is_mound * 0.60 + ridge * (1.0 - is_mound) * 0.35) * sm(0.2, 0.85, nz + 0.35), 0.0, 1.0)
        emit = np.array((0.92, 0.68, 0.18), np.float32)[None, :] * (glint[:, None] * 0.22)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=emit)

    if mat_name == MAT_WOOD:
        # Rich deep waterlogged dark ship-oak planks + warm calcified barnacles + wet dark kelp!
        grain_p = np.stack([x * 3.5, y * 16.0, z * 18.0], axis=1)
        grain = field._fbm3(grain_p, (2.2, 2.2, 2.2), SEED + 211, tab, 4)
        plank_ring = 0.5 + 0.5 * np.sin((y * 28.0 + z * 34.0) + 6.5 * grain)
        col = mix_rgb((0.036, 0.020, 0.011), (0.118, 0.068, 0.032), 0.55 * grain + 0.30 * plank_ring + 0.15 * ridge)
        wear = sm(0.45, 0.90, ridge) * sm(0.60, 0.90, z)
        col = col * (1.0 - 0.22 * wear[:, None]) + np.array((0.18, 0.12, 0.07), np.float32) * (0.22 * wear[:, None])

        kelp_m = sphere_mask(p, KELP_ZONES, 0.28) * sm(0.42, 0.25, z)
        kelp_col = mix_rgb((0.03, 0.09, 0.04), (0.10, 0.19, 0.07), 0.55 * med + 0.45 * fine)
        col = col * (1.0 - kelp_m[:, None]) + kelp_col * kelp_m[:, None]

        barn_m = sphere_mask(p, BARNACLE_ZONES, 0.22) * sm(0.42, 0.28, z)
        barn_col = mix_rgb((0.46, 0.40, 0.28), (0.74, 0.68, 0.52), 0.45 * broad + 0.55 * ridge)
        barn_col *= (1.0 - 0.60 * cavity)[:, None]
        col = col * (1.0 - barn_m[:, None]) + barn_col * barn_m[:, None]

        col *= np.clip(0.96 - 0.44 * cavity + 0.08 * (micro - 0.5), 0.15, 1.12)[:, None]
        height = np.clip(0.48 + 0.26 * (plank_ring - 0.5) * (1.0 - barn_m) + 0.16 * (med - 0.5) - 0.20 * cavity, 0.0, 1.0)
        rough = np.clip(0.58 - 0.22 * kelp_m + 0.18 * barn_m - 0.10 * sm(0.40, 0.05, z), 0.28, 0.88)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    if mat_name == MAT_IRON:
        # Forged rusted anchor chain & chest iron dome rivets
        pit = voronoi_3d(p, 26.0, SEED + 313)
        hammer = field._ridged(field._fbm3(p, (20.0, 20.0, 20.0), SEED + 331, tab, 3))
        rust = sm(0.44, 0.74, 0.50 * broad + 0.30 * med + 0.35 * cavity - 0.38 * ridge)
        iron_c = mix_rgb((0.09, 0.105, 0.125), (0.28, 0.31, 0.35), np.clip(0.40 * hammer + 0.60 * ridge, 0.0, 1.0))
        rust_c = mix_rgb((0.28, 0.11, 0.04), (0.54, 0.23, 0.08), 0.55 * fine + 0.45 * pit)
        col = iron_c * (1.0 - rust[:, None]) + rust_c * rust[:, None]
        pitting = sm(0.32, 0.09, pit)
        col *= np.clip(1.0 - 0.38 * cavity - 0.24 * pitting + 0.08 * (micro - 0.5), 0.18, 1.18)[:, None]
        height = np.clip(0.54 + 0.16 * (hammer - 0.5) - 0.28 * pitting - 0.14 * cavity, 0.0, 1.0)
        metallic = np.clip(0.86 - 0.72 * rust + 0.08 * ridge, 0.10, 0.94)
        rough = np.clip(0.30 + 0.50 * rust + 0.14 * pitting - 0.08 * ridge, 0.22, 0.90)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    # MAT_GEMS: Multi-hued faceted Rubies, Emeralds & Sapphires on the mound +
    # Spectral Green-Gold Treasure Glow peeking from beneath the cracked Pirate Chest lid!
    is_seam = sm(1.18, 1.25, z) * sm(0.95, 0.85, np.abs(x)) * sm(0.68, 0.55, np.abs(y))
    # Deterministic gem hue by 3D cell so scattered jewels alternate richly between ruby, emerald, sapphire!
    cell_hash = np.sin(np.floor(x * 2.8) * 12.9898 + np.floor(y * 2.8) * 78.233 + np.floor(z * 2.8) * 37.719) * 43758.5453
    h_val = cell_hash - np.floor(cell_hash)
    is_ruby = (h_val < 0.38).astype(np.float32)
    is_emerald = ((h_val >= 0.38) & (h_val < 0.74)).astype(np.float32)
    is_sapphire = (h_val >= 0.74).astype(np.float32)

    ruby_c = mix_rgb((0.55, 0.02, 0.06), (0.96, 0.12, 0.18), np.clip(0.50 * ridge + 0.50 * fine, 0.0, 1.0))
    em_c = mix_rgb((0.02, 0.52, 0.22), (0.20, 0.94, 0.52), np.clip(0.50 * ridge + 0.50 * fine, 0.0, 1.0))
    sap_c = mix_rgb((0.04, 0.16, 0.68), (0.18, 0.48, 0.98), np.clip(0.50 * ridge + 0.50 * fine, 0.0, 1.0))
    jewel_col = ruby_c * is_ruby[:, None] + em_c * is_emerald[:, None] + sap_c * is_sapphire[:, None]

    # Ghostly cursed green-gold spectral gleam radiating from inside the cracked chest lid!
    seam_col = mix_rgb((0.20, 0.92, 0.54), (0.94, 0.84, 0.24), np.clip(0.55 * med + 0.45 * fine, 0.0, 1.0))
    col = jewel_col * (1.0 - is_seam[:, None]) + seam_col * is_seam[:, None]
    emit = jewel_col * (1.0 - is_seam[:, None]) * 0.28 + seam_col * is_seam[:, None] * 0.82
    return dict(
        albedo=np.clip(col, 0.0, 1.0),
        height=np.clip(0.50 + 0.15 * (fine - 0.5), 0.0, 1.0),
        roughness=np.full(len(p), 0.10, dtype=np.float32),
        metallic=None,
        emission=np.clip(emit, 0.0, 1.0),
    )


def dilate(img: np.ndarray, cov: np.ndarray, iters: int = 14) -> np.ndarray:
    h, w = cov.shape
    out = img.copy()
    mask = cov.copy()
    for _ in range(iters):
        acc = np.zeros_like(out)
        cnt = np.zeros((h, w), dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            ys0, ys1 = max(0, dy), h + min(0, dy)
            yd0, yd1 = max(0, -dy), h + min(0, -dy)
            xs0, xs1 = max(0, dx), w + min(0, dx)
            xd0, xd1 = max(0, -dx), w + min(0, -dx)
            s_cov = mask[ys0:ys1, xs0:xs1]
            acc[yd0:yd1, xd0:xd1] += out[ys0:ys1, xs0:xs1] * s_cov[..., None]
            cnt[yd0:yd1, xd0:xd1] += s_cov
        fill = (~mask) & (cnt > 0.0)
        if not np.any(fill):
            break
        out[fill] = acc[fill] / cnt[fill][:, None]
        mask[fill] = True
    return out


def pack_image(name: str, pixels: np.ndarray, non_color: bool) -> bpy.types.Image:
    """Blender 5.1 safe texture packing with strictly lowercase filenames."""
    lname = name.lower()
    size = pixels.shape[0]
    rgba = np.ones((size, size, 4), dtype=np.float32)
    if pixels.ndim == 2:
        rgba[..., 0] = pixels
        rgba[..., 1] = pixels
        rgba[..., 2] = pixels
    else:
        rgba[..., :3] = pixels
    img = bpy.data.images.new(lname, width=size, height=size, alpha=False)
    # CRITICAL Blender 5.1 rule: set colorspace BEFORE pixels.foreach_set!
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    img.file_format = "PNG"
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    img.filepath_raw = str(TEX_DIR / f"{lname}.png")
    try:
        img.save()
    except Exception as exc:
        print("TEX_SAVE_SKIP", lname, exc)
    return img


def bake_all_materials(mesh_obj: bpy.types.Object) -> None:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    unwrap_per_material(mesh_obj)
    v_norms, v_curv = compute_vertex_cavity(mesh_obj.data)

    normal_strengths = {
        MAT_GOLD: 3.6,
        MAT_WOOD: 3.0,
        MAT_IRON: 3.2,
        MAT_GEMS: 1.2,
    }
    emission_strengths = {
        MAT_GOLD: 0.45,
        MAT_GEMS: 2.55,
    }

    for slot, mat in enumerate(list(mesh_obj.data.materials)):
        mat_name = mat.name
        size = ATLAS_SIZE
        rast = rasterize_slot(mesh_obj, slot, size, v_norms, v_curv)
        assert rast is not None, f"Material slot {mat_name} has zero covered texels!"
        flat, pts, nrm, crv = rast
        sampled = sample_surface(mat_name, pts, nrm, crv)

        albedo = np.zeros((size * size, 3), dtype=np.float32)
        height = np.full(size * size, 0.5, dtype=np.float32)
        rough = np.full(size * size, 0.5, dtype=np.float32)
        covered = np.zeros(size * size, dtype=bool)
        albedo[flat] = np.clip(sampled["albedo"], 0.0, 1.0)
        height[flat] = np.clip(sampled["height"], 0.0, 1.0)
        rough[flat] = np.clip(sampled["roughness"], 0.04, 0.98)
        covered[flat] = True

        cov2 = covered.reshape(size, size)
        albedo2 = dilate(albedo.reshape(size, size, 3), cov2)
        height2 = dilate(height.reshape(size, size, 1), cov2)[..., 0]
        rough2 = dilate(rough.reshape(size, size, 1), cov2)[..., 0]

        norm2 = np.clip(field.normal_map(height2[::-1], normal_strengths[mat_name])[::-1], 0.0, 1.0)

        img_alb = pack_image(f"{mat_name.lower()}_albedo", albedo2, False)
        img_nrm = pack_image(f"{mat_name.lower()}_normal", norm2, True)

        met2 = np.zeros((size, size), dtype=np.float32)
        if sampled["metallic"] is not None:
            met = np.zeros(size * size, dtype=np.float32)
            met[flat] = np.clip(sampled["metallic"], 0.0, 1.0)
            met2 = dilate(met.reshape(size, size, 1), cov2)[..., 0]
        orm2 = np.stack((np.ones_like(rough2), rough2, met2), axis=-1)
        img_rgh = pack_image(f"{mat_name.lower()}_roughness", orm2, True)

        img_emi = None
        if sampled["emission"] is not None:
            emi = np.zeros((size * size, 3), dtype=np.float32)
            emi[flat] = np.clip(sampled["emission"], 0.0, 1.0)
            emi2 = dilate(emi.reshape(size, size, 3), cov2)
            img_emi = pack_image(f"{mat_name.lower()}_emissive", emi2, False)

        if mat.node_tree is None:
            mat.use_nodes = True
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        nodes.clear()
        out = nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Specular IOR Level"].default_value = 0.65 if mat_name in (MAT_GOLD, MAT_GEMS) else 0.42
        links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

        tex_alb = nodes.new("ShaderNodeTexImage")
        tex_alb.image = img_alb
        links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

        tex_nrm = nodes.new("ShaderNodeTexImage")
        tex_nrm.image = img_nrm
        nrm_node = nodes.new("ShaderNodeNormalMap")
        nrm_node.inputs["Strength"].default_value = 1.0
        links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
        links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

        tex_orm = nodes.new("ShaderNodeTexImage")
        tex_orm.image = img_rgh
        sep_orm = nodes.new("ShaderNodeSeparateColor")
        links.new(tex_orm.outputs["Color"], sep_orm.inputs["Color"])
        links.new(sep_orm.outputs["Green"], bsdf.inputs["Roughness"])
        if sampled["metallic"] is not None:
            links.new(sep_orm.outputs["Blue"], bsdf.inputs["Metallic"])

        if img_emi is not None:
            tex_emi = nodes.new("ShaderNodeTexImage")
            tex_emi.image = img_emi
            links.new(tex_emi.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = emission_strengths[mat_name]

        print(f"BAKE {mat_name} size={size} covered={int(np.count_nonzero(cov2))} alb_mean={albedo2.mean(axis=(0,1)).round(3).tolist()}")


def export_and_verify() -> dict:
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_animations=False,
        export_yup=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
    )

    raw = OUT_GLB.read_bytes()
    json_len = struct.unpack_from("<I", raw, 12)[0]
    glb = json.loads(raw[20 : 20 + json_len])
    access = glb["accessors"]
    prims = glb["meshes"][0]["primitives"]
    pos_acc = [access[p["attributes"]["POSITION"]] for p in prims]
    lo = np.min([a["min"] for a in pos_acc], axis=0)
    hi = np.max([a["max"] for a in pos_acc], axis=0)
    tri_count = sum(access[p["indices"]]["count"] // 3 for p in prims)
    vert_count = sum(a["count"] for a in pos_acc)
    mat_names = [m["name"] for m in glb["materials"]]

    assert 4500 <= tri_count <= 7000, f"Triangle count {tri_count} outside target [4500, 7000]!"
    assert abs(float(lo[1])) < 0.015, f"Treasure mound not grounded at y=0: lo[1]={lo[1]:.5f}"
    assert 1.80 <= float(hi[1]) <= 2.15, f"Height {hi[1]:.3f} outside target ~1.95 m!"
    assert set(MAT_ORDER) == set(mat_names), f"Materials mismatch: {mat_names}"
    assert len(glb["images"]) >= 14, f"Expected embedded PBR textures, got {len(glb['images'])}"

    manifest = {
        "asset": OUT_GLB.name,
        "prop": "treasure_mound",
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "bounds_min": [round(float(v), 5) for v in lo],
        "bounds_max": [round(float(v), 5) for v in hi],
        "mesh_triangles": tri_count,
        "mesh_vertices": vert_count,
        "materials": mat_names,
        "embedded_images": len(glb["images"]),
        "atlas_size": ATLAS_SIZE,
        "seed": SEED,
        "blender": bpy.app.version_string,
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender -b --python-exit-code 1 -P tools/prepare_treasure_mound.py",
    }
    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED {NAME}: {tri_count} tris, {vert_count} verts, "
        f"bounds_min={manifest['bounds_min']} bounds_max={manifest['bounds_max']}, "
        f"images={len(glb['images'])}"
    )
    return manifest


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    reset_scene()
    mesh_obj = build_geometry()
    bake_all_materials(mesh_obj)
    export_and_verify()
    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "ironwood_treasure_mound_source.blend"))
    print("TREASURE_MOUND_DONE", OUT_GLB)


if __name__ == "__main__":
    main()
