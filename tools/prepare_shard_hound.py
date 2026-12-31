"""Author the Pale Gorge Shard-Hound and export a skinned, animated GLB.

Blender 5.1:
    "C:\\Program Files\\Blender Foundation\\Blender 5.1\\blender.exe" --background ^
        --python-exit-code 1 --python tools/prepare_shard_hound.py

Authoring coordinates: metres, +Y forward, +Z up, X left(+)/right(-).
glTF export uses Y-up (+Y Blender -> -Z Godot forward, +Z Blender -> +Y Godot up).
No external source assets or downloads. Runtime assets: CC BY-NC-SA 4.0.
"""
from __future__ import annotations

import hashlib
import json
import math
import struct
import sys
from math import acos, atan2, cos, pi, sin, tau
from pathlib import Path
from types import SimpleNamespace

import bpy
import numpy as np
from mathutils import Quaternion, Vector

TOOLS = Path(__file__).resolve().parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))

import forest_surface as field  # noqa: E402
import prepare_forest_mobs as forest  # noqa: E402
import prepare_wolf as wolf  # noqa: E402

MOB = "shard_hound"
NAME = "ShardHound"
ROOT = TOOLS.parent
OUT = ROOT / "assets/characters/frostbound/ironwood_shard_hound.glb"
WORK = ROOT / ".runtime/shard_hound"
CAPTURES = WORK / "captures"
SIDES = [("l", 1.0), ("r", -1.0)]
SEED = 84109
FPS = wolf.FPS  # 60 Hz

# Exact 60 Hz frame counts so cyclic clips close bit-identically (frame 0 == frame N).
CLIP_SPECS = {
    "idle": {"frames": 120, "loop": True},                        # 2.000 s
    "walk": {"frames": 33, "loop": True},                         # 0.550 s
    "run": {"frames": 20, "loop": True},                          # 0.3333 s (~0.34 s compact sprint)
    "attack": {"frames": 47, "loop": False, "impact_frame": 20},  # 0.7833 s, impact frame 20 (0.333 s)
    "hit": {"frames": 21, "loop": False},                         # 0.350 s
    "death": {"frames": 51, "loop": False},                       # 0.850 s
}
DURATIONS = {k: v["frames"] / FPS for k, v in CLIP_SPECS.items()}

GAITS = {
    "walk": {
        "stride": 1.45,
        "duty": 0.45,
        "contact_offsets": {"hind_l": 0.0, "fore_r": 0.04, "hind_r": 0.50, "fore_l": 0.54},
    },
    "run": {
        "stride": 3.20,
        "duty": 0.22,
        "contact_offsets": {"hind_l": 0.0, "hind_r": 0.12, "fore_l": 0.48, "fore_r": 0.60},
    },
}

# Populated during geometry build so the rest-space pigment field aligns exact
# frost-rime eruption collars around every crystal root and darkens eye orbits.
CRYSTAL_SOCKETS: list[tuple[float, float, float, float]] = []
EYE_CENTRES: list[tuple[float, float, float]] = []


# ---------------------------------------------------------------------------
# Skeleton (agile wolf hierarchy, lean muscular swarmer: ~0.88 m crest, ~1.48 m body)


def build_skeleton() -> bpy.types.Object:
    joints = wolf.JOINTS
    spine = [
        (0.0, -0.44, 0.65),   # pelvis head
        (0.0, -0.23, 0.64),   # spine_01 head
        (0.0, -0.02, 0.65),   # spine_02 head
        (0.0, 0.18, 0.67),    # chest head
        (0.0, 0.34, 0.70),    # neck_01 head
        (0.0, 0.47, 0.75),    # neck_02 head
        (0.0, 0.59, 0.785),   # head head
        (0.0, 0.87, 0.735),   # head tail (snout tip)
    ]
    for i, name in enumerate(("pelvis", "spine_01", "spine_02", "chest", "neck_01", "neck_02", "head")):
        joints[name] = (spine[i], spine[i + 1])

    # Deep hinge right under cheekbones so jaw opens cleanly from solid skull cheeks.
    joints["jaw"] = ((0.0, 0.625, 0.695), (0.0, 0.855, 0.678))

    tail = [
        (0.0, -0.54, 0.665),
        (0.0, -0.68, 0.635),
        (0.0, -0.82, 0.600),
        (0.0, -0.95, 0.595),
        (0.0, -1.07, 0.635),
    ]
    for i in range(4):
        joints[f"tail_0{i + 1}"] = (tail[i], tail[i + 1])

    for side, s in SIDES:
        joints[f"ear_{side}"] = ((s * 0.062, 0.590, 0.835), (s * 0.122, 0.505, 0.942))
        joints[f"scapula_{side}"] = ((s * 0.088, 0.175, 0.745), (s * 0.136, 0.275, 0.615))
        # Natural canine angulation in strict sagittal YZ planes -> exact 0.000000m IK!
        for group, x_leg, path in (
            (
                "fore",
                0.136,
                [
                    (0.275, 0.615),  # upper_fore head (shoulder)
                    (0.145, 0.350),  # lower_fore head (elbow — authentic canine setback!)
                    (0.270, 0.150),  # carpus head (strong wrist)
                    (0.320, 0.062),  # front_paw head (PAW_REST)
                    (0.372, 0.032),  # front_toes head (compact arched wolf paw!)
                    (0.422, 0.022),  # front_toes tail
                ],
            ),
            (
                "hind",
                0.132,
                [
                    (-0.415, 0.650),  # thigh head (hip)
                    (-0.245, 0.405),  # shin head (stifle)
                    (-0.455, 0.215),  # hock head (crisp canine hock)
                    (-0.375, 0.062),  # hind_paw head (PAW_REST)
                    (-0.322, 0.032),  # hind_toes head (compact arched wolf paw!)
                    (-0.272, 0.022),  # hind_toes tail
                ],
            ),
        ):
            chain = f"{group}_{side}"
            points = [(s * x_leg, y, z) for y, z in path]
            for i, bone in enumerate(wolf.LEG_CHAINS[chain]):
                joints[bone] = (points[i], points[i + 1])
            wolf.PAW_REST[chain] = Vector(points[3])

    rig = wolf.build_armature()
    rig.name = rig.data.name = f"{NAME}Armature"
    return rig


# ---------------------------------------------------------------------------
# Controlled Cage Builder


class Skin:
    """Indexed control cage whose weights live on the cage and survive subdivision."""

    def __init__(self) -> None:
        self.v: list[Vector] = []
        self.f: list[tuple[int, ...]] = []
        self.weights: list[dict[str, float]] = []

    def ring(self, points, weight) -> list[int]:
        start = len(self.v)
        for p in points:
            self.v.append(Vector(p))
            w = weight if isinstance(weight, dict) else {weight: 1.0}
            self.weights.append(dict(w))
        return list(range(start, len(self.v)))

    def join(self, a: list[int], b: list[int], omit=()) -> None:
        n = len(a)
        for i in range(n):
            if i not in omit:
                j = (i + 1) % n
                self.f.append((a[i], a[j], b[j], b[i]))

    def loft(self, rows, cap_start: bool = True, cap_end: bool = True) -> None:
        last = None
        for points, weight in rows:
            row = self.ring(points, weight)
            if last is None:
                if cap_start:
                    self.f.append(tuple(reversed(row)))
            else:
                self.join(last, row)
            last = row
        if cap_end and last is not None:
            self.f.append(tuple(last))

    def object(
        self,
        mat: bpy.types.Material,
        subdiv: bool = False,
        smooth_shade: bool = True,
        post_sculpt=None,
    ) -> bpy.types.Object:
        obj = forest.link_mesh(mat.name, self.v, self.f, mat)
        groups: dict[str, bpy.types.VertexGroup] = {}
        for i, weights in enumerate(self.weights):
            for name, value in weights.items():
                if name not in groups:
                    groups[name] = obj.vertex_groups.new(name=name)
                groups[name].add([i], float(value), "REPLACE")
        forest.set_active(obj)
        if subdiv:
            sub = obj.modifiers.new("Subsurf", "SUBSURF")
            sub.levels = 1
            sub.render_levels = 1
            bpy.ops.object.modifier_apply(modifier=sub.name)
            # Smooth weights across limb/torso junctions only, preserving crisp jaw/ear/tail splits.
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.mesh.select_mode(type="VERT")
            bpy.ops.mesh.select_all(action="DESELECT")
            bpy.ops.object.mode_set(mode="OBJECT")
            for v in obj.data.vertices:
                v.select = 0.28 < v.co.z < 0.79 and -0.54 < v.co.y < 0.56
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.object.vertex_group_smooth(group_select_mode="ALL", factor=0.62, repeat=6)
            bpy.ops.object.mode_set(mode="OBJECT")
            bpy.ops.object.vertex_group_limit_total(limit=4)
            bpy.ops.object.vertex_group_normalize_all(lock_active=False)
        if post_sculpt is not None:
            post_sculpt(obj)
        for poly in obj.data.polygons:
            poly.use_smooth = smooth_shade
        obj.data.update()
        return obj


def blend(a: str, b: str, t: float) -> dict[str, float]:
    return {a: 1.0 - t, b: t}


def oval(c, u, v, n: int = 8, exponent: float = 1.0) -> list[Vector]:
    def pwr(x: float) -> float:
        return (abs(x) ** exponent) * (-1.0 if x < 0.0 else 1.0)

    cv, uv, vv = Vector(c), Vector(u), Vector(v)
    return [cv + pwr(cos(k * tau / n)) * uv + pwr(sin(k * tau / n)) * vv for k in range(n)]


def hash01(val: float, salt: float = 0.0) -> float:
    x = math.sin(val * 127.1 + salt * 311.7) * 43758.5453123
    return x - math.floor(x)


# ---------------------------------------------------------------------------
# Ferocious Dark-Fantasy Obsidian Wolf Body (`ShardHound_Hide`)


def build_body(hide: Skin) -> None:
    """Muscular yet lean dark-fantasy wolf-fiend torso, deep chest, angular skull, 4 legs & tail."""
    hip, loin, rib, chest, neck, poll, head = (
        "pelvis",
        "spine_01",
        "spine_02",
        "chest",
        "neck_01",
        "neck_02",
        "head",
    )

    # Profile: (y_top, z_top, y_bot, z_bot, half_width, keel_top, flank_pinch, weight)
    # Deep V-shaped sighthound/wolf chest dropping to z=0.435, gaunt tucked waist,
    # muscular haunches & shoulders, thick predatory neck, broad angular wolf cranium,
    # deep connected jaw-hinge cheeks (NO gap behind jaw!), chiseled snarling wolf muzzle!
    profile = [
        (-0.585, 0.675, -0.575, 0.615, 0.048, 0.008, 0.00, hip),                      # 0 rump tip
        (-0.535, 0.715, -0.525, 0.560, 0.110, 0.014, 0.02, hip),                      # 1 muscular croup
        (-0.455, 0.732, -0.450, 0.538, 0.146, 0.018, 0.02, hip),                      # 2 hip socket start
        (-0.365, 0.728, -0.365, 0.542, 0.148, 0.018, 0.04, hip),                      # 3 hip mid
        (-0.275, 0.716, -0.275, 0.560, 0.124, 0.016, 0.10, blend(hip, loin, 0.45)),   # 4 hip socket end
        (-0.180, 0.714, -0.180, 0.572, 0.108, 0.016, 0.15, loin),                     # 5 gaunt starved waist
        (-0.075, 0.726, -0.080, 0.532, 0.128, 0.018, 0.09, blend(loin, rib, 0.55)),   # 6 rear ribs
        (0.040, 0.748, 0.035, 0.468, 0.162, 0.020, 0.04, rib),                        # 7 deep ribcage
        (0.145, 0.766, 0.140, 0.440, 0.178, 0.022, 0.02, blend(rib, chest, 0.55)),    # 8 fore socket start
        (0.245, 0.780, 0.245, 0.432, 0.184, 0.024, 0.01, chest),                      # 9 deep powerful chest/withers
        (0.345, 0.774, 0.350, 0.478, 0.160, 0.020, 0.02, chest),                      # 10 fore socket end
        (0.425, 0.788, 0.450, 0.552, 0.130, 0.016, 0.03, blend(chest, neck, 0.45)),   # 11 heavy wolf throat/neck
        (0.505, 0.816, 0.530, 0.618, 0.114, 0.014, 0.02, neck),                       # 12 muscular mid neck
        (0.568, 0.842, 0.598, 0.662, 0.114, 0.012, 0.01, blend(neck, poll, 0.65)),    # 13 solid jaw-hinge throat!
        (0.630, 0.860, 0.648, 0.688, 0.124, 0.010, 0.00, head),                       # 14 wide fierce cheekbones/cranium!
        (0.695, 0.845, 0.698, 0.708, 0.105, 0.008, 0.02, head),                       # 15 heavy overhanging brow/stop!
        (0.765, 0.812, 0.760, 0.718, 0.072, 0.004, 0.04, head),                       # 16 muscular snout bridge
        (0.835, 0.792, 0.828, 0.716, 0.056, 0.003, 0.03, head),                       # 17 broad wolf muzzle/lips
        (0.885, 0.774, 0.872, 0.720, 0.042, 0.002, 0.01, head),                       # 18 nose leather
        (0.900, 0.758, 0.892, 0.732, 0.024, 0.000, 0.00, head),                       # 19 snout tip
    ]

    n_seg = 12
    rings: list[list[int | None]] = []
    sockets = [(2, "hind"), (8, "fore")]

    for i, (yt, zt, yb, zb, w, keel, pinch, weight) in enumerate(profile):
        ring: list[int | None] = []
        for j in range(n_seg):
            a = tau * j / n_seg
            k = min(j, n_seg - j)  # 0 top dorsal, 6 bottom sternum/palate
            f = (1.0 + cos(a)) * 0.5
            sx = sin(a)
            flank_scale = 1.0 - pinch * (1.0 - f) * (0.35 + 0.65 * abs(sx))
            x = w * sx * flank_scale
            y = yb + (yt - yb) * f
            z = zb + (zt - zb) * f

            if k == 0:
                z += keel
            elif k == 1:
                z += keel * 0.38
                x *= 0.90
            # V-shaped narrow chest keel at bottom of brisket (rings 7..10)
            if 7 <= i <= 10 and k == 6:
                z -= 0.018
            elif 7 <= i <= 10 and k == 5:
                x *= 0.82

            # Ferocious lupine skull sculpting!
            if i == 14 and k in (3, 4):
                # Flaring angular cheekbones & jaw-hinge masseter muscles
                x *= 1.18
                z -= 0.012
            if i == 15 and k == 2:
                # Heavy angry hooded brow shelf overhanging deep-set eyes!
                x *= 1.18
                z += 0.020
            if i == 15 and k == 3:
                # Deep recessed dark eye socket hollow
                x *= 0.80
                z += 0.004
            if i >= 16 and k in (5, 6):
                # Recessed upper mouth roof / palate so teeth & throat core sit inside
                z += 0.012 if k == 6 else 0.005
            if i in (16, 17, 18) and k == 4:
                # Thick snarling wolf upper lip flews overhanging tooth roots
                x *= 1.12
                z -= 0.010

            wt = weight
            skip = False
            for start, group in sockets:
                if start <= i <= start + 2 and 2 <= k <= 4:
                    side = "l" if j < n_seg // 2 else "r"
                    limb = wolf.LEG_CHAINS[f"{group}_{side}"][0]
                    interior = start < i < start + 2
                    if interior and k == 3:
                        skip = True
                        break
                    if k == 2 and interior:
                        x *= 1.06
                        z += 0.010
                        wt = blend(limb, f"scapula_{side}" if group == "fore" else hip, 0.55)
                    elif k == 3:
                        wt = blend(chest if group == "fore" else hip, limb, 0.42)
            if skip:
                ring.append(None)
            else:
                ring.extend(hide.ring([(x, y, z)], wt))

        if rings:
            cut = any(start < i <= start + 2 for start, _ in sockets)
            omit = (2, 3, 8, 9) if cut else ()
            hide.join(rings[-1], ring, omit)
        else:
            hide.f.append(tuple(reversed(ring)))
        rings.append(ring)

    hide.f.append(tuple(rings[-1]))

    # Extrude 4 athletic, muscular sinewy wolf legs from the 8-vertex limb rims!
    for start, group in sockets:
        for side, s in SIDES:
            if s > 0:
                rim = [
                    rings[start][2],
                    rings[start + 1][2],
                    rings[start + 2][2],
                    rings[start + 2][3],
                    rings[start + 2][4],
                    rings[start + 1][4],
                    rings[start][4],
                    rings[start][3],
                ]
            else:
                rim = [
                    rings[start][n_seg - 2],
                    rings[start][n_seg - 3],
                    rings[start][n_seg - 4],
                    rings[start + 1][n_seg - 4],
                    rings[start + 2][n_seg - 4],
                    rings[start + 2][n_seg - 3],
                    rings[start + 2][n_seg - 2],
                    rings[start + 1][n_seg - 2],
                ]
            build_leg(hide, rim, group, side, s)

    # Seamless whip-tail rooted solidly inside the muscular croup (zero pinch/gap!)
    tail_rows = [
        (-0.48, 0.676, 0.056, 0.060, blend("pelvis", "tail_01", 0.35)),
        (-0.56, 0.665, 0.044, 0.048, "tail_01"),
        (-0.67, 0.642, 0.036, 0.040, "tail_01"),
        (-0.78, 0.614, 0.030, 0.034, "tail_02"),
        (-0.90, 0.594, 0.024, 0.028, "tail_03"),
        (-1.00, 0.608, 0.017, 0.020, "tail_04"),
        (-1.08, 0.642, 0.008, 0.010, "tail_04"),
    ]
    hide.loft(
        [
            (oval((0.0, y, z), (rx, 0.0, 0.0), (0.0, rz * 0.25, rz), 6), bone)
            for y, z, rx, rz, bone in tail_rows
        ]
    )


def build_leg(hide: Skin, rim: list[int], group: str, side: str, s: float) -> None:
    """Powerful muscular wolf/dire-hound limb with solid joints and chunky knuckled paw."""
    upper, lower, carpus, paw, toes = wolf.LEG_CHAINS[f"{group}_{side}"]
    elbow = blend(upper, lower, 0.50)
    joint = blend(lower, carpus, 0.52)
    ankle = blend(carpus, paw, 0.55)
    toe_blend = blend(paw, toes, 0.55)

    if group == "fore":
        # (x_abs, y, z, rx, ry, dz_slant, weight)
        # Note: Catmull-Clark subdiv shrinks tubes by ~15%, so cage radii are sculpted bold & athletic!
        rows = [
            (0.158, 0.245, 0.575, 0.078, 0.106, 0.056, blend(f"scapula_{side}", upper, 0.65)),
            (0.148, 0.205, 0.480, 0.064, 0.084, 0.022, upper),
            (0.140, 0.160, 0.365, 0.050, 0.064, 0.008, elbow),     # powerful elbow + triceps
            (0.136, 0.200, 0.275, 0.044, 0.052, 0.000, lower),     # strong athletic forearm!
            (0.134, 0.268, 0.162, 0.038, 0.044, 0.000, joint),     # sturdy wolf wrist!
            (0.134, 0.300, 0.102, 0.034, 0.038, 0.000, carpus),    # solid metacarpal
            (0.134, 0.326, 0.056, 0.042, 0.044, 0.000, ankle),     # chunky paw heel/pad
            (0.134, 0.368, 0.036, 0.054, 0.048, 0.000, paw),       # knuckled wolf paw arch!
            (0.134, 0.408, 0.028, 0.046, 0.034, 0.000, toe_blend), # splayed toes
            (0.134, 0.428, 0.022, 0.024, 0.018, 0.000, toes),      # paw tip
        ]
    else:
        rows = [
            (0.156, -0.375, 0.565, 0.084, 0.128, 0.056, blend("pelvis", upper, 0.62)),
            (0.148, -0.315, 0.480, 0.070, 0.104, 0.020, upper),    # thick muscular wolf thigh!
            (0.138, -0.255, 0.400, 0.054, 0.076, 0.006, elbow),    # muscular stifle
            (0.134, -0.350, 0.310, 0.044, 0.058, 0.000, lower),    # strong gaskin + Achilles
            (0.132, -0.448, 0.218, 0.038, 0.052, 0.000, joint),    # crisp angular wolf hock!
            (0.132, -0.408, 0.132, 0.033, 0.038, 0.000, carpus),   # sturdy metatarsal
            (0.132, -0.370, 0.058, 0.040, 0.042, 0.000, ankle),    # hind paw heel
            (0.132, -0.326, 0.036, 0.052, 0.046, 0.000, paw),      # chunky arched hind paw!
            (0.132, -0.286, 0.028, 0.044, 0.032, 0.000, toe_blend),
            (0.132, -0.266, 0.022, 0.022, 0.016, 0.000, toes),
        ]

    n_rim = len(rim)
    prev = rim
    shift = 0
    use_rev = False
    for step_idx, (x, y, z, rx, ry, dz, weight) in enumerate(rows):
        pts = []
        is_paw_bottom = step_idx >= len(rows) - 3
        for j in range(n_rim):
            ang = (tau * j / n_rim) if s > 0 else (-tau * j / n_rim)
            a_rot = ang - pi * 0.25
            px = s * (x + rx * cos(a_rot))
            py = y + ry * sin(a_rot)
            if is_paw_bottom:
                # Sculpt a real 3D arched wolf paw: flat sole at z=0.009, high arched knuckles on top!
                top_f = max(0.0, cos(a_rot - pi * 0.25))
                pz = max(0.009, z + 0.024 * top_f - 0.016 * (1.0 - top_f))
            else:
                pz = z + dz * cos(a_rot)
            pts.append((px, py, pz))

        if step_idx == 0:
            p_prev = [hide.v[idx] for idx in prev]
            best_shift = min(
                range(n_rim),
                key=lambda sh: sum((Vector(pts[(j + sh) % n_rim]) - p_prev[j]).length_squared for j in range(n_rim)),
            )
            pts_fwd = pts[best_shift:] + pts[:best_shift]
            rev = list(reversed(pts))
            best_rev_shift = min(
                range(n_rim),
                key=lambda sh: sum((Vector(rev[(j + sh) % n_rim]) - p_prev[j]).length_squared for j in range(n_rim)),
            )
            pts_rev = rev[best_rev_shift:] + rev[:best_rev_shift]
            d_fwd = sum((Vector(pts_fwd[j]) - p_prev[j]).length_squared for j in range(n_rim))
            d_rev = sum((Vector(pts_rev[j]) - p_prev[j]).length_squared for j in range(n_rim))
            use_rev = d_rev < d_fwd
            shift = best_rev_shift if use_rev else best_shift
            pts = pts_rev if use_rev else pts_fwd
        else:
            if use_rev:
                pts = list(reversed(pts))
            pts = pts[shift:] + pts[:shift]

        row = hide.ring(pts, weight)
        hide.join(prev, row)
        prev = row
    hide.f.append(tuple(prev))


def build_jaw_and_ears(hide: Skin, glow: Skin) -> None:
    """Solid connected canine mandible, dark inner mouth, swept ears, hooded eyes & recessed frost-core throat."""
    # Muscular wolf lower jaw rooted deep inside the dark skull masseter cheeks (y=0.585..0.865)
    # so opening 48° never leaves an air gap!
    jaw_sections = [
        # (y, z_top_rim, z_bot_chin, half_width, weight)
        (0.585, 0.720, 0.655, 0.088, blend("head", "jaw", 0.55)),
        (0.645, 0.722, 0.654, 0.082, "jaw"),
        (0.715, 0.718, 0.660, 0.066, "jaw"),
        (0.785, 0.712, 0.668, 0.050, "jaw"),
        (0.842, 0.706, 0.674, 0.036, "jaw"),
        (0.868, 0.698, 0.680, 0.018, "jaw"),
    ]
    rows = []
    for y, zt, zb, w, wt in jaw_sections:
        pts = []
        for k in range(8):
            a = tau * k / 8
            x = w * sin(a)
            f = (1.0 + cos(a)) * 0.5
            z = zb + (zt - zb) * f
            # Deep concave inner maw channel along upper jaw center so fangs & frost core nest inside!
            if k == 0:
                z -= 0.022
            elif k in (1, 7):
                z -= 0.006
            pts.append((x, y, z))
        rows.append((pts, wt))
    hide.loft(rows)

    for side, s in SIDES:
        # Swept, sharply pointed wolf ears with concave forward pinna
        ear_bone = f"ear_{side}"
        ear_sections = [
            (0.060, 0.592, 0.835, 0.028, 0.038, blend("head", ear_bone, 0.20)),
            (0.082, 0.564, 0.874, 0.025, 0.038, blend("head", ear_bone, 0.65)),
            (0.104, 0.532, 0.916, 0.016, 0.026, ear_bone),
            (0.120, 0.506, 0.946, 0.006, 0.009, ear_bone),
            (0.126, 0.494, 0.960, 0.001, 0.002, ear_bone),
        ]
        ear_rows = []
        for x_abs, y, z, rw, rd, wt in ear_sections:
            pts = []
            for k in range(6):
                a = tau * k / 6
                lx = s * x_abs + s * rw * cos(a)
                ly = y + rd * sin(a)
                lz = z + rw * 0.28 * cos(a)
                if k == 1:
                    ly -= rd * 0.35
                pts.append((lx, ly, lz))
            ear_rows.append((pts, wt))
        hide.loft(ear_rows)

        # Deep-set fierce slanted blazing ice-cyan predator eye lenses (`ShardHound_EyeGlow`)
        # Positioned proudly on the outer recessed orbital wall directly under the heavy obsidian brow!
        eye_pos = Vector((s * 0.088, 0.714, 0.798))
        EYE_CENTRES.append((eye_pos.x, eye_pos.y, eye_pos.z))
        normal = Vector((s * 0.72, 0.68, 0.12)).normalized()
        along = Vector((-s * 0.60, 0.76, -0.26)).normalized()  # fierce angry downward-forward wolf slant!
        up = normal.cross(along).normalized()
        if up.z < 0:
            up = -up
        eye_rows = []
        for a in (-1.30, -0.65, 0.0, 0.65, 1.30):
            ca = cos(a)
            sa = sin(a)
            c = eye_pos + normal * (0.008 + 0.013 * sa)
            pts = oval(c, along * (0.025 * ca), up * (0.0105 * ca), n=8, exponent=0.84)
            eye_rows.append((pts, "head"))
        glow.loft(eye_rows)

    # Blazing Frost-Core Throat Fissure (`ShardHound_EyeGlow`)
    # 1) Deep incandescent frost-fire throat/palate furnace (hidden behind closed cheeks/teeth at rest,
    #    blazing vividly when jaws snap open 45°+ in Attack, Hit & Death!)
    glow.loft(
        [
            (oval((0.0, 0.618, 0.712), (0.032, 0.0, 0.0), (0.0, 0.0, 0.022), 8), "head"),
            (oval((0.0, 0.675, 0.720), (0.026, 0.0, 0.0), (0.0, 0.0, 0.015), 8), "head"),
            (oval((0.0, 0.735, 0.723), (0.018, 0.0, 0.0), (0.0, 0.0, 0.009), 8), "head"),
            (oval((0.0, 0.785, 0.722), (0.009, 0.0, 0.0), (0.0, 0.0, 0.005), 8), "head"),
        ]
    )
    # 2) Glowing crystalline tongue-fissure seated cleanly atop the concave mandible trough!
    glow.loft(
        [
            (oval((0.0, 0.640, 0.706), (0.024, 0.0, 0.0), (0.0, 0.0, 0.008), 6), "jaw"),
            (oval((0.0, 0.705, 0.705), (0.020, 0.0, 0.0), (0.0, 0.0, 0.008), 6), "jaw"),
            (oval((0.0, 0.768, 0.702), (0.014, 0.0, 0.0), (0.0, 0.0, 0.006), 6), "jaw"),
            (oval((0.0, 0.812, 0.699), (0.006, 0.0, 0.0), (0.0, 0.0, 0.003), 6), "jaw"),
        ]
    )


def sculpt_hide_anatomy(obj: bpy.types.Object) -> None:
    """Sculpt starved ribcage ridges, vertebral crest, shoulder deltoids & hollow cheeks."""
    mesh = obj.data
    for v in mesh.vertices:
        x, y, z = v.co.x, v.co.y, v.co.z
        ax = abs(x)
        # Starved ribcage relief along flanks (y in [-0.12, 0.22], z in [0.48, 0.72])
        if -0.13 < y < 0.23 and 0.48 < z < 0.73 and ax > 0.065:
            rib_coord = (y + (z - 0.60) * 0.40) * 112.0
            rib_env = (
                wolf.smoothstep(-0.13, -0.04, y)
                * wolf.smoothstep(0.23, 0.13, y)
                * wolf.smoothstep(0.48, 0.56, z)
                * wolf.smoothstep(0.73, 0.67, z)
            )
            rib_wave = math.sin(rib_coord)
            disp = (0.0085 * rib_wave - 0.0025 * (1.0 - rib_wave * rib_wave)) * rib_env
            v.co.x += math.copysign(disp, x)
        # Sharp dorsal vertebral keel
        if -0.50 < y < 0.54 and z > 0.68 and ax < 0.048:
            crest = wolf.smoothstep(0.048, 0.0, ax)
            v.co.z += 0.011 * crest
        # Muscular scapula & hip definition
        if 0.14 < y < 0.34 and 0.56 < z < 0.75 and ax > 0.11:
            scap_env = wolf.smoothstep(0.14, 0.22, y) * wolf.smoothstep(0.34, 0.26, y)
            v.co.x += math.copysign(0.008 * scap_env, x)
        # Deep gaunt sub-cheek hollow beneath eye/zygomatic arch
        if 0.64 < y < 0.78 and 0.72 < z < 0.78 and ax > 0.055:
            hollow = wolf.smoothstep(0.64, 0.70, y) * wolf.smoothstep(0.78, 0.72, y)
            v.co.x -= math.copysign(0.007 * hollow, x)
    mesh.update()


# ---------------------------------------------------------------------------
# Signature Brittle Ice-Crystal Spike Array, Saber Fangs & Razor Claws (`ShardHound_Crystal`)


def add_crystal_spike(
    crystal: Skin,
    root: tuple[float, float, float],
    direction: tuple[float, float, float],
    length: float,
    radius: float,
    bone: str,
    idx: int,
    record_socket: bool = True,
    sides: int = 6,
    embed_depth: float | None = None,
) -> None:
    """Build a sharp, asymmetric faceted hexagonal ice-crystal shard."""
    r0 = Vector(root)
    d = Vector(direction).normalized()
    ref = Vector((1.0, 0.0, 0.0)) if abs(d.x) < 0.85 else Vector((0.0, 1.0, 0.0))
    u = d.cross(ref).normalized()
    v = d.cross(u).normalized()

    if record_socket:
        CRYSTAL_SOCKETS.append((r0.x, r0.y, r0.z, radius * 2.15))

    twist = (hash01(idx * 3.1, 1.0) - 0.5) * 0.9
    tip_lean_u = (hash01(idx * 5.7, 2.0) - 0.5) * radius * 0.42
    tip_lean_v = (hash01(idx * 7.3, 3.0) - 0.5) * radius * 0.42

    angles = []
    rad_j = []
    shoulder_t = []
    for k in range(sides):
        ang = tau * k / sides + twist + (hash01(idx * 13.0 + k * 2.3, 4.0) - 0.5) * 0.14
        angles.append(ang)
        rad_j.append(0.84 + 0.30 * hash01(idx * 17.0 + k * 3.7, 5.0))
        shoulder_t.append(0.56 + 0.22 * hash01(idx * 19.0 + k * 4.1, 6.0))

    # Deep embed inside hide so no crystal base ever shows or detaches during articulation!
    embed = -embed_depth if embed_depth is not None else -min(0.036, max(0.020, length * 0.22))
    collar_t = 0.05

    ring0 = [
        r0 + d * embed + (u * cos(angles[k]) + v * sin(angles[k])) * (radius * 0.72 * rad_j[k])
        for k in range(sides)
    ]
    ring2 = [
        r0
        + d * (length * shoulder_t[k])
        + (u * cos(angles[k]) + v * sin(angles[k])) * (radius * 0.60 * rad_j[k])
        + u * (tip_lean_u * 0.45)
        + v * (tip_lean_v * 0.45)
        for k in range(sides)
    ]
    r0_idx = crystal.ring(ring0, bone)
    if record_socket:
        ring1 = [
            r0 + d * (length * collar_t) + (u * cos(angles[k]) + v * sin(angles[k])) * (radius * 1.00 * rad_j[k])
            for k in range(sides)
        ]
        r1_idx = crystal.ring(ring1, bone)
        r2_idx = crystal.ring(ring2, bone)
        crystal.join(r0_idx, r1_idx)
        crystal.join(r1_idx, r2_idx)
    else:
        r2_idx = crystal.ring(ring2, bone)
        crystal.join(r0_idx, r2_idx)

    apex_pos = r0 + d * length + u * tip_lean_u + v * tip_lean_v
    apex_idx = crystal.ring([apex_pos], bone)[0]
    for k in range(sides):
        kn = (k + 1) % sides
        crystal.f.append((r2_idx[k], r2_idx[kn], apex_idx))


def build_crystals(crystal: Skin) -> None:
    """Explosive dorsal ice-crystal clusters, shoulder pauldrons, haunches, brow horns, fangs & claws."""
    idx = 1

    # 1. Hero Dorsal Spine Array (explosive backward-raked crystal ridge!)
    # Withers hide at ~0.80 m; explosive dorsal shoulder crystal crest peaks cleanly around ~0.94 m!
    dorsal_main = [
        # (y, z, dir_y, dir_z, length, radius, bone)
        (0.545, 0.822, -0.80, 0.60, 0.125, 0.017, "neck_02"),
        (0.460, 0.802, -0.76, 0.65, 0.168, 0.022, "neck_01"),
        (0.365, 0.778, -0.72, 0.69, 0.215, 0.027, "chest"),
        (0.255, 0.778, -0.68, 0.73, 0.242, 0.032, "chest"),   # tallest explosive shoulder-crest spike!
        (0.145, 0.764, -0.72, 0.69, 0.212, 0.027, "chest"),
        (0.035, 0.746, -0.76, 0.65, 0.192, 0.024, "spine_02"),
        (-0.075, 0.728, -0.80, 0.60, 0.172, 0.022, "spine_02"),
        (-0.185, 0.718, -0.82, 0.57, 0.162, 0.021, "spine_01"),
        (-0.295, 0.722, -0.84, 0.54, 0.172, 0.022, "spine_01"),
        (-0.405, 0.730, -0.86, 0.51, 0.170, 0.022, "pelvis"),
        (-0.500, 0.715, -0.89, 0.45, 0.132, 0.018, "pelvis"),
    ]
    for y, z, dy, dz, length, radius, bone in dorsal_main:
        dx = 0.06 * (1.0 if idx % 2 == 0 else -1.0)
        add_crystal_spike(crystal, (0.0, y, z), (dx, dy, dz), length, radius, bone, idx)
        idx += 1

    # 2. Dorsal Flanking V-Clusters (splayed left & right forming a bristling crystal mane!)
    dorsal_flank = [
        # (x_abs, y, z, dir_x, dir_y, dir_z, length, radius, bone)
        (0.052, 0.505, 0.806, 0.38, -0.75, 0.54, 0.125, 0.016, "neck_02"),
        (0.072, 0.415, 0.776, 0.46, -0.70, 0.55, 0.168, 0.021, "neck_01"),
        (0.098, 0.310, 0.752, 0.50, -0.64, 0.58, 0.212, 0.025, "chest"),
        (0.114, 0.195, 0.742, 0.55, -0.62, 0.56, 0.200, 0.024, "chest"),
        (0.098, 0.085, 0.728, 0.52, -0.69, 0.50, 0.165, 0.020, "spine_02"),
        (0.076, -0.025, 0.712, 0.48, -0.74, 0.47, 0.150, 0.018, "spine_02"),
        (0.066, -0.145, 0.702, 0.45, -0.78, 0.43, 0.135, 0.017, "spine_01"),
        (0.080, -0.275, 0.710, 0.48, -0.76, 0.44, 0.152, 0.019, "spine_01"),
        (0.088, -0.405, 0.712, 0.52, -0.75, 0.41, 0.158, 0.020, "pelvis"),
        (0.068, -0.500, 0.695, 0.48, -0.82, 0.32, 0.115, 0.015, "pelvis"),
    ]
    for side, s in SIDES:
        for x, y, z, dx, dy, dz, length, radius, bone in dorsal_flank:
            add_crystal_spike(crystal, (s * x, y, z), (s * dx, dy, dz), length, radius, bone, idx)
            idx += 1

    # 3. Shoulder Pauldron Clusters, Haunch Clusters & Joint Spurs (roots seated deep inside muscle!)
    for side, s in SIDES:
        scap = f"scapula_{side}"
        ufore = f"upper_fore_{side}"
        lfore = f"lower_fore_{side}"
        thigh = f"thigh_{side}"
        shin = f"shin_{side}"

        # Shoulder crystal pauldrons (rooted cleanly on the muscular deltoid wall, sweeping boldly back-and-up!)
        for (x, y, z), (dx, dy, dz), length, rad, bone in (
            ((0.158, 0.270, 0.682), (0.52, -0.68, 0.52), 0.205, 0.025, scap),
            ((0.178, 0.222, 0.618), (0.56, -0.72, 0.40), 0.178, 0.022, scap),
            ((0.172, 0.195, 0.538), (0.48, -0.80, 0.34), 0.145, 0.018, ufore),
            # Sharp backward elbow ice-spur
            ((0.142, 0.142, 0.365), (0.22, -0.94, -0.24), 0.115, 0.015, lfore),
        ):
            add_crystal_spike(crystal, (s * x, y, z), (s * dx, dy, dz), length, rad, bone, idx, embed_depth=0.040)
            idx += 1

        # Muscular haunch crystal bursts (bold swept sapphire blades, ZERO buried stubs!) + sharp hock spur
        for (x, y, z), (dx, dy, dz), length, rad, bone in (
            ((0.148, -0.392, 0.655), (0.50, -0.74, 0.45), 0.185, 0.023, thigh),
            ((0.170, -0.360, 0.578), (0.54, -0.76, 0.34), 0.160, 0.020, thigh),
            ((0.162, -0.315, 0.495), (0.46, -0.84, 0.28), 0.125, 0.016, thigh),
            # Razor hock ice-spur
            ((0.134, -0.454, 0.222), (0.18, -0.95, 0.24), 0.118, 0.015, shin),
        ):
            add_crystal_spike(crystal, (s * x, y, z), (s * dx, dy, dz), length, rad, bone, idx, embed_depth=0.040)
            idx += 1

        # 4. Brow Crystal Horns & Swept Cheekbone Shards (ferocious demon-wolf crown!)
        for (x, y, z), (dx, dy, dz), length, rad, bone in (
            # Swept-back brow horn launching directly over hooded cyan eye!
            ((0.072, 0.704, 0.830), (0.34, -0.82, 0.46), 0.148, 0.017, "head"),
            # Inner brow splinter
            ((0.046, 0.675, 0.848), (0.22, -0.86, 0.46), 0.106, 0.013, "head"),
            # Jagged zygomatic cheek-fins sweeping fiercely backward & upward off muscular cheeks (clear of mouth!)
            ((0.106, 0.638, 0.762), (0.46, -0.82, 0.32), 0.135, 0.016, "head"),
            ((0.098, 0.665, 0.742), (0.42, -0.86, 0.24), 0.096, 0.012, "head"),
        ):
            add_crystal_spike(crystal, (s * x, y, z), (s * dx, dy, dz), length, rad, bone, idx, embed_depth=0.032)
            idx += 1

    # Single sharp chin keel ice-barb tucked beneath jaw tip
    add_crystal_spike(crystal, (0.0, 0.775, 0.668), (0.0, -0.74, -0.67), 0.055, 0.010, "jaw", idx, embed_depth=0.024)
    idx += 1

    # 5. Tail Dorsal Crystal Blades
    tail_spikes = [
        (-0.595, 0.676, -0.78, 0.62, 0.110, 0.014, "tail_01"),
        (-0.685, 0.652, -0.80, 0.60, 0.104, 0.013, "tail_01"),
        (-0.775, 0.626, -0.82, 0.57, 0.096, 0.012, "tail_02"),
        (-0.865, 0.608, -0.84, 0.54, 0.088, 0.011, "tail_03"),
        (-0.955, 0.610, -0.84, 0.54, 0.080, 0.010, "tail_03"),
        (-1.035, 0.632, -0.78, 0.62, 0.072, 0.010, "tail_04"),
    ]
    for y, z, dy, dz, length, radius, bone in tail_spikes:
        add_crystal_spike(crystal, (0.0, y, z), (0.0, dy, dz), length, radius, bone, idx, embed_depth=0.022)
        idx += 1

    # 6. Crystalline Saber Fangs & Carnassials (embedded solidly into dark upper lip & lower mandible!)
    for side, s in SIDES:
        # Saber upper canine (strong, slightly recurved)
        add_crystal_spike(
            crystal, (s * 0.032, 0.832, 0.728), (s * 0.05, 0.06, -0.99), 0.042, 0.0085, "head",
            idx, record_socket=False, sides=5, embed_depth=0.016,
        )
        idx += 1
        # Jagged upper carnassials
        for py, plen, prad in ((0.790, 0.024, 0.0068), (0.750, 0.022, 0.0064), (0.712, 0.019, 0.0058)):
            add_crystal_spike(
                crystal, (s * 0.042, py, 0.728), (s * 0.06, -0.10, -0.99), plen, prad, "head",
                idx, record_socket=False, sides=5, embed_depth=0.014,
            )
            idx += 1
        # Saber lower canine (seated squarely on mandible gumline!)
        add_crystal_spike(
            crystal, (s * 0.022, 0.818, 0.696), (s * 0.03, 0.14, 0.99), 0.036, 0.0075, "jaw",
            idx, record_socket=False, sides=5, embed_depth=0.015,
        )
        idx += 1
        # Jagged lower premolars
        for py, px, plen, prad in ((0.774, 0.028, 0.022, 0.0058), (0.732, 0.034, 0.019, 0.0054)):
            add_crystal_spike(
                crystal, (s * px, py, 0.698), (s * 0.02, -0.06, 0.99), plen, prad, "jaw",
                idx, record_socket=False, sides=5, embed_depth=0.014,
            )
            idx += 1
    # Front upper incisors
    for ix in (-0.014, 0.0, 0.014):
        add_crystal_spike(
            crystal, (ix, 0.858, 0.728), (0.0, 0.10, -0.99), 0.018, 0.0050, "head",
            idx, record_socket=False, sides=5, embed_depth=0.012,
        )
        idx += 1

    # 7. Razor Ice-Encrusted Wolf Claws (3 bold curved ice blades protruding from each chunky paw!)
    for side, s in SIDES:
        for x_base, y_base, toe_bone in (
            (0.134, 0.410, f"front_toes_{side}"),
            (0.132, -0.284, f"hind_toes_{side}"),
        ):
            for tx, ty_off, clen in ((-0.024, -0.008, 0.044), (0.0, 0.005, 0.052), (0.024, -0.008, 0.044)):
                root = (s * x_base + tx, y_base + ty_off, 0.025)
                cdir = (tx * 2.2, 0.94, -0.34)
                add_crystal_spike(
                    crystal, root, cdir, clen, 0.0088, toe_bone,
                    idx, record_socket=False, sides=5, embed_depth=0.016,
                )
                idx += 1


def build_geometry() -> tuple[bpy.types.Object, float, float, float]:
    CRYSTAL_SOCKETS.clear()
    EYE_CENTRES.clear()
    hide = Skin()
    crystal = Skin()
    glow = Skin()

    build_body(hide)
    shoulder_hide = max(v.z for v in hide.v if 0.15 < v.y < 0.36 and abs(v.x) < 0.12)
    body_len = max(v.y for v in hide.v) - min(v.y for v in hide.v if v.y > -0.60)
    build_jaw_and_ears(hide, glow)
    build_crystals(crystal)

    crest_height = max(v.z for v in crystal.v if 0.0 < v.y < 0.45)

    hide_mat = forest.material("hide")
    hide_mat.name = f"{NAME}_Hide"
    crystal_mat = forest.material("crystal")
    crystal_mat.name = f"{NAME}_Crystal"
    glow_mat = forest.material("eyeglow")
    glow_mat.name = f"{NAME}_EyeGlow"

    hide_obj = hide.object(hide_mat, subdiv=True, smooth_shade=True, post_sculpt=sculpt_hide_anatomy)
    crystal_obj = crystal.object(crystal_mat, subdiv=False, smooth_shade=False)
    glow_obj = glow.object(glow_mat, subdiv=False, smooth_shade=True)

    mesh = forest.join_parts(hide_obj, [crystal_obj, glow_obj], f"{NAME}Mesh")
    tri = mesh.modifiers.new("Triangulate", "TRIANGULATE")
    bpy.ops.object.modifier_apply(modifier=tri.name)

    # Keep razor-sharp flat facets ONLY on ShardHound_Crystal; smooth-shade Hide & EyeGlow!
    crystal_slot = next(i for i, m in enumerate(mesh.data.materials) if m.name == f"{NAME}_Crystal")
    for poly in mesh.data.polygons:
        poly.use_smooth = poly.material_index != crystal_slot
    mesh.data.update()

    for v in mesh.data.vertices:
        assert 1 <= len(v.groups) <= 4, f"Vertex {v.index} has {len(v.groups)} weights"
        wsum = sum(g.weight for g in v.groups)
        assert abs(wsum - 1.0) < 1e-4, f"Vertex {v.index} weight sum {wsum}"

    tri_count = len(mesh.data.polygons)
    print(
        f"SHARD_HOUND_GEOM tris={tri_count} verts={len(mesh.data.vertices)} "
        f"sockets={len(CRYSTAL_SOCKETS)} shoulder_hide={shoulder_hide:.3f}m "
        f"crest={crest_height:.3f}m body_len={body_len:.3f}m"
    )
    assert 5000 <= tri_count <= 8500, f"Triangle count {tri_count} outside target 5000..8500!"
    return mesh, shoulder_hide, crest_height, body_len


# ---------------------------------------------------------------------------
# 1024x1024 Seamless Rest-Space Procedural PBR Maps


def voronoi_edge(p: np.ndarray, seed: int) -> tuple[np.ndarray, np.ndarray]:
    """3D Voronoi F2-F1 edge distance and F1 cell hash in cell units."""
    base = np.floor(p).astype(np.int32)
    d1 = np.full(len(p), 10.0, dtype=np.float32)
    d2 = np.full(len(p), 10.0, dtype=np.float32)
    cell_id = np.zeros(len(p), dtype=np.float32)
    rng = np.random.default_rng(seed)
    lut = rng.uniform(0.12, 0.88, (4096, 3)).astype(np.float32)
    val = rng.uniform(0.0, 1.0, 4096).astype(np.float32)
    for ox in (-1, 0, 1):
        for oy in (-1, 0, 1):
            for oz in (-1, 0, 1):
                cx = base[:, 0] + ox
                cy = base[:, 1] + oy
                cz = base[:, 2] + oz
                h = ((cx * 137) ^ (cy * 593) ^ (cz * 1423)) & 4095
                dx = p[:, 0] - cx - lut[h, 0]
                dy = p[:, 1] - cy - lut[h, 1]
                dz = p[:, 2] - cz - lut[h, 2]
                dist2 = dx * dx + dy * dy + dz * dz
                closer = dist2 < d1
                d2 = np.where(closer, d1, np.minimum(d2, dist2))
                d1 = np.where(closer, dist2, d1)
                cell_id = np.where(closer, val[h], cell_id)
    return np.sqrt(d2) - np.sqrt(d1), cell_id


def sample_surface(surface: str, p: np.ndarray, palette, seed: int, grade) -> dict[str, np.ndarray | None]:
    """Pure rest-space procedural PBR field for Hide, Crystal, and EyeGlow."""
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    smooth = field._smoothstep
    tab = field._table(seed)

    def n3(freq, salt, coords=p):
        f = (freq, freq, freq) if isinstance(freq, (int, float)) else freq
        return field._value3(coords, f, salt, tab)

    def fbm(freq, salt, coords=p, octaves=3):
        f = (freq, freq, freq) if isinstance(freq, (int, float)) else freq
        return field._fbm3(coords, f, salt, tab, octaves=octaves)

    def lerp_col(a, b, t):
        a_arr = np.array(a, dtype=np.float32)
        b_arr = np.array(b, dtype=np.float32)
        return a_arr + (b_arr - a_arr) * np.clip(t, 0.0, 1.0)[:, None]

    if surface == "hide":
        # Rich, brooding dark-obsidian volcanic wolf hide (#0e131b .. #1f2939)
        # with directional taut sinew grain, sculpted rib shadows, organic localized
        # frost-crackle skin fissures radiating around crystal sockets, and crisp white rime collars!
        broad = fbm(4.5, 11, octaves=2)
        mid = fbm(16.0, 17, octaves=3)
        fine = n3(145.0, 23)
        micro = n3(280.0, 29)

        # Directional taut hide/sinew striations flowing back along ribs & down legs
        sinew_p = p.copy()
        sinew_p[:, 1] *= 0.32
        sinew_p[:, 2] += 0.05 * (broad - 0.5)
        sinew = fbm((64.0, 18.0, 48.0), 31, sinew_p, octaves=3)
        pelt_strand = n3((160.0, 32.0, 120.0), 37)

        # Heavily warped organic frost-crackle network (NO uniform tile/giraffe look!)
        vp = p * np.array([21.0, 15.0, 21.0], dtype=np.float32)
        vp[:, 0] += (broad - 0.5) * 1.65 + (mid - 0.5) * 0.85
        vp[:, 1] += (mid - 0.5) * 1.45 + (broad - 0.5) * 0.90
        vp[:, 2] += (broad - 0.5) * 1.55 + (mid - 0.5) * 0.75
        crackle_edge, crackle_cell = voronoi_edge(vp, seed + 101)
        # Razor-fine dark leathery cracks everywhere; icy frost ONLY inside crystal eruption zones!
        fine_crack = smooth(0.085, 0.010, crackle_edge)
        deep_fissure = smooth(0.13, 0.015, crackle_edge)

        # Exact 3D distance to every crystal eruption socket -> crisp localized rime & shatter cracks!
        sockets = np.array(CRYSTAL_SOCKETS, dtype=np.float32)
        min_sd = np.full(len(p), 9.0, dtype=np.float32)
        for s_chunk in range(0, len(sockets), 16):
            sc = sockets[s_chunk : s_chunk + 16]
            diff = p[:, None, :] - sc[None, :, :3]
            dist = np.sqrt(np.einsum("ijk,ijk->ij", diff, diff)) / sc[None, :, 3]
            min_sd = np.minimum(min_sd, dist.min(axis=1))

        rime_warp = 0.34 * (mid - 0.5) + 0.16 * (fine - 0.5)
        # Tight crystalline frost collar hugging each crystal eruption wound
        rime_core = smooth(0.68, 0.22, min_sd + rime_warp)
        # Localized spiderweb frost-cracks bursting out up to ~1.5x socket radius (NOT all over legs!)
        eruption_zone = smooth(1.65, 0.40, min_sd + rime_warp * 1.1)
        socket_crack = deep_fissure * eruption_zone
        # Subtle secondary sinew frost hairline along upper ribcage & back only
        sinew_frost = fine_crack * smooth(0.56, 0.86, broad) * smooth(0.45, 0.72, z) * 0.38

        # Anatomical ribcage highlights matching our sculpted ribs
        rib_phase = np.sin((y + (z - 0.60) * 0.40) * 112.0) * 0.5 + 0.5
        rib_zone = smooth(-0.13, -0.04, y) * smooth(0.23, 0.12, y) * smooth(0.48, 0.58, z) * smooth(0.73, 0.66, z)
        rib_crest = rib_phase * rib_zone

        # Deep obsidian shading on dorsal spine, snout leather, lower legs, and hooded eye sockets
        dorsal = smooth(0.66, 0.82, z)
        lower_legs = 1.0 - smooth(0.05, 0.30, z)
        nose_tip = smooth(0.84, 0.90, y)
        paw_rime = (1.0 - smooth(0.010, 0.068, z)) * smooth(0.48, 0.80, mid) * 0.38

        eye_dark = np.zeros(len(p), dtype=np.float32)
        for ex, ey, ez in EYE_CENTRES:
            ed = np.sqrt((x - ex) ** 2 + (y - ey) ** 2 + (z - ez) ** 2)
            eye_dark = np.maximum(eye_dark, smooth(0.068, 0.020, ed))

        # High-contrast dark volcanic obsidian palette (#0b0f17 deep -> #141a24 hide -> #253042 taut muscle)
        obsidian_deep = np.array([0.038, 0.048, 0.070], dtype=np.float32)
        obsidian_mid = np.array([0.078, 0.100, 0.140], dtype=np.float32)   # ~#141a24
        obsidian_crest = np.array([0.145, 0.184, 0.246], dtype=np.float32)
        frost_seam = np.array([0.340, 0.660, 0.880], dtype=np.float32)
        rime_white = np.array([0.820, 0.945, 1.000], dtype=np.float32)

        tone = np.clip(0.36 * broad + 0.34 * sinew + 0.18 * pelt_strand + 0.12 * micro, 0.0, 1.0)
        col = lerp_col(obsidian_deep, obsidian_mid, tone)
        col = lerp_col(col, obsidian_crest, np.clip(0.58 * rib_crest + 0.28 * smooth(0.58, 0.88, sinew), 0.0, 1.0))

        # Darken leathery micro-crevices everywhere so hide looks tactile and rugged, NOT patterned!
        col *= (1.0 - 0.38 * fine_crack * (1.0 - eruption_zone))[:, None]
        # Darken dorsal ridge, lower legs, glossy obsidian nose leather, and deep eye sockets!
        dark_mask = np.clip(0.24 * dorsal + 0.26 * lower_legs + 0.55 * nose_tip + 0.68 * eye_dark, 0.0, 0.78)
        col *= (1.0 - dark_mask)[:, None]

        # Crisp icy fracture veins radiating out of crystal eruption sockets + white rime collars!
        col = lerp_col(col, frost_seam, np.clip(socket_crack * 0.85 + sinew_frost, 0.0, 0.88))
        col = lerp_col(col, rime_white, np.clip(rime_core * 0.88 + paw_rime, 0.0, 0.92))

        # Sculptural normal height: deep leathery creases, taut sinew cords, rib relief, burst socket rims
        height = (
            0.52
            + 0.20 * (sinew - 0.5)
            + 0.15 * (rib_crest - 0.35)
            + 0.08 * (pelt_strand - 0.5)
            + 0.05 * (micro - 0.5)
            + 0.16 * rime_core
            - 0.26 * fine_crack
            - 0.24 * socket_crack
        )
        height = np.clip(height, 0.0, 1.0)

        # Roughness: matte volcanic hide ~0.72, taut muscle ~0.55, wet obsidian nose ~0.28, crystal rime ~0.25
        rough = (
            0.72
            + 0.12 * (mid - 0.5)
            + 0.16 * fine_crack
            - 0.16 * rib_crest
            - 0.42 * nose_tip
            - 0.42 * rime_core
        )
        rough = np.clip(rough, 0.22, 0.92)

        # Razor-thin cold glow ONLY inside the deepest shattered wound cracks touching crystal roots
        emit_mask = socket_crack * smooth(0.88, 0.22, min_sd) * 0.35
        emit = emit_mask[:, None] * np.array([0.12, 0.68, 1.0], dtype=np.float32)
        return dict(albedo=col, roughness=rough, height=height, emission=emit)

    elif surface == "crystal":
        # Faceted glacial sapphire-blue to razor frost-white hexagonal ice spikes (#4db8f0 .. #dff6ff)
        # Clean crystalline prism gradients + delicate hairline internal cleavage + razor specular ~0.08!
        sockets = np.array(CRYSTAL_SOCKETS, dtype=np.float32)
        min_dist = np.full(len(p), 1.0, dtype=np.float32)
        for s_chunk in range(0, len(sockets), 16):
            sc = sockets[s_chunk : s_chunk + 16]
            diff = p[:, None, :] - sc[None, :, :3]
            dist = np.sqrt(np.einsum("ijk,ijk->ij", diff, diff))
            min_dist = np.minimum(min_dist, dist.min(axis=1))

        tip_t = np.clip(min_dist / 0.17, 0.0, 1.0)
        is_fang_or_claw = (z < 0.08) | ((y > 0.68) & (z < 0.745))
        tip_t = np.where(is_fang_or_claw, np.clip(0.58 + 0.38 * n3(44.0, 41), 0.0, 1.0), tip_t)

        # Delicate longitudinal crystal striations & crisp sparse internal cleavage planes
        striation = fbm((130.0, 26.0, 130.0), 53, octaves=2)
        cleavage_field = fbm((36.0, 16.0, 36.0), 47, octaves=3)
        hairline = smooth(0.91, 0.992, field._ridged(cleavage_field))
        micro_facet = field._ridged(fbm((72.0, 30.0, 72.0), 59, octaves=2))
        glint = smooth(0.68, 0.94, micro_facet)

        deep_sapphire = np.array([0.075, 0.310, 0.680], dtype=np.float32)
        mid_sapphire = np.array([0.265, 0.695, 0.945], dtype=np.float32)   # ~#4db8f0
        bright_frost = np.array([0.875, 0.965, 1.000], dtype=np.float32)   # #dff6ff
        pure_ice = np.array([0.970, 0.994, 1.000], dtype=np.float32)

        col = lerp_col(deep_sapphire, mid_sapphire, smooth(0.02, 0.46, tip_t + 0.12 * (striation - 0.5)))
        col = lerp_col(col, bright_frost, smooth(0.42, 0.92, tip_t + 0.16 * (micro_facet - 0.5)))
        col = lerp_col(col, pure_ice, np.clip(0.75 * hairline + 0.25 * glint + 0.12 * striation, 0.0, 0.90))

        # Crisp crystalline cleavage & growth micro-relief
        height = np.clip(
            0.50 + 0.20 * (micro_facet - 0.5) + 0.14 * (striation - 0.5) - 0.30 * hairline,
            0.0,
            1.0,
        )
        # Razor glossy glacial ice specular centered tightly around 0.08!
        rough = np.clip(0.065 + 0.055 * (1.0 - glint) + 0.15 * hairline + 0.03 * (striation - 0.5), 0.06, 0.24)

        # Subtle internal sapphire-cyan prism glow (deep crystal core + hairline internal fractures)
        core_glow = smooth(0.84, 0.06, tip_t) * (0.30 + 0.35 * micro_facet) + 0.55 * hairline
        emit = np.clip(core_glow, 0.0, 1.0)[:, None] * np.array([0.12, 0.72, 1.0], dtype=np.float32)
        return dict(albedo=col, roughness=rough, height=height, emission=emit)

    else:
        # `eyeglow`: Blazing electric ice-cyan predator eyes (#4ef4ff) + frost-core throat fissure!
        mottle = fbm(36.0, 71, octaves=3)
        vein = field._ridged(fbm(68.0, 79, octaves=2))

        eye_d = np.full(len(p), 1.0, dtype=np.float32)
        for ex, ey, ez in EYE_CENTRES:
            d = np.sqrt((x - ex) ** 2 + (y - ey) ** 2 + (z - ez) ** 2)
            eye_d = np.minimum(eye_d, d)
        is_eye = eye_d < 0.050

        eye_core = smooth(0.022, 0.004, eye_d)
        throat_core = np.clip(0.45 + 0.55 * vein + 0.20 * (mottle - 0.5), 0.0, 1.0)
        intensity = np.where(is_eye, 0.50 + 0.50 * eye_core, 0.35 + 0.65 * throat_core)

        deep_cyan = np.array([0.04, 0.54, 0.92], dtype=np.float32)
        ice_cyan = np.array([0.306, 0.957, 1.000], dtype=np.float32)  # #4ef4ff
        bright_core = np.array([0.70, 0.98, 1.00], dtype=np.float32)

        col = lerp_col(deep_cyan, ice_cyan, smooth(0.20, 0.70, intensity))
        col = lerp_col(col, bright_core, smooth(0.76, 0.99, intensity))
        emit = np.clip(col * (0.72 + 0.48 * intensity)[:, None], 0.0, 1.0)
        height = np.clip(0.50 + 0.16 * (vein - 0.5), 0.0, 1.0)
        rough = np.full(len(p), 0.12, dtype=np.float32)
        return dict(albedo=col, roughness=rough, height=height, emission=emit)


def flipped_normal_map(height: np.ndarray, strength: float) -> np.ndarray:
    """Blender image buffers are bottom-row-first; flip before & after OpenGL normal_map."""
    return field.normal_map(height[::-1], strength)[::-1]


def bake_textures(mesh: bpy.types.Object) -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    surface_specs = {
        "hide": {"size": 1024, "rough": (0.22, 0.92), "normal": 2.9},
        "crystal": {"size": 1024, "rough": (0.06, 0.24), "normal": 1.5},
        "eyeglow": {"size": 1024, "rough": (0.10, 0.22), "normal": 0.6},
    }
    name_map = {
        "hide": f"{NAME}_Hide",
        "crystal": f"{NAME}_Crystal",
        "eyeglow": f"{NAME}_EyeGlow",
    }
    forest.styles = SimpleNamespace(
        material_name=lambda s: name_map[s],
        palette=lambda *_: None,
        SURFACES=surface_specs,
    )
    forest.surfaces = SimpleNamespace(sample=sample_surface, normal_map=flipped_normal_map)
    forest.SEED = SEED

    forest.unwrap_per_material(mesh)

    for slot, key in enumerate(("hide", "crystal", "eyeglow")):
        mat = forest.bake_material(mesh, slot, key, MOB, WORK)
        bsdf = mat.node_tree.nodes["Principled BSDF"]
        if key == "hide":
            bsdf.inputs["Metallic"].default_value = 0.02
            bsdf.inputs["Specular IOR Level"].default_value = 0.45
            bsdf.inputs["Emission Strength"].default_value = 0.75
        elif key == "crystal":
            bsdf.inputs["Metallic"].default_value = 0.06
            bsdf.inputs["Specular IOR Level"].default_value = 0.94
            bsdf.inputs["IOR"].default_value = 1.38
            bsdf.inputs["Emission Strength"].default_value = 0.78
        elif key == "eyeglow":
            bsdf.inputs["Metallic"].default_value = 0.0
            bsdf.inputs["Specular IOR Level"].default_value = 0.65
            # Vivid blazing electric ice-cyan eyes & frost-core throat fissure!
            bsdf.inputs["Emission Strength"].default_value = 4.8
        mesh.data.materials[slot] = mat


# ---------------------------------------------------------------------------
# 60 Hz Zero-Skate Quadruped Animation & 3-Link Analytic Leg IK


def motion(key: str, frame: int) -> dict:
    """Sagittal & predator poses at exact 60 Hz frame samples."""
    frames = CLIP_SPECS[key]["frames"]
    dur = frames / FPS
    t = frame / FPS
    p = (frame % frames) / frames if CLIP_SPECS[key]["loop"] else min(1.0, frame / frames)
    beat = tau * p

    def curve(*points):
        return wolf.keyed(t, list(points))

    y = z = pitch = spine1 = spine2 = chest = neck = head = 0.0
    yaw = roll = twist = jaw = tail_yaw = tail_pitch = 0.0
    ear_l_pitch = ear_r_pitch = ear_l_roll = ear_r_roll = 0.0

    if key == "idle":
        # Twitchy predatory crouched pant, hackles bristling, slight jaw snap, whipping tail!
        pant = sin(beat * 4.0)
        breath = sin(beat)
        bristle = sin(beat * 2.0 + 0.4)
        z = -0.024 + 0.011 * breath + 0.005 * pant
        pitch = -0.022 + 0.016 * breath
        spine1 = 0.022 + 0.014 * bristle
        spine2 = 0.028 + 0.016 * bristle
        chest = -0.042 - 0.018 * bristle
        neck = -0.13 + 0.036 * breath - 0.014 * pant
        head = -0.14 + 0.044 * sin(beat + 0.5)
        yaw = 0.14 * sin(beat) + 0.06 * sin(2.0 * beat)
        twist = -0.05 * sin(beat)
        # Closed/snarling idle mouth with subtle pant & quick vicious mid-cycle snap!
        snap = max(0.0, sin(beat * 2.0 - 1.1)) ** 6
        jaw = 0.03 + 0.04 * (0.5 + 0.5 * pant) + 0.24 * snap
        ear_l_pitch = -0.20 + 0.14 * sin(3.0 * beat + 0.2)
        ear_r_pitch = -0.20 - 0.14 * sin(3.0 * beat + 0.9)
        ear_l_roll = 0.12 * sin(2.0 * beat)
        ear_r_roll = -0.12 * sin(2.0 * beat + 0.6)
        tail_yaw = 0.28 * sin(2.0 * beat) + 0.10 * sin(3.0 * beat)
        tail_pitch = 0.10 + 0.08 * sin(beat + 0.3)

    elif key == "walk":
        # Low creeping stalk!
        z = -0.072 + 0.015 * cos(2.0 * beat + 0.4)
        pitch = -0.030 + 0.020 * sin(2.0 * beat)
        spine1 = 0.014 * cos(2.0 * beat)
        spine2 = 0.018 * cos(2.0 * beat - 0.4)
        chest = -0.024 * cos(2.0 * beat)
        neck = -0.22 - 0.026 * cos(2.0 * beat)
        head = -0.16 - 0.020 * sin(2.0 * beat)
        yaw = -0.055 * sin(beat)
        twist = 0.030 * sin(beat)
        jaw = 0.03 + 0.02 * (0.5 + 0.5 * sin(2.0 * beat))
        ear_l_pitch = -0.35 + 0.05 * sin(2.0 * beat)
        ear_r_pitch = -0.35 - 0.05 * sin(2.0 * beat)
        tail_yaw = 0.24 * sin(beat - 0.4)
        tail_pitch = -0.14 + 0.04 * cos(2.0 * beat)

    elif key == "run":
        # Blistering full-extension bounding wolf-sprint!
        gather = cos(beat + 0.72)
        z = -0.072 - 0.038 * cos(beat - 1.35)
        pitch = -0.02 + 0.12 * cos(beat - 1.20)
        spine1 = 0.095 * gather
        spine2 = 0.105 * gather
        chest = -0.105 * gather - 0.04
        neck = -0.28 - 0.08 * gather
        head = -0.16 + 0.05 * gather
        yaw = 0.04 * sin(beat)
        jaw = 0.14 + 0.08 * (0.5 - 0.5 * gather)
        ear_l_pitch = -0.78
        ear_r_pitch = -0.78
        ear_l_roll = 0.18
        ear_r_roll = -0.18
        tail_pitch = -0.16 - 0.18 * gather
        tail_yaw = 0.10 * sin(beat)

    elif key == "attack":
        # Fast lunging leap-bite snapping crystal-fanged jaws wide and springing back!
        y = curve((0.0, 0.0), (0.14, -0.13), (0.26, 0.14), (0.333, 0.23), (0.44, 0.14), (0.62, 0.03), (dur, 0.0))
        z = curve((0.0, 0.0), (0.14, -0.11), (0.26, 0.068), (0.333, 0.030), (0.43, -0.065), (0.60, -0.015), (dur, 0.0))
        pitch = curve((0.0, 0.0), (0.14, -0.15), (0.26, 0.15), (0.333, 0.04), (0.44, -0.08), (0.64, -0.02), (dur, 0.0))
        spine1 = curve((0.0, 0.0), (0.14, 0.13), (0.27, -0.15), (0.333, -0.07), (0.45, 0.06), (dur, 0.0))
        spine2 = curve((0.0, 0.0), (0.14, 0.15), (0.27, -0.16), (0.333, -0.06), (0.45, 0.07), (dur, 0.0))
        chest = curve((0.0, 0.0), (0.14, 0.11), (0.27, -0.13), (0.333, -0.04), (0.45, 0.05), (dur, 0.0))
        neck = curve((0.0, 0.0), (0.14, -0.24), (0.25, 0.16), (0.333, -0.14), (0.46, -0.09), (dur, 0.0))
        head = curve((0.0, 0.0), (0.14, -0.16), (0.25, 0.22), (0.333, -0.20), (0.46, -0.05), (dur, 0.0))
        yaw = curve((0.0, 0.0), (0.25, -0.08), (0.333, 0.12), (0.48, 0.04), (dur, 0.0))
        twist = curve((0.0, 0.0), (0.25, -0.10), (0.333, 0.15), (0.48, 0.03), (dur, 0.0))
        # Jaws rip WIDE open showing blazing frost-core throat, then SNAP shut at frame 20!
        jaw = curve(
            (0.0, 0.03),
            (0.12, 0.16),
            (0.24, 0.78),
            (0.295, 0.80),
            (0.333, 0.04),  # EXACT IMPACT SNAP!
            (0.39, 0.02),
            (0.55, 0.06),
            (dur, 0.03),
        )
        ear_l_pitch = curve((0.0, -0.20), (0.14, -0.82), (0.34, -0.90), (0.58, -0.35), (dur, -0.20))
        ear_r_pitch = ear_l_pitch
        tail_pitch = curve((0.0, 0.05), (0.14, -0.35), (0.28, 0.26), (0.44, -0.16), (dur, 0.05))
        tail_yaw = curve((0.0, 0.0), (0.26, -0.28), (0.40, 0.34), (dur, 0.0))

    elif key == "hit":
        # Sharp brittle recoil flinch!
        kick = curve((0.0, 0.0), (0.065, 1.0), (0.18, 0.28), (0.26, -0.08), (dur, 0.0))
        y = -0.090 * kick
        z = -0.085 * kick
        pitch = 0.085 * kick
        spine1 = 0.045 * kick
        spine2 = 0.035 * kick
        chest = -0.045 * kick
        neck = 0.28 * kick
        head = 0.44 * kick
        yaw = -0.36 * kick
        twist = 0.30 * kick
        jaw = 0.44 * max(0.0, kick)
        ear_l_pitch = -0.85 * kick
        ear_r_pitch = -0.65 * kick
        tail_pitch = -0.32 * kick
        tail_yaw = 0.42 * kick

    elif key == "death":
        # 0.00..0.24s: VIOLENT CONVEX ARCHING CONVULSION — spine domes up while pelvis & chest
        # curl down so ALL 60 crystal spikes flare radially outward like an armed shrapnel bomb!
        # 0.24..0.60s: Shatter collapse sideways onto flank!
        # 0.60..0.85s: Flat shudder settle (min_z >= 0.004 m enforced after FK).
        conv = curve((0.0, 0.0), (0.11, 0.78), (0.22, 1.0), (0.34, 0.12), (0.54, 0.0), (dur, 0.0))
        fall = curve((0.0, 0.0), (0.22, 0.0), (0.38, 0.48), (0.62, 1.0), (0.74, 0.96), (dur, 1.0))

        y = curve((0.0, 0.0), (0.22, -0.06), (0.55, -0.02), (dur, -0.02))
        z = curve((0.0, 0.0), (0.22, -0.03), (0.42, -0.30), (0.62, -0.49), (0.74, -0.46), (dur, -0.48))
        # Convex dome arch: rump tilts down (+0.34), mid-back curves sharply down (-0.30, -0.36)
        # while head whips back upward howling with jaws thrown wide!
        pitch = 0.34 * conv - 0.06 * fall
        spine1 = -0.26 * conv + 0.05 * fall
        spine2 = -0.32 * conv + 0.06 * fall
        chest = -0.24 * conv + 0.04 * fall
        roll = curve((0.0, 0.0), (0.22, 0.08), (0.42, 0.88), (0.62, 1.54), (0.73, 1.44), (dur, 1.50))
        neck = 0.18 * conv - 0.16 * fall
        head = 0.48 * conv - 0.22 * fall
        yaw = -0.22 * conv + 0.20 * fall
        twist = 0.16 * conv - 0.44 * roll
        jaw = curve((0.0, 0.03), (0.18, 0.78), (0.32, 0.58), (0.62, 0.22), (dur, 0.20))
        ear_l_pitch = -0.88 * max(conv, fall)
        ear_r_pitch = -0.74 * max(conv, fall)
        tail_pitch = -0.42 * conv - 0.18 * fall
        tail_yaw = -0.38 * conv + 0.30 * fall

    return {
        "pelvis_offset": Vector((-0.14 * roll, y, z)),
        "pelvis_pitch": pitch,
        "pelvis_roll": roll,
        "pelvis_yaw": 0.0,
        "spine1_pitch": spine1,
        "spine2_pitch": spine2,
        "chest_pitch": chest,
        "neck1_pitch": (neck - pitch) * 0.52,
        "neck2_pitch": (neck - pitch) * 0.48,
        "head_pitch": head - neck,
        "head_yaw": yaw,
        "head_roll": twist,
        "jaw_open": jaw,
        "ear_l_pitch": ear_l_pitch,
        "ear_r_pitch": ear_r_pitch,
        "ear_l_roll": ear_l_roll,
        "ear_r_roll": ear_r_roll,
        "tail1_pitch": tail_pitch,
        "tail2_pitch": tail_pitch * 0.80,
        "tail3_pitch": tail_pitch * 0.65,
        "tail4_pitch": tail_pitch * 0.50,
        "tail1_yaw": tail_yaw * 0.45,
        "tail2_yaw": tail_yaw * 0.68,
        "tail3_yaw": tail_yaw * 0.85,
        "tail4_yaw": tail_yaw * 1.00,
    }


def paw_target(chain: str, key: str, frame: int) -> tuple[Vector, float, float, float, bool]:
    """Compute desired paw fetlock world position, ankle roll, curl, scapula slide & contact flag."""
    goal = wolf.PAW_REST[chain].copy()
    fore = chain.startswith("fore")
    frames = CLIP_SPECS[key]["frames"]
    dur = frames / FPS
    t = frame / FPS
    roll = curl = slide = 0.0
    contact = True

    if key in GAITS:
        gait = GAITS[key]
        duty = gait["duty"]
        stride = gait["stride"]
        p = (frame % frames) / frames
        q = (p - gait["contact_offsets"][chain]) % 1.0
        run = key == "run"
        advance = stride * (duty * 0.5 - q)
        if q > duty:
            contact = False
            f = (q - duty) / (1.0 - duty)
            arc = sin(pi * f)
            advance += stride * (f * f * (3.0 - 2.0 * f))
            if run:
                advance -= 0.085 * sin(4.0 * pi * f) * arc
            clearance = 0.215 if run else 0.110
            goal.z += clearance * (arc ** 1.15) * (1.0 + 0.10 * sin(tau * f))
            # Natural athletic wrist/ankle fold during swing (never kinking 90° downward!)
            roll = (-0.52 if run else -0.34) * arc
            curl = (0.72 if run else 0.48) * arc
        goal.y += advance + (0.028 if fore else -0.014)
        if fore:
            slide = advance * (0.70 if run else 0.62)

    elif key == "attack":
        if fore:
            step = wolf.keyed(t, [(0.0, 0.0), (0.14, -0.06), (0.28, 0.26), (0.34, 0.24), (0.44, 0.13), (0.64, 0.02), (dur, 0.0)])
            lift = wolf.keyed(t, [(0.0, 0.0), (0.16, 0.0), (0.26, 0.19), (0.333, 0.11), (0.42, 0.0), (dur, 0.0)])
            goal.y += step
            goal.z += lift
            contact = lift < 0.002
            roll = -2.2 * lift
            curl = 2.6 * lift
            slide = step * 0.55
        else:
            step = wolf.keyed(t, [(0.0, 0.0), (0.16, 0.0), (0.28, 0.15), (0.38, 0.15), (0.62, 0.02), (dur, 0.0)])
            lift = wolf.keyed(t, [(0.0, 0.0), (0.19, 0.0), (0.27, 0.080), (0.36, 0.0), (dur, 0.0)])
            goal.y += step
            goal.z += lift
            contact = lift < 0.002
            roll = -2.2 * lift
            curl = 2.4 * lift

    elif key == "hit":
        if chain == "fore_l":
            lift = wolf.keyed(t, [(0.0, 0.0), (0.04, 0.0), (0.10, 0.080), (0.22, 0.0), (dur, 0.0)])
            step = wolf.keyed(t, [(0.0, 0.0), (0.10, -0.08), (0.24, 0.0), (dur, 0.0)])
            goal.y += step
            goal.z += lift
            contact = lift < 0.002
            roll = -2.8 * lift
            curl = 3.0 * lift
            slide = step * 0.45

    return goal, roll, curl, slide, contact


def solve_leg_3link(
    rig: bpy.types.Object,
    chain: str,
    goal: Vector,
    roll: float,
    curl: float,
    parent_pitch: float,
) -> None:
    """Analytic fixed-length 3-link leg IK landing paw head cleanly on `goal`."""
    names = wolf.LEG_CHAINS[chain]
    upper, lower, cannon, pastern, toes = [rig.pose.bones[n] for n in names]
    a, b, c = [pb.bone.length for pb in (upper, lower, cannon)]
    hip = upper.matrix.translation.copy()
    delta = Vector((0.0, goal.y - hip.y, goal.z - hip.z))
    d = max(0.05, delta.length)
    ray = atan2(delta.y, -delta.z)
    fore = chain.startswith("fore")

    # Gentle natural cannon angle so sprinting forelegs extend gracefully & never kink!
    bend = (-0.12 - 0.52 * curl) if fore else (0.34 - 0.62 * curl)
    max_reach = a + b - 0.004
    min_reach = abs(a - b) + 0.015
    cos_lo = max(-1.0, min(1.0, (d * d + c * c - max_reach * max_reach) / (2.0 * d * c)))
    limit_hi = acos(cos_lo)
    bend = max(-limit_hi, min(limit_hi, bend))

    phi = ray + bend
    end = delta - Vector((0.0, c * sin(phi), -c * cos(phi)))
    dist = max(min_reach, min(max_reach, end.length))
    cos_knee = max(-1.0, min(1.0, (dist * dist - a * a - b * b) / (2.0 * a * b)))
    knee = acos(cos_knee) * (1.0 if fore else -1.0)
    first = atan2(end.y, -end.z) - atan2(b * sin(knee), a + b * cos(knee))

    parent = parent_pitch
    for pb, angle in zip((upper, lower, cannon), (first, first + knee, phi)):
        rotation = angle - wolf.rest_angle(pb.name)
        wolf.set_axis_rotation(pb, rotation - parent)
        parent = rotation
    wolf.set_axis_rotation(pastern, roll - parent)
    wolf.set_axis_rotation(toes, -0.20 * curl)


def pose_frame(rig: bpy.types.Object, mesh: bpy.types.Object, key: str, frame: int) -> float:
    wolf.reset_pose(rig)
    values = motion(key, frame)
    torso_pitch = wolf.apply_torso(rig, values)
    goals = {chain: paw_target(chain, key, frame) for chain in wolf.LEG_CHAINS}
    for side, _ in SIDES:
        wolf.set_axis_rotation(rig.pose.bones[f"scapula_{side}"], goals[f"fore_{side}"][3])
    bpy.context.view_layer.update()

    if key == "death":
        t = frame / FPS
        conv = wolf.keyed(t, [(0.0, 0.0), (0.20, 1.0), (0.36, 0.0), (0.85, 0.0)])
        fold = wolf.smoothstep(0.20, 0.62, t)
        for chain, names in wolf.LEG_CHAINS.items():
            s = 1.0 if chain.endswith("_l") else -1.0
            fore = chain.startswith("fore")
            # Tense crouched spasm clutching inward during convex back-arch convulsion, then limp fold!
            conv_ang = (0.32, -0.45, 0.25, -0.18, 0.15) if fore else (-0.28, 0.35, -0.15, 0.12, 0.10)
            fold_ang = (-0.60, 0.88, -1.30, 0.28, -0.16) if fore else (0.68, -1.02, 0.50, -0.34, 0.08)
            for i, (bname, ca, fa) in enumerate(zip(names, conv_ang, fold_ang)):
                ang = conv * ca + fold * (fa + s * 0.16 / (i + 1))
                wolf.set_axis_rotation(rig.pose.bones[bname], ang)
        bpy.context.view_layer.update()
        # Guarantee ground clearance >= 0.004 m across ALL hide + crystal vertices!
        for _ in range(2):
            min_z = wolf.mesh_min_z(mesh)
            if min_z >= 0.004 and (t < 0.58 or min_z <= 0.007):
                break
            shift = 0.005 - min_z
            values["pelvis_offset"] = values["pelvis_offset"] + Vector((0.0, 0.0, shift))
            wolf.set_pelvis_offset(rig, values["pelvis_offset"])
            bpy.context.view_layer.update()
        return 0.0

    for chain, (goal, roll, curl, slide, contact) in goals.items():
        parent = (torso_pitch + slide) if chain.startswith("fore") else values["pelvis_pitch"]
        solve_leg_3link(rig, chain, goal, roll, curl, parent)
        if key == "run" and not contact:
            fore = chain.startswith("fore")
            direction = -1.0 if chain.endswith("_l") else 1.0
            reach = goal.y - wolf.PAW_REST[chain].y
            gather = wolf.smoothstep(0.02, 0.28, -reach if fore else reach)
            angle = direction * (0.26 if fore else -0.10) * curl * gather
            upper = rig.pose.bones[wolf.LEG_CHAINS[chain][0]]
            rest = upper.bone.matrix_local.to_quaternion()
            forward = Quaternion((1.0, 0.0, 0.0), -parent) @ Vector((0.0, 1.0, 0.0))
            upper.rotation_quaternion = Quaternion(rest.inverted() @ forward, angle) @ upper.rotation_quaternion

    bpy.context.view_layer.update()
    stance_err = 0.0
    for chain, (goal, _roll, _curl, _slide, contact) in goals.items():
        if contact:
            paw_head = rig.pose.bones[wolf.LEG_CHAINS[chain][3]].head
            err = (paw_head - goal).length
            if err > stance_err:
                stance_err = err
    return stance_err


def eval_world_bounds_gltf(mesh: bpy.types.Object) -> tuple[np.ndarray, np.ndarray]:
    """Return (min, max) in glTF Y-up coordinates (x, z, -y) for current pose."""
    deps = bpy.context.evaluated_depsgraph_get()
    ev = mesh.evaluated_get(deps)
    em = ev.to_mesh()
    mw = ev.matrix_world
    pts = np.array([(mw @ v.co)[:] for v in em.vertices], dtype=np.float64)
    ev.to_mesh_clear()
    gltf_pts = np.column_stack([pts[:, 0], pts[:, 2], -pts[:, 1]])
    return gltf_pts.min(axis=0), gltf_pts.max(axis=0)


def build_actions(rig: bpy.types.Object, mesh: bpy.types.Object):
    rig.animation_data_create()
    rig.animation_data.use_nla = False
    clips = []
    errors: dict[str, float] = {}
    clip_bounds: dict[str, dict[str, list[float]]] = {}
    all_min = np.full(3, 1e9, dtype=np.float64)
    all_max = np.full(3, -1e9, dtype=np.float64)
    end_death_bounds = None

    for key, spec in CLIP_SPECS.items():
        frames = spec["frames"]
        clip_name = f"{NAME}_{key.title()}"
        clip = bpy.data.actions.new(clip_name)
        clip.use_fake_user = True
        rig.animation_data.action = clip
        err = 0.0
        c_min = np.full(3, 1e9, dtype=np.float64)
        c_max = np.full(3, -1e9, dtype=np.float64)

        for frame in range(frames + 1):
            err = max(err, pose_frame(rig, mesh, key, frame))
            for pb in rig.pose.bones:
                pb.keyframe_insert("rotation_quaternion", frame=frame)
                if pb.name == "pelvis":
                    pb.keyframe_insert("location", frame=frame)
            fmin, fmax = eval_world_bounds_gltf(mesh)
            c_min = np.minimum(c_min, fmin)
            c_max = np.maximum(c_max, fmax)
            if key == "death" and frame == frames:
                end_death_bounds = {"min": fmin.tolist(), "max": fmax.tolist()}

        # Blender 5.1 Slotted Actions: iterate layers -> strips -> channelbags -> fcurves
        for layer in clip.layers:
            for strip in layer.strips:
                for bag in strip.channelbags:
                    for fcurve in bag.fcurves:
                        for pt in fcurve.keyframe_points:
                            pt.interpolation = "LINEAR"

        clip.use_frame_range = True
        clip.frame_start = 0
        clip.frame_end = frames
        clips.append(clip)
        errors[key] = round(float(err), 6)
        clip_bounds[key] = {"min": c_min.tolist(), "max": c_max.tolist()}
        all_min = np.minimum(all_min, c_min)
        all_max = np.maximum(all_max, c_max)
        print(f"CLIP {clip_name}: frames={frames} ({frames / FPS:.4f}s) stance_err={err:.6f}m")

    anim_bounds = {"min": all_min.tolist(), "max": all_max.tolist()}
    return clips, errors, anim_bounds, clip_bounds, end_death_bounds


# ---------------------------------------------------------------------------
# Verification & Manifest Export


def verify_and_write_manifest(
    errors: dict[str, float],
    shoulder_hide: float,
    crest_height: float,
    body_len: float,
    anim_bounds: dict,
    clip_bounds: dict,
    end_death_bounds: dict,
) -> dict:
    glb, raw = wolf.glb_document(OUT)
    access = glb["accessors"]
    nodes = glb["nodes"]
    joints = glb["skins"][0]["joints"]
    names = [nodes[i]["name"] for i in joints]
    root_node = joints[names.index("root")]
    prims = glb["meshes"][0]["primitives"]
    positions = [access[p["attributes"]["POSITION"]] for p in prims]
    lo = np.min([a["min"] for a in positions], axis=0)
    hi = np.max([a["max"] for a in positions], axis=0)

    assert len(glb["meshes"]) == 1 and len(glb["skins"]) == 1
    assert len(names) == 37, f"Expected 37 wolf skeleton bones, got {len(names)}"
    assert all("bufferView" in im for im in glb["images"]) and len(glb["images"]) >= 9
    assert all("WEIGHTS_0" in p["attributes"] and "TEXCOORD_0" in p["attributes"] for p in prims)
    mat_names = [m["name"] for m in glb["materials"]]
    assert mat_names == [f"{NAME}_Hide", f"{NAME}_Crystal", f"{NAME}_EyeGlow"], f"Unexpected materials: {mat_names}"
    assert all("normalTexture" in m for m in glb["materials"])

    json_chunk_len = struct.unpack_from("<I", raw, 12)[0]
    binary_start = 28 + json_chunk_len

    def read_samples(acc_idx: int) -> np.ndarray:
        a = access[acc_idx]
        view = glb["bufferViews"][a["bufferView"]]
        start = binary_start + view.get("byteOffset", 0) + a.get("byteOffset", 0)
        cols = {"VEC3": 3, "VEC4": 4, "SCALAR": 1}[a["type"]]
        return np.frombuffer(raw, "<f4", a["count"] * cols, start).reshape(-1, cols)

    root_trans_channels = 0
    drift = 0.0
    durations: dict[str, float] = {}
    for anim in glb["animations"]:
        durations[anim["name"]] = float(max(access[s["input"]]["max"][0] for s in anim["samplers"]))
        for ch in anim["channels"]:
            target = ch["target"]
            vals = read_samples(anim["samplers"][ch["sampler"]]["output"])
            if target["node"] == root_node:
                root_trans_channels += int(target["path"] == "translation")
                drift = max(drift, float(np.ptp(vals, axis=0).max()))
            if anim["name"].endswith(("_Idle", "_Walk", "_Run")):
                if vals.shape[1] == 4:
                    same = np.allclose(vals[0], vals[-1], atol=1e-4) or np.allclose(vals[0], -vals[-1], atol=1e-4)
                    assert same, f"Loop mismatch in {anim['name']} node {target['node']}"
                else:
                    assert np.allclose(vals[0], vals[-1], atol=1e-4), f"Loop mismatch in {anim['name']}"

    assert drift < 1e-5, f"Root translation drift {drift} >= 1e-5!"
    assert len(durations) == 6, f"Expected 6 animations, got {len(durations)}"
    assert end_death_bounds["min"][1] >= 0.004 - 1e-4, f"Death clearance {end_death_bounds['min'][1]} < 0.004m!"
    for k in ("idle", "walk", "run", "attack", "hit"):
        assert errors[k] < 0.002, f"Clip {k} stance error {errors[k]}m too large!"

    clips_meta = {}
    for key, spec in CLIP_SPECS.items():
        cname = f"{NAME}_{key.title()}"
        expected = spec["frames"] / FPS
        assert abs(durations[cname] - expected) < 0.001, f"{cname} duration {durations[cname]} != {expected}"
        entry = {"name": cname, "duration": round(durations[cname], 6), "loop": spec["loop"]}
        if key in GAITS:
            g = GAITS[key]
            entry.update(g)
            entry["speed"] = round(g["stride"] / durations[cname], 3)
        if key == "attack":
            imp_frame = spec["impact_frame"]
            entry.update({"impact": round(imp_frame / FPS, 4), "impact_frame": imp_frame})
        clips_meta[key] = entry

    head_blender = wolf.JOINTS["head"][0]
    head_rest_gltf = [round(head_blender[0], 4), round(head_blender[2], 4), round(-head_blender[1], 4)]
    tri_count = sum(access[p["indices"]]["count"] // 3 for p in prims)
    vert_count = sum(p["count"] for p in positions)

    manifest = {
        "asset": OUT.name,
        "mob": MOB,
        "display": "Shard-Hound",
        "skeleton": f"{NAME}Armature/Skeleton3D",
        "bone_names": names,
        "bone_count": len(names),
        "unit": "metres",
        "forward": [0, 0, -1],
        "up": [0, 1, 0],
        "authoring_forward": [0, 1, 0],
        "authoring_up": [0, 0, 1],
        "rest_bounds_min": lo.tolist(),
        "rest_bounds_max": hi.tolist(),
        "animated_bounds_m": anim_bounds,
        "clip_bounds_m": clip_bounds,
        "end_death_bounds_m": end_death_bounds,
        "death_ground_clearance_m": round(float(end_death_bounds["min"][1]), 6),
        "shoulder_height": round(float(shoulder_hide), 4),
        "crest_height": round(float(crest_height), 4),
        "body_length": round(float(body_len), 4),
        "head_rest": head_rest_gltf,
        "head_radius": 0.21,
        "head_half": 0.11,
        "aim_height": 0.65,
        "mesh_triangles": tri_count,
        "mesh_vertices": vert_count,
        "mesh_count": len(glb["meshes"]),
        "surface_count": len(prims),
        "max_skin_influences": 4,
        "materials": mat_names,
        "blood_tint_materials": [f"{NAME}_Hide", f"{NAME}_Crystal"],
        "emissive_materials": [f"{NAME}_EyeGlow"],
        "embedded_images": len(glb["images"]),
        "atlas_size": 1024,
        "clips": clips_meta,
        "animations": {k: round(v, 6) for k, v in durations.items()},
        "authoring_fps": FPS,
        "root_translation_channels": root_trans_channels,
        "root_translation_drift": drift,
        "max_stance_target_error_m": errors,
        "seed": SEED,
        "blender": bpy.app.version_string,
        "source": "Original Pale Gorge Shard-Hound mesh, crystal spikes, procedural 1024 PBR maps, and 60 Hz motion; repository wolf joint hierarchy and atlas helpers. No external inputs.",
        "license": "CC BY-NC-SA 4.0 (LICENSE.md section 3)",
        "sha256": hashlib.sha256(raw).hexdigest(),
        "reproducer": "blender --background --python-exit-code 1 --python tools/prepare_shard_hound.py",
    }
    OUT.with_suffix(".json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf8")
    print(
        f"VERIFIED {NAME}: {tri_count} tris, {vert_count} verts, "
        f"bounds_size={(hi - lo).round(3).tolist()}m, "
        f"images={len(glb['images'])}, drift={drift}, death_min_y={end_death_bounds['min'][1]:.5f}m"
    )
    return manifest


# ---------------------------------------------------------------------------
# Pale Gorge Preview Renders (ONLY after GLB export!)


def render_previews(rig: bpy.types.Object, clips: list[bpy.types.Action]) -> None:
    CAPTURES.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene
    scene.render.resolution_x = 960
    scene.render.resolution_y = 720
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"

    engines = [item.identifier for item in scene.render.bl_rna.properties["engine"].enum_items]
    if "BLENDER_EEVEE" in engines:
        scene.render.engine = "BLENDER_EEVEE"
    elif "BLENDER_EEVEE_NEXT" in engines:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    else:
        scene.render.engine = "CYCLES"
        scene.cycles.samples = 24
    if hasattr(scene, "eevee") and hasattr(scene.eevee, "taa_render_samples"):
        scene.eevee.taa_render_samples = 32

    scene.view_settings.view_transform = (
        "AgX"
        if "AgX" in [i.identifier for i in scene.view_settings.bl_rna.properties["view_transform"].enum_items]
        else "Filmic"
    )
    scene.view_settings.exposure = 0.20

    world = bpy.data.worlds.new("PaleGorgePreviewWorld")
    if world.node_tree is None:
        world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.62, 0.74, 0.86, 1.0)
    bg.inputs["Strength"].default_value = 0.82
    scene.world = world

    bpy.ops.mesh.primitive_plane_add(size=12.0, location=(0.0, 0.0, 0.0))
    ground = bpy.context.object
    gmat = bpy.data.materials.new("PaleGorgeSnow")
    if gmat.node_tree is None:
        gmat.use_nodes = True
    gbsdf = gmat.node_tree.nodes["Principled BSDF"]
    gbsdf.inputs["Base Color"].default_value = (0.76, 0.85, 0.92, 1.0)
    gbsdf.inputs["Roughness"].default_value = 0.78
    ground.data.materials.append(gmat)

    for lname, ltype, loc, target, energy, color in (
        ("KeySun", "SUN", (2.5, 3.0, 4.0), (0.0, 0.0, 0.5), 3.4, (1.0, 0.98, 0.95)),
        ("FillArea", "AREA", (-2.6, 2.2, 1.8), (0.0, 0.0, 0.5), 85.0, (0.72, 0.88, 1.0)),
        ("RimArea", "AREA", (1.6, -2.8, 1.9), (0.0, 0.1, 0.6), 140.0, (0.65, 0.92, 1.0)),
    ):
        ldata = bpy.data.lights.new(lname, type=ltype)
        ldata.energy = energy
        ldata.color = color
        if ltype == "AREA":
            ldata.size = 2.4
        lobj = bpy.data.objects.new(lname, ldata)
        bpy.context.collection.objects.link(lobj)
        lobj.location = loc
        lobj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()

    cameras = {}
    for cname, loc, target, lens in (
        ("front", (0.0, 2.65, 0.72), (0.0, 0.15, 0.54), 52.0),
        ("threeq", (2.05, 1.85, 1.10), (0.0, 0.02, 0.48), 48.0),
        ("side", (2.80, -0.05, 0.58), (0.0, -0.05, 0.50), 50.0),
        ("back_threeq", (-1.95, -2.05, 1.20), (0.0, -0.08, 0.48), 48.0),
        ("close_maw", (0.82, 1.80, 0.82), (0.0, 0.68, 0.68), 60.0),
        ("iso_top", (1.85, 1.65, 2.30), (0.0, -0.05, 0.42), 48.0),
    ):
        cdata = bpy.data.cameras.new(cname)
        cdata.lens = lens
        cobj = bpy.data.objects.new(cname, cdata)
        bpy.context.collection.objects.link(cobj)
        cobj.location = loc
        cobj.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        cameras[cname] = cobj

    clip_by_name = {c.name: c for c in clips}
    shots = [
        ("01_rest_front.png", f"{NAME}_Idle", 0, "front"),
        ("02_rest_threeq.png", f"{NAME}_Idle", 0, "threeq"),
        ("03_rest_side.png", f"{NAME}_Idle", 0, "side"),
        ("04_rest_back_threeq.png", f"{NAME}_Idle", 0, "back_threeq"),
        ("05_rest_iso_gameplay.png", f"{NAME}_Idle", 30, "iso_top"),
        ("06_run_extend.png", f"{NAME}_Run", 4, "side"),
        ("07_run_gather.png", f"{NAME}_Run", 14, "threeq"),
        ("08_attack_maw_open.png", f"{NAME}_Attack", 16, "close_maw"),
        ("09_attack_impact.png", f"{NAME}_Attack", 20, "threeq"),
        ("10_death_convulsion.png", f"{NAME}_Death", 13, "threeq"),
        ("11_death_collapse.png", f"{NAME}_Death", 51, "threeq"),
    ]

    for filename, action_name, frame, cam_name in shots:
        action = clip_by_name[action_name]
        rig.animation_data.action = action
        if action.slots:
            rig.animation_data.action_slot = action.slots[0]
        scene.frame_set(frame)
        bpy.context.view_layer.update()
        scene.camera = cameras[cam_name]
        scene.render.filepath = str(CAPTURES / filename)
        bpy.ops.render.render(write_still=True)

    rig.animation_data.action = None
    print("SHARD_HOUND_CAPTURES", CAPTURES)


def main() -> None:
    WORK.mkdir(parents=True, exist_ok=True)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    wolf.reset_scene()
    rig = build_skeleton()
    mesh, shoulder_hide, crest_height, body_len = build_geometry()
    bake_textures(mesh)
    forest.skin_to_rig(mesh, rig)
    clips, errors, anim_bounds, clip_bounds, end_death_bounds = build_actions(rig, mesh)
    wolf.setup_nla_and_export(rig, clips, OUT)
    verify_and_write_manifest(
        errors, shoulder_hide, crest_height, body_len, anim_bounds, clip_bounds, end_death_bounds
    )
    render_previews(rig, clips)


if __name__ == "__main__":
    main()
