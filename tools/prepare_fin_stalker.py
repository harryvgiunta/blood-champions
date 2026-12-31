"""Fin-Stalker (Tideborn submerged hydro-skimming pack rusher).

Run with Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" --background --python-exit-code 1 --python tools/prepare_fin_stalker.py

Authoring coordinates: metres, +Y forward (toward snout), +Z up, X across
(left = -X, right = +X). glTF export uses export_yup=True so Godot receives
-Z forward, +Y up, -X left, +X right.

Original geometry, 1024x1024 rest-space PBR textures, 25-bone rig and 60 Hz
zero-skate animations. No external inputs.
"""

from __future__ import annotations

import hashlib
import json
import math
from math import cos, pi, radians, sin, sqrt, tau
from pathlib import Path
import struct
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector as V

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface as field  # noqa: E402
import prepare_forest_mobs as forest  # noqa: E402

MOB = "fin_stalker"
PREFIX = "FinStalker"
ROOT = TOOLS.parent
WORK = ROOT / ".runtime" / MOB
OUT = ROOT / "assets/characters/tideborn" / f"ironwood_{MOB}.glb"
SEED = 84271
FPS = 60
ATLAS_SIZE = 1024

# Anatomically right-handed left (-X) and right (+X) when facing +Y with +Z up.
SIDES = [("l", -1.0), ("r", 1.0)]
X_AXIS, Y_AXIS, Z_AXIS = V((1.0, 0.0, 0.0)), V((0.0, 1.0, 0.0)), V((0.0, 0.0, 1.0))

# Exact clip specifications. Loop clips use exact phase = frame / frames so
# frame 0 == frame N with zero seam drift.
CLIPS = {
    "idle": {"duration": 2.20, "frames": 132, "loop": True},
    "walk": {
        "duration": 0.65,
        "frames": 39,
        "loop": True,
        "stride": 1.60,
        "duty": 0.50,
        "contact_offsets": {"hind_l": 0.00, "fore_l": 0.25, "hind_r": 0.50, "fore_r": 0.75},
    },
    "run": {
        "duration": 0.42,
        "frames": 25,
        "loop": True,
        "stride": 2.80,
        "duty": 0.25,
        "contact_offsets": {"hind_l": 0.00, "hind_r": 0.14, "fore_l": 0.48, "fore_r": 0.62},
    },
    "attack": {
        "duration": 0.95,
        "frames": 57,
        "loop": False,
        "impact": 0.42,
        "impact_frame": 25,
    },
    "hit": {"duration": 0.38, "frames": 23, "loop": False},
    "death": {"duration": 1.05, "frames": 63, "loop": False},
}

# Material slots: first three are blood-tintable, fourth is non-blood-tintable emissive focal.
MATERIAL_SLOTS = [
    f"{PREFIX}_Skin",
    f"{PREFIX}_Fin",
    f"{PREFIX}_Teeth",
    f"{PREFIX}_EyeGlow",
]

# ---------------------------------------------------------------------------
# Skeleton specification (25 bones: non-deforming root + 24 deforming bones)


def limb_joints(sign: float, front: bool) -> tuple[V, V, V, V]:
    """Return (hip/shoulder, elbow/stifle, wrist/ankle, toe_tip) in Blender coords."""
    if front:
        return (
            V((sign * 0.175, 0.335, 0.475)),
            V((sign * 0.255, 0.105, 0.265)),
            V((sign * 0.225, 0.365, 0.068)),
            V((sign * 0.240, 0.525, 0.022)),
        )
    return (
        V((sign * 0.155, -0.335, 0.485)),
        V((sign * 0.235, -0.095, 0.275)),
        V((sign * 0.205, -0.375, 0.068)),
        V((sign * 0.220, -0.215, 0.022)),
    )


def build_skeleton() -> bpy.types.Object:
    joints: dict[str, tuple[V, V]] = {}
    parents: dict[str, tuple[str | None, bool]] = {}

    def add_bone(name: str, parent: str | None, head, tail, connect: bool = False) -> None:
        joints[name] = (V(head), V(tail))
        parents[name] = (parent, connect)

    # Axial chain: pelvis -> spine_01 -> spine_02 -> chest -> neck_01 -> head
    add_bone("pelvis", "root", (0.0, -0.34, 0.49), (0.0, -0.16, 0.50), False)
    add_bone("spine_01", "pelvis", (0.0, -0.16, 0.50), (0.0, 0.03, 0.515), True)
    add_bone("spine_02", "spine_01", (0.0, 0.03, 0.515), (0.0, 0.23, 0.53), True)
    add_bone("chest", "spine_02", (0.0, 0.23, 0.53), (0.0, 0.45, 0.56), True)
    add_bone("neck_01", "chest", (0.0, 0.45, 0.56), (0.0, 0.63, 0.60), True)
    add_bone("head", "neck_01", (0.0, 0.63, 0.60), (0.0, 1.04, 0.565), True)
    add_bone("jaw", "head", (0.0, 0.64, 0.515), (0.0, 0.99, 0.495), False)

    # Tall knife-blade dorsal fin anchored cleanly along spine_02
    add_bone("dorsal_fin", "spine_02", (0.0, 0.06, 0.64), (0.0, -0.28, 1.19), False)

    # Muscular pelagic shark tail -> sweeping thresher caudal fin
    add_bone("tail_01", "pelvis", (0.0, -0.38, 0.48), (0.0, -0.57, 0.46), False)
    add_bone("tail_02", "tail_01", (0.0, -0.57, 0.46), (0.0, -0.76, 0.44), True)
    add_bone("tail_03", "tail_02", (0.0, -0.76, 0.44), (0.0, -0.94, 0.43), True)
    add_bone("tail_04", "tail_03", (0.0, -0.94, 0.43), (0.0, -1.18, 0.60), True)

    # Limbs (standard Blood Champions quadruped naming)
    for side, s in SIDES:
        sh, el, wr, ft = limb_joints(s, True)
        add_bone(f"upper_fore_{side}", "chest", sh, el, False)
        add_bone(f"lower_fore_{side}", f"upper_fore_{side}", el, wr, True)
        add_bone(f"front_paw_{side}", f"lower_fore_{side}", wr, ft, True)

        hp, kn, ak, ht = limb_joints(s, False)
        add_bone(f"thigh_{side}", "pelvis", hp, kn, False)
        add_bone(f"shin_{side}", f"thigh_{side}", kn, ak, True)
        add_bone(f"foot_{side}", f"shin_{side}", ak, ht, True)

    forest.JOINTS = joints
    forest.PARENTS = parents
    forest.DEFORM = list(joints.keys())
    rig = forest.build_armature()
    rig.name = rig.data.name = f"{PREFIX}Armature"
    return rig


# ---------------------------------------------------------------------------
# Mesh builder with explicit per-vertex weights and material slots


def blend_w(a: str, b: str, t: float) -> dict[str, float]:
    t = max(0.0, min(1.0, float(t)))
    if t <= 1e-4:
        return {a: 1.0}
    if t >= 1.0 - 1e-4:
        return {b: 1.0}
    return {a: 1.0 - t, b: t}


def merge_w(*items: tuple[dict[str, float] | str, float]) -> dict[str, float]:
    out: dict[str, float] = {}
    for w, factor in items:
        if factor <= 0.0:
            continue
        d = {w: 1.0} if isinstance(w, str) else w
        for k, v in d.items():
            out[k] = out.get(k, 0.0) + v * factor
    total = sum(out.values())
    if total <= 1e-9:
        return {"pelvis": 1.0}
    ordered = sorted(out.items(), key=lambda kv: kv[1], reverse=True)[:4]
    norm = sum(v for _, v in ordered)
    return {k: v / norm for k, v in ordered}


class MeshBuilder:
    """Clean manifold mesh builder with per-face material slots and bone weights."""

    def __init__(self) -> None:
        self.verts: list[V] = []
        self.weights: list[dict[str, float]] = []
        self.faces: list[tuple[int, ...]] = []
        self.slots: list[int] = []

    def add_point(self, p, weight: dict[str, float] | str) -> int:
        self.verts.append(V(p))
        if isinstance(weight, str):
            self.weights.append({weight: 1.0})
        else:
            total = sum(v for v in weight.values() if v > 0.0)
            if total <= 1e-9:
                self.weights.append({"pelvis": 1.0})
            else:
                ordered = sorted(((k, v) for k, v in weight.items() if v > 0.0),
                                 key=lambda kv: kv[1], reverse=True)[:4]
                norm = sum(v for _, v in ordered)
                self.weights.append({k: v / norm for k, v in ordered})
        return len(self.verts) - 1

    def add_face(self, indices: tuple[int, ...], mat: str) -> None:
        self.faces.append(tuple(indices))
        self.slots.append(MATERIAL_SLOTS.index(mat))

    def connect(self, a: list[int], b: list[int], mat: str, skip: set[int] | tuple[int, ...] = ()) -> None:
        n = len(a)
        for i in range(n):
            if i in skip:
                continue
            j = (i + 1) % n
            if a[i] is None or a[j] is None or b[j] is None or b[i] is None:
                continue
            self.add_face((a[i], a[j], b[j], b[i]), mat)

    def cap_fan(self, ring: list[int], mat: str, reverse: bool = False) -> None:
        center = sum((self.verts[i] for i in ring), V((0.0, 0.0, 0.0))) / len(ring)
        w = merge_w(*((self.weights[i], 1.0 / len(ring)) for i in ring))
        ci = self.add_point(center, w)
        n = len(ring)
        for i in range(n):
            j = (i + 1) % n
            if reverse:
                self.add_face((ci, ring[j], ring[i]), mat)
            else:
                self.add_face((ci, ring[i], ring[j]), mat)

    def loft(self, rows: list[list[V]], mat: str, weight, cap_start: bool = True, cap_end: bool = True) -> None:
        prev = None
        for r_idx, row in enumerate(rows):
            ring = [
                self.add_point(p, weight(p, r_idx, c_idx) if callable(weight) else weight)
                for c_idx, p in enumerate(row)
            ]
            if prev is None:
                if cap_start:
                    self.cap_fan(ring, mat, reverse=True)
            else:
                self.connect(prev, ring, mat)
            prev = ring
        if prev is not None and cap_end:
            self.cap_fan(prev, mat, reverse=False)

    def sweep(
        self,
        path: list,
        radii: list,
        mat: str,
        weight,
        sides: int = 6,
        up: V = Z_AXIS,
        sharp_top: float = 0.0,
    ) -> None:
        pts = [V(p) for p in path]
        rows: list[list[V]] = []
        ref_up = V(up)
        for j, (p, rad) in enumerate(zip(pts, radii)):
            t = (pts[min(j + 1, len(pts) - 1)] - pts[max(j - 1, 0)]).normalized()
            if abs(t.dot(ref_up)) > 0.96:
                ref_up = X_AXIS if abs(t.x) < 0.8 else Y_AXIS
            side = t.cross(ref_up).normalized()
            u = side.cross(t).normalized()
            ref_up = u
            w, h = rad if isinstance(rad, tuple) else (rad, rad)
            ring = []
            for i in range(sides):
                ang = tau * i / sides
                cx, sy = sin(ang), cos(ang)
                ridge = sharp_top * max(0.0, sy) ** 3
                ring.append(p + side * (w * cx) + u * (h * sy + ridge))
            rows.append(ring)
        self.loft(rows, mat, weight)

    def build_object(self, name: str) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata([tuple(v) for v in self.verts], [], [tuple(f) for f in self.faces])
        mesh.validate(verbose=False)
        for poly, slot in zip(mesh.polygons, self.slots):
            poly.material_index = slot
            poly.use_smooth = True
        for mat_name in MATERIAL_SLOTS:
            mat = bpy.data.materials.get(mat_name) or bpy.data.materials.new(mat_name)
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        # Ensure consistent outward winding and clean triangles on every manifold shell.
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        for poly in mesh.polygons:
            poly.use_smooth = True
        groups = {bone: obj.vertex_groups.new(name=bone) for bone in forest.DEFORM}
        for idx, wmap in enumerate(self.weights):
            for bone, val in wmap.items():
                if val > 0.0:
                    groups[bone].add([idx], val, "REPLACE")
        return obj


# ---------------------------------------------------------------------------
# Sculpted Fin-Stalker Anatomy


# Spinal loft stations: (y, half_width, belly_z, back_z, dorsal_keel, belly_flat)
# Body/snout runs from tail peduncle y = -0.98 up to chiseled shark rostrum y = +1.06.
BODY_PROFILE = [
    (-0.98, 0.018, 0.392, 0.472, 0.014, 0.10),
    (-0.90, 0.040, 0.376, 0.492, 0.015, 0.12),
    (-0.78, 0.060, 0.362, 0.520, 0.017, 0.15),
    (-0.64, 0.088, 0.354, 0.556, 0.019, 0.18),
    (-0.50, 0.126, 0.350, 0.594, 0.020, 0.20),
    # Hind socket zone: y = -0.42, -0.34, -0.26
    (-0.42, 0.165, 0.342, 0.620, 0.020, 0.22),
    (-0.34, 0.188, 0.336, 0.632, 0.020, 0.24),
    (-0.26, 0.178, 0.342, 0.636, 0.020, 0.26),
    # Sleek tucked waist & dorsal-fin spine ridge
    (-0.14, 0.162, 0.348, 0.640, 0.022, 0.28),
    (0.00, 0.174, 0.334, 0.644, 0.024, 0.30),
    (0.14, 0.200, 0.312, 0.650, 0.022, 0.32),
    # Fore socket zone: y = +0.25, +0.34, +0.43
    (0.25, 0.220, 0.304, 0.656, 0.020, 0.32),
    (0.34, 0.224, 0.308, 0.660, 0.018, 0.30),
    (0.43, 0.200, 0.332, 0.656, 0.016, 0.26),
    # Muscular neck with sculpted gill chamber (y = 0.43..0.60)
    (0.48, 0.180, 0.365, 0.656, 0.014, 0.22),
    (0.53, 0.168, 0.405, 0.664, 0.012, 0.20),
    (0.58, 0.174, 0.455, 0.678, 0.010, 0.18),
    # Broad triangular shark head & vaulted palate (y = 0.64..1.06)
    (0.64, 0.194, 0.516, 0.692, 0.008, 0.38),
    (0.71, 0.196, 0.526, 0.694, 0.006, 0.48),
    (0.78, 0.170, 0.528, 0.680, 0.005, 0.55),
    (0.86, 0.132, 0.530, 0.652, 0.004, 0.58),
    (0.94, 0.090, 0.536, 0.620, 0.003, 0.58),
    (1.01, 0.050, 0.546, 0.594, 0.002, 0.52),
    (1.06, 0.014, 0.562, 0.576, 0.001, 0.35),
]

AXIAL_STATIONS = [
    (-0.98, "tail_04"),
    (-0.84, "tail_03"),
    (-0.66, "tail_02"),
    (-0.48, "tail_01"),
    (-0.34, "pelvis"),
    (-0.14, "spine_01"),
    (0.08, "spine_02"),
    (0.32, "chest"),
    (0.52, "neck_01"),
    (0.64, "head"),
]


def axial_weight(y: float) -> dict[str, float]:
    if y <= AXIAL_STATIONS[0][0]:
        return {AXIAL_STATIONS[0][1]: 1.0}
    for (ya, ba), (yb, bb) in zip(AXIAL_STATIONS, AXIAL_STATIONS[1:]):
        if y <= yb:
            return blend_w(ba, bb, forest.smoothstep(ya, yb, y))
    return {"head": 1.0}


def body_section(y: float) -> tuple[float, float, float, float, float]:
    if y <= BODY_PROFILE[0][0]:
        return BODY_PROFILE[0][1:]
    for a, b in zip(BODY_PROFILE, BODY_PROFILE[1:]):
        if y <= b[0]:
            t = (y - a[0]) / max(1e-6, b[0] - a[0])
            return tuple(va + (vb - va) * t for va, vb in zip(a[1:], b[1:]))
    return BODY_PROFILE[-1][1:]


def body_surface_point(y: float, angle: float, extra_lift: float = 0.0) -> V:
    """Point on the sculpted shark-hound body surface.

    angle = 0 at dorsal crest, +pi/2 at right (+X) flank, pi at belly, -pi/2 at left (-X).
    """
    w, low, high, keel, flat = body_section(y)
    mid_z = 0.5 * (low + high)
    h = 0.5 * (high - low)

    sx, cz = sin(angle), cos(angle)
    # Hydrodynamic super-ellipse: muscular back, sleek flattened belly & shark palate
    exp = 1.0 - 0.30 * flat * max(0.0, -cz)
    if y > 0.62:
        exp = 1.0 - 0.42 * forest.smoothstep(0.60, 0.78, y)

    def signed_pow(val: float, e: float) -> float:
        return (abs(val) ** e) if val >= 0.0 else -(abs(val) ** e)

    dorsal_ridge = keel * max(0.0, cz) ** 4
    flank_groove = (
        -0.008 * math.exp(-((cz - 0.10) * 5.2) ** 2)
        * forest.smoothstep(-0.85, -0.45, y)
        * (1.0 - forest.smoothstep(0.54, 0.66, y))
    )
    # Sculpted flared shark gill plates along neck/throat (y = 0.40..0.59)
    gill_zone = forest.smoothstep(0.39, 0.44, y) * (1.0 - forest.smoothstep(0.56, 0.61, y))
    gill_band = math.exp(-((cz + 0.10) * 3.6) ** 2) * (abs(sx) ** 2)
    gill_wave = sin((y - 0.41) * (tau / 0.044) - cz * 1.4)
    gill_flare = 0.015 * gill_zone * gill_band * gill_wave
    # Shark caudal horizontal peduncle keel right before the tail fin
    caudal_keel = 0.016 * (1.0 - forest.smoothstep(-0.94, -0.74, y)) * (abs(sx) ** 5)
    # Sculpted recessed eye hollow on the head so the glowing predator eye sits deep beneath the brow!
    eye_hollow = (
        -0.014
        * math.exp(-((y - 0.79) / 0.055) ** 2)
        * math.exp(-((cz - 0.30) / 0.32) ** 2)
        * (abs(sx) ** 2)
    )

    rx = w + extra_lift + flank_groove + gill_flare + caudal_keel + eye_hollow
    rz = h + extra_lift

    px = rx * signed_pow(sx, exp)
    pz = mid_z + rz * signed_pow(cz, exp) + dorsal_ridge
    # Sleek slightly upturned shark rostrum tip
    if y > 0.90:
        pz += 0.009 * forest.smoothstep(0.90, 1.06, y) * max(0.0, cz)
    return V((px, y, pz))


def build_body_and_limbs(mb: MeshBuilder) -> None:
    """Build seamless continuous shark-hound torso, tail, head, and 4 socketed limbs."""
    ring_n = 24
    base_ys = [row[0] for row in BODY_PROFILE]
    gill_ys = [0.455, 0.505, 0.555]
    stations = sorted(set(base_ys + gill_ys))

    fore_k = stations.index(0.34)
    hind_k = stations.index(-0.34)
    sockets = [
        (hind_k, 16, "l", -1.0, False),
        (hind_k, 8, "r", 1.0, False),
        (fore_k, 16, "l", -1.0, True),
        (fore_k, 8, "r", 1.0, True),
    ]

    def in_hole_interior(k: int, j: int) -> bool:
        for sk, sj, _, _, _ in sockets:
            if k == sk and (sj - 1) <= j <= (sj + 1):
                return True
        return False

    def socket_skip_quads(k_curr: int) -> set[int]:
        skip: set[int] = set()
        for sk, sj, _, _, _ in sockets:
            if k_curr in (sk, sk + 1):
                for idx in range(sj - 2, sj + 2):
                    skip.add(idx % ring_n)
        return skip

    rows: list[list[int | None]] = []
    for k, y in enumerate(stations):
        ring: list[int | None] = []
        for j in range(ring_n):
            if in_hole_interior(k, j):
                ring.append(None)
                continue
            ang = tau * (j / ring_n)
            p = body_surface_point(y, ang)
            w = axial_weight(y)
            for sk, sj, side, _, is_front in sockets:
                if abs(k - sk) <= 1 and abs(j - sj) <= 2:
                    limb_bone = f"upper_fore_{side}" if is_front else f"thigh_{side}"
                    w = merge_w((w, 0.65), (limb_bone, 0.35))
            ring.append(mb.add_point(p, w))
        if k > 0:
            mb.connect(rows[-1], ring, f"{PREFIX}_Skin", skip=socket_skip_quads(k))
        rows.append(ring)

    mb.cap_fan(rows[0], f"{PREFIX}_Skin", reverse=True)
    mb.cap_fan(rows[-1], f"{PREFIX}_Skin", reverse=False)

    for sk, sj, side, s, is_front in sockets:
        step_top = -1 if s > 0 else 1
        rim = [
            rows[sk + 1][sj],
            rows[sk + 1][sj + step_top],
            rows[sk + 1][sj + 2 * step_top],
            rows[sk][sj + 2 * step_top],
            rows[sk - 1][sj + 2 * step_top],
            rows[sk - 1][sj + step_top],
            rows[sk - 1][sj],
            rows[sk - 1][sj - step_top],
            rows[sk - 1][sj - 2 * step_top],
            rows[sk][sj - 2 * step_top],
            rows[sk + 1][sj - 2 * step_top],
            rows[sk + 1][sj - step_top],
        ]
        build_limb(mb, rim, side, s, is_front)


def build_limb(mb: MeshBuilder, rim: list[int], side: str, s: float, front: bool) -> None:
    """Loft a muscular amphibious limb with webbed 4-toed paw, hooked claws, and hydrofoil fin."""
    hip, elbow, wrist, _ = limb_joints(s, front)
    parent_bone = "chest" if front else "pelvis"
    upper = f"upper_fore_{side}" if front else f"thigh_{side}"
    lower = f"lower_fore_{side}" if front else f"shin_{side}"
    paw = f"front_paw_{side}" if front else f"foot_{side}"

    dir_u = (elbow - hip).normalized()
    dir_l = (wrist - elbow).normalized()
    heading = radians(14.0 if front else 18.0)
    ahead = V((s * sin(heading), cos(heading), 0.0)).normalized()
    across = V((s * cos(heading), -sin(heading), 0.0)).normalized()

    palm = V((wrist.x + ahead.x * 0.070, wrist.y + ahead.y * 0.070, 0.030))
    scale = 1.0 if front else 1.08

    # Muscular predator limbs: fuller deltoids, coiled thighs, sturdy tapered forearms & wrists
    loops = [
        (hip.lerp(elbow, 0.24), (V((s, 0.0, 0.0)).lerp(dir_u, 0.65)).normalized(), 0.094, 0.106, blend_w(parent_bone, upper, 0.72)),
        (hip.lerp(elbow, 0.56), dir_u, 0.078, 0.088, upper),
        (hip.lerp(elbow, 0.84), dir_u.lerp(dir_l, 0.22).normalized(), 0.064, 0.068, blend_w(upper, lower, 0.22)),
        (elbow, dir_u.lerp(dir_l, 0.50).normalized(), 0.064, 0.070, blend_w(upper, lower, 0.50)),
        (elbow.lerp(wrist, 0.26), dir_u.lerp(dir_l, 0.82).normalized(), 0.062, 0.068, blend_w(upper, lower, 0.84)),
        (elbow.lerp(wrist, 0.58), dir_l, 0.054, 0.058, lower),
        (elbow.lerp(wrist, 0.86), dir_l, 0.044, 0.046, blend_w(lower, paw, 0.25)),
        (wrist, dir_l.lerp(ahead, 0.40).normalized(), 0.048, 0.040, blend_w(lower, paw, 0.72)),
        (V((wrist.x + ahead.x * 0.038, wrist.y + ahead.y * 0.038, 0.038)), ahead, 0.060, 0.028, paw),
        (palm, ahead, 0.070, 0.022, paw),
        (palm + ahead * 0.030, ahead, 0.056, 0.016, paw),
    ]

    prev_ring = rim
    n = len(rim)
    for p, tangent, rad_a, rad_b, w in loops:
        t = tangent.normalized()
        front_v = Y_AXIS - t * Y_AXIS.dot(t)
        if front_v.length < 1e-4:
            front_v = Z_AXIS - t * Z_AXIS.dot(t)
        front_v.normalize()
        top_v = (t.cross(front_v) * s).normalized()
        front_v = (top_v.cross(t) * s).normalized()
        ring = []
        for i in range(n):
            ang = tau * i / n
            pt = p + scale * (front_v * (rad_b * cos(ang)) + top_v * (rad_a * sin(ang)))
            if pt.z < 0.008:
                pt.z = 0.008
            ring.append(mb.add_point(pt, w))
        mb.connect(prev_ring, ring, f"{PREFIX}_Skin")
        prev_ring = ring
    mb.cap_fan(prev_ring, f"{PREFIX}_Skin", reverse=False)

    # 4 splayed amphibious webbed toes + wicked hooked ivory claws
    toe_angles = (-40.0, -13.0, 14.0, 41.0)
    toe_lengths = (0.074, 0.106, 0.102, 0.070) if front else (0.066, 0.095, 0.092, 0.064)
    toe_roots: list[V] = []
    toe_mids: list[V] = []
    toe_tips: list[V] = []

    for idx, (deg, tlen) in enumerate(zip(toe_angles, toe_lengths)):
        rad = radians(deg)
        tdir = (ahead * cos(rad) + across * sin(rad)).normalized()
        root_p = palm + across * ((idx - 1.5) * 0.032) + ahead * 0.014
        root_p.z = 0.023
        mid_p = root_p + tdir * (tlen * 0.56) + Z_AXIS * 0.002
        tip_p = root_p + tdir * tlen
        tip_p.z = 0.018
        toe_roots.append(root_p)
        toe_mids.append(mid_p)
        toe_tips.append(tip_p)

        mb.sweep(
            [root_p, mid_p, tip_p],
            [(0.015, 0.013), (0.013, 0.011), (0.009, 0.008)],
            f"{PREFIX}_Skin",
            paw,
            sides=5,
        )
        claw_len = 0.066 if front else 0.048
        c0 = tip_p - tdir * 0.008 + Z_AXIS * 0.002
        c1 = tip_p + tdir * (claw_len * 0.45) + Z_AXIS * 0.008
        c2 = tip_p + tdir * (claw_len * 0.85) - Z_AXIS * 0.004
        c3 = tip_p + tdir * claw_len - Z_AXIS * 0.009
        c3.z = max(0.009, c3.z)
        mb.sweep([c0, c1, c2, c3], [0.0095, 0.0082, 0.0045, 0.0012], f"{PREFIX}_Teeth", paw, sides=5)

    # Clean compact 3D interdigital webbing stretched between adjacent toes
    for idx in range(3):
        a0, a2 = toe_roots[idx], toe_tips[idx]
        b0, b2 = toe_roots[idx + 1], toe_tips[idx + 1]
        mid_edge = a2.lerp(b2, 0.5) - ahead * 0.020
        mid_edge.z = 0.014
        top_h = Z_AXIS * 0.0038
        bot_h = -Z_AXIS * 0.0028
        p_top = [a0 + top_h, a2 * 0.84 + a0 * 0.16 + top_h, mid_edge + top_h, b2 * 0.84 + b0 * 0.16 + top_h, b0 + top_h]
        p_bot = [a0 + bot_h, a2 * 0.84 + a0 * 0.16 + bot_h, mid_edge + bot_h, b2 * 0.84 + b0 * 0.16 + bot_h, b0 + bot_h]
        for pt in p_bot:
            pt.z = max(0.009, pt.z)
        mb.loft([p_top, p_bot], f"{PREFIX}_Fin", paw, cap_start=True, cap_end=True)

    build_limb_fin(mb, elbow, wrist, side, s, front, lower)


def build_limb_fin(mb: MeshBuilder, elbow: V, wrist: V, side: str, s: float, front: bool, bone: str) -> None:
    """Sculpted swept-back cartilaginous stabilizer fin trailing off each forearm/shin."""
    limb_dir = (wrist - elbow).normalized()
    out_back = V((s * 0.66, -0.74, 0.12 if front else -0.05)).normalized()
    fin_normal = limb_dir.cross(out_back).normalized()
    depth = 0.135 if front else 0.095

    spans = [
        (0.06, 0.04, 0.007),
        (0.24, 0.82, 0.010),
        (0.42, 1.00, 0.009),
        (0.56, 0.62, 0.007),  # ragged battle notch
        (0.72, 0.84, 0.007),
        (0.92, 0.12, 0.004),
    ]
    rows: list[list[V]] = []
    for t, flare, thick in spans:
        base = elbow.lerp(wrist, t) + out_back * 0.024
        tip = base + out_back * (depth * flare) + limb_dir * (0.045 * flare)
        mid = base.lerp(tip, 0.45)
        rows.append([
            base + fin_normal * (thick * 1.4),
            mid + fin_normal * thick,
            tip + fin_normal * 0.002,
            tip - fin_normal * 0.002,
            mid - fin_normal * thick,
            base - fin_normal * (thick * 1.4),
        ])
    mb.loft(rows, f"{PREFIX}_Fin", bone)


def build_fin_blade(
    mb: MeshBuilder,
    lead_pts: list[tuple[float, float]],
    trail_pts: list[tuple[float, float]],
    thick_profile: list[float],
    weight_fn,
    chord_divs: int = 4,
    ray_amp: float = 0.0032,
) -> None:
    """Build a watertight 3D airfoil fin blade in the YZ symmetry plane with cartilaginous ray fluting."""
    assert len(lead_pts) == len(trail_pts) == len(thick_profile)
    rows: list[list[V]] = []
    n_span = len(lead_pts)
    for si in range(n_span):
        yl, zl = lead_pts[si]
        yt, zt = trail_pts[si]
        th = thick_profile[si]
        s_frac = si / max(1, n_span - 1)

        ring: list[V] = []
        for ci in range(chord_divs + 1):
            c = ci / chord_divs
            y = yl + (yt - yl) * c
            z = zl + (zt - zl) * c
            foil = sin(pi * (c ** 0.72)) if 0.0 < c < 1.0 else 0.0
            edge_min = 0.0035 * (1.0 - 0.55 * s_frac) if ci == 0 else (0.0020 if ci == chord_divs else 0.0)
            flute = ray_amp * (1.0 - 0.55 * s_frac) * (0.5 + 0.5 * cos(c * pi * 6.0)) * foil
            x = th * foil + edge_min + flute
            ring.append(V((x, y, z)))
        for ci in range(chord_divs, -1, -1):
            c = ci / chord_divs
            y = yl + (yt - yl) * c
            z = zl + (zt - zl) * c
            foil = sin(pi * (c ** 0.72)) if 0.0 < c < 1.0 else 0.0
            edge_min = 0.0035 * (1.0 - 0.55 * s_frac) if ci == 0 else (0.0020 if ci == chord_divs else 0.0)
            flute = ray_amp * (1.0 - 0.55 * s_frac) * (0.5 + 0.5 * cos(c * pi * 6.0)) * foil
            x = -(th * foil + edge_min + flute)
            ring.append(V((x, y, z)))
        rows.append(ring)

    mb.loft(rows, f"{PREFIX}_Fin", lambda p, r, c: weight_fn(p, r / max(1, n_span - 1)))


def build_dorsal_and_caudal_fins(mb: MeshBuilder) -> None:
    """Build the iconic 0.58 m knife-blade dorsal fin, rear finlet, and sweeping thresher caudal fin."""
    # 1. ICONIC TALL 0.58 m KNIFE-BLADE DORSAL FIN (spine z=0.64 -> razor apex z=1.22!)
    dorsal_lead = [
        (0.36, 0.61),
        (0.28, 0.70),
        (0.18, 0.81),
        (0.08, 0.92),
        (-0.02, 1.01),
        (-0.11, 1.09),
        (-0.19, 1.15),
        (-0.27, 1.20),
        (-0.33, 1.222),  # razor swept-back apex at z = 1.22 m!
    ]
    dorsal_trail = [
        (-0.21, 0.60),   # clean seamless junction into dorsal spine (no rear lump!)
        (-0.17, 0.69),
        (-0.10, 0.76),   # Battle Notch #2 (lower ragged shark-fight tear)
        (-0.19, 0.83),
        (-0.18, 0.92),
        (-0.11, 0.99),   # Battle Notch #1 (prominent upper battle notch!)
        (-0.23, 1.06),
        (-0.28, 1.14),
        (-0.34, 1.212),
    ]
    dorsal_thick = [0.034, 0.028, 0.022, 0.017, 0.014, 0.011, 0.0085, 0.0055, 0.0022]

    def dorsal_weight(p: V, s_frac: float) -> dict[str, float]:
        t = forest.smoothstep(0.04, 0.34, s_frac)
        return merge_w((axial_weight(p.y), 1.0 - t), ("dorsal_fin", t))

    build_fin_blade(mb, dorsal_lead, dorsal_trail, dorsal_thick, dorsal_weight, chord_divs=4, ray_amp=0.0038)

    # Raised dark cartilaginous fin-ray spines hugging both flanks of the dorsal blade
    ray_specs = [
        ((0.28, 0.64), (0.04, 0.93), (-0.28, 1.18), 0.009),
        ((0.15, 0.64), (-0.04, 0.89), (-0.23, 1.08), 0.008),
        ((0.02, 0.64), (-0.08, 0.84), (-0.18, 0.95), 0.007),
        ((-0.09, 0.63), (-0.13, 0.76), (-0.18, 0.83), 0.006),
    ]
    for (y0, z0), (y1, z1), (y2, z2), r0 in ray_specs:
        for _, s in SIDES:
            pts = [
                V((s * 0.022, y0, z0)),
                V((s * 0.013, y1, z1)),
                V((s * 0.005, y2, z2)),
            ]
            mb.sweep(
                pts,
                [r0, r0 * 0.62, 0.0016],
                f"{PREFIX}_Fin",
                lambda p, r, c: dorsal_weight(p, forest.smoothstep(0.62, 1.18, p.z)),
                sides=4,
            )

    # 2. SECONDARY PELVIC DORSAL FINLET (on tail_01/tail_02)
    finlet_lead = [(-0.48, 0.56), (-0.58, 0.65), (-0.69, 0.71), (-0.77, 0.735)]
    finlet_trail = [(-0.69, 0.51), (-0.69, 0.59), (-0.73, 0.67), (-0.78, 0.728)]
    finlet_thick = [0.016, 0.011, 0.007, 0.002]
    build_fin_blade(
        mb,
        finlet_lead,
        finlet_trail,
        finlet_thick,
        lambda p, _sf: axial_weight(p.y),
        chord_divs=3,
        ray_amp=0.002,
    )

    # 3. SWEEPING THRESHER-SHARK CAUDAL FIN (bold asymmetric crescent silhouette!)
    # Dominant upper thresher blade sweeping high & back to y = -1.21, z = 0.81!
    caudal_up_lead = [
        (-0.80, 0.46),
        (-0.89, 0.52),
        (-0.99, 0.60),
        (-1.08, 0.68),
        (-1.16, 0.76),
        (-1.21, 0.815),
    ]
    caudal_up_trail = [
        (-0.97, 0.42),
        (-1.02, 0.46),
        (-1.07, 0.54),
        (-1.05, 0.60),  # crisp battle notch near upper lobe!
        (-1.14, 0.69),
        (-1.205, 0.805),
    ]
    caudal_up_thick = [0.024, 0.018, 0.014, 0.010, 0.0065, 0.002]
    build_fin_blade(
        mb,
        caudal_up_lead,
        caudal_up_trail,
        caudal_up_thick,
        lambda p, sf: blend_w("tail_03", "tail_04", forest.smoothstep(0.05, 0.45, sf)),
        chord_divs=4,
        ray_amp=0.0028,
    )

    # Bold lower shark crescent lobe sweeping back & down to y = -1.11, z = 0.145
    caudal_lo_lead = [
        (-0.81, 0.40),
        (-0.89, 0.34),
        (-0.98, 0.27),
        (-1.05, 0.19),
        (-1.10, 0.145),
    ]
    caudal_lo_trail = [
        (-0.97, 0.42),
        (-1.02, 0.36),
        (-1.04, 0.28),
        (-1.08, 0.20),
        (-1.105, 0.155),
    ]
    caudal_lo_thick = [0.021, 0.015, 0.011, 0.007, 0.002]
    build_fin_blade(
        mb,
        caudal_lo_lead,
        caudal_lo_trail,
        caudal_lo_thick,
        lambda p, sf: blend_w("tail_03", "tail_04", forest.smoothstep(0.05, 0.40, sf)),
        chord_divs=3,
        ray_amp=0.0022,
    )


def build_head_jaw_teeth_and_glow(mb: MeshBuilder) -> None:
    """Sculpt lower jaw, fused armored brows, piercing cyan eyes, double-row curved fangs, gills & photophores."""
    # 1. LOWER SHARK MANDIBLE (rigidly weighted to jaw so it hinges cleanly without cheek stretch!)
    jaw_profile = [
        (0.60, 0.120, 0.455, 0.525),
        (0.67, 0.158, 0.448, 0.530),
        (0.75, 0.146, 0.454, 0.522),
        (0.83, 0.115, 0.464, 0.518),
        (0.91, 0.078, 0.476, 0.516),
        (0.97, 0.042, 0.488, 0.512),
        (1.00, 0.014, 0.496, 0.506),
    ]
    jaw_rows: list[list[V]] = []
    for y, w, bot_z, top_z in jaw_profile:
        ring = []
        for i in range(16):
            ang = tau * i / 16
            u = 0.5 - 0.5 * cos(ang)
            z = top_z - (top_z - bot_z) * (u ** 1.45)
            x = w * sin(ang)
            ring.append(V((x, y, z)))
        jaw_rows.append(ring)
    mb.loft(jaw_rows, f"{PREFIX}_Skin", "jaw")

    # Recessed fleshy tongue & upper/lower mouth cavity lining (painted dark crimson-plum!)
    mb.sweep(
        [(0.0, 0.64, 0.516), (0.0, 0.76, 0.516), (0.0, 0.87, 0.510), (0.0, 0.94, 0.505)],
        [(0.068, 0.017), (0.062, 0.015), (0.042, 0.011), (0.018, 0.006)],
        f"{PREFIX}_Skin",
        "jaw",
        sides=6,
    )

    # 2. FUSED ARMORED ORBITAL BROW RIDGES, CHEEK KEELS, PIERCING CYAN EYES & SLIT PUPILS
    for _, s in SIDES:
        # Fused sweeping shark supraorbital brow crest melting seamlessly into skull crown & neck!
        mb.sweep(
            [
                (s * 0.062, 0.898, 0.638),
                (s * 0.104, 0.838, 0.668),
                (s * 0.136, 0.770, 0.684),
                (s * 0.156, 0.695, 0.685),
                (s * 0.154, 0.618, 0.674),
                (s * 0.128, 0.556, 0.658),
            ],
            [0.009, (0.022, 0.014), (0.028, 0.017), (0.026, 0.017), (0.018, 0.013), 0.006],
            f"{PREFIX}_Skin",
            "head",
            sides=7,
        )
        # Sharp sub-orbital zygomatic ridge framing the lower eye rim
        mb.sweep(
            [
                (s * 0.102, 0.858, 0.592),
                (s * 0.146, 0.778, 0.596),
                (s * 0.178, 0.688, 0.602),
                (s * 0.174, 0.608, 0.608),
            ],
            [0.007, 0.016, 0.019, 0.007],
            f"{PREFIX}_Skin",
            "head",
            sides=6,
        )

        # Recessed dark slit nostril near the pointed shark snout tip
        mb.sweep(
            [(s * 0.056, 0.968, 0.588), (s * 0.044, 0.996, 0.584)],
            [0.005, 0.003],
            f"{PREFIX}_Skin",
            "head",
            sides=4,
        )

        # PIERCING PREDATOR EYE: blazing turquoise-cyan (#24f5e0) almond eye proud of dark eyelid rim!
        eye_c = V((s * 0.130, 0.794, 0.635))
        eye_n = V((s * 0.78, 0.58, 0.22)).normalized()
        eye_w = V((s * 0.56, -0.81, 0.16)).normalized()
        eye_h = (s * eye_w.cross(eye_n)).normalized()

        def add_lens(center: V, w_vec: V, h_vec: V, n_vec: V, mat: str, segs: int = 8) -> None:
            rows = []
            for a in (-1.35, -0.78, -0.25, 0.25, 0.78, 1.35):
                rows.append([
                    center + w_vec * sin(a) + cos(a) * (h_vec * cos(tau * i / segs) + n_vec * sin(tau * i / segs))
                    for i in range(segs)
                ])
            mb.loft(rows, mat, "head")

        # Narrow dark eyelid shadow rim seated snugly behind the cornea (never protruding as a cheek patch!)
        add_lens(eye_c - eye_n * 0.011, eye_w * 0.047, eye_h * 0.025, eye_n * 0.008, f"{PREFIX}_Skin", 8)
        # Prominent glowing turquoise-cyan predator eye cornea cleanly visible from front, 3/4, and side!
        add_lens(eye_c + eye_n * 0.006, eye_w * 0.046, eye_h * 0.024, eye_n * 0.018, f"{PREFIX}_EyeGlow", 10)
        # Razor-sharp vertical jet-black predator slit pupil centered cleanly on the cornea surface!
        add_lens(eye_c + eye_n * 0.023, eye_w * 0.0065, eye_h * 0.020, eye_n * 0.0045, f"{PREFIX}_Skin", 6)

    # 3. TWO SCULPTED ROWS OF VICIOUS CURVED NEEDLE SHARK FANGS (FinStalker_Teeth)
    # Varied aggressive shark dentition: towering anterior saber fangs + curved needle row!
    upper_outer = [
        (1.005, 0.036, 0.044, 0.0072),
        (0.974, 0.064, 0.062, 0.0095),  # prominent front saber fang!
        (0.936, 0.088, 0.046, 0.0078),
        (0.896, 0.110, 0.064, 0.0098),  # towering mid-anterior fang!
        (0.852, 0.128, 0.048, 0.0080),
        (0.808, 0.144, 0.044, 0.0075),
        (0.764, 0.158, 0.036, 0.0068),
        (0.720, 0.166, 0.030, 0.0062),
    ]
    upper_inner = [
        (0.950, 0.060, 0.036, 0.0058),
        (0.904, 0.084, 0.042, 0.0064),
        (0.858, 0.104, 0.036, 0.0058),
        (0.812, 0.118, 0.032, 0.0054),
        (0.766, 0.132, 0.026, 0.0050),
    ]
    lower_outer = [
        (0.966, 0.036, 0.040, 0.0068),
        (0.930, 0.060, 0.052, 0.0082),  # prominent lower interlocking fang!
        (0.888, 0.082, 0.040, 0.0068),
        (0.846, 0.100, 0.046, 0.0074),
        (0.804, 0.116, 0.036, 0.0064),
        (0.762, 0.130, 0.030, 0.0058),
        (0.720, 0.138, 0.026, 0.0052),
    ]

    for _, s in SIDES:
        for y, x, fh, fr in upper_outer:
            p0 = V((s * x, y, 0.548))
            p1 = p0 - Z_AXIS * (fh * 0.45) - Y_AXIS * 0.004 + X_AXIS * (s * 0.002)
            p2 = p0 - Z_AXIS * fh - Y_AXIS * 0.015 - X_AXIS * (s * 0.002)
            mb.sweep([p0, p1, p2], [fr, fr * 0.58, 0.001], f"{PREFIX}_Teeth", "head", sides=5, up=Y_AXIS)
        for y, x, fh, fr in upper_inner:
            p0 = V((s * x, y, 0.548))
            p1 = p0 - Z_AXIS * (fh * 0.48) - Y_AXIS * 0.009
            p2 = p0 - Z_AXIS * fh - Y_AXIS * 0.022
            mb.sweep([p0, p1, p2], [fr, fr * 0.52, 0.001], f"{PREFIX}_Teeth", "head", sides=4, up=Y_AXIS)
        for y, x, fh, fr in lower_outer:
            p0 = V((s * x, y, 0.504))
            p1 = p0 + Z_AXIS * (fh * 0.46) - Y_AXIS * 0.005
            p2 = p0 + Z_AXIS * fh - Y_AXIS * 0.015 - X_AXIS * (s * 0.004)
            mb.sweep([p0, p1, p2], [fr, fr * 0.56, 0.001], f"{PREFIX}_Teeth", "jaw", sides=5, up=Y_AXIS)

    # 4. GLOWING BIOLUMINESCENT GILL SLITS & LATERAL-LINE LURE-PORES (FinStalker_EyeGlow)
    for _, s in SIDES:
        # 4 glowing turquoise-cyan gill slits nestled deep inside the sculpted neck gill troughs
        for g_idx in range(4):
            gy = 0.422 + g_idx * 0.044
            gw = blend_w("chest", "neck_01", forest.smoothstep(0.42, 0.56, gy))
            pts = []
            for st in (-0.42, -0.14, 0.14, 0.42):
                ang = s * (pi * 0.53 + st * 0.42)
                py = gy - st * 0.018
                pts.append(body_surface_point(py, ang, extra_lift=0.002))
            mb.sweep(pts, [0.0030, 0.0056, 0.0056, 0.0030], f"{PREFIX}_EyeGlow", gw, sides=4)

        # Bioluminescent lateral-line lure-pores sweeping cleanly along lower cheek -> flank -> tail!
        # (Kept strictly below the sub-orbital ridge so the predator eye stays 100% crisp!)
        pore_specs = [
            (0.68, 1.56, 0.0068, 0.003, "head"),
            (0.36, 1.18, 0.0095, 0.004, None),
            (0.22, 1.05, 0.0105, 0.004, None),
            (0.08, 0.98, 0.0110, 0.004, None),
            (-0.06, 1.02, 0.0105, 0.004, None),
            (-0.20, 1.10, 0.0095, 0.004, None),
            (-0.36, 1.20, 0.0085, 0.003, None),
            (-0.52, 1.30, 0.0080, 0.003, None),
            (-0.68, 1.36, 0.0072, 0.003, None),
            (-0.84, 1.42, 0.0062, 0.003, None),
        ]
        for py, ang, rad, lift, b_over in pore_specs:
            p_fwd = body_surface_point(py + rad * 1.4, s * ang, extra_lift=lift)
            p_mid = body_surface_point(py, s * ang, extra_lift=lift + 0.004)
            p_aft = body_surface_point(py - rad * 1.4, s * ang, extra_lift=lift)
            w = b_over if b_over is not None else axial_weight(py)
            mb.sweep([p_fwd, p_mid, p_aft], [rad * 0.35, (rad * 0.85, rad * 0.55), rad * 0.35],
                     f"{PREFIX}_EyeGlow", w, sides=4)

        # 3 luminous lure-pores along the base of the tall dorsal fin so it gleams right at the waterline!
        for dy, dz, rad in ((0.22, 0.695, 0.009), (0.04, 0.690, 0.010), (-0.12, 0.675, 0.0085)):
            pts = [
                V((s * 0.026, dy + rad * 1.6, dz - 0.003)),
                V((s * 0.030, dy, dz)),
                V((s * 0.026, dy - rad * 1.6, dz - 0.003)),
            ]
            w = merge_w((axial_weight(dy), 0.55), ("dorsal_fin", 0.45))
            mb.sweep(pts, [rad * 0.30, (rad * 0.70, rad * 0.50), rad * 0.30], f"{PREFIX}_EyeGlow", w, sides=4)


def build_geometry() -> tuple[bpy.types.Object, float]:
    mb = MeshBuilder()
    build_body_and_limbs(mb)
    build_dorsal_and_caudal_fins(mb)
    build_head_jaw_teeth_and_glow(mb)
    shoulder_z = max(p.z for p in mb.verts if 0.22 <= p.y <= 0.42 and abs(p.x) <= 0.14)
    mesh = mb.build_object(f"{PREFIX}Mesh")
    return mesh, shoulder_z


# ---------------------------------------------------------------------------
# 1024x1024 Seamless Rest-Space Procedural PBR Baking


def _smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    span = e1 - e0
    if abs(span) < 1e-6:
        span = 1e-6
    t = np.clip((x - e0) / span, 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _mix_rgb(a: tuple[float, float, float], b: tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    a_arr = np.array(a, dtype=np.float32)
    b_arr = np.array(b, dtype=np.float32)
    return a_arr + (b_arr - a_arr) * np.clip(t, 0.0, 1.0)[..., None]


def _blend_rgb(base: np.ndarray, target: tuple[float, float, float], t: np.ndarray) -> np.ndarray:
    t_arr = np.clip(t, 0.0, 1.0)[..., None]
    tgt = np.array(target, dtype=np.float32)
    return base * (1.0 - t_arr) + tgt * t_arr


def _scar_mask(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Compute crisp diagonal healed battle-scar grooves & pale edges in 3D rest space."""
    scars = [
        # (center_xyz, dir_xyz, normal_xyz, half_len, width)
        ((0.18, 0.34, 0.56), (0.14, 0.72, 0.68), (0.95, -0.25, 0.18), 0.18, 0.0125),
        ((0.16, 0.23, 0.54), (0.12, 0.74, 0.66), (0.95, -0.25, 0.18), 0.15, 0.0110),
        ((-0.14, 0.05, 0.57), (-0.10, 0.65, -0.75), (-0.96, 0.18, 0.22), 0.19, 0.0125),
        ((-0.16, -0.26, 0.54), (-0.15, 0.70, 0.70), (-0.95, -0.22, 0.22), 0.16, 0.0115),
        # Snout bridge battle slash cleanly clear of the eye socket
        ((0.03, 0.90, 0.635), (0.68, 0.68, -0.26), (0.25, 0.15, 0.95), 0.10, 0.0080),
        ((-0.08, -0.58, 0.51), (-0.10, 0.80, 0.59), (-0.95, -0.20, 0.22), 0.14, 0.0100),
    ]
    groove = np.zeros(len(p), dtype=np.float32)
    lip = np.zeros(len(p), dtype=np.float32)
    for c, d, n, hlen, width in scars:
        c_v = np.array(c, np.float32)
        d_v = np.array(d, np.float32)
        d_v /= np.linalg.norm(d_v)
        n_v = np.array(n, np.float32)
        n_v /= np.linalg.norm(n_v)
        b_v = np.cross(n_v, d_v)
        b_v /= np.linalg.norm(b_v)
        rel = p - c_v
        along = rel @ d_v
        across = np.abs(rel @ b_v)
        depth = np.abs(rel @ n_v)
        end_fade = _smoothstep(hlen, hlen * 0.40, np.abs(along)) * _smoothstep(0.11, 0.02, depth)
        g = _smoothstep(width * 1.15, width * 0.18, across) * end_fade
        l_edge = _smoothstep(width * 2.5, width * 0.85, across) * (1.0 - g * 0.75) * end_fade
        groove = np.maximum(groove, g)
        lip = np.maximum(lip, l_edge)
    return groove, lip


def sample_material_fields(slot_name: str, p: np.ndarray) -> dict[str, np.ndarray | None]:
    """Pure rest-space 3D PBR sampler (albedo, height, roughness, emission) per material."""
    tab = field._table(SEED)
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ax = np.abs(x)

    def n3(freq, salt, coords=p):
        f = (freq, freq, freq) if isinstance(freq, (int, float)) else freq
        return field._value3(coords, f, salt, tab)

    def fbm(freq, salt, octaves=3, coords=p):
        f = (freq, freq, freq) if isinstance(freq, (int, float)) else freq
        return field._fbm3(coords, f, salt, tab, octaves=octaves)

    macro = fbm(3.5, 11, 3)
    mottle = fbm(11.0, 23, 3)
    fine = n3(64.0, 37)

    if slot_name == f"{PREFIX}_Skin":
        # Glossy wet abyssal shark-skin (display sRGB):
        # Midnight blue-black dorsally (#0b1620 -> rich abyssal navy-slate muscle highlights #1b3447)
        # counter-shading crisply across the mid-lower flank into pale bruised sea-grey belly (#526b75 -> #68848f)!
        dorsal_dark = (0.043, 0.086, 0.125)    # #0b1620 midnight blue-black dorsal
        dorsal_slate = (0.095, 0.180, 0.242)   # wet abyssal navy-slate musculature
        flank_mid = (0.175, 0.268, 0.322)      # counter-shading lateral blend zone
        belly_pale = (0.322, 0.420, 0.459)     # exact #526b75 pale bruised sea-grey belly
        belly_bruise = (0.205, 0.275, 0.325)   # bruised sea-slate shadow crease
        scar_pale = (0.500, 0.605, 0.635)      # crisp pale healed battle slash
        scar_deep = (0.135, 0.085, 0.112)      # bruised deep scar groove

        # Dermal denticle micro-scales oriented along hydrodynamic +Y flow
        dent_u = y * 155.0 + ax * 40.0 + (mottle - 0.5) * 6.0
        dent_v = (z + ax * 0.7) * 185.0 + (macro - 0.5) * 4.0
        denticle = 0.5 + 0.5 * np.sin(dent_u) * np.cos(dent_v)
        dent_fine = n3((210.0, 140.0, 210.0), 47)

        # Classic predatory shark counter-shading demarcation: dark midnight blue-black back & outer limbs,
        # counter-shading cleanly along the lower flank into pale bruised sea-grey #526b75 belly & throat!
        mid_z = 0.462 + 0.042 * _smoothstep(-0.65, 0.60, y) - 0.048 * _smoothstep(0.60, 0.82, y)
        bar_wave = 0.5 + 0.5 * np.sin(y * 22.0 + (z - mid_z) * 11.0 + (macro - 0.5) * 4.0)
        tiger_bars = _smoothstep(0.46, 0.88, bar_wave) * _smoothstep(0.36, 0.62, z) * (1.0 - _smoothstep(0.68, 0.86, y))
        demarc = (z - mid_z) + (macro - 0.5) * 0.068 + (mottle - 0.5) * 0.034 - 0.048 * tiger_bars

        # Outer limbs & clawed paws stay menacing dark abyssal midnight-slate while belly & inner flanks glow pale sea-grey!
        outer_limb = _smoothstep(0.148, 0.198, ax) * (1.0 - _smoothstep(0.38, 0.54, z))
        distal_limb = 1.0 - _smoothstep(0.16, 0.34, z)
        limb_dark = np.clip(np.maximum(outer_limb * 0.92, distal_limb * 0.95), 0.0, 1.0)
        belly_t = 1.0 - _smoothstep(-0.042, 0.052, demarc)
        belly_t *= (1.0 - limb_dark)
        # Pale sea-grey strictly on the lower chin/throat underside (NOT inside the open mouth!)
        jaw_underside = _smoothstep(0.58, 0.72, y) * (1.0 - _smoothstep(0.464, 0.486, z))
        belly_t = np.maximum(belly_t, jaw_underside * 0.88)

        # Anatomical muscle-band chevron shading along flanks & tail myomeres
        myomere = 0.5 + 0.5 * np.cos((y * 34.0 - np.abs(z - mid_z) * 46.0) + (macro - 0.5) * 2.5)
        muscle_band = myomere * (1.0 - _smoothstep(0.52, 0.72, y)) * _smoothstep(0.04, 0.14, ax)

        albedo = _mix_rgb(dorsal_dark, dorsal_slate, 0.36 * mottle + 0.34 * muscle_band + 0.18 * denticle + 0.12 * macro)
        albedo = _blend_rgb(albedo, dorsal_dark, tiger_bars * 0.62)
        albedo = _blend_rgb(albedo, flank_mid, _smoothstep(-0.09, 0.04, -demarc) * (1.0 - belly_t) * (1.0 - limb_dark * 0.8) * 0.68)
        belly_col = _mix_rgb(belly_bruise, belly_pale, 0.44 + 0.46 * macro + 0.10 * fine)
        albedo = albedo * (1.0 - belly_t[..., None]) + belly_col * belly_t[..., None]
        # Extra dark midnight sheen on paws & lower forearms/shins for grounded dark-fantasy weight
        albedo = _blend_rgb(albedo, (0.032, 0.068, 0.102), distal_limb * 0.65)

        # Crisp dark dorsal keel & brow ridge contrast
        dorsal_ridge_dark = _smoothstep(0.075, 0.01, ax) * _smoothstep(0.58, 0.67, z)
        albedo = _blend_rgb(albedo, (0.022, 0.046, 0.074), dorsal_ridge_dark * 0.65)

        # Dark bruised gill-slit troughs on neck
        gill_trough = (
            _smoothstep(0.39, 0.44, y) * (1.0 - _smoothstep(0.57, 0.62, y))
            * _smoothstep(0.12, 0.16, ax) * _smoothstep(0.40, 0.47, z) * (1.0 - _smoothstep(0.57, 0.64, z))
            * _smoothstep(0.25, 0.85, -np.sin((y - 0.41) * (tau / 0.044)))
        )
        albedo = _blend_rgb(albedo, (0.016, 0.034, 0.052), gill_trough * 0.78)

        # Healed pale battle slashes across shoulder, flank, and snout
        scar_groove, scar_lip = _scar_mask(p)
        albedo = _blend_rgb(albedo, scar_pale, scar_lip * 0.88)
        albedo = _blend_rgb(albedo, scar_deep, scar_groove * 0.88)

        # Dark fleshy wet abyssal crimson-plum mouth cavity, gums & tongue right to the front teeth!
        mouth_cavity = (
            _smoothstep(0.59, 0.66, y) * (1.0 - _smoothstep(0.99, 1.03, y))
            * _smoothstep(0.175, 0.120, ax)
            * _smoothstep(0.486, 0.498, z) * (1.0 - _smoothstep(0.542, 0.556, z))
        )
        albedo = _blend_rgb(albedo, (0.160, 0.036, 0.058), mouth_cavity * 0.96)

        # Pitch-black vertical slit pupil ONLY (tight radius matching cornea front; ZERO cheek halo!)
        eye_dist = np.sqrt((ax - 0.130) ** 2 + (y - 0.794) ** 2 + (z - 0.635) ** 2)
        pupil_dark = _smoothstep(0.038, 0.028, eye_dist)
        albedo = _blend_rgb(albedo, (0.004, 0.006, 0.010), pupil_dark * 0.98)

        height = (
            0.52
            + 0.11 * (denticle - 0.5)
            + 0.06 * (dent_fine - 0.5)
            + 0.11 * (muscle_band - 0.5)
            + 0.09 * (mottle - 0.5)
            + 0.14 * scar_lip
            - 0.25 * scar_groove
            - 0.16 * gill_trough
        )

        # Glossy wet dermal denticle micro-roughness strictly in 0.18..0.32 (no diffuse cheek smudge!)
        rough = 0.215 + 0.045 * (1.0 - denticle) + 0.030 * (mottle - 0.5) + 0.060 * scar_lip - 0.025 * dorsal_ridge_dark
        rough = rough * (1.0 - 0.28 * mouth_cavity)
        rough = np.clip(rough, 0.18, 0.32)

        # Subtle bioluminescent cyan lateral-line pores & gill-rim glow in Skin emission map
        lat_z = 0.505 + 0.045 * np.sin((y + 0.2) * 2.2)
        lat_band = np.exp(-((z - lat_z) / 0.020) ** 2) * _smoothstep(0.06, 0.12, ax) * (1.0 - _smoothstep(0.68, 0.78, y))
        pore_dots = _smoothstep(0.74, 0.96, 0.5 + 0.5 * np.cos(y * 56.0 + (macro - 0.5) * 2.0))
        dorsal_base_glow = (
            _smoothstep(0.065, 0.015, ax)
            * _smoothstep(-0.24, -0.14, y) * (1.0 - _smoothstep(0.24, 0.36, y))
            * _smoothstep(0.58, 0.635, z)
            * _smoothstep(0.55, 0.92, 0.5 + 0.5 * np.cos(y * 42.0))
        )
        glow_mask = np.clip(0.55 * lat_band * pore_dots + 0.45 * gill_trough + 0.50 * dorsal_base_glow, 0.0, 1.0)
        glow_mask *= (1.0 - pupil_dark)
        emit = glow_mask[..., None] * np.array((0.080, 0.950, 0.865), np.float32) * 0.75

        return {"albedo": np.clip(albedo, 0.0, 1.0), "height": np.clip(height, 0.0, 1.0), "roughness": rough, "emission": emit}

    if slot_name == f"{PREFIX}_Fin":
        # Translucent-edged ragged cartilaginous dorsal/pectoral/caudal fins with dark bone rays
        base_dark = (0.040, 0.080, 0.118)
        mid_teal = (0.115, 0.220, 0.265)
        edge_transl = (0.295, 0.460, 0.495)
        ray_bone = (0.022, 0.044, 0.068)

        dorsal_zone = _smoothstep(0.58, 0.66, z) * _smoothstep(-0.42, -0.22, y)
        caudal_zone = 1.0 - _smoothstep(-0.88, -0.76, y)
        limb_zone = _smoothstep(0.14, 0.22, ax)

        ang_dorsal = np.arctan2(z - 0.52, y - 0.06)
        ang_caudal = np.arctan2(z - 0.43, -(y + 0.80))
        ang_limb = y * 18.0 + z * 24.0
        ray_phase = dorsal_zone * (ang_dorsal * 16.0) + caudal_zone * (ang_caudal * 14.0) + limb_zone * ang_limb
        rays = (0.5 + 0.5 * np.cos(ray_phase + (mottle - 0.5) * 1.4)) ** 2.6
        micro_rib = 0.5 + 0.5 * np.cos(ray_phase * 4.0 + fine * 1.5)

        dorsal_tip = _smoothstep(0.68, 1.18, z) * dorsal_zone
        dorsal_trail = _smoothstep(0.12, -0.22, y) * _smoothstep(0.64, 0.85, z) * dorsal_zone
        caudal_tip = _smoothstep(0.10, 0.42, np.sqrt((y + 0.86) ** 2 + (z - 0.43) ** 2)) * caudal_zone
        limb_edge = _smoothstep(0.020, 0.004, np.abs(ax - 0.27)) * limb_zone
        edge_t = np.clip(0.85 * dorsal_tip + 0.65 * dorsal_trail + 0.90 * caudal_tip + 0.55 * limb_edge, 0.0, 1.0)
        edge_t = np.clip(edge_t * (0.76 + 0.34 * mottle), 0.0, 1.0)

        albedo = _mix_rgb(base_dark, mid_teal, 0.35 * macro + 0.48 * edge_t)
        albedo = _blend_rgb(albedo, edge_transl, edge_t ** 1.35 * (1.0 - 0.45 * rays))
        albedo = _blend_rgb(albedo, ray_bone, rays * (0.78 - 0.25 * edge_t))

        height = 0.42 + 0.32 * rays + 0.08 * micro_rib + 0.08 * (mottle - 0.5) - 0.14 * edge_t
        rough = np.clip(0.20 + 0.10 * (1.0 - edge_t) + 0.07 * rays + 0.04 * (fine - 0.5), 0.16, 0.36)

        vein_base = dorsal_zone * _smoothstep(0.86, 0.64, z) * _smoothstep(0.45, 0.90, 1.0 - rays) * _smoothstep(0.35, 0.75, mottle)
        vein_rim = (dorsal_tip ** 2.1 + caudal_tip ** 2.2) * (0.35 + 0.65 * mottle) * 0.42
        emit = np.clip(vein_base * 0.55 + vein_rim, 0.0, 1.0)[..., None] * np.array((0.141, 0.961, 0.878), np.float32)
        return {"albedo": np.clip(albedo, 0.0, 1.0), "height": np.clip(height, 0.0, 1.0), "roughness": rough, "emission": emit}

    if slot_name == f"{PREFIX}_Teeth":
        ivory_tip = (0.925, 0.885, 0.735)
        bone_mid = (0.765, 0.685, 0.525)
        gum_root = (0.355, 0.235, 0.180)

        flute = 0.5 + 0.5 * np.sin((x * 260.0 + y * 220.0) + (mottle - 0.5) * 3.0)
        is_fang = _smoothstep(0.20, 0.40, z)
        fang_tip = np.clip(np.abs(z - 0.524) / 0.038, 0.0, 1.0)
        claw_tip = _smoothstep(0.026, 0.009, z)
        tip_t = is_fang * fang_tip + (1.0 - is_fang) * claw_tip

        albedo = _mix_rgb(gum_root, bone_mid, _smoothstep(0.08, 0.48, tip_t))
        albedo = _blend_rgb(albedo, ivory_tip, _smoothstep(0.38, 0.90, tip_t) * (0.85 + 0.15 * flute))
        albedo *= (0.92 + 0.14 * fine)[..., None]

        height = 0.50 + 0.22 * (flute - 0.5) + 0.12 * (mottle - 0.5) + 0.06 * (fine - 0.5)
        rough = np.clip(0.36 - 0.16 * tip_t + 0.05 * (fine - 0.5), 0.18, 0.42)
        return {"albedo": np.clip(albedo, 0.0, 1.0), "height": np.clip(height, 0.0, 1.0), "roughness": rough, "emission": None}

    # FinStalker_EyeGlow: Vivid piercing predator turquoise-cyan (#24f5e0) eyes, glowing gills & lure-pores!
    core_bright = (0.32, 1.00, 0.95)
    cyan_bright = (0.065, 0.961, 0.878)   # deeply saturated #24f5e0 so AgX preserves electric turquoise!
    teal_rim = (0.015, 0.420, 0.460)

    eye_dist = np.sqrt((ax - 0.130) ** 2 + (y - 0.794) ** 2 + (z - 0.635) ** 2)
    is_eye = _smoothstep(0.085, 0.052, eye_dist)
    eye_phi = np.arctan2(z - 0.635, y - 0.794)
    iris_fibres = 0.5 + 0.5 * np.sin(eye_phi * 28.0 + (mottle - 0.5) * 4.0)
    eye_r = np.clip(eye_dist / 0.044, 0.0, 1.0)

    eye_col = _mix_rgb(core_bright, cyan_bright, _smoothstep(0.12, 0.52, eye_r))
    eye_col = _blend_rgb(eye_col, teal_rim, _smoothstep(0.65, 1.0, eye_r) * (0.72 + 0.28 * iris_fibres))

    pore_pulse = 0.55 + 0.45 * mottle
    pore_col = _mix_rgb(teal_rim, cyan_bright, 0.42 + 0.58 * pore_pulse)
    pore_col = _blend_rgb(pore_col, core_bright, _smoothstep(0.72, 0.96, mottle) * 0.35)

    glow_col = eye_col * is_eye[..., None] + pore_col * (1.0 - is_eye[..., None])
    albedo = np.clip(glow_col * 0.85, 0.0, 1.0)
    emit = np.clip(glow_col * (0.90 + 0.10 * fine)[..., None], 0.0, 1.0)
    height = 0.50 + 0.10 * (iris_fibres - 0.5) * is_eye + 0.10 * (mottle - 0.5)
    rough = np.clip(0.12 + 0.08 * (1.0 - is_eye) + 0.04 * (fine - 0.5), 0.10, 0.24)
    return {"albedo": albedo, "height": np.clip(height, 0.0, 1.0), "roughness": rough, "emission": emit}


def bake_all_materials(mesh_obj: bpy.types.Object, tex_dir: Path) -> None:
    """Unwrap per material slot and rasterize 1024x1024 seamless rest-space PBR atlases."""
    tex_dir.mkdir(parents=True, exist_ok=True)
    forest.unwrap_per_material(mesh_obj)

    normal_strengths = {
        f"{PREFIX}_Skin": 2.4,
        f"{PREFIX}_Fin": 2.6,
        f"{PREFIX}_Teeth": 1.6,
        f"{PREFIX}_EyeGlow": 0.9,
    }
    emit_strengths = {
        f"{PREFIX}_Skin": 1.35,
        f"{PREFIX}_Fin": 1.15,
        f"{PREFIX}_Teeth": 0.0,
        f"{PREFIX}_EyeGlow": 2.75,
    }

    size = ATLAS_SIZE
    for slot_idx, mat_name in enumerate(MATERIAL_SLOTS):
        chunks = forest.triangle_texels(mesh_obj, slot_idx, size)
        albedo = np.zeros((size * size, 3), dtype=np.float32)
        height = np.zeros(size * size, dtype=np.float32)
        rough = np.full(size * size, 0.25, dtype=np.float32)
        emission = np.zeros((size * size, 3), dtype=np.float32)
        covered = np.zeros(size * size, dtype=bool)

        if not chunks:
            raise RuntimeError(f"Material slot {mat_name} has no UV coverage!")

        flat = np.concatenate([c[0] for c in chunks])
        points = np.concatenate([c[1] for c in chunks])
        sampled = sample_material_fields(mat_name, points)
        albedo[flat] = sampled["albedo"]
        height[flat] = sampled["height"]
        rough[flat] = sampled["roughness"]
        if sampled["emission"] is not None:
            emission[flat] = sampled["emission"]
        covered[flat] = True

        albedo_img = forest.dilate(albedo.reshape(size, size, 3), covered.reshape(size, size).copy(), 12)
        height_img = forest.dilate(height.reshape(size, size, 1), covered.reshape(size, size).copy(), 12)[..., 0]
        rough_img = forest.dilate(rough.reshape(size, size, 1), covered.reshape(size, size).copy(), 12)[..., 0]
        has_emit = emit_strengths[mat_name] > 0.0 and float(np.max(emission)) > 0.005
        emit_img = (
            forest.dilate(emission.reshape(size, size, 3), covered.reshape(size, size).copy(), 12)
            if has_emit
            else None
        )

        # Exact Blender bottom-row-first -> OpenGL tangent-space normal map flip convention
        normal_img = field.normal_map(height_img[::-1], normal_strengths[mat_name])[::-1]

        img_albedo = forest.new_image(f"{mat_name}_albedo", size, np.clip(albedo_img, 0.0, 1.0), False, tex_dir)
        img_normal = forest.new_image(f"{mat_name}_normal", size, np.clip(normal_img, 0.0, 1.0), True, tex_dir)
        img_rough = forest.new_image(f"{mat_name}_roughness", size, np.clip(rough_img, 0.0, 1.0), True, tex_dir)
        img_emit = (
            forest.new_image(f"{mat_name}_emissive", size, np.clip(emit_img, 0.0, 1.0), False, tex_dir)
            if has_emit
            else None
        )

        mat = mesh_obj.data.materials[slot_idx]
        mat.name = mat_name
        mat.use_backface_culling = True
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        for node in list(nodes):
            if node.type != "OUTPUT_MATERIAL":
                nodes.remove(node)
        out_node = nodes.get("Material Output") or nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Specular IOR Level"].default_value = 0.56 if mat_name in (f"{PREFIX}_Skin", f"{PREFIX}_Fin") else 0.45
        links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

        tex_col = nodes.new("ShaderNodeTexImage")
        tex_col.image = img_albedo
        links.new(tex_col.outputs["Color"], bsdf.inputs["Base Color"])

        tex_nrm = nodes.new("ShaderNodeTexImage")
        tex_nrm.image = img_normal
        nrm_node = nodes.new("ShaderNodeNormalMap")
        nrm_node.inputs["Strength"].default_value = 1.0
        links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
        links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

        tex_rgh = nodes.new("ShaderNodeTexImage")
        tex_rgh.image = img_rough
        links.new(tex_rgh.outputs["Color"], bsdf.inputs["Roughness"])

        if img_emit is not None:
            tex_em = nodes.new("ShaderNodeTexImage")
            tex_em.image = img_emit
            links.new(tex_em.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = emit_strengths[mat_name]

        print(f"FIN_STALKER_BAKE {mat_name} size={size} covered={int(np.count_nonzero(covered))}")


# ---------------------------------------------------------------------------
# 60 Hz Zero-Skate Animation Solver


def ortho_frame_rotation(u_rest: V, n_rest: V, u_pose: V, n_pose: V) -> Quaternion:
    """Exact world delta quaternion taking rest frame (u_rest, n_rest) -> posed frame (u_pose, n_pose)."""
    e0 = u_rest.normalized()
    n0 = (n_rest - e0 * n_rest.dot(e0)).normalized()
    b0 = e0.cross(n0).normalized()
    e1 = u_pose.normalized()
    n1 = (n_pose - e1 * n_pose.dot(e1)).normalized()
    b1 = e1.cross(n1).normalized()
    m0 = Matrix((e0, n0, b0)).transposed()
    m1 = Matrix((e1, n1, b1)).transposed()
    return (m1 @ m0.transposed()).to_quaternion()


def gait_paw_offset(clip: str, phase: float, chain: str) -> tuple[float, float, float, bool]:
    """Zero-skate stance/swing offset: returns (dy, dz_lift, paw_pitch_rad, in_stance)."""
    spec = CLIPS[clip]
    stride = float(spec["stride"])
    duty = float(spec["duty"])
    offset = float(spec["contact_offsets"][chain])
    q = (phase - offset) % 1.0
    half_stance = 0.5 * stride * duty

    if q < duty:
        # Linear backward travel at exact ground speed -> zero foot skating!
        dy = half_stance - (q / duty) * (stride * duty)
        return dy, 0.0, 0.0, True

    s = (q - duty) / (1.0 - duty)
    ease = s * s * (3.0 - 2.0 * s)
    dy = -half_stance + ease * (stride * duty)
    clearance = 0.155 if clip == "run" else 0.115
    lift = clearance * (sin(pi * s) ** 1.15)
    # Keep paw pitch slightly upward during low clearance so claws NEVER scrape below z=0.005 m!
    paw_pitch = (-0.28 if clip == "run" else -0.18) * (sin(pi * s) ** 1.6) * cos(pi * (s - 0.18))
    if lift < 0.055:
        paw_pitch = max(0.0, paw_pitch)
    return dy, lift, paw_pitch, False


def eval_pose_params(clip: str, frame: int) -> dict:
    """Compute authored motion parameters for one 60 Hz sample."""
    spec = CLIPS[clip]
    frames = int(spec["frames"])
    phase = frame / frames
    t = frame / FPS
    theta = tau * phase

    pelvis_offset = V((0.0, 0.0, 0.0))
    pelvis_rot = [0.0, 0.0, 0.0]
    spine1_rot = [0.0, 0.0, 0.0]
    spine2_rot = [0.0, 0.0, 0.0]
    chest_rot = [0.0, 0.0, 0.0]
    neck_rot = [0.0, 0.0, 0.0]
    head_rot = [0.0, 0.0, 0.0]
    jaw_gape = 4.0
    dorsal_rot = [0.0, 0.0, 0.0]
    tail_yaw = [0.0, 0.0, 0.0, 0.0]
    tail_pitch = [0.0, 0.0, 0.0, 0.0]
    tail_roll = [0.0, 0.0, 0.0, 0.0]
    paw_overrides: dict[str, tuple[V, float, bool]] = {}
    death_fold = 0.0

    if clip == "idle":
        # Low predatory crouch (~1.08-1.12 m), gills/chest heaving, sinuous shark tail, jaws subtly parting
        breath = sin(theta)
        sway = sin(theta + 0.4)
        pelvis_offset = V((0.012 * sway, 0.0, -0.095 + 0.015 * breath))
        pelvis_rot = [-2.0 + 1.2 * breath, 3.0 * sway, 1.5 * sway]
        spine1_rot = [1.8 * breath, 4.0 * sin(theta - 0.4), 0.5 * sway]
        spine2_rot = [2.6 * breath, -2.5 * sway, -0.8 * sway]
        chest_rot = [3.2 * breath, -4.5 * sway, -1.2 * sway]
        neck_rot = [-2.5 * breath + 2.0, 4.0 * sin(theta + 0.8), 0.0]
        head_rot = [-2.0 - 1.5 * breath, 7.5 * sin(theta + 0.6) + 2.0 * sin(2.0 * theta), 2.5 * sin(theta)]
        jaw_gape = 5.0 + 5.0 * (0.5 + 0.5 * sin(theta - 0.9))
        dorsal_rot = [-1.5 * breath, -2.0 * sway, -3.0 * sway]
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (8.0 + 16.0 * u) * sin(theta - 1.15 * u)
            tail_pitch[i] = -2.0 + 2.5 * u * sin(theta - 0.8 * u)
            tail_roll[i] = 2.0 * sway * (1.0 - 0.5 * u)

    elif clip == "walk":
        # Low sinuous stalking prowl through shallow water
        pelvis_offset = V((0.028 * sin(theta), 0.0, -0.095 + 0.016 * cos(2.0 * theta - 0.6)))
        lat = sin(theta)
        c_lat = cos(theta)
        pelvis_rot = [-2.5 + 2.0 * cos(2.0 * theta), 9.0 * lat, 3.5 * c_lat]
        spine1_rot = [1.5 * sin(2.0 * theta), 6.0 * lat - 4.0 * c_lat, 1.5 * c_lat]
        spine2_rot = [1.0 * sin(2.0 * theta), -6.0 * lat - 3.0 * c_lat, -2.0 * c_lat]
        chest_rot = [-1.5 * sin(2.0 * theta), -10.0 * lat, -3.5 * c_lat]
        neck_rot = [2.5, 4.0 * lat, -1.0 * c_lat]
        head_rot = [-2.0 + 1.5 * cos(2.0 * theta), 2.5 * lat, 0.0]
        jaw_gape = 7.5 + 3.0 * sin(2.0 * theta)
        dorsal_rot = [0.0, -5.0 * lat, -3.5 * c_lat]
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (14.0 + 20.0 * u) * sin(theta - 1.35 * u)
            tail_pitch[i] = -1.5 + 2.5 * u * cos(theta - 1.2 * u)
            tail_roll[i] = -2.5 * c_lat * (1.0 - 0.5 * u)

    elif clip == "run":
        # SUBMERGED HYDRO-SKIM SPRINT:
        # Torso flattens super-low (-0.18 m), limbs sweep in rapid bounding swim/gallop,
        # tail whips furiously side-to-side like a shark, dorsal fin slices straight & menacing!
        surge = cos(theta - 0.8)
        whip = sin(theta)
        pelvis_offset = V((0.022 * whip, 0.025 * surge, -0.180 + 0.022 * surge))
        pelvis_rot = [-3.0 + 6.5 * cos(theta - 0.4), 10.0 * whip, 2.5 * whip]
        spine1_rot = [-1.5 + 4.5 * cos(theta - 0.8), 6.0 * whip, 1.0 * whip]
        spine2_rot = [-1.0 - 3.5 * cos(theta - 0.6), -6.0 * whip, -1.0 * whip]
        chest_rot = [2.0 - 6.0 * cos(theta - 0.2), -10.0 * whip, -2.0 * whip]
        neck_rot = [3.5 + 3.0 * cos(theta), 4.0 * whip, 0.0]
        head_rot = [-3.0 - 2.0 * cos(theta), 1.5 * whip, 0.0]
        jaw_gape = 13.0 + 5.0 * sin(theta)
        dorsal_rot = [-3.0, -2.0 * whip, -1.5 * whip]
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (16.0 + 34.0 * u) * sin(theta - 1.55 * u)
            # Keep lower caudal lobe safely above stone floor during low -0.18 m hydro-skim!
            tail_pitch[i] = 4.5 + 3.0 * u * cos(theta - 1.1 * u)
            tail_roll[i] = -3.0 * whip * (1.0 - 0.6 * u)

    elif clip == "attack":
        # SURFACE BREACH LUNGE (0.95 s, impact at 0.42 s / frame 25):
        # 0.00..0.24 s: Deep submerged coil into water
        # 0.24..0.42 s: Rockets UPWARD & FORWARD (+0.35 m arc), jaws wide open, webbed claws raking forward, snaps hard at 0.42 s!
        # 0.42..0.95 s: Splashdown & recovery to low crouch
        coil = forest.keyed(t, [(0.00, 0.0), (0.14, 0.85), (0.24, 1.0), (0.33, 0.15), (0.42, 0.0), (0.95, 0.0)])
        breach = forest.keyed(t, [(0.00, 0.0), (0.22, 0.0), (0.31, 0.72), (0.39, 1.0), (0.46, 0.88), (0.62, 0.22), (0.82, 0.0), (0.95, 0.0)])
        arc_z = forest.keyed(t, [(0.00, 0.0), (0.24, 0.0), (0.35, 1.0), (0.42, 0.86), (0.56, 0.10), (0.66, -0.18), (0.88, 0.0), (0.95, 0.0)])
        rake = forest.keyed(t, [(0.00, 0.0), (0.24, 0.0), (0.34, 0.70), (0.42, 1.0), (0.50, 0.62), (0.64, 0.0), (0.95, 0.0)])
        bite_rip = forest.keyed(t, [(0.00, 0.0), (0.41, 0.0), (0.47, 1.0), (0.58, -0.45), (0.78, 0.0), (0.95, 0.0)])

        pelvis_offset = V((
            0.03 * bite_rip,
            -0.18 * coil + 0.36 * breach,
            -0.095 - 0.105 * coil + 0.355 * arc_z,
        ))
        pelvis_rot = [12.0 * coil - 14.0 * arc_z, -6.0 * coil + 8.0 * bite_rip, 4.0 * bite_rip]
        spine1_rot = [10.0 * coil - 10.0 * arc_z, -5.0 * coil + 6.0 * bite_rip, 3.0 * bite_rip]
        spine2_rot = [-6.0 * coil + 8.0 * arc_z, 4.0 * bite_rip, 2.0 * bite_rip]
        chest_rot = [-12.0 * coil + 18.0 * arc_z, -4.0 * bite_rip, -3.0 * bite_rip]
        neck_rot = [8.0 * coil + 14.0 * arc_z - 8.0 * rake, 10.0 * bite_rip, 6.0 * bite_rip]
        head_rot = [10.0 * coil + 14.0 * arc_z - 16.0 * rake, 14.0 * bite_rip, 10.0 * bite_rip]
        jaw_gape = forest.keyed(t, [
            (0.00, 5.0), (0.18, 16.0), (0.31, 52.0), (0.37, 50.0),
            (0.42, 1.5), (0.48, 2.0), (0.64, 14.0), (0.86, 5.0), (0.95, 5.0),
        ])
        dorsal_rot = [-8.0 * coil + 12.0 * arc_z, 0.0, -8.0 * bite_rip]
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (-18.0 * coil + 28.0 * breach * sin((t - 0.24) * 14.0)) * u
            tail_pitch[i] = (6.0 * coil - 10.0 * arc_z) * u

        # Webbed clawed forelimbs sweep explosively FORWARD & UPWARD raking alongside the snapping jaws!
        for side, s in SIDES:
            _, _, wr, _ = limb_joints(s, True)
            _, _, ak, _ = limb_joints(s, False)
            if rake > 0.02 or arc_z > 0.15:
                rake_side = forest.keyed(t, [
                    (0.00, 0.0), (0.24, 0.0),
                    (0.35 if side == "l" else 0.37, 0.85),
                    (0.42, 1.0),
                    (0.54, 0.35), (0.66, 0.0), (0.95, 0.0),
                ])
                fore_target = wr + V((
                    -s * 0.085 * rake_side,
                    0.58 * rake_side + 0.18 * breach,
                    0.48 * max(rake_side, arc_z),
                ))
                # Pitch claws forward (+0.32 rad) into a slashing rake rather than pointing straight down!
                paw_overrides[f"fore_{side}"] = (fore_target, 0.32 * rake_side, False)
            hind_air = forest.keyed(t, [(0.00, 0.0), (0.29, 0.0), (0.37, 1.0), (0.46, 0.65), (0.56, 0.0), (0.95, 0.0)])
            if hind_air > 0.01:
                hind_target = ak + V((s * 0.03 * hind_air, -0.14 * hind_air + 0.22 * breach, 0.20 * hind_air))
                paw_overrides[f"hind_{side}"] = (hind_target, -0.22 * hind_air, False)

    elif clip == "hit":
        # Whipping lateral flinch recoil
        flinch = forest.keyed(t, [(0.00, 0.0), (0.085, 1.0), (0.24, -0.18), (0.38, 0.0)])
        pelvis_offset = V((0.065 * flinch, -0.135 * flinch, -0.095 + 0.025 * flinch))
        pelvis_rot = [-12.0 * flinch, -16.0 * flinch, 18.0 * flinch]
        spine1_rot = [-8.0 * flinch, -12.0 * flinch, 14.0 * flinch]
        spine2_rot = [6.0 * flinch, 10.0 * flinch, 10.0 * flinch]
        chest_rot = [12.0 * flinch, 18.0 * flinch, 12.0 * flinch]
        neck_rot = [16.0 * flinch, 24.0 * flinch, -8.0 * flinch]
        head_rot = [20.0 * flinch, 30.0 * flinch, -16.0 * flinch]
        jaw_gape = 5.0 + 30.0 * max(0.0, flinch)
        dorsal_rot = [-10.0 * flinch, -12.0 * flinch, 22.0 * flinch]
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (24.0 + 26.0 * u) * flinch
            tail_pitch[i] = 10.0 * u * flinch

    else:  # death (1.05 s): Rolls onto its flank with thrashing tail spasm settling flat on wet stone!
        jerk = forest.keyed(t, [(0.00, 0.0), (0.14, 1.0), (0.32, 0.0), (1.05, 0.0)])
        collapse = forest.smoothstep(0.14, 0.68, t)
        roll_p = forest.smoothstep(0.18, 0.74, t)
        settle = forest.smoothstep(0.62, 0.96, t)
        death_fold = forest.smoothstep(0.10, 0.68, t)

        pelvis_offset = V((0.12 * roll_p, -0.09 * jerk + 0.04 * collapse, -0.095 + 0.055 * jerk - 0.25 * collapse))
        pelvis_rot = [14.0 * jerk - 4.0 * collapse, 12.0 * jerk - 18.0 * collapse, 10.0 * jerk + 84.0 * roll_p]
        spine1_rot = [10.0 * jerk, -14.0 * collapse, 82.0 * roll_p]
        spine2_rot = [8.0 * jerk, -8.0 * collapse, 80.0 * roll_p]
        chest_rot = [14.0 * jerk - 4.0 * collapse, -4.0 * collapse, 80.0 * roll_p]
        neck_rot = [18.0 * jerk - 6.0 * collapse, 14.0 * collapse, 76.0 * roll_p]
        head_rot = [22.0 * jerk - 10.0 * settle, 22.0 * collapse, 78.0 * roll_p]
        jaw_gape = 5.0 + 38.0 * jerk + 18.0 * collapse * (1.0 - 0.3 * settle)
        dorsal_rot = [0.0, 0.0, 84.0 * roll_p]

        spasm_env = forest.smoothstep(0.30, 0.44, t) * (1.0 - forest.smoothstep(0.68, 0.94, t))
        spasm = sin((t - 0.34) * 19.0) * spasm_env
        for i in range(4):
            u = (i + 1) / 4.0
            tail_yaw[i] = (-16.0 - 24.0 * u) * collapse + (18.0 + 30.0 * u) * spasm
            tail_pitch[i] = 8.0 * jerk * u + 4.0 * u * abs(spasm)
            tail_roll[i] = (82.0 - 6.0 * u) * roll_p

    return {
        "clip": clip,
        "phase": phase,
        "t": t,
        "pelvis_offset": pelvis_offset,
        "pelvis_rot": pelvis_rot,
        "spine1_rot": spine1_rot,
        "spine2_rot": spine2_rot,
        "chest_rot": chest_rot,
        "neck_rot": neck_rot,
        "head_rot": head_rot,
        "jaw_gape": jaw_gape,
        "dorsal_rot": dorsal_rot,
        "tail_yaw": tail_yaw,
        "tail_pitch": tail_pitch,
        "tail_roll": tail_roll,
        "paw_overrides": paw_overrides,
        "death_fold": death_fold,
    }


def apply_fin_stalker_pose(rig: bpy.types.Object, params: dict) -> float:
    """Apply hierarchical world-space pose and exact 3D 2-bone limb IK; return max stance target error."""
    forest.reset_pose(rig)
    pelvis_offset: V = params["pelvis_offset"]
    forest.set_pelvis_offset(rig, pelvis_offset)

    rotations: dict[str, Quaternion] = {"root": Quaternion()}
    pivots: dict[str, V] = {"root": V((0.0, 0.0, 0.0))}

    def set_joint(name: str, world_rot: Quaternion) -> None:
        parent = forest.PARENTS[name][0]
        rotations[name] = world_rot
        if name == "pelvis":
            pivots[name] = forest.JOINTS[name][0] + pelvis_offset
        else:
            pivots[name] = pivots[parent] + rotations[parent] @ (forest.JOINTS[name][0] - forest.JOINTS[parent][0])
        forest.set_world_rotation(rig.pose.bones[name], rotations[parent].inverted() @ world_rot)

    def set_euler(name: str, p_deg: float, y_deg: float, r_deg: float) -> None:
        set_joint(name, forest.world_quaternion(radians(p_deg), radians(y_deg), radians(r_deg)))

    set_euler("pelvis", *params["pelvis_rot"])
    set_euler("spine_01", *params["spine1_rot"])
    set_euler("spine_02", *params["spine2_rot"])
    set_euler("chest", *params["chest_rot"])
    set_euler("neck_01", *params["neck_rot"])
    set_euler("head", *params["head_rot"])
    set_joint("jaw", rotations["head"] @ Quaternion(X_AXIS, radians(-params["jaw_gape"])))
    set_euler("dorsal_fin", *params["dorsal_rot"])

    for idx in range(4):
        set_euler(
            f"tail_0{idx + 1}",
            params["tail_pitch"][idx],
            params["tail_yaw"][idx],
            params["tail_roll"][idx],
        )

    clip = params["clip"]
    phase = params["phase"]
    moving = clip in ("walk", "run")
    death_fold = params["death_fold"]
    stance_targets: list[tuple[str, V]] = []

    for side, s in SIDES:
        for front in (True, False):
            chain = ("fore_" if front else "hind_") + side
            upper_n = f"upper_fore_{side}" if front else f"thigh_{side}"
            lower_n = f"lower_fore_{side}" if front else f"shin_{side}"
            paw_n = f"front_paw_{side}" if front else f"foot_{side}"
            parent_n = "chest" if front else "pelvis"

            hip_rest, elbow_rest, wrist_rest, _ = limb_joints(s, front)
            pivot = pivots[parent_n] + rotations[parent_n] @ (hip_rest - forest.JOINTS[parent_n][0])

            if clip == "death":
                # Natural heavy relaxed sprawl: top (left, s=-1) limbs droop downward toward the stone!
                roll_droop = (-28.0 if s > 0 else -42.0) * death_fold
                up_rel = forest.world_quaternion(
                    radians((-24.0 if front else 28.0) * death_fold),
                    radians(s * 14.0 * death_fold),
                    radians(roll_droop),
                )
                lo_rel = forest.world_quaternion(
                    radians((38.0 if front else -42.0) * death_fold),
                    0.0,
                    radians((-10.0 if s < 0 else 8.0) * death_fold),
                )
                pw_rel = forest.world_quaternion(radians(-18.0 * death_fold), 0.0, 0.0)
                set_joint(upper_n, rotations[parent_n] @ up_rel)
                set_joint(lower_n, rotations[upper_n] @ lo_rel)
                set_joint(paw_n, rotations[lower_n] @ pw_rel)
                continue

            target = wrist_rest.copy()
            paw_pitch = 0.0
            in_stance = True
            if chain in params["paw_overrides"]:
                target, paw_pitch, in_stance = params["paw_overrides"][chain]
            elif moving:
                dy, lift, paw_pitch, in_stance = gait_paw_offset(clip, phase, chain)
                splay = s * (0.045 if clip == "run" else 0.025) * (lift / 0.12)
                target += V((splay, dy, lift))

            u_rest = elbow_rest - hip_rest
            v_rest = wrist_rest - elbow_rest
            l1, l2 = u_rest.length, v_rest.length
            to_tgt = target - pivot
            raw_dist = to_tgt.length
            max_reach = l1 + l2 - 0.0025
            min_reach = abs(l1 - l2) + 0.02
            dist = max(min_reach, min(raw_dist, max_reach))
            direction = to_tgt.normalized() if raw_dist > 1e-6 else -Z_AXIS

            pole_hint = V((s * 0.42, -1.0 if front else 1.0, 0.14)).normalized()
            pole = (pole_hint - direction * pole_hint.dot(direction)).normalized()
            along = 0.5 * (dist + (l1 * l1 - l2 * l2) / dist)
            perp = sqrt(max(0.0, l1 * l1 - along * along))
            elbow_pos = pivot + direction * along + pole * perp
            wrist_pos = pivot + direction * dist

            n_rest = u_rest.cross(v_rest).normalized()
            u_pose = (elbow_pos - pivot).normalized()
            v_pose = (wrist_pos - elbow_pos).normalized()
            n_pose = u_pose.cross(v_pose)
            if n_pose.length < 1e-5:
                n_pose = direction.cross(pole) * (1.0 if front else -1.0)
            n_pose.normalize()
            if n_pose.dot(n_rest) < 0.0:
                n_pose = -n_pose

            q_upper = ortho_frame_rotation(u_rest, n_rest, u_pose, n_pose)
            q_lower = ortho_frame_rotation(v_rest, n_rest, v_pose, n_pose)
            set_joint(upper_n, q_upper)
            set_joint(lower_n, q_lower)
            paw_yaw = radians(s * (-8.0 if not in_stance else 0.0))
            set_joint(paw_n, forest.world_quaternion(paw_pitch, paw_yaw, 0.0))

            if in_stance:
                stance_targets.append((paw_n, target))

    bpy.context.view_layer.update()
    if not stance_targets:
        return 0.0
    return max((rig.pose.bones[name].head - tgt).length for name, tgt in stance_targets)


def evaluated_mesh_bounds(mesh_obj: bpy.types.Object) -> tuple[np.ndarray, np.ndarray]:
    """Return (min_xyz, max_xyz) in Blender world coordinates for current depsgraph pose."""
    deps = bpy.context.evaluated_depsgraph_get()
    eval_obj = mesh_obj.evaluated_get(deps)
    eval_mesh = eval_obj.to_mesh()
    mat = eval_obj.matrix_world
    coords = np.empty((len(eval_mesh.vertices), 3), dtype=np.float32)
    for i, v in enumerate(eval_mesh.vertices):
        p = mat @ v.co
        coords[i] = (p.x, p.y, p.z)
    eval_obj.to_mesh_clear()
    return coords.min(axis=0), coords.max(axis=0)


def bake_all_actions(rig: bpy.types.Object, mesh_obj: bpy.types.Object):
    """Bake all 6 clips at 60 Hz with hemisphere continuity, exact loop closure, and strict floor clearance."""
    rig.animation_data_create()
    rig.animation_data.use_nla = False

    actions: list[bpy.types.Action] = []
    stance_errors: dict[str, float] = {}
    clip_bounds_blender: dict[str, tuple[np.ndarray, np.ndarray]] = {}
    death_final_min_z = 0.0

    for key, spec in CLIPS.items():
        clip_name = f"{PREFIX}_{key.capitalize()}"
        action = bpy.data.actions.new(clip_name)
        action.use_fake_user = True
        rig.animation_data.action = action
        frames = int(spec["frames"])
        max_err = 0.0
        b_min = np.array([1e9, 1e9, 1e9], dtype=np.float32)
        b_max = np.array([-1e9, -1e9, -1e9], dtype=np.float32)
        prev_quats: dict[str, Quaternion] = {}

        for frame in range(frames + 1):
            eval_frame = 0 if (spec["loop"] and frame == frames) else frame
            params = eval_pose_params(key, eval_frame)
            err = apply_fin_stalker_pose(rig, params)

            lo, hi = evaluated_mesh_bounds(mesh_obj)
            if key == "death":
                target_z = 0.006
                if lo[2] < target_z or (frame >= int(frames * 0.65) and abs(lo[2] - target_z) > 0.002):
                    for _ in range(4):
                        lo, hi = evaluated_mesh_bounds(mesh_obj)
                        dz = target_z - float(lo[2])
                        if frame < int(frames * 0.65) and dz <= 0.0:
                            break
                        if abs(dz) < 0.0005:
                            break
                        params["pelvis_offset"] = params["pelvis_offset"] + V((0.0, 0.0, dz))
                        apply_fin_stalker_pose(rig, params)
                    lo, hi = evaluated_mesh_bounds(mesh_obj)
                if frame == frames:
                    death_final_min_z = float(lo[2])
            elif lo[2] < 0.005:
                # Keep every vertex cleanly above floor >= 0.005 m without disturbing stance IK targets
                for _ in range(3):
                    lo, hi = evaluated_mesh_bounds(mesh_obj)
                    if lo[2] >= 0.0052:
                        break
                    dz = 0.0056 - float(lo[2])
                    params["pelvis_offset"] = params["pelvis_offset"] + V((0.0, 0.0, dz))
                    err = apply_fin_stalker_pose(rig, params)
                lo, hi = evaluated_mesh_bounds(mesh_obj)

            b_min = np.minimum(b_min, lo)
            b_max = np.maximum(b_max, hi)
            max_err = max(max_err, err)

            for pb in rig.pose.bones:
                q = pb.rotation_quaternion.copy()
                if pb.name in prev_quats and prev_quats[pb.name].dot(q) < 0.0:
                    q = -q
                pb.rotation_quaternion = q
                prev_quats[pb.name] = q.copy()
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)

        # Blender 5.1 Slotted Actions: iterate layers -> strips -> channelbags -> fcurves
        for layer in action.layers:
            for strip in layer.strips:
                for channelbag in strip.channelbags:
                    for fcurve in channelbag.fcurves:
                        for point in fcurve.keyframe_points:
                            point.interpolation = "LINEAR"

        action.use_frame_range = True
        action.frame_end = frames
        actions.append(action)
        stance_errors[key] = round(max_err, 6)
        clip_bounds_blender[key] = (b_min, b_max)
        print(
            f"FIN_STALKER_CLIP {clip_name} frames={frames} dur={frames / FPS:.4f}s "
            f"stance_err={max_err:.6f}m min_z={float(b_min[2]):.4f}m max_z={float(b_max[2]):.4f}m"
        )

    return actions, stance_errors, clip_bounds_blender, death_final_min_z


# ---------------------------------------------------------------------------
# Verification & JSON Manifest Export


def blender_to_godot_bounds(b_min: np.ndarray, b_max: np.ndarray) -> tuple[list[float], list[float]]:
    """Convert Blender (X, Y forward, Z up) AABB to Godot (X, Y up, -Z forward) AABB."""
    g_min = [float(b_min[0]), float(b_min[2]), float(-b_max[1])]
    g_max = [float(b_max[0]), float(b_max[2]), float(-b_min[1])]
    return g_min, g_max


def verify_and_write_manifest(
    stance_errors: dict[str, float],
    clip_bounds_blender: dict[str, tuple[np.ndarray, np.ndarray]],
    death_final_min_z: float,
    shoulder_z: float,
) -> dict:
    glb, raw = forest.glb_document(OUT)
    access = glb["accessors"]
    nodes = glb["nodes"]
    joints = glb["skins"][0]["joints"]
    bone_names = [nodes[i]["name"] for i in joints]
    root_node = joints[bone_names.index("root")]

    expected_bones = {
        "root", "pelvis", "spine_01", "spine_02", "chest", "neck_01", "head", "jaw",
        "dorsal_fin", "tail_01", "tail_02", "tail_03", "tail_04",
        "upper_fore_l", "lower_fore_l", "front_paw_l",
        "upper_fore_r", "lower_fore_r", "front_paw_r",
        "thigh_l", "shin_l", "foot_l",
        "thigh_r", "shin_r", "foot_r",
    }
    assert set(bone_names) == expected_bones, f"Bone mismatch: {set(bone_names) ^ expected_bones}"
    assert len(glb["meshes"]) == 1 and len(glb["skins"]) == 1

    prims = glb["meshes"][0]["primitives"]
    pos_acc = [access[p["attributes"]["POSITION"]] for p in prims]
    rest_min = np.min([a["min"] for a in pos_acc], axis=0)
    rest_max = np.max([a["max"] for a in pos_acc], axis=0)
    tris = sum(access[p["indices"]]["count"] // 3 for p in prims)
    verts = sum(a["count"] for a in pos_acc)
    materials = [m["name"] for m in glb["materials"]]

    assert 5000 <= tris <= 9000, f"Triangle count {tris} outside 5,000..9,000 target!"
    assert materials == MATERIAL_SLOTS, f"Unexpected material order: {materials}"
    assert all("bufferView" in im for im in glb["images"]) and len(glb["images"]) >= 12
    for mat_doc in glb["materials"]:
        pbr = mat_doc.get("pbrMetallicRoughness", {})
        assert "baseColorTexture" in pbr, f"Missing baseColorTexture on {mat_doc['name']}"
        assert "metallicRoughnessTexture" in pbr, f"Missing metallicRoughnessTexture on {mat_doc['name']}"
        assert "normalTexture" in mat_doc, f"Missing normalTexture on {mat_doc['name']}"
        if mat_doc["name"] != f"{PREFIX}_Teeth":
            assert "emissiveTexture" in mat_doc, f"Missing emissiveTexture on {mat_doc['name']}"
    assert all("WEIGHTS_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in prims)
    length_m = float(rest_max[2] - rest_min[2])
    height_m = float(rest_max[1])
    assert 2.05 <= length_m <= 2.45, f"Nose-to-tail length {length_m:.3f} m out of range"
    assert 1.15 <= height_m <= 1.30, f"Dorsal fin height {height_m:.3f} m out of range"
    assert float(rest_min[1]) >= 0.005, f"Rest min Y (height) {rest_min[1]:.4f} below ground"
    assert death_final_min_z >= 0.005, f"Death final min_z {death_final_min_z:.4f} < 0.005"

    bin_start = 28 + struct.unpack_from("<I", raw, 12)[0]

    def read_samples(acc_idx: int) -> np.ndarray:
        a = access[acc_idx]
        view = glb["bufferViews"][a["bufferView"]]
        offset = bin_start + view.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(raw, "<f4", a["count"] * cols, offset).reshape(-1, cols)

    root_translation_channels = 0
    root_drift = 0.0
    durations: dict[str, float] = {}
    for anim in glb["animations"]:
        name = anim["name"]
        durations[name] = float(max(access[s["input"]]["max"][0] for s in anim["samplers"]))
        for ch in anim["channels"]:
            tgt = ch["target"]
            vals = read_samples(anim["samplers"][ch["sampler"]]["output"])
            if tgt["node"] == root_node:
                if tgt["path"] == "translation":
                    root_translation_channels += 1
                    root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
            if name.endswith(("_Idle", "_Walk", "_Run")):
                if vals.shape[1] == 4:
                    same = np.allclose(vals[0], vals[-1], atol=1e-4) or np.allclose(vals[0], -vals[-1], atol=1e-4)
                else:
                    same = np.allclose(vals[0], vals[-1], atol=1e-4)
                assert same, f"Loop seam mismatch in {name} node={tgt['node']} path={tgt['path']}"

    assert root_drift < 1e-5, f"root_translation_drift {root_drift} >= 1e-5!"
    assert len(durations) == 6, f"Expected 6 animations, got {len(durations)}"
    assert stance_errors["walk"] < 0.002, f"Walk stance error {stance_errors['walk']} too high!"
    assert stance_errors["run"] < 0.002, f"Run stance error {stance_errors['run']} too high!"

    anim_b_min = np.min([b[0] for b in clip_bounds_blender.values()], axis=0)
    anim_b_max = np.max([b[1] for b in clip_bounds_blender.values()], axis=0)
    assert float(anim_b_min[2]) >= 0.004, f"Animated min_z {anim_b_min[2]:.4f} clips floor!"
    anim_g_min, anim_g_max = blender_to_godot_bounds(anim_b_min, anim_b_max)
    clip_bounds_m = {}
    for k, (lo_b, hi_b) in clip_bounds_blender.items():
        lo_g, hi_g = blender_to_godot_bounds(lo_b, hi_b)
        clip_bounds_m[k] = {"min": lo_g, "max": hi_g}

    clips_manifest: dict[str, dict] = {}
    for key, spec in CLIPS.items():
        cname = f"{PREFIX}_{key.capitalize()}"
        dur = durations[cname]
        expected_dur = spec["frames"] / FPS
        assert abs(dur - expected_dur) < 0.002, f"{cname} duration {dur} != {expected_dur}"
        entry: dict = {"name": cname, "duration": round(dur, 6), "loop": bool(spec["loop"])}
        if key in ("walk", "run"):
            entry["stride"] = spec["stride"]
            entry["duty"] = spec["duty"]
            entry["speed"] = round(spec["stride"] / dur, 3)
            entry["contact_offsets"] = spec["contact_offsets"]
        if key == "attack":
            entry["impact"] = spec["impact"]
            entry["impact_frame"] = spec["impact_frame"]
        clips_manifest[key] = entry

    head_rest_blender = forest.JOINTS["head"][0].lerp(forest.JOINTS["head"][1], 0.36)
    head_rest_godot = [
        round(float(head_rest_blender.x), 4),
        round(float(head_rest_blender.z), 4),
        round(float(-head_rest_blender.y), 4),
    ]

    manifest = {
        "asset": OUT.name,
        "mob": MOB,
        "display": "Fin-Stalker",
        "skeleton": f"{PREFIX}Armature/Skeleton3D",
        "bone_names": bone_names,
        "bone_count": len(bone_names),
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "rest_bounds_min": [float(v) for v in rest_min],
        "rest_bounds_max": [float(v) for v in rest_max],
        "animated_bounds_m": {"min": anim_g_min, "max": anim_g_max},
        "clip_bounds_m": clip_bounds_m,
        "length_m": round(length_m, 4),
        "shoulder_height": round(float(shoulder_z), 4),
        "dorsal_fin_height": round(height_m, 4),
        "head_rest": head_rest_godot,
        "head_radius": 0.20,
        "head_half": 0.10,
        "aim_height": 0.56,
        "mesh_triangles": tris,
        "mesh_vertices": verts,
        "materials": materials,
        "embedded_images": len(glb["images"]),
        "atlas_size": ATLAS_SIZE,
        "clips": clips_manifest,
        "animations": {k: round(v, 6) for k, v in durations.items()},
        "authoring_fps": FPS,
        "root_translation_channels": root_translation_channels,
        "root_translation_drift": round(root_drift, 6),
        "max_stance_target_error_m": stance_errors,
        "death_final_min_z_m": round(death_final_min_z, 5),
        "seed": SEED,
        "blender": bpy.app.version_string,
        "source": "Original Ironwood Fin-Stalker procedural mesh, 1024x1024 rest-space PBR fields, 25-bone rig and 60 Hz motion; no external inputs.",
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3)",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": '"C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" --background --python-exit-code 1 --python tools/prepare_fin_stalker.py',
    }
    manifest_path = OUT.with_suffix(".json")
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"FIN_STALKER_OK tris={tris} verts={verts} bones={len(bone_names)} "
        f"images={len(glb['images'])} length={length_m:.3f}m height={height_m:.3f}m "
        f"root_drift={root_drift:.6f} death_min_z={death_final_min_z:.4f}m"
    )
    return manifest


# ---------------------------------------------------------------------------
# Cycles Dark-Tidewater Preview Captures


def _add_light(name: str, loc: tuple[float, float, float], target: tuple[float, float, float],
               color: tuple[float, float, float], energy: float, size: float) -> bpy.types.Object:
    data = bpy.data.lights.new(name, "AREA")
    data.shape = "DISK"
    data.energy = energy
    data.size = size
    data.color = color
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (V(target) - V(loc)).to_track_quat("-Z", "Y").to_euler()
    return obj


def render_preview_captures(rig: bpy.types.Object, actions: list[bpy.types.Action]) -> Path:
    """Render Cycles lit PBR previews of front, 3/4, side, close-up, hydro-skim run, breach attack, and death."""
    capture_dir = WORK / "captures"
    capture_dir.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.exposure = 0.45

    world = bpy.data.worlds.new("FinStalkerPreviewWorld")
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.030, 0.048, 0.062, 1.0)
    bg.inputs["Strength"].default_value = 0.85
    scene.world = world

    # Damp causeway slate floor (roughness 0.34 avoids harsh mirror spotlight discs while keeping wet sheen!)
    bpy.ops.mesh.primitive_plane_add(size=14.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    floor.name = "PreviewWetStone"
    fmat = bpy.data.materials.new("PreviewWetStoneMat")
    fnodes, flinks = fmat.node_tree.nodes, fmat.node_tree.links
    fbsdf = fnodes["Principled BSDF"]
    fbsdf.inputs["Base Color"].default_value = (0.032, 0.046, 0.056, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.34
    fbsdf.inputs["Specular IOR Level"].default_value = 0.42
    noise = fnodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 16.0
    noise.inputs["Detail"].default_value = 5.0
    bump = fnodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.12
    flinks.new(noise.outputs["Fac"], bump.inputs["Height"])
    flinks.new(bump.outputs["Normal"], fbsdf.inputs["Normal"])
    floor.data.materials.append(fmat)

    # Balanced aquatic studio lighting showing wet midnight-blue skin, pale counter-shaded belly, scars & cyan glow
    _add_light("KeyMoon", (2.8, 3.0, 3.0), (0.0, 0.05, 0.50), (0.90, 0.96, 1.00), 380.0, 2.8)
    _add_light("SideFill", (3.2, 0.2, 0.65), (0.0, 0.0, 0.45), (0.62, 0.82, 0.92), 140.0, 2.4)
    _add_light("FillOcean", (-3.2, 1.8, 1.4), (0.0, 0.0, 0.45), (0.48, 0.78, 0.90), 150.0, 3.0)
    _add_light("RimAbyss", (-2.2, -3.0, 2.4), (0.0, 0.0, 0.60), (0.58, 0.96, 0.98), 260.0, 2.4)

    cam_specs = {
        "front": ((0.0, 3.10, 0.65), (0.0, 0.10, 0.54), 38.0),
        "threeq": ((2.20, 2.10, 1.12), (0.0, -0.02, 0.52), 36.0),
        "side": ((3.40, -0.06, 0.62), (0.0, -0.06, 0.54), 36.0),
        "closeup": ((0.90, 1.44, 0.72), (0.0, 0.74, 0.56), 48.0),
        "attack_cam": ((2.55, 2.25, 1.28), (0.0, 0.18, 0.68), 34.0),
        "death_cam": ((2.35, 1.95, 1.50), (0.05, -0.05, 0.25), 35.0),
    }
    cameras: dict[str, bpy.types.Object] = {}
    for name, (loc, tgt, lens_mm) in cam_specs.items():
        cdata = bpy.data.cameras.new(name)
        cdata.type = "PERSP"
        cdata.lens = lens_mm
        cobj = bpy.data.objects.new(name, cdata)
        bpy.context.collection.objects.link(cobj)
        cobj.location = loc
        cobj.rotation_euler = (V(tgt) - V(loc)).to_track_quat("-Z", "Y").to_euler()
        cameras[name] = cobj

    by_name = {a.name: a for a in actions}
    shots = [
        ("01_front_idle.png", f"{PREFIX}_Idle", 0, "front"),
        ("02_threeq_idle.png", f"{PREFIX}_Idle", 0, "threeq"),
        ("03_side_idle.png", f"{PREFIX}_Idle", 0, "side"),
        ("04_closeup_head.png", f"{PREFIX}_Idle", 33, "closeup"),
        ("05_run_skim_side.png", f"{PREFIX}_Run", 6, "side"),
        ("06_run_skim_threeq.png", f"{PREFIX}_Run", 14, "threeq"),
        ("07_attack_breach_open.png", f"{PREFIX}_Attack", 21, "attack_cam"),
        ("08_attack_impact_snap.png", f"{PREFIX}_Attack", 25, "attack_cam"),
        ("09_death_settled.png", f"{PREFIX}_Death", 63, "death_cam"),
    ]

    for fname, clip_name, frame, cam_key in shots:
        action = by_name[clip_name]
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        scene.frame_set(frame)
        scene.camera = cameras[cam_key]
        scene.render.filepath = str(capture_dir / fname)
        bpy.ops.render.render(write_still=True)

    rig.animation_data.action = None
    print("FIN_STALKER_CAPTURES", capture_dir)
    return capture_dir


# ---------------------------------------------------------------------------
# Entrypoint


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    forest.reset_scene()
    forest.FPS = bpy.context.scene.render.fps = FPS

    rig = build_skeleton()
    mesh, shoulder_z = build_geometry()
    forest.RIG = rig
    forest.MESH = mesh

    for v in mesh.data.vertices:
        assert 1 <= len(v.groups) <= 4, f"Vertex {v.index} has {len(v.groups)} groups"
        wsum = sum(g.weight for g in v.groups)
        assert abs(wsum - 1.0) < 1e-3, f"Vertex {v.index} weight sum {wsum}"

    bake_all_materials(mesh, WORK / "textures")
    forest.skin_to_rig(mesh, rig)

    actions, stance_errors, clip_bounds_blender, death_final_min_z = bake_all_actions(rig, mesh)
    forest.setup_nla_and_export(actions, OUT)
    verify_and_write_manifest(stance_errors, clip_bounds_blender, death_final_min_z, shoulder_z)

    if "--no-captures" not in sys.argv:
        render_preview_captures(rig, actions)


if __name__ == "__main__":
    main()
