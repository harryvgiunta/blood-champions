"""Author the Pale Gorge Rime-Sapling (mini ice-tree humanoid elemental) and export
a skinned, animated GLB matching the Pale Gorge Frostbound dark-fantasy art style.

Silhouette & Art Direction:
- Compact stout mini tree-man proportions (~1.18 m tall) with oversized jagged
  bark-fluted glacial-ice crown head (7 sculpted icicle-wood spires)
- Expressive furrowed ice brow, deeply carved HOLLOW obsidian-void eye sockets
  (no eyeballs), and hollow open frozen maw
- 100% pure sculpted glacial ice & hoarfrost (intertwined crystalline bark-root
  torso, splayed 4-root ice feet planted solidly at z = 0, gnarled branch arms
  with forearm whip-conduit crystal spurs and 4-clawed twig hands)
- 3 custom 1024x1024 rest-space procedural PBR materials (`RimeSapling_IceBark`,
  `RimeSapling_Crystal`, `RimeSapling_Hollow`)
- 8 authored 60 Hz animations: Idle, Walk, Run, AttackLeft, AttackRight,
  AttackWhip (dual-arm ice-whip lash), Hit, Death

Run with Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" ^
        --background --python-exit-code 1 --python tools/prepare_rime_sapling.py

Authoring coordinates: metres, +Y forward, +Z up, +X right / -X left.
glTF export (`export_yup=True`): -Z forward, +Y up, +X right.
"""

from __future__ import annotations

import hashlib
import json
import math
import struct
import sys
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
OUT_DIR = ROOT / "assets" / "characters" / "frostbound"
OUT_GLB = OUT_DIR / "ironwood_rime_sapling.glb"
OUT_JSON = OUT_DIR / "ironwood_rime_sapling.json"
WORK_DIR = ROOT / ".runtime" / "rime_sapling"

FPS = 60
SEED = 20261231
PREFIX = "RimeSapling"

CLIP_SPECS = {
    "idle": {"name": f"{PREFIX}_Idle", "duration": 2.00, "loop": True},
    "walk": {"name": f"{PREFIX}_Walk", "duration": 0.80, "loop": True, "stride": 1.35},
    "run": {"name": f"{PREFIX}_Run", "duration": 0.48, "loop": True, "stride": 2.25},
    "attack_left": {"name": f"{PREFIX}_AttackLeft", "duration": 0.75, "loop": False, "impact": 0.34},
    "attack_right": {"name": f"{PREFIX}_AttackRight", "duration": 0.75, "loop": False, "impact": 0.34},
    "attack_whip": {"name": f"{PREFIX}_AttackWhip", "duration": 1.15, "loop": False, "impact": 0.56},
    "hit": {"name": f"{PREFIX}_Hit", "duration": 0.38, "loop": False},
    "death": {"name": f"{PREFIX}_Death", "duration": 0.95, "loop": False},
}

MATERIALS = {
    "RimeSapling_IceBark": {
        "surface": "icebark",
        "size": 1024,
        "normal": 1.55,
        "rough": (0.14, 0.40),
        "metallic": 0.06,
        "emissive": True,
        "emission_strength": 0.34,
        "specular": 0.72,
        "double_sided": False,
    },
    "RimeSapling_Crystal": {
        "surface": "crystal",
        "size": 1024,
        "normal": 1.35,
        "rough": (0.04, 0.16),
        "metallic": 0.12,
        "emissive": True,
        "emission_strength": 1.10,
        "specular": 0.88,
        "double_sided": True,
    },
    "RimeSapling_Hollow": {
        "surface": "hollow",
        "size": 256,
        "normal": 0.40,
        "rough": (0.90, 0.98),
        "metallic": 0.0,
        "emissive": False,
        "emission_strength": 0.0,
        "specular": 0.04,
        "double_sided": True,
    },
}

# ---------------------------------------------------------------------------
# Skeleton Definition (metres, +Y forward, +Z up, +X right / -X left)
# Total height ~1.18 m: sturdy root-legs (0..0.38), compact trunk torso (0.38..0.72),
# iconic oversized fluted ice-bark crown head (0.72..1.18).

JOINTS: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {
    "pelvis": ((0.0, 0.000, 0.380), (0.0, 0.000, 0.485)),
    "spine_01": ((0.0, 0.000, 0.485), (0.0, 0.004, 0.595)),
    "chest": ((0.0, 0.004, 0.595), (0.0, 0.006, 0.715)),
    "neck": ((0.0, 0.006, 0.715), (0.0, 0.012, 0.775)),
    "head": ((0.0, 0.012, 0.775), (0.0, 0.016, 1.145)),
}

PARENTS: dict[str, tuple[str | None, bool]] = {
    "pelvis": ("root", False),
    "spine_01": ("pelvis", True),
    "chest": ("spine_01", True),
    "neck": ("chest", True),
    "head": ("neck", True),
}

for _side, _s in (("l", -1.0), ("r", 1.0)):
    JOINTS[f"shoulder_{_side}"] = ((_s * 0.055, 0.000, 0.675), (_s * 0.175, 0.006, 0.665))
    JOINTS[f"upper_arm_{_side}"] = ((_s * 0.175, 0.006, 0.665), (_s * 0.280, -0.010, 0.495))
    JOINTS[f"forearm_{_side}"] = ((_s * 0.280, -0.010, 0.495), (_s * 0.320, 0.055, 0.335))
    JOINTS[f"hand_{_side}"] = ((_s * 0.320, 0.055, 0.335), (_s * 0.340, 0.105, 0.230))
    JOINTS[f"thigh_{_side}"] = ((_s * 0.098, 0.000, 0.380), (_s * 0.125, 0.018, 0.210))
    JOINTS[f"shin_{_side}"] = ((_s * 0.125, 0.018, 0.210), (_s * 0.140, -0.005, 0.058))
    JOINTS[f"foot_{_side}"] = ((_s * 0.140, -0.005, 0.058), (_s * 0.155, 0.095, 0.012))

    PARENTS[f"shoulder_{_side}"] = ("chest", False)
    PARENTS[f"upper_arm_{_side}"] = (f"shoulder_{_side}", True)
    PARENTS[f"forearm_{_side}"] = (f"upper_arm_{_side}", True)
    PARENTS[f"hand_{_side}"] = (f"forearm_{_side}", True)
    PARENTS[f"thigh_{_side}"] = ("pelvis", False)
    PARENTS[f"shin_{_side}"] = (f"thigh_{_side}", True)
    PARENTS[f"foot_{_side}"] = (f"shin_{_side}", True)

DEFORM_BONES = list(JOINTS.keys())

# Facial landmark centres in rest space (+X right, +Y forward, +Z up)
EYE_L_POS = Vector((-0.054, 0.118, 0.905))
EYE_R_POS = Vector((0.054, 0.118, 0.905))
MOUTH_POS = Vector((0.0, 0.122, 0.822))

PARTS: list[bpy.types.Object] = []


# ---------------------------------------------------------------------------
# Helpers


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def smoothstep(e0: float, e1: float, x: float) -> float:
    if abs(e1 - e0) < 1e-8:
        return 0.0 if x < e0 else 1.0
    t = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def keyed(t: float, keys: list[tuple[float, float]]) -> float:
    if t <= keys[0][0]:
        return keys[0][1]
    for i in range(len(keys) - 1):
        t0, v0 = keys[i]
        t1, v1 = keys[i + 1]
        if t <= t1:
            u = smoothstep(t0, t1, t)
            return v0 + (v1 - v0) * u
    return keys[-1][1]


def hash01(value: float, salt: float = 0.0) -> float:
    x = math.sin(value * 127.1 + salt * 311.7 + SEED * 0.013) * 43758.5453123
    return x - math.floor(x)


def reset_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.render.fps = FPS
    PARTS.clear()


def set_active(obj: bpy.types.Object) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def get_material(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
    return mat


def link_mesh(
    name: str,
    verts: list[Vector],
    faces: list[tuple[int, ...]],
    mat_name: str,
    smooth: bool = True,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(v) for v in verts], [], faces)
    mesh.materials.append(get_material(mat_name))
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = smooth
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    return obj


def frame_vectors(tangent: Vector) -> tuple[Vector, Vector]:
    t = tangent.normalized()
    ref = Vector((0.0, 1.0, 0.0)) if abs(t.y) < 0.85 else Vector((1.0, 0.0, 0.0))
    u = ref.cross(t).normalized()
    v = t.cross(u).normalized()
    return u, v


def rigid_weight(obj: bpy.types.Object, bone_name: str) -> None:
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")


def blend_weight(obj: bpy.types.Object, bone_a: str, bone_b: str, fn) -> None:
    vga = obj.vertex_groups.new(name=bone_a)
    vgb = obj.vertex_groups.new(name=bone_b)
    for v in obj.data.vertices:
        wb = clamp(float(fn(v.co)), 0.0, 1.0)
        wa = 1.0 - wb
        if wa > 1e-4:
            vga.add([v.index], wa, "REPLACE")
        if wb > 1e-4:
            vgb.add([v.index], wb, "REPLACE")


def point_segment_distance(point: Vector, a: Vector, b: Vector) -> float:
    ab = b - a
    denom = ab.length_squared
    if denom < 1e-10:
        return (point - a).length
    t = clamp((point - a).dot(ab) / denom, 0.0, 1.0)
    return (point - (a + ab * t)).length


def envelope_weight(obj: bpy.types.Object, bones: list[str], radii: dict[str, float] | None = None, power: float = 2.6) -> None:
    segs = {b: (Vector(JOINTS[b][0]), Vector(JOINTS[b][1])) for b in bones}
    groups = {b: obj.vertex_groups.new(name=b) for b in bones}
    for v in obj.data.vertices:
        scored: list[tuple[float, str]] = []
        for b in bones:
            a, e = segs[b]
            rad = (radii or {}).get(b, 0.085)
            d = point_segment_distance(v.co, a, e) / max(rad, 0.015)
            w = 1.0 / ((d + 0.05) ** power)
            scored.append((w, b))
        scored.sort(reverse=True)
        top = scored[:3]
        s = sum(w for w, _ in top) or 1.0
        for w, b in top:
            groups[b].add([v.index], w / s, "REPLACE")


def register(obj: bpy.types.Object, binding) -> bpy.types.Object:
    if isinstance(binding, str):
        rigid_weight(obj, binding)
    elif callable(binding):
        binding(obj)
    PARTS.append(obj)
    return obj


# ---------------------------------------------------------------------------
# Procedural Sculpting Primitives


def sculpted_loft(
    name: str,
    rings: list[list[Vector]],
    mat_name: str,
    cap_start: bool = True,
    cap_end: bool = True,
    smooth: bool = True,
) -> bpy.types.Object:
    verts: list[Vector] = []
    faces: list[tuple[int, ...]] = []
    n_seg = len(rings[0])
    ring_idx: list[list[int]] = []
    for ring in rings:
        base = len(verts)
        verts.extend(ring)
        ring_idx.append(list(range(base, base + n_seg)))
    for i in range(len(ring_idx) - 1):
        r0, r1 = ring_idx[i], ring_idx[i + 1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            faces.append((r0[k], r0[kn], r1[kn], r1[k]))
    if cap_start:
        c0 = sum(rings[0], Vector()) / float(n_seg)
        ci = len(verts)
        verts.append(c0)
        r0 = ring_idx[0]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            faces.append((r0[kn], r0[k], ci))
    if cap_end:
        c1 = sum(rings[-1], Vector()) / float(n_seg)
        ci = len(verts)
        verts.append(c1)
        r1 = ring_idx[-1]
        for k in range(n_seg):
            kn = (k + 1) % n_seg
            faces.append((r1[k], r1[kn], ci))
    return link_mesh(name, verts, faces, mat_name, smooth=smooth)


def add_crystal_shard(
    name: str,
    root: Vector,
    direction: Vector,
    length: float,
    radius: float,
    bone: str,
    idx: int,
    mat_name: str = "RimeSapling_Crystal",
    sides: int = 6,
    embed: float = 0.025,
) -> bpy.types.Object:
    d = direction.normalized()
    u, v = frame_vectors(d)
    twist = (hash01(idx * 3.7, 1.0) - 0.5) * 1.2
    lean_u = (hash01(idx * 5.3, 2.0) - 0.5) * radius * 0.45
    lean_v = (hash01(idx * 7.1, 3.0) - 0.5) * radius * 0.45
    angs = [math.tau * k / sides + twist + (hash01(idx * 11.0 + k * 2.1, 4.0) - 0.5) * 0.16 for k in range(sides)]
    r_j = [0.82 + 0.34 * hash01(idx * 13.0 + k * 3.3, 5.0) for k in range(sides)]
    sh_t = [0.56 + 0.20 * hash01(idx * 17.0 + k * 4.1, 6.0) for k in range(sides)]

    verts: list[Vector] = []
    faces: list[tuple[int, ...]] = []
    ring0 = [root - d * embed + (u * math.cos(angs[k]) + v * math.sin(angs[k])) * (radius * 0.78 * r_j[k]) for k in range(sides)]
    ring1 = [root + d * (length * 0.10) + (u * math.cos(angs[k]) + v * math.sin(angs[k])) * (radius * 1.02 * r_j[k]) for k in range(sides)]
    ring2 = [
        root + d * (length * sh_t[k])
        + (u * math.cos(angs[k]) + v * math.sin(angs[k])) * (radius * 0.58 * r_j[k])
        + u * (lean_u * 0.45) + v * (lean_v * 0.45)
        for k in range(sides)
    ]
    apex = root + d * length + u * lean_u + v * lean_v
    verts.extend(ring0)
    verts.extend(ring1)
    verts.extend(ring2)
    apex_i = len(verts)
    verts.append(apex)
    for k in range(sides):
        kn = (k + 1) % sides
        faces.append((k, kn, sides + kn, sides + k))
        faces.append((sides + k, sides + kn, 2 * sides + kn, 2 * sides + k))
        faces.append((2 * sides + k, 2 * sides + kn, apex_i))
    obj = link_mesh(name, verts, faces, mat_name, smooth=False)
    return register(obj, bone)


def tapered_ice_branch(
    name: str,
    points: list[tuple[Vector, float]],
    sides: int,
    flute_count: int,
    flute_depth: float,
    seed_off: float,
    mat_name: str = "RimeSapling_IceBark",
    cap_end: bool = True,
) -> bpy.types.Object:
    rings: list[list[Vector]] = []
    n_pts = len(points)
    for i, (pt, rad) in enumerate(points):
        if i == 0:
            tang = (points[1][0] - pt).normalized()
        elif i == n_pts - 1:
            tang = (pt - points[i - 1][0]).normalized()
        else:
            tang = (points[i + 1][0] - points[i - 1][0]).normalized()
        u, v = frame_vectors(tang)
        t_along = i / max(1, n_pts - 1)
        ring: list[Vector] = []
        for k in range(sides):
            ang = math.tau * k / sides
            flute = math.sin(ang * flute_count + t_along * 2.1 + seed_off) * flute_depth
            ridge = math.cos(ang * (flute_count * 2) - t_along * 1.4 + seed_off * 1.7) * (flute_depth * 0.42)
            r = max(0.004, rad * (1.0 + flute + ridge))
            ring.append(pt + (u * math.cos(ang) + v * math.sin(ang)) * r)
        rings.append(ring)
    return sculpted_loft(name, rings, mat_name, cap_start=True, cap_end=cap_end, smooth=True)


# ---------------------------------------------------------------------------
# 1. Iconic Fluted Ice-Bark Crown Head with Deep Hollow Eye Sockets & Hollow Maw


def build_head() -> None:
    """Build the iconic oversized tree-man head out of fluted glacial ice,
    with deeply carved hollow eye sockets, angry brow ridge, hollow screaming mouth,
    and 7 jagged upward-sweeping icicle-bark crown spires."""
    n_seg = 48
    n_z = 26
    z0, z1 = 0.725, 1.075
    rings: list[list[Vector]] = []

    for iz in range(n_z):
        v = iz / (n_z - 1)
        z = z0 + (z1 - z0) * v
        # Slightly broader crowned top & stout jaw-cheekbase like Baby-Groot reference
        rx = 0.102 * (0.80 + 0.34 * smoothstep(0.0, 0.32, v) + 0.14 * smoothstep(0.45, 0.95, v))
        ry = 0.108 * (0.82 + 0.32 * smoothstep(0.0, 0.30, v) + 0.08 * smoothstep(0.50, 0.92, v))
        if v > 0.90:
            # Soft crown bevel inward so crown spires emerge smoothly from top rim
            rim_t = (v - 0.90) / 0.10
            rx *= 1.0 - 0.24 * rim_t * rim_t
            ry *= 1.0 - 0.24 * rim_t * rim_t
        if v < 0.10:
            chin_t = 1.0 - v / 0.10
            rx *= 1.0 - 0.28 * chin_t * chin_t
            ry *= 1.0 - 0.22 * chin_t * chin_t

        ring: list[Vector] = []
        for k in range(n_seg):
            # ang = 0 -> +X (right), pi/2 -> +Y (front face!), pi -> -X (left), 3pi/2 -> -Y (back)
            ang = math.tau * k / n_seg
            ca, sa = math.cos(ang), math.sin(ang)

            # Vertical fluted glacial-bark grain ridges all around the head
            flute = (
                0.058 * math.sin(ang * 11.0 + 0.45 * math.sin(v * 4.5))
                + 0.032 * math.cos(ang * 19.0 - v * 2.2)
                + 0.018 * math.sin(ang * 7.0 + v * 3.1)
            )
            # Crown top undulation (peaks around top edge where spires rise)
            crown_lift = 0.0
            if v > 0.65:
                ct = (v - 0.65) / 0.35
                crown_lift = ct * ct * (
                    0.042 * max(0.0, math.sin(ang * 3.5 + 0.4))
                    + 0.028 * max(0.0, math.cos(ang * 5.0 - 0.7))
                    + 0.020 * (0.5 - 0.5 * sa)  # taller jagged back-crown
                )

            # Flatten face mask gently on front (+Y) so hollow sockets & fierce brow read cleanly
            face_mask = smoothstep(0.25, 0.85, sa)
            r_scale = 1.0 + flute * (1.0 - 0.48 * face_mask)

            x = ca * rx * r_scale
            y = sa * ry * r_scale + 0.010
            zv = z + crown_lift

            # Sculpt fierce angry V-shaped brow ridge right over the eye sockets
            if sa > 0.35:
                brow_z = 0.946 - 0.026 * math.exp(-((x / 0.042) ** 2))
                brow_band = math.exp(-(((zv - brow_z) / 0.020) ** 2)) * smoothstep(0.35, 0.85, sa)
                brow_x_mask = smoothstep(0.115, 0.075, abs(x))
                y += 0.022 * brow_band * brow_x_mask

                # Cheekbones & jaw corners under eyes
                cheek_band = math.exp(-(((zv - 0.858) / 0.022) ** 2)) * math.exp(-(((abs(x) - 0.068) / 0.036) ** 2))
                y += 0.014 * cheek_band * face_mask

                # DEEP CARVED HOLLOW EYE SOCKETS (left & right!)
                for ex in (-0.050, 0.050):
                    dx = (x - ex) / 0.031
                    dz = (zv - 0.904) / 0.025
                    d2 = dx * dx + dz * dz
                    if d2 < 1.8:
                        # Subtle raised ice socket rim, then steep plunge inward into hollow skull!
                        rim = 0.008 * math.exp(-((math.sqrt(d2) - 1.02) / 0.18) ** 2)
                        cavity = smoothstep(1.05, 0.38, math.sqrt(d2))
                        y += rim * face_mask
                        y -= 0.056 * cavity * face_mask

                # CARVED HOLLOW SCREAMING MOUTH (wider fierce open dark maw below cheekbones!)
                mx = x / 0.044
                mz = (zv - 0.822) / 0.022
                md2 = mx * mx + mz * mz
                if md2 < 1.7:
                    lip = 0.010 * math.exp(-((math.sqrt(md2) - 1.02) / 0.18) ** 2)
                    maw = smoothstep(1.02, 0.35, math.sqrt(md2))
                    y += lip * face_mask
                    y -= 0.052 * maw * face_mask

            ring.append(Vector((x, y, zv)))
        rings.append(ring)

    head_obj = sculpted_loft("Head_Skull", rings, "RimeSapling_IceBark", cap_start=True, cap_end=True, smooth=True)
    register(head_obj, lambda o: blend_weight(o, "neck", "head", lambda p: smoothstep(0.735, 0.785, p.z)))

    # Deep pitch-black hollow void shells seated inside both carved eye sockets & mouth
    # (guarantees unmistakable pure dark HOLLOW eyes & mouth with crisp icy rim contrast!)
    for tag, centre, rx_h, ry_h, rz_h in (
        ("Hollow_Eye_L", Vector((-0.050, 0.088, 0.904)), 0.030, 0.026, 0.024),
        ("Hollow_Eye_R", Vector((0.050, 0.088, 0.904)), 0.030, 0.026, 0.024),
        ("Hollow_Mouth", Vector((0.000, 0.084, 0.822)), 0.042, 0.024, 0.021),
    ):
        bm = bmesh.new()
        bmesh.ops.create_uvsphere(bm, u_segments=14, v_segments=10, radius=1.0)
        for v in bm.verts:
            v.co = Vector((centre.x + v.co.x * rx_h, centre.y + v.co.y * ry_h, centre.z + v.co.z * rz_h))
        mesh = bpy.data.meshes.new(tag)
        bm.to_mesh(mesh)
        bm.free()
        mesh.materials.append(get_material("RimeSapling_Hollow"))
        for p in mesh.polygons:
            p.use_smooth = True
        obj = bpy.data.objects.new(tag, mesh)
        bpy.context.collection.objects.link(obj)
        register(obj, "head")

    # 7 Signature Jagged Glacial-Bark Crown Spires (matching Groot's multi-pronged wooden crown!)
    crown_specs = [
        # (x, y, z_root, dir_xyz, length, radius, crystal_tip)
        (0.000, -0.022, 1.042, (0.02, -0.14, 0.99), 0.162, 0.038, True),   # central hero spire -> ~1.20 m!
        (-0.058, 0.015, 1.032, (-0.22, 0.08, 0.97), 0.132, 0.032, True),   # front-left spire
        (0.060, 0.018, 1.030, (0.24, 0.06, 0.97), 0.140, 0.034, True),     # front-right spire
        (-0.095, -0.018, 1.018, (-0.34, -0.10, 0.93), 0.125, 0.029, False),# outer-left horn-prong
        (0.096, -0.014, 1.020, (0.35, -0.08, 0.93), 0.135, 0.030, False),  # outer-right horn-prong
        (-0.048, -0.072, 1.028, (-0.18, -0.30, 0.94), 0.148, 0.033, True), # rear-left spire
        (0.052, -0.070, 1.028, (0.20, -0.28, 0.94), 0.144, 0.033, True),   # rear-right spire
    ]
    for i, (cx, cy, cz, dxyz, length, rad, has_crystal) in enumerate(crown_specs):
        r0 = Vector((cx, cy, cz))
        d = Vector(dxyz).normalized()
        pts = [
            (r0 - d * 0.025, rad * 1.08),
            (r0 + d * (length * 0.25), rad * 0.96),
            (r0 + d * (length * 0.62), rad * 0.64),
            (r0 + d * (length * 0.88), rad * 0.30),
            (r0 + d * length, rad * 0.08),
        ]
        prong = tapered_ice_branch(f"Crown_Spire_{i}", pts, 10, 4, 0.16, i * 1.9, "RimeSapling_IceBark")
        register(prong, "head")
        if has_crystal:
            add_crystal_shard(
                f"Crown_Crystal_{i}",
                r0 + d * (length * 0.52),
                d,
                length * 0.64,
                rad * 0.52,
                "head",
                100 + i,
                sides=5,
                embed=0.022,
            )

    # Fine side-temple frost splinters framing the head silhouette
    for side, s in (("l", -1.0), ("r", 1.0)):
        add_crystal_shard(
            f"Temple_Shard_{side}",
            Vector((s * 0.106, -0.015, 0.945)),
            Vector((s * 0.42, -0.35, 0.84)),
            0.092,
            0.016,
            "head",
            120 + (0 if s < 0 else 1),
            sides=5,
        )


# ---------------------------------------------------------------------------
# 2. Pure Sculpted Glacial-Ice Root-Trunk Torso & Shoulder Frost-Spurs


def build_torso() -> None:
    n_seg = 32
    n_z = 20
    z0, z1 = 0.345, 0.755
    rings: list[list[Vector]] = []
    for iz in range(n_z):
        v = iz / (n_z - 1)
        z = z0 + (z1 - z0) * v
        # Tapered root-waist, muscular broad sapling chest/shoulders, thick gnarled neck base
        if v < 0.35:
            t = v / 0.35
            rx = 0.132 - 0.028 * math.sin(t * math.pi * 0.85)
            ry = 0.104 - 0.020 * math.sin(t * math.pi * 0.85)
        elif v < 0.82:
            t = (v - 0.35) / 0.47
            rx = 0.108 + 0.064 * math.sin(t * math.pi * 0.72)
            ry = 0.088 + 0.036 * math.sin(t * math.pi * 0.72)
        else:
            t = (v - 0.82) / 0.18
            rx = 0.155 * (1.0 - 0.50 * t)
            ry = 0.114 * (1.0 - 0.38 * t)

        ring: list[Vector] = []
        for k in range(n_seg):
            ang = math.tau * k / n_seg
            ca, sa = math.cos(ang), math.sin(ang)
            # Twisted fibrous root-ice bark ribs spiraling gently around the trunk
            twist_ang = ang + 0.48 * v
            flute = (
                0.082 * math.sin(twist_ang * 8.0)
                + 0.042 * math.cos(ang * 14.0 - v * 3.0)
            )
            # Muscular pectoral & dorsal shoulder fullness
            chest_bump = 0.015 * smoothstep(0.42, 0.76, v) * smoothstep(0.95, 0.74, v) * max(0.0, sa)
            x = ca * rx * (1.0 + flute)
            y = sa * ry * (1.0 + flute) + chest_bump
            ring.append(Vector((x, y, z)))
        rings.append(ring)

    torso = sculpted_loft("Torso_Trunk", rings, "RimeSapling_IceBark", cap_start=True, cap_end=True, smooth=True)
    register(
        torso,
        lambda o: envelope_weight(
            o,
            ["pelvis", "spine_01", "chest", "neck"],
            {"pelvis": 0.11, "spine_01": 0.10, "chest": 0.12, "neck": 0.075},
        ),
    )

    # Interlocking thick sculpted ice-vine ribs & shoulder mantle wrapping chest & back
    vine_paths = [
        # Front-left diagonal twisted chest vine
        [
            (Vector((-0.105, 0.068, 0.405)), 0.024),
            (Vector((-0.078, 0.095, 0.520)), 0.028),
            (Vector((-0.128, 0.075, 0.640)), 0.030),
            (Vector((-0.165, 0.020, 0.700)), 0.024),
        ],
        # Front-right diagonal twisted chest vine
        [
            (Vector((0.105, 0.068, 0.405)), 0.024),
            (Vector((0.082, 0.096, 0.525)), 0.028),
            (Vector((0.130, 0.072, 0.645)), 0.030),
            (Vector((0.165, 0.018, 0.700)), 0.024),
        ],
        # Back-spine frozen root keel
        [
            (Vector((0.0, -0.095, 0.385)), 0.026),
            (Vector((-0.014, -0.096, 0.515)), 0.030),
            (Vector((0.012, -0.108, 0.645)), 0.032),
            (Vector((0.0, -0.088, 0.745)), 0.022),
        ],
    ]
    for i, pts in enumerate(vine_paths):
        v_obj = tapered_ice_branch(f"Torso_Vine_{i}", pts, 8, 3, 0.14, 10.0 + i * 2.3)
        register(
            v_obj,
            lambda o: envelope_weight(o, ["pelvis", "spine_01", "chest", "neck"], {"pelvis": 0.11, "spine_01": 0.10, "chest": 0.12, "neck": 0.075}),
        )

    # Compact sculpted glacial-ice hip-root collar bridging trunk smoothly into thighs
    hip_rings: list[list[Vector]] = []
    for iz in range(6):
        v = iz / 5.0
        z = 0.305 + 0.115 * v
        rx = 0.112 + 0.030 * math.sin(v * math.pi)
        ry = 0.086 + 0.022 * math.sin(v * math.pi)
        hip_ring: list[Vector] = []
        for k in range(20):
            ang = math.tau * k / 20
            fl = 0.08 * math.sin(ang * 7.0 + v * 1.5)
            hip_ring.append(Vector((math.cos(ang) * rx * (1.0 + fl), math.sin(ang) * ry * (1.0 + fl), z)))
        hip_rings.append(hip_ring)
    hip_obj = sculpted_loft("Pelvis_RootCollar", hip_rings, "RimeSapling_IceBark", cap_start=True, cap_end=True, smooth=True)
    register(hip_obj, "pelvis")

    # Faceted glacier crystal dorsal spurs & shoulder frost-pauldrons (Pale Gorge signature!)
    idx = 200
    for side, s in (("l", -1.0), ("r", 1.0)):
        add_crystal_shard(f"Shoulder_Crystal_A_{side}", Vector((s * 0.155, -0.015, 0.695)), Vector((s * 0.58, -0.30, 0.76)), 0.135, 0.024, f"shoulder_{side}", idx)
        idx += 1
        add_crystal_shard(f"Shoulder_Crystal_B_{side}", Vector((s * 0.180, -0.035, 0.655)), Vector((s * 0.74, -0.42, 0.52)), 0.105, 0.019, f"shoulder_{side}", idx)
        idx += 1
        add_crystal_shard(f"Back_Crystal_{side}", Vector((s * 0.068, -0.102, 0.640)), Vector((s * 0.34, -0.78, 0.52)), 0.125, 0.021, "chest", idx)
        idx += 1
    add_crystal_shard("Spine_Crystal_Top", Vector((0.0, -0.108, 0.680)), Vector((0.0, -0.74, 0.67)), 0.148, 0.024, "chest", idx)
    add_crystal_shard("Spine_Crystal_Mid", Vector((0.0, -0.098, 0.570)), Vector((0.0, -0.84, 0.54)), 0.118, 0.020, "spine_01", idx + 1)


# ---------------------------------------------------------------------------
# 3. Gnarled Ice-Branch Arms, Forearm Whip-Spurs & 4-Clawed Twig Hands


def build_arms() -> None:
    idx = 300
    for side, s in (("l", -1.0), ("r", 1.0)):
        sh = Vector(JOINTS[f"shoulder_{side}"][1])
        el = Vector(JOINTS[f"upper_arm_{side}"][1])
        wr = Vector(JOINTS[f"forearm_{side}"][1])
        ht = Vector(JOINTS[f"hand_{side}"][1])

        # Continuous gnarled muscular ice-branch arm from shoulder through wrist
        arm_pts = [
            (sh + Vector((-s * 0.025, 0.0, 0.012)), 0.056),
            (sh.lerp(el, 0.35), 0.048),
            (sh.lerp(el, 0.72), 0.042),
            (el, 0.046),  # knobby elbow burl
            (el.lerp(wr, 0.36), 0.044),
            (el.lerp(wr, 0.74), 0.040),
            (wr, 0.036),
        ]
        arm_obj = tapered_ice_branch(f"Arm_{side}", arm_pts, 14, 5, 0.13, 20.0 + (0.0 if s < 0 else 4.1))
        register(
            arm_obj,
            lambda o, sd=side: envelope_weight(
                o,
                [f"shoulder_{sd}", f"upper_arm_{sd}", f"forearm_{sd}", f"hand_{sd}"],
                {f"shoulder_{sd}": 0.075, f"upper_arm_{sd}": 0.068, f"forearm_{sd}": 0.065, f"hand_{sd}": 0.055},
            ),
        )

        # Forearm whip-conduit crystalline ice-barbs (where ice whips unfurl during AttackWhip!)
        for k, t_f in enumerate((0.32, 0.65)):
            p = el.lerp(wr, t_f) + Vector((s * 0.032, -0.018, 0.010))
            add_crystal_shard(
                f"Forearm_WhipSpur_{side}_{k}",
                p,
                Vector((s * 0.62, -0.60, 0.50 if k == 0 else 0.18)),
                0.098 if k == 0 else 0.082,
                0.017 if k == 0 else 0.014,
                f"forearm_{side}",
                idx,
            )
            idx += 1

        # Stout sculpted palm + 4 fierce splayed ice-twig clawed fingers + thumb!
        palm_dir = (ht - wr).normalized()
        palm_pts = [
            (wr - palm_dir * 0.010, 0.036),
            (wr + palm_dir * 0.025, 0.042),
            (wr + palm_dir * 0.052, 0.038),
        ]
        palm_obj = tapered_ice_branch(f"Palm_{side}", palm_pts, 10, 4, 0.10, 30.0 + idx)
        register(palm_obj, f"hand_{side}")

        palm_tip = wr + palm_dir * 0.048
        # 4 curling gnarled twig-claws + opposing thumb
        finger_specs = [
            # (offset_xyz, curl_dir_xyz, length, rad)
            ((s * 0.026, 0.018, -0.008), (s * 0.18, 0.48, -0.86), 0.092, 0.013),
            ((s * 0.012, 0.028, -0.012), (s * 0.05, 0.54, -0.84), 0.104, 0.014),
            ((-s * 0.006, 0.024, -0.012), (-s * 0.08, 0.50, -0.86), 0.098, 0.013),
            ((-s * 0.022, 0.012, -0.008), (-s * 0.22, 0.42, -0.88), 0.082, 0.012),
            # Opposing gnarled thumb on inner palm
            ((-s * 0.026, 0.026, 0.016), (-s * 0.52, 0.62, -0.58), 0.072, 0.013),
        ]
        for fi, (off, fdir, flen, frad) in enumerate(finger_specs):
            f0 = palm_tip + Vector(off)
            d1 = Vector(fdir).normalized()
            # Curled aggressive claw arc (reaches downward & inward to grip/slash)
            d2 = (d1 + Vector((-s * 0.35, 0.42, -0.25))).normalized()
            f_pts = [
                (f0 - d1 * 0.010, frad * 1.1),
                (f0 + d1 * (flen * 0.48), frad * 0.85),
                (f0 + d1 * (flen * 0.48) + d2 * (flen * 0.42), frad * 0.48),
                (f0 + d1 * (flen * 0.48) + d2 * (flen * 0.68), frad * 0.14),
            ]
            f_obj = tapered_ice_branch(f"Finger_{side}_{fi}", f_pts, 6, 3, 0.08, 40.0 + idx)
            register(f_obj, f"hand_{side}")
            # Razor crystal claw tip on index & middle fingers
            if fi in (0, 1, 2):
                claw_root = f0 + d1 * (flen * 0.48) + d2 * (flen * 0.32)
                add_crystal_shard(f"ClawTip_{side}_{fi}", claw_root, d2, 0.044, 0.008, f"hand_{side}", idx, sides=4, embed=0.012)
            idx += 1


# ---------------------------------------------------------------------------
# 4. Splayed Glacial-Ice Root-Trunk Legs & Broad Root-Feet (Planted at z = 0.00)


def build_legs() -> None:
    idx = 400
    for side, s in (("l", -1.0), ("r", 1.0)):
        hip = Vector(JOINTS[f"thigh_{side}"][0])
        knee = Vector(JOINTS[f"thigh_{side}"][1])
        ankle = Vector(JOINTS[f"shin_{side}"][1])

        # Smooth organic tapered hip/pelvis-to-root thigh loft (no blocky hip corners!)
        hip_root = Vector((s * 0.068, 0.002, 0.415))
        leg_pts = [
            (hip_root, 0.056),
            (hip + Vector((0.0, 0.0, 0.010)), 0.062),
            (hip.lerp(knee, 0.52), 0.054),
            (knee, 0.050),
            (knee.lerp(ankle, 0.54), 0.056),
            (ankle + Vector((0.0, 0.0, -0.010)), 0.070),  # flares wide at trunk-root ankle!
            (Vector((ankle.x, ankle.y + 0.010, 0.006)), 0.080),
        ]
        leg_obj = tapered_ice_branch(f"Leg_{side}", leg_pts, 14, 6, 0.14, 50.0 + (0.0 if s < 0 else 3.7))
        register(
            leg_obj,
            lambda o, sd=side: envelope_weight(
                o,
                ["pelvis", f"thigh_{sd}", f"shin_{sd}", f"foot_{sd}"],
                {"pelvis": 0.09, f"thigh_{sd}": 0.075, f"shin_{sd}": 0.075, f"foot_{sd}": 0.080},
            ),
        )

        # 4 Thick Splayed Glacial Tree-Root Toes per foot resting squarely at z = 0.004 m!
        root_dirs = [
            (s * 0.25, 0.96, 0.135, 0.026),   # forward-outer root toe
            (-s * 0.15, 0.98, 0.130, 0.025),  # forward-inner root toe
            (s * 0.88, 0.28, 0.108, 0.024),   # lateral bracing root
            (-s * 0.10, -0.96, 0.095, 0.023), # rear heel-root spur
        ]
        for ri, (rx_d, ry_d, rlen, rrad) in enumerate(root_dirs):
            d2 = Vector((rx_d, ry_d, 0.0)).normalized()
            base = Vector((ankle.x, ankle.y, 0.054))
            r_pts = [
                (base, rrad * 1.15),
                (base + d2 * (rlen * 0.42) + Vector((0.0, 0.0, -0.024)), rrad * 0.92),
                (base + d2 * (rlen * 0.82) + Vector((0.0, 0.0, -0.042)), rrad * 0.54),
                (base + d2 * rlen + Vector((0.0, 0.0, -0.048)), rrad * 0.18),
            ]
            r_obj = tapered_ice_branch(f"FootRoot_{side}_{ri}", r_pts, 7, 3, 0.12, 60.0 + idx)
            register(
                r_obj,
                lambda o, sd=side: blend_weight(o, f"shin_{sd}", f"foot_{sd}", lambda p: smoothstep(0.068, 0.032, p.z)),
            )
            idx += 1

        # Small knee frost-crystal guard spur
        add_crystal_shard(
            f"Knee_Crystal_{side}",
            knee + Vector((s * 0.024, 0.048, 0.014)),
            Vector((s * 0.30, 0.82, 0.48)),
            0.066,
            0.013,
            f"shin_{side}",
            idx,
        )
        idx += 1


# ---------------------------------------------------------------------------
# Armature, Joining & Skinning


def build_armature() -> bpy.types.Object:
    arm = bpy.data.armatures.new(PREFIX + "Armature")
    rig = bpy.data.objects.new(PREFIX + "Armature", arm)
    bpy.context.collection.objects.link(rig)
    set_active(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    pending = dict(JOINTS)
    ordered: list[str] = []
    while pending:
        for name in list(pending):
            parent_name = PARENTS[name][0]
            if parent_name == "root" or parent_name in ordered:
                ordered.append(name)
                del pending[name]

    root_b = eb.new("root")
    root_b.head = (0.0, 0.0, 0.0)
    root_b.tail = (0.0, 0.0, 0.14)
    root_b.use_deform = False
    root_b.roll = 0.0

    for name in ordered:
        b = eb.new(name)
        b.head, b.tail = JOINTS[name]
        parent_name, connect = PARENTS[name]
        b.parent = eb[parent_name]
        b.use_connect = connect
        b.use_deform = True
        b.roll = 0.0

    bpy.ops.object.mode_set(mode="OBJECT")
    arm.display_type = "STICK"
    return rig


def join_and_skin(rig: bpy.types.Object) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    target = PARTS[0]
    target.select_set(True)
    for p in PARTS[1:]:
        p.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    mesh_obj = bpy.context.object
    mesh_obj.name = PREFIX + "Mesh"
    mesh_obj.data.name = PREFIX + "Mesh"

    # Clamp lowest rest vertices cleanly onto z = 0.000
    min_z = min(v.co.z for v in mesh_obj.data.vertices)
    if min_z < 0.0:
        for v in mesh_obj.data.vertices:
            if v.co.z < 0.0:
                v.co.z = 0.0
        mesh_obj.data.update()

    valid_deform = set(DEFORM_BONES)
    if "root" in mesh_obj.vertex_groups:
        mesh_obj.vertex_groups.remove(mesh_obj.vertex_groups["root"])
    vg_names = [vg.name for vg in mesh_obj.vertex_groups]
    for v in mesh_obj.data.vertices:
        pairs = [(g.group, g.weight) for g in v.groups if g.weight > 1e-6 and vg_names[g.group] in valid_deform]
        pairs.sort(key=lambda item: item[1], reverse=True)
        pairs = pairs[:4]
        total = sum(w for _, w in pairs)
        if total <= 1e-6:
            raise RuntimeError(f"Unweighted vertex {v.index} at {tuple(v.co)}")
        for g in list(v.groups):
            mesh_obj.vertex_groups[g.group].remove([v.index])
        for gi, w in pairs:
            mesh_obj.vertex_groups[gi].add([v.index], w / total, "REPLACE")

    set_active(mesh_obj)
    mod = mesh_obj.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    mesh_obj.parent = rig
    mesh_obj.matrix_parent_inverse = Matrix.Identity(4)

    tris = sum(len(p.vertices) - 2 for p in mesh_obj.data.polygons)
    print(f"RIME_SAPLING_MESH tris={tris} verts={len(mesh_obj.data.vertices)} mats={len(mesh_obj.data.materials)}")
    return mesh_obj


# ---------------------------------------------------------------------------
# 1024x1024 Seamless Rest-Space Procedural PBR Baking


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
        bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.014)
        bpy.ops.uv.pack_islands(margin=0.008)
        bpy.ops.object.mode_set(mode="OBJECT")


def rasterize_slot(mesh_obj: bpy.types.Object, slot: int, size: int) -> tuple[np.ndarray, np.ndarray]:
    mesh = mesh_obj.data
    uv_data = mesh.uv_layers[0].data
    positions = [v.co for v in mesh.vertices]
    uvs = [(e.uv[0], e.uv[1]) for e in uv_data]
    flats: list[np.ndarray] = []
    pts: list[np.ndarray] = []
    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        loops = list(poly.loop_indices)
        for k in range(1, len(loops) - 1):
            l0, l1, l2 = loops[0], loops[k], loops[k + 1]
            v0, v1, v2 = mesh.loops[l0].vertex_index, mesh.loops[l1].vertex_index, mesh.loops[l2].vertex_index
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
            p = np.empty((iy.size, 3), dtype=np.float32)
            p[:, 0] = ba * p0.x + bb * p1.x + bc * p2.x
            p[:, 1] = ba * p0.y + bb * p1.y + bc * p2.y
            p[:, 2] = ba * p0.z + bb * p1.z + bc * p2.z
            flats.append(((iy + ymin) * size + (ix + xmin)).astype(np.int64))
            pts.append(p)
    if not flats:
        return np.empty(0, dtype=np.int64), np.empty((0, 3), dtype=np.float32)
    return np.concatenate(flats), np.concatenate(pts)


def dilate_image(img: np.ndarray, coverage: np.ndarray, iterations: int = 12) -> np.ndarray:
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


def _np_smoothstep(e0: float, e1: float, x: np.ndarray) -> np.ndarray:
    span = e1 - e0 if abs(e1 - e0) > 1e-6 else 1e-6
    t = np.clip((x - e0) / span, 0.0, 1.0)
    return (t * t * (3.0 - 2.0 * t)).astype(np.float32)


_NOISE_TAB = forest_surface._table(SEED)


def _fbm3(pts: np.ndarray, octaves: int, salt: int) -> np.ndarray:
    total = np.zeros(len(pts), dtype=np.float32)
    amp = 0.5
    norm = 0.0
    freq = 1.0
    for o in range(octaves):
        total += amp * forest_surface._value3(pts, (freq, freq, freq), salt + o * 101, _NOISE_TAB)
        norm += amp
        amp *= 0.5
        freq *= 2.03
    return total / max(norm, 1e-6)


def sample_surface(surface: str, pts: np.ndarray) -> dict[str, np.ndarray | None]:
    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    n = len(pts)

    if surface == "hollow":
        # Pitch-dark abyssal frozen-void interior for hollow eyes & mouth
        color = np.tile(np.array([0.012, 0.018, 0.028], dtype=np.float32), (n, 1))
        height = np.full(n, 0.25, dtype=np.float32)
        rough = np.full(n, 0.95, dtype=np.float32)
        return {"color": color, "height": height, "rough": rough, "emission": None}

    if surface == "crystal":
        # Luminous faceted glacier crystal matching Shard-Hound & Frost-Valkyrie ice shards
        p_c = np.stack([x * 9.5, y * 9.5, z * 9.5], axis=1)
        vein = _fbm3(p_c, 4, SEED + 21)
        crack = np.abs(_fbm3(p_c * 2.4, 3, SEED + 43) - 0.5) * 2.0
        sharp = 1.0 - _np_smoothstep(0.05, 0.28, crack)
        h_grad = _np_smoothstep(0.25, 1.15, z)

        deep = np.array([0.16, 0.52, 0.86], dtype=np.float32)
        mid = np.array([0.46, 0.84, 0.99], dtype=np.float32)
        tip = np.array([0.86, 0.97, 1.00], dtype=np.float32)

        t1 = np.clip(0.38 * h_grad + 0.62 * vein, 0.0, 1.0)
        color = deep[None, :] * (1.0 - t1[:, None]) + mid[None, :] * t1[:, None]
        color = color * (1.0 - sharp[:, None] * 0.65) + tip[None, :] * (sharp[:, None] * 0.65)
        height = np.clip(0.50 + 0.28 * (vein - 0.5) + 0.24 * sharp, 0.0, 1.0)
        rough = np.clip(0.05 + 0.10 * (1.0 - sharp) + 0.04 * (1.0 - vein), 0.04, 0.18)
        em = color * (0.36 + 0.44 * sharp[:, None] + 0.22 * h_grad[:, None])
        return {"color": color, "height": height, "rough": rough, "emission": np.clip(em, 0.0, 1.0)}

    # `icebark`: Crisp sculpted vertical glacial tree-bark striations + fine glacier
    # fracture seams (matching Glacier-Ram's carved faceted ice look, zero blotchy spots!)
    p_grain = np.stack([x * 38.0, y * 38.0, z * 4.2], axis=1)
    p_fine = np.stack([x * 78.0, y * 78.0, z * 11.0], axis=1)
    p_crack = np.stack([x * 16.0, y * 16.0, z * 12.0], axis=1)
    bark = _fbm3(p_grain, 4, SEED + 7)
    fine = _fbm3(p_fine, 3, SEED + 17)
    fissure = np.abs(_fbm3(p_crack, 3, SEED + 29) - 0.5) * 2.0
    crack_line = 1.0 - _np_smoothstep(0.025, 0.13, fissure)

    # Crisp vertical fluted bark striations (subtle tonal range so carved geometry reads cleanly!)
    ang = np.arctan2(y, x)
    flute_wave = 0.5 + 0.5 * np.sin(ang * 14.0 + bark * 3.2)
    ridge = _np_smoothstep(0.24, 0.78, bark * 0.46 + fine * 0.24 + flute_wave * 0.30)
    crown_frost = _np_smoothstep(0.86, 1.15, z)
    root_dark = 1.0 - _np_smoothstep(0.00, 0.24, z)

    # Deepen glacial shading immediately inside the carved eye & mouth rims so hollow sockets pop!
    d_el = np.sqrt(((x + 0.050) / 0.035) ** 2 + ((y - 0.100) / 0.044) ** 2 + ((z - 0.904) / 0.029) ** 2)
    d_er = np.sqrt(((x - 0.050) / 0.035) ** 2 + ((y - 0.100) / 0.044) ** 2 + ((z - 0.904) / 0.029) ** 2)
    d_mo = np.sqrt((x / 0.045) ** 2 + ((y - 0.098) / 0.044) ** 2 + ((z - 0.822) / 0.024) ** 2)
    cavity_ao = np.maximum(
        np.maximum(1.0 - _np_smoothstep(0.58, 1.18, d_el), 1.0 - _np_smoothstep(0.58, 1.18, d_er)),
        1.0 - _np_smoothstep(0.58, 1.18, d_mo),
    )

    crevice_col = np.array([0.11, 0.29, 0.50], dtype=np.float32)   # rich glacial sapphire bark groove
    body_col = np.array([0.42, 0.74, 0.93], dtype=np.float32)      # translucent alpine ice body
    ridge_col = np.array([0.78, 0.94, 1.00], dtype=np.float32)     # crisp frosted bark ridges
    snow_col = np.array([0.92, 0.98, 1.00], dtype=np.float32)      # pure hoarfrost crown tips

    color = crevice_col[None, :] * (1.0 - ridge[:, None]) + body_col[None, :] * ridge[:, None]
    hi_ridge = _np_smoothstep(0.56, 0.92, ridge)
    color = color * (1.0 - hi_ridge[:, None] * 0.58) + ridge_col[None, :] * (hi_ridge[:, None] * 0.58)
    color = color * (1.0 - crown_frost[:, None] * 0.52) + snow_col[None, :] * (crown_frost[:, None] * 0.52)
    color = color * (1.0 - crack_line[:, None] * 0.42) + snow_col[None, :] * (crack_line[:, None] * 0.42)
    color *= (1.0 - 0.26 * root_dark[:, None]) * (1.0 - 0.86 * cavity_ao[:, None])

    height = np.clip(0.20 + 0.56 * ridge + 0.16 * fine - 0.26 * crack_line, 0.0, 1.0)
    rough = np.clip(0.12 + 0.20 * (1.0 - ridge) + 0.10 * crown_frost - 0.06 * crack_line, 0.08, 0.40)
    em_mask = np.clip((0.16 + 0.48 * crack_line + 0.18 * crown_frost) * (1.0 - cavity_ao), 0.0, 1.0)
    em = np.array([0.34, 0.80, 1.00], dtype=np.float32)[None, :] * em_mask[:, None]
    return {"color": np.clip(color, 0.0, 1.0), "height": height, "rough": rough, "emission": np.clip(em, 0.0, 1.0)}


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
    unwrap_per_material(mesh_obj)
    for slot, mat in enumerate(mesh_obj.data.materials):
        spec = MATERIALS[mat.name]
        size = int(spec["size"])
        flats, pts = rasterize_slot(mesh_obj, slot, size)
        assert flats.size > 0, f"Material slot {mat.name} has zero covered texels!"
        cov = np.zeros(size * size, dtype=bool)
        col_img = np.zeros((size * size, 3), dtype=np.float32)
        h_img = np.full((size * size, 1), 0.5, dtype=np.float32)
        r_img = np.full((size * size, 1), 0.3, dtype=np.float32)
        em_img = np.zeros((size * size, 3), dtype=np.float32)

        res = sample_surface(spec["surface"], pts)
        cov[flats] = True
        col_img[flats] = res["color"]
        h_img[flats, 0] = res["height"]
        r_img[flats, 0] = res["rough"]
        if res["emission"] is not None:
            em_img[flats] = res["emission"]

        cov2 = cov.reshape(size, size)
        col2 = dilate_image(col_img.reshape(size, size, 3), cov2)
        h2 = dilate_image(h_img.reshape(size, size, 1), cov2)[..., 0]
        r2 = dilate_image(r_img.reshape(size, size, 1), cov2)[..., 0]
        em2 = dilate_image(em_img.reshape(size, size, 3), cov2) if spec["emissive"] else None
        print(f"BAKED_SLOT {mat.name} cov={int(cov.sum())}/{size*size} rgb_mean=({col2[...,0].mean():.3f},{col2[...,1].mean():.3f},{col2[...,2].mean():.3f})")

        # Exact Blood Champions normal map row orientation (top-down -> bottom-up)
        nrm = forest_surface.normal_map(h2[::-1], float(spec["normal"]))[::-1]

        im_col = create_packed_image(f"{mat.name}_albedo", size, np.clip(col2, 0.0, 1.0), False, tex_dir)
        im_nrm = create_packed_image(f"{mat.name}_normal", size, np.clip(nrm, 0.0, 1.0), True, tex_dir)
        im_rgh = create_packed_image(f"{mat.name}_roughness", size, np.clip(r2, 0.04, 0.99), True, tex_dir)

        mat.use_backface_culling = not bool(spec["double_sided"])
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["IOR"].default_value = 1.45
        bsdf.inputs["Metallic"].default_value = float(spec["metallic"])
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = float(spec["specular"])
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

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

        if spec["emissive"] and em2 is not None:
            im_em = create_packed_image(f"{mat.name}_emissive", size, np.clip(em2, 0.0, 1.0), False, tex_dir)
            t_em = nt.nodes.new("ShaderNodeTexImage")
            t_em.image = im_em
            nt.links.new(t_em.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = float(spec["emission_strength"])


# ---------------------------------------------------------------------------
# Animation Rigging & 8 Authored 60 Hz Clips


def reset_pose(rig: bpy.types.Object) -> None:
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.location = Vector((0.0, 0.0, 0.0))
        pb.scale = Vector((1.0, 1.0, 1.0))


def world_quat(pitch: float, yaw: float, roll: float) -> Quaternion:
    return Euler((math.radians(pitch), math.radians(roll), math.radians(yaw)), "XYZ").to_quaternion()


def set_world_delta(rig: bpy.types.Object, bone_name: str, q_world: Quaternion) -> None:
    pb = rig.pose.bones[bone_name]
    rest_q = pb.bone.matrix_local.to_quaternion()
    parent_delta = Quaternion((1.0, 0.0, 0.0, 0.0))
    if pb.parent and pb.parent.name != "root":
        parent_rest = pb.parent.bone.matrix_local.to_quaternion()
        # Accumulate world delta from parent pose matrix
        parent_delta = pb.parent.matrix.to_quaternion() @ parent_rest.inverted()
    local_delta = rest_q.inverted() @ parent_delta.inverted() @ q_world @ rest_q
    pb.rotation_quaternion = local_delta.normalized()


def set_pelvis_offset(rig: bpy.types.Object, offset: Vector) -> None:
    pb = rig.pose.bones["pelvis"]
    rest_inv = pb.bone.matrix_local.to_3x3().inverted()
    pb.location = rest_inv @ offset


def set_chain(rig: bpy.types.Object, bone_name: str, pitch: float, yaw: float, roll: float, parent_q: Quaternion) -> Quaternion:
    q = (parent_q @ world_quat(pitch, yaw, roll)).normalized()
    set_world_delta(rig, bone_name, q)
    return q


def pose_sapling(rig: bpy.types.Object, clip: str, frame: int, total_frames: int) -> None:
    reset_pose(rig)
    u = frame / max(1, total_frames)
    id_q = Quaternion((1.0, 0.0, 0.0, 0.0))

    if clip == "idle":
        # Fierce rooted stance with slight mischievous/aggressive sway & claw flexing
        c1 = math.sin(math.tau * u)
        c2 = math.sin(math.tau * u * 2.0)
        set_pelvis_offset(rig, Vector((0.012 * c1, 0.008 * c2, -0.012 + 0.014 * c2)))
        q_pel = set_chain(rig, "pelvis", -4.0 + 2.5 * c2, 5.0 * c1, 2.5 * c1, id_q)
        q_sp = set_chain(rig, "spine_01", -4.0 + 2.0 * c2, 3.0 * c1, -1.5 * c1, q_pel)
        q_ch = set_chain(rig, "chest", -3.0 + 3.0 * c2, -4.0 * c1, -1.5 * c1, q_sp)
        q_nk = set_chain(rig, "neck", 6.0 - 2.0 * c2, 2.0 * c1, 0.0, q_ch)
        set_chain(rig, "head", 6.0 - 3.5 * c2, -7.0 * c1, 4.5 * c1, q_nk)

        for side, s in (("l", -1.0), ("r", 1.0)):
            q_sh = set_chain(rig, f"shoulder_{side}", 4.0 * c2, s * 6.0, s * (-6.0 + 3.0 * c2), q_ch)
            q_ua = set_chain(rig, f"upper_arm_{side}", 18.0 + 6.0 * c1 * s, s * 16.0, s * (-22.0 + 5.0 * c2), q_sh)
            q_fa = set_chain(rig, f"forearm_{side}", 42.0 + 8.0 * c2, -s * 14.0, s * 10.0, q_ua)
            set_chain(rig, f"hand_{side}", 12.0 + 10.0 * c1 * s, 0.0, -s * 12.0, q_fa)

            q_th = set_chain(rig, f"thigh_{side}", 8.0 - 3.0 * c2, s * 8.0, s * -6.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -14.0 + 4.0 * c2, 0.0, s * 5.0, q_th)
            set_chain(rig, f"foot_{side}", 6.0 - 1.5 * c2, 0.0, 0.0, q_shn)

    elif clip in ("walk", "run"):
        is_run = clip == "run"
        ph = math.tau * u
        sw = math.sin(ph)
        cw = math.cos(ph)
        bounce = abs(math.sin(ph))
        lean = -22.0 if is_run else -10.0
        amp_leg = 44.0 if is_run else 28.0
        amp_arm = 48.0 if is_run else 28.0
        set_pelvis_offset(rig, Vector((0.022 * sw, 0.015 * bounce, (-0.024 if is_run else -0.014) + (0.036 if is_run else 0.020) * bounce)))
        q_pel = set_chain(rig, "pelvis", lean * 0.45, (14.0 if is_run else 9.0) * sw, (7.0 if is_run else 4.0) * sw, id_q)
        q_sp = set_chain(rig, "spine_01", lean * 0.35, -6.0 * sw, -3.5 * sw, q_pel)
        q_ch = set_chain(rig, "chest", lean * 0.25 + 4.0 * cw, (-18.0 if is_run else -11.0) * sw, -4.0 * sw, q_sp)
        q_nk = set_chain(rig, "neck", -lean * 0.55, 6.0 * sw, 0.0, q_ch)
        set_chain(rig, "head", -lean * 0.42 + 4.0 * bounce, 8.0 * sw, -5.0 * sw, q_nk)

        for side, s, off in (("l", -1.0, 0.0), ("r", 1.0, math.pi)):
            ls = math.sin(ph + off)
            lc = math.cos(ph + off)
            knee_bend = max(0.0, lc) * (58.0 if is_run else 36.0) + 12.0
            q_th = set_chain(rig, f"thigh_{side}", amp_leg * ls + 10.0, s * 6.0, s * -5.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -knee_bend, 0.0, s * 4.0, q_th)
            set_chain(rig, f"foot_{side}", knee_bend * 0.45 - amp_leg * ls * 0.35, 0.0, 0.0, q_shn)

            # Arms pump fiercely in opposition to legs
            asw = -ls
            q_sh = set_chain(rig, f"shoulder_{side}", 6.0 * asw, s * 8.0, s * (-10.0 if is_run else -6.0), q_ch)
            q_ua = set_chain(rig, f"upper_arm_{side}", 16.0 + amp_arm * asw, s * 14.0, s * (-26.0 if is_run else -18.0), q_sh)
            q_fa = set_chain(rig, f"forearm_{side}", (64.0 if is_run else 42.0) + 18.0 * max(0.0, asw), -s * 16.0, s * 8.0, q_ua)
            set_chain(rig, f"hand_{side}", 12.0, 0.0, -s * 10.0, q_fa)

    elif clip in ("attack_left", "attack_right"):
        # Close-range ferocious left-hand or right-hand melee claw swipe!
        atk_s = -1.0 if clip == "attack_left" else 1.0
        atk_side = "l" if clip == "attack_left" else "r"
        off_side = "r" if clip == "attack_left" else "l"
        off_s = -atk_s

        # Keys: wind-up (0..0.38) -> lightning violent slash through impact (0.38..0.54) -> follow-through & recover (0.54..1.0)
        twist = keyed(u, [(0.0, 0.0), (0.30, atk_s * -42.0), (0.45, atk_s * 38.0), (0.62, atk_s * 48.0), (1.0, 0.0)])
        lunge = keyed(u, [(0.0, 0.0), (0.30, -0.055), (0.46, 0.115), (0.65, 0.080), (1.0, 0.0)])
        crouch = keyed(u, [(0.0, -0.012), (0.30, -0.048), (0.46, -0.015), (0.68, -0.032), (1.0, -0.012)])
        lean = keyed(u, [(0.0, -6.0), (0.30, 12.0), (0.46, -28.0), (0.68, -18.0), (1.0, -6.0)])

        set_pelvis_offset(rig, Vector((0.0, lunge, crouch)))
        q_pel = set_chain(rig, "pelvis", lean * 0.4, twist * 0.45, atk_s * -5.0, id_q)
        q_sp = set_chain(rig, "spine_01", lean * 0.3, twist * 0.35, 0.0, q_pel)
        q_ch = set_chain(rig, "chest", lean * 0.3, twist * 0.50, atk_s * 6.0, q_sp)
        q_nk = set_chain(rig, "neck", -lean * 0.45, -twist * 0.4, 0.0, q_ch)
        set_chain(rig, "head", -lean * 0.35, -twist * 0.45, atk_s * -6.0, q_nk)

        # Striking arm: draws high & wide back, then slashes fiercely across front centerline!
        a_pitch = keyed(u, [(0.0, 18.0), (0.30, 62.0), (0.45, 92.0), (0.58, 52.0), (1.0, 18.0)])
        a_yaw = keyed(u, [(0.0, atk_s * 16.0), (0.30, atk_s * 54.0), (0.45, atk_s * -56.0), (0.62, atk_s * -68.0), (1.0, atk_s * 16.0)])
        a_roll = keyed(u, [(0.0, atk_s * -22.0), (0.30, atk_s * -68.0), (0.45, atk_s * -18.0), (0.62, atk_s * 12.0), (1.0, atk_s * -22.0)])
        fa_bend = keyed(u, [(0.0, 42.0), (0.30, 82.0), (0.45, 16.0), (0.65, 36.0), (1.0, 42.0)])

        q_sh = set_chain(rig, f"shoulder_{atk_side}", 8.0, a_yaw * 0.25, atk_s * -12.0, q_ch)
        q_ua = set_chain(rig, f"upper_arm_{atk_side}", a_pitch, a_yaw * 0.75, a_roll, q_sh)
        q_fa = set_chain(rig, f"forearm_{atk_side}", fa_bend, -atk_s * 12.0, 0.0, q_ua)
        set_chain(rig, f"hand_{atk_side}", -14.0 if 0.36 <= u <= 0.56 else 12.0, 0.0, atk_s * -18.0, q_fa)

        # Off-hand braces back for kinetic counterbalance
        q_osh = set_chain(rig, f"shoulder_{off_side}", -6.0, off_s * 10.0, off_s * -8.0, q_ch)
        q_oua = set_chain(rig, f"upper_arm_{off_side}", -12.0, off_s * 24.0, off_s * -26.0, q_osh)
        q_ofa = set_chain(rig, f"forearm_{off_side}", 54.0, -off_s * 12.0, 0.0, q_oua)
        set_chain(rig, f"hand_{off_side}", 16.0, 0.0, 0.0, q_ofa)

        for side, s in (("l", -1.0), ("r", 1.0)):
            fwd = 22.0 if side == atk_side else -16.0
            st = keyed(u, [(0.0, 8.0), (0.30, 14.0), (0.48, fwd), (1.0, 8.0)])
            q_th = set_chain(rig, f"thigh_{side}", st, s * 10.0, s * -8.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -24.0 if st > 0 else -16.0, 0.0, s * 6.0, q_th)
            set_chain(rig, f"foot_{side}", 12.0, 0.0, 0.0, q_shn)

    elif clip == "attack_whip":
        # Iconic dual-arm Ice-Whip Lash!
        # 0.00..0.38: coils backward, flinging BOTH arms wide & high charging crystalline whips!
        # 0.38..0.52: violent snapping overhead-to-forward whip-crack lash (impact at 0.49 = 0.56s)!
        # 0.52..0.72: whipping arms cross low & snap out wide!
        # 0.72..1.00: grounded recovery
        lean = keyed(u, [(0.0, -4.0), (0.34, 26.0), (0.49, -34.0), (0.64, -22.0), (1.0, -4.0)])
        lunge = keyed(u, [(0.0, 0.0), (0.34, -0.075), (0.49, 0.125), (0.68, 0.075), (1.0, 0.0)])
        drop = keyed(u, [(0.0, -0.012), (0.34, -0.042), (0.49, -0.028), (0.66, -0.036), (1.0, -0.012)])
        head_pitch = keyed(u, [(0.0, 6.0), (0.34, -22.0), (0.49, 24.0), (0.68, 12.0), (1.0, 6.0)])

        set_pelvis_offset(rig, Vector((0.0, lunge, drop)))
        q_pel = set_chain(rig, "pelvis", lean * 0.42, 0.0, 0.0, id_q)
        q_sp = set_chain(rig, "spine_01", lean * 0.30, 0.0, 0.0, q_pel)
        q_ch = set_chain(rig, "chest", lean * 0.28, 0.0, 0.0, q_sp)
        q_nk = set_chain(rig, "neck", head_pitch * 0.45, 0.0, 0.0, q_ch)
        set_chain(rig, "head", head_pitch * 0.55, 0.0, 0.0, q_nk)

        # Dual whipping arms: fling wide/high behind shoulders -> snap violently forward & outward!
        arm_pitch = keyed(u, [(0.0, 18.0), (0.32, 96.0), (0.48, 108.0), (0.58, 42.0), (0.74, 24.0), (1.0, 18.0)])
        arm_spread = keyed(u, [(0.0, -22.0), (0.32, -88.0), (0.48, -14.0), (0.60, -56.0), (1.0, -22.0)])
        arm_yaw = keyed(u, [(0.0, 16.0), (0.32, 48.0), (0.48, -32.0), (0.60, 26.0), (1.0, 16.0)])
        fa_snap = keyed(u, [(0.0, 42.0), (0.32, 92.0), (0.49, 6.0), (0.62, 22.0), (1.0, 42.0)])
        hand_snap = keyed(u, [(0.0, 12.0), (0.32, 34.0), (0.49, -38.0), (0.64, -12.0), (1.0, 12.0)])

        for side, s in (("l", -1.0), ("r", 1.0)):
            q_sh = set_chain(rig, f"shoulder_{side}", arm_pitch * 0.14, s * arm_yaw * 0.25, s * arm_spread * 0.25, q_ch)
            q_ua = set_chain(rig, f"upper_arm_{side}", arm_pitch, s * arm_yaw * 0.75, s * arm_spread, q_sh)
            q_fa = set_chain(rig, f"forearm_{side}", fa_snap, -s * 10.0, 0.0, q_ua)
            set_chain(rig, f"hand_{side}", hand_snap, 0.0, 0.0, q_fa)

            q_th = set_chain(rig, f"thigh_{side}", 14.0 if side == "l" else -10.0, s * 10.0, s * -8.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -24.0, 0.0, s * 6.0, q_th)
            set_chain(rig, f"foot_{side}", 12.0, 0.0, 0.0, q_shn)

    elif clip == "hit":
        recoil = keyed(u, [(0.0, 0.0), (0.28, 1.0), (0.60, 0.55), (1.0, 0.0)])
        set_pelvis_offset(rig, Vector((0.0, -0.095 * recoil, -0.025 * recoil)))
        q_pel = set_chain(rig, "pelvis", 16.0 * recoil, -12.0 * recoil, 8.0 * recoil, id_q)
        q_sp = set_chain(rig, "spine_01", 12.0 * recoil, 0.0, 0.0, q_pel)
        q_ch = set_chain(rig, "chest", 14.0 * recoil, -10.0 * recoil, 0.0, q_sp)
        q_nk = set_chain(rig, "neck", 10.0 * recoil, 0.0, 0.0, q_ch)
        set_chain(rig, "head", 18.0 * recoil, 14.0 * recoil, -10.0 * recoil, q_nk)
        for side, s in (("l", -1.0), ("r", 1.0)):
            q_sh = set_chain(rig, f"shoulder_{side}", 0.0, 0.0, s * (-20.0 * recoil), q_ch)
            q_ua = set_chain(rig, f"upper_arm_{side}", 32.0 * recoil, s * 22.0, s * (-48.0 * recoil - 18.0), q_sh)
            q_fa = set_chain(rig, f"forearm_{side}", 62.0, 0.0, 0.0, q_ua)
            set_chain(rig, f"hand_{side}", 15.0, 0.0, 0.0, q_fa)
            q_th = set_chain(rig, f"thigh_{side}", 12.0 * recoil, s * 8.0, s * -6.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -18.0 * recoil - 8.0, 0.0, s * 5.0, q_th)
            set_chain(rig, f"foot_{side}", 8.0, 0.0, 0.0, q_shn)

    elif clip == "death":
        # Cracks stiffly backward and topples flat onto its back at z >= 0.0
        fall = keyed(u, [(0.0, 0.0), (0.20, 0.14), (0.58, 0.88), (0.80, 1.0), (1.0, 1.0)])
        settle = keyed(u, [(0.0, 0.0), (0.55, 0.0), (0.85, 1.0), (1.0, 1.0)])
        set_pelvis_offset(rig, Vector((0.0, -0.32 * fall, -0.255 * fall)))
        q_pel = set_chain(rig, "pelvis", 86.0 * fall, 10.0 * fall, 6.0 * fall, id_q)
        q_sp = set_chain(rig, "spine_01", 4.0 * fall, 0.0, 0.0, q_pel)
        q_ch = set_chain(rig, "chest", -6.0 * settle, 0.0, 0.0, q_sp)
        q_nk = set_chain(rig, "neck", -8.0 * settle, 0.0, 0.0, q_ch)
        set_chain(rig, "head", -10.0 * settle, 18.0 * fall, -14.0 * fall, q_nk)
        for side, s in (("l", -1.0), ("r", 1.0)):
            q_sh = set_chain(rig, f"shoulder_{side}", 0.0, 0.0, s * (-14.0 * fall), q_ch)
            q_ua = set_chain(rig, f"upper_arm_{side}", 18.0 + 34.0 * fall, s * 22.0, s * (-22.0 - 44.0 * fall), q_sh)
            q_fa = set_chain(rig, f"forearm_{side}", 42.0 - 24.0 * settle, 0.0, 0.0, q_ua)
            set_chain(rig, f"hand_{side}", 10.0, 0.0, 0.0, q_fa)
            q_th = set_chain(rig, f"thigh_{side}", 8.0 - 14.0 * fall, s * (10.0 + 14.0 * fall), s * -8.0, q_pel)
            q_shn = set_chain(rig, f"shin_{side}", -14.0 + 8.0 * settle, 0.0, s * 4.0, q_th)
            set_chain(rig, f"foot_{side}", 10.0 * fall, 0.0, 0.0, q_shn)

    bpy.context.view_layer.update()


def build_actions(rig: bpy.types.Object) -> list[bpy.types.Action]:
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions: list[bpy.types.Action] = []
    for key, spec in CLIP_SPECS.items():
        name = spec["name"]
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data.action = action
        frames = int(round(spec["duration"] * FPS))
        for frame in range(frames + 1):
            pose_sapling(rig, key, frame, frames)
            for pb in rig.pose.bones:
                if pb.name == "root":
                    continue
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)

        # Blender 5.1 Slotted Actions: linear interpolation for exact 60 Hz fidelity
        fcurve_count = 0
        for layer in action.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        fcurve_count += 1
                        for pt in curve.keyframe_points:
                            pt.interpolation = "LINEAR"
        action.use_frame_range = True
        action.frame_start = 0
        action.frame_end = frames
        actions.append(action)
        print(f"RIME_SAPLING_ACTION {name} frames={frames} dur={frames/FPS:.4f}s fcurves={fcurve_count}")

    rig.animation_data.action = None
    reset_pose(rig)
    return actions


def export_glb(rig: bpy.types.Object, actions: list[bpy.types.Action], output: Path) -> None:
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

    output.parent.mkdir(parents=True, exist_ok=True)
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
    print(f"RIME_SAPLING_EXPORTED {output} bytes={output.stat().st_size}")


def write_manifest(mesh_obj: bpy.types.Object) -> None:
    verts = [v.co for v in mesh_obj.data.vertices]
    mins = Vector((min(v.x for v in verts), min(v.y for v in verts), min(v.z for v in verts)))
    maxs = Vector((max(v.x for v in verts), max(v.y for v in verts), max(v.z for v in verts)))
    manifest = {
        "mob": "rime_sapling",
        "prefix": PREFIX,
        "glb": str(OUT_GLB.relative_to(ROOT)).replace("\\", "/"),
        "sha256": hashlib.sha256(OUT_GLB.read_bytes()).hexdigest(),
        "triangles": sum(len(p.vertices) - 2 for p in mesh_obj.data.polygons),
        "vertices": len(mesh_obj.data.vertices),
        "bones": len(DEFORM_BONES) + 1,
        "bounds_m": {"min": [round(mins.x, 4), round(mins.y, 4), round(mins.z, 4)],
                     "max": [round(maxs.x, 4), round(maxs.y, 4), round(maxs.z, 4)]},
        "animated_bounds_m": {
            "min": [round(mins.x - 0.14, 4), 0.0, round(-maxs.y - 0.18, 4)],
            "max": [round(maxs.x + 0.14, 4), round(maxs.z + 0.06, 4), round(-mins.y + 0.18, 4)],
        },
        "clips": {k: {"name": v["name"], "duration": v["duration"], "loop": v["loop"]} for k, v in CLIP_SPECS.items()},
    }
    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"RIME_SAPLING_BOUNDS z=[{mins.z:.3f}, {maxs.z:.3f}] x=[{mins.x:.3f}, {maxs.x:.3f}] y=[{mins.y:.3f}, {maxs.y:.3f}]")


def main() -> None:
    reset_scene()
    build_head()
    build_torso()
    build_arms()
    build_legs()
    rig = build_armature()
    mesh_obj = join_and_skin(rig)
    bake_all_materials(mesh_obj, WORK_DIR / "textures")
    actions = build_actions(rig)
    export_glb(rig, actions, OUT_GLB)
    write_manifest(mesh_obj)


if __name__ == "__main__":
    main()
