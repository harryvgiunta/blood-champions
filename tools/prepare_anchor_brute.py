"""Author the Anchor-Brute (The Drowned Causeway heavy giant) for Blood Champions.

Blender 5.1+:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_anchor_brute.py

Authoring space: metres, +X left, -X right, +Y forward, +Z up.
glTF export (export_yup=True) converts to Godot: +X, +Y up, -Z forward.
Outputs:
    assets/characters/tideborn/ironwood_anchor_brute.glb
    assets/characters/tideborn/ironwood_anchor_brute.json
    .runtime/anchor_brute/captures/*.png
"""
from __future__ import annotations

import hashlib
import json
import math
import random
import struct
import sys
from math import atan2, cos, pi, sin, sqrt, tau
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface as field  # noqa: E402

ROOT = TOOLS.parent
OUT_GLB = ROOT / "assets/characters/tideborn/ironwood_anchor_brute.glb"
OUT_JSON = OUT_GLB.with_suffix(".json")
WORK = ROOT / ".runtime/anchor_brute"
TEX_DIR = WORK / "textures"
CAPTURE_DIR = WORK / "captures"

MOB = "anchor_brute"
NAME = "AnchorBrute"
DISPLAY = "Anchor-Brute"
SEED = 94827
FPS = 60
ATLAS_SIZE = 1024

DURATIONS = {
    "idle": 2.60,
    "walk": 1.20,
    "run": 0.85,
    "attack": 1.60,
    "hit": 0.45,
    "death": 1.35,
}

GAITS = {
    "walk": {"stride": 1.90, "duty": 0.56, "clearance": 0.16},
    "run": {"stride": 3.00, "duty": 0.42, "clearance": 0.24},
}

ATTACK_IMPACT = 0.85
ATTACK_IMPACT_FRAME = 51

# Material names: 4 blood-tintable + 1 non-blood-tintable emissive focal glow.
MAT_HIDE = "AnchorBrute_Hide"
MAT_BARNACLE = "AnchorBrute_Barnacle"
MAT_IRON = "AnchorBrute_Iron"
MAT_CLOTH = "AnchorBrute_Cloth"
MAT_EYE = "AnchorBrute_EyeGlow"
MAT_ORDER = (MAT_HIDE, MAT_BARNACLE, MAT_IRON, MAT_CLOTH, MAT_EYE)

# ---------------------------------------------------------------------------
# Skeleton definition (exact Blood Champions bone names)
#
# ~2.55 m tall, ~1.75 m shoulder span, heavy crooked knees, forward-hunched
# barrel torso, colossal 2.45 m weathered ship's anchor held by anchor_bone.

ANCHOR_GRIP = Vector((-0.63, 0.30, 0.92))
# Rest shank angles gently forward and slightly upward (+0.07) so the 0.52 m
# sweeping twin crescent arms & flukes clear the floor cleanly at rest (~0.38 m)
# and skim dramatically right above the stones (~0.06..0.14 m) during Idle & Walk!
ANCHOR_AXIS = Vector((0.03, 0.996, 0.08)).normalized()
ANCHOR_SIDE = Vector((-0.90, 0.06, -0.43)).normalized()
ANCHOR_UP = ANCHOR_SIDE.cross(ANCHOR_AXIS).normalized()
ANCHOR_SIDE = ANCHOR_AXIS.cross(ANCHOR_UP).normalized()

JOINTS: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {
    "pelvis": ((0.0, -0.06, 1.16), (0.0, -0.04, 1.34)),
    "spine_01": ((0.0, -0.04, 1.34), (0.0, 0.01, 1.58)),
    "spine_02": ((0.0, 0.01, 1.58), (0.0, 0.09, 1.86)),
    "chest": ((0.0, 0.09, 1.86), (0.0, 0.18, 2.14)),
    "neck_01": ((0.0, 0.21, 2.04), (0.0, 0.35, 2.12)),
    "head": ((0.0, 0.35, 2.12), (0.0, 0.45, 2.39)),
    "jaw": ((0.0, 0.40, 2.09), (0.0, 0.57, 2.01)),
    # Left arm (+X) — salvaged ship-hull rib pauldron & barnacle forearm
    "clavicle_l": ((0.10, 0.13, 2.09), (0.47, 0.11, 2.05)),
    "upper_arm_l": ((0.47, 0.11, 2.05), (0.64, 0.04, 1.49)),
    "lower_arm_l": ((0.64, 0.04, 1.49), (0.63, 0.24, 0.96)),
    "hand_l": ((0.63, 0.24, 0.96), (0.60, 0.35, 0.77)),
    # Right arm (-X) — chain-wrapped anchor-hauling arm
    "clavicle_r": ((-0.10, 0.13, 2.09), (-0.47, 0.11, 2.05)),
    "upper_arm_r": ((-0.47, 0.11, 2.05), (-0.64, 0.04, 1.49)),
    "lower_arm_r": ((-0.64, 0.04, 1.49), (-0.63, 0.24, 0.96)),
    "hand_r": ((-0.63, 0.24, 0.96), (-0.61, 0.34, 0.80)),
    "anchor_bone": (tuple(ANCHOR_GRIP), tuple(ANCHOR_GRIP + ANCHOR_AXIS * 1.45)),
    # Heavy crooked giant legs (L1=0.58 m, L2=0.58 m -> 1.16 m reach for zero-skate walk/run)
    "thigh_l": ((0.27, -0.06, 1.18), (0.31, 0.19, 0.66)),
    "shin_l": ((0.31, 0.19, 0.66), (0.30, -0.06, 0.14)),
    "foot_l": ((0.30, -0.06, 0.14), (0.31, 0.25, 0.045)),
    "thigh_r": ((-0.27, -0.06, 1.18), (-0.31, 0.19, 0.66)),
    "shin_r": ((-0.31, 0.19, 0.66), (-0.30, -0.06, 0.14)),
    "foot_r": ((-0.30, -0.06, 0.14), (-0.31, 0.25, 0.045)),
}

PARENTS: dict[str, tuple[str | None, bool]] = {
    "pelvis": ("root", False),
    "spine_01": ("pelvis", True),
    "spine_02": ("spine_01", True),
    "chest": ("spine_02", True),
    "neck_01": ("chest", False),
    "head": ("neck_01", True),
    "jaw": ("head", False),
    "clavicle_l": ("chest", False),
    "upper_arm_l": ("clavicle_l", True),
    "lower_arm_l": ("upper_arm_l", True),
    "hand_l": ("lower_arm_l", True),
    "clavicle_r": ("chest", False),
    "upper_arm_r": ("clavicle_r", True),
    "lower_arm_r": ("upper_arm_r", True),
    "hand_r": ("lower_arm_r", True),
    "anchor_bone": ("hand_r", False),
    "thigh_l": ("pelvis", False),
    "shin_l": ("thigh_l", True),
    "foot_l": ("shin_l", True),
    "thigh_r": ("pelvis", False),
    "shin_r": ("thigh_r", True),
    "foot_r": ("shin_r", True),
}

DEFORM_BONES = list(JOINTS.keys())


# ---------------------------------------------------------------------------
# Deterministic math helpers


def smoothstep(e0: float, e1: float, x: float) -> float:
    if e0 == e1:
        return 0.0 if x < e0 else 1.0
    t = max(0.0, min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)


def keyed(t: float, keys: list[tuple[float, float]]) -> float:
    if t <= keys[0][0]:
        return keys[0][1]
    for i in range(1, len(keys)):
        t0, v0 = keys[i - 1]
        t1, v1 = keys[i]
        if t <= t1:
            return v0 + (v1 - v0) * smoothstep(t0, t1, t)
    return keys[-1][1]


def hash01(v: float, salt: float = 0.0) -> float:
    x = sin(v * 127.1 + salt * 311.7) * 43758.5453
    return x - math.floor(x)


def blend_w(a: str, b: str, t: float) -> dict[str, float]:
    t = max(0.0, min(1.0, t))
    if t <= 1e-4:
        return {a: 1.0}
    if t >= 1.0 - 1e-4:
        return {b: 1.0}
    return {a: 1.0 - t, b: t}


def normalize_weights(w: dict[str, float]) -> dict[str, float]:
    items = sorted(((k, float(v)) for k, v in w.items() if v > 1e-5), key=lambda kv: kv[1], reverse=True)[:4]
    total = sum(v for _, v in items)
    if total <= 1e-9:
        return {"pelvis": 1.0}
    return {k: v / total for k, v in items}


def frame_basis(tangent: Vector, hint: Vector = Vector((1.0, 0.0, 0.0))) -> tuple[Vector, Vector]:
    t = tangent.normalized()
    ref = hint
    if abs(t.dot(ref)) > 0.92:
        ref = Vector((0.0, 0.0, 1.0)) if abs(t.z) < 0.92 else Vector((0.0, 1.0, 0.0))
    b = t.cross(ref).normalized()
    a = b.cross(t).normalized()
    return a, b


# ---------------------------------------------------------------------------
# Scene & Mesh Builder


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.fps = FPS
    scene.render.fps_base = 1.0
    scene.frame_start = 0
    scene.frame_end = 1


def set_active(obj: bpy.types.Object) -> None:
    for other in bpy.context.selected_objects:
        other.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


class PartBuilder:
    """Clean watertight quad/tri builder with exact per-vertex skin weights."""

    def __init__(self, mat_name: str):
        self.mat_name = mat_name
        self.verts: list[Vector] = []
        self.faces: list[tuple[int, ...]] = []
        self.weights: list[dict[str, float]] = []
        self.flat_flags: list[bool] = []

    def add_vert(self, p: Vector | tuple[float, float, float], weight: str | dict[str, float]) -> int:
        idx = len(self.verts)
        self.verts.append(Vector(p))
        w = {weight: 1.0} if isinstance(weight, str) else normalize_weights(weight)
        self.weights.append(w)
        return idx

    def add_ring(self, pts: list[Vector], weight: str | dict[str, float]) -> list[int]:
        return [self.add_vert(p, weight) for p in pts]

    def add_face(self, verts: tuple[int, ...], flat: bool = False) -> None:
        self.faces.append(verts)
        self.flat_flags.append(flat)

    def bridge(self, a: list[int], b: list[int], flat: bool = False) -> None:
        n = len(a)
        for i in range(n):
            j = (i + 1) % n
            self.add_face((a[i], a[j], b[j], b[i]), flat=flat)

    def cap_ring(self, ring: list[int], center: Vector, weight: str | dict[str, float],
                 flip: bool = False, flat: bool = False) -> None:
        c = self.add_vert(center, weight)
        n = len(ring)
        for i in range(n):
            j = (i + 1) % n
            if flip:
                self.add_face((c, ring[j], ring[i]), flat=flat)
            else:
                self.add_face((c, ring[i], ring[j]), flat=flat)

    def loft(self, rows: list[tuple[list[Vector], str | dict[str, float]]],
             cap_start: bool = True, cap_end: bool = True, flat: bool = False) -> list[list[int]]:
        rings = [self.add_ring(pts, w) for pts, w in rows]
        for i in range(len(rings) - 1):
            self.bridge(rings[i], rings[i + 1], flat=flat)
        if cap_start:
            c0 = sum(rows[0][0], Vector()) / len(rows[0][0])
            self.cap_ring(rings[0], c0, rows[0][1], flip=True, flat=flat)
        if cap_end:
            c1 = sum(rows[-1][0], Vector()) / len(rows[-1][0])
            self.cap_ring(rings[-1], c1, rows[-1][1], flip=False, flat=flat)
        return rings

    def tube(self, path: list[Vector], radii: list[float] | list[tuple[float, float]],
             weights: list[str | dict[str, float]] | str | dict[str, float],
             sides: int = 10, hint: Vector = Vector((1.0, 0.0, 0.0)),
             cap_start: bool = True, cap_end: bool = True,
             wobble: float = 0.0, salt: float = 0.0, flat: bool = False,
             super_exp: float = 1.0) -> None:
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
            pts = []
            for j in range(sides):
                ang = tau * j / sides
                ca, sa = cos(ang), sin(ang)
                if super_exp != 1.0:
                    ca = math.copysign(abs(ca) ** super_exp, ca)
                    sa = math.copysign(abs(sa) ** super_exp, sa)
                jit = 1.0 + wobble * (hash01(ang * 3.7 + i * 2.1 + salt) - 0.5) * 2.0
                pts.append(p + (a * (ra * ca) + b * (rb * sa)) * jit)
            w = weights[i] if isinstance(weights, list) else weights
            rows.append((pts, w))
        self.loft(rows, cap_start=cap_start, cap_end=cap_end, flat=flat)

    def ellipsoid(self, center: Vector, radii: tuple[float, float, float],
                  weight: str | dict[str, float], segs: int = 8, rings: int = 4,
                  rot: Quaternion | None = None, squash_z: float = 1.0) -> None:
        rx, ry, rz = radii
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        rows = []
        for r in range(1, rings):
            phi = pi * r / rings
            sp, cp = sin(phi), cos(phi)
            pts = []
            for s in range(segs):
                th = tau * s / segs
                local = Vector((rx * sp * cos(th), ry * sp * sin(th), rz * cp * squash_z))
                pts.append(center + q @ local)
            rows.append((pts, weight))
        ring_ids = [self.add_ring(pts, w) for pts, w in rows]
        for i in range(len(ring_ids) - 1):
            self.bridge(ring_ids[i], ring_ids[i + 1])
        top = center + q @ Vector((0.0, 0.0, rz * squash_z))
        bot = center + q @ Vector((0.0, 0.0, -rz * squash_z))
        self.cap_ring(ring_ids[0], top, weight, flip=True)
        self.cap_ring(ring_ids[-1], bot, weight, flip=False)

    def torus_link(self, center: Vector, axis_major: Vector, axis_minor: Vector,
                   half_len: float, radius_ring: float, wire_r: float,
                   weight: str | dict[str, float], segs_ring: int = 8,
                   segs_wire: int = 5) -> None:
        """Sculpted stadium-shaped forged iron chain link."""
        u = axis_major.normalized()
        v = axis_minor.normalized()
        n = u.cross(v).normalized()
        v = n.cross(u).normalized()
        pts_c = []
        for i in range(segs_ring):
            ang = tau * i / segs_ring
            ca, sa = cos(ang), sin(ang)
            stretch = half_len * (1.0 if ca >= 0 else -1.0) * (abs(ca) ** 0.55)
            p = center + u * (stretch + radius_ring * ca) + v * (radius_ring * sa)
            pts_c.append(p)
        rings = []
        for i in range(segs_ring):
            p = pts_c[i]
            tang = (pts_c[(i + 1) % segs_ring] - pts_c[(i - 1) % segs_ring]).normalized()
            out_dir = tang.cross(n).normalized()
            pts = []
            for j in range(segs_wire):
                a = tau * j / segs_wire
                pts.append(p + (out_dir * cos(a) + n * sin(a)) * wire_r)
            rings.append(self.add_ring(pts, weight))
        for i in range(segs_ring):
            self.bridge(rings[i], rings[(i + 1) % segs_ring], flat=False)

    def barnacle_volcano(self, center: Vector, normal: Vector, base_r: float, height: float,
                         weight: str | dict[str, float], sides: int = 6, salt: float = 0.0) -> None:
        """Individually modeled volcanic-cone barnacle shell with flared fluted ribs
        and recessed hollow crater rim."""
        n = normal.normalized()
        u, v = frame_basis(n)
        layers = [
            (-height * 0.22, base_r * 1.12, 0.12),
            (height * 0.16, base_r * 0.96, 0.20),
            (height * 1.00, base_r * 0.46, 0.15),
            (height * 0.92, base_r * 0.34, 0.06),
            (height * 0.42, base_r * 0.13, 0.02),
        ]
        rings = []
        for li, (h_off, rad, flute_amp) in enumerate(layers):
            pts = []
            for s in range(sides):
                ang = tau * s / sides + salt * 0.7
                flute = 1.0 + flute_amp * cos(ang * sides * 0.5 + salt) + 0.08 * (hash01(s * 3.1 + li * 1.7 + salt) - 0.5)
                rim_jag = (hash01(s * 5.3 + salt) - 0.5) * height * 0.18 if li in (2, 3) else 0.0
                r_here = rad * flute
                p = center + n * (h_off + rim_jag) + (u * cos(ang) + v * sin(ang)) * r_here
                pts.append(p)
            rings.append(self.add_ring(pts, weight))
        for i in range(len(rings) - 1):
            self.bridge(rings[i], rings[i + 1], flat=(i in (0, 1, 2)))
        self.cap_ring(rings[0], center - n * (height * 0.26), weight, flip=True)
        self.cap_ring(rings[-1], center + n * (height * 0.36), weight, flip=False)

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
        groups: dict[str, bpy.types.VertexGroup] = {}
        for vi, wdict in enumerate(self.weights):
            for bname, val in wdict.items():
                if bname not in groups:
                    groups[bname] = obj.vertex_groups.new(name=bname)
                groups[bname].add([vi], val, "REPLACE")
        return obj


# ---------------------------------------------------------------------------
# Anatomical & Sculptural Builders


def build_torso_and_neck(hide: PartBuilder, eye_glow: PartBuilder) -> list[tuple[Vector, Vector, str]]:
    """Sculpted hunched barrel torso with deeply defined pectoral plates, bloated
    belly fold, serratus/rib ridges, vertebral hunchback, neck-chest gill fissures,
    and continuous anatomical trapezius/shoulder flow (NO detached shoulder spheres!).
    """
    sections = [
        (0.96, -0.06, 0.24, 0.16, 0.18, "pelvis", "crotch"),
        (1.06, -0.05, 0.36, 0.26, 0.25, "pelvis", "hip"),
        (1.18, -0.03, 0.40, 0.33, 0.27, "pelvis", "hip"),
        (1.30, -0.01, 0.39, 0.38, 0.27, blend_w("pelvis", "spine_01", 0.55), "belly_low"),
        (1.42, 0.01, 0.42, 0.42, 0.28, "spine_01", "belly_fold"),
        (1.52, 0.03, 0.43, 0.35, 0.30, blend_w("spine_01", "spine_02", 0.45), "waist_crease"),
        (1.64, 0.05, 0.49, 0.39, 0.34, "spine_02", "ribs"),
        (1.76, 0.07, 0.56, 0.43, 0.38, blend_w("spine_02", "chest", 0.45), "pecs_low"),
        (1.88, 0.09, 0.62, 0.45, 0.41, "chest", "pecs"),
        (2.00, 0.10, 0.65, 0.42, 0.43, "chest", "shoulder"),
        (2.12, 0.08, 0.55, 0.36, 0.43, "chest", "traps"),
        (2.24, 0.02, 0.43, 0.26, 0.39, "chest", "hunch_mid"),
        (2.34, -0.04, 0.30, 0.16, 0.30, "chest", "hunch_top"),
        (2.41, -0.07, 0.17, 0.10, 0.18, "chest", "hunch_cap"),
    ]
    n_seg = 20
    rows = []
    for z, yc, hx, yf, yb, weight, tag in sections:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg  # 0 = +X left, pi/2 = +Y front, pi = -X right, 3pi/2 = -Y back
            ca, sa = cos(ang), sin(ang)
            rx = hx
            ry = yf if sa >= 0.0 else yb
            exp = 0.88 if tag in ("ribs", "pecs_low", "pecs") else 0.94
            px = rx * math.copysign(abs(ca) ** exp, ca)
            py = yc + ry * math.copysign(abs(sa) ** exp, sa)
            pz = z

            # 1. Left-side (+X) asymmetric hunched trapezius reef swell
            if ca > 0.0 and sa < 0.35 and tag in ("shoulder", "traps", "hunch_mid", "hunch_top"):
                pz += 0.055 * ca * (1.0 - max(0.0, sa))
                px += 0.032 * ca
            # 2. Deeply carved pectoral plates & central sternum cleft
            if tag in ("pecs_low", "pecs", "shoulder") and sa > 0.15:
                pec_lobe = (sin(abs(ca) * pi) ** 0.85) * (sa ** 1.3)
                sternum = math.exp(-((ca / 0.16) ** 2)) * (sa ** 1.8)
                py += 0.058 * pec_lobe - 0.048 * sternum
                if tag == "pecs_low":
                    pz -= 0.032 * pec_lobe
            # 3. Bloated waterlogged gut fold & deep horizontal under-gut crease
            if tag == "belly_fold" and sa > 0.2:
                py += 0.055 * (sa ** 1.4)
                pz -= 0.038 * (sa ** 1.3)
            if tag == "waist_crease" and sa > 0.1:
                py -= 0.045 * (sa ** 1.2)
            # 4. Sculpted ribcage/serratus ridges on lower flanks
            if tag in ("ribs", "pecs_low") and abs(ca) > 0.50 and sa > -0.15:
                rib_bump = 0.022 * sin(z * 52.0 + abs(ca) * 3.0)
                px += math.copysign(rib_bump, ca)
            # 5. Deep dorsal spine valley & heavy latissimus slabs on the back
            if sa < -0.20 and tag in ("ribs", "pecs_low", "pecs", "shoulder", "traps"):
                spine_groove = math.exp(-((ca / 0.18) ** 2)) * ((-sa) ** 1.5)
                lat_bulge = sin(abs(ca) * pi) * ((-sa) ** 1.15)
                py += 0.042 * spine_groove - 0.040 * lat_bulge
            # 6. Heavy collarbone ridge sweeping across upper chest
            if tag == "traps" and sa > 0.30 and abs(ca) > 0.20:
                pz += 0.024 * (sa ** 1.5)
                py += 0.022 * (sa ** 1.5)

            pts.append(Vector((px, py, pz)))
        rows.append((pts, weight))
    hide.loft(rows, cap_start=True, cap_end=True)

    # Thick corded bull-neck jutting forward out of upper chest
    neck_rows = []
    neck_specs = [
        (Vector((0.0, 0.18, 2.02)), 0.24, 0.19, blend_w("chest", "neck_01", 0.35)),
        (Vector((0.0, 0.26, 2.08)), 0.20, 0.16, "neck_01"),
        (Vector((0.0, 0.33, 2.12)), 0.17, 0.145, blend_w("neck_01", "head", 0.45)),
        (Vector((0.0, 0.38, 2.15)), 0.15, 0.13, "head"),
    ]
    for c, rx, rz, w in neck_specs:
        pts = []
        for j in range(12):
            ang = tau * j / 12
            ca, sa = cos(ang), sin(ang)
            cord = 0.022 * (abs(ca) ** 2) * max(0.0, -sa + 0.5)
            pts.append(c + Vector(((rx + cord) * ca, 0.028 * sa, rz * sa)))
        neck_rows.append((pts, w))
    hide.loft(neck_rows, cap_start=True, cap_end=True)

    # Subtle recessed bioluminescent gill fissures tucked flush into the sculpted rib/chest contour
    torso_verts = hide.verts[:]
    for sx in (1.0, -1.0):
        for gi, (x0, z0, x1, z1) in enumerate((
            (0.25, 1.94, 0.38, 1.88),
            (0.28, 1.84, 0.42, 1.77),
            (0.26, 1.74, 0.40, 1.67),
        )):
            pts_g = []
            for ft in (0.0, 0.35, 0.65, 1.0):
                gx = sx * (x0 + (x1 - x0) * ft)
                gz = z0 + (z1 - z0) * ft
                near_y = [v.y for v in torso_verts if v.y > 0.15 and abs(v.x - gx) < 0.085 and abs(v.z - gz) < 0.085]
                gy = (max(near_y) if near_y else 0.46) - 0.002 + 0.005 * sin(ft * pi)
                pts_g.append(Vector((gx, gy, gz)))
            eye_glow.tube(pts_g, [0.002, 0.0055, 0.0055, 0.002], "chest", sides=4)

    # Dense fused multi-tiered dorsal barnacle colonies crowning the hunchback!
    dorsal_colonies = [
        # Colony 1: Main towering hunchback crest (peaks right at ~2.55 m!)
        (Vector((0.06, -0.09, 2.38)), Vector((0.12, -0.26, 0.95)), "chest", 0.095, 0.175, 4),
        # Colony 2: Left-upper back reef bridging toward the ship-hull pauldron
        (Vector((0.30, -0.20, 2.22)), Vector((0.48, -0.54, 0.69)), "chest", 0.084, 0.145, 4),
        # Colony 3: Right-upper trapezius ridge colony
        (Vector((-0.24, -0.18, 2.25)), Vector((-0.40, -0.48, 0.78)), "chest", 0.078, 0.132, 3),
        # Colony 4: Left scapula reef
        (Vector((0.34, -0.28, 1.98)), Vector((0.55, -0.78, 0.28)), "chest", 0.072, 0.118, 3),
        # Colony 5: Mid-spine dorsal barnacle ridge cascading down the back
        (Vector((0.02, -0.34, 2.04)), Vector((0.06, -0.90, 0.42)), "chest", 0.080, 0.128, 3),
        (Vector((-0.10, -0.32, 1.78)), Vector((-0.18, -0.95, 0.25)), "spine_02", 0.068, 0.108, 3),
    ]
    return dorsal_colonies


def build_head_and_face(hide: PartBuilder, barnacle: PartBuilder, eye_glow: PartBuilder) -> None:
    """Terrifying deep-sea abyssal giant visage: heavy overhanging furrowed brow ridge,
    deeply shadowed hollow eye orbits, narrow glowing seafoam eyes, scarred flat nose,
    gaunt flared cheekbones, open snarling barbed jaw with curved broken tusks."""
    head_specs = [
        # (z, y_center, rx, yf, yb, tag)
        (2.075, 0.41, 0.132, 0.175, 0.120, "upper_lip"),
        (2.125, 0.42, 0.168, 0.192, 0.140, "cheek"),
        (2.185, 0.42, 0.172, 0.155, 0.162, "orbit"),
        (2.248, 0.43, 0.190, 0.228, 0.175, "brow"),       # HEAVY overhanging craggy brow!
        (2.315, 0.41, 0.172, 0.175, 0.175, "forehead"),
        (2.380, 0.37, 0.135, 0.125, 0.145, "crown"),
        (2.425, 0.34, 0.060, 0.060, 0.070, "apex"),
    ]
    n_seg = 18
    rows = []
    for z, yc, rx, yf, yb, tag in head_specs:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg
            ca, sa = cos(ang), sin(ang)
            px = rx * ca
            py = yc + (yf if sa >= 0.0 else yb) * sa
            pz = z

            # Deeply recessed, angry triangular eye sockets tucked UNDER the brow overhang
            if tag == "orbit" and sa > 0.30:
                socket = math.exp(-(((abs(ca) - 0.45) / 0.22) ** 2))
                nose_bridge = math.exp(-((ca / 0.16) ** 2))
                py += -0.052 * socket * sa + 0.025 * nose_bridge * sa
                pz -= 0.012 * socket
            # Heavy scowling brow ridge dipping sharply down at the center glabella!
            if tag == "brow" and sa > 0.20:
                brow_arch = math.exp(-(((abs(ca) - 0.42) / 0.38) ** 2))
                scowl_v = math.exp(-((ca / 0.22) ** 2))
                py += 0.042 * brow_arch * sa - 0.012 * scowl_v
                pz += 0.015 * brow_arch - 0.036 * scowl_v
            # Flared jagged cheekbones + flat broad snout with sunken nostrils
            if tag == "cheek" and sa > 0.0:
                cheek = math.exp(-(((abs(ca) - 0.72) / 0.24) ** 2))
                nostril = math.exp(-(((abs(ca) - 0.18) / 0.10) ** 2)) * (sa ** 2)
                px += math.copysign(0.032 * cheek, ca)
                py += 0.024 * cheek - 0.024 * nostril
            # Snarling sculpted upper lip pulled up over the tusks
            if tag == "upper_lip" and sa > 0.35:
                snarl = math.exp(-(((abs(ca) - 0.42) / 0.24) ** 2))
                pz += 0.020 * snarl * sa
                py += 0.018 * (sa ** 1.5)
            # Rugged craggy temple & skull ridges
            if tag in ("forehead", "crown"):
                ridge = 0.010 * sin(ang * 5.0)
                px += ridge * ca
                py += ridge * sa

            pts.append(Vector((px, py, pz)))
        rows.append((pts, "head"))
    hide.loft(rows, cap_start=True, cap_end=True)

    # Heavy underslung prognathous lower jaw (sculpted chin & dark recessed maw!)
    jaw_specs = [
        (1.975, 0.45, 0.115, 0.145, 0.085, "chin_bot"),
        (2.020, 0.46, 0.155, 0.168, 0.105, "chin_mid"),
        (2.075, 0.44, 0.162, 0.148, 0.118, "jaw_rim"),
        (2.115, 0.40, 0.142, 0.080, 0.105, "jaw_hinge"),
    ]
    jrows = []
    for z, yc, rx, yf, yb, tag in jaw_specs:
        pts = []
        for j in range(14):
            ang = tau * j / 14
            ca, sa = cos(ang), sin(ang)
            exp = 0.74 if sa > 0 else 0.94  # brutal angular jaw corners
            px = rx * math.copysign(abs(ca) ** exp, ca)
            py = yc + (yf if sa >= 0 else yb) * math.copysign(abs(sa) ** exp, sa)
            pz = z
            if tag == "chin_mid" and sa > 0.3:
                # Heavy cleft chin ridge
                py += 0.016 * (sa ** 2) * (1.0 - 0.5 * math.exp(-((ca / 0.15) ** 2)))
            if tag == "jaw_rim" and sa > 0.2:
                # Recessed open maw floor
                py -= 0.032 * (1.0 - abs(ca)) * sa
            pts.append(Vector((px, py, pz)))
        jrows.append((pts, "jaw"))
    hide.loft(jrows, cap_start=True, cap_end=True)

    # Asymmetric encrusted barnacle brow & left-temple crown (tightly clustered!)
    brow_barnacles = [
        (Vector((0.125, 0.565, 2.275)), Vector((0.46, 0.78, 0.42)), 0.048, 0.072, 1.1),
        (Vector((0.068, 0.595, 2.285)), Vector((0.22, 0.85, 0.48)), 0.038, 0.056, 2.3),
        (Vector((0.155, 0.495, 2.315)), Vector((0.68, 0.42, 0.60)), 0.046, 0.078, 3.7),
        (Vector((-0.095, 0.585, 2.280)), Vector((-0.34, 0.84, 0.42)), 0.034, 0.048, 4.9),
        (Vector((0.075, 0.440, 2.390)), Vector((0.26, 0.22, 0.94)), 0.044, 0.068, 6.1),
    ]
    for pos, nrm, r, h, salt in brow_barnacles:
        barnacle.barnacle_volcano(pos, nrm, r, h, "head", sides=5, salt=salt)

    # Curved jagged lower tusks (jaw) + serrated upper fangs (head)
    for sx in (1.0, -1.0):
        tip_h = 0.095 if sx > 0 else 0.068  # jagged broken right tusk
        tusk_path = [
            Vector((sx * 0.088, 0.578, 2.058)),
            Vector((sx * 0.104, 0.614, 2.058 + tip_h * 0.55)),
            Vector((sx * 0.096, 0.608, 2.058 + tip_h)),
        ]
        barnacle.tube(tusk_path, [0.022, 0.015, 0.004 if sx > 0 else 0.010], "jaw", sides=5)
        for ix, h_t in ((0.044, 0.040), (0.015, 0.032)):
            barnacle.tube(
                [Vector((sx * ix, 0.592, 2.062)), Vector((sx * ix, 0.605, 2.062 + h_t))],
                [0.011, 0.003], "jaw", sides=4,
            )
        # Sharp curved upper fang
        barnacle.tube(
            [Vector((sx * 0.066, 0.572, 2.092)), Vector((sx * 0.070, 0.585, 2.044))],
            [0.014, 0.003], "head", sides=4,
        )

    # Narrow, fierce, deeply recessed bioluminescent seafoam eyes under the angry brow!
    for sx in (1.0, -1.0):
        eye_c = Vector((sx * 0.074, 0.556, 2.196))
        # Sharp inward-angled predator slit eyes!
        q = Quaternion((0.0, 0.0, 1.0), -sx * 0.34) @ Quaternion((0.0, 1.0, 0.0), -sx * 0.36)
        eye_glow.ellipsoid(eye_c, (0.030, 0.018, 0.011), "head", segs=8, rings=4, rot=q)

    # Faint eerie abyssal bioluminescent maw core tucked inside the snarling mouth
    eye_glow.ellipsoid(Vector((0.0, 0.525, 2.068)), (0.062, 0.038, 0.018), "jaw", segs=6, rings=3)


def build_arms_and_hands(hide: PartBuilder) -> None:
    """Continuous sculpted titan arms flowing organically from the chest/trapezius
    (sculpted teardrop deltoid caps — NO snowballs!), hypertrophied forearms, and
    anatomically curled gnarled giant hands."""
    for side, sx in (("l", 1.0), ("r", -1.0)):
        clav = f"clavicle_{side}"
        uarm = f"upper_arm_{side}"
        larm = f"lower_arm_{side}"
        hand = f"hand_{side}"
        sh = Vector(JOINTS[uarm][0])
        el = Vector(JOINTS[larm][0])
        wr = Vector(JOINTS[hand][0])
        ht = Vector(JOINTS[hand][1])
        bulk = 1.13 if side == "r" else 1.00

        # Smoothly arched muscular deltoid-to-arm loft (ZERO sharp corner crease!)
        # Curves gently out of the trapezius/pectoral shelf, swells smoothly over the
        # rounded deltoid cap, and flows down into massive bicep, forearm, and broad palm!
        stations = [
            (Vector((sx * 0.34, 0.09, 2.00)), (0.165 * bulk, 0.185 * bulk), blend_w("chest", clav, 0.50)),
            (Vector((sx * 0.48, 0.10, 2.04)), (0.195 * bulk, 0.212 * bulk), blend_w(clav, uarm, 0.48)),
            (Vector((sx * 0.57, 0.09, 1.94)), (0.200 * bulk, 0.210 * bulk), blend_w(clav, uarm, 0.80)),
            (Vector((sx * 0.61, 0.07, 1.76)), (0.182 * bulk, 0.192 * bulk), uarm),
            (sh.lerp(el, 0.65), (0.164 * bulk, 0.176 * bulk), uarm),
            (sh.lerp(el, 0.88), (0.138 * bulk, 0.148 * bulk), blend_w(uarm, larm, 0.35)),
            (el, (0.142 * bulk, 0.152 * bulk), blend_w(uarm, larm, 0.55)),
            (el.lerp(wr, 0.26), (0.172 * bulk, 0.180 * bulk), larm),  # massive brachioradialis!
            (el.lerp(wr, 0.62), (0.148 * bulk, 0.156 * bulk), larm),
            (el.lerp(wr, 0.90), (0.112 * bulk, 0.116 * bulk), blend_w(larm, hand, 0.35)),
            (wr, (0.106 * bulk, 0.110 * bulk), blend_w(larm, hand, 0.72)),
            (wr.lerp(ht, 0.55), (0.116 * bulk, 0.098 * bulk), hand),
            (ht, (0.096 * bulk, 0.068 * bulk), hand),
        ]
        hide.tube(
            [s[0] for s in stations],
            [s[1] for s in stations],
            [s[2] for s in stations],
            sides=10,
            hint=Vector((0.0, 1.0, 0.0)),
            wobble=0.04,
            salt=12.0 + sx,
        )

        if side == "r":
            # Thick powerful fist wrapped solidly around the forged anchor shank
            grip_dir = ANCHOR_AXIS
            for off_s in (-0.075, -0.025, 0.025, 0.075):
                base = ANCHOR_GRIP + grip_dir * off_s + Vector((-0.088, 0.0, 0.045))
                mid = ANCHOR_GRIP + grip_dir * off_s + Vector((-0.068, 0.0, -0.065))
                tip = ANCHOR_GRIP + grip_dir * off_s + Vector((0.048, 0.0, -0.058))
                hide.tube([base, mid, tip], [0.032, 0.027, 0.021], hand, sides=5)
            th_path = [
                ANCHOR_GRIP + grip_dir * (-0.06) + Vector((0.075, 0.0, 0.07)),
                ANCHOR_GRIP + grip_dir * (0.01) + Vector((0.062, 0.0, 0.082)),
                ANCHOR_GRIP + grip_dir * (0.06) + Vector((-0.018, 0.0, 0.075)),
            ]
            hide.tube(th_path, [0.034, 0.029, 0.022], hand, sides=5)
        else:
            # Left hand: natural half-curled heavy grasping giant fingers (varied curl & length!)
            finger_specs = [
                (-0.062, 0.045, 0.14, 0.55),  # index
                (-0.018, 0.058, 0.155, 0.68),  # middle
                (0.028, 0.050, 0.145, 0.78),  # ring
                (0.070, 0.030, 0.118, 0.88),  # pinky
            ]
            for ox, oy, flen, curl in finger_specs:
                f0 = ht + Vector((ox, oy, 0.02))
                f1 = f0 + Vector((ox * 0.15 - 0.02 * curl, 0.045, -flen * 0.52))
                f2 = f1 + Vector((-0.055 * curl, 0.010 - 0.04 * curl, -flen * 0.48))
                hide.tube([f0, f1, f2], [0.028, 0.022, 0.014], hand, sides=5)
            # Heavy curled thumb opposing inward
            t0 = wr.lerp(ht, 0.62) + Vector((-0.085, 0.055, 0.01))
            t1 = t0 + Vector((-0.055, 0.065, -0.055))
            t2 = t1 + Vector((0.015, 0.030, -0.060))
            hide.tube([t0, t1, t2], [0.032, 0.026, 0.017], hand, sides=5)


def build_legs_and_feet(hide: PartBuilder) -> None:
    """Continuous heavy crooked giant legs with sculpted integrated swollen knees
    (no pasted-on knee balls!), muscular calves, and flat-planted splay-toed wet feet."""
    for side, sx in (("l", 1.0), ("r", -1.0)):
        thigh = f"thigh_{side}"
        shin = f"shin_{side}"
        foot = f"foot_{side}"
        hip = Vector(JOINTS[thigh][0])
        knee = Vector(JOINTS[shin][0])
        ankle = Vector(JOINTS[foot][0])

        # Continuous anatomical leg from hip straight down into ankle (sculpted knee ridge built-in!)
        stations = [
            (hip + Vector((0.0, 0.0, 0.07)), (0.210, 0.220), blend_w("pelvis", thigh, 0.55)),
            (hip.lerp(knee, 0.30), (0.205, 0.215), thigh),
            (hip.lerp(knee, 0.68), (0.180, 0.192), thigh),
            (knee + Vector((0.0, 0.048, 0.015)), (0.174, 0.205), blend_w(thigh, shin, 0.48)),  # sculpted swollen knee!
            (knee.lerp(ankle, 0.28) + Vector((0.0, -0.022, 0.0)), (0.168, 0.184), shin),  # heavy calf
            (knee.lerp(ankle, 0.64), (0.132, 0.144), shin),
            (ankle + Vector((0.0, 0.0, 0.05)), (0.118, 0.125), blend_w(shin, foot, 0.35)),
            (ankle + Vector((0.0, 0.02, -0.03)), (0.114, 0.132), foot),  # blends straight into foot instep!
        ]
        hide.tube(
            [s[0] for s in stations],
            [s[1] for s in stations],
            [s[2] for s in stations],
            sides=10,
            hint=Vector((0.0, 1.0, 0.0)),
            wobble=0.04,
            salt=25.0 + sx,
        )

        # Massive flat-bottomed wet foot planted solidly at z = 0.004 m
        foot_rows = []
        f_specs = [
            (ankle.y - 0.14, 0.080, 0.005, 0.095),
            (ankle.y - 0.04, 0.118, 0.004, 0.145),
            (ankle.y + 0.08, 0.126, 0.004, 0.130),
            (ankle.y + 0.19, 0.142, 0.004, 0.100),
            (ankle.y + 0.25, 0.136, 0.005, 0.068),
        ]
        for fy, fw, z_bot, z_top in f_specs:
            pts = []
            for j in range(10):
                ang = tau * j / 10
                ca, sa = cos(ang), sin(ang)
                px = ankle.x + sx * 0.015 + fw * ca
                if sa < 0.0:
                    pz = z_bot + (z_top - z_bot) * 0.16 * (1.0 + sa)
                else:
                    pz = z_bot + (z_top - z_bot) * (0.16 + 0.84 * (sa ** 0.72))
                pts.append(Vector((px, fy, pz)))
            foot_rows.append((pts, foot))
        hide.loft(foot_rows, cap_start=True, cap_end=True)

        # 4 thick splayed toes gripping the wet stones
        for tx_off, tlen, trad in ((-0.092, 0.132, 0.036), (-0.026, 0.152, 0.030), (0.038, 0.142, 0.028), (0.098, 0.112, 0.025)):
            t0 = Vector((ankle.x + sx * (0.015 + tx_off), ankle.y + 0.22, 0.042))
            t1 = Vector((ankle.x + sx * (0.015 + tx_off * 1.24), ankle.y + 0.22 + tlen * 0.55, 0.035))
            t2 = Vector((ankle.x + sx * (0.015 + tx_off * 1.44), ankle.y + 0.22 + tlen, 0.023))
            hide.tube([t0, t1, t2], [trad, trad * 0.88, trad * 0.52], foot, sides=5)


def build_iron_anchor_and_armor(iron: PartBuilder, barnacle: PartBuilder) -> None:
    """Colossal 2.45 m weathered ship's anchor on anchor_bone, interlocking iron
    chains wrapped cleanly OUTSIDE right forearm & compact trailing chain from ring,
    TIGHTLY SEATED curved ship-hull rib pauldron on left shoulder, and visible
    ruined diving-bell collar rim framing the right shoulder!"""
    G = ANCHOR_GRIP
    U = ANCHOR_AXIS  # forward & gently upward along shank
    V = ANCHOR_UP    # fluke crescent sweep plane
    W = ANCHOR_SIDE  # cross-stock axis (perpendicular to flukes)

    # 1. Forged bevelled iron shank (~2.14 m bar + ring + crown spike = ~2.45 m total!)
    shank_s = [-0.76, -0.60, -0.28, 0.00, 0.36, 0.78, 1.18, 1.38]
    shank_r = [
        (0.056, 0.056), (0.064, 0.064), (0.050, 0.052), (0.044, 0.046),
        (0.052, 0.056), (0.066, 0.072), (0.084, 0.094), (0.100, 0.114),
    ]
    iron.tube(
        [G + U * s for s in shank_s],
        shank_r,
        "anchor_bone",
        sides=8,
        hint=W,
        super_exp=0.72,
        flat=True,
    )

    # 4 heavy forged iron reinforcement collars
    for cs, cr in ((-0.56, 0.080), (-0.18, 0.068), (0.58, 0.084), (1.10, 0.106)):
        iron.tube(
            [G + U * (cs - 0.045), G + U * cs, G + U * (cs + 0.045)],
            [(cr * 0.96, cr * 0.96), (cr, cr), (cr * 0.96, cr * 0.96)],
            "anchor_bone",
            sides=8,
            hint=W,
            super_exp=0.74,
            flat=True,
        )

    # 2. Thick forged cross-stock with iron end-knobs
    stock_c = G + U * (-0.56)
    stock_span = [-0.42, -0.34, -0.14, 0.0, 0.14, 0.34, 0.42]
    stock_r = [(0.058, 0.058), (0.042, 0.046), (0.052, 0.056), (0.068, 0.068),
               (0.052, 0.056), (0.042, 0.046), (0.058, 0.058)]
    iron.tube(
        [stock_c + W * t for t in stock_span],
        stock_r,
        "anchor_bone",
        sides=8,
        hint=U,
        super_exp=0.74,
        flat=True,
    )
    for sgn in (-1.0, 1.0):
        iron.ellipsoid(stock_c + W * (sgn * 0.45), (0.066, 0.066, 0.066), "anchor_bone", segs=6, rings=3)

    # 3. Top Mooring Ring
    eye_c = G + U * (-0.82)
    iron.ellipsoid(eye_c, (0.066, 0.066, 0.066), "anchor_bone", segs=6, rings=3)
    ring_c = G + U * (-0.94)
    iron.torus_link(ring_c, U, V, half_len=0.04, radius_ring=0.115, wire_r=0.030,
                    weight="anchor_bone", segs_ring=12, segs_wire=6)

    # 4. Heavy forged crown + forward bill spike
    crown_c = G + U * 1.38
    iron.tube(
        [crown_c - U * 0.06, crown_c + U * 0.08, crown_c + U * 0.19],
        [(0.112, 0.122), (0.096, 0.106), (0.025, 0.030)],
        "anchor_bone",
        sides=8,
        hint=W,
        super_exp=0.72,
        flat=True,
    )

    # 5. Sweeping curved twin arms + massive bevelled triangular flukes!
    for vs in (1.0, -1.0):
        arm_pts = []
        arm_rad = []
        steps = 8
        for k in range(steps + 1):
            f = k / steps
            s_along = 1.38 + 0.06 * sin(f * pi) - 0.56 * (f ** 1.65)
            v_out = vs * (0.06 + 0.52 * sin(f * pi * 0.62))
            arm_pts.append(G + U * s_along + V * v_out)
            r_main = 0.092 * (1.0 - 0.44 * f)
            arm_rad.append((r_main * 0.85, r_main))
        iron.tube(arm_pts, arm_rad, "anchor_bone", sides=8, hint=W, super_exp=0.74, flat=True)

        # Massive bevelled arrowhead triangular fluke welded onto the arm tip
        tip_base = arm_pts[-2]
        tip_end = arm_pts[-1]
        fluke_dir = (tip_end - tip_base).normalized()
        fluke_out = W.cross(fluke_dir).normalized()
        if fluke_out.dot(V * vs) < 0:
            fluke_out = -fluke_out
        fluke_stations = [
            (-0.10, 0.075, 0.045),
            (0.02, 0.168, 0.054),
            (0.14, 0.128, 0.042),
            (0.26, 0.058, 0.026),
            (0.35, 0.012, 0.010),
        ]
        f_rows = []
        for dist, hw, ht in fluke_stations:
            c = tip_end + fluke_dir * dist
            pts = [
                c + W * hw,
                c + W * (hw * 0.45) + fluke_out * (ht * 0.85),
                c + fluke_out * ht,
                c - W * (hw * 0.45) + fluke_out * (ht * 0.85),
                c - W * hw,
                c - fluke_out * (ht * 0.72),
            ]
            f_rows.append((pts, "anchor_bone"))
        iron.loft(f_rows, cap_start=True, cap_end=True, flat=True)

    # Small barnacle cluster encrusted on the corroded anchor crown
    barnacle.barnacle_volcano(crown_c + W * 0.08 + V * 0.04, W + V * 0.4 + U * 0.3, 0.055, 0.085, "anchor_bone", sides=5, salt=91.1)
    barnacle.barnacle_volcano(crown_c - W * 0.07 + V * 0.08, -W + V * 0.6, 0.044, 0.066, "anchor_bone", sides=5, salt=92.2)

    # 6. Interlocking Rusted Iron Chain Links!
    # A) Continuous tight overlapping 11-link spiral chain wrapped CLEANLY OUTSIDE right forearm!
    el_r = Vector(JOINTS["lower_arm_r"][0])
    wr_r = Vector(JOINTS["hand_r"][0])
    arm_dir = (wr_r - el_r).normalized()
    arm_u, arm_v = frame_basis(arm_dir, Vector((0.0, 1.0, 0.0)))
    for ci in range(11):
        f = 0.20 + 0.068 * ci
        theta = ci * 0.66  # tight overlapping continuous chain wrapping ~1.15 turns around forearm!
        # Right forearm bulk=1.13 -> outer radius ~0.198 tapering to ~0.132; sit clearly OUTSIDE at +0.028 m!
        forearm_r = (0.208 * (1.0 - f) + 0.140 * f) + 0.022
        rad_out = (arm_u * cos(theta) + arm_v * sin(theta)).normalized()
        tang = (-arm_u * sin(theta) + arm_v * cos(theta) + arm_dir * 0.22).normalized()
        c_pos = el_r.lerp(wr_r, f) + rad_out * forearm_r
        minor = arm_dir if ci % 2 == 0 else rad_out
        iron.torus_link(c_pos, tang, minor, half_len=0.036, radius_ring=0.044, wire_r=0.017,
                        weight="lower_arm_r", segs_ring=8, segs_wire=5)

    # B) Compact trailing heavy chain links sweeping backward-down along the anchor stock/ring
    # (kept compact ~0.38 m drape so death pose never levitates on a hanging plumb-line!)
    chain_start = ring_c - U * 0.09
    for ci in range(5):
        f = ci / 4.0
        c_pos = chain_start - U * (0.065 * ci) - V * (0.055 * ci) + W * (0.035 * sin(f * pi))
        major = (-U * 0.72 - V * 0.68).normalized()
        minor = W if ci % 2 == 0 else (U * 0.68 - V * 0.72).normalized()
        iron.torus_link(c_pos, major, minor, half_len=0.034, radius_ring=0.044, wire_r=0.018,
                        weight="anchor_bone", segs_ring=8, segs_wire=5)

    # 7. TIGHTLY SEATED Salvaged Curved Ship-Hull Iron Rib Pauldron on Left Shoulder!
    # Hugs the rounded left shoulder & upper deltoid 100% flush (ZERO air gap!) with 3 structural iron ribs.
    sh_l = Vector(JOINTS["upper_arm_l"][0])
    p_rows = []
    for ai in range(7):
        fa = ai / 6.0
        ang_z = -0.22 + fa * 1.62
        rad_arc = 0.205 + 0.018 * sin(fa * pi)
        span_y = 0.25 * (1.0 - 0.16 * abs(fa - 0.48))
        pts = []
        y_steps = [-1.0, -0.5, 0.0, 0.5, 1.0]
        thick = 0.032
        for pass_sign in (1.0, -1.0):
            seq = y_steps if pass_sign > 0 else list(reversed(y_steps))
            for ys in seq:
                rib = 0.025 * (abs(cos(ys * pi)) ** 4) if pass_sign > 0 else 0.0
                jag = 0.030 * (hash01(ys * 7.3 + ai * 2.1) - 0.5) if ai in (0, 6) else 0.0
                r_eff = rad_arc + (thick * 0.5 + rib) * pass_sign
                px = sh_l.x + 0.038 + r_eff * sin(ang_z)
                pz = sh_l.z - 0.005 + r_eff * cos(ang_z) + jag
                py = sh_l.y + ys * span_y * (1.0 - 0.12 * ys * ys)
                pts.append(Vector((px, py, pz)))
        w = blend_w("clavicle_l", "upper_arm_l", smoothstep(0.28, 0.85, fa))
        p_rows.append((pts, w))
    iron.loft(p_rows, cap_start=True, cap_end=True, flat=True)

    # Heavy rusted rivets seated on the hull pauldron
    for fa, ys in ((0.22, -0.68), (0.22, 0.68), (0.55, -0.72), (0.55, 0.72), (0.82, 0.0)):
        ang_z = -0.22 + fa * 1.62
        rc = Vector((sh_l.x + 0.038 + 0.245 * sin(ang_z), sh_l.y + ys * 0.23, sh_l.z - 0.005 + 0.245 * cos(ang_z)))
        iron.ellipsoid(rc, (0.021, 0.021, 0.021), blend_w("clavicle_l", "upper_arm_l", fa), segs=5, rings=3)

    # 8. FLUSH-SEATED Ruined Diving-Bell Rim / Collar Plate hugging the rounded right shoulder!
    sh_r = Vector(JOINTS["upper_arm_r"][0])
    c_rows = []
    for ai in range(6):
        fa = ai / 5.0
        ang_y = -0.95 + fa * 1.95
        pts = []
        r_steps = [0.0, 0.5, 1.0]
        thick = 0.028
        for pass_sign in (1.0, -1.0):
            seq = r_steps if pass_sign > 0 else list(reversed(r_steps))
            for rs in seq:
                rad_x = 0.14 + 0.16 * rs
                px = sh_r.x - 0.02 - rad_x * cos(ang_y * 0.45)
                py = sh_r.y + 0.23 * sin(ang_y) * (0.78 + 0.22 * rs)
                pz = sh_r.z + 0.168 - 0.135 * rs - 0.038 * abs(sin(ang_y)) + (thick * 0.5) * pass_sign
                pts.append(Vector((px, py, pz)))
        c_rows.append((pts, blend_w("clavicle_r", "upper_arm_r", 0.40)))
    iron.loft(c_rows, cap_start=True, cap_end=True, flat=True)

    # 9. Heavy Rusted Mooring-Cleat Belt Buckle on front waist
    buckle_c = Vector((0.04, 0.38, 1.24))
    iron.tube(
        [buckle_c + Vector((-0.15, -0.02, 0.0)), buckle_c + Vector((0.0, 0.03, 0.0)), buckle_c + Vector((0.15, -0.02, 0.0))],
        [(0.034, 0.030), (0.052, 0.044), (0.034, 0.030)],
        "pelvis",
        sides=6,
        hint=Vector((0.0, 0.0, 1.0)),
        flat=True,
    )


def build_barnacle_clusters(barnacle: PartBuilder,
                            dorsal_colonies: list[tuple[Vector, Vector, str, float, float, int]]) -> None:
    """Dense fused multi-tiered volcanic barnacle reef colonies crowning the hunchback,
    erupting through the tightly-seated left ship-hull pauldron, crusting the left
    forearm and knees."""
    rng = random.Random(SEED + 505)

    # 1. Dense fused dorsal hunchback colonies (shared calcified mound + tightly packed cones!)
    for idx, (pos, nrm, bone, base_r, height, n_kids) in enumerate(dorsal_colonies):
        n = nrm.normalized()
        u, v = frame_basis(n)
        # Calcified crusty reef cushion base fusing the colony tightly into the flesh!
        q = Vector((0.0, 0.0, 1.0)).rotation_difference(n)
        barnacle.ellipsoid(pos - n * 0.015, (base_r * 1.95, base_r * 1.85, base_r * 0.55), bone, segs=7, rings=3, rot=q)

        # Mother volcano cone
        h_eff = height
        if pos.z + h_eff * n.z > 2.555:
            h_eff = max(0.065, (2.555 - pos.z) / max(0.25, n.z))
        barnacle.barnacle_volcano(pos, n, base_r, h_eff, bone, sides=6, salt=10.0 + idx * 3.1)

        # Tightly fused ring of overlapping medium & baby volcanic cones around the mother!
        for ki in range(n_kids):
            ang = tau * (ki + rng.uniform(-0.18, 0.18)) / n_kids + idx * 0.8
            dist = base_r * rng.uniform(0.68, 1.08)
            off = (u * cos(ang) + v * sin(ang)) * dist
            kn = (n + (u * cos(ang) + v * sin(ang)) * rng.uniform(0.22, 0.42)).normalized()
            kr = base_r * rng.uniform(0.46, 0.68)
            kh = h_eff * rng.uniform(0.48, 0.72)
            kpos = pos + off - n * 0.022
            if kpos.z + kh * kn.z > 2.555:
                kh = max(0.045, (2.555 - kpos.z) / max(0.25, kn.z))
            barnacle.barnacle_volcano(kpos, kn, kr, kh, bone, sides=5, salt=50.0 + idx * 9 + ki)

    # 2. Dense fused barnacle colony erupting over the tightly-seated Left Ship-Hull Pauldron!
    sh_l = Vector(JOINTS["upper_arm_l"][0])
    pauldron_clusters = [
        (0.16, -0.02, 0.072, 0.125),
        (0.28, 0.09, 0.056, 0.095),
        (0.32, -0.11, 0.060, 0.102),
        (0.48, 0.03, 0.066, 0.112),
        (0.62, -0.08, 0.052, 0.085),
        (0.22, 0.05, 0.042, 0.068),
        (0.56, 0.12, 0.044, 0.074),
        (0.76, 0.00, 0.048, 0.078),
    ]
    for ci, (fa, y_off, br, bh) in enumerate(pauldron_clusters):
        ang_z = -0.22 + fa * 1.62
        nrm = Vector((sin(ang_z), y_off * 1.6, cos(ang_z))).normalized()
        pos = Vector((sh_l.x + 0.038 + 0.228 * sin(ang_z), sh_l.y + y_off, sh_l.z - 0.005 + 0.228 * cos(ang_z)))
        w = blend_w("clavicle_l", "upper_arm_l", smoothstep(0.28, 0.85, fa))
        barnacle.barnacle_volcano(pos, nrm, br, bh, w, sides=5, salt=120.0 + ci * 4.3)

    # 3. Left Forearm Barnacle Gauntlet (tightly clustered fused shells along outer ulna!)
    el_l = Vector(JOINTS["lower_arm_l"][0])
    wr_l = Vector(JOINTS["hand_l"][0])
    for ci in range(6):
        f = 0.18 + 0.11 * ci
        c = el_l.lerp(wr_l, f)
        ang = -0.18 + (ci % 3 - 1) * 0.32
        nrm = Vector((cos(ang), sin(ang) * 0.55 - 0.15, 0.12)).normalized()
        pos = c + nrm * 0.145
        br = 0.052 - 0.004 * ci
        bh = 0.082 - 0.006 * ci
        barnacle.barnacle_volcano(pos, nrm, br, bh, "lower_arm_l", sides=5, salt=170.0 + ci * 2.9)

    # 4. Asymmetric Knee & Right Shin Barnacle Cluster
    knee_l = Vector(JOINTS["shin_l"][0])
    barnacle.barnacle_volcano(
        knee_l + Vector((0.14, 0.09, 0.02)), Vector((0.72, 0.58, 0.22)),
        0.050, 0.078, blend_w("thigh_l", "shin_l", 0.55), sides=5, salt=211.0,
    )
    barnacle.barnacle_volcano(
        knee_l + Vector((0.13, 0.02, -0.05)), Vector((0.86, 0.32, 0.08)),
        0.036, 0.056, "shin_l", sides=5, salt=212.0,
    )
    knee_r = Vector(JOINTS["shin_r"][0])
    ankle_r = Vector(JOINTS["foot_r"][0])
    barnacle.barnacle_volcano(
        knee_r.lerp(ankle_r, 0.36) + Vector((-0.14, 0.05, 0.0)), Vector((-0.85, 0.45, 0.12)),
        0.044, 0.068, "shin_r", sides=5, salt=221.0,
    )


def build_cloth_and_kelp(cloth: PartBuilder) -> None:
    """Heavy twisted mooring-rope belt with hanging knotted rope tails, wildly tattered
    asymmetric layered waterlogged sailcloth waist rags, and draped kelp fronds
    clinging organically to the hip & pauldron."""
    # 1. Two thick coiled mooring-rope loops around the waist
    for li, (z_base, tilt, rad_x, rad_y, r_wire) in enumerate((
        (1.26, 0.06, 0.425, 0.375, 0.044),
        (1.19, -0.05, 0.420, 0.370, 0.038),
    )):
        pts = []
        n_r = 18
        for i in range(n_r + 1):
            ang = tau * i / n_r
            ca, sa = cos(ang), sin(ang)
            px = rad_x * ca
            py = -0.02 + rad_y * sa
            pz = z_base + tilt * ca + 0.016 * sin(ang * 5.0 + li)
            pts.append(Vector((px, py, pz)))
        cloth.tube(pts, [r_wire] * len(pts), blend_w("pelvis", "spine_01", 0.25 if li == 0 else 0.05),
                   sides=6, hint=Vector((0.0, 0.0, 1.0)), cap_start=False, cap_end=False, wobble=0.07, salt=300.0 + li)

    # Heavy dangling knotted rope tail on left front hip
    cloth.tube(
        [Vector((0.26, 0.33, 1.22)), Vector((0.30, 0.37, 1.02)), Vector((0.28, 0.38, 0.80)), Vector((0.31, 0.37, 0.64))],
        [0.036, 0.032, 0.030, 0.022],
        blend_w("pelvis", "thigh_l", 0.35),
        sides=5,
        wobble=0.08,
        salt=308.0,
    )

    # 2. Wildly tattered, asymmetric overlapping waterlogged sailcloth strips (6 layered strips!)
    strips = [
        # (ang_start, ang_end, top_z, bot_z, rad_top, rad_bot, bone_hint, salt)
        (pi * 0.36, pi * 0.68, 1.24, 0.40, 0.395, 0.445, "front", 311.0),  # long central tattered banner
        (pi * 0.14, pi * 0.42, 1.23, 0.56, 0.408, 0.468, "left", 315.0),   # overlapping front-left flap
        (pi * 0.62, pi * 0.88, 1.23, 0.52, 0.408, 0.468, "right", 319.0),  # overlapping front-right flap
        (pi * 1.18, pi * 1.82, 1.24, 0.44, 0.368, 0.435, "back", 323.0),   # broad ragged back apron
        (-pi * 0.24, pi * 0.20, 1.22, 0.58, 0.422, 0.488, "left", 327.0),  # outer left hip rag
        (pi * 0.80, pi * 1.24, 1.22, 0.60, 0.422, 0.488, "right", 331.0),  # outer right hip rag
    ]
    for a0, a1, tz, bz, rt, rb, ptag, salt in strips:
        n_u = 6
        n_v = 6
        thick = 0.017
        rows = []
        for vi in range(n_v):
            fv = vi / (n_v - 1)
            pts = []
            for pass_sign in (1.0, -1.0):
                u_seq = range(n_u) if pass_sign > 0 else range(n_u - 1, -1, -1)
                for ui in u_seq:
                    fu = ui / (n_u - 1)
                    ang = a0 + (a1 - a0) * fu
                    ca, sa = cos(ang), sin(ang)
                    # Deep organic pressed folds + asymmetric diagonal slash & jagged hem teeth!
                    fold = 0.036 * sin(fu * pi * 4.5 + salt) * fv
                    diag_cut = (0.14 * fu if int(salt) % 2 == 0 else 0.14 * (1.0 - fu)) * (fv ** 1.3)
                    jag = (0.16 * abs(sin(fu * pi * 3.8 + salt)) + 0.08 * hash01(ui * 5.7 + salt)) * (fv ** 1.7)
                    r_here = rt + (rb - rt) * fv + fold + (thick * 0.5) * pass_sign
                    px = r_here * ca * 1.06
                    py = -0.02 + r_here * sa * 0.94
                    pz = tz + (bz - tz) * fv + diag_cut + jag
                    pts.append(Vector((px, py, pz)))
            if ptag == "left":
                w = blend_w("pelvis", "thigh_l", smoothstep(0.15, 0.85, fv) * 0.78)
            elif ptag == "right":
                w = blend_w("pelvis", "thigh_r", smoothstep(0.15, 0.85, fv) * 0.78)
            else:
                th_w = smoothstep(0.30, 0.95, fv) * 0.24
                w = {"pelvis": 1.0 - 2.0 * th_w, "thigh_l": th_w, "thigh_r": th_w}
            rows.append((pts, w))
        cloth.loft(rows, cap_start=True, cap_end=True)

    # 3. Draped broad waterlogged kelp fronds clinging organically against the hip & pauldron!
    kelp_paths = [
        # Draped snugly across the lower edge of the left hip rope belt (zero floating!)
        ([Vector((0.36, 0.26, 1.25)), Vector((0.40, 0.28, 1.02)), Vector((0.43, 0.27, 0.80)), Vector((0.42, 0.25, 0.58))],
         blend_w("pelvis", "thigh_l", 0.55)),
        ([Vector((-0.34, 0.26, 1.24)), Vector((-0.38, 0.29, 1.02)), Vector((-0.40, 0.28, 0.80)), Vector((-0.39, 0.25, 0.62))],
         blend_w("pelvis", "thigh_r", 0.55)),
        ([Vector((0.18, -0.35, 1.24)), Vector((0.20, -0.38, 1.00)), Vector((0.22, -0.40, 0.78)), Vector((0.20, -0.41, 0.58))],
         "pelvis"),
    ]
    for k_pts, w in kelp_paths:
        cloth.tube(k_pts, [(0.048, 0.011), (0.044, 0.010), (0.032, 0.008), (0.010, 0.005)],
                   w, sides=4, hint=Vector((0.0, 1.0, 0.0)))


def make_placeholder_material(name: str) -> bpy.types.Material:
    return bpy.data.materials.new(name)


def build_geometry() -> tuple[bpy.types.Object, float]:
    parts = {m: PartBuilder(m) for m in MAT_ORDER}
    dorsal_colonies = build_torso_and_neck(parts[MAT_HIDE], parts[MAT_EYE])
    build_head_and_face(parts[MAT_HIDE], parts[MAT_BARNACLE], parts[MAT_EYE])
    build_arms_and_hands(parts[MAT_HIDE])
    build_legs_and_feet(parts[MAT_HIDE])
    build_iron_anchor_and_armor(parts[MAT_IRON], parts[MAT_BARNACLE])
    build_barnacle_clusters(parts[MAT_BARNACLE], dorsal_colonies)
    build_cloth_and_kelp(parts[MAT_CLOTH])

    objs = []
    for m_name in MAT_ORDER:
        mat = make_placeholder_material(m_name)
        objs.append(parts[m_name].to_object(mat))

    bpy.ops.object.select_all(action="DESELECT")
    target = objs[0]
    for obj in objs:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    mesh_obj = bpy.context.object
    mesh_obj.name = NAME + "Mesh"
    mesh_obj.data.name = NAME + "Mesh"

    tri = mesh_obj.modifiers.new("Triangulate", "TRIANGULATE")
    tri.quad_method = "BEAUTY"
    bpy.ops.object.modifier_apply(modifier=tri.name)

    set_active(mesh_obj)
    bpy.ops.object.vertex_group_limit_total(limit=4)
    bpy.ops.object.vertex_group_normalize_all(lock_active=False)

    shoulder_h = max(v.co.z for v in mesh_obj.data.vertices if abs(v.co.x) < 0.65 and -0.25 < v.co.y < 0.35)
    tris = len(mesh_obj.data.polygons)
    print(f"ANCHOR_BRUTE_MESH vertices={len(mesh_obj.data.vertices)} triangles={tris} peak_z={shoulder_h:.3f}")
    return mesh_obj, float(shoulder_h)


# ---------------------------------------------------------------------------
# Armature


def build_armature() -> bpy.types.Object:
    arm = bpy.data.armatures.new(NAME + "Armature")
    rig = bpy.data.objects.new(NAME + "Armature", arm)
    bpy.context.collection.objects.link(rig)
    set_active(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones
    for name in ["root", *DEFORM_BONES]:
        bone = eb.new(name)
        if name == "root":
            bone.head = (0.0, 0.0, 0.0)
            bone.tail = (0.0, 0.0, 0.22)
            bone.use_deform = False
        else:
            head, tail = JOINTS[name]
            bone.head = head
            bone.tail = tail
            parent, connect = PARENTS[name]
            if parent:
                bone.parent = eb[parent]
                bone.use_connect = connect
            bone.use_deform = True
        bone.roll = 0.0
    bpy.ops.object.mode_set(mode="OBJECT")
    arm.display_type = "STICK"
    return rig


def skin_to_rig(mesh_obj: bpy.types.Object, rig: bpy.types.Object) -> None:
    set_active(mesh_obj)
    mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    mesh_obj.parent = rig
    mesh_obj.matrix_parent_inverse = Matrix.Identity(4)


# ---------------------------------------------------------------------------
# 1024x1024 Rest-Space Procedural PBR Baking with Geometric Cavity/Curvature AO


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
    e0 = edges[0::2]
    e1 = edges[1::2]
    np.add.at(nbr_sum, e0, coords[e1])
    np.add.at(nbr_sum, e1, coords[e0])
    np.add.at(nbr_cnt, e0, 1.0)
    np.add.at(nbr_cnt, e1, 1.0)

    mean_nbr = nbr_sum / np.maximum(nbr_cnt[:, None], 1.0)
    lap = coords - mean_nbr
    curv = np.einsum("ij,ij->i", lap, norms)
    scale = max(float(np.percentile(np.abs(curv), 92)), 1e-4)
    curv = np.clip(curv / scale, -1.0, 1.0).astype(np.float32)
    return norms, curv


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
        bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.015)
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
        flat = ((iy + ymin) * size + (ix + xmin)).astype(np.int64)
        flats.append(flat)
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


def voronoi_3d(p: np.ndarray, freq: float, seed: int) -> tuple[np.ndarray, np.ndarray]:
    q = p * np.float32(freq)
    base = np.floor(q).astype(np.int32)
    f1 = np.full(len(q), 9.0, dtype=np.float32)
    f2 = np.full(len(q), 9.0, dtype=np.float32)
    lut = np.random.default_rng(seed).uniform(0.12, 0.88, (4096, 3)).astype(np.float32)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            for oz in (-1, 0, 1):
                cx = base[:, 0] + ox
                cy = base[:, 1] + oy
                cz = base[:, 2] + oz
                h = ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & 4095
                dx = q[:, 0] - cx - lut[h, 0]
                dy = q[:, 1] - cy - lut[h, 1]
                dz = q[:, 2] - cz - lut[h, 2]
                d = dx * dx + dy * dy + dz * dz
                f2 = np.minimum(f2, np.maximum(f1, d))
                f1 = np.minimum(f1, d)
    s1 = np.sqrt(f1)
    s2 = np.sqrt(f2)
    return s1, s2 - s1


def mix_rgb(a: tuple[float, float, float], b: tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    t = np.clip(t, 0.0, 1.0)[..., None]
    ca = np.array(a, dtype=np.float32)
    cb = np.array(b, dtype=np.float32)
    return ca + (cb - ca) * t


def sample_surface(mat_name: str, p: np.ndarray, nrm: np.ndarray, curv: np.ndarray) -> dict[str, np.ndarray | None]:
    tab = field._table(SEED + hash(mat_name) % 997)
    sm = field._smoothstep
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    nz = nrm[:, 2]
    cavity = sm(0.06, -0.72, curv)
    ridge = sm(0.12, 0.85, curv)

    broad = field._fbm3(p, (2.8, 2.8, 2.8), SEED + 11, tab, 3)
    med = field._fbm3(p, (12.0, 12.0, 12.0), SEED + 29, tab, 3)
    fine = field._fbm3(p, (48.0, 48.0, 48.0), SEED + 47, tab, 2)
    micro = field._value3(p, (165.0, 165.0, 165.0), SEED + 71, tab)

    if mat_name == MAT_HIDE:
        # Gritty dark-fantasy drowned abyssal slate-grey flesh, bruised navy-indigo
        # crevices, dark drowned veins, organic dried salt crust (NO polka dots, NO glossy plastic!)
        q_w = p.copy()
        q_w[:, 2] += 0.06 * (broad - 0.5)
        wrinkle = field._ridged(field._fbm3(q_w, (6.5, 6.5, 20.0), SEED + 83, tab, 3))
        veins = sm(0.84, 0.96, field._ridged(field._fbm3(q_w, (9.5, 9.5, 9.5), SEED + 91, tab, 3)))
        drip = field._fbm3(p, (22.0, 22.0, 3.8), SEED + 97, tab, 2)
        pores = field._value3(p, (140.0, 140.0, 140.0), SEED + 109, tab)

        # Deeper, moodier abyssal slate-grey flesh tones
        col = mix_rgb((0.11, 0.145, 0.175), (0.23, 0.275, 0.295), 0.52 * broad + 0.48 * med)
        # Bruised navy-purple lows in deep folds, armpits, gut underside, and eye sockets!
        eye_socket_dark = sm(0.14, 0.04, np.sqrt((np.abs(x) - 0.075) ** 2 + (y - 0.55) ** 2 + (z - 2.20) ** 2))
        bruise = np.clip(0.68 * cavity + 0.42 * sm(0.20, -0.58, nz) + 0.30 * sm(0.58, 0.22, wrinkle) + 0.85 * eye_socket_dark, 0.0, 1.0)
        col = col * (1.0 - 0.68 * bruise[:, None]) + np.array((0.04, 0.06, 0.10), np.float32) * (0.68 * bruise[:, None])
        # Dark blue-violet drowned veins
        col = col * (1.0 - 0.35 * veins[:, None]) + np.array((0.06, 0.08, 0.13), np.float32) * (0.35 * veins[:, None])
        # Subtle bloated corpse-pale highlight on top muscles
        highlight = sm(0.20, 0.88, nz) * (0.45 + 0.55 * ridge)
        col = col * (1.0 - 0.22 * highlight[:, None]) + np.array((0.34, 0.39, 0.40), np.float32) * (0.22 * highlight[:, None])
        # Organic dried sea-salt crust using domain-warped ridged fBm (veiny tidal salt lines!)
        salt_field = field._fbm3(q_w, (7.0, 7.0, 14.0), SEED + 127, tab, 3) * 0.65 + fine * 0.35
        salt_mask = (sm(0.54, 0.86, nz + 0.18 * (broad - 0.5)) * sm(0.58, 0.78, salt_field)
                     + 0.48 * sm(0.55, 0.08, z) * sm(0.55, 0.76, salt_field))
        salt_mask = np.clip(salt_mask * 0.62, 0.0, 0.58)
        col = col * (1.0 - salt_mask[:, None]) + np.array((0.50, 0.53, 0.50), np.float32) * salt_mask[:, None]
        # Dark grime on soles/ankles & mouth interior
        tide_wet = sm(0.38, 0.03, z)
        col *= np.clip(1.0 - 0.34 * tide_wet + 0.12 * (micro - 0.5), 0.18, 1.15)[:, None]

        height = np.clip(0.48 + 0.24 * (wrinkle - 0.5) + 0.18 * (med - 0.5)
                         + 0.10 * veins + 0.10 * (drip - 0.5) + 0.09 * (pores - 0.5)
                         + 0.12 * salt_mask - 0.22 * cavity, 0.0, 1.0)
        # Balanced wet-flesh roughness (0.44..0.82) — glistening wet streaks, NEVER shiny blue plastic!
        rough = np.clip(0.52 + 0.22 * cavity + 0.28 * salt_mask - 0.14 * sm(0.55, 0.82, drip)
                        - 0.12 * tide_wet + 0.08 * (micro - 0.5), 0.38, 0.88)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    if mat_name == MAT_BARNACLE:
        # Porous calcified cream-ochre barnacle cones with dark sea-algae craters & weathered base
        f1, edge = voronoi_3d(p, 28.0, SEED + 211)
        flutes = 0.5 + 0.5 * np.cos(np.arctan2(y, x) * 32.0 + z * 45.0 + 4.0 * med)
        pores = sm(0.66, 0.96, field._value3(p, (145.0, 145.0, 145.0), SEED + 223, tab))
        shell_bands = 0.5 + 0.5 * np.sin((x + y + z) * 95.0 + 5.5 * med)

        col = mix_rgb((0.40, 0.36, 0.26), (0.76, 0.72, 0.60), 0.45 * broad + 0.30 * ridge + 0.25 * shell_bands)
        crest = np.clip(ridge * 0.75 + 0.32 * flutes * sm(0.3, 0.8, nz), 0.0, 1.0)
        col = col * (1.0 - 0.35 * crest[:, None]) + np.array((0.86, 0.83, 0.72), np.float32) * (0.35 * crest[:, None])
        # Dark sea-moss/algae deep inside hollow barnacle craters & base seams
        algae = np.clip(0.88 * cavity + 0.38 * sm(0.35, 0.05, edge) * sm(0.38, 0.72, broad), 0.0, 1.0)
        col = col * (1.0 - 0.76 * algae[:, None]) + np.array((0.10, 0.14, 0.10), np.float32) * (0.76 * algae[:, None])
        col *= (1.0 - 0.34 * pores + 0.08 * (micro - 0.5))[:, None]

        height = np.clip(0.50 + 0.22 * (flutes - 0.5) + 0.14 * (shell_bands - 0.5)
                         + 0.16 * (f1 - 0.5) - 0.26 * pores - 0.20 * cavity, 0.0, 1.0)
        rough = np.clip(0.70 + 0.18 * (1.0 - ridge) - 0.12 * cavity + 0.12 * pores, 0.54, 0.94)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    if mat_name == MAT_IRON:
        # Heavily corroded forged cast-iron, Voronoi pitted sea-rust, rich verdigris oxidation!
        pit_d, _pit_edge = voronoi_3d(p, 22.0, SEED + 313)
        pit_small, _ = voronoi_3d(p, 65.0, SEED + 331)
        hammer = field._ridged(field._fbm3(p, (20.0, 20.0, 20.0), SEED + 347, tab, 3))
        streak = field._fbm3(p, (24.0, 24.0, 4.5), SEED + 353, tab, 2)

        rust_raw = 0.48 * broad + 0.30 * med + 0.25 * streak + 0.40 * cavity - 0.42 * ridge
        rust = sm(0.42, 0.72, rust_raw)
        verd_raw = 0.52 * field._fbm3(p, (5.2, 5.2, 3.0), SEED + 367, tab, 2) + 0.32 * streak + 0.36 * cavity - 0.30 * ridge
        verdigris = sm(0.52, 0.76, verd_raw) * (1.0 - 0.42 * rust)

        iron_col = mix_rgb((0.10, 0.115, 0.135), (0.30, 0.33, 0.36), np.clip(0.35 * hammer + 0.65 * ridge, 0.0, 1.0))
        rust_col = mix_rgb((0.28, 0.12, 0.05), (0.56, 0.24, 0.08), 0.55 * fine + 0.45 * pit_d)
        verd_col = mix_rgb((0.14, 0.35, 0.29), (0.28, 0.56, 0.48), 0.50 * med + 0.50 * fine)

        col = iron_col * (1.0 - rust[:, None]) + rust_col * rust[:, None]
        col = col * (1.0 - verdigris[:, None]) + verd_col * verdigris[:, None]
        pitting = sm(0.34, 0.10, pit_d) * 0.6 + sm(0.30, 0.08, pit_small) * 0.4
        col *= np.clip(1.0 - 0.42 * cavity - 0.28 * pitting + 0.10 * (micro - 0.5), 0.16, 1.22)[:, None]

        height = np.clip(0.54 + 0.16 * (hammer - 0.5) + 0.16 * (med - 0.5) * rust
                         - 0.32 * pitting - 0.14 * cavity + 0.06 * (micro - 0.5), 0.0, 1.0)
        corrode = np.clip(rust + verdigris, 0.0, 1.0)
        metallic = np.clip(0.86 - 0.76 * corrode + 0.10 * ridge - 0.18 * pitting, 0.05, 0.94)
        rough = np.clip(0.34 + 0.52 * corrode + 0.16 * pitting - 0.12 * ridge + 0.06 * (micro - 0.5), 0.26, 0.94)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    if mat_name == MAT_CLOTH:
        # Gritty waterlogged dark kelp-green / sea-stained brown tattered sailcloth & braided rope
        # Fine domain-warped canvas threads (~1.6 mm pitch — never looks like a coarse checkerboard!)
        q_c = p + 0.012 * (med[:, None] - 0.5)
        warp = 0.5 + 0.5 * np.sin((q_c[:, 0] * 1.1 + q_c[:, 1] * 0.8) * 620.0 + 3.0 * fine)
        weft = 0.5 + 0.5 * np.sin(q_c[:, 2] * 620.0 + 3.0 * fine)
        weave = 0.55 * np.maximum(warp, weft) + 0.45 * (warp * weft)
        folds = field._fbm3(p, (5.5, 5.5, 2.2), SEED + 419, tab, 3)
        rope_band = sm(1.13, 1.20, z) * sm(1.33, 1.27, z)
        kelp_mask = sm(1.32, 1.48, z)
        stain = field._fbm3(p, (3.8, 3.8, 3.8), SEED + 431, tab, 2)

        sail_col = mix_rgb((0.09, 0.14, 0.11), (0.24, 0.21, 0.15), 0.55 * broad + 0.30 * folds + 0.15 * weave)
        sail_col = sail_col * (1.0 - 0.45 * sm(0.45, 0.78, stain)[:, None]) + np.array((0.07, 0.11, 0.08), np.float32) * (0.45 * sm(0.45, 0.78, stain)[:, None])
        rope_col = mix_rgb((0.22, 0.18, 0.12), (0.42, 0.35, 0.23), 0.45 * weave + 0.55 * fine)
        kelp_col = mix_rgb((0.06, 0.13, 0.08), (0.16, 0.26, 0.14), 0.55 * med + 0.45 * fine)

        col = sail_col * (1.0 - rope_band[:, None]) + rope_col * rope_band[:, None]
        col = col * (1.0 - kelp_mask[:, None]) + kelp_col * kelp_mask[:, None]
        hem_wet = sm(0.76, 0.42, z)
        col *= np.clip(0.85 + 0.35 * (folds - 0.5) - 0.42 * cavity - 0.35 * hem_wet + 0.10 * (weave - 0.5), 0.14, 1.18)[:, None]

        height = np.clip(0.46 + 0.16 * (weave - 0.5) + 0.26 * (folds - 0.5)
                         + 0.12 * (med - 0.5) - 0.18 * cavity, 0.0, 1.0)
        rough = np.clip(0.82 - 0.28 * hem_wet - 0.30 * kelp_mask + 0.12 * (1.0 - weave), 0.42, 0.94)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    # MAT_EYE — eerie cold pale-seafoam bioluminescent eyes + chest gill fissures + maw glow
    is_eye = sm(2.14, 2.18, z)
    core = np.clip(0.55 + 0.45 * fine + 0.30 * ridge, 0.0, 1.0)
    seafoam = mix_rgb((0.10, 0.68, 0.58), (0.72, 1.00, 0.90), core)
    # Eyes glow bright cold seafoam; chest gills & throat glow hauntingly & subtly (~26%!)
    intensity = (0.26 + 0.74 * is_eye) * (0.72 + 0.28 * core)
    emit = np.clip(seafoam * intensity[:, None], 0.0, 1.0)
    albedo = np.clip(seafoam * 0.65, 0.0, 1.0)
    height = np.clip(0.50 + 0.12 * (fine - 0.5), 0.0, 1.0)
    rough = np.full(len(p), 0.18, dtype=np.float32)
    return dict(albedo=albedo, height=height, roughness=rough, metallic=None, emission=emit)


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
    size = pixels.shape[0]
    rgba = np.ones((size, size, 4), dtype=np.float32)
    if pixels.ndim == 2:
        rgba[..., 0] = pixels
        rgba[..., 1] = pixels
        rgba[..., 2] = pixels
    else:
        rgba[..., :3] = pixels
    img = bpy.data.images.new(name, size, size, alpha=False)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    img.file_format = "PNG"
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    img.filepath_raw = str(TEX_DIR / f"{name}.png")
    try:
        img.save()
    except Exception as exc:
        print("TEX_SAVE_SKIP", name, exc)
    return img


def bake_all_materials(mesh_obj: bpy.types.Object) -> None:
    TEX_DIR.mkdir(parents=True, exist_ok=True)
    unwrap_per_material(mesh_obj)
    v_norms, v_curv = compute_vertex_cavity(mesh_obj.data)

    normal_strengths = {
        MAT_HIDE: 2.8,
        MAT_BARNACLE: 3.3,
        MAT_IRON: 3.5,
        MAT_CLOTH: 2.9,
        MAT_EYE: 1.2,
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
        rough = np.full(size * size, 0.7, dtype=np.float32)
        covered = np.zeros(size * size, dtype=bool)
        albedo[flat] = np.clip(sampled["albedo"], 0.0, 1.0)
        height[flat] = np.clip(sampled["height"], 0.0, 1.0)
        rough[flat] = np.clip(sampled["roughness"], 0.04, 0.98)
        covered[flat] = True

        cov2 = covered.reshape(size, size)
        albedo2 = dilate(albedo.reshape(size, size, 3), cov2)
        height2 = dilate(height.reshape(size, size, 1), cov2)[..., 0]
        rough2 = dilate(rough.reshape(size, size, 1), cov2)[..., 0]

        # Normal map row flip: Blender pixels are bottom-up!
        norm2 = np.clip(field.normal_map(height2[::-1], normal_strengths[mat_name])[::-1], 0.0, 1.0)

        img_alb = pack_image(f"{mat_name}_albedo", albedo2, False)
        img_nrm = pack_image(f"{mat_name}_normal", norm2, True)

        met2 = np.zeros((size, size), dtype=np.float32)
        if sampled["metallic"] is not None:
            met = np.zeros(size * size, dtype=np.float32)
            met[flat] = np.clip(sampled["metallic"], 0.0, 1.0)
            met2 = dilate(met.reshape(size, size, 1), cov2)[..., 0]
        orm2 = np.stack((np.ones_like(rough2), rough2, met2), axis=-1)
        img_orm = pack_image(f"{mat_name}_orm", orm2, True)

        img_emi = None
        if sampled["emission"] is not None:
            emi = np.zeros((size * size, 3), dtype=np.float32)
            emi[flat] = np.clip(sampled["emission"], 0.0, 1.0)
            emi2 = dilate(emi.reshape(size, size, 3), cov2)
            img_emi = pack_image(f"{mat_name}_emissive", emi2, False)

        if mat.node_tree is None:
            mat.use_nodes = True
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        for node in list(nodes):
            if node.type != "OUTPUT_MATERIAL":
                nodes.remove(node)
        out = nodes.get("Material Output") or nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.location = (-200, 0)
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Specular IOR Level"].default_value = 0.42 if mat_name == MAT_HIDE else 0.36
        links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

        tex_alb = nodes.new("ShaderNodeTexImage")
        tex_alb.image = img_alb
        tex_alb.location = (-860, 260)
        links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

        tex_nrm = nodes.new("ShaderNodeTexImage")
        tex_nrm.image = img_nrm
        tex_nrm.location = (-860, -240)
        nrm_node = nodes.new("ShaderNodeNormalMap")
        nrm_node.location = (-540, -240)
        nrm_node.inputs["Strength"].default_value = 1.0
        links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
        links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

        tex_orm = nodes.new("ShaderNodeTexImage")
        tex_orm.image = img_orm
        tex_orm.location = (-860, -560)
        sep_orm = nodes.new("ShaderNodeSeparateColor")
        sep_orm.location = (-540, -560)
        links.new(tex_orm.outputs["Color"], sep_orm.inputs["Color"])
        links.new(sep_orm.outputs["Green"], bsdf.inputs["Roughness"])
        if sampled["metallic"] is not None:
            links.new(sep_orm.outputs["Blue"], bsdf.inputs["Metallic"])

        if img_emi is not None:
            tex_emi = nodes.new("ShaderNodeTexImage")
            tex_emi.image = img_emi
            tex_emi.location = (-860, 0)
            links.new(tex_emi.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = 4.6

        print(f"BAKE {mat_name} size={size} covered={int(np.count_nonzero(cov2))}")


# ---------------------------------------------------------------------------
# Pose & Analytic Zero-Skate Leg IK


def reset_pose(rig: bpy.types.Object) -> None:
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.location = (0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)


def world_quat(pitch: float, yaw: float, roll: float) -> Quaternion:
    return (
        Quaternion((0.0, 0.0, 1.0), yaw)
        @ Quaternion((0.0, 1.0, 0.0), roll)
        @ Quaternion((1.0, 0.0, 0.0), pitch)
    )


def set_world_delta(pb: bpy.types.PoseBone, q_world: Quaternion) -> None:
    rest = pb.bone.matrix_local.to_quaternion()
    pb.rotation_quaternion = rest.inverted() @ q_world @ rest


def set_axis_rot(pb: bpy.types.PoseBone, angle: float, axis: Vector = Vector((1.0, 0.0, 0.0))) -> None:
    rest = pb.bone.matrix_local.to_quaternion()
    local_axis = (rest.inverted() @ axis).normalized()
    pb.rotation_quaternion = Quaternion(local_axis, angle)


def set_pelvis_offset(rig: bpy.types.Object, offset: Vector) -> None:
    pb = rig.pose.bones["pelvis"]
    rest = pb.bone.matrix_local.to_quaternion()
    pb.location = rest.inverted() @ offset


def rest_sagittal_angle(bone_name: str) -> float:
    head, tail = JOINTS[bone_name]
    return atan2(tail[1] - head[1], head[2] - tail[2])


def bone_len(bone_name: str) -> float:
    h, t = JOINTS[bone_name]
    return (Vector(t) - Vector(h)).length


def solve_leg_ik(rig: bpy.types.Object, side: str, ankle_goal: Vector,
                 foot_pitch: float, parent_q: Quaternion) -> float:
    th_name, sh_name, ft_name = f"thigh_{side}", f"shin_{side}", f"foot_{side}"
    th_pb = rig.pose.bones[th_name]
    sh_pb = rig.pose.bones[sh_name]
    ft_pb = rig.pose.bones[ft_name]

    hip = th_pb.matrix.translation.copy()
    d = Vector((0.0, ankle_goal.y - hip.y, ankle_goal.z - hip.z))
    l1 = bone_len(th_name)
    l2 = bone_len(sh_name)
    dist = max(0.01, min(d.length, l1 + l2 - 0.004))
    u = d.normalized() if d.length > 1e-6 else Vector((0.0, 0.0, -1.0))
    along = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = sqrt(max(0.0, l1 * l1 - along * along))
    fwd_normal = Vector((0.0, -u.z, u.y))
    knee = hip + u * along + fwd_normal * h

    phi1 = atan2(knee.y - hip.y, hip.z - knee.z)
    phi2 = atan2(ankle_goal.y - knee.y, knee.z - ankle_goal.z)
    r1 = rest_sagittal_angle(th_name)
    r2 = rest_sagittal_angle(sh_name)

    q_th = Quaternion((1.0, 0.0, 0.0), phi1 - r1)
    q_sh = Quaternion((1.0, 0.0, 0.0), phi2 - r2)
    q_ft = Quaternion((1.0, 0.0, 0.0), foot_pitch)

    set_world_delta(th_pb, parent_q.inverted() @ q_th)
    set_world_delta(sh_pb, q_th.inverted() @ q_sh)
    set_world_delta(ft_pb, q_sh.inverted() @ q_ft)

    bpy.context.view_layer.update()
    solved_ankle = ft_pb.matrix.translation
    err_yz = Vector((0.0, solved_ankle.y - ankle_goal.y, solved_ankle.z - ankle_goal.z)).length
    return float(err_yz)


def gait_foot(phase: float, offset: float, stride: float, duty: float, clearance: float) -> tuple[float, float, float, bool]:
    q = (phase - offset) % 1.0
    half = stride * duty * 0.5
    if q < duty:
        t = q / duty
        return half - 2.0 * half * t, 0.0, 0.0, True
    t = (q - duty) / (1.0 - duty)
    ease = smoothstep(0.0, 1.0, t)
    arc = sin(pi * t)
    lift = clearance * (arc ** 1.15)
    pitch = -0.32 * sin(pi * t) * (1.0 - 0.5 * t)
    return -half + 2.0 * half * ease, lift, pitch, False


def mesh_min_z(mesh_obj: bpy.types.Object) -> float:
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh_obj.evaluated_get(dg)
    em = ev.to_mesh()
    co = np.empty(len(em.vertices) * 3, dtype=np.float32)
    em.vertices.foreach_get("co", co)
    min_z = float(co[2::3].min())
    ev.to_mesh_clear()
    return min_z


# ---------------------------------------------------------------------------
# 6 Complete 60 Hz Animations


def base_pose() -> dict:
    return {
        "pelvis_offset": Vector((0.0, 0.0, 0.0)),
        "pelvis_rot": (0.0, 0.0, 0.0),
        "spine_01": (0.0, 0.0, 0.0),
        "spine_02": (0.0, 0.0, 0.0),
        "chest": (0.0, 0.0, 0.0),
        "neck_01": (0.0, 0.0, 0.0),
        "head": (0.0, 0.0, 0.0),
        "jaw_open": 0.0,
        "clavicle_l": (0.0, 0.0, 0.0),
        "upper_arm_l": (0.0, 0.0, 0.0),
        "lower_arm_l": (0.0, 0.0, 0.0),
        "hand_l": (0.0, 0.0, 0.0),
        "clavicle_r": (0.0, 0.0, 0.0),
        "upper_arm_r": (0.0, 0.0, 0.0),
        "lower_arm_r": (0.0, 0.0, 0.0),
        "hand_r": (0.0, 0.0, 0.0),
        "anchor": (0.0, 0.0, 0.0),
        "feet": {"l": (0.0, 0.0, 0.0, True), "r": (0.0, 0.0, 0.0, True)},
        "solve_feet": True,
        "leg_fold": None,
    }


def pose_idle(t: float) -> dict:
    """Heavy wheezing hunched breath, massive anchor skimming cleanly right above
    the stones (never clipping!), head slowly scanning."""
    p = (t / DURATIONS["idle"]) % 1.0
    b = sin(tau * p)
    b2 = sin(2.0 * tau * p)
    c = cos(tau * p)
    v = base_pose()
    v.update({
        "pelvis_offset": Vector((0.015 * b, 0.0, -0.025 + 0.018 * b)),
        "pelvis_rot": (-0.03 + 0.018 * b, 0.025 * c, 0.018 * b),
        "spine_01": (-0.02 + 0.024 * b, 0.012 * c, 0.010 * b),
        "spine_02": (-0.03 + 0.032 * b, 0.018 * c, 0.012 * b),
        "chest": (-0.03 + 0.038 * b, 0.022 * c, 0.014 * b),
        "neck_01": (0.03 - 0.028 * b, 0.05 * b, 0.0),
        "head": (0.04 - 0.032 * b + 0.015 * b2, 0.14 * b, 0.045 * c),
        "jaw_open": 0.10 + 0.07 * (0.5 - 0.5 * c),
        "clavicle_l": (0.0, 0.0, -0.03 - 0.035 * b),
        "upper_arm_l": (0.08 + 0.04 * b, 0.05, -0.10 - 0.03 * b),
        "lower_arm_l": (0.28 + 0.05 * b, 0.0, 0.0),
        "hand_l": (0.08, 0.0, 0.0),
        "clavicle_r": (0.0, 0.0, 0.05 + 0.035 * b),
        "upper_arm_r": (-0.04 - 0.03 * b, -0.04, 0.08 + 0.02 * b),
        "lower_arm_r": (0.12 + 0.04 * b, 0.0, 0.0),
        "hand_r": (-0.04, 0.0, 0.0),
        # Lower anchor fluke hovers menacingly at z ~ 0.08..0.14 m above the wet stones!
        "anchor": (-0.22 - 0.025 * b, 0.02 * c, 0.03 * b),
    })
    return v


def pose_walk(t: float) -> dict:
    """Lumbering weighty giant stride: right arm swings low dragging heavy iron
    anchor cleanly along above the stones, shoulders counter-rolling."""
    dur = DURATIONS["walk"]
    g = GAITS["walk"]
    p = (t / dur) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "pelvis_offset": Vector((0.042 * step_c, 0.01, -0.125 + 0.038 * dbl)),
        "pelvis_rot": (-0.09 + 0.025 * dbl, -0.14 * step, 0.085 * step),
        "spine_01": (-0.04, 0.05 * step, -0.035 * step),
        "spine_02": (-0.05, 0.08 * step, -0.045 * step),
        "chest": (-0.05, 0.12 * step, -0.055 * step),
        "neck_01": (0.06, -0.05 * step, 0.02 * step),
        "head": (0.08, -0.07 * step, 0.02 * step),
        "jaw_open": 0.14 + 0.04 * max(0.0, dbl),
        "clavicle_l": (0.0, 0.06 * step, -0.05),
        "upper_arm_l": (0.14 - 0.34 * step, 0.04, -0.14),
        "lower_arm_l": (0.34 + 0.14 * max(0.0, -step), 0.0, 0.0),
        "hand_l": (0.08, 0.0, 0.0),
        "clavicle_r": (0.0, -0.04 * step, 0.08),
        "upper_arm_r": (-0.06 + 0.16 * step, -0.06, 0.12),
        "lower_arm_r": (0.14 + 0.06 * step_c, 0.0, 0.0),
        "hand_r": (-0.02, 0.0, 0.0),
        "anchor": (-0.14 - 0.04 * step_c, -0.05 * step, 0.06 * step),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, g["stride"], g["duty"], g["clearance"])
    return v


def pose_run(t: float) -> dict:
    """Brutal forward-leaning charging trot: anchor hauled back & high clear of ground."""
    dur = DURATIONS["run"]
    g = GAITS["run"]
    p = (t / dur) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "pelvis_offset": Vector((0.036 * step_c, 0.04, -0.190 + 0.052 * dbl)),
        "pelvis_rot": (-0.20 + 0.035 * dbl, -0.18 * step, 0.095 * step),
        "spine_01": (-0.08, 0.06 * step, -0.04 * step),
        "spine_02": (-0.10, 0.10 * step, -0.05 * step),
        "chest": (-0.10, 0.14 * step, -0.06 * step),
        "neck_01": (0.14, -0.06 * step, 0.0),
        "head": (0.18, -0.08 * step, 0.03 * step),
        "jaw_open": 0.34 + 0.08 * (0.5 + 0.5 * dbl),
        "clavicle_l": (0.04, 0.10 * step, -0.08),
        "upper_arm_l": (0.35 - 0.58 * step, 0.08, -0.22),
        "lower_arm_l": (0.85 + 0.25 * (-step), 0.0, 0.0),
        "hand_l": (0.15, 0.0, 0.0),
        "clavicle_r": (-0.06, -0.12, 0.16),
        "upper_arm_r": (-0.42 + 0.20 * step, -0.18, 0.42),
        "lower_arm_r": (0.58 + 0.12 * step_c, 0.0, 0.0),
        "hand_r": (0.12, 0.0, 0.0),
        "anchor": (0.42 + 0.08 * dbl, -0.22, -0.24),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, g["stride"], g["duty"], g["clearance"])
    return v


def pose_attack(t: float) -> dict:
    """Iconic Overhead Anchor Slam (1.60 s, impact at 0.85 s / frame 51).
    0.00..0.68 s: Wide brace + colossal two-handed overhead heave skyward!
    0.68..0.74 s: Dramatic apex pause with 2.45 m iron anchor towering over the head!
    0.74..0.85 s: Cataclysmic downward slam straight into the stones center-front!
    0.85..1.05 s: Shockwave recoil & heavy wedge hold.
    1.05..1.60 s: Heavy drag recovery back to ready carry.
    """
    heave = keyed(t, [
        (0.00, 0.0), (0.18, 0.24), (0.48, 0.84), (0.68, 1.00), (0.74, 1.00),
        (0.81, 0.25), (0.85, 0.0), (1.60, 0.0),
    ])
    slam = keyed(t, [
        (0.00, 0.0), (0.72, 0.0), (0.79, 0.38), (0.85, 1.00),
        (0.92, 0.96), (1.04, 0.88), (1.28, 0.42), (1.48, 0.12), (1.60, 0.0),
    ])
    shudder = keyed(t, [
        (0.00, 0.0), (0.84, 0.0), (0.88, 1.0), (0.93, -0.35), (0.99, 0.15), (1.06, 0.0), (1.60, 0.0),
    ])
    brace = keyed(t, [
        (0.00, 0.0), (0.20, 1.0), (0.85, 1.0), (1.15, 0.85), (1.46, 0.15), (1.60, 0.0),
    ])
    step_lift_l = keyed(t, [(0.00, 0.0), (0.08, 0.10), (0.18, 0.0), (1.32, 0.0), (1.44, 0.09), (1.56, 0.0)])

    foot_l_y = 0.24 * brace
    foot_r_y = -0.20 * brace

    v = base_pose()
    v.update({
        "pelvis_offset": Vector((
            -0.04 * heave + 0.04 * slam,
            -0.08 * heave + 0.20 * slam,
            -0.04 * brace + 0.06 * heave - 0.22 * slam + 0.025 * shudder,
        )),
        "pelvis_rot": (
            0.16 * heave - 0.30 * slam,
            -0.20 * heave + 0.18 * slam,
            -0.06 * heave + 0.05 * slam,
        ),
        "spine_01": (0.14 * heave - 0.16 * slam, -0.08 * heave + 0.08 * slam, 0.0),
        "spine_02": (0.18 * heave - 0.18 * slam, -0.10 * heave + 0.10 * slam, 0.0),
        "chest": (0.22 * heave - 0.20 * slam + 0.05 * shudder, -0.12 * heave + 0.14 * slam, 0.0),
        "neck_01": (-0.12 * heave + 0.12 * slam, 0.10 * heave - 0.08 * slam, 0.0),
        "head": (-0.18 * heave + 0.18 * slam - 0.08 * shudder, 0.14 * heave - 0.10 * slam, 0.05 * slam),
        "jaw_open": 0.12 + 0.68 * heave + 0.22 * slam * (1.0 - 0.5 * max(0.0, shudder)),
        # Left arm reaches high overhead & INWARD (+roll = inward for +X left arm!) to haul/brace!
        # Remember pelvis+spine+chest already arch back +0.70 rad, so arm pitch ~1.95 reaches STRAIGHT OVERHEAD!
        "clavicle_l": (0.14 * heave - 0.10 * slam, -0.16 * heave + 0.12 * slam, 0.22 * heave - 0.14 * slam),
        "upper_arm_l": (1.88 * heave + 0.78 * slam, -0.32 * heave - 0.25 * slam, 0.34 * heave - 0.22 * slam),
        "lower_arm_l": (0.42 * heave + 0.45 * slam + 0.10 * shudder, 0.0, 0.0),
        "hand_l": (0.16 * heave, 0.0, 0.0),
        # Right arm hoists STRAIGHT OVERHEAD (~2.80 rad total world pitch!), then slams straight center-front!
        "clavicle_r": (0.18 * heave - 0.18 * slam, 0.14 * heave - 0.16 * slam, -0.20 * heave + 0.16 * slam),
        "upper_arm_r": (2.02 * heave + 0.82 * slam - 0.08 * shudder, 0.22 * heave + 0.46 * slam, -0.24 * heave - 0.10 * slam),
        "lower_arm_r": (0.34 * heave + 0.18 * slam + 0.08 * shudder, 0.0, 0.0),
        "hand_r": (0.10 * heave - 0.10 * slam, 0.0, 0.0),
        # At apex (heave=1), anchor towers SKYWARD directly over the brute's head (z ~ 4.2 m)!
        # At impact (slam=1), anchor drives down hard right into the stones center-front!
        "anchor": (-0.68 * heave - 0.88 * slam + 0.06 * shudder, 0.14 * heave + 0.22 * slam, 0.10 * heave - 0.12 * slam),
    })
    v["feet"]["l"] = (foot_l_y, step_lift_l, 0.0, step_lift_l <= 0.001)
    v["feet"]["r"] = (foot_r_y, 0.0, 0.0, True)
    return v


def pose_hit(t: float) -> dict:
    """Heavy flinch recoil rocking upper torso back (0.45 s)."""
    kick = keyed(t, [(0.00, 0.0), (0.11, 1.0), (0.26, 0.32), (0.45, 0.0)])
    v = base_pose()
    v.update({
        "pelvis_offset": Vector((0.035 * kick, -0.09 * kick, -0.05 * kick)),
        "pelvis_rot": (0.14 * kick, -0.16 * kick, -0.12 * kick),
        "spine_01": (0.12 * kick, -0.08 * kick, -0.06 * kick),
        "spine_02": (0.16 * kick, -0.10 * kick, -0.08 * kick),
        "chest": (0.20 * kick, -0.12 * kick, -0.10 * kick),
        "neck_01": (0.16 * kick, 0.12 * kick, -0.08 * kick),
        "head": (0.24 * kick, 0.18 * kick, -0.14 * kick),
        "jaw_open": 0.12 + 0.52 * kick,
        "clavicle_l": (0.08 * kick, 0.0, -0.14 * kick),
        "upper_arm_l": (0.45 * kick, 0.18 * kick, -0.45 * kick),
        "lower_arm_l": (0.65 * kick, 0.0, 0.0),
        "clavicle_r": (0.05 * kick, 0.0, 0.12 * kick),
        "upper_arm_r": (-0.24 * kick, -0.10 * kick, 0.25 * kick),
        "lower_arm_r": (0.32 * kick, 0.0, 0.0),
        "anchor": (-0.12 * kick, 0.10 * kick, 0.12 * kick),
    })
    return v


def pose_death(t: float) -> dict:
    """Knees buckle, colossal anchor crashes FLAT ON ITS SIDE onto the stones first,
    then the massive hunched giant crashes ALL THE WAY FLAT onto the ground
    (zero kickstand levitation, zero floor penetration: min_z >= 0.007 m)."""
    p = max(0.0, min(1.0, t / DURATIONS["death"]))
    drop_anchor = smoothstep(0.0, 0.36, p)
    buckle = smoothstep(0.05, 0.46, p)
    topple = smoothstep(0.24, 0.86, p)
    bounce = sin(smoothstep(0.84, 1.0, p) * pi) * 0.022

    v = base_pose()
    v["solve_feet"] = False
    v.update({
        "pelvis_offset": Vector((
            -0.10 * topple,
            0.52 * topple + 0.08 * buckle,
            -0.42 * buckle - 0.56 * topple + bounce,
        )),
        # Topple heavily forward ALL THE WAY FLAT onto chest/belly & left side!
        "pelvis_rot": (-0.22 * buckle - 1.44 * topple, -0.14 * topple, 0.34 * topple),
        "spine_01": (-0.04 * buckle, 0.0, 0.04 * topple),
        "spine_02": (-0.04 * buckle, 0.0, 0.05 * topple),
        "chest": (-0.04 * buckle, 0.06 * topple, 0.05 * topple),
        "neck_01": (0.20 * buckle + 0.14 * topple, -0.24 * topple, 0.0),
        "head": (0.25 * buckle + 0.18 * topple, -0.36 * topple, -0.28 * topple),
        "jaw_open": 0.44 * (1.0 - 0.55 * topple) + 0.14,
        # Left arm sprawls forward-outward FLAT ON THE FLOOR beside the fallen head!
        # (pelvis_rot=-1.44 + upper_arm pitch ~2.85 = +1.41 world pitch -> pointing FLAT FORWARD +Y!)
        "clavicle_l": (0.0, 0.0, -0.18 * topple),
        "upper_arm_l": (0.45 * buckle + 2.45 * topple, 0.25 * topple, -0.58 * topple),
        "lower_arm_l": (0.30 * buckle + 0.22 * topple, 0.0, 0.0),
        "hand_l": (0.10 * topple, 0.0, 0.0),
        # Right arm sprawls forward-outward FLAT ON THE FLOOR beside the giant (NOT straight down!)
        "clavicle_r": (0.0, 0.0, 0.20 * drop_anchor),
        "upper_arm_r": (0.25 * drop_anchor + 2.55 * topple, -0.35 * topple, 0.68 * topple),
        "lower_arm_r": (0.15 * drop_anchor + 0.18 * topple, 0.0, 0.0),
        "hand_r": (-0.08 * drop_anchor, 0.0, 0.0),
        "anchor": (0.0, 0.0, 0.0),
        "anchor_flat_blend": smoothstep(0.15, 0.72, p),
        # Legs buckle during phase 1, then sprawl flat behind the fallen titan on the stones!
        "leg_fold": {
            "l": (0.65 * buckle - 0.52 * topple, -0.90 * buckle + 0.85 * topple, -0.18 * buckle),
            "r": (0.58 * buckle - 0.45 * topple, -0.82 * buckle + 0.80 * topple, -0.15 * buckle),
        },
    })
    return v


CLIP_FUNCS = {
    "idle": pose_idle,
    "walk": pose_walk,
    "run": pose_run,
    "attack": pose_attack,
    "hit": pose_hit,
    "death": pose_death,
}


def apply_pose(rig: bpy.types.Object, v: dict) -> float:
    reset_pose(rig)
    pb = rig.pose.bones
    set_pelvis_offset(rig, v["pelvis_offset"])
    pel_q = world_quat(*v["pelvis_rot"])
    set_world_delta(pb["pelvis"], pel_q)

    for bname in ("spine_01", "spine_02", "chest", "neck_01", "head"):
        set_world_delta(pb[bname], world_quat(*v[bname]))
    set_axis_rot(pb["jaw"], -float(v["jaw_open"]))

    for bname in (
        "clavicle_l", "upper_arm_l", "lower_arm_l", "hand_l",
        "clavicle_r", "upper_arm_r", "lower_arm_r", "hand_r",
    ):
        set_world_delta(pb[bname], world_quat(*v[bname]))

    flat_blend = float(v.get("anchor_flat_blend", 0.0))
    if flat_blend > 0.0:
        bpy.context.view_layer.update()
        # Lay the 2.45 m anchor rolled ~45 deg on the floor so BOTH cross-stock and flukes
        # stay compact (~0.32 m half-height) matching the fallen chest & arms resting on the stones!
        rest_m = Matrix((ANCHOR_SIDE, ANCHOR_AXIS, ANCHOR_UP)).transposed()
        tgt_u = Vector((-0.52, 0.85, 0.04)).normalized()
        tgt_v = Vector((-0.62, -0.38, 0.68)).normalized()
        tgt_v = (tgt_v - tgt_u * tgt_v.dot(tgt_u)).normalized()
        tgt_w = tgt_u.cross(tgt_v).normalized()
        flat_m = Matrix((tgt_w, tgt_u, tgt_v)).transposed()
        q_flat_world = (flat_m @ rest_m.inverted()).to_quaternion()
        # Current world delta of hand_r
        hand_pb = pb["hand_r"]
        hand_world_delta = hand_pb.matrix.to_quaternion() @ hand_pb.bone.matrix_local.to_quaternion().inverted()
        q_target_rel = hand_world_delta.inverted() @ q_flat_world
        q_rel = Quaternion((1.0, 0.0, 0.0, 0.0)).slerp(q_target_rel, flat_blend)
        set_world_delta(pb["anchor_bone"], q_rel)
    else:
        set_world_delta(pb["anchor_bone"], world_quat(*v["anchor"]))

    bpy.context.view_layer.update()

    max_err = 0.0
    if v["solve_feet"]:
        for side in ("l", "r"):
            fy, lift, fpitch, planted = v["feet"][side]
            rest_ankle = Vector(JOINTS[f"foot_{side}"][0])
            goal = Vector((rest_ankle.x, rest_ankle.y + fy, rest_ankle.z + lift))
            err = solve_leg_ik(rig, side, goal, fpitch, pel_q)
            if planted:
                max_err = max(max_err, err)
    else:
        fold = v["leg_fold"]
        for side in ("l", "r"):
            th_a, sh_a, ft_a = fold[side]
            set_axis_rot(pb[f"thigh_{side}"], th_a)
            set_axis_rot(pb[f"shin_{side}"], sh_a)
            set_axis_rot(pb[f"foot_{side}"], ft_a)
        bpy.context.view_layer.update()
    return max_err


def build_actions(rig: bpy.types.Object, mesh_obj: bpy.types.Object) -> tuple[list[bpy.types.Action], dict[str, float], float]:
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions = []
    stance_errors: dict[str, float] = {}
    death_min_z = 99.0

    for key, dur in DURATIONS.items():
        loop = key in ("idle", "walk", "run")
        frames = int(round(dur * FPS))
        clip_name = f"{NAME}_{key.title()}"
        action = bpy.data.actions.new(clip_name)
        action.use_fake_user = True
        rig.animation_data.action = action
        max_err = 0.0
        clip_min_z = 99.0

        for frame in range(frames + 1):
            t = 0.0 if (loop and frame == frames) else frame / FPS
            v = CLIP_FUNCS[key](t)
            err = apply_pose(rig, v)
            max_err = max(max_err, err)

            if key == "death":
                # Guarantee zero floor penetration while settling corpse cleanly onto the stones
                for _ in range(5):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.007:
                        break
                    v["pelvis_offset"] = v["pelvis_offset"] + Vector((0.0, 0.0, 0.009 - mz))
                    apply_pose(rig, v)
                mz = mesh_min_z(mesh_obj)
                death_min_z = min(death_min_z, mz)
                clip_min_z = min(clip_min_z, mz)
            else:
                # Never allow the heavy iron anchor flukes to sink below the stone floor in ANY clip!
                for _ in range(6):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.005:
                        break
                    ax, ay, az = v["anchor"]
                    # Gently lift anchor pitch upward until flukes kiss cleanly above z=0.008 m
                    v["anchor"] = (ax + (0.012 - mz) * 0.72, ay, az)
                    apply_pose(rig, v)
                clip_min_z = min(clip_min_z, mesh_min_z(mesh_obj))

            for pb in rig.pose.bones:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)

        # Blender 5.1 Slotted Actions: iterate layers -> strips -> channelbags -> fcurves
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for kp in curve.keyframe_points:
                            kp.interpolation = "LINEAR"

        action.use_frame_range = True
        action.frame_end = frames
        actions.append(action)
        stance_errors[key] = round(max_err, 6)
        print(f"CLIP {clip_name} frames={frames} dur={dur:.2f}s stance_err={max_err:.5f}m min_z={clip_min_z:.4f}m")

    print(f"DEATH_MIN_Z {death_min_z:.5f}m")
    assert death_min_z >= 0.005, f"Death clip clipped floor: min_z={death_min_z:.5f}m"
    return actions, stance_errors, death_min_z


# ---------------------------------------------------------------------------
# Export, Animated Bounds Measurement, Verification & JSON Manifest


def compute_animated_bounds_gltf(rig: bpy.types.Object, mesh_obj: bpy.types.Object,
                                 actions: list[bpy.types.Action]) -> dict[str, list[float]]:
    scene = bpy.context.scene
    lo = np.full(3, np.inf, dtype=np.float64)
    hi = np.full(3, -np.inf, dtype=np.float64)
    for action in actions:
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        end_f = int(action.frame_end)
        sample_frames = sorted(set(list(range(0, end_f + 1, 2)) + [end_f]))
        for f in sample_frames:
            scene.frame_set(f)
            dg = bpy.context.evaluated_depsgraph_get()
            ev = mesh_obj.evaluated_get(dg)
            em = ev.to_mesh()
            co = np.empty(len(em.vertices) * 3, dtype=np.float32)
            em.vertices.foreach_get("co", co)
            pts = co.reshape(-1, 3)
            gltf_pts = np.stack((pts[:, 0], pts[:, 2], -pts[:, 1]), axis=1)
            lo = np.minimum(lo, gltf_pts.min(axis=0))
            hi = np.maximum(hi, gltf_pts.max(axis=0))
            ev.to_mesh_clear()
    rig.animation_data.action = None
    reset_pose(rig)
    return {"min": [round(float(v), 5) for v in lo], "max": [round(float(v), 5) for v in hi]}


def export_glb(rig: bpy.types.Object, actions: list[bpy.types.Action]) -> None:
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    rig.animation_data.action = None
    for track in list(rig.animation_data.nla_tracks):
        rig.animation_data.nla_tracks.remove(track)
    for action in actions:
        track = rig.animation_data.nla_tracks.new()
        track.name = action.name
        strip = track.strips.new(action.name, 0, action)
        strip.action_frame_start = 0
        strip.action_frame_end = action.frame_end
        track.mute = True
    reset_pose(rig)
    bpy.ops.export_scene.gltf(
        filepath=str(OUT_GLB),
        export_format="GLB",
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_nla_strips=True,
        export_force_sampling=True,
        export_frame_range=False,
        export_yup=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_texcoords=True,
        export_normals=True,
        export_skins=True,
    )


def verify_and_write_manifest(stance_errors: dict[str, float], shoulder_h: float,
                              anim_bounds: dict[str, list[float]]) -> dict:
    raw = OUT_GLB.read_bytes()
    json_len = struct.unpack_from("<I", raw, 12)[0]
    glb = json.loads(raw[20 : 20 + json_len])
    access = glb["accessors"]
    nodes = glb["nodes"]
    joints = glb["skins"][0]["joints"]
    bone_names = [nodes[i]["name"] for i in joints]
    root_node = joints[bone_names.index("root")]

    assert len(glb["meshes"]) == 1 and len(glb["skins"]) == 1
    prims = glb["meshes"][0]["primitives"]
    pos_acc = [access[p["attributes"]["POSITION"]] for p in prims]
    lo = np.min([a["min"] for a in pos_acc], axis=0)
    hi = np.max([a["max"] for a in pos_acc], axis=0)

    tri_count = sum(access[p["indices"]]["count"] // 3 for p in prims)
    vert_count = sum(a["count"] for a in pos_acc)
    mat_names = [m["name"] for m in glb["materials"]]

    expected_bones = {"root", *DEFORM_BONES}
    assert expected_bones.issubset(set(bone_names)), f"Missing bones: {expected_bones - set(bone_names)}"
    assert 6000 <= tri_count <= 11000, f"Triangle count {tri_count} outside [6000, 11000]!"
    assert abs(float(lo[1])) < 0.015, f"Rest feet not grounded: lo[1]={lo[1]:.5f}"
    assert 2.35 <= float(hi[1]) <= 2.75, f"Height {hi[1]:.3f} outside target ~2.55 m"
    assert anim_bounds["min"][1] >= -0.01, f"Animated mesh penetrated floor: {anim_bounds['min'][1]:.4f}m"
    assert set(MAT_ORDER) == set(mat_names), f"Materials mismatch: {mat_names}"
    assert all("bufferView" in im for im in glb["images"])
    assert len(glb["images"]) >= 12, f"Expected embedded PBR textures, got {len(glb['images'])}"
    assert all("WEIGHTS_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in prims)
    eye_mat = next(m for m in glb["materials"] if m["name"] == MAT_EYE)
    assert "emissiveTexture" in eye_mat, "AnchorBrute_EyeGlow missing emissiveTexture"

    binary_start = 28 + json_len

    def read_accessor(idx: int) -> np.ndarray:
        a = access[idx]
        bv = glb["bufferViews"][a["bufferView"]]
        start = binary_start + bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(raw, "<f4", a["count"] * cols, start).reshape(-1, cols)

    root_trans_channels = 0
    root_drift = 0.0
    durations: dict[str, float] = {}
    for clip in glb["animations"]:
        cname = clip["name"]
        durations[cname] = round(float(max(access[s["input"]]["max"][0] for s in clip["samplers"])), 6)
        is_loop = cname.endswith(("_Idle", "_Walk", "_Run"))
        for ch in clip["channels"]:
            target = ch["target"]
            vals = read_accessor(clip["samplers"][ch["sampler"]]["output"])
            if target["node"] == root_node:
                if target["path"] == "translation":
                    root_trans_channels += 1
                    root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
                elif target["path"] == "rotation":
                    root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
            if is_loop:
                if target["path"] == "rotation":
                    ok = np.allclose(vals[0], vals[-1], atol=1e-4) or np.allclose(vals[0], -vals[-1], atol=1e-4)
                else:
                    ok = np.allclose(vals[0], vals[-1], atol=1e-4)
                assert ok, f"Loop closure failed on {cname} node={target['node']} path={target['path']}: {vals[0]} vs {vals[-1]}"

    assert root_drift < 1e-5, f"Root drift {root_drift} >= 1e-5!"
    assert len(durations) == 6, f"Expected 6 animations, got {durations}"

    clips_meta = {}
    for key, expected_dur in DURATIONS.items():
        cname = f"{NAME}_{key.title()}"
        assert abs(durations[cname] - expected_dur) < 0.002, f"Clip {cname} dur {durations[cname]} != {expected_dur}"
        entry: dict = {
            "name": cname,
            "duration": durations[cname],
            "loop": key in ("idle", "walk", "run"),
        }
        if key in GAITS:
            g = GAITS[key]
            entry["stride"] = g["stride"]
            entry["duty"] = g["duty"]
            entry["speed"] = round(g["stride"] / expected_dur, 3)
        if key == "attack":
            entry["impact"] = ATTACK_IMPACT
            entry["impact_frame"] = ATTACK_IMPACT_FRAME
        clips_meta[key] = entry

    head_mid_b = (Vector(JOINTS["head"][0]) + Vector(JOINTS["head"][1])) * 0.5
    head_rest_gltf = [round(head_mid_b.x, 4), round(head_mid_b.z, 4), round(-head_mid_b.y, 4)]

    manifest = {
        "asset": OUT_GLB.name,
        "mob": MOB,
        "display": DISPLAY,
        "skeleton": f"{NAME}Armature/Skeleton3D",
        "bone_names": bone_names,
        "bone_count": len(bone_names),
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "rest_bounds_min": [round(float(v), 5) for v in lo],
        "rest_bounds_max": [round(float(v), 5) for v in hi],
        "animated_bounds_m": anim_bounds,
        "shoulder_height": round(shoulder_h, 4),
        "head_rest": head_rest_gltf,
        "head_radius": 0.24,
        "head_half": 0.16,
        "aim_height": 1.62,
        "mesh_triangles": tri_count,
        "mesh_vertices": vert_count,
        "materials": mat_names,
        "embedded_images": len(glb["images"]),
        "atlas_size": ATLAS_SIZE,
        "clips": clips_meta,
        "animations": durations,
        "authoring_fps": FPS,
        "root_translation_channels": root_trans_channels,
        "root_translation_drift": round(root_drift, 8),
        "max_stance_target_error_m": stance_errors,
        "seed": SEED,
        "blender": bpy.app.version_string,
        "source": "Original Anchor-Brute procedural dark-fantasy mesh, 1024x1024 rest-space PBR fields, rig and 60 Hz clips authored by tools/prepare_anchor_brute.py. No external inputs.",
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3)",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender -b --python-exit-code 1 -P tools/prepare_anchor_brute.py",
    }
    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED {NAME}: {tri_count} tris, {vert_count} verts, {len(bone_names)} bones, "
        f"size={(hi - lo).round(3).tolist()}m, images={len(glb['images'])}, drift={root_drift:.2e}"
    )
    return manifest


# ---------------------------------------------------------------------------
# Studio Preview Captures (Cycles PBR)


def add_area_light(name: str, loc: tuple[float, float, float], target: tuple[float, float, float],
                   color: tuple[float, float, float], energy: float, size: float) -> bpy.types.Object:
    ldata = bpy.data.lights.new(name, "AREA")
    ldata.shape = "DISK"
    ldata.energy = energy
    ldata.size = size
    ldata.color = color
    light = bpy.data.objects.new(name, ldata)
    bpy.context.collection.objects.link(light)
    light.location = loc
    light.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    return light


def render_previews(rig: bpy.types.Object, actions: list[bpy.types.Action]) -> None:
    CAPTURE_DIR.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.resolution_x = 840
    scene.render.resolution_y = 840
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = False
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = 0.35

    world = bpy.data.worlds.new("AnchorPreviewWorld")
    if world.node_tree is None:
        world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.04, 0.055, 0.068, 1.0)
    bg.inputs["Strength"].default_value = 0.72
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=18.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    fmat = bpy.data.materials.new("PreviewFloor")
    if fmat.node_tree is None:
        fmat.use_nodes = True
    fbsdf = fmat.node_tree.nodes["Principled BSDF"]
    fbsdf.inputs["Base Color"].default_value = (0.08, 0.095, 0.105, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.45
    floor.data.materials.append(fmat)

    add_area_light("KeyLight", (3.2, 4.4, 3.8), (0.0, 0.3, 1.4), (1.0, 0.94, 0.86), 980.0, 2.8)
    add_area_light("FillLight", (-4.2, 2.6, 2.2), (0.0, 0.2, 1.3), (0.50, 0.78, 0.96), 440.0, 3.4)
    add_area_light("RimLight", (-1.8, -4.4, 3.4), (0.0, 0.0, 1.6), (0.65, 0.92, 1.0), 860.0, 2.4)
    add_area_light("FrontLowFill", (0.2, 4.8, 0.9), (0.0, 0.3, 1.5), (0.80, 0.90, 0.95), 200.0, 2.5)

    def make_cam(name: str, loc: tuple[float, float, float], target: tuple[float, float, float],
                 lens: float = 48.0) -> bpy.types.Object:
        cd = bpy.data.cameras.new(name)
        cd.type = "PERSP"
        cd.lens = lens
        cam = bpy.data.objects.new(name, cd)
        bpy.context.collection.objects.link(cam)
        cam.location = loc
        cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        return cam

    cams = {
        "front": make_cam("cam_front", (0.0, 5.4, 1.55), (0.0, 0.2, 1.32), 48.0),
        "threeq": make_cam("cam_threeq", (-3.6, 4.3, 1.85), (-0.15, 0.35, 1.28), 45.0),
        "side": make_cam("cam_side", (-5.6, 0.65, 1.48), (-0.15, 0.45, 1.28), 46.0),
        "back": make_cam("cam_back", (2.8, -4.1, 2.05), (0.0, 0.0, 1.45), 46.0),
        "closeup": make_cam("cam_closeup", (-0.80, 2.35, 2.22), (0.05, 0.35, 2.02), 54.0),
        "attack_apex": make_cam("cam_attack_apex", (-4.8, 4.8, 2.45), (-0.1, 0.30, 2.05), 35.0),
        "attack_impact": make_cam("cam_attack_impact", (-4.2, 4.3, 2.05), (-0.1, 0.65, 1.15), 40.0),
        "death_cam": make_cam("cam_death", (-4.4, 3.8, 2.15), (-0.15, 0.70, 0.40), 36.0),
    }

    by_name = {a.name: a for a in actions}
    shots = [
        ("01_front.png", f"{NAME}_Idle", 0.0, "front"),
        ("02_threeq.png", f"{NAME}_Idle", 0.0, "threeq"),
        ("03_side.png", f"{NAME}_Idle", 0.0, "side"),
        ("04_closeup.png", f"{NAME}_Idle", 0.0, "closeup"),
        ("05_back_barnacles.png", f"{NAME}_Idle", 0.0, "back"),
        ("06_attack_apex.png", f"{NAME}_Attack", 0.68, "attack_apex"),
        ("07_attack_impact.png", f"{NAME}_Attack", 0.85, "attack_impact"),
        ("08_death_final.png", f"{NAME}_Death", 1.35, "death_cam"),
        ("09_walk_stride.png", f"{NAME}_Walk", 0.30, "side"),
    ]

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4

    for fname, clip_name, t_sec, cam_key in shots:
        act = by_name[clip_name]
        rig.animation_data.action = act
        if act.slots:
            rig.animation_data.action_slot = act.slots[0]
        frame = min(int(act.frame_end), max(0, int(round(t_sec * FPS))))
        scene.frame_set(frame)
        scene.camera = cams[cam_key]
        out_path = CAPTURE_DIR / fname
        scene.render.filepath = str(out_path)
        bpy.ops.render.render(write_still=True)
        print("CAPTURE", out_path.name)

    rig.animation_data.action = None
    reset_pose(rig)


# ---------------------------------------------------------------------------
# Entrypoint


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)
    reset_scene()

    rig = build_armature()
    mesh_obj, shoulder_h = build_geometry()

    vgroup_names = {g.index: g.name for g in mesh_obj.vertex_groups}
    for v in mesh_obj.data.vertices:
        assert 1 <= len(v.groups) <= 4, f"Vertex {v.index} has {len(v.groups)} groups"
        wsum = sum(g.weight for g in v.groups)
        assert abs(wsum - 1.0) < 1e-4, f"Vertex {v.index} weight sum {wsum}"
        for g in v.groups:
            assert vgroup_names[g.group] != "root", f"Vertex {v.index} weighted to root!"

    bake_all_materials(mesh_obj)
    skin_to_rig(mesh_obj, rig)
    actions, stance_errors, _death_min_z = build_actions(rig, mesh_obj)
    anim_bounds = compute_animated_bounds_gltf(rig, mesh_obj, actions)
    export_glb(rig, actions)
    verify_and_write_manifest(stance_errors, shoulder_h, anim_bounds)

    if "--no-captures" not in sys.argv:
        render_previews(rig, actions)

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "ironwood_anchor_brute_source.blend"))
    print("ANCHOR_BRUTE_DONE", OUT_GLB, OUT_JSON)


if __name__ == "__main__":
    main()
