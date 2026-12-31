"""Glacier-Ram (The Pale Gorge frost-plated charging juggernaut beast).

Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" \\
        --background --python-exit-code 1 --python tools/prepare_glacier_ram.py

All forms are authored in metres, X across (+left / -right), +Y forward to nose,
+Z up. glTF export converts to Y-up (-Z forward). Uses the repository wolf joint
hierarchy and pose helpers alongside custom faceted glacial barding, forward-swept
serrated glacier-ice horns, shaggy frosted obsidian fleece, 1024x1024 PBR atlases,
and 60 Hz zero-skate animations.

No external inputs or downloads. Runtime assets: CC BY-NC-SA 4.0 (LICENSE.md s3).
"""
from __future__ import annotations

import hashlib
import json
import math
import struct
import sys
from math import acos, atan2, cos, pi, sin, tau
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))
import forest_surface as field
import prepare_forest_mobs as forest
import prepare_wolf as wolf

MOB = 'glacier_ram'
NAME = 'GlacierRam'
ROOT = TOOLS.parent
OUT = ROOT / 'assets/characters/frostbound/ironwood_glacier_ram.glb'
WORK = ROOT / '.runtime/glacier_ram'
CAPTURES = WORK / 'captures'
SIDES = [('l', 1), ('r', -1)]
SEED = 84917
FPS = wolf.FPS

# Target durations from spec; quantized frame counts preserve exact 60 Hz loop seams.
DURATIONS = dict(idle=2.6, walk=0.65, run=0.42, attack=1.65, hit=0.48, death=1.15)
IMPACT_TIME = 0.85
IMPACT_FRAME = 51  # exact: 51 / 60 = 0.85 s

GAITS = {
    'walk': dict(
        stride=1.9,
        duty=0.44,
        contact_offsets=dict(hind_l=0.0, hind_r=0.5, fore_l=0.5, fore_r=0.0),
    ),
    'run': dict(
        stride=5.4,
        duty=0.18,
        contact_offsets=dict(hind_l=0.0, hind_r=0.13, fore_l=0.47, fore_r=0.60),
    ),
}


def clip_frame_count(key: str) -> int:
    return int(round(FPS * DURATIONS[key]))


def clip_actual_duration(key: str) -> float:
    return clip_frame_count(key) / FPS


# ---------------------------------------------------------------------------
# Skeleton (37-bone wolf hierarchy adapted to heavy muskox-juggernaut rig)


def skeleton():
    joints = wolf.JOINTS
    # Broad, hunched highland muskox / glacier-juggernaut spine: rises dramatically
    # into a massive shoulder crest, then thrusts a heavy bull neck forward.
    spine = [
        (0.0, -0.56, 1.00),  # pelvis head
        (0.0, -0.27, 1.02),  # spine_01 head
        (0.0,  0.02, 1.09),  # spine_02 head
        (0.0,  0.30, 1.18),  # chest head (hunched withers)
        (0.0,  0.54, 1.24),  # neck_01 head
        (0.0,  0.78, 1.32),  # neck_02 head
        (0.0,  1.02, 1.38),  # head head
        (0.0,  1.38, 1.16),  # head tail (broad snout)
    ]
    for i, name in enumerate(('pelvis', 'spine_01', 'spine_02', 'chest', 'neck_01', 'neck_02', 'head')):
        joints[name] = spine[i], spine[i + 1]
    joints['jaw'] = (0.0, 1.04, 1.21), (0.0, 1.39, 1.01)

    tail = [
        (0.0, -0.84, 1.08),
        (0.0, -0.94, 1.03),
        (0.0, -1.00, 0.93),
        (0.0, -1.03, 0.83),
        (0.0, -1.05, 0.74),
    ]
    for i in range(4):
        joints[f'tail_0{i + 1}'] = tail[i], tail[i + 1]

    for side, s in SIDES:
        joints['ear_' + side] = (0.22 * s, 0.96, 1.36), (0.46 * s, 0.90, 1.29)
        joints['scapula_' + side] = (0.31 * s, 0.24, 1.28), (0.31 * s, 0.46, 0.99)
        for group, x, path in [
            (
                'fore',
                0.31,
                [
                    (0.46, 0.99),   # shoulder
                    (0.20, 0.67),   # elbow
                    (0.39, 0.38),   # carpus/knee
                    (0.38, 0.17),   # fetlock (IK target)
                    (0.42, 0.105),  # pastern
                    (0.52, 0.040),  # toe
                ],
            ),
            (
                'hind',
                0.26,
                [
                    (-0.56, 1.00),  # hip
                    (-0.31, 0.67),  # stifle
                    (-0.64, 0.41),  # hock
                    (-0.54, 0.17),  # fetlock (IK target)
                    (-0.50, 0.105), # pastern
                    (-0.40, 0.040), # toe
                ],
            ),
        ]:
            chain = group + '_' + side
            points = [(s * x, y, z) for y, z in path]
            for i, bone in enumerate(wolf.LEG_CHAINS[chain]):
                joints[bone] = points[i], points[i + 1]
            wolf.PAW_REST[chain] = Vector(points[3])

    rig = wolf.build_armature()
    rig.name = rig.data.name = NAME + 'Armature'
    return rig


# ---------------------------------------------------------------------------
# Geometry builder with per-vertex surface tags, edge masks & smooth flags


def _norm_weight(weight) -> dict[str, float]:
    if isinstance(weight, str):
        return {weight: 1.0}
    items = [(k, float(v)) for k, v in weight.items() if float(v) > 1e-6]
    items.sort(key=lambda kv: kv[1], reverse=True)
    items = items[:4]
    total = sum(v for _, v in items)
    if total <= 1e-9:
        return {'pelvis': 1.0}
    return {k: v / total for k, v in items}


def blend(a: str, b: str, t: float) -> dict[str, float]:
    t = max(0.0, min(1.0, float(t)))
    if t <= 1e-5:
        return {a: 1.0}
    if t >= 1.0 - 1e-5:
        return {b: 1.0}
    return {a: 1.0 - t, b: t}


def blend3(a: str, wa: float, b: str, wb: float, c: str, wc: float) -> dict[str, float]:
    return _norm_weight({a: wa, b: wb, c: wc})


class Skin:
    """Indexed control cage carrying weights, surface tags, edge masks and face shading."""

    def __init__(self, default_smooth: bool = True):
        self.v: list[tuple[float, float, float]] = []
        self.f: list[tuple[int, ...]] = []
        self.smooth: list[bool] = []
        self.weights: list[dict[str, float]] = []
        self.tags: list[float] = []
        self.edges: list[float] = []
        self.default_smooth = default_smooth

    def add_verts(self, points, weight, tag: float = 0.0, edge: float = 0.0) -> list[int]:
        wt = _norm_weight(weight)
        start = len(self.v)
        for p in points:
            self.v.append((float(p[0]), float(p[1]), float(p[2])))
            self.weights.append(wt)
            self.tags.append(float(tag))
            self.edges.append(float(edge))
        return list(range(start, len(self.v)))

    def ring(self, points, weight, tag: float = 0.0, edge: float = 0.0) -> list[int]:
        return self.add_verts(points, weight, tag=tag, edge=edge)

    def add_face(self, indices, smooth: bool | None = None) -> None:
        self.f.append(tuple(indices))
        self.smooth.append(self.default_smooth if smooth is None else bool(smooth))

    def join(self, a: list[int], b: list[int], omit=(), smooth: bool | None = None) -> None:
        n = len(a)
        for i in range(n):
            if i not in omit:
                j = (i + 1) % n
                self.add_face((a[i], a[j], b[j], b[i]), smooth=smooth)

    def loft(self, rows, smooth: bool | None = None) -> None:
        """Loft a sequence of (points, weight[, tag[, edge]]) tuples into a closed tube."""
        last = None
        for item in rows:
            if len(item) == 2:
                points, weight = item
                tag, edge = 0.0, 0.0
            elif len(item) == 3:
                points, weight, tag = item
                edge = 0.0
            else:
                points, weight, tag, edge = item
            row = self.ring(points, weight, tag=tag, edge=edge)
            if last is None:
                self.add_face(row, smooth=smooth)
            else:
                self.join(last, row, smooth=smooth)
            last = row
        if last is not None:
            self.add_face(last, smooth=smooth)

    def object(self, mat: bpy.types.Material, subdiv: bool = False, edge_split_deg: float | None = None):
        mesh = bpy.data.meshes.new(mat.name)
        mesh.from_pydata(self.v, [], self.f)
        mesh.validate(verbose=False)
        mesh.update()
        for poly, sm in zip(mesh.polygons, self.smooth):
            poly.use_smooth = sm

        obj = bpy.data.objects.new(mat.name, mesh)
        bpy.context.collection.objects.link(obj)

        # Ensure consistent outward winding on all closed shells while preserving face smooth flags.
        bm = bmesh.new()
        bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        mesh.materials.append(mat)

        # Store procedural material tags as POINT float attributes (survive subsurf & join).
        tag_attr = mesh.attributes.new('surface_tag', 'FLOAT', 'POINT')
        tag_attr.data.foreach_set('value', np.asarray(self.tags, dtype=np.float32))
        edge_attr = mesh.attributes.new('edge_mask', 'FLOAT', 'POINT')
        edge_attr.data.foreach_set('value', np.asarray(self.edges, dtype=np.float32))

        groups = {}
        for i, weights in enumerate(self.weights):
            for name, value in weights.items():
                if name not in groups:
                    groups[name] = obj.vertex_groups.new(name=name)
                groups[name].add([i], value, 'REPLACE')

        forest.set_active(obj)
        if subdiv:
            sub = obj.modifiers.new('Subsurf', 'SUBSURF')
            sub.levels = 1
            bpy.ops.object.modifier_apply(modifier=sub.name)
            # Relax inset rings around shoulder/hip armpits for smooth limb sweep.
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.select_mode(type='VERT')
            bpy.ops.mesh.select_all(action='DESELECT')
            bpy.ops.object.mode_set(mode='OBJECT')
            for v in obj.data.vertices:
                v.select = 0.36 < v.co.z < 1.24 and -0.88 < v.co.y < 0.72
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.object.vertex_group_smooth(group_select_mode='ALL', factor=0.72, repeat=8)
            bpy.ops.object.mode_set(mode='OBJECT')
            bpy.ops.object.vertex_group_limit_total(limit=4)
            bpy.ops.object.vertex_group_normalize_all(lock_active=False)

        if edge_split_deg is not None:
            es = obj.modifiers.new('FacetSplit', 'EDGE_SPLIT')
            es.use_edge_angle = True
            es.split_angle = math.radians(edge_split_deg)
            bpy.ops.object.modifier_apply(modifier=es.name)

        return obj


def oval(c, u, v, n: int = 12, exponent: float = 1.0) -> list[Vector]:
    def power(x: float) -> float:
        return (abs(x) ** exponent) * (-1.0 if x < 0.0 else 1.0)

    cv, uv, vv = Vector(c), Vector(u), Vector(v)
    return [cv + power(cos(t * tau / n)) * uv + power(sin(t * tau / n)) * vv for t in range(n)]


def sweep(skin: Skin, path, weight, across=(1, 0, 0), depth: float = 1.0, n: int = 10,
          tag: float = 0.0, edge_tip: float = 0.0, smooth: bool | None = None) -> None:
    centers = [Vector(p[:3]) for p in path]
    rows = []
    m = len(path)
    for i, (c, p) in enumerate(zip(centers, path)):
        tangent = (centers[min(i + 1, m - 1)] - centers[max(i - 1, 0)]).normalized()
        across_v = Vector(across)
        if abs(tangent.dot(across_v.normalized())) > 0.94:
            across_v = Vector((0, 0, 1))
        b = tangent.cross(across_v).normalized()
        a = b.cross(tangent).normalized()
        frac = i / max(1, m - 1)
        edge = edge_tip * (frac ** 1.4)
        rows.append((oval(c, p[3] * a, p[3] * depth * b, n), weight, tag, edge))
    skin.loft(rows, smooth=smooth)


def fluted_oval(c, u, v, n: int = 10, flute_amp: float = 0.16, ridges: int = 3) -> list[Vector]:
    """Flattened, ribbed fur-clump cross section so sculpted fleece reads as coarse wool locks."""
    cv, uv, vv = Vector(c), Vector(u), Vector(v)
    pts = []
    for k in range(n):
        ang = tau * k / n
        # Sharp furrowed outer ridges + flatter body-hugging back.
        rib = 1.0 + flute_amp * cos(ridges * ang) * (0.55 + 0.45 * max(0.0, cos(ang)))
        pts.append(cv + (rib * cos(ang)) * uv + (rib * sin(ang)) * vv)
    return pts


def sweep_fur_lock(skin: Skin, path, weight, across=(1, 0, 0), depth: float = 0.48,
                   n: int = 10, tag: float = 1.0, edge_tip: float = 1.0) -> None:
    """Sweep a flattened, ribbed coarse glacial wool lock hugging the silhouette."""
    centers = [Vector(p[:3]) for p in path]
    rows = []
    m = len(path)
    for i, (c, p) in enumerate(zip(centers, path)):
        tangent = (centers[min(i + 1, m - 1)] - centers[max(i - 1, 0)]).normalized()
        across_v = Vector(across)
        if abs(tangent.dot(across_v.normalized())) > 0.94:
            across_v = Vector((0, 0, 1))
        b = tangent.cross(across_v).normalized()
        a = b.cross(tangent).normalized()
        frac = i / max(1, m - 1)
        edge = edge_tip * (frac ** 1.65)
        rows.append((fluted_oval(c, p[3] * a, p[3] * depth * b, n=n), weight, tag, edge))
    skin.loft(rows, smooth=True)


def add_crystal_spike(skin: Skin, base, tip, radius_x: float, radius_y: float, weight,
                      sides: int = 6, tag: float = 0.0, collar_tag: float | None = None,
                      bend: Vector = Vector((0, 0, 0))) -> None:
    """Build a sharp faceted glacier-crystal or Nordic-iron spike with optional iron root collar."""
    b = Vector(base)
    t = Vector(tip)
    axis = (t - b)
    length = axis.length
    if length < 1e-5:
        return
    u_dir = axis.normalized()
    ref = Vector((0, 1, 0)) if abs(u_dir.y) < 0.85 else Vector((1, 0, 0))
    ax_x = u_dir.cross(ref).normalized()
    ax_y = u_dir.cross(ax_x).normalized()

    def poly_ring(center: Vector, rx: float, ry: float, twist: float = 0.0):
        pts = []
        for k in range(sides):
            ang = tau * k / sides + twist
            # Slight faceted asymmetry makes crystal shards read as hand-cleaved ice, not cones.
            facet = 1.0 + 0.10 * ((k % 2) * 2 - 1)
            pts.append(center + ax_x * (rx * facet * cos(ang)) + ax_y * (ry * facet * sin(ang)))
        return pts

    rows = []
    if collar_tag is not None:
        rows.append((poly_ring(b - u_dir * (length * 0.08), radius_x * 1.18, radius_y * 1.18), weight, collar_tag, 0.2))
        rows.append((poly_ring(b + u_dir * (length * 0.16), radius_x * 1.08, radius_y * 1.08), weight, collar_tag, 0.9))
    else:
        rows.append((poly_ring(b - u_dir * (length * 0.06), radius_x * 1.05, radius_y * 1.05), weight, tag, 0.15))

    rows.append((poly_ring(b + u_dir * (length * 0.22) + bend * 0.15, radius_x * 0.95, radius_y * 0.95, 0.12), weight, tag, 0.35))
    rows.append((poly_ring(b + u_dir * (length * 0.62) + bend * 0.55, radius_x * 0.56, radius_y * 0.52, 0.22), weight, tag, 0.72))
    rows.append((poly_ring(t + bend, radius_x * 0.05, radius_y * 0.05, 0.30), weight, tag, 1.0))
    skin.loft(rows, smooth=False)


def add_faceted_plate(skin: Skin, center, normal, u_axis, v_axis, half_u: float, half_v: float,
                      thickness: float, crown: float, weight, notch_tip: float = 0.28,
                      curve_u: float = 0.0, curve_v: float = 0.0,
                      iron_rim: bool = True, ridge_bias: float = 0.0) -> None:
    """Sculpt a multi-tiered Nordic dark-iron framed, faceted glacier-ice armor plate.

    - Outer stepped hexagonal/chevron iron frame embeds cleanly into the body hide.
    - Inner raised crystalline glacier-ice core pitches to sharp faceted planes.
    - Crisp `surface_tag` separates forged iron (1.0) from sapphire glacier ice (0.0).
    - `edge_mask` highlights chamfer ridges and beveled crystal peaks.
    """
    c = Vector(center)
    n = Vector(normal).normalized()
    ua = Vector(u_axis)
    ua = (ua - n * ua.dot(n)).normalized()
    va = n.cross(ua).normalized()
    if va.dot(Vector(v_axis)) < 0.0:
        va = -va

    # 8-point octagonal/shield silhouette with an angular pointed bottom/leading tip.
    shape = [
        (0.0,  1.00 + notch_tip * 0.45),   # top-center peak
        (0.76, 0.72),                       # top-right shoulder
        (1.00, 0.06),                       # right flank
        (0.78, -0.68),                      # bottom-right
        (0.0,  -1.00 - notch_tip),          # sharp armored chevron point
        (-0.78, -0.68),                     # bottom-left
        (-1.00, 0.06),                      # left flank
        (-0.76, 0.72),                      # top-left shoulder
    ]

    def pt(su: float, sv: float, lift: float) -> Vector:
        du = su * half_u
        dv = sv * half_v
        bend = -curve_u * (su * su) - curve_v * (sv * sv)
        return c + ua * du + va * dv + n * (lift + bend)

    rim_tag = 1.0 if iron_rim else 0.0
    back_ring = [pt(su * 0.94, sv * 0.94, -thickness * 0.55) for su, sv in shape]
    outer_ring = [pt(su * 1.02, sv * 1.02, thickness * 0.35) for su, sv in shape]
    bevel_ring = [pt(su * 0.84, sv * 0.84, thickness * 0.82) for su, sv in shape]
    ice_base = [pt(su * 0.78, sv * 0.78, thickness * 0.76) for su, sv in shape]
    ice_ridge = [pt(su * 0.42, sv * 0.42, thickness + crown * 0.65) for su, sv in shape]

    r_back = skin.ring(back_ring, weight, tag=rim_tag, edge=0.05)
    r_out = skin.ring(outer_ring, weight, tag=rim_tag, edge=0.45)
    r_bev = skin.ring(bevel_ring, weight, tag=rim_tag, edge=0.95)
    r_ibase = skin.ring(ice_base, weight, tag=0.0, edge=0.25)
    r_iridge = skin.ring(ice_ridge, weight, tag=0.0, edge=0.78)

    # Central crystalline apex (offset slightly along v for dramatic faceted plane catchlights).
    apex_pt = pt(0.0, ridge_bias, thickness + crown * 1.15)
    apex_idx = skin.add_verts([apex_pt], weight, tag=0.0, edge=1.0)[0]

    # Close back face so shell is watertight.
    skin.add_face(list(reversed(r_back)), smooth=False)
    skin.join(r_back, r_out, smooth=False)
    skin.join(r_out, r_bev, smooth=False)
    skin.join(r_bev, r_ibase, smooth=False)
    skin.join(r_ibase, r_iridge, smooth=False)

    # Faceted crystal crown triangles meeting at the crystalline peak.
    for i in range(len(r_iridge)):
        j = (i + 1) % len(r_iridge)
        skin.add_face((r_iridge[i], r_iridge[j], apex_idx), smooth=False)


# ---------------------------------------------------------------------------
# Body, Legs, Heavy Cleft Hooves, Forward-Swept Glacier Horns, Armor & Fleece


def body(skin: Skin):
    """Broad hunched highland-muskox / glacier-ram juggernaut body hull."""
    hip, loin, rib, chest, neck, poll, head = (
        'pelvis', 'spine_01', 'spine_02', 'chest', 'neck_01', 'neck_02', 'head'
    )
    # (y_top, z_top, y_bot, z_bot, half_width, weight)
    profile = [
        (-0.92, 1.05, -0.92, 0.89, 0.125, hip),
        (-0.87, 1.17, -0.87, 0.72, 0.250, hip),
        (-0.79, 1.24, -0.79, 0.64, 0.348, hip),   # idx 2: hind socket start
        (-0.68, 1.27, -0.68, 0.60, 0.398, hip),
        (-0.56, 1.26, -0.55, 0.59, 0.415, hip),
        (-0.43, 1.24, -0.43, 0.61, 0.382, blend(hip, loin, 0.28)),
        (-0.30, 1.23, -0.30, 0.62, 0.352, blend(hip, loin, 0.68)),  # idx 6: hind socket end
        (-0.16, 1.27, -0.16, 0.56, 0.380, loin),
        (-0.01, 1.35, -0.01, 0.50, 0.435, blend(loin, rib, 0.52)),
        ( 0.14, 1.45,  0.14, 0.44, 0.492, rib),   # idx 9: fore socket start
        ( 0.27, 1.54,  0.26, 0.41, 0.535, blend(rib, chest, 0.55)),
        ( 0.40, 1.58,  0.39, 0.40, 0.555, chest), # PEAK MUSKOX SHOULDER HUMP & DEEP BRISKET
        ( 0.53, 1.56,  0.52, 0.43, 0.530, chest),
        ( 0.65, 1.53,  0.64, 0.54, 0.460, blend(chest, neck, 0.28)), # idx 13: fore socket end
        ( 0.74, 1.54,  0.75, 0.69, 0.395, blend(chest, neck, 0.62)),
        ( 0.82, 1.57,  0.84, 0.86, 0.360, neck),
        ( 0.90, 1.62,  0.93, 1.01, 0.325, blend(neck, poll, 0.70)),
        ( 0.99, 1.67,  1.02, 1.10, 0.302, blend(poll, head, 0.62)),
        ( 1.09, 1.69,  1.12, 1.10, 0.295, head),  # idx 18: heavy brow
        ( 1.19, 1.64,  1.20, 1.07, 0.275, head),  # idx 19: cheekbones
        ( 1.28, 1.55,  1.27, 1.05, 0.236, head),  # idx 20: nasal bridge
        ( 1.36, 1.44,  1.33, 1.03, 0.198, head),
        ( 1.42, 1.33,  1.38, 1.01, 0.174, head),
        ( 1.46, 1.22,  1.43, 1.00, 0.168, head),  # broad square ram snout
        ( 1.49, 1.15,  1.47, 1.02, 0.145, head),
        ( 1.50, 1.10,  1.49, 1.05, 0.095, head),
    ]
    rings = []
    sockets = [(2, 'hind'), (9, 'fore')]
    for i, (yt, zt, yb, zb, w, weight) in enumerate(profile):
        ring = []
        for j in range(20):
            a = tau * j / 20
            k = min(j, 20 - j)
            f = (1.0 + cos(a)) * 0.5
            # Broaden the dorsal shoulder hump into a stout trapezoidal muskox back.
            sx_scale = 1.0 + (0.06 if (9 <= i <= 13 and k in (2, 3)) else 0.0)
            x = w * sx_scale * sin(a)
            y = yb + (yt - yb) * f
            z = zb + (zt - zb) * f
            wt = weight
            for start, group in sockets:
                if start <= i <= start + 4 and 3 <= k <= 9:
                    side = 'l' if j < 10 else 'r'
                    limb = wolf.LEG_CHAINS[group + '_' + side][0]
                    interior = start < i < start + 4
                    if interior and 4 < k < 9:
                        break
                    if k == 4 and interior:
                        x *= 1.05
                        z += 0.024
                        wt = blend(limb, 'scapula_' + side if group == 'fore' else hip, 0.55)
                    elif k in (5, 6, 7, 8):
                        wt = blend(chest if group == 'fore' else hip, limb, 0.36)
            else:
                if 18 <= i <= 20 and k in (6, 7):
                    x *= 1.09  # bold armored brow/cheekbone shelves
                if 21 <= i <= 23 and k < 4:
                    x *= 0.94  # sculpted convex nasal crest
                ring.extend(skin.ring([(x, y, z)], wt, tag=0.0, edge=0.0))
                continue
            ring.append(None)
        if rings:
            cut = any(start < i <= start + 4 for start, _ in sockets)
            skin.join(rings[-1], ring, (*range(4, 9), *range(11, 16)) if cut else ())
        else:
            skin.add_face(ring)
        rings.append(ring)
    skin.add_face(rings[-1])

    for start, group in sockets:
        for side, s in SIDES:
            rim = (
                [rings[i][4 * s] for i in range(start, start + 4)]
                + [rings[start + 4][j * s] for j in range(4, 9)]
                + [rings[i][9 * s] for i in range(start + 4, start, -1)]
                + [rings[start][j * s] for j in range(9, 4, -1)]
            )
            leg(skin, rim, group, side, s)

    # Thick short highland tail.
    skin.loft([
        (oval((0.0, y, z), (r, 0.0, 0.0), (0.0, r * 0.92, -r * 0.52)), 'tail_0' + str(idx), 0.7, 0.2 * idx)
        for idx, y, z, r in [
            (1, -0.83, 1.09, 0.072),
            (1, -0.93, 1.05, 0.102),
            (2, -1.00, 0.96, 0.104),
            (3, -1.04, 0.86, 0.082),
            (4, -1.06, 0.79, 0.054),
            (4, -1.05, 0.72, 0.012),
        ]
    ])


def leg(skin: Skin, rim, group: str, side: str, s: int):
    """Heavy tree-trunk juggernaut legs anchored to the wider muskox stance."""
    upper, lower, cannon, foot, _ = wolf.LEG_CHAINS[group + '_' + side]
    elbow = blend(upper, lower, 0.48)
    joint = blend(lower, cannon, 0.55)
    ankle = blend(cannon, foot, 0.58)
    if group == 'fore':
        rows = [
            (0.325, 0.345, 0.805, 0.215, 0.265, 0.265, blend('scapula_' + side, upper, 0.68)),
            (0.328, 0.315, 0.685, 0.188, 0.222, 0.165, upper),
            (0.322, 0.290, 0.595, 0.145, 0.182, 0.085, elbow),
            (0.315, 0.305, 0.532, 0.115, 0.138, 0.042, lower),
            (0.310, 0.345, 0.462, 0.088, 0.108, 0.000, lower),
            (0.310, 0.388, 0.402, 0.088, 0.090, 0.000, blend(lower, cannon, 0.24)),
            (0.310, 0.395, 0.368, 0.092, 0.096, 0.000, joint),
            (0.310, 0.390, 0.328, 0.082, 0.078, 0.000, cannon),
            (0.310, 0.382, 0.258, 0.068, 0.072, 0.000, cannon),
            (0.310, 0.378, 0.195, 0.080, 0.078, 0.000, cannon),
            (0.310, 0.390, 0.162, 0.086, 0.084, 0.000, ankle),
            (0.310, 0.410, 0.120, 0.086, 0.084, 0.000, foot),
            (0.310, 0.425, 0.080, 0.076, 0.068, 0.000, foot),
        ]
    else:
        rows = [
            (0.275, -0.555, 0.825, 0.196, 0.280, 0.210, blend('pelvis', upper, 0.60)),
            (0.280, -0.505, 0.738, 0.178, 0.255, 0.145, upper),
            (0.272, -0.475, 0.662, 0.158, 0.218, 0.064, blend(upper, lower, 0.25)),
            (0.262, -0.455, 0.595, 0.136, 0.162, 0.018, elbow),
            (0.260, -0.510, 0.548, 0.112, 0.138, 0.000, lower),
            (0.260, -0.602, 0.478, 0.084, 0.108, 0.000, lower),
            (0.260, -0.648, 0.424, 0.090, 0.106, 0.000, joint),
            (0.260, -0.628, 0.382, 0.078, 0.080, 0.000, cannon),
            (0.260, -0.588, 0.288, 0.066, 0.072, 0.000, cannon),
            (0.260, -0.552, 0.200, 0.076, 0.076, 0.000, cannon),
            (0.260, -0.542, 0.160, 0.086, 0.080, 0.000, ankle),
            (0.260, -0.518, 0.120, 0.086, 0.080, 0.000, foot),
            (0.260, -0.508, 0.080, 0.074, 0.070, 0.000, foot),
        ]
    for x, y, z, w, d, dz, weight in rows:
        pts = []
        for j in range(len(rim)):
            a = tau * (j - 2) / len(rim)
            pts.append((s * (x + w * cos(a)), y + d * sin(a), z + dz * cos(a)))
        row = skin.ring(pts, weight, tag=0.0, edge=0.0)
        skin.join(rim, row)
        rim = row
    skin.add_face(rim)


def heavy_hooves(horn: Skin, armor: Skin):
    """Heavy armored cleft frost-iron hooves with jagged rear fetlock spurs."""
    for chain, rest in wolf.PAW_REST.items():
        cannon, foot, toe = wolf.LEG_CHAINS[chain][-3:]
        for cs in (-1, 1):
            # Massive splayed cleft hooves — wider, steeper, armored front cleats.
            rows = []
            for z, y, w, d, gap, ed in [
                (0.005, 0.066, 0.052, 0.132, 0.006, 0.85),
                (0.018, 0.070, 0.055, 0.138, 0.005, 0.70),
                (0.078, 0.044, 0.052, 0.110, 0.004, 0.45),
                (0.118, 0.025, 0.048, 0.092, 0.003, 0.55),
                (0.145, 0.012, 0.040, 0.074, 0.002, 0.80),
                (0.155, 0.002, 0.030, 0.056, 0.001, 0.90),
            ]:
                pts = oval((rest.x + cs * (gap + w), rest.y + y, z), (w, 0.0, 0.0), (0.0, d, 0.0), 12, 0.62)
                for p in pts:
                    p.x += cs * 0.10 * (p.y - rest.y)
                rows.append((pts, toe if z < 0.105 else foot, 1.0, ed))
            horn.loft(rows, smooth=False)

            # Jagged rear frost-iron fetlock dewclaw spurs.
            add_crystal_spike(
                horn,
                (rest.x + 0.046 * cs, rest.y - 0.034, 0.188),
                (rest.x + 0.064 * cs, rest.y - 0.128, 0.088),
                0.026,
                0.022,
                foot,
                sides=5,
                tag=1.0,
                bend=Vector((0.008 * cs, -0.012, -0.010)),
            )

        # Heavy forged iron coronet/fetlock band collar with front ice cleat spur.
        collar_rows = []
        for z, r_x, r_y, y_off, ed in [
            (0.135, 0.096, 0.098, 0.022, 0.85),
            (0.152, 0.104, 0.106, 0.018, 1.00),
            (0.185, 0.098, 0.098, 0.008, 0.50),
            (0.205, 0.088, 0.088, 0.004, 0.90),
        ]:
            collar_rows.append((
                oval((rest.x, rest.y + y_off, z), (r_x, 0.0, 0.0), (0.0, r_y, 0.0), 10, 0.82),
                blend(foot, cannon, 0.4),
                1.0,
                ed,
            ))
        armor.loft(collar_rows, smooth=False)
        add_crystal_spike(
            armor,
            (rest.x, rest.y + 0.088, 0.168),
            (rest.x, rest.y + 0.162, 0.122),
            0.030,
            0.026,
            foot,
            sides=5,
            tag=0.0,
            collar_tag=1.0,
        )


def glacier_horns(horn: Skin, armor: Skin, s: int):
    """Colossal forward-swept serrated glacier-ice battle-ram horns.

    Distinct from BrimstoneRam's backward sheep helix: starts as a massive fused
    muskox frontal helmet boss across the brow, sweeps broad and low around the
    temples, then hooks brutally FORWARD and UPWARD into angular faceted
    glacier-ice battering blades armed with bold serrated crystal blade teeth!
    """
    guides = [
        (0.015, 1.13, 1.59, 0.162),  # 0: fused frontal muskox boss meeting midline cleanly
        (0.160, 1.14, 1.66, 0.190),  # 1: thick brow bastion
        (0.315, 1.08, 1.69, 0.172),  # 2: sweeping broad outward
        (0.460, 0.99, 1.62, 0.154),  # 3: temple arch
        (0.562, 0.97, 1.47, 0.142),  # 4: dropping beside heavy cheek
        (0.610, 1.08, 1.36, 0.132),  # 5: low outer curve
        (0.630, 1.25, 1.38, 0.122),  # 6: driving aggressively FORWARD
        (0.632, 1.44, 1.49, 0.106),  # 7: sweeping past the snout
        (0.608, 1.59, 1.66, 0.082),  # 8: upswept serrated battle-blade
        (0.565, 1.66, 1.84, 0.048),  # 9: faceted spear blade
        (0.520, 1.67, 1.98, 0.006),  # 10: razor ice tip (~1.99 m height!)
    ]
    control = [Vector((s * x, y, z, r)) for x, y, z, r in guides]

    def sample_curve(t: float) -> Vector:
        i = min(max(0, int(t)), len(control) - 2)
        u = t - i
        a, b, c, d = [control[min(max(0, k), len(control) - 1)] for k in range(i - 1, i + 3)]
        return b + 0.5 * u * (c - a + u * (2 * a - 5 * b + 4 * c - d + u * (3 * (b - c) + d - a)))

    n_steps = 112
    t_max = len(control) - 1
    rows = []
    sides = 12
    for i in range(n_steps + 1):
        t = (i / n_steps) * t_max
        p = sample_curve(t)
        p_prev = sample_curve(max(0.0, t - 0.02))
        p_next = sample_curve(min(float(t_max), t + 0.02))
        tangent = (p_next - p_prev).xyz.normalized()
        ref = Vector((s * 0.35, 0.0, 1.0)).normalized()
        if abs(tangent.dot(ref)) > 0.92:
            ref = Vector((s, 0.0, 0.0))
        b_vec = tangent.cross(ref).normalized()
        a_vec = b_vec.cross(tangent).normalized()

        # Stepped crystalline strata ledges along the horn arc (sawtooth ice strata).
        strata_phase = (t * 2.15) % 1.0
        strata = 0.088 * (1.0 - strata_phase) ** 1.6 - 0.032

        blade_t = wolf.smoothstep(4.0, 8.8, t)
        tip_glow = wolf.smoothstep(5.2, 9.4, t)

        pts = []
        for j in range(sides):
            theta = tau * j / sides + 0.07 * t
            poly = 1.0 + 0.14 * cos(3.0 * theta + 0.22 * t) + 0.07 * cos(5.0 * theta)
            keel = 0.28 * blade_t * max(0.0, cos(theta - 0.45)) ** 3
            r_scale = p.w * (poly + strata + keel)
            rx = r_scale * (1.08 - 0.22 * blade_t)
            ry = r_scale * (0.92 + 0.28 * blade_t)
            pts.append(p.xyz + a_vec * (rx * cos(theta)) + b_vec * (ry * sin(theta)))

        edge_val = min(1.0, 0.18 + 0.82 * tip_glow + (0.24 if strata_phase < 0.14 else 0.0))
        rows.append((pts, 'head', 0.0, edge_val))

    horn.loft(rows, smooth=False)

    # Flush forged blackened-iron horn-root battle ring binding the boss to the skull.
    clamp_rows = []
    for t_c, rad_mul, ed in [(1.02, 1.03, 0.85), (1.22, 1.065, 1.00), (1.42, 1.035, 0.85)]:
        p = sample_curve(t_c)
        tangent = (sample_curve(t_c + 0.02) - sample_curve(t_c - 0.02)).xyz.normalized()
        b_vec = tangent.cross(Vector((0, 0, 1))).normalized()
        a_vec = b_vec.cross(tangent).normalized()
        clamp_rows.append((oval(p.xyz, a_vec * (p.w * rad_mul), b_vec * (p.w * rad_mul * 0.96), 12, 0.88), 'head', 1.0, ed))
    armor.loft(clamp_rows, smooth=False)

    # Bold jagged glacier-ice crystal blade serrations along the temple & forward cutting edge!
    serrations = [
        # (t_pos, out_x, fwd_y, up_z, len_m, rad_m)
        (2.35,  0.42, -0.45,  0.78, 0.30, 0.072),  # towering rear-swept temple crystal tine!
        (3.85,  0.78, -0.10,  0.60, 0.24, 0.060),  # upper outer temple glacier spur
        (5.45,  0.76,  0.52,  0.22, 0.24, 0.056),  # forward serrated battle-blade 1
        (6.55,  0.56,  0.72,  0.34, 0.26, 0.052),  # forward serrated battle-blade 2
        (7.60,  0.38,  0.76,  0.52, 0.24, 0.046),  # forward serrated battle-blade 3
        (8.55,  0.24,  0.65,  0.72, 0.19, 0.036),  # upper tip ice fang
    ]
    for t_pos, ox, fy, uz, length, rad in serrations:
        p = sample_curve(t_pos)
        dir_v = Vector((s * ox, fy, uz)).normalized()
        base = p.xyz + dir_v * (p.w * 0.36)
        tip = base + dir_v * length
        add_crystal_spike(horn, base, tip, rad, rad * 0.62, 'head', sides=5, tag=0.0)

    # Central forged dark-iron & glacier-ice keystone boss locking the twin horn roots to the brow!
    if s == 1:
        add_faceted_plate(
            armor,
            center=(0.0, 1.245, 1.625),
            normal=(0.0, 0.68, 0.73),
            u_axis=(1.0, 0.0, 0.0),
            v_axis=(0.0, -0.73, 0.68),
            half_u=0.145,
            half_v=0.130,
            thickness=0.042,
            crown=0.040,
            weight='head',
            notch_tip=0.28,
            curve_u=0.015,
            iron_rim=True,
        )


def face(hide: Skin, jet: Skin, eye_glow: Skin, armor: Skin, s: int, side: str):
    """Armored glacier-ram face: deep-set glowing cyan eyes under iron brow eaves,
    heavy square snout, nostrils, forged nasal chamfron, glowing frost rune fissures."""
    ear = 'ear_' + side
    # Thick furry mountain-ram ears tucked cleanly behind the sweeping horn arch.
    hide.loft([
        (oval((s * x, y, z), (0.0, d, 0.30 * d), (0.0, 0.0, h), 10), ear, 0.35, 0.25)
        for x, y, z, d, h in [
            (0.20, 0.96, 1.36, 0.048, 0.068),
            (0.29, 0.94, 1.35, 0.066, 0.080),
            (0.40, 0.91, 1.33, 0.056, 0.072),
            (0.47, 0.88, 1.30, 0.032, 0.048),
            (0.52, 0.86, 1.28, 0.005, 0.008),
        ]
    ])
    sweep(jet, [(0.26 * s, 0.985, 1.36, 0.018), (0.37 * s, 0.955, 1.345, 0.040), (0.48 * s, 0.90, 1.315, 0.006)],
          ear, (0, 0, 1), 0.45)

    # Fierce canted almond orbit with arctic-cyan glowing iris and sharp horizontal goat pupil!
    along = Vector((0.58 * s, -0.80, 0.22)).normalized()
    normal = Vector((0.80 * s, 0.58, 0.04)).normalized()
    up = Vector((-0.14 * s, 0.18, 0.97)).normalized()
    eye = Vector((0.215 * s, 1.245, 1.372))

    def lens(target: Skin, offset: float, length: float, height: float, thickness: float):
        target.loft([
            (oval(eye + normal * (offset + thickness * sin(a)),
                  along * (length * cos(a)), up * (height * cos(a)), 14), 'head')
            for a in (-1.42, -0.76, 0.0, 0.69, 1.25, 1.52)
        ], smooth=True)

    lens(jet,      0.000, 0.096, 0.056, 0.036)  # deep dark obsidian orbit rim
    lens(eye_glow, 0.020, 0.072, 0.033, 0.028)  # piercing arctic ice-cyan glowing iris
    lens(jet,      0.047, 0.044, 0.007, 0.004)  # crisp horizontal bighorn slit pupil

    # Heavy organic brow & cheekbone ridges framing the orbit.
    sweep(hide, [(0.09 * s, 1.34, 1.42, 0.022), (0.18 * s, 1.31, 1.43, 0.050),
                 (0.27 * s, 1.21, 1.47, 0.058), (0.29 * s, 1.11, 1.50, 0.012)], 'head', (0, 0, 1), 0.85, tag=0.4)
    sweep(hide, [(0.13 * s, 1.32, 1.31, 0.016), (0.24 * s, 1.24, 1.31, 0.038),
                 (0.28 * s, 1.14, 1.34, 0.044), (0.26 * s, 1.05, 1.38, 0.016)], 'head', (0, 0, 1), 0.86, tag=0.4)

    # Angular forged black-iron & frost-ice brow visor eave overhanging each glowing eye!
    add_faceted_plate(
        armor,
        center=(0.225 * s, 1.235, 1.462),
        normal=(0.68 * s, 0.42, 0.56),
        u_axis=(0.40 * s, -0.88, 0.16),
        v_axis=(-0.22 * s, 0.18, 0.94),
        half_u=0.145,
        half_v=0.068,
        thickness=0.028,
        crown=0.024,
        weight='head',
        notch_tip=0.25,
        curve_u=0.018,
        iron_rim=True,
    )
    # Armored cheekbone flange plate & swept jaw-guard spike.
    add_faceted_plate(
        armor,
        center=(0.255 * s, 1.165, 1.255),
        normal=(0.86 * s, 0.36, -0.18),
        u_axis=(0.28 * s, -0.92, 0.12),
        v_axis=(0.14 * s, 0.16, 0.96),
        half_u=0.125,
        half_v=0.075,
        thickness=0.024,
        crown=0.020,
        weight='head',
        notch_tip=0.22,
        iron_rim=True,
    )

    # Flared dark nostrils & grim ram mouth line.
    sweep(jet, [(0.032 * s, 1.495, 1.095, 0.012), (0.078 * s, 1.482, 1.132, 0.027),
                (0.114 * s, 1.452, 1.145, 0.018), (0.135 * s, 1.432, 1.115, 0.006)], 'head', (0, 0, 1), 0.78)
    sweep(jet, [(0.0, 1.472, 1.032, 0.010), (0.088 * s, 1.442, 1.018, 0.014),
                (0.148 * s, 1.385, 1.028, 0.014), (0.152 * s, 1.298, 1.062, 0.011),
                (0.144 * s, 1.238, 1.092, 0.003)], 'head')

    # Glowing frosty Nordic brow & nasal rune fissures sitting crisp & proud on the chamfron!
    sweep(eye_glow, [
        (0.065 * s, 1.320, 1.560, 0.008),
        (0.042 * s, 1.392, 1.472, 0.009),
        (0.056 * s, 1.445, 1.372, 0.008),
        (0.036 * s, 1.482, 1.275, 0.005),
    ], 'head', (0, 0, 1), 0.55, n=8, smooth=False)

    if s == 1:
        # Heavy square lower jaw.
        hide.loft([
            (oval((0.0, y, z), (w, 0.0, 0.0), (0.0, 0.0, d)), 'jaw', 0.3, 0.15)
            for y, z, w, d in [
                (1.06, 1.165, 0.125, 0.072),
                (1.19, 1.105, 0.165, 0.086),
                (1.29, 1.040, 0.145, 0.082),
                (1.37, 1.002, 0.136, 0.062),
                (1.43, 1.005, 0.118, 0.046),
                (1.46, 1.006, 0.062, 0.025),
            ]
        ])
        sweep(jet, [(0.0, 1.502, 1.096, 0.005), (0.0, 1.494, 1.060, 0.007), (0.0, 1.462, 1.020, 0.006)], 'head')

        # Central Armored Brow & Nasal Chamfron Plate (forged iron frame + faceted sapphire-ice keel).
        add_faceted_plate(
            armor,
            center=(0.0, 1.325, 1.468),
            normal=(0.0, 0.72, 0.69),
            u_axis=(1.0, 0.0, 0.0),
            v_axis=(0.0, -0.69, 0.72),
            half_u=0.145,
            half_v=0.220,
            thickness=0.030,
            crown=0.032,
            weight='head',
            notch_tip=0.38,
            curve_u=0.022,
            iron_rim=True,
            ridge_bias=0.10,
        )
        # Central glowing Nordic brow rune keystone inlaid along the proud chamfron ridge!
        sweep(eye_glow, [
            (0.0, 1.298, 1.665, 0.007),
            (0.0, 1.355, 1.570, 0.011),
            (0.0, 1.405, 1.462, 0.010),
            (0.0, 1.452, 1.345, 0.008),
            (0.0, 1.488, 1.245, 0.004),
        ], 'head', (1, 0, 0), 0.55, n=8, smooth=False)


def frost_barding(armor: Skin, eye_glow: Skin):
    """Overlapping Frost-Plate & Black-Iron Barding across neck, shoulders, spine, ribs, haunches & legs.

    Sculpted as distinct beveled plates and jagged Nordic-iron / glacier-ice spine ridges
    for an unmistakable dark-fantasy armored juggernaut silhouette against bright snow.
    """
    # 1. Overlapping Cervical Neck Lames (3 layered chevron plates wrapping the thick arched neck).
    neck_lames = [
        # (y, z, half_u, half_v, tilt_y, tilt_z, bone, spike_h)
        (0.95, 1.60, 0.27, 0.14, 0.36, 0.93, 'neck_02', 0.16),
        (0.79, 1.55, 0.33, 0.15, 0.16, 0.98, 'neck_01', 0.20),
        (0.62, 1.54, 0.40, 0.16, -0.02, 1.00, blend('chest', 'neck_01', 0.45), 0.23),
    ]
    for y, z, hu, hv, ny, nz, bone, sh in neck_lames:
        add_faceted_plate(
            armor,
            center=(0.0, y, z),
            normal=(0.0, ny, nz),
            u_axis=(1.0, 0.0, 0.0),
            v_axis=(0.0, nz, -ny),
            half_u=hu,
            half_v=hv,
            thickness=0.042,
            crown=0.034,
            weight=bone,
            notch_tip=0.30,
            curve_u=0.085,
            iron_rim=True,
            ridge_bias=-0.10,
        )
        # Jagged dark-iron dorsal crest blade along neck.
        add_crystal_spike(
            armor,
            (0.0, y, z + 0.04),
            (0.0, y - 0.13, z + sh + 0.04),
            0.030,
            0.068,
            bone,
            sides=6,
            tag=1.0,
        )

    # 2. Colossal Hunched Shoulder Bastion (dorsal wither crest + 3 towering spine spikes).
    add_faceted_plate(
        armor,
        center=(0.0, 0.41, 1.59),
        normal=(0.0, 0.06, 1.0),
        u_axis=(1.0, 0.0, 0.0),
        v_axis=(0.0, 1.0, -0.06),
        half_u=0.45,
        half_v=0.22,
        thickness=0.052,
        crown=0.046,
        weight='chest',
        notch_tip=0.34,
        curve_u=0.11,
        iron_rim=True,
        ridge_bias=0.05,
    )
    # Subtle icy rune cleft inset on the center of the wither bastion.
    sweep(eye_glow, [
        (0.0, 0.56, 1.655, 0.011),
        (0.0, 0.43, 1.682, 0.014),
        (0.0, 0.28, 1.650, 0.010),
    ], 'chest', (1, 0, 0), 0.65, n=8, smooth=False)

    # Towering jagged Nordic-iron & glacier-ice dorsal ridge keel from wither peak to rump!
    dorsal_keel = [
        # (y, z, back_dy, height, rx, ry, bone, tag, collar)
        (0.46, 1.61, -0.14, 0.24, 0.040, 0.088, 'chest',    0.0, 1.0),  # grand wither crystal spire
        (0.24, 1.55, -0.15, 0.22, 0.036, 0.082, 'chest',    1.0, None), # forged iron dorsal fin
        (0.04, 1.41, -0.14, 0.19, 0.034, 0.075, 'spine_02', 0.0, 1.0),  # glacier ridge shard
        (-0.16, 1.29, -0.13, 0.16, 0.030, 0.068, 'spine_01', 1.0, None),# forged iron loin fin
        (-0.38, 1.25, -0.13, 0.15, 0.028, 0.062, 'pelvis',   0.0, 1.0), # rump crystal ridge
        (-0.62, 1.26, -0.12, 0.13, 0.026, 0.056, 'pelvis',   1.0, None),# croup iron keel
    ]
    for y, z, dy, h, rx, ry, bone, tag, collar in dorsal_keel:
        add_crystal_spike(armor, (0.0, y, z), (0.0, y + dy, z + h), rx, ry, bone, sides=6, tag=tag, collar_tag=collar)

    # 3. Armored Brisket Icebreaker Prow (massive angular chest prow shield below throat).
    add_faceted_plate(
        armor,
        center=(0.0, 0.65, 0.72),
        normal=(0.0, 0.88, -0.46),
        u_axis=(1.0, 0.0, 0.0),
        v_axis=(0.0, 0.46, 0.88),
        half_u=0.29,
        half_v=0.24,
        thickness=0.044,
        crown=0.058,
        weight='chest',
        notch_tip=0.45,
        curve_u=0.055,
        iron_rim=True,
        ridge_bias=0.08,
    )

    # 4. Symmetric Lateral Armor Plates (Pauldrons, Rib Lamellars, Haunches, Leg Greaves).
    for side, s in SIDES:
        scap = 'scapula_' + side
        upper_f, lower_f, carpus, _, _ = wolf.LEG_CHAINS['fore_' + side]
        upper_h, lower_h, hock, _, _ = wolf.LEG_CHAINS['hind_' + side]

        # A) Colossal Upper Shoulder Pauldron Bastion (frames the hunched muskox silhouette!).
        add_faceted_plate(
            armor,
            center=(0.475 * s, 0.38, 1.36),
            normal=(0.82 * s, 0.16, 0.54),
            u_axis=(-0.18 * s, 0.98, 0.02),
            v_axis=(-0.54 * s, -0.08, 0.84),
            half_u=0.255,
            half_v=0.225,
            thickness=0.048,
            crown=0.044,
            weight=blend('chest', scap, 0.62),
            notch_tip=0.36,
            curve_u=0.045,
            curve_v=0.035,
            iron_rim=True,
            ridge_bias=0.10,
        )
        # Jagged glacier-crystal shoulder pauldron spikes bursting upward-outward!
        add_crystal_spike(
            armor,
            (0.46 * s, 0.44, 1.44),
            (0.67 * s, 0.34, 1.69),
            0.050,
            0.044,
            blend('chest', scap, 0.55),
            sides=6,
            tag=0.0,
            collar_tag=1.0,
        )
        add_crystal_spike(
            armor,
            (0.49 * s, 0.24, 1.37),
            (0.69 * s, 0.10, 1.56),
            0.042,
            0.038,
            blend('chest', scap, 0.65),
            sides=6,
            tag=0.0,
            collar_tag=1.0,
        )

        # B) Lower Deltoid Shoulder Shield Plate (overlapping tier below upper pauldron).
        add_faceted_plate(
            armor,
            center=(0.515 * s, 0.40, 1.04),
            normal=(0.94 * s, 0.26, 0.14),
            u_axis=(-0.26 * s, 0.96, 0.04),
            v_axis=(-0.14 * s, -0.08, 0.98),
            half_u=0.215,
            half_v=0.195,
            thickness=0.042,
            crown=0.038,
            weight=blend(scap, upper_f, 0.42),
            notch_tip=0.40,
            curve_u=0.035,
            iron_rim=True,
        )

        # C) Overlapping Shingled Rib / Flank Lamellar Plates (3 tiers along ribcage & loin).
        flank_tiers = [
            # (x, y, z, hu, hv, bone, crown)
            (0.465,  0.14, 1.12, 0.175, 0.265, 'spine_02', 0.036),
            (0.415, -0.08, 1.06, 0.165, 0.240, blend('spine_01', 'spine_02', 0.48), 0.032),
            (0.365, -0.29, 1.02, 0.155, 0.210, 'spine_01', 0.028),
        ]
        for fx, fy, fz, hu, hv, fbone, cr in flank_tiers:
            add_faceted_plate(
                armor,
                center=(fx * s, fy, fz),
                normal=(0.94 * s, -0.14, 0.28),
                u_axis=(0.14 * s, 0.98, 0.06),
                v_axis=(-0.28 * s, 0.02, 0.96),
                half_u=hu,
                half_v=hv,
                thickness=0.038,
                crown=cr,
                weight=fbone,
                notch_tip=0.35,
                curve_v=0.045,
                iron_rim=True,
            )

        # D) Haunch / Croup Barding Shield Plate + Rearward Glacier Spur.
        add_faceted_plate(
            armor,
            center=(0.395 * s, -0.60, 1.06),
            normal=(0.86 * s, -0.32, 0.38),
            u_axis=(0.34 * s, 0.94, 0.02),
            v_axis=(-0.36 * s, 0.12, 0.92),
            half_u=0.225,
            half_v=0.205,
            thickness=0.042,
            crown=0.038,
            weight=blend('pelvis', upper_h, 0.28),
            notch_tip=0.34,
            curve_u=0.040,
            curve_v=0.035,
            iron_rim=True,
        )
        add_crystal_spike(
            armor,
            (0.36 * s, -0.74, 1.14),
            (0.49 * s, -0.92, 1.28),
            0.038,
            0.034,
            'pelvis',
            sides=5,
            tag=0.0,
            collar_tag=1.0,
        )

        # E) Foreleg Armored Carpus Knee-Cop & Lower-Leg Splint Greave.
        add_faceted_plate(
            armor,
            center=(0.315 * s, 0.455, 0.385),
            normal=(0.24 * s, 0.96, 0.12),
            u_axis=(0.96 * s, -0.24, 0.0),
            v_axis=(-0.03 * s, -0.12, 0.99),
            half_u=0.092,
            half_v=0.115,
            thickness=0.030,
            crown=0.034,
            weight=blend(lower_f, carpus, 0.50),
            notch_tip=0.45,
            curve_u=0.028,
            iron_rim=True,
        )
        add_crystal_spike(
            armor,
            (0.315 * s, 0.465, 0.405),
            (0.335 * s, 0.575, 0.445),
            0.030,
            0.026,
            blend(lower_f, carpus, 0.50),
            sides=5,
            tag=0.0,
            collar_tag=1.0,
        )

        # F) Hindleg Armored Hock Guard & Rearward Spur.
        add_faceted_plate(
            armor,
            center=(0.268 * s, -0.705, 0.425),
            normal=(0.28 * s, -0.95, 0.08),
            u_axis=(0.95 * s, 0.28, 0.0),
            v_axis=(-0.02 * s, 0.08, 0.99),
            half_u=0.088,
            half_v=0.110,
            thickness=0.028,
            crown=0.030,
            weight=blend(lower_h, hock, 0.50),
            notch_tip=0.42,
            curve_u=0.026,
            iron_rim=True,
        )
        add_crystal_spike(
            armor,
            (0.268 * s, -0.715, 0.435),
            (0.285 * s, -0.825, 0.465),
            0.028,
            0.024,
            blend(lower_h, hock, 0.50),
            sides=5,
            tag=0.0,
            collar_tag=1.0,
        )


def frosted_fleece(hide: Skin):
    """Shaggy frosted obsidian fleece curtains sculpted along brisket, throat mane,
    chin beard, flank mantle, haunches, and fetlocks (overlapping ribbed coarse wool locks)."""
    for side, s in SIDES:
        scap = 'scapula_' + side
        carpus = 'carpus_' + side
        hock = 'hock_' + side
        f_foot = 'front_paw_' + side
        h_foot = 'hind_paw_' + side

        # 1. Dense overlapping throat & deep brisket shaggy mane curtain (hugging chest prow cleanly).
        # Bottom tips stay >= 0.34 m at rest so deep attack crouches stay cleanly above the ice!
        brisket_locks = [
            # (x_base, y_base, z_base, drop_z, back_y, rad, bone)
            (0.075, 0.96, 1.00, 0.21, -0.05, 0.088, 'neck_01'),
            (0.155, 0.90, 0.95, 0.24, -0.06, 0.092, 'neck_01'),
            (0.105, 0.83, 0.84, 0.26, -0.06, 0.098, blend('neck_01', 'chest', 0.6)),
            (0.215, 0.78, 0.82, 0.27, -0.08, 0.096, 'chest'),
            (0.145, 0.70, 0.68, 0.27, -0.09, 0.095, 'chest'),
            (0.255, 0.63, 0.72, 0.26, -0.10, 0.092, 'chest'),
            (0.195, 0.56, 0.58, 0.22, -0.10, 0.084, 'chest'),
        ]
        for bx, by, bz, dz, dy, rad, bone in brisket_locks:
            x = s * bx
            sweep_fur_lock(
                hide,
                [
                    (x * 0.84, by - 0.05, bz + 0.07, rad * 0.85),
                    (x * 1.00, by + 0.01, bz,        rad),
                    (x * 1.08, by + dy * 0.45, bz - dz * 0.52, rad * 0.66),
                    (x * 1.05, by + dy,        bz - dz,        0.008),
                ],
                bone,
                across=(0, 1, 0),
                depth=0.46,
                n=10,
                tag=1.0,
                edge_tip=1.0,
            )

        # 2. Lateral neck ruff & shoulder shag overlapping beneath the neck lames & pauldrons.
        for i in range(6):
            frac = i / 5.0
            y = 0.88 - 0.56 * frac
            z = 1.24 - 0.44 * frac
            x = s * (0.31 + 0.18 * frac)
            bone = 'neck_01' if i < 2 else blend('chest', scap, 0.55)
            drop = 0.22 + 0.04 * (i % 2)
            sweep_fur_lock(
                hide,
                [
                    (x * 0.86, y + 0.04, z + 0.07, 0.084),
                    (x * 1.00, y - 0.02, z,        0.090),
                    (x * 1.06, y - 0.12, z - drop * 0.55, 0.056),
                    (x * 1.03, y - 0.22, z - drop,        0.007),
                ],
                bone,
                across=(0, 0, 1),
                depth=0.42,
                n=10,
                tag=1.0,
                edge_tip=1.0,
            )

        # 3. Organic shaggy highland-muskox lower flank mantle hugging ribcage & haunches!
        # Staggered widths, root heights, sweep angles and varied lengths read as wild coarse wool.
        flank_mantle = [
            # (x, y, z, drop, sweep_back, rad, depth, bone)
            (0.49,  0.35, 0.78, 0.25, -0.19, 0.118, 0.36, 'chest'),
            (0.49,  0.22, 0.72, 0.30, -0.15, 0.105, 0.38, 'chest'),
            (0.47,  0.14, 0.76, 0.20, -0.22, 0.088, 0.34, 'spine_02'),
            (0.45,  0.03, 0.71, 0.29, -0.16, 0.116, 0.36, 'spine_02'),
            (0.43, -0.07, 0.76, 0.21, -0.20, 0.084, 0.34, blend('spine_01', 'spine_02', 0.45)),
            (0.41, -0.18, 0.72, 0.28, -0.15, 0.112, 0.36, 'spine_01'),
            (0.39, -0.31, 0.77, 0.20, -0.19, 0.090, 0.34, 'spine_01'),
            (0.38, -0.42, 0.74, 0.27, -0.16, 0.108, 0.36, blend('spine_01', 'pelvis', 0.55)),
            (0.37, -0.55, 0.80, 0.24, -0.21, 0.102, 0.35, 'pelvis'),
            (0.35, -0.68, 0.83, 0.22, -0.22, 0.094, 0.35, 'pelvis'),
        ]
        for fx, fy, fz, drop, back, rad, dep, fbone in flank_mantle:
            sweep_fur_lock(
                hide,
                [
                    (s * fx * 0.82, fy + 0.05,        fz + 0.10,         rad * 0.88),
                    (s * fx * 0.98, fy,               fz,                rad),
                    (s * fx * 1.02, fy + back * 0.55, fz - drop * 0.58,  rad * 0.62),
                    (s * fx * 0.97, fy + back,        fz - drop,         0.006),
                ],
                fbone,
                across=(0, 0, 1),
                depth=dep,
                n=10,
                tag=1.0,
                edge_tip=1.0,
            )

        # 4. Seamless swept frosted mountain-ram chin beard tucked cleanly into the heavy jaw.
        beard_locks = [
            (0.016, 1.38, 1.03, 0.21, -0.11, 0.054),
            (0.056, 1.33, 1.04, 0.18, -0.13, 0.056),
            (0.096, 1.26, 1.05, 0.15, -0.14, 0.052),
            (0.128, 1.18, 1.08, 0.13, -0.13, 0.046),
        ]
        for bx, by, bz, drop, back, rad in beard_locks:
            x = s * bx
            sweep_fur_lock(
                hide,
                [
                    (x * 0.82, by + 0.03,        bz + 0.04,        rad * 0.88),
                    (x * 0.98, by - 0.01,        bz - drop * 0.35, rad),
                    (x * 1.02, by + back * 0.58, bz - drop * 0.72, rad * 0.56),
                    (x * 0.98, by + back,        bz - drop,        0.005),
                ],
                'jaw',
                across=(0, 1, 0),
                depth=0.42,
                n=8,
                tag=1.0,
                edge_tip=1.0,
            )

        # 5. Sleek swept shaggy frosted fetlock plumes hugging all four ankles!
        for rx, ry, b_top, b_bot in [
            (0.31,  0.38, carpus, f_foot),
            (0.26, -0.54, hock,   h_foot),
        ]:
            for f_ang, drop_z in [(-0.52, 0.145), (0.0, 0.170), (0.52, 0.145)]:
                ox = s * rx + 0.052 * sin(f_ang)
                oy = ry - 0.042 * cos(f_ang)
                sweep_fur_lock(
                    hide,
                    [
                        (ox,             oy + 0.02, 0.285, 0.038),
                        (ox + 0.010 * s, oy - 0.02, 0.225, 0.042),
                        (ox + 0.018 * s, oy - 0.06, 0.285 - drop_z * 0.72, 0.026),
                        (ox + 0.022 * s, oy - 0.09, 0.285 - drop_z,        0.005),
                    ],
                    blend(b_top, b_bot, 0.45),
                    across=(1, 0, 0),
                    depth=0.50,
                    n=8,
                    tag=1.0,
                    edge_tip=1.0,
                )


def join_meshes(target: bpy.types.Object, parts: list[bpy.types.Object], name: str) -> bpy.types.Object:
    """Join parts while preserving per-face smooth/faceted shading!"""
    bpy.ops.object.select_all(action='DESELECT')
    target.select_set(True)
    for obj in parts:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    mesh = bpy.context.object
    mesh.name = name
    mesh.data.name = name
    return mesh


def make_emissive_material(name: str, base_rgb, emit_rgb, roughness: float, strength: float):
    mat = wolf.make_material(name, base_rgb, roughness)
    bsdf = mat.node_tree.nodes['Principled BSDF']
    bsdf.inputs['Emission Color'].default_value = (*emit_rgb, 1.0)
    bsdf.inputs['Emission Strength'].default_value = strength
    return mat


def geometry():
    hide = Skin(default_smooth=True)
    armor = Skin(default_smooth=False)
    horn = Skin(default_smooth=False)
    jet = Skin(default_smooth=True)
    eye_glow = Skin(default_smooth=True)

    body(hide)
    shoulder = max(z for x, y, z in hide.v if 0.20 < y < 0.56 and abs(x) < 0.20)
    frosted_fleece(hide)
    heavy_hooves(horn, armor)
    frost_barding(armor, eye_glow)
    for side, s in SIDES:
        glacier_horns(horn, armor, s)
        face(hide, jet, eye_glow, armor, s, side)

    m_hide = bpy.data.materials.new(NAME + '_Hide')
    m_armor = bpy.data.materials.new(NAME + '_Armor')
    m_horn = bpy.data.materials.new(NAME + '_Horn')
    m_jet = wolf.make_material(NAME + '_Jet', (0.008, 0.011, 0.016), 0.28, metallic=0.05)
    # Non-blood-tintable piercing arctic ice-cyan (#48f0ff) eyes & brow/nasal runes.
    m_eye = make_emissive_material(
        NAME + '_EyeGlow',
        base_rgb=(0.140, 0.880, 1.0),
        emit_rgb=(0.120, 0.860, 1.0),
        roughness=0.10,
        strength=5.0,
    )

    obj_hide = hide.object(m_hide, subdiv=True)
    obj_armor = armor.object(m_armor, subdiv=False, edge_split_deg=34.0)
    obj_horn = horn.object(m_horn, subdiv=False, edge_split_deg=34.0)
    obj_jet = jet.object(m_jet, subdiv=False)
    obj_eye = eye_glow.object(m_eye, subdiv=False)

    mesh = join_meshes(obj_hide, [obj_armor, obj_horn, obj_jet, obj_eye], NAME + 'Mesh')
    forest.set_active(mesh)
    tri = mesh.modifiers.new('BakeTriangles', 'TRIANGULATE')
    bpy.ops.object.modifier_apply(modifier=tri.name)

    # Guarantee strict normalized 1..4 bone weights across every vertex.
    bpy.ops.object.vertex_group_limit_total(limit=4)
    bpy.ops.object.vertex_group_normalize_all(lock_active=False)
    return mesh, shoulder


# ---------------------------------------------------------------------------
# 1024x1024 Procedural PBR Texture Baker (rest-space points + normals + tags)


def voronoi_faults(p: np.ndarray, salt: int = 0) -> np.ndarray:
    """Distance between nearest two jittered crystal cells (sharp glacier fracture seams)."""
    base = np.floor(p).astype(np.int32)
    a = np.full(len(p), 10.0, np.float32)
    b = np.full(len(p), 10.0, np.float32)
    lut = np.random.default_rng(SEED ^ salt).uniform(0.14, 0.86, (8192, 3)).astype(np.float32)
    for offset in np.ndindex(3, 3, 3):
        cell = base + np.array(offset, np.int32) - 1
        idx = (cell[:, 0] * 137 ^ cell[:, 1] * 593 ^ cell[:, 2] * 1423) & 8191
        delta = p - cell.astype(np.float32) - lut[idx]
        d = np.einsum('ij,ij->i', delta, delta)
        b = np.minimum(b, np.maximum(a, d))
        a = np.minimum(a, d)
    return np.sqrt(b) - np.sqrt(a)


def sample_surface(surface: str, p: np.ndarray, nrm: np.ndarray, tag: np.ndarray, edge: np.ndarray):
    """Evaluate rest-space PBR channels (albedo, height, roughness, metallic, emission)."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    ax = np.abs(x)
    nz = nrm[:, 2]
    smooth = field._smoothstep
    tab = field._table(SEED + {'hide': 11, 'armor': 23, 'horn': 37}[surface])

    def noise(freq, salt, coords=p):
        f = (freq, freq, freq) if isinstance(freq, (int, float)) else freq
        return field._value3(coords, f, salt, tab)

    def tint(c0, c1, t):
        t = np.clip(t, 0.0, 1.0)
        a = np.asarray(c0, np.float32)
        b = np.asarray(c1, np.float32)
        return a + (b - a) * t[:, None]

    broad = noise(4.5, 1)
    mid = noise(19.0, 2)
    fine = noise(72.0, 3)
    grit = noise(165.0, 4)
    fbm = 0.50 * broad + 0.30 * mid + 0.14 * fine + 0.06 * grit

    if surface == 'hide':
        # Dark charcoal-slate shaggy glacial hide & frosted obsidian fleece (#181f29)
        # with crisp powdery strand-aligned white hoarfrost on upward ridges & lock tips!
        fleece_mask = np.clip(tag, 0.0, 1.0)
        strand_p = p.copy()
        strand_p[:, 1] += 0.035 * (broad - 0.5) - 0.34 * z
        strand_p[:, 0] += 0.025 * (mid - 0.5)
        strands_coarse = noise((54.0, 42.0, 10.0), 11, strand_p)
        strands_fine = noise((155.0, 125.0, 22.0), 12, strand_p)
        strands_micro = noise((240.0, 210.0, 50.0), 13, strand_p)
        wool = 0.52 * strands_coarse + 0.33 * strands_fine + 0.15 * strands_micro

        obsidian = np.array([0.050, 0.066, 0.095], np.float32)   # deep obsidian shadow fur
        charcoal = np.array([0.095, 0.122, 0.162], np.float32)   # #181f29 signature dark glacial hide
        slate = np.array([0.165, 0.210, 0.275], np.float32)      # coarse guard-hair sheen
        frost_col = np.array([0.80, 0.92, 0.99], np.float32)     # crisp powdery hoarfrost

        belly_shade = smooth(0.40, 0.94, z)
        face_mask = smooth(1.06, 1.28, y)
        colour = tint(obsidian, charcoal, 0.32 + 0.68 * belly_shade * (0.58 + 0.42 * fbm))
        colour = tint(colour, slate, 0.48 * smooth(0.44, 0.86, wool) * (0.62 + 0.38 * fleece_mask))
        # Sleek dark charcoal face & snout so piercing cyan eyes & runes pop hard!
        colour *= (1.0 - 0.30 * face_mask)[:, None]

        # Fine strand-aligned powdery hoarfrost (no blotchy spots!):
        # catches upward-facing dorsal ridges, shaggy lock tips, ankles, and nostril rim!
        rime_grain = 0.45 * strands_fine + 0.35 * strands_micro + 0.20 * broad
        upward_frost = smooth(0.48, 0.90, nz + 0.10 * (broad - 0.5)) * smooth(0.32, 0.72, rime_grain) * (1.0 - face_mask)
        tip_frost = smooth(0.46, 0.96, edge) * (0.55 + 0.45 * smooth(0.28, 0.74, rime_grain))
        ankle_snow = smooth(0.32, 0.12, z) * (0.48 + 0.52 * smooth(0.30, 0.76, rime_grain))
        nostril_rime = face_mask * smooth(1.41, 1.49, y) * smooth(1.04, 1.18, z) * smooth(0.35, 0.75, rime_grain) * 0.34
        frost = np.clip(0.62 * upward_frost + 0.60 * tip_frost + 0.44 * ankle_snow + nostril_rime, 0.0, 0.82)
        flank_keep = 1.0 - 0.60 * smooth(0.60, 1.08, z) * smooth(1.36, 1.08, z) * (1.0 - upward_frost) * (1.0 - tip_frost)
        frost *= flank_keep

        colour = tint(colour, frost_col, frost)
        height = np.clip(0.34 + 0.36 * wool + 0.14 * fbm + 0.12 * frost, 0.0, 1.0)
        rough = np.clip(0.88 - 0.14 * wool - 0.20 * frost + 0.06 * (grit - 0.5), 0.58, 0.95)
        metal = np.zeros_like(rough)
        emit = np.zeros((len(p), 3), np.float32)
        return dict(albedo=colour, height=height, roughness=rough, metallic=metal, emission=emit)

    elif surface == 'armor':
        # Dual-zone barding:
        #   tag > 0.5  -> Forged blackened Nordic iron trims, frames & dorsal fins (metallic 0.84)
        #   tag <= 0.5 -> Faceted translucent-look deep-sapphire-to-ice-white glacial plates (rough 0.14..0.34)
        iron_w = smooth(0.38, 0.62, tag)
        ice_w = 1.0 - iron_w

        # Sparse, domain-warped, razor-thin internal glacier fissures (not uniform cobblestone!).
        q_ice = p * np.array([4.6, 4.2, 5.2], np.float32)
        q_ice[:, 0] += 0.65 * (broad - 0.5) + 0.18 * (mid - 0.5)
        q_ice[:, 1] += 0.55 * (noise(5.5, 19) - 0.5)
        q_ice[:, 2] += 0.50 * (mid - 0.5)
        crack_d = voronoi_faults(q_ice, salt=301)
        crack_gate = smooth(0.34, 0.72, broad + 0.25 * (mid - 0.5))
        deep_crack = smooth(0.036, 0.004, crack_d) * (0.25 + 0.75 * crack_gate)
        refract_halo = smooth(0.11, 0.015, crack_d) * (1.0 - deep_crack) * crack_gate

        # Diagonal crystalline polish striations inside the glacier facets.
        sheen_bands = 0.5 + 0.5 * np.sin((p[:, 1] * 26.0 + p[:, 2] * 34.0 + ax * 18.0) + 2.8 * broad)

        sapphire = np.array([0.025, 0.115, 0.285], np.float32)   # rich translucent abyssal sapphire
        cerulean = np.array([0.135, 0.455, 0.765], np.float32)   # glowing arctic cerulean
        ice_white = np.array([0.820, 0.955, 1.000], np.float32)  # crystalline white edge catchlight
        crack_col = np.array([0.010, 0.048, 0.135], np.float32)

        facet_depth = np.clip(0.22 + 0.46 * fbm + 0.18 * sheen_bands + 0.24 * np.maximum(0.0, nz), 0.0, 1.0)
        ice_col = tint(sapphire, cerulean, facet_depth)
        ice_edge = np.clip(smooth(0.42, 0.96, edge) + 0.28 * smooth(0.68, 0.96, nz) * sheen_bands, 0.0, 1.0)
        ice_col = tint(ice_col, ice_white, 0.88 * ice_edge)
        ice_col = tint(ice_col, ice_white, 0.42 * refract_halo)
        ice_col = tint(ice_col, crack_col, 0.72 * deep_crack)

        # Hammered blackened Nordic iron with frosty brushed cold-steel bevel wear.
        hammer = noise(46.0, 21)
        scratch = noise((140.0, 38.0, 140.0), 22)
        iron_dark = np.array([0.040, 0.048, 0.066], np.float32)
        iron_mid = np.array([0.102, 0.124, 0.158], np.float32)
        iron_edge = np.array([0.380, 0.460, 0.555], np.float32)
        iron_col = tint(iron_dark, iron_mid, 0.30 + 0.70 * (0.55 * hammer + 0.45 * fbm))
        iron_wear = smooth(0.54, 0.98, edge) * (0.55 + 0.45 * scratch)
        iron_col = tint(iron_col, iron_edge, 0.76 * iron_wear)
        iron_frost = smooth(0.65, 0.94, nz) * smooth(0.52, 0.84, fine) * 0.38
        iron_col = tint(iron_col, ice_white, iron_frost)

        colour = ice_col * ice_w[:, None] + iron_col * iron_w[:, None]

        h_ice = 0.52 + 0.10 * fbm + 0.08 * sheen_bands + 0.16 * ice_edge - 0.34 * deep_crack
        h_iron = 0.48 + 0.18 * (hammer - 0.5) + 0.12 * (scratch - 0.5) + 0.14 * iron_wear
        height = np.clip(h_ice * ice_w + h_iron * iron_w, 0.0, 1.0)

        r_ice = np.clip(0.15 + 0.14 * (1.0 - ice_edge) + 0.08 * deep_crack + 0.04 * (grit - 0.5), 0.14, 0.34)
        r_iron = np.clip(0.40 - 0.14 * iron_wear + 0.08 * (hammer - 0.5) + 0.08 * iron_frost, 0.25, 0.50)
        rough = r_ice * ice_w + r_iron * iron_w

        metal = np.clip(0.02 * ice_w + (0.84 - 0.32 * iron_frost) * iron_w, 0.0, 0.90)

        glow = ice_w * np.clip(0.50 * deep_crack + 0.30 * refract_halo + 0.24 * (ice_edge ** 2.2), 0.0, 1.0)
        emit = glow[:, None] * np.array([0.06, 0.48, 0.78], np.float32)
        return dict(albedo=colour, height=height, roughness=rough, metallic=metal, emission=emit)

    else:  # surface == 'horn' (layered glacier-ice battle horns + heavy cleft frost-iron hooves)
        hoof_w = smooth(0.38, 0.62, tag)
        horn_w = 1.0 - hoof_w

        # Sweeping glacier-ice horns: dramatic longitudinal flutes + stepped strata + sparse internal fractures!
        sweep_prog = np.clip((ax - 0.04) * 0.92 + np.maximum(0.0, y - 1.12) * 0.88 + np.maximum(0.0, z - 1.52) * 0.52, 0.0, 1.35)
        strata_coord = sweep_prog * 24.0 + 1.4 * broad + 0.4 * mid
        strata_band = 0.5 + 0.5 * np.cos(strata_coord)
        strata_ridge = strata_band ** 2.0
        # Longitudinal crystalline flutes running smoothly along the horn blade!
        flute_coord = (z * 38.0 - y * 24.0 + ax * 18.0) + 1.6 * broad
        flute = 0.5 + 0.5 * np.sin(flute_coord)

        # Sparse, wispy, domain-warped internal glacier fracture veins (NO uniform tile net!).
        q_h = p * np.array([4.4, 3.8, 4.8], np.float32)
        q_h[:, 0] += 0.65 * (broad - 0.5)
        q_h[:, 1] += 0.55 * (mid - 0.5)
        vein_d = voronoi_faults(q_h, salt=919)
        vein_gate = smooth(0.38, 0.76, noise(3.6, 41))
        dark_vein = smooth(0.032, 0.004, vein_d) * (0.20 + 0.80 * vein_gate)
        vein_sheen = smooth(0.095, 0.014, vein_d) * (1.0 - dark_vein) * vein_gate

        root_indigo = np.array([0.055, 0.135, 0.255], np.float32)  # dark glacial sapphire root
        mid_glacier = np.array([0.210, 0.545, 0.805], np.float32)  # rich translucent arctic ice
        pale_crystal = np.array([0.640, 0.885, 0.985], np.float32) # frosted glacier blade
        bright_ice = np.array([0.880, 0.975, 1.000], np.float32)   # razor frost tip
        vein_col = np.array([0.016, 0.058, 0.145], np.float32)

        horn_grad = smooth(0.06, 1.02, sweep_prog + 0.16 * (broad - 0.5))
        h_col = tint(root_indigo, mid_glacier, smooth(0.02, 0.48, horn_grad))
        h_col = tint(h_col, pale_crystal, smooth(0.38, 0.88, horn_grad) * (0.60 + 0.40 * strata_band))
        h_col = tint(h_col, bright_ice, 0.30 * strata_ridge * horn_grad + 0.22 * flute * horn_grad)
        h_col = tint(h_col, bright_ice, 0.72 * smooth(0.55, 0.98, edge))
        h_col = tint(h_col, bright_ice, 0.35 * vein_sheen)
        h_col = tint(h_col, vein_col, 0.78 * dark_vein * (1.0 - 0.40 * smooth(0.75, 1.0, edge)))

        # Heavy cleft frost-iron hooves: blackened forged horn-iron with vertical striations & frost rime.
        hoof_grain = noise((105.0, 105.0, 12.0), 33)
        hoof_dark = np.array([0.048, 0.064, 0.088], np.float32)
        hoof_mid = np.array([0.128, 0.165, 0.215], np.float32)
        hoof_col = tint(hoof_dark, hoof_mid, 0.32 + 0.68 * hoof_grain)
        hoof_frost = smooth(0.115, 0.158, z) * smooth(0.38, 0.76, fine) * 0.56
        hoof_frost = np.maximum(hoof_frost, smooth(0.035, 0.006, z) * 0.30)
        hoof_col = tint(hoof_col, bright_ice, hoof_frost)

        colour = h_col * horn_w[:, None] + hoof_col * hoof_w[:, None]

        h_horn = 0.44 + 0.22 * strata_band + 0.12 * flute + 0.14 * edge - 0.32 * dark_vein
        h_hoof = 0.44 + 0.22 * (hoof_grain - 0.5) + 0.16 * edge
        height = np.clip(h_horn * horn_w + h_hoof * hoof_w, 0.0, 1.0)

        r_horn = np.clip(0.16 + 0.16 * (1.0 - edge) + 0.08 * dark_vein + 0.04 * (grit - 0.5), 0.14, 0.38)
        r_hoof = np.clip(0.36 + 0.18 * (1.0 - edge) + 0.10 * hoof_frost, 0.30, 0.60)
        rough = r_horn * horn_w + r_hoof * hoof_w

        metal = np.clip(0.02 * horn_w + 0.40 * hoof_w, 0.0, 0.50)

        # Luminous frost tips & serrated blade edges + subtle internal vein glow on glacier horns.
        tip_lume = horn_w * np.clip(smooth(0.58, 0.98, edge) ** 1.7 + 0.42 * dark_vein * horn_grad, 0.0, 1.0)
        emit = tip_lume[:, None] * np.array([0.14, 0.76, 1.00], np.float32)
        return dict(albedo=colour, height=height, roughness=rough, metallic=metal, emission=emit)


def rasterize_slot(mesh_obj: bpy.types.Object, slot: int, size: int):
    """Rasterize rest-space positions, normals, surface_tag and edge_mask into 1024x1024 UV atlas."""
    mesh = mesh_obj.data
    uv_data = mesh.uv_layers[0].data
    n_verts = len(mesh.vertices)
    pos = np.empty((n_verts, 3), dtype=np.float32)
    nrm = np.empty((n_verts, 3), dtype=np.float32)
    mesh.vertices.foreach_get('co', pos.ravel())
    mesh.vertices.foreach_get('normal', nrm.ravel())

    tag_arr = np.zeros(n_verts, dtype=np.float32)
    edge_arr = np.zeros(n_verts, dtype=np.float32)
    if 'surface_tag' in mesh.attributes:
        mesh.attributes['surface_tag'].data.foreach_get('value', tag_arr)
    if 'edge_mask' in mesh.attributes:
        mesh.attributes['edge_mask'].data.foreach_get('value', edge_arr)

    uv = np.empty((len(uv_data), 2), dtype=np.float64)
    uv_data.foreach_get('uv', uv.ravel())

    flat_list = []
    pts_list = []
    nrm_list = []
    tag_list = []
    edge_list = []

    loops = mesh.loops
    for poly in mesh.polygons:
        if poly.material_index != slot:
            continue
        li = poly.loop_indices
        p_norm = np.array(poly.normal, dtype=np.float32)
        use_smooth = poly.use_smooth
        for corner in range(1, len(li) - 1):
            l0, l1, l2 = li[0], li[corner], li[corner + 1]
            v0, v1, v2 = loops[l0].vertex_index, loops[l1].vertex_index, loops[l2].vertex_index
            u0, v0_uv = uv[l0]
            u1, v1_uv = uv[l1]
            u2, v2_uv = uv[l2]
            xmin = max(0, int(math.floor(min(u0, u1, u2) * size)) - 1)
            xmax = min(size - 1, int(math.ceil(max(u0, u1, u2) * size)) + 1)
            ymin = max(0, int(math.floor(min(v0_uv, v1_uv, v2_uv) * size)) - 1)
            ymax = min(size - 1, int(math.ceil(max(v0_uv, v1_uv, v2_uv) * size)) + 1)
            if xmax < xmin or ymax < ymin:
                continue
            xs = (np.arange(xmin, xmax + 1, dtype=np.float64) + 0.5) / size
            ys = (np.arange(ymin, ymax + 1, dtype=np.float64) + 0.5) / size
            px, py = np.meshgrid(xs, ys)
            denom = (v1_uv - v2_uv) * (u0 - u2) + (u2 - u1) * (v0_uv - v2_uv)
            if abs(denom) < 1e-12:
                continue
            wa = ((v1_uv - v2_uv) * (px - u2) + (u2 - u1) * (py - v2_uv)) / denom
            wb = ((v2_uv - v0_uv) * (px - u2) + (u0 - u2) * (py - v2_uv)) / denom
            wc = 1.0 - wa - wb
            inside = (wa >= -1e-7) & (wb >= -1e-7) & (wc >= -1e-7)
            if not np.any(inside):
                continue
            iy, ix = np.nonzero(inside)
            wa_f = wa[iy, ix].astype(np.float32)
            wb_f = wb[iy, ix].astype(np.float32)
            wc_f = wc[iy, ix].astype(np.float32)

            pts = wa_f[:, None] * pos[v0] + wb_f[:, None] * pos[v1] + wc_f[:, None] * pos[v2]
            if use_smooth:
                nn = wa_f[:, None] * nrm[v0] + wb_f[:, None] * nrm[v1] + wc_f[:, None] * nrm[v2]
                lens = np.linalg.norm(nn, axis=1, keepdims=True)
                nn = nn / np.maximum(lens, 1e-6)
            else:
                nn = np.broadcast_to(p_norm, pts.shape).copy()

            tg = wa_f * tag_arr[v0] + wb_f * tag_arr[v1] + wc_f * tag_arr[v2]
            eg = wa_f * edge_arr[v0] + wb_f * edge_arr[v1] + wc_f * edge_arr[v2]
            flat = ((iy + ymin) * size + (ix + xmin)).astype(np.int64)

            flat_list.append(flat)
            pts_list.append(pts)
            nrm_list.append(nn)
            tag_list.append(tg)
            edge_list.append(eg)

    if not flat_list:
        return None
    return (
        np.concatenate(flat_list),
        np.concatenate(pts_list),
        np.concatenate(nrm_list),
        np.concatenate(tag_list),
        np.concatenate(edge_list),
    )


def normals_opengl(height: np.ndarray, strength: float) -> np.ndarray:
    """Blender image buffers are bottom-row first; flip vertically around normal_map."""
    return field.normal_map(height[::-1], strength)[::-1]


def bake_pbr_material(mesh_obj: bpy.types.Object, slot: int, surface: str, size: int = 1024,
                      normal_strength: float = 2.4, emit_strength: float = 0.0,
                      use_metallic_map: bool = False) -> bpy.types.Material:
    data = rasterize_slot(mesh_obj, slot, size)
    assert data is not None, f'No UV texels rasterized for {surface}'
    flat, points, nrm, tg, eg = data

    sampled = sample_surface(surface, points, nrm, tg, eg)

    albedo = np.zeros((size * size, 3), dtype=np.float32)
    height = np.zeros(size * size, dtype=np.float32)
    rough = np.zeros(size * size, dtype=np.float32)
    metal = np.zeros(size * size, dtype=np.float32)
    emit = np.zeros((size * size, 3), dtype=np.float32)
    covered = np.zeros(size * size, dtype=bool)

    albedo[flat] = np.clip(sampled['albedo'], 0.0, 1.0)
    height[flat] = np.clip(sampled['height'], 0.0, 1.0)
    rough[flat] = np.clip(sampled['roughness'], 0.0, 1.0)
    metal[flat] = np.clip(sampled['metallic'], 0.0, 1.0)
    emit[flat] = np.clip(sampled['emission'], 0.0, 1.0)
    covered[flat] = True

    albedo = forest.dilate(albedo.reshape(size, size, 3), covered.reshape(size, size).copy(), 12)
    height = forest.dilate(height.reshape(size, size, 1), covered.reshape(size, size).copy(), 12)[..., 0]
    rough = forest.dilate(rough.reshape(size, size, 1), covered.reshape(size, size).copy(), 12)[..., 0]
    if use_metallic_map:
        metal = forest.dilate(metal.reshape(size, size, 1), covered.reshape(size, size).copy(), 12)[..., 0]
    emissive_any = emit_strength > 0.0 and float(np.max(emit)) > 0.004
    if emissive_any:
        emit = forest.dilate(emit.reshape(size, size, 3), covered.reshape(size, size).copy(), 12)

    nmap = normals_opengl(height, normal_strength)

    mat_name = NAME + '_' + surface.title()
    prefix = f'{mat_name}_{MOB}'
    tex_albedo = forest.new_image(prefix + '_albedo', size, albedo, False, WORK)
    tex_normal = forest.new_image(prefix + '_normal', size, np.clip(nmap, 0.0, 1.0), True, WORK)
    if use_metallic_map:
        mr = np.ones((size, size, 3), dtype=np.float32)
        mr[..., 1] = rough
        mr[..., 2] = metal
        tex_mr = forest.new_image(prefix + '_mr', size, mr, True, WORK)
        tex_rough = None
    else:
        tex_mr = None
        tex_rough = forest.new_image(prefix + '_roughness', size, rough, True, WORK)
    tex_emit = forest.new_image(prefix + '_emissive', size, emit, False, WORK) if emissive_any else None

    mat = mesh_obj.data.materials[slot]
    mat.name = mat_name
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    for node in list(nodes):
        if node.type != 'OUTPUT_MATERIAL':
            nodes.remove(node)
    output = nodes.get('Material Output') or nodes.new('ShaderNodeOutputMaterial')
    bsdf = nodes.new('ShaderNodeBsdfPrincipled')
    bsdf.location = (-240, 0)
    bsdf.inputs['Metallic'].default_value = 0.0
    bsdf.inputs['Specular IOR Level'].default_value = 0.50 if surface != 'hide' else 0.30
    links.new(bsdf.outputs['BSDF'], output.inputs['Surface'])

    n_col = nodes.new('ShaderNodeTexImage')
    n_col.image = tex_albedo
    n_col.location = (-900, 260)
    links.new(n_col.outputs['Color'], bsdf.inputs['Base Color'])

    n_nrm = nodes.new('ShaderNodeTexImage')
    n_nrm.image = tex_normal
    n_nrm.image.colorspace_settings.name = 'Non-Color'
    n_nrm.location = (-900, -180)
    n_nrm_map = nodes.new('ShaderNodeNormalMap')
    n_nrm_map.location = (-600, -180)
    n_nrm_map.inputs['Strength'].default_value = 1.0
    links.new(n_nrm.outputs['Color'], n_nrm_map.inputs['Color'])
    links.new(n_nrm_map.outputs['Normal'], bsdf.inputs['Normal'])

    if tex_mr is not None:
        n_mr = nodes.new('ShaderNodeTexImage')
        n_mr.image = tex_mr
        n_mr.image.colorspace_settings.name = 'Non-Color'
        n_mr.location = (-900, -520)
        n_sep = nodes.new('ShaderNodeSeparateColor')
        n_sep.location = (-600, -520)
        links.new(n_mr.outputs['Color'], n_sep.inputs['Color'])
        links.new(n_sep.outputs['Green'], bsdf.inputs['Roughness'])
        links.new(n_sep.outputs['Blue'], bsdf.inputs['Metallic'])
    else:
        n_rgh = nodes.new('ShaderNodeTexImage')
        n_rgh.image = tex_rough
        n_rgh.image.colorspace_settings.name = 'Non-Color'
        n_rgh.location = (-900, -480)
        links.new(n_rgh.outputs['Color'], bsdf.inputs['Roughness'])

    if tex_emit is not None:
        n_em = nodes.new('ShaderNodeTexImage')
        n_em.image = tex_emit
        n_em.location = (-900, 20)
        links.new(n_em.outputs['Color'], bsdf.inputs['Emission Color'])
        bsdf.inputs['Emission Strength'].default_value = emit_strength

    print(f'GLACIER_BAKE {surface:5s} texels={flat.size} covered={int(np.count_nonzero(covered))} size={size}')
    return mat


def texture(mesh: bpy.types.Object):
    forest.unwrap_per_material(mesh)
    specs = [
        (0, 'hide',  2.8, 0.0, False),
        (1, 'armor', 2.6, 1.5, True),
        (2, 'horn',  2.4, 2.2, True),
    ]
    for slot, surface, n_str, e_str, use_met in specs:
        mat = bake_pbr_material(mesh, slot, surface, size=1024, normal_strength=n_str,
                                emit_strength=e_str, use_metallic_map=use_met)
        mesh.data.materials[slot] = mat

    # Remove temporary point attributes before GLB export.
    for attr_name in ('surface_tag', 'edge_mask'):
        if attr_name in mesh.data.attributes:
            mesh.data.attributes.remove(mesh.data.attributes[attr_name])


# ---------------------------------------------------------------------------
# 60 Hz Animations & Fixed-Length 3-Link Zero-Skate Leg IK


def motion(key: str, t: float) -> dict:
    """Sagittal and lateral poses. Neck & head pitch angles are world-absolute in the strike plane."""
    dur = clip_actual_duration(key)
    p = (t / dur) % 1.0
    beat = tau * p

    def curve(*points):
        return wolf.keyed(t, points)

    y = z = pitch = neck = head = tail = yaw = jaw = roll = twist = 0.0
    ear = sin(beat)

    if key == 'idle':
        # Heavy snorting stance, massive frost-plated head tossing with impatient power, chest heaving.
        z = 0.013 * sin(beat)
        pitch = 0.016 * sin(beat - 0.15)
        snort = curve((0.0, 0.0), (0.65, 0.0), (0.85, 0.16), (1.05, -0.09), (1.28, 0.03), (2.6, 0.0))
        neck = 0.042 * sin(beat - 0.25) + 0.55 * snort
        head = 0.055 * sin(beat + 0.25) + snort
        yaw = curve((0.0, 0.0), (0.52, 0.15), (1.08, 0.10), (1.75, -0.14), (2.25, -0.05), (2.6, 0.0))
        twist = -0.35 * yaw
        ear += 1.8 * curve((0.82, 0.0), (0.96, 1.0), (1.16, 0.0))
        tail = 0.24 * sin(2.0 * beat)
        jaw = 0.035 * (1.0 - cos(2.0 * beat)) + 0.05 * max(0.0, snort)

    elif key == 'walk':
        # Heavy armored stalk: deliberate chest heave, prowling lowered horned skull.
        z = -0.022 + 0.036 * cos(2.0 * beat + 0.45)
        pitch = -0.022 * cos(2.0 * beat - 0.35)
        neck = -0.18 - 0.048 * cos(2.0 * beat)
        head = -0.24 - 0.045 * sin(2.0 * beat)
        yaw = -0.055 * sin(beat)
        twist = 0.040 * sin(beat)
        tail = 0.32 * sin(beat - 0.40)

    elif key == 'run':
        # HEAD-LOWERED ICE SLIDE-CHARGE:
        # Neck & frost-plated horned brow drop brutally low like a glacial snowplow battering-ram;
        # hind legs drive hard while forelegs rake low across the ice!
        z = -0.048 - 0.056 * cos(beat - 1.24)
        pitch = -0.088 + 0.092 * cos(beat - 1.15)
        neck = -0.74 + 0.045 * sin(beat - 0.45)
        head = -1.24 + 0.055 * sin(beat - 1.10)
        tail = 0.11 * sin(beat)
        ear = -2.4

    elif key == 'attack':
        # COMMIT WINDUP & HORN-BATTERING SMASH (1.65 s, impact at 0.85 s / frame 51):
        # 0.00..0.65 s: scrapes front hoof violently on the ice, rears slightly then lowers brow dead level.
        # 0.65..0.85 s: coils back, then EXPLODES straight forward into devastating horn ram at 0.85 s!
        # 0.85..1.65 s: violent upward horn follow-through & heavy armored recoil recovery.
        y = curve(
            (0.00,  0.000),
            (0.28, -0.085),
            (0.66, -0.205),
            (0.85,  0.235),  # MAX IMPACT DRIVE AT 0.85 s (frame 51)
            (1.04,  0.075),
            (1.38, -0.020),
            (1.65,  0.000),
        )
        z = curve(
            (0.00,  0.000),
            (0.22,  0.032),
            (0.65, -0.140),
            (0.85, -0.055),
            (1.00, -0.082),
            (1.38,  0.015),
            (1.65,  0.000),
        )
        pitch = curve(
            (0.00,  0.000),
            (0.20,  0.072),
            (0.55, -0.135),
            (0.72, -0.105),
            (0.85, -0.068),
            (1.02, -0.118),
            (1.40,  0.025),
            (1.65,  0.000),
        )
        neck = curve(
            (0.00,  0.000),
            (0.18,  0.140),
            (0.56, -0.640),
            (0.72, -0.740),  # brow dead level sighting down horns
            (0.85, -0.620),  # violent horn impact
            (0.98, -0.340),  # upward gore toss follow-through
            (1.38,  0.050),
            (1.65,  0.000),
        )
        head = curve(
            (0.00,  0.000),
            (0.18,  0.195),
            (0.56, -1.040),
            (0.72, -1.280),  # forward-swept glacier blades pointed dead straight!
            (0.85, -1.220),  # crushing horn ram impact!
            (0.98, -0.640),  # brutal upward toss!
            (1.36,  0.120),
            (1.65,  0.000),
        )
        jaw = curve((0.0, 0.0), (0.60, 0.0), (0.82, 0.14), (1.02, 0.08), (1.65, 0.0))
        ear = head * 1.9
        tail = curve((0.0, 0.0), (0.64, 0.34), (0.90, -0.32), (1.65, 0.0))

    elif key == 'hit':
        # Heavy armored recoil stagger.
        kick = curve((0.0, 0.0), (0.11, 1.0), (0.31, -0.22), (dur, 0.0))
        y = -0.135 * kick
        z = -0.085 * kick
        pitch = 0.095 * kick
        neck = 0.155 * kick
        head = 0.355 * kick
        yaw = -0.265 * kick
        twist = 0.245 * kick
        jaw = 0.13 * max(0.0, kick)
        ear = -2.2 * kick

    elif key == 'death':
        # Collapses heavily onto its flank onto the ice (1.15 s).
        z = curve((0.0, 0.0), (0.18, -0.145), (0.52, -0.650), (0.88, -0.715), (1.02, -0.675), (1.15, -0.695))
        y = curve((0.0, 0.0), (0.32, -0.180), (0.82, -0.055), (1.15, -0.065))
        pitch = curve((0.0, 0.0), (0.30, -0.115), (0.65, 0.052), (0.90, 0.0), (1.15, -0.015))
        roll = curve((0.0, 0.0), (0.20, 0.095), (0.46, 0.640), (0.84, 1.565), (0.96, 1.445), (1.15, 1.525))
        neck = curve((0.0, 0.0), (0.16, 0.105), (0.52, -0.390), (0.84, -0.090), (1.15, -0.165))
        head = curve((0.0, 0.0), (0.22, 0.210), (0.46, -0.550), (0.86, -0.195), (1.15, -0.265))
        twist = -0.84 * roll
        yaw = -0.16 * roll
        jaw = 0.095 * wolf.smoothstep(0.18, 0.48, t)

    return dict(
        pelvis_offset=Vector((-0.30 * roll if key == 'death' else 0.0, y, z)),
        pelvis_pitch=pitch * 0.66,
        spine1_pitch=0.41 * pitch,
        spine2_pitch=0.23 * pitch,
        chest_pitch=-0.30 * pitch,
        pelvis_roll=roll,
        neck1_pitch=(neck - pitch) * 0.55,
        neck2_pitch=(neck - pitch) * 0.45,
        head_pitch=head - neck,
        head_yaw=yaw,
        head_roll=twist,
        jaw_open=jaw,
        ear_l_roll=0.09 * ear,
        ear_r_roll=-0.075 * ear,
        tail1_pitch=-0.34 if key == 'run' else 0.055 * ear,
        tail2_pitch=0.072 * ear,
        tail3_pitch=0.064 * ear,
        tail4_pitch=0.048 * ear,
        tail1_yaw=tail,
        tail2_yaw=0.40 * tail,
        tail3_yaw=0.30 * tail,
        tail4_yaw=0.20 * tail,
    )


def hoof_target(chain: str, key: str, t: float):
    goal = wolf.PAW_REST[chain].copy()
    fore = chain.startswith('fore')
    roll = curl = slide = 0.0
    contact = True
    if key in GAITS:
        gait = GAITS[key]
        dur = clip_actual_duration(key)
        duty = gait['duty']
        stride = gait['stride']
        q = (t / dur - gait['contact_offsets'][chain]) % 1.0
        run = key == 'run'
        advance = stride * (duty * 0.5 - q)
        if q > duty:
            contact = False
            f = (q - duty) / (1.0 - duty)
            arc = sin(pi * f)
            advance += stride * f * f * (3.0 - 2.0 * f)
            if run:
                advance -= 0.138 * sin(4.0 * pi * f) * arc
            # In Run (Ice Slide-Charge), forelegs rake brutally low over the ice while hind legs drive hard!
            clearance = (0.25 if fore else 0.35) if run else 0.175
            goal.z += clearance * (arc ** 1.15) * (1.0 + 0.14 * sin(tau * f))
            roll = (-0.78 if fore else -0.94) * arc * (1.0 + 0.38 * sin(tau * f)) if run else -0.55 * arc
            curl = (0.85 if fore else 1.00) * arc * (1.0 + 0.36 * sin(tau * f))
        goal.y += advance + (0.055 if fore else -0.015)
        if fore:
            slide = advance * 0.48
    elif key == 'attack' and chain == 'fore_l':
        # Violently scrapes front hoof twice/deeply across the ice during 0.0..0.65 s commit windup!
        q = wolf.smoothstep(0.14, 0.64, t)
        if 0.0 < q < 1.0:
            contact = False
            # Powerful single-and-a-half tearing ice scrape.
            scrape = sin(tau * q)
            lift = sin(pi * q) ** 1.6
            goal.y += 0.165 * scrape
            goal.z += 0.155 * lift
            roll = -0.46 * (sin(pi * q) ** 1.8)
            curl = 0.45 * lift
    elif key == 'attack' and chain == 'fore_r':
        # Brace & drive fore-right slightly forward with the massive 0.85 s horn lunge.
        q = wolf.smoothstep(0.68, 0.90, t) * (1.0 - wolf.smoothstep(1.15, 1.50, t))
        if 0.0 < q < 1.0:
            lift = sin(pi * wolf.smoothstep(0.68, 0.86, t))
            goal.y += 0.11 * q
            goal.z += 0.06 * lift
            contact = lift < 0.01
    return goal, roll, curl, slide, contact


def solve_leg_ik(rig: bpy.types.Object, chain: str, goal: Vector, roll: float, curl: float, parent: float):
    """Fixed-length three-link leg IK ensuring zero hoof skate during stance."""
    names = wolf.LEG_CHAINS[chain]
    upper, lower, cannon, pastern, toes = [rig.pose.bones[n] for n in names]
    a, b, c = [pb.bone.length for pb in (upper, lower, cannon)]
    hip = upper.matrix.translation
    delta = goal - hip
    ray = atan2(delta.y, -delta.z)
    d = max(1e-5, delta.length)
    fore = chain.startswith('fore')
    bend = (-0.16 - 0.90 * curl) if fore else (0.39 - 0.78 * curl)
    limit = acos(min(1.0, max(-1.0, (d * d + c * c - (a + b - 0.005) ** 2) / (2.0 * d * c))))
    bend = min(limit, max(-limit, bend))
    phi = ray + bend
    end = delta - Vector((0.0, c * sin(phi), -c * cos(phi)))
    dist = min(a + b - 0.002, max(1e-5, end.length))
    knee = acos(min(1.0, max(-1.0, (dist * dist - a * a - b * b) / (2.0 * a * b)))) * (1.0 if fore else -1.0)
    first = atan2(end.y, -end.z) - atan2(b * sin(knee), a + b * cos(knee))
    for pb, angle in zip((upper, lower, cannon), (first, first + knee, phi)):
        rotation = angle - wolf.rest_angle(pb.name)
        wolf.set_axis_rotation(pb, rotation - parent)
        parent = rotation
    wolf.set_axis_rotation(pastern, roll - parent)
    wolf.set_axis_rotation(toes, -0.16 * curl)


def pose(rig: bpy.types.Object, mesh: bpy.types.Object, key: str, t: float) -> float:
    wolf.reset_pose(rig)
    values = motion(key, t)
    pitch = wolf.apply_torso(rig, values)
    goals = {chain: hoof_target(chain, key, t) for chain in wolf.LEG_CHAINS}
    for side, _ in SIDES:
        wolf.set_axis_rotation(rig.pose.bones['scapula_' + side], goals['fore_' + side][3])
    bpy.context.view_layer.update()

    if key == 'death':
        for chain, names in wolf.LEG_CHAINS.items():
            s = 1 if chain.endswith('_l') else -1
            fold = wolf.smoothstep(0.0, 0.36 + 0.055 * s, t)
            angles = (-0.56, 0.72, -1.58, 0.14, -0.18) if chain.startswith('fore') else (0.68, -0.94, 0.34, -0.30, 0.025)
            for i, (name, angle) in enumerate(zip(names, angles)):
                wolf.set_axis_rotation(rig.pose.bones[name], fold * (angle + s * 0.15 / (i + 1)))
        bpy.context.view_layer.update()
        # Enforce strict ice clearance (min_z >= 0.005 m) on every frame of Death!
        for _ in range(2):
            min_z = wolf.mesh_min_z(mesh)
            if min_z >= 0.0055:
                break
            shift = 0.0065 - min_z
            values['pelvis_offset'] = values['pelvis_offset'] + Vector((0.0, 0.0, shift))
            wolf.set_pelvis_offset(rig, values['pelvis_offset'])
            bpy.context.view_layer.update()
        return 0.0

    for chain, (goal, roll, curl, slide, contact) in goals.items():
        parent = pitch + slide if chain.startswith('fore') else values['pelvis_pitch']
        solve_leg_ik(rig, chain, goal, roll, curl, parent)
        if key == 'run' and not contact:
            fore = chain.startswith('fore')
            direction = -1.0 if chain.endswith('_l') else 1.0
            reach = goal.y - wolf.PAW_REST[chain].y
            gather = wolf.smoothstep(0.02, 0.34, -reach if fore else reach)
            angle = direction * (0.28 if fore else -0.11) * curl * gather
            upper = rig.pose.bones[wolf.LEG_CHAINS[chain][0]]
            rest = upper.bone.matrix_local.to_quaternion()
            forward = Quaternion((1.0, 0.0, 0.0), -parent) @ Vector((0.0, 1.0, 0.0))
            upper.rotation_quaternion = Quaternion(rest.inverted() @ forward, angle) @ upper.rotation_quaternion
    bpy.context.view_layer.update()

    return max(
        ((rig.pose.bones[wolf.LEG_CHAINS[chain][3]].head - g[0]).length for chain, g in goals.items() if g[4]),
        default=0.0,
    )


def actions(rig: bpy.types.Object, mesh: bpy.types.Object):
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    clips = []
    errors = {}
    for key in DURATIONS:
        frames = clip_frame_count(key)
        clip = bpy.data.actions.new(NAME + '_' + key.title())
        clip.use_fake_user = True
        rig.animation_data.action = clip
        error = 0.0
        for frame in range(frames + 1):
            error = max(error, pose(rig, mesh, key, frame / FPS))
            for pb in rig.pose.bones:
                pb.keyframe_insert('rotation_quaternion', frame=frame)
                if pb.name == 'pelvis':
                    pb.keyframe_insert('location', frame=frame)
        # Blender 5.1 slotted actions: linear interpolation preserves exact 60 Hz samples.
        for layer in clip.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for curve in bag.fcurves:
                        for point in curve.keyframe_points:
                            point.interpolation = 'LINEAR'
        clip.use_frame_range = True
        clip.frame_end = frames
        clips.append(clip)
        errors[key] = round(error, 6)
        print(f'GLACIER_CLIP {clip.name:20s} frames={frames:3d} dur={frames / FPS:.4f}s stance_err={error:.6f}')
    return clips, errors


# ---------------------------------------------------------------------------
# Animated Bounds Measurement, Strict Assertions & JSON Manifest


def compute_animated_bounds(rig: bpy.types.Object, mesh: bpy.types.Object, clips: list[bpy.types.Action]):
    """Measure full 60 Hz deformed bounds across every clip in glTF Y-up space [x, z, -y]."""
    scene = bpy.context.scene
    anim_lo = np.full(3, np.inf, dtype=np.float64)
    anim_hi = np.full(3, -np.inf, dtype=np.float64)
    clip_bounds = {}
    death_min_z = np.inf
    scratch = np.empty(len(mesh.data.vertices) * 3, dtype=np.float32)

    for clip in clips:
        key = clip.name.removeprefix(NAME + '_').lower()
        rig.animation_data.action = clip
        if clip.slots:
            rig.animation_data.action_slot = clip.slots[0]
        c_lo = np.full(3, np.inf, dtype=np.float64)
        c_hi = np.full(3, -np.inf, dtype=np.float64)
        for frame in range(int(round(clip.frame_end)) + 1):
            scene.frame_set(frame)
            deps = bpy.context.evaluated_depsgraph_get()
            ev = mesh.evaluated_get(deps)
            ev.data.vertices.foreach_get('co', scratch)
            pts = scratch.reshape(-1, 3)
            c_lo = np.minimum(c_lo, pts.min(axis=0))
            c_hi = np.maximum(c_hi, pts.max(axis=0))
            if key == 'death':
                death_min_z = min(death_min_z, float(pts[:, 2].min()))
        anim_lo = np.minimum(anim_lo, c_lo)
        anim_hi = np.maximum(anim_hi, c_hi)
        clip_bounds[key] = {
            'min': [float(c_lo[0]), float(c_lo[2]), float(-c_hi[1])],
            'max': [float(c_hi[0]), float(c_hi[2]), float(-c_lo[1])],
        }

    rig.animation_data.action = None
    wolf.reset_pose(rig)
    animated_bounds_m = {
        'min': [float(anim_lo[0]), float(anim_lo[2]), float(-anim_hi[1])],
        'max': [float(anim_hi[0]), float(anim_hi[2]), float(-anim_lo[1])],
    }
    return animated_bounds_m, clip_bounds, float(death_min_z)


def measure(rig: bpy.types.Object, mesh: bpy.types.Object, clips: list[bpy.types.Action],
            errors: dict, shoulder: float):
    animated_bounds_m, clip_bounds_m, death_min_z = compute_animated_bounds(rig, mesh, clips)
    glb, raw = wolf.glb_document(OUT)
    access = glb['accessors']
    nodes = glb['nodes']
    joints = glb['skins'][0]['joints']
    names = [nodes[i]['name'] for i in joints]
    root = joints[names.index('root')]
    prim = glb['meshes'][0]['primitives']
    positions = [access[p['attributes']['POSITION']] for p in prim]
    lo = np.min([a['min'] for a in positions], axis=0)
    hi = np.max([a['max'] for a in positions], axis=0)

    # Structural & dimension assertions.
    assert len(glb['meshes']) == 1 and len(glb['skins']) == 1, 'Expected 1 skinned mesh'
    assert len(names) == 37, f'Expected 37 bones, got {len(names)}'
    width = hi[0] - lo[0]
    height = hi[1]
    length = hi[2] - lo[2]
    assert 1.20 < width < 1.80, f'Unexpected width {width:.3f} m'
    assert 1.85 < height < 2.15, f'Unexpected crown height {height:.3f} m'
    assert abs(lo[1]) < 0.01, f'Ground clearance off: min_y={lo[1]:.5f} m'
    assert animated_bounds_m['min'][1] >= 0.0, (
        f'Animated mesh dips below floor: min_y={animated_bounds_m["min"][1]:.5f} m'
    )
    assert death_min_z >= 0.005, f'Death clip dips below ice: min_z={death_min_z:.5f} m'
    assert all('bufferView' in im for im in glb['images']) and len(glb['images']) >= 9, (
        f'Expected >= 9 embedded PBR images, got {len(glb["images"])}'
    )
    mat_by_name = {m['name']: m for m in glb['materials']}
    for req_mat in ('GlacierRam_Hide', 'GlacierRam_Armor', 'GlacierRam_Horn', 'GlacierRam_EyeGlow'):
        assert req_mat in mat_by_name, f'Missing required material {req_mat}'
    for pbr_mat in ('GlacierRam_Hide', 'GlacierRam_Armor', 'GlacierRam_Horn'):
        m = mat_by_name[pbr_mat]
        assert 'normalTexture' in m, f'{pbr_mat} missing normalTexture'
        assert 'baseColorTexture' in m['pbrMetallicRoughness'], f'{pbr_mat} missing baseColorTexture'
        assert 'metallicRoughnessTexture' in m['pbrMetallicRoughness'], f'{pbr_mat} missing metallicRoughnessTexture'
    for em_mat in ('GlacierRam_Armor', 'GlacierRam_Horn'):
        assert 'emissiveTexture' in mat_by_name[em_mat], f'{em_mat} missing emissiveTexture'
    assert all('WEIGHTS_0' in p['attributes'] and 'TEXCOORD_0' in p['attributes'] for p in prim)

    # Verify zero root translation drift and seamless loop closures in binary animation buffers.
    binary = 28 + struct.unpack_from('<I', raw, 12)[0]

    def samples(idx):
        a = access[idx]
        view = glb['bufferViews'][a['bufferView']]
        start = binary + view.get('byteOffset', 0) + a.get('byteOffset', 0)
        cols = {'VEC3': 3, 'VEC4': 4}[a['type']]
        return np.frombuffer(raw, '<f4', a['count'] * cols, start).reshape(-1, cols)

    channels = 0
    drift = 0.0
    durations = {}
    for clip in glb['animations']:
        durations[clip['name']] = max(access[s['input']]['max'][0] for s in clip['samplers'])
        for ch in clip['channels']:
            target = ch['target']
            values = samples(clip['samplers'][ch['sampler']]['output'])
            if target['node'] == root:
                channels += int(target['path'] == 'translation')
                drift = max(drift, float(np.ptp(values, axis=0).max()))
            if clip['name'].endswith(('_Run', '_Walk', '_Idle')):
                assert np.allclose(values[0], values[-1], atol=0.0001), (
                    f'Loop seam mismatch in {clip["name"]} node {target["node"]} {target["path"]}'
                )

    assert drift < 1e-5, f'Root translation drift too high: {drift}'
    assert len(durations) == 6, f'Expected 6 clips, got {len(durations)}'
    assert all(e < 0.002 for e in errors.values()), f'Stance target error too high: {errors}'

    clip_meta = {}
    for key, target_dur in DURATIONS.items():
        cname = NAME + '_' + key.title()
        actual_dur = durations[cname]
        assert abs(actual_dur - clip_actual_duration(key)) < 0.001, (
            f'{cname} duration {actual_dur} != quantized {clip_actual_duration(key)}'
        )
        assert abs(actual_dur - target_dur) < 0.005, (
            f'{cname} duration {actual_dur} deviates from target {target_dur}'
        )
        entry = dict(name=cname, duration=actual_dur, loop=key in ('idle', 'walk', 'run'))
        if key in GAITS:
            entry.update(GAITS[key], speed=round(GAITS[key]['stride'] / actual_dur, 3))
        if key == 'attack':
            entry.update(impact=IMPACT_TIME, impact_frame=IMPACT_FRAME)
        if key == 'death':
            entry.update(min_z_m=round(death_min_z, 5))
        clip_meta[key] = entry

    data = dict(
        asset=OUT.name,
        mob=MOB,
        display='Glacier ram',
        skeleton=NAME + 'Armature/Skeleton3D',
        bone_names=names,
        bone_count=len(names),
        unit='metres',
        forward=[0, 0, -1],
        up=[0, 1, 0],
        rest_bounds_min=lo.tolist(),
        rest_bounds_max=hi.tolist(),
        animated_bounds_m=animated_bounds_m,
        clip_bounds_m=clip_bounds_m,
        shoulder_height=round(shoulder, 4),
        head_rest=[0.0, 1.38, -1.02],
        head_radius=0.36,
        head_half=0.18,
        aim_height=1.05,
        mesh_triangles=sum(access[p['indices']]['count'] // 3 for p in prim),
        mesh_vertices=sum(p['count'] for p in positions),
        materials=[m['name'] for m in glb['materials']],
        embedded_images=len(glb['images']),
        atlas_size=1024,
        clips=clip_meta,
        animations=durations,
        authoring_fps=FPS,
        root_translation_channels=channels,
        root_translation_drift=drift,
        max_stance_target_error_m=errors,
        death_min_z_m=round(death_min_z, 5),
        seed=SEED,
        blender=bpy.app.version_string,
        source=(
            'Original Glacier-Ram mesh, frost-plated barding, forward-swept glacier horns, '
            'shaggy frosted obsidian fleece, PBR fields and 60 Hz motion; repository wolf '
            'joint hierarchy and pose helpers, forest mesh and surface helpers. No external inputs.'
        ),
        license='CC BY-NC-SA 4.0 (LICENSE.md section 3)',
        sha256=hashlib.sha256(raw).hexdigest(),
        reproducer='blender --background --python-exit-code 1 --python tools/prepare_glacier_ram.py',
    )
    OUT.with_suffix('.json').write_text(json.dumps(data, indent=2) + '\n', encoding='utf8')
    print(
        f'GLACIER_DONE {NAME}: tris={data["mesh_triangles"]} verts={data["mesh_vertices"]} '
        f'size=({width:.3f}, {height:.3f}, {length:.3f})m images={data["embedded_images"]} '
        f'drift={drift:.2e} death_min_z={death_min_z:.4f}m'
    )


# ---------------------------------------------------------------------------
# Pale Gorge Studio Preview Renders (Post-Export, Never Embedded in GLB)


def add_area_light(name: str, loc, target, color, energy: float, size: float):
    ldata = bpy.data.lights.new(name, type='AREA')
    ldata.energy = energy
    ldata.color = color
    ldata.size = size
    light = bpy.data.objects.new(name, ldata)
    bpy.context.collection.objects.link(light)
    light.location = Vector(loc)
    light.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    return light


def render_previews(rig: bpy.types.Object, clips: list[bpy.types.Action]):
    """Render Cycles studio previews over a bright Pale Gorge snow/ice plane to verify contrast & polish."""
    CAPTURES.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.engine = 'CYCLES'
    scene.cycles.device = 'CPU'
    scene.cycles.samples = 28
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = 'PNG'
    scene.render.film_transparent = False
    scene.view_settings.view_transform = 'AgX'
    try:
        scene.view_settings.look = 'AgX - Medium High Contrast'
    except Exception:
        pass

    # Bright cold Pale Gorge sky backdrop so we test contrast against pale snow-blue!
    world = bpy.data.worlds.new('PaleGorgePreview')
    bg = world.node_tree.nodes['Background']
    bg.inputs['Color'].default_value = (0.58, 0.72, 0.86, 1.0)
    bg.inputs['Strength'].default_value = 0.85
    scene.world = world

    # Pale Gorge snow/glacial ice arena floor.
    bpy.ops.mesh.primitive_plane_add(size=40.0, location=(0.0, 0.0, 0.0))
    floor = bpy.context.object
    floor.name = 'PaleGorgeFloor'
    fmat = bpy.data.materials.new('PaleGorgeIceFloor')
    fbsdf = fmat.node_tree.nodes['Principled BSDF']
    fbsdf.inputs['Base Color'].default_value = (0.76, 0.86, 0.94, 1.0)
    fbsdf.inputs['Roughness'].default_value = 0.34
    floor.data.materials.append(fmat)

    center = Vector((0.0, 0.25, 0.98))
    add_area_light('KeySun', (3.2, 4.4, 4.8), center, (1.0, 0.97, 0.94), 950.0, 2.8)
    add_area_light('ColdFill', (-4.0, 2.2, 2.6), center, (0.70, 0.86, 1.0), 420.0, 3.2)
    add_area_light('RimIce', (-1.8, -4.6, 3.4), center, (0.75, 0.92, 1.0), 680.0, 2.4)

    cam_data = bpy.data.cameras.new('PreviewCam')
    cam_data.lens = 45.0
    cam = bpy.data.objects.new('PreviewCam', cam_data)
    bpy.context.collection.objects.link(cam)
    scene.camera = cam

    by_key = {c.name.removeprefix(NAME + '_').lower(): c for c in clips}
    shots = [
        ('01_idle_front.png',          'idle',   0.00, ( 0.00,  5.15, 1.25), (0.00, 0.35, 1.02), 46.0),
        ('02_idle_threeq.png',         'idle',   0.00, ( 3.65,  3.75, 1.72), (0.00, 0.22, 1.02), 46.0),
        ('03_idle_side.png',           'idle',   0.00, ( 5.35,  0.22, 1.18), (0.00, 0.26, 1.00), 48.0),
        ('04_run_charge_threeq.png',   'run',    0.10, ( 3.55,  3.80, 1.52), (0.00, 0.25, 0.94), 46.0),
        ('05_run_charge_side.png',     'run',    0.10, ( 5.30,  0.25, 1.08), (0.00, 0.25, 0.94), 48.0),
        ('06_attack_windup_threeq.png','attack', 0.42, ( 3.55,  3.75, 1.58), (0.00, 0.22, 0.96), 46.0),
        ('07_attack_impact_threeq.png','attack', 0.85, ( 3.65,  3.90, 1.58), (0.00, 0.34, 0.96), 46.0),
        ('08_death_threeq.png',        'death',  1.15, ( 3.35,  3.20, 1.92), (-0.28, 0.12, 0.48), 46.0),
        ('09_head_closeup.png',        'idle',   0.00, ( 1.48,  2.95, 1.58), (0.00, 1.15, 1.40), 54.0),
    ]
    for filename, key, t_sec, loc, tgt, lens in shots:
        clip = by_key[key]
        rig.animation_data.action = clip
        if clip.slots:
            rig.animation_data.action_slot = clip.slots[0]
        frame = min(int(round(clip.frame_end)), max(0, int(round(t_sec * FPS))))
        scene.frame_set(frame)
        cam_data.lens = lens
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = str(CAPTURES / filename)
        bpy.ops.render.render(write_still=True)

    print('GLACIER_CAPTURES', CAPTURES)


def main():
    WORK.mkdir(exist_ok=True, parents=True)
    OUT.parent.mkdir(exist_ok=True, parents=True)
    wolf.reset_scene()
    rig = skeleton()
    mesh, shoulder = geometry()
    for v in mesh.data.vertices:
        assert 1 <= len(v.groups) <= 4 and abs(sum(g.weight for g in v.groups) - 1.0) < 0.0002, (
            f'Invalid skin weights on vertex {v.index}: {[(g.group, g.weight) for g in v.groups]}'
        )
    texture(mesh)
    forest.skin_to_rig(mesh, rig)
    clips, errors = actions(rig, mesh)
    wolf.setup_nla_and_export(rig, clips, OUT)
    measure(rig, mesh, clips, errors, shoulder)
    render_previews(rig, clips)


if __name__ == '__main__':
    main()
