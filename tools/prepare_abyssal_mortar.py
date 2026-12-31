"""Abyssal Mortar — Tideborn Crustacean Siege Turret for Blood Champions.

Run with Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_abyssal_mortar.py

Authoring space: metres, +Y forward (aiming into courtyard), +Z up, X across
(-X left, +X right). glTF export with export_yup=True maps +Y -> -Z forward,
+Z -> +Y up, -X -> -X left in Godot.

Original Ironwood procedural geometry, 1024x1024 rest-space PBR textures,
31-bone rig with analytic 2-bone leg IK, and 60 Hz gameplay animations.
"""

from __future__ import annotations

import hashlib
import json
import math
import struct
import sys
from math import cos, pi, radians, sin, sqrt, tau
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface  # noqa: E402
import prepare_forest_mobs as forest  # noqa: E402

ROOT = TOOLS.parent
MOB = "abyssal_mortar"
PREFIX = "AbyssalMortar"
WORK = ROOT / ".runtime" / MOB
OUT = ROOT / "assets" / "characters" / "tideborn" / f"ironwood_{MOB}.glb"

FPS = 60
SEED = 20261230
ATLAS_SIZE = 1024

X = Vector((1.0, 0.0, 0.0))
Y = Vector((0.0, 1.0, 0.0))
Z = Vector((0.0, 0.0, 1.0))

SIDES = [("l", -1.0), ("r", 1.0)]

# Mortar siphon elevation (~43 degrees upward-forward along +Y / +Z).
MORTAR_ELEV_DEG = 43.0
MORTAR_ELEV = radians(MORTAR_ELEV_DEG)
MORTAR_DIR = Vector((0.0, cos(MORTAR_ELEV), sin(MORTAR_ELEV))).normalized()
MORTAR_UP = Vector((0.0, -sin(MORTAR_ELEV), cos(MORTAR_ELEV))).normalized()
MORTAR_BASE = Vector((0.0, 0.14, 1.24))
MORTAR_LENGTH = 0.88
MUZZLE_REST_BLENDER = MORTAR_BASE + MORTAR_DIR * MORTAR_LENGTH

# Exact clip table (60 Hz).
CLIPS = {
    "idle": {"duration": 2.40, "loop": True},
    "walk": {"duration": 1.00, "loop": True, "stride": 0.50, "duty": 0.80},
    "run": {"duration": 0.80, "loop": True, "stride": 0.80, "duty": 0.80},
    "attack": {"duration": 1.50, "loop": False, "impact": 0.82, "impact_frame": 49},
    "hit": {"duration": 0.42, "loop": False},
    "death": {"duration": 1.20, "loop": False},
}

# Material order: first two are blood-tintable, last two are emissive focal materials.
MATERIAL_SLOTS = [
    "AbyssalMortar_Chitin",
    "AbyssalMortar_Iron",
    "AbyssalMortar_AcidGlow",
    "AbyssalMortar_EyeGlow",
]

# Wide splayed king-crab bastion leg layout (left/right mirrored across X).
# Each tuple: (pair_idx, hip_abs, knee_abs, ankle_abs, claw_abs)
# Wide outward-arched knees and slanted lower shins give an unmistakable crustacean silhouette
# while keeping bolted anchor shoes ~2.08 m across X and seated cleanly on z = 0.0.
LEG_SPECS = [
    (1, (0.43, 0.34, 0.44), (0.73, 0.58, 0.85), (0.75, 0.65, 0.15), (0.80, 0.70, 0.032)),
    (2, (0.52, -0.02, 0.46), (0.85, -0.02, 0.89), (0.85, -0.02, 0.15), (0.90, -0.02, 0.032)),
    (3, (0.43, -0.38, 0.44), (0.73, -0.62, 0.86), (0.74, -0.69, 0.15), (0.79, -0.74, 0.032)),
]

JOINTS: dict[str, tuple[Vector, Vector]] = {}
PARENTS: dict[str, tuple[str | None, bool]] = {}
LEGS_DATA: list[dict] = []
BARNACLE_CENTERS: list[tuple[float, float, float, float]] = []
PLATE_RIM_POINTS: list[tuple[float, float, float]] = []


def smoothstep(e0: float, e1: float, x: float) -> float:
    return forest.smoothstep(e0, e1, x)


def keyed(t: float, keys: list[tuple[float, float]]) -> float:
    return forest.keyed(t, keys)


def to_godot(v: Vector) -> list[float]:
    """Convert Blender (X, Y forward, Z up) to Godot (X, Y up, -Z forward)."""
    return [round(float(v.x), 5), round(float(v.z), 5), round(float(-v.y), 5)]


# ---------------------------------------------------------------------------
# Skeleton


def build_skeleton() -> bpy.types.Object:
    JOINTS.clear()
    PARENTS.clear()
    LEGS_DATA.clear()

    def add_bone(name: str, parent: str, head, tail, connect: bool = False) -> None:
        JOINTS[name] = (Vector(head), Vector(tail))
        PARENTS[name] = (parent, connect)

    # Core spine / turret hierarchy
    add_bone("pelvis", "root", (0.0, -0.02, 0.40), (0.0, -0.02, 0.64))
    add_bone("spine_01", "pelvis", (0.0, -0.04, 0.64), (0.0, -0.04, 0.86), connect=False)
    add_bone("turret_base", "spine_01", (0.0, -0.04, 0.86), (0.0, 0.08, 1.24), connect=False)
    # Head sits right at the turret crown / mortar siphon (aim_height ~1.35 m).
    add_bone("head", "turret_base", (0.0, 0.16, 1.32), MORTAR_BASE + MORTAR_DIR * 0.72, connect=False)

    # Mouthparts & deep-sea stalked eyes under/flanking the mortar hood
    add_bone("jaw", "head", (0.0, 0.34, 0.94), (0.0, 0.76, 0.88))
    for side, sx in SIDES:
        add_bone(f"mandible_{side}", "head", (sx * 0.27, 0.42, 1.05), (sx * 0.12, 0.82, 1.00))
        add_bone(f"eyestalk_{side}", "head", (sx * 0.30, 0.36, 1.36), (sx * 0.50, 0.68, 1.54))

    # Three glowing venom/acid bladder sacs emerging from dorsal carapace vents
    add_bone("sac_l", "turret_base", (-0.34, -0.06, 1.05), (-0.68, -0.10, 1.26))
    add_bone("sac_r", "turret_base", (0.34, -0.06, 1.05), (0.68, -0.10, 1.26))
    add_bone("sac_back", "turret_base", (0.0, -0.34, 1.08), (0.0, -0.82, 1.46))

    # 6 anchored bolted crustacean clamp-legs (3 left, 3 right)
    for side, sx in SIDES:
        for idx, hip_a, knee_a, ankle_a, claw_a in LEG_SPECS:
            hip = Vector((sx * hip_a[0], hip_a[1], hip_a[2]))
            knee = Vector((sx * knee_a[0], knee_a[1], knee_a[2]))
            ankle = Vector((sx * ankle_a[0], ankle_a[1], ankle_a[2]))
            claw = Vector((sx * claw_a[0], claw_a[1], claw_a[2]))
            tag = f"leg_{side}{idx}"
            add_bone(f"{tag}_upper", "pelvis", hip, knee)
            add_bone(f"{tag}_lower", f"{tag}_upper", knee, ankle, connect=True)
            add_bone(f"{tag}_claw", f"{tag}_lower", ankle, claw, connect=True)
            LEGS_DATA.append(
                {
                    "tag": tag,
                    "side": side,
                    "sx": sx,
                    "idx": idx,
                    "hip": hip,
                    "knee": knee,
                    "ankle": ankle,
                    "claw": claw,
                }
            )

    forest.JOINTS = {k: (tuple(a), tuple(b)) for k, (a, b) in JOINTS.items()}
    forest.PARENTS = PARENTS
    forest.DEFORM = list(JOINTS.keys())

    rig = forest.build_armature()
    rig.name = rig.data.name = f"{PREFIX}Armature"
    return rig


# ---------------------------------------------------------------------------
# Sculpted Procedural Mesh Builder


def normalize_weights(w: dict[str, float]) -> dict[str, float]:
    filtered = [(k, float(v)) for k, v in w.items() if v > 1e-5 and k != "root"]
    if not filtered:
        return {"pelvis": 1.0}
    filtered.sort(key=lambda item: item[1], reverse=True)
    filtered = filtered[:4]
    total = sum(v for _, v in filtered)
    return {k: v / total for k, v in filtered}


def blend(a: str, b: str, t: float) -> dict[str, float]:
    t = max(0.0, min(1.0, float(t)))
    if t <= 1e-5:
        return {a: 1.0}
    if t >= 1.0 - 1e-5:
        return {b: 1.0}
    return {a: 1.0 - t, b: t}


class MeshBuilder:
    """Builds a clean, watertight, multi-material skinned mesh with explicit weights."""

    def __init__(self) -> None:
        self.verts: list[Vector] = []
        self.weights: list[dict[str, float]] = []
        self.faces: list[tuple[int, ...]] = []
        self.slots: list[int] = []
        self.smooth: list[bool] = []

    def add_vert(self, p: Vector, w) -> int:
        idx = len(self.verts)
        self.verts.append(Vector(p))
        if isinstance(w, str):
            self.weights.append({w: 1.0})
        else:
            self.weights.append(normalize_weights(w))
        return idx

    def add_face(self, indices: tuple[int, ...], mat: str, smooth: bool = True) -> None:
        self.faces.append(tuple(indices))
        self.slots.append(MATERIAL_SLOTS.index(mat))
        self.smooth.append(smooth)

    def loft_closed(
        self,
        rows: list[list[Vector]],
        mat: str,
        weight_fn,
        cap_start: bool = True,
        cap_end: bool = True,
        smooth: bool = True,
    ) -> list[list[int]]:
        """Loft closed rings of equal vertex count into a solid watertight form."""
        rings: list[list[int]] = []
        nrows = len(rows)
        for j, row in enumerate(rows):
            ring = []
            for i, pt in enumerate(row):
                w = weight_fn(pt, j, i, nrows) if callable(weight_fn) else weight_fn
                ring.append(self.add_vert(pt, w))
            rings.append(ring)

        sides = len(rings[0])
        for j in range(nrows - 1):
            a, b = rings[j], rings[j + 1]
            for i in range(sides):
                nxt = (i + 1) % sides
                self.add_face((a[i], a[nxt], b[nxt], b[i]), mat, smooth=smooth)

        if cap_start:
            r0 = rings[0]
            center = sum((self.verts[k] for k in r0), Vector()) / len(r0)
            w0 = weight_fn(center, 0, 0, nrows) if callable(weight_fn) else weight_fn
            ci = self.add_vert(center, w0)
            for i in range(sides):
                nxt = (i + 1) % sides
                self.add_face((ci, r0[nxt], r0[i]), mat, smooth=smooth)

        if cap_end:
            r1 = rings[-1]
            center = sum((self.verts[k] for k in r1), Vector()) / len(r1)
            w1 = weight_fn(center, nrows - 1, 0, nrows) if callable(weight_fn) else weight_fn
            ci = self.add_vert(center, w1)
            for i in range(sides):
                nxt = (i + 1) % sides
                self.add_face((ci, r1[i], r1[nxt]), mat, smooth=smooth)

        return rings

    def sweep(
        self,
        path: list[Vector],
        radii: list,
        mat: str,
        weight_fn,
        sides: int = 8,
        up: Vector = Z,
        cap_start: bool = True,
        cap_end: bool = True,
        smooth: bool = True,
        ridge_fn=None,
    ) -> list[list[int]]:
        """Parallel-transported organic sweep with optional radial ridge profile."""
        pts = [Vector(p) for p in path]
        rows: list[list[Vector]] = []
        n = len(pts)
        cur_up = Vector(up).normalized()
        for j, (pt, rad) in enumerate(zip(pts, radii)):
            t_vec = pts[min(j + 1, n - 1)] - pts[max(j - 1, 0)]
            if t_vec.length < 1e-6:
                t_vec = Z
            else:
                t_vec.normalize()
            if abs(t_vec.dot(cur_up)) > 0.94:
                alt = X if abs(t_vec.dot(X)) < 0.8 else Y
                side_vec = t_vec.cross(alt).normalized()
            else:
                side_vec = t_vec.cross(cur_up).normalized()
            cur_up = side_vec.cross(t_vec).normalized()
            rx, ry = rad if isinstance(rad, tuple) else (rad, rad)
            row = []
            u_param = j / max(1, n - 1)
            for i in range(sides):
                ang = tau * i / sides
                scale = ridge_fn(ang, u_param) if ridge_fn else 1.0
                p = pt + (side_vec * (rx * cos(ang)) + cur_up * (ry * sin(ang))) * scale
                row.append(p)
            rows.append(row)
        return self.loft_closed(rows, mat, weight_fn, cap_start=cap_start, cap_end=cap_end, smooth=smooth)

    def add_box_prism(
        self,
        center: Vector,
        basis_x: Vector,
        basis_y: Vector,
        basis_z: Vector,
        sx: float,
        sy: float,
        sz: float,
        mat: str,
        weight,
        taper_top: float = 1.0,
        smooth: bool = False,
    ) -> None:
        """Oriented solid bevelled/tapered prism for iron brackets, plates & shackles."""
        c = Vector(center)
        bx, by, bz = basis_x.normalized(), basis_y.normalized(), basis_z.normalized()
        bottom = [
            c + bx * (-sx) + by * (-sy) + bz * (-sz),
            c + bx * (+sx) + by * (-sy) + bz * (-sz),
            c + bx * (+sx) + by * (+sy) + bz * (-sz),
            c + bx * (-sx) + by * (+sy) + bz * (-sz),
        ]
        top = [
            c + bx * (-sx * taper_top) + by * (-sy * taper_top) + bz * (+sz),
            c + bx * (+sx * taper_top) + by * (-sy * taper_top) + bz * (+sz),
            c + bx * (+sx * taper_top) + by * (+sy * taper_top) + bz * (+sz),
            c + bx * (-sx * taper_top) + by * (+sy * taper_top) + bz * (+sz),
        ]
        self.loft_closed([bottom, top], mat, weight, cap_start=True, cap_end=True, smooth=smooth)

    def add_hex_bolt(
        self,
        base: Vector,
        normal: Vector,
        radius: float,
        height: float,
        mat: str,
        weight,
    ) -> None:
        """Heavy forged hexagonal masonry/armor bolt with beveled cap."""
        n = Vector(normal).normalized()
        a, b = forest.frame_vectors(n)
        rings = []
        for h_frac, r_mul in ((0.0, 1.18), (0.82, 1.0), (1.0, 0.72)):
            c = Vector(base) + n * (height * h_frac)
            rings.append([c + (a * cos(tau * i / 6) + b * sin(tau * i / 6)) * (radius * r_mul) for i in range(6)])
        self.loft_closed(rings, mat, weight, cap_start=False, cap_end=True, smooth=False)

    def add_torus_ring(
        self,
        center: Vector,
        axis: Vector,
        major_r: float,
        minor_r: float,
        mat: str,
        weight,
        major_segs: int = 8,
        minor_segs: int = 5,
    ) -> None:
        """Forged iron mooring ring / shackle loop."""
        ax = Vector(axis).normalized()
        u, v = forest.frame_vectors(ax)
        rings = []
        for i in range(major_segs):
            ang = tau * i / major_segs
            radial = u * cos(ang) + v * sin(ang)
            c = Vector(center) + radial * major_r
            ring = []
            for k in range(minor_segs):
                phi = tau * k / minor_segs
                pt = c + (radial * cos(phi) + ax * sin(phi)) * minor_r
                ring.append(self.add_vert(pt, weight))
            rings.append(ring)
        for i in range(major_segs):
            a = rings[i]
            b = rings[(i + 1) % major_segs]
            for k in range(minor_segs):
                nk = (k + 1) % minor_segs
                self.add_face((a[k], b[k], b[nk], a[nk]), mat, smooth=True)

    def add_barnacle(
        self,
        base: Vector,
        normal: Vector,
        radius: float,
        height: float,
        weight,
        seed_val: float = 0.0,
    ) -> None:
        """Sculpted calcified volcano-cone sea-barnacle cluster on carapace margins."""
        n = Vector(normal).normalized()
        a, b = forest.frame_vectors(n)
        sides = 6
        rows = []
        profiles = [
            (0.0, radius * 1.12),
            (0.88, radius * 0.50),
            (0.66, radius * 0.22),
        ]
        for j, (hf, rad) in enumerate(profiles):
            ring = []
            for i in range(sides):
                ang = tau * i / sides + seed_val
                wob = 1.0 + 0.14 * sin(ang * 3.0 + seed_val * 5.0 + j)
                p = Vector(base) + n * (height * hf) + (a * cos(ang) + b * sin(ang)) * (rad * wob)
                ring.append(p)
            rows.append(ring)
        self.loft_closed(rows, "AbyssalMortar_Chitin", weight, cap_start=False, cap_end=True, smooth=False)
        BARNACLE_CENTERS.append((float(base.x), float(base.y), float(base.z), float(radius * 1.25)))

    def finish(self, rig: bpy.types.Object) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(f"{PREFIX}Mesh")
        mesh.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        mesh.validate(verbose=False)
        mesh.update()

        obj = bpy.data.objects.new(f"{PREFIX}Mesh", mesh)
        bpy.context.collection.objects.link(obj)

        for mat_name in MATERIAL_SLOTS:
            mat = bpy.data.materials.get(mat_name) or bpy.data.materials.new(mat_name)
            mat.use_nodes = True
            mesh.materials.append(mat)

        for poly in mesh.polygons:
            poly.material_index = self.slots[poly.index]
            poly.use_smooth = self.smooth[poly.index]

        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()

        for poly in mesh.polygons:
            if poly.index < len(self.slots):
                poly.material_index = self.slots[poly.index]
                poly.use_smooth = self.smooth[poly.index]

        groups = {bone: obj.vertex_groups.new(name=bone) for bone in forest.DEFORM}
        for vi, wdict in enumerate(self.weights):
            for bone, w in wdict.items():
                if w > 0.0:
                    groups[bone].add([vi], w, "REPLACE")

        return obj


# ---------------------------------------------------------------------------
# Anatomical Construction


def build_base_carapace(mb: MeshBuilder) -> None:
    """Heavy armored lower bastion hull, scalloped glacis plates, and sea-iron retaining collar."""
    sides = 20
    # Keep bottom at z = 0.22 m so even during deep attack crouch (-0.09 m) it never clips z = 0!
    profile = [
        (0.22, 0.34, 0.32, -0.02, 0.00),
        (0.26, 0.54, 0.52, -0.02, 0.03),
        (0.34, 0.65, 0.63, -0.02, 0.055),
        (0.45, 0.67, 0.65, -0.02, 0.060),
        (0.56, 0.62, 0.60, -0.02, 0.048),
        (0.65, 0.55, 0.53, -0.03, 0.030),
        (0.72, 0.45, 0.44, -0.03, 0.015),
    ]
    rows = []
    for j, (z, rx, ry, yoff, ramp) in enumerate(profile):
        ring = []
        for i in range(sides):
            ang = tau * i / sides
            buttress = 1.0 + ramp * cos(6.0 * ang) + 0.022 * sin(3.0 * ang)
            prow = 0.055 * max(0.0, sin(ang)) ** 2 * (1.0 if 1 <= j <= 4 else 0.4)
            x = cos(ang) * rx * buttress
            y = yoff + sin(ang) * ry * buttress + prow
            ring.append(Vector((x, y, z)))
        rows.append(ring)

    def base_weight(p: Vector, j: int, i: int, nrows: int):
        if j >= nrows - 2:
            return blend("pelvis", "spine_01", smoothstep(0.62, 0.72, p.z) * 0.45)
        return "pelvis"

    mb.loft_closed(rows, "AbyssalMortar_Chitin", base_weight, cap_start=True, cap_end=True, smooth=True)

    # Overlapping scalloped organic lower shell-plates curving cleanly around the base rim
    for k in range(6):
        ang = tau * (k + 0.5) / 6.0
        radial = Vector((cos(ang), sin(ang), 0.0))
        tangent = Vector((-sin(ang), cos(ang), 0.0))
        c = Vector((0.0, -0.02, 0.37)) + radial * 0.62
        p_rows = []
        for t, w, drop, out in ((0.0, 0.14, 0.16, -0.01), (0.45, 0.22, 0.03, 0.075), (1.0, 0.16, -0.10, 0.11)):
            ring = []
            for u_t, th in ((-1.0, -0.025), (-0.45, 0.015), (0.0, 0.035), (0.45, 0.015), (1.0, -0.025), (0.0, -0.045)):
                pt = c + tangent * (u_t * w) + radial * (out + th) + Z * drop
                ring.append(pt)
            p_rows.append(ring)
            if t == 1.0:
                PLATE_RIM_POINTS.append((float(c.x + radial.x * out), float(c.y + radial.y * out), float(c.z + drop)))
        mb.loft_closed(p_rows, "AbyssalMortar_Chitin", "pelvis", cap_start=True, cap_end=True, smooth=True)

    # Heavy corroded sea-iron retaining collar wrapping cleanly OUTSIDE the base carapace hull!
    band_pts = []
    for i in range(20):
        ang = tau * i / 20.0
        buttress = 1.0 + 0.060 * cos(6.0 * ang) + 0.022 * sin(3.0 * ang)
        prow = 0.058 * max(0.0, sin(ang)) ** 2
        x = cos(ang) * 0.688 * buttress
        y = -0.02 + sin(ang) * 0.668 * buttress + prow
        band_pts.append(Vector((x, y, 0.44)))
    band_rings = []
    for pt in band_pts:
        radial = Vector((pt.x, pt.y + 0.02, 0.0)).normalized()
        ring = [
            pt + radial * 0.026 + Z * 0.038,
            pt + radial * 0.026 - Z * 0.038,
            pt - radial * 0.020 - Z * 0.038,
            pt - radial * 0.020 + Z * 0.038,
        ]
        band_rings.append([mb.add_vert(v, "pelvis") for v in ring])
    for i in range(len(band_rings)):
        a = band_rings[i]
        b = band_rings[(i + 1) % len(band_rings)]
        for k in range(4):
            nk = (k + 1) % 4
            mb.add_face((a[k], b[k], b[nk], a[nk]), "AbyssalMortar_Iron", smooth=False)

    # Oversized riveted hex bolts & heavy mooring rings on the iron collar
    for k in range(6):
        ang = tau * (k + 0.5) / 6.0
        radial = Vector((cos(ang), sin(ang), 0.0))
        buttress = 1.0 + 0.060 * cos(6.0 * ang) + 0.022 * sin(3.0 * ang)
        prow = 0.058 * max(0.0, sin(ang)) ** 2
        bpos = Vector((cos(ang) * 0.708 * buttress, -0.02 + sin(ang) * 0.688 * buttress + prow, 0.44))
        mb.add_hex_bolt(bpos, radial, 0.040, 0.044, "AbyssalMortar_Iron", "pelvis")
        if k in (0, 2, 3, 5):
            mb.add_torus_ring(
                bpos + radial * 0.055 - Z * 0.042,
                Vector((-sin(ang), cos(ang), 0.0)),
                0.052,
                0.015,
                "AbyssalMortar_Iron",
                "pelvis",
            )

    # Sculpted calcified barnacle clusters crusted onto the lower hull & front rim margins
    for k, (ang_deg, z_off, rad, ht) in enumerate(
        [
            (26, 0.53, 0.052, 0.056),
            (37, 0.49, 0.036, 0.040),
            (68, 0.52, 0.044, 0.048),
            (112, 0.52, 0.042, 0.046),
            (143, 0.54, 0.050, 0.055),
            (154, 0.49, 0.034, 0.038),
            (218, 0.52, 0.055, 0.058),
            (322, 0.52, 0.052, 0.054),
        ]
    ):
        ang = radians(ang_deg)
        radial = Vector((cos(ang), sin(ang), 0.25)).normalized()
        pos = Vector((cos(ang) * 0.63, -0.02 + sin(ang) * 0.62, z_off))
        mb.add_barnacle(pos, radial, rad, ht, "pelvis", seed_val=k * 1.7)


def build_clamp_legs(mb: MeshBuilder) -> None:
    """Six sweeping armored king-crab clamp-legs bolted into corroded iron masonry anchor shoes."""
    for leg in LEGS_DATA:
        tag = leg["tag"]
        sx = leg["sx"]
        hip: Vector = leg["hip"]
        knee: Vector = leg["knee"]
        ankle: Vector = leg["ankle"]
        claw: Vector = leg["claw"]

        b_up = f"{tag}_upper"
        b_lo = f"{tag}_lower"
        b_cl = f"{tag}_claw"

        out_horiz = Vector((knee.x - hip.x, knee.y - hip.y, 0.0)).normalized()
        side_perp = Z.cross(out_horiz).normalized()

        # 1. Armored coxa socket collar on pelvis
        coxa_in = hip - out_horiz * 0.14 - Z * 0.02
        coxa_out = hip + out_horiz * 0.09 + Z * 0.04
        mb.sweep(
            [coxa_in, hip, coxa_out],
            [(0.145, 0.135), (0.135, 0.125), (0.110, 0.105)],
            "AbyssalMortar_Chitin",
            lambda p, j, i, n, b_u=b_up: "pelvis" if j == 0 else blend("pelvis", b_u, 0.35 * j / (n - 1)),
            sides=8,
            up=Z,
            smooth=True,
        )

        # 2. Upper armored leg (femur) arching steeply outward-upward to spiked crab knee
        f_dir = (knee - hip).normalized()
        f_bow = Z * 0.075 + out_horiz * 0.035
        f_path = [hip.lerp(knee, t) + f_bow * sin(pi * t) for t in (0.0, 0.24, 0.52, 0.78, 1.0)]
        f_rads = [(0.102, 0.118), (0.118, 0.136), (0.108, 0.128), (0.094, 0.110), (0.086, 0.098)]

        def femur_ridge(ang: float, u: float) -> float:
            return 1.0 + 0.20 * max(0.0, sin(ang)) ** 3 + 0.06 * cos(3.0 * ang)

        mb.sweep(
            f_path,
            f_rads,
            "AbyssalMortar_Chitin",
            lambda p, j, i, n, b_u=b_up, b_l=b_lo: (
                blend("pelvis", b_u, 0.75) if j == 0 else (blend(b_u, b_l, 0.35) if j == n - 1 else b_u)
            ),
            sides=8,
            up=Z,
            smooth=True,
            ridge_fn=femur_ridge,
        )

        # 3. Swept serrated armored crab-knee crest horn
        knee_up = (out_horiz * 0.42 + Z * 0.91).normalized()
        k_path = [
            knee - f_dir * 0.12 + knee_up * 0.02,
            knee + knee_up * 0.10,
            knee + knee_up * 0.19 + out_horiz * 0.035,
            knee + knee_up * 0.26 + out_horiz * 0.055,
        ]
        mb.sweep(
            k_path,
            [(0.072, 0.054), (0.090, 0.066), (0.052, 0.038), (0.009, 0.008)],
            "AbyssalMortar_Chitin",
            blend(b_up, b_lo, 0.5),
            sides=6,
            up=out_horiz,
            smooth=True,
        )

        # 4. Lower armored shin (tibia) curving powerfully outward-then-down with crab-thorn serrations!
        t_bow = out_horiz * 0.085
        t_path = [knee.lerp(ankle, t) + t_bow * sin(pi * t) for t in (0.0, 0.22, 0.48, 0.74, 1.0)]
        t_rads = [(0.092, 0.102), (0.106, 0.116), (0.090, 0.104), (0.074, 0.084), (0.068, 0.074)]

        def tibia_ridge(ang: float, u: float) -> float:
            serr = 0.18 * max(0.0, sin(u * pi * 4.5))
            return 1.0 + (0.18 + serr) * max(0.0, cos(ang)) ** 3

        mb.sweep(
            t_path,
            t_rads,
            "AbyssalMortar_Chitin",
            lambda p, j, i, n, b_u=b_up, b_l=b_lo, b_c=b_cl: (
                blend(b_u, b_l, 0.65) if j == 0 else (blend(b_l, b_c, 0.35) if j == n - 1 else b_l)
            ),
            sides=8,
            up=side_perp,
            smooth=True,
            ridge_fn=tibia_ridge,
        )

        # Corroded iron ankle shackle cuff riveted around the lower shin
        cuff_c = t_path[-2].lerp(t_path[-1], 0.42)
        mb.sweep(
            [cuff_c + Z * 0.052, cuff_c + Z * 0.02, cuff_c - Z * 0.02, cuff_c - Z * 0.052],
            [(0.082, 0.084), (0.096, 0.098), (0.096, 0.098), (0.082, 0.084)],
            "AbyssalMortar_Iron",
            b_lo,
            sides=8,
            up=out_horiz,
            smooth=False,
        )

        # 5. Splayed double-pronged armored crab-claw anchor foot gripping z = 0.0
        for prong_sign in (-1.0, 1.0):
            p_dir = (out_horiz * 0.86 + side_perp * (prong_sign * 0.50)).normalized()
            p0 = ankle - Z * 0.015
            p1 = ankle + p_dir * 0.055 - Z * 0.078
            p2 = ankle + p_dir * 0.120 - Z * 0.112
            p3 = ankle + p_dir * 0.165 - Z * 0.124
            mb.sweep(
                [p0, p1, p2, p3],
                [(0.042, 0.044), (0.036, 0.038), (0.022, 0.024), (0.007, 0.007)],
                "AbyssalMortar_Chitin",
                b_cl,
                sides=5,
                up=Z,
                smooth=True,
            )

        # Heavy rear heel spur bracing inward onto z = 0.014 m
        mb.sweep(
            [ankle - Z * 0.015, ankle - out_horiz * 0.065 - Z * 0.095, ankle - out_horiz * 0.118 - Z * 0.118],
            [(0.040, 0.040), (0.028, 0.028), (0.010, 0.010)],
            "AbyssalMortar_Chitin",
            b_cl,
            sides=5,
            up=Z,
            smooth=True,
        )

        # 6. Corroded Sea-Iron Masonry Anchor Plate, Shackle Clamp & Hex Bolts seated flat on z = 0.004 m!
        plate_c = Vector((claw.x - out_horiz.x * 0.015, claw.y - out_horiz.y * 0.015, 0.024))
        mb.add_box_prism(
            plate_c,
            out_horiz,
            side_perp,
            Z,
            sx=0.132,
            sy=0.115,
            sz=0.020,  # bottom at z = 0.004 m!
            mat="AbyssalMortar_Iron",
            weight=b_cl,
            taper_top=0.88,
            smooth=False,
        )
        strap_pts = [
            plate_c - side_perp * 0.095 + Z * 0.018,
            plate_c - side_perp * 0.085 + Z * 0.095,
            plate_c + Z * 0.125,
            plate_c + side_perp * 0.085 + Z * 0.095,
            plate_c + side_perp * 0.095 + Z * 0.018,
        ]
        mb.sweep(
            strap_pts,
            [(0.022, 0.014)] * 5,
            "AbyssalMortar_Iron",
            b_cl,
            sides=4,
            up=out_horiz,
            smooth=False,
        )
        for bs in (-1.0, 1.0):
            bolt_p = plate_c + side_perp * (bs * 0.080) + out_horiz * 0.050 + Z * 0.018
            mb.add_hex_bolt(bolt_p, Z, 0.024, 0.036, "AbyssalMortar_Iron", b_cl)

        # Small barnacle on outer knee
        mb.add_barnacle(
            knee + out_horiz * 0.095 + Z * 0.01,
            (out_horiz + Z * 0.35).normalized(),
            0.032,
            0.036,
            b_lo,
            seed_val=leg["idx"] * 2.3 + sx,
        )


def build_spine_and_turret_dome(mb: MeshBuilder) -> None:
    """Organic overlapping ribbed crustacean bastion dome, iron siege straps & barnacles."""
    # 1. Dark armored flexible waist (spine_01) — dark chitinous segmented carapace bellows
    # (NO bright neon belt splitting the silhouette in half; subtle dark ribbed plates instead!)
    w_sides = 18
    w_prof = [
        (0.64, 0.48, 0.46, -0.02, 0.0),
        (0.71, 0.56, 0.54, -0.01, 0.35),
        (0.77, 0.51, 0.50, -0.01, 0.55),
        (0.84, 0.58, 0.56, 0.00, 0.80),
        (0.92, 0.62, 0.60, 0.02, 1.0),
    ]
    w_rows = []
    for z, rx, ry, yoff, _ in w_prof:
        ring = []
        for i in range(w_sides):
            ang = tau * i / w_sides
            rib = 1.0 + 0.045 * cos(6.0 * ang)
            ring.append(Vector((cos(ang) * rx * rib, yoff + sin(ang) * ry * rib, z)))
        w_rows.append(ring)

    def waist_w(p: Vector, j: int, i: int, n: int):
        t = w_prof[j][4]
        return blend("pelvis", "spine_01", t * 2.0) if t < 0.5 else blend("spine_01", "turret_base", (t - 0.5) * 2.0)

    mb.loft_closed(w_rows, "AbyssalMortar_Chitin", waist_w, cap_start=True, cap_end=True, smooth=True)

    # 2. Inner dark chitinous thorax bastion core (turret_base)
    t_sides = 18
    t_prof = [
        (0.86, 0.60, 0.58, 0.01),
        (1.00, 0.64, 0.61, 0.03),
        (1.16, 0.60, 0.57, 0.06),
        (1.31, 0.50, 0.48, 0.11),
        (1.42, 0.35, 0.35, 0.16),
    ]
    t_rows = []
    for j, (z, rx, ry, yoff) in enumerate(t_prof):
        ring = []
        for i in range(t_sides):
            ang = tau * i / t_sides
            # Recessed organic vent bays on flanks & rear cradling the bulging acid sacs!
            pocket = 1.0 - 0.15 * max(0.0, abs(cos(ang)) - 0.62) - 0.15 * max(0.0, -sin(ang) - 0.55)
            # Swept armoured breast-keel down front (+Y)
            prow = 0.075 * max(0.0, sin(ang)) ** 3 if 1 <= j <= 3 else 0.02 * max(0.0, sin(ang))
            ring.append(Vector((cos(ang) * rx * pocket, yoff + sin(ang) * ry * pocket + prow, z)))
        t_rows.append(ring)

    def thorax_w(p: Vector, j: int, i: int, n: int):
        if j == 0:
            return blend("spine_01", "turret_base", 0.75)
        if j == n - 1:
            return blend("turret_base", "head", 0.45)
        return "turret_base"

    mb.loft_closed(t_rows, "AbyssalMortar_Chitin", thorax_w, cap_start=True, cap_end=True, smooth=True)

    # 3. Sculpted Curved Overlapping Hermit-Crab / Siege-Carapace Bastion Plates (SMOOTH curved shells!)
    def add_curved_scute(
        y_span: tuple[float, float],
        z_curve: list[tuple[float, float, float, float]],  # (t, z_center, half_width, arch_drop)
        thickness: float,
        weight: str,
        keel_h: float = 0.085,
        scallop_n: int = 5,
    ) -> None:
        """Smooth organic cupped crustacean carapace plate with medial keel & recessed underside."""
        arc_u = [-1.0, -0.82, -0.55, -0.26, 0.0, 0.26, 0.55, 0.82, 1.0,
                 0.78, 0.38, 0.0, -0.38, -0.78]
        rows = []
        for t, zc, hw, drop in z_curve:
            y = y_span[0] + (y_span[1] - y_span[0]) * t
            row = []
            for idx_u, u in enumerate(arc_u):
                outer = idx_u < 9
                x = u * hw
                arch = -drop * (abs(u) ** 1.75)
                keel = keel_h * math.exp(-((u * 4.2) ** 2)) * (0.35 + 0.65 * sin(pi * t))
                rib = 0.024 * cos(u * pi * scallop_n) * sin(pi * t)
                flare = 0.045 * (t ** 2) * (1.0 - 0.35 * abs(u))
                if outer:
                    z = zc + arch + keel + rib + flare
                else:
                    z = zc + arch + flare - thickness * (1.0 - 0.40 * abs(u))
                y_curved = y - 0.16 * (u * u) * (0.45 + 0.55 * t)
                row.append(Vector((x, y_curved, z)))
            rows.append(row)
        mb.loft_closed(rows, "AbyssalMortar_Chitin", weight, cap_start=True, cap_end=True, smooth=True)

    # Lower rear sweeping carapace apron (curves smoothly beneath sac_back)
    add_curved_scute(
        y_span=(-0.16, -0.84),
        z_curve=[
            (0.0, 0.98, 0.66, 0.24),
            (0.32, 0.92, 0.74, 0.32),
            (0.68, 0.82, 0.68, 0.30),
            (0.90, 0.74, 0.52, 0.22),
            (1.0, 0.68, 0.30, 0.12),
        ],
        thickness=0.060,
        weight="turret_base",
        keel_h=0.075,
        scallop_n=4,
    )

    # Sweeping main dorsal mantle shell curving gracefully from mortar collar over the back!
    add_curved_scute(
        y_span=(0.24, -0.68),
        z_curve=[
            (0.0, 1.54, 0.40, 0.14),
            (0.24, 1.63, 0.56, 0.25),
            (0.55, 1.59, 0.58, 0.28),
            (0.82, 1.48, 0.44, 0.22),
            (1.0, 1.35, 0.22, 0.10),
        ],
        thickness=0.060,
        weight="turret_base",
        keel_h=0.115,
        scallop_n=5,
    )

    # Armored front chest bastion shield overlapping down over the waist (bridges turret & pelvis!)
    chest_rows = []
    for t, zc, hw, y_out, arch_y in (
        (0.0, 0.96, 0.40, 0.61, 0.16),
        (0.35, 0.84, 0.54, 0.68, 0.22),
        (0.75, 0.70, 0.48, 0.66, 0.20),
        (1.0, 0.58, 0.26, 0.58, 0.12),
    ):
        row = []
        for idx_u, u in enumerate((-1.0, -0.65, -0.30, 0.0, 0.30, 0.65, 1.0, 0.45, 0.0, -0.45)):
            outer = idx_u < 7
            keel = 0.065 * math.exp(-((u * 3.8) ** 2)) * sin(pi * max(0.05, min(0.95, t)))
            y = y_out - arch_y * (u * u) + (keel if outer else -0.055)
            row.append(Vector((u * hw, y, zc - 0.05 * (u * u))))
        chest_rows.append(row)
    mb.loft_closed(chest_rows, "AbyssalMortar_Chitin", "turret_base", cap_start=True, cap_end=True, smooth=True)

    # Left & Right organic curved pauldron brow-wings & flank shields framing open acid-sac vent bays!
    # Positioned generously above/below sac_l & sac_r so 1.38x sac inflation NEVER clips through!
    for side, sx in SIDES:
        # Upper curved shoulder wing arching cleanly ABOVE sac_l/sac_r
        p_rows = []
        for t, y_off, z_top, x_out in (
            (0.0, 0.34, 1.34, 0.44),
            (0.35, 0.14, 1.44, 0.68),
            (0.72, -0.18, 1.40, 0.72),
            (1.0, -0.46, 1.24, 0.52),
        ):
            ring = [
                Vector((sx * (x_out - 0.18), y_off, z_top + 0.055)),
                Vector((sx * (x_out + 0.02), y_off, z_top + 0.035)),
                Vector((sx * (x_out + 0.10), y_off, z_top - 0.055)),
                Vector((sx * (x_out + 0.00), y_off, z_top - 0.085)),
                Vector((sx * (x_out - 0.16), y_off, z_top - 0.045)),
            ]
            p_rows.append(ring if sx > 0 else list(reversed(ring)))
        mb.loft_closed(p_rows, "AbyssalMortar_Chitin", "turret_base", cap_start=True, cap_end=True, smooth=True)

        # Lower curved flank cheek-glacis framing BELOW sac_l/sac_r (covers waist cleanly!)
        c_rows = []
        for t, y_off, z_mid, x_out in (
            (0.0, 0.46, 0.80, 0.48),
            (0.40, 0.16, 0.77, 0.70),
            (0.80, -0.20, 0.75, 0.68),
            (1.0, -0.42, 0.80, 0.50),
        ):
            ring = [
                Vector((sx * (x_out - 0.12), y_off, z_mid + 0.065)),
                Vector((sx * (x_out + 0.06), y_off, z_mid + 0.035)),
                Vector((sx * (x_out + 0.10), y_off, z_mid - 0.085)),
                Vector((sx * (x_out - 0.06), y_off, z_mid - 0.110)),
            ]
            c_rows.append(ring if sx > 0 else list(reversed(ring)))
        mb.loft_closed(c_rows, "AbyssalMortar_Chitin", "turret_base", cap_start=True, cap_end=True, smooth=True)

        # Heavy corroded sea-iron siege-harness strap clamping the dorsal mantle over the front shoulder
        # (routed forward of sac_l/sac_r at y = +0.18 so it never cuts across the inflating acid sac!)
        strap_pts = [
            Vector((sx * 0.22, 0.08, 1.62)),
            Vector((sx * 0.50, 0.16, 1.46)),
            Vector((sx * 0.66, 0.22, 1.14)),
            Vector((sx * 0.66, 0.20, 0.78)),
        ]
        mb.sweep(
            strap_pts,
            [(0.036, 0.020), (0.042, 0.022), (0.042, 0.022), (0.038, 0.020)],
            "AbyssalMortar_Iron",
            "turret_base",
            sides=6,
            up=Y,
            smooth=False,
        )
        mb.add_hex_bolt(
            Vector((sx * 0.49, 0.16, 1.48)),
            Vector((sx * 0.70, 0.25, 0.66)),
            0.034,
            0.038,
            "AbyssalMortar_Iron",
            "turret_base",
        )
        mb.add_hex_bolt(
            Vector((sx * 0.66, 0.20, 0.80)),
            Vector((sx * 0.88, 0.30, -0.05)),
            0.034,
            0.038,
            "AbyssalMortar_Iron",
            "turret_base",
        )

        # Sweeping organic chitinous dorsal rib-flanges hugging OUTSIDE the rear acid reservoir!
        rib_pts = [
            Vector((sx * 0.34, -0.34, 1.54)),
            Vector((sx * 0.48, -0.50, 1.50)),
            Vector((sx * 0.55, -0.68, 1.38)),
            Vector((sx * 0.53, -0.84, 1.22)),
            Vector((sx * 0.46, -0.88, 1.04)),
            Vector((sx * 0.36, -0.80, 0.86)),
        ]
        mb.sweep(
            rib_pts,
            [(0.054, 0.034), (0.058, 0.038), (0.052, 0.034), (0.044, 0.028), (0.036, 0.024), (0.024, 0.018)],
            "AbyssalMortar_Chitin",
            "turret_base",
            sides=6,
            up=X * sx,
            smooth=True,
        )

        # Barnacle clusters encrusted tightly along shell plate rims & shoulder flanges!
        for b_idx, (bx, by, bz, nx, ny, nz, br, bh) in enumerate(
            [
                (0.42, -0.26, 1.53, 0.45, -0.30, 0.84, 0.052, 0.058),
                (0.50, -0.32, 1.46, 0.65, -0.30, 0.70, 0.036, 0.042),
                (0.58, 0.24, 1.37, 0.75, 0.40, 0.52, 0.044, 0.048),
                (0.64, 0.14, 1.38, 0.85, 0.22, 0.45, 0.048, 0.052),
                (0.68, -0.10, 0.80, 0.90, -0.10, 0.28, 0.042, 0.046),
                (0.36, 0.62, 0.84, 0.42, 0.88, 0.20, 0.036, 0.040),
            ]
        ):
            mb.add_barnacle(
                Vector((sx * bx, by, bz)),
                Vector((sx * nx, ny, nz)),
                br,
                bh,
                "turret_base",
                seed_val=b_idx * 3.1 + sx * 1.9,
            )


def build_acid_sacs(mb: MeshBuilder) -> None:
    """Three smooth, bulging translucent glowing green acid bladder sacs emerging from carapace vents."""

    def add_sac(
        bone_name: str,
        root_pos: Vector,
        axis_dir: Vector,
        length: float,
        rx: float,
        rz: float,
        segs: int,
        rings_n: int,
        lobe_seed: float,
    ) -> None:
        d = Vector(axis_dir).normalized()
        u, v = forest.frame_vectors(d)
        rows = []
        for j in range(rings_n):
            t = j / (rings_n - 1)
            # Smooth bulbous organic tear-bladder profile
            bulge = sin(pi * (t ** 0.74)) * (0.45 + 0.68 * smoothstep(0.0, 0.46, t))
            if j == 0:
                bulge = 0.40
            elif j == rings_n - 1:
                bulge = 0.16
            center = Vector(root_pos) + d * (length * t)
            ring = []
            for i in range(segs):
                ang = tau * i / segs
                lobe = 1.0 + 0.065 * sin(3.0 * ang + lobe_seed) * sin(pi * t) + 0.03 * cos(5.0 * ang - t * 3.5)
                pt = center + (u * (rx * cos(ang)) + v * (rz * sin(ang))) * (bulge * lobe)
                ring.append(pt)
            rows.append(ring)

        def sac_weight(p: Vector, j: int, i: int, nrows: int):
            t = j / max(1, nrows - 1)
            return blend("turret_base", bone_name, smoothstep(0.06, 0.34, t))

        mb.loft_closed(rows, "AbyssalMortar_AcidGlow", sac_weight, cap_start=True, cap_end=True, smooth=True)

        # Dark chitinous vent-gasket rim gripping the sac root
        rim_rows = []
        for rf, rad_m in ((0.0, 0.58), (0.07, 0.68), (0.15, 0.52)):
            c = Vector(root_pos) + d * (length * rf)
            rim_rows.append(
                [c + (u * (rx * cos(tau * i / 12)) + v * (rz * sin(tau * i / 12))) * rad_m for i in range(12)]
            )
        mb.loft_closed(rim_rows, "AbyssalMortar_Chitin", "turret_base", cap_start=False, cap_end=False, smooth=True)

    # Left & Right lateral bulging acid bladders protruding visibly in front-three-quarter & side views!
    for side, sx in SIDES:
        add_sac(
            f"sac_{side}",
            root_pos=Vector((sx * 0.34, -0.10, 1.08)),
            axis_dir=Vector((sx * 0.92, -0.24, 0.30)),
            length=0.47,
            rx=0.22,
            rz=0.22,
            segs=14,
            rings_n=8,
            lobe_seed=1.1 * sx,
        )

    # Huge rear dorsal main venom reservoir bladder cradling cleanly behind the mortar dome!
    add_sac(
        "sac_back",
        root_pos=Vector((0.0, -0.32, 1.04)),
        axis_dir=Vector((0.0, -0.92, 0.39)),
        length=0.66,
        rx=0.35,
        rz=0.31,
        segs=16,
        rings_n=9,
        lobe_seed=0.4,
    )


def build_mortar_head_and_siphon(mb: MeshBuilder) -> None:
    """Smooth flared ribbed mortar siphon cannon, ring of curved fangs, glowing bile throat & swept horn crest."""
    # 1. 22-sided silky-smooth flared ribbed mortar siphon barrel + deep glowing emerald throat
    sides = 22
    siphon_profile = [
        (-0.08, 0.34, False, 0.00),
        (0.06, 0.36, False, 0.045),
        (0.18, 0.31, False, 0.025),
        (0.32, 0.345, False, 0.060),  # organic pressure ring 1
        (0.46, 0.295, False, 0.025),
        (0.60, 0.33, False, 0.065),   # organic pressure ring 2
        (0.75, 0.31, False, 0.032),
        (0.84, 0.365, False, 0.060),  # flared organic mortar bell
        (0.905, 0.345, False, 0.045), # rolled outer lip
        (0.910, 0.285, False, 0.025), # dark chitin inner lip roll (frames the green glow crisply!)
        (0.86, 0.245, True, 0.020),   # glowing bile throat starts inside rim
        (0.70, 0.200, True, 0.015),
        (0.48, 0.165, True, 0.010),
        (0.24, 0.125, True, 0.005),
    ]

    ring_verts: list[list[int]] = []
    for j, (along, rad, is_glow, ramp) in enumerate(siphon_profile):
        c = MORTAR_BASE + MORTAR_DIR * along
        rx = rad * 1.04
        ry = rad * 0.96
        w = blend("turret_base", "head", smoothstep(-0.08, 0.14, along)) if not is_glow and j <= 1 else "head"
        ring = []
        for i in range(sides):
            ang = tau * i / sides
            flute = 1.0 + ramp * cos(6.0 * ang) + 0.018 * sin(3.0 * ang)
            beak = 0.048 * max(0.0, sin(ang)) ** 2 if j in (7, 8, 9) else 0.0
            pt = c + X * (rx * cos(ang) * flute) + MORTAR_UP * (ry * sin(ang) * flute) + MORTAR_DIR * beak
            ring.append(mb.add_vert(pt, w))
        ring_verts.append(ring)

    for j in range(len(ring_verts) - 1):
        mat = "AbyssalMortar_AcidGlow" if siphon_profile[j + 1][2] else "AbyssalMortar_Chitin"
        a, b = ring_verts[j], ring_verts[j + 1]
        for i in range(sides):
            ni = (i + 1) % sides
            mb.add_face((a[i], a[ni], b[ni], b[i]), mat, smooth=True)

    r_base = ring_verts[0]
    c_base = mb.add_vert(MORTAR_BASE - MORTAR_DIR * 0.08, "turret_base")
    for i in range(sides):
        mb.add_face((c_base, r_base[(i + 1) % sides], r_base[i]), "AbyssalMortar_Chitin", smooth=True)

    r_throat = ring_verts[-1]
    c_throat = mb.add_vert(MORTAR_BASE + MORTAR_DIR * 0.30, "head")
    for i in range(sides):
        mb.add_face((c_throat, r_throat[i], r_throat[(i + 1) % sides]), "AbyssalMortar_AcidGlow", smooth=True)

    # Bubbling pressurized acid globule deep inside the mortar throat
    glob_c = MORTAR_BASE + MORTAR_DIR * 0.48
    g_rows = []
    for j in range(5):
        theta = 0.16 + (pi - 0.32) * j / 4.0
        g_rows.append(
            [
                glob_c
                + X * (0.145 * sin(theta) * cos(tau * i / 10))
                + MORTAR_UP * (0.135 * sin(theta) * sin(tau * i / 10))
                + MORTAR_DIR * (0.155 * cos(theta))
                for i in range(10)
            ]
        )
    mb.loft_closed(g_rows, "AbyssalMortar_AcidGlow", "head", cap_start=True, cap_end=True, smooth=True)

    # 2. Ring of 10 Curved Wicked Chitinous Muzzle Fangs inside the flared siphon rim!
    n_teeth = 10
    for k in range(n_teeth):
        ang = tau * k / n_teeth + pi / n_teeth
        radial = (X * cos(ang) + MORTAR_UP * sin(ang)).normalized()
        is_major = k % 2 == 0
        t_len = 0.155 if is_major else 0.110
        t_rad = 0.032 if is_major else 0.023
        root = MORTAR_BASE + MORTAR_DIR * 0.855 + radial * 0.285
        mid = root + MORTAR_DIR * (t_len * 0.62) - radial * (t_len * 0.22)
        tip = root + MORTAR_DIR * (t_len * 0.96) - radial * (t_len * 0.56)
        mb.sweep(
            [root - MORTAR_DIR * 0.03, root, mid, tip],
            [t_rad * 1.15, t_rad, t_rad * 0.56, 0.004],
            "AbyssalMortar_Chitin",
            "head",
            sides=5,
            up=radial,
            smooth=True,
        )

    # 3. Corroded Sea-Iron Muzzle Pressure-Collar riveted around the mortar barrel
    iron_ring_c = MORTAR_BASE + MORTAR_DIR * 0.53
    mb.sweep(
        [
            iron_ring_c - MORTAR_DIR * 0.052,
            iron_ring_c - MORTAR_DIR * 0.02,
            iron_ring_c + MORTAR_DIR * 0.02,
            iron_ring_c + MORTAR_DIR * 0.052,
        ],
        [(0.348, 0.328), (0.374, 0.354), (0.374, 0.354), (0.348, 0.328)],
        "AbyssalMortar_Iron",
        "head",
        sides=14,
        up=MORTAR_UP,
        smooth=False,
    )
    for ang_deg in (-65, 65, -145, 145):
        a = radians(ang_deg)
        rad_v = (X * cos(a) + MORTAR_UP * sin(a)).normalized()
        mb.add_hex_bolt(iron_ring_c + rad_v * 0.358, rad_v, 0.026, 0.032, "AbyssalMortar_Iron", "head")

    # 4. Smooth Sweeping Overarching Armored Mortar-Hood Crest (curves organically over siphon!)
    hood_arc = [-1.0, -0.75, -0.42, -0.16, 0.0, 0.16, 0.42, 0.75, 1.0, 0.62, 0.0, -0.62]
    hood_rows = []
    for t, along, lift, hw, drop, thick in (
        (0.0, 0.76, 0.31, 0.28, 0.15, 0.042),
        (0.28, 0.54, 0.40, 0.42, 0.24, 0.062),
        (0.62, 0.26, 0.46, 0.48, 0.28, 0.066),
        (0.86, 0.04, 0.44, 0.40, 0.22, 0.056),
        (1.0, -0.08, 0.39, 0.28, 0.14, 0.042),
    ):
        c = MORTAR_BASE + MORTAR_DIR * along + MORTAR_UP * lift
        row = []
        for idx_u, u in enumerate(hood_arc):
            outer = idx_u < 9
            keel = 0.095 * math.exp(-((u * 3.8) ** 2)) * (0.35 + 0.65 * sin(pi * t))
            if outer:
                pt = c + X * (u * hw) + MORTAR_UP * (-drop * (abs(u) ** 1.7) + keel) - MORTAR_DIR * (0.09 * u * u)
            else:
                pt = c + X * (u * hw) + MORTAR_UP * (-drop * (abs(u) ** 1.7) - thick) - MORTAR_DIR * (0.09 * u * u)
            row.append(pt)
        hood_rows.append(row)
    mb.loft_closed(hood_rows, "AbyssalMortar_Chitin", "head", cap_start=True, cap_end=True, smooth=True)

    # Twin dramatic recurved abyssal crest-horns crowning the mortar hood up to z ~ 2.15 m!
    for side, sx in SIDES:
        h_pts = [
            Vector((sx * 0.25, 0.40, 1.70)),
            Vector((sx * 0.38, 0.31, 1.90)),
            Vector((sx * 0.46, 0.20, 2.07)),
            Vector((sx * 0.43, 0.12, 2.155)),
        ]
        mb.sweep(
            h_pts,
            [(0.068, 0.058), (0.054, 0.046), (0.030, 0.026), (0.007, 0.007)],
            "AbyssalMortar_Chitin",
            "head",
            sides=6,
            up=Y,
            smooth=True,
        )
        # Swept orbital brow-horn protecting each eyestalk socket
        b_pts = [
            Vector((sx * 0.30, 0.42, 1.48)),
            Vector((sx * 0.44, 0.52, 1.58)),
            Vector((sx * 0.52, 0.62, 1.64)),
        ]
        mb.sweep(
            b_pts,
            [(0.042, 0.034), (0.026, 0.022), (0.006, 0.006)],
            "AbyssalMortar_Chitin",
            "head",
            sides=5,
            up=Z,
            smooth=True,
        )
        mb.add_barnacle(
            Vector((sx * 0.35, 0.46, 1.76)),
            Vector((sx * 0.65, 0.35, 0.65)),
            0.038,
            0.042,
            "head",
            seed_val=4.5 + sx,
        )


def build_mouthparts_and_eyestalks(mb: MeshBuilder) -> None:
    """Heavy serrated crustacean mandibles, armored chin jaw, and fiery glowing compound eyestalks."""
    # 1. Heavy serrated lower jaw / armored labium under the mortar barrel (`jaw`)
    jaw_rows = []
    for t, y, z, hw, ht in (
        (0.0, 0.32, 0.94, 0.25, 0.075),
        (0.35, 0.52, 0.91, 0.29, 0.082),
        (0.75, 0.70, 0.90, 0.23, 0.064),
        (1.0, 0.81, 0.93, 0.12, 0.035),
    ):
        row = []
        for i in range(10):
            ang = tau * i / 10.0
            serr = 1.0 + (0.14 * max(0.0, sin(ang)) if i in (1, 3, 4) else 0.0)
            pt = Vector((cos(ang) * hw, y - 0.045 * (cos(ang) ** 2), z + sin(ang) * ht * serr))
            row.append(pt)
        jaw_rows.append(row)
    mb.loft_closed(jaw_rows, "AbyssalMortar_Chitin", "jaw", cap_start=True, cap_end=True, smooth=True)

    # Glowing toxic bile pool recessed inside the lower mouth cavity
    mb.sweep(
        [Vector((0.0, 0.40, 1.00)), Vector((0.0, 0.58, 0.98)), Vector((0.0, 0.72, 0.97))],
        [(0.14, 0.042), (0.15, 0.048), (0.07, 0.025)],
        "AbyssalMortar_AcidGlow",
        "jaw",
        sides=8,
        up=Z,
        smooth=True,
    )

    # 2. Bold curved serrated scissor-mandibles (`mandible_l`, `mandible_r`)
    for side, sx in SIDES:
        b_mand = f"mandible_{side}"
        m_pts = [
            Vector((sx * 0.27, 0.40, 1.06)),
            Vector((sx * 0.35, 0.56, 1.04)),
            Vector((sx * 0.30, 0.72, 1.02)),
            Vector((sx * 0.17, 0.84, 1.01)),
            Vector((sx * 0.06, 0.87, 1.02)),
        ]
        mb.sweep(
            m_pts,
            [(0.062, 0.068), (0.058, 0.064), (0.046, 0.052), (0.028, 0.032), (0.007, 0.007)],
            "AbyssalMortar_Chitin",
            b_mand,
            sides=6,
            up=Z,
            smooth=True,
        )
        for ty, tx, tz in ((0.60, 0.29, 1.035), (0.73, 0.22, 1.020)):
            base = Vector((sx * tx, ty, tz))
            tip = base + Vector((-sx * 0.095, 0.038, 0.008))
            mb.sweep([base, tip], [0.024, 0.004], "AbyssalMortar_Chitin", b_mand, sides=4, up=Z, smooth=True)

    # 3. Sleek Armored Deep-Sea Stalked Compound Eyes (`eyestalk_l`, `eyestalk_r`)
    for side, sx in SIDES:
        b_eye = f"eyestalk_{side}"
        e_head, e_tail = JOINTS[b_eye]
        e_dir = (e_tail - e_head).normalized()
        u_vec = Z.cross(e_dir).normalized()
        v_vec = e_dir.cross(u_vec).normalized()

        # Curved segmented chitinous eyestalk emerging cleanly from orbital socket
        stalk_pts = [
            e_head - e_dir * 0.05,
            e_head.lerp(e_tail, 0.30) + v_vec * 0.025,
            e_head.lerp(e_tail, 0.65) + v_vec * 0.020,
            e_tail - e_dir * 0.025,
        ]
        mb.sweep(
            stalk_pts,
            [(0.062, 0.056), (0.045, 0.042), (0.050, 0.048), (0.072, 0.066)],
            "AbyssalMortar_Chitin",
            lambda p, j, i, n, be=b_eye: blend("head", be, smoothstep(0.0, 0.45, j / max(1, n - 1))),
            sides=8,
            up=Z,
            smooth=True,
        )

        # Curved dark-chitin orbital cowl wrapping organically around top/sides of the eye globe
        cowl_rows = []
        for t, along, w, lift in ((0.0, -0.055, 0.070, 0.028), (0.45, 0.005, 0.088, 0.044), (1.0, 0.068, 0.062, 0.024)):
            c = e_tail + e_dir * along + v_vec * lift
            row = [
                c - u_vec * w - v_vec * 0.040,
                c - u_vec * (w * 0.55) + v_vec * 0.024,
                c + v_vec * 0.038,
                c + u_vec * (w * 0.55) + v_vec * 0.024,
                c + u_vec * w - v_vec * 0.040,
                c - v_vec * 0.012,
            ]
            cowl_rows.append(row)
        mb.loft_closed(cowl_rows, "AbyssalMortar_Chitin", b_eye, cap_start=True, cap_end=True, smooth=True)

        # Piercing glowing fiery-amber/chartreuse compound eye globe (`AbyssalMortar_EyeGlow`)
        eye_c = e_tail + e_dir * 0.020 - v_vec * 0.006
        eye_rows = []
        for j in range(6):
            theta = 0.14 + (pi - 0.28) * j / 5.0
            r_ring = sin(theta)
            z_ring = cos(theta)
            eye_rows.append(
                [
                    eye_c
                    + u_vec * (0.066 * r_ring * cos(tau * i / 12))
                    + v_vec * (0.060 * r_ring * sin(tau * i / 12))
                    + e_dir * (0.072 * z_ring)
                    for i in range(12)
                ]
            )
        mb.loft_closed(eye_rows, "AbyssalMortar_EyeGlow", b_eye, cap_start=True, cap_end=True, smooth=True)


# ---------------------------------------------------------------------------
# 1024x1024 Seamless Rest-Space Procedural PBR Maps


def _voronoi_3d(pts: np.ndarray, freq: float, seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Fast vectorized 3D periodic-hashed Voronoi cellular field (F1, F2-F1 edge, cell_id)."""
    q = pts * np.float32(freq)
    base = np.floor(q).astype(np.int64)
    frac = q - base.astype(np.float32)

    f1 = np.full(pts.shape[0], 9.0, dtype=np.float32)
    f2 = np.full(pts.shape[0], 9.0, dtype=np.float32)
    cell_val = np.zeros(pts.shape[0], dtype=np.float32)

    m0, m1, m2 = np.int64(73856093), np.int64(19349663), np.int64(83492791)
    s = np.int64(seed)

    for dx in (-1, 0, 1):
        ix = base[:, 0] + dx
        hx = (ix * m0) ^ s
        for dy in (-1, 0, 1):
            iy = base[:, 1] + dy
            hxy = hx ^ (iy * m1)
            for dz in (-1, 0, 1):
                iz = base[:, 2] + dz
                h = (hxy ^ (iz * m2)) & np.int64(0xFFFFFFFF)
                jx = ((h * np.int64(1664525) + np.int64(1013904223)) & np.int64(0xFFFF)).astype(np.float32) / 65535.0
                jy = (((h >> 8) * np.int64(22695477) + np.int64(1)) & np.int64(0xFFFF)).astype(np.float32) / 65535.0
                jz = (((h >> 16) * np.int64(1103515245) + np.int64(12345)) & np.int64(0xFFFF)).astype(np.float32) / 65535.0
                px = np.float32(dx) + np.float32(0.14) + jx * np.float32(0.72) - frac[:, 0]
                py = np.float32(dy) + np.float32(0.14) + jy * np.float32(0.72) - frac[:, 1]
                pz = np.float32(dz) + np.float32(0.14) + jz * np.float32(0.72) - frac[:, 2]
                d2 = px * px + py * py + pz * pz
                closer = d2 < f1
                f2 = np.where(closer, f1, np.minimum(f2, d2))
                f1 = np.where(closer, d2, f1)
                cell_val = np.where(closer, jx, cell_val)

    d1 = np.sqrt(np.maximum(f1, 1e-8))
    d2 = np.sqrt(np.maximum(f2, 1e-8))
    edge = np.clip(d2 - d1, 0.0, 1.0)
    return d1, edge, cell_val


def _sample_pbr_slot(
    mat_name: str,
    pts: np.ndarray,
    nrms: np.ndarray,
    tab: np.ndarray,
) -> dict[str, np.ndarray | None]:
    """Evaluate refined 3D rest-space PBR fields for one material slot."""
    fbm3 = forest_surface._fbm3
    val3 = forest_surface._value3
    ridged = forest_surface._ridged
    sstep = forest_surface._smoothstep

    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    nx, ny, nz = nrms[:, 0], nrms[:, 1], nrms[:, 2]
    n_pts = pts.shape[0]

    def mixc(c0, c1, t):
        t = np.clip(t, 0.0, 1.0).astype(np.float32)
        a = np.asarray(c0, dtype=np.float32)
        b = np.asarray(c1, dtype=np.float32)
        return a + (b - a) * t[..., None]

    if mat_name == "AbyssalMortar_Chitin":
        # Sleek iridescent dark abyssal blue-violet-black carapace with crisp localized calcified
        # barnacle crusts ONLY on sculpted barnacles, deep crevices & subtle salt-line rims!
        warp = (fbm3(pts, (3.4, 3.4, 3.4), SEED + 11, tab, 2) - 0.5) * 0.042
        q = pts + warp[:, None]

        # Multi-scale Voronoi armored chitin cell mottling + micro carapace pits
        d1_macro, edge_macro, cell_macro = _voronoi_3d(q, 5.8, SEED + 23)
        _, edge_mid, cell_mid = _voronoi_3d(q, 18.0, SEED + 37)
        pit_d1, _, _ = _voronoi_3d(q, 54.0, SEED + 53)
        pits = sstep(0.26, 0.07, pit_d1)

        # Curved oceanic shell growth striations & iridescent ridges
        radial_d = np.sqrt(x * x + y * y)
        growth_phase = z * 34.0 + radial_d * 22.0 + fbm3(q, (4.5, 4.5, 4.5), SEED + 67, tab, 2) * 5.2
        striations = (0.5 + 0.5 * np.sin(growth_phase)) ** 2.6
        fine_grain = val3(pts, (95.0, 95.0, 95.0), SEED + 79, tab)
        broad = fbm3(pts, (2.4, 2.4, 2.4), SEED + 89, tab, 3)

        # Localized calcified barnacles: crisp bright ivory cones with dark hollow mouth centers!
        barnacle_shell = np.zeros(n_pts, dtype=np.float32)
        barnacle_mouth = np.zeros(n_pts, dtype=np.float32)
        for bx, by, bz, brad in BARNACLE_CENTERS:
            dist = np.sqrt((x - bx) ** 2 + (y - by) ** 2 + (z - bz) ** 2)
            barnacle_shell = np.maximum(barnacle_shell, sstep(brad * 1.15, brad * 0.42, dist))
            barnacle_mouth = np.maximum(barnacle_mouth, sstep(brad * 0.30, brad * 0.08, dist))

        # Tight gritty calcified edge-frost ONLY inside narrow crevices & lowest brine line (NO cow blotches!)
        crust_noise = fbm3(q, (14.0, 14.0, 14.0), SEED + 101, tab, 3)
        crevice_lime = sstep(0.065, 0.008, edge_macro) * sstep(0.56, 0.80, crust_noise) * 0.72
        brine_rim = sstep(0.24, 0.04, z) * sstep(0.54, 0.78, crust_noise) * 0.55
        calcified = np.clip(barnacle_shell * 0.96 + crevice_lime + brine_rim, 0.0, 1.0)
        calcified = sstep(0.32, 0.72, calcified + 0.14 * (fine_grain - 0.5))

        # Rich dark-fantasy abyssal crustacean palette: obsidian-navy base, deep violet flanks, petrol-teal crown
        deep_abyss = np.array([0.022, 0.032, 0.068], dtype=np.float32)    # abyssal trench obsidian-blue
        mid_chitin = np.array([0.056, 0.095, 0.185], dtype=np.float32)    # dark marine sapphire carapace
        violet_sheen = np.array([0.135, 0.075, 0.235], dtype=np.float32)  # iridescent deep-sea violet
        teal_ridge = np.array([0.085, 0.225, 0.270], dtype=np.float32)    # wet oceanic petrol highlight
        lime_crust = np.array([0.620, 0.635, 0.565], dtype=np.float32)    # calcified bone-ivory barnacles
        lime_dark = np.array([0.280, 0.300, 0.275], dtype=np.float32)

        dome = sstep(0.04, 0.42, edge_macro)
        col = mixc(deep_abyss, mid_chitin, 0.30 + 0.58 * broad + 0.24 * cell_macro)
        col = mixc(col, violet_sheen, 0.58 * sstep(0.32, 0.78, cell_mid) * (0.35 + 0.65 * np.abs(nx)))
        col = mixc(col, teal_ridge, 0.52 * striations * sstep(0.15, 0.85, nz) * dome)

        # Deep armored seam occlusion & pitted micro-texture
        seam_ao = 1.0 - 0.52 * sstep(0.11, 0.008, edge_macro) - 0.32 * pits
        col = col * np.clip(seam_ao, 0.24, 1.15)[..., None]

        # Pale ivory-bone fang tips around the mortar rim, curved horn tips & mandible pincer tips!
        siphon_d = np.sqrt(x * x + (y - MUZZLE_REST_BLENDER.y) ** 2 + (z - MUZZLE_REST_BLENDER.z) ** 2)
        fang_bone = sstep(0.36, 0.19, siphon_d) * sstep(1.78, 2.02, z) * 0.72
        horn_tip = sstep(1.94, 2.15, z) * 0.48
        mand_tip = sstep(0.68, 0.86, y) * sstep(0.24, 0.04, np.abs(x)) * sstep(0.92, 1.04, z) * sstep(1.16, 1.04, z) * 0.58
        col = mixc(
            col,
            np.array([0.58, 0.59, 0.48], dtype=np.float32),
            np.clip(fang_bone + horn_tip + mand_tip, 0.0, 0.82),
        )

        # Apply localized calcified barnacles (with dark barnacle aperture center)
        lime_col = mixc(lime_dark, lime_crust, 0.30 + 0.70 * fine_grain)
        albedo = mixc(col, lime_col, calcified)
        albedo = mixc(albedo, np.array([0.04, 0.045, 0.05], dtype=np.float32), barnacle_mouth * 0.85)

        height = (
            0.46
            + 0.18 * dome
            + 0.10 * striations
            + 0.08 * (broad - 0.5)
            - 0.15 * pits
            - 0.12 * sstep(0.14, 0.01, edge_mid)
            + 0.20 * calcified * (0.55 + 0.45 * fine_grain)
            - 0.22 * barnacle_mouth
        )
        height = np.clip(height, 0.0, 1.0)

        # Wet glossy dark abyssal chitin (~0.24 roughness) vs chalky dry barnacle crusts (~0.78 roughness)
        rough = np.clip(
            0.24 + 0.09 * (1.0 - dome) + 0.08 * pits + 0.05 * (fine_grain - 0.5) + 0.52 * calcified,
            0.18,
            0.88,
        )
        return {"albedo": albedo, "height": height, "roughness": rough, "metallic": None, "emission": None}

    if mat_name == "AbyssalMortar_Iron":
        # Heavy corroded sea-iron shackles, straps, and masonry bolts
        warp = (fbm3(pts, (4.5, 4.5, 4.5), SEED + 211, tab, 2) - 0.5) * 0.024
        q = pts + warp[:, None]
        _, hammer_edge, hammer_cell = _voronoi_3d(q, 26.0, SEED + 223)
        pit_d1, _, _ = _voronoi_3d(q, 62.0, SEED + 239)
        pits = sstep(0.30, 0.09, pit_d1)

        streak = fbm3(np.stack([x * 16.0, y * 16.0, z * 3.5], axis=1), (1.0, 1.0, 1.0), SEED + 251, tab, 3)
        rust_blob = fbm3(q, (7.5, 7.5, 7.5), SEED + 263, tab, 3)
        fine = val3(pts, (120.0, 120.0, 120.0), SEED + 277, tab)

        rust = sstep(0.40, 0.70, 0.56 * rust_blob + 0.36 * streak + 0.26 * pits)
        verdigris = sstep(0.26, 0.03, z) * sstep(0.54, 0.78, rust_blob) * 0.50

        iron_dark = np.array([0.105, 0.120, 0.145], dtype=np.float32)
        iron_edge = np.array([0.285, 0.315, 0.360], dtype=np.float32)
        rust_deep = np.array([0.300, 0.115, 0.045], dtype=np.float32)
        rust_bright = np.array([0.550, 0.220, 0.072], dtype=np.float32)
        salt_teal = np.array([0.220, 0.380, 0.330], dtype=np.float32)

        metal_col = mixc(iron_dark, iron_edge, 0.32 + 0.55 * hammer_cell + 0.20 * sstep(0.05, 0.30, hammer_edge))
        rust_col = mixc(rust_deep, rust_bright, 0.30 + 0.70 * fine)
        albedo = mixc(metal_col, rust_col, rust)
        albedo = mixc(albedo, salt_teal, verdigris)
        albedo *= np.clip(1.0 - 0.38 * pits, 0.45, 1.05)[..., None]

        height = np.clip(
            0.52 + 0.12 * hammer_cell - 0.22 * pits - 0.12 * rust * (1.0 - fine) + 0.06 * (fine - 0.5),
            0.0,
            1.0,
        )
        rough = np.clip(0.30 + 0.50 * rust + 0.18 * pits + 0.12 * verdigris + 0.08 * (fine - 0.5), 0.22, 0.92)
        metallic = np.clip(0.88 - 0.64 * rust - 0.40 * verdigris - 0.20 * pits, 0.10, 0.92)
        return {"albedo": albedo, "height": height, "roughness": rough, "metallic": metallic, "emission": None}

    if mat_name == "AbyssalMortar_AcidGlow":
        # Organic pulsing radioactive chartreuse-emerald (#58ff2a) veined translucent venom sacs & throat!
        # Heavy domain-warped organic branching capillaries (NOT uniform Voronoi tiles!)
        w1 = fbm3(pts, (4.2, 4.2, 4.2), SEED + 311, tab, 2) - 0.5
        w2 = fbm3(pts + 1.7, (7.8, 7.8, 7.8), SEED + 313, tab, 2) - 0.5
        q = pts + np.stack([w1 * 0.095 + w2 * 0.032, w2 * 0.085 - w1 * 0.035, (w1 - w2) * 0.075], axis=1)

        # Branching organic blood/bile vessel web using warped ridged fBm + sparse fine capillary web
        v_major = sstep(0.84, 0.965, ridged(fbm3(q, (6.2, 6.2, 6.2), SEED + 347, tab, 3)))
        v_branch = sstep(0.86, 0.975, ridged(fbm3(q * 1.4 + 0.6, (12.5, 12.5, 12.5), SEED + 353, tab, 2))) * 0.70
        _, v_cap_edge, _ = _voronoi_3d(q, 14.0, SEED + 317)
        v_cap = sstep(0.055, 0.008, v_cap_edge) * 0.48
        veins = np.clip(v_major + v_branch * 0.65 + v_cap * 0.55, 0.0, 1.0)

        # Luminous boiling acid bubbles / sub-dermal hotspots
        b_d1, _, b_cell = _voronoi_3d(q, 15.0, SEED + 359)
        hot_motes = sstep(0.32, 0.08, b_d1) * sstep(0.40, 0.88, b_cell)
        pulse_mottle = fbm3(pts, (4.8, 4.8, 4.8), SEED + 373, tab, 2)
        fine = val3(pts, (80.0, 80.0, 80.0), SEED + 389, tab)

        # Extra incandescent throat-core hotspot deep inside the mortar siphon
        throat_core_p = MORTAR_BASE + MORTAR_DIR * 0.48
        throat_dist = np.sqrt(
            (x - throat_core_p.x) ** 2 + (y - throat_core_p.y) ** 2 + (z - throat_core_p.z) ** 2
        )
        throat_heat = sstep(0.36, 0.12, throat_dist)

        vein_dark = np.array([0.028, 0.135, 0.048], dtype=np.float32)   # deep dark organic viridian capillaries
        bile_deep = np.array([0.115, 0.620, 0.075], dtype=np.float32)
        bile_acid = np.array([0.345, 1.000, 0.165], dtype=np.float32)   # #58ff2a radioactive chartreuse-emerald!
        bile_hot = np.array([0.820, 1.000, 0.420], dtype=np.float32)    # incandescent boiling core

        core_col = mixc(bile_deep, bile_acid, 0.40 + 0.60 * pulse_mottle)
        core_col = mixc(core_col, bile_hot, np.clip(0.55 * hot_motes + 0.72 * throat_heat, 0.0, 1.0))
        albedo = mixc(core_col, vein_dark, 0.86 * veins)

        # Bright translucent emission carved dramatically by dark sub-dermal veins
        glow_mask = np.clip(
            (0.62 + 0.34 * pulse_mottle + 0.38 * hot_motes + 0.42 * throat_heat) * (1.0 - 0.82 * veins),
            0.08,
            1.0,
        )
        emission = mixc(bile_deep, bile_acid, 0.52 + 0.48 * pulse_mottle)
        emission = mixc(emission, bile_hot, np.clip(0.45 * hot_motes + 0.65 * throat_heat, 0.0, 1.0)) * glow_mask[..., None]

        height = np.clip(0.48 + 0.28 * veins + 0.10 * hot_motes + 0.05 * (fine - 0.5), 0.0, 1.0)
        rough = np.clip(0.14 + 0.20 * veins + 0.05 * (fine - 0.5), 0.09, 0.38)
        return {"albedo": albedo, "height": height, "roughness": rough, "metallic": None, "emission": emission}

    # AbyssalMortar_EyeGlow — piercing fiery toxic-amber/chartreuse compound stalked eyes with dark slit pupil!
    f_d1, f_edge, f_cell = _voronoi_3d(pts, 125.0, SEED + 409)
    ommatidia = sstep(0.03, 0.26, f_edge)
    mottle = fbm3(pts, (20.0, 20.0, 20.0), SEED + 421, tab, 2)

    # Compute local forward/up coordinates relative to each eye center for sharp menacing slit pseudopupil!
    el_c = JOINTS["eyestalk_l"][1]
    er_c = JOINTS["eyestalk_r"][1]
    use_r = x >= 0.0
    ex = np.where(use_r, x - er_c.x, x - el_c.x)
    ez = z - el_c.z
    # Horizontal-slanted predatory crustacean pseudopupil on the forward-facing cornea (+Y)
    slit = sstep(0.015, 0.005, np.abs(ez)) * sstep(0.044, 0.018, np.abs(ex)) * sstep(0.35, 0.72, ny)

    iris_focus = sstep(0.08, 0.88, ny)
    rim_col = np.array([0.140, 0.760, 0.100], dtype=np.float32)     # toxic emerald outer rim
    amber_col = np.array([1.000, 0.640, 0.050], dtype=np.float32)   # fiery toxic amber-gold iris!
    hot_core = np.array([1.000, 0.940, 0.280], dtype=np.float32)    # burning yellow-green center
    facet_line = np.array([0.040, 0.100, 0.025], dtype=np.float32)
    pupil_col = np.array([0.015, 0.020, 0.010], dtype=np.float32)

    col = mixc(rim_col, amber_col, 0.28 + 0.72 * iris_focus)
    col = mixc(col, hot_core, 0.55 * sstep(0.55, 0.92, ny) * (0.5 + 0.5 * f_cell))
    albedo = mixc(facet_line, col, 0.22 + 0.78 * ommatidia)
    albedo = mixc(albedo, pupil_col, slit * 0.92)
    emission = albedo * ((0.70 + 0.30 * mottle + 0.28 * iris_focus) * (1.0 - 0.88 * slit))[..., None]

    height = np.clip(0.36 + 0.54 * ommatidia + 0.10 * (1.0 - f_d1), 0.0, 1.0)
    rough = np.clip(0.08 + 0.10 * (1.0 - ommatidia), 0.05, 0.22)
    return {"albedo": albedo, "height": height, "roughness": rough, "metallic": None, "emission": emission}


def _triangle_texels_with_normals(mesh_obj: bpy.types.Object, slot: int, size: int):
    """Rasterize triangles of one material slot into (flat_idx, rest_pos, rest_normal)."""
    mesh = mesh_obj.data
    uv_data = mesh.uv_layers[0].data
    positions = [v.co for v in mesh.vertices]
    normals = [v.normal for v in mesh.vertices]
    uv = [(e.uv[0], e.uv[1]) for e in uv_data]

    chunks = []
    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        loops = list(poly.loop_indices)
        for corner in range(1, len(loops) - 1):
            li0, li1, li2 = loops[0], loops[corner], loops[corner + 1]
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
            wa, wb, wc = wa[iy, ix], wb[iy, ix], wc[iy, ix]

            p0, p1, p2 = positions[vi0], positions[vi1], positions[vi2]
            n0, n1, n2 = normals[vi0], normals[vi1], normals[vi2]
            pts = np.empty((iy.size, 3), dtype=np.float32)
            pts[:, 0] = wa * p0.x + wb * p1.x + wc * p2.x
            pts[:, 1] = wa * p0.y + wb * p1.y + wc * p2.y
            pts[:, 2] = wa * p0.z + wb * p1.z + wc * p2.z

            nrm = np.empty((iy.size, 3), dtype=np.float32)
            nrm[:, 0] = wa * n0.x + wb * n1.x + wc * n2.x
            nrm[:, 1] = wa * n0.y + wb * n1.y + wc * n2.y
            nrm[:, 2] = wa * n0.z + wb * n1.z + wc * n2.z
            lens = np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
            nrm /= lens

            flat = ((iy + ymin) * size + (ix + xmin)).astype(np.int64)
            chunks.append((flat, pts, nrm))
    return chunks


def bake_all_materials(mesh_obj: bpy.types.Object, tex_dir: Path) -> None:
    """Unwrap per material slot and bake 1024x1024 seamless rest-space PBR textures."""
    tex_dir.mkdir(parents=True, exist_ok=True)
    forest.unwrap_per_material(mesh_obj)
    tab = forest_surface._table(SEED)

    normal_strengths = {
        "AbyssalMortar_Chitin": 2.4,
        "AbyssalMortar_Iron": 2.6,
        "AbyssalMortar_AcidGlow": 1.8,
        "AbyssalMortar_EyeGlow": 1.5,
    }
    emit_strengths = {
        "AbyssalMortar_AcidGlow": 2.8,
        "AbyssalMortar_EyeGlow": 3.4,
    }

    for slot, mat in enumerate(list(mesh_obj.data.materials)):
        mat_name = mat.name
        size = ATLAS_SIZE
        chunks = _triangle_texels_with_normals(mesh_obj, slot, size)
        if not chunks:
            raise RuntimeError(f"Material slot {mat_name} has zero covered triangles!")

        flat = np.concatenate([c[0] for c in chunks])
        pts = np.concatenate([c[1] for c in chunks])
        nrms = np.concatenate([c[2] for c in chunks])

        sampled = _sample_pbr_slot(mat_name, pts, nrms, tab)

        albedo = np.zeros((size * size, 3), dtype=np.float32)
        height = np.full(size * size, 0.5, dtype=np.float32)
        rough = np.full(size * size, 0.5, dtype=np.float32)
        covered = np.zeros(size * size, dtype=bool)

        albedo[flat] = np.clip(sampled["albedo"], 0.0, 1.0)
        height[flat] = np.clip(sampled["height"], 0.0, 1.0)
        rough[flat] = np.clip(sampled["roughness"], 0.04, 0.98)
        covered[flat] = True

        cov2d = covered.reshape(size, size)
        albedo2d = forest.dilate(albedo.reshape(size, size, 3), cov2d.copy(), 14)
        height2d = forest.dilate(height.reshape(size, size, 1), cov2d.copy(), 14)[..., 0]
        rough2d = forest.dilate(rough.reshape(size, size, 1), cov2d.copy(), 14)[..., 0]

        # Exact Normal Map Row Flip convention: height[::-1] -> OpenGL normal_map -> [::-1]
        normal2d = forest_surface.normal_map(height2d[::-1], normal_strengths[mat_name])[::-1]

        metallic2d = None
        if sampled["metallic"] is not None:
            met = np.zeros(size * size, dtype=np.float32)
            met[flat] = np.clip(sampled["metallic"], 0.0, 1.0)
            metallic2d = forest.dilate(met.reshape(size, size, 1), cov2d.copy(), 14)[..., 0]

        emit2d = None
        if sampled["emission"] is not None:
            em = np.zeros((size * size, 3), dtype=np.float32)
            em[flat] = np.clip(sampled["emission"], 0.0, 1.0)
            emit2d = forest.dilate(em.reshape(size, size, 3), cov2d.copy(), 14)

        mat.use_nodes = True
        mat.use_backface_culling = True
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        for node in list(nodes):
            if node.type != "OUTPUT_MATERIAL":
                nodes.remove(node)
        output = nodes.get("Material Output") or nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.location = (-220, 0)
        links.new(bsdf.outputs["BSDF"], output.inputs["Surface"])

        if mat_name == "AbyssalMortar_Chitin":
            bsdf.inputs["Metallic"].default_value = 0.10
            bsdf.inputs["Specular IOR Level"].default_value = 0.52
            bsdf.inputs["Coat Weight"].default_value = 0.26
            bsdf.inputs["Coat Roughness"].default_value = 0.18
        elif mat_name == "AbyssalMortar_Iron":
            bsdf.inputs["Metallic"].default_value = 0.78
            bsdf.inputs["Specular IOR Level"].default_value = 0.50
        elif mat_name == "AbyssalMortar_AcidGlow":
            bsdf.inputs["Metallic"].default_value = 0.0
            bsdf.inputs["Specular IOR Level"].default_value = 0.60
            bsdf.inputs["Coat Weight"].default_value = 0.70
            bsdf.inputs["Coat Roughness"].default_value = 0.07
        elif mat_name == "AbyssalMortar_EyeGlow":
            bsdf.inputs["Metallic"].default_value = 0.0
            bsdf.inputs["Specular IOR Level"].default_value = 0.68
            bsdf.inputs["Coat Weight"].default_value = 0.85
            bsdf.inputs["Coat Roughness"].default_value = 0.05

        t_alb = nodes.new("ShaderNodeTexImage")
        t_alb.image = forest.new_image(f"{mat_name}_albedo", size, albedo2d, False, tex_dir)
        links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

        t_nrm = nodes.new("ShaderNodeTexImage")
        t_nrm.image = forest.new_image(f"{mat_name}_normal", size, np.clip(normal2d, 0.0, 1.0), True, tex_dir)
        nrm_node = nodes.new("ShaderNodeNormalMap")
        nrm_node.inputs["Strength"].default_value = 1.0
        links.new(t_nrm.outputs["Color"], nrm_node.inputs["Color"])
        links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

        if metallic2d is not None:
            orm2d = np.stack([np.ones_like(rough2d), rough2d, metallic2d], axis=-1)
            t_orm = nodes.new("ShaderNodeTexImage")
            t_orm.image = forest.new_image(f"{mat_name}_orm", size, orm2d, True, tex_dir)
            sep = nodes.new("ShaderNodeSeparateColor")
            links.new(t_orm.outputs["Color"], sep.inputs["Color"])
            links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
            links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
        else:
            t_rgh = nodes.new("ShaderNodeTexImage")
            t_rgh.image = forest.new_image(f"{mat_name}_roughness", size, rough2d, True, tex_dir)
            links.new(t_rgh.outputs["Color"], bsdf.inputs["Roughness"])

        if emit2d is not None:
            t_em = nodes.new("ShaderNodeTexImage")
            t_em.image = forest.new_image(f"{mat_name}_emissive", size, emit2d, False, tex_dir)
            links.new(t_em.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = emit_strengths[mat_name]

        print(f"BAKE {mat_name}: {size}x{size}, covered={int(np.count_nonzero(cov2d))} px")


# ---------------------------------------------------------------------------
# Animation & Analytic 2-Bone Leg IK


def _set_world_rot(rig: bpy.types.Object, bone_name: str, world_rot: Quaternion, parent_rot: Quaternion) -> None:
    pb = rig.pose.bones[bone_name]
    local_delta = parent_rot.inverted() @ world_rot
    forest.set_world_rotation(pb, local_delta)


def _solve_clamp_leg_ik(
    rig: bpy.types.Object,
    leg: dict,
    pelvis_rot: Quaternion,
    pelvis_off: Vector,
    ankle_target: Vector,
    claw_world_rot: Quaternion,
) -> None:
    """Exact 2-link analytic IK pinning the clamp-leg from moving pelvis to ground anchor."""
    tag = leg["tag"]
    hip_rest: Vector = leg["hip"]
    knee_rest: Vector = leg["knee"]
    ankle_rest: Vector = leg["ankle"]

    pelvis_origin = JOINTS["pelvis"][0]
    hip_world = pelvis_origin + pelvis_off + pelvis_rot @ (hip_rest - pelvis_origin)

    u_rest = knee_rest - hip_rest
    v_rest = ankle_rest - knee_rest
    l1 = u_rest.length
    l2 = v_rest.length

    delta = ankle_target - hip_world
    dist = max(0.06, min(delta.length, l1 + l2 - 0.002))
    d_hat = delta.normalized()

    # Upward-outward crab knee pole
    out_xy = Vector((knee_rest.x - hip_rest.x, knee_rest.y - hip_rest.y, 0.0)).normalized()
    pole = (Z * 0.85 + out_xy * 0.52).normalized()
    pole = pole - d_hat * pole.dot(d_hat)
    if pole.length < 1e-5:
        pole = Z
    else:
        pole.normalize()

    along = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = sqrt(max(0.0, l1 * l1 - along * along))
    knee_world = hip_world + d_hat * along + pole * h

    q_up = u_rest.rotation_difference(knee_world - hip_world)
    q_lo = v_rest.rotation_difference(ankle_target - knee_world)

    _set_world_rot(rig, f"{tag}_upper", q_up, pelvis_rot)
    _set_world_rot(rig, f"{tag}_lower", q_lo, q_up)
    _set_world_rot(rig, f"{tag}_claw", claw_world_rot, q_lo)


def evaluate_pose(rig: bpy.types.Object, mesh_obj: bpy.types.Object, clip: str, t: float) -> None:
    """Evaluate exact deterministic pose at time t for clip.

    Right-hand rule around +X (right) with +Y forward, +Z up:
      +pitch tilts front (+Y) UPWARD-BACKWARD (skyward mortar heave!)
      -pitch tilts front (+Y) DOWNWARD-FORWARD (hunching / bracing / drooping!)
    """
    forest.reset_pose(rig)
    dur = CLIPS[clip]["duration"]
    phase = (t / dur) % 1.0 if CLIPS[clip]["loop"] else max(0.0, min(1.0, t / dur))
    theta = tau * phase

    pelvis_off = Vector((0.0, 0.0, 0.0))
    pelvis_pyr = [0.0, 0.0, 0.0]  # pitch (+ = up/back, - = down/fwd), yaw, roll (deg)
    spine_pyr = [0.0, 0.0, 0.0]
    turret_pyr = [0.0, 0.0, 0.0]
    head_pyr = [0.0, 0.0, 0.0]

    jaw_pitch = 0.0
    mand_l_yaw = 0.0
    mand_r_yaw = 0.0
    eye_l_pyr = [0.0, 0.0, 0.0]
    eye_r_pyr = [0.0, 0.0, 0.0]

    sac_back_scale = Vector((1.0, 1.0, 1.0))
    sac_l_scale = Vector((1.0, 1.0, 1.0))
    sac_r_scale = Vector((1.0, 1.0, 1.0))
    sac_jiggle = 0.0

    death_curl = 0.0
    death_slump = 0.0

    if clip == "idle":
        breath = sin(theta)
        breath2 = sin(2.0 * theta)
        pelvis_off = Vector((0.0, 0.0, 0.008 * breath))
        spine_pyr = [1.2 * breath, 1.8 * sin(theta + 0.4), 0.7 * sin(theta)]
        turret_pyr = [1.8 * breath, 4.5 * sin(theta + 0.3), 0.9 * sin(theta - 0.5)]
        head_pyr = [2.6 * sin(theta - 0.4), 3.0 * sin(theta + 0.6), 0.5 * breath]

        p_back = 1.0 + 0.095 * sin(theta) + 0.025 * sin(2.0 * theta - 0.4)
        p_l = 1.0 + 0.085 * sin(theta - 0.55)
        p_r = 1.0 + 0.085 * sin(theta - 0.35)
        sac_back_scale = Vector((p_back, p_back * 1.01, p_back))
        sac_l_scale = Vector((p_l, p_l, p_l))
        sac_r_scale = Vector((p_r, p_r, p_r))
        sac_jiggle = 2.5 * sin(theta - 0.3)

        scan = sin(theta)
        scan2 = sin(2.0 * theta + 0.5)
        eye_l_pyr = [4.0 * scan2, 16.0 * scan + 4.0 * sin(2.0 * theta), 2.0 * breath]
        eye_r_pyr = [-3.0 * scan2, 15.0 * scan - 4.0 * sin(2.0 * theta), -2.0 * breath]

        chitter = max(0.0, sin(2.0 * theta - 0.8)) ** 4 + 0.6 * max(0.0, sin(4.0 * theta + 0.3)) ** 4
        mand_l_yaw = 11.0 * chitter + 2.0 * breath2
        mand_r_yaw = -11.0 * chitter - 2.0 * breath2
        jaw_pitch = 3.5 + 5.0 * chitter

    elif clip == "walk":
        s1 = sin(theta)
        c1 = cos(theta)
        c2 = cos(2.0 * theta)
        pelvis_off = Vector((0.024 * s1, 0.014 * c1, -0.012 + 0.010 * c2))
        pelvis_pyr = [1.2 * c2, 3.0 * s1, 2.0 * s1]
        spine_pyr = [1.2 * c2, 4.5 * s1, -1.4 * s1]
        turret_pyr = [1.8 * c2, 9.5 * s1, -1.4 * s1]
        head_pyr = [2.2 * sin(2.0 * theta), -4.0 * s1, 1.0 * s1]

        p_s = 1.0 + 0.08 * sin(2.0 * theta)
        sac_back_scale = Vector((p_s, p_s, p_s))
        sac_l_scale = Vector((1.0 + 0.07 * s1, 1.0 + 0.07 * s1, 1.0 + 0.07 * s1))
        sac_r_scale = Vector((1.0 - 0.07 * s1, 1.0 - 0.07 * s1, 1.0 - 0.07 * s1))
        sac_jiggle = 3.0 * s1

        eye_l_pyr = [2.0 * c2, -10.0 * s1, 0.0]
        eye_r_pyr = [2.0 * c2, -10.0 * s1, 0.0]
        mand_l_yaw = 6.5 * (0.5 + 0.5 * sin(2.0 * theta))
        mand_r_yaw = -6.5 * (0.5 + 0.5 * sin(2.0 * theta))
        jaw_pitch = 4.0 + 3.0 * sin(2.0 * theta)

    elif clip == "run":
        s1 = sin(theta)
        c2 = cos(2.0 * theta)
        s2 = sin(2.0 * theta)
        pelvis_off = Vector((0.030 * s1, 0.022 * s2, -0.044 + 0.016 * c2))
        pelvis_pyr = [-2.5 + 2.0 * c2, 4.0 * s1, 2.8 * s1]
        spine_pyr = [-2.0 + 1.8 * c2, 6.0 * s1, -1.8 * s1]
        turret_pyr = [-3.0 + 2.4 * c2, 13.0 * s1, -2.2 * s1]
        head_pyr = [4.0 * s2, -6.0 * s1, 1.4 * s1]

        p_b = 1.08 + 0.10 * s2
        p_s = 1.06 + 0.09 * c2
        sac_back_scale = Vector((p_b, p_b, p_b))
        sac_l_scale = Vector((p_s, p_s, p_s))
        sac_r_scale = Vector((p_s, p_s, p_s))
        sac_jiggle = 4.5 * s2

        eye_l_pyr = [-5.0 + 3.0 * s2, -12.0 * s1, 2.0]
        eye_r_pyr = [-5.0 + 3.0 * s2, -12.0 * s1, -2.0]
        mand_l_yaw = 13.0 * (0.5 + 0.5 * s2)
        mand_r_yaw = -13.0 * (0.5 + 0.5 * s2)
        jaw_pitch = 10.0 + 6.0 * s2

    elif clip == "attack":
        # Acid Glob Mortar Lob (impact = 0.82 s / frame 49)
        # 0.00..0.72 s: Carapace braces DOWN & coils inward, acid sacs SWELL HUGE (1.38x) under pressure!
        # 0.72..0.82 s: VIOLENT UPWARD-FORWARD mortar heave (+pitch skyward!) & violent sac contraction (0.72x)!
        # 0.82..1.50 s: Heavy Newton recoil slam downward-back + damped shudder settling to rest!
        brace = keyed(t, [(0.0, 0.0), (0.26, 0.68), (0.68, 1.0), (0.75, 0.45), (0.82, 0.0), (1.50, 0.0)])
        heave = keyed(t, [(0.0, 0.0), (0.69, 0.0), (0.77, 0.66), (0.82, 1.0), (0.88, 0.32), (1.02, 0.0), (1.50, 0.0)])
        recoil = keyed(t, [(0.0, 0.0), (0.81, 0.0), (0.90, 1.0), (1.06, 0.62), (1.30, 0.14), (1.50, 0.0)])

        charge_quiver = sin(44.0 * t) * smoothstep(0.32, 0.68, t) * (1.0 - smoothstep(0.70, 0.78, t))
        after_shudder = (
            sin(34.0 * (t - 0.82)) * math.exp(-5.5 * max(0.0, t - 0.82)) * smoothstep(0.82, 0.85, t)
            if t > 0.82
            else 0.0
        )

        # Brace down firmly onto bolted legs (-0.095 m), heave SKYWARD (+0.072 m) at impact, then recoil down!
        pelvis_off = Vector(
            (
                0.008 * charge_quiver + 0.012 * after_shudder,
                -0.055 * brace + 0.080 * heave - 0.070 * recoil,
                -0.095 * brace + 0.072 * heave - 0.082 * recoil + 0.012 * after_shudder,
            )
        )
        # Note sign: -pitch crouches/hugs down during charge; +pitch heaves SKYWARD along mortar arc at 0.82 s!
        pelvis_pyr = [-3.5 * brace + 4.5 * heave - 4.5 * recoil, 2.0 * charge_quiver, 2.5 * after_shudder]
        spine_pyr = [-4.0 * brace + 5.5 * heave - 4.0 * recoil, 1.5 * after_shudder, 1.8 * charge_quiver]
        turret_pyr = [-5.5 * brace + 8.5 * heave - 6.0 * recoil, 2.0 * charge_quiver, 2.2 * after_shudder]
        head_pyr = [-7.0 * brace + 11.5 * heave - 5.5 * recoil + 3.5 * after_shudder, 0.0, 2.0 * after_shudder]

        # MASSIVE acid sac swell during pressure buildup -> violent expulsion squeeze at 0.82 s!
        swell = keyed(
            t,
            [
                (0.0, 1.00),
                (0.24, 1.14),
                (0.55, 1.24),
                (0.70, 1.28),
                (0.77, 1.04),
                (0.82, 0.70),  # violent expulsion contraction right at impact!
                (0.92, 0.76),
                (1.12, 0.93),
                (1.34, 1.02),
                (1.50, 1.00),
            ],
        )
        swell_side = keyed(
            t,
            [
                (0.0, 1.00),
                (0.28, 1.12),
                (0.68, 1.25),
                (0.77, 1.04),
                (0.82, 0.72),
                (0.95, 0.80),
                (1.22, 0.97),
                (1.50, 1.00),
            ],
        )
        q_s = 0.030 * charge_quiver + 0.025 * after_shudder
        sac_back_scale = Vector((swell + q_s, swell * 1.03 - q_s, swell * 0.96 + q_s))
        sac_l_scale = Vector((swell_side + q_s, swell_side, swell_side * 0.96 - q_s))
        sac_r_scale = Vector((swell_side - q_s, swell_side, swell_side * 0.96 + q_s))
        sac_jiggle = 10.0 * brace - 11.0 * heave + 7.0 * recoil + 3.5 * charge_quiver

        # Mandibles spread wide during charge, snap tightly at launch!
        mand_open = 24.0 * brace - 10.0 * heave + 10.0 * recoil
        mand_l_yaw = mand_open + 3.0 * charge_quiver
        mand_r_yaw = -mand_open - 3.0 * charge_quiver
        jaw_pitch = 26.0 * brace + 22.0 * heave + 10.0 * recoil

        eye_l_pyr = [-12.0 * brace + 14.0 * heave - 14.0 * recoil, -16.0 * brace - 8.0 * heave, -6.0 * brace]
        eye_r_pyr = [-12.0 * brace + 14.0 * heave - 14.0 * recoil, 16.0 * brace + 8.0 * heave, 6.0 * brace]

    elif clip == "hit":
        # Shell recoils tightly inward/back, eyestalks flinch sharply
        k = keyed(t, [(0.0, 0.0), (0.09, 1.0), (0.20, 0.60), (0.32, 0.15), (0.42, 0.0)])
        pelvis_off = Vector((0.026 * k, -0.082 * k, -0.068 * k))
        pelvis_pyr = [6.0 * k, -8.5 * k, 6.0 * k]
        spine_pyr = [5.0 * k, -5.5 * k, 4.0 * k]
        turret_pyr = [7.5 * k, -9.0 * k, 5.5 * k]
        head_pyr = [9.5 * k, -7.5 * k, 4.5 * k]

        c_s = 1.0 - 0.14 * k
        sac_back_scale = Vector((c_s, c_s, c_s))
        sac_l_scale = Vector((c_s, c_s, c_s))
        sac_r_scale = Vector((c_s, c_s, c_s))
        sac_jiggle = 8.0 * k

        eye_l_pyr = [-34.0 * k, 22.0 * k, -10.0 * k]
        eye_r_pyr = [-34.0 * k, -22.0 * k, 10.0 * k]
        mand_l_yaw = -12.0 * k
        mand_r_yaw = 12.0 * k
        jaw_pitch = 16.0 * k

    elif clip == "death":
        # Carapace spasms up then cracks/slumps heavily downward onto the perch,
        # sacs deflate completely flat, legs buckle and curl cleanly inward on stone (min_z >= 0.006 m)!
        spasm = keyed(t, [(0.0, 0.0), (0.15, 1.0), (0.34, 0.0), (1.20, 0.0)])
        death_slump = smoothstep(0.16, 0.94, t)
        death_curl = smoothstep(0.20, 1.06, t)
        deflate = smoothstep(0.22, 0.98, t)

        pelvis_off = Vector(
            (
                0.032 * death_slump,
                -0.040 * spasm + 0.030 * death_slump,
                0.045 * spasm - 0.175 * death_slump,
            )
        )
        # Keep slump upright-tilted & shattered (~-22 deg total pitch, ~+16 deg total roll) — NEVER flipped upside-down!
        pelvis_pyr = [8.0 * spasm - 6.0 * death_slump, -6.0 * spasm + 7.0 * death_slump, 7.0 * death_slump]
        spine_pyr = [6.0 * spasm - 4.0 * death_slump, 3.0 * death_slump, 3.0 * death_slump]
        turret_pyr = [7.0 * spasm - 6.0 * death_slump, 4.0 * death_slump, 4.0 * death_slump]
        head_pyr = [9.0 * spasm - 9.0 * death_slump, -5.0 * death_slump, 3.0 * death_slump]

        # Acid sacs rupture and deflate completely flat!
        s_flat = 1.0 - 0.72 * deflate
        s_wide = 1.0 + 0.12 * spasm - 0.15 * deflate
        sac_back_scale = Vector((s_wide, s_flat, s_flat))
        sac_l_scale = Vector((s_flat, s_wide, s_flat))
        sac_r_scale = Vector((s_flat, s_wide, s_flat))
        sac_jiggle = -12.0 * death_slump

        # Stalked eyes twitch then droop limp downward
        eye_l_pyr = [16.0 * spasm - 48.0 * death_slump, -14.0 * spasm + 22.0 * death_slump, -14.0 * death_slump]
        eye_r_pyr = [12.0 * spasm - 44.0 * death_slump, 16.0 * spasm - 18.0 * death_slump, 16.0 * death_slump]
        mand_l_yaw = 20.0 * spasm + 16.0 * death_slump
        mand_r_yaw = -20.0 * spasm - 16.0 * death_slump
        jaw_pitch = 20.0 * spasm + 32.0 * death_slump

    # Apply core axial hierarchy
    forest.set_pelvis_offset(rig, pelvis_off)

    q_pelvis = forest.world_quaternion(radians(pelvis_pyr[0]), radians(pelvis_pyr[1]), radians(pelvis_pyr[2]))
    q_spine = q_pelvis @ forest.world_quaternion(radians(spine_pyr[0]), radians(spine_pyr[1]), radians(spine_pyr[2]))
    q_turret = q_spine @ forest.world_quaternion(radians(turret_pyr[0]), radians(turret_pyr[1]), radians(turret_pyr[2]))
    q_head = q_turret @ forest.world_quaternion(radians(head_pyr[0]), radians(head_pyr[1]), radians(head_pyr[2]))

    _set_world_rot(rig, "pelvis", q_pelvis, Quaternion())
    _set_world_rot(rig, "spine_01", q_spine, q_pelvis)
    _set_world_rot(rig, "turret_base", q_turret, q_spine)
    _set_world_rot(rig, "head", q_head, q_turret)

    # Mouthparts & Eyestalks
    q_jaw = q_head @ Quaternion(X, radians(-jaw_pitch))
    q_ml = q_head @ Quaternion(Z, radians(mand_l_yaw))
    q_mr = q_head @ Quaternion(Z, radians(mand_r_yaw))
    q_el = q_head @ forest.world_quaternion(radians(eye_l_pyr[0]), radians(eye_l_pyr[1]), radians(eye_l_pyr[2]))
    q_er = q_head @ forest.world_quaternion(radians(eye_r_pyr[0]), radians(eye_r_pyr[1]), radians(eye_r_pyr[2]))

    _set_world_rot(rig, "jaw", q_jaw, q_head)
    _set_world_rot(rig, "mandible_l", q_ml, q_head)
    _set_world_rot(rig, "mandible_r", q_mr, q_head)
    _set_world_rot(rig, "eyestalk_l", q_el, q_head)
    _set_world_rot(rig, "eyestalk_r", q_er, q_head)

    # Acid sacs (leaf bones: organic jiggle + smooth scale pulse/swell/deflate!)
    q_sb = q_turret @ Quaternion(X, radians(sac_jiggle))
    q_sl = q_turret @ Quaternion(Y, radians(-sac_jiggle * 0.7))
    q_sr = q_turret @ Quaternion(Y, radians(sac_jiggle * 0.7))
    _set_world_rot(rig, "sac_back", q_sb, q_turret)
    _set_world_rot(rig, "sac_l", q_sl, q_turret)
    _set_world_rot(rig, "sac_r", q_sr, q_turret)
    rig.pose.bones["sac_back"].scale = sac_back_scale
    rig.pose.bones["sac_l"].scale = sac_l_scale
    rig.pose.bones["sac_r"].scale = sac_r_scale

    # 6 Bolted Clamp-Legs
    for leg in LEGS_DATA:
        ankle_target = leg["ankle"].copy()
        claw_rot = Quaternion()
        if clip == "death":
            # Dead crustacean posture: legs curl inward across the stone while staying visibly splayed around the slumped hull!
            sx = leg["sx"]
            in_dir = Vector((-leg["ankle"].x, -leg["ankle"].y, 0.0)).normalized()
            curl_amt = death_curl * (0.20 if leg["idx"] == 2 else 0.17)
            ankle_target += in_dir * curl_amt
            ankle_target.z += 0.035 * death_curl
            claw_rot = forest.world_quaternion(
                radians(-8.0 * death_curl),
                radians(sx * 14.0 * death_curl),
                radians(sx * -16.0 * death_curl),
            )
        _solve_clamp_leg_ik(rig, leg, q_pelvis, pelvis_off, ankle_target, claw_rot)

    bpy.context.view_layer.update()

    # Exact deformed ground clearance guard on Death (strictly >= 0.006 m!)
    if clip == "death":
        min_z = _evaluated_min_z(mesh_obj)
        if min_z < 0.006:
            lift = 0.006 - min_z
            forest.set_pelvis_offset(rig, pelvis_off + Vector((0.0, 0.0, lift)))
            bpy.context.view_layer.update()


def _evaluated_min_z(mesh_obj: bpy.types.Object) -> float:
    graph = bpy.context.evaluated_depsgraph_get()
    ev = mesh_obj.evaluated_get(graph)
    coords = np.empty(len(ev.data.vertices) * 3, dtype=np.float32)
    ev.data.vertices.foreach_get("co", coords)
    return float(coords[2::3].min())


def bake_all_actions(rig: bpy.types.Object, mesh_obj: bpy.types.Object) -> list[bpy.types.Action]:
    """Bake all 6 clips at 60 Hz using Blender 5.1 slotted actions & LINEAR interpolation."""
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions: list[bpy.types.Action] = []

    scale_bones = {"sac_l", "sac_r", "sac_back"}

    for key, spec in CLIPS.items():
        name = f"{PREFIX}_{key.capitalize()}"
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data.action = action
        frames = round(spec["duration"] * FPS)

        for frame in range(frames + 1):
            t = frame / FPS
            if spec["loop"] and frame == frames:
                t = 0.0
            evaluate_pose(rig, mesh_obj, key, t)
            for pb in rig.pose.bones:
                if pb.name == "root":
                    continue
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)
                if pb.name in scale_bones:
                    pb.keyframe_insert("scale", frame=frame)

        # Blender 5.1 Slotted Actions: iterate layers -> strips -> channelbags -> fcurves
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for kp in curve.keyframe_points:
                            kp.interpolation = "LINEAR"

        action.use_frame_range = True
        action.frame_start = 0
        action.frame_end = frames
        actions.append(action)
        print(f"BAKED {name}: {frames} frames ({frames / FPS:.4f}s)")

    rig.animation_data.action = None
    forest.reset_pose(rig)
    return actions


# ---------------------------------------------------------------------------
# Verification & JSON Manifest


def verify_and_write_manifest(rig: bpy.types.Object, mesh_obj: bpy.types.Object, output: Path) -> dict:
    doc, raw = forest.glb_document(output)
    accessors = doc["accessors"]
    nodes = doc["nodes"]
    skin = doc["skins"][0]
    joints = skin["joints"]
    bone_names = [nodes[i]["name"] for i in joints]

    assert len(doc["meshes"]) == 1, f"Expected 1 mesh, got {len(doc['meshes'])}"
    assert len(doc["skins"]) == 1, f"Expected 1 skin, got {len(doc['skins'])}"
    assert "root" in bone_names, "Missing root bone in GLB"
    root_node = joints[bone_names.index("root")]

    prims = doc["meshes"][0]["primitives"]
    triangles = sum(accessors[p["indices"]]["count"] // 3 for p in prims)
    vertices = sum(accessors[p["attributes"]["POSITION"]]["count"] for p in prims)
    pos_acc = [accessors[p["attributes"]["POSITION"]] for p in prims]
    rest_min = [min(a["min"][k] for a in pos_acc) for k in range(3)]
    rest_max = [max(a["max"][k] for a in pos_acc) for k in range(3)]

    width_x = rest_max[0] - rest_min[0]
    height_y = rest_max[1] - rest_min[1]
    depth_z = rest_max[2] - rest_min[2]
    print(f"REST BOUNDS (Godot m): min={rest_min}, max={rest_max}")
    print(f"DIMENSIONS: W={width_x:.3f}m H={height_y:.3f}m D={depth_z:.3f}m | tris={triangles} verts={vertices}")

    assert 6000 <= triangles <= 10000, f"Triangle count {triangles} outside 6,000-10,000 target!"
    assert 1.85 <= width_x <= 2.30, f"Stance width {width_x:.3f}m unexpected!"
    assert 1.95 <= height_y <= 2.35, f"Height {height_y:.3f}m unexpected!"
    assert rest_min[1] >= 0.002, f"Rest mesh clips ground: min_y={rest_min[1]}"

    mat_names = [m["name"] for m in doc["materials"]]
    for req_mat in MATERIAL_SLOTS:
        assert req_mat in mat_names, f"Missing material {req_mat} in {mat_names}"

    images = doc.get("images", [])
    assert len(images) >= 12, f"Expected >= 12 embedded images, got {len(images)}"
    assert all("bufferView" in im for im in images), "All images must be embedded in GLB"
    for m in doc["materials"]:
        assert "normalTexture" in m, f"Material {m['name']} missing normalTexture"
        if m["name"] in ("AbyssalMortar_AcidGlow", "AbyssalMortar_EyeGlow"):
            assert "emissiveTexture" in m, f"Emissive material {m['name']} missing emissiveTexture"
        else:
            assert "emissiveTexture" not in m, f"Blood-tintable material {m['name']} must not have emissiveTexture"

    binary_start = 28 + struct.unpack_from("<I", raw, 12)[0]

    def read_accessor(idx: int) -> np.ndarray:
        acc = accessors[idx]
        view = doc["bufferViews"][acc["bufferView"]]
        offset = binary_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        return np.frombuffer(raw, dtype="<f4", count=acc["count"] * cols, offset=offset).reshape(-1, cols)

    root_drift = 0.0
    root_trans_channels = 0
    durations = {}

    for anim in doc["animations"]:
        aname = anim["name"]
        dur = max(accessors[s["input"]]["max"][0] for s in anim["samplers"])
        durations[aname] = round(float(dur), 6)
        is_loop = aname.endswith(("_Idle", "_Walk", "_Run"))
        for ch in anim["channels"]:
            target = ch["target"]
            vals = read_accessor(anim["samplers"][ch["sampler"]]["output"])
            if target["node"] == root_node and target["path"] == "translation":
                root_trans_channels += 1
                root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
            if is_loop:
                if target["path"] == "rotation":
                    diff = min(
                        float(np.max(np.abs(vals[0] - vals[-1]))),
                        float(np.max(np.abs(vals[0] + vals[-1]))),
                    )
                else:
                    diff = float(np.max(np.abs(vals[0] - vals[-1])))
                assert diff < 1e-4, f"Loop closure failed on {aname} node {target['node']} {target['path']}: {diff}"

    assert root_drift < 1e-5, f"root_translation_drift {root_drift} >= 1e-5!"
    assert len(durations) == 6, f"Expected 6 clips, got {len(durations)}"

    # Measure full animated deformed envelope across ALL 60 Hz frames of all 6 clips
    anim_min = np.full(3, np.inf, dtype=np.float64)
    anim_max = np.full(3, -np.inf, dtype=np.float64)
    clip_bounds: dict[str, dict] = {}
    scratch = np.empty(len(mesh_obj.data.vertices) * 3, dtype=np.float32)
    death_min_z = np.inf

    for key, spec in CLIPS.items():
        aname = f"{PREFIX}_{key.capitalize()}"
        expected_dur = round(spec["duration"] * FPS) / FPS
        assert abs(durations[aname] - expected_dur) < 1e-3, (
            f"{aname} duration mismatch: {durations[aname]} vs {expected_dur}"
        )
        action = bpy.data.actions[aname]
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        cmin = np.full(3, np.inf, dtype=np.float64)
        cmax = np.full(3, -np.inf, dtype=np.float64)
        frames = round(spec["duration"] * FPS)
        for frame in range(frames + 1):
            bpy.context.scene.frame_set(frame)
            graph = bpy.context.evaluated_depsgraph_get()
            ev = mesh_obj.evaluated_get(graph)
            ev.data.vertices.foreach_get("co", scratch)
            pts = scratch.reshape(-1, 3)
            cmin = np.minimum(cmin, pts.min(axis=0))
            cmax = np.maximum(cmax, pts.max(axis=0))
            if key == "death":
                death_min_z = min(death_min_z, float(pts[:, 2].min()))
        anim_min = np.minimum(anim_min, cmin)
        anim_max = np.maximum(anim_max, cmax)
        clip_bounds[key] = {
            "min": [round(float(cmin[0]), 5), round(float(cmin[2]), 5), round(float(-cmax[1]), 5)],
            "max": [round(float(cmax[0]), 5), round(float(cmax[2]), 5), round(float(-cmin[1]), 5)],
        }
        # Guarantee zero subterranean clipping on EVERY clip!
        min_allowed = 0.004 if key == "death" else 0.002
        assert float(cmin[2]) >= min_allowed, (
            f"Clip {aname} dips below stone perch! min_z={float(cmin[2]):.5f}m < {min_allowed}m"
        )

    # Measure exact attack release muzzle position at impact frame (t = 0.82 s)
    rig.animation_data.action = None
    evaluate_pose(rig, mesh_obj, "attack", CLIPS["attack"]["impact"])
    pb_head = rig.pose.bones["head"]
    muzzle_local_to_head = pb_head.bone.matrix_local.inverted() @ MUZZLE_REST_BLENDER
    muzzle_release_blender = pb_head.matrix @ muzzle_local_to_head
    # Verify mortar actually heaves UPWARD at impact!
    assert muzzle_release_blender.z > MUZZLE_REST_BLENDER.z, (
        f"Attack impact muzzle should heave UPWARD: {muzzle_release_blender.z:.3f} vs rest {MUZZLE_REST_BLENDER.z:.3f}"
    )
    forest.reset_pose(rig)

    clips_meta = {}
    for key, spec in CLIPS.items():
        aname = f"{PREFIX}_{key.capitalize()}"
        entry = {"name": aname, "duration": durations[aname], "loop": bool(spec["loop"])}
        if "stride" in spec:
            entry["stride"] = spec["stride"]
            entry["duty"] = spec["duty"]
            entry["speed"] = round(spec["stride"] / spec["duration"], 3)
        if "impact" in spec:
            entry["impact"] = spec["impact"]
            entry["impact_frame"] = spec["impact_frame"]
        clips_meta[key] = entry

    head_bone_mid = JOINTS["head"][0].lerp(JOINTS["head"][1], 0.15)
    meta = {
        "asset": output.name,
        "mob": MOB,
        "display": "Abyssal Mortar",
        "skeleton": f"{PREFIX}Armature/Skeleton3D",
        "bone_count": len(bone_names),
        "bone_names": bone_names,
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "unit": "metres",
        "rest_bounds_min": [round(float(v), 5) for v in rest_min],
        "rest_bounds_max": [round(float(v), 5) for v in rest_max],
        "animated_bounds_m": {
            "min": [round(float(anim_min[0]), 5), round(float(anim_min[2]), 5), round(float(-anim_max[1]), 5)],
            "max": [round(float(anim_max[0]), 5), round(float(anim_max[2]), 5), round(float(-anim_min[1]), 5)],
        },
        "clip_bounds_m": clip_bounds,
        "head_rest": to_godot(head_bone_mid),
        "head_radius": 0.42,
        "head_half": 0.24,
        "aim_height": 1.35,
        "aim": 1.35,
        "muzzle_rest": to_godot(MUZZLE_REST_BLENDER),
        "muzzle_direction_rest": to_godot(MORTAR_DIR),
        "muzzle_attack_release": to_godot(muzzle_release_blender),
        "mesh_triangles": int(triangles),
        "mesh_vertices": int(vertices),
        "materials": mat_names,
        "embedded_images": len(images),
        "atlas_size": ATLAS_SIZE,
        "clips": clips_meta,
        "animations": durations,
        "authoring_fps": FPS,
        "root_translation_channels": root_trans_channels,
        "root_translation_drift": round(float(root_drift), 6),
        "death_min_y_m": round(float(death_min_z), 5),
        "seed": SEED,
        "blender": bpy.app.version_string,
        "source": "Original Ironwood procedural crustacean-turret mesh, 1024x1024 PBR fields, 31-bone IK rig and 60 Hz clips; no external inputs.",
        "license": "CC BY-NC-SA 4.0",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender --background --python-exit-code 1 --python tools/prepare_abyssal_mortar.py",
    }

    manifest_path = output.with_suffix(".json")
    manifest_path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(f"MANIFEST WRITTEN: {manifest_path}")
    print(
        f"ALL ASSERTIONS PASSED: drift={root_drift:.2e}, death_min_y={death_min_z:.4f}m, "
        f"muzzle_rest_y={MUZZLE_REST_BLENDER.z:.3f}m -> release_y={muzzle_release_blender.z:.3f}m, "
        f"sha256={meta['sha256'][:12]}..."
    )
    return meta


# ---------------------------------------------------------------------------
# Blender Cycles Studio Preview Captures


def render_preview_captures(rig: bpy.types.Object, mesh_obj: bpy.types.Object, work: Path) -> None:
    """Render Cycles PBR studio captures (front, three-quarter, side, back, closeup, attack, death)."""
    cap_dir = work / "captures"
    cap_dir.mkdir(parents=True, exist_ok=True)

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 960
    scene.render.resolution_y = 840
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("MortarReviewWorld")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.045, 0.062, 0.088, 1.0)
    bg.inputs["Strength"].default_value = 0.72
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=18.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    floor.name = "FortressStoneFloor"
    fmat = bpy.data.materials.new("FortressStone")
    fmat.use_nodes = True
    fbsdf = fmat.node_tree.nodes["Principled BSDF"]
    fbsdf.inputs["Base Color"].default_value = (0.10, 0.115, 0.130, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.68
    floor.data.materials.append(fmat)

    lights = [
        ("Key", Vector((3.2, 4.4, 4.6)), (1.0, 0.94, 0.86), 920.0, 2.8),
        ("Fill", Vector((-4.0, 2.4, 2.6)), (0.52, 0.72, 1.0), 460.0, 3.2),
        ("Rim", Vector((-1.6, -4.4, 3.6)), (0.65, 0.88, 1.0), 820.0, 2.2),
        ("Top", Vector((0.0, 1.2, 5.2)), (0.85, 0.95, 1.0), 280.0, 2.6),
    ]
    for name, loc, col, energy, sz in lights:
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy = energy
        ld.size = sz
        ld.color = col
        ld.shape = "DISK"
        lo = bpy.data.objects.new(name, ld)
        bpy.context.collection.objects.link(lo)
        lo.location = loc
        lo.rotation_euler = (Vector((0.0, 0.0, 1.05)) - loc).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("ReviewCam")
    cam_data.lens = 50.0
    cam = bpy.data.objects.new("ReviewCam", cam_data)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam

    shots = [
        ("01_front_idle.png", "idle", 0.0, Vector((0.0, 4.7, 1.55)), Vector((0.0, 0.0, 1.05)), 48.0),
        ("02_threeq_idle.png", "idle", 0.0, Vector((3.3, 3.8, 2.15)), Vector((0.0, 0.0, 1.02)), 48.0),
        ("03_side_idle.png", "idle", 0.0, Vector((4.8, 0.1, 1.45)), Vector((0.0, 0.0, 1.05)), 48.0),
        ("04_back_threeq_idle.png", "idle", 0.0, Vector((-3.2, -3.6, 2.15)), Vector((0.0, -0.05, 1.05)), 48.0),
        ("05_closeup_crown.png", "idle", 0.0, Vector((1.25, 2.45, 2.05)), Vector((0.0, 0.35, 1.45)), 56.0),
        ("06_attack_charge.png", "attack", 0.68, Vector((3.5, 3.7, 2.10)), Vector((0.0, 0.0, 1.04)), 46.0),
        ("07_attack_lob_impact.png", "attack", 0.82, Vector((3.5, 3.7, 2.15)), Vector((0.0, 0.0, 1.15)), 46.0),
        ("08_death_collapsed.png", "death", 1.20, Vector((3.4, 3.8, 2.05)), Vector((0.0, 0.0, 0.80)), 48.0),
    ]

    rig.animation_data.action = None
    for fname, clip, t_s, loc, tgt, lens in shots:
        evaluate_pose(rig, mesh_obj, clip, t_s)
        cam_data.lens = lens
        cam.location = loc
        cam.rotation_euler = (tgt - loc).to_track_quat("-Z", "Y").to_euler()
        out_png = cap_dir / fname
        scene.render.filepath = str(out_png)
        bpy.ops.render.render(write_still=True)
        print(f"CAPTURED {out_png}")

    forest.reset_pose(rig)


# ---------------------------------------------------------------------------
# Entrypoint


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT.parent.mkdir(parents=True, exist_ok=True)

    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    no_captures = "--no-captures" in argv

    forest.reset_scene()
    forest.FPS = bpy.context.scene.render.fps = FPS

    rig = build_skeleton()
    forest.RIG = rig

    BARNACLE_CENTERS.clear()
    PLATE_RIM_POINTS.clear()
    mb = MeshBuilder()
    build_base_carapace(mb)
    build_clamp_legs(mb)
    build_spine_and_turret_dome(mb)
    build_acid_sacs(mb)
    build_mortar_head_and_siphon(mb)
    build_mouthparts_and_eyestalks(mb)

    mesh_obj = mb.finish(rig)
    forest.MESH = mesh_obj

    for v in mesh_obj.data.vertices:
        assert 1 <= len(v.groups) <= 4, f"Vertex {v.index} has {len(v.groups)} groups"
        wsum = sum(g.weight for g in v.groups)
        assert abs(wsum - 1.0) < 1e-3, f"Vertex {v.index} unnormalized weight sum {wsum}"

    tris = sum(len(p.vertices) - 2 for p in mesh_obj.data.polygons)
    print(f"BUILT {PREFIX}Mesh: {tris} triangles, {len(mesh_obj.data.vertices)} verts, {len(forest.DEFORM) + 1} bones")

    bake_all_materials(mesh_obj, WORK / "textures")
    forest.skin_to_rig(mesh_obj, rig)
    actions = bake_all_actions(rig, mesh_obj)

    forest.setup_nla_and_export(actions, OUT)
    verify_and_write_manifest(rig, mesh_obj, OUT)

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / f"ironwood_{MOB}_source.blend"))
    if not no_captures:
        render_preview_captures(rig, mesh_obj, WORK)


if __name__ == "__main__":
    main()
