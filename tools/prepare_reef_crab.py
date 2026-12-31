"""Reef-Crab (`reef_crab`) — Drowned Causeway Armored War-Crustacean for Blood Champions.

Run with Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" ^
        --background --python-exit-code 1 --python tools/prepare_reef_crab.py

Authoring space: metres, +Y forward (facing player), +Z up, +X right / -X left.
glTF export (`export_yup=True`) maps to Godot: -Z forward, +Y up, +X right / -X left.

Outputs:
    assets/characters/tideborn/ironwood_reef_crab.glb
    assets/characters/tideborn/ironwood_reef_crab.json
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
from mathutils import Euler, Matrix, Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface  # noqa: E402

ROOT = TOOLS.parent
MOB = "reef_crab"
PREFIX = "ReefCrab"
DISPLAY = "Reef-Crab"
OUT_GLB = ROOT / "assets" / "characters" / "tideborn" / f"ironwood_{MOB}.glb"
OUT_JSON = OUT_GLB.with_suffix(".json")
WORK_DIR = ROOT / ".runtime" / MOB

FPS = 60
SEED = 20261231
ATLAS_SIZE = 1024

X = Vector((1.0, 0.0, 0.0))
Y = Vector((0.0, 1.0, 0.0))
Z = Vector((0.0, 0.0, 1.0))

SIDES = (("L", -1.0), ("R", 1.0))

# 4 Premium 1024x1024 procedural PBR materials (packed into GLB)
MAT_CARAPACE = "CarapaceChitin"
MAT_CLAW = "ClawIvoryBone"
MAT_BARNACLE = "BarnacleCoral"
MAT_EYES = "AbyssalEyes"
MATERIAL_SLOTS = [MAT_CARAPACE, MAT_CLAW, MAT_BARNACLE, MAT_EYES]

# Exact 6 x 60 Hz clips for TidebornMobVisual
CLIP_SPECS: dict[str, dict] = {
    "idle": {"name": f"{PREFIX}_Idle", "duration": 1.80, "loop": True},
    "walk": {
        "name": f"{PREFIX}_Walk",
        "duration": 0.80,
        "loop": True,
        "stride": 1.84,
        "speed": 2.30,
        "duty": 0.54,
    },
    "run": {
        "name": f"{PREFIX}_Run",
        "duration": 0.44,
        "loop": True,
        "stride": 2.55,
        "speed": 5.80,
        "duty": 0.44,
    },
    "attack": {
        "name": f"{PREFIX}_Attack",
        "duration": 0.88,
        "loop": False,
        "impact": 0.36,
        "impact_frame": 22,
    },
    "hit": {"name": f"{PREFIX}_Hit", "duration": 0.42, "loop": False},
    "death": {"name": f"{PREFIX}_Death", "duration": 1.05, "loop": False},
}

# 8 Articulated Segmented Walking Legs (mirrored across X: L=-X, R=+X)
# Wide splayed menacing war-crab stance (~1.38 m leg-to-leg width, lower legs raking aggressively
# outward-downward from arched knees, ALL 8 sharp chitin tips grounded squarely on Y = 0!).
LEG_SPECS = [
    (1, (0.29, 0.14, 0.33), (0.49, 0.28, 0.52), (0.63, 0.40, 0.008)),
    (2, (0.33, 0.01, 0.34), (0.55, 0.04, 0.54), (0.69, 0.08, 0.008)),
    (3, (0.32, -0.11, 0.33), (0.53, -0.17, 0.52), (0.66, -0.23, 0.008)),
    (4, (0.26, -0.22, 0.32), (0.43, -0.34, 0.47), (0.54, -0.44, 0.008)),
]

# Global registries populated during build
JOINTS: dict[str, tuple[Vector, Vector]] = {}
PARENTS: dict[str, tuple[str | None, bool]] = {}
DEFORM_BONES: list[str] = []
LEGS_DATA: list[dict] = []

# 3D rest-space feature registries for localized procedural PBR baking
BARNACLE_CENTERS: list[tuple[float, float, float, float]] = []
CORAL_CENTERS: list[tuple[float, float, float, float]] = []
CLAW_TIP_CENTERS: list[tuple[float, float, float, float]] = []
EYE_CENTERS: list[Vector] = []


# ---------------------------------------------------------------------------
# Deterministic Math Helpers


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(e0: float, e1: float, x: float) -> float:
    if abs(e1 - e0) < 1e-9:
        return 0.0 if x < e0 else 1.0
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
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
    x = sin(v * 127.1 + salt * 311.7 + SEED * 0.0031) * 43758.5453123
    return x - math.floor(x)


def to_godot(v: Vector) -> list[float]:
    """Convert Blender (X, Y forward, Z up) to Godot (X, Y up, -Z forward)."""
    return [round(float(v.x), 5), round(float(v.z), 5), round(float(-v.y), 5)]


def frame_basis(tangent: Vector, hint: Vector = Z) -> tuple[Vector, Vector]:
    t = tangent.normalized()
    ref = hint
    if abs(t.dot(ref)) > 0.92:
        ref = X if abs(t.dot(X)) < 0.85 else Y
    u = t.cross(ref).normalized()
    v = u.cross(t).normalized()
    return u, v


def blend(a: str, b: str, t: float) -> dict[str, float]:
    t = clamp(float(t), 0.0, 1.0)
    if t <= 1e-5:
        return {a: 1.0}
    if t >= 1.0 - 1e-5:
        return {b: 1.0}
    return {a: 1.0 - t, b: t}


def normalize_weights(w: dict[str, float]) -> dict[str, float]:
    items = [(k, float(v)) for k, v in w.items() if v > 1e-5 and k != "root"]
    if not items:
        return {"pelvis": 1.0}
    items.sort(key=lambda kv: kv[1], reverse=True)
    items = items[:4]
    total = sum(v for _, v in items)
    return {k: v / total for k, v in items}


# ---------------------------------------------------------------------------
# Scene & Watertight Multi-Material MeshBuilder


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
    CORAL_CENTERS.clear()
    CLAW_TIP_CENTERS.clear()
    EYE_CENTERS.clear()


def set_active(obj: bpy.types.Object) -> None:
    for other in bpy.context.selected_objects:
        other.select_set(False)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)


class MeshBuilder:
    """Watertight multi-material procedural mesh builder with exact vertex weights."""

    def __init__(self) -> None:
        self.verts: list[Vector] = []
        self.weights: list[dict[str, float]] = []
        self.faces: list[tuple[int, ...]] = []
        self.slots: list[int] = []
        self.smooth: list[bool] = []

    def add_vert(self, p: Vector | tuple[float, float, float], w) -> int:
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
        profile_fn=None,
    ) -> list[list[int]]:
        """Parallel-transported organic tube sweep with optional radial sculpting profile."""
        pts = [Vector(p) for p in path]
        rows: list[list[Vector]] = []
        n = len(pts)
        cur_up = Vector(up).normalized()
        for j, (pt, rad) in enumerate(zip(pts, radii)):
            t_vec = pts[min(j + 1, n - 1)] - pts[max(j - 1, 0)]
            if t_vec.length < 1e-6:
                t_vec = Y
            else:
                t_vec.normalize()
            if abs(t_vec.dot(cur_up)) > 0.94:
                alt = X if abs(t_vec.dot(X)) < 0.85 else Y
                side_vec = t_vec.cross(alt).normalized()
            else:
                side_vec = t_vec.cross(cur_up).normalized()
            cur_up = side_vec.cross(t_vec).normalized()
            rx, ry = rad if isinstance(rad, tuple) else (rad, rad)
            u_param = j / max(1, n - 1)
            row = []
            for i in range(sides):
                ang = tau * i / sides
                ca, sa = cos(ang), sin(ang)
                if profile_fn is not None:
                    sx, sy = profile_fn(ang, u_param)
                    p = pt + side_vec * (rx * sx) + cur_up * (ry * sy)
                else:
                    p = pt + side_vec * (rx * ca) + cur_up * (ry * sa)
                row.append(p)
            rows.append(row)
        return self.loft_closed(rows, mat, weight_fn, cap_start=cap_start, cap_end=cap_end, smooth=smooth)

    def add_spike(
        self,
        base: Vector,
        direction: Vector,
        length: float,
        base_r: float | tuple[float, float],
        mat: str,
        weight,
        sides: int = 5,
        curve: Vector | None = None,
        embed: float = 0.015,
        smooth: bool = False,
    ) -> None:
        """Curved armored chitin horn, marginal carapace tooth, or claw spine."""
        d = Vector(direction).normalized()
        c_vec = Vector(curve) if curve is not None else Vector((0.0, 0.0, 0.0))
        rx, ry = base_r if isinstance(base_r, tuple) else (base_r, base_r)
        path = [
            base - d * embed,
            base + d * (length * 0.25) + c_vec * 0.12,
            base + d * (length * 0.65) + c_vec * 0.55,
            base + d * length + c_vec,
        ]
        radii = [
            (rx * 1.12, ry * 1.12),
            (rx * 0.88, ry * 0.88),
            (rx * 0.44, ry * 0.44),
            (rx * 0.08, ry * 0.08),
        ]
        self.sweep(path, radii, mat, weight, sides=sides, smooth=smooth)

    def add_ellipsoid(
        self,
        center: Vector,
        radii: tuple[float, float, float],
        mat: str,
        weight,
        segs: int = 10,
        rings: int = 6,
        rot: Quaternion | None = None,
        smooth: bool = True,
    ) -> None:
        rx, ry, rz = radii
        q = rot or Quaternion((1.0, 0.0, 0.0, 0.0))
        rows = []
        for r in range(1, rings):
            phi = pi * r / rings
            sp, cp = sin(phi), cos(phi)
            row = []
            for s in range(segs):
                th = tau * s / segs
                local = Vector((rx * sp * cos(th), ry * sp * sin(th), rz * cp))
                row.append(center + q @ local)
            rows.append(row)
        r_ids = self.loft_closed(rows, mat, weight, cap_start=False, cap_end=False, smooth=smooth)
        p_top = self.add_vert(center + q @ Vector((0.0, 0.0, rz)), weight)
        p_bot = self.add_vert(center + q @ Vector((0.0, 0.0, -rz)), weight)
        for s in range(segs):
            nxt = (s + 1) % segs
            self.add_face((p_top, r_ids[0][nxt], r_ids[0][s]), mat, smooth=smooth)
            self.add_face((p_bot, r_ids[-1][s], r_ids[-1][nxt]), mat, smooth=smooth)

    def add_barnacle(
        self,
        center: Vector,
        normal: Vector,
        base_r: float,
        height: float,
        weight,
        sides: int = 7,
        salt: float = 0.0,
    ) -> None:
        """Sculpted calcified volcanic barnacle cone with fluted ridges & hollow crater mouth."""
        n = Vector(normal).normalized()
        u, v = frame_basis(n)
        layers = [
            (-height * 0.30, base_r * 1.18, 0.14),
            (height * 0.25, base_r * 0.96, 0.20),
            (height * 1.00, base_r * 0.50, 0.16),
            (height * 0.88, base_r * 0.34, 0.05),
            (height * 0.30, base_r * 0.14, 0.02),
        ]
        rows = []
        for li, (h_off, rad, flute_amp) in enumerate(layers):
            row = []
            for s in range(sides):
                ang = tau * s / sides + salt * 0.65
                flute = 1.0 + flute_amp * cos(ang * sides * 0.5 + salt)
                jag = (hash01(s * 4.7 + salt) - 0.5) * height * 0.15 if li in (2, 3) else 0.0
                row.append(center + n * (h_off + jag) + (u * cos(ang) + v * sin(ang)) * (rad * flute))
            rows.append(row)
        self.loft_closed(rows, MAT_BARNACLE, weight, cap_start=True, cap_end=True, smooth=False)
        mouth_pos = center + n * (height * 0.72)
        BARNACLE_CENTERS.append((mouth_pos.x, mouth_pos.y, mouth_pos.z, max(base_r * 0.70, height * 0.52)))

    def add_coral_ridge(
        self,
        base: Vector,
        direction: Vector,
        length: float,
        base_r: float,
        weight,
        salt: float = 0.0,
        branches: int = 2,
    ) -> None:
        """Organic gnarled stony reef-coral bulb/horn cluster fused onto dorsal shell armor."""
        d = Vector(direction).normalized()
        u, v = frame_basis(d)
        bend = u * (0.22 * length * (hash01(salt, 1.0) - 0.5)) + v * (0.22 * length * (hash01(salt, 2.0) - 0.5))
        path = [
            base - d * 0.022,
            base + d * (length * 0.32) + bend * 0.35,
            base + d * (length * 0.68) + bend * 0.78,
            base + d * length + bend,
        ]
        # Bulbous reef-coral knob tips (NOT flat crystal sticks!)
        radii = [base_r * 1.18, base_r * 0.90, base_r * 0.98, base_r * 0.58]

        def coral_prof(ang: float, t: float) -> tuple[float, float]:
            fl = 1.0 + 0.22 * sin(ang * 4.0 + t * 2.5 + salt) + 0.12 * cos(ang * 7.0 - salt)
            return cos(ang) * fl, sin(ang) * fl

        self.sweep(path, radii, MAT_BARNACLE, weight, sides=6, smooth=True, profile_fn=coral_prof)
        CORAL_CENTERS.append((path[-1].x, path[-1].y, path[-1].z, max(base_r * 2.4, length * 0.80)))

        for bi in range(branches):
            s_dir = 1.0 if bi % 2 == 0 else -1.0
            b_dir = (d * 0.62 + u * (0.68 * s_dir) + v * (0.32 * (1.0 - 2.0 * (bi % 2)))).normalized()
            b_base = path[1] if bi == 0 else path[2]
            b_len = length * (0.62 if bi == 0 else 0.48)
            b_path = [
                b_base - b_dir * 0.010,
                b_base + b_dir * (b_len * 0.55),
                b_base + b_dir * b_len,
            ]
            self.sweep(
                b_path,
                [base_r * 0.72, base_r * 0.76, base_r * 0.46],
                MAT_BARNACLE,
                weight,
                sides=6,
                smooth=True,
                profile_fn=coral_prof,
            )
            CORAL_CENTERS.append((b_path[-1].x, b_path[-1].y, b_path[-1].z, base_r * 2.0))

    def finish(self, rig: bpy.types.Object) -> bpy.types.Object:
        mesh = bpy.data.meshes.new(f"{PREFIX}Mesh")
        mesh.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        mesh.validate(verbose=False)
        mesh.update()

        for mname in MATERIAL_SLOTS:
            mat = bpy.data.materials.get(mname) or bpy.data.materials.new(mname)
            mesh.materials.append(mat)

        for poly, slot_idx, sm in zip(mesh.polygons, self.slots, self.smooth):
            poly.material_index = slot_idx
            poly.use_smooth = sm

        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()

        for v in mesh.vertices:
            if v.co.z < 0.002:
                v.co.z = 0.002
        mesh.update()

        obj = bpy.data.objects.new(f"{PREFIX}Mesh", mesh)
        bpy.context.collection.objects.link(obj)

        groups: dict[str, bpy.types.VertexGroup] = {}
        for vi, wdict in enumerate(self.weights):
            for bname, val in wdict.items():
                if bname not in groups:
                    groups[bname] = obj.vertex_groups.new(name=bname)
                groups[bname].add([vi], val, "REPLACE")

        return obj


# ---------------------------------------------------------------------------
# 1. Skeleton Definition (31 Bones)


def build_skeleton() -> bpy.types.Object:
    JOINTS.clear()
    PARENTS.clear()
    DEFORM_BONES.clear()
    LEGS_DATA.clear()

    def add_bone(name: str, parent: str, head, tail, connect: bool = False) -> None:
        JOINTS[name] = (Vector(head), Vector(tail))
        PARENTS[name] = (parent, connect)

    # Core carapace & front head/rostrum zone (lowercase "head" for Godot find_bone("head"))
    add_bone("pelvis", "root", (0.0, -0.02, 0.42), (0.0, -0.02, 0.62))
    add_bone("head", "pelvis", (0.0, 0.25, 0.48), (0.0, 0.42, 0.53))

    # Articulated stalked glossy abyssal eyes (perched cleanly above claws under rostrum brow!)
    for side, sx in SIDES:
        add_bone(f"Eyestalk_{side}", "head", (sx * 0.125, 0.295, 0.525), (sx * 0.165, 0.395, 0.585))
        add_bone(f"Mandible_{side}", "head", (sx * 0.105, 0.315, 0.370), (sx * 0.028, 0.435, 0.350))

    # Left Ripper Claw (-X): sleek, elongated jagged serrated cutting pincer held low-forward!
    add_bone("Claw_L_Shoulder", "pelvis", (-0.25, 0.22, 0.35), (-0.42, 0.35, 0.36))
    add_bone("Claw_L_Arm", "Claw_L_Shoulder", (-0.42, 0.35, 0.36), (-0.37, 0.48, 0.37), connect=True)
    add_bone("Claw_L_Upper", "Claw_L_Arm", (-0.35, 0.51, 0.40), (-0.17, 0.77, 0.41))
    add_bone("Claw_L_Lower", "Claw_L_Arm", (-0.36, 0.49, 0.35), (-0.17, 0.76, 0.32))

    # Right Crusher Claw (+X): MASSIVE heavy bulbous armored crusher held menacingly low-right
    # so BOTH glowing abyssal eyes stare unobstructed above the claws!
    add_bone("Claw_R_Shoulder", "pelvis", (0.25, 0.21, 0.34), (0.45, 0.34, 0.34))
    add_bone("Claw_R_Arm", "Claw_R_Shoulder", (0.45, 0.34, 0.34), (0.39, 0.47, 0.35), connect=True)
    add_bone("Claw_R_Upper", "Claw_R_Arm", (0.36, 0.50, 0.40), (0.16, 0.75, 0.41))
    add_bone("Claw_R_Lower", "Claw_R_Arm", (0.37, 0.48, 0.33), (0.16, 0.74, 0.29))

    # 8 Articulated Segmented Walking Legs (4 Left, 4 Right: coxa/femur + tibia/tarsus!)
    for side, sx in SIDES:
        for idx, hip_r, knee_r, tip_r in LEG_SPECS:
            hip = Vector((sx * hip_r[0], hip_r[1], hip_r[2]))
            knee = Vector((sx * knee_r[0], knee_r[1], knee_r[2]))
            tip = Vector((sx * tip_r[0], tip_r[1], tip_r[2]))
            tag = f"Leg_{side}{idx}"
            add_bone(f"{tag}_Upper", "pelvis", hip, knee)
            add_bone(f"{tag}_Lower", f"{tag}_Upper", knee, tip, connect=True)
            LEGS_DATA.append(
                {
                    "tag": tag,
                    "side": side,
                    "sx": sx,
                    "idx": idx,
                    "hip": hip,
                    "knee": knee,
                    "tip": tip,
                }
            )

    DEFORM_BONES.extend(JOINTS.keys())

    arm = bpy.data.armatures.new(f"{PREFIX}Armature")
    rig = bpy.data.objects.new(f"{PREFIX}Armature", arm)
    bpy.context.collection.objects.link(rig)
    set_active(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    root_b = eb.new("root")
    root_b.head = (0.0, 0.0, 0.0)
    root_b.tail = (0.0, 0.0, 0.14)
    root_b.use_deform = False
    root_b.roll = 0.0

    pending = dict(JOINTS)
    ordered: list[str] = []
    while pending:
        for name in list(pending):
            p_name = PARENTS[name][0]
            if p_name == "root" or p_name in ordered:
                ordered.append(name)
                del pending[name]

    for name in ordered:
        b = eb.new(name)
        h, t = JOINTS[name]
        b.head = tuple(h)
        b.tail = tuple(t)
        p_name, connect = PARENTS[name]
        b.parent = eb[p_name]
        b.use_connect = connect
        b.use_deform = True
        b.roll = 0.0

    bpy.ops.object.mode_set(mode="OBJECT")
    arm.display_type = "STICK"
    return rig


# ---------------------------------------------------------------------------
# 2. Wide Armored Hexagonal War-Carapace, Rostrum Horns, Barnacles & Reef Coral


def build_carapace_and_armor(mb: MeshBuilder) -> None:
    """Wide, broad-shouldered hexagonal armored sea-fort carapace (NOT a round beetle dome!),
    with sharp overhanging lateral armor eaves, terraced dorsal plate seams, serrated
    anterolateral spines, curved frontal rostrum horns, rich clustered volcanic barnacles
    & organic branching reef-coral crest pushing total peak height cleanly to ~0.86 m."""

    n_ang = 26
    # Broad, lower-slung menacing crab shield (widest at rx=0.495 m, sleeker armored crown peaking ~0.70 m,
    # with dorsal keel spines & reef-coral colonies rising to ~0.855 m!)
    shell_slices = [
        (0.240, 0.16, 0.14, 0.14, 0.10, 0.00),  # ventral sternum bottom
        (0.275, 0.28, 0.23, 0.23, 0.16, 0.00),  # thoracic underside
        (0.325, 0.36, 0.29, 0.28, 0.22, 0.00),  # leg-socket wall
        (0.390, 0.43, 0.33, 0.31, 0.30, 0.00),  # under-eave undercut
        (0.450, 0.495, 0.358, 0.352, 0.48, 0.00),  # SHARP BROAD HEXAGONAL ARMOR FLANGE!
        (0.492, 0.488, 0.362, 0.350, 0.46, 0.01),  # beveled upper armor lip
        (0.542, 0.438, 0.334, 0.328, 0.38, 0.02),  # terraced lower branchial plates
        (0.592, 0.368, 0.292, 0.290, 0.28, 0.03),  # sculpted mid carapace lobes
        (0.638, 0.285, 0.238, 0.242, 0.18, 0.03),  # gastric/cardiac upper armor shelf
        (0.674, 0.185, 0.168, 0.178, 0.10, 0.02),  # dorsal keel plate crown
        (0.698, 0.080, 0.088, 0.095, 0.04, 0.01),  # apex ridge
    ]

    rows: list[list[Vector]] = []
    for si, (zb, rx, ryf, ryb, hex_s, dome_a) in enumerate(shell_slices):
        row = []
        is_dorsal = si >= 5
        is_rim = si in (4, 5)
        for k in range(n_ang):
            ang = tau * k / n_ang
            ca, sa = cos(ang), sin(ang)

            # Iconic hexagonal war-crab planform:
            # Broad flared anterolateral shoulders (widest around sa ~ +0.16), angular rear bevels,
            # bold brow overhanging orbital eye notches!
            antero_broad = 1.0 + 0.11 * math.exp(-(((sa - 0.16) / 0.38) ** 2)) * (abs(ca) ** 1.2)
            hex_lobe = 1.0 + hex_s * 0.125 * cos(6.0 * ang - pi * 0.5)
            rear_taper = 1.0 - 0.16 * smoothstep(-0.30, -0.95, sa)
            orbit_notch = 0.0
            if sa > 0.52 and si in (3, 4, 5, 6):
                orbit_notch = 0.052 * math.exp(-(((abs(ca) - 0.34) / 0.12) ** 2))

            x = ca * rx * antero_broad * hex_lobe * rear_taper
            ry = ryf if sa >= 0.0 else ryb
            y = sa * ry * hex_lobe - orbit_notch * sa - 0.02
            z = zb

            if is_dorsal:
                # 1. Prominent longitudinal armored dorsal keel ridge (segmented scutes!)
                keel = 0.038 * math.exp(-((x / 0.068) ** 2)) * smoothstep(-0.34, -0.08, y) * smoothstep(0.32, 0.08, y)
                keel *= 0.78 + 0.28 * cos(y * 28.0)

                # 2. Deep sculpted anatomical cervical armor groove separating front gastric plate & branchial flanks
                cerv_y = 0.04 + 0.88 * (x * x)
                cerv_groove = 0.028 * math.exp(-(((y - cerv_y) / 0.030) ** 2)) * smoothstep(0.45, 0.10, abs(x))

                # 3. Bold raised branchial flank armor shields (left & right armored pauldrons!)
                branchial = 0.030 * math.exp(-(((abs(x) - 0.24) / 0.11) ** 2)) * math.exp(-(((y + 0.03) / 0.16) ** 2))

                # 4. Rear cardiac/intestinal terrace seam
                cardiac_groove = 0.020 * math.exp(-(((y + 0.16) / 0.028) ** 2)) * smoothstep(0.30, 0.05, abs(x))

                # 5. Deep battle-scar cleave across right-front carapace armor!
                scar_d = (x - 0.14) * 0.65 + (y - 0.09) * 0.76
                scar_along = (x - 0.14) * -0.76 + (y - 0.09) * 0.65
                battle_scar = 0.022 * math.exp(-((scar_d / 0.015) ** 2)) * smoothstep(0.15, 0.02, abs(scar_along))

                z += keel + branchial - cerv_groove - cardiac_groove - battle_scar + dome_a * (1.0 - abs(ca) * 0.30)

            # Fierce armored frontal brow visor jutting over eyestalks
            if si in (4, 5, 6) and sa > 0.62:
                visor = 0.034 * smoothstep(0.62, 0.96, sa)
                z += visor * (0.55 if si == 4 else 1.0)
                y += 0.028 * smoothstep(0.68, 0.98, sa)

            # Crisp armored ridge lip + battle notch along hexagonal rim
            if is_rim:
                eave_wave = 0.016 * sin(ang * 12.0) * smoothstep(-0.35, 0.65, sa)
                x += ca * eave_wave
                y += sa * eave_wave
                if ca < -0.55 and 0.12 < sa < 0.45:
                    chip = 0.028 * math.exp(-(((sa - 0.28) / 0.065) ** 2))
                    x -= ca * chip
                    y -= sa * chip

            row.append(Vector((x, y, z)))
        rows.append(row)

    def carapace_weight(pt: Vector, j: int, i: int, nrows: int):
        if pt.y > 0.24 and abs(pt.x) < 0.22 and pt.z > 0.42:
            return blend("pelvis", "head", smoothstep(0.24, 0.34, pt.y) * 0.45)
        return "pelvis"

    mb.loft_closed(rows, MAT_CARAPACE, carapace_weight, cap_start=True, cap_end=True, smooth=True)

    # B) Overlapping Armored Dorsal Keel Spine Scutes running front-to-back along spine crest!
    keel_scutes = [
        (Vector((0.0, 0.22, 0.62)), Vector((0.0, 0.45, 0.89)), 0.092, (0.030, 0.044)),
        (Vector((0.0, 0.10, 0.69)), Vector((0.0, 0.18, 0.98)), 0.098, (0.034, 0.048)),
        (Vector((0.0, -0.03, 0.71)), Vector((0.0, -0.10, 0.99)), 0.095, (0.035, 0.050)),
        (Vector((0.0, -0.16, 0.67)), Vector((0.0, -0.36, 0.93)), 0.088, (0.031, 0.046)),
        (Vector((0.0, -0.27, 0.60)), Vector((0.0, -0.60, 0.80)), 0.078, (0.027, 0.040)),
    ]
    for pos, d, ln, br in keel_scutes:
        mb.add_spike(pos, d, ln, br, MAT_CARAPACE, "pelvis", sides=5, curve=Vector((0.0, -0.028, 0.0)), smooth=False)

    # C) Heavy Serrated Frontal Rostrum Horns + Central Armor Beak overhanging glowing eyes!
    mb.add_spike(
        Vector((0.0, 0.33, 0.545)),
        Vector((0.0, 0.95, 0.31)),
        0.125,
        (0.036, 0.025),
        MAT_CARAPACE,
        blend("pelvis", "head", 0.55),
        sides=5,
        curve=Vector((0.0, 0.022, -0.016)),
        smooth=False,
    )
    for side, sx in SIDES:
        mb.add_spike(
            Vector((sx * 0.092, 0.315, 0.565)),
            Vector((sx * 0.25, 0.89, 0.38)),
            0.162,
            (0.034, 0.027),
            MAT_CARAPACE,
            blend("pelvis", "head", 0.50),
            sides=5,
            curve=Vector((sx * -0.018, 0.028, 0.018)),
            smooth=False,
        )
        mb.add_spike(
            Vector((sx * 0.225, 0.275, 0.525)),
            Vector((sx * 0.54, 0.80, 0.26)),
            0.132,
            (0.030, 0.022),
            MAT_CARAPACE,
            "pelvis",
            sides=5,
            curve=Vector((sx * 0.016, 0.024, 0.012)),
            smooth=False,
        )

    # D) 4 Bold Sweeping Anterolateral Marginal Armor Horns per side (8 total — killer top-down crab silhouette!)
    marginal_specs = [
        (0.385, 0.215, 0.482, (0.72, 0.65, 0.22), 0.130, (0.032, 0.021)),
        (0.465, 0.105, 0.478, (0.88, 0.44, 0.20), 0.145, (0.036, 0.023)),
        (0.482, -0.018, 0.474, (0.95, 0.22, 0.19), 0.132, (0.034, 0.021)),
        (0.435, -0.148, 0.465, (0.92, -0.24, 0.22), 0.112, (0.029, 0.020)),
    ]
    for side, sx in SIDES:
        for mx, my, mz, (dx, dy, dz), mlen, mrad in marginal_specs:
            mb.add_spike(
                Vector((sx * mx, my, mz)),
                Vector((sx * dx, dy, dz)),
                mlen,
                mrad,
                MAT_CARAPACE,
                "pelvis",
                sides=5,
                curve=Vector((sx * 0.014, 0.028, 0.010)),
                smooth=False,
            )

    # E) Folded Armored Rear Abdomen/Tail Apron tucked cleanly underneath rear shell
    for ti, (y_t, z_t, rx_t, ry_t, rz_t) in enumerate((
        (-0.340, 0.425, 0.21, 0.065, 0.052),
        (-0.365, 0.350, 0.17, 0.058, 0.045),
        (-0.340, 0.280, 0.125, 0.050, 0.038),
    )):
        mb.add_ellipsoid(
            Vector((0.0, y_t, z_t)),
            (rx_t, ry_t, rz_t),
            MAT_CARAPACE,
            "pelvis",
            segs=8,
            rings=4,
            rot=Quaternion(X, radians(-18.0 * ti)),
            smooth=False,
        )

    # F) Rich Clustered Volcanic Barnacle Colonies & Organic Stony Reef-Coral Knobs (`BarnacleCoral`)
    # Seated cleanly ON the sculpted dorsal armor surface (protruding boldly with deep dark crater mouths!)
    barnacles = [
        # Colony 1: Prominent left-rear volcanic barnacle cluster
        (Vector((-0.21, -0.09, 0.650)), Vector((-0.38, -0.18, 0.91)), 0.062, 0.078, 1.1),
        (Vector((-0.30, -0.04, 0.598)), Vector((-0.55, -0.08, 0.83)), 0.048, 0.062, 2.3),
        (Vector((-0.15, -0.18, 0.652)), Vector((-0.28, -0.35, 0.89)), 0.050, 0.066, 3.7),
        (Vector((-0.26, -0.17, 0.585)), Vector((-0.48, -0.36, 0.80)), 0.040, 0.052, 4.9),
        (Vector((-0.13, -0.03, 0.688)), Vector((-0.20, -0.06, 0.97)), 0.042, 0.058, 5.5),
        # Colony 2: Bold right-front armored shoulder barnacle cluster
        (Vector((0.23, 0.12, 0.630)), Vector((0.46, 0.24, 0.85)), 0.056, 0.070, 6.2),
        (Vector((0.32, 0.06, 0.585)), Vector((0.62, 0.14, 0.77)), 0.044, 0.056, 7.4),
        (Vector((0.16, 0.18, 0.635)), Vector((0.32, 0.36, 0.87)), 0.038, 0.048, 8.6),
        # Colony 3: Right-rear flank barnacles
        (Vector((0.25, -0.14, 0.618)), Vector((0.46, -0.28, 0.84)), 0.050, 0.064, 9.8),
        (Vector((0.18, -0.22, 0.624)), Vector((0.32, -0.42, 0.85)), 0.040, 0.050, 10.7),
        # Colony 4: Front-left brow & rear crust
        (Vector((-0.19, 0.16, 0.628)), Vector((-0.36, 0.34, 0.87)), 0.042, 0.054, 11.9),
        (Vector((0.06, -0.22, 0.654)), Vector((0.12, -0.44, 0.89)), 0.044, 0.056, 13.4),
    ]
    for pos, nrm, br, bh, salt in barnacles:
        mb.add_barnacle(pos, nrm, br, bh, "pelvis", sides=7, salt=salt)

    # Organic branching bulbous stony reef-coral fortress crest rising from dorsal armor (peak height ~0.855 m!)
    corals = [
        (Vector((-0.10, -0.05, 0.680)), Vector((-0.24, -0.14, 0.96)), 0.162, 0.033, 21.1, 2),
        (Vector((0.12, -0.09, 0.672)), Vector((0.28, -0.20, 0.94)), 0.152, 0.031, 22.7, 2),
        (Vector((-0.22, 0.04, 0.635)), Vector((-0.46, 0.10, 0.88)), 0.120, 0.027, 23.9, 1),
        (Vector((0.03, -0.17, 0.672)), Vector((0.06, -0.34, 0.94)), 0.142, 0.029, 25.8, 2),
    ]
    for base, d, ln, br, salt, nbr in corals:
        mb.add_coral_ridge(base, d, ln, br, "pelvis", salt=salt, branches=nbr)

    # Calcified reef-encrustation bed plaques welding the barnacle colonies cleanly onto the armor!
    plaques = [
        (Vector((-0.21, -0.10, 0.640)), (0.14, 0.11, 0.028), Quaternion(Y, radians(-18.0))),
        (Vector((0.24, 0.10, 0.618)), (0.12, 0.09, 0.024), Quaternion(Y, radians(22.0))),
        (Vector((0.12, -0.17, 0.642)), (0.12, 0.09, 0.024), Quaternion(X, radians(-20.0))),
    ]
    for pc, pr, pq in plaques:
        mb.add_ellipsoid(pc, pr, MAT_BARNACLE, "pelvis", segs=8, rings=4, rot=pq, smooth=True)
        CORAL_CENTERS.append((pc.x, pc.y, pc.z, max(pr) * 1.15))


# ---------------------------------------------------------------------------
# 3. Stalked Glossy Abyssal Eyes & Clicking Layered Mouthparts


def build_eyes_and_mouthparts(mb: MeshBuilder) -> None:
    """Two articulated eyestalks peeking out boldly beneath frontal rostrum horns
    with glossy dark wet orbs & warm amber-gold pinpoint irises, plus crisp armored
    clicking mandibles & sensory barbels."""

    # Clean recessed oral faceplate frame
    mb.add_ellipsoid(
        Vector((0.0, 0.300, 0.395)),
        (0.155, 0.060, 0.090),
        MAT_CARAPACE,
        "head",
        segs=10,
        rings=5,
        smooth=True,
    )

    for side, sx in SIDES:
        es_name = f"Eyestalk_{side}"
        e_head, e_tail = JOINTS[es_name]
        e_dir = (e_tail - e_head).normalized()

        stalk_pts = [
            e_head - e_dir * 0.025,
            e_head.lerp(e_tail, 0.35),
            e_head.lerp(e_tail, 0.72),
            e_tail - e_dir * 0.010,
        ]
        mb.sweep(
            stalk_pts,
            [0.026, 0.021, 0.019, 0.025],
            MAT_CARAPACE,
            lambda pt, j, i, nr, b=es_name: blend("head", b, smoothstep(0.0, 1.5, float(j))),
            sides=7,
            smooth=True,
        )

        # Protective armored brow hood over each eye
        mb.add_spike(
            e_tail + Vector((0.0, -0.012, 0.025)),
            Vector((sx * 0.16, 0.90, 0.38)),
            0.058,
            (0.024, 0.011),
            MAT_CARAPACE,
            es_name,
            sides=5,
            curve=Vector((0.0, 0.010, -0.012)),
            smooth=False,
        )

        # Glossy Dark Wet Abyssal Eye Orb (`AbyssalEyes`) staring fiercely forward (+Y)
        eye_c = e_tail + e_dir * 0.016 + Vector((0.0, 0.010, 0.0))
        mb.add_ellipsoid(
            eye_c,
            (0.037, 0.040, 0.036),
            MAT_EYES,
            es_name,
            segs=12,
            rings=6,
            rot=Quaternion(Z, radians(-sx * 14.0)),
            smooth=True,
        )
        EYE_CENTERS.append(eye_c)

        # Layered Clicking Armored Mandibles (`Mandible_L`, `Mandible_R`)
        m_name = f"Mandible_{side}"
        m_head, m_tail = JOINTS[m_name]
        m_pts = [
            m_head + Vector((sx * 0.012, -0.022, 0.012)),
            m_head + Vector((sx * 0.008, 0.042, 0.000)),
            m_tail + Vector((sx * 0.018, -0.014, -0.006)),
            m_tail + Vector((-sx * 0.006, 0.014, -0.010)),
        ]
        mb.sweep(
            m_pts,
            [(0.024, 0.030), (0.022, 0.028), (0.018, 0.024), (0.009, 0.012)],
            MAT_CARAPACE,
            m_name,
            sides=6,
            smooth=False,
        )
        for fz, fy_off in ((0.015, 0.0), (0.000, 0.009), (-0.015, 0.003)):
            f_base = m_tail + Vector((sx * 0.012, -0.014 + fy_off, fz))
            mb.add_spike(
                f_base,
                Vector((-sx * 0.84, 0.54, -0.06)),
                0.044,
                (0.008, 0.0065),
                MAT_CLAW,
                m_name,
                sides=4,
                embed=0.008,
                smooth=False,
            )

        # Short curved armored sensory antennules
        ant_pts = [
            Vector((sx * 0.062, 0.340, 0.465)),
            Vector((sx * 0.098, 0.415, 0.478)),
            Vector((sx * 0.140, 0.475, 0.460)),
        ]
        mb.sweep(ant_pts, [0.011, 0.007, 0.003], MAT_CARAPACE, "head", sides=5, smooth=True)

    # Lower armored oral plate closing ventral mouthframe cleanly
    mb.add_ellipsoid(
        Vector((0.0, 0.345, 0.310)),
        (0.105, 0.052, 0.034),
        MAT_CARAPACE,
        "head",
        segs=8,
        rings=4,
        smooth=False,
    )


# ---------------------------------------------------------------------------
# 4. Twin Asymmetric Articulated Pincer Claws (Right Crusher vs Left Ripper!)


def build_pincer_claws(mb: MeshBuilder) -> None:
    """Build BOTH asymmetric battle claws with articulated arms + separately hinged
    upper/lower pincer jaws with unified overlapping palm hubs (ZERO gap even at 60° snap!).
    Held slightly lower & wider so both glowing abyssal eyes stare unobstructed above them!"""

    for side, sx, scale_r in (("L", -1.0, 0.88), ("R", 1.0, 1.24)):
        sh_b = f"Claw_{side}_Shoulder"
        ar_b = f"Claw_{side}_Arm"
        sh_h, sh_t = JOINTS[sh_b]
        ar_h, ar_t = JOINTS[ar_b]

        sh_pts = [
            sh_h + Vector((-sx * 0.035, -0.025, 0.005)),
            sh_h.lerp(sh_t, 0.38) + Vector((0.0, 0.0, -0.008)),
            sh_h.lerp(sh_t, 0.78),
            sh_t + (sh_t - sh_h).normalized() * 0.015,
        ]
        sh_rads = [
            (0.052 * scale_r, 0.046 * scale_r),
            (0.062 * scale_r, 0.054 * scale_r),
            (0.058 * scale_r, 0.050 * scale_r),
            (0.050 * scale_r, 0.046 * scale_r),
        ]
        mb.sweep(
            sh_pts,
            sh_rads,
            MAT_CARAPACE,
            lambda pt, j, i, nr, sb=sh_b: blend("pelvis", sb, smoothstep(0.0, 1.2, float(j))),
            sides=8,
            smooth=True,
        )

        ar_pts = [
            ar_h - (ar_t - ar_h).normalized() * 0.024,
            ar_h.lerp(ar_t, 0.36) + Vector((sx * 0.022, 0.010, 0.006)),
            ar_h.lerp(ar_t, 0.74) + Vector((sx * 0.014, 0.008, 0.004)),
            ar_t + (ar_t - ar_h).normalized() * 0.034,
        ]
        ar_rads = [
            (0.054 * scale_r, 0.050 * scale_r),
            (0.070 * scale_r, 0.062 * scale_r),
            (0.076 * scale_r, 0.070 * scale_r),
            (0.072 * scale_r, 0.070 * scale_r),
        ]
        mb.sweep(
            ar_pts,
            ar_rads,
            MAT_CARAPACE,
            lambda pt, j, i, nr, sb=sh_b, ab=ar_b: blend(sb, ab, smoothstep(0.0, 1.1, float(j))),
            sides=8,
            smooth=True,
        )

        # Heavy outer armored elbow spines
        mb.add_spike(
            ar_h + Vector((sx * 0.038 * scale_r, 0.012, 0.020)),
            Vector((sx * 0.85, 0.40, 0.34)),
            0.092 * scale_r,
            (0.022 * scale_r, 0.018 * scale_r),
            MAT_CARAPACE,
            ar_b,
            sides=5,
            curve=Vector((0.0, 0.025, 0.014)),
            smooth=False,
        )
        mb.add_spike(
            ar_h.lerp(ar_t, 0.56) + Vector((sx * 0.045 * scale_r, 0.014, 0.030)),
            Vector((sx * 0.72, 0.52, 0.46)),
            0.080 * scale_r,
            (0.020 * scale_r, 0.016 * scale_r),
            MAT_CARAPACE,
            ar_b,
            sides=5,
            curve=Vector((0.0, 0.022, 0.010)),
            smooth=False,
        )

        # Robust armored spherical palm-wrist hub enclosing both jaw hinges cleanly!
        mb.add_ellipsoid(
            ar_t + Vector((-sx * 0.016, 0.030, 0.010)),
            (0.078 * scale_r, 0.086 * scale_r, 0.084 * scale_r),
            MAT_CARAPACE,
            ar_b,
            segs=9,
            rings=5,
            smooth=True,
        )

    # -----------------------------------------------------------------------
    # A) RIGHT CRUSHER CLAW (+X): MASSIVE HEAVY BULBOUS CRUSHING CHELA!
    rl_h, rl_t = JOINTS["Claw_R_Lower"]
    # Lower jaw owns the huge swollen armored crusher propodus palm + thick lower anvil jaw!
    rl_path = [
        rl_h + Vector((0.034, -0.026, 0.020)),  # deeply seated inside palm hub!
        rl_h.lerp(rl_t, 0.24) + Vector((0.036, 0.006, -0.014)),  # colossal swollen crusher palm!
        rl_h.lerp(rl_t, 0.52) + Vector((0.024, 0.012, -0.026)),
        rl_h.lerp(rl_t, 0.78) + Vector((0.010, 0.012, -0.016)),
        rl_t + Vector((-0.016, 0.008, 0.028)),  # heavy upward-hooked crushing anvil tip!
    ]
    rl_rads = [
        (0.076, 0.072),
        (0.098, 0.088),
        (0.080, 0.068),
        (0.048, 0.044),
        (0.016, 0.018),
    ]

    def crusher_lower_prof(ang: float, t: float) -> tuple[float, float]:
        ca, sa = cos(ang), sin(ang)
        return ca * (1.14 if ca > 0 else 0.90), sa * (0.68 if sa > 0 else 1.15)

    mb.sweep(rl_path, rl_rads, MAT_CLAW, "Claw_R_Lower", sides=10, smooth=True, profile_fn=crusher_lower_prof)
    CLAW_TIP_CENTERS.append((rl_path[-1].x, rl_path[-1].y, rl_path[-1].z, 0.095))

    # 4 Blunt Heavy Crushing Molar Teeth along upper biting face of `Claw_R_Lower`
    for tf, tr_x, tr_y, th in (
        (0.36, 0.025, 0.029, 0.038),
        (0.52, 0.023, 0.027, 0.044),
        (0.68, 0.019, 0.023, 0.036),
        (0.83, 0.015, 0.018, 0.028),
    ):
        t_pos = rl_h.lerp(rl_t, tf) + Vector((0.010, 0.010, 0.024 - 0.010 * tf))
        mb.add_ellipsoid(t_pos, (tr_x, tr_y, th * 0.68), MAT_CLAW, "Claw_R_Lower", segs=7, rings=4, smooth=False)

    # Welded Volcanic Barnacles on the outer bulbous crusher armor!
    mb.add_barnacle(
        rl_path[1] + Vector((0.080, 0.016, 0.022)),
        Vector((0.88, 0.34, 0.32)),
        0.040,
        0.048,
        "Claw_R_Lower",
        sides=6,
        salt=31.2,
    )
    mb.add_barnacle(
        rl_path[2] + Vector((0.062, 0.010, -0.012)),
        Vector((0.90, 0.35, -0.15)),
        0.030,
        0.038,
        "Claw_R_Lower",
        sides=6,
        salt=32.6,
    )
    mb.add_barnacle(
        rl_path[1] + Vector((0.056, -0.036, 0.046)),
        Vector((0.68, -0.25, 0.68)),
        0.028,
        0.034,
        "Claw_R_Lower",
        sides=5,
        salt=33.9,
    )

    # Upper Crusher Jaw (`Claw_R_Upper`): thick arched armored crusher dactylus hinged deep inside palm!
    ru_h, ru_t = JOINTS["Claw_R_Upper"]
    ru_path = [
        ru_h + Vector((0.034, -0.030, -0.020)),  # deeply overlapping socket inside palm hub!
        ru_h.lerp(ru_t, 0.28) + Vector((0.024, 0.008, 0.040)),
        ru_h.lerp(ru_t, 0.58) + Vector((0.016, 0.015, 0.044)),
        ru_h.lerp(ru_t, 0.82) + Vector((0.006, 0.014, 0.018)),
        ru_t + Vector((-0.018, 0.010, -0.036)),
    ]
    ru_rads = [
        (0.064, 0.060),
        (0.072, 0.064),
        (0.060, 0.054),
        (0.040, 0.038),
        (0.015, 0.016),
    ]

    def crusher_upper_prof(ang: float, t: float) -> tuple[float, float]:
        ca, sa = cos(ang), sin(ang)
        return ca * 0.96, sa * (1.24 if sa > 0 else 0.72)

    mb.sweep(ru_path, ru_rads, MAT_CLAW, "Claw_R_Upper", sides=10, smooth=True, profile_fn=crusher_upper_prof)
    CLAW_TIP_CENTERS.append((ru_path[-1].x, ru_path[-1].y, ru_path[-1].z, 0.095))

    for tf, tr_x, tr_y, th in (
        (0.32, 0.022, 0.025, 0.036),
        (0.49, 0.022, 0.025, 0.040),
        (0.66, 0.018, 0.021, 0.033),
        (0.81, 0.014, 0.016, 0.026),
    ):
        t_pos = ru_h.lerp(ru_t, tf) + Vector((0.008, 0.010, 0.004))
        mb.add_ellipsoid(t_pos, (tr_x, tr_y, th * 0.65), MAT_CLAW, "Claw_R_Upper", segs=6, rings=4, smooth=False)

    for kf, ks in ((0.28, 0.056), (0.50, 0.048)):
        mb.add_spike(
            ru_h.lerp(ru_t, kf) + Vector((0.020, 0.006, 0.084)),
            Vector((0.28, 0.35, 0.89)),
            ks,
            (0.018, 0.016),
            MAT_CARAPACE,
            "Claw_R_Upper",
            sides=5,
            smooth=False,
        )
    mb.add_barnacle(
        ru_path[1] + Vector((0.046, 0.004, 0.042)),
        Vector((0.55, 0.20, 0.81)),
        0.028,
        0.036,
        "Claw_R_Upper",
        sides=5,
        salt=34.5,
    )

    # -----------------------------------------------------------------------
    # B) LEFT RIPPER CLAW (-X): SLEEK, JAGGED SERRATED CUTTING PINCER!
    ll_h, ll_t = JOINTS["Claw_L_Lower"]
    ll_path = [
        ll_h + Vector((-0.028, -0.028, 0.016)),
        ll_h.lerp(ll_t, 0.26) + Vector((-0.026, 0.008, -0.012)),
        ll_h.lerp(ll_t, 0.56) + Vector((-0.018, 0.014, -0.018)),
        ll_h.lerp(ll_t, 0.82) + Vector((-0.006, 0.012, -0.010)),
        ll_t + Vector((0.016, 0.018, 0.026)),
    ]
    ll_rads = [
        (0.052, 0.052),
        (0.056, 0.056),
        (0.040, 0.046),
        (0.024, 0.030),
        (0.008, 0.011),
    ]

    def ripper_blade_prof(ang: float, t: float) -> tuple[float, float]:
        ca, sa = cos(ang), sin(ang)
        return ca * 0.78, sa * 1.16

    mb.sweep(ll_path, ll_rads, MAT_CLAW, "Claw_L_Lower", sides=8, smooth=True, profile_fn=ripper_blade_prof)
    CLAW_TIP_CENTERS.append((ll_path[-1].x, ll_path[-1].y, ll_path[-1].z, 0.090))

    for ti, tf in enumerate((0.28, 0.40, 0.52, 0.64, 0.76, 0.86)):
        t_pos = ll_h.lerp(ll_t, tf) + Vector((-0.010, 0.010, 0.014 - 0.005 * tf))
        t_len = 0.040 if ti in (1, 3) else 0.032
        mb.add_spike(
            t_pos,
            Vector((0.20, 0.25, 0.95)),
            t_len,
            (0.008, 0.011),
            MAT_CLAW,
            "Claw_L_Lower",
            sides=4,
            embed=0.012,
            smooth=False,
        )

    lu_h, lu_t = JOINTS["Claw_L_Upper"]
    lu_path = [
        lu_h + Vector((-0.028, -0.026, -0.014)),
        lu_h.lerp(lu_t, 0.28) + Vector((-0.020, 0.010, 0.028)),
        lu_h.lerp(lu_t, 0.58) + Vector((-0.012, 0.016, 0.030)),
        lu_h.lerp(lu_t, 0.82) + Vector((-0.004, 0.016, 0.014)),
        lu_t + Vector((0.020, 0.022, -0.028)),
    ]
    lu_rads = [
        (0.048, 0.048),
        (0.046, 0.050),
        (0.034, 0.040),
        (0.020, 0.026),
        (0.007, 0.010),
    ]
    mb.sweep(lu_path, lu_rads, MAT_CLAW, "Claw_L_Upper", sides=8, smooth=True, profile_fn=ripper_blade_prof)
    CLAW_TIP_CENTERS.append((lu_path[-1].x, lu_path[-1].y, lu_path[-1].z, 0.090))

    for ti, tf in enumerate((0.26, 0.38, 0.50, 0.62, 0.74, 0.85)):
        t_pos = lu_h.lerp(lu_t, tf) + Vector((-0.008, 0.012, 0.006))
        t_len = 0.038 if ti in (1, 3) else 0.030
        mb.add_spike(
            t_pos,
            Vector((0.18, 0.22, -0.96)),
            t_len,
            (0.008, 0.010),
            MAT_CLAW,
            "Claw_L_Upper",
            sides=4,
            embed=0.012,
            smooth=False,
        )
    for rf, rlen in ((0.26, 0.058), (0.48, 0.050), (0.68, 0.040)):
        mb.add_spike(
            lu_h.lerp(lu_t, rf) + Vector((-0.018, 0.008, 0.062 - 0.022 * rf)),
            Vector((-0.34, 0.36, 0.87)),
            rlen,
            (0.012, 0.016),
            MAT_CARAPACE,
            "Claw_L_Upper",
            sides=4,
            smooth=False,
        )


# ---------------------------------------------------------------------------
# 5. 8 Articulated Segmented Walking Legs (Splayed Menacing Crab Posture!)


def build_walking_legs(mb: MeshBuilder) -> None:
    """Sculpt all 8 articulated segmented crustacean walking legs (4 Left, 4 Right)
    with muscular coxa cuffs, ridged spiny femurs, armored knee guards, and curved
    segmented tibia/tarsus daggers planted squarely on Y = 0!"""

    for leg in LEGS_DATA:
        tag = leg["tag"]
        idx = leg["idx"]
        hip: Vector = leg["hip"]
        knee: Vector = leg["knee"]
        tip: Vector = leg["tip"]

        b_up = f"{tag}_Upper"
        b_lo = f"{tag}_Lower"

        thickness = 1.08 if idx in (2, 3) else 0.96
        u_dir = (knee - hip).normalized()
        v_dir = (tip - knee).normalized()
        out_xy = Vector((knee.x - hip.x, knee.y - hip.y, 0.0)).normalized()

        # A) Armored Coxa Socket Cuff
        coxa_pts = [
            hip - u_dir * 0.055,
            hip - u_dir * 0.010,
            hip + u_dir * 0.045,
        ]
        mb.sweep(
            coxa_pts,
            [(0.048 * thickness, 0.044 * thickness), (0.054 * thickness, 0.048 * thickness), (0.044 * thickness, 0.042 * thickness)],
            MAT_CARAPACE,
            lambda pt, j, i, nr, bu=b_up: blend("pelvis", bu, smoothstep(0.0, 2.0, float(j))),
            sides=7,
            smooth=True,
        )

        # B) Muscular Arched Spiny Femur/Merus (`Leg_*_Upper`)
        fem_pts = [
            hip + u_dir * 0.012,
            hip.lerp(knee, 0.34) + Vector((0.0, 0.0, 0.014)),
            hip.lerp(knee, 0.68) + Vector((0.0, 0.0, 0.018)),
            knee + u_dir * 0.015,
        ]
        fem_rads = [
            (0.038 * thickness, 0.046 * thickness),
            (0.045 * thickness, 0.058 * thickness),
            (0.043 * thickness, 0.054 * thickness),
            (0.039 * thickness, 0.046 * thickness),
        ]

        def leg_ridge_prof(ang: float, t: float) -> tuple[float, float]:
            ca, sa = cos(ang), sin(ang)
            crest = 1.0 + 0.26 * max(0.0, sa) ** 3
            return ca * 0.86, sa * crest

        mb.sweep(fem_pts, fem_rads, MAT_CARAPACE, b_up, sides=7, smooth=True, profile_fn=leg_ridge_prof)

        # Armored Knee Cap Guard overlapping femur-tibia hinge cleanly!
        mb.add_spike(
            knee + Vector((0.0, 0.0, 0.016)),
            (out_xy * 0.68 + Z * 0.73).normalized(),
            0.070 * thickness,
            (0.024 * thickness, 0.020 * thickness),
            MAT_CARAPACE,
            b_up,
            sides=5,
            curve=out_xy * 0.014,
            smooth=False,
        )

        # C) Bowed Segmented Armored Tibia + Curved Sharp Chitin Tarsus (`Leg_*_Lower`)
        # Pronounced crab leg bow outward at the carpus/propodus then curved sharply down-inward to tip!
        carpus_bulge = knee.lerp(tip, 0.24) + out_xy * 0.048 + Vector((0.0, 0.0, 0.024))
        shin_mid = knee.lerp(tip, 0.56) + out_xy * 0.040 + Vector((0.0, 0.0, 0.010))
        tarsus_joint = knee.lerp(tip, 0.78) + out_xy * 0.018
        tip_exact = Vector((tip.x, tip.y, 0.008))

        tib_pts = [
            knee - v_dir * 0.018,
            carpus_bulge,
            shin_mid,
            tarsus_joint,
            tip_exact,
        ]
        tib_rads = [
            (0.036 * thickness, 0.042 * thickness),
            (0.040 * thickness, 0.048 * thickness),
            (0.030 * thickness, 0.036 * thickness),
            (0.018 * thickness, 0.022 * thickness),
            (0.0042, 0.0042),
        ]
        mb.sweep(tib_pts, tib_rads, MAT_CARAPACE, b_lo, sides=7, smooth=True, profile_fn=leg_ridge_prof)

        # 2 Sharp Chitin Bracing Spines on the bowed outer leg edge
        for sp_p, sp_len in ((carpus_bulge, 0.046 * thickness), (shin_mid, 0.038 * thickness)):
            mb.add_spike(
                sp_p + out_xy * 0.014,
                (out_xy * 0.84 + Z * 0.54).normalized(),
                sp_len,
                (0.011 * thickness, 0.009 * thickness),
                MAT_CARAPACE,
                b_lo,
                sides=4,
                embed=0.010,
                smooth=False,
            )


# ---------------------------------------------------------------------------
# 6. 1024x1024 Seamless Rest-Space Procedural PBR Materials (Packed into GLB)


def _voronoi_3d(pts: np.ndarray, freq: float, seed: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Vectorized 3D hashed Voronoi cellular field returning (F1, F2-F1 edge, cell_val)."""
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


def unwrap_per_material(mesh_obj: bpy.types.Object) -> None:
    set_active(mesh_obj)
    if not mesh_obj.data.uv_layers:
        mesh_obj.data.uv_layers.new(name="UVMap")
    mesh_obj.data.uv_layers[0].name = "UVMap"
    for slot in range(len(mesh_obj.data.materials)):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.context.tool_settings.mesh_select_mode = (False, False, True)
        bm = bmesh.from_edit_mesh(mesh_obj.data)
        for f in bm.faces:
            f.select = f.material_index == slot
        bmesh.update_edit_mesh(mesh_obj.data)
        bpy.ops.uv.smart_project(angle_limit=math.radians(66.0), island_margin=0.006)
        bpy.ops.uv.pack_islands(margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")


def rasterize_slot_with_normals(
    mesh_obj: bpy.types.Object, slot: int, size: int
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    mesh = mesh_obj.data
    uv_data = mesh.uv_layers[0].data
    positions = [v.co for v in mesh.vertices]
    normals = [v.normal for v in mesh.vertices]
    uvs = [(e.uv[0], e.uv[1]) for e in uv_data]

    flats: list[np.ndarray] = []
    pts_list: list[np.ndarray] = []
    nrm_list: list[np.ndarray] = []

    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        loops = list(poly.loop_indices)
        for k in range(1, len(loops) - 1):
            l0, l1, l2 = loops[0], loops[k], loops[k + 1]
            v0 = mesh.loops[l0].vertex_index
            v1 = mesh.loops[l1].vertex_index
            v2 = mesh.loops[l2].vertex_index
            u0, w0 = uvs[l0]
            u1, w1 = uvs[l1]
            u2, w2 = uvs[l2]
            xmin = max(0, int(math.floor(min(u0, u1, u2) * size)) - 1)
            xmax = min(size - 1, int(math.ceil(max(u0, u1, u2) * size)) + 1)
            ymin = max(0, int(math.floor(min(w0, w1, w2) * size)) - 1)
            ymax = min(size - 1, int(math.ceil(max(w0, w1, w2) * size)) + 1)
            if xmax < xmin or ymax < ymin:
                continue
            xs = (np.arange(xmin, xmax + 1, dtype=np.float64) + 0.5) / size
            ys = (np.arange(ymin, ymax + 1, dtype=np.float64) + 0.5) / size
            px, py = np.meshgrid(xs, ys)
            denom = (w1 - w2) * (u0 - u2) + (u2 - u1) * (w0 - w2)
            if abs(denom) < 1e-12:
                continue
            ba = ((w1 - w2) * (px - u2) + (u2 - u1) * (py - w2)) / denom
            bb = ((w2 - w0) * (px - u2) + (u0 - u2) * (py - w2)) / denom
            bc = 1.0 - ba - bb
            inside = (ba >= -1e-6) & (bb >= -1e-6) & (bc >= -1e-6)
            if not np.any(inside):
                continue
            iy, ix = np.nonzero(inside)
            ba, bb, bc = ba[iy, ix], bb[iy, ix], bc[iy, ix]

            p0, p1, p2 = positions[v0], positions[v1], positions[v2]
            n0, n1, n2 = normals[v0], normals[v1], normals[v2]

            p = np.empty((iy.size, 3), dtype=np.float32)
            p[:, 0] = ba * p0.x + bb * p1.x + bc * p2.x
            p[:, 1] = ba * p0.y + bb * p1.y + bc * p2.y
            p[:, 2] = ba * p0.z + bb * p1.z + bc * p2.z

            nrm = np.empty((iy.size, 3), dtype=np.float32)
            nrm[:, 0] = ba * n0.x + bb * n1.x + bc * n2.x
            nrm[:, 1] = ba * n0.y + bb * n1.y + bc * n2.y
            nrm[:, 2] = ba * n0.z + bb * n1.z + bc * n2.z
            lens = np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-6)
            nrm /= lens

            flats.append(((iy + ymin) * size + (ix + xmin)).astype(np.int64))
            pts_list.append(p)
            nrm_list.append(nrm)

    if not flats:
        return np.empty(0, dtype=np.int64), np.empty((0, 3), dtype=np.float32), np.empty((0, 3), dtype=np.float32)
    return np.concatenate(flats), np.concatenate(pts_list), np.concatenate(nrm_list)


def dilate_image(img: np.ndarray, coverage: np.ndarray, iterations: int = 14) -> np.ndarray:
    h, w = coverage.shape
    cov = coverage.copy()
    out = img.copy()
    for _ in range(iterations):
        nsum = np.zeros_like(out)
        ncnt = np.zeros((h, w), dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            ys0, ys1 = max(0, dy), h + min(0, dy)
            yd0, yd1 = max(0, -dy), h + min(0, -dy)
            xs0, xs1 = max(0, dx), w + min(0, dx)
            xd0, xd1 = max(0, -dx), w + min(0, -dx)
            sc = cov[ys0:ys1, xs0:xs1]
            nsum[yd0:yd1, xd0:xd1] += out[ys0:ys1, xs0:xs1] * sc[..., None]
            ncnt[yd0:yd1, xd0:xd1] += sc
        fill = (~cov) & (ncnt > 0.0)
        if not np.any(fill):
            break
        out[fill] = nsum[fill] / ncnt[fill][:, None]
        cov[fill] = True
    return out


def _sample_pbr_slot(
    mat_name: str,
    pts: np.ndarray,
    nrms: np.ndarray,
    tab: np.ndarray,
) -> dict[str, np.ndarray | None]:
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

    # ------------------------------------------------------------------
    # 1. CarapaceChitin — DEEP dark abyssal crimson-burgundy & weathered sea-slate
    #    obsidian mottled chitin (NO harsh cartoon Voronoi grid lines!), organic
    #    chitin ridge relief, subtle pale wet sea-salt rim wear, glossy wet roughness (~0.24-0.36)!
    if mat_name == MAT_CARAPACE:
        warp = (fbm3(pts, (4.5, 4.5, 4.5), SEED + 11, tab, 2) - 0.5) * 0.048
        q = pts + warp[:, None]

        # Organic crustacean mottling & micro-tubercle chitin bumps (zero hard black polygons!)
        mottle_macro = fbm3(q, (3.8, 3.8, 3.8), SEED + 23, tab, 4)
        mottle_mid = fbm3(q, (11.5, 11.5, 11.5), SEED + 37, tab, 3)
        speck_d1, _, speck_cell = _voronoi_3d(q, 38.0, SEED + 53)
        tubercles = sstep(0.36, 0.10, speck_d1) * sstep(0.35, 0.85, speck_cell)
        pit_d1, _, _ = _voronoi_3d(q, 84.0, SEED + 59)
        pits = sstep(0.24, 0.07, pit_d1)

        radial = np.sqrt(x * x + y * y)
        # Organic curved shell growth ripples radiating from dorsal dome
        growth = (0.5 + 0.5 * np.sin(radial * 36.0 + z * 24.0 + mottle_mid * 4.5)) ** 2.0
        fine_ridge = sstep(0.68, 0.94, ridged(fbm3(q, (14.0, 14.0, 14.0), SEED + 83, tab, 3)))
        fine = val3(pts, (140.0, 140.0, 140.0), SEED + 97, tab)

        # Moody AAA dark-fantasy palette: weathered sea-slate obsidian + deep abyssal burgundy-crimson!
        obsidian_deep = np.array([0.026, 0.036, 0.050], dtype=np.float32)   # deep trench obsidian-slate
        sea_slate = np.array([0.068, 0.092, 0.118], dtype=np.float32)       # weathered ocean slate armor
        burgundy_dark = np.array([0.145, 0.024, 0.032], dtype=np.float32)   # dark abyssal crimson-burgundy
        crimson_crest = np.array([0.295, 0.058, 0.048], dtype=np.float32)   # weathered blood-crimson shell highlight
        sea_salt = np.array([0.585, 0.615, 0.590], dtype=np.float32)        # subtle pale wet sea-salt rim patina
        belly_chitin = np.array([0.195, 0.135, 0.115], dtype=np.float32)    # muted dark ventral sternum

        # Rich organic transition: deep sea-slate obsidian along carapace flanks, leg tips & lower joints,
        # mottling smoothly into deep abyssal crimson-burgundy across dorsal plates & upper leg ridges!
        dorsal_zone = sstep(0.32, 0.66, z) * sstep(-0.10, 0.65, nz)
        crimson_w = sstep(0.34, 0.72, 0.42 * mottle_macro + 0.24 * mottle_mid + 0.38 * dorsal_zone)

        slate_col = mixc(obsidian_deep, sea_slate, 0.25 + 0.55 * mottle_mid + 0.22 * growth)
        crimson_col = mixc(burgundy_dark, crimson_crest, 0.20 + 0.55 * growth * dorsal_zone + 0.30 * tubercles)
        col = mixc(slate_col, crimson_col, crimson_w)

        # Dark obsidian carapace grooves (cervical groove & rear cardiac seam) for sculpted depth!
        cerv_y = 0.04 + 0.88 * (x * x)
        cerv_ao = np.exp(-(((y - cerv_y) / 0.032) ** 2)) * sstep(0.45, 0.12, np.abs(x)) * sstep(0.48, 0.58, z)
        card_ao = np.exp(-(((y + 0.16) / 0.028) ** 2)) * sstep(0.30, 0.06, np.abs(x)) * sstep(0.48, 0.58, z)
        col *= np.clip(1.0 - 0.52 * cerv_ao - 0.42 * card_ao - 0.24 * pits, 0.34, 1.08)[..., None]

        # Subtle muted ventral sternum
        under_mask = sstep(0.32, 0.24, z) * sstep(-0.20, -0.78, nz)
        col = mixc(col, belly_chitin, under_mask * 0.52)

        # Restrained, crisp pale wet sea-salt edge wear ONLY along sharp carapace teeth, keel crest & horn rims!
        salt_noise = fbm3(q, (22.0, 22.0, 22.0), SEED + 113, tab, 3)
        rim_teeth = sstep(0.45, 0.56, radial) * sstep(0.44, 0.50, z) * sstep(0.55, 0.49, z)
        keel_edge = sstep(0.055, 0.012, np.abs(x)) * sstep(0.66, 0.77, z)
        horn_edge = sstep(0.38, 0.50, y) * sstep(0.50, 0.64, z)
        salt_wear = np.clip(
            (rim_teeth * 0.75 + keel_edge * 0.68 + horn_edge * 0.62) * sstep(0.44, 0.78, salt_noise),
            0.0,
            0.62,
        )
        col = mixc(col, sea_salt, salt_wear)

        # Hardened obsidian-charcoal sharp walking tips below z < 0.14
        tip_dark = sstep(0.14, 0.015, z) * sstep(0.44, 0.58, radial)
        col = mixc(col, np.array([0.024, 0.022, 0.024], dtype=np.float32), tip_dark * 0.80)

        height = np.clip(
            0.48
            + 0.14 * growth
            + 0.16 * tubercles
            + 0.10 * fine_ridge
            + 0.08 * (mottle_mid - 0.5)
            - 0.16 * pits
            - 0.18 * cerv_ao
            + 0.05 * (fine - 0.5),
            0.0,
            1.0,
        )
        # Wet glossy chitin roughness tightly inside [0.24, 0.36] so fire/lightning reflections GLEAM!
        rough = np.clip(
            0.25 + 0.07 * (1.0 - tubercles) + 0.04 * pits + 0.03 * (fine - 0.5) + 0.10 * salt_wear,
            0.23,
            0.39,
        )
        return {"albedo": col, "height": height, "roughness": rough, "emission": None}

    # ------------------------------------------------------------------
    # 2. ClawIvoryBone — dark mottled rust-red grading smoothly into scarred pale
    #    bone-ivory serrated pincer blades & dark brine-stained tips (natural striated bone!)
    if mat_name == MAT_CLAW:
        warp = (fbm3(pts, (5.5, 5.5, 5.5), SEED + 211, tab, 2) - 0.5) * 0.020
        q = pts + warp[:, None]

        mottle = fbm3(q, (6.0, 6.0, 6.0), SEED + 223, tab, 3)
        # Anisotropic lengthwise bone-grain striations & subtle combat gouges (zero contour loops!)
        striation = fbm3(np.stack([x * 34.0, y * 4.0, z * 34.0], axis=1), (1.0, 1.0, 1.0), SEED + 233, tab, 3)
        grain_fine = fbm3(np.stack([x * 78.0, y * 9.0, z * 78.0], axis=1), (1.0, 1.0, 1.0), SEED + 241, tab, 2)
        pit_d1, _, _ = _voronoi_3d(q, 68.0, SEED + 257)
        pits = sstep(0.24, 0.06, pit_d1)
        # Subtle battle nicks localized along outer pincer curve
        nick = sstep(0.76, 0.90, fbm3(np.stack([x * 18.0, y * 46.0, z * 26.0], axis=1), (1.0, 1.0, 1.0), SEED + 263, tab, 2))
        fine = val3(pts, (150.0, 150.0, 150.0), SEED + 269, tab)

        is_mandible = sstep(0.15, 0.08, np.abs(x)) * sstep(0.48, 0.43, y)
        blade_t = sstep(0.50, 0.67, y + (mottle - 0.5) * 0.08)
        inner_bite = sstep(0.32, 0.17, np.abs(x)) * sstep(0.48, 0.59, y)
        ivory_mask = np.clip(np.maximum(blade_t, np.maximum(inner_bite * 0.90, is_mandible * 0.92)), 0.0, 1.0)

        tip_stain = np.zeros(n_pts, dtype=np.float32)
        for tx, ty, tz, trad in CLAW_TIP_CENTERS:
            dist = np.sqrt((x - tx) ** 2 + (y - ty) ** 2 + (z - tz) ** 2)
            tip_stain = np.maximum(tip_stain, sstep(trad * 1.18, trad * 0.28, dist))

        rust_dark = np.array([0.145, 0.026, 0.024], dtype=np.float32)     # deep abyssal blood-rust base
        rust_mid = np.array([0.335, 0.075, 0.048], dtype=np.float32)      # mottled rust-red palm
        ivory_stained = np.array([0.555, 0.485, 0.375], dtype=np.float32) # brine-stained ochre bone grooves
        ivory_pale = np.array([0.815, 0.760, 0.640], dtype=np.float32)    # scarred pale bone-ivory blade & teeth
        scar_dark = np.array([0.175, 0.115, 0.088], dtype=np.float32)     # weathered chitin pits & battle nicks
        brine_tip = np.array([0.045, 0.034, 0.030], dtype=np.float32)     # dark brine-stained stone-crab tips!

        base_col = mixc(rust_dark, rust_mid, 0.26 + 0.62 * mottle + 0.16 * striation)
        bone_col = mixc(ivory_stained, ivory_pale, 0.24 + 0.56 * striation + 0.20 * grain_fine)
        col = mixc(base_col, bone_col, ivory_mask)
        col = mixc(col, scar_dark, np.clip(pits * 0.36 + nick * 0.32 * (1.0 - striation), 0.0, 0.58))
        col = mixc(col, brine_tip, np.clip(tip_stain * (0.82 + 0.18 * mottle), 0.0, 0.94))

        height = np.clip(
            0.52 + 0.18 * (striation - 0.5) + 0.10 * (grain_fine - 0.5) - 0.16 * pits - 0.14 * nick + 0.04 * (fine - 0.5),
            0.0,
            1.0,
        )
        rough = np.clip(
            0.26 + 0.12 * ivory_mask + 0.10 * pits + 0.08 * nick - 0.04 * tip_stain,
            0.22,
            0.54,
        )
        return {"albedo": col, "height": height, "roughness": rough, "emission": None}

    # ------------------------------------------------------------------
    # 3. BarnacleCoral — calcified ivory-grey volcanic barnacle shells +
    #    stony weathered bone-ochre coral knobs & muted kelp-teal encrustation at bases!
    if mat_name == MAT_BARNACLE:
        warp = (fbm3(pts, (8.0, 8.0, 8.0), SEED + 311, tab, 2) - 0.5) * 0.018
        q = pts + warp[:, None]

        flute_noise = fbm3(np.stack([x * 42.0, y * 42.0, z * 12.0], axis=1), (1.0, 1.0, 1.0), SEED + 323, tab, 3)
        porous_d1, porous_edge, _ = _voronoi_3d(q, 58.0, SEED + 337)
        pores = sstep(0.28, 0.08, porous_d1)
        kelp_blob = fbm3(q, (10.0, 10.0, 10.0), SEED + 353, tab, 3)
        fine = val3(pts, (145.0, 145.0, 145.0), SEED + 367, tab)

        mouth_mask = np.zeros(n_pts, dtype=np.float32)
        for bx, by, bz, brad in BARNACLE_CENTERS:
            dist = np.sqrt((x - bx) ** 2 + (y - by) ** 2 + (z - bz) ** 2)
            mouth_mask = np.maximum(mouth_mask, sstep(brad * 0.44, brad * 0.14, dist))

        coral_mask = np.zeros(n_pts, dtype=np.float32)
        for cx, cy, cz, crad in CORAL_CENTERS:
            dist = np.sqrt((x - cx) ** 2 + (y - cy) ** 2 + (z - cz) ** 2)
            coral_mask = np.maximum(coral_mask, sstep(crad * 1.15, crad * 0.35, dist))

        barn_grey = np.array([0.415, 0.410, 0.375], dtype=np.float32)    # volcanic calcified ash-grey
        barn_ivory = np.array([0.785, 0.755, 0.675], dtype=np.float32)   # crisp calcified ivory barnacle ribs
        coral_stone = np.array([0.620, 0.560, 0.465], dtype=np.float32)  # bleached stony reef-coral bone
        kelp_deep = np.array([0.070, 0.205, 0.190], dtype=np.float32)    # muted dark kelp-teal moss
        kelp_mid = np.array([0.145, 0.315, 0.285], dtype=np.float32)     # damp kelp-teal patina
        crater_dark = np.array([0.022, 0.025, 0.028], dtype=np.float32)  # deep barnacle volcano crater

        col = mixc(barn_grey, barn_ivory, 0.32 + 0.52 * flute_noise + 0.16 * fine)
        col = mixc(col, coral_stone, coral_mask * 0.68 * (0.45 + 0.55 * (1.0 - pores)))

        # Muted kelp-teal encrustation clinging organically to LOWER crevices & plaque bases (z < 0.74),
        # leaving the high calcified barnacles & coral crests pale ivory-bone!
        low_base = sstep(0.76, 0.62, z)
        kelp_mask = sstep(0.46, 0.76, kelp_blob * 0.75 + 0.45 * low_base + 0.15 * (1.0 - np.clip(nz, 0.0, 1.0)))
        kelp_col = mixc(kelp_deep, kelp_mid, 0.30 + 0.70 * fine)
        col = mixc(col, kelp_col, kelp_mask * 0.78)

        col = col * np.clip(1.0 - 0.36 * pores - 0.18 * sstep(0.08, 0.01, porous_edge), 0.38, 1.05)[..., None]
        col = mixc(col, crater_dark, mouth_mask * 0.92)

        height = np.clip(
            0.50 + 0.22 * (flute_noise - 0.5) - 0.24 * pores - 0.36 * mouth_mask + 0.10 * (fine - 0.5),
            0.0,
            1.0,
        )
        rough = np.clip(0.78 - 0.26 * kelp_mask + 0.10 * pores + 0.06 * (fine - 0.5), 0.44, 0.90)
        return {"albedo": col, "height": height, "roughness": rough, "emission": None}

    # ------------------------------------------------------------------
    # 4. AbyssalEyes — glossy dark wet orb with subtle warm amber-gold / emerald-gold
    #    emissive pinpoint iris!
    _, f_edge, f_cell = _voronoi_3d(pts, 180.0, SEED + 409)
    ommatidia = sstep(0.04, 0.28, f_edge)

    el_c = EYE_CENTERS[0] if len(EYE_CENTERS) > 0 else Vector((-0.17, 0.40, 0.59))
    er_c = EYE_CENTERS[1] if len(EYE_CENTERS) > 1 else Vector((0.17, 0.40, 0.59))
    use_r = x >= 0.0
    cx = np.where(use_r, er_c.x, el_c.x)
    cy = np.where(use_r, er_c.y, el_c.y)
    cz = np.where(use_r, er_c.z, el_c.z)

    dx = x - cx
    dy = y - cy
    dz = z - cz
    dist_c = np.maximum(np.sqrt(dx * dx + dy * dy + dz * dz), 1e-5)
    ux, uy, uz = dx / dist_c, dy / dist_c, dz / dist_c
    gx = np.where(use_r, 0.20, -0.20)
    gy = 0.98
    gaze_dot = np.clip(ux * gx + uy * gy, -1.0, 1.0)

    halo = sstep(0.74, 0.92, gaze_dot)
    iris = sstep(0.87, 0.962, gaze_dot)
    pinpoint = sstep(0.952, 0.990, gaze_dot)
    slit = sstep(0.11, 0.035, np.abs(uz)) * sstep(0.91, 0.965, gaze_dot)

    orb_black = np.array([0.012, 0.018, 0.024], dtype=np.float32)
    emerald_halo = np.array([0.160, 0.620, 0.360], dtype=np.float32)
    amber_gold = np.array([1.000, 0.680, 0.120], dtype=np.float32)
    hot_pin = np.array([1.000, 0.940, 0.560], dtype=np.float32)

    albedo = mixc(orb_black, emerald_halo, halo * 0.44)
    albedo = mixc(albedo, amber_gold, iris * 0.92)
    albedo = mixc(albedo, hot_pin, pinpoint * 0.95)
    albedo = mixc(albedo, orb_black, slit * 0.78)
    albedo *= (0.78 + 0.22 * ommatidia)[..., None]

    em = mixc(np.array([0.0, 0.0, 0.0], dtype=np.float32), emerald_halo, halo * 0.38)
    em = mixc(em, amber_gold, iris * 0.92)
    em = mixc(em, hot_pin, pinpoint)
    emission = em * ((0.28 * halo + 0.78 * iris) * (1.0 - 0.65 * slit))[..., None]

    height = np.clip(0.45 + 0.38 * ommatidia + 0.08 * f_cell, 0.0, 1.0)
    rough = np.clip(0.06 + 0.06 * (1.0 - ommatidia), 0.05, 0.14)
    return {"albedo": albedo, "height": height, "roughness": rough, "emission": emission}


def create_packed_image(name: str, size: int, pixels: np.ndarray, non_color: bool, tex_dir: Path) -> bpy.types.Image:
    tex_dir.mkdir(parents=True, exist_ok=True)
    rgba = np.ones((size, size, 4), dtype=np.float32)
    if pixels.ndim == 2:
        rgba[..., 0] = pixels
        rgba[..., 1] = pixels
        rgba[..., 2] = pixels
    else:
        rgba[..., :3] = pixels
    img = bpy.data.images.new(name, width=size, height=size, alpha=False)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    img.file_format = "PNG"
    img.pixels.foreach_set(rgba.ravel())
    img.update()
    img.pack()
    img.filepath_raw = str(tex_dir / f"{name}.png")
    try:
        img.save()
    except Exception as exc:
        print("TEX_SAVE_SKIP", name, exc)
    return img


def bake_all_materials(mesh_obj: bpy.types.Object, tex_dir: Path) -> None:
    """Unwrap per material slot and bake 1024x1024 rest-space PBR textures packed into GLB."""
    unwrap_per_material(mesh_obj)
    tab = forest_surface._table(SEED)

    normal_strengths = {
        MAT_CARAPACE: 2.6,
        MAT_CLAW: 2.2,
        MAT_BARNACLE: 2.8,
        MAT_EYES: 1.2,
    }

    for slot, mat in enumerate(list(mesh_obj.data.materials)):
        mat_name = mat.name
        size = ATLAS_SIZE
        flats, pts, nrms = rasterize_slot_with_normals(mesh_obj, slot, size)
        assert flats.size > 0, f"Material slot {mat_name} has zero covered texels!"

        sampled = _sample_pbr_slot(mat_name, pts, nrms, tab)

        cov = np.zeros(size * size, dtype=bool)
        col_img = np.zeros((size * size, 3), dtype=np.float32)
        h_img = np.full((size * size, 1), 0.5, dtype=np.float32)
        r_img = np.full((size * size, 1), 0.35, dtype=np.float32)
        em_img = np.zeros((size * size, 3), dtype=np.float32)

        cov[flats] = True
        col_img[flats] = np.clip(sampled["albedo"], 0.0, 1.0)
        h_img[flats, 0] = np.clip(sampled["height"], 0.0, 1.0)
        r_img[flats, 0] = np.clip(sampled["roughness"], 0.04, 0.96)
        if sampled["emission"] is not None:
            em_img[flats] = np.clip(sampled["emission"], 0.0, 1.0)

        cov2 = cov.reshape(size, size)
        col2 = dilate_image(col_img.reshape(size, size, 3), cov2, 14)
        h2 = dilate_image(h_img.reshape(size, size, 1), cov2, 14)[..., 0]
        r2 = dilate_image(r_img.reshape(size, size, 1), cov2, 14)[..., 0]
        em2 = dilate_image(em_img.reshape(size, size, 3), cov2, 14) if sampled["emission"] is not None else None

        nrm2 = forest_surface.normal_map(h2[::-1], normal_strengths[mat_name])[::-1]

        im_col = create_packed_image(f"{mat_name}_albedo", size, np.clip(col2, 0.0, 1.0), False, tex_dir)
        im_nrm = create_packed_image(f"{mat_name}_normal", size, np.clip(nrm2, 0.0, 1.0), True, tex_dir)
        im_rgh = create_packed_image(f"{mat_name}_roughness", size, np.clip(r2, 0.04, 0.98), True, tex_dir)

        mat.use_backface_culling = True
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.location = (-220, 0)
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

        if mat_name == MAT_CARAPACE:
            bsdf.inputs["Metallic"].default_value = 0.08
            bsdf.inputs["Specular IOR Level"].default_value = 0.62
            bsdf.inputs["Coat Weight"].default_value = 0.50
            bsdf.inputs["Coat Roughness"].default_value = 0.13
        elif mat_name == MAT_CLAW:
            bsdf.inputs["Metallic"].default_value = 0.05
            bsdf.inputs["Specular IOR Level"].default_value = 0.56
            bsdf.inputs["Coat Weight"].default_value = 0.30
            bsdf.inputs["Coat Roughness"].default_value = 0.17
        elif mat_name == MAT_BARNACLE:
            bsdf.inputs["Metallic"].default_value = 0.0
            bsdf.inputs["Specular IOR Level"].default_value = 0.40
            bsdf.inputs["Coat Weight"].default_value = 0.10
            bsdf.inputs["Coat Roughness"].default_value = 0.36
        elif mat_name == MAT_EYES:
            bsdf.inputs["Metallic"].default_value = 0.0
            bsdf.inputs["Specular IOR Level"].default_value = 0.72
            bsdf.inputs["Coat Weight"].default_value = 0.90
            bsdf.inputs["Coat Roughness"].default_value = 0.04

        t_col = nt.nodes.new("ShaderNodeTexImage")
        t_col.image = im_col
        nt.links.new(t_col.outputs["Color"], bsdf.inputs["Base Color"])

        t_rgh = nt.nodes.new("ShaderNodeTexImage")
        t_rgh.image = im_rgh
        nt.links.new(t_rgh.outputs["Color"], bsdf.inputs["Roughness"])

        t_nrm = nt.nodes.new("ShaderNodeTexImage")
        t_nrm.image = im_nrm
        n_node = nt.nodes.new("ShaderNodeNormalMap")
        n_node.inputs["Strength"].default_value = 1.0
        nt.links.new(t_nrm.outputs["Color"], n_node.inputs["Color"])
        nt.links.new(n_node.outputs["Normal"], bsdf.inputs["Normal"])

        if em2 is not None:
            im_em = create_packed_image(f"{mat_name}_emissive", size, np.clip(em2, 0.0, 1.0), False, tex_dir)
            t_em = nt.nodes.new("ShaderNodeTexImage")
            t_em.image = im_em
            nt.links.new(t_em.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = 1.90

        print(
            f"BAKE {mat_name}: {size}x{size}, cov={int(cov.sum())}/{size*size}, "
            f"rgb_mean=({col2[...,0].mean():.3f},{col2[...,1].mean():.3f},{col2[...,2].mean():.3f}), "
            f"rough_mean={r2.mean():.3f}"
        )


# ---------------------------------------------------------------------------
# 7. Twist-Free Orthonormal 2-Bone Leg IK & 6 x 60 Hz Animations


def reset_pose(rig: bpy.types.Object) -> None:
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.location = Vector((0.0, 0.0, 0.0))
        pb.scale = Vector((1.0, 1.0, 1.0))


def world_quat(pitch_deg: float, yaw_deg: float, roll_deg: float) -> Quaternion:
    return Euler((radians(pitch_deg), radians(roll_deg), radians(yaw_deg)), "XYZ").to_quaternion()


def set_world_rot(rig: bpy.types.Object, bone_name: str, q_world: Quaternion, q_parent: Quaternion) -> None:
    pb = rig.pose.bones[bone_name]
    rest_q = pb.bone.matrix_local.to_quaternion()
    rel_world = q_parent.inverted() @ q_world
    pb.rotation_quaternion = (rest_q.inverted() @ rel_world @ rest_q).normalized()


def set_pelvis_offset(rig: bpy.types.Object, offset: Vector) -> None:
    pb = rig.pose.bones["pelvis"]
    pb.location = pb.bone.matrix_local.to_3x3().inverted() @ offset


def _solve_walking_leg_ik(
    rig: bpy.types.Object,
    leg: dict,
    pelvis_rot: Quaternion,
    pelvis_off: Vector,
    tip_target: Vector,
    pole_up_weight: float = 0.90,
) -> float:
    """Twist-free orthonormal 2-bone IK pinning each crab leg from moving pelvis to tip target."""
    tag = leg["tag"]
    hip_r: Vector = leg["hip"]
    knee_r: Vector = leg["knee"]
    tip_r: Vector = leg["tip"]

    pelvis_origin = JOINTS["pelvis"][0]
    hip_w = pelvis_origin + pelvis_off + pelvis_rot @ (hip_r - pelvis_origin)

    u_rest = knee_r - hip_r
    v_rest = tip_r - knee_r
    l1 = u_rest.length
    l2 = v_rest.length

    delta = tip_target - hip_w
    min_reach = abs(l2 - l1) + 0.025
    max_reach = l1 + l2 - 0.004
    dist = clamp(delta.length, min_reach, max_reach)
    d_hat = delta.normalized() if delta.length > 1e-6 else Vector((leg["sx"] * 0.6, 0.0, -0.8)).normalized()

    out_xy = Vector((knee_r.x - hip_r.x, knee_r.y - hip_r.y, 0.0)).normalized()
    pole_rest_raw = (Z * 0.90 + out_xy * 0.44).normalized()
    pole_pose_raw = (Z * pole_up_weight + out_xy * (1.0 - 0.48 * pole_up_weight)).normalized()

    d_rest = (tip_r - hip_r).normalized()
    pole_rest = pole_rest_raw - d_rest * pole_rest_raw.dot(d_rest)
    pole_rest = pole_rest.normalized() if pole_rest.length > 1e-5 else Z

    pole = pole_pose_raw - d_hat * pole_pose_raw.dot(d_hat)
    pole = pole.normalized() if pole.length > 1e-5 else Z

    along = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
    h = sqrt(max(0.0, l1 * l1 - along * along))
    knee_w = hip_w + d_hat * along + pole * h

    e1_r = u_rest.normalized()
    e3_r = pole_rest.cross(e1_r).normalized()
    e2_r = e3_r.cross(e1_r).normalized()
    m_up_r = Matrix((e1_r, e2_r, e3_r)).transposed()

    u_p = (knee_w - hip_w).normalized()
    e3_p = pole.cross(u_p).normalized()
    e2_p = e3_p.cross(u_p).normalized()
    m_up_p = Matrix((u_p, e2_p, e3_p)).transposed()
    q_up = (m_up_p @ m_up_r.inverted()).to_quaternion().normalized()

    f1_r = v_rest.normalized()
    f2_r = e3_r.cross(f1_r).normalized()
    m_lo_r = Matrix((f1_r, f2_r, e3_r)).transposed()

    v_p = (tip_target - knee_w).normalized()
    f2_p = e3_p.cross(v_p).normalized()
    m_lo_p = Matrix((v_p, f2_p, e3_p)).transposed()
    q_lo = (m_lo_p @ m_lo_r.inverted()).to_quaternion().normalized()

    set_world_rot(rig, f"{tag}_Upper", q_up, pelvis_rot)
    set_world_rot(rig, f"{tag}_Lower", q_lo, q_up)

    solved_tip = knee_w + v_p * l2
    return float((solved_tip - tip_target).length)


def _gait_step(phase: float, offset: float, sweep_y: float, sweep_x: float, lift: float, duty: float) -> tuple[float, float, float]:
    q = (phase - offset) % 1.0
    if q < duty:
        u = q / duty
        s = 1.0 - 2.0 * u
        return sweep_x * s, sweep_y * s, 0.0
    u = (q - duty) / (1.0 - duty)
    ease = smoothstep(0.0, 1.0, u)
    s = -1.0 + 2.0 * ease
    dz = lift * (sin(pi * u) ** 1.15)
    out_arc = 0.025 * sin(pi * u)
    return sweep_x * s + out_arc, sweep_y * s, dz


def _evaluated_min_z(mesh_obj: bpy.types.Object) -> float:
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh_obj.evaluated_get(dg)
    co = np.empty(len(ev.data.vertices) * 3, dtype=np.float32)
    ev.data.vertices.foreach_get("co", co)
    return float(co[2::3].min())


def _claw_hinge_axis(side: str) -> Vector:
    h, t = JOINTS[f"Claw_{side}_Upper"]
    fwd = Vector((t.x - h.x, t.y - h.y, 0.0)).normalized()
    return fwd.cross(Z).normalized()


def evaluate_pose(rig: bpy.types.Object, mesh_obj: bpy.types.Object, clip: str, t: float) -> float:
    """Evaluate exact deterministic pose at time t for clip. Returns max planted IK error."""
    reset_pose(rig)
    spec = CLIP_SPECS[clip]
    dur = float(spec["duration"])
    loop = bool(spec["loop"])
    phase = (t / dur) % 1.0 if loop else clamp(t / dur, 0.0, 1.0)
    theta = tau * phase

    pelvis_off = Vector((0.0, 0.0, 0.0))
    pelvis_pyr = [0.0, 0.0, 0.0]
    head_pyr = [0.0, 0.0, 0.0]

    sh_l_pyr = [0.0, 0.0, 0.0]
    ar_l_pyr = [0.0, 0.0, 0.0]
    sh_r_pyr = [0.0, 0.0, 0.0]
    ar_r_pyr = [0.0, 0.0, 0.0]
    jaw_l_up = 4.0
    jaw_l_lo = -2.0
    jaw_r_up = 3.0
    jaw_r_lo = -1.5

    eye_l_pyr = [0.0, 0.0, 0.0]
    eye_r_pyr = [0.0, 0.0, 0.0]
    mand_l_yaw = 0.0
    mand_r_yaw = 0.0

    leg_offsets: dict[str, Vector] = {leg["tag"]: Vector((0.0, 0.0, 0.0)) for leg in LEGS_DATA}
    use_death_fk_legs = False
    death_curl = 0.0
    death_jolt = 0.0

    # ------------------------------------------------------------------
    # 1. ReefCrab_Idle (1.80 s loop)
    if clip == "idle":
        s1 = sin(theta)
        c1 = cos(theta)
        s2 = sin(2.0 * theta)
        pelvis_off = Vector((0.018 * s1, 0.008 * s2, -0.006 + 0.014 * c1))
        pelvis_pyr = [2.0 * c1, 3.0 * s1, 2.2 * s1]
        head_pyr = [1.8 * s2, -2.5 * s1, -1.0 * s1]

        r_snap = (0.5 + 0.5 * sin(theta - 0.5)) ** 2.6
        sh_r_pyr = [3.0 + 4.0 * c1, -4.5 * s1, -2.5 * c1]
        ar_r_pyr = [4.5 + 5.0 * c1, 3.5 * s1, -2.0 * s1]
        jaw_r_up = 4.0 + 20.0 * r_snap
        jaw_r_lo = -2.0 - 7.0 * r_snap

        l_snap = (0.5 + 0.5 * sin(2.0 * theta + 0.6)) ** 3.2
        sh_l_pyr = [5.0 - 4.0 * c1, 5.0 * s1, 3.0 * c1]
        ar_l_pyr = [6.0 + 5.0 * s2, -4.0 * s1, 2.5 * s1]
        jaw_l_up = 5.0 + 24.0 * l_snap
        jaw_l_lo = -2.5 - 8.0 * l_snap

        eye_l_pyr = [6.0 * sin(2.0 * theta), 15.0 * sin(theta + 0.4) + 5.0 * sin(3.0 * theta), 3.0 * c1]
        eye_r_pyr = [-5.0 * sin(2.0 * theta + 0.7), 14.0 * sin(theta - 0.2) - 5.0 * sin(3.0 * theta), -3.0 * c1]
        chitter = (max(0.0, sin(3.0 * theta)) ** 3) + 0.6 * (max(0.0, sin(5.0 * theta + 1.0)) ** 3)
        mand_l_yaw = 14.0 * chitter
        mand_r_yaw = -14.0 * chitter

    # ------------------------------------------------------------------
    # 2. ReefCrab_Walk (0.80 s loop, walk_speed: 2.30, walk_stride: 1.84)
    elif clip == "walk":
        w_phase = (phase * 2.0) % 1.0
        w_th = tau * w_phase
        s1 = sin(theta)
        sw = sin(w_th)
        cw = cos(w_th)

        pelvis_off = Vector((0.028 * s1, 0.014 * cw, -0.022 + 0.016 * abs(sw)))
        pelvis_pyr = [-3.0 + 2.2 * cw, 5.5 * s1, 3.8 * sw]
        head_pyr = [2.5 * cw, -4.0 * s1, -1.8 * sw]

        phase_map = {
            "Leg_L1": 0.00, "Leg_L3": 0.07, "Leg_R2": 0.03, "Leg_R4": 0.10,
            "Leg_L2": 0.50, "Leg_L4": 0.57, "Leg_R1": 0.53, "Leg_R3": 0.60,
        }
        duty = float(spec["duty"])
        for leg in LEGS_DATA:
            tag = leg["tag"]
            dx_s, dy_s, dz_s = _gait_step(w_phase, phase_map[tag], sweep_y=0.105, sweep_x=0.022 * leg["sx"], lift=0.088, duty=duty)
            leg_offsets[tag] = Vector((dx_s * leg["sx"] * 0.5, dy_s, dz_s))

        sh_r_pyr = [5.0 + 5.0 * sw, -6.0 * s1, -3.5 * cw]
        ar_r_pyr = [6.0 + 5.5 * cw, 4.5 * s1, 0.0]
        jaw_r_up = 7.0 + 10.0 * (0.5 + 0.5 * sw)
        jaw_r_lo = -3.0 - 4.0 * (0.5 + 0.5 * sw)

        sh_l_pyr = [7.0 - 5.0 * sw, 6.0 * s1, 3.5 * cw]
        ar_l_pyr = [8.0 - 5.5 * cw, -4.5 * s1, 0.0]
        jaw_l_up = 9.0 + 14.0 * (0.5 + 0.5 * cw)
        jaw_l_lo = -4.0 - 5.0 * (0.5 + 0.5 * cw)

        eye_l_pyr = [4.0 * cw, -8.0 * s1, 0.0]
        eye_r_pyr = [4.0 * cw, -8.0 * s1, 0.0]
        mand_l_yaw = 10.0 * (0.5 + 0.5 * sw)
        mand_r_yaw = -10.0 * (0.5 + 0.5 * sw)

    # ------------------------------------------------------------------
    # 3. ReefCrab_Run (0.44 s loop, run_speed: 5.80, run_stride: 2.55)
    elif clip == "run":
        s1 = sin(theta)
        c1 = cos(theta)
        s2 = sin(2.0 * theta)
        c2 = cos(2.0 * theta)

        pelvis_off = Vector((0.036 * s1, 0.024 * c2, -0.052 + 0.024 * abs(s1)))
        pelvis_pyr = [-7.0 + 3.5 * c2, 12.0 + 5.5 * s1, 5.5 * s1]
        head_pyr = [6.0 + 2.5 * s2, -10.0 - 4.0 * s1, -3.5 * s1]

        phase_map = {
            "Leg_L1": 0.00, "Leg_L3": 0.08, "Leg_R2": 0.04, "Leg_R4": 0.12,
            "Leg_L2": 0.50, "Leg_L4": 0.58, "Leg_R1": 0.54, "Leg_R3": 0.62,
        }
        duty = float(spec["duty"])
        for leg in LEGS_DATA:
            tag = leg["tag"]
            dx_s, dy_s, dz_s = _gait_step(phase, phase_map[tag], sweep_y=0.138, sweep_x=0.035 * leg["sx"], lift=0.132, duty=duty)
            leg_offsets[tag] = Vector((dx_s * leg["sx"] * 0.65, dy_s, dz_s))

        # Claws thrust fiercely forward-outward snapping wide open while sprinting (zero self-clip!)
        sh_r_pyr = [10.0 + 8.0 * s1, -10.0 + 5.0 * c1, -7.0]
        ar_r_pyr = [6.0 + 7.0 * c1, 6.0, -5.0 * s1]
        jaw_r_up = 20.0 + 13.0 * (0.5 + 0.5 * s1)
        jaw_r_lo = -7.0 - 5.0 * (0.5 + 0.5 * s1)

        sh_l_pyr = [12.0 - 8.0 * s1, 10.0 + 5.0 * c1, 7.0]
        ar_l_pyr = [8.0 - 7.0 * c1, -6.0, 5.0 * s1]
        jaw_l_up = 24.0 + 15.0 * (0.5 + 0.5 * c1)
        jaw_l_lo = -9.0 - 5.0 * (0.5 + 0.5 * c1)

        eye_l_pyr = [7.0, -10.0, 4.0 * s1]
        eye_r_pyr = [7.0, -10.0, -4.0 * s1]
        mand_l_yaw = 18.0 * (0.5 + 0.5 * s2)
        mand_r_yaw = -18.0 * (0.5 + 0.5 * s2)

    # ------------------------------------------------------------------
    # 4. ReefCrab_Attack (0.88 s, impact: 0.36 s):
    #    Violent forward lunge; BOTH claws swing wide & SNAP WIDE OPEN during windup,
    #    then thrust EXPLOSIVELY FORWARD and SLAM SHUT in a clean double-pinch crunch
    #    right in front of the player (ZERO arm/claw crossing or face clipping!)
    elif clip == "attack":
        wind = keyed(t, [(0.00, 0.0), (0.14, 0.65), (0.25, 1.0), (0.31, 0.45), (0.36, 0.0), (0.88, 0.0)])
        lunge = keyed(t, [(0.00, 0.0), (0.24, 0.0), (0.32, 0.68), (0.36, 1.0), (0.48, 0.92), (0.68, 0.32), (0.88, 0.0)])
        crunch = keyed(t, [(0.00, 0.0), (0.28, 0.0), (0.34, 0.72), (0.36, 1.0), (0.50, 0.88), (0.72, 0.18), (0.88, 0.0)])
        shudder = (
            sin(52.0 * (t - 0.36)) * math.exp(-9.0 * max(0.0, t - 0.36)) * smoothstep(0.36, 0.38, t)
            if t > 0.36
            else 0.0
        )

        pelvis_off = Vector((
            0.012 * shudder,
            -0.088 * wind + 0.165 * lunge,
            0.036 * wind - 0.042 * lunge + 0.010 * shudder,
        ))
        pelvis_pyr = [11.0 * wind - 8.5 * lunge, -4.0 * wind + 5.0 * lunge + 3.0 * shudder, 3.5 * shudder]
        head_pyr = [-6.0 * wind + 6.5 * lunge, 0.0, -2.0 * shudder]

        # Right Crusher Arm: swings WIDE OUT (+X -> negative yaw) & UP during windup,
        # then thrusts straight FORWARD & slightly inward (+14 deg shoulder, -6 deg arm = FULL FORWARD REACH!)
        sh_r_pyr = [18.0 * wind + 10.0 * lunge, -32.0 * wind + 14.0 * lunge, -14.0 * wind + 4.0 * lunge]
        ar_r_pyr = [10.0 * wind - 4.0 * lunge, -20.0 * wind - 6.0 * lunge, -10.0 * wind + 8.0 * lunge]
        # Left Ripper Arm: mirrors cleanly without crossing centerline!
        sh_l_pyr = [20.0 * wind + 12.0 * lunge, 34.0 * wind - 14.0 * lunge, 14.0 * wind - 4.0 * lunge]
        ar_l_pyr = [12.0 * wind - 4.0 * lunge, 22.0 * wind + 6.0 * lunge, 10.0 * wind - 8.0 * lunge]

        # HERO JAW SNAP: WIDE OPEN (+42/-14 deg = 56 deg ferocious gape!) -> SLAM TIGHT SHUT (-4/+2 deg) at t=0.36 s!
        jaw_r_up = 4.0 + 38.0 * wind - 7.5 * crunch
        jaw_r_lo = -2.0 - 12.0 * wind + 4.5 * crunch
        jaw_l_up = 5.0 + 42.0 * wind - 8.5 * crunch
        jaw_l_lo = -2.5 - 14.0 * wind + 5.0 * crunch

        eye_l_pyr = [10.0 * wind - 6.0 * lunge, -12.0 * wind + 8.0 * lunge, 0.0]
        eye_r_pyr = [10.0 * wind - 6.0 * lunge, 12.0 * wind - 8.0 * lunge, 0.0]
        mand_l_yaw = 24.0 * wind - 6.0 * crunch
        mand_r_yaw = -24.0 * wind + 6.0 * crunch

        f_lift = keyed(t, [(0.00, 0.0), (0.12, 0.055), (0.26, 0.085), (0.34, 0.0), (0.88, 0.0)])
        f_fwd = keyed(t, [(0.00, 0.0), (0.22, -0.03), (0.36, 0.090), (0.62, 0.068), (0.88, 0.0)])
        for leg in LEGS_DATA:
            if leg["idx"] == 1:
                leg_offsets[leg["tag"]] = Vector((0.025 * leg["sx"] * wind, f_fwd, f_lift))

    # ------------------------------------------------------------------
    # 5. ReefCrab_Hit (0.42 s): hunkering armored shell downward, tucking claws defensively!
    elif clip == "hit":
        k = keyed(t, [(0.00, 0.0), (0.10, 1.0), (0.22, 0.65), (0.34, 0.18), (0.42, 0.0)])
        pelvis_off = Vector((0.018 * k, -0.082 * k, -0.105 * k))
        pelvis_pyr = [8.0 * k, -6.5 * k, 6.0 * k]
        head_pyr = [-5.0 * k, 4.5 * k, -2.5 * k]

        # Defensive inward shield tuck (clean separation, zero crossing!)
        sh_r_pyr = [8.0 * k, 16.0 * k, 10.0 * k]
        ar_r_pyr = [6.0 * k, 10.0 * k, 12.0 * k]
        jaw_r_up = 3.0 - 6.0 * k
        jaw_r_lo = -1.5 + 3.0 * k

        sh_l_pyr = [8.0 * k, -16.0 * k, -10.0 * k]
        ar_l_pyr = [6.0 * k, -10.0 * k, -12.0 * k]
        jaw_l_up = 4.0 - 7.0 * k
        jaw_l_lo = -2.0 + 3.5 * k

        eye_l_pyr = [-34.0 * k, 20.0 * k, -10.0 * k]
        eye_r_pyr = [-34.0 * k, -20.0 * k, 10.0 * k]
        mand_l_yaw = -10.0 * k
        mand_r_yaw = 10.0 * k

    # ------------------------------------------------------------------
    # 6. ReefCrab_Death (1.05 s): carapace jolts upward, then collapses flat/tilted onto
    #    the stone while ALL 8 legs curl gracefully OUTSIDE/UNDER the fallen carapace
    #    with ZERO shell penetration and strictly Y >= 0!
    elif clip == "death":
        death_jolt = keyed(t, [(0.00, 0.0), (0.14, 1.0), (0.28, 0.0), (1.05, 0.0)])
        drop = smoothstep(0.18, 0.78, t)
        death_curl = smoothstep(0.20, 0.94, t)
        bounce = sin(smoothstep(0.74, 0.92, t) * pi) * 0.015

        pelvis_off = Vector((
            0.025 * drop,
            -0.045 * death_jolt + 0.020 * drop,
            0.070 * death_jolt - 0.190 * drop + bounce,
        ))
        # Jolts upward in agony, then crashes flat/tilted (~14 deg roll, -6 deg pitch) onto stone!
        pelvis_pyr = [16.0 * death_jolt - 6.0 * drop, -7.0 * death_jolt + 8.0 * drop, 14.0 * drop]
        head_pyr = [8.0 * death_jolt - 5.0 * drop, -4.0 * drop, 3.0 * drop]

        # Claws thrash up during spasm, then flop limp forward-outward onto stone (zero overlap!)
        sh_r_pyr = [28.0 * death_jolt - 10.0 * drop, -22.0 * death_jolt - 14.0 * drop, -14.0 * death_jolt + 8.0 * drop]
        ar_r_pyr = [16.0 * death_jolt - 6.0 * drop, -12.0 * death_jolt + 8.0 * drop, 10.0 * drop]
        jaw_r_up = 4.0 + 34.0 * death_jolt + 14.0 * drop
        jaw_r_lo = -2.0 - 10.0 * death_jolt - 4.0 * drop

        sh_l_pyr = [30.0 * death_jolt - 8.0 * drop, 24.0 * death_jolt + 12.0 * drop, 14.0 * death_jolt - 10.0 * drop]
        ar_l_pyr = [18.0 * death_jolt - 6.0 * drop, 14.0 * death_jolt - 8.0 * drop, -8.0 * drop]
        jaw_l_up = 5.0 + 38.0 * death_jolt + 18.0 * drop
        jaw_l_lo = -2.5 - 12.0 * death_jolt - 5.0 * drop

        eye_l_pyr = [18.0 * death_jolt - 42.0 * drop, 22.0 * drop, -14.0 * drop]
        eye_r_pyr = [16.0 * death_jolt - 38.0 * drop, -18.0 * drop, 16.0 * drop]
        mand_l_yaw = 20.0 * death_jolt + 12.0 * drop
        mand_r_yaw = -20.0 * death_jolt - 12.0 * drop

        use_death_fk_legs = True

    # ------------------------------------------------------------------
    # Apply Core & Appendage Transforms
    set_pelvis_offset(rig, pelvis_off)
    q_pelvis = world_quat(*pelvis_pyr)
    q_head = q_pelvis @ world_quat(*head_pyr)

    set_world_rot(rig, "pelvis", q_pelvis, Quaternion())
    set_world_rot(rig, "head", q_head, q_pelvis)

    set_world_rot(rig, "Eyestalk_L", q_head @ world_quat(*eye_l_pyr), q_head)
    set_world_rot(rig, "Eyestalk_R", q_head @ world_quat(*eye_r_pyr), q_head)
    set_world_rot(rig, "Mandible_L", q_head @ Quaternion(Z, radians(mand_l_yaw)), q_head)
    set_world_rot(rig, "Mandible_R", q_head @ Quaternion(Z, radians(mand_r_yaw)), q_head)

    # Twin Asymmetric Claws (Shoulder -> Arm -> Separately Hinged Upper & Lower Jaws)
    q_sh_l = q_pelvis @ world_quat(*sh_l_pyr)
    q_ar_l = q_sh_l @ world_quat(*ar_l_pyr)
    hinge_l = _claw_hinge_axis("L")
    set_world_rot(rig, "Claw_L_Shoulder", q_sh_l, q_pelvis)
    set_world_rot(rig, "Claw_L_Arm", q_ar_l, q_sh_l)
    set_world_rot(rig, "Claw_L_Upper", q_ar_l @ Quaternion(hinge_l, radians(jaw_l_up)), q_ar_l)
    set_world_rot(rig, "Claw_L_Lower", q_ar_l @ Quaternion(hinge_l, radians(jaw_l_lo)), q_ar_l)

    q_sh_r = q_pelvis @ world_quat(*sh_r_pyr)
    q_ar_r = q_sh_r @ world_quat(*ar_r_pyr)
    hinge_r = _claw_hinge_axis("R")
    set_world_rot(rig, "Claw_R_Shoulder", q_sh_r, q_pelvis)
    set_world_rot(rig, "Claw_R_Arm", q_ar_r, q_sh_r)
    set_world_rot(rig, "Claw_R_Upper", q_ar_r @ Quaternion(hinge_r, radians(jaw_r_up)), q_ar_r)
    set_world_rot(rig, "Claw_R_Lower", q_ar_r @ Quaternion(hinge_r, radians(jaw_r_lo)), q_ar_r)

    # 8 Articulated Walking Legs
    max_err = 0.0
    if use_death_fk_legs:
        # Clean FK crustacean death collapse:
        # Around hinge = out_xy × Z:
        #   +angle rotates +out_xy UPWARD (+Z) & rotates -Z OUTWARD (+out_xy).
        #   -angle rotates -Z INWARD (-out_xy) so the lower legs curl gracefully INWARD!
        # Femurs lift slightly upward (+24 deg) as carapace crashes flat onto stone,
        # while tibias fold cleanly INWARD (-74 deg relative -> net -50 deg inward curl!)
        # keeping the carapace solidly FLAT & TILTED on Y ≈ 0 with curled legs resting beside it!
        for leg in LEGS_DATA:
            tag = leg["tag"]
            sx = leg["sx"]
            out_xy = Vector((leg["knee"].x - leg["hip"].x, leg["knee"].y - leg["hip"].y, 0.0)).normalized()
            hinge = out_xy.cross(Z).normalized()
            fem_ang = radians(-10.0 * death_jolt + 24.0 * death_curl)
            tib_ang = radians(14.0 * death_jolt - 76.0 * death_curl)
            yaw_stagger = radians(sx * (leg["idx"] - 2.5) * 6.0 * death_curl)

            q_up = q_pelvis @ Quaternion(Z, yaw_stagger) @ Quaternion(hinge, fem_ang)
            q_lo = q_up @ Quaternion(hinge, tib_ang)
            set_world_rot(rig, f"{tag}_Upper", q_up, q_pelvis)
            set_world_rot(rig, f"{tag}_Lower", q_lo, q_up)
    else:
        for leg in LEGS_DATA:
            off = leg_offsets[leg["tag"]]
            target = leg["tip"] + off
            if target.z < 0.008:
                target.z = 0.008
            err = _solve_walking_leg_ik(rig, leg, q_pelvis, pelvis_off, target)
            if off.z <= 1e-4:
                max_err = max(max_err, err)

    bpy.context.view_layer.update()

    # Exact deformed ground clearance guard across EVERY clip (ZERO ground penetration!)
    min_floor = 0.006 if clip == "death" else 0.0025
    for _ in range(4):
        mz = _evaluated_min_z(mesh_obj)
        if mz >= min_floor:
            break
        lift = (min_floor + 0.001) - mz
        pelvis_off = pelvis_off + Vector((0.0, 0.0, lift))
        set_pelvis_offset(rig, pelvis_off)
        bpy.context.view_layer.update()

    return max_err


def bake_all_actions(rig: bpy.types.Object, mesh_obj: bpy.types.Object) -> tuple[list[bpy.types.Action], dict[str, float]]:
    """Bake all 6 x 60 Hz clips using Blender 5.1 Slotted Actions & LINEAR interpolation."""
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions: list[bpy.types.Action] = []
    stance_errors: dict[str, float] = {}

    for key, spec in CLIP_SPECS.items():
        clip_name = spec["name"]
        dur = float(spec["duration"])
        loop = bool(spec["loop"])
        frames = int(round(dur * FPS))

        action = bpy.data.actions.new(clip_name)
        action.use_fake_user = True
        rig.animation_data.action = action

        max_err = 0.0
        clip_min_z = 99.0
        prev_quats: dict[str, Quaternion] = {}

        for frame in range(frames + 1):
            t = 0.0 if (loop and frame == frames) else frame / FPS
            err = evaluate_pose(rig, mesh_obj, key, t)
            max_err = max(max_err, err)
            clip_min_z = min(clip_min_z, _evaluated_min_z(mesh_obj))

            for pb in rig.pose.bones:
                if pb.name == "root":
                    continue
                q = pb.rotation_quaternion.copy()
                if pb.name in prev_quats and prev_quats[pb.name].dot(q) < 0.0:
                    q = -q
                    pb.rotation_quaternion = q
                prev_quats[pb.name] = q.copy()
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)

        fcurve_count = 0
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        fcurve_count += 1
                        for kp in curve.keyframe_points:
                            kp.interpolation = "LINEAR"

        action.use_frame_range = True
        action.frame_start = 0
        action.frame_end = frames
        actions.append(action)
        stance_errors[key] = round(max_err, 6)
        print(
            f"BAKED {clip_name}: frames={frames} ({frames/FPS:.4f}s) loop={loop} "
            f"fcurves={fcurve_count} stance_err={max_err:.5f}m min_z={clip_min_z:.4f}m"
        )

    rig.animation_data.action = None
    reset_pose(rig)
    return actions, stance_errors


# ---------------------------------------------------------------------------
# 8. glTF Export, Verification & Manifest


def export_glb(rig: bpy.types.Object, actions: list[bpy.types.Action], output: Path) -> None:
    output.parent.mkdir(parents=True, exist_ok=True)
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
    bpy.context.view_layer.update()

    bpy.ops.export_scene.gltf(
        filepath=str(output),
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
    print(f"EXPORTED {output} bytes={output.stat().st_size}")


def verify_and_write_manifest(
    rig: bpy.types.Object,
    mesh_obj: bpy.types.Object,
    stance_errors: dict[str, float],
    output: Path,
) -> dict:
    raw = output.read_bytes()
    json_len = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + json_len])

    accessors = doc["accessors"]
    nodes = doc["nodes"]
    skin = doc["skins"][0]
    joints = skin["joints"]
    bone_names = [nodes[i]["name"] for i in joints]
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
    print(f"REST BOUNDS (Godot m): min={[round(v,4) for v in rest_min]}, max={[round(v,4) for v in rest_max]}")
    print(f"DIMENSIONS: W={width_x:.3f}m H={height_y:.3f}m D={depth_z:.3f}m | tris={triangles} verts={vertices} bones={len(bone_names)}")

    assert 5500 <= triangles <= 8500, f"Triangle count {triangles} outside target [5500, 8500]!"
    assert 1.25 <= width_x <= 1.52, f"Width {width_x:.3f}m outside target ~1.38 m!"
    assert 0.76 <= height_y <= 0.96, f"Height {height_y:.3f}m outside target ~0.86 m!"
    assert 1.10 <= depth_z <= 1.38, f"Depth {depth_z:.3f}m outside target ~1.22 m!"
    assert 0.0 <= rest_min[1] <= 0.012, f"Rest leg tips not grounded at Y=0: min_y={rest_min[1]:.5f}m"

    mat_names = [m["name"] for m in doc["materials"]]
    assert set(MATERIAL_SLOTS) == set(mat_names), f"Materials mismatch: {mat_names}"
    images = doc.get("images", [])
    assert len(images) >= 13, f"Expected >= 13 packed PBR textures, got {len(images)}"
    assert all("bufferView" in im for im in images), "All images must be packed inside GLB!"
    for m in doc["materials"]:
        assert "normalTexture" in m, f"Material {m['name']} missing normalTexture!"
        if m["name"] == MAT_EYES:
            assert "emissiveTexture" in m, "AbyssalEyes missing emissiveTexture!"
        else:
            assert "emissiveTexture" not in m, f"Non-emissive material {m['name']} should not have emissiveTexture!"

    binary_start = 28 + json_len

    def read_accessor(idx: int) -> np.ndarray:
        a = accessors[idx]
        bv = doc["bufferViews"][a["bufferView"]]
        offset = binary_start + bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(raw, dtype="<f4", count=a["count"] * cols, offset=offset).reshape(-1, cols)

    root_drift = 0.0
    durations: dict[str, float] = {}
    for anim in doc["animations"]:
        aname = anim["name"]
        dur = max(accessors[s["input"]]["max"][0] for s in anim["samplers"])
        durations[aname] = round(float(dur), 6)
        is_loop = aname.endswith(("_Idle", "_Walk", "_Run"))
        for ch in anim["channels"]:
            target = ch["target"]
            vals = read_accessor(anim["samplers"][ch["sampler"]]["output"])
            if target["node"] == root_node and target["path"] in ("translation", "rotation"):
                root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))
            if is_loop:
                if target["path"] == "rotation":
                    diff = min(
                        float(np.max(np.abs(vals[0] - vals[-1]))),
                        float(np.max(np.abs(vals[0] + vals[-1]))),
                    )
                else:
                    diff = float(np.max(np.abs(vals[0] - vals[-1])))
                assert diff < 1e-3, f"Loop closure failed on {aname} node={target['node']} path={target['path']}: {diff}"

    assert root_drift < 1e-5, f"Root drift {root_drift} >= 1e-5!"
    assert len(durations) == 6, f"Expected 6 clips, got {len(durations)}"

    anim_min = np.full(3, np.inf, dtype=np.float64)
    anim_max = np.full(3, -np.inf, dtype=np.float64)
    clip_bounds: dict[str, dict] = {}
    scratch = np.empty(len(mesh_obj.data.vertices) * 3, dtype=np.float32)
    death_min_z = np.inf

    for key, spec in CLIP_SPECS.items():
        aname = spec["name"]
        expected_dur = round(spec["duration"] * FPS) / FPS
        assert abs(durations[aname] - expected_dur) < 1e-3, f"{aname} dur {durations[aname]} != {expected_dur}"
        action = bpy.data.actions[aname]
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        cmin = np.full(3, np.inf, dtype=np.float64)
        cmax = np.full(3, -np.inf, dtype=np.float64)
        frames = int(round(spec["duration"] * FPS))
        for frame in range(frames + 1):
            bpy.context.scene.frame_set(frame)
            dg = bpy.context.evaluated_depsgraph_get()
            ev = mesh_obj.evaluated_get(dg)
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
        assert float(cmin[2]) >= 0.001, f"Clip {aname} clips floor! min_z={float(cmin[2]):.5f}m"

    rig.animation_data.action = None
    reset_pose(rig)

    clips_meta = {}
    for key, spec in CLIP_SPECS.items():
        aname = spec["name"]
        entry = {
            "name": aname,
            "duration": durations[aname],
            "loop": bool(spec["loop"]),
        }
        if "stride" in spec:
            entry["stride"] = spec["stride"]
            entry["duty"] = spec["duty"]
            entry["speed"] = spec["speed"]
        if "impact" in spec:
            entry["impact"] = spec["impact"]
            entry["impact_frame"] = spec["impact_frame"]
        clips_meta[key] = entry

    head_mid = JOINTS["head"][0].lerp(JOINTS["head"][1], 0.5)
    claw_r_mid = JOINTS["Claw_R_Lower"][1].lerp(JOINTS["Claw_R_Upper"][1], 0.5)
    claw_l_mid = JOINTS["Claw_L_Lower"][1].lerp(JOINTS["Claw_L_Upper"][1], 0.5)

    manifest = {
        "asset": output.name,
        "mob": MOB,
        "display": DISPLAY,
        "skeleton": f"{PREFIX}Armature/Skeleton3D",
        "bone_count": len(bone_names),
        "bone_names": bone_names,
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "rest_bounds_min": [round(float(v), 5) for v in rest_min],
        "rest_bounds_max": [round(float(v), 5) for v in rest_max],
        "animated_bounds_m": {
            "min": [round(float(anim_min[0]), 5), round(float(anim_min[2]), 5), round(float(-anim_max[1]), 5)],
            "max": [round(float(anim_max[0]), 5), round(float(anim_max[2]), 5), round(float(-anim_min[1]), 5)],
        },
        "clip_bounds_m": clip_bounds,
        "walk_speed": CLIP_SPECS["walk"]["speed"],
        "walk_stride": CLIP_SPECS["walk"]["stride"],
        "run_speed": CLIP_SPECS["run"]["speed"],
        "run_stride": CLIP_SPECS["run"]["stride"],
        "run_threshold": 3.55,
        "impact": CLIP_SPECS["attack"]["impact"],
        "duration": durations[CLIP_SPECS["attack"]["name"]],
        "head_bone": "head",
        "head_rest": to_godot(head_mid),
        "head_radius": 0.24,
        "head_half": 0.14,
        "aim_height": 0.46,
        "strike_bones": ["Claw_R_Lower", "Claw_R_Upper", "Claw_L_Lower", "Claw_L_Upper"],
        "claw_r_tip_rest": to_godot(claw_r_mid),
        "claw_l_tip_rest": to_godot(claw_l_mid),
        "mesh_triangles": int(triangles),
        "mesh_vertices": int(vertices),
        "materials": mat_names,
        "embedded_images": len(images),
        "atlas_size": ATLAS_SIZE,
        "clips": clips_meta,
        "animations": durations,
        "authoring_fps": FPS,
        "root_translation_drift": round(float(root_drift), 8),
        "max_stance_target_error_m": stance_errors,
        "death_min_y_m": round(float(death_min_z), 5),
        "seed": SEED,
        "blender": bpy.app.version_string,
        "source": "Original Ironwood procedural Reef-Crab armored crustacean mesh, 1024x1024 PBR textures, 31-bone IK rig and 60 Hz clips.",
        "license": "CC BY-NC-SA 4.0",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "\"C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe\" --background --python-exit-code 1 --python tools/prepare_reef_crab.py",
    }

    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED {PREFIX}: {triangles} tris, {vertices} verts, {len(bone_names)} bones, "
        f"W={width_x:.3f}m H={height_y:.3f}m D={depth_z:.3f}m, "
        f"images={len(images)}, death_min_y={death_min_z:.4f}m, drift={root_drift:.2e}"
    )
    return manifest


# ---------------------------------------------------------------------------
# 9. Blender Cycles Studio Render QA Captures


def render_preview_captures(rig: bpy.types.Object, mesh_obj: bpy.types.Object, work_dir: Path) -> None:
    """Render 8 Cycles PBR studio shots covering silhouette, grounding, jaw snap, run & death."""
    cap_dir = work_dir / "captures"
    cap_dir.mkdir(parents=True, exist_ok=True)

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 900
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("CrabStudioWorld")
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.040, 0.058, 0.085, 1.0)
    bg.inputs["Strength"].default_value = 0.80
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=12.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    floor.name = "CausewayStoneFloor"
    fmat = bpy.data.materials.new("CausewayStone")
    fbsdf = fmat.node_tree.nodes["Principled BSDF"]
    fbsdf.inputs["Base Color"].default_value = (0.085, 0.105, 0.125, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.34
    floor.data.materials.append(fmat)

    lights = [
        ("FireKey", Vector((2.2, 2.8, 2.4)), (1.0, 0.82, 0.64), 480.0, 1.5),
        ("TideFill", Vector((-2.6, 1.8, 1.8)), (0.46, 0.74, 1.0), 280.0, 2.0),
        ("LightningRim", Vector((-1.0, -2.8, 2.2)), (0.70, 0.92, 1.0), 520.0, 1.3),
        ("TopSpec", Vector((0.4, 0.6, 3.2)), (0.95, 0.95, 1.0), 200.0, 1.5),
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
        lo.rotation_euler = (Vector((0.0, 0.10, 0.40)) - loc).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("ReviewCam")
    cam_data.lens = 50.0
    cam = bpy.data.objects.new("ReviewCam", cam_data)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam

    shots = [
        ("01_front_idle.png", "idle", 0.0, Vector((0.0, 2.65, 0.68)), Vector((0.0, 0.12, 0.38)), 50.0),
        ("02_threeq_idle.png", "idle", 0.0, Vector((1.95, 2.15, 1.22)), Vector((0.0, 0.10, 0.38)), 48.0),
        ("03_top_gameplay.png", "idle", 0.0, Vector((0.55, 1.75, 2.45)), Vector((0.0, 0.10, 0.34)), 48.0),
        ("04_side_idle.png", "idle", 0.0, Vector((2.75, 0.12, 0.62)), Vector((0.0, 0.14, 0.36)), 50.0),
        ("05_attack_windup.png", "attack", 0.25, Vector((1.55, 2.25, 1.02)), Vector((0.0, 0.22, 0.42)), 48.0),
        ("06_attack_crunch.png", "attack", 0.36, Vector((1.55, 2.35, 0.96)), Vector((0.0, 0.36, 0.38)), 48.0),
        ("07_run_skitter.png", "run", 0.12, Vector((1.95, 2.15, 1.18)), Vector((0.0, 0.14, 0.36)), 48.0),
        ("08_death_collapsed.png", "death", 1.05, Vector((1.95, 2.15, 1.22)), Vector((0.0, 0.08, 0.26)), 48.0),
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

    reset_pose(rig)


# ---------------------------------------------------------------------------
# Entrypoint


def main() -> None:
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    OUT_GLB.parent.mkdir(parents=True, exist_ok=True)

    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    no_captures = "--no-captures" in argv

    reset_scene()
    rig = build_skeleton()

    mb = MeshBuilder()
    build_carapace_and_armor(mb)
    build_eyes_and_mouthparts(mb)
    build_pincer_claws(mb)
    build_walking_legs(mb)

    mesh_obj = mb.finish(rig)

    vgroup_names = {g.index: g.name for g in mesh_obj.vertex_groups}
    for v in mesh_obj.data.vertices:
        assert 1 <= len(v.groups) <= 4, f"Vertex {v.index} has {len(v.groups)} groups"
        wsum = sum(g.weight for g in v.groups)
        assert abs(wsum - 1.0) < 1e-3, f"Vertex {v.index} weight sum {wsum}"
        for g in v.groups:
            assert vgroup_names[g.group] != "root", f"Vertex {v.index} weighted to root!"

    tris = sum(len(p.vertices) - 2 for p in mesh_obj.data.polygons)
    print(f"BUILT {PREFIX}Mesh: {tris} triangles, {len(mesh_obj.data.vertices)} verts, {len(DEFORM_BONES) + 1} bones")

    bake_all_materials(mesh_obj, WORK_DIR / "textures")

    set_active(mesh_obj)
    mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    mesh_obj.parent = rig
    mesh_obj.matrix_parent_inverse = Matrix.Identity(4)

    actions, stance_errors = bake_all_actions(rig, mesh_obj)
    export_glb(rig, actions, OUT_GLB)
    verify_and_write_manifest(rig, mesh_obj, stance_errors, OUT_GLB)

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK_DIR / f"ironwood_{MOB}_source.blend"))
    if not no_captures:
        render_preview_captures(rig, mesh_obj, WORK_DIR)
    print("REEF_CRAB_DONE", OUT_GLB, OUT_JSON)


if __name__ == "__main__":
    main()
