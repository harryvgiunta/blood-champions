"""Author the Frost-Valkyrie (The Pale Gorge) and export skinned, animated GLB.

Dark-fantasy hovering armored spear-thrower:
- Sculpted blackened Nordic plate armor with tarnished silver filigree
- Winged horned Valkyrie helm with piercing cyan eyes & hovering ice-rune halo
- 3.45 m articulated sweeping wings of 52 individually sculpted crystalline ice
  feather-blades anchored into blackened-iron wing spars
- Billowing tattered midnight-indigo war-cloak with frosted hem
- Gleaming 2.75 m Glacial Ice-Lance on `lance_bone` (child of `hand_r`)
- 1024x1024 seamless rest-space procedural PBR maps per material slot
- 6 complete 60 Hz clips with exact loop closure and zero root drift

Run with Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" ^
        --background --python-exit-code 1 --python tools/prepare_frost_valkyrie.py

Authoring coordinates: metres, +Y forward, +Z up, +X right / -X left.
glTF export (`export_yup=True`): -Z forward, +Y up, +X right.
"""

from __future__ import annotations

import hashlib
import json
import math
import random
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
OUT_GLB = OUT_DIR / "ironwood_frost_valkyrie.glb"
OUT_JSON = OUT_DIR / "ironwood_frost_valkyrie.json"
WORK_DIR = ROOT / ".runtime" / "frost_valkyrie"

FPS = 60
SEED = 20261230
PREFIX = "FrostValkyrie"

# Clip specifications (60 Hz)
CLIP_SPECS = {
    "idle": {"duration": 2.00, "loop": True},
    "walk": {"duration": 1.00, "loop": True, "stride": 2.70},
    "run": {"duration": 0.72, "loop": True, "stride": 3.60},
    "attack": {"duration": 1.25, "loop": False, "impact": 0.62},
    "hit": {"duration": 0.42, "loop": False},
    "death": {"duration": 1.15, "loop": False},
}

# Material specs: 1024x1024 rest-space procedural PBR per slot
MATERIALS = {
    "FrostValkyrie_Armor": {
        "surface": "armor",
        "size": 1024,
        "normal": 1.35,
        "rough": (0.18, 0.44),
        "metallic_map": True,
        "emissive": False,
        "emission_strength": 0.0,
        "specular": 0.55,
        "double_sided": True,
    },
    "FrostValkyrie_Cloth": {
        "surface": "cloth",
        "size": 1024,
        "normal": 1.55,
        "rough": (0.72, 0.94),
        "metallic_map": False,
        "metallic": 0.0,
        "emissive": False,
        "emission_strength": 0.0,
        "specular": 0.26,
        "double_sided": True,
    },
    "FrostValkyrie_IceGlow": {
        "surface": "iceglow",
        "size": 1024,
        "normal": 1.45,
        "rough": (0.04, 0.18),
        "metallic_map": False,
        "metallic": 0.10,
        "emissive": True,
        "emission_strength": 1.35,
        "specular": 0.85,
        "double_sided": True,
    },
    "FrostValkyrie_EyeGlow": {
        "surface": "eyeglow",
        "size": 1024,
        "normal": 0.6,
        "rough": (0.04, 0.14),
        "metallic_map": False,
        "metallic": 0.0,
        "emissive": True,
        "emission_strength": 3.40,
        "specular": 0.65,
        "double_sided": True,
    },
}

# ---------------------------------------------------------------------------
# Skeleton Definition (metres, +Y forward, +Z up, +X right / -X left)
# Rest feet hover gracefully around z = 0.10..0.14 m so FlyingMob's
# flight_clearance() elevates her naturally above the glacier.

Z_LIFT = 0.032  # lifts rest sabaton tips cleanly into 0.10..0.12 m

LANCE_GRIP = Vector((0.315, 0.215, 1.255 + Z_LIFT))
LANCE_REST_DIR = Vector((-0.05, 0.88, 0.47)).normalized()

JOINTS: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {
    "pelvis": ((0.0, -0.010, 1.055 + Z_LIFT), (0.0, -0.005, 1.195 + Z_LIFT)),
    "spine_01": ((0.0, -0.005, 1.195 + Z_LIFT), (0.0, 0.005, 1.355 + Z_LIFT)),
    "spine_02": ((0.0, 0.005, 1.355 + Z_LIFT), (0.0, 0.012, 1.525 + Z_LIFT)),
    "chest": ((0.0, 0.012, 1.525 + Z_LIFT), (0.0, 0.010, 1.730 + Z_LIFT)),
    "neck_01": ((0.0, 0.010, 1.730 + Z_LIFT), (0.0, 0.018, 1.840 + Z_LIFT)),
    "head": ((0.0, 0.018, 1.840 + Z_LIFT), (0.0, 0.025, 2.090 + Z_LIFT)),
    # Cloak trailing behind upper back & hips
    "cloak_01": ((0.0, -0.105, 1.630 + Z_LIFT), (0.0, -0.225, 1.060 + Z_LIFT)),
    "cloak_02": ((0.0, -0.225, 1.060 + Z_LIFT), (0.0, -0.375, 0.400 + Z_LIFT)),
}

PARENTS: dict[str, tuple[str | None, bool]] = {
    "pelvis": ("root", False),
    "spine_01": ("pelvis", True),
    "spine_02": ("spine_01", True),
    "chest": ("spine_02", True),
    "neck_01": ("chest", False),
    "head": ("neck_01", True),
    "cloak_01": ("chest", False),
    "cloak_02": ("cloak_01", True),
}

for side, sx in (("l", -1.0), ("r", 1.0)):
    JOINTS.update(
        {
            f"clavicle_{side}": ((sx * 0.032, 0.010, 1.688 + Z_LIFT), (sx * 0.195, -0.008, 1.698 + Z_LIFT)),
            f"upper_arm_{side}": ((sx * 0.195, -0.008, 1.698 + Z_LIFT), (sx * 0.295, -0.032, 1.402 + Z_LIFT)),
            f"lower_arm_{side}": ((sx * 0.295, -0.032, 1.402 + Z_LIFT), (sx * 0.308, 0.165, 1.260 + Z_LIFT)),
            f"hand_{side}": ((sx * 0.308, 0.165, 1.260 + Z_LIFT), (sx * 0.318, 0.268, 1.245 + Z_LIFT)),
            f"thigh_{side}": ((sx * 0.108, -0.006, 1.068 + Z_LIFT), (sx * 0.116, 0.028, 0.625 + Z_LIFT)),
            f"shin_{side}": ((sx * 0.116, 0.028, 0.625 + Z_LIFT), (sx * 0.120, -0.045, 0.225 + Z_LIFT)),
            f"foot_{side}": ((sx * 0.120, -0.045, 0.225 + Z_LIFT), (sx * 0.126, 0.085, 0.118 + Z_LIFT)),
            # Dramatic sweeping winged Valkyrie arch (~3.45 m span with primary ice feathers)
            f"wing_01_{side}": ((sx * 0.100, -0.108, 1.620 + Z_LIFT), (sx * 0.575, -0.215, 1.945 + Z_LIFT)),
            f"wing_02_{side}": ((sx * 0.575, -0.215, 1.945 + Z_LIFT), (sx * 1.155, -0.265, 2.045 + Z_LIFT)),
            f"wing_03_{side}": ((sx * 1.155, -0.265, 2.045 + Z_LIFT), (sx * 1.625, -0.335, 1.725 + Z_LIFT)),
        }
    )
    PARENTS.update(
        {
            f"clavicle_{side}": ("chest", False),
            f"upper_arm_{side}": (f"clavicle_{side}", True),
            f"lower_arm_{side}": (f"upper_arm_{side}", True),
            f"hand_{side}": (f"lower_arm_{side}", True),
            f"thigh_{side}": ("pelvis", False),
            f"shin_{side}": (f"thigh_{side}", True),
            f"foot_{side}": (f"shin_{side}", True),
            f"wing_01_{side}": ("chest", False),
            f"wing_02_{side}": (f"wing_01_{side}", True),
            f"wing_03_{side}": (f"wing_02_{side}", True),
        }
    )

JOINTS["lance_bone"] = (
    tuple(LANCE_GRIP),
    tuple(LANCE_GRIP + LANCE_REST_DIR * 0.55),
)
PARENTS["lance_bone"] = ("hand_r", False)

DEFORM_BONES = list(JOINTS.keys())

RIG: bpy.types.Object | None = None
MESH: bpy.types.Object | None = None
PARTS: list[bpy.types.Object] = []


# ---------------------------------------------------------------------------
# Math & Scene Utilities


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    if edge0 == edge1:
        return 0.0 if x < edge0 else 1.0
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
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


def hash01(value: float, salt: float = 0.0) -> float:
    x = math.sin(value * 127.1 + salt * 311.7) * 43758.5453
    return x - math.floor(x)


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


def get_material(name: str) -> bpy.types.Material:
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name)
        if mat.node_tree is None:
            mat.use_nodes = True
    return mat


def link_mesh(
    name: str,
    verts: list[Vector | tuple[float, float, float]],
    faces: list[tuple[int, ...]],
    mat_name: str,
    smooth: bool = True,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(v) for v in verts], [], [tuple(f) for f in faces])
    mesh.validate(verbose=False)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    for poly in mesh.polygons:
        poly.use_smooth = smooth
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    mesh.materials.append(get_material(mat_name))
    return obj


def solidify_obj(obj: bpy.types.Object, thickness: float, offset: float = 0.0) -> None:
    set_active(obj)
    mod = obj.modifiers.new("Solidify", "SOLIDIFY")
    mod.thickness = thickness
    mod.offset = offset
    mod.use_rim = True
    bpy.ops.object.modifier_apply(modifier=mod.name)


def frame_vectors(tangent: Vector) -> tuple[Vector, Vector]:
    t = tangent.normalized()
    ref = Vector((0.0, 0.0, 1.0))
    if abs(t.dot(ref)) > 0.92:
        ref = Vector((0.0, 1.0, 0.0))
    side = t.cross(ref).normalized()
    other = t.cross(side).normalized()
    return side, other


def bone_segments() -> dict[str, tuple[Vector, Vector]]:
    return {name: (Vector(JOINTS[name][0]), Vector(JOINTS[name][1])) for name in DEFORM_BONES}


def point_segment_distance(point: Vector, a: Vector, b: Vector) -> float:
    ab = b - a
    denom = ab.length_squared
    if denom <= 1e-12:
        return (point - a).length
    t = max(0.0, min(1.0, (point - a).dot(ab) / denom))
    return (point - (a + ab * t)).length


def rigid_weight(obj: bpy.types.Object, bone_name: str) -> None:
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")


def blend_weight(obj: bpy.types.Object, bone_a: str, bone_b: str, fn) -> None:
    ga = obj.vertex_groups.new(name=bone_a)
    gb = obj.vertex_groups.new(name=bone_b)
    for v in obj.data.vertices:
        t = max(0.0, min(1.0, float(fn(v.co))))
        if 1.0 - t > 1e-5:
            ga.add([v.index], 1.0 - t, "REPLACE")
        if t > 1e-5:
            gb.add([v.index], t, "REPLACE")


def envelope_weight(
    obj: bpy.types.Object,
    skin: dict[str, tuple[float, float]],
    smooth_iterations: int = 2,
) -> None:
    segments = bone_segments()
    groups = {name: obj.vertex_groups.new(name=name) for name in skin}
    raw: list[dict[str, float]] = []
    for v in obj.data.vertices:
        p = v.co
        cand: dict[str, float] = {}
        for name, (radius, priority) in skin.items():
            a, b = segments[name]
            dist = point_segment_distance(p, a, b)
            if dist < radius:
                falloff = (1.0 - (dist / radius) ** 2) ** 2
                if falloff > 0.0005:
                    cand[name] = falloff * priority
        if not cand:
            nearest = min(skin, key=lambda n: point_segment_distance(p, *segments[n]))
            cand[nearest] = 1.0
        raw.append(cand)
    adj: list[set[int]] = [set() for _ in obj.data.vertices]
    for e in obj.data.edges:
        a, b = e.vertices
        adj[a].add(b)
        adj[b].add(a)
    for _ in range(smooth_iterations):
        nxt_raw: list[dict[str, float]] = []
        for i, weights in enumerate(raw):
            merged = {k: val * 0.56 for k, val in weights.items()}
            nbrs = adj[i]
            if nbrs:
                sc = 0.44 / len(nbrs)
                for nb in nbrs:
                    for k, val in raw[nb].items():
                        merged[k] = merged.get(k, 0.0) + val * sc
            nxt_raw.append(merged)
        raw = nxt_raw
    for i, weights in enumerate(raw):
        ordered = sorted(weights.items(), key=lambda kv: kv[1], reverse=True)[:4]
        total = sum(v for _, v in ordered)
        if total <= 1e-9:
            ordered = [(next(iter(skin)), 1.0)]
            total = 1.0
        for name, val in ordered:
            groups[name].add([i], val / total, "REPLACE")


def register(obj: bpy.types.Object, binding) -> bpy.types.Object:
    if isinstance(binding, str):
        rigid_weight(obj, binding)
    elif callable(binding):
        binding(obj)
    else:
        envelope_weight(obj, binding)
    PARTS.append(obj)
    return obj


# ---------------------------------------------------------------------------
# Sculptural Procedural Mesh Primitives


def sculpted_loft(
    name: str,
    stations: list[dict],
    sides: int,
    mat_name: str,
    smooth: bool = True,
    cap_bottom: bool = True,
    cap_top: bool = True,
) -> bpy.types.Object:
    """Build a sculpted cross-sectional loft with optional front/back/side keels & bust contour.

    Each station dict keys:
        c: (x, y, z) center
        rx, ry: half-width (X), half-depth (Y)
        keel_f: forward V-ridge push (+Y)
        keel_b: rear spine ridge push (-Y)
        bust: sculpted chest contour push
        flute: harmonic fluting amplitude
        squircle: superellipse exponent (2.0 = ellipse, >2 = armored plate boxiness)
    """
    verts: list[Vector] = []
    rings: list[list[int]] = []
    for st in stations:
        cx, cy, cz = st["c"]
        rx = st["rx"]
        ry = st["ry"]
        keel_f = st.get("keel_f", 0.0)
        keel_b = st.get("keel_b", 0.0)
        bust = st.get("bust", 0.0)
        flute = st.get("flute", 0.0)
        flute_n = st.get("flute_n", 6)
        sq = st.get("squircle", 2.0)
        ring: list[int] = []
        for s in range(sides):
            ang = (s / sides) * math.tau
            ca = math.cos(ang)
            sa = math.sin(ang)
            # Superellipse shaping for crisp armored geometry
            px = math.copysign(abs(ca) ** (2.0 / sq), ca) * rx
            py = math.copysign(abs(sa) ** (2.0 / sq), sa) * ry
            # Front V-keel ridge (sharp at +Y, sa > 0)
            if keel_f != 0.0 and sa > 0.0:
                py += keel_f * (sa ** 3.0) * (1.0 - 0.65 * abs(ca))
            # Rear spine keel (-Y, sa < 0)
            if keel_b != 0.0 and sa < 0.0:
                py -= keel_b * ((-sa) ** 3.0)
            # Sculpted Valkyrie armored bust contour
            if bust != 0.0 and sa > 0.15:
                lobe = math.exp(-((abs(ca) - 0.42) / 0.28) ** 2) * (sa ** 1.4)
                py += bust * lobe
            # Fluted plate channels
            if flute != 0.0:
                f_wave = math.cos(ang * flute_n)
                px *= 1.0 + flute * f_wave
                py *= 1.0 + flute * f_wave
            ring.append(len(verts))
            verts.append(Vector((cx + px, cy + py, cz)))
        rings.append(ring)

    faces: list[tuple[int, ...]] = []
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            faces.append((r0[s], r0[sn], r1[sn], r1[s]))

    if cap_bottom:
        c0 = len(verts)
        verts.append(Vector(stations[0]["c"]))
        for s in range(sides):
            sn = (s + 1) % sides
            faces.append((c0, rings[0][sn], rings[0][s]))
    if cap_top:
        c1 = len(verts)
        verts.append(Vector(stations[-1]["c"]))
        for s in range(sides):
            sn = (s + 1) % sides
            faces.append((c1, rings[-1][s], rings[-1][sn]))

    return link_mesh(name, verts, faces, mat_name, smooth=smooth)


def limb_tube(
    name: str,
    path: list[Vector],
    radii_x: list[float],
    radii_y: list[float],
    sides: int,
    mat_name: str,
    keel_front: float = 0.0,
    smooth: bool = True,
) -> bpy.types.Object:
    """Tapered elliptical/armored-keel limb or spar tube with watertight end caps."""
    verts: list[Vector] = []
    rings: list[list[int]] = []
    for idx, pt in enumerate(path):
        if idx == 0:
            tan = path[1] - pt
        elif idx == len(path) - 1:
            tan = pt - path[idx - 1]
        else:
            tan = path[idx + 1] - path[idx - 1]
        tan = tan.normalized()
        # Choose a consistent forward-aligned cross-frame
        fwd = Vector((0.0, 1.0, 0.0))
        if abs(tan.dot(fwd)) > 0.90:
            fwd = Vector((0.0, 0.0, 1.0))
        right = tan.cross(fwd).normalized()
        front = right.cross(tan).normalized()
        if front.y < 0.0 and abs(tan.y) < 0.8:
            front = -front
            right = -right
        rx, ry = radii_x[idx], radii_y[idx]
        ring: list[int] = []
        for s in range(sides):
            ang = (s / sides) * math.tau
            ca, sa = math.cos(ang), math.sin(ang)
            y_off = sa * ry
            if keel_front != 0.0 and sa > 0.0:
                y_off += keel_front * (sa ** 3.0)
            p = pt + right * (ca * rx) + front * y_off
            ring.append(len(verts))
            verts.append(p)
        rings.append(ring)

    faces: list[tuple[int, ...]] = []
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            faces.append((r0[s], r0[sn], r1[sn], r1[s]))
    for ring, center_pt, is_start in ((rings[0], path[0], True), (rings[-1], path[-1], False)):
        ci = len(verts)
        verts.append(center_pt)
        for s in range(sides):
            sn = (s + 1) % sides
            faces.append((ci, ring[s], ring[sn]) if is_start else (ci, ring[sn], ring[s]))
    return link_mesh(name, verts, faces, mat_name, smooth=smooth)


def crystal_blade(
    name: str,
    root: Vector,
    direction: Vector,
    face_normal: Vector,
    length: float,
    width: float,
    thickness: float,
    camber: float,
    mat_name: str,
    peak_t: float = 0.34,
    sweep_side: float = 0.0,
) -> bpy.types.Object:
    """Sculpted 3D diamond-faceted crystal ice feather/blade/shard.

    Flat-shaded 6-station faceted crystal prism tapering from a sharp root
    through a beveled shoulder to a razor needle tip. Zero paper cards.
    """
    d = direction.normalized()
    n = (face_normal - d * face_normal.dot(d)).normalized()
    w_axis = d.cross(n).normalized()

    # Profile stations along length: (t, width_scale, thick_scale, curve_n, curve_w)
    stations = [
        (0.00, 0.30, 0.65, 0.0, 0.0),
        (0.14, 0.86, 1.00, camber * 0.25, sweep_side * 0.12),
        (peak_t, 1.00, 0.92, camber * 0.62, sweep_side * 0.36),
        (0.68, 0.72, 0.62, camber * 0.95, sweep_side * 0.72),
        (0.89, 0.32, 0.30, camber * 1.02, sweep_side * 0.93),
    ]
    verts: list[Vector] = []
    rings: list[list[int]] = []
    for t, ws, ts, cn, cw in stations:
        c = root + d * (length * t) + n * cn + w_axis * cw
        hw = width * 0.5 * ws
        ht = thickness * 0.5 * ts
        # Diamond-hex cross-section (4 crisp beveled edges -> sharp crystal ridge!)
        ring_pts = [
            c + w_axis * hw,            # leading/outer razor edge
            c + n * ht,                 # front dorsal ice keel
            c - w_axis * hw,            # trailing/inner razor edge
            c - n * ht,                 # rear ventral ice keel
        ]
        ring_idx = []
        for p in ring_pts:
            ring_idx.append(len(verts))
            verts.append(p)
        rings.append(ring_idx)

    # Sharp root & needle crystal tip
    root_tip_idx = len(verts)
    verts.append(root - d * (length * 0.03))
    end_tip_idx = len(verts)
    verts.append(root + d * length + n * (camber * 0.96) + w_axis * sweep_side)

    faces: list[tuple[int, ...]] = []
    for s in range(4):
        sn = (s + 1) % 4
        faces.append((root_tip_idx, rings[0][sn], rings[0][s]))
    for i in range(len(rings) - 1):
        r0, r1 = rings[i], rings[i + 1]
        for s in range(4):
            sn = (s + 1) % 4
            faces.append((r0[s], r0[sn], r1[sn], r1[s]))
    for s in range(4):
        sn = (s + 1) % 4
        faces.append((end_tip_idx, rings[-1][s], rings[-1][sn]))

    return link_mesh(name, verts, faces, mat_name, smooth=False)


def curved_armor_plate(
    name: str,
    origin: Vector,
    x_axis: Vector,
    y_axis: Vector,
    z_axis: Vector,
    width: float,
    height: float,
    curve_u: float,
    curve_v: float,
    ridge: float,
    taper_bottom: float,
    point_drop: float,
    thickness: float,
    mat_name: str,
    rows: int = 5,
    cols: int = 5,
    smooth: bool = False,
) -> bpy.types.Object:
    """Sculpted curved, beveled, V-ridged Nordic plate (pauldrons, tassets, poleyns)."""
    xa = x_axis.normalized()
    ya = y_axis.normalized()
    za = z_axis.normalized()
    verts: list[Vector] = []
    grid: list[list[int]] = []
    for r in range(rows):
        v = r / (rows - 1)  # 0 top -> 1 bottom
        w_here = width * (1.0 - (1.0 - taper_bottom) * v)
        row_idx: list[int] = []
        for c in range(cols):
            u = (c / (cols - 1)) * 2.0 - 1.0  # -1..1 across plate
            # Central V-ridge along u == 0
            center_keel = (1.0 - abs(u)) ** 1.35 * ridge
            # Arch curvature around limb
            arch_u = -(u * u) * curve_u
            arch_v = -((v - 0.35) ** 2) * curve_v
            # Pointed gothic/Nordic tip at bottom center
            z_drop = v * height + (1.0 - abs(u)) * point_drop * (v ** 1.4)
            p = (
                origin
                + xa * (u * w_here * 0.5)
                + ya * (center_keel + arch_u + arch_v)
                - za * z_drop
            )
            row_idx.append(len(verts))
            verts.append(p)
        grid.append(row_idx)
    faces: list[tuple[int, ...]] = []
    for r in range(rows - 1):
        for c in range(cols - 1):
            faces.append((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
    obj = link_mesh(name, verts, faces, mat_name, smooth=smooth)
    solidify_obj(obj, thickness, offset=-0.4)
    return obj


# ---------------------------------------------------------------------------
# Frost-Valkyrie Character Construction


def build_torso_and_armor() -> None:
    """Sculpted dark-indigo undersuit + fluted blackened Nordic cuirass, gorget, belt & tassets."""
    zl = Z_LIFT
    # 1. Fitted dark storm-indigo undersuit body (extends seamlessly into helm & hips — zero gaps!)
    undersuit_stations = [
        {"c": (0.0, -0.012, 1.005 + zl), "rx": 0.132, "ry": 0.095, "squircle": 2.0},
        {"c": (0.0, -0.008, 1.120 + zl), "rx": 0.134, "ry": 0.096, "squircle": 2.0},
        {"c": (0.0, 0.002, 1.265 + zl), "rx": 0.102, "ry": 0.078, "squircle": 2.0},
        {"c": (0.0, 0.010, 1.425 + zl), "rx": 0.128, "ry": 0.092, "squircle": 2.0},
        {"c": (0.0, 0.012, 1.595 + zl), "rx": 0.160, "ry": 0.105, "bust": 0.022, "squircle": 2.1},
        {"c": (0.0, 0.006, 1.715 + zl), "rx": 0.148, "ry": 0.088, "squircle": 2.1},
        {"c": (0.0, 0.014, 1.785 + zl), "rx": 0.062, "ry": 0.062, "squircle": 2.0},
        {"c": (0.0, 0.018, 1.860 + zl), "rx": 0.058, "ry": 0.060, "squircle": 2.0},
        {"c": (0.0, 0.020, 1.920 + zl), "rx": 0.052, "ry": 0.054, "squircle": 2.0},
    ]
    undersuit = sculpted_loft("ValkyrieUndersuit", undersuit_stations, 16, "FrostValkyrie_Cloth", smooth=True)
    register(
        undersuit,
        {
            "pelvis": (0.28, 1.1),
            "spine_01": (0.25, 1.1),
            "spine_02": (0.26, 1.1),
            "chest": (0.30, 1.2),
            "neck_01": (0.17, 1.5),
            "head": (0.16, 1.2),
        },
    )

    # 2. Sculpted Fluted Obsidian-Iron Cuirass (cinched Nordic hourglass breastplate & backplate)
    cuirass_stations = [
        {"c": (0.0, -0.002, 1.155 + zl), "rx": 0.128, "ry": 0.094, "keel_f": 0.022, "keel_b": 0.016, "squircle": 2.3},
        {"c": (0.0, 0.002, 1.255 + zl), "rx": 0.112, "ry": 0.086, "keel_f": 0.028, "keel_b": 0.018, "flute": 0.022, "squircle": 2.4},
        {"c": (0.0, 0.009, 1.375 + zl), "rx": 0.132, "ry": 0.098, "keel_f": 0.032, "keel_b": 0.020, "flute": 0.026, "squircle": 2.3},
        {"c": (0.0, 0.015, 1.505 + zl), "rx": 0.160, "ry": 0.112, "keel_f": 0.038, "keel_b": 0.024, "bust": 0.038, "flute": 0.020, "squircle": 2.3},
        {"c": (0.0, 0.014, 1.615 + zl), "rx": 0.180, "ry": 0.115, "keel_f": 0.034, "keel_b": 0.026, "bust": 0.032, "squircle": 2.4},
        {"c": (0.0, 0.008, 1.708 + zl), "rx": 0.170, "ry": 0.098, "keel_f": 0.022, "keel_b": 0.020, "squircle": 2.4},
        {"c": (0.0, 0.012, 1.752 + zl), "rx": 0.106, "ry": 0.084, "keel_f": 0.014, "keel_b": 0.014, "squircle": 2.3},
    ]
    cuirass = sculpted_loft("ValkyrieCuirass", cuirass_stations, 20, "FrostValkyrie_Armor", smooth=True)
    register(
        cuirass,
        {
            "spine_01": (0.24, 1.15),
            "spine_02": (0.26, 1.25),
            "chest": (0.30, 1.35),
        },
    )

    # Raised sternum V-crest & glowing glacial chest rune core (iconic focal on torso!)
    sternum_crest = curved_armor_plate(
        "SternumCrest",
        Vector((0.0, 0.154, 1.678 + zl)),
        Vector((1.0, 0.0, 0.0)),
        Vector((0.0, 1.0, 0.0)),
        Vector((0.0, 0.0, 1.0)),
        width=0.148,
        height=0.220,
        curve_u=0.024,
        curve_v=0.014,
        ridge=0.022,
        taper_bottom=0.22,
        point_drop=0.062,
        thickness=0.012,
        mat_name="FrostValkyrie_Armor",
        rows=4,
        cols=5,
        smooth=False,
    )
    register(sternum_crest, "chest")

    chest_crystal = crystal_blade(
        "ChestRuneCrystal",
        Vector((0.0, 0.174, 1.518 + zl)),
        Vector((0.0, 0.04, 1.0)),
        Vector((0.0, 1.0, 0.0)),
        length=0.148,
        width=0.050,
        thickness=0.024,
        camber=0.008,
        mat_name="FrostValkyrie_IceGlow",
        peak_t=0.45,
    )
    register(chest_crystal, "chest")

    # 3. High Flared Nordic Armored Gorget (overlapping cleanly into lower helm — zero neck slit!)
    gorget_stations = [
        {"c": (0.0, 0.010, 1.700 + zl), "rx": 0.142, "ry": 0.104, "keel_f": 0.022, "squircle": 2.4},
        {"c": (0.0, 0.012, 1.765 + zl), "rx": 0.102, "ry": 0.092, "keel_f": 0.020, "squircle": 2.3},
        {"c": (0.0, 0.016, 1.835 + zl), "rx": 0.088, "ry": 0.090, "keel_f": 0.016, "squircle": 2.2},
    ]
    gorget = sculpted_loft("ValkyrieGorget", gorget_stations, 16, "FrostValkyrie_Armor", smooth=True, cap_top=False)
    solidify_obj(gorget, 0.009)
    register(gorget, {"chest": (0.20, 1.3), "neck_01": (0.14, 1.25)})

    # 4. Heavy Nordic War-Belt + Overlapping Flared Fauld Lames (smooth waist-to-hip transition!)
    belt_stations = [
        {"c": (0.0, -0.006, 1.065 + zl), "rx": 0.162, "ry": 0.118, "keel_f": 0.022, "squircle": 2.4},
        {"c": (0.0, -0.004, 1.115 + zl), "rx": 0.148, "ry": 0.110, "keel_f": 0.020, "squircle": 2.4},
        {"c": (0.0, -0.002, 1.168 + zl), "rx": 0.132, "ry": 0.100, "keel_f": 0.020, "squircle": 2.4},
        {"c": (0.0, 0.000, 1.210 + zl), "rx": 0.124, "ry": 0.095, "keel_f": 0.016, "squircle": 2.3},
    ]
    belt = sculpted_loft("ValkyrieBeltFauld", belt_stations, 18, "FrostValkyrie_Armor", smooth=True)
    register(belt, {"pelvis": (0.24, 1.5), "spine_01": (0.16, 0.75)})

    # Front diamond belt-buckle
    buckle = curved_armor_plate(
        "BeltBuckle",
        Vector((0.0, 0.126, 1.202 + zl)),
        Vector((1.0, 0.0, 0.0)),
        Vector((0.0, 1.0, 0.0)),
        Vector((0.0, 0.0, 1.0)),
        width=0.108,
        height=0.098,
        curve_u=0.014,
        curve_v=0.008,
        ridge=0.018,
        taper_bottom=0.32,
        point_drop=0.044,
        thickness=0.014,
        mat_name="FrostValkyrie_Armor",
        rows=3,
        cols=3,
        smooth=False,
    )
    register(buckle, "pelvis")

    # 4 Segmented Flared Fluted Gothic Hip Tassets (sweeping gracefully outward over thighs!)
    for side, sx in (("l", -1.0), ("r", 1.0)):
        ft = curved_armor_plate(
            f"TassetFront_{side}",
            Vector((sx * 0.135, 0.096, 1.120 + zl)),
            Vector((0.68, -sx * 0.72, 0.0)),
            Vector((sx * 0.72, 0.68, 0.18)),
            Vector((-sx * 0.18, -0.10, 1.0)),
            width=0.148,
            height=0.295,
            curve_u=0.024,
            curve_v=0.018,
            ridge=0.020,
            taper_bottom=0.46,
            point_drop=0.072,
            thickness=0.011,
            mat_name="FrostValkyrie_Armor",
            rows=5,
            cols=5,
            smooth=False,
        )
        register(ft, {"pelvis": (0.22, 1.4), f"thigh_{side}": (0.28, 1.0)})

        st = curved_armor_plate(
            f"TassetSide_{side}",
            Vector((sx * 0.168, -0.032, 1.125 + zl)),
            Vector((0.18, -sx * 0.98, 0.0)),
            Vector((sx * 0.98, 0.18, 0.22)),
            Vector((-sx * 0.22, 0.02, 1.0)),
            width=0.162,
            height=0.330,
            curve_u=0.026,
            curve_v=0.016,
            ridge=0.020,
            taper_bottom=0.42,
            point_drop=0.082,
            thickness=0.011,
            mat_name="FrostValkyrie_Armor",
            rows=5,
            cols=5,
            smooth=False,
        )
        register(st, {"pelvis": (0.22, 1.3), f"thigh_{side}": (0.30, 1.05)})

    # Sleek narrow deep storm-indigo front battle-tabard hanging gracefully between thighs
    tab_verts: list[Vector] = []
    tab_grid: list[list[int]] = []
    rows_t, cols_t = 9, 5
    for r in range(rows_t):
        v = r / (rows_t - 1)
        w = 0.076 + 0.034 * v
        z = (1.105 + zl) - 0.560 * v
        y = 0.124 + 0.024 * math.sin(v * math.pi) - 0.010 * v
        row_idx: list[int] = []
        for c in range(cols_t):
            u = (c / (cols_t - 1)) * 2.0 - 1.0
            tip = (1.0 - abs(u)) * 0.105 * (v ** 1.5)
            fold = 0.008 * math.cos(u * math.pi * 2.0) * v
            row_idx.append(len(tab_verts))
            tab_verts.append(Vector((u * w, y + fold, z - tip)))
        tab_grid.append(row_idx)
    tab_faces = [
        (tab_grid[r][c], tab_grid[r][c + 1], tab_grid[r + 1][c + 1], tab_grid[r + 1][c])
        for r in range(rows_t - 1)
        for c in range(cols_t - 1)
    ]
    front_tabard = link_mesh("FrontBattleTabard", tab_verts, tab_faces, "FrostValkyrie_Cloth", smooth=True)
    solidify_obj(front_tabard, 0.008)
    register(front_tabard, {"pelvis": (0.36, 1.4), "thigh_l": (0.24, 0.55), "thigh_r": (0.24, 0.55)})


def build_helm_and_halo() -> None:
    """Iconic Winged Horned Valkyrie Helm, dark shadowed visor, glowing cyan eyes & ice halo."""
    zl = Z_LIFT
    # 1. Enclosed Sculpted Nordic Valkyrie Helm Dome (extends down to seal cleanly into gorget!)
    helm_stations = [
        {"c": (0.0, 0.016, 1.808 + zl), "rx": 0.072, "ry": 0.088, "keel_f": 0.014, "keel_b": 0.010, "squircle": 2.1},
        {"c": (0.0, 0.020, 1.855 + zl), "rx": 0.078, "ry": 0.098, "keel_f": 0.020, "keel_b": 0.012, "squircle": 2.1},
        {"c": (0.0, 0.022, 1.912 + zl), "rx": 0.086, "ry": 0.110, "keel_f": 0.024, "keel_b": 0.012, "squircle": 2.2},
        {"c": (0.0, 0.020, 1.972 + zl), "rx": 0.095, "ry": 0.120, "keel_f": 0.020, "keel_b": 0.016, "squircle": 2.2},
        {"c": (0.0, 0.014, 2.040 + zl), "rx": 0.091, "ry": 0.118, "keel_f": 0.018, "keel_b": 0.020, "squircle": 2.2},
        {"c": (0.0, 0.004, 2.095 + zl), "rx": 0.068, "ry": 0.094, "keel_f": 0.016, "keel_b": 0.022, "squircle": 2.1},
        {"c": (0.0, -0.008, 2.134 + zl), "rx": 0.024, "ry": 0.042, "keel_f": 0.010, "keel_b": 0.014, "squircle": 2.0},
    ]
    helm = sculpted_loft("ValkyrieHelmDome", helm_stations, 22, "FrostValkyrie_Armor", smooth=True)
    # Carve deep recessed eye visor cavity under the brow line
    for v in helm.data.vertices:
        p = v.co
        if p.y > 0.082 and (1.915 + zl) < p.z < (1.992 + zl) and 0.010 < abs(p.x) < 0.084:
            sx_w = smoothstep(0.010, 0.026, abs(p.x)) * (1.0 - smoothstep(0.064, 0.084, abs(p.x)))
            sz_w = smoothstep(1.915 + zl, 1.938 + zl, p.z) * (1.0 - smoothstep(1.970 + zl, 1.992 + zl, p.z))
            p.y -= 0.038 * sx_w * sz_w
    helm.data.update()
    register(helm, "head")

    # Deep shadowed visor interior strip (dark cloth void behind the cyan eyes so eyes POP!)
    visor_void = curved_armor_plate(
        "HelmVisorShadow",
        Vector((0.0, 0.122, 1.984 + zl)),
        Vector((1.0, 0.0, 0.0)),
        Vector((0.0, 1.0, 0.0)),
        Vector((0.0, 0.0, 1.0)),
        width=0.145,
        height=0.056,
        curve_u=0.028,
        curve_v=0.005,
        ridge=-0.006,
        taper_bottom=0.88,
        point_drop=0.005,
        thickness=0.006,
        mat_name="FrostValkyrie_Cloth",
        rows=3,
        cols=5,
        smooth=True,
    )
    register(visor_void, "head")

    # 2. Razor Knife-Edge Sagittal Dorsal Crest & Nasal Visor Blade (tapered smoothly, no flat top!)
    crest_path = [
        Vector((0.0, 0.142, 1.898 + zl)),   # sharp lower nasal point
        Vector((0.0, 0.150, 1.968 + zl)),   # nasal bridge
        Vector((0.0, 0.148, 2.005 + zl)),   # brow crest
        Vector((0.0, 0.118, 2.082 + zl)),   # forehead ridge
        Vector((0.0, 0.032, 2.156 + zl)),   # crown apex
        Vector((0.0, -0.072, 2.152 + zl)),  # sweeping rear fin apex
        Vector((0.0, -0.140, 2.068 + zl)),  # rear swept crest tail
        Vector((0.0, -0.112, 1.930 + zl)),  # nape guard
    ]
    crest = limb_tube(
        "HelmDorsalCrest",
        crest_path,
        [0.004, 0.011, 0.013, 0.012, 0.010, 0.009, 0.007, 0.004],
        [0.008, 0.018, 0.022, 0.022, 0.030, 0.036, 0.024, 0.012],
        6,
        "FrostValkyrie_Armor",
        smooth=False,
    )
    register(crest, "head")

    # 3. Sharp Armored Brow Guard + Swept Cheek/Jaw Wings
    for side, sx in (("l", -1.0), ("r", 1.0)):
        brow = limb_tube(
            f"HelmBrow_{side}",
            [
                Vector((sx * 0.008, 0.150, 1.976 + zl)),
                Vector((sx * 0.048, 0.144, 1.994 + zl)),
                Vector((sx * 0.094, 0.106, 1.998 + zl)),
                Vector((sx * 0.104, 0.044, 1.988 + zl)),
            ],
            [0.009, 0.013, 0.014, 0.009],
            [0.013, 0.016, 0.015, 0.011],
            6,
            "FrostValkyrie_Armor",
            smooth=False,
        )
        register(brow, "head")

        cheek = curved_armor_plate(
            f"HelmCheek_{side}",
            Vector((sx * 0.078, 0.088, 1.946 + zl)),
            Vector((0.55, -sx * 0.84, 0.0)),
            Vector((sx * 0.84, 0.55, -0.05)),
            Vector((sx * 0.25, -0.20, 1.0)),
            width=0.080,
            height=0.098,
            curve_u=0.014,
            curve_v=0.008,
            ridge=0.010,
            taper_bottom=0.45,
            point_drop=0.026,
            thickness=0.008,
            mat_name="FrostValkyrie_Armor",
            rows=3,
            cols=3,
            smooth=False,
        )
        register(cheek, "head")

        # 4. Piercing Glacial Cyan Glowing Eyes beneath shadowed brow (`FrostValkyrie_EyeGlow`)
        eye_blade = crystal_blade(
            f"ValkyrieEye_{side}",
            Vector((sx * 0.020, 0.130, 1.954 + zl)),
            Vector((sx * 0.92, -0.28, 0.24)),
            Vector((0.0, 1.0, 0.0)),
            length=0.048,
            width=0.016,
            thickness=0.012,
            camber=0.004,
            mat_name="FrostValkyrie_EyeGlow",
            peak_t=0.40,
        )
        register(eye_blade, "head")

        # 5. Swept 3-Tiered Metallic Valkyrie Temple Wings (DRAMATIC silhouette!)
        wing_specs = [
            ((sx * 0.095, 0.020, 1.995 + zl), (sx * 0.58, -0.50, 0.65), 0.315, 0.058, 0.014),
            ((sx * 0.096, 0.008, 1.970 + zl), (sx * 0.66, -0.56, 0.50), 0.260, 0.048, 0.013),
            ((sx * 0.094, -0.005, 1.946 + zl), (sx * 0.72, -0.60, 0.34), 0.200, 0.040, 0.012),
        ]
        for ti, (ro, wd, wl, ww, wt) in enumerate(wing_specs):
            hw = crystal_blade(
                f"HelmWing_{side}_{ti}",
                Vector(ro),
                Vector(wd),
                Vector((0.0, 0.85, 0.52)),
                length=wl,
                width=ww,
                thickness=wt,
                camber=0.016,
                mat_name="FrostValkyrie_Armor",
                peak_t=0.32,
                sweep_side=sx * 0.012,
            )
            register(hw, "head")

        # 6. Sleek Curved Valkyrie Forehead War-Horns
        horn_path = [
            Vector((sx * 0.052, 0.088, 2.045 + zl)),
            Vector((sx * 0.100, 0.115, 2.114 + zl)),
            Vector((sx * 0.138, 0.094, 2.196 + zl)),
            Vector((sx * 0.152, 0.030, 2.270 + zl)),
        ]
        horn = limb_tube(
            f"HelmHorn_{side}",
            horn_path,
            [0.018, 0.014, 0.009, 0.002],
            [0.020, 0.015, 0.010, 0.002],
            7,
            "FrostValkyrie_Armor",
            smooth=False,
        )
        register(horn, "head")

    # Small glowing visor brow rune diamond (`FrostValkyrie_EyeGlow`)
    brow_rune = crystal_blade(
        "HelmBrowRune",
        Vector((0.0, 0.158, 1.976 + zl)),
        Vector((0.0, -0.15, 1.0)),
        Vector((0.0, 1.0, 0.0)),
        length=0.052,
        width=0.020,
        thickness=0.010,
        camber=0.002,
        mat_name="FrostValkyrie_EyeGlow",
        peak_t=0.45,
    )
    register(brow_rune, "head")

    # 7. Hovering Fractured-Ice Rune Crown / Halo (`FrostValkyrie_IceGlow`)
    halo_center = Vector((0.0, -0.058, 2.065 + zl))
    halo_tilt = Quaternion((1.0, 0.0, 0.0), math.radians(-18.0))
    shard_angles_deg = [-74, -56, -38, -19, 0, 19, 38, 56, 74]
    shard_lengths = [0.095, 0.125, 0.115, 0.155, 0.195, 0.155, 0.115, 0.125, 0.095]
    for idx, (ang_deg, slen) in enumerate(zip(shard_angles_deg, shard_lengths)):
        rad = math.radians(ang_deg)
        r_ring = 0.195 + (0.015 if idx % 2 == 0 else -0.008)
        local_dir = Vector((math.sin(rad), 0.0, math.cos(rad)))
        local_root = local_dir * r_ring
        world_root = halo_center + halo_tilt @ local_root
        world_dir = halo_tilt @ local_dir
        world_norm = halo_tilt @ Vector((0.0, 1.0, 0.0))
        shard = crystal_blade(
            f"HaloShard_{idx}",
            world_root,
            world_dir,
            world_norm,
            length=slen,
            width=0.028 if idx != 4 else 0.038,
            thickness=0.013,
            camber=0.005,
            mat_name="FrostValkyrie_IceGlow",
            peak_t=0.35,
        )
        register(shard, "head")

    for side, sx in (("l", -1.0), ("r", 1.0)):
        arc_pts = []
        for step in range(5):
            ang = math.radians(sx * (14.0 + step * 14.5))
            p_local = Vector((math.sin(ang) * 0.215, 0.0, math.cos(ang) * 0.215))
            arc_pts.append(halo_center + halo_tilt @ p_local)
        arc = limb_tube(
            f"HaloArc_{side}",
            arc_pts,
            [0.008, 0.010, 0.011, 0.009, 0.005],
            [0.006, 0.008, 0.009, 0.007, 0.004],
            4,
            "FrostValkyrie_IceGlow",
            smooth=False,
        )
        register(arc, "head")


def build_arms_and_pauldrons() -> None:
    """Layered flanged Nordic pauldrons, armored vambraces, elbow wings & gauntlets."""
    for side, sx in (("l", -1.0), ("r", 1.0)):
        sh = Vector(JOINTS[f"upper_arm_{side}"][0])
        el = Vector(JOINTS[f"upper_arm_{side}"][1])
        wr = Vector(JOINTS[f"lower_arm_{side}"][1])
        ht = Vector(JOINTS[f"hand_{side}"][1])

        # Dark undersuit arm sleeve (prevents armpit/elbow seams!)
        arm_mid1 = sh.lerp(el, 0.5)
        arm_mid2 = el.lerp(wr, 0.5)
        sleeve = limb_tube(
            f"ArmSleeve_{side}",
            [sh - Vector((sx * 0.03, 0.0, 0.01)), sh, arm_mid1, el, arm_mid2, wr],
            [0.056, 0.052, 0.044, 0.040, 0.036, 0.030],
            [0.056, 0.052, 0.044, 0.040, 0.036, 0.030],
            10,
            "FrostValkyrie_Cloth",
            smooth=True,
        )
        register(
            sleeve,
            {
                f"clavicle_{side}": (0.14, 0.9),
                f"upper_arm_{side}": (0.14, 1.5),
                f"lower_arm_{side}": (0.12, 1.5),
            },
        )

        # Upper arm armored rerebrace band
        rerebrace = limb_tube(
            f"Rerebrace_{side}",
            [sh.lerp(el, 0.30), sh.lerp(el, 0.58), sh.lerp(el, 0.85)],
            [0.054, 0.050, 0.045],
            [0.054, 0.050, 0.045],
            10,
            "FrostValkyrie_Armor",
            keel_front=0.008,
            smooth=False,
        )
        register(rerebrace, f"upper_arm_{side}")

        # Layered Flanged Nordic Pauldrons (commanding broader sweeping 2-tier gothic armor + wing flange!)
        p_upper = curved_armor_plate(
            f"PauldronUpper_{side}",
            sh + Vector((sx * 0.028, 0.006, 0.102)),
            Vector((0.08, 1.0, 0.0)),
            Vector((sx * 0.90, 0.0, 0.44)),
            Vector((-sx * 0.44, 0.0, 0.90)),
            width=0.215,
            height=0.165,
            curve_u=0.056,
            curve_v=0.030,
            ridge=0.026,
            taper_bottom=0.86,
            point_drop=0.034,
            thickness=0.013,
            mat_name="FrostValkyrie_Armor",
            rows=5,
            cols=5,
            smooth=False,
        )
        register(p_upper, {f"clavicle_{side}": (0.22, 1.3), f"upper_arm_{side}": (0.24, 1.1)})

        p_lower = curved_armor_plate(
            f"PauldronLower_{side}",
            sh + Vector((sx * 0.082, 0.004, 0.006)),
            Vector((0.08, 1.0, 0.0)),
            Vector((sx * 0.97, 0.0, 0.22)),
            Vector((-sx * 0.22, 0.0, 0.97)),
            width=0.180,
            height=0.150,
            curve_u=0.048,
            curve_v=0.022,
            ridge=0.022,
            taper_bottom=0.70,
            point_drop=0.042,
            thickness=0.012,
            mat_name="FrostValkyrie_Armor",
            rows=4,
            cols=5,
            smooth=False,
        )
        register(p_lower, f"upper_arm_{side}")

        # Upturned Nordic shoulder wing-flange (razor silhouette pop!)
        flange = crystal_blade(
            f"PauldronFlange_{side}",
            sh + Vector((sx * 0.045, 0.000, 0.078)),
            Vector((sx * 0.70, -0.18, 0.69)),
            Vector((0.0, 1.0, 0.0)),
            length=0.165,
            width=0.068,
            thickness=0.015,
            camber=0.012,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.36,
        )
        register(flange, {f"clavicle_{side}": (0.20, 1.3), f"upper_arm_{side}": (0.22, 1.0)})

        # Gothic Winged Elbow Couter
        couter = curved_armor_plate(
            f"ElbowCouter_{side}",
            el + Vector((sx * 0.046, -0.022, 0.035)),
            Vector((0.25, 0.96, 0.0)),
            Vector((sx * 0.85, -0.52, -0.10)),
            Vector((0.0, -0.10, 1.0)),
            width=0.095,
            height=0.105,
            curve_u=0.024,
            curve_v=0.018,
            ridge=0.018,
            taper_bottom=0.58,
            point_drop=0.026,
            thickness=0.010,
            mat_name="FrostValkyrie_Armor",
            rows=4,
            cols=3,
            smooth=False,
        )
        register(couter, f"lower_arm_{side}")

        # Fluted Forearm Vambrace with flared cuff
        vambrace = limb_tube(
            f"Vambrace_{side}",
            [el.lerp(wr, 0.14), el.lerp(wr, 0.52), el.lerp(wr, 0.88), wr],
            [0.048, 0.044, 0.038, 0.042],
            [0.050, 0.045, 0.038, 0.044],
            10,
            "FrostValkyrie_Armor",
            keel_front=0.010,
            smooth=False,
        )
        register(vambrace, f"lower_arm_{side}")

        # Articulated Armored Gauntlet (backplate + palm + sculpted armored fingers)
        hand_dir = (ht - wr).normalized()
        gauntlet = limb_tube(
            f"GauntletPalm_{side}",
            [wr, wr.lerp(ht, 0.52), ht],
            [0.038, 0.044, 0.034],
            [0.030, 0.034, 0.024],
            8,
            "FrostValkyrie_Armor",
            smooth=False,
        )
        register(gauntlet, f"hand_{side}")

        # Armored fingers: right hand curled firmly around the Ice-Lance shaft,
        # left hand gracefully poised in a commanding slightly curved war-gauntlet!
        for fi in range(4):
            fz = (fi - 1.5) * 0.016
            fbase = wr.lerp(ht, 0.78) + Vector((sx * 0.008, 0.006, fz))
            if side == "r":
                # Curled grip around LANCE_GRIP
                fpath = [
                    fbase,
                    fbase + Vector((sx * 0.018, 0.036, -0.006)),
                    fbase + Vector((-sx * 0.008, 0.044, -0.024)),
                    fbase + Vector((-sx * 0.028, 0.022, -0.022)),
                ]
            else:
                # Poised open commanding claw-gauntlet
                fpath = [
                    fbase,
                    fbase + hand_dir * 0.038 + Vector((0.0, 0.0, -0.006)),
                    fbase + hand_dir * 0.072 + Vector((-sx * 0.008, 0.0, -0.020)),
                ]
            finger = limb_tube(
                f"GauntletFinger_{side}_{fi}",
                fpath,
                [0.009, 0.0075, 0.006, 0.0045][: len(fpath)],
                [0.009, 0.0075, 0.006, 0.0045][: len(fpath)],
                5,
                "FrostValkyrie_Armor",
                smooth=False,
            )
            register(finger, f"hand_{side}")

        # Armored thumb
        tbase = wr.lerp(ht, 0.48) + Vector((-sx * 0.018, 0.018, 0.020))
        tpath = (
            [tbase, tbase + Vector((-sx * 0.018, 0.032, 0.010)), tbase + Vector((sx * 0.005, 0.042, -0.006))]
            if side == "r"
            else [tbase, tbase + Vector((-sx * 0.024, 0.034, 0.010)), tbase + Vector((-sx * 0.030, 0.056, 0.004))]
        )
        thumb = limb_tube(
            f"GauntletThumb_{side}",
            tpath,
            [0.011, 0.009, 0.006],
            [0.011, 0.009, 0.006],
            5,
            "FrostValkyrie_Armor",
            smooth=False,
        )
        register(thumb, f"hand_{side}")


def build_legs_and_greaves() -> None:
    """Dark undersuit thighs, faceted cuisses, winged poleyns, fluted greaves & pointed sabatons."""
    for side, sx in (("l", -1.0), ("r", 1.0)):
        hip = Vector(JOINTS[f"thigh_{side}"][0])
        knee = Vector(JOINTS[f"thigh_{side}"][1])
        ankle = Vector(JOINTS[f"shin_{side}"][1])
        toe = Vector(JOINTS[f"foot_{side}"][1])

        # Dark storm-indigo fitted undersuit leg
        leg_suit = limb_tube(
            f"LegUndersuit_{side}",
            [hip + Vector((0.0, 0.0, 0.03)), hip.lerp(knee, 0.48), knee, knee.lerp(ankle, 0.48), ankle],
            [0.076, 0.066, 0.054, 0.046, 0.036],
            [0.080, 0.068, 0.056, 0.050, 0.038],
            12,
            "FrostValkyrie_Cloth",
            smooth=True,
        )
        register(
            leg_suit,
            {
                "pelvis": (0.20, 0.8),
                f"thigh_{side}": (0.16, 1.5),
                f"shin_{side}": (0.14, 1.5),
                f"foot_{side}": (0.10, 0.8),
            },
        )

        # Armored Thigh Cuisse (faceted front-outer plate wrapping thigh)
        cuisse = limb_tube(
            f"ThighCuisse_{side}",
            [hip.lerp(knee, 0.16), hip.lerp(knee, 0.52), hip.lerp(knee, 0.86)],
            [0.076, 0.069, 0.059],
            [0.082, 0.074, 0.062],
            10,
            "FrostValkyrie_Armor",
            keel_front=0.014,
            smooth=False,
        )
        register(cuisse, f"thigh_{side}")

        # Winged Gothic/Nordic Knee Poleyn
        poleyn = curved_armor_plate(
            f"KneePoleyn_{side}",
            knee + Vector((0.0, 0.066, 0.064)),
            Vector((1.0, 0.0, 0.0)),
            Vector((0.0, 1.0, 0.0)),
            Vector((0.0, 0.0, 1.0)),
            width=0.118,
            height=0.128,
            curve_u=0.032,
            curve_v=0.022,
            ridge=0.022,
            taper_bottom=0.55,
            point_drop=0.030,
            thickness=0.011,
            mat_name="FrostValkyrie_Armor",
            rows=4,
            cols=5,
            smooth=False,
        )
        register(poleyn, {f"thigh_{side}": (0.12, 0.8), f"shin_{side}": (0.16, 1.6)})

        # Lateral knee wing flange
        kwing = crystal_blade(
            f"KneeWing_{side}",
            knee + Vector((sx * 0.055, 0.022, 0.008)),
            Vector((sx * 0.82, -0.45, 0.35)),
            Vector((0.0, 1.0, 0.0)),
            length=0.095,
            width=0.045,
            thickness=0.012,
            camber=0.006,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.40,
        )
        register(kwing, f"shin_{side}")

        # Fluted Armored Shin Greave (tapered calf + sharp front shin keel)
        greave = limb_tube(
            f"ShinGreave_{side}",
            [knee.lerp(ankle, 0.12), knee.lerp(ankle, 0.38), knee.lerp(ankle, 0.72), ankle],
            [0.058, 0.060, 0.046, 0.040],
            [0.062, 0.068, 0.050, 0.044],
            10,
            "FrostValkyrie_Armor",
            keel_front=0.016,
            smooth=False,
        )
        register(greave, f"shin_{side}")

        # Armored Pointed Nordic Sabaton (gracefully pointed downward; lowest vertex ~0.10 m!)
        heel = ankle + Vector((0.0, -0.052, -0.048))
        mid_foot = ankle.lerp(toe, 0.48) + Vector((0.0, 0.008, -0.012))
        toe_tip = toe + Vector((0.0, 0.048, -0.015))  # z ≈ 0.100 m!
        sabaton = limb_tube(
            f"Sabaton_{side}",
            [heel, ankle + Vector((0.0, 0.0, -0.028)), mid_foot, toe, toe_tip],
            [0.036, 0.042, 0.044, 0.034, 0.006],
            [0.032, 0.038, 0.036, 0.024, 0.005],
            8,
            "FrostValkyrie_Armor",
            keel_front=0.008,
            smooth=False,
        )
        register(sabaton, f"foot_{side}")


def build_crystalline_wings() -> None:
    """3.45 m Sweeping Articulated Crystalline Ice Wings + Blackened-Iron Wing Spars.

    26 individually sculpted 3D diamond-faceted crystal ice feathers per wing
    (16 primary/secondary long flight blades + 10 layered upper covert blades),
    anchored via blackened-iron ferrules into articulated gothic/Nordic wing spars!
    """
    # Central dorsal armored wing-harness plate bolted onto upper backplate
    harness = curved_armor_plate(
        "DorsalWingHarness",
        Vector((0.0, -0.120, 1.708 + Z_LIFT)),
        Vector((1.0, 0.0, 0.0)),
        Vector((0.0, -1.0, 0.0)),
        Vector((0.0, 0.0, 1.0)),
        width=0.230,
        height=0.215,
        curve_u=0.026,
        curve_v=0.014,
        ridge=0.026,
        taper_bottom=0.45,
        point_drop=0.058,
        thickness=0.016,
        mat_name="FrostValkyrie_Armor",
        rows=4,
        cols=5,
        smooth=False,
    )
    register(harness, "chest")

    for side, sx in (("l", -1.0), ("r", 1.0)):
        w0 = Vector(JOINTS[f"wing_01_{side}"][0])
        w1 = Vector(JOINTS[f"wing_01_{side}"][1])
        w2 = Vector(JOINTS[f"wing_02_{side}"][1])
        w3 = Vector(JOINTS[f"wing_03_{side}"][1])

        b1, b2, b3 = f"wing_01_{side}", f"wing_02_{side}", f"wing_03_{side}"

        # 1. Articulated Blackened-Iron Wing Spars (3 sculpted ridged steel segments)
        for seg_name, a, b, r0, r1, bone_bind in (
            ("SparInner", w0, w1, 0.036, 0.028, b1),
            ("SparMid", w1, w2, 0.029, 0.022, b2),
            ("SparOuter", w2, w3, 0.023, 0.008, b3),
        ):
            mid = a.lerp(b, 0.5) + Vector((0.0, 0.012, 0.026))
            spar = limb_tube(
                f"Wing{seg_name}_{side}",
                [a, mid, b],
                [r0, (r0 + r1) * 0.52, r1],
                [r0 * 1.15, (r0 + r1) * 0.58, r1 * 1.1],
                8,
                "FrostValkyrie_Armor",
                smooth=False,
            )
            register(spar, bone_bind)

        # Gothic Armored Wing-Elbow & Wing-Wrist Apex Spurs (sharp silhouette accent!)
        elbow_spur = crystal_blade(
            f"WingElbowSpur_{side}",
            w1 + Vector((0.0, 0.008, 0.015)),
            Vector((sx * 0.28, -0.18, 0.94)),
            Vector((0.0, 1.0, 0.0)),
            length=0.145,
            width=0.044,
            thickness=0.022,
            camber=0.010,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.30,
        )
        register(elbow_spur, b1)

        wrist_spur_hi = crystal_blade(
            f"WingWristSpurHi_{side}",
            w2 + Vector((0.0, 0.010, 0.012)),
            Vector((sx * 0.45, -0.14, 0.88)),
            Vector((0.0, 1.0, 0.0)),
            length=0.210,
            width=0.046,
            thickness=0.020,
            camber=0.014,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.28,
        )
        register(wrist_spur_hi, b2)

        wrist_spur_out = crystal_blade(
            f"WingWristSpurOut_{side}",
            w2 + Vector((sx * 0.03, 0.005, -0.005)),
            Vector((sx * 0.84, -0.22, 0.48)),
            Vector((0.0, 1.0, 0.0)),
            length=0.175,
            width=0.038,
            thickness=0.016,
            camber=0.010,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.30,
        )
        register(wrist_spur_out, b3)

        # 2. Primary & Secondary Long Crystalline Ice Flight Feathers (16 lush overlapping blades per wing!)
        for i in range(4):
            t = 0.22 + (i / 3.0) * 0.72
            root = w0.lerp(w1, t) + Vector((0.0, -0.008, -0.010))
            fdir = Vector((sx * (0.06 + 0.16 * t), -0.14 - 0.04 * t, -0.98 + 0.05 * t)).normalized()
            flen = 0.58 + 0.18 * t
            f = crystal_blade(
                f"WingSecInner_{side}_{i}",
                root,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=flen,
                width=0.112 + 0.010 * t,
                thickness=0.021,
                camber=-0.028,
                mat_name="FrostValkyrie_IceGlow",
                peak_t=0.34,
                sweep_side=-sx * 0.032,
            )
            register(f, b1)
            fer = crystal_blade(
                f"WingFerrule1_{side}_{i}",
                root - fdir * 0.015,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=0.125,
                width=0.050,
                thickness=0.027,
                camber=-0.004,
                mat_name="FrostValkyrie_Armor",
                peak_t=0.28,
            )
            register(fer, b1)

        for i in range(6):
            t = 0.06 + (i / 5.0) * 0.88
            root = w1.lerp(w2, t) + Vector((0.0, -0.010, -0.008))
            fdir = Vector((sx * (0.24 + 0.34 * t), -0.16 - 0.05 * t, -0.95 + 0.24 * t)).normalized()
            flen = 0.74 + 0.18 * math.sin(t * math.pi * 0.75)
            f = crystal_blade(
                f"WingSecMid_{side}_{i}",
                root,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=flen,
                width=0.116,
                thickness=0.021,
                camber=-0.034,
                mat_name="FrostValkyrie_IceGlow",
                peak_t=0.32,
                sweep_side=-sx * 0.044,
            )
            register(f, b2)
            fer = crystal_blade(
                f"WingFerrule2_{side}_{i}",
                root - fdir * 0.015,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=0.130,
                width=0.050,
                thickness=0.027,
                camber=-0.004,
                mat_name="FrostValkyrie_Armor",
                peak_t=0.28,
            )
            register(fer, b2)

        outer_specs = [
            (0.05, 0.44, -0.18, -0.88, 0.82, 0.112),
            (0.22, 0.48, -0.18, -0.86, 0.78, 0.106),
            (0.40, 0.52, -0.17, -0.84, 0.70, 0.100),
            (0.58, 0.54, -0.16, -0.83, 0.58, 0.092),
            (0.76, 0.52, -0.15, -0.84, 0.44, 0.082),
            (0.94, 0.40, -0.14, -0.90, 0.28, 0.068),
        ]
        for i, (t, dx, dy, dz, flen, fw) in enumerate(outer_specs):
            root = w2.lerp(w3, t) + Vector((0.0, -0.010, -0.006))
            fdir = Vector((sx * dx, dy, dz)).normalized()
            f = crystal_blade(
                f"WingPrim_{side}_{i}",
                root,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=flen,
                width=fw,
                thickness=0.020,
                camber=-0.032,
                mat_name="FrostValkyrie_IceGlow",
                peak_t=0.30,
                sweep_side=-sx * 0.036,
            )
            register(f, b3)
            fer = crystal_blade(
                f"WingFerrule3_{side}_{i}",
                root - fdir * 0.012,
                fdir,
                Vector((0.0, 1.0, 0.0)),
                length=0.110,
                width=0.046,
                thickness=0.025,
                camber=-0.004,
                mat_name="FrostValkyrie_Armor",
                peak_t=0.28,
            )
            register(fer, b3)

        # 3. Upper Covert Feather Tier (10 overlapping sculpted crystal plumage blades per wing!)
        covert_defs = [
            (b1, w0, w1, 0.28, 0.14, -0.96, 0.31, 0.086),
            (b1, w0, w1, 0.60, 0.22, -0.94, 0.35, 0.090),
            (b1, w0, w1, 0.90, 0.30, -0.92, 0.38, 0.092),
            (b2, w1, w2, 0.18, 0.38, -0.89, 0.40, 0.094),
            (b2, w1, w2, 0.46, 0.46, -0.85, 0.42, 0.094),
            (b2, w1, w2, 0.74, 0.54, -0.80, 0.41, 0.090),
            (b2, w1, w2, 0.96, 0.60, -0.76, 0.38, 0.086),
            (b3, w2, w3, 0.22, 0.64, -0.74, 0.35, 0.080),
            (b3, w2, w3, 0.52, 0.66, -0.72, 0.30, 0.074),
            (b3, w2, w3, 0.80, 0.62, -0.76, 0.24, 0.064),
        ]
        for ci, (cbone, pa, pb, t, cdx, cdz, clen, cw) in enumerate(covert_defs):
            croot = pa.lerp(pb, t) + Vector((0.0, 0.014, -0.012))
            cdir = Vector((sx * cdx, -0.10, cdz)).normalized()
            cov = crystal_blade(
                f"WingCovert_{side}_{ci}",
                croot,
                cdir,
                Vector((0.0, 1.0, 0.0)),
                length=clen,
                width=cw,
                thickness=0.017,
                camber=-0.016,
                mat_name="FrostValkyrie_IceGlow",
                peak_t=0.35,
            )
            register(cov, cbone)


def build_tattered_cloak() -> None:
    """Billowing tattered midnight-indigo war-cloak trailing cleanly below the wings."""
    zl = Z_LIFT
    rows = 14
    cols = 13
    verts: list[Vector] = []
    grid: list[list[int]] = []
    for r in range(rows):
        v = r / (rows - 1)  # 0 at shoulders -> 1 at tattered bottom hem
        half_w = 0.148 + 0.355 * (v ** 0.82)
        z_base = (1.678 + zl) - 1.320 * v
        y_base = -0.118 - 0.135 * v - 0.165 * (v ** 1.65)
        row_idx: list[int] = []
        for c in range(cols):
            u = (c / (cols - 1)) * 2.0 - 1.0
            wrap_y = (1.0 - abs(u)) * (-0.025) + (u * u) * (0.045 * (1.0 - v) - 0.040 * v)
            fold = (
                0.028 * math.sin(u * math.pi * 3.5 + 0.3)
                + 0.014 * math.cos(u * math.pi * 6.0)
            ) * (v ** 1.1)
            tatter_wave = (
                0.145 * abs(math.sin(u * math.pi * 2.5 + 0.45))
                + 0.065 * hash01(c * 2.7 + 1.3)
            )
            hem_drop = (tatter_wave + 0.08 * (1.0 - u * u)) * smoothstep(0.68, 1.0, v)
            x = u * half_w
            y = y_base + wrap_y + fold
            z = z_base - hem_drop
            row_idx.append(len(verts))
            verts.append(Vector((x, y, z)))
        grid.append(row_idx)

    faces: list[tuple[int, ...]] = []
    for r in range(rows - 1):
        for c in range(cols - 1):
            if r == rows - 2 and c in (2, 6, 9):
                continue
            faces.append((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))

    cloak = link_mesh("ValkyrieWarCloak", verts, faces, "FrostValkyrie_Cloth", smooth=True)
    solidify_obj(cloak, 0.010, offset=0.0)

    def skin_cloak(obj: bpy.types.Object) -> None:
        g_ch = obj.vertex_groups.new(name="chest")
        g_c1 = obj.vertex_groups.new(name="cloak_01")
        g_c2 = obj.vertex_groups.new(name="cloak_02")
        for v in obj.data.vertices:
            z = v.co.z - zl
            w_ch = smoothstep(1.38, 1.66, z)
            w_c2 = 1.0 - smoothstep(0.75, 1.18, z)
            w_c1 = max(0.0, 1.0 - w_ch - w_c2)
            tot = w_ch + w_c1 + w_c2
            if tot <= 1e-6:
                w_c1, tot = 1.0, 1.0
            if w_ch > 1e-4:
                g_ch.add([v.index], w_ch / tot, "REPLACE")
            if w_c1 > 1e-4:
                g_c1.add([v.index], w_c1 / tot, "REPLACE")
            if w_c2 > 1e-4:
                g_c2.add([v.index], w_c2 / tot, "REPLACE")

    register(cloak, skin_cloak)

    for side, sx in (("l", -1.0), ("r", 1.0)):
        clasp = crystal_blade(
            f"CloakClasp_{side}",
            Vector((sx * 0.122, 0.068, 1.688 + zl)),
            Vector((-sx * 0.25, 0.20, -0.95)),
            Vector((0.0, 1.0, 0.0)),
            length=0.068,
            width=0.044,
            thickness=0.018,
            camber=0.004,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.42,
        )
        register(clasp, "chest")


def build_glacial_ice_lance() -> None:
    """Gleaming 2.75 m Glacial Ice-Lance rigidly bound to `lance_bone` (child of `hand_r`).

    Butt spike at -1.05 m -> grip at 0.0 m -> barbed frost cross-guard at +0.84 m
    -> elongated diamond-faceted crystalline sapphire spearhead to +1.70 m (total 2.75 m).
    """
    d = LANCE_REST_DIR
    # Build orthonormal lance basis: d = along shaft, u_side = across blade face, u_thick = blade normal
    u_side = d.cross(Vector((0.0, 0.0, 1.0)))
    if u_side.length < 1e-4:
        u_side = Vector((1.0, 0.0, 0.0))
    u_side.normalize()
    u_thick = u_side.cross(d).normalized()

    def lp(along: float, side: float = 0.0, thick: float = 0.0) -> Vector:
        return LANCE_GRIP + d * along + u_side * side + u_thick * thick

    # 1. Slender Octagonal Dark-Iron Rune-Wrapped Shaft + Butt Spike (-1.05..+0.88 m)
    shaft_pts = [
        lp(-1.05),  # needle butt spike tip
        lp(-0.88),  # butt pommel swell
        lp(-0.80),  # pommel collar
        lp(-0.18),  # lower grip collar
        lp(0.00),   # hand grip center
        lp(0.18),   # upper grip collar
        lp(0.76),   # upper shaft
        lp(0.86),   # cross-guard socket swell
    ]
    shaft_r = [0.002, 0.025, 0.015, 0.018, 0.016, 0.019, 0.017, 0.028]
    shaft = limb_tube("IceLanceShaft", shaft_pts, shaft_r, shaft_r, 8, "FrostValkyrie_Armor", smooth=False)
    register(shaft, "lance_bone")

    # Decorative forged-iron collars along the shaft
    for idx, pos_a in enumerate((-0.82, -0.18, 0.18, 0.56, 0.80)):
        ring = limb_tube(
            f"IceLanceRing_{idx}",
            [lp(pos_a - 0.016), lp(pos_a), lp(pos_a + 0.016)],
            [0.020, 0.028, 0.020],
            [0.020, 0.028, 0.020],
            8,
            "FrostValkyrie_Armor",
            smooth=False,
        )
        register(ring, "lance_bone")

    # 2. Ornate Blackened-Iron Collar + Twin Barbed Frost Cross-Guards (+0.82..+1.06 m)
    for sx in (-1.0, 1.0):
        # Forged iron cross-guard wing bracket
        guard_iron = crystal_blade(
            f"LanceGuardIron_{'r' if sx > 0 else 'l'}",
            lp(0.83, sx * 0.015, 0.0),
            (d * 0.46 + u_side * (sx * 0.89)).normalized(),
            u_thick,
            length=0.145,
            width=0.044,
            thickness=0.026,
            camber=0.005,
            mat_name="FrostValkyrie_Armor",
            peak_t=0.35,
        )
        register(guard_iron, "lance_bone")

        # Swept crystalline ice barb extending forward from cross-guard!
        guard_ice = crystal_blade(
            f"LanceGuardIce_{'r' if sx > 0 else 'l'}",
            lp(0.88, sx * 0.068, 0.0),
            (d * 0.86 + u_side * (sx * 0.51)).normalized(),
            u_thick,
            length=0.225,
            width=0.044,
            thickness=0.020,
            camber=0.006,
            mat_name="FrostValkyrie_IceGlow",
            peak_t=0.32,
        )
        register(guard_ice, "lance_bone")

        # Smaller rear-swept ice hook barb for lethal dark-fantasy silhouette
        hook_ice = crystal_blade(
            f"LanceHookIce_{'r' if sx > 0 else 'l'}",
            lp(0.84, sx * 0.055, 0.0),
            (-d * 0.55 + u_side * (sx * 0.84)).normalized(),
            u_thick,
            length=0.115,
            width=0.030,
            thickness=0.016,
            camber=0.003,
            mat_name="FrostValkyrie_IceGlow",
            peak_t=0.35,
        )
        register(hook_ice, "lance_bone")

    # 3. Elongated Diamond-Faceted Crystalline Sapphire Spearhead (+0.85..+1.70 m, 0.85 m blade!)
    spearhead = crystal_blade(
        "IceLanceSpearhead",
        lp(0.85, 0.0, 0.0),
        d,
        u_thick,
        length=0.850,
        width=0.128,
        thickness=0.048,
        camber=0.0,
        mat_name="FrostValkyrie_IceGlow",
        peak_t=0.22,
    )
    register(spearhead, "lance_bone")

    # Secondary faceted crystal edge-fins flanking the spearhead base for dramatic breadth
    for sx in (-1.0, 1.0):
        fin = crystal_blade(
            f"LanceBladeFin_{'r' if sx > 0 else 'l'}",
            lp(0.92, sx * 0.028, 0.0),
            (d * 0.98 + u_side * (sx * 0.16)).normalized(),
            u_thick,
            length=0.360,
            width=0.052,
            thickness=0.024,
            camber=0.0,
            mat_name="FrostValkyrie_IceGlow",
            peak_t=0.28,
        )
        register(fin, "lance_bone")

    # Glowing butt crystal pommel shard
    butt_crystal = crystal_blade(
        "IceLanceButtShard",
        lp(-0.88, 0.0, 0.0),
        -d,
        u_thick,
        length=0.170,
        width=0.038,
        thickness=0.024,
        camber=0.0,
        mat_name="FrostValkyrie_IceGlow",
        peak_t=0.28,
    )
    register(butt_crystal, "lance_bone")


# ---------------------------------------------------------------------------
# Armature, Joining & Skinning Validation


def build_armature() -> bpy.types.Object:
    arm = bpy.data.armatures.new(PREFIX + "Armature")
    rig = bpy.data.objects.new(PREFIX + "Armature", arm)
    bpy.context.collection.objects.link(rig)
    set_active(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    # Topological order so parents exist before children
    pending = dict(JOINTS)
    ordered: list[str] = []
    while pending:
        progressed = False
        for name in list(pending):
            parent_name = PARENTS[name][0]
            if parent_name == "root" or parent_name in ordered:
                ordered.append(name)
                del pending[name]
                progressed = True
        if not progressed:
            raise RuntimeError(f"Cycle in bone hierarchy: {list(pending)}")

    root_b = eb.new("root")
    root_b.head = (0.0, 0.0, 0.0)
    root_b.tail = (0.0, 0.0, 0.16)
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
    """Join all parts preserving per-face smooth/flat shading, then bind & validate skin weights."""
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

    # Normalize & cap weights to max 4 influences; guarantee zero `root` weights
    valid_deform = set(DEFORM_BONES)
    if "root" in mesh_obj.vertex_groups:
        mesh_obj.vertex_groups.remove(mesh_obj.vertex_groups["root"])
    vg_names = [vg.name for vg in mesh_obj.vertex_groups]
    for v in mesh_obj.data.vertices:
        pairs = [
            (g.group, g.weight)
            for g in v.groups
            if g.weight > 1e-6 and vg_names[g.group] in valid_deform
        ]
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
    print(f"VALKYRIE_MESH tris={tris} verts={len(mesh_obj.data.vertices)} mats={len(mesh_obj.data.materials)}")
    assert 7000 <= tris <= 12000, f"Triangle count {tris} outside target 7,000..12,000!"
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
    """Rasterize every triangle of a material slot to (flat_pixel_indices, rest_space_xyz)."""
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
    span = e1 - e0
    if abs(span) < 1e-6:
        span = 1e-6
    t = np.clip((x - e0) / span, 0.0, 1.0)
    return (t * t * (3.0 - 2.0 * t)).astype(np.float32)


def sample_valkyrie_surface(surface: str, pts: np.ndarray) -> dict[str, np.ndarray | None]:
    """Rest-space procedural pigment, height, roughness, metallic & emission fields."""
    tab = forest_surface._table(SEED ^ (len(surface) * 9137))
    x, y, z = pts[:, 0], pts[:, 1], pts[:, 2]
    ax = np.abs(x)
    zl = Z_LIFT
    z0 = z - zl

    if surface == "armor":
        # Sculpted blackened obsidian-iron plate (#1b212b) + crisp narrow tarnished silver filigree
        hammer = forest_surface._fbm3(pts, (14.0, 14.0, 14.0), SEED + 11, tab, 3)
        brush = forest_surface._fbm3(pts, (110.0, 110.0, 18.0), SEED + 19, tab, 2)
        scratch = forest_surface._ridged(forest_surface._fbm3(pts, (48.0, 38.0, 32.0), SEED + 29, tab, 2))
        fine_scratch = _np_smoothstep(0.92, 0.99, scratch)

        # Delicate Nordic chevron filigree ONLY along intentional ornamental trim bands
        chevron_u = np.abs(((ax * 26.0 + z0 * 14.0) % 1.0) - 0.5) * 2.0
        chevron_v = np.abs(((ax * 26.0 - z0 * 14.0) % 1.0) - 0.5) * 2.0
        knot = np.maximum(
            _np_smoothstep(0.84, 0.96, 1.0 - chevron_u),
            _np_smoothstep(0.84, 0.96, 1.0 - chevron_v),
        )
        # Narrow intentional silver-trimmed armor borders (collar, sternum keel, waist belt, pauldrons, helm brow, greave trims)
        trim_band = (
            _np_smoothstep(0.020, 0.004, np.abs(z0 - 1.71))          # gorget/collar rim
            + _np_smoothstep(0.018, 0.004, np.abs(z0 - 1.18))        # belt rim
            + _np_smoothstep(0.018, 0.004, np.abs(z0 - 1.08))        # fauld edge
            + _np_smoothstep(0.018, 0.004, np.abs(z0 - 1.985))       # helm brow crown
            + _np_smoothstep(0.020, 0.004, np.abs(z0 - 0.625))       # knee poleyn crest
            + _np_smoothstep(0.018, 0.004, np.abs(z0 - 0.24))        # ankle greave rim
            + _np_smoothstep(0.022, 0.004, np.abs(z0 - 1.74)) * _np_smoothstep(0.16, 0.28, ax)  # pauldron outer rim
            + _np_smoothstep(0.016, 0.003, ax) * _np_smoothstep(1.36, 1.46, z0) * (1.0 - _np_smoothstep(2.14, 2.22, z0))
        )
        trim_band = np.clip(trim_band, 0.0, 1.0)
        filigree = np.clip(trim_band * (0.42 + 0.58 * knot), 0.0, 1.0)

        # Very subtle frost rime catching micro-crevices only
        rime_noise = forest_surface._fbm3(pts, (22.0, 22.0, 22.0), SEED + 43, tab, 3)
        rime = _np_smoothstep(0.74, 0.90, rime_noise) * _np_smoothstep(0.55, 0.95, 1.0 - hammer) * 0.25

        # Rich blackened obsidian-iron (#171d27 -> #232c3b) so dark armor cuts razor-sharp against white snow!
        steel_dark = np.array([0.068, 0.086, 0.122], dtype=np.float32)
        steel_mid = np.array([0.125, 0.152, 0.202], dtype=np.float32)
        silver = np.array([0.620, 0.720, 0.840], dtype=np.float32)
        frost_c = np.array([0.680, 0.830, 0.950], dtype=np.float32)

        albedo = steel_dark[None, :] + (steel_mid - steel_dark)[None, :] * (0.35 + 0.65 * hammer[:, None])
        albedo *= (0.90 + 0.18 * brush[:, None])
        albedo = albedo + (silver[None, :] - albedo) * np.clip(filigree * 0.86 + fine_scratch * 0.28, 0.0, 0.92)[:, None]
        albedo = albedo + (frost_c[None, :] - albedo) * (rime * 0.40)[:, None]

        # Smooth forged-plate relief (not noisy tinfoil!), crisp etched silver filigree
        height = np.clip(
            0.48 + 0.07 * (hammer - 0.5) + 0.04 * (brush - 0.5) + 0.28 * filigree - 0.12 * fine_scratch + 0.04 * rime,
            0.0,
            1.0,
        )
        roughness = np.clip(
            0.27 - 0.08 * filigree - 0.05 * fine_scratch + 0.06 * (1.0 - hammer) + 0.14 * rime,
            0.18,
            0.44,
        )
        metallic = np.clip(
            0.84 + 0.11 * filigree + 0.04 * fine_scratch - 0.30 * rime,
            0.52,
            0.96,
        )
        return {
            "albedo": np.clip(albedo, 0.0, 1.0).astype(np.float32),
            "height": height.astype(np.float32),
            "roughness": roughness.astype(np.float32),
            "metallic": metallic.astype(np.float32),
            "emission": None,
        }

    if surface == "cloth":
        # Deep storm-indigo (#141d30) woven war-mantle + Nordic silver-frost border + frosted hem!
        warp_noise = forest_surface._fbm3(pts, (8.0, 8.0, 8.0), SEED + 61, tab, 2) - 0.5
        q = pts + (0.008 * warp_noise)[:, None]
        pitch = 0.0032
        wu = np.sin(np.pi * ((q[:, 0] / pitch) % 1.0))
        wv = np.sin(np.pi * ((q[:, 2] / pitch) % 1.0))
        parity = (np.floor(q[:, 0] / pitch).astype(np.int64) + np.floor(q[:, 2] / pitch).astype(np.int64)) & 1
        weave = np.where(parity == 0, 0.65 * wu + 0.35 * wv, 0.65 * wv + 0.35 * wu).astype(np.float32)

        folds = forest_surface._fbm3(pts, (5.5, 5.5, 2.2), SEED + 71, tab, 3)
        slub = forest_surface._fbm3(pts, (95.0, 95.0, 32.0), SEED + 79, tab, 2)

        # Pitch-dark shadow inside helm visor cavity (z0 > 1.88 and y > 0.05)
        in_visor = _np_smoothstep(1.86, 1.92, z0) * _np_smoothstep(0.05, 0.09, y)

        # Trailing war-cloak region (y < -0.16) and lower front tabard region (y > 0.09, z0 < 0.72)
        in_cloak = _np_smoothstep(-0.14, -0.24, y)
        in_tabard = _np_smoothstep(0.09, 0.12, y) * _np_smoothstep(1.12, 1.00, z0)

        # Frosted rime gradient creeping organically UP from the ragged bottom cloak & tabard hem!
        hem_n = forest_surface._fbm3(pts, (12.0, 12.0, 9.0), SEED + 83, tab, 3)
        cloak_frost = _np_smoothstep(0.68, 0.30, z0 + (hem_n - 0.5) * 0.20) * in_cloak
        tabard_frost = _np_smoothstep(0.68, 0.44, z0 + (hem_n - 0.5) * 0.12) * in_tabard
        hem_frost = np.clip(cloak_frost + tabard_frost * 0.65, 0.0, 1.0)

        # Crisp Nordic geometric diamond-chevron silver embroidery along cloak & tabard borders!
        cloak_d = np.abs(z0 - 0.64 + 0.045 * np.cos(x * 7.5))
        cloak_emb_band = _np_smoothstep(0.036, 0.012, cloak_d) * in_cloak
        cloak_rim = (_np_smoothstep(0.008, 0.002, np.abs(cloak_d - 0.030))) * in_cloak
        tabard_d = np.abs(z0 - 0.64 + 0.36 * ax)
        tabard_emb_band = _np_smoothstep(0.026, 0.008, tabard_d) * in_tabard
        tabard_rim = _np_smoothstep(0.007, 0.002, np.abs(tabard_d - 0.022)) * in_tabard
        # Crisp interlocking Nordic diamond/chevron rune stitch pattern
        du = np.abs(((ax * 22.0 + z0 * 22.0) % 1.0) - 0.5) * 2.0
        dv = np.abs(((ax * 22.0 - z0 * 22.0) % 1.0) - 0.5) * 2.0
        diamond = np.maximum(_np_smoothstep(0.76, 0.94, 1.0 - du), _np_smoothstep(0.76, 0.94, 1.0 - dv))
        embroidery = np.clip((cloak_emb_band + tabard_emb_band) * diamond + (cloak_rim + tabard_rim) * 0.85, 0.0, 1.0)

        indigo_deep = np.array([0.036, 0.056, 0.106], dtype=np.float32)
        indigo_mid = np.array([0.068, 0.102, 0.178], dtype=np.float32)   # rich dark storm-indigo #141d30
        indigo_hi = np.array([0.115, 0.165, 0.265], dtype=np.float32)
        silver_emb = np.array([0.560, 0.720, 0.880], dtype=np.float32)
        frost_hem = np.array([0.620, 0.790, 0.940], dtype=np.float32)

        albedo = indigo_deep[None, :] + (indigo_mid - indigo_deep)[None, :] * (0.30 + 0.70 * weave[:, None])
        albedo = albedo + (indigo_hi - albedo) * (0.35 * folds[:, None])
        albedo *= (0.86 + 0.24 * slub[:, None])
        albedo = albedo + (silver_emb[None, :] - albedo) * (embroidery * 0.85)[:, None]
        albedo = albedo + (frost_hem[None, :] - albedo) * (hem_frost * 0.62)[:, None]
        # Darken visor interior cleanly to pitch shadow so glowing cyan eyes blaze!
        albedo *= (1.0 - 0.92 * in_visor)[:, None]

        height = np.clip(
            0.46 + 0.18 * (weave - 0.5) + 0.20 * (folds - 0.5) + 0.08 * (slub - 0.5) + 0.20 * embroidery + 0.10 * hem_frost,
            0.0,
            1.0,
        )
        roughness = np.clip(
            0.84 - 0.06 * weave - 0.14 * embroidery - 0.12 * hem_frost + 0.05 * (1.0 - folds) + 0.08 * in_visor,
            0.72,
            0.94,
        )
        return {
            "albedo": np.clip(albedo, 0.0, 1.0).astype(np.float32),
            "height": height.astype(np.float32),
            "roughness": roughness.astype(np.float32),
            "metallic": None,
            "emission": None,
        }

    if surface == "iceglow":
        # Sleek faceted crystalline ice: deep glacial sapphire roots -> luminous cyan -> razor-white frosted tips!
        # Directional anisotropic crystal striations (NOT blotchy caustics!)
        stri_long = forest_surface._ridged(forest_surface._fbm3(pts, (36.0, 28.0, 5.5), SEED + 101, tab, 3))
        stri_fine = forest_surface._ridged(forest_surface._fbm3(pts, (78.0, 64.0, 14.0), SEED + 109, tab, 2))
        facet_vein = _np_smoothstep(0.86, 0.98, stri_long)
        micro_frost = forest_surface._fbm3(pts, (120.0, 120.0, 120.0), SEED + 113, tab, 2)

        # Clean smooth root-to-tip gradient across wings, lance blade, chest rune & halo!
        # Wing feathers root along the upper spar curve (z_spar(ax)) and drape downward/outward!
        is_wing = _np_smoothstep(0.18, 0.34, ax) * _np_smoothstep(-0.02, -0.10, y)
        # Approximate upper spar height as a function of |x| (0.1 -> 1.62, 0.58 -> 1.94, 1.15 -> 2.04, 1.62 -> 1.72)
        spar_z = 1.62 + zl + 0.44 * np.sin(np.clip((ax - 0.10) / 1.65, 0.0, 1.0) * math.pi * 0.88)
        drop_below_spar = np.clip((spar_z - z) / 0.78, 0.0, 1.0)
        outer_span = np.clip((ax - 0.22) / 1.50, 0.0, 1.0)
        wing_tip_grad = np.clip(drop_below_spar * 0.78 + outer_span * 0.32, 0.0, 1.0)

        # Lance spearhead progress from cross-guard (+0.84 m) to needle tip (+1.70 m)
        lance_along = (
            (x - LANCE_GRIP.x) * LANCE_REST_DIR.x
            + (y - LANCE_GRIP.y) * LANCE_REST_DIR.y
            + (z - LANCE_GRIP.z) * LANCE_REST_DIR.z
        )
        is_lance = _np_smoothstep(0.32, 0.55, y)
        lance_tip_grad = _np_smoothstep(0.82, 1.66, lance_along)

        # Halo shards (high above head, z0 > 2.06)
        is_halo = _np_smoothstep(2.04, 2.12, z0) * (1.0 - is_wing) * (1.0 - is_lance)
        halo_tip_grad = _np_smoothstep(2.14, 2.38, z0)

        # Chest crystal core
        is_chest = (1.0 - np.clip(is_wing + is_lance + is_halo, 0.0, 1.0))
        chest_grad = _np_smoothstep(1.50, 1.66, z0)

        tip_t = np.clip(
            is_wing * wing_tip_grad + is_lance * lance_tip_grad + is_halo * halo_tip_grad + is_chest * (0.35 + 0.50 * chest_grad),
            0.0,
            1.0,
        )
        # Subtle crystalline striation shift along feather/blade length
        tip_t = np.clip(tip_t + 0.09 * (stri_long - 0.5) + 0.05 * (stri_fine - 0.5), 0.0, 1.0)

        sapphire_root = np.array([0.028, 0.145, 0.390], dtype=np.float32)  # rich deep glacial sapphire
        cobalt_mid = np.array([0.085, 0.440, 0.840], dtype=np.float32)     # electric sapphire-azure
        arctic_cyan = np.array([0.320, 0.820, 0.990], dtype=np.float32)    # bright glacial cyan
        frost_tip = np.array([0.880, 0.975, 1.000], dtype=np.float32)      # razor-white frosted crystal tips!

        albedo = sapphire_root[None, :] + (cobalt_mid - sapphire_root)[None, :] * _np_smoothstep(0.05, 0.42, tip_t)[:, None]
        albedo = albedo + (arctic_cyan - albedo) * _np_smoothstep(0.38, 0.74, tip_t)[:, None]
        albedo = albedo + (frost_tip[None, :] - albedo) * _np_smoothstep(0.70, 0.96, tip_t)[:, None]
        albedo = albedo + (frost_tip[None, :] - albedo) * (facet_vein * 0.30)[:, None]

        # Crisp arctic cyan-blue internal glow (rich deep blue roots -> luminous cyan mid -> bright frosty tips!)
        glow_deep = np.array([0.03, 0.24, 0.68], dtype=np.float32)
        glow_cyan = np.array([0.16, 0.74, 1.00], dtype=np.float32)
        glow_tip = np.array([0.64, 0.95, 1.00], dtype=np.float32)
        glow_col = glow_deep[None, :] + (glow_cyan - glow_deep)[None, :] * _np_smoothstep(0.10, 0.65, tip_t)[:, None]
        glow_col = glow_col + (glow_tip[None, :] - glow_col) * _np_smoothstep(0.68, 0.96, tip_t)[:, None]
        em_strength = np.clip(0.16 + 0.46 * tip_t + 0.28 * facet_vein + 0.08 * stri_fine, 0.12, 0.95)
        emission = glow_col * em_strength[:, None]

        height = np.clip(0.48 + 0.18 * (stri_long - 0.5) + 0.12 * (stri_fine - 0.5) + 0.12 * facet_vein + 0.04 * (micro_frost - 0.5), 0.0, 1.0)
        roughness = np.clip(0.050 + 0.075 * tip_t + 0.035 * (1.0 - stri_long) + 0.02 * micro_frost, 0.04, 0.18)
        return {
            "albedo": np.clip(albedo, 0.0, 1.0).astype(np.float32),
            "height": height.astype(np.float32),
            "roughness": roughness.astype(np.float32),
            "metallic": None,
            "emission": np.clip(emission, 0.0, 1.0).astype(np.float32),
        }

    # "eyeglow": Piercing glacial cyan (#58f4ff) eyes & visor runes
    shimmer = forest_surface._fbm3(pts, (85.0, 85.0, 85.0), SEED + 131, tab, 2)
    edge = _np_smoothstep(0.020, 0.068, ax)
    core_c = np.array([0.82, 0.99, 1.00], dtype=np.float32)
    cyan_c = np.array([0.345, 0.957, 1.000], dtype=np.float32)  # #58f4ff
    albedo = cyan_c[None, :] + (core_c - cyan_c)[None, :] * (0.40 + 0.40 * shimmer[:, None] - 0.22 * edge[:, None])
    emission = np.clip(albedo * (0.90 + 0.10 * shimmer[:, None]), 0.0, 1.0)
    height = np.clip(0.50 + 0.10 * (shimmer - 0.5), 0.0, 1.0)
    roughness = np.clip(0.05 + 0.05 * shimmer, 0.04, 0.14)
    return {
        "albedo": np.clip(albedo, 0.0, 1.0).astype(np.float32),
        "height": height.astype(np.float32),
        "roughness": roughness.astype(np.float32),
        "metallic": None,
        "emission": emission.astype(np.float32),
    }


def create_packed_image(name: str, size: int, pixels: np.ndarray, non_color: bool, tex_dir: Path) -> bpy.types.Image:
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
    img.filepath_raw = str(tex_dir / f"{name}.png")
    try:
        img.save()
    except Exception as exc:  # noqa: BLE001
        print("TEX_SAVE_SKIP", name, exc)
    return img


def bake_all_materials(mesh_obj: bpy.types.Object, tex_dir: Path) -> None:
    tex_dir.mkdir(parents=True, exist_ok=True)
    for slot, mat in enumerate(list(mesh_obj.data.materials)):
        spec = MATERIALS[mat.name]
        size = int(spec["size"])
        surface = spec["surface"]
        flat, pts = rasterize_slot(mesh_obj, slot, size)
        assert flat.size > 0, f"Material slot {mat.name} has zero covered texels!"

        sampled = sample_valkyrie_surface(surface, pts)
        albedo = np.zeros((size * size, 3), dtype=np.float32)
        height = np.zeros(size * size, dtype=np.float32)
        rough = np.zeros(size * size, dtype=np.float32)
        metallic = np.zeros(size * size, dtype=np.float32) if spec.get("metallic_map") else None
        emission = np.zeros((size * size, 3), dtype=np.float32) if spec["emissive"] else None
        covered = np.zeros(size * size, dtype=bool)

        albedo[flat] = sampled["albedo"]
        height[flat] = sampled["height"]
        rough[flat] = sampled["roughness"]
        if metallic is not None and sampled["metallic"] is not None:
            metallic[flat] = sampled["metallic"]
        if emission is not None and sampled["emission"] is not None:
            emission[flat] = sampled["emission"]
        covered[flat] = True

        cov2d = covered.reshape(size, size)
        albedo2d = dilate_image(albedo.reshape(size, size, 3), cov2d, 12)
        height2d = dilate_image(height.reshape(size, size, 1), cov2d, 12)[..., 0]
        rough2d = dilate_image(rough.reshape(size, size, 1), cov2d, 12)[..., 0]
        metal2d = (
            dilate_image(metallic.reshape(size, size, 1), cov2d, 12)[..., 0]
            if metallic is not None
            else None
        )
        emiss2d = (
            dilate_image(emission.reshape(size, size, 3), cov2d, 12)
            if emission is not None
            else None
        )

        # CRITICAL Blood Champions Normal Map Row Flip:
        # Blender pixel row 0 is bottom (+V runs upward), whereas forest_surface.normal_map
        # expects top-down rows (+V upward means row 0 is top).
        normals2d = forest_surface.normal_map(height2d[::-1], float(spec["normal"]))[::-1]

        albedo_img = create_packed_image(f"{mat.name}_albedo", size, np.clip(albedo2d, 0.0, 1.0), False, tex_dir)
        normal_img = create_packed_image(f"{mat.name}_normal", size, np.clip(normals2d, 0.0, 1.0), True, tex_dir)

        if metal2d is not None:
            # glTF MetallicRoughness packing: R=1.0, G=Roughness, B=Metallic
            orm = np.ones((size, size, 3), dtype=np.float32)
            orm[..., 1] = np.clip(rough2d, *spec["rough"])
            orm[..., 2] = np.clip(metal2d, 0.0, 1.0)
            mr_img = create_packed_image(f"{mat.name}_mr", size, orm, True, tex_dir)
        else:
            mr_img = create_packed_image(f"{mat.name}_roughness", size, np.clip(rough2d, *spec["rough"]), True, tex_dir)

        emiss_img = (
            create_packed_image(f"{mat.name}_emissive", size, np.clip(emiss2d, 0.0, 1.0), False, tex_dir)
            if emiss2d is not None
            else None
        )

        # Wire Principled BSDF cleanly for glTF 2.0 + Cycles
        if mat.node_tree is None:
            mat.use_nodes = True
        mat.use_backface_culling = not bool(spec.get("double_sided", True))
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        for node in list(nodes):
            if node.type != "OUTPUT_MATERIAL":
                nodes.remove(node)
        out_node = nodes.get("Material Output") or nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.location = (-200, 0)
        bsdf.inputs["Specular IOR Level"].default_value = float(spec["specular"])
        links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

        tex_col = nodes.new("ShaderNodeTexImage")
        tex_col.image = albedo_img
        tex_col.location = (-860, 260)
        links.new(tex_col.outputs["Color"], bsdf.inputs["Base Color"])

        tex_nrm = nodes.new("ShaderNodeTexImage")
        tex_nrm.image = normal_img
        tex_nrm.location = (-860, -240)
        nrm_node = nodes.new("ShaderNodeNormalMap")
        nrm_node.location = (-540, -240)
        nrm_node.inputs["Strength"].default_value = 1.0
        links.new(tex_nrm.outputs["Color"], nrm_node.inputs["Color"])
        links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])

        if metal2d is not None:
            tex_mr = nodes.new("ShaderNodeTexImage")
            tex_mr.image = mr_img
            tex_mr.location = (-860, -540)
            sep = nodes.new("ShaderNodeSeparateColor")
            sep.location = (-540, -540)
            links.new(tex_mr.outputs["Color"], sep.inputs["Color"])
            links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
            links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
        else:
            tex_r = nodes.new("ShaderNodeTexImage")
            tex_r.image = mr_img
            tex_r.location = (-860, -540)
            links.new(tex_r.outputs["Color"], bsdf.inputs["Roughness"])
            bsdf.inputs["Metallic"].default_value = float(spec.get("metallic", 0.0))

        if emiss_img is not None:
            tex_em = nodes.new("ShaderNodeTexImage")
            tex_em.image = emiss_img
            tex_em.location = (-860, 20)
            links.new(tex_em.outputs["Color"], bsdf.inputs["Emission Color"])
            bsdf.inputs["Emission Strength"].default_value = float(spec["emission_strength"])

        print(
            f"VALKYRIE_BAKE {mat.name} size={size} covered={int(np.count_nonzero(cov2d))} "
            f"rough_mean={float(rough2d[cov2d].mean()):.3f}"
            + (f" metal_mean={float(metal2d[cov2d].mean()):.3f}" if metal2d is not None else "")
        )


# ---------------------------------------------------------------------------
# Pose Helpers & 60 Hz Animations


def reset_pose(rig: bpy.types.Object) -> None:
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.location = (0.0, 0.0, 0.0)
        pb.scale = (1.0, 1.0, 1.0)


def world_quat(pitch: float, yaw: float, roll: float) -> Quaternion:
    """World-space rotation (radians): pitch about X (+ pitches nose up/back? Wait:
    In +Y forward, +Z up, +X right:
    +pitch around +X rotates +Y -> +Z (tilts upward / leans back!),
    -pitch around +X rotates +Y -> -Z (leans forward / nods down!).
    +yaw around +Z rotates +X -> +Y (turns left / CCW from above).
    +roll around +Y rotates +Z -> +X (banks right).
    """
    return (
        Quaternion((0.0, 0.0, 1.0), yaw)
        @ Quaternion((0.0, 1.0, 0.0), roll)
        @ Quaternion((1.0, 0.0, 0.0), pitch)
    )


def set_world_delta(rig: bpy.types.Object, bone_name: str, q_world: Quaternion) -> None:
    pb = rig.pose.bones[bone_name]
    rest = pb.bone.matrix_local.to_quaternion()
    pb.rotation_quaternion = rest.inverted() @ q_world @ rest


def set_pelvis_offset(rig: bpy.types.Object, offset: Vector) -> None:
    pb = rig.pose.bones["pelvis"]
    rest = pb.bone.matrix_local.to_quaternion()
    pb.location = rest.inverted() @ offset


def set_chain(rig: bpy.types.Object, bone_name: str, pitch: float, yaw: float, roll: float, parent_q: Quaternion) -> Quaternion:
    """Set bone to achieve exact cumulative world orientation `world_quat(pitch, yaw, roll)`."""
    desired = world_quat(pitch, yaw, roll)
    set_world_delta(rig, bone_name, parent_q.inverted() @ desired)
    return desired


def aim_lance_world(rig: bpy.types.Object, target_dir: Vector, hand_world_q: Quaternion, axial_roll: float = 0.0) -> None:
    """Rotate `lance_bone` (child of `hand_r`) so the Ice-Lance points exactly along `target_dir`."""
    cur_dir = (hand_world_q @ LANCE_REST_DIR).normalized()
    want_dir = target_dir.normalized()
    q_align = cur_dir.rotation_difference(want_dir)
    if abs(axial_roll) > 1e-6:
        q_align = Quaternion(want_dir, axial_roll) @ q_align
    # Convert world delta after hand_world_q into bone-local delta relative to parent
    pb = rig.pose.bones["lance_bone"]
    rest = pb.bone.matrix_local.to_quaternion()
    # Parent already applied hand_world_q, so world rotation of bone is hand_world_q @ local_world_delta
    local_world_delta = hand_world_q.inverted() @ q_align @ hand_world_q
    pb.rotation_quaternion = rest.inverted() @ local_world_delta @ rest


def eval_min_z(mesh_obj: bpy.types.Object) -> float:
    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    ev = mesh_obj.evaluated_get(dg)
    m = ev.to_mesh()
    coords = np.empty(len(m.vertices) * 3, dtype=np.float32)
    m.vertices.foreach_get("co", coords)
    ev.to_mesh_clear()
    return float(coords.reshape(-1, 3)[:, 2].min())


def pose_wings(
    rig: bpy.types.Object,
    chest_q: Quaternion,
    l_angles: list[tuple[float, float, float]],
    r_angles: list[tuple[float, float, float]],
) -> None:
    """Pose 3-segment articulated crystalline wings cleanly in world frame."""
    for side, sx, segs in (("l", -1.0, l_angles), ("r", 1.0, r_angles)):
        acc = chest_q
        for idx, (flap, sweep, twist) in enumerate(segs, 1):
            # flap > 0 lifts wingtip UP (+Z): for right (+X) that is -roll around +Y; for left (-X) that is +roll!
            # sweep > 0 sweeps wingtip BACK (-Y): for right (+X) that is -yaw around +Z; for left (-X) that is +yaw!
            # twist > 0 pitches leading edge UP: +pitch around +X.
            q_seg = world_quat(twist, -sx * sweep, -sx * flap)
            acc = set_chain(rig, f"wing_0{idx}_{side}", twist, -sx * sweep, -sx * flap, acc)
            _ = q_seg


def pose_valkyrie(rig: bpy.types.Object, clip: str, frame: int, total_frames: int) -> None:
    reset_pose(rig)
    duration = total_frames / FPS
    t = frame / FPS
    phase = frame / total_frames  # Exact 0.0 at frame 0 and 1.0 at frame total_frames!
    cyc = phase * math.tau

    if clip == "idle":
        # Regal poised hover: slow majestic wingbeat, gentle aerodynamic lift, lance poised diagonally
        beat = math.sin(cyc)
        hover_z = 0.095 + 0.048 * math.sin(cyc - 0.65)
        sway_x = 0.014 * math.sin(cyc * 0.5 * 2.0)  # full 1-cycle smooth loop
        set_pelvis_offset(rig, Vector((sway_x, 0.0, hover_z)))

        pel_q = set_chain(rig, "pelvis", -0.04 + 0.025 * math.sin(cyc - 0.4), 0.03 * math.sin(cyc), 0.02 * math.sin(cyc), Quaternion())
        s1_q = set_chain(rig, "spine_01", -0.02 + 0.02 * beat, 0.04 * math.sin(cyc), 0.015 * math.sin(cyc), pel_q)
        s2_q = set_chain(rig, "spine_02", 0.01 + 0.025 * beat, 0.03 * math.sin(cyc), 0.01 * math.sin(cyc), s1_q)
        ch_q = set_chain(rig, "chest", 0.04 + 0.03 * beat, -0.02 + 0.03 * math.sin(cyc), 0.0, s2_q)
        nk_q = set_chain(rig, "neck_01", 0.02 - 0.015 * beat, 0.04 * math.sin(cyc + 0.4), 0.0, ch_q)
        set_chain(rig, "head", -0.03 - 0.02 * beat, 0.11 * math.sin(cyc + 0.3), -0.02 * math.sin(cyc), nk_q)

        # Majestic slow wingbeat with cascading lag across wing_01 -> wing_02 -> wing_03
        w_segs = [
            (0.28 * math.sin(cyc) + 0.12, 0.16 + 0.12 * math.cos(cyc), 0.08 * math.sin(cyc - 0.3)),
            (0.46 * math.sin(cyc - 0.50) + 0.08, 0.24 + 0.16 * math.cos(cyc - 0.45), 0.12 * math.sin(cyc - 0.6)),
            (0.62 * math.sin(cyc - 1.00) + 0.02, 0.32 + 0.18 * math.cos(cyc - 0.90), 0.14 * math.sin(cyc - 0.9)),
        ]
        pose_wings(rig, ch_q, w_segs, w_segs)

        # Gracefully suspended armored legs (right slightly forward-flexed, left trailed slightly lower)
        tl = set_chain(rig, "thigh_l", -0.18 + 0.05 * math.sin(cyc - 0.8), 0.06, -0.08, pel_q)
        sl = set_chain(rig, "shin_l", -0.44 + 0.06 * math.sin(cyc - 1.2), 0.04, -0.05, tl)
        set_chain(rig, "foot_l", -0.68 + 0.05 * math.sin(cyc - 1.5), 0.04, -0.04, sl)

        tr = set_chain(rig, "thigh_r", 0.22 + 0.06 * math.sin(cyc - 0.5), -0.08, 0.09, pel_q)
        sr = set_chain(rig, "shin_r", -0.36 + 0.07 * math.sin(cyc - 1.0), -0.06, 0.06, tr)
        set_chain(rig, "foot_r", -0.62 + 0.05 * math.sin(cyc - 1.3), -0.04, 0.04, sr)

        # Left arm poised gracefully outward for balance
        cl_l = set_chain(rig, "clavicle_l", 0.02, 0.04, 0.05 * beat, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", -0.08 + 0.05 * math.sin(cyc - 0.4), 0.14, 0.24 + 0.06 * beat, cl_l)
        la_l = set_chain(rig, "lower_arm_l", 0.22 + 0.06 * math.sin(cyc - 0.7), 0.12, 0.18, ua_l)
        set_chain(rig, "hand_l", 0.14, 0.08, 0.10, la_l)

        # Right arm holds Glacial Ice-Lance poised diagonally at her side
        cl_r = set_chain(rig, "clavicle_r", 0.02, -0.04, -0.04 * beat, ch_q)
        ua_r = set_chain(rig, "upper_arm_r", 0.08 + 0.04 * math.sin(cyc - 0.3), -0.10, -0.16 - 0.04 * beat, cl_r)
        la_r = set_chain(rig, "lower_arm_r", 0.24 + 0.05 * math.sin(cyc - 0.6), -0.06, -0.10, ua_r)
        ha_r = set_chain(rig, "hand_r", 0.18, -0.04, -0.06, la_r)
        aim_lance_world(rig, Vector((-0.22, 0.86, 0.46 + 0.05 * math.sin(cyc - 0.6))), ha_r)

        # Billowing cloak gently rippling from wing downdraft
        ck1 = set_chain(rig, "cloak_01", -0.22 + 0.09 * math.sin(cyc - 0.6), 0.0, 0.03 * math.sin(cyc), ch_q)
        set_chain(rig, "cloak_02", -0.34 + 0.16 * math.sin(cyc - 1.3), 0.0, 0.05 * math.sin(cyc - 0.6), ck1)

    elif clip == "walk":
        # Smooth patrolling glide-hover, steady deep wingbeats
        beat = math.sin(cyc)
        hover_z = 0.12 + 0.075 * math.sin(cyc - 0.60)
        set_pelvis_offset(rig, Vector((0.0, 0.03 * math.sin(cyc - 0.2), hover_z)))

        pel_q = set_chain(rig, "pelvis", -0.26 + 0.04 * beat, 0.0, 0.03 * math.sin(cyc), Quaternion())
        s1_q = set_chain(rig, "spine_01", -0.28 + 0.04 * beat, 0.0, 0.02 * math.sin(cyc), pel_q)
        s2_q = set_chain(rig, "spine_02", -0.24 + 0.05 * beat, 0.0, 0.0, s1_q)
        ch_q = set_chain(rig, "chest", -0.20 + 0.05 * beat, -0.04, 0.0, s2_q)
        nk_q = set_chain(rig, "neck_01", -0.04, 0.0, 0.0, ch_q)
        set_chain(rig, "head", 0.04 - 0.02 * beat, 0.04 * math.sin(cyc), 0.0, nk_q)

        # Steady deeper patrolling wingbeats
        w_segs = [
            (0.46 * math.sin(cyc) + 0.14, 0.24 + 0.18 * math.cos(cyc), -0.10 + 0.14 * math.sin(cyc - 0.3)),
            (0.72 * math.sin(cyc - 0.55) + 0.08, 0.34 + 0.22 * math.cos(cyc - 0.50), -0.12 + 0.18 * math.sin(cyc - 0.6)),
            (0.92 * math.sin(cyc - 1.05), 0.44 + 0.24 * math.cos(cyc - 0.95), -0.12 + 0.22 * math.sin(cyc - 0.9)),
        ]
        pose_wings(rig, ch_q, w_segs, w_segs)

        # Legs trailing gracefully in glide
        tl = set_chain(rig, "thigh_l", -0.34 + 0.06 * math.sin(cyc - 0.7), 0.05, -0.07, pel_q)
        sl = set_chain(rig, "shin_l", -0.64 + 0.08 * math.sin(cyc - 1.2), 0.03, -0.04, tl)
        set_chain(rig, "foot_l", -0.92 + 0.06 * math.sin(cyc - 1.6), 0.02, -0.03, sl)

        tr = set_chain(rig, "thigh_r", -0.16 + 0.07 * math.sin(cyc - 0.4), -0.06, 0.08, pel_q)
        sr = set_chain(rig, "shin_r", -0.52 + 0.08 * math.sin(cyc - 1.0), -0.04, 0.05, tr)
        set_chain(rig, "foot_r", -0.84 + 0.06 * math.sin(cyc - 1.4), -0.02, 0.03, sr)

        # Arms: left swept gracefully back, right carrying lance forward-streamlined
        cl_l = set_chain(rig, "clavicle_l", -0.05, 0.10, 0.08, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", -0.38 + 0.07 * beat, 0.22, 0.30, cl_l)
        la_l = set_chain(rig, "lower_arm_l", -0.12 + 0.08 * beat, 0.16, 0.22, ua_l)
        set_chain(rig, "hand_l", -0.16, 0.10, 0.12, la_l)

        cl_r = set_chain(rig, "clavicle_r", -0.06, -0.06, -0.04, ch_q)
        ua_r = set_chain(rig, "upper_arm_r", -0.10 + 0.05 * beat, -0.10, -0.16, cl_r)
        la_r = set_chain(rig, "lower_arm_r", 0.12 + 0.06 * beat, -0.04, -0.10, ua_r)
        ha_r = set_chain(rig, "hand_r", 0.06, 0.0, -0.04, la_r)
        aim_lance_world(rig, Vector((-0.08, 0.98, 0.12 + 0.04 * math.sin(cyc - 0.5))), ha_r)

        ck1 = set_chain(rig, "cloak_01", -0.52 + 0.11 * math.sin(cyc - 0.5), 0.0, 0.03 * math.sin(cyc), ch_q)
        set_chain(rig, "cloak_02", -0.78 + 0.18 * math.sin(cyc - 1.2), 0.0, 0.05 * math.sin(cyc - 0.7), ck1)

    elif clip == "run":
        # Swift banked flanking flight: aggressive forward dive-glide, powerful wing sweep, streaming cloak!
        beat = math.sin(cyc)
        bank = 0.13 * math.sin(cyc)
        hover_z = 0.14 + 0.095 * math.sin(cyc - 0.55)
        set_pelvis_offset(rig, Vector((0.03 * math.sin(cyc), 0.045 * math.sin(cyc - 0.2), hover_z)))

        pel_q = set_chain(rig, "pelvis", -0.50 + 0.05 * beat, 0.0, bank * 0.85, Quaternion())
        s1_q = set_chain(rig, "spine_01", -0.54 + 0.05 * beat, 0.0, bank * 0.95, pel_q)
        s2_q = set_chain(rig, "spine_02", -0.52 + 0.06 * beat, -0.04, bank, s1_q)
        ch_q = set_chain(rig, "chest", -0.46 + 0.06 * beat, -0.08, bank, s2_q)
        nk_q = set_chain(rig, "neck_01", -0.14, 0.0, bank * 0.5, ch_q)
        set_chain(rig, "head", 0.08 - 0.03 * beat, 0.04, bank * 0.25, nk_q)

        # Powerful sweeping wingbeats with strong back-sweep
        w_l = [
            (0.62 * math.sin(cyc) + 0.12, 0.36 + 0.24 * math.cos(cyc), -0.22 + 0.18 * math.sin(cyc - 0.3)),
            (0.92 * math.sin(cyc - 0.55) + 0.04, 0.48 + 0.28 * math.cos(cyc - 0.50), -0.24 + 0.22 * math.sin(cyc - 0.6)),
            (1.12 * math.sin(cyc - 1.05) - 0.04, 0.60 + 0.28 * math.cos(cyc - 0.95), -0.22 + 0.26 * math.sin(cyc - 0.9)),
        ]
        pose_wings(rig, ch_q, w_l, w_l)

        # Streamlined swept-back legs
        tl = set_chain(rig, "thigh_l", -0.58 + 0.06 * math.sin(cyc - 0.7), 0.04, -0.06 + bank * 0.5, pel_q)
        sl = set_chain(rig, "shin_l", -0.92 + 0.07 * math.sin(cyc - 1.2), 0.02, -0.04 + bank * 0.4, tl)
        set_chain(rig, "foot_l", -1.24 + 0.06 * math.sin(cyc - 1.6), 0.0, -0.03 + bank * 0.3, sl)

        tr = set_chain(rig, "thigh_r", -0.44 + 0.06 * math.sin(cyc - 0.4), -0.05, 0.07 + bank * 0.5, pel_q)
        sr = set_chain(rig, "shin_r", -0.82 + 0.07 * math.sin(cyc - 1.0), -0.03, 0.05 + bank * 0.4, tr)
        set_chain(rig, "foot_r", -1.16 + 0.06 * math.sin(cyc - 1.4), 0.0, 0.03 + bank * 0.3, sr)

        # Left arm swept sharply astern; right arm couching Ice-Lance straight forward-downward
        cl_l = set_chain(rig, "clavicle_l", -0.14, 0.16, 0.12 + bank, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", -0.78 + 0.08 * beat, 0.28, 0.36 + bank, cl_l)
        la_l = set_chain(rig, "lower_arm_l", -0.62 + 0.09 * beat, 0.20, 0.24 + bank, ua_l)
        set_chain(rig, "hand_l", -0.70, 0.14, 0.16 + bank, la_l)

        cl_r = set_chain(rig, "clavicle_r", -0.12, -0.08, -0.06 + bank, ch_q)
        ua_r = set_chain(rig, "upper_arm_r", -0.32 + 0.05 * beat, -0.12, -0.18 + bank, cl_r)
        la_r = set_chain(rig, "lower_arm_r", -0.06 + 0.06 * beat, -0.04, -0.10 + bank, ua_r)
        ha_r = set_chain(rig, "hand_r", -0.12, 0.0, -0.05 + bank, la_r)
        aim_lance_world(rig, Vector((-0.04, 0.98, -0.16 + 0.04 * math.sin(cyc - 0.5))), ha_r)

        # Cloak streaming almost horizontally behind her in the wind!
        ck1 = set_chain(rig, "cloak_01", -0.92 + 0.12 * math.sin(cyc - 0.45), 0.0, bank * 0.8, ch_q)
        set_chain(rig, "cloak_02", -1.22 + 0.20 * math.sin(cyc - 1.15), 0.0, bank * 1.1, ck1)

    elif clip == "attack":
        # HOVERING ICE-LANCE THROW (1.25 s, impact release at 0.62 s / frame 37)
        # Windup (0.00..0.52 s): flare wings wide & rise, draw right arm & ice-lance high/back, left hand aims down!
        # Throw  (0.52..0.62 s): explosive torso & arm whip forward-downward releasing lance at 0.62 s!
        # Follow (0.62..1.25 s): dramatic follow-through & wing recovery back to regal hover!
        cock = keyed(t, [(0.0, 0.0), (0.14, 0.45), (0.38, 0.92), (0.50, 1.00), (0.57, 0.25), (0.62, 0.0), (1.25, 0.0)])
        throw = keyed(t, [(0.0, 0.0), (0.50, 0.0), (0.58, 0.65), (0.62, 1.00), (0.72, 0.92), (0.94, 0.30), (1.25, 0.0)])
        flare = keyed(t, [(0.0, 0.0), (0.16, 0.72), (0.46, 1.00), (0.62, 0.35), (0.85, 0.60), (1.25, 0.0)])

        hover_z = 0.095 + 0.22 * cock + 0.08 * throw - 0.04 * smoothstep(0.62, 0.90, t) * (1.0 - smoothstep(0.90, 1.25, t))
        surge_y = -0.10 * cock + 0.14 * throw
        set_pelvis_offset(rig, Vector((0.0, surge_y, hover_z)))

        # Torso coils dramatically right during cock-back, snaps violently forward-left on release!
        yaw_body = -0.82 * cock + 0.56 * throw
        pitch_body = 0.22 * cock - 0.36 * throw
        roll_body = -0.14 * cock + 0.18 * throw

        pel_q = set_chain(rig, "pelvis", pitch_body * 0.35 - 0.04, yaw_body * 0.42, roll_body * 0.4, Quaternion())
        s1_q = set_chain(rig, "spine_01", pitch_body * 0.58 - 0.02, yaw_body * 0.65, roll_body * 0.6, pel_q)
        s2_q = set_chain(rig, "spine_02", pitch_body * 0.80, yaw_body * 0.85, roll_body * 0.8, s1_q)
        ch_q = set_chain(rig, "chest", pitch_body + 0.03, yaw_body, roll_body, s2_q)
        nk_q = set_chain(rig, "neck_01", pitch_body * 0.35, yaw_body * 0.35, roll_body * 0.3, ch_q)
        # Eyes lock coldly onto target below throughout the entire throw!
        set_chain(rig, "head", -0.20 * cock - 0.24 * throw - 0.04, -0.06 * cock + 0.06 * throw, 0.0, nk_q)

        # Wings flare WIDE & high to brake/rise during windup, then sweep back forcefully on throw!
        w_l = [
            (0.42 * flare - 0.24 * throw + 0.12, -0.14 * cock + 0.48 * throw + 0.14, 0.18 * cock - 0.16 * throw),
            (0.54 * flare - 0.32 * throw + 0.06, -0.10 * cock + 0.62 * throw + 0.22, 0.22 * cock - 0.20 * throw),
            (0.62 * flare - 0.40 * throw, -0.04 * cock + 0.74 * throw + 0.30, 0.24 * cock - 0.24 * throw),
        ]
        w_r = [
            (0.46 * flare - 0.14 * throw + 0.12, 0.26 * cock + 0.36 * throw + 0.14, 0.20 * cock - 0.14 * throw),
            (0.58 * flare - 0.20 * throw + 0.06, 0.36 * cock + 0.48 * throw + 0.22, 0.24 * cock - 0.18 * throw),
            (0.66 * flare - 0.26 * throw, 0.44 * cock + 0.58 * throw + 0.30, 0.26 * cock - 0.20 * throw),
        ]
        pose_wings(rig, ch_q, w_l, w_r)

        # Suspended combat legs: scissored athletically for airborne javelin torque!
        tl = set_chain(rig, "thigh_l", 0.34 * cock - 0.32 * throw - 0.16, 0.08, -0.10, pel_q)
        sl = set_chain(rig, "shin_l", -0.26 * cock - 0.58 * throw - 0.42, 0.04, -0.06, tl)
        set_chain(rig, "foot_l", -0.58 - 0.22 * throw, 0.02, -0.04, sl)

        tr = set_chain(rig, "thigh_r", -0.34 * cock + 0.36 * throw + 0.18, -0.10, 0.12, pel_q)
        sr = set_chain(rig, "shin_r", -0.68 * cock - 0.24 * throw - 0.34, -0.06, 0.08, tr)
        set_chain(rig, "foot_r", -0.66 - 0.20 * cock, -0.04, 0.04, sr)

        # LEFT ARM: aims straight forward-downward at the floor target during windup,
        # then whips back to left hip on release for fierce rotational snap!
        cl_l = set_chain(rig, "clavicle_l", 0.08 * cock - 0.14 * throw, -0.18 * cock + 0.30 * throw, 0.08 * cock, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", 1.12 * cock - 0.68 * throw - 0.06, -0.22 * cock + 0.46 * throw + 0.12, 0.26 * (1.0 - cock) + 0.38 * throw, cl_l)
        la_l = set_chain(rig, "lower_arm_l", 0.88 * cock - 0.36 * throw + 0.20, -0.12 * cock + 0.32 * throw + 0.10, 0.14, ua_l)
        set_chain(rig, "hand_l", 0.72 * cock - 0.30 * throw + 0.12, -0.08 * cock + 0.18 * throw, 0.08, la_l)

        # RIGHT ARM (Throwing Arm — `hand_r`!):
        # Windup: poised HIGH & WIDE outside her right shoulder/helm like an Olympic/mythic Valkyrie
        # javelin-thrower (zero crossing across face!), then whips explosively overhead-forward at 0.62 s!
        cl_r = set_chain(rig, "clavicle_r", 0.24 * cock - 0.18 * throw, -0.32 * cock + 0.38 * throw, -0.35 * cock + 0.12 * throw, ch_q)
        ua_r = set_chain(
            rig,
            "upper_arm_r",
            -0.38 * cock + 1.88 * throw + 0.08,
            -0.36 * cock + 0.42 * throw - 0.10,
            -1.72 * cock - 0.32 * throw - 0.16,
            cl_r,
        )
        la_r = set_chain(
            rig,
            "lower_arm_r",
            0.55 * cock + 1.15 * throw + 0.22,
            -0.28 * cock + 0.30 * throw - 0.06,
            -0.92 * cock - 0.18 * throw - 0.10,
            ua_r,
        )
        ha_r = set_chain(
            rig,
            "hand_r",
            0.48 * cock + 0.92 * throw + 0.16,
            -0.22 * cock + 0.22 * throw - 0.04,
            -0.78 * cock - 0.12 * throw - 0.06,
            la_r,
        )

        # Aim gleaming Ice-Lance dead-straight along the fierce downward throw vector!
        idle_dir = Vector((-0.22, 0.86, 0.46)).normalized()
        aim_dir = Vector((-0.02, 0.93, -0.36)).normalized()
        release_dir = Vector((0.02, 0.88, -0.47)).normalized()
        lance_dir = idle_dir.lerp(aim_dir, cock).lerp(release_dir, throw).normalized()
        aim_lance_world(rig, lance_dir, ha_r)

        # Dramatic cloak snap on throw
        ck1 = set_chain(rig, "cloak_01", -0.20 - 0.38 * throw + 0.10 * cock, yaw_body * 0.65, roll_body * 0.7, ch_q)
        set_chain(rig, "cloak_02", -0.32 - 0.62 * throw + 0.06 * cock, yaw_body * 0.45, roll_body * 0.9, ck1)

    elif clip == "hit":
        # Airborne recoil tuck (0.42 s): crisp impact snap at 0.09 s, aerodynamic recovery
        snap = keyed(t, [(0.0, 0.0), (0.08, 1.0), (0.16, 0.72), (0.30, 0.20), (0.42, 0.0)])
        set_pelvis_offset(rig, Vector((0.02 * snap, -0.11 * snap, 0.095 + 0.065 * snap)))

        pel_q = set_chain(rig, "pelvis", 0.20 * snap - 0.04, 0.14 * snap, -0.12 * snap, Quaternion())
        s1_q = set_chain(rig, "spine_01", 0.34 * snap - 0.02, 0.22 * snap, -0.18 * snap, pel_q)
        s2_q = set_chain(rig, "spine_02", 0.44 * snap, 0.28 * snap, -0.20 * snap, s1_q)
        ch_q = set_chain(rig, "chest", 0.52 * snap + 0.03, 0.30 * snap, -0.22 * snap, s2_q)
        nk_q = set_chain(rig, "neck_01", 0.62 * snap, 0.24 * snap, -0.16 * snap, ch_q)
        set_chain(rig, "head", 0.70 * snap, 0.20 * snap, -0.10 * snap, nk_q)

        # Wings tuck sharply inward & slightly upward defensively!
        w_l = [
            (0.45 * snap + 0.12, -0.24 * snap + 0.16, 0.22 * snap),
            (0.76 * snap + 0.06, -0.40 * snap + 0.24, 0.28 * snap),
            (0.95 * snap, -0.52 * snap + 0.32, 0.32 * snap),
        ]
        w_r = [
            (0.38 * snap + 0.12, -0.16 * snap + 0.16, 0.18 * snap),
            (0.68 * snap + 0.06, -0.32 * snap + 0.24, 0.24 * snap),
            (0.86 * snap, -0.44 * snap + 0.32, 0.28 * snap),
        ]
        pose_wings(rig, ch_q, w_l, w_r)

        # Legs tuck sharply upward in airborne recoil
        tl = set_chain(rig, "thigh_l", 0.56 * snap - 0.16, 0.08, -0.10, pel_q)
        sl = set_chain(rig, "shin_l", -0.82 * snap - 0.42, 0.04, -0.06, tl)
        set_chain(rig, "foot_l", -0.88 * snap - 0.65, 0.02, -0.04, sl)

        tr = set_chain(rig, "thigh_r", 0.72 * snap + 0.18, -0.08, 0.10, pel_q)
        sr = set_chain(rig, "shin_r", -0.78 * snap - 0.34, -0.04, 0.06, tr)
        set_chain(rig, "foot_r", -0.84 * snap - 0.60, -0.02, 0.04, sr)

        cl_l = set_chain(rig, "clavicle_l", 0.15 * snap, -0.18 * snap, 0.12 * snap, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", 0.48 * snap - 0.08, -0.35 * snap + 0.14, 0.42 * snap + 0.22, cl_l)
        la_l = set_chain(rig, "lower_arm_l", 0.85 * snap + 0.20, -0.42 * snap + 0.10, 0.28 * snap + 0.16, ua_l)
        set_chain(rig, "hand_l", 0.78 * snap + 0.12, -0.30 * snap, 0.15 * snap, la_l)

        cl_r = set_chain(rig, "clavicle_r", 0.18 * snap, 0.15 * snap, -0.10 * snap, ch_q)
        ua_r = set_chain(rig, "upper_arm_r", 0.38 * snap + 0.08, 0.28 * snap - 0.10, -0.36 * snap - 0.16, cl_r)
        la_r = set_chain(rig, "lower_arm_r", 0.72 * snap + 0.22, 0.35 * snap - 0.06, -0.22 * snap - 0.10, ua_r)
        ha_r = set_chain(rig, "hand_r", 0.65 * snap + 0.16, 0.24 * snap, -0.12 * snap, la_r)
        aim_lance_world(rig, Vector((-0.26, 0.78, 0.56 + 0.18 * snap)).normalized(), ha_r)

        ck1 = set_chain(rig, "cloak_01", 0.25 * snap - 0.20, 0.18 * snap, -0.14 * snap, ch_q)
        set_chain(rig, "cloak_02", 0.40 * snap - 0.32, 0.28 * snap, -0.20 * snap, ck1)

    elif clip == "death":
        # Aerial collapse: wings fold/shatter downward, Valkyrie spirals & drops prone onto the ice!
        shock = keyed(t, [(0.0, 0.0), (0.14, 1.0), (0.34, 0.45), (0.65, 0.0), (1.15, 0.0)])
        fall = smoothstep(0.16, 0.86, t)
        bounce = keyed(t, [(0.0, 0.0), (0.80, 0.0), (0.88, 1.0), (0.98, 0.0), (1.15, 0.0)])
        settle = smoothstep(0.68, 0.96, t)

        # Spiral forward-prone fall onto the glacier ice
        pitch_pel = 0.34 * shock - 1.48 * fall + 0.05 * bounce
        roll_pel = -0.22 * shock + 0.32 * fall
        yaw_pel = 0.26 * shock - 0.42 * fall

        pel_q = set_chain(rig, "pelvis", pitch_pel, yaw_pel, roll_pel, Quaternion())
        s1_q = set_chain(rig, "spine_01", pitch_pel + 0.12 * shock - 0.06 * fall, yaw_pel * 0.9, roll_pel * 0.9, pel_q)
        s2_q = set_chain(rig, "spine_02", pitch_pel + 0.22 * shock - 0.08 * fall, yaw_pel * 0.8, roll_pel * 0.8, s1_q)
        ch_q = set_chain(rig, "chest", pitch_pel + 0.30 * shock - 0.04 * fall, yaw_pel * 0.72, roll_pel * 0.75, s2_q)
        nk_q = set_chain(rig, "neck_01", pitch_pel + 0.38 * shock + 0.08 * fall, yaw_pel * 0.55, roll_pel * 0.5, ch_q)
        set_chain(rig, "head", pitch_pel + 0.48 * shock + 0.18 * fall, yaw_pel * 0.35 + 0.24 * fall, roll_pel * 0.4 + 0.30 * fall, nk_q)

        # Left wing crumples first; right wing struggles briefly then collapses FLAT & DRAPED
        # horizontally across the glacier beside her prone body (max height ~0.55 m, zero stilts!).
        fail_l = smoothstep(0.06, 0.72, t)
        fail_r = smoothstep(0.20, 0.84, t)
        strug_r = keyed(t, [(0.0, 0.0), (0.16, 0.48), (0.34, -0.18), (0.60, 0.0), (1.15, 0.0)])

        # Lower wing_01/02 spar pitch to lie flat horizontal (rest wing_01 rises +0.59 rad -> flap -0.52 flattens it!)
        w_l = [
            (0.12 - 0.56 * fail_l, 0.16 + 0.72 * fail_l, -1.52 * fail_l),
            (0.06 - 0.24 * fail_l, 0.24 + 0.92 * fail_l, -1.56 * fail_l),
            (0.00 + 0.22 * fail_l, 0.32 + 1.08 * fail_l, -1.58 * fail_l),
        ]
        w_r = [
            (0.12 + strug_r - 0.54 * fail_r, 0.16 + 0.64 * fail_r, -1.50 * fail_r),
            (0.06 + strug_r * 0.7 - 0.22 * fail_r, 0.24 + 0.84 * fail_r, -1.54 * fail_r),
            (0.00 + 0.24 * fail_r, 0.32 + 1.00 * fail_r, -1.56 * fail_r),
        ]
        pose_wings(rig, ch_q, w_l, w_r)

        # Legs collapse flat behind her prone body
        tl = set_chain(rig, "thigh_l", pitch_pel - 0.10 + 0.08 * fall, yaw_pel, roll_pel - 0.14 * fall, pel_q)
        sl = set_chain(rig, "shin_l", pitch_pel - 0.22 + 0.14 * fall, yaw_pel, roll_pel - 0.08 * fall, tl)
        set_chain(rig, "foot_l", pitch_pel - 0.34 + 0.12 * fall, yaw_pel, roll_pel, sl)

        tr = set_chain(rig, "thigh_r", pitch_pel + 0.04 + 0.08 * fall, yaw_pel, roll_pel + 0.16 * fall, pel_q)
        sr = set_chain(rig, "shin_r", pitch_pel - 0.18 + 0.16 * fall, yaw_pel, roll_pel + 0.08 * fall, tr)
        set_chain(rig, "foot_r", pitch_pel - 0.30 + 0.14 * fall, yaw_pel, roll_pel, sr)

        # Arms sprawl COMPLETELY FLAT HORIZONTALLY on the glacier ice beside her head/shoulders!
        # (Rest upper_arm points -Z -> roll +-1.42 lifts it horizontally out to +-X;
        #  rest lower_arm points +Y/-Z at 45 deg -> pitch +0.62 levels it cleanly parallel to the ice!)
        cl_l = set_chain(rig, "clavicle_l", -0.15 * fall, yaw_pel * 0.7, roll_pel * 0.5, ch_q)
        ua_l = set_chain(rig, "upper_arm_l", -0.10 * fall, yaw_pel - 0.45 * fall, 1.44 * fall + 0.20 * (1.0 - fall), cl_l)
        la_l = set_chain(rig, "lower_arm_l", 0.62 * fall + 0.20 * (1.0 - fall), yaw_pel + 0.55 * fall, 0.15 * fall, ua_l)
        set_chain(rig, "hand_l", 0.62 * fall, yaw_pel + 0.55 * fall, 0.10 * fall, la_l)

        cl_r = set_chain(rig, "clavicle_r", -0.15 * fall, yaw_pel * 0.7, roll_pel * 0.5, ch_q)
        ua_r = set_chain(rig, "upper_arm_r", -0.10 * fall, yaw_pel + 0.45 * fall, -1.44 * fall - 0.16 * (1.0 - fall), cl_r)
        la_r = set_chain(rig, "lower_arm_r", 0.62 * fall + 0.20 * (1.0 - fall), yaw_pel - 0.55 * fall, -0.15 * fall, ua_r)
        ha_r = set_chain(rig, "hand_r", 0.62 * fall, yaw_pel - 0.55 * fall, -0.10 * fall, la_r)

        # Keep the Glacial Ice-Lance lying cleanly parallel to the ice right beside her sprawled hand!
        start_dir = Vector((-0.22, 0.86, 0.46)).normalized()
        flat_dir = Vector((0.36, 0.93, 0.00)).normalized()
        aim_lance_world(rig, start_dir.lerp(flat_dir, fall).normalized(), ha_r)

        # Cloak drapes smoothly over her fallen back
        ck1 = set_chain(rig, "cloak_01", pitch_pel + 0.18 * fall, yaw_pel * 0.8, roll_pel * 0.8, ch_q)
        set_chain(rig, "cloak_02", pitch_pel + 0.26 * fall, yaw_pel * 0.8, roll_pel * 0.8, ck1)

        # Exact evaluated-skin grounding on `pelvis` ONLY (`root` never moves!):
        # Guarantee `min_z >= 0.015 m` during fall and clean prone landing right on `z = 0.015 m`!
        base_z = 0.095 - 0.96 * fall + 0.045 * bounce
        set_pelvis_offset(rig, Vector((0.0, 0.12 * fall, base_z)))
        assert MESH is not None
        min_z = eval_min_z(MESH)
        target_floor = 0.016
        # Prevent ANY penetration during fall, and settle cleanly onto target_floor once prone
        if min_z < target_floor:
            base_z += (target_floor - min_z)
        elif settle > 0.0:
            base_z -= (min_z - target_floor) * settle
        set_pelvis_offset(rig, Vector((0.0, 0.12 * fall, base_z)))
        # Second exact verification pass
        min_z2 = eval_min_z(MESH)
        if min_z2 < target_floor - 0.001:
            base_z += (target_floor - min_z2)
            set_pelvis_offset(rig, Vector((0.0, 0.12 * fall, base_z)))

    bpy.context.view_layer.update()


def build_actions(rig: bpy.types.Object) -> list[bpy.types.Action]:
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    actions: list[bpy.types.Action] = []
    for key, spec in CLIP_SPECS.items():
        name = f"{PREFIX}_{key.capitalize()}"
        action = bpy.data.actions.new(name)
        action.use_fake_user = True
        rig.animation_data.action = action
        frames = int(round(spec["duration"] * FPS))
        for frame in range(frames + 1):
            pose_valkyrie(rig, key, frame, frames)
            for pb in rig.pose.bones:
                if pb.name == "root":
                    continue  # Never keyframe root -> guaranteed zero root translation drift!
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)

        # Blender 5.1 Slotted Actions: iterate layers -> strips -> channelbags -> fcurves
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
        print(f"VALKYRIE_ACTION {name} frames={frames} dur={frames/FPS:.4f}s fcurves={fcurve_count}")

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
    print(f"VALKYRIE_EXPORTED {output} bytes={output.stat().st_size}")


# ---------------------------------------------------------------------------
# Verification, Measurements & JSON Manifest


def read_glb_doc(path: Path) -> tuple[dict, bytes]:
    raw = path.read_bytes()
    json_len = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + json_len])
    return doc, raw


def evaluate_all_clips(rig: bpy.types.Object, mesh_obj: bpy.types.Object, actions: list[bpy.types.Action]) -> dict:
    """Measure animated bounds, per-clip min/max Y, wingspan, loop closure, release hand & death floor."""
    dg = bpy.context.evaluated_depsgraph_get()
    global_low = np.full(3, np.inf)
    global_high = np.full(3, -np.inf)
    per_clip: dict[str, dict] = {}
    end_death_bounds = None
    aim_height = 1.55

    for action in actions:
        key = action.name.split("_")[-1].lower()
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        end_frame = int(round(action.frame_end))
        clip_low = np.full(3, np.inf)
        clip_high = np.full(3, -np.inf)
        max_span = 0.0
        first_pose_mats = None
        last_pose_mats = None
        idle_heads = []
        idle_chests = []
        release_hand_r = None
        impact_frame = int(round(CLIP_SPECS["attack"]["impact"] * FPS)) if key == "attack" else -1

        for frame in range(end_frame + 1):
            bpy.context.scene.frame_set(frame)
            ev = mesh_obj.evaluated_get(dg)
            em = ev.to_mesh()
            coords = np.empty(len(em.vertices) * 3, dtype=np.float32)
            em.vertices.foreach_get("co", coords)
            ev.to_mesh_clear()
            c = coords.reshape(-1, 3)
            # Exported glTF axes: (X, Z_up, -Y_fwd)
            exp = np.column_stack((c[:, 0], c[:, 2], -c[:, 1]))
            clip_low = np.minimum(clip_low, exp.min(axis=0))
            clip_high = np.maximum(clip_high, exp.max(axis=0))
            max_span = max(max_span, float(np.ptp(exp[:, 0])))
            global_low = np.minimum(global_low, exp.min(axis=0))
            global_high = np.maximum(global_high, exp.max(axis=0))

            if frame == 0:
                first_pose_mats = [pb.matrix.copy() for pb in rig.pose.bones]
            if frame == end_frame:
                last_pose_mats = [pb.matrix.copy() for pb in rig.pose.bones]
                if key == "death":
                    end_death_bounds = {
                        "min": [round(float(v), 5) for v in exp.min(axis=0)],
                        "max": [round(float(v), 5) for v in exp.max(axis=0)],
                    }
            if key == "idle":
                h = rig.pose.bones["head"].head
                ch = rig.pose.bones["chest"].head
                idle_heads.append([h.x, h.z, -h.y])
                idle_chests.append(ch.z)
            if key == "attack" and frame == impact_frame:
                hr = rig.pose.bones["hand_r"].head
                release_hand_r = [round(float(hr.x), 4), round(float(hr.z), 4), round(float(-hr.y), 4)]

        # Assert exact loop closure for loop clips
        loop_diff = 0.0
        if CLIP_SPECS[key]["loop"]:
            for m0, m1 in zip(first_pose_mats, last_pose_mats):
                for r in range(4):
                    for col in range(4):
                        loop_diff = max(loop_diff, abs(m0[r][col] - m1[r][col]))
            assert loop_diff < 1e-5, f"Loop closure failed for {action.name}: max diff {loop_diff}"

        if key == "death":
            assert clip_low[1] >= 0.005, f"Death clip penetrated ground: min_z={clip_low[1]:.5f} < 0.005"

        info = {
            "wingspan": round(max_span, 4),
            "min_y": round(float(clip_low[1]), 4),
            "max_y": round(float(clip_high[1]), 4),
            "loop_closure_error": round(loop_diff, 7),
        }
        if key == "idle":
            info["mean_head"] = [round(float(v), 4) for v in np.mean(idle_heads, axis=0)]
            aim_height = round(float(np.mean(idle_chests)), 4)
        if release_hand_r is not None:
            info["release_hand_r"] = release_hand_r
        per_clip[key] = info

    rig.animation_data.action = None
    reset_pose(rig)
    bpy.context.view_layer.update()
    return {
        "animated_bounds_m": {
            "min": [round(float(v), 5) for v in global_low],
            "max": [round(float(v), 5) for v in global_high],
        },
        "end_death_bounds_m": end_death_bounds,
        "aim_height": aim_height,
        "per_clip": per_clip,
    }


def write_manifest_and_verify(
    rig: bpy.types.Object,
    mesh_obj: bpy.types.Object,
    actions: list[bpy.types.Action],
    glb_path: Path,
    json_path: Path,
) -> dict:
    doc, raw = read_glb_doc(glb_path)
    sha256_hex = hashlib.sha256(raw).hexdigest()

    primitives = [p for m in doc["meshes"] for p in m["primitives"]]
    positions = [doc["accessors"][p["attributes"]["POSITION"]] for p in primitives]
    bounds_min = [min(a["min"][i] for a in positions) for i in range(3)]
    bounds_max = [max(a["max"][i] for a in positions) for i in range(3)]
    durations = {
        a["name"]: round(float(max(doc["accessors"][s["input"]]["max"][0] for s in a["samplers"])), 6)
        for a in doc["animations"]
    }

    # Measure binary root translation drift directly from exported GLB buffers
    json_length = struct.unpack_from("<I", raw, 12)[0]
    binary_start = 20 + json_length + 8
    root_index = next(i for i, n in enumerate(doc["nodes"]) if n.get("name") == "root")
    root_drift = 0.0
    for a in doc["animations"]:
        for ch in a["channels"]:
            if ch["target"] != {"node": root_index, "path": "translation"}:
                continue
            acc = doc["accessors"][a["samplers"][ch["sampler"]]["output"]]
            view = doc["bufferViews"][acc["bufferView"]]
            offset = binary_start + view.get("byteOffset", 0) + acc.get("byteOffset", 0)
            vals = np.ndarray(
                (acc["count"], 3),
                dtype="<f4",
                buffer=raw,
                offset=offset,
                strides=(view.get("byteStride", 12), 4),
            )
            root_drift = max(root_drift, float(np.ptp(vals, axis=0).max()))

    assert root_drift < 1e-5, f"Root translation drift {root_drift} >= 1e-5!"

    # Verify rest feet elevation in 0.08..0.15 m
    rest_min_y = bounds_min[1]
    assert 0.08 <= rest_min_y <= 0.15, f"Rest feet min_z={rest_min_y:.4f} outside 0.08..0.15 m!"

    # Verify wingspan (~3.4 m)
    rest_wingspan = bounds_max[0] - bounds_min[0]
    assert 3.10 <= rest_wingspan <= 3.80, f"Wingspan {rest_wingspan:.3f} m outside target ~3.4 m!"

    # Evaluate animated clips
    anim_stats = evaluate_all_clips(rig, mesh_obj, actions)

    # Head rest position in exported glTF axes: (x, z, -y)
    h_head = JOINTS["head"][0]
    head_rest = [round(h_head[0], 5), round(h_head[2], 5), round(-h_head[1], 5)]

    walk_dur = durations[f"{PREFIX}_Walk"]
    run_dur = durations[f"{PREFIX}_Run"]
    walk_speed = round(CLIP_SPECS["walk"]["stride"] / walk_dur, 4)
    run_speed = round(CLIP_SPECS["run"]["stride"] / run_dur, 4)

    clips_meta = {}
    for key, spec in CLIP_SPECS.items():
        cname = f"{PREFIX}_{key.capitalize()}"
        entry = {
            "name": cname,
            "duration": durations[cname],
            "loop": bool(spec["loop"]),
            **anim_stats["per_clip"][key],
        }
        if key == "walk":
            entry["stride"] = spec["stride"]
            entry["walk_speed"] = walk_speed
        elif key == "run":
            entry["stride"] = spec["stride"]
            entry["run_speed"] = run_speed
        elif key == "attack":
            entry["impact"] = spec["impact"]
            entry["impact_frame"] = int(round(spec["impact"] * FPS))
            entry["release"] = spec["impact"]
        clips_meta[key] = entry

    material_maps = []
    for m in doc["materials"]:
        spec = MATERIALS.get(m["name"], {})
        material_maps.append(
            {
                "name": m["name"],
                "atlas_size": spec.get("size", 1024),
                "base_color": m["pbrMetallicRoughness"].get("baseColorTexture"),
                "metallic_roughness": m["pbrMetallicRoughness"].get("metallicRoughnessTexture"),
                "normal": m.get("normalTexture"),
                "emission": m.get("emissiveTexture"),
                "double_sided": m.get("doubleSided", False),
            }
        )

    bone_names = [doc["nodes"][i]["name"] for i in doc["skins"][0]["joints"]]
    tris = sum(doc["accessors"][p["indices"]]["count"] // 3 for p in primitives)
    verts = sum(p["count"] for p in positions)

    manifest = {
        "asset": glb_path.name,
        "mob": "frost_valkyrie",
        "display": "Frost-Valkyrie",
        "display_name": "Frost-Valkyrie",
        "skeleton": f"{PREFIX}Armature/Skeleton3D",
        "bone_count": len(bone_names),
        "bone_names": bone_names,
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "authoring_forward": [0, 1, 0],
        "authoring_up": [0, 0, 1],
        "rest_bounds_min": [round(float(v), 5) for v in bounds_min],
        "rest_bounds_max": [round(float(v), 5) for v in bounds_max],
        "height": round(float(bounds_max[1] - bounds_min[1]), 4),
        "wingspan": round(float(rest_wingspan), 4),
        "animated_bounds_m": anim_stats["animated_bounds_m"],
        "end_death_bounds_m": anim_stats["end_death_bounds_m"],
        "death_ground_clearance_m": anim_stats["end_death_bounds_m"]["min"][1],
        "head_rest": head_rest,
        "rest_head_position": head_rest,
        "head_zone": {"bone": "head", "radius": 0.16, "half_height": 0.12},
        "aim_height": anim_stats["aim_height"],
        "walk_speed": walk_speed,
        "run_speed": run_speed,
        "mesh_triangles": tris,
        "mesh_vertices": verts,
        "mesh_count": len(doc["meshes"]),
        "surface_count": len(primitives),
        "max_skin_influences": 4,
        "materials": [m["name"] for m in doc["materials"]],
        "embedded_images": len(doc.get("images", [])),
        "material_maps": material_maps,
        "texture_convention": (
            "Embedded 1024x1024 PNG; pigment sRGB, OpenGL tangent normal "
            "(row-flipped via forest_surface.normal_map(height[::-1])[::-1]) "
            "and linear roughness/metallic; 12-pixel dilated islands; no baked lighting or AO."
        ),
        "uv_map": "UVMap",
        "animations": durations,
        "clips": clips_meta,
        "authoring_fps": FPS,
        "root_translation_drift": round(root_drift, 8),
        "sha256": sha256_hex,
        "flight": (
            "Walk/Run are slow/fast in-place flight. Hover offsets live on pelvis; "
            "root never translates. Physics owns altitude via FlyingMob.flight_clearance()."
        ),
        "source": (
            "Original procedural dark-fantasy mesh, 1024x1024 rest-space PBR textures, "
            "and 60 Hz skeletal animations authored by tools/prepare_frost_valkyrie.py."
        ),
        "license": "CC-BY-NC-SA-4.0",
        "authoring_tool": bpy.app.version_string,
        "seed": SEED,
        "reproducer": (
            '"C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" '
            "--background --python-exit-code 1 --python tools/prepare_frost_valkyrie.py"
        ),
    }

    json_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("VALKYRIE_MANIFEST_WRITTEN", json_path)
    print(
        f"VALKYRIE_SUMMARY tris={tris} bones={len(bone_names)} imgs={len(doc.get('images', []))} "
        f"wingspan={rest_wingspan:.3f}m rest_min_z={rest_min_y:.4f}m "
        f"death_min_z={manifest['death_ground_clearance_m']:.4f}m drift={root_drift:.2e} sha256={sha256_hex[:16]}"
    )
    return manifest


# ---------------------------------------------------------------------------
# Blender Cycles Preview Captures


def render_captures(rig: bpy.types.Object, actions: list[bpy.types.Action], cap_dir: Path) -> None:
    cap_dir.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 1024
    scene.render.resolution_y = 800
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("ValkyrieStudioWorld")
    if world.node_tree is None:
        world.use_nodes = True
    bg_node = world.node_tree.nodes["Background"]
    bg_node.inputs["Color"].default_value = (0.055, 0.072, 0.098, 1.0)
    bg_node.inputs["Strength"].default_value = 0.85
    scene.world = world

    # Subtle frosty ice floor plane (visible on death & grounding checks!)
    bpy.ops.mesh.primitive_plane_add(size=14.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    floor.name = "PreviewIceFloor"
    fmat = bpy.data.materials.new("PreviewIceFloorMat")
    if fmat.node_tree is None:
        fmat.use_nodes = True
    fbsdf = fmat.node_tree.nodes["Principled BSDF"]
    fbsdf.inputs["Base Color"].default_value = (0.14, 0.19, 0.25, 1.0)
    fbsdf.inputs["Roughness"].default_value = 0.35
    floor.data.materials.append(fmat)

    target = Vector((0.0, 0.0, 1.25))
    lights = [
        ("Key", (3.2, 4.4, 4.2), (0.94, 0.97, 1.00), 900.0, 3.2),
        ("Fill", (-3.8, 3.0, 2.2), (0.62, 0.78, 1.00), 420.0, 4.0),
        ("Rim", (-1.5, -4.2, 3.8), (0.68, 0.88, 1.00), 850.0, 2.5),
        ("UnderBounce", (0.8, 2.5, 0.4), (0.50, 0.72, 0.96), 200.0, 3.0),
    ]
    for name, loc, col, energy, size in lights:
        ldata = bpy.data.lights.new(name, "AREA")
        ldata.energy = energy
        ldata.size = size
        ldata.color = col
        lobj = bpy.data.objects.new(name, ldata)
        bpy.context.collection.objects.link(lobj)
        lobj.location = loc
        lobj.rotation_euler = (target - lobj.location).to_track_quat("-Z", "Y").to_euler()

    cam_data = bpy.data.cameras.new("ReviewCamera")
    cam_data.type = "ORTHO"
    cam_obj = bpy.data.objects.new("ReviewCamera", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    by_key = {a.name.split("_")[-1].lower(): a for a in actions}

    # (filename, clip_key_or_rest, time_s, cam_loc, cam_target, ortho_scale, pale_gorge_bg)
    shots = [
        ("01_rest_front.png", "rest", 0.0, (0.0, 5.5, 1.28), (0.0, 0.0, 1.28), 3.95, False),
        ("02_rest_threeq.png", "rest", 0.0, (3.6, 4.5, 1.95), (0.0, 0.10, 1.25), 3.95, False),
        ("03_rest_side.png", "rest", 0.0, (5.5, 0.15, 1.28), (0.0, 0.15, 1.28), 3.45, False),
        ("04_rest_back.png", "rest", 0.0, (0.0, -5.5, 1.32), (0.0, 0.0, 1.30), 3.95, False),
        ("05_closeup_helm.png", "rest", 0.0, (0.85, 2.6, 2.02), (0.0, 0.02, 1.96), 0.92, False),
        ("06_hover_idle.png", "idle", 0.45, (3.4, 4.6, 1.90), (0.0, 0.05, 1.32), 3.95, False),
        ("07_fly_run.png", "run", 0.18, (3.8, 4.2, 1.95), (0.0, 0.10, 1.32), 4.05, False),
        ("08_attack_windup.png", "attack", 0.48, (3.6, 4.5, 2.05), (0.0, 0.0, 1.42), 4.30, False),
        ("09_attack_impact.png", "attack", 0.62, (3.6, 4.5, 2.05), (0.0, 0.25, 1.38), 4.30, False),
        ("10_death_end.png", "death", 1.15, (3.2, 3.2, 1.45), (0.0, 0.05, 0.28), 3.35, False),
        ("11_pale_gorge_contrast.png", "idle", 0.45, (3.5, 4.6, 1.95), (0.0, 0.05, 1.35), 3.95, True),
    ]

    for fname, clip_key, t_s, cloc, ctgt, oscale, bright_bg in shots:
        if bright_bg:
            bg_node.inputs["Color"].default_value = (0.72, 0.83, 0.94, 1.0)
            bg_node.inputs["Strength"].default_value = 1.25
            fbsdf.inputs["Base Color"].default_value = (0.76, 0.86, 0.95, 1.0)
        else:
            bg_node.inputs["Color"].default_value = (0.055, 0.072, 0.098, 1.0)
            bg_node.inputs["Strength"].default_value = 0.85
            fbsdf.inputs["Base Color"].default_value = (0.14, 0.19, 0.25, 1.0)

        if clip_key == "rest":
            rig.animation_data.action = None
            reset_pose(rig)
            bpy.context.view_layer.update()
        else:
            act = by_key[clip_key]
            rig.animation_data.action = act
            if act.slots:
                rig.animation_data.action_slot = act.slots[0]
            scene.frame_set(int(round(t_s * FPS)))

        cam_data.ortho_scale = oscale
        cam_obj.location = Vector(cloc)
        cam_obj.rotation_euler = (Vector(ctgt) - cam_obj.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(cap_dir / fname)
        bpy.ops.render.render(write_still=True)

    rig.animation_data.action = None
    reset_pose(rig)
    print("VALKYRIE_CAPTURES_DONE", cap_dir)


# ---------------------------------------------------------------------------
# Entry Point


def main() -> None:
    global RIG, MESH, PARTS
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    skip_captures = "--no-captures" in argv

    random.seed(SEED)
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    reset_scene()
    PARTS = []

    print("VALKYRIE_BUILD_BEGIN")
    build_torso_and_armor()
    build_helm_and_halo()
    build_arms_and_pauldrons()
    build_legs_and_greaves()
    build_crystalline_wings()
    build_tattered_cloak()
    build_glacial_ice_lance()

    RIG = build_armature()
    MESH = join_and_skin(RIG)
    unwrap_per_material(MESH)
    bake_all_materials(MESH, WORK_DIR / "textures")

    actions = build_actions(RIG)
    export_glb(RIG, actions, OUT_GLB)
    write_manifest_and_verify(RIG, MESH, actions, OUT_GLB, OUT_JSON)

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK_DIR / "ironwood_frost_valkyrie_source.blend"))
    if not skip_captures:
        render_captures(RIG, actions, WORK_DIR / "captures")
    print("VALKYRIE_BUILD_SUCCESS")


if __name__ == "__main__":
    main()
