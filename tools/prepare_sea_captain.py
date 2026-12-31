"""Author the Rotten Sea Captain Boss (The Drowned Causeway) for Blood Champions.

Blender 5.1+:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_sea_captain.py

Authoring space: metres, +X left, -X right, +Y forward, +Z up.
glTF export (export_yup=True) converts to Godot: +X left, +Y up, -Z forward.

Outputs:
    assets/characters/tideborn/ironwood_sea_captain.glb
    assets/characters/tideborn/ironwood_sea_captain.json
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
OUT_GLB = ROOT / "assets/characters/tideborn/ironwood_sea_captain.glb"
OUT_JSON = OUT_GLB.with_suffix(".json")
WORK = ROOT / ".runtime/sea_captain"
TEX_DIR = WORK / "textures"

MOB = "sea_captain"
NAME = "SeaCaptain"
DISPLAY = "Rotten Sea Captain"
SEED = 77421
FPS = 60
ATLAS_SIZE = 1024

# Exact 10 authored 60 Hz clips
CLIP_SPECS: dict[str, dict] = {
    "idle": {"name": f"{NAME}_Idle", "duration": 2.40, "loop": True},
    "walk": {"name": f"{NAME}_Walk", "duration": 1.15, "loop": True, "stride": 1.90, "duty": 0.56, "clearance": 0.15},
    "run": {"name": f"{NAME}_Run", "duration": 0.75, "loop": True, "stride": 3.00, "duty": 0.42, "clearance": 0.23},
    "attack": {"name": f"{NAME}_Attack", "duration": 1.45, "loop": False, "impact": 0.78},
    "whistle": {"name": f"{NAME}_Whistle", "duration": 1.35, "loop": False, "impact": 0.65},
    "stomp": {"name": f"{NAME}_Stomp", "duration": 1.10, "loop": False, "impact": 0.55},
    "yank": {"name": f"{NAME}_Yank", "duration": 1.30, "loop": False, "impact": 0.68},
    "spin": {"name": f"{NAME}_Spin", "duration": 0.90, "loop": True},
    "hit": {"name": f"{NAME}_Hit", "duration": 0.42, "loop": False},
    "death": {"name": f"{NAME}_Death", "duration": 1.40, "loop": False},
}

# 5 crisp 1024x1024 procedural PBR materials
MAT_COAT = "SeaCaptain_Coat"
MAT_SKIN = "SeaCaptain_Skin"
MAT_IRON = "SeaCaptain_Iron"
MAT_BRASS = "SeaCaptain_Brass"
MAT_EYE = "SeaCaptain_EyeGlow"
MAT_ORDER = (MAT_COAT, MAT_SKIN, MAT_IRON, MAT_BRASS, MAT_EYE)

# ---------------------------------------------------------------------------
# Skeleton Definition (Exact Blood Champions Humanoid Bone Names)
# +X left, -X right, +Y forward, +Z up; total height ~2.36 m with tricorne hat.

ANCHOR_GRIP = Vector((-0.44, 0.24, 1.03))
# Sweeping Anchor-Halberd held forward-and-slightly-upward at rest so the massive
# twin barbed flukes & boarding-pike crown hover menacingly clear of the stones.
ANCHOR_AXIS = Vector((0.04, 0.985, 0.165)).normalized()
ANCHOR_SIDE = Vector((-0.94, 0.08, -0.33)).normalized()
ANCHOR_UP = ANCHOR_SIDE.cross(ANCHOR_AXIS).normalized()
ANCHOR_SIDE = ANCHOR_AXIS.cross(ANCHOR_UP).normalized()

JOINTS: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {
    "hips": ((0.0, -0.02, 1.16), (0.0, -0.01, 1.34)),
    "spine": ((0.0, -0.01, 1.34), (0.0, 0.02, 1.58)),
    "chest": ((0.0, 0.02, 1.58), (0.0, 0.05, 1.84)),
    "neck": ((0.0, 0.05, 1.84), (0.0, 0.07, 1.94)),
    "head": ((0.0, 0.07, 1.94), (0.0, 0.09, 2.26)),
    # Left arm (+X) — clawed brine-rotted hand (raises whistle, summons broadside)
    "shoulder_l": ((0.08, 0.03, 1.78), (0.33, 0.02, 1.77)),
    "upper_arm_l": ((0.33, 0.02, 1.77), (0.43, -0.02, 1.40)),
    "lower_arm_l": ((0.43, -0.02, 1.40), (0.44, 0.16, 1.07)),
    "hand_l": ((0.44, 0.16, 1.07), (0.43, 0.27, 0.92)),
    # Right arm (-X) — grips massive chained Ship's Anchor-Halberd
    "shoulder_r": ((-0.08, 0.03, 1.78), (-0.33, 0.02, 1.77)),
    "upper_arm_r": ((-0.33, 0.02, 1.77), (-0.43, -0.02, 1.40)),
    "lower_arm_r": ((-0.43, -0.02, 1.40), (-0.44, 0.16, 1.07)),
    "hand_r": ((-0.44, 0.16, 1.07), (-0.44, 0.27, 0.95)),
    "anchor_bone": (tuple(ANCHOR_GRIP), tuple(ANCHOR_GRIP + ANCHOR_AXIS * 1.42)),
    # Commanding tall sea-booted legs (L1=0.542 m, L2=0.525 m -> 1.067 m reach)
    "upper_leg_l": ((0.165, -0.02, 1.16), (0.185, 0.06, 0.625)),
    "lower_leg_l": ((0.185, 0.06, 0.625), (0.185, -0.03, 0.110)),
    "foot_l": ((0.185, -0.03, 0.110), (0.195, 0.24, 0.045)),
    "upper_leg_r": ((-0.165, -0.02, 1.16), (-0.185, 0.06, 0.625)),
    "lower_leg_r": ((-0.185, 0.06, 0.625), (-0.185, -0.03, 0.110)),
    "foot_r": ((-0.185, -0.03, 0.110), (-0.195, 0.24, 0.045)),
    # Secondary sweeping Admiral Greatcoat tail bones
    "coat_tail_l": ((0.27, -0.04, 1.16), (0.42, -0.10, 0.36)),
    "coat_tail_r": ((-0.27, -0.04, 1.16), (-0.42, -0.10, 0.36)),
    "coat_tail_b": ((0.0, -0.22, 1.16), (0.0, -0.40, 0.32)),
}

PARENTS: dict[str, tuple[str | None, bool]] = {
    "hips": ("root", False),
    "spine": ("hips", True),
    "chest": ("spine", True),
    "neck": ("chest", True),
    "head": ("neck", True),
    "shoulder_l": ("chest", False),
    "upper_arm_l": ("shoulder_l", True),
    "lower_arm_l": ("upper_arm_l", True),
    "hand_l": ("lower_arm_l", True),
    "shoulder_r": ("chest", False),
    "upper_arm_r": ("shoulder_r", True),
    "lower_arm_r": ("upper_arm_r", True),
    "hand_r": ("lower_arm_r", True),
    "anchor_bone": ("hand_r", False),
    "upper_leg_l": ("hips", False),
    "lower_leg_l": ("upper_leg_l", True),
    "foot_l": ("lower_leg_l", True),
    "upper_leg_r": ("hips", False),
    "lower_leg_r": ("upper_leg_r", True),
    "foot_r": ("lower_leg_r", True),
    "coat_tail_l": ("hips", False),
    "coat_tail_r": ("hips", False),
    "coat_tail_b": ("hips", False),
}

DEFORM_BONES = list(JOINTS.keys())

# 3D rest-space feature registries so procedural baking gives barnacles, kelp,
# gold trim, teeth, and boots exact localized PBR material contrast!
BARNACLE_CENTERS: list[tuple[float, float, float, float]] = []
KELP_CENTERS: list[tuple[float, float, float, float]] = []
GOLD_TRIM_PTS: list[tuple[float, float, float, float]] = []


# ---------------------------------------------------------------------------
# Deterministic Math Helpers


def smoothstep(e0: float, e1: float, x: float) -> float:
    if abs(e1 - e0) < 1e-9:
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
    x = sin(v * 127.1 + salt * 311.7 + SEED * 0.007) * 43758.5453123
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
        return {"hips": 1.0}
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
# Scene & Clean Watertight PartBuilder


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.render.fps = FPS
    scene.render.fps_base = 1.0
    scene.frame_start = 0
    scene.frame_end = 1
    BARNACLE_CENTERS.clear()
    KELP_CENTERS.clear()
    GOLD_TRIM_PTS.clear()


def set_active(obj: bpy.types.Object) -> None:
    for other in bpy.context.selected_objects:
        other.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


class PartBuilder:
    """Watertight mesh builder with exact per-vertex skin weights."""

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
             sides: int = 8, hint: Vector = Vector((1.0, 0.0, 0.0)),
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
                  rot: Quaternion | None = None) -> None:
        rx, ry, rz = radii
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        rows = []
        for r in range(1, rings):
            phi = pi * r / rings
            sp, cp = sin(phi), cos(phi)
            pts = []
            for s in range(segs):
                th = tau * s / segs
                local = Vector((rx * sp * cos(th), ry * sp * sin(th), rz * cp))
                pts.append(center + q @ local)
            rows.append((pts, weight))
        ring_ids = [self.add_ring(pts, w) for pts, w in rows]
        for i in range(len(ring_ids) - 1):
            self.bridge(ring_ids[i], ring_ids[i + 1])
        self.cap_ring(ring_ids[0], center + q @ Vector((0.0, 0.0, rz)), weight, flip=True)
        self.cap_ring(ring_ids[-1], center + q @ Vector((0.0, 0.0, -rz)), weight, flip=False)

    def torus_link(self, center: Vector, axis_major: Vector, axis_minor: Vector,
                   half_len: float, radius_ring: float, wire_r: float,
                   weight: str | dict[str, float], segs_ring: int = 8,
                   segs_wire: int = 5) -> None:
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
            pts = [p + (out_dir * cos(tau * j / segs_wire) + n * sin(tau * j / segs_wire)) * wire_r for j in range(segs_wire)]
            rings.append(self.add_ring(pts, weight))
        for i in range(segs_ring):
            self.bridge(rings[i], rings[(i + 1) % segs_ring], flat=False)

    def barnacle_cone(self, center: Vector, normal: Vector, base_r: float, height: float,
                      weight: str | dict[str, float], sides: int = 5, salt: float = 0.0) -> None:
        n = normal.normalized()
        u, v = frame_basis(n)
        layers = [
            (-height * 0.20, base_r * 1.12, 0.12),
            (height * 0.22, base_r * 0.94, 0.18),
            (height * 1.00, base_r * 0.45, 0.14),
            (height * 0.88, base_r * 0.30, 0.05),
            (height * 0.40, base_r * 0.12, 0.02),
        ]
        rings = []
        for li, (h_off, rad, flute_amp) in enumerate(layers):
            pts = []
            for s in range(sides):
                ang = tau * s / sides + salt * 0.7
                flute = 1.0 + flute_amp * cos(ang * sides * 0.5 + salt)
                rim_jag = (hash01(s * 5.3 + salt) - 0.5) * height * 0.16 if li in (2, 3) else 0.0
                pts.append(center + n * (h_off + rim_jag) + (u * cos(ang) + v * sin(ang)) * (rad * flute))
            rings.append(self.add_ring(pts, weight))
        for i in range(len(rings) - 1):
            self.bridge(rings[i], rings[i + 1], flat=(i in (0, 1, 2)))
        self.cap_ring(rings[0], center - n * (height * 0.24), weight, flip=True)
        self.cap_ring(rings[-1], center + n * (height * 0.34), weight, flip=False)
        # Tight radius around actual sculpted cone so zero pale disc bleeds onto navy wool/hat!
        BARNACLE_CENTERS.append((center.x + n.x * height * 0.38, center.y + n.y * height * 0.38, center.z + n.z * height * 0.38, max(base_r * 0.88, height * 0.62)))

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
# 1. Rotting Drowned Skull, Exposed Teeth, Brine-Matted Beard & Spectral Eyes


def build_head_and_beard(skin: PartBuilder, eye_glow: PartBuilder) -> None:
    """Gaunt undead pirate captain skull-face: sunken cheeks, hollowed nasal cavity,
    fierce overhanging brow, exposed grinning jaw/teeth, brine-matted beard tendrils,
    and fierce glowing spectral sea-green eyes."""
    # Neck column (corded desiccated tendons)
    neck_rows = []
    for z, rx, ry, w in (
        (1.81, 0.095, 0.090, blend_w("chest", "neck", 0.35)),
        (1.87, 0.082, 0.080, "neck"),
        (1.93, 0.078, 0.078, blend_w("neck", "head", 0.55)),
        (1.98, 0.084, 0.086, "head"),
    ):
        pts = []
        for j in range(12):
            ang = tau * j / 12
            ca, sa = cos(ang), sin(ang)
            cord = 0.009 * (abs(ca) ** 2) * max(0.0, sa + 0.3)
            pts.append(Vector(((rx + cord) * ca, 0.065 + ry * sa, z)))
        neck_rows.append((pts, w))
    skin.loft(neck_rows, cap_start=True, cap_end=True)

    # Sculpted undead drowned captain skull/cranium (z = 1.92 .. 2.21)
    head_specs = [
        # (z, yc, rx, yf, yb, tag)
        (1.920, 0.095, 0.068, 0.095, 0.062, "chin"),
        (1.960, 0.095, 0.088, 0.112, 0.078, "jaw"),
        (1.995, 0.090, 0.086, 0.098, 0.092, "mouth_gap"),
        (2.030, 0.090, 0.106, 0.118, 0.106, "cheek"),
        (2.070, 0.088, 0.108, 0.102, 0.116, "orbit"),
        (2.110, 0.086, 0.118, 0.132, 0.122, "brow"),
        (2.155, 0.080, 0.112, 0.112, 0.124, "forehead"),
        (2.195, 0.074, 0.086, 0.085, 0.098, "crown"),
        (2.220, 0.070, 0.042, 0.042, 0.048, "apex"),
    ]
    n_seg = 20
    rows = []
    for z, yc, rx, yf, yb, tag in head_specs:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg  # 0=+X left, pi/2=+Y front, pi=-X right
            ca, sa = cos(ang), sin(ang)
            px = rx * ca
            py = yc + (yf if sa >= 0 else yb) * sa
            pz = z

            # Deeply recessed dark eye sockets under fierce overhanging brow!
            if tag == "orbit" and sa > 0.28:
                socket = math.exp(-(((abs(ca) - 0.44) / 0.22) ** 2))
                nose_bridge = math.exp(-((ca / 0.13) ** 2))
                py += -0.038 * socket * sa + 0.015 * nose_bridge * sa
                pz -= 0.008 * socket
            # Fierce scowling V-shaped skull brow ridge
            if tag == "brow" and sa > 0.20:
                brow_arch = math.exp(-(((abs(ca) - 0.40) / 0.34) ** 2))
                glabella = math.exp(-((ca / 0.18) ** 2))
                py += 0.028 * brow_arch * sa - 0.008 * glabella
                pz += 0.010 * brow_arch - 0.024 * glabella
            # Gaunt protruding skeletal cheekbones + hollowed nasal cavity
            if tag == "cheek" and sa > 0.05:
                cheek_bone = math.exp(-(((abs(ca) - 0.66) / 0.22) ** 2))
                hollow_cheek = math.exp(-(((abs(ca) - 0.36) / 0.16) ** 2))
                nose_hole = math.exp(-((ca / 0.15) ** 2)) * (sa ** 1.8)
                px += math.copysign(0.022 * cheek_bone, ca)
                py += 0.022 * cheek_bone - 0.016 * hollow_cheek - 0.024 * nose_hole
            # Sunken gaunt cheeks & exposed snarling mouth opening
            if tag == "mouth_gap" and sa > 0.15:
                gaunt = math.exp(-(((abs(ca) - 0.52) / 0.20) ** 2))
                snarl = math.exp(-((ca / 0.34) ** 2)) * (sa ** 1.4)
                py -= 0.022 * gaunt + 0.024 * snarl
            # Sharp angular jawbone & cleft chin
            if tag in ("jaw", "chin") and sa > 0.1:
                jaw_corner = math.exp(-(((abs(ca) - 0.58) / 0.22) ** 2))
                px += math.copysign(0.014 * jaw_corner, ca)
                if tag == "chin":
                    py += 0.014 * (sa ** 2)
            pts.append(Vector((px, py, pz)))
        rows.append((pts, "head"))
    skin.loft(rows, cap_start=True, cap_end=True)

    # Exposed jagged skeletal teeth (6 upper + 5 lower clenched snarling grin!)
    for ti, tx in enumerate((-0.036, -0.022, -0.008, 0.008, 0.022, 0.036)):
        ty = 0.188 - abs(tx) * 0.42
        skin.tube(
            [Vector((tx, ty, 2.012)), Vector((tx, ty + 0.004, 1.988 - 0.005 * (ti % 2)))],
            [0.0068, 0.0032], "head", sides=4, flat=True,
        )
    for ti, tx in enumerate((-0.028, -0.014, 0.0, 0.014, 0.028)):
        ty = 0.186 - abs(tx) * 0.42
        skin.tube(
            [Vector((tx, ty, 1.968)), Vector((tx, ty + 0.003, 1.990 + 0.003 * (ti % 2)))],
            [0.0060, 0.0030], "head", sides=4, flat=True,
        )

    # Fierce glowing spectral sea-green eyes (#48ffb8) tucked deep inside the dark hollow sockets!
    for sx in (1.0, -1.0):
        eye_c = Vector((sx * 0.046, 0.180, 2.072))
        q = Quaternion((0.0, 0.0, 1.0), -sx * 0.34) @ Quaternion((0.0, 1.0, 0.0), -sx * 0.30)
        eye_glow.ellipsoid(eye_c, (0.022, 0.011, 0.0085), "head", segs=8, rings=4, rot=q)

    # Tattered brine-matted pirate beard tendrils & gnarled mustache curls (11 slender organic locks!)
    beard_specs = [
        # (x0, y0, z0, dx, dy, len_z, r0, curl_x, salt)
        (0.000, 0.180, 1.930, 0.004, 0.024, 0.225, 0.018, 0.024, 1.1),
        (0.024, 0.174, 1.936, 0.018, 0.020, 0.195, 0.015, -0.020, 2.3),
        (-0.024, 0.174, 1.936, -0.018, 0.018, 0.210, 0.015, 0.022, 3.7),
        (0.048, 0.162, 1.948, 0.032, 0.014, 0.175, 0.014, 0.018, 4.9),
        (-0.048, 0.162, 1.948, -0.034, 0.014, 0.168, 0.014, -0.018, 6.1),
        (0.072, 0.142, 1.968, 0.036, 0.002, 0.148, 0.012, -0.016, 7.3),
        (-0.072, 0.142, 1.968, -0.036, 0.000, 0.152, 0.012, 0.018, 8.5),
        (0.088, 0.118, 1.992, 0.028, -0.010, 0.130, 0.011, 0.012, 9.1),
        (-0.088, 0.118, 1.992, -0.028, -0.010, 0.135, 0.011, -0.012, 9.4),
        # Drooping brine-soaked pirate mustache curls flanking the snarling jaw
        (0.032, 0.190, 2.006, 0.048, -0.006, 0.105, 0.011, 0.016, 9.7),
        (-0.032, 0.190, 2.006, -0.048, -0.006, 0.112, 0.011, -0.016, 10.9),
    ]
    for x0, y0, z0, dx, dy, lz, r0, cx, salt in beard_specs:
        pts = [
            Vector((x0, y0, z0)),
            Vector((x0 + dx * 0.45 + cx * 0.35, y0 + dy * 0.70, z0 - lz * 0.34)),
            Vector((x0 + dx * 0.80 - cx * 0.45, y0 + dy * 0.95, z0 - lz * 0.70)),
            Vector((x0 + dx + cx * 0.55, y0 + dy * 0.65, z0 - lz)),
        ]
        ws = [
            "head",
            "head",
            blend_w("head", "neck", 0.25),
            blend_w("head", "chest", 0.22),
        ]
        skin.tube(pts, [(r0, r0 * 0.78), (r0 * 0.82, r0 * 0.65), (r0 * 0.54, r0 * 0.44), (r0 * 0.18, r0 * 0.15)],
                  ws, sides=5, wobble=0.10, salt=salt)


# ---------------------------------------------------------------------------
# 2. Grand Broad-Brimmed Barnacle-Crusted Tricorne Admiral Hat + Plume


def build_tricorne_hat(coat: PartBuilder, brass: PartBuilder, skin: PartBuilder) -> None:
    """Iconic broad-brimmed upturned Tricorne Pirate Admiral Hat crowning the skull,
    complete with corroded gold brim piping, brass front cockade emblem, tattered
    sweeping feather plume, and encrusted volcanic barnacle colonies."""
    hat_c = Vector((0.0, 0.075, 2.135))
    # Slight dashing pirate tilt (~4 deg back-right)
    hat_q = Quaternion((0.0, 1.0, 0.0), 0.055) @ Quaternion((1.0, 0.0, 0.0), 0.050)

    def to_hat(p: Vector) -> Vector:
        return hat_c + hat_q @ p

    # A) Domed crown (sits tightly over the cranium, z_local = -0.02 .. +0.165)
    crown_rows = []
    for zl, rx, ry in (
        (-0.020, 0.128, 0.146),
        (0.035, 0.126, 0.142),
        (0.095, 0.118, 0.132),
        (0.142, 0.096, 0.108),
        (0.168, 0.052, 0.058),
    ):
        pts = [to_hat(Vector((rx * cos(tau * j / 18), ry * sin(tau * j / 18), zl))) for j in range(18)]
        crown_rows.append((pts, "head"))
    coat.loft(crown_rows, cap_start=True, cap_end=True)

    # B) Grand Sweeping 3-Pointed Upturned Tricorne Brim (watertight double-sided slab!)
    # Angles: pi/2 = +Y front prow! 7pi/6 = rear-right wing, 11pi/6 = rear-left wing!
    n_ang = 24
    brim_rings_top = []
    brim_rings_bot = []
    outer_edge_pts = []
    for ri, rad_f in enumerate((0.0, 0.42, 0.82, 1.0)):
        ring_t = []
        ring_b = []
        for j in range(n_ang):
            ang = tau * j / n_ang
            ca, sa = cos(ang), sin(ang)
            # 3-fold symmetry aligned so peaks sit at front (+Y, pi/2), rear-left (-150°), rear-right (-30°)
            # sin(3 * ang): at pi/2 -> sin(3pi/2) = -1; so -sin(3*ang) peaks at pi/2, 7pi/6, 11pi/6!
            tri_wave = -sin(3.0 * ang)  # +1 at the 3 pointed corners, -1 at the 3 upturned folded wings!
            # Wait: on a real Tricorne hat, the 3 CORNERS jut far OUT (front prow + two rear points),
            # while the 3 SIDES BETWEEN CORNERS fold sharply UPWARD against the crown!
            corner_ext = 0.075 * max(0.0, tri_wave) + 0.032 * max(0.0, sa)  # extra dramatic front warship prow!
            fold_up = 0.5 * (1.0 - tri_wave)  # 0 at corners, 1 on the 3 upturned cocked wings!

            r_inner_x, r_inner_y = 0.122, 0.138
            r_outer = 0.255 + corner_ext
            # Upturned wings curve inward slightly as they fold up like a true cocked tricorne!
            rad_eff = (r_inner_x + (r_outer - r_inner_x) * rad_f) * (1.0 - 0.18 * fold_up * (rad_f ** 1.3))
            ry_eff = (r_inner_y + (r_outer - r_inner_y) * rad_f) * (1.0 - 0.14 * fold_up * (rad_f ** 1.3))

            # Dramatic upward curl on the 3 folded sides + jaunty slight prow lift at front point!
            z_lift = 0.015 + (0.195 * (fold_up ** 1.15) + 0.072 * max(0.0, tri_wave)) * (rad_f ** 1.35)
            # Slight ragged weathered wave at outer rim
            tatter = 0.012 * sin(ang * 9.0 + 1.2) * (rad_f ** 2)
            px = rad_eff * ca
            py = ry_eff * sa
            pz = z_lift + tatter
            thick = 0.016 - 0.004 * rad_f
            pt_mid = to_hat(Vector((px, py, pz)))
            n_off = hat_q @ Vector((0.0, 0.0, thick * 0.5))
            ring_t.append(pt_mid + n_off)
            ring_b.append(pt_mid - n_off)
            if ri == 3:
                outer_edge_pts.append(pt_mid)
        brim_rings_top.append((ring_t, "head"))
        brim_rings_bot.append((ring_b, "head"))

    # Stitch top surface, outer rim, and bottom surface into one watertight tricorne brim!
    top_ids = [coat.add_ring(pts, w) for pts, w in brim_rings_top]
    bot_ids = [coat.add_ring(pts, w) for pts, w in brim_rings_bot]
    for i in range(len(top_ids) - 1):
        coat.bridge(top_ids[i], top_ids[i + 1])
        coat.bridge(bot_ids[i + 1], bot_ids[i])
    coat.bridge(top_ids[-1], bot_ids[-1])
    coat.bridge(bot_ids[0], top_ids[0])

    # C) Corroded Gold Trim Piping running cleanly along the entire outer Tricorne brim!
    trim_loop = outer_edge_pts + [outer_edge_pts[0]]
    brass.tube(trim_loop, [0.013] * len(trim_loop), "head", sides=5, cap_start=False, cap_end=False)

    # D) Ornate Brass Hatband + Pirate Emblem Cockade pinned at front-left upturned wing!
    band_pts = [to_hat(Vector((0.132 * cos(tau * j / 16), 0.148 * sin(tau * j / 16), 0.032))) for j in range(17)]
    brass.tube(band_pts, [0.012] * len(band_pts), "head", sides=4, cap_start=False, cap_end=False)
    cockade_c = to_hat(Vector((0.095, 0.145, 0.125)))
    brass.ellipsoid(cockade_c, (0.044, 0.016, 0.048), "head", segs=8, rings=4,
                    rot=Quaternion((0.0, 0.0, 1.0), -0.55))

    # E) Tattered Sweeping Admiral Plume arching back-left from the brass cockade!
    plume_specs = [
        # (offset_local, sweep_x, sweep_y, sweep_z, width, salt)
        (Vector((0.11, 0.11, 0.14)), 0.16, -0.34, 0.12, 0.056, 31.1),
        (Vector((0.12, 0.09, 0.12)), 0.21, -0.26, 0.05, 0.046, 32.3),
        (Vector((0.09, 0.12, 0.15)), 0.11, -0.38, 0.16, 0.040, 33.7),
    ]
    for p0_l, sx, sy, sz, fw, salt in plume_specs:
        pts_p = []
        rads_p = []
        for k in range(6):
            f = k / 5.0
            arch = sin(f * pi) * 0.085
            p_l = p0_l + Vector((sx * (f ** 1.15), sy * f, sz * f + arch - 0.10 * (f ** 2.4)))
            pts_p.append(to_hat(p_l))
            w_f = fw * sin(max(0.08, f) * pi * 0.92) * (1.0 - 0.22 * hash01(k * 4.3 + salt))
            rads_p.append((max(0.008, w_f), 0.007))
        skin.tube(pts_p, rads_p, "head", sides=4, hint=Vector((0.0, 0.0, 1.0)))

    # F) Barnacle Colonies encrusting the weathered Tricorne Hat!
    hat_barnacles = [
        (to_hat(Vector((-0.115, 0.135, 0.115))), hat_q @ Vector((-0.62, 0.65, 0.44)), 0.036, 0.058, 41.1),
        (to_hat(Vector((-0.155, 0.085, 0.135))), hat_q @ Vector((-0.78, 0.35, 0.52)), 0.028, 0.044, 42.3),
        (to_hat(Vector((-0.075, 0.175, 0.088))), hat_q @ Vector((-0.38, 0.82, 0.42)), 0.024, 0.038, 43.7),
        (to_hat(Vector((0.125, -0.095, 0.145))), hat_q @ Vector((0.68, -0.45, 0.58)), 0.034, 0.054, 44.9),
        (to_hat(Vector((0.085, -0.135, 0.165))), hat_q @ Vector((0.40, -0.68, 0.62)), 0.025, 0.040, 45.2),
        (to_hat(Vector((-0.045, -0.115, 0.162))), hat_q @ Vector((-0.25, -0.58, 0.78)), 0.028, 0.046, 46.6),
    ]
    for pos, nrm, br, bh, salt in hat_barnacles:
        coat.barnacle_cone(pos, nrm, br, bh, "head", sides=5, salt=salt)


# ---------------------------------------------------------------------------
# 3. Sweeping Waterlogged Admiral Greatcoat, Epaulettes, Brass Buttons, Whistle


def build_torso_greatcoat_and_whistle(
    coat: PartBuilder, brass: PartBuilder, skin: PartBuilder, iron: PartBuilder
) -> None:
    """Commanding double-breasted Admiral Greatcoat torso, flared upturned naval collar,
    sculpted overlapping lapels, wide leather sash + brass buckle, corroded brass buttons,
    braided gold shoulder epaulettes with tassels, cracked brass boatswain's whistle on
    chest chain, sweeping tattered coattails, and barnacle + kelp encrustations."""
    # A) Inner dark shirt/ribcage core & torso Greatcoat body (z = 1.06 .. 1.84)
    torso_specs = [
        # (z, yc, hx, yf, yb, weight, tag)
        (1.06, -0.02, 0.21, 0.15, 0.16, "hips", "pelvis_bot"),
        (1.16, -0.02, 0.24, 0.18, 0.18, "hips", "hip_cinch"),
        (1.26, -0.01, 0.23, 0.19, 0.18, blend_w("hips", "spine", 0.45), "waist_belt"),
        (1.38, 0.00, 0.26, 0.21, 0.19, "spine", "mid_torso"),
        (1.52, 0.02, 0.30, 0.23, 0.21, blend_w("spine", "chest", 0.55), "ribs"),
        (1.66, 0.04, 0.35, 0.24, 0.22, "chest", "pectorals"),
        (1.78, 0.04, 0.38, 0.22, 0.22, "chest", "shoulders"),
        (1.85, 0.04, 0.24, 0.15, 0.16, blend_w("chest", "neck", 0.30), "collar_base"),
    ]
    n_seg = 20
    rows = []
    for z, yc, hx, yf, yb, w, tag in torso_specs:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg
            ca, sa = cos(ang), sin(ang)
            exp = 0.84 if tag in ("pectorals", "shoulders", "ribs") else 0.92
            px = hx * math.copysign(abs(ca) ** exp, ca)
            py = yc + (yf if sa >= 0 else yb) * math.copysign(abs(sa) ** exp, sa)
            pz = z
            # Sculpted naval double-breasted coat placket ridge & subtle waist cinch
            if tag in ("mid_torso", "ribs", "pectorals") and sa > 0.35:
                placket = 0.020 * smoothstep(0.35, 0.85, sa) * (1.0 - 0.55 * math.exp(-((ca / 0.14) ** 2)))
                py += placket
            if tag == "waist_belt":
                px *= 0.96
                py -= 0.010 * abs(sa)
            # Subtle heavy damp wool folds on back
            if sa < -0.25 and tag in ("mid_torso", "ribs", "pectorals"):
                py -= 0.012 * cos(ca * pi * 3.0)
            pts.append(Vector((px, py, pz)))
        rows.append((pts, w))
    coat.loft(rows, cap_start=True, cap_end=True)

    # B) Wide Folded-Back Double-Breasted Admiral Lapels + Crisp Sculpted Gold Piping!
    for sx in (1.0, -1.0):
        lap_rows = []
        edge_pts = []
        for zi, (z, x_in, x_out, y_off) in enumerate((
            (1.32, 0.048, 0.112, 0.232),
            (1.48, 0.062, 0.175, 0.258),
            (1.64, 0.074, 0.228, 0.274),
            (1.78, 0.088, 0.212, 0.250),
        )):
            thick = 0.022
            pts = [
                Vector((sx * x_in, y_off + 0.006, z)),
                Vector((sx * ((x_in + x_out) * 0.52), y_off + 0.016, z)),
                Vector((sx * x_out, y_off - 0.024, z)),
                Vector((sx * x_out, y_off - 0.024 - thick, z)),
                Vector((sx * x_in, y_off - thick, z)),
            ]
            if sx < 0:
                pts.reverse()
            w = "spine" if zi == 0 else (blend_w("spine", "chest", 0.55) if zi == 1 else "chest")
            lap_rows.append((pts, w))
            edge_pts.append(Vector((sx * x_out, y_off - 0.022, z)))
        coat.loft(lap_rows, cap_start=True, cap_end=True)
        # Real sculpted corroded brass piping along the folded outer lapel edge (zero texture dots!)
        brass.tube(edge_pts, [0.0085] * len(edge_pts), ["spine", blend_w("spine", "chest", 0.55), "chest", "chest"], sides=4)

    # Smooth breeches pelvic gusset closing cleanly under the naval belt
    coat.ellipsoid(Vector((0.0, -0.02, 1.04)), (0.20, 0.16, 0.14), "hips", segs=10, rings=4)

    # C) Grand Upturned Flared Admiral Collar framing neck & skull jaw!
    col_rows = []
    for ci, (z, rx, ry, open_ang) in enumerate((
        (1.80, 0.155, 0.150, 0.58),
        (1.88, 0.178, 0.168, 0.64),
        (1.96, 0.210, 0.195, 0.72),
    )):
        pts = []
        n_c = 11
        thick = 0.020
        for pass_sign in (1.0, -1.0):
            seq = range(n_c) if pass_sign > 0 else range(n_c - 1, -1, -1)
            for k in seq:
                f = k / (n_c - 1)
                # Sweeps around back from front-left (+Y+X) to front-right (+Y-X)
                ang = (pi * 0.5 + open_ang) + f * (tau - 2.0 * open_ang)
                ca, sa = cos(ang), sin(ang)
                px = (rx + thick * 0.5 * pass_sign) * ca
                py = 0.055 + (ry + thick * 0.5 * pass_sign) * sa
                pz = z + 0.024 * max(0.0, -sa)  # higher standing collar behind head!
                pts.append(Vector((px, py, pz)))
        w = blend_w("chest", "neck", 0.35 if ci < 2 else 0.55)
        col_rows.append((pts, w))
    coat.loft(col_rows, cap_start=True, cap_end=True)

    # Gold trim piping along the top rim of the standing collar
    col_rim = []
    for k in range(11):
        f = k / 10.0
        ang = (pi * 0.5 + 0.72) + f * (tau - 1.44)
        ca, sa = cos(ang), sin(ang)
        col_rim.append(Vector((0.214 * ca, 0.055 + 0.198 * sa, 1.962 + 0.024 * max(0.0, -sa))))
    brass.tube(col_rim, [0.010] * len(col_rim), blend_w("chest", "neck", 0.45), sides=4)

    # D) Heavy Naval Waist Belt & Huge Corroded Brass Buckle!
    belt_pts = []
    for j in range(19):
        ang = tau * j / 18
        ca, sa = cos(ang), sin(ang)
        belt_pts.append(Vector((0.246 * ca, -0.01 + 0.205 * sa, 1.245 + 0.018 * ca)))
    coat.tube(belt_pts, [(0.022, 0.048)] * len(belt_pts), blend_w("hips", "spine", 0.35),
              sides=6, hint=Vector((0.0, 0.0, 1.0)), cap_start=False, cap_end=False)
    # Ornate heavy rectangular brass belt buckle front-center
    bk_c = Vector((0.0, 0.215, 1.248))
    bk_ring = [
        bk_c + Vector((-0.072, 0.0, -0.054)),
        bk_c + Vector((0.072, 0.0, -0.054)),
        bk_c + Vector((0.072, 0.0, 0.054)),
        bk_c + Vector((-0.072, 0.0, 0.054)),
        bk_c + Vector((-0.072, 0.0, -0.054)),
    ]
    brass.tube(bk_ring, [0.015] * len(bk_ring), blend_w("hips", "spine", 0.35), sides=5, flat=True)
    brass.tube([bk_c + Vector((-0.06, 0.008, 0.0)), bk_c + Vector((0.06, 0.008, 0.0))],
               [0.010, 0.010], blend_w("hips", "spine", 0.35), sides=4)

    # E) Double-Breasted Corroded Brass Admiral Buttons (10 gleaming buttons proud on lapels!)
    for sx in (1.0, -1.0):
        for bi, (bz, bx, by, w) in enumerate((
            (1.35, 0.086, 0.242, "spine"),
            (1.46, 0.112, 0.266, blend_w("spine", "chest", 0.35)),
            (1.56, 0.136, 0.280, blend_w("spine", "chest", 0.72)),
            (1.66, 0.158, 0.285, "chest"),
            (1.75, 0.168, 0.268, "chest"),
        )):
            brass.ellipsoid(Vector((sx * bx, by, bz)), (0.020, 0.014, 0.020), w, segs=6, rings=3)

    # F) Grand Braided Gold Shoulder Epaulettes seated 100% FLUSH on curved shoulders!
    for side, sx in (("l", 1.0), ("r", -1.0)):
        sh_b = f"shoulder_{side}"
        ua_b = f"upper_arm_{side}"
        ep_rows = []
        for ei, (fx, r_y, z_arch) in enumerate((
            (0.16, 0.068, 1.835),
            (0.25, 0.084, 1.862),
            (0.35, 0.106, 1.866),
            (0.43, 0.114, 1.838),
            (0.47, 0.092, 1.792),
        )):
            thick = 0.028 if ei >= 2 else 0.022
            pts = [
                Vector((sx * fx, 0.025 + r_y, z_arch + thick * 0.5)),
                Vector((sx * fx, 0.025, z_arch + thick * 0.85)),
                Vector((sx * fx, 0.025 - r_y, z_arch + thick * 0.5)),
                Vector((sx * fx, 0.025 - r_y, z_arch - thick * 0.55)),
                Vector((sx * fx, 0.025 + r_y, z_arch - thick * 0.55)),
            ]
            if sx < 0:
                pts.reverse()
            w = blend_w("chest", sh_b, 0.45) if ei < 2 else blend_w(sh_b, ua_b, 0.35 if ei < 4 else 0.60)
            ep_rows.append((pts, w))
        brass.loft(ep_rows, cap_start=True, cap_end=True)

        # Raised braided bullion horseshoe crescent ridge around outer epaulette rim
        rim_pts = []
        for k in range(7):
            a = -pi * 0.46 + pi * 0.92 * (k / 6.0)
            rim_pts.append(Vector((sx * (0.41 + 0.062 * cos(a)), 0.025 + 0.112 * sin(a), 1.844 - 0.042 * cos(a))))
        brass.tube(rim_pts, [0.021] * len(rim_pts), blend_w(sh_b, ua_b, 0.45), sides=5)

        # 7 Hanging Gold Bullion Fringe Tassels draping snugly over outer deltoid!
        for ti in range(7):
            a = -pi * 0.42 + pi * 0.84 * (ti / 6.0)
            t0 = Vector((sx * (0.42 + 0.056 * cos(a)), 0.025 + 0.104 * sin(a), 1.805 - 0.030 * cos(a)))
            t1 = t0 + Vector((sx * 0.022, 0.008 * sin(a), -0.068))
            t2 = t1 + Vector((sx * 0.006, 0.004 * sin(a), -0.064))
            brass.tube([t0, t1, t2], [0.012, 0.011, 0.007], blend_w(sh_b, ua_b, 0.65), sides=4)

    # G) Cracked Brass Boatswain's Whistle hanging proudly on a V-Chain across his Chest!
    chain_pts = [
        Vector((0.11, 0.215, 1.825)),
        Vector((0.085, 0.268, 1.720)),
        Vector((0.042, 0.286, 1.615)),
        Vector((0.000, 0.292, 1.545)),
        Vector((-0.042, 0.286, 1.615)),
        Vector((-0.085, 0.268, 1.720)),
        Vector((-0.11, 0.215, 1.825)),
    ]
    brass.tube(chain_pts, [0.0095] * len(chain_pts), "chest", sides=4)
    w_c = Vector((0.0, 0.304, 1.525))
    pipe_pts = [
        w_c + Vector((0.072, -0.002, 0.048)),
        w_c + Vector((0.026, 0.008, 0.018)),
        w_c + Vector((-0.016, 0.010, -0.016)),
        w_c + Vector((-0.048, 0.006, -0.042)),
    ]
    brass.tube(pipe_pts, [0.011, 0.012, 0.015, 0.013], "chest", sides=6)
    brass.ellipsoid(w_c + Vector((-0.055, 0.008, -0.048)), (0.030, 0.026, 0.030), "chest", segs=8, rings=4)
    brass.tube([w_c + Vector((-0.026, 0.002, -0.010)), w_c + Vector((-0.016, 0.008, -0.048))],
               [(0.016, 0.007), (0.020, 0.007)], "chest", sides=4, flat=True)

    # H) Grand Sweeping Flared Tattered Coattails (3 thick overlapping panels on coat_tail_l/r/b!)
    # Open in the front so cuffed boots & heroic legs stride cleanly through the tide!
    tail_panels = [
        # (ang_start, ang_end, top_z, bot_z, r_top, r_bot, bone_tail, salt)
        (-pi * 0.24, pi * 0.34, 1.24, 0.34, 0.255, 0.445, "coat_tail_l", 71.1),   # left sweeping wing
        (pi * 0.66, pi * 1.24, 1.24, 0.36, 0.255, 0.445, "coat_tail_r", 73.3),    # right sweeping wing
        (pi * 1.16, pi * 1.84, 1.24, 0.28, 0.245, 0.465, "coat_tail_b", 75.7),    # broad dramatic rear tail
    ]
    for a0, a1, tz, bz, rt, rb, tbone, salt in tail_panels:
        n_u = 7
        n_v = 7
        thick = 0.022
        t_rows = []
        for vi in range(n_v):
            fv = vi / (n_v - 1)
            pts = []
            for pass_sign in (1.0, -1.0):
                u_seq = range(n_u) if pass_sign > 0 else range(n_u - 1, -1, -1)
                for ui in u_seq:
                    fu = ui / (n_u - 1)
                    ang = a0 + (a1 - a0) * fu
                    ca, sa = cos(ang), sin(ang)
                    # Deep sculpted billowing greatcoat pleats + tattered sea-eaten jagged hem notches!
                    pleat = 0.038 * sin(fu * pi * 3.5 + salt) * (fv ** 1.1)
                    tatter = (0.14 * abs(sin(fu * pi * 4.2 + salt)) + 0.06 * hash01(ui * 6.1 + salt)) * (fv ** 1.9)
                    r_here = rt + (rb - rt) * (fv ** 0.92) + pleat + (thick * 0.5) * pass_sign
                    px = r_here * ca * 1.06
                    py = -0.02 + r_here * sa * 0.96
                    pz = tz + (bz - tz) * fv + tatter
                    pts.append(Vector((px, py, pz)))
            w = blend_w("hips", tbone, smoothstep(0.08, 0.55, fv))
            t_rows.append((pts, w))
        coat.loft(t_rows, cap_start=True, cap_end=True)

    # I) Barnacle Clusters & Draped Sea-Kelp Strips clinging to Shoulders, Back & Coattail Hem!
    coat_barnacles = [
        # Left upper shoulder & lapel crust
        (Vector((0.28, -0.14, 1.79)), Vector((0.48, -0.62, 0.62)), 0.038, 0.062, "chest", 81.1),
        (Vector((0.34, -0.10, 1.73)), Vector((0.72, -0.48, 0.50)), 0.030, 0.048, "shoulder_l", 82.2),
        (Vector((0.22, -0.18, 1.81)), Vector((0.32, -0.65, 0.68)), 0.028, 0.045, "chest", 83.3),
        # Right rear shoulder crust
        (Vector((-0.26, -0.16, 1.76)), Vector((-0.52, -0.68, 0.52)), 0.035, 0.056, "chest", 84.4),
        (Vector((-0.32, -0.12, 1.68)), Vector((-0.74, -0.52, 0.42)), 0.026, 0.042, "shoulder_r", 85.5),
        # Left & rear coattail lower hem barnacles
        (Vector((0.38, -0.06, 0.52)), Vector((0.88, -0.25, 0.40)), 0.032, 0.050, "coat_tail_l", 86.6),
        (Vector((0.35, -0.14, 0.46)), Vector((0.76, -0.48, 0.44)), 0.025, 0.038, "coat_tail_l", 87.7),
        (Vector((-0.36, -0.10, 0.55)), Vector((-0.86, -0.35, 0.36)), 0.030, 0.046, "coat_tail_r", 88.8),
        (Vector((0.08, -0.38, 0.44)), Vector((0.22, -0.88, 0.42)), 0.034, 0.052, "coat_tail_b", 89.9),
        (Vector((-0.10, -0.37, 0.48)), Vector((-0.28, -0.86, 0.42)), 0.026, 0.040, "coat_tail_b", 90.5),
    ]
    for pos, nrm, br, bh, bone, salt in coat_barnacles:
        coat.barnacle_cone(pos, nrm, br, bh, bone, sides=5, salt=salt)

    # Clinging wet sea-kelp ribbons draped FLUSH along shoulders, back & coattail hems!
    kelp_ribbons = [
        ([Vector((0.26, 0.16, 1.80)), Vector((0.24, 0.23, 1.66)), Vector((0.22, 0.24, 1.50)), Vector((0.18, 0.22, 1.36))],
         ["chest", "chest", blend_w("spine", "chest", 0.5), "spine"]),
        ([Vector((-0.26, -0.17, 1.79)), Vector((-0.27, -0.20, 1.60)), Vector((-0.24, -0.20, 1.40)), Vector((-0.21, -0.19, 1.24))],
         ["chest", "chest", "spine", "spine"]),
        ([Vector((0.36, 0.04, 0.86)), Vector((0.40, 0.03, 0.66)), Vector((0.43, 0.01, 0.45)), Vector((0.44, -0.01, 0.30))],
         "coat_tail_l"),
        ([Vector((-0.35, -0.04, 0.86)), Vector((-0.39, -0.07, 0.65)), Vector((-0.42, -0.09, 0.45)), Vector((-0.42, -0.11, 0.31))],
         "coat_tail_r"),
        ([Vector((0.12, -0.30, 0.82)), Vector((0.15, -0.36, 0.58)), Vector((0.16, -0.41, 0.36)), Vector((0.15, -0.44, 0.25))],
         "coat_tail_b"),
    ]
    for k_pts, k_w in kelp_ribbons:
        coat.tube(k_pts, [(0.042, 0.008), (0.038, 0.008), (0.030, 0.007), (0.012, 0.004)],
                  k_w, sides=4, hint=Vector((0.0, 1.0, 0.0)))
        for kp in k_pts:
            KELP_CENTERS.append((kp.x, kp.y, kp.z, 0.036))


# ---------------------------------------------------------------------------
# 4. Coat Sleeves, Flared Cuffs, Clawed Brine-Rotted Left Hand & Right Fist


def build_arms_and_hands(coat: PartBuilder, brass: PartBuilder, skin: PartBuilder) -> None:
    """Waterlogged Admiral Coat sleeves with wide flared gold-trimmed turnback cuffs,
    clawed brine-rotted left hand, and iron-gripping right hand."""
    for side, sx in (("l", 1.0), ("r", -1.0)):
        sh_b = f"shoulder_{side}"
        ua_b = f"upper_arm_{side}"
        la_b = f"lower_arm_{side}"
        h_b = f"hand_{side}"
        sh = Vector(JOINTS[ua_b][0])
        el = Vector(JOINTS[la_b][0])
        wr = Vector(JOINTS[h_b][0])
        ht = Vector(JOINTS[h_b][1])

        # Coat sleeve from shoulder seamlessly into wide flared turnback admiral cuff!
        sleeve_pts = [
            (Vector((sx * 0.24, 0.03, 1.76)), (0.105, 0.112), blend_w("chest", sh_b, 0.55)),
            (sh + Vector((sx * 0.02, 0.0, 0.01)), (0.108, 0.114), blend_w(sh_b, ua_b, 0.50)),
            (sh.lerp(el, 0.45), (0.094, 0.098), ua_b),
            (el, (0.088, 0.092), blend_w(ua_b, la_b, 0.50)),
            (el.lerp(wr, 0.42), (0.084, 0.088), la_b),
            (el.lerp(wr, 0.72), (0.092, 0.096), la_b),
            (el.lerp(wr, 0.92), (0.108, 0.112), blend_w(la_b, h_b, 0.25)),
        ]
        coat.tube([s[0] for s in sleeve_pts], [s[1] for s in sleeve_pts], [s[2] for s in sleeve_pts],
                  sides=10, hint=Vector((0.0, 1.0, 0.0)), wobble=0.03, salt=110.0 + sx)

        # Wide turned-back pirate Admiral Cuff + gold trim band + 2 brass cuff buttons
        c0 = el.lerp(wr, 0.56)
        c1 = el.lerp(wr, 0.88)
        coat.tube([c0, c0.lerp(c1, 0.5), c1],
                  [(0.114, 0.118), (0.118, 0.122), (0.116, 0.120)],
                  la_b, sides=10, hint=Vector((0.0, 1.0, 0.0)))
        # Brass cuff trim rings
        arm_dir = (wr - el).normalized()
        brass.tube([c0 - arm_dir * 0.010, c0 + arm_dir * 0.010], [0.119, 0.119], la_b, sides=10, hint=Vector((0.0, 1.0, 0.0)))
        brass.tube([c1 - arm_dir * 0.010, c1 + arm_dir * 0.010], [0.120, 0.120], la_b, sides=10, hint=Vector((0.0, 1.0, 0.0)))
        for bi in (0.64, 0.78):
            bp = el.lerp(wr, bi) + Vector((sx * 0.116, -0.015, 0.0))
            brass.ellipsoid(bp, (0.014, 0.014, 0.014), la_b, segs=5, rings=3)

        # Gaunt brine-rotted wrist & palm emerging from cuff
        skin.tube(
            [el.lerp(wr, 0.84), wr, wr.lerp(ht, 0.55), ht],
            [(0.062, 0.060), (0.056, 0.054), (0.066, 0.048), (0.056, 0.036)],
            [la_b, blend_w(la_b, h_b, 0.65), h_b, h_b],
            sides=8, hint=Vector((0.0, 1.0, 0.0)),
        )

        if side == "l":
            # Clawed brine-rotted left hand: 4 long wicked gnarled fingers + opposing thumb!
            finger_specs = [
                (-0.040, 0.025, 0.125, 0.52),
                (-0.012, 0.036, 0.142, 0.64),
                (0.018, 0.030, 0.134, 0.74),
                (0.044, 0.016, 0.108, 0.86),
            ]
            for ox, oy, flen, curl in finger_specs:
                f0 = ht + Vector((ox, oy, 0.015))
                f1 = f0 + Vector((ox * 0.12 - 0.015 * curl, 0.038, -flen * 0.48))
                f2 = f1 + Vector((-0.048 * curl, -0.012 * curl, -flen * 0.42))
                f3 = f2 + Vector((-0.026 * curl, -0.018 * curl, -flen * 0.22))  # razor bone claw tip!
                skin.tube([f0, f1, f2, f3], [0.015, 0.012, 0.0085, 0.003], h_b, sides=5)
            # Opposing gnarled clawed thumb
            t0 = wr.lerp(ht, 0.55) + Vector((-0.054, 0.034, 0.005))
            t1 = t0 + Vector((-0.036, 0.048, -0.042))
            t2 = t1 + Vector((0.014, 0.022, -0.044))
            skin.tube([t0, t1, t2], [0.017, 0.013, 0.004], h_b, sides=5)
        else:
            # Right hand: clenched undead fist wrapped around the Anchor-Halberd iron shaft!
            g_dir = ANCHOR_AXIS
            for off_s in (-0.058, -0.020, 0.018, 0.054):
                f0 = ANCHOR_GRIP + g_dir * off_s + Vector((-0.058, 0.0, 0.034))
                f1 = ANCHOR_GRIP + g_dir * off_s + Vector((-0.048, 0.0, -0.050))
                f2 = ANCHOR_GRIP + g_dir * off_s + Vector((0.036, 0.0, -0.044))
                skin.tube([f0, f1, f2], [0.018, 0.015, 0.010], h_b, sides=5)
            th_pts = [
                ANCHOR_GRIP + g_dir * (-0.045) + Vector((0.052, 0.0, 0.045)),
                ANCHOR_GRIP + g_dir * (0.008) + Vector((0.042, 0.0, 0.056)),
                ANCHOR_GRIP + g_dir * (0.048) + Vector((-0.015, 0.0, 0.048)),
            ]
            skin.tube(th_pts, [0.019, 0.015, 0.010], h_b, sides=5)


# ---------------------------------------------------------------------------
# 5. Breeches & Heavy Cuffed Pirate Sea-Boots (Flat-Planted at z = 0.002 m)


def build_legs_and_boots(coat: PartBuilder, brass: PartBuilder) -> None:
    """Waterlogged dark naval breeches & tall heavy cuffed leather pirate sea-boots
    with folded boot cuffs, thick treaded soles at z=0.002 m, and brass buckles."""
    for side, sx in (("l", 1.0), ("r", -1.0)):
        ul = f"upper_leg_{side}"
        ll = f"lower_leg_{side}"
        ft = f"foot_{side}"
        hip = Vector(JOINTS[ul][0])
        knee = Vector(JOINTS[ll][0])
        ankle = Vector(JOINTS[ft][0])

        # Continuous naval breeches + heavy sea-boot shaft
        leg_pts = [
            (hip + Vector((0.0, 0.0, 0.04)), (0.125, 0.132), blend_w("hips", ul, 0.55)),
            (hip.lerp(knee, 0.45), (0.118, 0.124), ul),
            (knee + Vector((0.0, 0.020, 0.010)), (0.104, 0.112), blend_w(ul, ll, 0.48)),
            (knee.lerp(ankle, 0.22), (0.108, 0.114), ll),
            (knee.lerp(ankle, 0.60), (0.095, 0.102), ll),
            (ankle + Vector((0.0, 0.0, 0.04)), (0.088, 0.096), blend_w(ll, ft, 0.35)),
            (ankle + Vector((0.0, 0.02, -0.02)), (0.088, 0.104), ft),
        ]
        coat.tube([s[0] for s in leg_pts], [s[1] for s in leg_pts], [s[2] for s in leg_pts],
                  sides=10, hint=Vector((0.0, 1.0, 0.0)), wobble=0.025, salt=150.0 + sx)

        # Wide Folded Pirate Sea-Boot Cuff right below the knee!
        c_top = knee.lerp(ankle, 0.06)
        c_bot = knee.lerp(ankle, 0.32)
        coat.tube([c_top, c_top.lerp(c_bot, 0.5), c_bot],
                  [(0.136, 0.144), (0.132, 0.138), (0.118, 0.124)],
                  ll, sides=10, hint=Vector((0.0, 1.0, 0.0)))

        # Heavy Cuffed Pirate Sea-Boot Foot planted solidly flat at z = 0.002 m!
        foot_rows = []
        f_specs = [
            (ankle.y - 0.115, 0.072, 0.002, 0.088),
            (ankle.y - 0.030, 0.092, 0.002, 0.132),
            (ankle.y + 0.075, 0.096, 0.002, 0.118),
            (ankle.y + 0.185, 0.098, 0.002, 0.092),
            (ankle.y + 0.255, 0.084, 0.004, 0.066),  # bold square pirate boot toe!
        ]
        for fy, fw, zb, zt in f_specs:
            pts = []
            for j in range(10):
                ang = tau * j / 10
                ca, sa = cos(ang), sin(ang)
                px = ankle.x + sx * 0.010 + fw * math.copysign(abs(ca) ** 0.82, ca)
                if sa < 0.0:
                    pz = zb + (zt - zb) * 0.14 * (1.0 + sa)
                else:
                    pz = zb + (zt - zb) * (0.14 + 0.86 * (sa ** 0.72))
                pts.append(Vector((px, fy, pz)))
            foot_rows.append((pts, ft))
        coat.loft(foot_rows, cap_start=True, cap_end=True)

        # Corroded Brass Boot Instep Buckle & Cuff Buckle!
        bk_p = Vector((ankle.x + sx * 0.010, ankle.y + 0.095, 0.118))
        brass.ellipsoid(bk_p, (0.048, 0.022, 0.026), ft, segs=6, rings=3)
        brass.ellipsoid(c_top.lerp(c_bot, 0.5) + Vector((sx * 0.132, 0.02, 0.0)),
                        (0.018, 0.034, 0.030), ll, segs=6, rings=3)


# ---------------------------------------------------------------------------
# 6. Massive Chained Rusted Iron Ship's Anchor-Halberd (on anchor_bone)


def build_anchor_halberd(iron: PartBuilder, brass: PartBuilder, coat: PartBuilder) -> None:
    """Colossal ~2.35 m forged rusted-iron Ship's Anchor-Halberd gripped in right hand
    (`anchor_bone`): heavy bevelled shaft, forged iron cross-stock, wicked central
    halberd boarding-pike spearhead, twin sweeping barbed crescent flukes, and heavy
    hanging iron link chain."""
    G = ANCHOR_GRIP
    U = ANCHOR_AXIS  # forward & slightly upward along shaft
    V = ANCHOR_UP    # fluke crescent sweep plane
    W = ANCHOR_SIDE  # cross-stock axis perpendicular to flukes

    # 1. Forged bevelled iron halberd-anchor shaft (~2.05 m + ring + spearhead = ~2.38 m!)
    shank_s = [-0.74, -0.56, -0.24, 0.00, 0.36, 0.78, 1.16, 1.34]
    shank_r = [
        (0.036, 0.036), (0.042, 0.042), (0.032, 0.034), (0.030, 0.032),
        (0.036, 0.040), (0.046, 0.052), (0.058, 0.068), (0.072, 0.082),
    ]
    iron.tube([G + U * s for s in shank_s], shank_r, "anchor_bone", sides=8, hint=W, super_exp=0.72, flat=True)

    # Corroded brass & iron reinforcement collars along shaft
    for cs, cr, use_brass in ((-0.54, 0.054, True), (-0.14, 0.046, True), (0.56, 0.058, False), (1.08, 0.076, True)):
        target = brass if use_brass else iron
        target.tube(
            [G + U * (cs - 0.038), G + U * cs, G + U * (cs + 0.038)],
            [(cr * 0.94, cr * 0.94), (cr, cr), (cr * 0.94, cr * 0.94)],
            "anchor_bone", sides=8, hint=W, super_exp=0.76, flat=True,
        )

    # 2. Heavy Forged Cross-Stock with bulbous iron end-knobs near butt
    stock_c = G + U * (-0.54)
    stock_span = [-0.36, -0.28, -0.10, 0.0, 0.10, 0.28, 0.36]
    stock_r = [(0.044, 0.044), (0.032, 0.036), (0.040, 0.044), (0.052, 0.052),
               (0.040, 0.044), (0.032, 0.036), (0.044, 0.044)]
    iron.tube([stock_c + W * t for t in stock_span], stock_r, "anchor_bone", sides=8, hint=U, super_exp=0.74, flat=True)
    for sgn in (-1.0, 1.0):
        iron.ellipsoid(stock_c + W * (sgn * 0.385), (0.050, 0.050, 0.050), "anchor_bone", segs=6, rings=3)

    # 3. Butt Mooring Ring
    iron.ellipsoid(G + U * (-0.78), (0.048, 0.048, 0.048), "anchor_bone", segs=6, rings=3)
    ring_c = G + U * (-0.88)
    iron.torus_link(ring_c, U, V, half_len=0.032, radius_ring=0.092, wire_r=0.024,
                    weight="anchor_bone", segs_ring=10, segs_wire=5)

    # 4. Wicked Forward Halberd Boarding-Pike Crown Spearhead!
    crown_c = G + U * 1.34
    spear_stations = [
        (-0.04, 0.068, 0.072),
        (0.08, 0.096, 0.050),
        (0.24, 0.064, 0.032),
        (0.42, 0.026, 0.016),
        (0.54, 0.006, 0.005),
    ]
    sp_rows = []
    for dist, hv, hw in spear_stations:
        c = crown_c + U * dist
        pts = [
            c + V * hv,
            c + V * (hv * 0.40) + W * hw,
            c - V * (hv * 0.40) + W * hw,
            c - V * hv,
            c - V * (hv * 0.40) - W * hw,
            c + V * (hv * 0.40) - W * hw,
        ]
        sp_rows.append((pts, "anchor_bone"))
    iron.loft(sp_rows, cap_start=True, cap_end=True, flat=True)

    # 5. Twin Sweeping Curved Anchor Arms + Razor Barbed Halberd Flukes!
    for vs in (1.0, -1.0):
        arm_pts = []
        arm_rad = []
        steps = 8
        for k in range(steps + 1):
            f = k / steps
            s_along = 1.34 + 0.05 * sin(f * pi) - 0.54 * (f ** 1.62)
            v_out = vs * (0.05 + 0.46 * sin(f * pi * 0.64))
            arm_pts.append(G + U * s_along + V * v_out)
            r_main = 0.074 * (1.0 - 0.44 * f)
            arm_rad.append((r_main * 0.80, r_main))
        iron.tube(arm_pts, arm_rad, "anchor_bone", sides=8, hint=W, super_exp=0.72, flat=True)

        # Wicked barbed arrow-fluke axe blade welded onto arm tip
        tip_base = arm_pts[-2]
        tip_end = arm_pts[-1]
        fluke_dir = (tip_end - tip_base).normalized()
        fluke_out = W.cross(fluke_dir).normalized()
        if fluke_out.dot(V * vs) < 0:
            fluke_out = -fluke_out
        fluke_stations = [
            (-0.10, 0.055, 0.036),
            (0.02, 0.148, 0.044),
            (0.14, 0.112, 0.034),
            (0.26, 0.048, 0.020),
            (0.35, 0.008, 0.008),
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
                c - fluke_out * (ht * 0.68),
            ]
            f_rows.append((pts, "anchor_bone"))
        iron.loft(f_rows, cap_start=True, cap_end=True, flat=True)

    # Small barnacles encrusted onto anchor crown
    coat.barnacle_cone(crown_c + W * 0.065 + V * 0.03, W + V * 0.4, 0.040, 0.062, "anchor_bone", sides=5, salt=95.1)
    coat.barnacle_cone(crown_c - W * 0.058 + V * 0.06, -W + V * 0.5, 0.032, 0.048, "anchor_bone", sides=5, salt=96.2)

    # 6. Heavy Hanging Iron Link Chain looping from mooring ring & draped along shaft/forearm!
    # A) Compact hanging link drape from butt mooring ring back toward stock (6 interlocking links)
    chain_start = ring_c - U * 0.075
    for ci in range(6):
        f = ci / 5.0
        c_pos = chain_start + U * (0.058 * ci) - V * (0.085 * sin(f * pi) + 0.032) + W * (0.045 * sin(f * pi))
        major = (U * 0.85 - V * (0.52 * cos(f * pi))).normalized()
        minor = W if ci % 2 == 0 else V
        iron.torus_link(c_pos, major, minor, half_len=0.026, radius_ring=0.036, wire_r=0.013,
                        weight="anchor_bone", segs_ring=8, segs_wire=5)

    # B) Tight spiral chain wrapped FLUSH around right flared cuff/wrist (7 interlocking links)
    el_r = Vector(JOINTS["lower_arm_r"][0])
    wr_r = Vector(JOINTS["hand_r"][0])
    arm_dir = (wr_r - el_r).normalized()
    arm_u, arm_v = frame_basis(arm_dir, Vector((0.0, 1.0, 0.0)))
    for ci in range(7):
        f = 0.58 + 0.052 * ci
        theta = ci * 0.92
        rad = 0.120
        rad_out = (arm_u * cos(theta) + arm_v * sin(theta)).normalized()
        tang = (-arm_u * sin(theta) + arm_v * cos(theta) + arm_dir * 0.18).normalized()
        c_pos = el_r.lerp(wr_r, f) + rad_out * rad
        minor = arm_dir if ci % 2 == 0 else rad_out
        iron.torus_link(c_pos, tang, minor, half_len=0.022, radius_ring=0.030, wire_r=0.011,
                        weight="lower_arm_r", segs_ring=8, segs_wire=5)


# ---------------------------------------------------------------------------
# Assemble Geometry & Armature


def build_geometry() -> tuple[bpy.types.Object, float]:
    parts = {m: PartBuilder(m) for m in MAT_ORDER}
    build_head_and_beard(parts[MAT_SKIN], parts[MAT_EYE])
    build_tricorne_hat(parts[MAT_COAT], parts[MAT_BRASS], parts[MAT_SKIN])
    build_torso_greatcoat_and_whistle(parts[MAT_COAT], parts[MAT_BRASS], parts[MAT_SKIN], parts[MAT_IRON])
    build_arms_and_hands(parts[MAT_COAT], parts[MAT_BRASS], parts[MAT_SKIN])
    build_legs_and_boots(parts[MAT_COAT], parts[MAT_BRASS])
    build_anchor_halberd(parts[MAT_IRON], parts[MAT_BRASS], parts[MAT_COAT])

    objs = []
    for m_name in MAT_ORDER:
        mat = bpy.data.materials.new(m_name)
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

    # Clamp any tiny sub-zero rest noise cleanly onto z >= 0.001
    min_z = min(v.co.z for v in mesh_obj.data.vertices)
    if min_z < 0.001:
        shift = 0.002 - min_z
        for v in mesh_obj.data.vertices:
            if v.co.z < 0.02:
                v.co.z += shift
        mesh_obj.data.update()

    peak_z = max(v.co.z for v in mesh_obj.data.vertices)
    shoulder_h = max(v.co.z for v in mesh_obj.data.vertices if 0.25 < abs(v.co.x) < 0.52 and -0.15 < v.co.y < 0.25 and v.co.z < 2.00)
    tris = len(mesh_obj.data.polygons)
    print(f"SEA_CAPTAIN_MESH verts={len(mesh_obj.data.vertices)} tris={tris} peak_z={peak_z:.3f} shoulder_h={shoulder_h:.3f}")
    return mesh_obj, float(shoulder_h)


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
            bone.tail = (0.0, 0.0, 0.20)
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
# 1024x1024 Rest-Space Procedural PBR Baking (Blender 5.1 Compliant!)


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


def voronoi_3d(p: np.ndarray, freq: float, seed: int) -> tuple[np.ndarray, np.ndarray]:
    q = p * np.float32(freq)
    base = np.floor(q).astype(np.int32)
    f1 = np.full(len(q), 9.0, dtype=np.float32)
    f2 = np.full(len(q), 9.0, dtype=np.float32)
    lut = np.random.default_rng(seed).uniform(0.12, 0.88, (4096, 3)).astype(np.float32)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            for oz in (-1, 0, 1):
                cx, cy, cz = base[:, 0] + ox, base[:, 1] + oy, base[:, 2] + oz
                h = ((cx * 73856093) ^ (cy * 19349663) ^ (cz * 83492791)) & 4095
                dx = q[:, 0] - cx - lut[h, 0]
                dy = q[:, 1] - cy - lut[h, 1]
                dz = q[:, 2] - cz - lut[h, 2]
                d = dx * dx + dy * dy + dz * dz
                f2 = np.minimum(f2, np.maximum(f1, d))
                f1 = np.minimum(f1, d)
    s1 = np.sqrt(f1)
    return s1, np.sqrt(f2) - s1


def mix_rgb(a: tuple[float, float, float], b: tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    t = np.clip(t, 0.0, 1.0)[..., None]
    ca = np.array(a, dtype=np.float32)
    cb = np.array(b, dtype=np.float32)
    return ca + (cb - ca) * t


def sphere_mask(p: np.ndarray, centers: list[tuple[float, float, float, float]], softness: float = 0.25) -> np.ndarray:
    mask = np.zeros(len(p), dtype=np.float32)
    if not centers:
        return mask
    for cx, cy, cz, rad in centers:
        dx = p[:, 0] - cx
        dy = p[:, 1] - cy
        dz = p[:, 2] - cz
        d = np.sqrt(dx * dx + dy * dy + dz * dz)
        m = field._smoothstep(rad, rad * (1.0 - softness), d)
        mask = np.maximum(mask, m)
    return mask


def sample_surface(mat_name: str, p: np.ndarray, nrm: np.ndarray, curv: np.ndarray) -> dict[str, np.ndarray | None]:
    tab = field._table(SEED + (hash(mat_name) & 0xFFFF))
    sm = field._smoothstep
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    nz = nrm[:, 2]
    cavity = sm(0.06, -0.72, curv)
    ridge = sm(0.12, 0.85, curv)

    broad = field._fbm3(p, (3.2, 3.2, 3.2), SEED + 11, tab, 3)
    med = field._fbm3(p, (14.0, 14.0, 14.0), SEED + 29, tab, 3)
    fine = field._fbm3(p, (54.0, 54.0, 54.0), SEED + 47, tab, 2)
    micro = field._value3(p, (170.0, 170.0, 170.0), SEED + 71, tab)

    if mat_name == MAT_COAT:
        # Salt-stained waterlogged dark navy-black Admiral wool + wet dark leather sea-boots
        # + gold lapel/hem trim + calcified barnacle encrustation + dark sea-kelp ribbons!
        q_w = p + 0.010 * (med[:, None] - 0.5)
        warp = 0.5 + 0.5 * np.sin((q_w[:, 0] + q_w[:, 1]) * 540.0 + 2.5 * fine)
        weft = 0.5 + 0.5 * np.sin(q_w[:, 2] * 540.0 + 2.5 * fine)
        weave = 0.55 * np.maximum(warp, weft) + 0.45 * (warp * weft)
        folds = field._fbm3(p, (6.0, 6.0, 2.5), SEED + 113, tab, 3)

        # Deep navy-black wool greatcoat base
        navy_col = mix_rgb((0.032, 0.052, 0.088), (0.085, 0.130, 0.190), 0.50 * broad + 0.30 * folds + 0.20 * weave)
        # Waterlogged leather boots (z < 0.62 and inside leg column |x| < 0.30) & waist belt
        is_boot = sm(0.62, 0.54, z) * sm(0.32, 0.26, np.abs(x))
        is_belt = sm(1.19, 1.22, z) * sm(1.31, 1.27, z) * sm(0.30, 0.23, np.abs(x))
        leather_mask = np.clip(np.maximum(is_boot, is_belt), 0.0, 1.0)
        leather_col = mix_rgb((0.055, 0.042, 0.034), (0.145, 0.105, 0.075), 0.55 * med + 0.45 * ridge)
        col = navy_col * (1.0 - leather_mask[:, None]) + leather_col * leather_mask[:, None]

        # Salt-stain tidal crusting on lower hem & coat shoulders
        salt_noise = field._fbm3(q_w, (9.0, 9.0, 16.0), SEED + 131, tab, 3)
        salt_mask = np.clip(
            (sm(0.66, 0.32, z) * sm(0.50, 0.75, salt_noise) * 0.55
             + sm(0.45, 0.85, nz) * sm(0.58, 0.80, salt_noise) * 0.38),
            0.0, 0.52,
        ) * (1.0 - leather_mask * 0.5)
        col = col * (1.0 - salt_mask[:, None]) + np.array((0.46, 0.50, 0.49), np.float32) * salt_mask[:, None]

        # Subtle corroded gold brocade weathering along lowest ragged coattail hem edge (band, zero dots!)
        hem_gold = sm(0.42, 0.34, z) * sm(0.24, 0.30, z) * sm(0.32, 0.38, np.sqrt(x * x + y * y)) * sm(0.45, 0.72, fine) * (1.0 - is_boot)
        gold_col = mix_rgb((0.40, 0.30, 0.10), (0.68, 0.52, 0.18), 0.5 * med + 0.5 * ridge)
        col = col * (1.0 - hem_gold[:, None] * 0.55) + gold_col * (hem_gold[:, None] * 0.55)

        # Clinging dark glistening sea-kelp strips (tight radius)
        kelp_mask = sphere_mask(p, KELP_CENTERS, 0.22)
        kelp_col = mix_rgb((0.03, 0.10, 0.05), (0.11, 0.20, 0.09), 0.55 * med + 0.45 * fine)
        col = col * (1.0 - kelp_mask[:, None]) + kelp_col * kelp_mask[:, None]

        # Calcified porous pale ochre barnacle cones strictly on the sculpted shells!
        barn_mask = sphere_mask(p, BARNACLE_CENTERS, 0.18)
        barn_col = mix_rgb((0.40, 0.35, 0.24), (0.74, 0.68, 0.54), 0.45 * broad + 0.55 * ridge)
        barn_col *= (1.0 - 0.65 * cavity)[:, None]
        col = col * (1.0 - barn_mask[:, None]) + barn_col * barn_mask[:, None]

        # Deep damp cavity darkening & wet water-line boots
        wet_low = sm(0.45, 0.05, z)
        col *= np.clip(0.92 + 0.24 * (folds - 0.5) - 0.44 * cavity - 0.26 * wet_low + 0.08 * (micro - 0.5), 0.14, 1.18)[:, None]

        height = np.clip(
            0.48 + 0.16 * (weave - 0.5) * (1.0 - leather_mask) + 0.22 * (folds - 0.5)
            + 0.18 * (med - 0.5) * barn_mask - 0.20 * cavity + 0.06 * (micro - 0.5),
            0.0, 1.0,
        )
        metallic = np.clip(hem_gold * 0.48, 0.0, 0.65)
        rough = np.clip(
            0.78 - 0.26 * leather_mask - 0.24 * wet_low - 0.32 * kelp_mask - 0.22 * hem_gold
            + 0.16 * salt_mask + 0.10 * barn_mask + 0.08 * (1.0 - weave),
            0.24, 0.94,
        )
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    if mat_name == MAT_SKIN:
        # Bloated pallid drowned greenish-grey bone/rot, exposed ivory skull/teeth/claws,
        # dark brine-matted beard hair tendrils, and weathered feather plume!
        wrinkle = field._ridged(field._fbm3(p, (8.0, 8.0, 18.0), SEED + 211, tab, 3))
        striate = field._fbm3(p, (36.0, 36.0, 6.0), SEED + 223, tab, 2)

        # Base pallid drowned greenish-grey skull & gaunt rotting skin
        col = mix_rgb((0.18, 0.23, 0.21), (0.44, 0.49, 0.43), 0.48 * broad + 0.32 * med + 0.20 * ridge)
        # Exposed yellowed bone-ivory highlights on brow, cheekbones, teeth & claws
        is_teeth = sm(1.96, 1.975, z) * sm(2.025, 2.008, z) * sm(0.055, 0.038, np.abs(x)) * sm(0.16, 0.18, y)
        bone_hl = np.clip(ridge * 0.55 + is_teeth * 0.90, 0.0, 1.0)
        col = col * (1.0 - 0.68 * bone_hl[:, None]) + np.array((0.76, 0.74, 0.60), np.float32) * (0.68 * bone_hl[:, None])

        # Deep pitch-shadowed hollow orbital eye sockets & sunken nasal cavity!
        eye_l_d = np.sqrt((x - 0.046) ** 2 + (y - 0.180) ** 2 + (z - 2.072) ** 2)
        eye_r_d = np.sqrt((x + 0.046) ** 2 + (y - 0.180) ** 2 + (z - 2.072) ** 2)
        nose_d = np.sqrt(x ** 2 + (y - 0.190) ** 2 + (z - 2.032) ** 2)
        socket_dark = np.maximum(np.maximum(sm(0.048, 0.020, eye_l_d), sm(0.048, 0.020, eye_r_d)), sm(0.026, 0.010, nose_d))
        bruise = np.clip(0.55 * cavity + 0.90 * socket_dark + 0.25 * sm(0.2, -0.5, nz), 0.0, 1.0)
        col = col * (1.0 - 0.80 * bruise[:, None]) + np.array((0.03, 0.05, 0.05), np.float32) * (0.80 * bruise[:, None])

        # Dark brine-matted beard tendrils (hanging z = 1.68 .. 1.96, y > 0.11, |x| < 0.14)
        is_beard = sm(1.98, 1.92, z) * sm(1.64, 1.72, z) * sm(0.11, 0.15, y) * sm(0.16, 0.11, np.abs(x))
        beard_col = mix_rgb((0.05, 0.08, 0.07), (0.16, 0.21, 0.17), 0.55 * striate + 0.45 * fine)
        col = col * (1.0 - is_beard[:, None] * 0.88) + beard_col * (is_beard[:, None] * 0.88)

        # Tattered weathered feather plume atop the Tricorne Hat (z > 2.20)
        is_plume = sm(2.19, 2.23, z)
        plume_col = mix_rgb((0.20, 0.28, 0.26), (0.58, 0.65, 0.58), 0.50 * striate + 0.50 * fine)
        col = col * (1.0 - is_plume[:, None]) + plume_col * is_plume[:, None]

        height = np.clip(0.50 + 0.22 * (wrinkle - 0.5) + 0.18 * (striate - 0.5) * (is_beard + is_plume)
                         - 0.22 * cavity + 0.08 * (micro - 0.5), 0.0, 1.0)
        rough = np.clip(0.56 + 0.20 * cavity - 0.14 * is_beard - 0.12 * is_teeth + 0.14 * is_plume, 0.34, 0.88)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    if mat_name == MAT_IRON:
        # Pitted corroded forged iron anchor-halberd & hanging chains
        pit_d, _ = voronoi_3d(p, 24.0, SEED + 313)
        pit_s, _ = voronoi_3d(p, 68.0, SEED + 331)
        hammer = field._ridged(field._fbm3(p, (22.0, 22.0, 22.0), SEED + 347, tab, 3))
        streak = field._fbm3(p, (20.0, 20.0, 5.0), SEED + 353, tab, 2)

        rust = sm(0.42, 0.72, 0.48 * broad + 0.30 * med + 0.22 * streak + 0.38 * cavity - 0.42 * ridge)
        verd = sm(0.56, 0.78, 0.52 * med + 0.30 * streak + 0.35 * cavity - 0.28 * ridge) * (1.0 - 0.45 * rust)

        iron_c = mix_rgb((0.11, 0.125, 0.145), (0.34, 0.37, 0.40), np.clip(0.35 * hammer + 0.65 * ridge, 0.0, 1.0))
        rust_c = mix_rgb((0.28, 0.11, 0.045), (0.56, 0.24, 0.08), 0.55 * fine + 0.45 * pit_d)
        verd_c = mix_rgb((0.14, 0.36, 0.30), (0.28, 0.58, 0.49), 0.50 * med + 0.50 * fine)

        col = iron_c * (1.0 - rust[:, None]) + rust_c * rust[:, None]
        col = col * (1.0 - verd[:, None]) + verd_c * verd[:, None]
        pit = sm(0.32, 0.09, pit_d) * 0.6 + sm(0.28, 0.08, pit_s) * 0.4
        col *= np.clip(1.0 - 0.40 * cavity - 0.26 * pit + 0.10 * (micro - 0.5), 0.16, 1.20)[:, None]

        height = np.clip(0.54 + 0.16 * (hammer - 0.5) - 0.30 * pit - 0.14 * cavity + 0.06 * (micro - 0.5), 0.0, 1.0)
        corrode = np.clip(rust + verd, 0.0, 1.0)
        metallic = np.clip(0.88 - 0.76 * corrode + 0.08 * ridge - 0.16 * pit, 0.08, 0.94)
        rough = np.clip(0.32 + 0.50 * corrode + 0.16 * pit - 0.10 * ridge + 0.06 * (micro - 0.5), 0.24, 0.92)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    if mat_name == MAT_BRASS:
        # Oxidized verdigris antique nautical admiral brass (buttons, whistle, epaulettes, hat trim)
        hammer = field._ridged(field._fbm3(p, (28.0, 28.0, 28.0), SEED + 419, tab, 3))
        verdigris = sm(0.46, 0.76, 0.52 * cavity + 0.34 * broad + 0.24 * med - 0.44 * ridge)

        brass_c = mix_rgb((0.46, 0.33, 0.11), (0.86, 0.68, 0.28), np.clip(0.45 * hammer + 0.55 * ridge, 0.0, 1.0))
        verd_c = mix_rgb((0.12, 0.38, 0.32), (0.28, 0.62, 0.52), 0.55 * fine + 0.45 * med)
        col = brass_c * (1.0 - verdigris[:, None] * 0.78) + verd_c * (verdigris[:, None] * 0.78)
        col *= np.clip(1.0 - 0.32 * cavity + 0.08 * (micro - 0.5), 0.24, 1.18)[:, None]

        height = np.clip(0.52 + 0.18 * (hammer - 0.5) + 0.10 * (med - 0.5) * verdigris - 0.14 * cavity, 0.0, 1.0)
        metallic = np.clip(0.92 - 0.78 * verdigris, 0.12, 0.96)
        rough = np.clip(0.24 + 0.56 * verdigris - 0.08 * ridge + 0.06 * (micro - 0.5), 0.18, 0.88)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    # MAT_EYE: Ghostly spectral seafoam teal #48ffb8 -> (0.282, 1.0, 0.722)
    core = np.clip(0.60 + 0.40 * fine + 0.25 * ridge, 0.0, 1.0)
    seafoam = mix_rgb((0.16, 0.82, 0.58), (0.45, 1.00, 0.82), core)
    # Exact #48ffb8 tint anchor
    emit = np.clip(seafoam * 0.65 + np.array((0.282, 1.000, 0.722), np.float32) * 0.35, 0.0, 1.0)
    return dict(
        albedo=np.clip(emit * 0.85, 0.0, 1.0),
        height=np.clip(0.50 + 0.10 * (fine - 0.5), 0.0, 1.0),
        roughness=np.full(len(p), 0.14, dtype=np.float32),
        metallic=None,
        emission=emit,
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
    """Blender 5.1 safe PBR texture packing with strictly lowercase filenames."""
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
    # CRITICAL Blender 5.1 gotcha: set colorspace BEFORE foreach_set!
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
        MAT_COAT: 2.9,
        MAT_SKIN: 2.7,
        MAT_IRON: 3.5,
        MAT_BRASS: 2.6,
        MAT_EYE: 1.0,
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

        # Normal map vertical flip for Blender bottom-up image coordinates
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
        bsdf.inputs["Specular IOR Level"].default_value = 0.48 if mat_name in (MAT_BRASS, MAT_IRON) else 0.38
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
            bsdf.inputs["Emission Strength"].default_value = 5.4

        print(f"BAKE {mat_name} size={size} covered={int(np.count_nonzero(cov2))} alb_mean={albedo2.mean(axis=(0,1)).round(3).tolist()}")


# ---------------------------------------------------------------------------
# Pose Helpers & Analytic Zero-Skate Leg IK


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


def set_hips_offset(rig: bpy.types.Object, offset: Vector) -> None:
    pb = rig.pose.bones["hips"]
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
    ul_name, ll_name, ft_name = f"upper_leg_{side}", f"lower_leg_{side}", f"foot_{side}"
    ul_pb = rig.pose.bones[ul_name]
    ll_pb = rig.pose.bones[ll_name]
    ft_pb = rig.pose.bones[ft_name]

    hip = ul_pb.matrix.translation.copy()
    d = Vector((0.0, ankle_goal.y - hip.y, ankle_goal.z - hip.z))
    l1 = bone_len(ul_name)
    l2 = bone_len(ll_name)
    dist = max(0.01, min(d.length, l1 + l2 - 0.004))
    u = d.normalized() if d.length > 1e-6 else Vector((0.0, 0.0, -1.0))
    along = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = sqrt(max(0.0, l1 * l1 - along * along))
    fwd_normal = Vector((0.0, -u.z, u.y))
    knee = hip + u * along + fwd_normal * h

    phi1 = atan2(knee.y - hip.y, hip.z - knee.z)
    phi2 = atan2(ankle_goal.y - knee.y, knee.z - ankle_goal.z)
    r1 = rest_sagittal_angle(ul_name)
    r2 = rest_sagittal_angle(ll_name)

    q_ul = Quaternion((1.0, 0.0, 0.0), phi1 - r1)
    q_ll = Quaternion((1.0, 0.0, 0.0), phi2 - r2)
    q_ft = Quaternion((1.0, 0.0, 0.0), foot_pitch)

    set_world_delta(ul_pb, parent_q.inverted() @ q_ul)
    set_world_delta(ll_pb, q_ul.inverted() @ q_ll)
    set_world_delta(ft_pb, q_ll.inverted() @ q_ft)

    bpy.context.view_layer.update()
    solved_ankle = ft_pb.matrix.translation
    return float(Vector((0.0, solved_ankle.y - ankle_goal.y, solved_ankle.z - ankle_goal.z)).length)


def gait_foot(phase: float, offset: float, stride: float, duty: float, clearance: float) -> tuple[float, float, float, bool]:
    q = (phase - offset) % 1.0
    half = stride * duty * 0.5
    if q < duty:
        t = q / duty
        return half - 2.0 * half * t, 0.0, 0.0, True
    t = (q - duty) / (1.0 - duty)
    ease = smoothstep(0.0, 1.0, t)
    lift = clearance * (sin(pi * t) ** 1.15)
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
# 10 Authored 60 Hz Skeletal Boss Animations


def base_pose() -> dict:
    return {
        "hips_offset": Vector((0.0, 0.0, 0.0)),
        "hips_rot": (0.0, 0.0, 0.0),
        "spine": (0.0, 0.0, 0.0),
        "chest": (0.0, 0.0, 0.0),
        "neck": (0.0, 0.0, 0.0),
        "head": (0.0, 0.0, 0.0),
        "shoulder_l": (0.0, 0.0, 0.0),
        "upper_arm_l": (0.0, 0.0, 0.0),
        "lower_arm_l": (0.0, 0.0, 0.0),
        "hand_l": (0.0, 0.0, 0.0),
        "shoulder_r": (0.0, 0.0, 0.0),
        "upper_arm_r": (0.0, 0.0, 0.0),
        "lower_arm_r": (0.0, 0.0, 0.0),
        "hand_r": (0.0, 0.0, 0.0),
        "anchor": (0.0, 0.0, 0.0),
        "coat_tail_l": (0.0, 0.0, 0.0),
        "coat_tail_r": (0.0, 0.0, 0.0),
        "coat_tail_b": (0.0, 0.0, 0.0),
        "feet": {"l": (0.0, 0.0, 0.0, True), "r": (0.0, 0.0, 0.0, True)},
        "solve_feet": True,
        "leg_fold": None,
        "anchor_flat_blend": 0.0,
    }


def pose_idle(t: float) -> dict:
    """Menacing admiral breathing, massive anchor resting low, subtle sea-deck sway."""
    p = (t / CLIP_SPECS["idle"]["duration"]) % 1.0
    b = sin(tau * p)
    c = cos(tau * p)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.022 * c, 0.0, -0.024 + 0.015 * b)),
        "hips_rot": (-0.025 + 0.016 * b, 0.035 * c, 0.028 * c),
        "spine": (-0.020 + 0.025 * b, 0.015 * c, -0.012 * c),
        "chest": (-0.025 + 0.036 * b, 0.020 * c, -0.015 * c),
        "neck": (0.025 - 0.020 * b, -0.03 * c, 0.0),
        "head": (0.035 - 0.028 * b, 0.12 * b, 0.035 * c),
        "shoulder_l": (0.0, 0.0, -0.03 - 0.028 * b),
        "upper_arm_l": (0.10 + 0.04 * b, 0.06, -0.14 - 0.03 * b),
        "lower_arm_l": (0.34 + 0.06 * b, 0.0, 0.0),
        "hand_l": (0.12, 0.0, 0.0),
        "shoulder_r": (0.0, 0.0, 0.04 + 0.028 * b),
        "upper_arm_r": (-0.06 - 0.03 * b, -0.05, 0.10 + 0.02 * b),
        "lower_arm_r": (0.16 + 0.04 * b, 0.0, 0.0),
        "hand_r": (-0.04, 0.0, 0.0),
        "anchor": (-0.30 - 0.028 * b, 0.03 * c, 0.04 * b),
        "coat_tail_l": (0.04 * b, 0.0, -0.05 - 0.04 * c),
        "coat_tail_r": (0.04 * b, 0.0, 0.05 - 0.04 * c),
        "coat_tail_b": (-0.06 - 0.04 * b, 0.0, 0.03 * c),
    })
    return v


def pose_walk(t: float) -> dict:
    """Commanding heavy admiral march (1.15s, stride 1.90m, 1.65 m/s)."""
    spec = CLIP_SPECS["walk"]
    p = (t / spec["duration"]) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.036 * step_c, 0.01, -0.145 + 0.030 * dbl)),
        "hips_rot": (-0.07 + 0.022 * dbl, -0.14 * step, 0.065 * step),
        "spine": (-0.04, 0.06 * step, -0.03 * step),
        "chest": (-0.05, 0.12 * step, -0.04 * step),
        "neck": (0.05, -0.05 * step, 0.015 * step),
        "head": (0.06, -0.07 * step, 0.02 * step),
        "shoulder_l": (0.0, 0.06 * step, -0.05),
        "upper_arm_l": (0.16 - 0.36 * step, 0.05, -0.16),
        "lower_arm_l": (0.38 + 0.16 * max(0.0, -step), 0.0, 0.0),
        "hand_l": (0.10, 0.0, 0.0),
        "shoulder_r": (0.0, -0.04 * step, 0.06),
        "upper_arm_r": (-0.08 + 0.16 * step, -0.06, 0.12),
        "lower_arm_r": (0.16 + 0.06 * step_c, 0.0, 0.0),
        "anchor": (-0.22 - 0.05 * step_c, -0.05 * step, 0.05 * step),
        "coat_tail_l": (0.16 * step - 0.10, 0.0, -0.10 - 0.06 * step_c),
        "coat_tail_r": (-0.16 * step - 0.10, 0.0, 0.10 - 0.06 * step_c),
        "coat_tail_b": (-0.22 + 0.08 * dbl, 0.0, 0.08 * step),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, spec["stride"], spec["duty"], spec["clearance"])
    return v


def pose_run(t: float) -> dict:
    """Relentless storm-deck charge (0.75s, stride 3.00m, 4.00 m/s)."""
    spec = CLIP_SPECS["run"]
    p = (t / spec["duration"]) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.030 * step_c, 0.035, -0.205 + 0.050 * dbl)),
        "hips_rot": (-0.22 + 0.035 * dbl, -0.20 * step, 0.085 * step),
        "spine": (-0.10, 0.08 * step, -0.04 * step),
        "chest": (-0.12, 0.15 * step, -0.05 * step),
        "neck": (0.14, -0.06 * step, 0.0),
        "head": (0.18, -0.08 * step, 0.025 * step),
        "shoulder_l": (0.04, 0.10 * step, -0.08),
        "upper_arm_l": (0.38 - 0.62 * step, 0.08, -0.24),
        "lower_arm_l": (0.88 + 0.24 * (-step), 0.0, 0.0),
        "hand_l": (0.14, 0.0, 0.0),
        "shoulder_r": (-0.06, -0.10, 0.14),
        "upper_arm_r": (-0.36 + 0.18 * step, -0.18, 0.34),
        "lower_arm_r": (0.56 + 0.12 * step_c, 0.0, 0.0),
        "anchor": (0.32 + 0.08 * dbl, -0.20, -0.22),
        "coat_tail_l": (-0.34 + 0.18 * step, 0.0, -0.22),
        "coat_tail_r": (-0.34 - 0.18 * step, 0.0, 0.22),
        "coat_tail_b": (-0.54 + 0.10 * dbl, 0.0, 0.10 * step),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, spec["stride"], spec["duty"], spec["clearance"])
    return v


def pose_attack(t: float) -> dict:
    """Sweeping heavy Anchor-Halberd cleave/drag (1.45s, impact at 0.78s)."""
    wind = keyed(t, [(0.00, 0.0), (0.20, 0.38), (0.52, 1.00), (0.64, 0.92), (0.78, 0.0), (1.45, 0.0)])
    cleave = keyed(t, [(0.00, 0.0), (0.58, 0.0), (0.70, 0.42), (0.78, 1.00), (0.94, 1.12), (1.16, 0.52), (1.45, 0.0)])
    step_l = keyed(t, [(0.00, 0.0), (0.36, 0.0), (0.56, 1.0), (1.05, 0.85), (1.38, 0.0)])
    lift_l = keyed(t, [(0.00, 0.0), (0.38, 0.0), (0.48, 0.14), (0.58, 0.0), (1.22, 0.0), (1.32, 0.10), (1.42, 0.0)])

    v = base_pose()
    v.update({
        "hips_offset": Vector((-0.08 * wind + 0.06 * cleave, -0.08 * wind + 0.22 * cleave, -0.06 * wind - 0.16 * cleave)),
        "hips_rot": (0.10 * wind - 0.22 * cleave, -0.58 * wind + 0.62 * cleave, -0.08 * wind + 0.10 * cleave),
        "spine": (0.08 * wind - 0.12 * cleave, -0.26 * wind + 0.30 * cleave, 0.0),
        "chest": (0.10 * wind - 0.14 * cleave, -0.34 * wind + 0.38 * cleave, 0.0),
        "neck": (-0.06 * wind + 0.10 * cleave, 0.28 * wind - 0.32 * cleave, 0.0),
        "head": (-0.08 * wind + 0.14 * cleave, 0.38 * wind - 0.42 * cleave, 0.0),
        # Left clawed arm balances wide, snapping back during cleave
        "shoulder_l": (0.06 * wind, 0.14 * wind - 0.20 * cleave, -0.18 * wind - 0.15 * cleave),
        "upper_arm_l": (0.55 * wind - 0.42 * cleave, 0.25 * wind - 0.45 * cleave, -0.45 * wind - 0.35 * cleave),
        "lower_arm_l": (0.55 * wind + 0.38 * cleave, 0.0, 0.0),
        # Right arm drags heavy Anchor-Halberd wide-back then cleaves thunderously across front!
        "shoulder_r": (0.08 * wind - 0.06 * cleave, -0.24 * wind + 0.26 * cleave, 0.24 * wind - 0.18 * cleave),
        "upper_arm_r": (-0.42 * wind + 1.18 * cleave, -0.68 * wind + 0.85 * cleave, 0.72 * wind + 0.42 * cleave),
        "lower_arm_r": (0.48 * wind + 0.16 * cleave, 0.0, 0.0),
        "hand_r": (-0.12 * wind + 0.20 * cleave, 0.0, 0.0),
        "anchor": (-0.24 * wind - 0.44 * cleave, -0.36 * wind + 0.48 * cleave, 0.85 * wind + 0.92 * cleave),
        "coat_tail_l": (-0.18 * cleave, 0.35 * cleave, -0.24 * (wind + cleave * 0.7)),
        "coat_tail_r": (-0.22 * wind - 0.14 * cleave, -0.35 * wind + 0.30 * cleave, 0.26 * (wind + cleave * 0.7)),
        "coat_tail_b": (-0.30 * cleave, -0.28 * wind + 0.36 * cleave, 0.0),
    })
    v["feet"]["l"] = (0.28 * step_l, lift_l, 0.0, lift_l <= 0.001)
    v["feet"]["r"] = (-0.18 * step_l, 0.0, 0.0, True)
    return v


def pose_whistle(t: float) -> dict:
    """1.35s: Raises left hand with boatswain's whistle to mouth, leans head back blowing
    shrill call, then violently throws left arm skyward summoning ghostly broadside!"""
    blow = keyed(t, [(0.00, 0.0), (0.24, 0.65), (0.42, 1.00), (0.74, 1.00), (0.90, 0.0), (1.35, 0.0)])
    summon = keyed(t, [(0.00, 0.0), (0.72, 0.0), (0.88, 0.68), (1.02, 1.00), (1.16, 0.92), (1.35, 0.0)])
    breath_vib = sin(t * 42.0) * 0.025 * blow

    v = base_pose()
    v.update({
        "hips_offset": Vector((-0.03 * blow + 0.03 * summon, -0.04 * blow + 0.05 * summon, -0.045 * blow - 0.015 * summon)),
        "hips_rot": (0.12 * blow - 0.06 * summon, -0.10 * blow + 0.18 * summon, -0.05 * blow + 0.06 * summon),
        "spine": (0.14 * blow + 0.08 * summon, -0.06 * blow + 0.08 * summon, 0.0),
        "chest": (0.18 * blow + 0.12 * summon + breath_vib, -0.08 * blow + 0.12 * summon, 0.0),
        "neck": (0.20 * blow - 0.04 * summon, 0.06 * blow - 0.08 * summon, 0.0),
        # Head tilts proudly BACK blowing the boatswain's whistle!
        "head": (0.30 * blow + 0.14 * summon, 0.08 * blow - 0.10 * summon, -0.06 * blow + 0.08 * summon),
        # Left arm: lifts cupped hand right up to mouth (blow), then HURLS SKYWARD (summon)!
        "shoulder_l": (0.10 * blow + 0.24 * summon, 0.22 * blow - 0.12 * summon, 0.18 * blow + 0.36 * summon),
        "upper_arm_l": (1.15 * blow + 2.55 * summon, 0.58 * blow - 0.18 * summon, 0.42 * blow - 0.22 * summon),
        "lower_arm_l": (1.62 * blow + 0.12 * summon, 0.35 * blow, 0.0),
        "hand_l": (0.32 * blow - 0.25 * summon, 0.0, 0.20 * blow),
        # Right anchor arm holds menacingly low & outward as dramatic counterweight
        "shoulder_r": (-0.04 * blow - 0.08 * summon, -0.08 * summon, 0.12 * blow + 0.18 * summon),
        "upper_arm_r": (-0.18 * blow - 0.26 * summon, -0.14 * summon, 0.24 * blow + 0.36 * summon),
        "lower_arm_r": (0.20 * blow + 0.15 * summon, 0.0, 0.0),
        "anchor": (-0.36 * blow - 0.42 * summon, -0.12 * summon, 0.14 * summon),
        "coat_tail_l": (-0.12 * blow - 0.20 * summon, 0.0, -0.16 * (blow + summon)),
        "coat_tail_r": (-0.12 * blow - 0.18 * summon, 0.0, 0.16 * (blow + summon)),
        "coat_tail_b": (-0.22 * blow - 0.30 * summon, 0.0, 0.0),
    })
    return v


def pose_stomp(t: float) -> dict:
    """1.10s (impact=0.55s): Raises heavy cuffed left sea-boot HIGH, then slams heel
    violently down into the flooded stone to rip up naval mines!"""
    raise_f = keyed(t, [(0.00, 0.0), (0.16, 0.40), (0.38, 1.00), (0.44, 1.00), (0.55, 0.0), (1.10, 0.0)])
    slam_f = keyed(t, [(0.00, 0.0), (0.44, 0.0), (0.50, 0.45), (0.55, 1.00), (0.72, 0.92), (0.94, 0.25), (1.10, 0.0)])
    shudder = keyed(t, [(0.00, 0.0), (0.54, 0.0), (0.58, 1.0), (0.63, -0.4), (0.69, 0.15), (0.76, 0.0), (1.10, 0.0)])

    v = base_pose()
    v.update({
        "hips_offset": Vector((-0.09 * raise_f + 0.02 * slam_f, -0.05 * raise_f + 0.10 * slam_f,
                               0.02 * raise_f - 0.22 * slam_f + 0.022 * shudder)),
        "hips_rot": (0.20 * raise_f - 0.26 * slam_f, 0.14 * raise_f - 0.10 * slam_f, -0.14 * raise_f + 0.05 * slam_f),
        "spine": (0.14 * raise_f - 0.16 * slam_f, 0.0, 0.0),
        "chest": (0.18 * raise_f - 0.20 * slam_f + 0.05 * shudder, 0.0, 0.0),
        "neck": (-0.12 * raise_f + 0.16 * slam_f, 0.0, 0.0),
        "head": (-0.18 * raise_f + 0.22 * slam_f - 0.06 * shudder, 0.0, 0.0),
        # Arms flare wide high during boot raise, then drive violently down on heel slam!
        "shoulder_l": (0.10 * raise_f - 0.10 * slam_f, 0.0, -0.24 * raise_f + 0.12 * slam_f),
        "upper_arm_l": (0.68 * raise_f - 0.22 * slam_f, -0.24 * raise_f, -0.72 * raise_f - 0.28 * slam_f),
        "lower_arm_l": (0.72 * raise_f + 0.45 * slam_f, 0.0, 0.0),
        "shoulder_r": (0.12 * raise_f - 0.10 * slam_f, 0.0, 0.24 * raise_f - 0.10 * slam_f),
        "upper_arm_r": (0.54 * raise_f - 0.28 * slam_f, 0.18 * raise_f, 0.58 * raise_f + 0.20 * slam_f),
        "lower_arm_r": (0.42 * raise_f + 0.22 * slam_f, 0.0, 0.0),
        "anchor": (0.28 * raise_f - 0.34 * slam_f, 0.12 * raise_f, 0.10 * slam_f),
        # Coattails billow dramatically upward from the shockwave!
        "coat_tail_l": (0.15 * raise_f - 0.34 * slam_f - 0.12 * shudder, 0.0, -0.28 * raise_f - 0.44 * slam_f),
        "coat_tail_r": (0.10 * raise_f - 0.30 * slam_f - 0.12 * shudder, 0.0, 0.22 * raise_f + 0.40 * slam_f),
        "coat_tail_b": (-0.16 * raise_f - 0.48 * slam_f - 0.14 * shudder, 0.0, 0.0),
    })
    # Left sea-boot lifts HIGH (0.46 m!), cocked heel-down, then slams violently forward-down!
    v["feet"]["l"] = (0.18 * raise_f + 0.20 * slam_f, 0.46 * raise_f, 0.32 * raise_f, raise_f <= 0.01)
    v["feet"]["r"] = (-0.06 * slam_f, 0.0, 0.0, True)
    return v


def pose_yank(t: float) -> dict:
    """1.30s: Spreads arms wide grabbing invisible chain hub then violently yanks
    BOTH arms back like plucking colossal harp chains!"""
    reach = keyed(t, [(0.00, 0.0), (0.18, 0.55), (0.40, 1.00), (0.48, 0.96), (0.64, 0.0), (1.30, 0.0)])
    yank = keyed(t, [(0.00, 0.0), (0.48, 0.0), (0.58, 0.55), (0.68, 1.00), (0.86, 0.94), (1.08, 0.35), (1.30, 0.0)])
    vib = sin(t * 50.0) * 0.03 * yank

    v = base_pose()
    v.update({
        "hips_offset": Vector((0.0, 0.16 * reach - 0.18 * yank, -0.10 * reach - 0.16 * yank)),
        "hips_rot": (-0.24 * reach + 0.26 * yank, 0.0, 0.0),
        "spine": (-0.16 * reach + 0.20 * yank, 0.0, 0.0),
        "chest": (-0.18 * reach + 0.26 * yank + vib, 0.0, 0.0),
        "neck": (0.18 * reach - 0.10 * yank, 0.0, 0.0),
        "head": (0.24 * reach - 0.08 * yank, 0.0, 0.0),
        # Both arms spread wide & forward grabbing chains -> VIOLENTLY rip elbows back past ribs!
        "shoulder_l": (0.14 * reach - 0.14 * yank, 0.24 * reach - 0.28 * yank, -0.18 * reach - 0.18 * yank),
        "upper_arm_l": (1.42 * reach - 0.68 * yank, -0.58 * reach - 0.22 * yank, -0.62 * reach - 0.42 * yank),
        "lower_arm_l": (0.24 * reach + 1.48 * yank, 0.0, 0.0),
        "hand_l": (-0.18 * reach + 0.35 * yank, 0.0, 0.0),
        "shoulder_r": (0.14 * reach - 0.14 * yank, -0.24 * reach + 0.28 * yank, 0.18 * reach + 0.18 * yank),
        "upper_arm_r": (1.36 * reach - 0.62 * yank, 0.54 * reach + 0.22 * yank, 0.62 * reach + 0.42 * yank),
        "lower_arm_r": (0.22 * reach + 1.38 * yank, 0.0, 0.0),
        "hand_r": (-0.14 * reach + 0.25 * yank, 0.0, 0.0),
        "anchor": (-0.15 * reach + 0.52 * yank, 0.20 * reach - 0.25 * yank, 0.10 * yank),
        "coat_tail_l": (-0.28 * reach + 0.24 * yank, 0.0, -0.26 * (reach + yank)),
        "coat_tail_r": (-0.28 * reach + 0.24 * yank, 0.0, 0.26 * (reach + yank)),
        "coat_tail_b": (-0.42 * reach + 0.16 * yank, 0.0, 0.0),
    })
    v["feet"]["l"] = (0.20 * (reach + yank * 0.8), 0.0, 0.0, True)
    v["feet"]["r"] = (-0.18 * (reach + yank * 0.8), 0.0, 0.0, True)
    return v


def pose_spin(t: float) -> dict:
    """0.90s LOOPING: Jams anchor down into center of floor and leans into a
    ferocious 360-degree whirlpool turbine spin!"""
    p = (t / CLIP_SPECS["spin"]["duration"]) % 1.0
    yaw = tau * p
    osc = sin(tau * p * 2.0)
    v = base_pose()
    v["solve_feet"] = False
    v.update({
        "hips_offset": Vector((0.0, 0.0, -0.155 + 0.018 * osc)),
        # Full 360-degree spin on hips + aggressive forward turbine lean!
        "hips_rot": (-0.26, yaw, 0.12),
        "spine": (-0.12, 0.08, 0.06),
        "chest": (-0.14, 0.14, 0.08),
        "neck": (0.16, -0.06, -0.04),
        "head": (0.18, -0.10, -0.06),
        # Left arm flung wide outward like a roaring turbine fin!
        "shoulder_l": (0.05, -0.16, -0.22),
        "upper_arm_l": (0.28, -0.45, -1.18),
        "lower_arm_l": (0.48, 0.0, 0.0),
        "hand_l": (-0.15, 0.0, 0.0),
        # Right arm drives the massive Anchor-Halberd steeply downward & forward into the vortex!
        "shoulder_r": (0.14, 0.24, -0.08),
        "upper_arm_r": (0.88, 0.42, 0.18),
        "lower_arm_r": (0.34, 0.0, 0.0),
        "hand_r": (-0.22, 0.0, 0.0),
        "anchor": (-0.72, 0.18, 0.42),
        # Coattails whip dramatically straight outward from centrifugal force!
        "coat_tail_l": (-0.42, -0.36, -0.68 - 0.08 * osc),
        "coat_tail_r": (-0.42, -0.36, 0.68 + 0.08 * osc),
        "coat_tail_b": (-0.68 + 0.06 * osc, -0.32, 0.18),
        # Wide braced pirate stance rotating cleanly with the turbine spin
        "leg_fold": {
            "l": (0.38, -0.68, 0.30),
            "r": (0.26, -0.56, 0.30),
        },
    })
    return v


def pose_hit(t: float) -> dict:
    """Heavy staggered recoil (0.42s)."""
    kick = keyed(t, [(0.00, 0.0), (0.10, 1.0), (0.24, 0.34), (0.42, 0.0)])
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.03 * kick, -0.09 * kick, -0.05 * kick)),
        "hips_rot": (0.15 * kick, -0.18 * kick, -0.12 * kick),
        "spine": (0.14 * kick, -0.10 * kick, -0.06 * kick),
        "chest": (0.18 * kick, -0.12 * kick, -0.08 * kick),
        "neck": (0.16 * kick, 0.12 * kick, -0.08 * kick),
        "head": (0.24 * kick, 0.16 * kick, -0.14 * kick),
        "shoulder_l": (0.08 * kick, 0.0, -0.16 * kick),
        "upper_arm_l": (0.45 * kick, 0.18 * kick, -0.48 * kick),
        "lower_arm_l": (0.68 * kick, 0.0, 0.0),
        "shoulder_r": (0.04 * kick, 0.0, 0.12 * kick),
        "upper_arm_r": (-0.22 * kick, -0.10 * kick, 0.24 * kick),
        "lower_arm_r": (0.32 * kick, 0.0, 0.0),
        "anchor": (-0.10 * kick, 0.10 * kick, 0.12 * kick),
        "coat_tail_l": (0.20 * kick, 0.0, -0.22 * kick),
        "coat_tail_r": (0.20 * kick, 0.0, 0.22 * kick),
        "coat_tail_b": (0.18 * kick, 0.0, 0.0),
    })
    return v


def pose_death(t: float) -> dict:
    """1.40s: Dramatic collapse to BOTH KNEES, then topples face-down into the tide!"""
    p = max(0.0, min(1.0, t / CLIP_SPECS["death"]["duration"]))
    kneel = smoothstep(0.02, 0.44, p)
    topple = smoothstep(0.36, 0.88, p)
    bounce = sin(smoothstep(0.86, 1.0, p) * pi) * 0.018

    v = base_pose()
    v["solve_feet"] = False
    v.update({
        "hips_offset": Vector((
            -0.06 * topple,
            0.12 * kneel + 0.56 * topple,
            -0.46 * kneel - 0.48 * topple + bounce,
        )),
        # Phase 1: drops upright/hunched onto knees -> Phase 2: pitches ALL THE WAY face-down!
        "hips_rot": (-0.18 * kneel - 1.32 * topple, -0.10 * topple, 0.14 * topple),
        "spine": (-0.12 * kneel + 0.08 * topple, 0.0, 0.04 * topple),
        "chest": (-0.14 * kneel + 0.10 * topple, 0.06 * topple, 0.04 * topple),
        "neck": (0.24 * kneel - 0.08 * topple, -0.18 * topple, 0.0),
        "head": (0.30 * kneel - 0.10 * topple, -0.32 * topple, -0.22 * topple),
        # Left arm clutches chest on kneel, then sprawls flat forward-outward beside skull!
        "shoulder_l": (0.0, 0.12 * kneel - 0.10 * topple, -0.14 * topple),
        "upper_arm_l": (0.55 * kneel + 1.95 * topple, 0.42 * kneel - 0.25 * topple, 0.20 * kneel - 0.72 * topple),
        "lower_arm_l": (1.15 * kneel - 0.88 * topple, 0.0, 0.0),
        "hand_l": (0.12 * topple, 0.0, 0.0),
        # Right arm drops anchor flat onto the flooded stones!
        "shoulder_r": (0.0, 0.0, 0.18 * kneel + 0.14 * topple),
        "upper_arm_r": (0.18 * kneel + 2.25 * topple, -0.30 * topple, 0.62 * topple),
        "lower_arm_r": (0.22 * kneel + 0.16 * topple, 0.0, 0.0),
        "anchor": (0.0, 0.0, 0.0),
        "anchor_flat_blend": smoothstep(0.18, 0.76, p),
        # Coattails drape naturally backward-flat over the fallen knees/legs
        "coat_tail_l": (0.15 * kneel + 0.22 * topple, 0.0, -0.28 * topple),
        "coat_tail_r": (0.15 * kneel + 0.22 * topple, 0.0, 0.28 * topple),
        "coat_tail_b": (0.12 * kneel + 0.18 * topple, 0.0, 0.0),
        # Dramatic knee-buckle (knees bent back), then sprawl behind the face-down corpse!
        "leg_fold": {
            "l": (0.42 * kneel - 0.36 * topple, -1.52 * kneel + 1.15 * topple, -0.35 * kneel + 0.20 * topple),
            "r": (0.36 * kneel - 0.30 * topple, -1.42 * kneel + 1.10 * topple, -0.30 * kneel + 0.18 * topple),
        },
    })
    return v


CLIP_FUNCS = {
    "idle": pose_idle,
    "walk": pose_walk,
    "run": pose_run,
    "attack": pose_attack,
    "whistle": pose_whistle,
    "stomp": pose_stomp,
    "yank": pose_yank,
    "spin": pose_spin,
    "hit": pose_hit,
    "death": pose_death,
}


def apply_pose(rig: bpy.types.Object, v: dict) -> float:
    reset_pose(rig)
    pb = rig.pose.bones
    set_hips_offset(rig, v["hips_offset"])
    hips_q = world_quat(*v["hips_rot"])
    set_world_delta(pb["hips"], hips_q)

    for bname in (
        "spine", "chest", "neck", "head",
        "shoulder_l", "upper_arm_l", "lower_arm_l", "hand_l",
        "shoulder_r", "upper_arm_r", "lower_arm_r", "hand_r",
        "coat_tail_l", "coat_tail_r", "coat_tail_b",
    ):
        set_world_delta(pb[bname], world_quat(*v[bname]))

    flat_blend = float(v.get("anchor_flat_blend", 0.0))
    if flat_blend > 0.0:
        bpy.context.view_layer.update()
        rest_m = Matrix((ANCHOR_SIDE, ANCHOR_AXIS, ANCHOR_UP)).transposed()
        tgt_u = Vector((-0.50, 0.86, 0.04)).normalized()
        tgt_v = Vector((-0.60, -0.36, 0.70)).normalized()
        tgt_v = (tgt_v - tgt_u * tgt_v.dot(tgt_u)).normalized()
        tgt_w = tgt_u.cross(tgt_v).normalized()
        flat_m = Matrix((tgt_w, tgt_u, tgt_v)).transposed()
        q_flat_world = (flat_m @ rest_m.inverted()).to_quaternion()
        hand_pb = pb["hand_r"]
        hand_world_delta = hand_pb.matrix.to_quaternion() @ hand_pb.bone.matrix_local.to_quaternion().inverted()
        q_target_rel = hand_world_delta.inverted() @ q_flat_world
        set_world_delta(pb["anchor_bone"], Quaternion((1.0, 0.0, 0.0, 0.0)).slerp(q_target_rel, flat_blend))
    else:
        set_world_delta(pb["anchor_bone"], world_quat(*v["anchor"]))

    bpy.context.view_layer.update()

    max_err = 0.0
    if v["solve_feet"]:
        for side in ("l", "r"):
            fy, lift, fpitch, planted = v["feet"][side]
            rest_ankle = Vector(JOINTS[f"foot_{side}"][0])
            goal = Vector((rest_ankle.x, rest_ankle.y + fy, rest_ankle.z + lift))
            err = solve_leg_ik(rig, side, goal, fpitch, hips_q)
            if planted:
                max_err = max(max_err, err)
    else:
        fold = v["leg_fold"]
        for side in ("l", "r"):
            ul_a, ll_a, ft_a = fold[side]
            set_axis_rot(pb[f"upper_leg_{side}"], ul_a)
            set_axis_rot(pb[f"lower_leg_{side}"], ll_a)
            set_axis_rot(pb[f"foot_{side}"], ft_a)
        bpy.context.view_layer.update()
    return max_err


def build_actions(rig: bpy.types.Object, mesh_obj: bpy.types.Object) -> tuple[list[bpy.types.Action], dict[str, float]]:
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions = []
    stance_errors: dict[str, float] = {}

    for key, spec in CLIP_SPECS.items():
        dur = float(spec["duration"])
        loop = bool(spec["loop"])
        frames = int(round(dur * FPS))
        clip_name = spec["name"]
        action = bpy.data.actions.new(clip_name)
        action.use_fake_user = True
        rig.animation_data.action = action
        max_err = 0.0
        clip_min_z = 99.0
        prev_quats: dict[str, Quaternion] = {}

        for frame in range(frames + 1):
            # For Spin, let frame==frames evaluate continuous full 2*pi angle so quaternion continuity wraps smoothly!
            t = (frame / FPS) if (key == "spin") else (0.0 if (loop and frame == frames) else frame / FPS)
            v = CLIP_FUNCS[key](t)
            err = apply_pose(rig, v)
            max_err = max(max_err, err)

            if key in ("death", "spin"):
                # Guarantee zero floor penetration cleanly on death & turbine spin
                for _ in range(6):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.006:
                        break
                    v["hips_offset"] = v["hips_offset"] + Vector((0.0, 0.0, 0.008 - mz))
                    apply_pose(rig, v)
            else:
                # Never allow anchor flukes or boots to dip below stone floor in any clip
                for _ in range(6):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.004:
                        break
                    ax, ay, az = v["anchor"]
                    v["anchor"] = (ax + (0.012 - mz) * 0.72, ay, az)
                    apply_pose(rig, v)
            clip_min_z = min(clip_min_z, mesh_min_z(mesh_obj))

            for pb in rig.pose.bones:
                if pb.name == "root":
                    continue
                q = pb.rotation_quaternion.copy()
                if pb.name in prev_quats and prev_quats[pb.name].dot(q) < 0.0:
                    q = -q
                    pb.rotation_quaternion = q
                prev_quats[pb.name] = q.copy()
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "hips":
                    pb.keyframe_insert("location", frame=frame)

        # Blender 5.1 Slotted Actions: enforce LINEAR interpolation across all 60 Hz samples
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
        stance_errors[key] = round(max_err, 6)
        print(f"CLIP {clip_name} frames={frames} dur={dur:.2f}s loop={loop} stance_err={max_err:.5f}m min_z={clip_min_z:.4f}m")

    return actions, stance_errors


# ---------------------------------------------------------------------------
# Animated Bounds, glTF Export & Manifest Verification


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
        for f in sorted(set(list(range(0, end_f + 1, 3)) + [end_f])):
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

    prims = glb["meshes"][0]["primitives"]
    pos_acc = [access[p["attributes"]["POSITION"]] for p in prims]
    lo = np.min([a["min"] for a in pos_acc], axis=0)
    hi = np.max([a["max"] for a in pos_acc], axis=0)
    tri_count = sum(access[p["indices"]]["count"] // 3 for p in prims)
    vert_count = sum(a["count"] for a in pos_acc)
    mat_names = [m["name"] for m in glb["materials"]]

    expected_bones = {"root", *DEFORM_BONES}
    assert expected_bones.issubset(set(bone_names)), f"Missing bones: {expected_bones - set(bone_names)}"
    assert 8500 <= tri_count <= 11500, f"Triangle count {tri_count} outside target [8500, 11500]!"
    assert abs(float(lo[1])) < 0.015, f"Rest feet not grounded: lo[1]={lo[1]:.5f}"
    assert 2.22 <= float(hi[1]) <= 2.52, f"Height {hi[1]:.3f} outside target ~2.35 m"
    assert set(MAT_ORDER) == set(mat_names), f"Materials mismatch: {mat_names}"
    assert len(glb["images"]) >= 16, f"Expected embedded PBR textures, got {len(glb['images'])}"
    eye_mat = next(m for m in glb["materials"] if m["name"] == MAT_EYE)
    assert "emissiveTexture" in eye_mat, "SeaCaptain_EyeGlow missing emissiveTexture!"

    binary_start = 28 + json_len

    def read_accessor(idx: int) -> np.ndarray:
        a = access[idx]
        bv = glb["bufferViews"][a["bufferView"]]
        start = binary_start + bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(raw, "<f4", a["count"] * cols, start).reshape(-1, cols)

    root_drift = 0.0
    durations: dict[str, float] = {}
    for clip in glb["animations"]:
        cname = clip["name"]
        durations[cname] = round(float(max(access[s["input"]]["max"][0] for s in clip["samplers"])), 6)
        is_loop = cname in ("SeaCaptain_Idle", "SeaCaptain_Walk", "SeaCaptain_Run", "SeaCaptain_Spin")
        for ch in clip["channels"]:
            target = ch["target"]
            vals = read_accessor(clip["samplers"][ch["sampler"]]["output"])
            if target["node"] == root_node and target["path"] in ("translation", "rotation"):
                root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
            if is_loop:
                if target["path"] == "rotation":
                    ok = np.allclose(vals[0], vals[-1], atol=1e-3) or np.allclose(vals[0], -vals[-1], atol=1e-3)
                else:
                    ok = np.allclose(vals[0], vals[-1], atol=1e-3)
                assert ok, f"Loop closure failed on {cname} node={target['node']} path={target['path']}: {vals[0]} vs {vals[-1]}"

    assert root_drift < 1e-5, f"Root drift {root_drift} >= 1e-5!"
    assert len(durations) == len(CLIP_SPECS), f"Expected {len(CLIP_SPECS)} clips, got {durations}"

    clips_meta = {}
    for key, spec in CLIP_SPECS.items():
        cname = spec["name"]
        dur = float(spec["duration"])
        assert abs(durations[cname] - dur) < 0.01, f"Clip {cname} dur {durations[cname]} != {dur}"
        entry: dict = {
            "name": cname,
            "duration": durations[cname],
            "loop": bool(spec["loop"]),
        }
        if "stride" in spec:
            entry["stride"] = spec["stride"]
            entry["duty"] = spec["duty"]
            entry["speed"] = round(spec["stride"] / dur, 3)
        if "impact" in spec:
            entry["impact"] = spec["impact"]
            entry["impact_frame"] = int(round(spec["impact"] * FPS))
        clips_meta[key] = entry

    head_mid = (Vector(JOINTS["head"][0]) + Vector(JOINTS["head"][1])) * 0.5
    head_rest_gltf = [round(head_mid.x, 4), round(head_mid.z, 4), round(-head_mid.y, 4)]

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
        "head_radius": 0.22,
        "head_half": 0.16,
        "aim_height": 1.56,
        "mesh_triangles": tri_count,
        "mesh_vertices": vert_count,
        "materials": mat_names,
        "embedded_images": len(glb["images"]),
        "atlas_size": ATLAS_SIZE,
        "clips": clips_meta,
        "animations": durations,
        "authoring_fps": FPS,
        "root_translation_drift": round(root_drift, 8),
        "max_stance_target_error_m": stance_errors,
        "seed": SEED,
        "blender": bpy.app.version_string,
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender -b --python-exit-code 1 -P tools/prepare_sea_captain.py",
    }
    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED {NAME}: {tri_count} tris, {vert_count} verts, {len(bone_names)} bones, "
        f"bounds_min={manifest['rest_bounds_min']} bounds_max={manifest['rest_bounds_max']}, "
        f"images={len(glb['images'])}, clips={len(durations)}"
    )
    return manifest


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
    actions, stance_errors = build_actions(rig, mesh_obj)
    anim_bounds = compute_animated_bounds_gltf(rig, mesh_obj, actions)
    export_glb(rig, actions)
    verify_and_write_manifest(stance_errors, shoulder_h, anim_bounds)

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "ironwood_sea_captain_source.blend"))
    print("SEA_CAPTAIN_DONE", OUT_GLB, OUT_JSON)


if __name__ == "__main__":
    main()
