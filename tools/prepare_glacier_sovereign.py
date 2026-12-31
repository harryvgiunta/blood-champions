"""Author The Glacier Sovereign (Pale Gorge Boss) for Blood Champions.

Blender 5.1+:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_glacier_sovereign.py

Authoring space: metres, +X left, -X right, +Y forward, +Z up.
glTF export (export_yup=True) converts to Godot: +X left, +Y up, -Z forward.

Visual Design (~10,000-11,500 tris, ~2.55 m tall dark-fantasy Frost-Knight Warlord):
- Broad commanding dark-obsidian armored shoulders with towering jagged
  cobalt-sapphire crystal pauldrons that pop sharply against Pale Gorge snow.
- Spiked Ice-Crown Helm framing a pitch-black hollow helm face with fierce
  piercing glowing icy-cyan visor eyes (`GlacierSovereign_Glow` #72f2ff).
- Sculpted fluted blackened frost-steel breastplate with glowing glacial
  fracture runes carved through the ribs, layered jagged ice-shard tassets &
  spiked gothic greaves, and a dramatic tattered midnight-indigo frost-edged
  war cape sweeping behind his heels (`cape_upper`, `cape_lower`).
- Colossal ~2.60 m crystalline frost-runed Glacier Greatsword (`sword_bone`
  parented to `hand_r`) with jagged asymmetrical glacial crystal edge, dark
  forged fuller, glowing core rune channel, and spiked frost crossguard.
- 4 crisp 1024x1024 rest-space procedural PBR materials with strictly lowercase
  texture filenames (`_albedo.png`, `_normal.png`, `_roughness.png`, `_emissive.png`).
- 10 authored 60 Hz skeletal boss animations with exact loop closure and zero root drift.

Outputs:
    assets/characters/frostbound/ironwood_glacier_sovereign.glb
    assets/characters/frostbound/ironwood_glacier_sovereign.json
"""
from __future__ import annotations

import hashlib
import json
import math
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
OUT_GLB = ROOT / "assets/characters/frostbound/ironwood_glacier_sovereign.glb"
OUT_JSON = OUT_GLB.with_suffix(".json")
WORK = ROOT / ".runtime/glacier_sovereign"
TEX_DIR = WORK / "textures"

MOB = "glacier_sovereign"
NAME = "GlacierSovereign"
DISPLAY = "The Glacier Sovereign"
SEED = 202612319
FPS = 60
ATLAS_SIZE = 1024

# Exact 10 authored 60 Hz skeletal animations
CLIP_SPECS: dict[str, dict] = {
    "idle": {"name": f"{NAME}_Idle", "duration": 2.40, "loop": True},
    "walk": {"name": f"{NAME}_Walk", "duration": 1.15, "loop": True, "stride": 2.00, "duty": 0.56, "clearance": 0.16},
    "run": {"name": f"{NAME}_Run", "duration": 0.72, "loop": True, "stride": 3.20, "duty": 0.42, "clearance": 0.25},
    "attack": {"name": f"{NAME}_Attack", "duration": 1.35, "loop": False, "impact": 0.68},
    "slam": {"name": f"{NAME}_Slam", "duration": 1.20, "loop": False, "impact": 0.58},
    "buzzsaw": {"name": f"{NAME}_Buzzsaw", "duration": 0.70, "loop": True},
    "cleave": {"name": f"{NAME}_Cleave", "duration": 1.55, "loop": False, "impact": 0.88},
    "prism": {"name": f"{NAME}_Prism", "duration": 1.00, "loop": True},
    "hit": {"name": f"{NAME}_Hit", "duration": 0.40, "loop": False},
    "death": {"name": f"{NAME}_Death", "duration": 1.45, "loop": False},
}

# 4 crisp 1024x1024 procedural PBR materials
MAT_STEEL = "GlacierSovereign_ObsidianSteel"
MAT_CRYSTAL = "GlacierSovereign_Crystal"
MAT_CAPE = "GlacierSovereign_Cape"
MAT_GLOW = "GlacierSovereign_Glow"
MAT_ORDER = (MAT_STEEL, MAT_CRYSTAL, MAT_CAPE, MAT_GLOW)

# ---------------------------------------------------------------------------
# Skeleton Definition (Exact Blood Champions Humanoid Bone Names)
# +X left, -X right, +Y forward, +Z up; total height ~2.55 m with Ice-Crown Helm.

SWORD_GRIP = Vector((-0.50, 0.25, 1.06))
# Rest greatsword angles cleanly forward, outward-right, and gently upward so the
# colossal 2.60 m blade clears the floor cleanly in rest pose and pivots smoothly
# into low-right idle ready, overhead cleave, vertical floor-slam, and horizontal buzzsaw!
SWORD_AXIS = Vector((-0.16, 0.935, 0.316)).normalized()
SWORD_EDGE = Vector((-0.88, -0.24, 0.41)).normalized()
SWORD_FLAT = SWORD_AXIS.cross(SWORD_EDGE).normalized()
SWORD_EDGE = SWORD_FLAT.cross(SWORD_AXIS).normalized()

JOINTS: dict[str, tuple[tuple[float, float, float], tuple[float, float, float]]] = {
    "hips": ((0.0, -0.02, 1.28), (0.0, -0.01, 1.47)),
    "spine": ((0.0, -0.01, 1.47), (0.0, 0.02, 1.71)),
    "chest": ((0.0, 0.02, 1.71), (0.0, 0.05, 2.01)),
    "neck": ((0.0, 0.05, 2.01), (0.0, 0.06, 2.11)),
    "head": ((0.0, 0.06, 2.11), (0.0, 0.07, 2.43)),
    # Left arm (+X) — gauntleted warlord claw & Prism channeling arm
    "shoulder_l": ((0.11, 0.03, 1.94), (0.41, 0.01, 1.93)),
    "upper_arm_l": ((0.41, 0.01, 1.93), (0.51, -0.03, 1.52)),
    "lower_arm_l": ((0.51, -0.03, 1.52), (0.50, 0.16, 1.14)),
    "hand_l": ((0.50, 0.16, 1.14), (0.49, 0.28, 0.98)),
    # Right arm (-X) — grips Colossal 2.60 m Glacier Greatsword
    "shoulder_r": ((-0.11, 0.03, 1.94), (-0.41, 0.01, 1.93)),
    "upper_arm_r": ((-0.41, 0.01, 1.93), (-0.51, -0.03, 1.52)),
    "lower_arm_r": ((-0.51, -0.03, 1.52), (-0.50, 0.16, 1.14)),
    "hand_r": ((-0.50, 0.16, 1.14), (-0.49, 0.28, 0.98)),
    "sword_bone": (tuple(SWORD_GRIP), tuple(SWORD_GRIP + SWORD_AXIS * 2.08)),
    # Commanding armored legs (L1=0.617 m, L2=0.578 m -> 1.195 m reach for zero-skate walk/run!)
    "upper_leg_l": ((0.185, -0.02, 1.28), (0.205, 0.06, 0.67)),
    "lower_leg_l": ((0.205, 0.06, 0.67), (0.200, -0.03, 0.10)),
    "foot_l": ((0.200, -0.03, 0.10), (0.210, 0.28, 0.04)),
    "upper_leg_r": ((-0.185, -0.02, 1.28), (-0.205, 0.06, 0.67)),
    "lower_leg_r": ((-0.205, 0.06, 0.67), (-0.200, -0.03, 0.10)),
    "foot_r": ((-0.200, -0.03, 0.10), (-0.210, 0.28, 0.04)),
    # Dramatic tattered midnight-indigo war cape chain
    "cape_upper": ((0.0, -0.22, 1.95), (0.0, -0.35, 1.08)),
    "cape_lower": ((0.0, -0.35, 1.08), (0.0, -0.52, 0.14)),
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
    "sword_bone": ("hand_r", False),
    "upper_leg_l": ("hips", False),
    "lower_leg_l": ("upper_leg_l", True),
    "foot_l": ("lower_leg_l", True),
    "upper_leg_r": ("hips", False),
    "lower_leg_r": ("upper_leg_r", True),
    "foot_r": ("lower_leg_r", True),
    "cape_upper": ("chest", False),
    "cape_lower": ("cape_upper", True),
}

DEFORM_BONES = list(JOINTS.keys())

# Rest-space hollow face void center so ObsidianSteel shader forces pitch-black matte void
HOLLOW_FACE_CENTER = Vector((0.0, 0.135, 2.235))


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
    x = sin(v * 127.1 + salt * 311.7 + SEED * 0.00013) * 43758.5453123
    return x - math.floor(x)


def blend_w(a: str, b: str, t: float) -> dict[str, float]:
    t = clamp(t, 0.0, 1.0)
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


# ---------------------------------------------------------------------------
# Sculptural Watertight Mesh Builder with Per-Vertex Skin Weights


class PartBuilder:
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
             flat: bool = False, super_exp: float = 1.0,
             keel_dir: Vector | None = None, keel_amp: float = 0.0) -> None:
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
                off = a * (ra * ca) + b * (rb * sa)
                if keel_dir is not None and keel_amp > 0.0 and off.length > 1e-5:
                    d_k = max(0.0, off.normalized().dot(keel_dir))
                    off += keel_dir * (keel_amp * (d_k ** 3))
                pts.append(p + off)
            w = weights[i] if isinstance(weights, list) else weights
            rows.append((pts, w))
        self.loft(rows, cap_start=cap_start, cap_end=cap_end, flat=flat)

    def ellipsoid(self, center: Vector, radii: tuple[float, float, float],
                  weight: str | dict[str, float], segs: int = 10, rings: int = 6,
                  rot: Quaternion | None = None, flat: bool = False) -> None:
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
            self.bridge(ring_ids[i], ring_ids[i + 1], flat=flat)
        top = center + q @ Vector((0.0, 0.0, rz))
        bot = center + q @ Vector((0.0, 0.0, -rz))
        self.cap_ring(ring_ids[0], top, weight, flip=True, flat=flat)
        self.cap_ring(ring_ids[-1], bot, weight, flip=False, flat=flat)

    def crystal_spire(self, root: Vector, direction: Vector, length: float, radius: float,
                      weight: str | dict[str, float], sides: int = 6, embed: float = 0.04,
                      salt: float = 0.0, taper_mid: float = 0.62, flat_ratio: float = 1.0) -> None:
        """Razor-faceted flat-shaded hexagonal glacier crystal spire."""
        d = direction.normalized()
        u, v = frame_basis(d)
        twist = hash01(salt * 3.7, 1.0) * tau
        lean_u = (hash01(salt * 5.3, 2.0) - 0.5) * radius * 0.42
        lean_v = (hash01(salt * 7.1, 3.0) - 0.5) * radius * 0.42

        angs = [tau * k / sides + twist + (hash01(salt * 11.3 + k * 2.1, 4.0) - 0.5) * 0.14 for k in range(sides)]
        r_j = [0.84 + 0.30 * hash01(salt * 13.7 + k * 3.3, 5.0) for k in range(sides)]
        sh_t = [taper_mid + 0.18 * (hash01(salt * 17.1 + k * 4.1, 6.0) - 0.5) for k in range(sides)]

        ring0 = []
        ring1 = []
        ring2 = []
        for k in range(sides):
            ca, sa = cos(angs[k]), sin(angs[k]) * flat_ratio
            rad_vec = (u * ca + v * sa) * (radius * r_j[k])
            ring0.append(root - d * embed + rad_vec * 0.80)
            ring1.append(root + d * (length * 0.14) + rad_vec * 1.04)
            ring2.append(root + d * (length * sh_t[k]) + rad_vec * 0.54 + u * (lean_u * 0.45) + v * (lean_v * 0.45))

        apex = root + d * length + u * lean_u + v * lean_v
        r0 = self.add_ring(ring0, weight)
        r1 = self.add_ring(ring1, weight)
        r2 = self.add_ring(ring2, weight)
        self.bridge(r0, r1, flat=True)
        self.bridge(r1, r2, flat=True)
        self.cap_ring(r0, root - d * (embed * 1.15), weight, flip=True, flat=True)
        self.cap_ring(r2, apex, weight, flip=False, flat=True)

    def solid_plate(self, outer_grid: list[list[Vector]], inner_grid: list[list[Vector]],
                    weights_grid: list[list[str | dict[str, float]]], flat: bool = False) -> None:
        """Thickened watertight gothic armor plate from matching outer/inner quad grids."""
        nr = len(outer_grid)
        nc = len(outer_grid[0])
        out_ids = [[self.add_vert(outer_grid[r][c], weights_grid[r][c]) for c in range(nc)] for r in range(nr)]
        in_ids = [[self.add_vert(inner_grid[r][c], weights_grid[r][c]) for c in range(nc)] for r in range(nr)]
        for r in range(nr - 1):
            for c in range(nc - 1):
                self.add_face((out_ids[r][c], out_ids[r][c + 1], out_ids[r + 1][c + 1], out_ids[r + 1][c]), flat=flat)
                self.add_face((in_ids[r][c], in_ids[r + 1][c], in_ids[r + 1][c + 1], in_ids[r][c + 1]), flat=flat)
        # Stitch all 4 thickened beveled rim edges watertight
        for c in range(nc - 1):
            self.add_face((out_ids[0][c], in_ids[0][c], in_ids[0][c + 1], out_ids[0][c + 1]), flat=True)
            self.add_face((out_ids[-1][c], out_ids[-1][c + 1], in_ids[-1][c + 1], in_ids[-1][c]), flat=True)
        for r in range(nr - 1):
            self.add_face((out_ids[r][0], out_ids[r + 1][0], in_ids[r + 1][0], in_ids[r][0]), flat=True)
            self.add_face((out_ids[r][-1], in_ids[r][-1], in_ids[r + 1][-1], out_ids[r + 1][-1]), flat=True)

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
# 1. Spiked Ice-Crown Helm, Pitch-Black Hollow Face & Piercing Cyan Visor Eyes


def build_helm_and_crown(steel: PartBuilder, crystal: PartBuilder, glow: PartBuilder) -> None:
    """Regal Lich-King / Frost-Knight Warlord Helm:
    - Deeply recessed pitch-black hollow helm face void behind angular gothic visor
    - Fierce glowing piercing icy-cyan slit visor eyes (#78f4ff)
    - Fluted obsidian greathelm dome, sharp nasal keel, sweeping cheek-bone jaw flanges
    - Towering 7-pronged spiked forged-steel & cobalt-sapphire Ice-Crown (~2.57 m apex!)
    """
    # 1. Pitch-black hollow face core seated deep inside the helm opening
    steel.ellipsoid(HOLLOW_FACE_CENTER, (0.105, 0.105, 0.125), "head", segs=14, rings=8)

    # 2. Outer sculpted gothic greathelm shell wrapping the back/sides/crown & framing the dark hollow face
    helm_specs = [
        # (z, yc, rx, yf, yb, tag)
        (2.070, 0.065, 0.132, 0.145, 0.148, "chin_rim"),
        (2.130, 0.070, 0.156, 0.165, 0.168, "cheek"),
        (2.205, 0.072, 0.162, 0.132, 0.178, "visor_slit"),
        (2.280, 0.076, 0.176, 0.215, 0.184, "brow_ridge"),
        (2.345, 0.068, 0.166, 0.178, 0.180, "crown_band"),
        (2.400, 0.055, 0.128, 0.132, 0.142, "dome"),
        (2.435, 0.045, 0.058, 0.058, 0.068, "apex"),
    ]
    n_seg = 30
    rows = []
    for z, yc, rx, yf, yb, tag in helm_specs:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg  # 0=+X left, pi/2=+Y front, pi=-X right, 3pi/2=-Y back
            ca, sa = cos(ang), sin(ang)
            px = rx * ca
            py = yc + (yf if sa >= 0.0 else yb) * sa
            pz = z

            # Deeply carve the front visor face opening inward so the pitch-black hollow void frames the eyes!
            if tag == "visor_slit" and sa > 0.35:
                opening = smoothstep(0.35, 0.80, sa) * smoothstep(0.82, 0.25, abs(ca))
                py -= 0.052 * opening
            # Fierce gothic V-shaped overhanging brow flange dipping down over the nasal keel!
            if tag == "brow_ridge" and sa > 0.20:
                arch = math.exp(-(((abs(ca) - 0.38) / 0.36) ** 2))
                center_v = math.exp(-((ca / 0.18) ** 2))
                py += 0.036 * arch * sa + 0.020 * center_v * sa
                pz += 0.014 * arch - 0.044 * center_v * sa
            # Flared angular gothic cheek plates curving fiercely down around the hollow jaw void!
            if tag in ("cheek", "chin_rim") and sa > 0.15:
                cheek_flare = math.exp(-(((abs(ca) - 0.58) / 0.24) ** 2))
                jaw_recess = math.exp(-((ca / 0.34) ** 2)) * sa
                px += math.copysign(0.028 * cheek_flare, ca)
                py += 0.024 * cheek_flare - 0.036 * jaw_recess
                if tag == "chin_rim":
                    pz -= 0.022 * cheek_flare
            # Crisp fluted gothic crown ridges running over the helm dome
            if tag in ("crown_band", "dome"):
                flute = 0.011 * cos(ang * 8.0)
                px += flute * ca
                py += flute * sa
            # Swept dorsal crest ridge along back of helm
            if sa < -0.55 and tag in ("brow_ridge", "crown_band", "dome"):
                crest = math.exp(-((ca / 0.20) ** 2)) * (-sa)
                py -= 0.026 * crest
                pz += 0.018 * crest

            pts.append(Vector((px, py, pz)))
        rows.append((pts, "head"))
    steel.loft(rows, cap_start=True, cap_end=True, flat=False)

    # 3. Sharp obsidian gothic nasal guard keel & swept armored faceplate fangs framing the hollow visage
    steel.tube(
        [
            Vector((0.0, 0.268, 2.275)),
            Vector((0.0, 0.278, 2.225)),
            Vector((0.0, 0.260, 2.165)),
        ],
        [(0.015, 0.022), (0.012, 0.018), (0.005, 0.010)],
        "head", sides=4, flat=True,
    )
    # Sculpted gothic jaw-fang cheek guards curving down from temples toward chin
    for sx in (1.0, -1.0):
        steel.tube(
            [
                Vector((sx * 0.168, 0.135, 2.295)),
                Vector((sx * 0.162, 0.208, 2.195)),
                Vector((sx * 0.125, 0.238, 2.105)),
                Vector((sx * 0.072, 0.232, 2.045)),
            ],
            [(0.024, 0.016), (0.026, 0.018), (0.020, 0.014), (0.008, 0.007)],
            "head", sides=5, flat=True,
        )

    # 4. Piercing glowing icy-cyan visor eyes (`GlacierSovereign_Glow` #78f4ff) floating crisply in hollow shadow!
    for sx in (1.0, -1.0):
        # Primary sharp predatory slit eye lens angled fiercely inward-downward
        eye_c = Vector((sx * 0.058, 0.228, 2.238))
        q_eye = Quaternion((0.0, 0.0, 1.0), -sx * 0.28) @ Quaternion((0.0, 1.0, 0.0), -sx * 0.26)
        glow.ellipsoid(eye_c, (0.032, 0.016, 0.0105), "head", segs=8, rings=4, rot=q_eye)
        # Subtle trailing frost-flame wisp corner flaring outward along brow shadow
        glow.tube(
            [
                Vector((sx * 0.068, 0.222, 2.240)),
                Vector((sx * 0.105, 0.205, 2.254)),
                Vector((sx * 0.128, 0.186, 2.264)),
            ],
            [0.0065, 0.0040, 0.0012], "head", sides=4,
        )

    # 5. Spiked Obsidian-Steel Coronet & 7 Towering Ice-Crown Spires (peaks right at z ~ 2.57 m!)
    # Forged brow coronet ring
    coronet_pts = []
    for j in range(18):
        ang = tau * j / 18
        ca, sa = cos(ang), sin(ang)
        rad_x = 0.178
        rad_y = 0.204 if sa >= 0 else 0.186
        coronet_pts.append(Vector((rad_x * ca, 0.072 + rad_y * sa, 2.325 + 0.014 * max(0.0, sa))))
    for i in range(18):
        p0 = coronet_pts[i]
        p1 = coronet_pts[(i + 1) % 18]
        steel.tube([p0, p1], [(0.016, 0.022), (0.016, 0.022)], "head", sides=4, cap_start=False, cap_end=False, flat=True)

    # 7 Regal Gothic Crown Spires (forged obsidian-steel bases + razor cobalt-sapphire crystal blades!)
    # Central spire peaks cleanly at ~2.55 m!
    crown_spires = [
        # (x, y, z, dir_xyz, steel_len, crystal_len, rad, salt)
        (0.000, 0.240, 2.315, (0.00, 0.14, 0.99), 0.135, 0.205, 0.032, 1.1),     # Center tall hero spire -> z ~ 2.555 m!
        (0.095, 0.212, 2.310, (0.28, 0.16, 0.95), 0.120, 0.185, 0.028, 2.3),     # Front-left spire
        (-0.095, 0.212, 2.310, (-0.28, 0.16, 0.95), 0.120, 0.185, 0.028, 3.5),   # Front-right spire
        (0.168, 0.118, 2.300, (0.48, -0.06, 0.87), 0.130, 0.195, 0.027, 4.7),    # Swept left temple wing-horn
        (-0.168, 0.118, 2.300, (-0.48, -0.06, 0.87), 0.130, 0.195, 0.027, 5.9),  # Swept right temple wing-horn
        (0.115, -0.045, 2.315, (0.30, -0.34, 0.89), 0.108, 0.175, 0.025, 7.1),   # Rear-left crown prong
        (-0.115, -0.045, 2.315, (-0.30, -0.34, 0.89), 0.108, 0.175, 0.025, 8.3), # Rear-right crown prong
    ]
    for cx, cy, cz, dxyz, slen, clen, rad, salt in crown_spires:
        r0 = Vector((cx, cy, cz))
        d = Vector(dxyz).normalized()
        # Forged blackened steel crown prong socket
        steel.crystal_spire(r0, d, slen, rad * 1.15, "head", sides=5, embed=0.045, salt=salt, taper_mid=0.52, flat_ratio=0.72)
        # Faceted cobalt-sapphire ice crystal blade emerging seamlessly from the steel crown prong!
        crystal.crystal_spire(r0 + d * (slen * 0.34), d, clen, rad * 0.82, "head", sides=6, embed=0.055, salt=salt + 31.0, taper_mid=0.64, flat_ratio=0.78)

    # Extra sweeping forged side-brow horn crests framing the Ice-Crown silhouette
    for sx in (1.0, -1.0):
        steel.tube(
            [
                Vector((sx * 0.165, 0.155, 2.290)),
                Vector((sx * 0.235, 0.120, 2.345)),
                Vector((sx * 0.275, 0.045, 2.415)),
                Vector((sx * 0.255, -0.030, 2.480)),
            ],
            [(0.026, 0.020), (0.022, 0.017), (0.016, 0.013), (0.004, 0.004)],
            "head", sides=6, flat=True,
        )


# ---------------------------------------------------------------------------
# 2. Broad Fluted Obsidian Breastplate, Glowing Rib Runes & Layered Tassets


def build_torso_and_tassets(steel: PartBuilder, crystal: PartBuilder, glow: PartBuilder) -> None:
    """Sculpted gothic blackened frost-steel cuirass with sharp sternum keel,
    high flared gorget collar, articulated abdomen faulds, glowing glacial
    fracture runes carved across the ribs, and 6 jagged ice-tipped tassets."""
    # 1. Fluted Armored Neck Gorget & Arched Gothic Trapezius Mantle Collar
    # Smoothly slopes from broad shoulders up into high flared regal back-collar (NO flat rectangle shoulders!)
    gorget_specs = [
        (1.88, 0.035, 0.440, 0.275, 0.265, "chest"),
        (1.96, 0.045, 0.345, 0.235, 0.235, blend_w("chest", "neck", 0.25)),
        (2.03, 0.055, 0.235, 0.185, 0.200, blend_w("chest", "neck", 0.65)),
        (2.09, 0.058, 0.182, 0.152, 0.178, "neck"),
        (2.16, 0.052, 0.202, 0.135, 0.198, blend_w("neck", "head", 0.25)),
    ]
    g_rows = []
    for z, yc, rx, yf, yb, w in gorget_specs:
        pts = []
        for j in range(22):
            ang = tau * j / 22
            ca, sa = cos(ang), sin(ang)
            px = rx * ca
            py = yc + (yf if sa >= 0 else yb) * sa
            pz = z + (0.052 * max(0.0, -sa) if z > 2.08 else 0.0)  # High regal upturned gothic back collar!
            pts.append(Vector((px, py, pz)))
        g_rows.append((pts, w))
    steel.loft(g_rows, cap_start=True, cap_end=False, flat=False)

    # 2. Heroic Broad V-Tapered Fluted Gothic Cuirass & Segmented Waist Faulds
    torso_specs = [
        (1.16, -0.020, 0.225, 0.160, 0.170, "hips", "crotch"),
        (1.26, -0.015, 0.272, 0.202, 0.202, "hips", "hip"),
        (1.37, -0.005, 0.280, 0.218, 0.208, blend_w("hips", "spine", 0.35), "belt"),
        (1.48, 0.008, 0.252, 0.215, 0.192, blend_w("hips", "spine", 0.80), "waist"),
        (1.59, 0.020, 0.305, 0.248, 0.218, "spine", "ab_lame"),
        (1.71, 0.032, 0.382, 0.292, 0.245, blend_w("spine", "chest", 0.50), "rib_low"),
        (1.83, 0.044, 0.452, 0.324, 0.268, "chest", "pec_mid"),
        (1.93, 0.044, 0.448, 0.290, 0.262, "chest", "pec_top"),
        (2.01, 0.040, 0.310, 0.215, 0.220, "chest", "collar_base"),
    ]
    n_seg = 32
    rows = []
    for z, yc, hx, yf, yb, weight, tag in torso_specs:
        pts = []
        for j in range(n_seg):
            ang = tau * j / n_seg
            ca, sa = cos(ang), sin(ang)
            exp = 0.84 if tag in ("rib_low", "pec_mid", "pec_top") else 0.90
            px = hx * math.copysign(abs(ca) ** exp, ca)
            py = yc + (yf if sa >= 0.0 else yb) * math.copysign(abs(sa) ** exp, sa)
            pz = z

            # Sharp central gothic breastplate keel ridge running down the front sternum!
            if sa > 0.35 and tag in ("waist", "ab_lame", "rib_low", "pec_mid", "pec_top"):
                keel = math.exp(-((ca / 0.14) ** 2)) * (sa ** 1.6)
                py += 0.052 * keel
                # Sculpted flared gothic pectoral plates with recessed rune-flute channels
                pec = math.exp(-(((abs(ca) - 0.42) / 0.26) ** 2)) * (sa ** 1.2)
                if tag in ("pec_mid", "pec_top"):
                    py += 0.030 * pec
                if tag == "ab_lame":
                    py += 0.018 * (sa ** 1.5)
                    pz -= 0.022 * math.exp(-((ca / 0.35) ** 2)) * sa  # Gothic V-point fauld!
            # Articulated armored belt overhang
            if tag == "belt":
                px *= 1.07
                py = yc + (py - yc) * 1.09
            # Heavy sculpted winged dorsal armor spine plates along the back
            if sa < -0.25 and tag in ("ab_lame", "rib_low", "pec_mid", "pec_top"):
                spine_keel = math.exp(-((ca / 0.15) ** 2)) * ((-sa) ** 1.5)
                scapula = math.exp(-(((abs(ca) - 0.48) / 0.24) ** 2)) * ((-sa) ** 1.2)
                py -= 0.038 * spine_keel + 0.024 * scapula

            pts.append(Vector((px, py, pz)))
        rows.append((pts, weight))
    steel.loft(rows, cap_start=True, cap_end=True, flat=False)

    # 3. Sculpted Raised Gothic Armor Fluting Ribs on Chest & Heavy Belt Buckle
    for sx in (1.0, -1.0):
        # Diagonal sculpted steel armor ribs sweeping from sternum across pectorals
        for rz0, rz1, x1 in ((1.92, 1.88, 0.36), (1.81, 1.75, 0.35), (1.69, 1.64, 0.30)):
            rib_pts = [
                Vector((sx * 0.045, 0.355 if rz0 > 1.75 else 0.315, rz0)),
                Vector((sx * (x1 * 0.55), 0.340 if rz0 > 1.75 else 0.300, (rz0 + rz1) * 0.5 + 0.012)),
                Vector((sx * x1, 0.250 if rz0 > 1.75 else 0.220, rz1)),
            ]
            w_rib = "chest" if rz0 > 1.74 else blend_w("spine", "chest", 0.55)
            steel.tube(rib_pts, [(0.014, 0.018), (0.016, 0.020), (0.012, 0.014)], w_rib, sides=4, flat=True)

    # Gothic Frost-Core Belt Clasp (dark beveled frame + glowing sapphire glacier crystal center!)
    steel.ellipsoid(Vector((0.0, 0.250, 1.375)), (0.095, 0.042, 0.078), "hips", segs=6, rings=4, flat=True)
    crystal.crystal_spire(Vector((0.0, 0.268, 1.375)), Vector((0.0, 1.0, 0.08)), 0.068, 0.046, "hips", sides=6, embed=0.025, salt=22.0)

    # 4. Glowing Glacial Fracture Runes (`GlacierSovereign_Glow`) carved vividly across breastplate & ribs!
    # Central vertical inverted glacier-sigil channel standing crisply proud along the sternum keel!
    glow.tube(
        [
            Vector((0.0, 0.368, 1.955)),
            Vector((0.0, 0.422, 1.840)),
            Vector((0.0, 0.392, 1.715)),
            Vector((0.0, 0.332, 1.585)),
        ],
        [0.008, 0.014, 0.012, 0.006],
        ["chest", "chest", blend_w("spine", "chest", 0.5), "spine"],
        sides=4, flat=True,
    )
    # 3 symmetric glowing glacial rib-fracture runes branching dynamically outward across chest & ribs!
    for sx in (1.0, -1.0):
        rune_branches = [
            # Upper pectoral jagged frost rune
            (
                [
                    Vector((sx * 0.015, 0.408, 1.892)),
                    Vector((sx * 0.145, 0.388, 1.860)),
                    Vector((sx * 0.268, 0.336, 1.880)),
                    Vector((sx * 0.355, 0.252, 1.842)),
                ],
                "chest",
            ),
            # Mid-rib angular frost fracture
            (
                [
                    Vector((sx * 0.015, 0.398, 1.785)),
                    Vector((sx * 0.135, 0.374, 1.750)),
                    Vector((sx * 0.252, 0.314, 1.768)),
                    Vector((sx * 0.335, 0.222, 1.725)),
                ],
                blend_w("spine", "chest", 0.72),
            ),
            # Lower rib fracture sweeping down into abdomen faulds
            (
                [
                    Vector((sx * 0.015, 0.354, 1.665)),
                    Vector((sx * 0.118, 0.324, 1.628)),
                    Vector((sx * 0.222, 0.265, 1.642)),
                    Vector((sx * 0.285, 0.192, 1.595)),
                ],
                blend_w("spine", "chest", 0.32),
            ),
        ]
        for pts_r, w_r in rune_branches:
            glow.tube(pts_r, [0.0085, 0.0105, 0.0090, 0.0045], w_r, sides=4, flat=True)

    # 5. Layered Jagged Obsidian-Steel & Ice-Shard Tassets Hanging from War-Belt
    tasset_specs = [
        # (ang_deg, width_rad, length, bone_name, is_front)
        (24.0, 0.22, 0.56, "upper_leg_l", True),     # Front-left tasset
        (-24.0, 0.22, 0.56, "upper_leg_r", True),    # Front-right tasset
        (76.0, 0.26, 0.62, "upper_leg_l", False),    # Outer-left hip tasset
        (-76.0, 0.26, 0.62, "upper_leg_r", False),   # Outer-right hip tasset
        (132.0, 0.24, 0.54, "upper_leg_l", False),   # Rear-left hip guard
        (-132.0, 0.24, 0.54, "upper_leg_r", False),  # Rear-right hip guard
    ]
    for ti, (ang_d, hw, tlen, leg_b, is_front) in enumerate(tasset_specs):
        # Convert ang_d where 0=+Y front, +90=+X left, -90=-X right, +-180=-Y back
        base_ang = pi * 0.5 - math.radians(ang_d)
        n_r, n_c = 5, 5
        outer_g, inner_g, w_g = [], [], []
        for ir in range(n_r):
            v = ir / (n_r - 1)
            z = 1.35 - v * tlen
            rad_flare = 0.285 + 0.145 * v + 0.018 * sin(v * pi)
            thick = 0.018 * (1.0 - 0.35 * v)
            w_row = blend_w("hips", leg_b, smoothstep(0.10, 0.72, v))
            o_row, i_row, wg_row = [], [], []
            for ic in range(n_c):
                u = (ic / (n_c - 1)) * 2.0 - 1.0  # -1..+1 across plate width
                # Taper to a sharp gothic chevron point at bottom!
                width_scale = 1.0 - 0.55 * (v ** 1.6)
                a = base_ang + u * hw * width_scale
                ca, sa = cos(a), sin(a)
                keel = (1.0 - abs(u)) * 0.024 * (0.4 + 0.6 * v)
                z_pt = z - (1.0 - abs(u)) * 0.085 * (v ** 1.2)
                rx = rad_flare * 1.06 + keel
                ry = rad_flare * (0.86 if sa > 0 else 0.90) + keel
                p_out = Vector((rx * ca, -0.01 + ry * sa, z_pt))
                p_in = Vector(((rx - thick) * ca, -0.01 + (ry - thick) * sa, z_pt + 0.004))
                o_row.append(p_out)
                i_row.append(p_in)
                wg_row.append(w_row)
            outer_g.append(o_row)
            inner_g.append(i_row)
            w_g.append(wg_row)
        steel.solid_plate(outer_g, inner_g, w_g, flat=False)

        # Razor cobalt-sapphire ice-shard blade fused onto the bottom tip of each tasset!
        tip_p = outer_g[-1][n_c // 2]
        tip_dir = Vector((cos(base_ang) * 0.24, sin(base_ang) * 0.24, -0.94)).normalized()
        crystal.crystal_spire(tip_p + Vector((0.0, 0.0, 0.06)), tip_dir, 0.20 if is_front else 0.24, 0.028,
                              blend_w("hips", leg_b, 0.78), sides=5, embed=0.05, salt=50.0 + ti * 3.1, flat_ratio=0.65)

    # Central gothic groin/tabard armor pendant with glowing frost rune trim
    n_r, n_c = 5, 5
    o_tab, i_tab, w_tab = [], [], []
    for ir in range(n_r):
        v = ir / (n_r - 1)
        z = 1.33 - v * 0.48
        y_base = 0.245 + 0.045 * v
        hw_x = 0.095 * (1.0 - 0.65 * (v ** 1.5))
        o_r, i_r, wr = [], [], []
        for ic in range(n_c):
            u = (ic / (n_c - 1)) * 2.0 - 1.0
            keel = (1.0 - abs(u)) * 0.022
            z_pt = z - (1.0 - abs(u)) * 0.06 * v
            o_r.append(Vector((u * hw_x, y_base + keel, z_pt)))
            i_r.append(Vector((u * hw_x, y_base + keel - 0.016, z_pt + 0.004)))
            wr.append("hips")
        o_tab.append(o_r)
        i_tab.append(i_r)
        w_tab.append(wr)
    steel.solid_plate(o_tab, i_tab, w_tab, flat=False)
    crystal.crystal_spire(Vector((0.0, 0.295, 0.90)), Vector((0.0, 0.14, -0.99)), 0.18, 0.025, "hips", sides=5, embed=0.04, salt=77.0, flat_ratio=0.6)


# ---------------------------------------------------------------------------
# 3. Towering Jagged Cobalt-Sapphire Crystal Pauldrons & Armored Arms/Gauntlets


def build_pauldrons_and_arms(steel: PartBuilder, crystal: PartBuilder) -> None:
    """Broad commanding gothic double-tiered obsidian pauldrons crowned with
    explosive towering cobalt-sapphire crystal spires, fluted armored arms,
    winged spiked elbow couters, crystal-crested vambraces, and articulated gauntlets."""
    for side, sx in (("l", 1.0), ("r", -1.0)):
        sh_b = f"shoulder_{side}"
        ua_b = f"upper_arm_{side}"
        la_b = f"lower_arm_{side}"
        ha_b = f"hand_{side}"
        sh = Vector(JOINTS[ua_b][0])
        el = Vector(JOINTS[la_b][0])
        wr = Vector(JOINTS[ha_b][0])
        ht = Vector(JOINTS[ha_b][1])

        # --- A. Broad Multi-Tiered Gothic Obsidian Pauldrons (SOLIDLY SEATED ON SHOULDER — ZERO AIR GAP!) ---
        # Heavy forged inner-shoulder dome housing + broad sweeping upper pauldron + articulated lower lame!
        steel.ellipsoid(sh + Vector((sx * 0.03, 0.0, 0.02)), (0.20, 0.21, 0.165), blend_w(sh_b, ua_b, 0.38), segs=12, rings=6, flat=False)

        for tier, (z_off, rad_x, rad_y, z_span, flare) in enumerate((
            (-0.045, 0.255, 0.245, 0.205, 0.075),  # Broad commanding upper pauldron hugging shoulder & chest!
            (-0.175, 0.210, 0.200, 0.165, 0.055),  # Articulated lower overlapping shoulder lame
        )):
            nr, nc = 8, 12
            og, ig, wg = [], [], []
            for ir in range(nr):
                v = ir / (nr - 1)  # 0 = inner-top collar lip resting onto torso, 1 = outer flared gothic rim
                ang_el = 0.08 + v * 1.48
                w_p = blend_w(sh_b, ua_b, smoothstep(0.18, 0.85, v) if tier == 0 else 0.72)
                orow, irow, wrow = [], [], []
                for ic in range(nc):
                    u = (ic / (nc - 1)) * 2.0 - 1.0  # -1 = back, 0 = outer ridge, +1 = front
                    az = u * 1.42
                    local_out = sin(ang_el)
                    local_up = cos(ang_el)
                    px = sh.x + sx * (-0.09 + (rad_x + flare * v) * local_out * cos(az * 0.62))
                    py = sh.y + (rad_y + 0.030 * v) * sin(az) * (0.48 + 0.62 * local_out)
                    pz = sh.z + z_off + z_span * local_up - 0.025 * (v ** 2)
                    # Sculpted central gothic keel + fierce upturned inner collar wing!
                    keel = (1.0 - abs(u)) ** 2
                    pz += 0.036 * keel * (0.4 + 0.6 * (1.0 - v)) + (0.055 * (1.0 - v) ** 2.2 if tier == 0 else 0.0)
                    px += sx * (0.032 * keel * local_out)
                    thick = 0.024
                    n_approx = Vector((sx * local_out * cos(az * 0.62), sin(az) * 0.7, max(0.22, local_up))).normalized()
                    orow.append(Vector((px, py, pz)))
                    irow.append(Vector((px, py, pz)) - n_approx * thick)
                    wrow.append(w_p)
                og.append(orow)
                ig.append(irow)
                wg.append(wrow)
            steel.solid_plate(og, ig, wg, flat=False)

        # --- B. Towering Jagged Cobalt-Sapphire Crystal Pauldron Spires (Deeply Rooted Inside Pauldron Steel!) ---
        scale_c = 1.12 if side == "r" else 1.00
        pauldron_crystals = [
            # (rel_offset_xyz, dir_xyz, length, radius, salt)
            ((sx * 0.04, 0.00, 0.11), (sx * 0.40, -0.06, 0.91), 0.42 * scale_c, 0.072, 101.0),  # Hero towering spire!
            ((sx * 0.14, 0.07, 0.07), (sx * 0.64, 0.28, 0.71), 0.34 * scale_c, 0.056, 107.0),   # Front-outer shard
            ((sx * 0.13, -0.09, 0.07), (sx * 0.58, -0.44, 0.68), 0.36 * scale_c, 0.058, 113.0), # Rear-swept glacier fang
            ((sx * 0.19, -0.01, -0.02), (sx * 0.88, -0.10, 0.46), 0.30 * scale_c, 0.050, 119.0),# Wide lateral crystal wing!
            ((sx * -0.02, -0.09, 0.10), (sx * 0.22, -0.34, 0.91), 0.28 * scale_c, 0.046, 127.0),# Inner-back crown crystal
            ((sx * 0.16, 0.11, -0.03), (sx * 0.74, 0.56, 0.36), 0.23 * scale_c, 0.040, 131.0),  # Front shoulder fang
        ]
        for ci, (rel, dxyz, clen, crad, csalt) in enumerate(pauldron_crystals):
            root_c = sh + Vector(rel)
            w_c = blend_w(sh_b, ua_b, 0.28 if ci < 3 else 0.55)
            crystal.crystal_spire(root_c, Vector(dxyz), clen, crad, w_c, sides=6, embed=0.095, salt=csalt + sx * 17.0)

        # --- C. Continuous Articulated Armored Arm (Rerebrace -> Spiked Elbow -> Fluted Vambrace) ---
        arm_stations = [
            (sh + Vector((-sx * 0.08, 0.0, 0.02)), (0.125, 0.132), blend_w(sh_b, ua_b, 0.35)),
            (sh.lerp(el, 0.22), (0.128, 0.136), ua_b),
            (sh.lerp(el, 0.65), (0.114, 0.122), ua_b),
            (el, (0.110, 0.118), blend_w(ua_b, la_b, 0.50)),
            (el.lerp(wr, 0.28), (0.124, 0.130), la_b),   # Broad flared armored vambrace!
            (el.lerp(wr, 0.72), (0.105, 0.112), la_b),
            (wr, (0.088, 0.092), blend_w(la_b, ha_b, 0.45)),
            (wr.lerp(ht, 0.58), (0.094, 0.076), ha_b),
            (ht, (0.080, 0.056), ha_b),
        ]
        steel.tube(
            [s[0] for s in arm_stations],
            [s[1] for s in arm_stations],
            [s[2] for s in arm_stations],
            sides=14, hint=Vector((0.0, 1.0, 0.0)),
            super_exp=0.88,
            keel_dir=Vector((sx * 0.85, -0.52, 0.0)).normalized(),
            keel_amp=0.028,
        )

        # Forged Gothic Vambrace Rib Collars & Upper-Arm Plate Bands
        for t_ring, bone_r, r_band in ((0.45, ua_b, 0.128), (0.20, la_b, 0.132), (0.78, la_b, 0.106)):
            center_r = sh.lerp(el, t_ring) if bone_r == ua_b else el.lerp(wr, t_ring)
            tang_r = (el - sh).normalized() if bone_r == ua_b else (wr - el).normalized()
            steel.tube(
                [center_r - tang_r * 0.018, center_r, center_r + tang_r * 0.018],
                [r_band * 0.96, r_band * 1.08, r_band * 0.96],
                bone_r, sides=10, hint=Vector((0.0, 1.0, 0.0)), flat=True,
            )

        # Spiked Gothic Elbow Couter Fin + Cobalt Crystal Forearm Spurs
        steel.crystal_spire(
            el + Vector((sx * 0.07, -0.06, 0.02)),
            Vector((sx * 0.68, -0.68, 0.26)),
            0.22, 0.052, blend_w(ua_b, la_b, 0.55), sides=4, embed=0.05, salt=150.0 + sx, flat_ratio=0.55,
        )
        crystal.crystal_spire(
            el.lerp(wr, 0.30) + Vector((sx * 0.09, -0.04, 0.02)),
            Vector((sx * 0.78, -0.52, 0.34)),
            0.22, 0.036, la_b, sides=6, embed=0.045, salt=161.0 + sx,
        )
        crystal.crystal_spire(
            el.lerp(wr, 0.66) + Vector((sx * 0.08, -0.02, 0.01)),
            Vector((sx * 0.82, -0.45, 0.20)),
            0.16, 0.028, la_b, sides=6, embed=0.04, salt=167.0 + sx,
        )

        # --- D. Articulated Armored Warlord Gauntlets ---
        if side == "r":
            # Right armored gauntlet clenched firmly around the Glacier Greatsword hilt!
            for off_s in (-0.060, -0.020, 0.020, 0.060):
                base = SWORD_GRIP + SWORD_AXIS * off_s + Vector((-0.075, -0.015, 0.040))
                mid = SWORD_GRIP + SWORD_AXIS * off_s + Vector((-0.055, 0.010, -0.055))
                tip = SWORD_GRIP + SWORD_AXIS * off_s + Vector((0.038, 0.025, -0.045))
                steel.tube([base, mid, tip], [0.022, 0.019, 0.014], ha_b, sides=5, flat=True)
            th_path = [
                SWORD_GRIP + SWORD_AXIS * (-0.045) + Vector((0.055, 0.01, 0.055)),
                SWORD_GRIP + SWORD_AXIS * (0.015) + Vector((0.045, 0.03, 0.062)),
                SWORD_GRIP + SWORD_AXIS * (0.055) + Vector((-0.020, 0.03, 0.052)),
            ]
            steel.tube(th_path, [0.024, 0.020, 0.015], ha_b, sides=5, flat=True)
        else:
            # Left gauntleted warlord claw hand (ready to channel Prism frost magic!)
            finger_specs = [
                (-0.048, 0.038, 0.135, 0.55),
                (-0.014, 0.048, 0.148, 0.65),
                (0.022, 0.042, 0.140, 0.76),
                (0.054, 0.026, 0.115, 0.85),
            ]
            for ox, oy, flen, curl in finger_specs:
                f0 = ht + Vector((ox, oy, 0.02))
                f1 = f0 + Vector((ox * 0.15 - 0.018 * curl, 0.042, -flen * 0.52))
                f2 = f1 + Vector((-0.052 * curl, 0.010 - 0.038 * curl, -flen * 0.48))
                steel.tube([f0, f1, f2], [0.020, 0.016, 0.008], ha_b, sides=4, flat=True)
            t0 = wr.lerp(ht, 0.62) + Vector((-0.068, 0.045, 0.01))
            t1 = t0 + Vector((-0.048, 0.055, -0.045))
            t2 = t1 + Vector((0.015, 0.025, -0.052))
            steel.tube([t0, t1, t2], [0.024, 0.019, 0.011], ha_b, sides=4, flat=True)


# ---------------------------------------------------------------------------
# 4. Armored Legs, Spiked Crystal Knee Poleyns, Fluted Greaves & Gothic Sabatons


def build_legs_and_sabatons(steel: PartBuilder, crystal: PartBuilder) -> None:
    for side, sx in (("l", 1.0), ("r", -1.0)):
        ul_b = f"upper_leg_{side}"
        ll_b = f"lower_leg_{side}"
        ft_b = f"foot_{side}"
        hip = Vector(JOINTS[ul_b][0])
        knee = Vector(JOINTS[ll_b][0])
        ankle = Vector(JOINTS[ft_b][0])

        # Continuous heavy armored cuisse + fluted shin greave with sharp front shin-keel!
        stations = [
            (hip + Vector((0.0, 0.0, 0.06)), (0.155, 0.165), blend_w("hips", ul_b, 0.55)),
            (hip.lerp(knee, 0.34), (0.152, 0.162), ul_b),
            (hip.lerp(knee, 0.72), (0.132, 0.142), ul_b),
            (knee + Vector((0.0, 0.025, 0.01)), (0.134, 0.152), blend_w(ul_b, ll_b, 0.50)),
            (knee.lerp(ankle, 0.28) + Vector((0.0, -0.012, 0.0)), (0.132, 0.148), ll_b),
            (knee.lerp(ankle, 0.68), (0.106, 0.118), ll_b),
            (ankle + Vector((0.0, 0.0, 0.04)), (0.095, 0.105), blend_w(ll_b, ft_b, 0.35)),
            (ankle + Vector((0.0, 0.01, -0.03)), (0.092, 0.112), ft_b),
        ]
        steel.tube(
            [s[0] for s in stations],
            [s[1] for s in stations],
            [s[2] for s in stations],
            sides=14, hint=Vector((0.0, 1.0, 0.0)),
            super_exp=0.88,
            keel_dir=Vector((0.0, 1.0, 0.0)),
            keel_amp=0.032,
        )

        # Spiked Gothic Knee Poleyn Wing + Forward-Angled Cobalt-Sapphire Knee Crystal!
        steel.crystal_spire(
            knee + Vector((sx * 0.02, 0.105, 0.02)),
            Vector((sx * 0.12, 0.86, 0.48)),
            0.16, 0.056, blend_w(ul_b, ll_b, 0.55), sides=4, embed=0.05, salt=210.0 + sx, flat_ratio=0.72,
        )
        crystal.crystal_spire(
            knee + Vector((sx * 0.025, 0.125, 0.035)),
            Vector((sx * 0.16, 0.78, 0.60)),
            0.18, 0.034, blend_w(ul_b, ll_b, 0.55), sides=6, embed=0.045, salt=215.0 + sx,
        )
        # Lateral calf glacier-fin spur on outer greave
        crystal.crystal_spire(
            knee.lerp(ankle, 0.34) + Vector((sx * 0.11, -0.02, 0.0)),
            Vector((sx * 0.82, -0.35, 0.45)),
            0.17, 0.028, ll_b, sides=5, embed=0.04, salt=225.0 + sx,
        )

        # Broad Flat-Grounded Pointed Gothic Sabatons resting solidly at z = 0.004 m!
        sab_specs = [
            (ankle.y - 0.115, 0.078, 0.005, 0.105),
            (ankle.y - 0.015, 0.102, 0.004, 0.135),
            (ankle.y + 0.110, 0.108, 0.004, 0.118),
            (ankle.y + 0.235, 0.095, 0.004, 0.082),
            (ankle.y + 0.315, 0.048, 0.005, 0.044),
            (ankle.y + 0.355, 0.016, 0.008, 0.022),  # Fierce pointed armored sabaton toe!
        ]
        f_rows = []
        for fy, fw, z_bot, z_top in sab_specs:
            pts = []
            for j in range(14):
                ang = tau * j / 14
                ca, sa = cos(ang), sin(ang)
                px = ankle.x + sx * 0.010 + fw * ca
                if sa < 0.0:
                    pz = z_bot + 0.005 * (1.0 + sa)
                else:
                    # Crisp armored dorsal instep ridge
                    keel = (sa ** 3) * 0.018
                    pz = z_bot + (z_top - z_bot) * (sa ** 0.72) + keel
                pts.append(Vector((px, fy, pz)))
            f_rows.append((pts, ft_b))
        steel.loft(f_rows, cap_start=True, cap_end=True, flat=False)


# ---------------------------------------------------------------------------
# 5. Dramatic Tattered Midnight-Indigo Frost-Edged War Cape (`cape_upper`, `cape_lower`)


def build_war_cape(cape: PartBuilder, steel: PartBuilder) -> None:
    """Sweeping tattered midnight-indigo war cape hanging from heavy obsidian
    shoulder mantle clasps behind the Sovereign's heels (z = 0.08..0.24 m jagged hem)."""
    # Heavy forged obsidian shoulder mantle bar & twin clasps pinning the cape cleanly OVER dorsal plate!
    steel.tube(
        [
            Vector((0.36, -0.22, 1.94)),
            Vector((0.18, -0.26, 1.96)),
            Vector((0.00, -0.27, 1.965)),
            Vector((-0.18, -0.26, 1.96)),
            Vector((-0.36, -0.22, 1.94)),
        ],
        [(0.042, 0.032), (0.048, 0.036), (0.054, 0.040), (0.048, 0.036), (0.042, 0.032)],
        "chest", sides=6, flat=True,
    )
    for sx in (1.0, -1.0):
        steel.ellipsoid(Vector((sx * 0.30, -0.23, 1.95)), (0.068, 0.052, 0.058), "chest", segs=6, rings=4, flat=True)

    n_rows = 16
    n_cols = 23  # Odd count gives crisp symmetric central pleat + 7 dramatic tattered hem tails!
    outer_g: list[list[Vector]] = []
    inner_g: list[list[Vector]] = []
    w_g: list[list[dict[str, float]]] = []

    # 7 distinct tattered bottom hem tips (deep V-notches between ragged war-cape tongues!)
    def tatter_drop(u: float) -> float:
        teeth = abs(sin(u * pi * 3.5))  # 7 bold jagged cloth tongues!
        notch = 0.17 * (1.0 - teeth ** 0.72)
        edge_lift = 0.12 * (u * u)
        asym = 0.045 * sin(u * 5.2 + 0.6)
        return notch + edge_lift + asym

    for ir in range(n_rows):
        v = ir / (n_rows - 1)  # 0 = shoulder clasp top (z=1.95), 1 = tattered bottom hem (z~0.08..0.28)
        half_w = 0.36 + 0.27 * (v ** 0.85)  # Sweeps wide from 0.72 m at shoulders to 1.26 m near heels!
        # Positioned cleanly behind dorsal plate (y=-0.275 at top) with graceful S-curve drape!
        y_center = -0.275 - 0.14 * v - 0.18 * (v ** 1.65) + 0.030 * sin(v * pi * 1.4)
        z_base = 1.95 - 1.83 * v

        # Smooth multi-bone cape weighting: chest -> cape_upper -> cape_lower
        if v < 0.18:
            w_row = blend_w("chest", "cape_upper", smoothstep(0.02, 0.18, v))
        elif v < 0.56:
            w_row = blend_w("cape_upper", "cape_lower", smoothstep(0.30, 0.56, v))
        else:
            w_row = {"cape_lower": 1.0}

        o_row, i_row, wg_row = [], [], []
        for ic in range(n_cols):
            u = (ic / (n_cols - 1)) * 2.0 - 1.0  # -1..+1
            px = u * half_w
            # Deep vertical wind-swept cloth folds growing fuller down the cape length
            fold_amp = (0.012 + 0.052 * (v ** 1.15))
            fold_y = fold_amp * cos(u * pi * 3.5) + 0.020 * v * sin(u * pi * 2.0 + 0.4)
            # Subtle shoulder wrap without penetrating backplate
            wrap_y = 0.06 * (u * u) * (1.0 - 0.55 * v)
            py = y_center + wrap_y + fold_y
            # Apply dramatic jagged tattered cutouts along the lower hem
            tatter = tatter_drop(u) * smoothstep(0.55, 1.0, v)
            pz = max(0.065, z_base + tatter)
            thick = 0.014 * (1.0 - 0.35 * v)
            o_row.append(Vector((px, py - thick * 0.5, pz)))
            i_row.append(Vector((px, py + thick * 0.5, pz)))
            wg_row.append(w_row)
        outer_g.append(o_row)
        inner_g.append(i_row)
        w_g.append(wg_row)

    cape.solid_plate(outer_g, inner_g, w_g, flat=False)


# ---------------------------------------------------------------------------
# 6. Colossal ~2.60 m Glacier Greatsword (`sword_bone` parented to `hand_r`)


def build_glacier_greatsword(steel: PartBuilder, crystal: PartBuilder, glow: PartBuilder) -> None:
    """Sweeping ~2.60 m crystalline frost-runed broadsword gripped cleanly in hand_r:
    - Spiked obsidian-steel & sapphire pommel (s = -0.52 .. -0.34 m)
    - Long two-handed forged ribbed grip (s = -0.34 .. +0.16 m)
    - Spiked sweeping gothic frost crossguard with glowing cyan rune heart (s = +0.16 .. +0.36 m)
    - Heavy blackened forged fullered blade spine (s = +0.30 .. +1.76 m)
    - Incised glowing cyan frost-core rune channel on both faces (`GlacierSovereign_Glow`)
    - Jagged asymmetrical cobalt-sapphire to ice-cyan crystalline blade edges & razor tip (to +2.08 m)!
    Total length = 2.60 m!
    """
    b = "sword_bone"

    def sw(s: float, e: float, f: float) -> Vector:
        """Sword-local point: s along blade axis, e across blade width, f blade thickness."""
        return SWORD_GRIP + SWORD_AXIS * s + SWORD_EDGE * e + SWORD_FLAT * f

    # 1. Spiked Obsidian-Steel Pommel + Embedded Sapphire Pommel Crystal
    pommel_rows = [
        (sw(-0.52, 0.0, 0.0), 0.012, 0.012),
        (sw(-0.46, 0.0, 0.0), 0.056, 0.044),
        (sw(-0.40, 0.0, 0.0), 0.062, 0.048),
        (sw(-0.34, 0.0, 0.0), 0.036, 0.030),
    ]
    steel.tube([p[0] for p in pommel_rows], [(p[1], p[2]) for p in pommel_rows], b, sides=6, hint=SWORD_EDGE, flat=True)
    crystal.crystal_spire(sw(-0.48, 0.0, 0.0), -SWORD_AXIS, 0.10, 0.030, b, sides=6, embed=0.03, salt=301.0)
    for se in (1.0, -1.0):
        steel.crystal_spire(sw(-0.42, se * 0.045, 0.0), (SWORD_EDGE * se * 0.85 - SWORD_AXIS * 0.52), 0.095, 0.022, b, sides=4, embed=0.02, salt=305.0 + se)

    # 2. Long Two-Handed Ribbed Forged Hilt Grip (s = -0.34 .. +0.16 m)
    hilt_stations = [
        (sw(-0.34, 0.0, 0.0), (0.030, 0.026)),
        (sw(-0.22, 0.0, 0.0), (0.027, 0.023)),
        (sw(-0.10, 0.0, 0.0), (0.033, 0.028)),  # Central hand-divider collar ring!
        (sw(0.02, 0.0, 0.0), (0.028, 0.024)),
        (sw(0.16, 0.0, 0.0), (0.038, 0.032)),
    ]
    steel.tube([p[0] for p in hilt_stations], [p[1] for p in hilt_stations], b, sides=8, hint=SWORD_EDGE, flat=False)

    # 3. Spiked Sweeping Gothic Frost Crossguard (spans 0.64 m across!)
    # Central armored guard housing
    guard_box = []
    for s_val, ew, fw in ((0.15, 0.09, 0.048), (0.23, 0.135, 0.056), (0.33, 0.115, 0.042), (0.38, 0.068, 0.028)):
        pts = [
            sw(s_val, ew, 0.0),
            sw(s_val, ew * 0.55, fw),
            sw(s_val, -ew * 0.55, fw),
            sw(s_val, -ew, 0.0),
            sw(s_val, -ew * 0.55, -fw),
            sw(s_val, ew * 0.55, -fw),
        ]
        guard_box.append((pts, b))
    steel.loft(guard_box, cap_start=True, cap_end=True, flat=True)

    # Sweeping forward-angled gothic quillon wings + icicle crystal quillon fangs!
    for se in (1.0, -1.0):
        q_path = [
            sw(0.22, se * 0.08, 0.0),
            sw(0.27, se * 0.20, 0.0),
            sw(0.35, se * 0.30, 0.0),
            sw(0.42, se * 0.34, 0.0),
        ]
        steel.tube(q_path, [(0.042, 0.032), (0.036, 0.026), (0.024, 0.018), (0.008, 0.008)], b, sides=5, hint=SWORD_FLAT, flat=True)
        # Jagged cobalt crystal icicle fangs flaring off both crossguard wings!
        crystal.crystal_spire(
            sw(0.28, se * 0.21, 0.0),
            (SWORD_AXIS * 0.65 + SWORD_EDGE * se * 0.76),
            0.24, 0.034, b, sides=6, embed=0.04, salt=320.0 + se,
        )
        crystal.crystal_spire(
            sw(0.23, se * 0.16, 0.0),
            (-SWORD_AXIS * 0.45 + SWORD_EDGE * se * 0.89),
            0.15, 0.025, b, sides=5, embed=0.03, salt=325.0 + se,
        )

    # Glowing frost-core jewel inlaid on both faces of the crossguard center!
    for sf in (1.0, -1.0):
        glow.crystal_spire(sw(0.24, 0.0, sf * 0.042), SWORD_FLAT * sf, 0.042, 0.038, b, sides=4, embed=0.025, salt=330.0 + sf)

    # 4. Dark Forged Blackened-Steel Fullered Blade Spine (s = +0.34 .. +1.74 m)
    spine_specs = [
        # (s, half_width, half_thick)
        (0.34, 0.092, 0.034),
        (0.55, 0.088, 0.030),
        (0.88, 0.078, 0.027),
        (1.22, 0.068, 0.024),
        (1.52, 0.052, 0.019),
        (1.74, 0.022, 0.012),
    ]
    sp_rows = []
    for s_val, ew, fw in spine_specs:
        pts = [
            sw(s_val, ew, 0.0),
            sw(s_val, ew * 0.58, fw),
            sw(s_val, 0.0, fw * 0.68),    # Recessed central fuller valley!
            sw(s_val, -ew * 0.58, fw),
            sw(s_val, -ew, 0.0),
            sw(s_val, -ew * 0.58, -fw),
            sw(s_val, 0.0, -fw * 0.68),   # Recessed central fuller valley!
            sw(s_val, ew * 0.58, -fw),
        ]
        sp_rows.append((pts, b))
    steel.loft(sp_rows, cap_start=True, cap_end=True, flat=True)

    # Forged serrated steel ricasso collar teeth clutching the crystal blade
    for se in (1.0, -1.0):
        for s_t, len_t in ((0.50, 0.14), (0.78, 0.11)):
            steel.crystal_spire(
                sw(s_t, se * 0.075, 0.0),
                (SWORD_AXIS * 0.72 + SWORD_EDGE * se * 0.69),
                len_t, 0.022, b, sides=4, embed=0.035, salt=340.0 + s_t * 10 + se, flat_ratio=0.55,
            )

    # 5. Glowing Glacial Core Rune Channel (`GlacierSovereign_Glow`) Running Down Both Fuller Faces!
    for sf in (1.0, -1.0):
        glow.tube(
            [sw(0.36, 0.0, sf * 0.025), sw(0.85, 0.0, sf * 0.022), sw(1.36, 0.0, sf * 0.018), sw(1.70, 0.0, sf * 0.012)],
            [(0.016, 0.008), (0.015, 0.0075), (0.012, 0.0065), (0.005, 0.004)],
            b, sides=4, hint=SWORD_EDGE, flat=True,
        )
        # Angled runic frost glyphs branching along the dark fuller
        for s_g in (0.58, 0.90, 1.22, 1.50):
            for se in (1.0, -1.0):
                glow.tube(
                    [sw(s_g, 0.0, sf * 0.022), sw(s_g + 0.065, se * 0.048, sf * 0.024)],
                    [0.006, 0.003], b, sides=4, hint=SWORD_EDGE, flat=True,
                )

    # 6. Broad Sweeping Jagged Asymmetrical Glacial Crystal Blade (`GlacierSovereign_Crystal`)!
    # Envelops the forged steel spine with razor beveled sapphire-cyan ice edges + asymmetrical serrations!
    blade_specs = [
        # (s, +edge_width_outer, -edge_width_inner, half_thick)
        (0.35, 0.135, 0.115, 0.026),
        (0.58, 0.175, 0.130, 0.025),  # Bold wide flare near base
        (0.76, 0.140, 0.145, 0.024),  # Dramatic asymmetrical glacial notch!
        (1.02, 0.195, 0.138, 0.023),  # Jagged crystal belly swell
        (1.24, 0.155, 0.158, 0.021),
        (1.48, 0.172, 0.125, 0.019),  # Outer barb shoulder
        (1.74, 0.118, 0.095, 0.015),
        (1.94, 0.062, 0.048, 0.010),
        (2.08, 0.006, 0.006, 0.004),  # Razor glacial greatsword apex (total length = 2.60 m!)
    ]
    bl_rows = []
    for s_val, ep, em, fw in blade_specs:
        pts = [
            sw(s_val, ep, 0.0),                  # Razor +edge
            sw(s_val, ep * 0.56, fw),            # Upper bevel ridge
            sw(s_val, -em * 0.56, fw),           # Upper bevel ridge
            sw(s_val, -em, 0.0),                 # Razor -edge
            sw(s_val, -em * 0.56, -fw),          # Lower bevel ridge
            sw(s_val, ep * 0.56, -fw),           # Lower bevel ridge
        ]
        bl_rows.append((pts, b))
    crystal.loft(bl_rows, cap_start=True, cap_end=True, flat=True)

    # Extra jagged asymmetrical frozen crystal fangs jutting dynamically off the blade edges!
    blade_fangs = [
        (0.60, 0.155, 1.0, 0.19, 0.028),
        (1.04, 0.175, 1.0, 0.22, 0.030),
        (1.48, 0.155, 1.0, 0.18, 0.026),
        (0.82, 0.130, -1.0, 0.16, 0.024),
        (1.28, 0.140, -1.0, 0.17, 0.025),
    ]
    for fi, (s_f, e_f, se, flen, frad) in enumerate(blade_fangs):
        crystal.crystal_spire(
            sw(s_f, se * e_f, 0.0),
            (SWORD_AXIS * 0.80 + SWORD_EDGE * se * 0.60),
            flen, frad, b, sides=4, embed=0.055, salt=360.0 + fi * 7.3, flat_ratio=0.45,
        )


# ---------------------------------------------------------------------------
# Assemble Geometry & Armature


def build_geometry() -> tuple[bpy.types.Object, float]:
    parts = {m: PartBuilder(m) for m in MAT_ORDER}
    build_helm_and_crown(parts[MAT_STEEL], parts[MAT_CRYSTAL], parts[MAT_GLOW])
    build_torso_and_tassets(parts[MAT_STEEL], parts[MAT_CRYSTAL], parts[MAT_GLOW])
    build_pauldrons_and_arms(parts[MAT_STEEL], parts[MAT_CRYSTAL])
    build_legs_and_sabatons(parts[MAT_STEEL], parts[MAT_CRYSTAL])
    build_war_cape(parts[MAT_CAPE], parts[MAT_STEEL])
    build_glacier_greatsword(parts[MAT_STEEL], parts[MAT_CRYSTAL], parts[MAT_GLOW])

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

    # Guarantee grounded sabatons cleanly at z >= 0.002 m
    min_z = min(v.co.z for v in mesh_obj.data.vertices)
    if min_z < 0.002:
        shift = 0.003 - min_z
        for v in mesh_obj.data.vertices:
            if v.co.z < 0.025:
                v.co.z += shift
        mesh_obj.data.update()

    peak_z = max(v.co.z for v in mesh_obj.data.vertices)
    shoulder_h = max(
        v.co.z for v in mesh_obj.data.vertices
        if 0.28 < abs(v.co.x) < 0.65 and -0.22 < v.co.y < 0.26 and v.co.z < 2.25
    )
    tris = len(mesh_obj.data.polygons)
    print(f"GLACIER_SOVEREIGN_MESH verts={len(mesh_obj.data.vertices)} tris={tris} peak_z={peak_z:.3f} shoulder_h={shoulder_h:.3f}")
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


def sample_surface(mat_name: str, p: np.ndarray, nrm: np.ndarray, curv: np.ndarray) -> dict[str, np.ndarray | None]:
    tab = field._table(SEED + (hash(mat_name) & 0xFFFF))
    sm = field._smoothstep
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    nz = nrm[:, 2]
    cavity = sm(0.06, -0.72, curv)
    ridge = sm(0.10, 0.80, curv)

    broad = field._fbm3(p, (3.2, 3.2, 3.2), SEED + 11, tab, 3)
    med = field._fbm3(p, (14.0, 14.0, 14.0), SEED + 29, tab, 3)
    fine = field._fbm3(p, (52.0, 52.0, 52.0), SEED + 47, tab, 2)
    micro = field._value3(p, (170.0, 170.0, 170.0), SEED + 71, tab)

    if mat_name == MAT_STEEL:
        # Dark blackened slate-blue forged plate (#161e2a base) with crisp metallic sheen,
        # brushed gothic steel micro-grain, frosty silver-ice bevel edge highlights, and
        # pitch-black hollow void interior inside the helm face opening!
        hammer = field._ridged(field._fbm3(p, (18.0, 18.0, 18.0), SEED + 101, tab, 3))
        brush = field._fbm3(p, (56.0, 14.0, 56.0), SEED + 113, tab, 2)
        scratch = sm(0.76, 0.94, field._ridged(field._fbm3(p, (28.0, 28.0, 9.0), SEED + 127, tab, 2)))

        # Core dark blackened slate-blue steel (#161e2a -> #25344a honed satin finish)
        # Clean forged plate grain (NOT lumpy melted tar!) with razor icy-silver frost-rim bevels!
        steel_col = mix_rgb((0.082, 0.114, 0.162), (0.175, 0.238, 0.328), np.clip(0.35 * hammer + 0.40 * brush + 0.25 * broad, 0.0, 1.0))
        sharp_ridge = sm(0.45, 0.90, curv)
        bevel_frost = np.clip(sharp_ridge * 0.72 + scratch * 0.24, 0.0, 0.74)
        frost_rim_col = mix_rgb((0.46, 0.66, 0.86), (0.76, 0.92, 1.00), sharp_ridge)
        col = steel_col * (1.0 - bevel_frost[:, None] * 0.54) + frost_rim_col * (bevel_frost[:, None] * 0.54)

        # Subtle hoarfrost rime dusting on lower sabaton edges & recessed seams
        rime = np.clip(sm(0.26, 0.03, z) * sm(0.56, 0.82, med) * 0.40 + cavity * sm(0.68, 0.90, fine) * 0.18, 0.0, 0.42)
        col = col * (1.0 - rime[:, None] * 0.38) + np.array((0.60, 0.82, 0.97), np.float32) * (rime[:, None] * 0.38)
        col *= np.clip(1.0 - 0.36 * cavity + 0.05 * (micro - 0.5), 0.20, 1.12)[:, None]

        # PITCH-BLACK HOLLOW HELM FACE VOID behind the angular visor!
        d_void = np.sqrt(((x - HOLLOW_FACE_CENTER.x) / 0.122) ** 2 + ((y - HOLLOW_FACE_CENTER.y) / 0.122) ** 2 + ((z - HOLLOW_FACE_CENTER.z) / 0.138) ** 2)
        in_void = sm(1.06, 0.78, d_void)
        col = col * (1.0 - in_void[:, None]) + np.array((0.004, 0.007, 0.012), np.float32) * in_void[:, None]

        # Crisp subtle machined forged steel micro-relief (never lumpy!)
        height = np.clip(0.50 + 0.07 * (hammer - 0.5) + 0.08 * (brush - 0.5) + 0.12 * sharp_ridge - 0.10 * cavity - 0.10 * scratch, 0.0, 1.0)
        metallic = np.clip((0.86 - 0.50 * rime + 0.08 * sharp_ridge) * (1.0 - in_void), 0.0, 0.94)
        rough = np.clip((0.30 + 0.18 * cavity + 0.35 * rime - 0.10 * sharp_ridge + 0.05 * (micro - 0.5)) * (1.0 - in_void) + 0.96 * in_void, 0.20, 0.96)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=None)

    if mat_name == MAT_CRYSTAL:
        # Rich deep cobalt-to-ice-cyan sculpted glacier crystal (#2484d8 -> #b8f4ff),
        # internal Voronoi crystalline facets, glossy roughness ~0.14, subtle rim emissive!
        f1, edge = voronoi_3d(p, 11.5, SEED + 211)
        crack = sm(0.22, 0.03, edge)
        vein = field._ridged(field._fbm3(p, (10.0, 10.0, 10.0), SEED + 223, tab, 3))
        # Height/tip brightness gradient so spire tips & blade edges gleam electric ice-cyan!
        tip_t = np.clip(0.32 * sm(0.90, 2.55, z) + 0.42 * ridge + 0.26 * vein, 0.0, 1.0)

        # Anchor exact palette: deep cobalt #2484d8 (0.141, 0.518, 0.847) -> ice-cyan #b8f4ff (0.722, 0.957, 1.000)
        deep_col = mix_rgb((0.085, 0.340, 0.720), (0.141, 0.518, 0.847), 0.50 * broad + 0.50 * f1)
        ice_col = mix_rgb((0.360, 0.800, 0.980), (0.722, 0.957, 1.000), np.clip(0.55 * ridge + 0.45 * fine, 0.0, 1.0))
        col = deep_col * (1.0 - tip_t[:, None]) + ice_col * tip_t[:, None]
        # Crisp bright icy fracture lines inside the glacier crystal
        col = col * (1.0 - crack[:, None] * 0.60) + np.array((0.88, 0.98, 1.00), np.float32) * (crack[:, None] * 0.60)
        col *= np.clip(1.0 - 0.22 * cavity, 0.55, 1.12)[:, None]

        height = np.clip(0.52 + 0.22 * (f1 - 0.5) + 0.16 * (vein - 0.5) - 0.26 * crack + 0.12 * ridge, 0.0, 1.0)
        metallic = np.full(len(p), 0.14, dtype=np.float32)
        rough = np.clip(0.14 + 0.06 * (1.0 - ridge) - 0.05 * crack + 0.04 * (micro - 0.5), 0.08, 0.24)
        # Subtle radiant glacial rim emissive so crystals glow enchantingly without blowing out facets!
        em_mask = np.clip(0.18 + 0.44 * ridge + 0.38 * crack + 0.16 * tip_t, 0.0, 1.0)
        emit = np.clip(col * em_mask[:, None] * 0.72, 0.0, 1.0)
        return dict(albedo=col, height=height, roughness=rough, metallic=metallic, emission=emit)

    if mat_name == MAT_CAPE:
        # Tattered dark midnight-navy frost-hemmed cloth (#121b2e) with rime edge frosting!
        q_c = p + 0.010 * (med[:, None] - 0.5)
        warp = 0.5 + 0.5 * np.sin((q_c[:, 0] * 1.1 + q_c[:, 1] * 0.8) * 560.0 + 2.5 * fine)
        weft = 0.5 + 0.5 * np.sin(q_c[:, 2] * 560.0 + 2.5 * fine)
        weave = 0.55 * np.maximum(warp, weft) + 0.45 * (warp * weft)
        folds = field._fbm3(p, (5.5, 5.5, 2.2), SEED + 313, tab, 3)

        # Anchor rich deep midnight-navy cloth #121b2e (reads dark & regal against white snow!)
        cloth_col = mix_rgb((0.028, 0.048, 0.105), (0.072, 0.114, 0.210), 0.48 * broad + 0.32 * folds + 0.20 * weave)
        # Subtle icy silver-blue woven frost trim near outer edges & lower border
        edge_dist = np.abs(x) / np.maximum(0.36 + 0.27 * np.clip((1.95 - z) / 1.83, 0.0, 1.0), 0.25)
        trim_band = sm(0.86, 0.95, edge_dist) * sm(0.995, 0.96, edge_dist) * 0.48
        cloth_col = cloth_col * (1.0 - trim_band[:, None]) + np.array((0.32, 0.54, 0.78), np.float32) * trim_band[:, None]

        # Crisp frost-rime creeping organically up the tattered bottom cape hem (z < 0.48 m)!
        frost_noise = field._fbm3(q_c, (8.5, 8.5, 11.0), SEED + 331, tab, 3)
        hem_frost = sm(0.50, 0.12, z + 0.18 * (frost_noise - 0.5)) * (0.48 + 0.52 * frost_noise)
        edge_frost = sm(0.90, 1.00, edge_dist) * sm(0.48, 0.76, frost_noise) * 0.44
        rime_mask = np.clip(np.maximum(hem_frost, edge_frost), 0.0, 0.85)
        rime_col = mix_rgb((0.46, 0.74, 0.95), (0.82, 0.95, 1.00), np.clip(0.5 * fine + 0.5 * rime_mask, 0.0, 1.0))

        col = cloth_col * (1.0 - rime_mask[:, None]) + rime_col * rime_mask[:, None]
        col *= np.clip(0.90 + 0.20 * (folds - 0.5) - 0.34 * cavity + 0.06 * (weave - 0.5), 0.18, 1.12)[:, None]

        height = np.clip(0.50 + 0.10 * (weave - 0.5) + 0.16 * (folds - 0.5) + 0.14 * rime_mask - 0.14 * cavity, 0.0, 1.0)
        rough = np.clip(0.88 - 0.34 * rime_mask + 0.08 * (1.0 - weave), 0.45, 0.96)
        return dict(albedo=col, height=height, roughness=rough, metallic=None, emission=None)

    # MAT_GLOW: Bright piercing frost-cyan emissive visor eyes & blade/chest core runes (#78f4ff)
    core = np.clip(0.55 + 0.30 * fine + 0.25 * ridge, 0.0, 1.0)
    cyan_base = mix_rgb((0.28, 0.88, 1.00), (0.78, 0.99, 1.00), core)
    # Anchor exact #78f4ff (0.471, 0.957, 1.000)
    emit = np.clip(cyan_base * 0.62 + np.array((0.471, 0.957, 1.000), np.float32) * 0.38, 0.0, 1.0)
    return dict(
        albedo=np.clip(emit * 0.92, 0.0, 1.0),
        height=np.clip(0.50 + 0.10 * (fine - 0.5), 0.0, 1.0),
        roughness=np.full(len(p), 0.12, dtype=np.float32),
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
    # CRITICAL Blender 5.1 rule: set colorspace BEFORE foreach_set!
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
        MAT_STEEL: 1.25,
        MAT_CRYSTAL: 1.75,
        MAT_CAPE: 1.85,
        MAT_GLOW: 0.75,
    }
    emission_strengths = {
        MAT_CRYSTAL: 0.72,
        MAT_GLOW: 4.80,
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

        mat.use_backface_culling = mat_name != MAT_CAPE
        if mat.node_tree is None:
            mat.use_nodes = True
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        nodes.clear()
        out = nodes.new("ShaderNodeOutputMaterial")
        bsdf = nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Specular IOR Level"].default_value = (
            0.82 if mat_name == MAT_CRYSTAL else (0.58 if mat_name == MAT_STEEL else 0.35)
        )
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
            bsdf.inputs["Emission Strength"].default_value = float(emission_strengths[mat_name])

        cov_mean = sampled["albedo"].mean(axis=0).round(3).tolist()
        print(f"BAKE {mat_name} size={size} covered={int(np.count_nonzero(cov2))} cov_rgb={cov_mean}")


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
        "sword": (0.0, 0.0, 0.0),
        "cape_upper": (0.0, 0.0, 0.0),
        "cape_lower": (0.0, 0.0, 0.0),
        "feet": {"l": (0.0, 0.0, 0.0, True), "r": (0.0, 0.0, 0.0, True)},
        "solve_feet": True,
        "leg_fold": None,
        "sword_world_align": None,  # Optional (axis_dir, edge_dir, blend) for exact vertical plant or flat death!
    }


def pose_idle(t: float) -> dict:
    """2.40s: Imposing armored warlord breathing, greatsword held ready low-right
    with crystalline blade angled low & menacingly forward-outward clear of snow."""
    p = (t / CLIP_SPECS["idle"]["duration"]) % 1.0
    b = sin(tau * p)
    c = cos(tau * p)
    w_wind = sin(tau * p * 2.0)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.018 * c, 0.0, -0.028 + 0.014 * b)),
        "hips_rot": (-0.020 + 0.014 * b, 0.055 + 0.028 * c, 0.018 * c),
        "spine": (-0.018 + 0.024 * b, 0.015 * c, -0.010 * c),
        "chest": (-0.020 + 0.034 * b, -0.035 + 0.020 * c, -0.012 * c),
        "neck": (0.020 - 0.018 * b, -0.020 * c, 0.0),
        "head": (0.025 - 0.024 * b, -0.020 + 0.11 * b, 0.025 * c),
        # Left clawed gauntlet poised ready at hip/mid-guard
        "shoulder_l": (0.0, 0.0, -0.03 - 0.025 * b),
        "upper_arm_l": (0.14 + 0.04 * b, 0.08, -0.18 - 0.03 * b),
        "lower_arm_l": (0.40 + 0.05 * b, 0.0, 0.0),
        "hand_l": (0.10, 0.0, 0.0),
        # Right sword arm angled outward-low holding colossal greatsword ready low-right!
        "shoulder_r": (0.0, -0.05, 0.06 + 0.025 * b),
        "upper_arm_r": (-0.12 - 0.03 * b, -0.10, 0.20 + 0.02 * b),
        "lower_arm_r": (0.16 + 0.04 * b, 0.0, 0.0),
        "hand_r": (-0.08, 0.0, 0.0),
        # Greatsword held low-right, hovering ~0.22 m off the glacier floor!
        "sword": (-0.52 - 0.025 * b, -0.20 + 0.025 * c, 0.08 + 0.03 * b),
        # Alpine wind gently breathing through the tattered midnight-indigo cape
        "cape_upper": (-0.06 - 0.035 * b, 0.0, 0.03 * c),
        "cape_lower": (-0.10 - 0.055 * w_wind, 0.0, 0.045 * c),
    })
    return v


def pose_walk(t: float) -> dict:
    """1.15s: Commanding heavy Frost-Knight march (stride=2.0m, speed=1.74 m/s)."""
    spec = CLIP_SPECS["walk"]
    p = (t / spec["duration"]) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.036 * step_c, 0.015, -0.150 + 0.032 * dbl)),
        "hips_rot": (-0.07 + 0.020 * dbl, -0.13 * step, 0.060 * step),
        "spine": (-0.04, 0.06 * step, -0.028 * step),
        "chest": (-0.05, 0.12 * step, -0.038 * step),
        "neck": (0.05, -0.05 * step, 0.012 * step),
        "head": (0.06, -0.07 * step, 0.018 * step),
        "shoulder_l": (0.0, 0.06 * step, -0.05),
        "upper_arm_l": (0.16 - 0.36 * step, 0.06, -0.18),
        "lower_arm_l": (0.38 + 0.16 * max(0.0, -step), 0.0, 0.0),
        "hand_l": (0.10, 0.0, 0.0),
        "shoulder_r": (0.0, -0.05 * step, 0.08),
        "upper_arm_r": (-0.14 + 0.14 * step, -0.08, 0.22),
        "lower_arm_r": (0.16 + 0.06 * step_c, 0.0, 0.0),
        "sword": (-0.42 - 0.04 * step_c, -0.22 - 0.05 * step, 0.10 + 0.04 * step),
        "cape_upper": (-0.18 + 0.05 * dbl, 0.0, 0.07 * step),
        "cape_lower": (-0.22 + 0.09 * dbl, 0.0, 0.11 * step),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, spec["stride"], spec["duty"], spec["clearance"])
    return v


def pose_run(t: float) -> dict:
    """0.72s: Relentless armored avalanche charge (stride=3.2m, speed=4.44 m/s)."""
    spec = CLIP_SPECS["run"]
    p = (t / spec["duration"]) % 1.0
    step = sin(tau * p)
    step_c = cos(tau * p)
    dbl = cos(2.0 * tau * p)
    v = base_pose()
    v.update({
        "hips_offset": Vector((0.032 * step_c, 0.045, -0.235 + 0.052 * dbl)),
        "hips_rot": (-0.24 + 0.035 * dbl, -0.18 * step, 0.080 * step),
        "spine": (-0.10, 0.08 * step, -0.035 * step),
        "chest": (-0.12, 0.15 * step, -0.045 * step),
        "neck": (0.16, -0.06 * step, 0.0),
        "head": (0.20, -0.08 * step, 0.020 * step),
        "shoulder_l": (0.04, 0.10 * step, -0.08),
        "upper_arm_l": (0.40 - 0.64 * step, 0.08, -0.24),
        "lower_arm_l": (0.86 + 0.24 * (-step), 0.0, 0.0),
        "hand_l": (0.14, 0.0, 0.0),
        # Greatsword swept dramatically back & out behind right flank during full sprint!
        "shoulder_r": (-0.06, -0.14, 0.16),
        "upper_arm_r": (-0.52 + 0.18 * step, -0.24, 0.42),
        "lower_arm_r": (0.34 + 0.10 * step_c, 0.0, 0.0),
        "sword": (-0.18 + 0.08 * dbl, -0.42, 0.22),
        # Cape streams horizontally behind the charging warlord!
        "cape_upper": (-0.52 + 0.08 * dbl, 0.0, 0.10 * step),
        "cape_lower": (-0.42 + 0.12 * dbl, 0.0, 0.16 * step),
    })
    for side, off in (("l", 0.0), ("r", 0.5)):
        v["feet"][side] = gait_foot(p, off, spec["stride"], spec["duty"], spec["clearance"])
    return v


def pose_attack(t: float) -> dict:
    """1.35s (impact=0.68s): Heavy sweeping glacial greatsword cleave from wide-right across front!"""
    wind = keyed(t, [(0.00, 0.0), (0.18, 0.42), (0.46, 1.00), (0.56, 0.94), (0.68, 0.0), (1.35, 0.0)])
    cleave = keyed(t, [(0.00, 0.0), (0.52, 0.0), (0.62, 0.46), (0.68, 1.00), (0.84, 1.12), (1.08, 0.46), (1.35, 0.0)])
    step_l = keyed(t, [(0.00, 0.0), (0.32, 0.0), (0.52, 1.0), (0.98, 0.85), (1.28, 0.0)])
    lift_l = keyed(t, [(0.00, 0.0), (0.34, 0.0), (0.44, 0.14), (0.52, 0.0), (1.14, 0.0), (1.24, 0.10), (1.32, 0.0)])

    v = base_pose()
    v.update({
        "hips_offset": Vector((-0.09 * wind + 0.07 * cleave, -0.10 * wind + 0.24 * cleave, -0.07 * wind - 0.18 * cleave)),
        "hips_rot": (0.10 * wind - 0.22 * cleave, -0.62 * wind + 0.68 * cleave, -0.08 * wind + 0.10 * cleave),
        "spine": (0.08 * wind - 0.12 * cleave, -0.28 * wind + 0.32 * cleave, 0.0),
        "chest": (0.10 * wind - 0.14 * cleave, -0.36 * wind + 0.42 * cleave, 0.0),
        "neck": (-0.06 * wind + 0.10 * cleave, 0.30 * wind - 0.34 * cleave, 0.0),
        "head": (-0.08 * wind + 0.14 * cleave, 0.40 * wind - 0.44 * cleave, 0.0),
        "shoulder_l": (0.06 * wind, 0.16 * wind - 0.22 * cleave, -0.20 * wind - 0.16 * cleave),
        "upper_arm_l": (0.58 * wind - 0.45 * cleave, 0.26 * wind - 0.48 * cleave, -0.48 * wind - 0.36 * cleave),
        "lower_arm_l": (0.58 * wind + 0.42 * cleave, 0.0, 0.0),
        "shoulder_r": (0.10 * wind - 0.06 * cleave, -0.26 * wind + 0.28 * cleave, 0.28 * wind - 0.18 * cleave),
        "upper_arm_r": (-0.38 * wind + 1.24 * cleave, -0.72 * wind + 0.92 * cleave, 0.82 * wind + 0.40 * cleave),
        "lower_arm_r": (0.46 * wind + 0.14 * cleave, 0.0, 0.0),
        "hand_r": (-0.12 * wind + 0.18 * cleave, 0.0, 0.0),
        # Sweeps broad crystalline blade horizontally across the entire frontal arc!
        "sword": (-0.16 * wind - 0.22 * cleave, -0.42 * wind + 0.56 * cleave, 0.95 * wind + 1.05 * cleave),
        "cape_upper": (-0.28 * wind - 0.36 * cleave, -0.32 * wind + 0.42 * cleave, 0.16 * cleave),
        "cape_lower": (-0.32 * wind - 0.44 * cleave, -0.40 * wind + 0.48 * cleave, 0.22 * cleave),
    })
    v["feet"]["l"] = (0.30 * step_l, lift_l, 0.0, lift_l <= 0.001)
    v["feet"]["r"] = (-0.20 * step_l, 0.0, 0.0, True)
    return v


def pose_slam(t: float) -> dict:
    """1.20s (impact=0.58s): Lifts greatsword HIGH straight overhead and drives point
    STRAIGHT DOWN into the glacier floor — used for Firing Squad & Avalanche!"""
    lift = keyed(t, [(0.00, 0.0), (0.14, 0.40), (0.36, 1.00), (0.42, 1.00), (0.52, 0.25), (0.58, 0.0), (1.20, 0.0)])
    drive = keyed(t, [(0.00, 0.0), (0.44, 0.0), (0.52, 0.45), (0.58, 1.00), (0.76, 0.96), (0.96, 0.42), (1.20, 0.0)])
    shudder = keyed(t, [(0.00, 0.0), (0.57, 0.0), (0.61, 1.0), (0.66, -0.35), (0.72, 0.15), (0.78, 0.0), (1.20, 0.0)])

    v = base_pose()
    v.update({
        "hips_offset": Vector((0.0, -0.06 * lift + 0.14 * drive, 0.03 * lift - 0.26 * drive + 0.025 * shudder)),
        "hips_rot": (0.16 * lift - 0.28 * drive, -0.10 * lift + 0.08 * drive, 0.0),
        "spine": (0.14 * lift - 0.18 * drive, 0.0, 0.0),
        "chest": (0.18 * lift - 0.22 * drive + 0.05 * shudder, 0.0, 0.0),
        "neck": (-0.12 * lift + 0.18 * drive, 0.0, 0.0),
        "head": (-0.16 * lift + 0.24 * drive - 0.06 * shudder, 0.0, 0.0),
        # Left arm braces high then flares wide on glacier impact
        "shoulder_l": (0.14 * lift - 0.08 * drive, -0.12 * lift, 0.22 * lift - 0.22 * drive),
        "upper_arm_l": (1.65 * lift - 0.25 * drive, -0.22 * lift - 0.30 * drive, 0.28 * lift - 0.65 * drive),
        "lower_arm_l": (0.65 * lift + 0.55 * drive, 0.0, 0.0),
        # Right arm hoists greatsword STRAIGHT SKYWARD, then plunges it vertically into the ice center-front!
        "shoulder_r": (0.20 * lift - 0.14 * drive, 0.16 * lift + 0.22 * drive, -0.20 * lift + 0.12 * drive),
        "upper_arm_r": (2.35 * lift + 1.05 * drive, 0.32 * lift + 0.52 * drive, -0.34 * lift - 0.22 * drive),
        "lower_arm_r": (0.28 * lift + 0.42 * drive, 0.0, 0.0),
        "hand_r": (0.12 * lift - 0.15 * drive, 0.0, 0.0),
        "sword": (-0.28 * lift, 0.0, 0.0),
        # At drive=1, lock sword axis pointing STRAIGHT VERTICALLY DOWN into the glacier floor!
        "sword_world_align": (Vector((0.0, 0.08, -0.996)).normalized(), Vector((-1.0, 0.0, 0.0)), drive),
        # Cape sweeps cleanly BACK behind the slamming warlord (NEVER forward through torso!)
        "cape_upper": (-0.12 * lift - 0.48 * drive - 0.12 * shudder, 0.0, 0.0),
        "cape_lower": (-0.16 * lift - 0.52 * drive - 0.16 * shudder, 0.0, 0.0),
    })
    v["feet"]["l"] = (0.24 * (lift * 0.5 + drive), 0.0, 0.0, True)
    v["feet"]["r"] = (-0.18 * (lift * 0.5 + drive), 0.0, 0.0, True)
    return v


def pose_buzzsaw(t: float) -> dict:
    """0.70s LOOPING: Crouches into a tucked horizontal 360-degree spinning greatsword buzzsaw whirlwind!"""
    p = (t / CLIP_SPECS["buzzsaw"]["duration"]) % 1.0
    yaw = tau * p
    osc = sin(tau * p * 2.0)

    # Rotate horizontal buzzsaw blade cleanly with the body's 360-degree spin!
    q_spin = Quaternion((0.0, 0.0, 1.0), yaw)
    # Extending straight out horizontally-tangentially at waist height like a circular glacier saw!
    saw_axis = q_spin @ Vector((-0.82, 0.57, 0.02)).normalized()
    saw_edge = q_spin @ Vector((-0.57, -0.82, 0.06)).normalized()

    v = base_pose()
    v["solve_feet"] = False
    v.update({
        "hips_offset": Vector((0.0, 0.0, -0.26 + 0.020 * osc)),
        # Full 360-degree high-speed buzzsaw spin on hips + aggressive low tucked crouch!
        "hips_rot": (-0.34, yaw, 0.10),
        "spine": (-0.16, 0.12, 0.05),
        "chest": (-0.18, 0.18, 0.06),
        "neck": (0.20, -0.10, -0.04),
        "head": (0.24, -0.14, -0.06),
        # Left arm tucked tight & braced across chest/flank like a spinning armored top
        "shoulder_l": (0.08, 0.22, -0.18),
        "upper_arm_l": (0.62, 0.45, -0.58),
        "lower_arm_l": (1.28, 0.0, 0.0),
        "hand_l": (0.20, 0.0, 0.0),
        # Right arm braced outward-horizontally holding the whirling horizontal buzzsaw blade!
        "shoulder_r": (0.08, -0.14, 0.34),
        "upper_arm_r": (0.58, -0.35, 1.28),
        "lower_arm_r": (0.24, 0.0, 0.0),
        "hand_r": (0.0, 0.0, 0.0),
        "sword": (0.0, 0.0, 0.0),
        "sword_world_align": (saw_axis, saw_edge, 1.0),
        # Cape trails smoothly outward behind his crouched spinning torso (natural centrifugal flow!)
        "cape_upper": (-0.42 + 0.05 * osc, -0.32, 0.14),
        "cape_lower": (-0.22 + 0.06 * osc, -0.38, 0.18),
        # Low crouched wide warrior stance spinning smoothly
        "leg_fold": {
            "l": (0.58, -1.04, 0.46),
            "r": (0.44, -0.90, 0.46),
        },
    })
    return v


def pose_cleave(t: float) -> dict:
    """1.55s (impact=0.88s): Dramatic slow TWO-HANDED OVERHEAD SKY-CLEAVE splitting the glacier!
    0.00..0.64s: Majestic rising two-handed heave lifting the 2.60 m Glacier Greatsword skyward!
    0.64..0.74s: Commanding Dark-Souls apex hold (blade soaring straight over Ice-Crown at z ~ 4.4 m!).
    0.74..0.88s: Cataclysmic two-handed vertical sky-cleave splitting the snow directly center-front!
    0.88..1.12s: Heavy glacier-splitting impact follow-through & tremor.
    1.12..1.55s: Regal weighted recovery back to battle stance.
    """
    heave = keyed(t, [
        (0.00, 0.0), (0.20, 0.30), (0.52, 0.90), (0.64, 1.00), (0.74, 1.00),
        (0.82, 0.32), (0.88, 0.0), (1.55, 0.0),
    ])
    cleave = keyed(t, [
        (0.00, 0.0), (0.74, 0.0), (0.82, 0.42), (0.88, 1.00),
        (0.96, 1.02), (1.12, 0.92), (1.34, 0.42), (1.55, 0.0),
    ])
    shudder = keyed(t, [
        (0.00, 0.0), (0.87, 0.0), (0.91, 1.0), (0.96, -0.35), (1.02, 0.14), (1.10, 0.0), (1.55, 0.0),
    ])
    brace = keyed(t, [
        (0.00, 0.0), (0.22, 1.0), (0.92, 1.0), (1.20, 0.85), (1.46, 0.15), (1.55, 0.0),
    ])
    step_lift_l = keyed(t, [(0.00, 0.0), (0.08, 0.10), (0.18, 0.0), (1.32, 0.0), (1.44, 0.09), (1.52, 0.0)])

    v = base_pose()
    v.update({
        "hips_offset": Vector((
            -0.04 * heave + 0.03 * cleave,
            -0.08 * heave + 0.22 * cleave,
            -0.08 * brace + 0.01 * heave - 0.24 * cleave + 0.025 * shudder,
        )),
        "hips_rot": (
            0.18 * heave - 0.32 * cleave,
            -0.14 * heave + 0.10 * cleave,
            -0.04 * heave + 0.04 * cleave,
        ),
        "spine": (0.16 * heave - 0.18 * cleave, -0.06 * heave + 0.05 * cleave, 0.0),
        "chest": (0.22 * heave - 0.22 * cleave + 0.05 * shudder, -0.08 * heave + 0.08 * cleave, 0.0),
        "neck": (-0.14 * heave + 0.18 * cleave, 0.08 * heave - 0.06 * cleave, 0.0),
        "head": (-0.18 * heave + 0.24 * cleave - 0.07 * shudder, 0.10 * heave - 0.08 * cleave, 0.0),
        # BOTH hands stay locked onto the long two-handed hilt from skyward apex ALL THE WAY through impact!
        # Overhead (heave, pitch~2.3): -roll swings left arm inward, +roll swings right arm inward.
        # Forward strike (cleave, pitch~1.1): +yaw swings left arm inward toward centerline, -yaw swings right arm inward!
        "shoulder_l": (0.18 * heave - 0.12 * cleave, -0.18 * heave + 0.22 * cleave, -0.18 * heave + 0.06 * cleave),
        "upper_arm_l": (2.28 * heave + 1.12 * cleave, -0.42 * heave + 0.44 * cleave, -0.48 * heave + 0.12 * cleave),
        "lower_arm_l": (0.52 * heave + 0.34 * cleave + 0.08 * shudder, 0.0, 0.0),
        "hand_l": (0.16 * heave - 0.12 * cleave, 0.0, 0.0),
        "shoulder_r": (0.20 * heave - 0.14 * cleave, 0.18 * heave - 0.18 * cleave, 0.18 * heave - 0.06 * cleave),
        "upper_arm_r": (2.32 * heave + 1.12 * cleave - 0.06 * shudder, 0.42 * heave - 0.34 * cleave, 0.48 * heave - 0.10 * cleave),
        "lower_arm_r": (0.36 * heave + 0.24 * cleave + 0.08 * shudder, 0.0, 0.0),
        "hand_r": (0.14 * heave - 0.14 * cleave, 0.0, 0.0),
        "sword": (0.0, 0.0, 0.0),
        # Monumental two-handed blade arc:
        # At apex (heave=1): towers dramatically SKYWARD & slightly angled back over the crown!
        # At impact (cleave=1): splits straight forward-down into the glacier snow center-front!
        "sword_world_align": (
            (Vector((0.0, -0.14, 0.990)).normalized() * heave + Vector((0.0, 0.80, -0.60)).normalized() * cleave + SWORD_AXIS * max(0.0, 1.0 - heave - cleave)).normalized(),
            Vector((0.0, 0.99, 0.14)).normalized() * heave + Vector((0.0, 0.60, 0.80)).normalized() * cleave + SWORD_EDGE * max(0.0, 1.0 - heave - cleave),
            clamp(heave + cleave, 0.0, 1.0),
        ),
        # Cape ALWAYS sweeps dramatically BACKWARD behind him (NEGATIVE pitch = backward!)
        "cape_upper": (-0.22 * heave - 0.56 * cleave - 0.14 * shudder, 0.0, 0.0),
        "cape_lower": (-0.18 * heave - 0.58 * cleave - 0.18 * shudder, 0.0, 0.0),
    })
    v["feet"]["l"] = (0.28 * brace, step_lift_l, 0.0, step_lift_l <= 0.001)
    v["feet"]["r"] = (-0.22 * brace, 0.0, 0.0, True)
    return v


def pose_prism(t: float) -> dict:
    """1.00s LOOPING: Jams blade straight down into ice with right hand braced on hilt,
    while raising clawed LEFT HAND HIGH channeling the orbiting Prism crystal shell!"""
    p = (t / CLIP_SPECS["prism"]["duration"]) % 1.0
    pulse = sin(tau * p)
    pulse2 = cos(tau * p * 2.0)

    v = base_pose()
    v.update({
        "hips_offset": Vector((-0.04, 0.04, -0.15 + 0.015 * pulse)),
        "hips_rot": (-0.08 + 0.02 * pulse, -0.22, -0.05),
        "spine": (0.04 + 0.025 * pulse, -0.08, 0.03),
        "chest": (0.08 + 0.035 * pulse, -0.10, 0.04),
        "neck": (0.08 - 0.02 * pulse, 0.16, 0.0),
        "head": (0.12 - 0.02 * pulse, 0.22, -0.05),
        # Left hand RAISED HIGH toward the sky, claw fingers pulsing arcane frost energy!
        "shoulder_l": (0.22, 0.12, 0.34 + 0.04 * pulse),
        "upper_arm_l": (2.38 + 0.08 * pulse, -0.22, -0.26 - 0.04 * pulse),
        "lower_arm_l": (0.32 - 0.08 * pulse, 0.0, 0.0),
        "hand_l": (-0.28 + 0.12 * pulse2, 0.0, 0.0),
        # Right hand braces firmly forward-downward holding the jammed greatsword upright in the glacier!
        "shoulder_r": (0.06, 0.20, -0.06),
        "upper_arm_r": (0.76, 0.32, 0.12),
        "lower_arm_r": (0.28, 0.0, 0.0),
        "hand_r": (-0.10, 0.0, 0.0),
        "sword": (0.0, 0.0, 0.0),
        # Blade jammed cleanly upright-downward into the ice floor!
        "sword_world_align": (Vector((0.02, 0.06, -0.998)).normalized(), Vector((-1.0, 0.0, 0.0)), 1.0),
        # Cape billows dramatically upward & outward in the arcane glacial updraft!
        "cape_upper": (-0.38 - 0.09 * pulse, 0.0, 0.08 * pulse2),
        "cape_lower": (-0.42 - 0.14 * pulse2, 0.0, 0.12 * pulse),
    })
    v["feet"]["l"] = (0.18, 0.0, 0.0, True)
    v["feet"]["r"] = (-0.16, 0.0, 0.0, True)
    return v


def pose_hit(t: float) -> dict:
    """0.40s: Heavy armored stagger recoil."""
    kick = keyed(t, [(0.00, 0.0), (0.10, 1.0), (0.24, 0.34), (0.40, 0.0)])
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
        "sword": (-0.36 - 0.10 * kick, -0.12 + 0.10 * kick, 0.12 * kick),
        "cape_upper": (-0.28 * kick, 0.0, -0.10 * kick),
        "cape_lower": (-0.34 * kick, 0.0, -0.16 * kick),
    })
    return v


def pose_death(t: float) -> dict:
    """1.45s: Drops to one knee planting greatsword upright in the glacier for a tragic
    beat, then shatters/collapses forward flat onto the ice as the sword topples beside him!"""
    p = clamp(t / CLIP_SPECS["death"]["duration"], 0.0, 1.0)
    kneel = smoothstep(0.02, 0.36, p)
    collapse = smoothstep(0.46, 0.90, p)
    bounce = sin(smoothstep(0.88, 1.0, p) * pi) * 0.018

    # Phase 1 (kneel): sword planted upright into ice; Phase 2 (collapse): sword topples flat onto ice!
    sw_plant_dir = Vector((-0.10, 0.08, -0.99)).normalized()
    sw_flat_dir = Vector((-0.44, 0.895, 0.04)).normalized()
    sw_dir = sw_plant_dir.lerp(sw_flat_dir, collapse).normalized()
    sw_edge = Vector((-0.88, -0.44, 0.18)).normalized()

    v = base_pose()
    v["solve_feet"] = False
    v.update({
        "hips_offset": Vector((
            -0.06 * collapse,
            0.14 * kneel + 0.62 * collapse,
            -0.54 * kneel - 0.54 * collapse + bounce,
        )),
        # Phase 1: bows heavily on one knee -> Phase 2: collapses forward flat onto chest & pauldrons!
        "hips_rot": (-0.22 * kneel - 1.28 * collapse, -0.12 * collapse, 0.12 * collapse),
        "spine": (-0.16 * kneel + 0.10 * collapse, 0.0, 0.04 * collapse),
        "chest": (-0.18 * kneel + 0.12 * collapse, 0.05 * collapse, 0.04 * collapse),
        "neck": (0.24 * kneel - 0.10 * collapse, -0.16 * collapse, 0.0),
        "head": (0.28 * kneel - 0.12 * collapse, -0.32 * collapse, -0.22 * collapse),
        # Left arm braces over front knee during kneel, then sprawls flat forward-outward!
        "shoulder_l": (0.0, 0.12 * kneel - 0.10 * collapse, -0.14 * collapse),
        "upper_arm_l": (0.58 * kneel + 1.92 * collapse, 0.36 * kneel - 0.25 * collapse, 0.18 * kneel - 0.68 * collapse),
        "lower_arm_l": (1.05 * kneel - 0.82 * collapse, 0.0, 0.0),
        "hand_l": (0.12 * collapse, 0.0, 0.0),
        # Right arm plants greatsword during kneel, then collapses forward-outward with sword flat!
        "shoulder_r": (0.06 * kneel, 0.18 * kneel - 0.10 * collapse, 0.14 * collapse),
        "upper_arm_r": (0.72 * kneel + 1.85 * collapse, 0.28 * kneel - 0.36 * collapse, 0.56 * collapse),
        "lower_arm_r": (0.24 * kneel + 0.18 * collapse, 0.0, 0.0),
        "sword": (0.0, 0.0, 0.0),
        "sword_world_align": (sw_dir, sw_edge, clamp(kneel + collapse, 0.0, 1.0)),
        # Cape drapes softly down & flat across the fallen sovereign's back and legs on the snow!
        "cape_upper": (-0.12 * kneel + 0.36 * collapse, 0.0, 0.0),
        "cape_lower": (-0.10 * kneel + 0.24 * collapse, 0.0, 0.0),
        # Iconic one-knee kneel, then BOTH legs sprawl flat & limp along the glacier behind him!
        "leg_fold": {
            "l": (0.98 * kneel - 1.04 * collapse, -1.28 * kneel + 1.16 * collapse, 0.30 * kneel - 0.25 * collapse),
            "r": (-0.18 * kneel + 0.12 * collapse, -1.52 * kneel + 1.40 * collapse, -0.35 * kneel + 0.30 * collapse),
        },
    })
    return v


CLIP_FUNCS = {
    "idle": pose_idle,
    "walk": pose_walk,
    "run": pose_run,
    "attack": pose_attack,
    "slam": pose_slam,
    "buzzsaw": pose_buzzsaw,
    "cleave": pose_cleave,
    "prism": pose_prism,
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
        "cape_upper", "cape_lower",
    ):
        set_world_delta(pb[bname], world_quat(*v[bname]))

    align = v.get("sword_world_align")
    if align is not None and float(align[2]) > 1e-4:
        tgt_axis, tgt_edge_hint, blend = align
        bpy.context.view_layer.update()
        # Orthonormal basis for rest sword vs target world sword
        rest_m = Matrix((SWORD_EDGE, SWORD_AXIS, SWORD_FLAT)).transposed()
        u = tgt_axis.normalized()
        e_h = tgt_edge_hint - u * tgt_edge_hint.dot(u)
        if e_h.length < 1e-5:
            e_h = Vector((1.0, 0.0, 0.0)) if abs(u.x) < 0.8 else Vector((0.0, 1.0, 0.0))
            e_h = e_h - u * e_h.dot(u)
        e_v = e_h.normalized()
        f_v = u.cross(e_v).normalized()
        tgt_m = Matrix((e_v, u, f_v)).transposed()
        q_world_tgt = (tgt_m @ rest_m.inverted()).to_quaternion()

        hand_pb = pb["hand_r"]
        hand_world_delta = hand_pb.matrix.to_quaternion() @ hand_pb.bone.matrix_local.to_quaternion().inverted()
        q_rel_tgt = hand_world_delta.inverted() @ q_world_tgt
        q_base = world_quat(*v["sword"])
        set_world_delta(pb["sword_bone"], q_base.slerp(q_rel_tgt, clamp(float(blend), 0.0, 1.0)))
    else:
        set_world_delta(pb["sword_bone"], world_quat(*v["sword"]))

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
            # Continuous 2*pi rotation for buzzsaw so quaternion hemisphere continuity wraps smoothly!
            t = (frame / FPS) if (key == "buzzsaw") else (0.0 if (loop and frame == frames) else frame / FPS)
            v = CLIP_FUNCS[key](t)
            err = apply_pose(rig, v)
            max_err = max(max_err, err)

            # Enforce clean floor clearance across ALL 10 clips!
            if key in ("death", "buzzsaw"):
                for _ in range(8):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.005:
                        break
                    v["hips_offset"] = v["hips_offset"] + Vector((0.0, 0.0, 0.008 - mz))
                    apply_pose(rig, v)
            elif key in ("slam", "cleave", "prism"):
                # Allow the greatsword point to kiss right onto the glacier surface (z ~ 0.008 m) without clipping below!
                for _ in range(8):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.004:
                        break
                    # Lift sword arm gently so tip stays planted squarely ON top of the glacier!
                    sh_p, sh_y, sh_r = v["shoulder_r"]
                    ua_p, ua_y, ua_r = v["upper_arm_r"]
                    bump = (0.010 - mz) * 0.55
                    v["shoulder_r"] = (sh_p + bump * 0.5, sh_y, sh_r)
                    v["upper_arm_r"] = (ua_p + bump * 0.8, ua_y, ua_r)
                    if key == "cleave":
                        ul_p, ul_y, ul_r = v["upper_arm_l"]
                        v["upper_arm_l"] = (ul_p + bump * 0.8, ul_y, ul_r)
                    apply_pose(rig, v)
                # Final safety check on cape/boots
                mz = mesh_min_z(mesh_obj)
                if mz < 0.003:
                    v["hips_offset"] = v["hips_offset"] + Vector((0.0, 0.0, 0.005 - mz))
                    apply_pose(rig, v)
            else:
                for _ in range(8):
                    mz = mesh_min_z(mesh_obj)
                    if mz >= 0.004:
                        break
                    sx_p, sx_y, sx_r = v["sword"]
                    v["sword"] = (sx_p + (0.012 - mz) * 0.65, sx_y, sx_r)
                    apply_pose(rig, v)
                mz = mesh_min_z(mesh_obj)
                if mz < 0.003:
                    v["hips_offset"] = v["hips_offset"] + Vector((0.0, 0.0, 0.005 - mz))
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

        # Blender 5.1 Slotted Actions: enforce LINEAR interpolation across 60 Hz samples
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
    assert 9000 <= tri_count <= 12000, f"Triangle count {tri_count} outside target [9000, 12000]!"
    assert abs(float(lo[1])) < 0.015, f"Rest feet not grounded: lo[1]={lo[1]:.5f}"
    assert 2.40 <= float(hi[1]) <= 2.72, f"Height {hi[1]:.3f} outside target ~2.55 m"
    assert anim_bounds["min"][1] >= -0.015, f"Animated mesh penetrated floor: {anim_bounds['min'][1]:.4f}m"
    assert set(MAT_ORDER) == set(mat_names), f"Materials mismatch: {mat_names}"
    assert len(glb["images"]) >= 14, f"Expected embedded PBR textures, got {len(glb['images'])}"
    glow_mat = next(m for m in glb["materials"] if m["name"] == MAT_GLOW)
    assert "emissiveTexture" in glow_mat, "GlacierSovereign_Glow missing emissiveTexture!"
    crys_mat = next(m for m in glb["materials"] if m["name"] == MAT_CRYSTAL)
    assert "emissiveTexture" in crys_mat, "GlacierSovereign_Crystal missing emissiveTexture!"

    # Check strictly lowercase embedded texture image names
    for im in glb["images"]:
        iname = im.get("name", "")
        assert iname == iname.lower(), f"Non-lowercase image name found: {iname}"

    binary_start = 28 + json_len

    def read_accessor(idx: int) -> np.ndarray:
        a = access[idx]
        bv = glb["bufferViews"][a["bufferView"]]
        start = binary_start + bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(raw, "<f4", a["count"] * cols, start).reshape(-1, cols)

    root_drift = 0.0
    durations: dict[str, float] = {}
    loop_names = {s["name"] for s in CLIP_SPECS.values() if s["loop"]}
    for clip in glb["animations"]:
        cname = clip["name"]
        durations[cname] = round(float(max(access[s["input"]]["max"][0] for s in clip["samplers"])), 6)
        is_loop = cname in loop_names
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
        "aim_height": 1.66,
        "walk_stride": CLIP_SPECS["walk"]["stride"],
        "walk_speed": round(CLIP_SPECS["walk"]["stride"] / CLIP_SPECS["walk"]["duration"], 3),
        "run_stride": CLIP_SPECS["run"]["stride"],
        "run_speed": round(CLIP_SPECS["run"]["stride"] / CLIP_SPECS["run"]["duration"], 3),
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
        "source": "Original procedural dark-fantasy Glacier Sovereign boss mesh, 1024x1024 rest-space PBR textures, rig, and 60 Hz clips authored by tools/prepare_glacier_sovereign.py.",
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3)",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender -b --python-exit-code 1 -P tools/prepare_glacier_sovereign.py",
    }
    OUT_JSON.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(
        f"VERIFIED {NAME}: {tri_count} tris, {vert_count} verts, {len(bone_names)} bones, "
        f"bounds_min={manifest['rest_bounds_min']} bounds_max={manifest['rest_bounds_max']}, "
        f"anim_bounds={anim_bounds}, images={len(glb['images'])}, clips={len(durations)}"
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

    bpy.ops.wm.save_as_mainfile(filepath=str(WORK / "ironwood_glacier_sovereign_source.blend"))
    print("GLACIER_SOVEREIGN_DONE", OUT_GLB, OUT_JSON)


if __name__ == "__main__":
    main()
