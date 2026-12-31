"""Blender --background --python-exit-code 1 --python tools/arena_pale_gorge.py

Builds The Pale Gorge (Shattered Glacier) arena:
  - assets/world/arenas/pale_gorge.glb
  - assets/world/arenas/pale_gorge.json  (cave_variant=False)
  - .runtime/pale_gorge_arena/{overview,eye_level,chasm_detail}.png

Authoring frame: meters, Blender Z-up (+Y North / -Z Godot, -Y South Entry / +Z Godot).
ArenaLayout applies XZ_SCALE = 1.7320508 horizontally and 1.0 vertically at runtime.
"""
from __future__ import annotations

from collections import defaultdict
import math
from math import cos, sin, pi, tau, hypot
from pathlib import Path
import sys

import bpy
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from arena_mesh import Arena, ROOT, Surface, boundary_loops, godot, inside, planar_union

PREVIEW_DIR = ROOT / ".runtime" / "pale_gorge_arena"
TEX_DIR = ROOT / "assets" / "world" / "pale_gorge"
SKY_PATH = ROOT / "assets" / "world" / "skies" / "pale_gorge.png"


# ---------------------------------------------------------------------------
# Mesh Sweep Helpers
# ---------------------------------------------------------------------------
def sweep(mesh: Surface, rings: list[list[tuple[float, float, float]]],
          cap_bottom: bool = True, cap_top: bool = True) -> None:
    """Connect concentric closed rings of equal length with outward normals."""
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            mesh.quad(a[i - 1], a[i], b[i], b[i - 1])
    if cap_bottom:
        for i in range(1, n - 1):
            mesh.triangle(rings[0][0], rings[0][i + 1], rings[0][i])
    if cap_top:
        for i in range(1, n - 1):
            mesh.triangle(rings[-1][0], rings[-1][i], rings[-1][i + 1])


def crystal_prism(mesh: Surface, cx: float, cy: float, profile: list[tuple[float, float, float, float]],
                  sides: int = 6, rot: float = 0.0, radial_jag: list[float] | None = None,
                  tilt_top: tuple[float, float] = (0.0, 0.0), bevel_crest: float = 0.35) -> None:
    """Build a faceted crystal prism from (z, rx, ry, twist) rings."""
    jags = radial_jag or [1.0] * sides
    rings = []
    for idx, (z, rx, ry, twist) in enumerate(profile):
        t_top = idx / max(1, len(profile) - 1)
        ring = []
        for i in range(sides):
            a = rot + twist + i * tau / sides
            j = jags[i % len(jags)]
            px = cx + cos(a) * rx * j + tilt_top[0] * t_top
            py = cy + sin(a) * ry * j + tilt_top[1] * t_top
            pz = z
            if idx == len(profile) - 1 and rx < 0.45:
                pz += bevel_crest * cos(a - rot) * (rx + 0.12)
            ring.append((px, py, pz))
        rings.append(ring)
    sweep(mesh, rings, cap_bottom=True, cap_top=True)


# ---------------------------------------------------------------------------
# 1. Shattered Glacier Shelf Network Plan + Cliff Skirt + Coping + Ward
# ---------------------------------------------------------------------------
def build_plan(arena: Arena) -> tuple[list[list[tuple[float, float, float]]], list[tuple[float, float, float]]]:
    # South Entry Shelf (y = -38..-24.4, width ~22..24 m).
    entry_shelf = [
        (-9.6, -38.0), (9.6, -38.0),
        (12.2, -34.0), (11.4, -27.4), (7.8, -24.4),
        (-7.8, -24.4), (-11.4, -27.4), (-12.2, -34.0),
    ]
    # Broad South Glacier Bridge into the Central Plateau (waist x = +-5.5 m).
    south_bridge = [
        (-6.2, -25.8), (6.2, -25.8),
        (5.5, -21.5), (7.0, -17.4),
        (-7.0, -17.4), (-5.5, -21.5),
    ]
    # Expansive Central Shattered Ice Plateau (x in [-21.5, 21.5] at bridgeheads,
    # waist carving inward to x = +-15.4..16.2 so wide dramatic chasm voids open
    # cleanly between the plateau and the West/East Overlook shelves!).
    central_plateau = [
        (-12.6, -19.4), (0.0, -20.4), (12.6, -19.4),
        (19.6, -16.4), (21.6, -12.0), (17.2, -8.0),
        (15.2, -2.4), (15.8, 3.6), (17.4, 8.2),
        (21.8, 12.6), (19.0, 17.6), (12.6, 20.6),
        (0.0, 21.8), (-12.6, 20.6),
        (-19.0, 17.6), (-21.8, 12.6), (-17.4, 8.2),
        (-15.8, 3.6), (-15.2, -2.4), (-17.2, -8.0),
        (-21.6, -12.0), (-19.6, -16.4),
    ]
    # West Overlook Ice Shelf (x = -40.8..-27.2, y = -16.8..17.6).
    west_shelf = [
        (-37.4, -16.8), (-29.4, -16.0), (-27.2, -11.2),
        (-28.4, -3.6), (-27.8, 4.2), (-27.2, 11.8),
        (-29.6, 17.0), (-37.0, 17.6),
        (-40.6, 11.4), (-39.2, 2.2), (-40.8, -5.6), (-39.8, -12.2),
    ]
    # East Overlook Ice Shelf (x = 27.2..40.8, y = -16.8..17.6, organic asymmetry).
    east_shelf = [
        (29.4, -16.0), (37.4, -16.8), (39.8, -11.4),
        (40.8, -3.8), (39.0, 4.6), (40.4, 12.0),
        (36.6, 17.6), (29.6, 17.0), (27.2, 11.8),
        (28.0, 3.8), (28.4, -3.8), (27.2, -11.2),
    ]
    # Four bold, slightly angled shattered glacier bridges spanning the twin chasm voids
    # (|x| ~ 15.6..28.0 -> ~12 m wide x 17 m long gaping chasm voids in Blender = ~21 x 29 m in Godot!).
    sw_bridge = [(-30.5, -14.8), (-18.0, -14.2), (-17.5, -8.4), (-29.5, -8.8)]
    nw_bridge = [(-29.5, 9.0), (-17.5, 8.6), (-18.0, 14.4), (-30.5, 15.0)]
    se_bridge = [(18.0, -14.2), (30.5, -14.8), (29.5, -8.8), (17.5, -8.4)]
    ne_bridge = [(17.5, 8.6), (29.5, 9.0), (30.5, 15.0), (18.0, 14.4)]

    # Broad North Glacier Bridge into North Glacial Gate Shelf (waist x = +-5.7 m).
    north_bridge = [
        (-6.4, 19.6), (6.4, 19.6),
        (5.7, 23.2), (7.0, 26.8),
        (-7.0, 26.8), (-5.7, 23.2),
    ]
    # North Glacial Gate Shelf (y = 24.6..38.0, width ~28 m).
    north_shelf = [
        (-11.2, 24.6), (11.2, 24.6),
        (14.2, 28.4), (13.6, 34.8), (9.6, 38.0),
        (-9.6, 38.0), (-13.6, 34.8), (-14.2, 28.4),
    ]

    islands = [
        entry_shelf, south_bridge, central_plateau,
        west_shelf, east_shelf,
        sw_bridge, nw_bridge, se_bridge, ne_bridge,
        north_bridge, north_shelf,
    ]
    deck = planar_union(islands, lambda p: any(inside(p, poly) for poly in islands), spacing=2.0)
    arena.mesh("FloorGlacier", deck, floor=True)

    loops = boundary_loops(deck)
    if len(loops) != 3:
        raise ValueError(f"Expected 3 boundary loops (1 outer + 2 chasm voids), got {len(loops)}")

    def loop_span(lp):
        xs = [p[0] for p in lp]
        return max(xs) - min(xs)

    loops.sort(key=loop_span, reverse=True)
    outer_loop = loops[0]

    guard, cliff, coping = Surface(), Surface(), Surface()
    for loop_idx, loop in enumerate(loops):
        is_hole = loop_idx > 0
        n = len(loop)
        profiles = []
        for i, raw in enumerate(loop):
            p = Vector(raw)
            prev_p = Vector(loop[(i - 1) % n])
            next_p = Vector(loop[(i + 1) % n])
            u = (p - prev_p).normalized()
            v = (next_p - p).normalized()
            t = u + v
            if t.length < 1e-5:
                t = v
            else:
                t.normalize()
            miter = min(1.36, 1.0 / max(0.55, t.dot(v)))
            out = Vector((t.y, -t.x, 0.0)) * miter

            if i % 4 == 0:
                mid = (p + next_p) * 0.5
                arena.boundary.append(tuple(mid))
                if not is_hole:
                    arena.dressing.append(tuple(mid + Vector((v.y * 0.6, -v.x * 0.6, 6.0))))

            # Sculpt faceted jagged sapphire glacier cliff walls plunging to z = -14.0 m.
            phase = p.x * 0.27 + p.y * 0.31 + loop_idx * 2.1
            jag1 = 0.30 * sin(phase * 1.7) + 0.16 * cos(phase * 3.9)
            jag2 = 0.38 * cos(phase * 2.3 + 0.8) + 0.18 * sin(phase * 5.1)
            jag3 = 0.32 * sin(phase * 1.3 - 1.1)
            lip_h = 0.21 + 0.07 * (0.5 + 0.5 * sin(phase * 2.8))
            amp = 0.72 if is_hole else 1.0

            ring_spec = [
                # 0..1: Continuous inward-facing BoundaryWard safety barrier (z = -0.5..9.0).
                (0.0, -0.50),
                (0.0, 9.00),
                # 2..6: Frost-white beveled IceCoping lip hugging shelf edges.
                (0.00, -0.02),
                (0.02, lip_h),
                (0.24, lip_h + 0.06),
                (0.52, lip_h - 0.04),
                (0.60, -0.26),
                # 7..13: Plunging faceted sapphire IceCliffSkirt down to z = -14.0 m.
                (0.56 + jag1 * 0.48 * amp, -1.20),
                (0.76 + jag2 * 0.72 * amp, -2.90),
                (0.42 + jag1 * 0.85 * amp, -5.20),
                (0.66 + jag3 * 0.90 * amp, -7.90),
                (0.20 + jag2 * 0.75 * amp, -10.80),
                (-0.32 + jag1 * 0.50 * amp, -12.80),
                (-0.76, -14.00),
            ]
            profiles.append([p + out * w + Vector((0.0, 0.0, z)) for w, z in ring_spec])

        for a, b in zip(profiles, profiles[1:] + profiles[:1]):
            guard.quad(a[0], a[1], b[1], b[0])
            for j in range(2, 6):
                coping.quad(a[j], a[j + 1], b[j + 1], b[j])
            for j in range(6, len(a) - 1):
                cliff.quad(a[j], a[j + 1], b[j + 1], b[j])

    arena.mesh("BoundaryWard", guard)
    arena.mesh("IceCoping", coping)
    arena.mesh("IceCliffSkirt", cliff)

    # Required 6 gameplay markers (all flat, generous clearance discs).
    for label, point in {
        "Entry": (0.0, -32.0, 0.0),
        "Safe": (0.0, -6.0, 0.0),
        "Reward": (0.0, 0.0, 0.0),
        "Gate0": (-7.0, 30.0, 0.0),
        "Gate1": (0.0, 30.0, 0.0),
        "Gate2": (7.0, 30.0, 0.0),
    }.items():
        arena.marker(label, point)

    # 27 nav points spanning Entry, bridges, Central Plateau, Overlooks, and Gate Shelf.
    arena.nav = [
        (0.0, -32.0, 0.0), (-6.0, -31.0, 0.0), (6.0, -31.0, 0.0), (0.0, -21.5, 0.0),
        (0.0, -13.0, 0.0), (-10.0, -11.0, 0.0), (10.0, -11.0, 0.0),
        (-10.0, 0.0, 0.0), (0.0, 0.0, 0.0), (10.0, 0.0, 0.0),
        (-10.0, 11.0, 0.0), (0.0, 13.5, 0.0), (10.0, 11.0, 0.0),
        (-24.0, -11.5, 0.0), (-34.0, -10.0, 0.0), (-34.0, 0.5, 0.0),
        (-34.0, 11.0, 0.0), (-24.0, 11.8, 0.0),
        (24.0, -11.5, 0.0), (34.0, -10.0, 0.0), (34.0, 0.5, 0.0),
        (34.0, 11.0, 0.0), (24.0, 11.8, 0.0),
        (0.0, 23.2, 0.0), (-8.0, 31.0, 0.0), (0.0, 31.0, 0.0), (8.0, 31.0, 0.0),
    ]
    return loops, outer_loop


# ---------------------------------------------------------------------------
# 2. Local Master Castings (<Group>_<Material>)
# ---------------------------------------------------------------------------
def build_spire(rock: Surface, ice: Surface) -> None:
    """Sculpted leaning glacial horn & dark slate-basalt buttress (z = -16..16.5 m).
    Broad stepped bedrock base anchors deep into the cliff skirt while leaning
    faceted glacier horns open dramatic alpine silhouettes (never a picket fence!).
    """
    # Rugged dark basalt cliff buttress plunging to z = -16.0 m.
    crystal_prism(
        rock, 0.0, 0.0,
        [
            (-16.0, 2.50, 2.25, 0.00),
            (-9.5, 2.75, 2.40, 0.07),
            (-3.0, 2.30, 2.05, 0.13),
            (0.8, 1.85, 1.65, 0.18),
            (3.2, 1.25, 1.12, 0.24),
            (5.2, 0.35, 0.30, 0.28),
        ],
        sides=7,
        rot=0.20,
        radial_jag=[1.16, 0.86, 1.10, 0.90, 1.18, 0.84, 1.02],
        tilt_top=(0.55, -0.25),
    )
    crystal_prism(
        rock, 1.25, -0.60,
        [
            (-16.0, 1.55, 1.40, 0.0),
            (-6.0, 1.65, 1.50, 0.08),
            (-0.2, 1.25, 1.12, 0.15),
            (2.4, 0.65, 0.58, 0.22),
            (3.8, 0.12, 0.10, 0.26),
        ],
        sides=6,
        rot=0.85,
        radial_jag=[1.12, 0.88, 1.14, 0.90, 1.06, 0.92],
        tilt_top=(0.75, -0.35),
    )

    # Primary sweeping leaning glacier horn (+X = outward from cliff when placed with anchor yaw!).
    crystal_prism(
        ice, 0.15, 0.05,
        [
            (-12.5, 1.95, 1.72, 0.00),
            (-4.5, 2.05, 1.80, 0.04),
            (1.5, 1.80, 1.55, 0.08),
            (6.2, 1.38, 1.15, 0.12),
            (10.8, 0.88, 0.72, 0.15),
            (14.5, 0.42, 0.34, 0.18),
            (16.6, 0.08, 0.07, 0.20),
        ],
        sides=6,
        rot=0.10,
        radial_jag=[1.18, 0.90, 1.08, 0.85, 1.14, 0.94],
        tilt_top=(2.45, 0.45),
        bevel_crest=0.55,
    )
    # Stepped angular serac shoulder crystal jutting lower beside the main horn.
    crystal_prism(
        ice, -0.85, -0.75,
        [
            (-9.5, 1.28, 1.12, 0.0),
            (-1.5, 1.20, 1.05, 0.06),
            (4.8, 0.84, 0.72, 0.12),
            (8.6, 0.40, 0.32, 0.16),
            (10.2, 0.06, 0.06, 0.20),
        ],
        sides=5,
        rot=1.15,
        radial_jag=[1.14, 0.88, 1.10, 0.90, 1.05],
        tilt_top=(1.15, -1.25),
    )
    crystal_prism(
        ice, 0.70, 1.05,
        [
            (-8.5, 1.05, 0.92, 0.0),
            (0.0, 0.98, 0.86, 0.06),
            (5.2, 0.56, 0.48, 0.12),
            (7.4, 0.06, 0.06, 0.16),
        ],
        sides=5,
        rot=2.35,
        tilt_top=(1.35, 1.15),
    )


def build_ice_arch(rock: Surface, ice: Surface) -> None:
    """Dramatic jagged natural glacial ice arch framing bridges (clearance >= 10.0 m).
    Abutments sit at x = +-8.2 m cleanly outside the +-5.6 m bridge snow deck,
    anchoring deeply into the bridge cliff skirts down to z = -15.0 m.
    """
    span = 8.2

    for side in (-1, 1):
        # Sleek dark basalt abutment plunging deep into the cliff skirt (inner edge clear of bridge deck!).
        crystal_prism(
            rock, side * span, 0.0,
            [
                (-15.0, 2.05, 2.35, 0.00),
                (-7.5, 2.18, 2.45, 0.06 * side),
                (-1.0, 1.95, 2.20, 0.10 * side),
                (1.8, 1.65, 1.85, 0.14 * side),
                (4.2, 1.10, 1.25, 0.18 * side),
                (5.4, 0.35, 0.40, 0.22 * side),
            ],
            sides=7,
            rot=0.2 * side,
            radial_jag=[1.12, 0.92, 1.06, 0.90, 1.10, 0.92, 1.04],
            tilt_top=(0.35 * side, 0.12),
        )
        # Outward-sweeping crystal ice wing crowning each abutment.
        crystal_prism(
            ice, side * (span + 1.05), 0.10,
            [
                (-10.5, 1.40, 1.55, 0.0),
                (0.0, 1.35, 1.48, 0.06),
                (6.4, 0.92, 1.00, 0.12),
                (10.8, 0.40, 0.46, 0.16),
                (12.8, 0.06, 0.06, 0.20),
            ],
            sides=6,
            rot=0.45 * side,
            radial_jag=[1.14, 0.88, 1.10, 0.92, 1.08, 0.94],
            tilt_top=(1.65 * side, 0.20),
        )

    # Sweeping faceted crystalline arch rib curving cleanly overhead (soffit >= 10.2 m!).
    arch_rings = []
    steps = 18
    for idx in range(steps + 1):
        u = -1.0 + 2.0 * idx / steps
        if abs(u) > 0.82:
            t_root = (abs(u) - 0.82) / 0.18
            cz = 3.4 * (1.0 - t_root) - 9.5 * t_root
            cx = (1.0 if u > 0 else -1.0) * (span - 0.12 * (1.0 - t_root))
        else:
            s = u / 0.82
            cz = 3.4 + 10.2 * (1.0 - s * s * 0.86 - 0.14 * abs(s) ** 3)
            cx = span * s * 0.985

        if idx == 0:
            tx, tz = 0.05, 1.0
        elif idx == steps:
            tx, tz = 0.05, -1.0
        elif abs(u) > 0.82:
            tx, tz = (0.08, 1.0) if u < 0 else (0.08, -1.0)
        else:
            s = u / 0.82
            tx = span * 0.985
            tz = -10.2 * (1.72 * s + 0.42 * s * abs(s))
        tlen = max(1e-5, hypot(tx, tz))
        tx, tz = tx / tlen, tz / tlen
        nx, nz = -tz, tx

        crown_k = 1.0 - min(1.0, abs(u))
        depth_y = 1.65 - 0.30 * crown_k + 0.12 * sin(idx * 2.1)
        thick_n = 1.48 + 0.24 * (1.0 - crown_k) + 0.15 * cos(idx * 2.7)
        section = [
            (-thick_n * 0.82, 0.0),
            (-thick_n * 0.40, depth_y * 0.86),
            (thick_n * 0.44, depth_y * 0.96),
            (thick_n * 1.15, 0.0),
            (thick_n * 0.44, -depth_y * 0.96),
            (-thick_n * 0.40, -depth_y * 0.86),
        ]
        arch_rings.append([(cx + nx * dn, dy, cz + nz * dn) for dn, dy in section])

    sweep(ice, arch_rings, cap_bottom=True, cap_top=True)

    # Sculpted jagged glacier crest teeth along the arch extrados.
    for s, h_tooth, lean in [(-0.42, 2.8, -0.55), (-0.16, 3.4, -0.18), (0.0, 4.1, 0.0), (0.18, 3.2, 0.22), (0.44, 2.6, 0.55)]:
        tx = span * s * 0.985
        tz = 3.4 + 10.2 * (1.0 - s * s * 0.86 - 0.14 * abs(s) ** 3)
        crystal_prism(
            ice, tx, 0.0,
            [
                (tz + 0.4, 0.68, 0.78, 0.0),
                (tz + h_tooth * 0.54, 0.48, 0.54, 0.08),
                (tz + h_tooth, 0.05, 0.05, 0.14),
            ],
            sides=5,
            rot=0.35 + s,
            tilt_top=(lean, 0.08),
        )


def build_chasm_fang(rock: Surface, ice: Surface) -> None:
    """Majestic fractured alpine glacier berg & abyssal cliff massif (z = -35..+22 m).
    Broad angular stepped basalt cliff shoulders crowned by sweeping fractured
    glacier serac blocks — reads as monumental alpine geology, not uniform cones.
    """
    # Broad stepped basalt massif base rising from deep below the mist sea (z = -35..+10 m).
    crystal_prism(
        rock, 0.0, 0.0,
        [
            (-35.0, 9.5, 7.6, 0.00),
            (-22.0, 8.6, 6.8, 0.05),
            (-10.0, 7.2, 5.6, 0.09),
            (0.0, 5.4, 4.2, 0.13),
            (6.5, 3.4, 2.6, 0.17),
            (10.5, 1.1, 0.8, 0.20),
        ],
        sides=7,
        rot=0.35,
        radial_jag=[1.22, 0.82, 1.14, 0.86, 1.24, 0.84, 1.05],
        tilt_top=(1.8, -0.9),
        bevel_crest=1.2,
    )
    # Flanking secondary crag buttress creating an asymmetric mountain ridge silhouette.
    crystal_prism(
        rock, -5.2, 2.4,
        [
            (-35.0, 6.2, 5.2, 0.0),
            (-18.0, 5.6, 4.6, 0.06),
            (-4.0, 4.2, 3.4, 0.12),
            (3.5, 2.2, 1.8, 0.17),
            (6.8, 0.5, 0.4, 0.22),
        ],
        sides=6,
        rot=1.15,
        radial_jag=[1.18, 0.86, 1.14, 0.88, 1.10, 0.90],
        tilt_top=(-2.2, 1.2),
    )
    # Broad sculpted blue-white glacial serac ridge crowning the massif (z = -16..+22 m).
    crystal_prism(
        ice, 1.4, -0.8,
        [
            (-16.0, 6.4, 4.8, 0.00),
            (-4.0, 5.8, 4.3, 0.04),
            (5.5, 4.6, 3.4, 0.08),
            (13.5, 3.0, 2.2, 0.12),
            (19.0, 1.3, 0.95, 0.16),
            (22.2, 0.22, 0.18, 0.19),
        ],
        sides=6,
        rot=0.12,
        radial_jag=[1.20, 0.86, 1.12, 0.84, 1.18, 0.90],
        tilt_top=(3.2, -1.6),
        bevel_crest=1.1,
    )
    # Secondary lower glacial slab shoulder.
    crystal_prism(
        ice, -4.4, 2.0,
        [
            (-14.0, 4.2, 3.4, 0.0),
            (0.0, 3.6, 2.9, 0.06),
            (8.5, 2.3, 1.8, 0.12),
            (13.8, 0.45, 0.35, 0.17),
        ],
        sides=5,
        rot=1.5,
        tilt_top=(-2.6, 1.4),
        bevel_crest=0.85,
    )


def build_monolith(ice: Surface) -> None:
    """Reusable hero mesh for Destructible Frozen Monoliths:
    4.6 m tall hexagonal/faceted crystalline glacier obelisk with jagged bevelled
    base plinth extending -0.6 m into the ice floor so it is deeply rooted.
    """
    crystal_prism(
        ice, 0.0, 0.0,
        [
            (-0.60, 1.24, 1.18, 0.00),
            (0.05, 1.18, 1.12, 0.02),
            (0.42, 1.02, 0.96, 0.04),
            (0.68, 0.84, 0.80, 0.06),
        ],
        sides=6,
        rot=pi / 6.0,
        radial_jag=[1.08, 0.94, 1.06, 0.92, 1.10, 0.95],
    )
    crystal_prism(
        ice, 0.0, 0.0,
        [
            (-0.55, 0.96, 0.90, 0.00),
            (0.50, 0.92, 0.86, 0.02),
            (1.65, 0.84, 0.78, 0.05),
            (2.85, 0.72, 0.66, 0.08),
            (3.75, 0.56, 0.50, 0.11),
            (4.32, 0.26, 0.22, 0.14),
            (4.60, 0.04, 0.04, 0.16),
        ],
        sides=6,
        rot=0.0,
        radial_jag=[1.10, 0.94, 1.06, 0.92, 1.08, 0.96],
        tilt_top=(0.14, -0.09),
    )
    shards = [
        (0.76, 0.28, 2.25, 0.44, 0.35, (0.36, 0.16)),
        (-0.74, -0.22, 2.05, 0.42, 2.10, (-0.34, -0.14)),
        (0.18, -0.78, 1.72, 0.38, 1.25, (0.12, -0.32)),
        (-0.24, 0.74, 1.55, 0.36, 3.05, (-0.14, 0.30)),
    ]
    for sx, sy, top_z, rad, srot, stilt in shards:
        crystal_prism(
            ice, sx, sy,
            [
                (-0.60, rad * 1.15, rad * 1.00, 0.0),
                (0.25, rad * 1.00, rad * 0.88, 0.04),
                (top_z * 0.72, rad * 0.56, rad * 0.48, 0.08),
                (top_z, 0.03, 0.03, 0.12),
            ],
            sides=5,
            rot=srot,
            radial_jag=[1.10, 0.90, 1.08, 0.92, 1.04],
            tilt_top=stilt,
        )


def build_castings(arena: Arena) -> None:
    parts = defaultdict(lambda: defaultdict(Surface))
    build_spire(parts["Spire"]["Rock"], parts["Spire"]["Ice"])
    build_ice_arch(parts["IceArch"]["Rock"], parts["IceArch"]["Ice"])
    build_chasm_fang(parts["ChasmFang"]["Rock"], parts["ChasmFang"]["Ice"])
    build_monolith(parts["Monolith"]["Ice"])

    for group, surfaces in parts.items():
        for mat, mesh in surfaces.items():
            arena.mesh(f"{group}_{mat}", mesh)


# ---------------------------------------------------------------------------
# 3. Placements, Destructible Monoliths, Sheer Ice Patches & Stations
# ---------------------------------------------------------------------------
def build_layout_tables(arena: Arena, outer_loop: list[tuple[float, float, float]]) -> dict:
    placements: dict[str, list[list[float]]] = defaultdict(list)

    def place(group: str, x: float, y: float, z: float = 0.0, yaw: float = 0.0, scale: float = 1.0) -> None:
        placements[group].append(godot((x, y, z)) + [round(yaw, 6), round(scale, 6)])

    # Snap spires cleanly outside the shelf rim (outward_offset = 1.65 m) so their
    # deep rock/ice bases fuse into IceCliffSkirt without poking onto the snow floor!
    def anchor_rim(target_x: float, target_y: float, outward_offset: float = 1.65) -> tuple[float, float, float]:
        best_i = min(range(len(outer_loop)), key=lambda i: hypot(outer_loop[i][0] - target_x, outer_loop[i][1] - target_y))
        n = len(outer_loop)
        p = Vector(outer_loop[best_i])
        prev_p = Vector(outer_loop[(best_i - 1) % n])
        next_p = Vector(outer_loop[(best_i + 1) % n])
        t = ((p - prev_p).normalized() + (next_p - p).normalized()).normalized()
        out = Vector((t.y, -t.x, 0.0)).normalized()
        pos = p + out * outward_offset
        yaw = math.atan2(out.y, out.x)
        return pos.x, pos.y, yaw

    # --- 1. Two Iconic Natural Glacial Ice Arches framing South Entry & North Gate Bridges ---
    # Abutments at x = +-8.2*sc hug the outer flanks of the +-5.6 m bridges cleanly!
    place("IceArch", 0.0, -21.5, 0.0, 0.0, 0.96)
    place("IceArch", 0.0, 23.2, 0.0, 0.0, 1.00)

    # --- 2. 14 Curated Leaning Glacier Spires at Key Cliff Promontories ---
    # Deliberately spaced with open scenic breathing windows so the chasm and
    # distant snow-clad mountain fangs stay dramatically visible from eye level!
    spire_targets = [
        # Entry Shelf outer sentinel corners
        (-12.2, -34.0, 0.86), (12.2, -34.0, 0.90),
        # Central Plateau SW / SE / NW / NE dramatic glacier prows
        (-19.6, -16.4, 0.92), (19.6, -16.4, 0.98),
        (-19.0, 17.6, 1.05), (19.0, 17.6, 0.96),
        # West Overlook dramatic cliff fangs (leaving central view open!)
        (-37.4, -16.8, 0.88), (-40.8, -5.6, 1.16), (-40.6, 11.4, 1.08),
        # East Overlook dramatic cliff fangs
        (37.4, -16.8, 0.92), (40.8, -3.8, 1.20), (40.4, 12.0, 1.04),
        # Twin sweeping glacier horns framing the open North Gate vista!
        (-13.6, 34.8, 1.18), (13.6, 34.8, 1.15),
    ]
    for tx, ty, sc in spire_targets:
        ax, ay, ayaw = anchor_rim(tx, ty, outward_offset=1.65)
        place("Spire", ax, ay, -0.45, ayaw + arena.rng.uniform(-0.22, 0.22), sc)

    # --- 3. 18 Monumental Distant Glacier Bergs clustered around the abyssal chasm ---
    # Clustered asymmetrically with wide sunlit alpine sightlines (especially open North!).
    berg_specs = [
        # North-West distant alpine massif cluster (frames left of North Gate vista)
        (-36.0, 68.0, -3.5, 0.55, 1.38), (-56.0, 56.0, -5.0, 1.15, 1.18),
        (-74.0, 38.0, -2.0, 0.85, 1.52),
        # North-East distant alpine massif cluster (frames right of North Gate vista)
        (38.0, 72.0, -2.5, -0.60, 1.44), (60.0, 54.0, -4.5, -1.25, 1.22),
        (78.0, 32.0, -1.5, -0.80, 1.58),
        # West abyssal chasm bergs (beyond West Overlook shelf)
        (-76.0, 4.0, -6.0, 1.75, 1.08), (-88.0, -22.0, -2.0, 2.20, 1.48),
        (-66.0, -44.0, -4.5, 2.55, 1.24),
        # East abyssal chasm bergs (beyond East Overlook shelf)
        (76.0, -4.0, -5.5, -1.65, 1.12), (90.0, -26.0, -1.5, -2.15, 1.50),
        (68.0, -48.0, -4.0, -2.50, 1.26),
        # South abyssal chasm peaks (behind Entry shelf)
        (-38.0, -68.0, -3.0, 2.85, 1.34), (40.0, -70.0, -2.5, -2.90, 1.30),
        (-8.0, -82.0, -6.5, 3.05, 1.05),
        # Far lower horizon ice reefs adding depth without blocking mountain sky
        (-102.0, 62.0, -9.0, 0.40, 1.15), (104.0, 60.0, -8.5, -0.45, 1.18),
        (0.0, 108.0, -11.0, 0.12, 0.92),
    ]
    for bx, by, bz, yaw, sc in berg_specs:
        place("ChasmFang", bx, by, bz, yaw, sc)

    # Two deep submerged chasm fangs rising silently inside the bottomless West & East chasm voids
    # (tips stay at z ~ -13 m, deep below the bridges, for dramatic abyssal depth!).
    for side in (-1, 1):
        place("ChasmFang", side * 22.0, 0.2, -23.5, side * 1.05, 0.36)

    # --- 4. 12 Strategic Destructible Frozen Monoliths (unscaled Godot coords; NOT in placements!) ---
    # Every monolith sits on flat snow crust, >= 9 m from all 6 markers, >= 7 m apart,
    # and cleanly clear of all 7 sheer-ice dash-sling ribbons!
    monolith_blender = [
        # South-Central firing-lane cover flanking the Entry approach
        (-10.4, -13.6, 0.42, 1.02),
        (10.4, -13.6, -0.38, 1.04),
        # Central mid-flank cover guarding the chasm edges & SW/SE bridge mouths
        (-12.2, -3.0, 1.15, 1.08),
        (12.2, -3.0, -1.12, 1.06),
        # Central north-flank cover guarding NW/NE bridge mouths
        (-12.4, 7.6, 0.78, 1.05),
        (12.4, 7.6, -0.82, 1.02),
        # North-Central lane cover before the North Glacier Bridge
        (-6.2, 14.8, 0.24, 1.00),
        (6.2, 14.8, -0.26, 1.00),
        # West Overlook tactical cover flanking north & south of the express ice runway
        (-34.2, -11.4, 0.62, 1.06),
        (-34.2, 11.8, -0.58, 1.04),
        # East Overlook tactical cover flanking north & south of the express ice runway
        (34.2, -11.4, -0.64, 1.04),
        (34.2, 11.8, 0.56, 1.06),
    ]
    monoliths = [godot((bx, by, 0.0)) + [round(yaw, 6), round(sc, 6)] for bx, by, yaw, sc in monolith_blender]

    # --- 5. 7 Large Sheer-Ice Dash-Sling Ribbons (unscaled Godot XZ coords) ---
    # Sweeping cleanly along open lanes & bridges with ZERO overlap on any monolith!
    ice_patches_blender = [
        # 1. South Entry Bridge launch runway sweeping under the South Arch onto the plateau
        (0.0, -21.5, 3.0, 6.6, 0.0),
        # 2. Central Plateau West sweeping dash-sling crescent
        (-6.0, 0.8, 3.1, 8.6, -0.14),
        # 3. Central Plateau East sweeping dash-sling crescent
        (6.0, 0.8, 3.1, 8.6, 0.14),
        # 4. West Overlook Shelf central express runway (between the two overlook monoliths)
        (-34.0, 0.2, 3.2, 8.0, 0.03),
        # 5. East Overlook Shelf central express runway (between the two overlook monoliths)
        (34.0, 0.2, 3.2, 8.0, -0.03),
        # 6. North-West Glacier Bridge chasm-crossing sling ribbon
        (-23.8, 11.8, 6.0, 2.2, -0.04),
        # 7. North-East Glacier Bridge chasm-crossing sling ribbon
        (23.8, 11.8, 6.0, 2.2, 0.04),
    ]
    ice_patches = [
        {
            "x": round(bx, 4),
            "z": round(-by, 4),
            "rx": round(rx, 4),
            "rz": round(rz, 4),
            "angle": round(ang, 6),
        }
        for bx, by, rx, rz, ang in ice_patches_blender
    ]

    # --- 6. 6 Strategic Spawn Stations (unscaled Godot [x, y, z]; scaled by ArenaLayout) ---
    stations_blender = [
        (0.0, 11.2, 0.0),     # Central North charge lane
        (-8.6, -2.0, 0.0),    # Central West lane
        (8.6, -2.0, 0.0),     # Central East lane
        (0.0, 26.2, 0.0),     # North Bridge / Gate shelf approach lane
        (-34.0, 0.2, 0.0),    # West Overlook Ice Shelf
        (34.0, 0.2, 0.0),     # East Overlook Ice Shelf
    ]
    stations = [godot(p) for p in stations_blender]

    return {
        "footprint": "Shattered alpine glacier shelf network with double flank ice bridges, twin gaping chasm voids, and natural glacial arches",
        "placements": dict(placements),
        "monoliths": monoliths,
        "ice_patches": ice_patches,
        "stations": stations,
    }


# ---------------------------------------------------------------------------
# 4. Programmatic Zero-Floating, Non-Intrusion & Layout Integrity Validation
# ---------------------------------------------------------------------------
def validate_pale_gorge_layout(arena: Arena, layout: dict, outer_loop: list[tuple[float, float, float]]) -> None:
    floor_tree = BVHTree.FromPolygons(arena.floor.vertices, arena.floor.faces, all_triangles=True)
    ward_obj = bpy.data.objects["BoundaryWard"]
    ward_tree = BVHTree.FromPolygons(
        [v.co for v in ward_obj.data.vertices],
        [list(p.vertices) for p in ward_obj.data.polygons],
        all_triangles=True,
    )

    def to_blender(g):
        return (float(g[0]), -float(g[2]), float(g[1]))

    def on_floor(bx: float, by: float) -> bool:
        loc, _, _, _ = floor_tree.ray_cast(Vector((bx, by, 20.0)), Vector((0.0, 0.0, -1.0)), 40.0)
        return loc is not None and abs(loc.z) <= 0.005

    def assert_on_floor(bx: float, by: float, label: str, min_ward_dist: float = 0.0) -> None:
        loc, nrm, _, _ = floor_tree.ray_cast(Vector((bx, by, 20.0)), Vector((0.0, 0.0, -1.0)), 40.0)
        if loc is None or abs(loc.z) > 0.005 or nrm.z < 0.999:
            raise ValueError(f"{label} misses flat FloorGlacier at ({bx:.2f}, {by:.2f})")
        if min_ward_dist > 0.0:
            hit, _, _, dist = ward_tree.find_nearest(Vector((bx, by, 1.0)), min_ward_dist)
            if hit is not None:
                raise ValueError(f"{label} too close to BoundaryWard ({dist:.2f} m < {min_ward_dist:.2f} m)")

    def rim_distance(bx: float, by: float) -> float:
        return min(hypot(p[0] - bx, p[1] - by) for p in outer_loop)

    # 1. Verify 7 Sheer Ice Patches have valid centers on flat floor.
    ice_patches = layout["ice_patches"]
    assert len(ice_patches) == 7, f"Expected 7 ice_patches, got {len(ice_patches)}"
    for idx, patch in enumerate(ice_patches):
        assert_on_floor(float(patch["x"]), -float(patch["z"]), f"IcePatch[{idx}]", min_ward_dist=1.0)

    # 2. Verify 12 Monoliths: flat floor, >= 9 m from all 6 markers, >= 7 m apart, clear of ward & sheer ice!
    monoliths = layout["monoliths"]
    assert len(monoliths) == 12, f"Expected 12 monoliths, got {len(monoliths)}"
    assert "Monolith" not in layout["placements"], "Monolith_Ice must NOT be in static placements"
    marker_bl = {k: to_blender(v) for k, v in arena.markers.items()}
    mono_pts = []
    for idx, row in enumerate(monoliths):
        bx, by, bz = to_blender(row)
        assert abs(bz) < 1e-4, f"Monolith {idx} elevation must be 0.0, got {bz}"
        assert_on_floor(bx, by, f"Monolith[{idx}]", min_ward_dist=1.9)
        for mname, mp in marker_bl.items():
            d = hypot(bx - mp[0], by - mp[1])
            if d < 9.0:
                raise ValueError(f"Monolith[{idx}] too close to marker {mname}: {d:.2f} m < 9.0 m")
        for j, (ox, oy) in enumerate(mono_pts):
            d = hypot(bx - ox, by - oy)
            if d < 7.0:
                raise ValueError(f"Monolith[{idx}] too close to Monolith[{j}]: {d:.2f} m < 7.0 m")
        # Ensure monoliths flank sheer-ice lanes cleanly without sitting inside a sheer-ice ellipse!
        gx, gz = float(row[0]), float(row[2])
        for pidx, patch in enumerate(ice_patches):
            dx, dz = gx - float(patch["x"]), gz - float(patch["z"])
            ca, sa = cos(float(patch["angle"])), sin(float(patch["angle"]))
            lx, lz = dx * ca + dz * sa, -dx * sa + dz * ca
            r = hypot(lx / float(patch["rx"]), lz / float(patch["rz"]))
            if r < 1.05:
                raise ValueError(f"Monolith[{idx}] overlaps IcePatch[{pidx}] (r={r:.2f} < 1.05)")
        mono_pts.append((bx, by))

    # 3. Verify 6 Stations on flat walkable floor.
    stations = layout["stations"]
    assert len(stations) == 6, f"Expected 6 stations, got {len(stations)}"
    for idx, st in enumerate(stations):
        bx, by, _ = to_blender(st)
        assert_on_floor(bx, by, f"Station[{idx}]", min_ward_dist=2.5)

    # 4. Verify ZERO floating placements AND zero arch/spire intrusion onto walkable snow!
    placements = layout["placements"]
    for idx, row in enumerate(placements["Spire"]):
        bx, by, bz = to_blender(row)
        sc = float(row[4])
        z_bottom = bz - 16.0 * sc
        d_rim = rim_distance(bx, by)
        if z_bottom > -10.0:
            raise ValueError(f"Floating Spire[{idx}]: bottom {z_bottom:.2f} m")
        if d_rim > 2.8:
            raise ValueError(f"Detached Spire[{idx}]: {d_rim:.2f} m from cliff skirt")
        if on_floor(bx, by):
            raise ValueError(f"Spire[{idx}] center intrudes onto walkable floor at ({bx:.2f}, {by:.2f})")

    for idx, row in enumerate(placements["IceArch"]):
        bx, by, bz = to_blender(row)
        yaw, sc = float(row[3]), float(row[4])
        z_bottom = bz - 15.0 * sc
        if z_bottom > -12.0:
            raise ValueError(f"Floating IceArch[{idx}]: abutment bottom {z_bottom:.2f} m")
        for side in (-1, 1):
            ax = bx + side * 8.2 * sc * cos(yaw)
            ay = by + side * 8.2 * sc * sin(yaw)
            d_rim = rim_distance(ax, ay)
            if d_rim > 3.2:
                raise ValueError(f"Detached IceArch[{idx}] side {side}: abutment {d_rim:.2f} m from cliff rim")
            if on_floor(ax, ay):
                raise ValueError(f"IceArch[{idx}] side {side} abutment sits on walkable floor")

    for idx, row in enumerate(placements["ChasmFang"]):
        bx, by, bz = to_blender(row)
        sc = float(row[4])
        z_bottom = bz - 35.0 * sc
        if z_bottom > -26.5:
            raise ValueError(f"Floating ChasmFang[{idx}]: bottom {z_bottom:.2f} m above mist deck (-26 m)")

    print(
        f"PALE_GORGE_VALIDATION OK: monoliths={len(monoliths)}, ice_patches={len(ice_patches)}, "
        f"stations={len(stations)}, spires={len(placements['Spire'])}, "
        f"arches={len(placements['IceArch'])}, fangs={len(placements['ChasmFang'])} (0 floating, 0 intrusion)"
    )


# ---------------------------------------------------------------------------
# 5. Blender Verification Preview Renders (RUNS AFTER GLB EXPORT!)
# ---------------------------------------------------------------------------
def _preview_mat(name: str, tex_stem: str | None = None, base_color=(0.86, 0.94, 0.99, 1.0),
                 roughness: float = 0.35, emission: tuple[float, float, float] | None = None,
                 emission_strength: float = 0.0, uv_scale: float = 1.0):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = base_color
    bsdf.inputs["Roughness"].default_value = roughness
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    if tex_stem:
        alb_path = TEX_DIR / f"{tex_stem}_albedo.png"
        nrm_path = TEX_DIR / f"{tex_stem}_normal.png"
        if alb_path.exists():
            tc = nodes.new("ShaderNodeTexCoord")
            mp = nodes.new("ShaderNodeMapping")
            mp.inputs["Scale"].default_value = (uv_scale, uv_scale, uv_scale)
            links.new(tc.outputs["UV"], mp.inputs["Vector"])

            tex_a = nodes.new("ShaderNodeTexImage")
            tex_a.image = bpy.data.images.load(str(alb_path), check_existing=True)
            tex_a.image.colorspace_settings.name = "sRGB"
            links.new(mp.outputs["Vector"], tex_a.inputs["Vector"])
            links.new(tex_a.outputs["Color"], bsdf.inputs["Base Color"])

            if nrm_path.exists():
                tex_n = nodes.new("ShaderNodeTexImage")
                tex_n.image = bpy.data.images.load(str(nrm_path), check_existing=True)
                tex_n.image.colorspace_settings.name = "Non-Color"
                nrm_node = nodes.new("ShaderNodeNormalMap")
                nrm_node.inputs["Strength"].default_value = 0.75
                links.new(mp.outputs["Vector"], tex_n.inputs["Vector"])
                links.new(tex_n.outputs["Color"], nrm_node.inputs["Color"])
                links.new(nrm_node.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def render_previews(layout: dict) -> None:
    """Render overview, eye_level, and chasm_detail PNGs using the real Pale Gorge textures."""
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    scene = bpy.context.scene

    bpy.data.objects["BoundaryWard"].hide_render = True
    bpy.data.objects["BoundaryWard"].hide_viewport = True

    mat_snow = _preview_mat("PrevSnow", "snow_ice", roughness=0.65, uv_scale=0.55)
    mat_coping = _preview_mat("PrevCoping", "snow_ice", base_color=(0.94, 0.98, 1.0, 1.0), roughness=0.58, uv_scale=0.65)
    mat_ice = _preview_mat("PrevIce", "glacier_wall", roughness=0.16, emission=(0.18, 0.56, 0.85), emission_strength=0.14, uv_scale=0.45)
    mat_rock = _preview_mat("PrevRock", "chasm_rock", roughness=0.78, uv_scale=0.42)
    mat_mono = _preview_mat("PrevMonolith", "monolith", roughness=0.12, emission=(0.24, 0.72, 0.96), emission_strength=0.22, uv_scale=0.55)
    mat_sheer = _preview_mat("PrevSheerIce", None, base_color=(0.35, 0.78, 0.96, 1.0), roughness=0.05, emission=(0.16, 0.48, 0.74), emission_strength=0.24)
    mat_mist = _preview_mat("PrevChasmMist", None, base_color=(0.68, 0.86, 0.96, 1.0), roughness=0.95, emission=(0.56, 0.79, 0.94), emission_strength=0.64)

    bpy.data.objects["FloorGlacier"].data.materials[0] = mat_snow
    bpy.data.objects["IceCoping"].data.materials[0] = mat_coping
    bpy.data.objects["IceCliffSkirt"].data.materials[0] = mat_ice

    masters_by_group: dict[str, list[bpy.types.Object]] = defaultdict(list)
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH" and "_" in obj.name:
            group, finish = obj.name.split("_", 1)
            if obj.name == "Monolith_Ice":
                obj.data.materials[0] = mat_mono
            elif finish == "Ice":
                obj.data.materials[0] = mat_ice
            else:
                obj.data.materials[0] = mat_rock
            obj.hide_render = True
            obj.hide_viewport = True
            masters_by_group[group].append(obj)

    def spawn_instances(group: str, rows: list[list[float]]) -> None:
        for idx, row in enumerate(rows):
            bx, by, bz = float(row[0]), -float(row[2]), float(row[1])
            yaw, sc = float(row[3]), float(row[4])
            for master in masters_by_group[group]:
                inst = bpy.data.objects.new(f"Prev_{master.name}_{idx}", master.data)
                inst.location = (bx, by, bz)
                inst.rotation_euler = Euler((0.0, 0.0, yaw), "XYZ")
                inst.scale = (sc, sc, sc)
                bpy.context.collection.objects.link(inst)

    for group, rows in layout["placements"].items():
        if group in masters_by_group:
            spawn_instances(group, rows)
    spawn_instances("Monolith", layout["monoliths"])

    for idx, patch in enumerate(layout["ice_patches"]):
        bx, by = float(patch["x"]), -float(patch["z"])
        rx, rz, ang = float(patch["rx"]), float(patch["rz"]), float(patch["angle"])
        mesh = bpy.data.meshes.new(f"PrevIcePatch_{idx}")
        seg = 36
        verts = [(0.0, 0.0, 0.025)] + [(rx * cos(i * tau / seg), rz * sin(i * tau / seg), 0.025) for i in range(seg)]
        faces = [(0, i + 1, ((i + 1) % seg) + 1) for i in range(seg)]
        mesh.from_pydata(verts, [], faces)
        mesh.materials.append(mat_sheer)
        obj = bpy.data.objects.new(mesh.name, mesh)
        obj.location = (bx, by, 0.0)
        obj.rotation_euler = Euler((0.0, 0.0, ang), "XYZ")
        bpy.context.collection.objects.link(obj)

    mist_mesh = bpy.data.meshes.new("PrevMistPlane")
    mist_mesh.from_pydata([(-240, -240, -26), (240, -240, -26), (240, 240, -26), (-240, 240, -26)], [], [(0, 1, 2, 3)])
    mist_mesh.materials.append(mat_mist)
    bpy.context.collection.objects.link(bpy.data.objects.new("PrevMistPlane", mist_mesh))

    world = bpy.data.worlds.new("PaleGorgeWorld")
    scene.world = world
    if world.node_tree is None:
        world.use_nodes = True
    wn, wl = world.node_tree.nodes, world.node_tree.links
    wn.clear()
    out_w = wn.new("ShaderNodeOutputWorld")
    bg = wn.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 0.95
    wl.new(bg.outputs["Background"], out_w.inputs["Surface"])
    if SKY_PATH.exists():
        env = wn.new("ShaderNodeTexEnvironment")
        env.image = bpy.data.images.load(str(SKY_PATH), check_existing=True)
        env.image.colorspace_settings.name = "sRGB"
        wl.new(env.outputs["Color"], bg.inputs["Color"])
    else:
        bg.inputs["Color"].default_value = (0.62, 0.80, 0.95, 1.0)

    sun_data = bpy.data.lights.new("AlpineSun", type="SUN")
    sun_data.energy = 3.2
    sun_data.color = (1.0, 0.98, 0.94)
    sun_data.angle = math.radians(1.5)
    sun_obj = bpy.data.objects.new("AlpineSun", sun_data)
    sun_dir = Vector((0.436810, 0.601217, 0.669131)).normalized()
    sun_obj.rotation_euler = (-sun_dir).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(sun_obj)

    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Filmic"
    scene.view_settings.exposure = 0.0

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.clip_end = 500.0
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    shots = [
        ("overview.png", (-46.0, -72.0, 58.0), (0.0, 2.0, -2.0), 30.0),
        ("eye_level.png", (-1.0, -31.5, 3.6), (0.0, 16.0, 3.4), 28.0),
        ("chasm_detail.png", (-13.5, -13.0, 9.5), (-25.5, 1.5, -9.0), 26.0),
    ]
    for filename, eye, target, lens in shots:
        cam_data.lens = lens
        cam_obj.location = eye
        cam_obj.rotation_euler = (Vector(target) - Vector(eye)).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = str(PREVIEW_DIR / filename)
        bpy.ops.render.render(write_still=True)
        print(f"PREVIEW_RENDERED {PREVIEW_DIR / filename}")


if __name__ == "__main__":
    arena = Arena("pale_gorge", 74019)
    _, outer = build_plan(arena)
    build_castings(arena)
    layout = build_layout_tables(arena, outer)
    validate_pale_gorge_layout(arena, layout, outer)
    arena.finish(
        layout,
        sources=[Path(__file__).with_name("arena_mesh.py"), Path(__file__)],
        cave_variant=False,
    )
    render_previews(layout)
